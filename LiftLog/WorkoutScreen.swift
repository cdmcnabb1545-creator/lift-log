import LiftLogCore
import SwiftUI

struct WorkoutScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let w = model.active {
            ActiveWorkoutView(workout: w)
        } else if let s = model.summary {
            SummaryView(stat: s)
        } else {
            Color.clear.onAppear { model.showWorkout = false }
        }
    }
}

struct ActiveWorkoutView: View {
    @Environment(AppModel.self) private var model
    let workout: Workout
    @State private var picking = false
    @State private var confirmDiscard = false
    @State private var confirmEmpty = false
    @FocusState private var focus: SetField?

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Page {
                    header
                    ForEach(workout.entries) { entry in
                        EntryCard(entry: entry, focus: $focus).id(entry.id)
                    }
                    Button { picking = true } label: {
                        Label("Add exercise", systemImage: "plus").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .background(Theme.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Button("Finish workout") { finish() }
                        .buttonStyle(PrimaryButtonStyle())
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: workout.entries.count) { old, new in
                    if new > old, let id = workout.entries.last?.id { withAnimation(Theme.motion()) { proxy.scrollTo(id, anchor: .top) } }
                }
            }
            .navigationTitle(workout.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { model.showWorkout = false } label: { Image(systemName: "chevron.down") }.accessibilityLabel("Minimize workout")
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Finish workout", systemImage: "checkmark") { finish() }
                        Button("Discard workout", systemImage: "trash", role: .destructive) { confirmDiscard = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                        .accessibilityLabel("Workout options")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }
                }
            }
            .safeAreaInset(edge: .bottom) { if focus == nil, let rest = model.rest { RestBar(rest: rest) } }
            .animation(Theme.motion(.snappy), value: model.rest == nil)
            .sheet(isPresented: $picking) { ExercisePicker { model.addExercise($0) } }
            .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { model.discardWorkout() }
            } message: { Text("Nothing from it will be saved.") }
            .alert("No sets are checked off", isPresented: $confirmEmpty) {
                Button("Keep going", role: .cancel) {}
                Button("Discard workout", role: .destructive) { model.discardWorkout() }
            } message: { Text("Check off a set to save this workout.") }
        }
    }

    private func finish() {
        if workout.doneSets == 0 { confirmEmpty = true; return }
        focus = nil
        withAnimation(Theme.motion()) { model.finishWorkout() }
    }

    private var header: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(workout.startedAt, style: .timer)
                    .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel("Workout time")
                Spacer()
            }
            LiveHeartRow()
            HStack {
                Stat(Format.short(workout.volume(cardio: model.cardioIds)), "lb lifted")
                Stat("\(workout.doneSets)/\(workout.totalSets)", "sets")
                Stat("\(workout.entries.count)", workout.entries.count == 1 ? "exercise" : "exercises")
            }
            ProgressView(value: Double(workout.doneSets), total: Double(max(workout.totalSets, 1)))
                .animation(Theme.motion(.snappy), value: workout.doneSets)
        }
    }
}

struct SetField: Hashable {
    enum Kind: Hashable { case weight, reps, rpe }
    let set: String
    let kind: Kind
}

private struct EntryCard: View {
    @Environment(AppModel.self) private var model
    let entry: Entry
    var focus: FocusState<SetField?>.Binding
    @State private var showDetail = false
    @State private var showPlates = false

