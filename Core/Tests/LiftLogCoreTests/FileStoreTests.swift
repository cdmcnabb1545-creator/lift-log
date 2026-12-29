import Foundation
import Testing
@testable import LiftLogCore

struct FileStoreTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var log: URL { folder.appendingPathComponent("liftlog.json") }

    private func filled() -> FileStore {
        let store = FileStore(folder: folder)
        store.save(SampleData.make()); store.save(active: Workout(id: "open", name: "Open"))
        store.waitUntilSaved()
        return store
    }

    @Test func savesAndLoadsEverything() {
        let store = filled(), rest = RestTimer(start: Date(timeIntervalSince1970: 100), end: Date(timeIntervalSince1970: 220))
        store.save(rest: rest); store.save(heart: HeartLog(workoutId: "open")); store.waitUntilSaved()
        let loaded = store.load()
        #expect(!loaded.data.workouts.isEmpty && loaded.active?.name == "Open" && loaded.rest == rest && loaded.heart?.workoutId == "open")
        #expect(loaded.problem == nil && !store.isLocked)
        store.save(active: nil); store.waitUntilSaved()
        #expect(store.load().active == nil && store.load().heart == nil)
    }

    @Test func saysWhenTheLogDidNotReachTheDisk() throws {
        let store = filled()
        var data = store.load().data
        data.workouts.removeFirst()
        #expect(store.saveNow(data) && store.load().data == data)
        var late = HeartLog(workoutId: "done")
        late.add([HeartSample(date: Date(timeIntervalSince1970: 5), bpm: 120)])
        store.save(lateHeart: late); store.waitUntilSaved()
        #expect(store.load().lateHeart == late)
        try FileManager.default.removeItem(at: folder)
        #expect(!store.saveNow(data))
    }

    @Test func anImportCutShortIsFinishedNextTime() throws {
        let store = filled(), active = folder.appendingPathComponent("active-workout.json")
        var data = AppData()
        data.exercises.append(Exercise(id: "mine", name: "Sled", muscle: .cardio))
        let open = Workout(id: "new", name: "New", startedAt: Date(timeIntervalSince1970: 50), entries: [Entry(exerciseId: "mine", sets: [])])
        #expect(store.replace(with: data, open: open))
        var loaded = store.load()
        #expect(loaded.active == open && loaded.data == data)
        // Stopped after the first of the three writes.
        var all = data
        all.workouts = [open]
        #expect(store.saveNow(all))
        try FileManager.default.removeItem(at: active)
        for _ in 0..<2 {
            loaded = store.load(); store.waitUntilSaved()
            #expect(loaded.active == open && loaded.data == data)
        }
        // Stopped after the second.
        #expect(store.saveNow(all))
        loaded = store.load(); store.waitUntilSaved()
        #expect(loaded.active == open && loaded.data == data)
    }

    @Test func anImportedWorkoutIsKeptUntilItHasItsOwnFile() throws {
        let store = filled(), active = folder.appendingPathComponent("active-workout.json"), files = FileManager.default
        var set = WorkoutSet(weight: 100, reps: 5); set.done = true
        let open = Workout(id: "new", name: "New", startedAt: Date(timeIntervalSince1970: 50), entries: [Entry(exerciseId: "bench", sets: [set])])
        // A folder with something in it cannot be replaced by a file, so writing the open workout fails.
        func block() throws {
            try? files.removeItem(at: active)
            try files.createDirectory(at: active.appendingPathComponent("x"), withIntermediateDirectories: true)
        }
        // Loading can write too, so that has to be over before the next step.
        func reopened() -> FileStore.Loaded {
            let fresh = FileStore(folder: folder), loaded = fresh.load()
            fresh.waitUntilSaved()
            return loaded
        }
        try block()
        var data = AppData()
        #expect(store.replace(with: data, open: open))
        data.settings.weeklyGoal = 6
        store.save(data); store.save(active: open); store.save(data); store.waitUntilSaved()
        try files.removeItem(at: active)
        var loaded = reopened()
        #expect(loaded.active == open && loaded.data == data)

        // Discarded, before or after it got its own file: it stays gone.
        for blocked in [true, false] {
            try block()
            #expect(store.replace(with: data, open: open))
            if !blocked { try files.removeItem(at: active); store.save(active: open) }
            store.save(active: nil); store.waitUntilSaved()
            loaded = reopened()
            #expect(loaded.active == nil && loaded.data == data)
        }

        // Finished before it ever had a file: it is in history once and does not open again.
        try block()
        #expect(store.replace(with: data, open: open))
        data.workouts = [open.finished(at: Date(timeIntervalSince1970: 90))]
        #expect(store.saveNow(data))
        store.save(active: nil); store.waitUntilSaved()
        loaded = reopened()
        #expect(loaded.active == nil && loaded.data == data)
    }

    /// Random saves, imports, finishes and discards, while each file randomly fails to write. After every step a fresh copy
    /// of the app must load what this one was told is saved.
    @Test(arguments: 0..<80) func nothingIsLostWhenWritesFail(seed: UInt64) throws {
        final class Disk: @unchecked Sendable { var full: Set<String> = [] }
        struct Full: Error {}
        struct Dice: RandomNumberGenerator {
            var state: UInt64
            mutating func next() -> UInt64 {
                state &+= 0x9E37_79B9_7F4A_7C15
                var z = state
                z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
                z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
                return z ^ (z >> 31)
            }
        }
        let disk = Disk(), files = FileManager.default, copy = folder.appendingPathExtension("copy")
        var dice = Dice(state: seed), store = FileStore(folder: folder), made = 0
        func attach() { store.writeFile = { if disk.full.contains($1.lastPathComponent) { throw Full() }; try $0.write(to: $1, options: .atomic) } }
        func workout() -> Workout {
            made += 1
            var set = WorkoutSet(weight: 100, reps: 5); set.done = true
            return Workout(id: "w\(made)", name: "0", startedAt: Date(timeIntervalSince1970: Double(made) * 100), entries: [Entry(exerciseId: "bench", sets: [set])])
        }
        attach()
        var data = AppData(), active: Workout?, dataSaved = true, activeSaved = true, log: [String] = []
        store.save(data)
        for _ in 0..<40 {
            disk.full = []
            if Int.random(in: 0..<3, using: &dice) == 0 { disk.full.insert("liftlog.json") }
            if Int.random(in: 0..<3, using: &dice) == 0 { disk.full.insert("active-workout.json") }
            let logFull = disk.full.contains("liftlog.json"), activeFull = disk.full.contains("active-workout.json")
            let step = Int.random(in: 0..<7, using: &dice)
            switch step {
            case 0:
                data.settings.weeklyGoal = data.settings.weeklyGoal % 14 + 1
                store.save(data); dataSaved = !logFull
                if active == nil, dataSaved { activeSaved = true }
            case 1:
                active = active ?? workout()
                active!.name += "1"
                store.save(active: active); activeSaved = !activeFull
            case 2:
                // With a full disk an imported workout's copy stays in the log until the next write that works. Until then it
                // could open again, or land in history if another workout is open.
                if active != nil, logFull { activeSaved = false; dataSaved = false } else if active != nil { activeSaved = true }
                active = nil; store.save(active: nil)
            case 3:
                guard let open = active else { continue }
                var new = data
                new.workouts.append(open.finished(at: open.startedAt.addingTimeInterval(50)))
                let saved = store.saveNow(new)
                #expect(saved == !logFull)
                if saved { data = new; dataSaved = true; active = nil; activeSaved = true; store.save(active: nil) }
            case 4, 5:
                var new = AppData()
                new.workouts = [workout().finished(at: Date(timeIntervalSince1970: Double(made) * 100 + 50))]
                let open = active == nil && step == 4 ? workout() : nil
                let saved = store.replace(with: new, open: open)
                #expect(saved == !logFull)
                if saved { data = new; dataSaved = true; if let open { active = open; activeSaved = true } else if active == nil { activeSaved = true } }
            default:
                // The app is closed and opened again, when it holds nothing that is not on the disk.
                guard dataSaved, activeSaved else { continue }
                store.waitUntilSaved(); store = FileStore(folder: folder); attach(); _ = store.load()
            }
            log.append("\(step)\(logFull ? "L" : "")\(activeFull ? "A" : "")")
            store.waitUntilSaved()
            try? files.removeItem(at: copy)
            try files.copyItem(at: folder, to: copy)
            let fresh = FileStore(folder: copy), loaded = fresh.load()
            fresh.waitUntilSaved()
            if dataSaved { #expect(loaded.data == data, "\(log)") }
            if activeSaved { #expect(loaded.active == active, "\(log)") }
            if (dataSaved && loaded.data != data) || (activeSaved && loaded.active != active) { return }
        }
    }

    @Test func aFileThatCannotBeReadYetIsNeverReplaced() throws {
        let store = filled(), kept = folder.appendingPathComponent("kept"), files = FileManager.default
        let count = store.load().data.workouts.count
        // A folder in its place exists but cannot be read, like a file iOS keeps locked until the first unlock.
        try files.moveItem(at: log, to: kept)
        try files.createDirectory(at: log, withIntermediateDirectories: true)
        let locked = store.load()
        #expect(locked.problem == FileStore.lockedMessage && store.isLocked)
        // The open workout is readable, but sets added to it could not be saved, so it is held back too.
        #expect(locked.active == nil && locked.data.workouts.isEmpty)
        store.save(AppData()); store.save(active: nil); store.waitUntilSaved()
        try files.removeItem(at: log)
        try files.moveItem(at: kept, to: log)
        let loaded = store.load()
        #expect(loaded.data.workouts.count == count && loaded.active?.name == "Open" && loaded.problem == nil && !store.isLocked)
    }

    @Test func aLockedOpenWorkoutHoldsBackTheRest() throws {
        let store = filled(), open = folder.appendingPathComponent("active-workout.json"), files = FileManager.default
        try files.removeItem(at: open)
        try files.createDirectory(at: open, withIntermediateDirectories: true)
        try Data("{broken".utf8).write(to: log)
        #expect(store.load().data.workouts.isEmpty && store.isLocked)
        // The damaged log is dealt with once everything can be read, so its warning is not lost.
        #expect(files.fileExists(atPath: log.path))
        try files.removeItem(at: open)
        #expect(store.load().problem?.contains("unreadable-") == true && !store.isLocked)
    }

    @Test func aDamagedFileIsKeptAside() throws {
        let store = filled()
        try Data("{broken".utf8).write(to: log)
        #expect(store.load().problem != nil && !store.isLocked)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let aside = try #require(names.first { $0.hasPrefix("unreadable-") })
        #expect(try String(contentsOf: folder.appendingPathComponent(aside), encoding: .utf8) == "{broken")
    }
}
