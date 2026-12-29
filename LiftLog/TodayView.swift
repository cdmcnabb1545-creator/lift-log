import LiftLogCore
import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var picked: Muscle?
    @State private var showSettings = false
    @State private var editing: Routine?
    /// Set when the user swaps the suggested day for another one.
    @State private var override: SplitDay?

    private var suggestion: Suggestion {
        if let override, model.data.settings.split.days.contains(override) {
            return Suggester.plan(override, exercises: model.data.library, index: model.index)
        }
        return model.suggestion
    }

    var body: some View {
        NavigationStack {
            Page {
                suggested
                todayTotals
                HealthTodayCard()
                week
                recovery
                routines
            }
            .navigationTitle("Today")
            .toolbar {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(item: $editing) { RoutineEditor(routine: $0) }
        }
    }

    private var suggested: some View {
        let s = suggestion
        return Card {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Suggested").font(.subheadline).foregroundStyle(.secondary)
                    Text(s.day.rawValue).font(.largeTitle.weight(.bold))
                }
                Spacer()
                Menu {
                    if model.data.settings.split.days.count > 1 {
                        Section("Train something else") {
                            ForEach(model.data.settings.split.days) { day in
                                Button { withAnimation(Theme.motion(.snappy)) { override = day } } label: {
                                    if day == s.day { Label(day.rawValue, systemImage: "checkmark") } else { Text(day.rawValue) }
                                }
                            }
                        }
                    }
                    Picker("Split", selection: Binding(get: { model.data.settings.split }, set: { new in
                        override = nil
                        model.change { $0.settings.split = new }
                    })) {
                        ForEach(Split.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                } label: {
                    Label("Change", systemImage: "slider.horizontal.3").font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .background(Theme.raised, in: Capsule())
                }
            }
            Text(s.reason).font(.subheadline).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(s.exerciseIds, id: \.self) { id in
                    let ex = model.exercise(id)
                    HStack {
                        Text(ex.name)
                        if id == s.newExerciseId {
                            Text("New").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                        }
                        Spacer()
                        Text(ex.muscle.rawValue).foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
            }
            Button(model.active == nil ? "Start \(s.day.rawValue)" : "Return to workout") { model.start(s) }
                .buttonStyle(PrimaryButtonStyle())
        }
    }

    @ViewBuilder private var todayTotals: some View {
        let t = model.index.today()
        if t.workouts > 0 {
            Card("Done today") {
                HStack {
                    Stat(Format.short(t.volume), "lb lifted")
                    Stat("\(t.exercises)", t.exercises == 1 ? "exercise" : "exercises")
                    Stat("\(t.sets)", "sets")
                    Stat("\(t.minutes)", "minutes")
                }
            }
        }
    }

    private var week: some View {
        let cal = model.index.calendar, now = Date()
        let start = cal.dateInterval(of: .weekOfYear, for: now)!.start
        let trained = Set(model.index.stats.suffix(30).map(\.day))
        let count = model.index.compare(.weekOfYear, containing: now).current.workouts
        let goal = model.data.settings.weeklyGoal, streak = model.index.weekStreak(goal: goal)
        return Card {
            HStack(alignment: .firstTextBaseline) {
                Text("\(count) of \(goal) workouts this week").font(.headline)
                Spacer()
                if streak > 0 {
                    Label("\(streak) wk", systemImage: "flame.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                        .accessibilityLabel("\(streak) week streak")
                }
            }
            HStack {
                ForEach(0..<7, id: \.self) { i in
                    let day = cal.date(byAdding: .day, value: i, to: start)!
                    let hit = trained.contains(day), today = cal.isDate(day, inSameDayAs: now)
                    VStack(spacing: 6) {
                        Text(day, format: .dateTime.weekday(.narrow)).font(.caption).foregroundStyle(.secondary)
                        ZStack {
                            Circle().fill(hit ? Theme.accent : Theme.raised)
                            if today { Circle().strokeBorder(Theme.accent, lineWidth: 2) }
                            if hit { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Theme.onAccent) }
                        }
                        .frame(width: 34, height: 34)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide)))
                    .accessibilityValue(hit ? "Trained" : "No workout")
                }
            }
        }
    }

    private var recovery: some View {
        let behind = model.index.underTrained()
        return Card("Muscle recovery") {
            BodyMapView(selected: picked, summary: Muscle.trainable.map { "\($0.rawValue) \(model.index.recovery($0).title)" }.joined(separator: ", ")) {
                Theme.recovery(model.index.recovery($0))
            } onTap: { m in
                withAnimation(Theme.motion(.snappy)) { picked = picked == m ? nil : m }
            }
            .frame(maxHeight: 300)
            .sensoryFeedback(.selection, trigger: picked)
            HStack(spacing: 14) {
                ForEach(Recovery.allCases, id: \.self) { r in
                    HStack(spacing: 5) {
                        Circle().fill(Theme.recovery(r)).frame(width: 8, height: 8)
                        Text(["Tired", "Recovering", "Almost", "Ready"][r.rawValue])
                    }
                }
            }
            .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            if let picked {
                let sets = model.index.recentMuscleSets()[picked] ?? 0
                Text("\(picked.rawValue): \(lastTrained(picked)). \(Format.number(sets)) of \(Format.number(picked.weeklyTarget)) sets in the last 7 days.")
                    .font(.subheadline)
            } else if !model.index.stats.isEmpty, !behind.isEmpty {
                Text("Needs work: " + behind.prefix(4).map(\.muscle.rawValue).joined(separator: ", ")).font(.subheadline)
            } else {
                Text("Tap a muscle for details.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func lastTrained(_ m: Muscle) -> String {
        switch model.index.daysSince(m) {
        case nil: "not trained yet"
        case 0?: "worked today"
        case 1?: "worked yesterday"
        case let d?: "worked \(d) days ago"
        }
    }

    private var routines: some View {
        Card("Routines") {
            VStack(spacing: 0) {
                ForEach(model.data.routines) { r in
                    HStack {
                        Button { editing = r } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.name).font(.body.weight(.semibold))
                                Text("\(r.exerciseIds.count) \(r.exerciseIds.count == 1 ? "exercise" : "exercises")").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Edits this routine")
                        Button("Start") { model.start(r) }
                            .buttonStyle(QuietButtonStyle())
                            .disabled(model.active != nil || r.exerciseIds.isEmpty)
                    }
                    .padding(.vertical, 6)
                    Divider()
                }
            }
            HStack {
                Button { model.start(name: "Workout") } label: { Label("Empty workout", systemImage: "plus") }
                    .buttonStyle(QuietButtonStyle()).disabled(model.active != nil)
                Button("New routine") { editing = Routine(name: "") }.buttonStyle(QuietButtonStyle())
            }
        }
    }
}

struct RoutineEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var routine: Routine
    @State private var picking = false
    private var exists: Bool { model.data.routines.contains { $0.id == routine.id } }

    var body: some View {
        NavigationStack {
            List {
                TextField("Routine name", text: $routine.name).font(.headline)
                Section {
                    ForEach(routine.exerciseIds, id: \.self) { id in
                        HStack {
                            Text(model.exercise(id).name)
                            Spacer()
                            NumberField(value: Binding(get: { routine.targetReps[id].map(Double.init) },
                                                       set: { routine.targetReps[id] = $0.flatMap { $0 > 0 ? Int($0) : nil } }),
                                        placeholder: "Reps", decimal: false, label: "Target reps for \(model.exercise(id).name)")
                                .frame(width: 64)
                        }
                    }
                    .onMove { routine.exerciseIds.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { routine.exerciseIds.remove(atOffsets: $0) }
                    Button { picking = true } label: { Label("Add exercise", systemImage: "plus") }
                } footer: {
                    Text("Hit the target reps on every set and the next workout adds weight.")
                }
                if exists {
                    Button("Delete routine", role: .destructive) {
                        model.change { $0.routines.removeAll { $0.id == routine.id } }
                        dismiss()
                    }
                }
            }
            .navigationTitle(exists ? "Edit routine" : "New routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.change { d in
                            if let i = d.routines.firstIndex(where: { $0.id == routine.id }) { d.routines[i] = routine } else { d.routines.append(routine) }
                        }
                        dismiss()
                    }
                    .disabled(routine.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .sheet(isPresented: $picking) {
                ExercisePicker(hidden: Set(routine.exerciseIds)) { routine.exerciseIds.append($0) }
            }
        }
    }
}
