import Foundation

public enum Muscle: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case chest = "Chest", upperChest = "Upper Chest"
    case frontDelts = "Front Delts", sideDelts = "Side Delts", rearDelts = "Rear Delts"
    case lats = "Lats", upperBack = "Upper Back", traps = "Traps", lowerBack = "Lower Back"
    case biceps = "Biceps", triceps = "Triceps", forearms = "Forearms"
    case abs = "Abs", obliques = "Obliques"
    case quads = "Quads", hamstrings = "Hamstrings", glutes = "Glutes", calves = "Calves"
    case adductors = "Inner Thighs", abductors = "Outer Hips"
    case cardio = "Cardio", other = "Other"

    public var id: String { rawValue }

    /// Muscles that appear on the body map and count toward weekly targets.
    public static let trainable: [Muscle] = allCases.filter { $0 != .cardio && $0 != .other }

    /// Reads a saved name, including the broader groups the web prototype used.
    public init(saved name: String) {
        switch name {
        case "Back": self = .lats
        case "Shoulders": self = .sideDelts
        case "Core": self = .abs
        case "Adductors": self = .adductors
        case "Abductors": self = .abductors
        default: self = Muscle(rawValue: name) ?? .other
        }
    }

    public var group: MuscleGroup {
        switch self {
        case .chest, .upperChest: .chest
        case .frontDelts, .sideDelts, .rearDelts: .shoulders
        case .lats, .upperBack, .traps, .lowerBack: .back
        case .biceps, .triceps, .forearms: .arms
        case .abs, .obliques: .core
        case .quads, .hamstrings, .glutes, .calves, .adductors, .abductors: .legs
        case .cardio: .cardio
        case .other: .other
        }
    }

    /// Hard sets per week to aim for. Small muscles also get work from compound lifts.
    public var weeklyTarget: Double {
        switch self {
        case .chest, .lats, .quads: 10
        case .sideDelts, .upperBack, .hamstrings, .glutes: 8
        case .upperChest, .frontDelts, .rearDelts, .biceps, .triceps, .abs, .calves: 6
        case .traps, .forearms, .lowerBack, .obliques, .adductors, .abductors: 4
        case .cardio, .other: 0
        }
    }
}

public enum MuscleGroup: String, CaseIterable, Sendable, Identifiable {
    case chest = "Chest", back = "Back", shoulders = "Shoulders", arms = "Arms", core = "Core", legs = "Legs", cardio = "Cardio", other = "Other"
    public var id: String { rawValue }
}

public enum Equipment: String, Codable, CaseIterable, Sendable, Identifiable {
    case barbell = "Barbell", dumbbell = "Dumbbell", cable = "Cable", machine = "Machine"
    case bodyweight = "Bodyweight", none = "None"
    public var id: String { rawValue }
}

public struct Exercise: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var muscle: Muscle
    public var secondary: [Muscle]
    public var equipment: Equipment
    public var builtin: Bool
    /// Hidden from the library, but kept because saved workouts still need its name and muscle.
    public var deleted = false

    public init(id: String = UUID().uuidString, name: String, muscle: Muscle, secondary: [Muscle] = [],
                equipment: Equipment = .none, builtin: Bool = false) {
        self.id = id; self.name = name; self.muscle = muscle; self.secondary = secondary
        self.equipment = equipment; self.builtin = builtin
    }

    enum CodingKeys: String, CodingKey { case id, name, muscle, secondary, equipment, builtin, deleted }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        muscle = Muscle(saved: (try? c.decode(String.self, forKey: .muscle)) ?? "")
        secondary = ((try? c.decode([String].self, forKey: .secondary)) ?? []).map(Muscle.init(saved:)).filter { $0 != .other }
        equipment = Equipment(rawValue: (try? c.decode(String.self, forKey: .equipment)) ?? "") ?? .none
        builtin = (try? c.decode(Bool.self, forKey: .builtin)) ?? false
        deleted = (try? c.decode(Bool.self, forKey: .deleted)) ?? false
    }

    public var isCardio: Bool { muscle == .cardio }
    /// Column headings on the set table.
    public var weightLabel: String { isCardio ? "Miles" : "lb" }
    public var repsLabel: String { isCardio ? "Min" : id == "plank" ? "Sec" : "Reps" }
}

