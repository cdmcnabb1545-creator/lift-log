import ActivityKit
import Foundation
import LiftLogCore

/// Keeps one Live Activity in step with the open workout. Quietly does nothing when Live Activities are turned off.
@MainActor
final class LiveActivityController {
    typealias Attributes = WorkoutActivityAttributes
    private var shown: Attributes.ContentState?
    private var pending: Task<Void, Never>?

    func sync(_ workout: Workout?, state: Attributes.ContentState?) {
        guard let workout, let state else {
            shown = nil
            enqueue { for a in Activity<Attributes>.activities { await a.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent(state: state, staleDate: nil)
        let running = Activity<Attributes>.activities.contains { $0.attributes.workoutId == workout.id && $0.activityState == .active }
        if !running {
            _ = try? Activity.request(attributes: Attributes(workoutId: workout.id, name: workout.name, startedAt: workout.startedAt),
                                      content: content)
            shown = state
            let id = workout.id
            enqueue {
                for a in Activity<Attributes>.activities where a.attributes.workoutId != id { await a.end(nil, dismissalPolicy: .immediate) }
            }
        } else if state != shown {
            shown = state
            let id = workout.id
            enqueue { for a in Activity<Attributes>.activities where a.attributes.workoutId == id { await a.update(content) } }
        }
    }

    /// Runs updates one after another so an older one never lands last.
    private func enqueue(_ work: @escaping @Sendable () async -> Void) {
        let previous = pending
        pending = Task { await previous?.value; await work() }
    }
}
