import Foundation

/// Holds data this app does not use yet (such as food logged in the web prototype) so it survives a round trip.
public enum JSONValue: Codable, Hashable, Sendable {
    case string(String), number(Double), bool(Bool), array([JSONValue]), object([String: JSONValue]), null
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
}

/// Everything the app saves. The JSON shape matches the web prototype's backup file.
public struct AppData: Codable, Hashable, Sendable {
    public var schema = 1
    public var exercises: [Exercise]
    public var routines: [Routine]
    public var workouts: [Workout]
    public var bodyweights: [BodyEntry]
    public var meals: [JSONValue]
    public var settings: Settings

    public init() {
        exercises = Seeds.exercises
        routines = Seeds.routines
        workouts = []; bodyweights = []; meals = []; settings = Settings()
    }

    enum CodingKeys: String, CodingKey { case schema, exercises, routines, workouts, bodyweights, meals, settings }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = try c.decodeIfPresent(Int.self, forKey: .schema) ?? 1
        let saved = try c.decode([Exercise].self, forKey: .exercises)
        let seedIds = Set(Seeds.exercises.map(\.id))
        // Built-ins always come from the app, so older files pick up secondary muscles and new exercises.
        exercises = Seeds.exercises + saved.filter { !seedIds.contains($0.id) }
        routines = try c.decode([Routine].self, forKey: .routines)
        workouts = try c.decode([Workout].self, forKey: .workouts)
        bodyweights = try c.decode([BodyEntry].self, forKey: .bodyweights)
        meals = try c.decodeIfPresent([JSONValue].self, forKey: .meals) ?? []
        settings = try c.decodeIfPresent(Settings.self, forKey: .settings) ?? Settings()
    }

    /// Exercises to choose from.
    public var library: [Exercise] { exercises.filter { !$0.deleted } }

    /// Removes the person's own exercises. One that a workout used is only hidden: without its muscle, old cardio would
    /// turn into weight lifted.
    public mutating func deleteExercises(_ ids: Set<String>, open: Workout?) {
        let used = Set((workouts + [open].compactMap { $0 }).flatMap(\.entries).map(\.exerciseId))
        exercises.removeAll { ids.contains($0.id) && !$0.builtin && !used.contains($0.id) }
        for i in exercises.indices where ids.contains(exercises[i].id) && !exercises[i].builtin { exercises[i].deleted = true }
        for i in routines.indices { routines[i].exerciseIds.removeAll(where: ids.contains) }
    }

    /// Prepares a backup to replace `old`. Returns its open workout if this iPhone has none open. Any other unfinished
    /// workout goes to history with the sets that were checked off, so nothing logged is dropped.
    public mutating func takeOpenWorkout(replacing old: AppData, current: Workout?) -> Workout? {
        var open = workouts.filter { $0.finishedAt == nil }.sorted { $0.startedAt < $1.startedAt }
        workouts.removeAll { $0.finishedAt == nil }
        // Already open here, or already finished.
        let settled = Set(workouts.map(\.id) + [current?.id].compactMap { $0 })
        open.removeAll { settled.contains($0.id) }
        let next = current == nil ? open.popLast() : nil
        workouts += open.map { $0.finished(at: $0.startedAt) }.filter { !$0.entries.isEmpty }
        // The workout still open here may use an exercise the backup does not have.
        let used = Set(current?.entries.map(\.exerciseId) ?? []), known = Set(exercises.map(\.id))
        exercises += old.exercises.filter { used.contains($0.id) && !known.contains($0.id) }
        return next
    }

    /// One entry a day. Logging again updates it, and a field left blank keeps that day's value.
    public mutating func logBody(_ new: BodyEntry) {
        var entry = new
        if let old = bodyweights.last(where: { $0.date == new.date }) {
            entry.id = old.id
            entry.bodyFat = new.bodyFat ?? old.bodyFat
            entry.muscle = new.muscle ?? old.muscle
        }
        bodyweights.removeAll { $0.date == entry.date }
        bodyweights.append(entry)
    }

    /// The most recent value of one body measurement, for a field's hint. A dash if there is none.
    public func lastBody(_ value: (BodyEntry) -> Double?) -> String {
        bodyweights.sorted { $0.date > $1.date }.lazy.compactMap(value).first.map(Format.number) ?? "–"
    }
}

