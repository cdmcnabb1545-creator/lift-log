import Charts
import LiftLogCore
import SwiftUI
import UniformTypeIdentifiers

struct BodyView: View {
    @Environment(AppModel.self) private var model
    @State private var logging = false

    var body: some View {
        let entries = model.data.bodyweights.sorted { $0.date < $1.date }
        let settings = model.data.settings
        NavigationStack {
            Page {
                if let last = entries.last, let first = entries.first {
                    Card("Weight") {
                        HStack {
                            Stat(Format.number(last.weight), "lb now")
                            Stat((last.weight > first.weight ? "+" : "") + Format.number(Strength.round1(last.weight - first.weight)), "lb change")
                            if let fat = last.bodyFat { Stat("\(Format.number(fat))%", "body fat") }
                            if let muscle = last.muscle { Stat(Format.number(muscle), "lb muscle") }
                        }
                        if entries.count > 1 {
                            Chart(entries.suffix(90)) { e in
                                LineMark(x: .value("Date", DayKey.date(e.date) ?? .distantPast), y: .value("Pounds", e.weight)).interpolationMethod(.monotone)
                            }
                            .foregroundStyle(Theme.accent)
                            .chartYScale(domain: .automatic(includesZero: false))
                            .dateLabels(entries.suffix(90).compactMap { DayKey.date($0.date) })
                            .frame(height: 170)
                        }
                    }
                } else {
                    ContentUnavailableView("No weight logged", systemImage: "scalemass", description: Text("Log your weight to see it change over time."))
                }
                Button("Log weight") { logging = true }.buttonStyle(PrimaryButtonStyle())
                HealthCard()
                Card("About you") {
                    HStack {
                        Text("Height")
                        Spacer()
                        Picker("Height", selection: Binding(get: { settings.heightInches.map { Int($0) } }, set: { new in model.change { $0.settings.heightInches = new.map(Double.init) } })) {
                            Text("Not set").tag(Int?.none)
                            ForEach(48...90, id: \.self) { Text("\($0 / 12) ft \($0 % 12) in").tag(Int?.some($0)) }
                        }
                    }
                    HStack {
                        Text("Activity")
                        Spacer()
                        Picker("Activity", selection: Binding(get: { settings.activity }, set: { new in model.change { $0.settings.activity = new } })) {
                            ForEach(ActivityLevel.allCases) { Text($0.title).tag($0) }
                        }
                        .fixedSize()
                    }
                    if let last = entries.last {
                        let bmi = settings.heightInches.flatMap { BodyMath.bmi(pounds: last.weight, inches: $0) }
                        let kcal = BodyMath.maintenanceCalories(pounds: last.weight, bodyFat: last.bodyFat, activity: settings.activity)
                        if bmi != nil || kcal != nil {
                            Divider()
                            HStack {
                                if let bmi { Stat(Format.number(bmi), "BMI") }
                                if let kcal { Stat("\(kcal)", "calories to maintain, est.") }
                            }
                        }
                        if kcal == nil { Text("Add body fat when you log your weight to estimate daily calories.").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                if !entries.isEmpty {
                    Card("Log") {
                        ForEach(entries.reversed().prefix(30)) { e in
                            HStack {
                                Text(DayKey.date(e.date) ?? .distantPast, format: .dateTime.month().day().year())
                                Spacer()
                                Text("\(Format.number(e.weight)) lb").monospacedDigit()
                                if let fat = e.bodyFat { Text("\(Format.number(fat))%").foregroundStyle(.secondary).monospacedDigit() }
                                if let muscle = e.muscle { Text("\(Format.number(muscle)) lb muscle").foregroundStyle(.secondary).monospacedDigit() }
                                Menu {
                                    Button("Delete", systemImage: "trash", role: .destructive) { model.change { $0.bodyweights.removeAll { $0.id == e.id } } }
                                } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle()) }
                                    .accessibilityLabel("Options")
                            }
                            .font(.subheadline)
                        }
                    }
                }
            }
            .navigationTitle("Body")
            .sheet(isPresented: $logging) { LogWeightView().presentationDetents([.medium]) }
        }
    }
}

private struct LogWeightView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var weight: Double?
    @State private var fat: Double?
    @State private var muscle: Double?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                    field("Weight (lb)", $weight, hint: model.data.lastBody { $0.weight }, label: "Weight in pounds")
                    field("Body fat (%)", $fat, hint: model.data.lastBody { $0.bodyFat }, label: "Body fat percent, optional")
                    field("Muscle (lb)", $muscle, hint: model.data.lastBody { $0.muscle }, label: "Muscle in pounds, optional")
                } footer: { Text("Gray numbers are your last entry. Body fat and muscle are optional.") }
            }
            .navigationTitle("Log weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let entry = BodyEntry(date: DayKey.string(date), weight: weight ?? 0, bodyFat: fat.flatMap { (1...75).contains($0) ? $0 : nil },
                                              muscle: muscle.flatMap { $0 > 0 ? $0 : nil })
                        model.change { $0.logBody(entry) }
                        dismiss()
                    }
                    .disabled((weight ?? 0) <= 0)
                }
            }
        }
    }

    private func field(_ title: String, _ value: Binding<Double?>, hint: String, label: String) -> some View {
        LabeledContent(title) { NumberField(value: value, placeholder: hint, label: label).frame(width: 100) }
    }
}

