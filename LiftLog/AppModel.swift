import LiftLogCore
import SwiftUI
import UserNotifications

@MainActor @Observable
final class AppModel {
    /// One model for the screens and for Live Activity buttons, which can start the app in the background.
    static let shared = launch()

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
    let watch: WatchLink
    let health: HealthModel

    @ObservationIgnored private let store: FileStore?
    @ObservationIgnored private var restTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let live = LiveActivityController()
    @ObservationIgnored private var indexedDay: Date
    @ObservationIgnored private var lastBeatShown = Date.distantPast

    init(data: AppData, active: Workout? = nil, store: FileStore? = nil, heart: HeartLog? = nil, lateHeart: HeartLog? = nil) {
        self.data = data
        self.active = active
        self.store = store
        watch = WatchLink(store: store, log: heart, finished: lateHeart)
        health = HealthModel(demo: store == nil)
        let index = TrainingIndex(workouts: data.workouts, exercises: data.exercises)
        self.index = index
        suggestion = Suggester.suggest(split: data.settings.split, exercises: data.library, index: index)
        exerciseById = Dictionary(data.exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        cardioIds = Set(data.exercises.filter(\.isCardio).map(\.id))
        indexedDay = Calendar.current.startOfDay(for: Date())
        store?.onError = { [weak self] message in
            Task { @MainActor in self?.problem = message }
        }
        watch.onAction = { [weak self] in await self?.perform($0) }
        watch.onBeat = { [weak self] in self?.showBeat() }
        watch.onLateBeats = { [weak self] in self?.addLateBeats($0) }
        watch.isReady = { [weak self] in self?.unlock() ?? false }
        watch.isSaved = { [weak self] id in self?.data.workouts.contains { $0.id == id } ?? false }
    }

    /// `-demo` opens with sample workouts and saves nothing. `-tab progress` picks the first screen, `-workout` starts one,
    /// `-summary` shows a finished one.
    private static func launch() -> AppModel {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-demo") else {
            let store = FileStore(), loaded = store.load()
            let model = AppModel(data: loaded.data, active: loaded.active, store: store, heart: loaded.heart, lateHeart: loaded.lateHeart)
            model.problem = loaded.problem
            // Closing the app does not cancel a rest that is still running.
            if model.active != nil, let rest = loaded.rest, rest.end > Date() { model.setRest(rest) } else { model.publish() }
            return model
        }
        let model = AppModel(data: SampleData.make())
        if let i = args.firstIndex(of: "-tab"), i + 1 < args.count, let tab = AppTab(rawValue: args[i + 1]) { model.tab = tab }
        if args.contains("-workout") {
            model.start(model.suggestion)
            if let e = model.active?.entries.first, let s = e.sets.first {
                model.updateSet(e.id, s.id) { $0.weight = $0.weight ?? 185; $0.reps = $0.reps ?? 5 }
                model.toggle(s.id)
            }
            model.watch.demo()
        }
        if args.contains("-summary") { model.summary = model.index.stats.last; model.showWorkout = true }
        return model
    }

    func exercise(_ id: String) -> Exercise {
        exerciseById[id] ?? Exercise(id: id, name: "Deleted exercise", muscle: .other)
    }

    var maxHeartRate: Int { data.settings.maxHeartRate ?? health.age.map(HeartZone.maxRate) ?? HeartZone.defaultMax }

    // MARK: Lifecycle

    func becameActive() {
        if !unlock() { problem = FileStore.lockedMessage }
        // Rest, recovery and suggestions depend on today's date.
        if indexedDay != Calendar.current.startOfDay(for: Date()) { rebuild() }
        if let rest, rest.end <= Date() { stopRest() }
        publish()
        // Reconnects a Watch that was being used for this workout.
        if active != nil { watch.reconnect() }
        Task { await health.load() }
    }

    /// Reads the saved files again if iOS refused them at launch. The Watch and the Live Activity can start the app before
    /// the first unlock, and then keep using it without it ever being opened. False while the files are still locked.
    private func unlock() -> Bool {
        guard let store, store.isLocked else { return true }
        let loaded = store.load()
        guard !store.isLocked else { return false }
        problem = loaded.problem
        data = loaded.data
        active = loaded.active
        watch.restore(loaded.heart, finished: loaded.lateHeart)
        rebuild()
        if active != nil, let saved = loaded.rest, saved.end > Date() { setRest(saved) } else { publish() }
        return true
    }

