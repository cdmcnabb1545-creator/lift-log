import Foundation
import Testing
@testable import LiftLogCore

let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return TrainingIndex.mondayCalendar(c)
}()
/// Wednesday 16 December 2026, 18:00 UTC
let now = try! Date.ISO8601FormatStyle().parse("2026-12-16T18:00:00Z")
func ago(_ days: Int) -> Date { utc.date(byAdding: .day, value: -days, to: now)! }

func set(_ w: Double?, _ r: Int, rpe: Double? = nil, _ type: SetType = .normal, done: Bool = true) -> WorkoutSet {
    WorkoutSet(type: type, weight: w, reps: r, rpe: rpe, done: done)
}
func workout(_ days: Int, _ entries: [(String, [WorkoutSet])], minutes: Double = 60) -> Workout {
    Workout(name: "W\(days)", startedAt: ago(days), finishedAt: ago(days).addingTimeInterval(minutes * 60),
            entries: entries.map { Entry(exerciseId: $0.0, sets: $0.1) })
}
func index(_ w: [Workout]) -> TrainingIndex { TrainingIndex(workouts: w, calendar: utc) }

@Suite struct StrengthTests {
    @Test func e1rm() {
        #expect(Strength.e1rm(weight: 185, reps: 5) == 215.8)
        #expect(Strength.e1rm(weight: 225, reps: 1) == 225)
        #expect(Strength.e1rm(weight: 0, reps: 8) == 0)
    }
    @Test func plates() {
        #expect(Strength.plates(for: 185).perSide == [45, 25])
        #expect(Strength.plates(for: 187).leftover == 2)
        #expect(Strength.plates(for: 45).perSide.isEmpty)
        #expect(Strength.plates(for: 1e12).perSide.isEmpty)
    }
    @Test func warmupsStayBelowWorkWeight() {
        let w = Strength.warmups(for: 225)
        #expect(w.compactMap(\.weight) == [45, 90, 135, 180, 205])
        #expect(w.allSatisfy { $0.type == .warmup })
        #expect(Strength.warmups(for: 50).isEmpty)
    }
    @Test func progression() {
        #expect(Strength.nextWeight(after: [set(185, 5, rpe: 8), set(185, 5)], targetReps: 5, increment: 5)! == (190, true))
        #expect(Strength.nextWeight(after: [set(185, 5, rpe: 9)], targetReps: 5, increment: 5)! == (185, false))
        #expect(Strength.nextWeight(after: [set(185, 4)], targetReps: 5, increment: 5)! == (185, false))
        #expect(Strength.nextWeight(after: [], targetReps: 5, increment: 5) == nil)
    }
    @Test func body() {
        #expect(BodyMath.bmi(pounds: 180, inches: 70) == 25.8)
        #expect(BodyMath.maintenanceCalories(pounds: 180, bodyFat: nil, activity: .light) == nil)
        #expect(BodyMath.maintenanceCalories(pounds: 180, bodyFat: 16, activity: .moderate) == 2870)
    }
}