    var body: some View {
        let ex = model.exercise(entry.exerciseId)
        Card {
            HStack(spacing: 10) {
                Button { showDetail = true } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(ex.name).font(.headline).multilineTextAlignment(.leading)
                            Image(systemName: "play.circle.fill").foregroundStyle(Theme.accent)
                        }
                        Text(([ex.muscle] + ex.secondary).map(\.rawValue).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the demonstration and muscles")
                if entry.isComplete { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good).accessibilityLabel("Complete") }
                menu(ex)
            }
            if let last = model.index.sessions[entry.exerciseId]?.last {
                Text("Last: " + last.sets.map(\.shortText).joined(separator: ", "))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Text("Set").frame(width: 44)
                    Text(ex.weightLabel).frame(maxWidth: .infinity)
                    Text(ex.repsLabel).frame(maxWidth: .infinity)
                    Text("RPE").frame(maxWidth: .infinity)
                    Color.clear.frame(width: 48, height: 1)
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .accessibilityHidden(true)
                ForEach(Array(entry.sets.enumerated()), id: \.element.id) { i, set in
                    SetRow(entryId: entry.id, set: set, number: entry.sets.prefix(i + 1).count { $0.type != .warmup }, exercise: ex, focus: focus)
                }
            }
            HStack {
                Button { addSet() } label: { Label("Set", systemImage: "plus") }.buttonStyle(QuietButtonStyle())
                if ex.equipment == .barbell {
                    Button("Warm-up") { addWarmups() }.buttonStyle(QuietButtonStyle()).disabled(warmups.isEmpty)
                    Button("Plates") { showPlates = true }.buttonStyle(QuietButtonStyle())
                }
            }
            TextField("Notes", text: Binding(get: { entry.notes }, set: { new in model.updateEntry(entry.id) { $0.notes = new } }))
                .font(.subheadline)
        }
        .sheet(isPresented: $showDetail) {
            NavigationStack { ExerciseDetailView(exercise: ex).toolbar { Button("Done") { showDetail = false } } }
        }
        .sheet(isPresented: $showPlates) { PlateSheet(weight: workWeight).presentationDetents([.medium]) }
    }

    private var workWeight: Double { entry.sets.filter { $0.type != .warmup }.compactMap(\.weight).max() ?? 0 }
    private var warmups: [WorkoutSet] { Strength.warmups(for: workWeight, bar: model.data.settings.bar) }

    private func addWarmups() {
        let new = warmups
        withAnimation(Theme.motion(.snappy)) {
            // Warm-ups already done stay as they are.
            model.updateEntry(entry.id) { e in
                let kept = e.sets.filter { $0.type == .warmup && $0.done }
                let doneWeights = Set(kept.compactMap(\.weight))
                e.sets = kept + new.filter { !doneWeights.contains($0.weight ?? 0) } + e.sets.filter { $0.type != .warmup }
            }
        }
    }

    private func addSet() {
        let last = entry.sets.last
        withAnimation(Theme.motion(.snappy)) { model.updateEntry(entry.id) { $0.sets.append(WorkoutSet(weight: last?.weight, reps: last?.reps)) } }
    }

    private func menu(_ ex: Exercise) -> some View {
        Menu {
            Button("Move up", systemImage: "arrow.up") { withAnimation(Theme.motion()) { model.moveEntry(entry.id, by: -1) } }
            Button("Move down", systemImage: "arrow.down") { withAnimation(Theme.motion()) { model.moveEntry(entry.id, by: 1) } }
            Button("Remove \(ex.name)", systemImage: "trash", role: .destructive) {
                withAnimation(Theme.motion()) { model.editActive { $0.entries.removeAll { $0.id == entry.id } } }
            }
        } label: {
            Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Options for \(ex.name)")
    }
}

