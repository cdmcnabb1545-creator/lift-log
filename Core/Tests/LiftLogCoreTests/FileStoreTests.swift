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
        try block()
        var data = AppData()
        #expect(store.replace(with: data, open: open))
        data.settings.weeklyGoal = 6
        store.save(data); store.save(active: open); store.save(data); store.waitUntilSaved()
        try files.removeItem(at: active)
        var loaded = FileStore(folder: folder).load()
        #expect(loaded.active == open && loaded.data == data)

        // Discarded, before or after it got its own file: it stays gone.
        for blocked in [true, false] {
            try block()
            #expect(store.replace(with: data, open: open))
            if !blocked { try files.removeItem(at: active); store.save(active: open) }
            store.save(active: nil); store.waitUntilSaved()
            loaded = FileStore(folder: folder).load()
            #expect(loaded.active == nil && loaded.data == data)
        }

        // Finished before it ever had a file: it is in history once and does not open again.
        try block()
        #expect(store.replace(with: data, open: open))
        data.workouts = [open.finished(at: Date(timeIntervalSince1970: 90))]
        #expect(store.saveNow(data))
        store.save(active: nil); store.waitUntilSaved()
        loaded = FileStore(folder: folder).load()
        #expect(loaded.active == nil && loaded.data == data)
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