@Suite struct AnalyticsTests {
    @Test func volumeIgnoresWarmupsUnfinishedSetsAndCardio() {
        let i = index([workout(0, [("bench", [set(135, 8, .warmup), set(185, 5), set(185, 5, done: false)]), ("run", [set(3, 30)])])])
        #expect(i.stats[0].volume == 925)
        #expect(i.stats[0].sets == 2)
        #expect(i.stats[0].exercises == 2)
        #expect(i.today(now).volume == 925)
        #expect(i.volumeByDay.values.reduce(0, +) == 925)
        #expect(i.bestE1rm("run") == 0)
    }
    @Test func unfinishedWorkoutsAreLeftOut() {
        #expect(index([Workout(name: "x", startedAt: now, entries: [Entry(exerciseId: "bench", sets: [set(100, 5)])])]).stats.isEmpty)
    }
    @Test func recordsNeedAnEarlierSession() {
        let i = index([workout(1, [("bench", [set(195, 5)])]), workout(8, [("bench", [set(185, 5)])])])
        #expect(i.stats[0].records.isEmpty)
        #expect(i.stats[1].records.map(\.exerciseId) == ["bench"])
        #expect(i.stats[1].records[0].previous == 215.8)
    }
    @Test func repeatedExerciseIsOneSession() {
        let i = index([workout(1, [("bench", [set(185, 5)]), ("bench", [set(205, 3)])])])
        #expect(i.sessions["bench"]?.count == 1)
        #expect(i.stats[0].exercises == 1)
    }
    @Test func weekInProgressComparesSameDays() {
        // Wednesday now. Last Tuesday counts, last Friday does not.
        let c = index([workout(0, [("bench", [set(200, 5)])]), workout(8, [("bench", [set(100, 5)])]), workout(5, [("bench", [set(100, 5)])])])
            .compare(.weekOfYear, containing: now, now: now)
        #expect(c.partial)
        #expect(c.previous.workouts == 1)
        #expect(c.volumeChange == 100)
    }
    @Test func finishedMonthComparesWhole() {
        let i = index([workout(20, [("bench", [set(100, 5)])]), workout(50, [("bench", [set(100, 5)])])])
        let c = i.compare(.month, containing: ago(20), now: now)
        #expect(!c.partial && c.current.workouts == 1 && c.previous.workouts == 1)
    }
    @Test func longMonthPrefixStopsAtMonthEnd() {
        // On 31 March the "same days" of February must not run into March.
        let mar31 = try! Date.ISO8601FormatStyle().parse("2026-03-31T18:00:00Z"), mar1 = try! Date.ISO8601FormatStyle().parse("2026-03-01T10:00:00Z")
        let w = Workout(name: "a", startedAt: mar1, finishedAt: mar1.addingTimeInterval(60), entries: [Entry(exerciseId: "bench", sets: [set(100, 5)])])
        #expect(index([w]).compare(.month, containing: mar31, now: mar31).previous.workouts == 0)
    }
    @Test func seriesIncludesEmptyPeriods() {
        let s = index([workout(0, [("bench", [set(100, 5)])])]).series(.weekOfYear, count: 8, now: now)
        #expect(s.count == 8 && s.last?.volume == 500 && s.first?.volume == 0)
        #expect(index([]).dailyVolume(days: 30, now: now).count == 30)
    }
    @Test func streakSurvivesWeekInProgress() {
        let i = index([7, 8, 14, 15].map { workout($0, [("bench", [set(100, 5)])]) })
        #expect(i.weekStreak(goal: 2, now: now) == 2)
        #expect(i.weekStreak(goal: 3, now: now) == 0)
    }
    @Test func secondaryMusclesCountHalf() {
        let i = index([workout(0, [("bench", [set(100, 5), set(100, 5)])]), workout(9, [("squat", [set(100, 5)])])])
        #expect(i.recentMuscleSets(now: now)[.chest] == 2)
        #expect(i.recentMuscleSets(now: now)[.triceps] == 1)
        #expect(i.recentMuscleSets(now: now)[.quads] == nil)
        #expect(i.recovery(.chest, now: now) == .recovering)
        #expect(i.recovery(.quads, now: now) == .ready)
        // Helping on bench today leaves triceps further along than chest.
        #expect(i.recovery(.triceps, now: now) == .mostly && i.daysSince(.triceps, now: now) == 0 && i.daysSincePrimary(.triceps, now: now) == nil)
        #expect(!i.underTrained(now: now).contains { $0.muscle == .cardio })
    }
    @Test func balanceAveragesOverWeeksTrained() {
        let bench = [("bench", [set(100, 5), set(100, 5), set(100, 5), set(100, 5)])]
        let recent = index([workout(0, bench), workout(10, bench)]).muscleBalance(now: now)
        #expect(recent.weeks == 2 && recent.sets[.chest] == 4 && recent.sets[.triceps] == 2)
        // The 200-day-old workout is outside the window.
        let long = index([workout(0, bench), workout(200, bench)]).muscleBalance(now: now)
        #expect(long.weeks == 12 && abs(long.sets[.chest]! - 4.0 / 12) < 1e-9)
        #expect(index([]).muscleBalance(now: now).sets.isEmpty)
    }
    @Test func tenYearsStaysFast() {
        let many = (0..<1500).map { d in workout(d * 2, ["bench", "squat", "deadlift", "ohp", "curl"].map { ($0, (0..<4).map { _ in set(100, 5) }) }) }
        let t = ContinuousClock().measure { _ = index(many) }
        #expect(t < .seconds(3), "index took \(t) in a debug build")
    }
}

