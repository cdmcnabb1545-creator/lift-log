import LiftLogCore
import SwiftUI

private let accent = Color(red: 1, green: 0.42, blue: 0.1)

private func zoneColor(_ zone: Int) -> Color {
    [Color.gray, .blue, .green, .orange, .red][min(max(zone, 1), 5) - 1]
}

struct WatchRootView: View {
    @Environment(WatchTracker.self) private var tracker

    var body: some View {
        Group {
            if tracker.running {
                TabView {
                    WorkoutPage()
                    EndPage()
                }
                .tabViewStyle(.verticalPage)
            } else {
                IdlePage()
            }
        }
        .tint(accent)
        .alert("Lift Log", isPresented: Binding(get: { tracker.problem != nil }, set: { if !$0 { tracker.problem = nil } })) {
            Button("OK") {}
        } message: { Text(tracker.problem ?? "") }
    }
}

private struct IdlePage: View {
    @Environment(WatchTracker.self) private var tracker

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: "dumbbell.fill").font(.title2).foregroundStyle(accent).accessibilityHidden(true)
                Text("Start a workout on your iPhone and it shows up here.")
                    .font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
                Button(tracker.starting ? "Starting" : "Track heart rate") { Task { await tracker.start() } }
                    .buttonStyle(.borderedProminent).disabled(tracker.starting)
            }
        }
    }
}

private struct WorkoutPage: View {
    @Environment(WatchTracker.self) private var tracker

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HeartLine()
            if let s = tracker.state {
                Button { tracker.editing = true } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.exercise).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                        Text(s.next?.line(tracker.draft) ?? "All sets done").font(.caption)
                            .foregroundStyle(tracker.draft == nil ? Color.secondary : accent).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(s.next == nil)
                .accessibilityHint("Changes the weight and reps")
                Spacer(minLength: 0)
                // Redraws when rest runs out, even if the iPhone is out of reach.
                TimelineView(.explicit([s.restEnd ?? .distantPast])) { _ in controls(s) }
            } else {
                Spacer(minLength: 0)
                Text("Open a workout on your iPhone.").font(.footnote).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: Bindable(tracker).editing) {
            if let next = tracker.state?.next { SetEditor(next: next) }
        }
    }

    @ViewBuilder private func controls(_ s: WatchState) -> some View {
        // One row, so both buttons fit on the smallest Watch.
        HStack(spacing: 6) {
            if let start = s.restStart, let end = s.restEnd, end > start, end > Date() {
                Button { tracker.skipRest() } label: {
                    VStack(spacing: 0) {
                        Text(timerInterval: start...end, countsDown: true).font(.headline.monospacedDigit()).foregroundStyle(accent)
                            .multilineTextAlignment(.center)
                        Text("Skip rest").font(.caption2).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            if s.next != nil {
                Button { tracker.completeSet() } label: {
                    Text((tracker.nextSet?.reps ?? 0) > 0 ? "Done" : "Enter reps").font(.headline).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(tracker.pendingSet != nil)
                .doubleTap()
            }
        }
    }
}

/// Changes the next set with the Digital Crown or the buttons.
private struct SetEditor: View {
    private enum Field { case weight, reps }
    @Environment(WatchTracker.self) private var tracker
    let next: WatchSet
    @State private var field = Field.weight
    @State private var weightClicks = 0.0
    @State private var repClicks = 0.0

    var body: some View {
        let set = next.edited(weightClicks: Int(weightClicks.rounded()), repClicks: Int(repClicks.rounded()))
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                box(.weight, set.weight.map(Format.number) ?? "–", next.exercise.weightLabel, $weightClicks)
                box(.reps, set.reps.map(String.init) ?? "–", next.exercise.repsLabel, $repClicks)
            }
            HStack(spacing: 6) {
                Button { clicks.wrappedValue -= 1 } label: { Image(systemName: "minus") }.accessibilityLabel("Less")
                Button { clicks.wrappedValue += 1 } label: { Image(systemName: "plus") }.accessibilityLabel("More")
            }
        }
        .focusable()
        .digitalCrownRotation(clicks, from: -400, through: 400, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
        .onAppear {
            // Opening it again carries on from the numbers already changed.
            if let draft = tracker.draft {
                weightClicks = (((draft.weight ?? 0) - (next.set.weight ?? 0)) / next.step).rounded()
                repClicks = Double((draft.reps ?? 0) - (next.set.reps ?? 0))
            }
            if (next.set.reps ?? 0) == 0 { field = .reps }
        }
        .onChange(of: set) { _, new in tracker.draft = new == next.set ? nil : new }
    }

    private var clicks: Binding<Double> { field == .weight ? $weightClicks : $repClicks }

    private func box(_ kind: Field, _ value: String, _ label: String, _ clicks: Binding<Double>) -> some View {
        Button { field = kind } label: {
            VStack(spacing: 0) {
                Text(value).font(.title3.weight(.bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                Text(label).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.12)))
            .overlay { if field == kind { RoundedRectangle(cornerRadius: 12).strokeBorder(accent, lineWidth: 2) } }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label).accessibilityValue(value)
        .accessibilityAdjustableAction { clicks.wrappedValue += $0 == .increment ? 1 : -1 }
    }
}

private struct HeartLine: View {
    @Environment(WatchTracker.self) private var tracker

    var body: some View {
        let zone = tracker.bpm.map { HeartZone.zone(bpm: $0, max: tracker.state?.maxRate ?? HeartZone.defaultMax) }
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: "heart.fill").foregroundStyle(zone.map(zoneColor) ?? .gray)
            Text(tracker.bpm.map(String.init) ?? "--").font(.title2.weight(.bold).monospacedDigit()).fixedSize()
            if let zone { Text(HeartZone.title(zone)).font(.caption2).foregroundStyle(zoneColor(zone)).lineLimit(1).minimumScaleFactor(0.6) }
            Spacer(minLength: 0)
            if let s = tracker.state { Text("\(s.doneSets)/\(s.totalSets)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize() }
        }
        .padding(.trailing, 10) // Clear of the page dots.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tracker.bpm.map { "Heart rate \($0)" } ?? "Waiting for heart rate")
    }
}

private struct EndPage: View {
    @Environment(WatchTracker.self) private var tracker

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let s = tracker.state {
                Text(s.startedAt, style: .timer).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(accent)
            }
            Text("\(Int(tracker.calories)) active calories").font(.footnote).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button("Stop heart rate", role: .destructive) { tracker.end(save: true) }
            Text("Your workout stays open on your iPhone.").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension View {
    /// Double tap your fingers to check off a set, on Watches that support it.
    @ViewBuilder func doubleTap() -> some View {
        if #available(watchOS 11, *) { handGestureShortcut(.primaryAction) } else { self }
    }
}