private struct SetRow: View {
    @Environment(AppModel.self) private var model
    let entryId: String
    let set: WorkoutSet
    let number: Int
    let exercise: Exercise
    var focus: FocusState<SetField?>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                Picker("Type", selection: Binding(get: { set.type }, set: { new in edit { $0.type = new } })) {
                    Text("Working").tag(SetType.normal); Text("Warm-up").tag(SetType.warmup)
                    Text("Drop set").tag(SetType.drop); Text("To failure").tag(SetType.failure)
                }
                Button("Delete set", systemImage: "trash", role: .destructive) {
                    withAnimation(Theme.motion(.snappy)) { model.updateEntry(entryId) { $0.sets.removeAll { $0.id == set.id } } }
                }
            } label: {
                Text(set.type.badge ?? "\(number)").font(.subheadline.weight(.bold))
                    .foregroundStyle(set.type == .normal ? Color.primary : Theme.accent)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Set \(number) options")
            field(.weight, Binding(get: { set.weight }, set: { new in edit { $0.weight = new } }), exercise.weightLabel, "–", true)
            field(.reps, Binding(get: { set.reps.map(Double.init) }, set: { new in edit { $0.reps = new.map { Int(min($0, 9999)) } } }), exercise.repsLabel, "0", false)
            field(.rpe, Binding(get: { set.rpe }, set: { new in edit { $0.rpe = new.map { min($0, 10) } } }), "RPE", "–", true)
            Button {
                if model.toggle(set.id) {
                    if focus.wrappedValue?.set == set.id { focus.wrappedValue = nil }
                } else {
                    focus.wrappedValue = SetField(set: set.id, kind: .reps)
                }
            } label: {
                Image(systemName: "checkmark").font(.headline)
                    .foregroundStyle(set.done ? Color.white : Color.secondary)
                    .frame(width: 48, height: 44)
                    .background(set.done ? Theme.good : Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(set.done ? "Set \(number) done" : "Mark set \(number) done")
            .sensoryFeedback(.success, trigger: set.done) { _, now in now }
        }
        .background(set.done ? Theme.good.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .animation(Theme.motion(.snappy(duration: 0.2)), value: set.done)
    }

    private func edit(_ change: (inout WorkoutSet) -> Void) { model.updateSet(entryId, set.id, change) }

    private func field(_ kind: SetField.Kind, _ value: Binding<Double?>, _ label: String, _ placeholder: String, _ decimal: Bool) -> some View {
        NumberField(value: value, placeholder: placeholder, decimal: decimal, label: "\(label), set \(number)")
            .focused(focus, equals: SetField(set: set.id, kind: kind))
            .frame(maxWidth: .infinity)
    }
}

/// A number box that keeps what is being typed, such as "187.", until it reads as a number.
struct NumberField: View {
    @Binding var value: Double?
    var placeholder = "0"
    var decimal = true
    let label: String
    @State private var text = ""

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .multilineTextAlignment(.center)
            .font(.body.weight(.semibold).monospacedDigit())
            .frame(minHeight: 44)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityLabel(label)
            .onAppear { text = value.map(Format.number) ?? "" }
            .onChange(of: text) { _, new in
                let parsed = Self.parse(new)
                if parsed != value { value = parsed }
            }
            .onChange(of: value) { _, new in
                if Self.parse(text) != new { text = new.map(Format.number) ?? "" }
            }
    }

    /// Accepts a comma for the many regions whose keypad has one.
    static func parse(_ s: String) -> Double? {
        guard let d = Double(s.replacingOccurrences(of: ",", with: ".")), d.isFinite, d >= 0 else { return nil }
        return min(d, 99_999)
    }
}

