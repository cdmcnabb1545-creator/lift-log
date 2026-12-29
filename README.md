# Lift Log

A native iPhone workout tracker. Everything stays on the phone: no account, no ads, no tracking.

## Run it

1. Open `LiftLog.xcodeproj` in Xcode 16 or later.
2. In Signing & Capabilities, choose your team for all three targets. If Xcode says the bundle ID is taken, change `LIFTLOG_BUNDLE_ID` in the project's build settings.
3. Choose your iPhone and press Run. If your Apple Watch is paired, the Watch app installs with it.

To look around with sample workouts, turn on the `-demo` argument in the scheme. Nothing is saved in that mode.

## What works

- Log sets with weight, reps and RPE, with warm-ups, drop sets, a plate calculator and a rest timer
- Workout clock, weight lifted, set count and exercise count as you go
- Live Activity on the Lock Screen and in the Dynamic Island, with buttons to check off a set and skip rest
- Edit a saved workout, or log one after the fact
- Suggested workout for your split, based on rest, weekly sets per muscle and the lifts you use
- Animated demo and primary/secondary map across 20 muscles for all 97 built-in exercises
- Total weight per day, workouts per week, monthly comparison, records and one-rep-max charts
- Apple Watch: live heart rate and zones, active calories, the current set with a Done button, weight and reps you can change with the Digital Crown, and a tap on the wrist when rest ends
- Average and peak heart rate, time in zones and recovery for each workout
- Sleep, resting heart rate, heart rate variability, steps and VO₂ max from Apple Health, with training days marked
- Weight, body fat, height and activity
- Backup, spreadsheet export, and import from the web version

## Next

- Try the Apple Watch app on a real Watch. Heart rate, the link to the iPhone and the wrist tap cannot be tested in a simulator.

## Backlog

Not in the first build.

- Food log: calories, protein, carbs and fat, a daily total against targets, and one-tap re-logging. Meals imported from the web version are kept but not shown yet.
