import Foundation

public struct HeartSample: Codable, Hashable, Sendable {
    public var date: Date
    public var bpm: Int
    /// Calories burned from the start of the session up to this beat.
    public var calories: Double?
    public init(date: Date, bpm: Int, calories: Double? = nil) { self.date = date; self.bpm = bpm; self.calories = calories }
}

public enum HeartZone {
    /// Estimated from age (Tanaka: 208 − 0.7 × age).
    public static func maxRate(age: Int) -> Int { Int((208 - 0.7 * Double(min(max(age, 10), 100))).rounded()) }
    /// Used when neither an age nor a personal maximum is known.
    public static let defaultMax = 190

    /// 1 to 5, splitting at 60, 70, 80 and 90 percent of the maximum.
    public static func zone(bpm: Int, max: Int) -> Int {
        let share = Double(bpm) / Double(Swift.max(max, 1))
        return share < 0.6 ? 1 : share < 0.7 ? 2 : share < 0.8 ? 3 : share < 0.9 ? 4 : 5
    }
    public static func title(_ zone: Int) -> String {
        ["Warm-up", "Easy", "Steady", "Hard", "Peak"][min(max(zone, 1), 5) - 1]
    }
}

/// What a finished workout keeps of its heart rate.
public struct HeartSummary: Codable, Hashable, Sendable {
    public var average: Int
    public var peak: Int
    public var calories: Int
    /// Seconds in zones 1 to 5.
    public var zones: [Int]
    /// Average fall in beats per minute over the first minute of rest.
    public var recovery: Int?
    /// Average rate per `step` seconds from the start. Zero where the Watch sent nothing.
    public var line: [Int]
    public var step: Int

    public init(average: Int, peak: Int, calories: Int, zones: [Int], recovery: Int?, line: [Int], step: Int) {
        self.average = average; self.peak = peak; self.calories = calories; self.zones = zones
        self.recovery = recovery; self.line = line; self.step = step
    }

    enum CodingKeys: String, CodingKey { case average, peak, calories, zones, recovery, line, step }
    /// Never fails, so a damaged heart rate cannot keep the rest of a backup from loading.
    public init(from decoder: Decoder) throws {
        let c = try? decoder.container(keyedBy: CodingKeys.self)
        func int(_ key: CodingKeys) -> Int? { c?.looseDouble(key).flatMap { (0...100_000).contains($0) ? Int($0) : nil } }
        func ints(_ key: CodingKeys) -> [Int] { ((try? c?.decode([Int].self, forKey: key)) ?? []).map { min(max($0, 0), 100_000) } }
        average = int(.average) ?? 0; peak = int(.peak) ?? 0; calories = int(.calories) ?? 0
        let saved = ints(.zones)
        zones = saved.count == 5 ? saved : [0, 0, 0, 0, 0]
        recovery = c?.looseDouble(.recovery).flatMap { (-250...250).contains($0) ? Int($0) : nil }
        line = ints(.line); step = max(int(.step) ?? 30, 1)
    }
}

/// Heart rate collected while a workout is open.
public struct HeartLog: Codable, Hashable, Sendable {
    struct Rest: Codable, Hashable, Sendable { var start: Date; var end: Date? }
    /// A sample stands for at most this long when the next one is late.
    static let hold = 15.0

    public let workoutId: String
    public private(set) var samples: [HeartSample] = []
    public private(set) var calories = 0.0
    var rests: [Rest] = []

    public init(workoutId: String) { self.workoutId = workoutId }

    /// Samples can arrive late, twice or out of order when the Watch reconnects.
    public mutating func add(_ new: [HeartSample], calories: Double? = nil) {
        // The Watch sends a running total, so an older message never lowers it.
        if let calories, calories.isFinite { self.calories = max(self.calories, calories) }
        let good = new.filter { (25...250).contains($0.bpm) }
        guard !good.isEmpty else { return }
        if good.count == 1, let last = samples.last, good[0].date.timeIntervalSince(last.date) >= 0.5 {
            samples.append(good[0])
            return
        }
        var kept: [HeartSample] = []
        for s in (samples + good).sorted(by: { $0.date < $1.date }) {
            if let last = kept.last, s.date.timeIntervalSince(last.date) < 0.5 { continue }
            kept.append(s)
        }
        samples = kept
    }

    public mutating func restStarted(at date: Date) {
        // The same rest is reported again after the app is reopened.
        if let last = rests.last, abs(last.start.timeIntervalSince(date)) < 0.5 { return }
        restEnded(at: date)
        rests.append(Rest(start: date))
    }
    public mutating func restEnded(at date: Date) {
        if let i = rests.indices.last, rests[i].end == nil { rests[i].end = date }
    }

    /// Nil when the Watch sent nothing during the workout.
    public func summary(start: Date, end: Date, maxRate: Int) -> HeartSummary? {
        let inside = samples.filter { $0.date >= start && $0.date <= end }
        guard !inside.isEmpty else { return nil }
        // Beats that came in after the workout was finished can add to the total, but only up to its end.
        let burned = inside.compactMap(\.calories).filter(\.isFinite).reduce(calories, max)
        let length = max(end.timeIntervalSince(start), 1)
        let step = max(30, Int((length / 120).rounded(.up)))
        let buckets = min(Int(length) / step + 1, 121)
        var sums = [Double](repeating: 0, count: buckets), counts = [Double](repeating: 0, count: buckets)
        var zones = [Double](repeating: 0, count: 5)
        var beats = 0.0, time = 0.0
        for (i, s) in inside.enumerated() {
            let next = i + 1 < inside.count ? inside[i + 1].date : end
            let span = min(next.timeIntervalSince(s.date), Self.hold), bpm = Double(s.bpm)
            zones[HeartZone.zone(bpm: s.bpm, max: maxRate) - 1] += span
            beats += bpm * span; time += span
            let bucket = min(Int(s.date.timeIntervalSince(start)) / step, buckets - 1)
            sums[bucket] += bpm; counts[bucket] += 1
        }
        let line = zip(sums, counts).map { $1 > 0 ? Int(($0 / $1).rounded()) : 0 }
        return HeartSummary(average: time > 0 ? Int((beats / time).rounded()) : inside[0].bpm, peak: inside.map(\.bpm).max()!,
                            calories: Int(burned.rounded()), zones: zones.map { Int($0.rounded()) },
                            recovery: recovery(end: end), line: line, step: step)
    }

    /// Only rests that lasted the full minute count.
    func recovery(end: Date) -> Int? {
        var drops: [Int] = []
        for r in rests where (r.end ?? end).timeIntervalSince(r.start) >= 60 {
            let after = r.start.addingTimeInterval(60)
            guard let from = samples.last(where: { $0.date <= r.start.addingTimeInterval(5) }), r.start.timeIntervalSince(from.date) < 15,
                  let to = samples.min(by: { abs($0.date.timeIntervalSince(after)) < abs($1.date.timeIntervalSince(after)) }),
                  abs(to.date.timeIntervalSince(after)) < 10 else { continue }
            drops.append(from.bpm - to.bpm)
        }
        return drops.isEmpty ? nil : Int((Double(drops.reduce(0, +)) / Double(drops.count)).rounded())
    }
}
