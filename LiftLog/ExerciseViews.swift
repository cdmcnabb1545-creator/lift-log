import Charts
import LiftLogCore
import SwiftUI

/// Search and muscle filter shared by the library and the picker.
private struct ExerciseFilter {
    var query = ""
    var group: MuscleGroup?

    func apply(_ all: [Exercise]) -> [(Muscle, [Exercise])] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let hits = all.filter { ex in
            (group == nil || ex.muscle.group == group)
                && (q.isEmpty || ex.name.localizedCaseInsensitiveContains(q) || ex.muscle.rawValue.localizedCaseInsensitiveContains(q)
                    || ex.muscle.group.rawValue.localizedCaseInsensitiveContains(q))
        }
        let groups = Dictionary(grouping: hits, by: \.muscle)
        return Muscle.allCases.compactMap { m in groups[m].map { (m, $0.sorted { $0.name < $1.name }) } }
    }
}

private struct GroupChips: View {
    @Binding var group: MuscleGroup?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", nil)
                ForEach(MuscleGroup.allCases.filter { $0 != .other }) { chip($0.rawValue, $0) }
            }
            .padding(.horizontal, 16)
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func chip(_ title: String, _ g: MuscleGroup?) -> some View {
        Button(title) { withAnimation(.snappy) { group = g } }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14).frame(minHeight: 44)
            .foregroundStyle(group == g ? Theme.onAccent : Color.primary)
            .background(group == g ? Theme.accent : Theme.raised, in: Capsule())
            .buttonStyle(.plain)
            .accessibilityAddTraits(group == g ? .isSelected : [])
    }
}

private struct ExerciseRow: View {
    let exercise: Exercise

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(exercise.name)
            Text(exercise.equipment == .none ? "No equipment" : exercise.equipment.rawValue)
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ExerciseLibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var filter = ExerciseFilter()
    @State private var creating = false

    var body: some View {
        let groups = filter.apply(model.data.exercises)
        NavigationStack {
            List {
                GroupChips(group: $filter.group)
                ForEach(groups, id: \.0) { muscle, list in
                    Section(muscle.rawValue) {
                        ForEach(list) { ex in
                            NavigationLink(value: ex) { ExerciseRow(exercise: ex) }
                                .deleteDisabled(ex.builtin)
                        }
                        .onDelete { rows in
                            let ids = Set(rows.map { list[$0].id })
                            model.change { d in
                                d.exercises.removeAll { ids.contains($0.id) && !$0.builtin }
                                for i in d.routines.indices { d.routines[i].exerciseIds.removeAll(where: ids.contains) }
                            }
                        }
                        .listRowBackground(Theme.card)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .overlay { if groups.isEmpty { ContentUnavailableView.search } }
            .searchable(text: $filter.query, prompt: "Search exercises")
            .navigationTitle("Exercises")
            .navigationDestination(for: Exercise.self) { ExerciseDetailView(exercise: $0) }
            .toolbar { Button { creating = true } label: { Image(systemName: "plus") }.accessibilityLabel("New exercise") }
            .sheet(isPresented: $creating) { NewExerciseView(name: filter.query) { _ in } }
        }
    }
}

struct ExercisePicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var hidden: Set<String> = []
    let onPick: (String) -> Void
    @State private var filter = ExerciseFilter()
    @State private var creating = false

    var body: some View {
        let groups = filter.apply(model.data.exercises.filter { !hidden.contains($0.id) })
        NavigationStack {
            List {
                GroupChips(group: $filter.group)
                ForEach(groups, id: \.0) { muscle, list in
                    Section(muscle.rawValue) {
                        ForEach(list) { ex in
                            Button { onPick(ex.id); dismiss() } label: { ExerciseRow(exercise: ex).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                Button { creating = true } label: { Label("Create an exercise", systemImage: "plus") }
            }
            .searchable(text: $filter.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search exercises")
            .navigationTitle("Add exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .sheet(isPresented: $creating) { NewExerciseView(name: filter.query) { onPick($0); dismiss() } }
        }
    }
}

private struct NewExerciseView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var name: String
    let onCreate: (String) -> Void
    @State private var muscle = Muscle.chest
    @State private var secondary: Set<Muscle> = []
    @State private var equipment = Equipment.barbell

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Picker("Equipment", selection: $equipment) { ForEach(Equipment.allCases) { Text($0.rawValue).tag($0) } }
                Picker("Primary muscle", selection: $muscle) { ForEach(Muscle.allCases) { Text($0.rawValue).tag($0) } }
                Section("Secondary muscles") {
                    ForEach(Muscle.trainable.filter { $0 != muscle }) { m in
                        Toggle(m.rawValue, isOn: Binding(get: { secondary.contains(m) }, set: { on in
                            if on { secondary.insert(m) } else { secondary.remove(m) }
                        }))
                    }
                }
            }
            .navigationTitle("New exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let ex = Exercise(name: name.trimmingCharacters(in: .whitespaces), muscle: muscle,
                                          secondary: Muscle.trainable.filter { secondary.contains($0) && $0 != muscle }, equipment: equipment)
                        model.change { $0.exercises.append(ex) }
                        dismiss()
                        onCreate(ex.id)
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct ExerciseDetailView: View {
    @Environment(AppModel.self) private var model
    let exercise: Exercise

    var body: some View {
        let sessions = model.index.sessions[exercise.id] ?? []
        Page {
            if Demos.demo(for: exercise.id) != nil {
                Card { DemoView(exercise: exercise).frame(maxWidth: .infinity).frame(height: 260) }
            }
            Card("Muscles") { MuscleTargets(exercise: exercise) }
            if let cues = Seeds.cues[exercise.id] {
                Card("Form") {
                    ForEach(Array(cues.enumerated()), id: \.offset) { i, cue in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(i + 1)").font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent)
                            Text(cue).font(.subheadline)
                        }
                    }
                }
            }
            if !sessions.isEmpty { records(sessions) }
        }
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func records(_ sessions: [ExerciseSession]) -> some View {
        let best = model.index.bestE1rm(exercise.id), maxes = model.index.repMaxes(exercise.id)
        Card("Your numbers") {
            HStack {
                if best > 0 {
                    Stat(Format.number(best), "best 1RM, est.")
                    Stat(Format.number(sessions.map(\.topWeight).max() ?? 0), "heaviest lb")
                } else {
                    Stat("\(sessions.flatMap(\.sets).compactMap(\.reps).max() ?? 0)", "best \(exercise.repsLabel.lowercased())")
                }
                Stat("\(sessions.count)", sessions.count == 1 ? "session" : "sessions")
            }
            if best > 0, sessions.count > 1 {
                Chart(sessions.suffix(40)) { s in
                    LineMark(x: .value("Date", s.date), y: .value("Pounds", s.bestE1rm)).interpolationMethod(.monotone)
                    PointMark(x: .value("Date", s.date), y: .value("Pounds", s.bestE1rm)).symbolSize(20)
                }
                .foregroundStyle(Theme.accent)
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 170)
                Text("Estimated one-rep max, in pounds").font(.caption).foregroundStyle(.secondary)
            }
        }
        if !maxes.isEmpty {
            Card("Rep records") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                    ForEach(maxes, id: \.reps) { m in
                        VStack(spacing: 2) {
                            Text(Format.number(m.weight)).font(.headline.monospacedDigit())
                            Text("\(m.reps) rep\(m.reps == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}
