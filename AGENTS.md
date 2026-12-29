# Lift Log

Native iPhone workout tracker. SwiftUI, iOS 17 and later, no third-party packages, no accounts, no network calls.

- `Core/`: Swift package with models, training math, suggestions, exercise demos and the body map. No UI. Builds on Linux.
- `LiftLog/`: the app. `AppModel` owns all state; views read it and call its methods.
- `LiftLogWatch/`: the Apple Watch app. It runs the heart rate session and shows the workout. The iPhone owns the workout; the two talk through `WatchMessages.swift` in `Core`.
- `Shared/`: compiled into both the app and the widget. Holds the Live Activity buttons, which iOS runs inside the app.
- `LiftLogWidgets/`: the Live Activity. Its data type is in `Core/Sources/LiftLogCore/WorkoutActivity.swift`.

## Checks

- `swift test --package-path Core` must pass. New math or rules go in `Core` with a test.
- `swift run --package-path Core preview <folder>` draws every demo and the body map as SVG. Look at them after changing `Drawing.swift`.
- On a Mac: `xcodebuild build -project LiftLog.xcodeproj -scheme LiftLog -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO`
- CI runs all of this on every pull request and uploads screenshots. Never merge with a failing check.

New files in `LiftLog/`, `LiftLogWatch/`, `Shared/` and `LiftLogWidgets/` join their target automatically. Do not edit the project file for them.

## Code Review Rules

Treat these as P1:

- **Lost workouts.** Any path where a logged set, the open workout or a saved file can be dropped or overwritten: a crash, a failed read, a force quit, an import.
- **Backup format.** `AppData` JSON must keep loading older files and the web prototype's backups, which use `""` for blank numbers.
- **Wrong numbers.** Warm-ups, unchecked sets and cardio never count toward weight lifted or records. Weeks start on Monday.
- **Slow screens.** No walking the full workout history inside a view's `body`. Compute it in `TrainingIndex`, which is rebuilt only when saved data changes.
- **Timers.** Rest and workout clocks come from saved dates, never from counting ticks, so they stay right while the phone is locked.
- **Secrets.** No keys, tokens, signing files or personal workout backups in any commit. The app needs none today. If that changes, keep them in a file `.gitignore` covers, or in GitHub Actions secrets, and never in the app itself.
- **Privacy.** No network calls, analytics or logging of workout, body or health data. Daily numbers from Apple Health are read when shown and never saved. Only a workout's own heart rate summary is.
- **Accessibility.** Icon-only buttons need a label, touch targets are at least 44 points, and motion respects Reduce Motion.
