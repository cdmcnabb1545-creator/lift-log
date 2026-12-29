import Foundation

/// Lifting arithmetic. Ported from the web prototype so both give the same numbers.
public enum Strength {
    /// Epley estimate, rounded to a tenth of a pound.
    public static func e1rm(weight: Double, reps: Int) -> Double {
        guard weight > 0, reps > 0 else { return 0 }
        return reps == 1 ? weight : round1(weight * (1 + Double(reps) / 30))
    }

    public static func round1(_ n: Double) -> Double { (n * 10).rounded() / 10 }
    static func round(_ n: Double, to step: Double) -> Double { (n / step).rounded() * step }

    public static func plates(for weight: Double, bar: Double = 45) -> (perSide: [Double], leftover: Double) {
        var side = (weight - bar) / 2
        guard side > 0, side < 2000 else { return ([], 0) }
        var out: [Double] = []
        for p in [45.0, 35, 25, 10, 5, 2.5] {
            while side >= p - 1e-9 { out.append(p); side -= p }
        }
        return (out, round1(side * 2))
    }

    public static func warmups(for work: Double, bar: Double = 45) -> [WorkoutSet] {
        guard work > bar + 10 else { return [] }
        var out: [WorkoutSet] = []
        for (pct, reps) in [(0.0, 10), (0.4, 8), (0.6, 5), (0.8, 3), (0.9, 1)] {
            let w = pct == 0 ? bar : max(bar, round(work * pct, to: 5))
            if w >= work || out.contains(where: { $0.weight == w }) || (pct == 0.9 && work < 200) { continue }
            out.append(WorkoutSet(type: .warmup, weight: w, reps: reps))
        }
        return out
    }

    /// Weight to try next: go up once every working set hit the target without grinding.
    public static func nextWeight(after last: [WorkoutSet], targetReps: Int?, increment: Double) -> (weight: Double, increased: Bool)? {
        let sets = last.filter(\.isWorking)
        guard let top = sets.compactMap(\.weight).max(), top > 0 else { return nil }
        guard let targetReps else { return (top, false) }
        let hit = sets.allSatisfy { ($0.reps ?? 0) >= targetReps && ($0.rpe ?? 0) <= 8 }
        return hit ? (top + increment, true) : (top, false)
    }
}

public enum BodyMath {
    public static func bmi(pounds: Double, inches: Double) -> Double? {
        guard pounds > 0, inches > 0 else { return nil }
        return Strength.round1(pounds * 703 / (inches * inches))
    }

    /// Katch-McArdle, which needs body fat but not age or sex.
    public static func maintenanceCalories(pounds: Double, bodyFat: Double?, activity: ActivityLevel) -> Int? {
        guard let bodyFat, pounds > 0, (2...70).contains(bodyFat) else { return nil }
        let leanKg = pounds * 0.45359237 * (1 - bodyFat / 100)
        return Int((((370 + 21.6 * leanKg) * activity.multiplier) / 10).rounded()) * 10
    }
}
