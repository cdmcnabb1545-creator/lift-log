import Foundation
import HealthKit
import LiftLogCore

/// Whether the person has connected Apple Health on this iPhone. Kept out of backups because it belongs to the device.
enum HealthAccess {
    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: "healthConnected") }
        set { UserDefaults.standard.set(newValue, forKey: "healthConnected") }
    }
    static let share: Set<HKSampleType> = [.workoutType(), HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate)]
    static let read: Set<HKObjectType> = [
        HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned), HKQuantityType(.restingHeartRate),
        HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.stepCount), HKQuantityType(.vo2Max),
        HKCategoryType(.sleepAnalysis), HKCharacteristicType(.dateOfBirth),
    ]
}

/// Daily numbers from Apple Health. They are read when shown and never written to Lift Log's files.
@MainActor @Observable
final class HealthModel {
    private(set) var series: [HealthMetric: HealthSeries] = [:]
    private(set) var isOn: Bool
    private(set) var loaded = false
    private(set) var age: Int?
    let isAvailable: Bool

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private let demo: Bool
    @ObservationIgnored private var lastLoad = Date.distantPast

    init(demo: Bool) {
        self.demo = demo
        isAvailable = demo || HKHealthStore.isHealthDataAvailable()
        isOn = demo || HealthAccess.isOn
        if demo { series = SampleData.health(); loaded = true }
    }

    /// Shows Apple's permission sheet. Returns a message when it could not.
    func connect() async -> String? {
        do {
            try await store.requestAuthorization(toShare: HealthAccess.share, read: HealthAccess.read)
            HealthAccess.isOn = true
            isOn = true
            await load(force: true)
            return nil
        } catch { return "Apple Health could not be connected. \(error.localizedDescription)" }
    }

    func disconnect() {
        HealthAccess.isOn = false
        isOn = false; loaded = false
        series = [:]; age = nil
    }

    func load(force: Bool = false) async {
        guard isOn, !demo, force || Date().timeIntervalSince(lastLoad) > 300 else { return }
        lastLoad = Date()
        readAge()
        async let sleep = sleepHours()
        async let resting = daily(.restingHeartRate, .count().unitDivided(by: .minute()), .discreteAverage)
        async let hrv = daily(.heartRateVariabilitySDNN, .secondUnit(with: .milli), .discreteAverage)
        async let steps = daily(.stepCount, .count(), .cumulativeSum)
        async let fitness = daily(.vo2Max, .literUnit(with: .milli).unitDivided(by: .gramUnit(with: .kilo).unitMultiplied(by: .minute())), .discreteAverage, days: 180)
        let new: [HealthMetric: [Date: Double]] = await [.sleep: sleep, .restingHeartRate: resting, .heartRateVariability: hrv,
                                                         .steps: steps, .cardioFitness: fitness]
        guard isOn else { return }
        series = Dictionary(uniqueKeysWithValues: new.map { ($0.key, HealthSeries($0.key, $0.value)) })
        loaded = true
    }

    private func readAge() {
        guard let born = try? store.dateOfBirthComponents(), let date = Calendar.current.date(from: born) else { return }
        age = Calendar.current.dateComponents([.year], from: date, to: Date()).year
    }

    private func start(_ days: Int) -> Date {
        let cal = Calendar.current
        return cal.startOfDay(for: cal.date(byAdding: .day, value: 1 - days, to: Date()) ?? Date())
    }

    private func daily(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ options: HKStatisticsOptions, days: Int = 30) async -> [Date: Double] {
        let from = start(days), now = Date()
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: from, end: now)),
            options: options, anchorDate: from, intervalComponents: DateComponents(day: 1))
        guard let result = try? await query.result(for: store) else { return [:] }
        var out: [Date: Double] = [:]
        result.enumerateStatistics(from: from, to: now) { day, _ in
            let quantity = options.contains(.cumulativeSum) ? day.sumQuantity() : day.averageQuantity()
            if let quantity { out[day.startDate] = quantity.doubleValue(for: unit) }
        }
        return out
    }

    private func sleepHours() async -> [Date: Double] {
        let range = HKQuery.predicateForSamples(withStart: start(30), end: Date())
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: range)], sortDescriptors: [])
        guard let samples = try? await query.result(for: store) else { return [:] }
        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        return Sleep.hoursByDay(samples.filter { asleep.contains($0.value) }.map { DateInterval(start: $0.startDate, end: $0.endDate) })
    }
}