struct ExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var export: ExportFile?
    @State private var exportType = UTType.json
    @State private var exporting = false
    @State private var importing = false
    @State private var incoming: AppData?
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Training") {
                    Picker("Split", selection: bind(\.split)) { ForEach(Split.allCases) { Text($0.title).tag($0) } }
                    Stepper("Weekly goal: \(model.data.settings.weeklyGoal) workouts", value: bind(\.weeklyGoal), in: 1...14)
                    Stepper("Rest timer: \(Format.clock(model.data.settings.restSeconds))", value: bind(\.restSeconds), in: 15...600, step: 15)
                    Stepper("Add weight by: \(Format.number(model.data.settings.increment)) lb", value: bind(\.increment), in: 2.5...20, step: 2.5)
                    Stepper("Bar: \(Format.number(model.data.settings.bar)) lb", value: bind(\.bar), in: 0...65, step: 5)
                }
                if model.health.isAvailable {
                    Section {
                        Toggle("Apple Watch and Health", isOn: Binding(get: { model.health.isOn }, set: { on in
                            if on { Task { message = await model.health.connect() } } else { model.disconnectHealth() }
                        }))
                        Stepper("Max heart rate: \(model.maxHeartRate)", value: Binding(get: { model.maxHeartRate }, set: { new in
                            model.change { $0.settings.maxHeartRate = new }
                        }), in: 120...230)
                        if model.data.settings.maxHeartRate != nil {
                            Button("Estimate it from my age") { model.change { $0.settings.maxHeartRate = nil } }
                        }
                    } header: { Text("Heart rate") } footer: {
                        Text("Your maximum sets the heart rate zones. Workouts you track with your Watch are also saved to Apple Health.")
                    }
                }
                Section {
                    Button("Export backup") { save(.json) { try Backup.export(model.data, open: model.active) } }
                    Button("Export sets as a spreadsheet") { save(.commaSeparatedText) { Data(Backup.csv(model.data).utf8) } }
                    Button("Import backup") { importing = true }
                } header: { Text("Your data") } footer: {
                    Text("Everything stays on your devices. Backups include the heart rate from your workouts, but nothing else from Apple Health. Backups from the Lift Log web app can be imported here.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileExporter(isPresented: $exporting, document: export, contentType: exportType, defaultFilename: "lift-log-\(DayKey.string(Date()))") { result in
                if case .failure(let error) = result { message = error.localizedDescription }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { read($0) }
            .alert("Replace everything on this iPhone?", isPresented: Binding(get: { incoming != nil }, set: { if !$0 { incoming = nil } }), presenting: incoming) { new in
                Button("Replace", role: .destructive) { model.replaceAll(with: new) }
                Button("Cancel", role: .cancel) {}
            } message: { new in
                Text("The backup has \(new.workouts.count) workouts. This iPhone has \(model.data.workouts.count).")
            }
            .alert("That didn't work", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") {}
            } message: { Text(message ?? "") }
        }
    }

    private func bind<T>(_ key: WritableKeyPath<LiftLogCore.Settings, T>) -> Binding<T> {
        Binding(get: { model.data.settings[keyPath: key] }, set: { new in model.change { $0.settings[keyPath: key] = new } })
    }

    private func save(_ type: UTType, _ make: () throws -> Data) {
        do {
            export = ExportFile(data: try make())
            exportType = type
            exporting = true
        } catch { message = error.localizedDescription }
    }

    private func read(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            incoming = try Backup.restore(Data(contentsOf: url))
        } catch { message = "This file isn't a Lift Log backup, or it is damaged. Nothing was changed." }
    }
}
