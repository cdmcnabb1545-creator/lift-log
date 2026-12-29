import Foundation

public struct RestTimer: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public init(start: Date, end: Date) { self.start = start; self.end = end }
}

/// Small JSON files, written in order on one background queue so the interface never waits for the disk.
public final class FileStore: @unchecked Sendable {
    private let queue = DispatchQueue(label: "liftlog.store", qos: .utility)
    private let folder: URL
    private var dataURL: URL { folder.appendingPathComponent("liftlog.json") }
    private var restURL: URL { folder.appendingPathComponent("rest.json") }
    private var heartURL: URL { folder.appendingPathComponent("heart.json") }
    /// Heartbeats of the last finished workout, kept until the Watch has sent the rest.
    private var lateHeartURL: URL { folder.appendingPathComponent("heart-finished.json") }
    private var activeURL: URL { folder.appendingPathComponent("active-workout.json") }
    /// An imported open workout that has not reached its own file yet. Until it does, every write of the log carries a copy
    /// of it, and `load` picks it up from there. Only touched on `queue`.
    private var unsettled: Workout?
    /// The newest log, while the one on the disk may still hold a copy of an open workout. Only touched on `queue`.
    private var carrying: AppData?
    /// True when iOS would not hand over a saved file, such as before the first unlock after a restart.
    /// Nothing is written while it is true, so the real log cannot be replaced by an empty one.
    public private(set) var isLocked = false
    public static let lockedMessage = "Your saved log can't be opened right now. Nothing has been changed. Close Lift Log and open it again."
    /// Replaced in tests to act out a full disk.
    var writeFile: @Sendable (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }
    public var onError: (@Sendable (String) -> Void)?

    public init(folder: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    public struct Loaded {
        public var data = AppData()
        public var active: Workout?
        public var rest: RestTimer?
        public var heart: HeartLog?
        public var lateHeart: HeartLog?
        public var problem: String?
    }

    /// All or nothing: while either file is locked, neither is returned, so nobody can work on half of a log that will not be saved.
    public func load() -> Loaded {
        var out = Loaded()
        let data = contents(of: dataURL), open = contents(of: activeURL)
        isLocked = data.locked || open.locked
        guard !isLocked else { out.problem = Self.lockedMessage; return out }
        if let saved: AppData = decode(data.saved, from: dataURL, problem: &out.problem) { out.data = saved }
        out.active = decode(open.saved, from: activeURL, problem: &out.problem)
        if out.data.workouts.contains(where: { $0.finishedAt == nil }) {
            // An import was cut short. See `replace`.
            var all = out.data
            let next = all.takeOpenWorkout(replacing: out.data, current: out.active)
            queue.sync { unsettled = next; carrying = all }
            if let next { out.active = next; save(active: next) }
            out.data = all
            save(all)
        }
        // Only a countdown, so an unreadable one is not worth a warning.
        out.rest = (try? Data(contentsOf: restURL)).flatMap { try? Backup.decoder().decode(RestTimer.self, from: $0) }
        // Extra detail for the open workout, which is safe without it.
        if let id = out.active?.id, let saved = try? Data(contentsOf: heartURL),
           let log = try? Backup.decoder().decode(HeartLog.self, from: saved), log.workoutId == id { out.heart = log }
        out.lateHeart = (try? Data(contentsOf: lateHeartURL)).flatMap { try? Backup.decoder().decode(HeartLog.self, from: $0) }
        return out
    }

    private func contents(of url: URL) -> (saved: Data?, locked: Bool) {
        guard FileManager.default.fileExists(atPath: url.path) else { return (nil, false) }
        let saved = try? Data(contentsOf: url)
        return (saved, saved == nil)
    }

    /// A damaged file is moved aside, never overwritten.
    private func decode<T: Decodable>(_ saved: Data?, from url: URL, problem: inout String?) -> T? {
        guard let saved else { return nil }
        do {
            return try Backup.decoder().decode(T.self, from: saved)
        } catch {
            let aside = folder.appendingPathComponent("unreadable-\(Int(Date().timeIntervalSince1970))-\(url.lastPathComponent)")
            try? FileManager.default.moveItem(at: url, to: aside)
            problem = "Your saved log could not be opened, so Lift Log started fresh. The old file was kept as \(aside.lastPathComponent)."
            return nil
        }
    }

    public func save(_ data: AppData) {
        guard !isLocked else { return }
        queue.async { [self] in attempt { try writeLog(data) } }
    }

    private func writeLog(_ data: AppData) throws {
        var all = data, copied = false
        if let unsettled, !all.workouts.contains(where: { $0.id == unsettled.id }) { all.workouts.append(unsettled); copied = true }
        if copied || carrying != nil { carrying = data }
        try writeFile(Backup.encoder().encode(all), dataURL)
        if !copied { carrying = nil }
    }

    /// The open workout has its own file, or is gone, so its copy is taken out of the log. Otherwise it could open again later.
    private func settle() throws {
        unsettled = nil
        if let carrying { try writeLog(carrying) }
    }

    private func writeActive(_ open: Workout) throws {
        try writeFile(Backup.encoder().encode(open), activeURL)
        try settle()
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { onError?("Could not save your log: \(error.localizedDescription)") }
    }

    /// Waits for the disk and says whether the log is safely there. Anything already waiting is written first.
    public func saveNow(_ data: AppData) -> Bool {
        guard !isLocked else { return false }
        return queue.sync { commit(data) }
    }

    /// Writes the log, or leaves everything as it was. The caller keeps its old data when this fails, so the new data must not
    /// be picked up by a later write.
    private func commit(_ data: AppData, open: Workout? = nil) -> Bool {
        let before = (unsettled, carrying)
        if let open { unsettled = open }
        do { try writeLog(data); return true } catch {
            (unsettled, carrying) = before
            return false
        }
    }

    /// Swaps in an imported backup, and says whether it is safely on the disk. The first write holds everything in one file,
    /// the open workout with the exercises it uses, so `load` can finish the job if the app stops before the last one.
    public func replace(with data: AppData, open: Workout?) -> Bool {
        guard let open else { return saveNow(data) }
        guard !isLocked else { return false }
        return queue.sync {
            guard commit(data, open: open) else { return false }
            attempt { try writeActive(open) }
            return true
        }
    }

    public func save(active: Workout?) {
        guard !isLocked else { return }
        queue.async { [self] in
            if let active { attempt { try writeActive(active) }; return }
            try? FileManager.default.removeItem(at: activeURL)
            attempt { try settle() }
        }
    }
    public func save(rest: RestTimer?) { write(rest, orRemove: restURL) }
    public func save(heart: HeartLog?) { write(heart, orRemove: heartURL) }
    public func save(lateHeart: HeartLog?) { write(lateHeart, orRemove: lateHeartURL) }

    private func write<T: Encodable & Sendable>(_ value: T?, orRemove url: URL) {
        guard !isLocked else { return }
        if let value { write(value, to: url); return }
        queue.async { try? FileManager.default.removeItem(at: url) }
    }

    private func write<T: Encodable & Sendable>(_ value: T, to url: URL) {
        guard !isLocked else { return }
        queue.async { [onError] in
            do { try Backup.encoder().encode(value).write(to: url, options: .atomic) }
            catch { onError?("Could not save your log: \(error.localizedDescription)") }
        }
    }

    public func waitUntilSaved() { queue.sync {} }
}
