#if canImport(ActivityKit) && os(iOS)
import ActivityKit
import Foundation

/// Shared by the app, which updates it, and the widget extension, which draws it.
public struct WorkoutActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public var exercise: String
        public var nextSet: String
        public var doneSets: Int
        public var totalSets: Int
        public var volume: Double
        public var restStart: Date?
        public var restEnd: Date?
        /// The set a Done button would check off. Nil when there is none, or its reps are blank.
        public var setId: String?
        /// Beats per minute from an Apple Watch.
        public var heartRate: Int?

        public init(exercise: String, nextSet: String, doneSets: Int, totalSets: Int, volume: Double, restStart: Date?, restEnd: Date?, setId: String?, heartRate: Int? = nil) {
            self.exercise = exercise; self.nextSet = nextSet; self.doneSets = doneSets; self.totalSets = totalSets
            self.volume = volume; self.restStart = restStart; self.restEnd = restEnd; self.setId = setId; self.heartRate = heartRate
        }
    }

    public var workoutId: String
    public var name: String
    public var startedAt: Date

    public init(workoutId: String, name: String, startedAt: Date) {
        self.workoutId = workoutId; self.name = name; self.startedAt = startedAt
    }
}
#endif