@Suite struct SuggestionTests {
    @Test(arguments: Split.allCases) func alwaysFillsAWorkout(split: Split) {
        let s = Suggester.suggest(split: split, exercises: Seeds.exercises, index: index([]), now: now)
        #expect(s.day == split.days[0])
        #expect((4...6).contains(s.exerciseIds.count))
        #expect(Set(s.exerciseIds).count == s.exerciseIds.count)
    }
    @Test func restsWhatWasJustTrained() {
        let push = workout(0, [("bench", [set(185, 5), set(185, 5), set(185, 5)]), ("ohp", [set(95, 5), set(95, 5)])])
        #expect(Suggester.suggest(split: .pushPullLegs, exercises: Seeds.exercises, index: index([push]), now: now).day != .push)
    }
    @Test func picksTheNeglectedDay() {
        let w = [workout(4, [("bench", (0..<10).map { _ in set(185, 5) }), ("ohp", (0..<8).map { _ in set(95, 5) })]),
                 workout(5, [("barbell-row", (0..<10).map { _ in set(155, 8) }), ("curl", (0..<6).map { _ in set(65, 8) })])]
        let s = Suggester.suggest(split: .pushPullLegs, exercises: Seeds.exercises, index: index(w), now: now)
        #expect(s.day == .legs)
        #expect(s.behind.contains(.quads))
    }
    @Test func prefersFamiliarLifts() {
        let w = (0..<8).map { workout(10 + $0 * 4, [("db-bench", [set(70, 8)])]) }
        #expect(Suggester.plan(.push, exercises: Seeds.exercises, index: index(w), now: now).exerciseIds.contains("db-bench"))
    }
    @Test func offersSomethingNewWithoutLosingAMuscle() {
        // Everything first picked for push day is already familiar.
        let known = Suggester.plan(.push, exercises: Seeds.exercises, index: index([]), now: now).exerciseIds
        let i = index((0..<4).map { d in workout(10 + d * 7, known.map { ($0, [set(50, 8)]) }) })
        let s = Suggester.plan(.push, exercises: Seeds.exercises, index: i, now: now)
        #expect(s.newExerciseId != nil && i.sessions[s.newExerciseId!] == nil)
        let muscles = Set(s.exerciseIds.compactMap { id in Seeds.exercises.first { $0.id == id }?.muscle })
        #expect(muscles.isSuperset(of: SplitDay.push.muscles))
        #expect(Set(s.exerciseIds).count == s.exerciseIds.count)
        #expect(Suggester.plan(.push, exercises: Seeds.exercises, index: index([]), now: now).newExerciseId == nil)
    }
    @Test func coversEveryMainMuscleOfTheDay() {
        let ids = Suggester.plan(.push, exercises: Seeds.exercises, index: index([]), now: now).exerciseIds
        let muscles = Set(ids.compactMap { id in Seeds.exercises.first { $0.id == id }?.muscle })
        #expect(muscles.isSuperset(of: SplitDay.push.muscles))
    }
    @Test func newEntryStartsFromLastTime() {
        let i = index([workout(3, [("bench", [set(135, 8, .warmup), set(185, 5), set(185, 5)])])])
        let e = Planner.entry("bench", index: i, targetReps: 5, increment: 5)
        #expect(e.sets.map(\.weight) == [190, 190, 190])
        #expect(e.sets.allSatisfy { !$0.done && $0.type == .normal })
        #expect(Planner.entry("squat", index: i, increment: 5).sets.map(\.weight) == [nil, nil, nil])
    }
}

