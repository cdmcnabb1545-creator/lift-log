import AppIntents

/// Something a Live Activity button asks the app to do.
enum WorkoutAction: Sendable {
    case completeSet(String)
    /// From the Watch, where the numbers can be changed first.
    case logSet(String, weight: Double?, reps: Int)
    case skipRest
}

/// The app sets `run` when it launches. iOS runs these intents inside the app, not the widget, so it is always set by then.
@MainActor
enum WorkoutActions {
    static var run: ((WorkoutAction) async -> Void)?
}

/// Names the set it was drawn for, so a second tap on an old button cannot check off the next one.
struct CompleteSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Complete set"
    static let isDiscoverable = false

    @Parameter(title: "Set") var setId: String

    init() {}
    init(setId: String) { self.setId = setId }

    @MainActor func perform() async throws -> some IntentResult {
        await WorkoutActions.run?(.completeSet(setId))
        return .result()
    }
}

struct SkipRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Skip rest"
    static let isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult {
        await WorkoutActions.run?(.skipRest)
        return .result()
    }
}
