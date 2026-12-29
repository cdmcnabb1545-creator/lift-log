import Foundation
import HealthKit
import LiftLogCore

/// Heart rate from the Lift Log app on an Apple Watch. The Watch runs the workout session and iOS mirrors it here,
/// which also wakes this app when it is in the background.
@MainActor @Observable
final class WatchLink: NSObject {
    private(set) var bpm: Int?
    private(set) var calories = 0.0
    private(set) var connected = false
    /// True while a workout is open and the Watch has been asked to start.
    private(set) var waiting = false

    /// Set by AppModel.
    @ObservationIgnored var onAction: ((WorkoutAction) async -> Void)?
    @ObservationIgnored var onBeat: (() -> Void)?
    /// More heart rate for the workout that was just finished.
    @ObservationIgnored var onLateBeats: ((HeartLog) -> Void)?
    @ObservationIgnored var isSaved: ((String) -> Bool)?
    /// Opens the saved files if they were locked at launch. False while they still are.
    @ObservationIgnored var isReady: (() -> Bool)?

    @ObservationIgnored private(set) var log: HeartLog?
    /// The last finished workout's beats, until the Watch has sent everything it kept while out of reach.
    @ObservationIgnored private var finished: HeartLog?
    @ObservationIgnored private let health = HKHealthStore()
    @ObservationIgnored private let store: FileStore?
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var state: WatchState?
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var quiet: Task<Void, Never>?
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private var lastAsked = Date.distantPast
    /// The person stopped heart rate on the Watch, so it is not started again unless they ask.
    @ObservationIgnored private var stoppedOnWatch = false
    /// Heartbeats that came in before the saved files could be read. The Watch does not send them twice.
    @ObservationIgnored private var early: [HeartSample] = []
    /// A new workout began while the Watch was still closing the last one.
    @ObservationIgnored private var reopen = false

    /// Used when the saved files could only be read after launch.
    func restore(_ saved: HeartLog?, finished: HeartLog?) {
        log = saved
        self.finished = finished
        calories = saved?.calories ?? 0
    }

    init(store: FileStore?, log: HeartLog? = nil, finished: HeartLog? = nil) {
        self.store = store
        self.log = log
        self.finished = finished
        calories = log?.calories ?? 0
        super.init()
        guard store != nil, HKHealthStore.isHealthDataAvailable() else { return }
        // iOS can start the app just for this, so it has to be set at launch.
        health.workoutSessionMirroringStartHandler = { [weak self] session in
            session.delegate = self
            Task { @MainActor in self?.adopt(session) }
        }
    }

    private var enabled: Bool { store != nil && HealthAccess.isOn }

    // MARK: Workout

    /// Shows this workout on the Watch, opening the app there if needed.
    func update(_ new: WatchState) {
        var new = new
        if log?.workoutId != new.workoutId {
            log = HeartLog(workoutId: new.workoutId)
            bpm = nil; calories = 0
        }
        new.version = state?.version ?? 0
        guard new != state else { return }
        // Counts from the clock so it still goes up after the app is closed and reopened.
        new.version = max((state?.version ?? 0) + 1, Int(Date().timeIntervalSince1970 * 10))
        state = new
        send(.state(new))
    }

    /// Picks heart rate up again if the Watch was in use for this workout and only lost touch.
    func reconnect() {
        if !stoppedOnWatch, log?.samples.isEmpty == false { openWatch() }
    }

    /// Opens the Watch app if it is not already sending.
    func openWatch(newWorkout: Bool = false) {
        stoppedOnWatch = false
        if newWorkout { reopen = session != nil; lastAsked = .distantPast }
        guard enabled, state != nil, session == nil, Date().timeIntervalSince(lastAsked) > 5 else { return }
        lastAsked = Date()
        waiting = true
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        Task {
            do { try await health.startWatchApp(toHandle: config) } catch { waiting = false; return }
            // Offers the button again if the Watch never answers.
            try? await Task.sleep(for: .seconds(25))
            waiting = false
        }
    }

    func restStarted(at date: Date) { log?.restStarted(at: date) }
    func restEnded() { log?.restEnded(at: Date()) }

    /// Ends tracking. If the Watch is out of reach, it is told the next time it sends a heartbeat.
    func finish(save: Bool) {
        if let id = state?.workoutId { send(.finish(workoutId: id, save: save && enabled)) }
        if save, enabled, session != nil || log?.samples.isEmpty == false { keep(log) }
        state = nil; log = nil; bpm = nil; calories = 0; waiting = false
        store?.save(heart: nil)
    }

