import Charts
import LiftLogCore
import SwiftUI

extension Theme {
    static func zone(_ z: Int) -> Color {
        switch z {
        case 1: dynamic(0x6D7784, 0x97A1AE)
        case 2: dynamic(0x4C9BE8, 0x2A7BCB)
        case 3: dynamic(0x34C77B, 0x1C8F52)
        case 4: dynamic(0xF5A742, 0xD9820F)
        default: dynamic(0xFF5A52, 0xD0312A)
        }
    }
}

/// Live heart rate during a workout. Only this view redraws when a beat arrives.
struct LiveHeartRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let watch = model.watch
        if let bpm = watch.bpm {
            let zone = HeartZone.zone(bpm: bpm, max: model.maxHeartRate)
            HStack(spacing: 8) {
                Image(systemName: "heart.fill").foregroundStyle(Theme.zone(zone))
                Text("\(bpm)").font(.title3.weight(.bold).monospacedDigit()).contentTransition(.numericText())
                Text("bpm").foregroundStyle(.secondary)
                Text(HeartZone.title(zone)).font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .foregroundStyle(Theme.zone(zone)).background(Theme.zone(zone).opacity(0.18), in: Capsule())
                Spacer()
                if watch.calories >= 1 { Text("\(Int(watch.calories)) cal").foregroundStyle(.secondary).monospacedDigit() }
            }
            .font(.subheadline)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Heart rate \(bpm) beats per minute, \(HeartZone.title(zone)) zone, \(Int(watch.calories)) calories")
        } else if watch.connected || watch.waiting {
            Label(watch.connected ? "Waiting for a heart rate" : "Opening Lift Log on your Watch", systemImage: "applewatch")
                .font(.subheadline).foregroundStyle(.secondary)
        } else if model.health.isOn {
            Button { model.watch.openWatch() } label: { Label("Connect Apple Watch", systemImage: "applewatch").frame(minHeight: 44) }
                .font(.subheadline)
        }
    }
}

/// Heart rate for a finished workout.
struct HeartCard: View {
    let heart: HeartSummary
    private struct Point: Identifiable { let id: Int; let minute: Double; let bpm: Int; let run: Int }

