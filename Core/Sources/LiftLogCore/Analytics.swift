import Foundation

public struct ExerciseSession: Hashable, Sendable, Identifiable {
    public var id: String { workoutId }
    public let workoutId: String
    public let date: Date
    public let bestE1rm: Double
    public let topWeight: Double
    public let volume: Double
    public let sets: [WorkoutSet]
}

public struct PersonalRecord: Hashable, Sendable, Identifiable {
    public var id: String { workoutId + exerciseId }
    public let workoutId: String
    public let exerciseId: String
    public let date: Date
    public let e1rm: Double
    public let previous: Double
}

public struct WorkoutStat: Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let date: Date
    public let day: Date
    public let volume: Double
    public let sets: Int
    public let exercises: Int
    public let minutes: Int
    public let records: [PersonalRecord]
    /// Hard sets per muscle. A secondary muscle counts for half.
    public let muscleSets: [Muscle: Double]
}

public struct PeriodSummary: Hashable, Sendable {
    public var workouts = 0, sets = 0, exercises = 0, minutes = 0, records = 0
    public var volume = 0.0
}

public struct Comparison: Hashable, Sendable {
    public let current: PeriodSummary
    public let previous: PeriodSummary
    /// True when the period is still running, so `previous` covers only the same number of days.
    public let partial: Bool
    public var volumeChange: Int? {
        previous.volume > 0 ? Int(((current.volume - previous.volume) / previous.volume * 100).rounded()) : nil
    }
}

public struct Bucket: Hashable, Sendable, Identifiable {
    public var id: Date { start }
    public let start: Date
    public let volume: Double
    public let workouts: Int
}

/// Every number the screens show, computed once per change to the saved workouts so scrolling never recomputes it.
public struct TrainingIndex: Sendable {
    public let calendar: Calendar
    /// Oldest first.
    public let stats: [WorkoutStat]
    public let sessions: [String: [ExerciseSession]]
    public let volumeByDay: [Date: Double]
    /// Last day each muscle was the main target, and last day it helped.
    public let lastPrimary: [Muscle: Date]
    public let lastSecondary: [Muscle: Date]
    public let cardio: Set<String>
    private let best: [String: Double]
    private let statById: [String: Int]
    /// Workouts in each week, by the week's first day.
    private let weekCounts: [Date: Int]