    /// Stops reading heart rate and leaves the workout open. If the Watch is out of reach, its next heartbeat gets the same answer.
    func turnOff() {
        if let id = state?.workoutId { send(.finish(workoutId: id, save: false)) }
        bpm = nil; waiting = false; reopen = false; stoppedOnWatch = true
        keep(nil)
    }

    private func keep(_ log: HeartLog?) {
        finished = log
        store?.save(lateHeart: log)
    }

    func saveLog() {
        guard let log else { return }
        lastSave = Date()
        store?.save(heart: log)
    }

    // MARK: Messages

    private func adopt(_ new: HKWorkoutSession) {
        session = new
        new.delegate = self
        connected = true; waiting = false
        if let state { send(.state(state)) }
    }

    private func drop(_ old: HKWorkoutSession, ended: Bool) {
        guard session === old else { return }
        session = nil; connected = false; bpm = nil
        if ended, let id = finished?.workoutId {
            // The Watch sends all it has before it ends, and the last of it may still be on its way in.
            Task {
                try? await Task.sleep(for: .seconds(10))
                if finished?.workoutId == id { keep(nil) }
            }
        }
        if reopen { openWatch(newWorkout: true) } else if ended, state != nil { stoppedOnWatch = true }
    }

    /// Sends one at a time and in order. A lost message is repaired by the reply to the next heartbeat.
    private func send(_ message: PhoneMessage) {
        guard let session, let data = try? JSONEncoder().encode(message) else { return }
        let previous = sending
        sending = Task {
            await previous?.value
            try? await session.sendToRemoteWorkoutSession(data: data)
        }
    }

    func receive(_ message: WatchMessage) async {
        // Until the saved files are readable, an open workout looks like none, and the Watch would be told to stop.
        guard isReady?() ?? true else {
            if case .beats(let samples, _, _, _) = message { early = Array((early + samples).suffix(4000)) }
            return
        }
        switch message {
        case .completeSet(let id, let weight, let reps): await onAction?(.logSet(id, weight: weight, reps: reps))
        case .skipRest: await onAction?(.skipRest)
        case .beats(let samples, let total, let id, let version):
            guard enabled else {
                early = []
                send(.finish(workoutId: id ?? state?.workoutId ?? "", save: false))
                return
            }
            if let id, id == finished?.workoutId, id != state?.workoutId, var late = finished {
                // Not the total: the Watch kept counting after the workout was finished. Each beat has its own count.
                late.add(early + samples)
                if late != finished { keep(late); onLateBeats?(late) }
            } else if WatchSync.accepts(showing: id, current: state) {
                if id != nil { reopen = false } // The Watch moved on to this workout by itself.
                log?.add(early + samples, calories: total)
                calories = log?.calories ?? 0
                if let last = log?.samples.last, last.date.timeIntervalSinceNow > -30 {
                    bpm = last.bpm
                    onBeat?()
                    forgetWhenQuiet()
                }
                if Date().timeIntervalSince(lastSave) > 15 { saveLog() }
            }
            early = [] // Never carried over to a later workout.
            if let reply = WatchSync.reply(showing: id, version: version, current: state, isSaved: { isSaved?($0) ?? false }) {
                // The Watch is still on an earlier workout. Once that has ended, it is opened again for this one.
                if case .finish = reply, state != nil, !stoppedOnWatch { reopen = true }
                send(reply)
            }
        }
    }

    /// An old number is worse than none, so it goes away when the Watch stops sending.
    private func forgetWhenQuiet() {
        quiet?.cancel()
        quiet = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            self?.bpm = nil
            self?.onBeat?()
        }
    }

    /// A made-up heart rate for screenshots.
    func demo() {
        connected = true
        calories = 212
        let base = 1200
        bpm = SampleData.bpm(second: base)
        quiet = Task { [weak self] in
            for t in stride(from: base, to: base + 3600, by: 2) {
                self?.bpm = SampleData.bpm(second: t)
                try? await Task.sleep(for: .seconds(2))
                if Task.isCancelled { return }
            }
        }
    }
}

extension WatchLink: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ session: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended || toState == .stopped else { return }
        Task { @MainActor in self.drop(session, ended: true) }
    }

    nonisolated func workoutSession(_ session: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.drop(session, ended: false) }
    }

    nonisolated func workoutSession(_ session: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: Error?) {
        Task { @MainActor in self.drop(session, ended: false) }
    }

    nonisolated func workoutSession(_ session: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        let messages = data.compactMap { try? JSONDecoder().decode(WatchMessage.self, from: $0) }
        Task { @MainActor in
            for m in messages { await self.receive(m) }
        }
    }
}
