import LiftLogCore
import SwiftUI
import UserNotifications

struct RestTimer: Equatable {
    var start: Date
    var end: Date
}

@MainActor @Observable
final class AppModel {
    private(set) var data: AppData
    /// Kept apart from `data` so typing a weight never rewrites the whole history.
    private(set) var active: Workout?
    private(set) var index: TrainingIndex
    private(set) var suggestion: Suggestion
    private(set) var rest: RestTimer?
    private(set) var exerciseById: [String: Exercise]
    private(set) var cardioIds: Set<String>
    /// The workout just finished, shown as a summary.
    var summary: WorkoutStat?
    var showWorkout = false
    var tab = AppTab.today
    var problem: String?

    @ObservationIgnored private let store: FileStore?
    @ObservationIgnored private var restTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let live = LiveActivityController()
    @ObservationIgnored private var indexedDay: Date

    init(data: AppData, active: Workout? = nil, store: FileStore? = nil) {
        self.data = data
        self.active = active
        self.store = store
        let index = TrainingIndex(workouts: data.workouts, exercises: data.exercises)
        self.index = index
        suggestion = Suggester.suggest(split: data.settings.split, exercises: data.exercises, index: index)
        exerciseById = Dictionary(data.exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        cardioIds = Set(data.exercises.filter(\.isCardio).map(\.id))
        indexedDay = Calendar.current.startOfDay(for: Date())
        store?.onError = { [weak self] message in
            Task { @MainActor in self?.problem = message }
        }
    }

    /// `-demo` opens with sample workouts and saves nothing. `-tab progress` picks the first screen, `-workout` starts one.
    static func launch() -> AppModel {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-demo") else {
            let store = FileStore(), loaded = store.load()
            let model = AppModel(data: loaded.data, active: loaded.active, store: store)
            model.problem = loaded.problem
            return model
        }
        let model = AppModel(data: SampleData.make())
        if let i = args.firstIndex(of: "-tab"), i + 1 < args.count, let tab = AppTab(rawValue: args[i + 1]) { model.tab = tab }
        if args.contains("-workout") {
            model.start(model.suggestion)
            if let e = model.active?.entries.first, let s = e.sets.first {
                model.updateSet(e.id, s.id) { $0.weight = $0.weight ?? 185; $0.reps = $0.reps ?? 5 }
                model.toggle(e.id, s.id)
            }
        }
        return model
    }

    func exercise(_ id: String) -> Exercise {
        exerciseById[id] ?? Exercise(id: id, name: "Deleted exercise", muscle: .other)
    }

    // MARK: Lifecycle

    func becameActive() {
        // Rest, recovery and suggestions depend on today's date.
        if indexedDay != Calendar.current.startOfDay(for: Date()) { rebuild() }
        if let rest, rest.end <= Date() { stopRest() }
        live.sync(active, state: liveState())
    }

    func flush() {
        guard let store else { return }
        if saveTask != nil {
            saveTask?.cancel(); saveTask = nil
            store.save(active: active)
        }
        store.waitUntilSaved()
    }

