import Foundation

/// What he has done in one lesson.
public struct LessonRecord: Codable, Hashable, Sendable {
    public var passed: Bool
    public var hintsUsed: Int
    public var sawSolution: Bool
    public var tries: Int
    public var points: Int
    public var quizPoints: Int
    public var finishedAt: Date?
    public var seconds: Double?

    public init(
        passed: Bool = false, hintsUsed: Int = 0, sawSolution: Bool = false, tries: Int = 0,
        points: Int = 0, quizPoints: Int = 0, finishedAt: Date? = nil, seconds: Double? = nil
    ) {
        self.passed = passed
        self.hintsUsed = hintsUsed
        self.sawSolution = sawSolution
        self.tries = tries
        self.points = points
        self.quizPoints = quizPoints
        self.finishedAt = finishedAt
        self.seconds = seconds
    }
}

/// Where a lesson stands in the review cycle: box 0 comes back after 1 day, then 3, 7 and 21.
public struct ReviewState: Codable, Hashable, Sendable {
    public var box: Int
    public var due: Date

    public init(box: Int, due: Date) {
        self.box = box
        self.due = due
    }
}

public struct TowerProgress: Codable, Hashable, Sendable {
    public var lessons: [String: LessonRecord] = [:]
    public var reviews: [String: ReviewState] = [:]
    /// Floor number to passed test ids.
    public var tests: [Int: Set<String>] = [:]
    public var missions: Set<Int> = []
    /// Lessons opened early with a look-ahead pass, without the floor test.
    public var lookAhead: Set<Int> = []
    public var bonusPoints: Int = 0

    public init() {}

    public var points: Int {
        lessons.values.reduce(0) { $0 + $1.points + $1.quizPoints } + bonusPoints
    }
}

public struct ProgressFile: Codable, Hashable, Sendable {
    public static let currentSchema = 1

    public var schema: Int = ProgressFile.currentSchema
    public var towers: [TowerID: TowerProgress] = [:]
    public var language: Language = .arabic
    public var updatedAt: Date?

    public init() {}

    public subscript(tower: TowerID) -> TowerProgress {
        get { towers[tower] ?? TowerProgress() }
        set { towers[tower] = newValue }
    }
}

public enum ProgressError: Error, Equatable, CustomStringConvertible {
    case unreadable(String)
    case newerSchema(Int)

    public var description: String {
        switch self {
        case .unreadable(let reason):
            "Your progress file could not be read (\(reason)). The last daily backup is in the Backups folder next to it."
        case .newerSchema(let schema):
            "This progress file was written by a newer version of the app (schema \(schema)). Update the app before opening it."
        }
    }
}

/// One JSON file in Application Support, written atomically, with a backup per day kept for 30 days.
public struct ProgressStore: Sendable {
    public let file: URL
    public let backups: URL
    public var keepDays: Int = 30

    public init(folder: URL) {
        file = folder.appending(path: "progress.json")
        backups = folder.appending(path: "Backups", directoryHint: .isDirectory)
    }

    public static func applicationSupport() throws -> ProgressStore {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return ProgressStore(folder: base.appending(path: "Towers", directoryHint: .isDirectory))
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    public func load() throws -> ProgressFile {
        guard FileManager.default.fileExists(atPath: file.path) else { return ProgressFile() }
        return try Self.read(file)
    }

    static func read(_ url: URL) throws -> ProgressFile {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ProgressError.unreadable(error.localizedDescription)
        }
        let progress: ProgressFile
        do {
            progress = try decoder.decode(ProgressFile.self, from: data)
        } catch {
            throw ProgressError.unreadable(String(describing: error))
        }
        if progress.schema > ProgressFile.currentSchema {
            throw ProgressError.newerSchema(progress.schema)
        }
        return progress
    }

    /// Writes to a temporary file and moves it into place, so a forced quit leaves either the
    /// old file or the new one, never half of one.
    public func save(_ progress: ProgressFile, now: Date = Date()) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var stamped = progress
        stamped.updatedAt = now
        let data = try Self.encoder.encode(stamped)
        try data.write(to: file, options: .atomic)
        try backUp(data, now: now)
    }

    func backUp(_ data: Data, now: Date) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: backups, withIntermediateDirectories: true)
        let today = backups.appending(path: "progress-\(Self.day(now)).json")
        if !manager.fileExists(atPath: today.path) {
            try data.write(to: today, options: .atomic)
        }
        let oldest = Self.day(Calendar.gregorianUTC.date(byAdding: .day, value: -keepDays, to: now) ?? now)
        for name in try manager.contentsOfDirectory(atPath: backups.path)
        where name.hasPrefix("progress-") && name.hasSuffix(".json") {
            let day = name.dropFirst("progress-".count).dropLast(".json".count)
            if day < oldest {
                try manager.removeItem(at: backups.appending(path: name))
            }
        }
    }

    public func backupDays() throws -> [String] {
        guard FileManager.default.fileExists(atPath: backups.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: backups.path).sorted()
    }

    public func export(to url: URL) throws {
        try Self.encoder.encode(try load()).write(to: url, options: .atomic)
    }

    public func importFile(from url: URL) throws -> ProgressFile {
        try Self.read(url)
    }

    static func day(_ date: Date) -> String {
        let parts = Calendar.gregorianUTC.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

extension Calendar {
    static let gregorianUTC: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()
}
