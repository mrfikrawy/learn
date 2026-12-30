import Foundation

/// A text in both languages. The content also has a few plain strings (the SwiftUI plan's
/// test tasks); those decode with the same words in both languages.
public struct LocalizedText: Codable, Hashable, Sendable {
    public var ar: String
    public var en: String

    public init(ar: String, en: String) {
        self.ar = ar
        self.en = en
    }

    public func text(_ language: Language) -> String {
        switch language {
        case .arabic: ar.isEmpty ? en : ar
        case .english: en.isEmpty ? ar : en
        }
    }

    public init(from decoder: any Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let plain = try? single.decode(String.self) {
            self.init(ar: plain, en: plain)
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            ar: try container.decodeIfPresent(String.self, forKey: .ar) ?? "",
            en: try container.decodeIfPresent(String.self, forKey: .en) ?? ""
        )
    }

    private enum CodingKeys: String, CodingKey { case ar, en }
}

public enum Language: String, Codable, Sendable, CaseIterable {
    case arabic = "ar"
    case english = "en"
}

public enum TowerID: String, Codable, CodingKeyRepresentable, Sendable, CaseIterable {
    case python
    case swiftui
}

public struct Level: Codable, Hashable, Sendable {
    public var from: Int
    public var title: LocalizedText
}

public struct Phase: Codable, Hashable, Sendable {
    public var title: LocalizedText
    public var subtitle: LocalizedText?
    public var floors: [Int]
}

/// The kinds of lesson the content uses. Unknown kinds decode as `.other` so that new
/// content never stops the app from opening.
public enum LessonKind: Codable, Hashable, Sendable {
    case code, sql, terminal, file, order, quiz
    case other(String)

    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "code": self = .code
        case "sql": self = .sql
        case "terminal": self = .terminal
        case "file": self = .file
        case "order": self = .order
        case "quiz": self = .quiz
        default: self = .other(raw)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .code: try container.encode("code")
        case .sql: try container.encode("sql")
        case .terminal: try container.encode("terminal")
        case .file: try container.encode("file")
        case .order: try container.encode("order")
        case .quiz: try container.encode("quiz")
        case .other(let raw): try container.encode(raw)
        }
    }
}

/// What he edits and what proves it. Lessons keep it under `exercise`; floor tests keep the
/// same fields on the item itself.
public struct Exercise: Codable, Hashable, Sendable {
    public var task: LocalizedText?
    public var starter: String?
    public var solution: String?
    public var checks: String?
    public var checkLabels: [String: CheckLabel]?
    public var hints: [LocalizedText]?
    public var files: [String: String]?
    public var fileName: String?
    public var entry: String?
    public var runWith: String?
    public var seedSQL: String?
}

/// A check label is Arabic text with its English beside it (Python) or an {ar, en} pair (SwiftUI).
public struct CheckLabel: Codable, Hashable, Sendable {
    public var text: LocalizedText

    public init(from decoder: any Decoder) throws {
        text = try LocalizedText(from: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        try text.encode(to: encoder)
    }
}

public struct Lesson: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var kind: LessonKind
    public var title: LocalizedText
    public var minutes: Int?
    public var goal: LocalizedText?
    public var explain: LocalizedText?
    public var run: String?
    public var packages: [String]?
    public var usesLab: Bool?
    public var needsPostgres: Bool?
    public var verifiedOn: String?
    public var floorProject: Bool?
    public var exercise: Exercise?

    // Floor tests carry the exercise fields on the item.
    public var task: LocalizedText?
    public var starter: String?
    public var solution: String?
    public var checks: String?

    /// The exercise, wherever the content keeps it.
    public var work: Exercise? {
        if let exercise { return exercise }
        guard starter != nil || task != nil else { return nil }
        return Exercise(task: task, starter: starter, solution: solution, checks: checks)
    }

    /// Code lessons that need neither PostgreSQL nor the lab helper module.
    public var runsWithoutServices: Bool {
        kind == .code && needsPostgres != true && usesLab != true
    }
}

public struct Mission: Codable, Hashable, Sendable {
    public var title: LocalizedText
    public var why: LocalizedText?
    public var steps: [LocalizedText]?
    public var question: LocalizedText?
    public var brief: String?
}

