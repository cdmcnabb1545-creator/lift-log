import LiftLogCore
import SwiftUI

@main
struct LiftLogApp: App {
    @State private var model = AppModel.shared
    @Environment(\.scenePhase) private var phase

    init() {
        WorkoutActions.run = { await AppModel.shared.perform($0) }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.accent)
        }
        .onChange(of: phase) { _, new in
            switch new {
            case .active: model.becameActive()
            case .background: model.flush()
            default: break
            }
        }
    }
}

enum AppTab: String, Hashable { case today, history, progress, exercises, body }

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            TodayView().withWorkoutBar()
                .tabItem { Label("Today", systemImage: "house.fill") }.tag(AppTab.today)
            HistoryView().withWorkoutBar()
                .tabItem { Label("History", systemImage: "calendar") }.tag(AppTab.history)
            ProgressScreen().withWorkoutBar()
                .tabItem { Label("Progress", systemImage: "chart.bar.fill") }.tag(AppTab.progress)
            ExerciseLibraryView().withWorkoutBar()
                .tabItem { Label("Exercises", systemImage: "dumbbell.fill") }.tag(AppTab.exercises)
            BodyView().withWorkoutBar()
                .tabItem { Label("Body", systemImage: "figure.stand") }.tag(AppTab.body)
        }
        .fullScreenCover(isPresented: $model.showWorkout) {
            WorkoutScreen().environment(model).tint(Theme.accent)
        }
        .alert("Something needs your attention", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }
}

private struct WorkoutBar: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if let w = model.active {
                Button { model.showWorkout = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "figure.strengthtraining.traditional").font(.title3)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(w.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text("\(w.doneSets) of \(w.totalSets) sets").font(.caption).opacity(0.8)
                        }
                        Spacer()
                        Text(w.startedAt, style: .timer).font(.headline.monospacedDigit()).multilineTextAlignment(.trailing)
                        Image(systemName: "chevron.up").font(.footnote.weight(.bold))
                    }
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal, 12).padding(.bottom, 8)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Return to workout")
            }
        }
    }
}

extension View {
    func withWorkoutBar() -> some View { modifier(WorkoutBar()) }
}