public enum SetType: String, Codable, CaseIterable, Sendable {
    case normal, warmup, drop, failure
    public var next: SetType { Self.allCases[(Self.allCases.firstIndex(of: self)! + 1) % Self.allCases.count] }
    public var title: String {
        switch self { case .normal: "Set"; case .warmup: "Warm-up"; case .drop: "Drop set"; case .failure: "To failure" }
    }
    public var badge: String? {
        switch self { case .normal: nil; case .warmup: "W"; case .drop: "D"; case .failure: "F" }
    }
}

public struct WorkoutSet: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var type: SetType
    /// Pounds. For cardio this holds miles.
    public var weight: Double?
    /// Repetitions. For cardio this holds minutes.
    public var reps: Int?
    public var rpe: Double?
    public var done: Bool

    public init(id: String = UUID().uuidString, type: SetType = .normal, weight: Double? = nil, reps: Int? = nil,
                rpe: Double? = nil, done: Bool = false) {
        self.id = id; self.type = type; self.weight = weight; self.reps = reps; self.rpe = rpe; self.done = done
    }

    enum CodingKeys: String, CodingKey { case id, type, weight, reps, rpe, done }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        type = SetType(rawValue: (try? c.decode(String.self, forKey: .type)) ?? "") ?? .normal
        weight = c.looseDouble(.weight)
        reps = c.looseDouble(.reps).flatMap { Int(exactly: $0.rounded()) }
        rpe = c.looseDouble(.rpe)
        done = (try? c.decode(Bool.self, forKey: .done)) ?? false
    }

    public var isWorking: Bool { done && type != .warmup && (reps ?? 0) > 0 }
    public var volume: Double { (weight ?? 0) * Double(reps ?? 0) }
    /// "185 lb × 5 reps", or "8 reps" with no weight.
    public func text(for exercise: Exercise) -> String {
        let label = exercise.repsLabel.lowercased()
        let count = "\(reps ?? 0) \(reps == 1 && label == "reps" ? "rep" : label)"
        guard let weight, weight > 0 else { return count }
        return "\(Format.number(weight)) \(exercise.weightLabel.lowercased()) × \(count)"
    }
    /// "185×5", or "8" with no weight.
    public var shortText: String {
        guard let weight, weight > 0 else { return "\(reps ?? 0)" }
        return "\(Format.number(weight))×\(reps ?? 0)"
    }
    public var e1rm: Double { Strength.e1rm(weight: weight ?? 0, reps: reps ?? 0) }
}

public struct Entry: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var exerciseId: String
    public var sets: [WorkoutSet]
    public var notes: String

    public init(id: String = UUID().uuidString, exerciseId: String, sets: [WorkoutSet], notes: String = "") {
        self.id = id; self.exerciseId = exerciseId; self.sets = sets; self.notes = notes
    }

    enum CodingKeys: String, CodingKey { case id, exerciseId, sets, notes }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        exerciseId = try c.decode(String.self, forKey: .exerciseId)
        sets = try c.decodeIfPresent([WorkoutSet].self, forKey: .sets) ?? []
        notes = (try? c.decode(String.self, forKey: .notes)) ?? ""
    }

    public var isComplete: Bool { !sets.isEmpty && sets.allSatisfy(\.done) }
    /// "Set 1 of 3" or "Warm-up 2 of 2", counted apart like the numbers in the set list.
    public func place(of index: Int) -> String {
        guard sets.indices.contains(index) else { return "" }
        let warmup = sets[index].type == .warmup
        let same = sets.indices.filter { (sets[$0].type == .warmup) == warmup }
        return "\(warmup ? "Warm-up" : "Set") \(same.count { $0 <= index }) of \(same.count)"
    }
}