@Suite struct BackupTests {
    /// Written the way the web prototype writes it: blank strings for empty numbers, no set ids, extra settings.
    let web = """
    {"schema":1,"updatedAt":"2026-12-28T17:03:06.123Z",
     "exercises":[{"id":"bench","name":"Bench Press","muscle":"Chest","equipment":"Barbell","builtin":true},
                  {"id":"old","name":"Band Pull","muscle":"Back","equipment":"","builtin":false},{"id":"mine","name":"Sled Push","muscle":"Quads","equipment":"","builtin":false}],
     "routines":[{"id":"push","name":"Push","exerciseIds":["bench"],"targetReps":{"bench":5},"builtin":true}],
     "workouts":[{"id":"w1","name":"Push","routineId":null,"startedAt":"2026-12-20T17:30:00.000Z","finishedAt":"2026-12-20T18:30:00.000Z",
       "entries":[{"exerciseId":"bench","notes":"easy, \\"fast\\"","sets":[{"type":"normal","weight":185,"reps":5,"rpe":7.5,"done":true},{"type":"drop","weight":"","reps":"8","rpe":"","done":true}]}]}],
     "bodyweights":[{"id":"b0","date":"2026-12-20","weight":184.6,"bodyFat":17.2}],
     "meals":[{"id":"m1","date":"2026-12-20","name":"Eggs","calories":420}],
     "settings":{"restSeconds":90,"increment":5,"bar":45,"weeklyGoal":3,"calories":2600,"protein":180,"serverUrl":"","token":""}}
    """
    @Test func importsTheWebPrototype() throws {
        let d = try Backup.restore(Data(web.utf8))
        #expect(d.exercises.contains { $0.id == "mine" && $0.equipment == .none })
        #expect(d.exercises.first { $0.id == "bench" }?.secondary == [.triceps, .frontDelts, .upperChest])
        #expect(d.exercises.first { $0.id == "old" }?.muscle == .lats)
        let sets = d.workouts[0].entries[0].sets
        #expect(sets[0].weight == 185 && sets[0].rpe == 7.5)
        #expect(sets[1].weight == nil && sets[1].reps == 8 && sets[1].type == .drop)
        #expect(d.settings.restSeconds == 90 && d.settings.weeklyGoal == 3)
        #expect(d.meals.count == 1)
    }
    @Test func roundTrip() throws {
        var d = try Backup.restore(Data(web.utf8))
        d.settings.split = .upperLower; d.settings.heightInches = 70
        #expect(try Backup.restore(Backup.export(d)) == d)
    }
    @Test func openWorkoutsSurviveABackup() throws {
        func open(_ id: String, _ day: Double, done: Bool = true) -> Workout {
            var s = WorkoutSet(weight: 100, reps: 5); s.done = done
            return Workout(id: id, name: id, startedAt: Date(timeIntervalSince1970: day * 86_400), entries: [Entry(exerciseId: "mine", sets: [s])])
        }
        var old = AppData()
        old.exercises.append(Exercise(id: "mine", name: "Sled", muscle: .cardio))
        let saved = try Backup.restore(Backup.export(old, open: open("a", 3)))
        #expect(saved.workouts.map(\.id) == ["a"] && saved.workouts[0].finishedAt == nil)

        var d = saved
        d.workouts += [open("b", 2), open("empty", 1, done: false)]
        // Nothing open here: the newest is opened, and an older one with sets goes to history.
        var new = d
        #expect(new.takeOpenWorkout(replacing: old, current: nil)?.id == "a")
        #expect(new.workouts.map(\.id) == ["b"] && new.workouts[0].finishedAt != nil)
        // One is open here: it stays, and so do the logged ones from the backup.
        new = d
        new.exercises.removeAll { $0.id == "mine" }
        #expect(new.takeOpenWorkout(replacing: old, current: open("c", 4)) == nil)
        #expect(Set(new.workouts.map(\.id)) == ["a", "b"] && new.workouts.allSatisfy { $0.finishedAt != nil })
        #expect(new.exercises.contains { $0.id == "mine" })
        // The same workout is not added a second time.
        new = d
        #expect(new.takeOpenWorkout(replacing: old, current: open("a", 3)) == nil && new.workouts.map(\.id) == ["b"])
    }
    @Test func deletingAnExerciseKeepsOldNumbers() throws {
        var d = AppData()
        d.exercises += [Exercise(id: "sled", name: "Sled", muscle: .cardio), Exercise(id: "spare", name: "Spare", muscle: .chest),
                        Exercise(id: "now", name: "Now", muscle: .chest)]
        var s = WorkoutSet(weight: 4, reps: 10); s.done = true
        let start = Date(timeIntervalSince1970: 0)
        d.workouts = [Workout(name: "Run", startedAt: start, finishedAt: start.addingTimeInterval(900), entries: [Entry(exerciseId: "sled", sets: [s])])]
        d.routines = [Routine(name: "R", exerciseIds: ["sled", "bench"])]
        d.deleteExercises(["sled", "spare", "now", "bench"], open: Workout(name: "Open", entries: [Entry(exerciseId: "now", sets: [s])]))
        d = try Backup.restore(Backup.export(d))
        #expect(d.library == Seeds.exercises && Set(d.exercises.filter(\.deleted).map(\.id)) == ["sled", "now"])
        let i = TrainingIndex(workouts: d.workouts, exercises: d.exercises)
        #expect(i.stats[0].volume == 0 && i.bestE1rm("sled") == 0 && i.repMaxes("sled").isEmpty)
    }
    @Test func datesStayPutHoweverOftenTheyAreSaved() throws {
        func cycle(_ d: [Date]) throws -> [Date] { try Backup.decoder().decode([Date].self, from: Backup.encoder().encode(d)) }
        let dates = (0..<5000).map { Date(timeIntervalSince1970: 1_798_000_000 + Double($0) * 1.0007) }
        let once = try cycle(dates)
        #expect(zip(dates, once).allSatisfy { abs($0.timeIntervalSince($1)) < 0.002 })
        #expect(try cycle(once) == once)
    }
    @Test func rejectsOtherFiles() {
        #expect(throws: (any Error).self) { try Backup.restore(Data("{}".utf8)) }
        #expect(throws: (any Error).self) { try Backup.restore(Data("hi".utf8)) }
    }
    @Test func clampsWildSettings() throws {
        let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"restSeconds":-5,"weeklyGoal":900,"heightInches":1e9}"#.utf8))
        #expect(s.restSeconds == 15 && s.weeklyGoal == 14 && s.heightInches == nil)
    }
    @Test func csvEscapes() throws {
        let out = Backup.csv(try Backup.restore(Data(web.utf8)), calendar: utc)
        #expect(out.contains("2026-12-20,Push,Bench Press,Chest,1,normal,185,5,7.5,215.8,\"easy, \"\"fast\"\"\""))
        #expect(Backup.cell("=SUM(A1)") == "'=SUM(A1)")
        #expect(Backup.cell("-5") == "-5")
    }
    @Test func finishingDropsUncheckedSets() {
        let w = Workout(name: "a", startedAt: now, entries: [Entry(exerciseId: "bench", sets: [set(1, 1), set(1, 1, done: false)]), Entry(exerciseId: "ohp", sets: [set(1, 1, done: false)])])
        let f = w.finished(at: now.addingTimeInterval(600))
        #expect(f.entries.count == 1 && f.doneSets == 1 && f.minutes == 10)
    }
    @Test func togglingASet() {
        var w = Workout(name: "a", startedAt: now, entries: [Entry(exerciseId: "bench", sets: [set(185, 5, done: false), WorkoutSet(), WorkoutSet(weight: 200)])])
        let ids = w.entries[0].sets.map(\.id)
        #expect(w.nextSet?.index == 0)
        #expect(w.toggleSet(ids[1]) == nil && w.toggleSet("gone") == nil && w.doneSets == 0)
        #expect(w.toggleSet(ids[0])?.done == true)
        #expect(w.nextSet?.index == 1 && w.entries[0].sets[1].weight == 185 && w.entries[0].sets[1].reps == 5)
        _ = w.toggleSet(ids[1])
        #expect(w.entries[0].sets[2].weight == 200 && w.entries[0].sets[2].reps == 5)
        #expect(w.toggleSet(ids[1])?.done == false && w.nextSet?.index == 1)
        _ = w.toggleSet(ids[1]); _ = w.toggleSet(ids[2])
        #expect(w.nextSet == nil && w.doneSets == 3)
    }
    @Test func correctingASavedWorkout() {
        let old = workout(3, [("bench", [set(185, 5)]), ("ohp", [set(95, 5)])], minutes: 61.3)
        var w = old
        w.startedAt = ago(4)
        w.name = " Push "
        w.entries[0].sets[0].weight = 190
        w.entries[0].sets.append(WorkoutSet(weight: 190))
        w.entries[1].sets = []
        let kept = w.corrected(from: old, minutes: old.minutes)
        #expect(kept.id == old.id && kept.name == "Push" && kept.entries.count == 1 && kept.entries[0].sets.count == 1)
        #expect(abs(kept.finishedAt!.timeIntervalSince(ago(4)) - 61.3 * 60) < 0.01)
        #expect(w.corrected(from: old, minutes: 45).minutes == 45)
        #expect(w.corrected(from: old, minutes: -5).finishedAt == ago(4))
        #expect(index([kept]).stats.first?.volume == 950)
    }
    @Test func shortWorkoutsCountAsOneMinute() {
        #expect(workout(0, [("bench", [set(1, 1)])], minutes: 0.2).minutes == 1)
        #expect(workout(0, [("bench", [set(1, 1)])], minutes: 42).minutes == 42)
        #expect(workout(0, [("bench", [set(1, 1, .warmup)])], minutes: 0.2).minutes == 0)
        #expect(Workout(name: "open", startedAt: now, entries: [Entry(exerciseId: "bench", sets: [set(1, 1)])]).minutes == 0)
    }
    @Test func bodyLogKeepsValuesAndHints() throws {
        var d = AppData()
        #expect(d.lastBody { $0.weight } == "–")
        d.logBody(BodyEntry(date: "2026-12-20", weight: 184, bodyFat: 17, muscle: 80))
        d.logBody(BodyEntry(date: "2026-12-22", weight: 183))
        d.logBody(BodyEntry(date: "2026-12-01", weight: 190))
        #expect(d.lastBody { $0.weight } == "183" && d.lastBody { $0.muscle } == "80")
        d.logBody(BodyEntry(date: "2026-12-20", weight: 185, bodyFat: 16))
        let day = d.bodyweights.filter { $0.date == "2026-12-20" }
        #expect(day.count == 1 && day[0].weight == 185 && day[0].bodyFat == 16 && day[0].muscle == 80)
        let web = try JSONDecoder().decode(BodyEntry.self, from: Data(#"{"id":"b","date":"2026-12-20","weight":"184.6","bodyFat":"","muscle":""}"#.utf8))
        #expect(web.weight == 184.6 && web.bodyFat == nil && web.muscle == nil)
        #expect(Muscle(saved: "Adductors") == .adductors && Muscle(saved: "Abductors") == .abductors)
    }
    @Test func formats() {
        #expect(Format.clock(3725) == "1:02:05" && Format.clock(65) == "1:05")
        #expect(Format.short(12_430) == "12.4k" && Format.short(950) == "950")
        #expect(Format.number(187.5) == "187.5" && Format.number(185) == "185")
        #expect(DayKey.string(now, utc) == "2026-12-16" && DayKey.string(DayKey.date("2026-02-03", utc)!, utc) == "2026-02-03")
    }
}

@Suite struct HeartTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    func at(_ s: Double) -> Date { start.addingTimeInterval(s) }
    func beat(_ s: Double, _ bpm: Int) -> HeartSample { HeartSample(date: at(s), bpm: bpm) }

    @Test func zones() {
        #expect([100, 114, 133, 152, 171, 200].map { HeartZone.zone(bpm: $0, max: 190) } == [1, 2, 3, 4, 5, 5])
        #expect(HeartZone.maxRate(age: 30) == 187)
        #expect(HeartZone.zone(bpm: 100, max: 0) == 5)
    }
    @Test func lateAndRepeatedSamplesCountOnce() {
        var log = HeartLog(workoutId: "w")
        log.add([beat(10, 120)], calories: 5)
        log.add([beat(20, 130)], calories: 9)
        log.add([beat(5, 110), beat(10.0004, 120), beat(20, 130)], calories: 4)
        log.add([beat(25, 0), beat(26, 400)])
        #expect(log.samples.map(\.bpm) == [110, 120, 130] && log.calories == 9)
    }
    @Test func summaryWeighsByTimeAndSkipsGaps() throws {
        var log = HeartLog(workoutId: "w")
        #expect(log.summary(start: start, end: at(60), maxRate: 190) == nil)
        log.add([beat(-5, 200), beat(0, 100), beat(10, 160), beat(300, 100), beat(900, 200)])
        let s = try #require(log.summary(start: start, end: at(310), maxRate: 190))
        // 10 s at 100, 15 s at 160 because the next sample was late, 10 s at 100.
        #expect(s.average == 126 && s.peak == 160 && s.zones == [20, 0, 0, 15, 0])
        #expect(s.line.count == 11 && s.line[0] == 130 && s.line[1] == 0 && s.line[10] == 100)
    }
    @Test func longWorkoutsKeepAShortLine() throws {
        var log = HeartLog(workoutId: "w")
        log.add(stride(from: 0.0, to: 4 * 3600, by: 5).map { beat($0, 120) })
        let s = try #require(log.summary(start: start, end: at(4 * 3600), maxRate: 190))
        #expect(s.line.count <= 121 && s.average == 120 && s.zones.reduce(0, +) == 4 * 3600)
    }
    @Test func recoveryNeedsAFullMinute() throws {
        var log = HeartLog(workoutId: "w")
        log.add([beat(0, 150), beat(30, 130), beat(60, 118), beat(100, 160), beat(130, 140), beat(160, 120)])
        log.restStarted(at: at(0)); log.restStarted(at: at(0.0004)); log.restEnded(at: at(90))
        log.restStarted(at: at(100)); log.restEnded(at: at(140))
        #expect(log.recovery(end: at(200)) == 32)
        log = HeartLog(workoutId: "w")
        log.add([beat(0, 150)]); log.restStarted(at: at(0))
        #expect(log.recovery(end: at(200)) == nil)
    }
    @Test func savedLogAndWorkoutRoundTrip() throws {
        var log = HeartLog(workoutId: "w")
        log.add([beat(0, 150), beat(5, 151)], calories: 12); log.restStarted(at: at(1))
        #expect(try Backup.decoder().decode(HeartLog.self, from: Backup.encoder().encode(log)) == log)
        let data = SampleData.make()
        #expect(data.workouts.allSatisfy { $0.heart != nil })
        #expect(try Backup.restore(Backup.export(data)).workouts.last?.heart == data.workouts.last?.heart)
    }
    @Test func lateBeatsStopAtTheEndOfTheWorkout() throws {
        func beat(_ s: Double, _ kcal: Double) -> HeartSample { HeartSample(date: at(s), bpm: 120, calories: kcal) }
        var log = HeartLog(workoutId: "w")
        log.add([beat(0, 0), beat(60, 10)], calories: 10)
        #expect(log.summary(start: at(0), end: at(600), maxRate: 190)?.calories == 10)
        log.add([beat(300, 50), beat(590, 98), beat(900, 160)])
        let s = log.summary(start: at(0), end: at(600), maxRate: 190)
        #expect(s?.calories == 98)
        // Beats saved before each had its own count still load.
        #expect(try Backup.decoder().decode(HeartSample.self, from: Data(#"{"date":"2026-01-01T10:00:00Z","bpm":90}"#.utf8)).calories == nil)
    }
    @Test func damagedHeartRateNeverBlocksABackup() throws {
        for bad in ["\"\"", "7", "[]", "{\"average\":\"x\",\"peak\":1e99,\"zones\":[1],\"line\":\"\",\"step\":0}"] {
            let json = "{\"id\":\"a\",\"name\":\"Push\",\"startedAt\":\"2026-01-01T10:00:00Z\",\"entries\":[],\"heart\":\(bad)}"
            let w = try Backup.decoder().decode(Workout.self, from: Data(json.utf8))
            #expect(w.heart?.zones.count == 5 && w.heart?.step ?? 0 > 0 && w.heart?.average == 0)
        }
        let old = "{\"id\":\"a\",\"name\":\"Push\",\"startedAt\":\"2026-01-01T10:00:00Z\",\"entries\":[]}"
        #expect(try Backup.decoder().decode(Workout.self, from: Data(old.utf8)).heart == nil)
    }
    @Test func finishingAndEditingKeepHeartRate() {
        var w = workout(1, [("bench", [set(185, 5)])])
        w.heart = SampleData.heart(start: w.startedAt, minutes: 10)
        #expect(w.finished(at: Date()).heart == w.heart && w.corrected(from: w, minutes: 20).heart == w.heart)
    }
    @Test func watchCatchesUpAfterBeingOutOfReach() {
        func state(_ id: String, _ v: Int) -> WatchState {
            WatchState(workoutId: id, version: v, name: "Push", startedAt: start, exercise: "Bench Press", next: nil,
                       doneSets: 0, totalSets: 3, restStart: nil, restEnd: nil, maxRate: 190)
        }
        let now = state("b", 4), saved = { (id: String) in id == "a" }
        #expect(WatchSync.reply(showing: nil, version: 0, current: now, isSaved: saved) == .state(now))
        #expect(WatchSync.reply(showing: "b", version: 3, current: now, isSaved: saved) == .state(now))
        #expect(WatchSync.reply(showing: "b", version: 4, current: now, isSaved: saved) == nil)
        #expect(WatchSync.reply(showing: "a", version: 9, current: now, isSaved: saved) == .finish(workoutId: "a", save: true))
        #expect(WatchSync.reply(showing: "c", version: 1, current: nil, isSaved: saved) == .finish(workoutId: "c", save: false))
        #expect(WatchSync.reply(showing: nil, version: 0, current: nil, isSaved: saved) == nil)
        #expect(!WatchSync.accepts(showing: "a", current: now) && WatchSync.accepts(showing: nil, current: now) && !WatchSync.accepts(showing: nil, current: nil))
        #expect(state("b", 5).replaces(now) && !state("b", 3).replaces(now) && state("c", 1).replaces(now) && now.replaces(nil))
    }
    @Test func messagesRoundTrip() throws {
        let sent: [WatchMessage] = [.beats([beat(1.25, 140)], calories: 3.5, workoutId: nil, version: 2), .completeSet("x", weight: 187.5, reps: 5), .completeSet("y", weight: nil, reps: 9), .skipRest]
        #expect(try JSONDecoder().decode([WatchMessage].self, from: JSONEncoder().encode(sent)) == sent)
        let finish = PhoneMessage.finish(workoutId: "a", save: true)
        #expect(try JSONDecoder().decode(PhoneMessage.self, from: JSONEncoder().encode(finish)) == finish)
    }
    @Test func sleepMergesSourcesAndUsesTheWakeDay() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/New_York")!
        func t(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 5, day: d, hour: h, minute: m))! }
        let hours = Sleep.hoursByDay([DateInterval(start: t(1, 23), end: t(2, 3)), DateInterval(start: t(2, 2), end: t(2, 6)),
                                      DateInterval(start: t(2, 14), end: t(2, 15)), DateInterval(start: t(2, 22), end: t(2, 23, 30))], calendar: cal)
        #expect(hours == [cal.startOfDay(for: t(2, 1)): 8, cal.startOfDay(for: t(3, 1)): 1.5])
    }
    @Test func usualNeedsAWeek() {
        func series(_ n: Int, _ m: HealthMetric = .restingHeartRate) -> HealthSeries {
            HealthSeries(m, Dictionary(uniqueKeysWithValues: (0..<n).map { (at(Double($0) * 86400), $0 == n - 1 ? 60 : 50) }))
        }
        #expect(series(7).usual == nil && series(8).usual == 50 && series(8).latest?.value == 60 && series(8).usualText == "Usually 50")
        #expect(HealthSeries(.steps, [start: 0]).latest == nil)
        #expect(HealthMetric.sleep.text(7.996) == "8h 0m" && HealthMetric.cardioFitness.text(44.44) == "44.4")
        #expect(SampleData.health().count == HealthMetric.allCases.count)
    }
}

