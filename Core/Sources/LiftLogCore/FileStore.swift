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
    /// True when iOS would not hand over a saved file, such as before the first unlock after a restart.
    /// Nothing is written while it is true, so the real log cannot be replaced by an empty one.
    public private(set) var isLocked = false
    public static let lockedMessage = "Your saved log can't be opened right now. Nothing has been changed. Close Lift Log and open it again."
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
            if let next = all.takeOpenWorkout(replacing: out.data, current: out.active) { out.active = next; save(active: next) }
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

    public func save(_ data: AppData) { write(data, to: dataURL) }

    /// Waits for the disk and says whether the log is safely there. Anything already waiting is written first.
    public func saveNow(_ data: AppData) -> Bool {
        guard !isLocked else { return false }
        return queue.sync {
            do { try Backup.encoder().encode(data).write(to: dataURL, options: .atomic); return true } catch { return false }
        }
    }

    /// Swaps in an imported backup, and says whether it is safely on the disk. The first write holds everything in one file,
    /// the open workout with the exercises it uses, so `load` can finish the job if the app stops before the last one.
    public func replace(with data: AppData, open: Workout?) -> Bool {
        guard let open else { return saveNow(data) }
        var all = data
        all.workouts.append(open)
        guard saveNow(all) else { return false }
        return queue.sync {
            do {
                try Backup.encoder().encode(open).write(to: activeURL, options: .atomic)
                try Backup.encoder().encode(data).write(to: dataURL, options: .atomic)
            } catch { onError?("Could not save your log: \(error.localizedDescription)") }
            return true
        }
    }

    public func save(active: Workout?) { write(active, orRemove: activeURL) }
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
