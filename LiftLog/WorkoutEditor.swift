import LiftLogCore
import SwiftUI

/// Corrects a saved workout, or logs one that was not tracked at the time.
struct WorkoutEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let original: Workout
    private let isNew: Bool
    @State private var workout: Workout
    @State private var minutes: Double?
    @State private var picking = false
    @State private var confirmCancel = false

    init(editing w: Workout) {
        original = w
        isNew = false
        _workout = State(initialValue: w)
        _minutes = State(initialValue: Double(w.minutes))
    }

    init() {
        let start = Date().addingTimeInterval(-3600)
        let w = Workout(name: "Workout", startedAt: start, finishedAt: start.addingTimeInterval(3600))
        original = w
        isNew = true
        _workout = State(initialValue: w)
        _minutes = State(initialValue: 60)
    }

    private var result: Workout { workout.corrected(from: original, minutes: Int(minutes ?? 0)) }
    private var changed: Bool { workout != original || Int(minutes ?? 0) != original.minutes }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Name", text: $workout.name)
                    DatePicker("Started", selection: $workout.startedAt, in: ...Date())
                    LabeledContent("Minutes") {
                        NumberField(value: $minutes, decimal: false, label: "Minutes").frame(width: 90)
                    }
                }
                ForEach($workout.entries) { $entry in
                    EntrySection(entry: $entry, exercise: model.exercise(entry.exerciseId)) {
                        workout.entries.removeAll { $0.id == entry.id }
                    }
                }
                Section {
                    Button { picking = true } label: { Label("Add exercise", systemImage: "plus") }
                } footer: {
                    Text("Sets without reps are not saved.")
                }
            }
            .navigationTitle(isNew ? "Log past workout" : "Edit workout")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .interactiveDismissDisabled(changed)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if changed { confirmCancel = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { model.saveWorkout(result); dismiss() }
                        .disabled(result.entries.isEmpty || workout.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Discard your changes?", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
            }
            .sheet(isPresented: $picking) {
                ExercisePicker { id in
                    workout.entries.append(Entry(exerciseId: id, sets: [WorkoutSet(done: true)]))
                }
            }
        }
    }
}

private struct EntrySection: View {
    @Binding var entry: Entry
    let exercise: Exercise
    let onRemove: () -> Void

    var body: some View {
        Section(exercise.name) {
            HStack(spacing: 10) {
                Text("Type").frame(width: 76, alignment: .leading)
                Text(exercise.weightLabel).frame(maxWidth: .infinity)
                Text(exercise.repsLabel).frame(maxWidth: .infinity)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .accessibilityHidden(true)
            ForEach($entry.sets) { $item in
                HStack(spacing: 10) {
                    Menu {
                        Picker("Type", selection: $item.type) {
                            ForEach(SetType.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                    } label: {
                        Text(item.type.title).font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(width: 76, alignment: .leading).frame(minHeight: 44)
                    }
                    NumberField(value: $item.weight, placeholder: "–", label: exercise.weightLabel).frame(maxWidth: .infinity)
                    NumberField(value: reps($item), placeholder: "0", decimal: false, label: exercise.repsLabel).frame(maxWidth: .infinity)
                }
            }
            .onDelete { entry.sets.remove(atOffsets: $0) }
            Button("Add set") {
                entry.sets.append(WorkoutSet(weight: entry.sets.last?.weight, reps: entry.sets.last?.reps, done: true))
            }
            Button("Remove \(exercise.name)", role: .destructive, action: onRemove)
        }
    }

    private func reps(_ item: Binding<WorkoutSet>) -> Binding<Double?> {
        Binding(get: { item.wrappedValue.reps.map(Double.init) },
                set: { new in item.wrappedValue.reps = new.map { Int(min($0, 9999)) } })
    }
}
