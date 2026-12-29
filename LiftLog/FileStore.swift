import Foundation
import LiftLogCore

/// Small JSON files, written in order on one background queue so the interface never waits for the disk.
final class FileStore: @unchecked Sendable {
    private let queue = DispatchQueue(label: "liftlog.store", qos: .utility)
    private let folder: URL
    private var dataURL: URL { folder.appendingPathComponent("liftlog.json") }
    private var restURL: URL { folder.appendingPathComponent("rest.json") }
    private var heartURL: URL { folder.appendingPathComponent("heart.json") }
    private var activeURL: URL { folder.appendingPathComponent("active-workout.json") }
    var onError: (@Sendable (String) -> Void)?

    init(folder: URL = URL.applicationSupportDirectory) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    struct Loaded {
        var data = AppData()
        var active: Workout?
        var rest: RestTimer?
        var heart: HeartLog?
        var problem: String?
    }

    func load() -> Loaded {
        var out = Loaded()
        if let saved: AppData = read(dataURL, problem: &out.problem) { out.data = saved }
        out.active = read(activeURL, problem: &out.problem)
        // Only a countdown, so an unreadable one is not worth a warning.
        out.rest = (try? Data(contentsOf: restURL)).flatMap { try? Backup.decoder().decode(RestTimer.self, from: $0) }
        // Extra detail for the open workout, which is safe without it.
        if let id = out.active?.id, let saved = try? Data(contentsOf: heartURL),
           let log = try? Backup.decoder().decode(HeartLog.self, from: saved), log.workoutId == id { out.heart = log }
        return out
    }

    /// A file that cannot be read is moved aside, never overwritten.
    private func read<T: Decodable>(_ url: URL, problem: inout String?) -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try Backup.decoder().decode(T.self, from: Data(contentsOf: url))
        } catch {
            let aside = folder.appendingPathComponent("unreadable-\(Int(Date().timeIntervalSince1970))-\(url.lastPathComponent)")
            try? FileManager.default.moveItem(at: url, to: aside)
            problem = "Your saved log could not be opened, so Lift Log started fresh. The old file was kept as \(aside.lastPathComponent)."
            return nil
        }
    }

    func save(_ data: AppData) { write(data, to: dataURL) }

    func save(active: Workout?) { write(active, orRemove: activeURL) }
    func save(rest: RestTimer?) { write(rest, orRemove: restURL) }
    func save(heart: HeartLog?) { write(heart, orRemove: heartURL) }

    private func write<T: Encodable & Sendable>(_ value: T?, orRemove url: URL) {
        if let value { write(value, to: url); return }
        queue.async { try? FileManager.default.removeItem(at: url) }
    }

    private func write<T: Encodable & Sendable>(_ value: T, to url: URL) {
        queue.async { [onError] in
            do { try Backup.encoder().encode(value).write(to: url, options: .atomic) }
            catch { onError?("Could not save your log: \(error.localizedDescription)") }
        }
    }

    func waitUntilSaved() { queue.sync {} }
}
