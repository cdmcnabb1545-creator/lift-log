import Foundation

/// The set to do next, with what the Watch needs to change its numbers.
public struct WatchSet: Codable, Hashable, Sendable {
    public var set: WorkoutSet
    public var exercise: Exercise
    /// "Set 1 of 3".
    public var place: String
    /// How much one click changes the weight.
    public var step: Double

    public init(set: WorkoutSet, exercise: Exercise, place: String, step: Double) {
        self.set = set; self.exercise = exercise; self.place = place; self.step = step
    }

    /// "Set 1 of 3  ·  185 lb × 5 reps". `edited` stands in for the planned numbers.
    public func line(_ edited: WorkoutSet? = nil) -> String {
        let s = edited ?? set
        return (s.reps ?? 0) > 0 ? "\(place)  ·  \(s.text(for: exercise))" : place
    }

    /// The numbers after turning the crown. Clicks count from the plan, so 187.5 keeps its half.
    public func edited(weightClicks: Int, repClicks: Int) -> WorkoutSet {
        var s = set
        if weightClicks != 0 {
            let w = min(max(((set.weight ?? 0) + Double(weightClicks) * step) * 100, 0), 9_999_900).rounded() / 100
            s.weight = w > 0 ? w : nil
        }
        if repClicks != 0 { s.reps = min(max((set.reps ?? 0) + repClicks, 1), 9999) }
        return s
    }
}

/// What the Watch shows. The iPhone owns the workout and sends a new copy whenever it changes.
public struct WatchState: Codable, Hashable, Sendable {
    public var workoutId: String
    /// Goes up with every change, so an older copy that arrives late is ignored.
    public var version: Int
    public var name: String
    public var startedAt: Date
    public var exercise: String
    /// Nil when every set is done.
    public var next: WatchSet?
    public var doneSets: Int
    public var totalSets: Int
    public var restStart: Date?
    public var restEnd: Date?
    public var maxRate: Int

    public init(workoutId: String, version: Int = 0, name: String, startedAt: Date, exercise: String, next: WatchSet?,
                doneSets: Int, totalSets: Int, restStart: Date?, restEnd: Date?, maxRate: Int) {
        self.workoutId = workoutId; self.version = version; self.name = name; self.startedAt = startedAt
        self.exercise = exercise; self.next = next; self.doneSets = doneSets; self.totalSets = totalSets
        self.restStart = restStart; self.restEnd = restEnd; self.maxRate = maxRate
    }

    /// Whether this should replace what the Watch is showing.
    public func replaces(_ old: WatchState?) -> Bool {
        guard let old, old.workoutId == workoutId else { return true }
        return version > old.version
    }
}

public enum PhoneMessage: Codable, Hashable, Sendable {
    case state(WatchState)
    /// Ends heart rate tracking for one workout. `save` also adds it to Apple Health.
    case finish(workoutId: String, save: Bool)
}

public enum WatchMessage: Codable, Hashable, Sendable {
    /// `workoutId` and `version` say what the Watch is showing, so the iPhone can tell when it missed something.
    case beats([HeartSample], calories: Double, workoutId: String?, version: Int)
    /// Carries the numbers shown on the Watch, which may have been changed there.
    case completeSet(String, weight: Double?, reps: Int)
    case skipRest
}

public enum WatchSync {
    /// Whether rest ended by running out, rather than by being skipped. The iPhone clears it at the same moment the Watch
    /// is about to tap the wrist, so without this the message could arrive first and cancel the tap.
    public static func ranOut(_ old: Date?, now: Date) -> Bool {
        guard let old else { return false }
        return old.timeIntervalSince(now) < 1.5
    }

    /// How the iPhone answers a heartbeat from the Watch. Nil when the Watch is already up to date.
    /// This is what repairs a workout that was finished, discarded or changed while the two were out of reach.
    public static func reply(showing id: String?, version: Int, current: WatchState?, isSaved: (String) -> Bool) -> PhoneMessage? {
        if let id, id != current?.workoutId { return .finish(workoutId: id, save: isSaved(id)) }
        guard let current else { return nil }
        return id == nil || version < current.version ? .state(current) : nil
    }

    /// Whether samples from the Watch belong to the open workout.
    public static func accepts(showing id: String?, current: WatchState?) -> Bool {
        current != nil && (id == nil || id == current?.workoutId)
    }
}