    var body: some View {
        Card("Heart rate") {
            HStack {
                Stat("\(heart.average)", "average")
                Stat("\(heart.peak)", "peak")
                Stat("\(heart.calories)", "calories")
                if let drop = heart.recovery { Stat("\(drop)", "bpm drop at rest") }
            }
            chart
            zoneBar
            ForEach(1...5, id: \.self) { z in
                let seconds = heart.zones[z - 1]
                if seconds >= 30 {
                    HStack(spacing: 8) {
                        Circle().fill(Theme.zone(z)).frame(width: 10, height: 10)
                        Text(HeartZone.title(z))
                        Spacer()
                        Text(Format.clock(seconds)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    .accessibilityElement(children: .combine)
                }
            }
            if heart.recovery != nil {
                Text("The drop is how far your heart rate falls in the first minute of rest, on average.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Splits the line where the Watch sent nothing, so a gap is not drawn as a slope.
    private var points: [Point] {
        var run = 0, out: [Point] = []
        for (i, bpm) in heart.line.enumerated() {
            if bpm == 0 { run += 1; continue }
            out.append(Point(id: i, minute: Double(i * heart.step) / 60, bpm: bpm, run: run))
        }
        return out
    }

    private var chart: some View {
        Chart(points) { p in
            LineMark(x: .value("Minute", p.minute), y: .value("bpm", p.bpm), series: .value("Run", p.run))
                .foregroundStyle(Theme.bad).interpolationMethod(.monotone)
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisValueLabel { if let m = v.as(Double.self) { Text("\(Int(m)) min") } }
            }
        }
        .frame(height: 130)
        .accessibilityLabel("Heart rate over the workout, average \(heart.average), peak \(heart.peak)")
    }

    private var zoneBar: some View {
        let total = Double(max(heart.zones.reduce(0, +), 1))
        return GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(1...5, id: \.self) { z in
                    let share = Double(heart.zones[z - 1]) / total
                    if share > 0 { Theme.zone(z).frame(width: max(2, (geo.size.width - 8) * share)) }
                }
            }
        }
        .frame(height: 10)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

/// Last night and this morning, on the Today screen.
struct HealthTodayCard: View {
    @Environment(AppModel.self) private var model
    private struct Reading: Identifiable {
        let metric: HealthMetric, value: Double, usual: String?
        var id: String { metric.id }
    }

    var body: some View {
        let shown = [HealthMetric.sleep, .restingHeartRate, .heartRateVariability].compactMap { m -> Reading? in
            guard let s = model.health.series[m], let p = s.latest, Calendar.current.isDateInToday(p.day) else { return nil }
            return Reading(metric: m, value: p.value, usual: s.usualText)
        }
        if !shown.isEmpty {
            Card("From your Apple Watch") {
                HStack(alignment: .top) {
                    ForEach(shown) { r in
                        VStack(alignment: .leading, spacing: 2) {
                            Stat(r.metric.text(r.value), r.metric == .sleep ? "sleep" : r.metric == .restingHeartRate ? "resting bpm" : "HRV, ms")
                            if let usual = r.usual { Text(usual).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
                        }
                    }
                }
            }
        }
    }
}

/// Thirty days of one Apple Health number, with training days marked.
struct HealthCard: View {
    @Environment(AppModel.self) private var model
    @State private var metric = HealthMetric.restingHeartRate
    @State private var problem: String?

    var body: some View {
        if model.health.isAvailable {
            Card("Apple Health") {
                if model.health.isOn { connected } else { invitation }
            }
            .task { await model.health.load() }
        }
    }

    private var invitation: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("See live heart rate while you lift, plus sleep, resting heart rate, steps and cardio fitness from your Apple Watch.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button("Connect Apple Health") { Task { problem = await model.health.connect() } }.buttonStyle(QuietButtonStyle())
            if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.bad) }
        }
    }

    @ViewBuilder private var connected: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(HealthMetric.allCases) { m in
                    Button(m.shortTitle) { metric = m }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .foregroundStyle(metric == m ? Theme.onAccent : Color.primary)
                        .background(metric == m ? Theme.accent : Theme.raised, in: Capsule())
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(metric == m ? .isSelected : [])
                }
            }
        }
        if let s = model.health.series[metric], let latest = s.latest {
            let trained = Set(model.index.stats.suffix(60).map(\.day))
            HStack {
                Stat(metric.text(latest.value), metric.unit)
                if let usual = s.usualText { Text(usual).font(.subheadline).foregroundStyle(.secondary) }
            }
            Chart(s.points) { p in
                LineMark(x: .value("Day", p.day), y: .value(metric.title, p.value)).foregroundStyle(Theme.accent).interpolationMethod(.monotone)
                if trained.contains(p.day) {
                    PointMark(x: .value("Day", p.day), y: .value(metric.title, p.value)).foregroundStyle(Theme.good).symbolSize(40)
                }
            }
            .chartYScale(domain: .automatic(includesZero: metric == .steps))
            .dateLabels(s.points.map(\.day))
            .frame(height: 150)
            .accessibilityLabel("\(metric.title), latest \(metric.text(latest.value))")
            Text("Green dots are days you trained. \(Text(latest.day, format: .dateTime.month().day())) is the latest reading.")
                .font(.caption).foregroundStyle(.secondary)
        } else if model.health.loaded {
            Text("No \(metric.title.lowercased()) yet. If your Watch records it, check that Lift Log can read it in the Health app under Sharing.")
                .font(.subheadline).foregroundStyle(.secondary)
        } else {
            ProgressView().frame(maxWidth: .infinity)
        }
    }
}