private struct RestBar: View {
    @Environment(AppModel.self) private var model
    let rest: RestTimer

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "timer")
                Text("Rest").font(.subheadline)
                Text(timerInterval: rest.start...max(rest.start, rest.end), countsDown: true).font(.title2.weight(.bold).monospacedDigit())
                Spacer()
                Button("−15") { model.adjustRest(-15) }.accessibilityLabel("15 seconds less")
                Button("+15") { model.adjustRest(15) }.accessibilityLabel("15 seconds more")
                Button("Skip") { model.stopRest() }
            }
            .buttonStyle(RestButtonStyle())
            ProgressView(timerInterval: rest.start...max(rest.start, rest.end), countsDown: true) {} currentValueLabel: {}
                .tint(Theme.onAccent)
        }
        .foregroundStyle(Theme.onAccent)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 12).padding(.bottom, 6)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private struct RestButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.font(.subheadline.weight(.bold))
                .padding(.horizontal, 12).frame(minHeight: 44)
                .background(Theme.onAccent.opacity(configuration.isPressed ? 0.3 : 0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
}

private struct PlateSheet: View {
    @Environment(AppModel.self) private var model
    @State private var weight: Double?

    init(weight: Double) { _weight = State(initialValue: weight > 0 ? weight : nil) }

    var body: some View {
        let bar = model.data.settings.bar
        let result = Strength.plates(for: weight ?? 0, bar: bar)
        VStack(spacing: 20) {
            Text("Plates").font(.title2.weight(.bold))
            NumberField(value: $weight, placeholder: "Total weight", label: "Total weight in pounds").frame(width: 160)
            HStack(spacing: 3) {
                Capsule().fill(Theme.paint(.far)).frame(width: 60, height: 8)
                ForEach(Array(result.perSide.enumerated()), id: \.offset) { _, p in
                    RoundedRectangle(cornerRadius: 4).fill(Theme.accent)
                        .frame(width: 22, height: 34 + p * 1.4)
                        .overlay(Text(Format.number(p)).font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.onAccent).fixedSize())
                }
                Capsule().fill(Theme.paint(.far)).frame(width: 30, height: 8)
            }
            .frame(height: 100)
            .accessibilityHidden(true)
            Text(result.perSide.isEmpty ? "Just the \(Format.number(bar)) lb bar" : "Each side: " + result.perSide.map(Format.number).joined(separator: " + "))
                .font(.headline)
            if result.leftover > 0 {
                Text("\(Format.number(result.leftover)) lb can't be made with standard plates.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding()
    }
}

private struct SummaryView: View {
    @Environment(AppModel.self) private var model
    let stat: WorkoutStat

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: stat.records.isEmpty ? "checkmark.circle.fill" : "trophy.fill")
                    .font(.system(size: 60)).foregroundStyle(stat.records.isEmpty ? Theme.good : Theme.accent)
                    .symbolEffect(.bounce, value: stat.id)
                    .padding(.top, 40)
                Text(stat.records.isEmpty ? "\(stat.name) saved" : stat.records.count == 1 ? "New record" : "\(stat.records.count) new records")
                    .font(.largeTitle.weight(.bold))
                Card {
                    HStack {
                        Stat(Format.short(stat.volume), "lb lifted"); Stat("\(stat.exercises)", "exercises")
                        Stat("\(stat.sets)", "sets"); Stat("\(stat.minutes)", "minutes")
                    }
                }
                if let heart = model.data.workouts.last(where: { $0.id == stat.id })?.heart { HeartCard(heart: heart) }
                if !stat.records.isEmpty {
                    Card("Estimated one-rep max") { ForEach(stat.records) { RecordRow(record: $0) } }
                }
                Card("Muscles worked") {
                    BodyMapView(summary: stat.muscleSets.keys.map(\.rawValue).sorted().joined(separator: ", ")) { m in
                        stat.muscleSets[m].map { Theme.accent.opacity(0.35 + min($0 / 6, 1) * 0.65) }
                    }
                    .frame(maxHeight: 260)
                    ForEach(Muscle.trainable.filter { stat.muscleSets[$0] != nil }.sorted { stat.muscleSets[$0]! > stat.muscleSets[$1]! }) { m in
                        LabeledContent(m.rawValue, value: "\(Format.number(stat.muscleSets[m] ?? 0)) sets").font(.subheadline)
                    }
                    Text("A secondary muscle counts as half a set.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) {
            Button("Done") { model.showWorkout = false }.buttonStyle(PrimaryButtonStyle()).padding(16)
        }
        .sensoryFeedback(.success, trigger: stat.id)
    }
}

struct RecordRow: View {
    @Environment(AppModel.self) private var model
    let record: PersonalRecord

    var body: some View {
        HStack {
            Text(model.exercise(record.exerciseId).name)
            Spacer()
            Text("\(Format.number(record.e1rm)) lb").fontWeight(.semibold)
            Text("+\(Format.number(record.e1rm - record.previous))").foregroundStyle(Theme.good)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}