    public static func mondayCalendar(_ base: Calendar = .current) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = base.timeZone
        c.locale = base.locale
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }

    public init(workouts: [Workout] = [], exercises: [Exercise] = Seeds.exercises, calendar: Calendar = Self.mondayCalendar()) {
        self.calendar = calendar
        let byId = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var stats: [WorkoutStat] = [], sessions: [String: [ExerciseSession]] = [:]
        var best: [String: Double] = [:], days: [Date: Double] = [:], last: [Muscle: Date] = [:], helped: [Muscle: Date] = [:]
        var weeks: [Date: Int] = [:]

        for w in workouts.filter({ $0.finishedAt != nil }).sorted(by: { $0.startedAt < $1.startedAt }) {
            // Merge repeats of one exercise so it counts as one session.
            var order: [String] = [], grouped: [String: [WorkoutSet]] = [:]
            for e in w.entries {
                let working = e.sets.filter(\.isWorking)
                guard !working.isEmpty else { continue }
                if grouped[e.exerciseId] == nil { order.append(e.exerciseId) }
                grouped[e.exerciseId, default: []] += working
            }
            var volume = 0.0, count = 0, records: [PersonalRecord] = [], muscles: [Muscle: Double] = [:]
            for id in order {
                let sets = grouped[id]!, ex = byId[id], cardio = ex?.isCardio == true
                let v = cardio ? 0 : sets.reduce(0) { $0 + $1.volume }
                let e1 = cardio ? 0 : sets.map(\.e1rm).max() ?? 0
                sessions[id, default: []].append(ExerciseSession(workoutId: w.id, date: w.startedAt, bestE1rm: e1,
                                                                 topWeight: sets.compactMap(\.weight).max() ?? 0, volume: v, sets: sets))
                if let old = best[id], old > 0, e1 > old {
                    records.append(PersonalRecord(workoutId: w.id, exerciseId: id, date: w.startedAt, e1rm: e1, previous: old))
                }
                best[id] = max(best[id] ?? 0, e1)
                volume += v
                count += sets.count
                if let ex, !cardio {
                    muscles[ex.muscle, default: 0] += Double(sets.count)
                    last[ex.muscle] = w.startedAt
                    for m in ex.secondary { muscles[m, default: 0] += Double(sets.count) / 2; helped[m] = w.startedAt }
                }
            }
            let day = calendar.startOfDay(for: w.startedAt)
            days[day, default: 0] += volume
            weeks[calendar.dateInterval(of: .weekOfYear, for: w.startedAt)!.start, default: 0] += 1
            stats.append(WorkoutStat(id: w.id, name: w.name, date: w.startedAt, day: day, volume: volume, sets: count,
                                     exercises: order.count, minutes: w.minutes, records: records, muscleSets: muscles))
        }
        weekCounts = weeks
        self.best = best; cardio = Set(exercises.filter(\.isCardio).map(\.id))
        self.stats = stats; self.sessions = sessions; volumeByDay = days; lastPrimary = last; lastSecondary = helped
        statById = Dictionary(stats.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    public func stat(_ id: String) -> WorkoutStat? { statById[id].map { stats[$0] } }
    public func bestE1rm(_ id: String) -> Double { best[id] ?? 0 }
    /// Exercises with the highest estimated one-rep max, strongest first.
    public func topLifts(_ count: Int) -> [(id: String, e1rm: Double)] {
        let lifted = best.filter { $0.value > 0 }.map { (id: $0.key, e1rm: $0.value) }
        return Array(lifted.sorted { a, b in a.e1rm != b.e1rm ? a.e1rm > b.e1rm : a.id < b.id }.prefix(count))
    }

    public func repMaxes(_ id: String) -> [(reps: Int, weight: Double)] {
        // Cardio keeps minutes and miles in the same two fields.
        guard !cardio.contains(id) else { return [] }
        var out: [Int: Double] = [:]
        for s in (sessions[id] ?? []).flatMap(\.sets) {
            if let r = s.reps, (1...12).contains(r), let w = s.weight, w > 0 { out[r] = max(out[r] ?? 0, w) }
        }
        return out.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    // MARK: Periods

    /// Workouts in a range. Halving the sorted list keeps charts quick however long the history is.
    public func stats(in range: Range<Date>) -> ArraySlice<WorkoutStat> {
        func first(from date: Date) -> Int {
            var low = 0, high = stats.count
            while low < high {
                let mid = (low + high) / 2
                if stats[mid].date < date { low = mid + 1 } else { high = mid }
            }
            return low
        }
        return stats[first(from: range.lowerBound)..<first(from: range.upperBound)]
    }

    func summary(_ range: Range<Date>) -> PeriodSummary {
        var s = PeriodSummary()
        for w in stats(in: range) {
            s.workouts += 1; s.sets += w.sets; s.exercises += w.exercises; s.minutes += w.minutes
            s.records += w.records.count; s.volume += w.volume
        }
        return s
    }

    public func today(_ now: Date = Date()) -> PeriodSummary {
        let start = calendar.startOfDay(for: now)
        return summary(start..<calendar.date(byAdding: .day, value: 1, to: start)!)
    }

    /// Compares a week or month with the one before. A period in progress is compared up to the same day.
    public func compare(_ unit: Calendar.Component, containing date: Date, now: Date = Date()) -> Comparison {
        let cur = calendar.dateInterval(of: unit, for: date)!
        let prevStart = calendar.date(byAdding: unit, value: -1, to: cur.start)!
        let partial = cur.contains(now) && now < cur.end
        var prevEnd = cur.start
        if partial {
            let elapsed = calendar.dateComponents([.day], from: cur.start, to: calendar.startOfDay(for: now)).day! + 1
            prevEnd = min(cur.start, calendar.date(byAdding: .day, value: elapsed, to: prevStart)!)
        }
        return Comparison(current: summary(cur.start..<cur.end), previous: summary(prevStart..<prevEnd), partial: partial)
    }

    /// The last `count` weeks or months, oldest first, including empty ones.
    public func series(_ unit: Calendar.Component, count: Int, now: Date = Date()) -> [Bucket] {
        let start = calendar.dateInterval(of: unit, for: now)!.start
        return (0..<count).reversed().map { i in
            let from = calendar.date(byAdding: unit, value: -i, to: start)!
            let s = summary(from..<calendar.date(byAdding: unit, value: 1, to: from)!)
            return Bucket(start: from, volume: s.volume, workouts: s.workouts)
        }
    }

    /// Total weight for each day of the last `days` days, oldest first.
    public func dailyVolume(days: Int, now: Date = Date()) -> [Bucket] { series(.day, count: days, now: now) }

    /// Weeks in a row that met the goal. A week still in progress never breaks the streak.
    public func weekStreak(goal: Int, now: Date = Date()) -> Int {
        var week = calendar.dateInterval(of: .weekOfYear, for: now)!.start, streak = 0
        let back = { (d: Date) in calendar.date(byAdding: .weekOfYear, value: -1, to: d)! }
        if (weekCounts[week] ?? 0) < goal { week = back(week) }
        while (weekCounts[week] ?? 0) >= max(goal, 1) { streak += 1; week = back(week) }
        return streak
    }

    // MARK: Muscles

    /// Hard sets per muscle over the last seven days, today included.
    public func recentMuscleSets(now: Date = Date()) -> [Muscle: Double] {
        let from = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now))!
        var out: [Muscle: Double] = [:]
        for w in stats.reversed() {
            if w.date < from { break }
            if w.date <= now { out.merge(w.muscleSets, uniquingKeysWith: +) }
        }
        return out
    }

    /// Average hard sets a week per muscle over the last `weeks` weeks, today included.
    /// Someone who started more recently is averaged over the weeks since their first workout.
    public func muscleBalance(weeks: Int = 12, now: Date = Date()) -> (weeks: Int, sets: [Muscle: Double]) {
        guard let first = stats.first(where: { $0.date <= now }) else { return (0, [:]) }
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: first.day, to: today).day! + 1
        let span = min(weeks, max(1, (days + 6) / 7))
        let from = calendar.date(byAdding: .day, value: 1 - span * 7, to: today)!
        var out: [Muscle: Double] = [:]
        for w in stats.reversed() {
            if w.date < from { break }
            if w.date <= now { out.merge(w.muscleSets, uniquingKeysWith: +) }
        }
        return (span, out.mapValues { $0 / Double(span) })
    }

    private func days(since date: Date?, _ now: Date) -> Int? {
        date.map { max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: $0), to: calendar.startOfDay(for: now)).day!) }
    }
    public func daysSincePrimary(_ m: Muscle, now: Date = Date()) -> Int? { days(since: lastPrimary[m], now) }
    /// Days since the muscle did any work, as the main target or as a helper.
    public func daysSince(_ m: Muscle, now: Date = Date()) -> Int? {
        [days(since: lastPrimary[m], now), days(since: lastSecondary[m], now)].compactMap { $0 }.min()
    }

    public func recovery(_ m: Muscle, now: Date = Date()) -> Recovery {
        // Helping is lighter work, so it counts as two days further along.
        let effective = [days(since: lastPrimary[m], now), days(since: lastSecondary[m], now).map { $0 + 2 }].compactMap { $0 }.min()
        return switch effective {
        case nil: .ready
        case let d? where d <= 1: .recovering
        case 2: .mostly
        case 3: .nearly
        default: .ready
        }
    }

    /// Muscles furthest below their weekly target, worst first.
    public func underTrained(now: Date = Date()) -> [(muscle: Muscle, sets: Double)] {
        let recent = recentMuscleSets(now: now)
        // Built in steps: as one chain this is too slow for the compiler to type-check.
        var short: [(muscle: Muscle, sets: Double)] = []
        for m in Muscle.trainable {
            let sets = recent[m] ?? 0
            if sets < m.weeklyTarget / 2 { short.append((muscle: m, sets: sets)) }
        }
        return short.sorted { a, b in
            let x = a.sets / a.muscle.weeklyTarget, y = b.sets / b.muscle.weeklyTarget
            return x == y ? a.muscle.weeklyTarget > b.muscle.weeklyTarget : x < y
        }
    }
}

public enum Recovery: Int, Sendable, CaseIterable {
    case recovering, mostly, nearly, ready
    public var title: String { ["Recovering", "Mostly recovered", "Nearly ready", "Ready"][rawValue] }
    var score: Double { [0.1, 0.45, 0.8, 1][rawValue] }
}