    private func rebuild() {
        index = TrainingIndex(workouts: data.workouts, exercises: data.exercises)
        exerciseById = Dictionary(data.exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        cardioIds = Set(data.exercises.filter(\.isCardio).map(\.id))
        indexedDay = Calendar.current.startOfDay(for: Date())
        suggestion = Suggester.suggest(split: data.settings.split, exercises: data.exercises, index: index)
    }

    /// Every change to saved data goes through here.
    func change(_ edit: (inout AppData) -> Void) {
        let before = data
        edit(&data)
        guard data != before else { return }
        if data.workouts != before.workouts || data.exercises != before.exercises || data.settings.split != before.settings.split { rebuild() }
        store?.save(data)
    }

    func replaceAll(with new: AppData) {
        var new = new
        let open = new.workouts.last { $0.finishedAt == nil }
        new.workouts.removeAll { $0.finishedAt == nil }
        change { $0 = new }
        if active == nil, let open { setActive(open) }
    }

    // MARK: Workout

    func start(_ s: Suggestion) { start(name: s.day.rawValue, exerciseIds: s.exerciseIds) }
    func start(_ r: Routine) { start(name: r.name, routineId: r.id, exerciseIds: r.exerciseIds, targetReps: r.targetReps) }
    func repeatWorkout(_ w: Workout) {
        let routine = data.routines.first { $0.id == w.routineId }
        start(name: w.name, routineId: w.routineId, exerciseIds: w.entries.map(\.exerciseId), targetReps: routine?.targetReps ?? [:])
    }

    func start(name: String, routineId: String? = nil, exerciseIds: [String] = [], targetReps: [String: Int] = [:]) {
        defer { showWorkout = true }
        guard active == nil else { return }
        summary = nil
        setActive(Planner.workout(name: name, routineId: routineId, exerciseIds: exerciseIds.filter { exerciseById[$0] != nil },
                                  targetReps: targetReps, index: index, increment: data.settings.increment))
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    private func setActive(_ w: Workout?, saveNow: Bool = true) {
        active = w
        saveTask?.cancel(); saveTask = nil
        if saveNow {
            store?.save(active: w)
        } else {
            saveTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled, let self else { return }
                self.saveTask = nil
                self.store?.save(active: self.active)
            }
        }
        live.sync(w, state: liveState())
    }

    func editActive(_ edit: (inout Workout) -> Void) {
        guard var w = active else { return }
        edit(&w)
        if w != active { setActive(w, saveNow: false) }
    }

    func updateEntry(_ id: String, _ edit: (inout Entry) -> Void) {
        editActive { w in
            if let i = w.entries.firstIndex(where: { $0.id == id }) { edit(&w.entries[i]) }
        }
    }

    func updateSet(_ entry: String, _ id: String, _ edit: (inout WorkoutSet) -> Void) {
        updateEntry(entry) { e in
            if let i = e.sets.firstIndex(where: { $0.id == id }) { edit(&e.sets[i]) }
        }
    }

    func addExercise(_ id: String) {
        let entry = Planner.entry(id, index: index, increment: data.settings.increment)
        editActive { $0.entries.append(entry) }
    }

    func moveEntry(_ id: String, by d: Int) {
        editActive { w in
            guard let i = w.entries.firstIndex(where: { $0.id == id }), w.entries.indices.contains(i + d) else { return }
            w.entries.swapAt(i, i + d)
        }
    }

    /// Checks a set off, carries its numbers to the next blank set and starts the rest timer. False when reps are missing.
    @discardableResult
    func toggle(_ entryId: String, _ setId: String) -> Bool {
        guard let set = active?.entries.first(where: { $0.id == entryId })?.sets.first(where: { $0.id == setId }) else { return false }
        if !set.done && (set.reps ?? 0) <= 0 { return false }
        updateEntry(entryId) { e in
            guard let i = e.sets.firstIndex(where: { $0.id == setId }) else { return }
            e.sets[i].done.toggle()
            if e.sets[i].done, i + 1 < e.sets.count, !e.sets[i + 1].done {
                if e.sets[i + 1].weight == nil { e.sets[i + 1].weight = set.weight }
                if e.sets[i + 1].reps == nil { e.sets[i + 1].reps = set.reps }
            }
        }
        if !set.done && set.type != .warmup { startRest(data.settings.restSeconds) }
        return true
    }

    func finishWorkout() {
        guard let w = active else { return }
        let done = w.finished(at: Date())
        stopRest()
        // Saved to history before the open workout is cleared, so a crash in between cannot lose it.
        change { $0.workouts.append(done) }
        summary = index.stat(done.id)
        setActive(nil)
    }

    func discardWorkout() {
        stopRest()
        setActive(nil)
        showWorkout = false
    }

    // MARK: Rest

    func startRest(_ seconds: Int) {
        let now = Date()
        setRest(RestTimer(start: now, end: now.addingTimeInterval(Double(seconds))))
    }

    func adjustRest(_ seconds: Int) {
        guard var r = rest else { return }
        r.end = r.end.addingTimeInterval(Double(seconds))
        r.end <= Date() ? stopRest() : setRest(r)
    }

    func stopRest() { setRest(nil) }

    private func setRest(_ new: RestTimer?) {
        rest = new
        restTask?.cancel()
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["rest"])
        if let new {
            let content = UNMutableNotificationContent()
            content.title = "Rest is over"
            content.body = "Time for your next set."
            content.sound = .default
            content.interruptionLevel = .timeSensitive
            let wait = max(1, new.end.timeIntervalSinceNow)
            center.add(UNNotificationRequest(identifier: "rest", content: content,
                                             trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
            restTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled, let self else { return }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                self.stopRest()
            }
        }
        live.sync(active, state: liveState())
    }

    // MARK: Live Activity

    private func liveState() -> WorkoutActivityAttributes.ContentState? {
        guard let w = active else { return nil }
        let entry = w.currentEntry ?? w.entries.last
        var next = "All sets done"
        if let entry, let i = entry.sets.firstIndex(where: { !$0.done }) {
            let s = entry.sets[i], ex = exercise(entry.exerciseId)
            next = "Set \(i + 1) of \(entry.sets.count)"
            if let r = s.reps {
                let weight = s.weight.flatMap { $0 > 0 ? "\(Format.number($0)) \(ex.weightLabel.lowercased()) × " : nil } ?? ""
                next += "  ·  \(weight)\(r) \(ex.repsLabel.lowercased())"
            }
        }
        return .init(exercise: entry.map { exercise($0.exerciseId).name } ?? w.name, nextSet: next,
                     doneSets: w.doneSets, totalSets: w.totalSets, volume: w.volume(cardio: cardioIds),
                     restStart: rest?.start, restEnd: rest?.end)
    }
}