public struct Workout: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var routineId: String?
    public var startedAt: Date
    public var finishedAt: Date?
    public var entries: [Entry]
    /// From an Apple Watch. Nil when none was worn.
    public var heart: HeartSummary?

    public init(id: String = UUID().uuidString, name: String, routineId: String? = nil, startedAt: Date = Date(),
                finishedAt: Date? = nil, entries: [Entry] = [], heart: HeartSummary? = nil) {
        self.id = id; self.name = name; self.routineId = routineId
        self.startedAt = startedAt; self.finishedAt = finishedAt; self.entries = entries; self.heart = heart
    }

    public var totalSets: Int { entries.reduce(0) { $0 + $1.sets.count } }
    public var doneSets: Int { entries.reduce(0) { $0 + $1.sets.count(where: \.done) } }
    /// Whole minutes. A finished workout with a working set counts as at least one.
    public var minutes: Int {
        guard let finishedAt else { return 0 }
        let least = entries.contains { $0.sets.contains(where: \.isWorking) } ? 1 : 0
        return max(least, Int((finishedAt.timeIntervalSince(startedAt) / 60).rounded()))
    }
    /// First exercise with a set still to do.
    public var currentEntry: Entry? { entries.first { !$0.isComplete } }
    /// The next set to do, and its place in its exercise.
    public var nextSet: (entry: Entry, index: Int)? {
        for e in entries { if let i = e.sets.firstIndex(where: { !$0.done }) { return (e, i) } }
        return nil
    }

    /// Checks off the next set with these numbers. Nil if it is no longer the next one, so a late message changes nothing.
    public mutating func completeNext(_ id: String, weight: Double?, reps: Int) -> WorkoutSet? {
        guard reps > 0, let e = entries.firstIndex(where: { !$0.isComplete && !$0.sets.isEmpty }),
              let i = entries[e].sets.firstIndex(where: { !$0.done }), entries[e].sets[i].id == id else { return nil }
        entries[e].sets[i].weight = weight.map { min(max($0, 0), 99_999) }
        entries[e].sets[i].reps = min(reps, 9999)
        return toggleSet(id)
    }

    /// Checks a set off, or back on, and carries its numbers to the next blank set.
    /// Returns the set as it now is, or nil if nothing changed because it is gone or has no reps.
    public mutating func toggleSet(_ id: String) -> WorkoutSet? {
        for e in entries.indices {
            guard let i = entries[e].sets.firstIndex(where: { $0.id == id }) else { continue }
            let set = entries[e].sets[i]
            if !set.done && (set.reps ?? 0) <= 0 { return nil }
            entries[e].sets[i].done.toggle()
            if !set.done, i + 1 < entries[e].sets.count, !entries[e].sets[i + 1].done {
                if entries[e].sets[i + 1].weight == nil { entries[e].sets[i + 1].weight = set.weight }
                if entries[e].sets[i + 1].reps == nil { entries[e].sets[i + 1].reps = set.reps }
            }
            return entries[e].sets[i]
        }
        return nil
    }

    /// This edited copy, ready to replace `original`: only sets with reps, all checked off, and no empty exercises.
    /// The exact length is kept unless the minutes were changed.
    public func corrected(from original: Workout, minutes: Int) -> Workout {
        var w = self
        w.name = name.trimmingCharacters(in: .whitespaces)
        w.entries = entries.compactMap { e in
            var e = e
            e.sets = e.sets.filter { ($0.reps ?? 0) > 0 }.map { var s = $0; s.done = true; return s }
            return e.sets.isEmpty ? nil : e
        }
        let exact = original.finishedAt.map { $0.timeIntervalSince(original.startedAt) }
        let length = minutes == original.minutes ? exact ?? 0 : Double(min(max(minutes, 0), 1440)) * 60
        w.finishedAt = startedAt.addingTimeInterval(length)
        return w
    }

    /// Working-set weight times reps. Cardio is left out because its "weight" is miles.
    public func volume(cardio: Set<String>) -> Double {
        entries.reduce(0) { total, e in
            cardio.contains(e.exerciseId) ? total : total + e.sets.reduce(0) { $1.isWorking ? $0 + $1.volume : $0 }
        }
    }

    /// The version to save: only checked-off sets, and no empty exercises.
    public func finished(at date: Date) -> Workout {
        var w = self
        w.entries = entries.compactMap { e in
            var e = e
            e.sets = e.sets.filter(\.done)
            return e.sets.isEmpty ? nil : e
        }
        w.finishedAt = max(date, startedAt)
        return w
    }
}