    func flush() {
        guard let store else { return }
        if saveTask != nil {
            saveTask?.cancel(); saveTask = nil
            store.save(active: active)
        }
        if active != nil, watch.log?.samples.isEmpty == false { watch.saveLog() }
        store.waitUntilSaved()
    }

    private func rebuild() {
        index = TrainingIndex(workouts: data.workouts, exercises: data.exercises)
        exerciseById = Dictionary(data.exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        cardioIds = Set(data.exercises.filter(\.isCardio).map(\.id))
        indexedDay = Calendar.current.startOfDay(for: Date())
        suggestion = Suggester.suggest(split: data.settings.split, exercises: data.library, index: index)
    }

    /// False, with a message, while the saved files cannot be read. A change made then would be lost.
    private func canSave() -> Bool {
        guard store?.isLocked == true else { return true }
        problem = FileStore.lockedMessage
        return false
    }

    /// Every change to saved data goes through here.
    func change(_ edit: (inout AppData) -> Void) {
        guard canSave() else { return }
        let before = data
        edit(&data)
        guard data != before else { return }
        if data.workouts != before.workouts || data.exercises != before.exercises || data.settings.split != before.settings.split { rebuild() }
        store?.save(data)
    }

    func replaceAll(with new: AppData) {
        guard canSave() else { return }
        var new = new
        let open = new.takeOpenWorkout(replacing: data, current: active)
        guard store?.replace(with: new, open: open) ?? true else {
            problem = "The backup could not be saved, so nothing was changed. Free up some space on your iPhone, then import it again."
            return
        }
        data = new
        rebuild()
        if let open { setActive(open) } else { publish() } // Exercise names may have changed.
    }

    // MARK: Workout

    func start(_ s: Suggestion) { start(name: s.day.rawValue, exerciseIds: s.exerciseIds) }
    func start(_ r: Routine) { start(name: r.name, routineId: r.id, exerciseIds: r.exerciseIds, targetReps: r.targetReps) }
    func repeatWorkout(_ w: Workout) {
        let routine = data.routines.first { $0.id == w.routineId }
        start(name: w.name, routineId: w.routineId, exerciseIds: w.entries.map(\.exerciseId), targetReps: routine?.targetReps ?? [:])
    }

    func start(name: String, routineId: String? = nil, exerciseIds: [String] = [], targetReps: [String: Int] = [:]) {
        guard canSave() else { return }
        defer { showWorkout = true }
        guard active == nil else { return }
        summary = nil
        setActive(Planner.workout(name: name, routineId: routineId, exerciseIds: exerciseIds.filter { exerciseById[$0] != nil },
                                  targetReps: targetReps, index: index, increment: data.settings.increment))
        watch.openWatch(newWorkout: true)
        guard store != nil else { return } // Sample data has no store, and its screenshots should not show the prompt.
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
        publish()
    }

    func editActive(_ edit: (inout Workout) -> Void) {
        guard canSave(), var w = active else { return }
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
    func toggle(_ setId: String) -> Bool {
        guard canSave(), var w = active, let set = w.toggleSet(setId) else { return false }
        setChanged(set, in: w)
        return true
    }

    private func setChanged(_ set: WorkoutSet, in w: Workout) {
        setActive(w)
        if set.done && set.type != .warmup { startRest(data.settings.restSeconds) }
    }

    /// Runs a Live Activity button, then waits until it is saved and shown, because iOS may suspend the app right after.
    func perform(_ action: WorkoutAction) async {
        guard unlock() else { return }
        switch action {
        case .completeSet(let id):
            // A stale button can name a set that is already done. Leave that one alone.
            if let next = active?.nextSet, next.entry.sets[next.index].id == id { toggle(id) }
        case .logSet(let id, let weight, let reps):
            if var w = active, let set = w.completeNext(id, weight: weight, reps: reps) { setChanged(set, in: w) }
        case .skipRest: stopRest()
        }
        flush()
        await live.settled()
    }

    func finishWorkout() {
        guard canSave(), let w = active else { return }
        let now = Date()
        stopRest()
        var done = w.finished(at: now)
        done.heart = watch.log?.summary(start: w.startedAt, end: now, maxRate: maxHeartRate)
        // The open workout is only cleared once history is on the disk, so a full disk or a crash cannot lose it.
        var new = data
        new.workouts.append(done)
        guard store?.saveNow(new) ?? true else {
            problem = "This workout could not be saved, so it is still open. Free up some space on your iPhone, then finish it again."
            return
        }
        data = new
        rebuild()
        summary = index.stat(done.id)
        watch.finish(save: true)
        setActive(nil)
    }

    /// The Watch was out of reach when this workout was finished and has now sent the rest of its heart rate.
    private func addLateBeats(_ log: HeartLog) {
        guard let i = data.workouts.firstIndex(where: { $0.id == log.workoutId }), let end = data.workouts[i].finishedAt,
              let heart = log.summary(start: data.workouts[i].startedAt, end: end, maxRate: maxHeartRate) else { return }
        change { $0.workouts[i].heart = heart }
    }

    /// Turns off Apple Watch and Health. The workout itself stays open.
    func disconnectHealth() {
        health.disconnect()
        watch.turnOff()
        publish()
    }

    /// Replaces a saved workout with its edited copy, or adds one logged after the fact.
    func saveWorkout(_ w: Workout) {
        change { d in
            if let i = d.workouts.firstIndex(where: { $0.id == w.id }) { d.workouts[i] = w } else { d.workouts.append(w) }
        }
    }

    func discardWorkout() {
        stopRest()
        watch.finish(save: false)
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
        if rest != new { store?.save(rest: new) }
        rest = new
        if let new { watch.restStarted(at: new.start) } else { watch.restEnded() }
        restTask?.cancel()
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["rest"])
        if let new {
            let content = UNMutableNotificationContent()
            content.title = "Rest is over"
            content.body = "Time for your next set."
            content.sound = .default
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
        publish()
    }

    // MARK: Live Activity and Watch

    /// Brings the Lock Screen and the Watch up to date.
    private func publish() {
        // An open workout may be waiting in a file that cannot be read yet, so nothing is ended.
        guard store?.isLocked != true else { return }
        let state = liveState()
        live.sync(active, state: state)
        guard let w = active, let state else { return }
        watch.update(WatchState(workoutId: w.id, name: w.name, startedAt: w.startedAt, exercise: state.exercise, next: watchSet(w),
                                doneSets: state.doneSets, totalSets: state.totalSets,
                                restStart: state.restStart, restEnd: state.restEnd, maxRate: maxHeartRate))
    }

    private func watchSet(_ w: Workout) -> WatchSet? {
        w.nextSet.map { entry, i in
            let ex = exercise(entry.exerciseId)
            return WatchSet(set: entry.sets[i], exercise: ex, place: entry.place(of: i), step: ex.isCardio ? 0.1 : data.settings.increment)
        }
    }

    /// iOS limits how often a Live Activity may change, so heart rate updates it every ten seconds at most.
    private func showBeat() {
        guard watch.bpm == nil || Date().timeIntervalSince(lastBeatShown) >= 10 else { return }
        lastBeatShown = Date()
        live.sync(active, state: liveState())
    }

    private func liveState() -> WorkoutActivityAttributes.ContentState? {
        guard let w = active else { return nil }
        var next = "All sets done", setId: String?
        if let (entry, i) = w.nextSet {
            let s = entry.sets[i]
            next = entry.place(of: i)
            if (s.reps ?? 0) > 0 {
                next += "  ·  " + s.text(for: exercise(entry.exerciseId))
                setId = s.id
            }
        }
        let title = (w.nextSet?.entry ?? w.entries.last).map { exercise($0.exerciseId).name } ?? w.name
        return WorkoutActivityAttributes.ContentState(
            exercise: title, nextSet: next, doneSets: w.doneSets, totalSets: w.totalSets,
            volume: w.volume(cardio: cardioIds), restStart: rest?.start, restEnd: rest?.end, setId: setId, heartRate: watch.bpm)
    }
}
