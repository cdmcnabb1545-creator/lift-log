import LiftLogCore
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var month = Date()
    @State private var day: Date?
    @State private var logging = false

    var body: some View {
        let cal = model.index.calendar
        let interval = cal.dateInterval(of: .month, for: month)!
        let shown = day.flatMap { cal.dateInterval(of: .day, for: $0) } ?? interval
        let stats = model.index.stats(in: shown.start..<shown.end)
        NavigationStack {
            Page {
                calendar(cal, interval)
                if let day, !stats.isEmpty {
                    Card {
                        Text(day, format: .dateTime.weekday(.wide).month().day()).font(.headline)
                        HStack {
                            Stat(Format.short(stats.reduce(0) { $0 + $1.volume }), "lb lifted")
                            Stat("\(stats.reduce(0) { $0 + $1.exercises })", "exercises")
                            Stat("\(stats.reduce(0) { $0 + $1.sets })", "sets")
                        }
                    }
                }
                if day == nil, !stats.isEmpty { monthTotals(cal, interval) }
                ForEach(stats.reversed()) { s in
                    NavigationLink(value: s.id) { row(s) }.buttonStyle(.plain)
                }
                if stats.isEmpty {
                    ContentUnavailableView(model.index.stats.isEmpty ? "No workouts yet" : "Nothing logged",
                                           systemImage: "calendar",
                                           description: Text(model.index.stats.isEmpty ? "Finish a workout and it shows up here." : "Pick another day or month."))
                }
            }
            .navigationTitle("History")
            .navigationDestination(for: String.self) { WorkoutDetailView(id: $0) }
            .toolbar { Button { logging = true } label: { Image(systemName: "plus") }.accessibilityLabel("Log past workout") }
            .sheet(isPresented: $logging) { WorkoutEditor() }
        }
    }

    private func monthTotals(_ cal: Calendar, _ interval: DateInterval) -> some View {
        let c = model.index.compare(.month, containing: interval.start), s = c.current
        return Card {
            HStack {
                Stat(Format.short(s.volume), "lb lifted"); Stat("\(s.workouts)", s.workouts == 1 ? "workout" : "workouts")
                Stat("\(s.minutes)", "minutes"); Stat("\(s.records)", s.records == 1 ? "record" : "records")
            }
            ChangeLabel(comparison: c, than: c.partial ? "last month" : "the month before")
        }
    }

    private func row(_ s: WorkoutStat) -> some View {
        Card {
            HStack {
                Text(s.name).font(.headline)
                if !s.records.isEmpty {
                    Label("\(s.records.count)", systemImage: "trophy.fill").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                        .accessibilityLabel("\(s.records.count) records")
                }
                Spacer()
                Text(s.date, format: .dateTime.weekday().month().day()).font(.subheadline).foregroundStyle(.secondary)
            }
            Text("\(Format.short(s.volume)) lb  ·  \(s.exercises) \(s.exercises == 1 ? "exercise" : "exercises")  ·  \(s.sets) \(s.sets == 1 ? "set" : "sets")  ·  \(s.minutes) min")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func calendar(_ cal: Calendar, _ interval: DateInterval) -> some View {
        let lead = (cal.component(.weekday, from: interval.start) - cal.firstWeekday + 7) % 7
        let count = cal.range(of: .day, in: .month, for: interval.start)!.count
        let monday = cal.dateInterval(of: .weekOfYear, for: interval.start)!.start
        let isCurrent = cal.isDate(month, equalTo: Date(), toGranularity: .month)
        return Card {
            HStack {
                Button { shift(-1, cal) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel("Previous month")
                Spacer()
                Text(interval.start, format: .dateTime.month(.wide).year()).font(.headline)
                Spacer()
                Button { shift(1, cal) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.disabled(isCurrent).accessibilityLabel("Next month")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                ForEach(0..<7, id: \.self) { i in
                    Text(cal.date(byAdding: .day, value: i, to: monday)!, format: .dateTime.weekday(.narrow)).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(0..<(lead + count), id: \.self) { i in
                    if i < lead { Color.clear } else { dayCell(cal.date(byAdding: .day, value: i - lead, to: interval.start)!, i - lead + 1, cal) }
                }
            }
            Text("Small numbers are the total weight lifted that day, in pounds.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func dayCell(_ date: Date, _ n: Int, _ cal: Calendar) -> some View {
        let volume = model.index.volumeByDay[date], selected = day == date
        return Button { withAnimation(Theme.motion(.snappy)) { day = selected ? nil : date } } label: {
            VStack(spacing: 0) {
                Text("\(n)").font(.subheadline.weight(volume == nil ? .regular : .bold).monospacedDigit())
                Text(volume.map { $0 > 0 ? Format.short($0) : "✓" } ?? " ").font(.system(size: 9, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(volume == nil ? Color.primary : Theme.onAccent)
            .background(volume == nil ? Color.clear : Theme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                if selected || cal.isDateInToday(date) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(selected ? Color.primary : Theme.accent, lineWidth: 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(volume == nil && !selected)
        .accessibilityLabel(Text(date, format: .dateTime.month(.wide).day()))
        .accessibilityValue(volume.map { "\(Format.short($0)) pounds lifted" } ?? "No workout")
    }

    private func shift(_ n: Int, _ cal: Calendar) {
        withAnimation(Theme.motion(.snappy)) {
            day = nil
            month = cal.date(byAdding: .month, value: n, to: month) ?? month
        }
    }
}

struct WorkoutDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var confirmDelete = false
    @State private var editing = false

    var body: some View {
        if let w = model.data.workouts.first(where: { $0.id == id }), let s = model.index.stat(id) {
            Page {
                Card {
                    Text(w.startedAt, format: .dateTime.weekday(.wide).month().day().hour().minute()).font(.subheadline).foregroundStyle(.secondary)
                    HStack {
                        Stat(Format.short(s.volume), "lb lifted"); Stat("\(s.exercises)", "exercises")
                        Stat("\(s.sets)", "sets"); Stat("\(s.minutes)", "minutes")
                    }
                }
                if let heart = w.heart { HeartCard(heart: heart) }
                ForEach(w.entries) { e in
                    let ex = model.exercise(e.exerciseId)
                    Card {
                        HStack {
                            Text(ex.name).font(.headline)
                            Spacer()
                            if s.records.contains(where: { $0.exerciseId == e.exerciseId }) {
                                Label("Record", systemImage: "trophy.fill").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                            }
                        }
                        ForEach(e.sets) { set in
                            HStack {
                                Text(set.type.title).foregroundStyle(.secondary)
                                Spacer()
                                Text(set.text(for: ex))
                                if let rpe = set.rpe { Text("RPE \(Format.number(rpe))").foregroundStyle(.secondary) }
                            }
                            .font(.subheadline.monospacedDigit())
                        }
                        if !e.notes.isEmpty { Text(e.notes).font(.footnote).foregroundStyle(.secondary) }
                    }
                }
                Button("Repeat this workout") { model.repeatWorkout(w) }.buttonStyle(PrimaryButtonStyle()).disabled(model.active != nil)
            }
            .navigationTitle(w.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Edit") { editing = true }
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }.accessibilityLabel("Delete workout")
            }
            .sheet(isPresented: $editing) { WorkoutEditor(editing: w) }
            .confirmationDialog("Delete this workout?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    dismiss()
                    model.change { $0.workouts.removeAll { $0.id == id } }
                }
            } message: { Text("This can't be undone.") }
        } else {
            ContentUnavailableView("Workout not found", systemImage: "questionmark")
        }
    }
}
