import Foundation

/// The web prototype's sample workouts. Used for screenshots and previews, never saved.
public enum SampleData {
    public static func make(now: Date = Date(), calendar: Calendar = .current) -> AppData {
        var data = AppData()
        func day(_ ago: Int) -> Date {
            if ago == 0 { return now.addingTimeInterval(-2 * 3600) }
            let d = calendar.date(byAdding: .day, value: -ago, to: now)!
            return calendar.date(bySettingHour: 17, minute: 30, second: 0, of: d) ?? d
        }
        func s(_ w: Double, _ r: Int, _ rpe: Double? = nil, _ t: SetType = .normal) -> WorkoutSet {
            WorkoutSet(type: t, weight: w, reps: r, rpe: rpe, done: true)
        }
        // Three weeks of push, pull, legs, then the same pattern lighter for the weeks before.
        let recent: [(Int, String, [(String, [WorkoutSet])])] = [
            (20, "Push", [("bench", [s(135, 8, nil, .warmup), s(185, 5, 7.5), s(185, 5, 8), s(185, 5, 8.5)]), ("ohp", [s(105, 6, 8), s(105, 6, 8.5)]), ("lat-raise", [s(20, 12, 8), s(20, 12, 9)])]),
            (19, "Pull", [("deadlift", [s(275, 5, 7), s(315, 3, 8)]), ("pullup", [s(0, 8, 8), s(0, 7, 9)]), ("barbell-row", [s(155, 8, 8), s(155, 8, 8.5)])]),
            (18, "Legs", [("squat", [s(135, 5, nil, .warmup), s(245, 5, 7.5), s(245, 5, 8), s(245, 5, 8.5)]), ("rdl", [s(185, 8, 8), s(185, 8, 8)])]),
            (13, "Push", [("bench", [s(190, 5, 8), s(190, 5, 8), s(190, 5, 8.5)]), ("ohp", [s(110, 6, 8.5), s(110, 5, 9)]), ("lat-raise", [s(20, 14, 8.5)])]),
            (12, "Pull", [("deadlift", [s(285, 5, 7.5), s(325, 3, 8.5)]), ("pullup", [s(0, 9, 8)]), ("barbell-row", [s(160, 8, 8.5)])]),
            (11, "Legs", [("squat", [s(255, 5, 8), s(255, 5, 8), s(255, 5, 8.5)]), ("rdl", [s(195, 8, 8)]), ("leg-curl", [s(90, 12, 9)])]),
            (6, "Push", [("bench", [s(195, 5, 7.5), s(195, 5, 8), s(195, 5, 8)]), ("ohp", [s(110, 6, 8)]), ("pushdown", [s(50, 12, 8.5)])]),
            (5, "Pull", [("deadlift", [s(295, 5, 8), s(335, 2, 9)]), ("barbell-row", [s(165, 8, 8.5)]), ("curl", [s(65, 10, 9)])]),
            (0, "Legs", [("squat", [s(265, 5, 8), s(265, 5, 8.5), s(265, 4, 9.5)]), ("rdl", [s(205, 8, 8.5)])]),
        ]
        var plan = recent
        for back in 1...3 {
            plan += recent.prefix(6).map { ago, name, entries in
                (ago + back * 14, name, entries.map { id, sets in
                    (id, sets.map { set in
                        s(max(0, (set.weight ?? 0) - Double(back) * ((set.weight ?? 0) > 60 ? 10 : 0)), set.reps ?? 0, set.rpe, set.type)
                    })
                })
            }
        }
        data.workouts = plan.enumerated().map { i, item in
            Workout(id: "sample\(i)", name: item.1, routineId: item.1.lowercased(), startedAt: day(item.0),
                    finishedAt: day(item.0).addingTimeInterval(Double(55 + i % 3 * 10) * 60),
                    entries: item.2.map { Entry(exerciseId: $0.0, sets: $0.1) })
        }
        data.bodyweights = [184.6, 184, 183.2, 182.8, 182.4].enumerated().map { i, w in
            BodyEntry(date: DayKey.string(day(21 - i * 5), calendar), weight: w, bodyFat: [17.2, 16.9, 16.6, 16.4, 16.1][i])
        }
        data.settings.weeklyGoal = 3
        data.settings.heightInches = 70
        return data
    }
}
