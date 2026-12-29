import ActivityKit
import AppIntents
import LiftLogCore
import SwiftUI
import WidgetKit

@main
struct LiftLogWidgets: WidgetBundle {
    var body: some Widget { WorkoutLiveActivity() }
}

private let accent = Color(red: 1, green: 0.42, blue: 0.1)

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenView(attributes: context.attributes, state: context.current)
                .padding(14)
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("\(context.state.doneSets)/\(context.state.totalSets)", systemImage: "dumbbell.fill")
                        .font(.headline.monospacedDigit()).foregroundStyle(accent)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.attributes.startedAt, style: .timer)
                        .font(.headline.monospacedDigit()).multilineTextAlignment(.trailing).frame(maxWidth: 80)
                }
                DynamicIslandExpandedRegion(.bottom) { CurrentSet(state: context.current) }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").foregroundStyle(accent)
            } compactTrailing: {
                ClockText(attributes: context.attributes, state: context.current)
                    .font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(accent)
                    .multilineTextAlignment(.trailing).frame(maxWidth: 52)
            } minimal: {
                Image(systemName: context.current.restEnd == nil ? "dumbbell.fill" : "timer").foregroundStyle(accent)
            }
            .keylineTint(accent)
        }
    }
}

private extension ActivityViewContext<WorkoutActivityAttributes> {
    /// The state without a rest that has run out. The app may be asleep then, so it cannot clear it itself.
    var current: WorkoutActivityAttributes.ContentState {
        var s = state
        if let start = s.restStart, let end = s.restEnd, !isStale, end > start, end > Date() { return s }
        s.restStart = nil; s.restEnd = nil
        return s
    }
}

/// Rest time left while resting, otherwise time since the workout began.
private struct ClockText: View {
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        if let start = state.restStart, let end = state.restEnd, end > start {
            Text(timerInterval: start...end, countsDown: true)
        } else {
            Text(attributes.startedAt, style: .timer)
        }
    }
}

private struct LockScreenView: View {
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Label(attributes.name, systemImage: "dumbbell.fill").font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                Spacer()
                if let bpm = state.heartRate {
                    Label("\(bpm)", systemImage: "heart.fill").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(.red)
                        .accessibilityLabel("Heart rate \(bpm)")
                    Text("\(state.doneSets)/\(state.totalSets) sets").font(.caption).opacity(0.7).lineLimit(1)
                } else {
                    Text("\(state.doneSets)/\(state.totalSets) sets  ·  \(Format.short(state.volume)) lb").font(.caption).opacity(0.7).lineLimit(1)
                }
                Text(attributes.startedAt, style: .timer).font(.subheadline.weight(.semibold).monospacedDigit()).multilineTextAlignment(.trailing).frame(maxWidth: 64)
            }
            CurrentSet(state: state)
        }
        .foregroundStyle(.white)
    }
}

private struct CurrentSet: View {
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.exercise).font(.headline).lineLimit(1)
                    Text(state.nextSet).font(.subheadline).opacity(0.8).lineLimit(1)
                }
                Spacer()
                if let start = state.restStart, let end = state.restEnd, end > start {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("Rest").font(.caption).opacity(0.7)
                        Text(timerInterval: start...end, countsDown: true)
                            .font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(accent)
                            .multilineTextAlignment(.trailing).frame(maxWidth: 80, alignment: .trailing)
                    }
                }
            }
            if let start = state.restStart, let end = state.restEnd, end > start {
                ProgressView(timerInterval: start...end, countsDown: true) {} currentValueLabel: {}.tint(accent)
            } else {
                ProgressView(value: Double(state.doneSets), total: Double(max(state.totalSets, 1))).tint(accent)
            }
            HStack(spacing: 8) {
                if let id = state.setId {
                    Button(intent: CompleteSetIntent(setId: id)) { label("Done", "checkmark") }.tint(accent)
                }
                if state.restEnd != nil {
                    Button(intent: SkipRestIntent()) { label("Skip rest", "forward.fill") }.tint(.white)
                }
            }
            .buttonStyle(.bordered)
        }
    }

    private func label(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
    }
}
