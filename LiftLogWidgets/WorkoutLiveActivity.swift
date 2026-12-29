import ActivityKit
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
            LockScreenView(attributes: context.attributes, state: context.state)
                .padding(16)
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
                DynamicIslandExpandedRegion(.bottom) { CurrentSet(state: context.state) }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").foregroundStyle(accent)
            } compactTrailing: {
                ClockText(attributes: context.attributes, state: context.state)
                    .font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(accent)
                    .multilineTextAlignment(.trailing).frame(maxWidth: 52)
            } minimal: {
                Image(systemName: context.state.restEnd == nil ? "dumbbell.fill" : "timer").foregroundStyle(accent)
            }
            .keylineTint(accent)
        }
    }
}

/// Rest time left while resting, otherwise time since the workout began.
private struct ClockText: View {
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        if let start = state.restStart, let end = state.restEnd, end > start, end > Date() {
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
        VStack(spacing: 12) {
            HStack {
                Label(attributes.name, systemImage: "dumbbell.fill").font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                Spacer()
                Text(attributes.startedAt, style: .timer).font(.subheadline.weight(.semibold).monospacedDigit()).multilineTextAlignment(.trailing).frame(maxWidth: 90)
            }
            CurrentSet(state: state)
            HStack {
                Text("\(state.doneSets) of \(state.totalSets) sets")
                Spacer()
                Text("\(Format.short(state.volume)) lb lifted")
            }
            .font(.caption).foregroundStyle(.white.opacity(0.7))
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
        }
    }
}
