import Charts
import LiftLogCore
import SwiftUI

struct ProgressScreen: View {
    enum Span: String, CaseIterable, Identifiable {
        case week = "Week", month = "Month"
        var id: String { rawValue }
        var unit: Calendar.Component { self == .week ? .weekOfYear : .month }
    }

    @Environment(AppModel.self) private var model
    @State private var span = Span.month

    var body: some View {
        NavigationStack {
            Page {
                Picker("Period", selection: $span.animation(.snappy)) {
                    ForEach(Span.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                summary
                dailyWeight
                frequency
                muscles
                lifts
            }
            .navigationTitle("Progress")
            .navigationDestination(for: Exercise.self) { ExerciseDetailView(exercise: $0) }
        }
    }

    private var summary: some View {
        let c = model.index.compare(span.unit, containing: Date()), s = c.current
        return Card(span == .week ? "This week" : Date().formatted(.dateTime.month(.wide))) {
            HStack {
                Stat(Format.short(s.volume), "lb lifted"); Stat("\(s.workouts)", s.workouts == 1 ? "workout" : "workouts")
                Stat("\(s.sets)", "sets"); Stat("\(s.records)", s.records == 1 ? "record" : "records")
            }
            ChangeLabel(comparison: c, than: "last " + span.rawValue.lowercased())
            if s.workouts > 0 {
                Text("\(s.minutes) minutes trained, \(s.minutes / s.workouts) per workout").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var dailyWeight: some View {
        let days = model.index.dailyVolume(days: span == .week ? 7 : 30)
        // Weekly labels over a month, leaving out one too close to the edge to fit.
        let labels: [Date] = span == .week ? days.map(\.start) : stride(from: 0, to: days.count - 3, by: 7).map { days[$0].start }
        return Card("Total weight per day") {
            Chart(days) { d in
                BarMark(x: .value("Day", d.start, unit: .day), y: .value("Pounds", d.volume))
                    .foregroundStyle(Theme.accent).cornerRadius(3)
            }
            .chartXAxis {
                AxisMarks(values: labels) { _ in
                    AxisValueLabel(format: dayFormat)
                }
            }
            .chartYAxis { poundsAxis }
            .frame(height: 170)
            Text("Pounds, last \(span == .week ? 7 : 30) days").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var dayFormat: Date.FormatStyle {
        span == .week ? Date.FormatStyle().weekday(.narrow) : Date.FormatStyle().month(.defaultDigits).day()
    }
    private var bucketFormat: Date.FormatStyle {
        span == .week ? Date.FormatStyle().month(.defaultDigits).day() : Date.FormatStyle().month(.abbreviated)
    }

    private var poundsAxis: some AxisContent {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
            AxisGridLine()
            AxisValueLabel { if let n = v.as(Double.self) { Text(Format.short(n)) } }
        }
    }

    private var frequency: some View {
        let buckets = model.index.series(span.unit, count: span == .week ? 8 : 6), goal = model.data.settings.weeklyGoal
        return Card(span == .week ? "Workouts per week" : "Weight per month") {
            Chart {
                ForEach(buckets) { b in
                    BarMark(x: .value("Start", b.start, unit: span.unit), y: .value("Value", span == .week ? Double(b.workouts) : b.volume))
                        .foregroundStyle(b.start == buckets.last?.start ? Theme.accent : Theme.accent.opacity(0.45)).cornerRadius(5)
                }
                if span == .week {
                    RuleMark(y: .value("Goal", Double(goal))).foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
            .chartXAxis {
                AxisMarks(values: buckets.map(\.start)) { _ in
                    AxisValueLabel(format: bucketFormat, centered: true)
                }
            }
            .chartYAxis { poundsAxis }
            .frame(height: 160)
            Text(span == .week ? "The dashed line is your goal of \(goal)." : "Pounds, last 6 months").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var muscles: some View {
        // Week view shows the last 7 days, month view the longer balance.
        let balance = model.index.muscleBalance()
        let recent = span == .week ? model.index.recentMuscleSets() : balance.sets
        let title = span == .week ? "Sets per muscle, last 7 days"
            : balance.weeks > 1 ? "Muscle balance, last \(balance.weeks) weeks" : "Muscle balance"
        let rows = Muscle.trainable.map { ($0, recent[$0] ?? 0) }.sorted { $0.1 / $0.0.weeklyTarget > $1.1 / $1.0.weeklyTarget }
        return Card(title) {
            ForEach(rows, id: \.0) { m, sets in
                HStack(spacing: 10) {
                    Text(m.rawValue).frame(width: 96, alignment: .leading)
                    ProgressView(value: min(sets, m.weeklyTarget), total: m.weeklyTarget).tint(sets >= m.weeklyTarget ? Theme.good : Theme.accent)
                    Text("\(Format.number(sets))/\(Format.number(m.weeklyTarget))").monospacedDigit().foregroundStyle(.secondary).frame(width: 58, alignment: .trailing)
                }
                .font(.subheadline)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(m.rawValue)
                .accessibilityValue("\(Format.number(sets)) of \(Format.number(m.weeklyTarget)) sets")
            }
            Text(span == .week ? "A secondary muscle counts as half a set." : "Average sets a week against the weekly target. A secondary muscle counts as half a set.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var lifts: some View {
        let top = model.index.sessions.keys.map { ($0, model.index.bestE1rm($0)) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.prefix(12)
        return Card("Best lifts") {
            if top.isEmpty { Text("Log a workout to see your lifts here.").foregroundStyle(.secondary) }
            ForEach(Array(top), id: \.0) { id, best in
                NavigationLink(value: model.exercise(id)) {
                    HStack {
                        Text(model.exercise(id).name)
                        Spacer()
                        Text("\(Format.number(best)) lb").foregroundStyle(.secondary).monospacedDigit()
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                    }
                    .frame(minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if !top.isEmpty { Text("Estimated one-rep max").font(.caption).foregroundStyle(.secondary) }
        }
    }
}