public enum Backup {
    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, enc in
            var c = enc.singleValueContainer()
            // The format cuts off after milliseconds, so without this a date could lose one every time it is saved.
            let whole = Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded() / 1000 + 0.0001)
            try c.encode(whole.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        return e
    }

    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            if let v = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(s) { return v }
            if let v = try? Date.ISO8601FormatStyle().parse(s) { return v }
            throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "Bad date \(s)"))
        }
        return d
    }

    /// The open workout is saved apart from the rest, so it is added here.
    public static func export(_ data: AppData, open: Workout? = nil) throws -> Data {
        var all = data
        if let open { all.workouts.append(open) }
        return try encoder().encode(all)
    }
    public static func restore(_ data: Data) throws -> AppData { try decoder().decode(AppData.self, from: data) }

    public static func csv(_ data: AppData, calendar: Calendar = .current) -> String {
        let byId = Dictionary(data.exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var rows = [["date", "workout", "exercise", "muscle", "set", "type", "weight_lb", "reps", "rpe", "e1rm", "notes"]]
        for w in data.workouts.filter({ $0.finishedAt != nil }).sorted(by: { $0.startedAt < $1.startedAt }) {
            for e in w.entries {
                let ex = byId[e.exerciseId]
                for (i, s) in e.sets.filter(\.done).enumerated() {
                    rows.append([DayKey.string(w.startedAt, calendar), w.name, ex?.name ?? e.exerciseId, ex?.muscle.rawValue ?? "",
                                 String(i + 1), s.type.rawValue, s.weight.map(Format.number) ?? "", s.reps.map(String.init) ?? "",
                                 s.rpe.map(Format.number) ?? "", s.type == .warmup || ex?.isCardio == true ? "" : Format.number(s.e1rm), e.notes])
                }
            }
        }
        return rows.map { $0.map(cell).joined(separator: ",") }.joined(separator: "\n") + "\n"
    }

    static func cell(_ v: String) -> String {
        // A leading = + - @ would run as a formula in a spreadsheet. Plain numbers are fine.
        var v = v
        if let f = v.first, "=+-@".contains(f), Double(v) == nil { v = "'" + v }
        return v.contains(where: { ",\"\n\r\r\n".contains($0) }) ? "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : v
    }
}

public enum DayKey {
    public static func string(_ date: Date, _ calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        func pad(_ n: Int, _ w: Int) -> String { let s = String(n); return String(repeating: "0", count: max(0, w - s.count)) + s }
        return "\(pad(c.year!, 4))-\(pad(c.month!, 2))-\(pad(c.day!, 2))"
    }
    /// Noon on that day, which avoids daylight-saving edges.
    public static func date(_ key: String, _ calendar: Calendar = .current) -> Date? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }
}

public enum Format {
    /// 185 rather than 185.0, and 187.5 kept as is.
    public static func number(_ n: Double) -> String {
        let r = Strength.round1(n)
        return r == r.rounded() && abs(r) < 1e15 ? String(Int(r)) : String(r)
    }
    /// 950, 12.4k, 128k
    public static func short(_ n: Double) -> String {
        n < 10_000 ? String(Int(n.rounded())) : n < 100_000 ? "\(number(n / 1000))k" : "\(Int((n / 1000).rounded()))k"
    }
    public static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds), h = s / 3600, m = s / 60 % 60, r = s % 60
        let two = { (n: Int) in n < 10 ? "0\(n)" : "\(n)" }
        return h > 0 ? "\(h):\(two(m)):\(two(r))" : "\(m):\(two(r))"
    }
}
