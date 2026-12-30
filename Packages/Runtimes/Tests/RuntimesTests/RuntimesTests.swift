import Foundation
import Testing
@testable import Runtimes

let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

let shell = URL(fileURLWithPath: "/bin/sh")

@Suite("Processes")
struct ProcessTests {
    @Test func collectsOutputAndStatus() async throws {
        let result = try await ProcessRunner.run(shell, ["-c", "echo out; echo err 1>&2; exit 3"])
        #expect(result.output == "out\n")
        #expect(result.errors == "err\n")
        #expect(result.exitStatus == 3)
        #expect(!result.timedOut)
    }

    @Test func passesInput() async throws {
        let result = try await ProcessRunner.run(URL(fileURLWithPath: "/bin/cat"), input: Data("hello".utf8))
        #expect(result.output == "hello")
    }

    @Test func timeoutEndsTheWholeGroup() async throws {
        // The child sleep keeps stdout open; only a group kill lets the run return quickly.
        let result = try await ProcessRunner.run(shell, ["-c", "sleep 60 & sleep 60"], timeout: 0.5)
        #expect(result.timedOut)
        #expect(result.seconds < 5)
    }

    @Test func stopEndsTheWholeGroupAtOnce() async throws {
        let result = try await ProcessRunner.run(shell, ["-c", "sleep 60 & sleep 60"], timeout: 30, started: { process in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { process.stop() }
        })
        #expect(result.stopped)
        #expect(result.seconds < 5)
    }

    @Test func aFloodIsCut() async throws {
        let result = try await ProcessRunner.run(shell, ["-c", "yes line | head -n 200000"], outputLimit: 10_000)
        #expect(result.standardOutput.count == 10_000)
        #expect(result.outputCut)
        #expect(result.exitStatus == 0)
    }

    @Test func runsInTheGivenFolder() async throws {
        let result = try await ProcessRunner.run(URL(fileURLWithPath: "/bin/pwd"), directory: URL(fileURLWithPath: "/tmp"))
        #expect(result.output.hasSuffix("tmp\n"))
    }
}

@Suite("Lesson source")
struct LessonSourceTests {
    @Test func previewsAreBlankedLineForLine() {
        let source = "import SwiftUI\n\nstruct A: View {\n    var body: some View { Text(\"{\") }\n}\n\n#Preview {\n    A()\n}\n"
        let result = LessonSource.removingPreviews(source)
        #expect(!result.contains("#Preview"))
        #expect(result.split(separator: "\n", omittingEmptySubsequences: false).count
            == source.split(separator: "\n", omittingEmptySubsequences: false).count)
        #expect(result.contains("Text(\"{\")"))
    }

    @Test func namedPreviewsToo() {
        let result = LessonSource.removingPreviews("#Preview(\"Dark\") {\n    A()\n}\nlet x = 1\n")
        #expect(!result.contains("A()"))
        #expect(result.contains("let x = 1"))
    }

    @Test func printChangesStaysOnTheSameLine() {
        let source = "struct FilterView: View {\n    var body: some View {\n        Text(\"x\")\n    }\n}\n"
        let result = LessonSource.addingPrintChanges(source, views: ["FilterView"])
        #expect(result.contains("var body: some View { let _ = Self._printChanges();"))
        #expect(result.filter { $0 == "\n" }.count == source.filter { $0 == "\n" }.count)
    }

    @Test func diagnosticsAreParsedAndMapped() {
        let output = """
        /tmp/w/Lesson_1/FilterView.swift:33:13: error: missing argument for parameter 'rooms' in call
        /tmp/w/Lesson_1/Checks.swift:7:5: warning: variable 'x' was never used
        some other line
        """
        let parsed = Diagnostic.parse(output).map {
            LessonBuilder.mapped($0, folder: URL(fileURLWithPath: "/tmp/w/Lesson_1"), fileName: "FilterView.swift")
        }
        #expect(parsed.count == 2)
        #expect(parsed[0] == Diagnostic(file: "FilterView.swift", line: 33, column: 13, severity: .error,
                                        message: "missing argument for parameter 'rooms' in call"))
        #expect(parsed[1].file == "Checks.swift")
        #expect(parsed[1].line == 7 - LessonBuilder.checksLineOffset)
    }

    @Test func swiftVersionIsRead() {
        #expect(SwiftToolchain.swiftVersion(in: "Apple Swift version 6.3 (swiftlang-6.3.0.1 clang-1700)") == "6.3")
    }
}

/// Runs only where the private Python exists: set TOWERS_PYTHON to its interpreter.
@Suite("Python runner", .enabled(if: ProcessInfo.processInfo.environment["TOWERS_PYTHON"] != nil))
struct PythonRunnerTests {
    var runner: PythonRunner {
        PythonRunner(
            python: URL(fileURLWithPath: ProcessInfo.processInfo.environment["TOWERS_PYTHON"] ?? "/usr/bin/false"),
            tools: repository.appending(path: "tools")
        )
    }

    @Test func aSmallLessonAnswersQuickly() async throws {
        let result = try await runner.check(PythonJob(code: "price = 200\nprint(price)\n", checks: "T('price', lambda: price == 200)"))
        #expect(result.passed)
        #expect(result.stdout == "200\n")
        #expect((result.seconds ?? 9) < 0.5)
    }

    @Test func aFailedCheckSaysBothSides() async throws {
        let result = try await runner.check(PythonJob(code: "label = 'regular'\n", checks: "T('family', lambda: label == 'family')"))
        #expect(!result.passed)
        #expect(result.checks.first?.got == "'regular'")
        #expect(result.checks.first?.expected == "'family'")
    }

    @Test func sleepIsInstantOnTheLessonClock() async throws {
        let result = try await runner.check(PythonJob(code: "import time\nstart = time.time()\ntime.sleep(300)\n", checks: "T('300', lambda: round(time.time() - start) == 300)"))
        #expect(result.passed)
        #expect((result.seconds ?? 9) < 1)
    }
}