public struct Floor: Codable, Hashable, Sendable, Identifiable {
    public var n: Int
    public var title: LocalizedText
    public var topics: LocalizedText?
    public var ships: LocalizedText?
    public var lessons: [Lesson]
    public var test: [Lesson]
    public var mission: Mission?

    public var id: Int { n }
}

public struct FloorSummary: Codable, Hashable, Sendable {
    public var n: Int
    public var file: String
    public var title: LocalizedText
    public var lessons: Int
    public var tests: Int
}

public struct TowerIndex: Codable, Hashable, Sendable {
    public var id: String
    public var title: LocalizedText
    public var subtitle: LocalizedText?
    public var phases: [Phase]
    public var levels: [Level]
    public var floors: [FloorSummary]
}

/// A whole tower, in the order he climbs it.
public struct Tower: Hashable, Sendable {
    public var id: TowerID
    public var title: LocalizedText
    public var levels: [Level]
    public var floors: [Floor]

    public init(id: TowerID, title: LocalizedText, levels: [Level], floors: [Floor]) {
        self.id = id
        self.title = title
        self.levels = levels
        self.floors = floors
    }

    public func floor(_ number: Int) -> Floor? {
        floors.first { $0.n == number }
    }

    public func lesson(_ id: String) -> Lesson? {
        for floor in floors {
            if let found = (floor.lessons + floor.test).first(where: { $0.id == id }) {
                return found
            }
        }
        return nil
    }

    public func level(for points: Int) -> Level? {
        levels.last { $0.from <= points }
    }
}

public enum ContentError: Error, Equatable, CustomStringConvertible {
    case missingFile(String)
    case unreadable(file: String, reason: String)

    public var description: String {
        switch self {
        case .missingFile(let name):
            "The course file \(name) is missing. Put the content folder back as it came in the repository."
        case .unreadable(let file, let reason):
            "The course file \(file) could not be read: \(reason)"
        }
    }
}

public enum ContentLoader {
    /// Loads the Python Tower from `content/python`.
    public static func pythonTower(in folder: URL) throws -> Tower {
        let index: TowerIndex = try decode(folder.appending(path: "index.json"))
        let floors: [Floor] = try index.floors.map { try decode(folder.appending(path: $0.file)) }
        return Tower(id: .python, title: index.title, levels: index.levels, floors: floors)
    }

    /// The SwiftUI plan: floors with lesson outlines. Written lessons replace their outline
    /// as the floors are written.
    public static func swiftUIPlan(in folder: URL) throws -> SwiftUIPlan {
        try decode(folder.appending(path: "plan.json"))
    }

    public static func swiftUILesson(at url: URL) throws -> SwiftUILesson {
        try decode(url)
    }

    static func decode<T: Decodable>(_ url: URL) throws -> T {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ContentError.missingFile(url.lastPathComponent)
        }
        do {
            return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
        } catch {
            throw ContentError.unreadable(file: url.lastPathComponent, reason: String(describing: error))
        }
    }
}

public struct SwiftUIPlan: Codable, Hashable, Sendable {
    public struct Outline: Codable, Hashable, Sendable {
        public var id: String
        public var title: LocalizedText
        public var goal: LocalizedText?
        public var run: String?
        public var known: String?
        public var apis: String?
        public var trap: String?
        public var checks: String?
    }

    public struct TestOutline: Codable, Hashable, Sendable {
        public var id: String
        public var title: LocalizedText
        public var task: LocalizedText?
    }

    public struct PlanFloor: Codable, Hashable, Sendable {
        public var n: Int
        public var title: LocalizedText
        public var lessons: [Outline]
        public var test: [TestOutline]?
        public var mission: Mission?
    }

    public var id: String
    public var title: LocalizedText
    public var levels: [Level]
    public var floors: [PlanFloor]
}

/// A written SwiftUI lesson, in the shape of `floor-03-lesson-2.json`.
public struct SwiftUILesson: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var kind: LessonKind
    public var run: String?
    public var minutes: Int?
    public var title: LocalizedText
    public var goal: LocalizedText?
    public var explain: LocalizedText?
    public var exercise: Exercise
    public var watch: [String]?
}
