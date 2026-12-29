import Foundation

/// What the Watch shows. The iPhone owns the workout and sends a new copy whenever it changes.
public struct WatchState: Codable, Hashable, Sendable {
    public var workoutId: String
    /// Goes up with every change, so an older copy that arrives late is ignored.
    public var version: Int
    public var name: String
    public var startedAt: Date
    public var exercise: String
    public var nextSet: String
    public var setId: String?
    public var doneSets: Int
    public var totalSets: Int
    public var restStart: Date?
    public var restEnd: Date?
    public var maxRate: Int

    public init(workoutId: String, version: Int = 0, name: String, startedAt: Date, exercise: String, nextSet: String, setId: String?,
                doneSets: Int, totalSets: Int, restStart: Date?, restEnd: Date?, maxRate: Int) {
        self.workoutId = workoutId; self.version = version; self.name = name; self.startedAt = startedAt
        self.exercise = exercise; self.nextSet = nextSet; self.setId = setId; self.doneSets = doneSets; self.totalSets = totalSets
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
    case completeSet(String)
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
