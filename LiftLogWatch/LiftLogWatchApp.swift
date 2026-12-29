import HealthKit
import LiftLogCore
import SwiftUI
import WatchKit

@main
struct LiftLogWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchDelegate

    var body: some Scene {
        WindowGroup { WatchRootView().environment(WatchTracker.shared) }
    }
}

final class WatchDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        if ProcessInfo.processInfo.arguments.contains("-demo") { WatchTracker.shared.demo() }
    }

    /// The iPhone started a workout and asked for this app.
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { await WatchTracker.shared.start(workoutConfiguration) }
    }

    /// watchOS reopened the app after it quit during a workout.
    func handleActiveWorkoutRecovery() {
        Task { await WatchTracker.shared.recover() }
    }
}
