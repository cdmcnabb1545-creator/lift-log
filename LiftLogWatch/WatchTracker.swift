import Foundation
import HealthKit
import LiftLogCore
import WatchKit

/// Runs the workout session that reads heart rate, and passes messages to and from the iPhone.
/// The iPhone owns the workout. This only shows it and asks for changes.
@MainActor @Observable
final class WatchTracker: NSObject {
    static let shared = WatchTracker()

    private(set) var state: WatchState?
    private(set) var bpm: Int?
    private(set) var calories = 0.0
    private(set) var running = false
    private(set) var starting = false
    /// The set waiting for the iPhone to confirm it.
    private(set) var pendingSet: String?
    var problem: String?
    /// Numbers changed on the Watch for the next set, until it is checked off.
    var draft: WorkoutSet?
    var editing = false

    @ObservationIgnored private let health = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    /// Heartbeats the iPhone has not received yet.
    @ObservationIgnored private var outbox: [HeartSample] = []
    @ObservationIgnored private var sending = false
    @ObservationIgnored private var saveOnEnd = true
    /// Saving the last session. A new one waits for it.
    @ObservationIgnored private var ending = false
    /// Told to finish, and sending the last heartbeats first.
    @ObservationIgnored private var finishing = false
    @ObservationIgnored private var restTask: Task<Void, Never>?
    @ObservationIgnored private var quiet: Task<Void, Never>?
    @ObservationIgnored private var lastMirror = Date.distantPast
    /// Kept across a restart of this app, so the iPhone can still say that the workout is over.
    @ObservationIgnored private var lastWorkoutId: String? {
        get { UserDefaults.standard.string(forKey: "workoutId") }
        set { UserDefaults.standard.set(newValue, forKey: "workoutId") }
    }

    nonisolated static var configuration: HKWorkoutConfiguration {
        let c = HKWorkoutConfiguration()
        c.activityType = .traditionalStrengthTraining
        c.locationType = .indoor
        return c
    }

    // MARK: Session

    func start(_ configuration: HKWorkoutConfiguration = WatchTracker.configuration) async {
        while ending { try? await Task.sleep(for: .milliseconds(200)) }
        if let session {
            // Already tracking, so the iPhone only lost the connection.
            try? await session.startMirroringToCompanionDevice()
            await sendBeats()
            return
        }
        guard !starting else { return }
        starting = true
        defer { starting = false }
        do {
            let share: Set<HKSampleType> = [.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
            let read: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
            try await health.requestAuthorization(toShare: share, read: read)
            let session = try HKWorkoutSession(healthStore: health, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: configuration)
            adopt(session, builder)
            lastWorkoutId = nil // From an earlier session that never got to close.
            let now = Date()
            session.startActivity(with: now)
            try await builder.beginCollection(at: now)
            try? await session.startMirroringToCompanionDevice()
            await sendBeats()
        } catch {
            problem = "Heart rate could not start. \(error.localizedDescription)"
            session?.end()
            builder?.discardWorkout()
            reset()
        }
    }

    func recover() async {
        guard session == nil, let old = try? await health.recoverActiveWorkoutSession() else { return }
        let builder = old.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: old.workoutConfiguration)
        adopt(old, builder)
        try? await old.startMirroringToCompanionDevice()
        await sendBeats()
    }

    private func adopt(_ session: HKWorkoutSession, _ builder: HKLiveWorkoutBuilder) {
        self.session = session; self.builder = builder
        session.delegate = self
        builder.delegate = self
        saveOnEnd = true
        running = true
    }

    /// Stops heart rate. The iPhone keeps its workout open.
    func end(save: Bool) {
        saveOnEnd = save
        guard let session else { return reset() }
        session.stopActivity(with: Date())
    }

    /// Ends a workout the iPhone has finished. Heartbeats kept while it was out of reach go first, because ending clears them.
    /// If it is lost again on the way, this waits: the next heartbeat that gets through brings the same answer.
    private func finish(save: Bool) async {
        guard !finishing, let mine = session else { return }
        finishing = true
        while save, !outbox.isEmpty {
            while sending, session === mine { try? await Task.sleep(for: .milliseconds(50)) }
            guard session === mine else { return } // Stopped on the Watch meanwhile, and maybe started again.
            let left = outbox.count
            await sendBeats()
            guard session === mine else { return }
            if !outbox.isEmpty, outbox.count >= left { finishing = false; return }
        }
        end(save: save)
    }

    /// The old session can report that it ended after a new one has begun, so it says which one it was.
    private func stopped(_ old: HKWorkoutSession, at date: Date) async {
        guard let session, session === old, let builder, !ending else { return }
        ending = true
        defer { ending = false }
        do {
            try await builder.endCollection(at: date)
            if saveOnEnd { _ = try await builder.finishWorkout() } else { builder.discardWorkout() }
        } catch {
            if saveOnEnd { problem = "This workout could not be saved to Apple Health." }
        }
        session.end()
        reset()
    }

    private func reset() {
        session = nil; builder = nil; running = false
        state = nil; bpm = nil; calories = 0; outbox = []; pendingSet = nil; draft = nil; editing = false
        lastWorkoutId = nil; finishing = false
        restTask?.cancel(); quiet?.cancel()
    }

    // MARK: Messages

    private func beat(_ sample: HeartSample?, calories total: Double?, from source: HKLiveWorkoutBuilder) async {
        guard source === builder else { return }
        if let total { calories = total }
        if var sample {
            sample.calories = calories
            bpm = sample.bpm
            // An old number is worse than none, such as after the Watch slips off the wrist.
            quiet?.cancel()
            quiet = Task {
                try? await Task.sleep(for: .seconds(60))
                if !Task.isCancelled { bpm = nil }
            }
            outbox.append(sample)
            // About five hours of beats, in case the iPhone was left behind.
            if outbox.count > 4000 { outbox.removeFirst(outbox.count - 4000) }
        }
        await sendBeats()
    }