@Suite struct DrawingTests {
    @Test func everyBuiltinHasADemoAndEveryDemoAnExercise() {
        #expect(Set(Demos.all.keys) == Set(Seeds.exercises.map(\.id)))
        #expect(Set(Seeds.cues.keys) == Set(Seeds.exercises.filter { $0.muscle != .cardio }.map(\.id)))
    }
    @Test func routinesUseRealExercises() {
        let ids = Set(Seeds.exercises.map(\.id))
        #expect(Seeds.routines.allSatisfy { $0.exerciseIds.allSatisfy(ids.contains) })
    }
    @Test func bonesKeepTheirLength() {
        for target in [Pt(10, 10), Pt(0, 0), Pt(500, 3), Pt(0, 53.999)] {
            let (e, h) = Demo.reach(Pt(0, 0), target, 27, 27, 1)
            #expect(abs(e.length - 27) < 0.01 && abs((h - e).length - 27) < 0.01)
        }
    }
    @Test(arguments: Seeds.exercises) func demoStaysInFrameAndHighlights(ex: Exercise) throws {
        let demo = try #require(Demos.demo(for: ex.id))
        var lit = false
        for i in 0..<24 {
            for s in demo.frame(phase: Double(i) / 24, primary: ex.muscle, secondary: ex.secondary) {
                let (pts, paint) = switch s { case .line(let a, let b, _, let p): ([a, b], p); case .circle(let c, _, let p): ([c], p) }
                lit = lit || paint == .primary || paint == .secondary
                for p in pts where paint == .body || paint == .far {
                    #expect((-1...201).contains(p.x) && (Demo.top - 1...184).contains(p.y), "\(ex.id) leaves the frame at \(p)")
                }
            }
        }
        #expect(lit)
    }
    @Test func everyMuscleHasAnExerciseAndASplitDay() {
        #expect(Muscle.trainable.count == 20)
        #expect(Set(Seeds.exercises.map(\.id)).count == Seeds.exercises.count)
        #expect(Set(Seeds.exercises.map(\.muscle)).isSuperset(of: Muscle.trainable))
        #expect(Seeds.exercises.allSatisfy { !$0.secondary.contains($0.muscle) })
    }
    @Test func everyTrainableMuscleIsOnTheMap() {
        #expect(Set((BodyMap.front + BodyMap.back).map(\.muscle)) == Set(Muscle.trainable))
        #expect(Set((BodyMap.front + BodyMap.back).map(\.id)).count == BodyMap.front.count + BodyMap.back.count)
    }

