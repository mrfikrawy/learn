// check("id") { … } and expect(value, is: expected), as the SwiftUI lessons write them.
// Compiled into libLessonSupport.dylib with Probe.swift.

import Foundation
import SwiftUI

/// What one check found. Both sides are kept, so a failure can say what happened.
public struct CheckRecord: Codable, Sendable {
    public var id: String
    public var ok: Bool
    public var got: String?
    public var expected: String?
    public var message: String?
    public var line: Int
    public var seconds: Double
}

public struct CheckReport: Codable, Sendable {
    public var passed: Bool
    public var checks: [CheckRecord]
}

/// Thrown by expect when the two sides differ; it stops the check.
public struct ExpectationFailed: Error, Sendable {
    public let line: Int
}

@MainActor
public enum CheckSuite {
    struct Entry {
        let id: String
        let line: Int
        let body: @MainActor () async throws -> Void
    }

    static var entries: [Entry] = []
    static var current: CheckRecord?

    static func add(_ id: String, line: Int, body: @escaping @MainActor () async throws -> Void) {
        entries.append(Entry(id: id, line: line, body: body))
    }

    static func note(got: String, expected: String, ok: Bool, line: Int) {
        guard var record = current else { return }
        if !ok, record.got == nil {
            record.got = got
            record.expected = expected
            record.line = line
        }
        current = record
    }

    /// Registers the lesson's checks, runs them one after another, and reports JSON.
    public static func run(register: @MainActor () -> Void) async -> String {
        entries.removeAll()
        register()
        var records: [CheckRecord] = []
        for entry in entries {
            PracticeRequests.reset()
            current = CheckRecord(id: entry.id, ok: false, line: entry.line, seconds: 0)
            let start = Date()
            var ok = true
            var message: String?
            var line: Int?
            do {
                try await entry.body()
            } catch let failure as ExpectationFailed {
                ok = false
                line = failure.line
            } catch let failure as ProbeError {
                ok = false
                message = failure.message
                line = failure.line
            } catch {
                ok = false
                message = String(describing: error)
            }
            Probe.closeAll()
            var record = current ?? CheckRecord(id: entry.id, ok: ok, line: entry.line, seconds: 0)
            record.ok = ok && record.got == nil
            if let message { record.message = message }
            if let line { record.line = line }
            record.seconds = Date().timeIntervalSince(start)
            records.append(record)
            current = nil
        }
        entries.removeAll()
        let report = CheckReport(passed: !records.isEmpty && records.allSatisfy(\.ok), checks: records)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(report)) ?? Data(#"{"passed":false,"checks":[]}"#.utf8)
        return String(decoding: data, as: UTF8.self)
    }
}

/// One check: a name and the steps a person would take.
@MainActor
public func check(_ id: String, line: Int = #line, _ body: @escaping @MainActor () async throws -> Void) {
    CheckSuite.add(id, line: line, body: body)
}

/// Records both sides. If they differ, the check stops here and reports what it got.
@MainActor
public func expect<Value: Equatable>(_ value: Value, is expected: Value, line: Int = #line) throws {
    let ok = value == expected
    CheckSuite.note(got: String(reflecting: value), expected: String(reflecting: expected), ok: ok, line: line)
    if !ok { throw ExpectationFailed(line: line) }
}