public struct Routine: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var exerciseIds: [String]
    public var targetReps: [String: Int]

    public init(id: String = UUID().uuidString, name: String, exerciseIds: [String] = [], targetReps: [String: Int] = [:]) {
        self.id = id; self.name = name; self.exerciseIds = exerciseIds; self.targetReps = targetReps
    }
    enum CodingKeys: String, CodingKey { case id, name, exerciseIds, targetReps }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        exerciseIds = try c.decodeIfPresent([String].self, forKey: .exerciseIds) ?? []
        targetReps = (try? c.decode([String: Int].self, forKey: .targetReps)) ?? [:]
    }
}

public struct BodyEntry: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    /// Local calendar day, yyyy-MM-dd.
    public var date: String
    public var weight: Double
    public var bodyFat: Double?
    /// Muscle mass in pounds.
    public var muscle: Double?

    public init(id: String = UUID().uuidString, date: String, weight: Double, bodyFat: Double? = nil, muscle: Double? = nil) {
        self.id = id; self.date = date; self.weight = weight; self.bodyFat = bodyFat; self.muscle = muscle
    }
    enum CodingKeys: String, CodingKey { case id, date, weight, bodyFat, muscle }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        date = try c.decode(String.self, forKey: .date)
        guard let w = c.looseDouble(.weight) else {
            throw DecodingError.dataCorruptedError(forKey: .weight, in: c, debugDescription: "Bad weight")
        }
        weight = w
        bodyFat = c.looseDouble(.bodyFat)
        muscle = c.looseDouble(.muscle)
    }
}

public enum ActivityLevel: String, Codable, CaseIterable, Sendable, Identifiable {
    case sedentary, light, moderate, active, veryActive
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .sedentary: "Mostly sitting"
        case .light: "Lightly active"
        case .moderate: "Moderately active"
        case .active: "Active"
        case .veryActive: "Very active"
        }
    }
    public var multiplier: Double {
        switch self { case .sedentary: 1.2; case .light: 1.375; case .moderate: 1.55; case .active: 1.725; case .veryActive: 1.9 }
    }
}

public struct Settings: Codable, Hashable, Sendable {
    public var restSeconds = 120
    public var increment = 5.0
    public var bar = 45.0
    public var weeklyGoal = 4
    public var split = Split.pushPullLegs
    public var heightInches: Double?
    public var activity = ActivityLevel.moderate
    /// Set by hand. Nil estimates it from age.
    public var maxHeartRate: Int?

    public init() {}
    enum CodingKeys: String, CodingKey { case restSeconds, increment, bar, weeklyGoal, split, heightInches, activity, maxHeartRate }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Clamped because imported files can hold anything.
        restSeconds = Int(min(max(c.looseDouble(.restSeconds) ?? 120, 15), 900))
        increment = min(max(c.looseDouble(.increment) ?? 5, 0.5), 50)
        bar = min(max(c.looseDouble(.bar) ?? 45, 0), 100)
        weeklyGoal = Int(min(max(c.looseDouble(.weeklyGoal) ?? 4, 1), 14))
        split = (try? c.decode(Split.self, forKey: .split)) ?? .pushPullLegs
        heightInches = c.looseDouble(.heightInches).flatMap { (36...96).contains($0) ? $0 : nil }
        activity = (try? c.decode(ActivityLevel.self, forKey: .activity)) ?? .moderate
        maxHeartRate = c.looseDouble(.maxHeartRate).flatMap { (120...230).contains($0) ? Int($0) : nil }
    }
}

extension KeyedDecodingContainer {
    /// The web prototype stores blank numbers as "" and sometimes numbers as text.
    func looseDouble(_ key: Key) -> Double? {
        if let d = try? decode(Double.self, forKey: key) { return d.isFinite ? d : nil }
        if let s = try? decode(String.self, forKey: key), let d = Double(s), d.isFinite { return d }
        return nil
    }
}
