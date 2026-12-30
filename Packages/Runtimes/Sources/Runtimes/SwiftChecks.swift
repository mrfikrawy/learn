import Foundation

/// The report LessonSupport's CheckSuite sends back (same shape as CheckReport there).
public struct SwiftCheckReport: Codable, Sendable {
    public struct Check: Codable, Sendable, Hashable {
        public var id: String
        public var ok: Bool
        public var got: String?
        public var expected: String?
        public var message: String?
        public var line: Int
        public var seconds: Double
    }

    public var passed: Bool
    public var checks: [Check]
}

public struct SwiftRun: Sendable {
    public var build: BuildResult
    public var report: SwiftCheckReport?
    public var failure: HostError?
}

/// Proves a SwiftUI lesson: the solution compiles without warnings and passes every check,
/// and the starter compiles and fails at least one.
public struct SwiftLessonProof: Sendable {
    public struct Lesson: Sendable {
        public var id: String
        public var fileName: String
        public var entry: String
        public var starter: String
        public var solution: String
        public var checks: String

        public init(id: String, fileName: String, entry: String, starter: String, solution: String, checks: String) {
            self.id = id
            self.fileName = fileName
            self.entry = entry
            self.starter = starter
            self.solution = solution
            self.checks = checks
        }
    }

    public var lesson: Lesson
    public var solution: SwiftRun
    public var starter: SwiftRun

    public var problems: [String] {
        var list: [String] = []
        func describe(_ run: SwiftRun, _ name: String) {
            for error in run.build.errors {
                list.append("\(name) does not compile: \(error.file):\(error.line): \(error.message)")
            }
            if let failure = run.failure {
                list.append("\(name): \(failure.description)")
            }
        }
        describe(solution, "the solution")
        describe(starter, "the starter")
        for warning in solution.build.warnings where [lesson.fileName, "Checks.swift"].contains(warning.file) {
            list.append("the solution has a warning: \(warning.file):\(warning.line): \(warning.message)")
        }
        if let report = solution.report {
            for check in report.checks where !check.ok {
                let why = check.message ?? "got \(check.got ?? "nothing"), expected \(check.expected ?? "nothing")"
                list.append("the solution fails “\(check.id)”: \(why)")
            }
            if report.checks.isEmpty { list.append("the checks registered nothing") }
        } else if solution.build.succeeded, solution.failure == nil {
            list.append("the solution's checks sent no report")
        }
        if let report = starter.report, report.passed {
            list.append("the starter already passes every check")
        }
        return list
    }

    public var proved: Bool { problems.isEmpty }

    public static func run(_ lesson: Lesson, builder: LessonBuilder, canvas: Canvas) async throws -> SwiftLessonProof {
        func attempt(_ source: String) async throws -> SwiftRun {
            let build = try await builder.build(
                source: source, fileName: lesson.fileName, entry: lesson.entry, purpose: .checks(lesson.checks)
            )
            guard let library = build.library else { return SwiftRun(build: build) }
            let outcome = try await canvas.runChecks(library)
            let report = outcome.reply?.report.flatMap { try? JSONDecoder().decode(SwiftCheckReport.self, from: Data($0.utf8)) }
            return SwiftRun(build: build, report: report, failure: outcome.failure)
        }
        return SwiftLessonProof(lesson: lesson, solution: try await attempt(lesson.solution), starter: try await attempt(lesson.starter))
    }
}