    private func sendBeats() async {
        guard let session, !sending, !ending else { return }
        sending = true
        defer { sending = false }
        // Small enough for one message, so a long gap is caught up over several beats.
        let batch = Array(outbox.prefix(500))
        let message = WatchMessage.beats(batch, calories: calories, workoutId: state?.workoutId ?? lastWorkoutId, version: state?.version ?? 0)
        do {
            try await session.sendToRemoteWorkoutSession(data: JSONEncoder().encode(message))
            let sent = Set(batch)
            outbox.removeAll { sent.contains($0) }
        } catch {
            // Kept in the outbox for the next beat. The iPhone may be back in reach, so ask it to listen again now and then.
            guard Date().timeIntervalSince(lastMirror) > 20 else { return }
            lastMirror = Date()
            try? await session.startMirroringToCompanionDevice()
        }
    }

    /// The next set as it will be logged.
    var nextSet: WorkoutSet? { draft ?? state?.next?.set }

    func completeSet() {
        guard let set = nextSet, pendingSet == nil else { return }
        guard let reps = set.reps, reps > 0 else { editing = true; return }
        pendingSet = set.id
        ask(.completeSet(set.id, weight: set.weight, reps: reps), set: set.id)
    }

    func skipRest() { ask(.skipRest) }

    private func ask(_ message: WatchMessage, set: String? = nil) {
        guard let session else { return failed() }
        Task {
            do {
                try await session.sendToRemoteWorkoutSession(data: JSONEncoder().encode(message))
                // The answer is a new state. Without one, let the person try again.
                try? await Task.sleep(for: .seconds(4))
                if pendingSet == set { pendingSet = nil }
            } catch { failed() }
        }
    }

    private func failed() {
        pendingSet = nil
        WKInterfaceDevice.current().play(.failure)
        problem = "Your iPhone is out of reach. Bring it closer and try again."
    }

    private func receive(_ message: PhoneMessage) {
        switch message {
        case .finish(let id, let save):
            // A late message about an earlier workout must not end this one.
            if state == nil || state?.workoutId == id { Task { await finish(save: save) } }
        case .state(let new):
            // This session belongs to another workout. The iPhone answers the heartbeat by closing it, then opens a new one.
            if let mine = state?.workoutId ?? lastWorkoutId, mine != new.workoutId {
                Task { await sendBeats() }
                return
            }
            guard new.replaces(state) else { return }
            if let old = state, new.doneSets > old.doneSets { WKInterfaceDevice.current().play(.success) }
            if new.next?.set.id != pendingSet || new.doneSets != state?.doneSets { pendingSet = nil }
            // The iPhone moved on or changed the numbers itself.
            if new.next?.set != state?.next?.set { draft = nil; editing = false }
            let oldEnd = state?.restEnd
            state = new
            lastWorkoutId = new.workoutId
            if new.restEnd != oldEnd, new.restEnd != nil || !WatchSync.ranOut(oldEnd, now: Date()) { scheduleRestTap(new.restEnd) }
        }
    }

    /// Taps the wrist when rest runs out. The session keeps the app running, so this works with the screen off.
    private func scheduleRestTap(_ end: Date?) {
        restTask?.cancel()
        guard let end, end > Date() else { return }
        restTask = Task {
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            WKInterfaceDevice.current().play(.notification)
        }
    }

    /// Sample content for screenshots.
    func demo() {
        let now = Date()
        state = WatchState(workoutId: "demo", version: 1, name: "Push", startedAt: now.addingTimeInterval(-1264), exercise: "Bench Press",
                           next: WatchSet(set: WorkoutSet(id: "s", weight: 185, reps: 5),
                                          exercise: Exercise(id: "bench", name: "Bench Press", muscle: .chest), place: "Set 3 of 4", step: 5),
                           doneSets: 5, totalSets: 18,
                           restStart: now.addingTimeInterval(-35), restEnd: now.addingTimeInterval(85), maxRate: 190)
        bpm = 142; calories = 212; running = true
        editing = ProcessInfo.processInfo.arguments.contains("-edit")
    }
}

extension WatchTracker: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ session: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .stopped || toState == .ended else { return }
        Task { @MainActor in await self.stopped(session, at: date) }
    }

    nonisolated func workoutSession(_ session: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in await self.stopped(session, at: Date()) }
    }

    nonisolated func workoutSession(_ session: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: Error?) {
        // Try to get the iPhone back. Beats wait in the outbox meanwhile.
        Task { try? await session.startMirroringToCompanionDevice() }
    }

    nonisolated func workoutSession(_ session: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        let messages = data.compactMap { try? JSONDecoder().decode(PhoneMessage.self, from: $0) }
        Task { @MainActor in messages.forEach { self.receive($0) } }
    }
}

extension WatchTracker: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        var sample: HeartSample?, total: Double?
        let heart = HKQuantityType(.heartRate), energy = HKQuantityType(.activeEnergyBurned)
        if collectedTypes.contains(heart), let s = workoutBuilder.statistics(for: heart), let q = s.mostRecentQuantity() {
            sample = HeartSample(date: s.mostRecentQuantityDateInterval()?.end ?? Date(),
                                 bpm: Int(q.doubleValue(for: .count().unitDivided(by: .minute())).rounded()))
        }
        if collectedTypes.contains(energy) { total = workoutBuilder.statistics(for: energy)?.sumQuantity()?.doubleValue(for: .kilocalorie()) }
        guard sample != nil || total != nil else { return }
        Task { @MainActor [sample, total] in await self.beat(sample, calories: total, from: workoutBuilder) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