    @Test func placesCountWarmupsApart() {
        let e = Entry(exerciseId: "x", sets: [WorkoutSet(type: .warmup), WorkoutSet(type: .warmup), WorkoutSet(), WorkoutSet(type: .drop)])
        #expect(e.sets.indices.map(e.place) == ["Warm-up 1 of 2", "Warm-up 2 of 2", "Set 1 of 2", "Set 2 of 2"])
        #expect(e.place(of: 9) == "")
    }

    @Test func aRestThatRanOutStillTapsTheWrist() {
        let now = Date(timeIntervalSince1970: 1000)
        #expect(WatchSync.ranOut(now.addingTimeInterval(0.4), now: now) && WatchSync.ranOut(now.addingTimeInterval(-3), now: now))
        #expect(!WatchSync.ranOut(now.addingTimeInterval(30), now: now) && !WatchSync.ranOut(nil, now: now))
    }

    @Test func watchChangesTheNextSet() {
        let bench = Exercise(id: "bench", name: "Bench Press", muscle: .chest)
        let next = WatchSet(set: WorkoutSet(id: "a", weight: 187.5, reps: 5), exercise: bench, place: "Set 1 of 2", step: 5)
        #expect(next.line() == "Set 1 of 2  ·  187.5 lb × 5 reps" && next.edited(weightClicks: 0, repClicks: 0) == next.set)
        let more = next.edited(weightClicks: 1, repClicks: -9)
        #expect(more.weight == 192.5 && more.reps == 1 && next.line(more) == "Set 1 of 2  ·  192.5 lb × 1 rep")
        #expect(next.edited(weightClicks: -99, repClicks: 0).weight == nil)
        let blank = WatchSet(set: WorkoutSet(id: "a"), exercise: bench, place: "Set 1 of 1", step: 0.1)
        #expect(blank.line() == "Set 1 of 1" && blank.edited(weightClicks: 3, repClicks: 8).weight == 0.3)

        var w = Workout(name: "Push", entries: [Entry(exerciseId: "bench", sets: [next.set, WorkoutSet(id: "b")])])
        #expect(w.completeNext("b", weight: 1, reps: 1) == nil && w.completeNext("a", weight: 1, reps: 0) == nil && w.doneSets == 0)
        #expect(w.completeNext("a", weight: 192.5, reps: 4)?.done == true)
        // The next blank set takes the numbers that were really lifted, and the same message again changes nothing.
        #expect(w.entries[0].sets[1].weight == 192.5 && w.entries[0].sets[1].reps == 4 && w.completeNext("a", weight: 1, reps: 1) == nil)
    }

