import Foundation

public enum Split: String, Codable, CaseIterable, Sendable, Identifiable {
    case pushPullLegs, upperLower, fullBody, bodyPart
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .pushPullLegs: "Push / Pull / Legs"
        case .upperLower: "Upper / Lower"
        case .fullBody: "Full Body"
        case .bodyPart: "Body Part"
        }
    }
    public var days: [SplitDay] {
        switch self {
        case .pushPullLegs: [.push, .pull, .legs]
        case .upperLower: [.upper, .lower]
        case .fullBody: [.full]
        case .bodyPart: [.chest, .back, .legs, .shoulders, .arms]
        }
    }
}

public enum SplitDay: String, Codable, CaseIterable, Sendable, Identifiable {
    case push = "Push", pull = "Pull", legs = "Legs", upper = "Upper", lower = "Lower", full = "Full Body"
    case chest = "Chest", back = "Back", shoulders = "Shoulders", arms = "Arms"
    public var id: String { rawValue }
    /// Most important first.
    public var muscles: [Muscle] {
        switch self {
        case .push: [.chest, .frontDelts, .triceps, .sideDelts, .upperChest]
        case .pull: [.lats, .upperBack, .biceps, .rearDelts, .traps]
        case .legs, .lower: [.quads, .hamstrings, .glutes, .calves, .abs, .adductors, .abductors]
        case .upper: [.chest, .lats, .upperBack, .sideDelts, .biceps, .triceps, .upperChest, .rearDelts]
        case .full: [.quads, .chest, .lats, .hamstrings, .sideDelts, .upperBack, .abs]
        case .chest: [.chest, .upperChest, .triceps]
        case .back: [.lats, .upperBack, .traps, .lowerBack, .biceps]
        case .shoulders: [.sideDelts, .frontDelts, .rearDelts, .traps]
        case .arms: [.biceps, .triceps, .forearms]
        }
    }
}

public struct Suggestion: Hashable, Sendable {
    public let day: SplitDay
    public let exerciseIds: [String]
    /// The one exercise here the user has never logged, once they have some history.
    public let newExerciseId: String?
    /// Muscles in this workout that are behind their weekly target.
    public let behind: [Muscle]
    public let reason: String
}

public enum Suggester {
    /// Ranks every day of the split by how rested and how far behind its muscles are, then fills the best one.
    public static func suggest(split: Split, exercises: [Exercise], index: TrainingIndex, now: Date = Date()) -> Suggestion {
        rank(split: split, index: index, now: now).first.map { plan($0, exercises: exercises, index: index, now: now) }!
    }

    /// Best day first. Ties keep the split's own order.
    public static func rank(split: Split, index: TrainingIndex, now: Date = Date()) -> [SplitDay] {
        let recent = index.recentMuscleSets(now: now)
        func score(_ d: SplitDay) -> Double {
            var total = 0.0, weight = 0.0
            for m in d.muscles {
                let need = max(0, 1 - (recent[m] ?? 0) / m.weeklyTarget)
                total += index.recovery(m, now: now).score * (0.4 + 0.6 * need) * m.weeklyTarget
                weight += m.weeklyTarget
            }
            return total / weight
        }
        // Built in steps: as one chain this is too slow for the compiler to type-check.
        let scored: [(order: Int, day: SplitDay, score: Double)] = split.days.enumerated().map { i, d in (order: i, day: d, score: score(d)) }
        let best = scored.sorted { a, b in
            abs(a.score - b.score) > 1e-9 ? a.score > b.score : a.order < b.order
        }
        return best.map { $0.day }
    }

