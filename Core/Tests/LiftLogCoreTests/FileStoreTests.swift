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

    @Test func aFileThatCannotBeReadYetIsNeverReplaced() throws {
        let store = filled(), kept = folder.appendingPathComponent("kept"), files = FileManager.default
        let count = store.load().data.workouts.count
        // A folder in its place exists but cannot be read, like a file iOS keeps locked until the first unlock.
        try files.moveItem(at: log, to: kept)
        try files.createDirectory(at: log, withIntermediateDirectories: true)
        #expect(store.load().problem == FileStore.lockedMessage && store.isLocked)
        store.save(AppData()); store.save(active: nil); store.waitUntilSaved()
        try files.removeItem(at: log)
        try files.moveItem(at: kept, to: log)
        let loaded = store.load()
        #expect(loaded.data.workouts.count == count && loaded.active?.name == "Open" && loaded.problem == nil && !store.isLocked)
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