    @Test func cardioNeverGainsPounds() {
        let day = Date(timeIntervalSince1970: 1_700_000_000), run = Exercise(id: "run", name: "Run", muscle: .cardio)
        let lift = Exercise(id: "lift", name: "Lift", muscle: .chest)
        let done = { (id: String, n: Double) in Entry(exerciseId: id, sets: [WorkoutSet(weight: n, reps: 20, done: true)]) }
        let w = Workout(name: "A", startedAt: day, finishedAt: day.addingTimeInterval(1800), entries: [done("run", 2), done("lift", 100)])
        let index = TrainingIndex(workouts: [w], exercises: [run, lift])
        #expect(Planner.entry("run", index: index, targetReps: 20, increment: 5).sets[0].weight == 2)
        #expect(Planner.entry("lift", index: index, targetReps: 20, increment: 5).sets[0].weight == 105)
        #expect(index.topLifts(5).map(\.id) == ["lift"])
    }

    @Test func rangesMatchASlowSearch() {
        let index = TrainingIndex(workouts: SampleData.make().workouts), all = index.stats
        for (a, b) in [(0, 1), (3, 9), (0, all.count - 1), (5, 5)] {
            let range = all[a].date..<all[b].date
            #expect(Array(index.stats(in: range)) == all.filter { range.contains($0.date) })
        }
        #expect(index.stats(in: .distantPast ..< .distantFuture).count == all.count && TrainingIndex().stats(in: .distantPast ..< .distantFuture).isEmpty)
    }

    @Test func shortNumbersDropAnEmptyDecimal() {
        #expect([9999, 10_000, 12_400, 57_840, 99_960, 128_000].map(Format.short) == ["9999", "10k", "12.4k", "57.8k", "100k", "128k"])
    }
}