    public static func plan(_ day: SplitDay, exercises: [Exercise], index: TrainingIndex, now: Date = Date(), count: Int = 6) -> Suggestion {
        let recent = index.recentMuscleSets(now: now), muscles = day.muscles
        // Even a muscle at its target gets some work on its own day.
        var need = Dictionary(uniqueKeysWithValues: muscles.map { ($0, max($0.weeklyTarget - (recent[$0] ?? 0), 2)) })
        let since = index.calendar.date(byAdding: .day, value: -60, to: now)!
        let pool = exercises.filter { muscles.contains($0.muscle) }.enumerated().map { i, ex in
            (i, ex, (index.sessions[ex.id] ?? []).count { $0.date >= since })
        }
        // Every main muscle of the day gets one exercise before any gets a second.
        var uncovered = Set(muscles.prefix(5))
        var picked: [Exercise] = []
        while picked.count < count {
            func score(_ item: (Int, Exercise, Int)) -> Double {
                let (order, ex, uses) = item
                let own = need[ex.muscle] ?? 0
                let extra = ex.secondary.reduce(0.0) { $0 + max(0, need[$1] ?? 0) * 0.15 }
                let repeats = Double(picked.count { $0.muscle == ex.muscle })
                return own + extra + min(log2(1 + Double(uses)), 3) - repeats * 2.5 - Double(order) * 0.01
            }
            let left = pool.filter { item in !picked.contains { $0.id == item.1.id } }
            let first = left.filter { uncovered.contains($0.1.muscle) }
            guard let next = (first.isEmpty ? left : first).max(by: { score($0) < score($1) })?.1 else { break }
            uncovered.remove(next.muscle)
            picked.append(next)
            need[next.muscle, default: 0] -= 3
            for m in next.secondary where need[m] != nil { need[m]! -= 1.5 }
        }
        // Keep one slot for something never done before. It replaces the last pick, for the same muscle.
        let isNew = { (ex: Exercise) in index.sessions[ex.id] == nil }
        if !index.stats.isEmpty, !picked.contains(where: isNew) {
            for i in picked.indices.reversed() {
                if let fresh = pool.first(where: { $0.1.muscle == picked[i].muscle && isNew($0.1) })?.1 {
                    picked[i] = fresh
                    break
                }
            }
        }
        // Compound lifts first, while fresh. The sort is stable by pick order.
        let ordered = picked.enumerated().sorted {
            let a = min($0.element.secondary.count, 2), b = min($1.element.secondary.count, 2)
            return a != b ? a > b : $0.offset < $1.offset
        }.map(\.element.id)

        let behind = muscles.filter { (recent[$0] ?? 0) < $0.weeklyTarget / 2 }
        return Suggestion(day: day, exerciseIds: ordered,
                          newExerciseId: index.stats.isEmpty ? nil : ordered.first { index.sessions[$0] == nil }, behind: behind, reason: reason(day, behind, index, now))
    }

    static func reason(_ day: SplitDay, _ behind: [Muscle], _ index: TrainingIndex, _ now: Date) -> String {
        if index.stats.isEmpty { return "A good place to start. Suggestions adapt as you log." }
        let main = day.muscles.prefix(3)
        let days = main.compactMap { index.daysSincePrimary($0, now: now) }.min()
        let rest = switch days {
        case nil: "Not trained yet."
        case 0?: "Trained today, so go lighter or rest."
        case 1?: "Trained yesterday, so go lighter or rest."
        case let d?: "Rested \(d) days."
        }
        guard !behind.isEmpty else { return rest }
        return rest + " Behind this week: " + behind.prefix(3).map { $0.rawValue.lowercased() }.joined(separator: ", ") + "."
    }
}

public enum Planner {
    /// A new exercise card, filled in from last time.
    public static func entry(_ exerciseId: String, index: TrainingIndex, targetReps: Int? = nil, increment: Double) -> Entry {
        let last = index.sessions[exerciseId]?.last?.sets ?? []
        // Cardio keeps miles in the weight field, so it never goes up by pounds.
        let bump = index.cardio.contains(exerciseId) ? nil : Strength.nextWeight(after: last, targetReps: targetReps, increment: increment)
        let sets = (0..<max(last.count, 3)).map { i -> WorkoutSet in
            let prev = i < last.count ? last[i] : last.last
            var weight = prev?.weight
            if let bump, bump.increased, let w = weight, w > 0 { weight = w + increment }
            return WorkoutSet(weight: weight, reps: targetReps ?? prev?.reps)
        }
        return Entry(exerciseId: exerciseId, sets: sets)
    }

    public static func workout(name: String, routineId: String? = nil, exerciseIds: [String], targetReps: [String: Int] = [:],
                               index: TrainingIndex, increment: Double, now: Date = Date()) -> Workout {
        Workout(name: name, routineId: routineId, startedAt: now,
                entries: exerciseIds.map { entry($0, index: index, targetReps: targetReps[$0], increment: increment) })
    }
}
