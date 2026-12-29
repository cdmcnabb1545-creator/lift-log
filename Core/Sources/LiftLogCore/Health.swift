import Foundation

/// Daily numbers the Watch adds to Apple Health. Read when shown, never saved by Lift Log.
public enum HealthMetric: String, CaseIterable, Identifiable, Sendable {
    case sleep, restingHeartRate, heartRateVariability, steps, cardioFitness
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .sleep: "Sleep"
        case .restingHeartRate: "Resting heart rate"
        case .heartRateVariability: "Heart rate variability"
        case .steps: "Steps"
        case .cardioFitness: "Cardio fitness"
        }
    }
    public var shortTitle: String {
        switch self {
        case .sleep: "Sleep"
        case .restingHeartRate: "Resting"
        case .heartRateVariability: "HRV"
        case .steps: "Steps"
        case .cardioFitness: "VO₂ max"
        }
    }
    public var unit: String {
        switch self {
        case .sleep: "hours"
        case .restingHeartRate: "bpm"
        case .heartRateVariability: "ms"
        case .steps: "steps"
        case .cardioFitness: "VO₂ max"
        }
    }
    public func text(_ value: Double) -> String {
        switch self {
        case .sleep:
            let minutes = Int((value * 60).rounded())
            return "\(minutes / 60)h \(minutes % 60)m"
        case .cardioFitness: return Format.number(Strength.round1(value))
        case .steps: return Format.short(value)
        default: return String(Int(value.rounded()))
        }
    }
}

public struct HealthPoint: Hashable, Sendable, Identifiable {
    public let day: Date
    public let value: Double
    public var id: Date { day }
    public init(day: Date, value: Double) { self.day = day; self.value = value }
}

public struct HealthSeries: Hashable, Sendable {
    public let metric: HealthMetric
    /// Oldest first, one a day, days without data left out.
    public let points: [HealthPoint]

    public init(_ metric: HealthMetric, _ byDay: [Date: Double]) {
        self.metric = metric
        points = byDay.filter { $0.value > 0 && $0.value.isFinite }.map { HealthPoint(day: $0.key, value: $0.value) }.sorted { $0.day < $1.day }
    }

    public var latest: HealthPoint? { points.last }
    /// Your usual level: the average before the latest day. Nil until there is a week to compare with.
    public var usual: Double? {
        let earlier = points.dropLast()
        guard earlier.count >= 7 else { return nil }
        return earlier.reduce(0) { $0 + $1.value } / Double(earlier.count)
    }
    /// "Usually 54". Today's steps are still adding up, so they are not compared.
    public var usualText: String? {
        guard let usual else { return nil }
        return metric == .steps ? "\(metric.text(usual)) a day" : "Usually \(metric.text(usual))"
    }
}

public enum Sleep {
    /// Hours asleep by the day you woke up. Overlapping records from a phone and a watch count once.
    public static func hoursByDay(_ asleep: [DateInterval], calendar: Calendar = .current) -> [Date: Double] {
        var merged: [DateInterval] = []
        for next in asleep.sorted(by: { $0.start < $1.start }) {
            if let last = merged.last, next.start <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, next.end))
            } else { merged.append(next) }
        }
        var hours: [Date: Double] = [:]
        for i in merged {
            // Sleep that ends after 6 in the evening belongs to the next day.
            let day = calendar.startOfDay(for: i.end.addingTimeInterval(6 * 3600))
            hours[day, default: 0] += i.duration / 3600
        }
        return hours
    }
}
