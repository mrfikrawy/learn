// towers-cli: the milestone 0 proofs, runnable on any Mac with Xcode and in CI.
//
//   towers-cli python-setup   --lock tools/python-env/requirements.lock [--root DIR]
//   towers-cli python-verify  --python PY --tools tools --content content/python [--out FILE]
//   towers-cli python-faults  --python PY --tools tools
//   towers-cli swift-verify   --host-app PreviewHost.app --lesson content/swiftui/floor-03-lesson-2.json
//   towers-cli canvas-timing  --host-app PreviewHost.app --lesson … --edits 10 --out DIR
//   towers-cli canvas-faults  --host-app PreviewHost.app --lesson …
//
// Each command prints what it measured and exits with 1 if the proof fails.

import CourseKit
import Foundation
import Runtimes

struct Arguments {
    let command: String
    let options: [String: String]

    init(_ raw: [String]) {
        command = raw.dropFirst().first ?? "help"
        var options: [String: String] = [:]
        var key: String?
        for item in raw.dropFirst(2) {
            if item.hasPrefix("--") {
                if let key { options[key] = "true" }
                key = String(item.dropFirst(2))
            } else if let current = key {
                options[current] = item
                key = nil
            }
        }
        if let key { options[key] = "true" }
        self.options = options
    }

    func url(_ name: String) throws -> URL {
        guard let value = options[name] else { throw CLIError.missing(name) }
        return URL(fileURLWithPath: value).standardizedFileURL
    }

    func number(_ name: String, default value: Int) -> Int {
        options[name].flatMap(Int.init) ?? value
    }
}

enum CLIError: Error, CustomStringConvertible {
    case missing(String)
    case failed(String)

    var description: String {
        switch self {
        case .missing(let name): "Missing --\(name). Run towers-cli help."
        case .failed(let message): message
        }
    }
}

func say(_ text: String) {
    FileHandle.standardOutput.write(Data((text + "\n").utf8))
}

func milliseconds(_ seconds: Double) -> String {
    String(format: "%.0f ms", seconds * 1000)
}

func median(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    guard !sorted.isEmpty else { return 0 }
    return sorted.count.isMultiple(of: 2) ? (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2 : sorted[sorted.count / 2]
}

// MARK: - Python

func pythonSetup(_ arguments: Arguments) async throws {
    let lock = try arguments.url("lock")
    let environment = try arguments.options["root"].map {
        PythonEnvironment(root: URL(fileURLWithPath: $0), lockFile: lock)
    } ?? PythonEnvironment.applicationSupport(lockFile: lock)
    let start = Date()
    try await environment.prepare { say($0) }
    say("Python at \(environment.python.path), ready in \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
}

func pythonVerify(_ arguments: Arguments) async throws {
    let runner = PythonRunner(python: try arguments.url("python"), tools: try arguments.url("tools"))
    let tower = try ContentLoader.pythonTower(in: try arguments.url("content"))
    let lessons = tower.floors.flatMap { $0.lessons + $0.test }.filter(\.runsWithoutServices)
    var rows: [String] = []
    var failed: [String] = []
    var times: [Double] = []
    for lesson in lessons {
        guard let work = lesson.work, let starter = work.starter, let solution = work.solution, let checks = work.checks else {
            failed.append("\(lesson.id): no exercise")
            continue
        }
        let files = work.files ?? [:]
        let good = try await runner.check(PythonJob(code: solution, checks: checks, files: files, timeout: 20))
        let bad = try await runner.check(PythonJob(code: starter, checks: checks, files: files, timeout: 20))
        times.append(good.seconds ?? 0)
        var problems: [String] = []
        if !good.passed {
            if let error = good.error { problems.append("solution stops: \(error.type): \(error.message)") }
            for check in good.checks where !check.ok {
                problems.append("solution fails “\(check.label)”: got \(check.got ?? "-"), expected \(check.expected ?? "-") \(check.error?.message ?? "")")
            }
        }
        if bad.passed { problems.append("the starter already passes") }
        if !problems.isEmpty { failed.append(lesson.id + "\n    " + problems.joined(separator: "\n    ")) }
        rows.append("| \(lesson.id) | \(lesson.verifiedOn ?? "") | \(problems.isEmpty ? "passed" : "failed") | \(milliseconds(good.seconds ?? 0)) |")
    }
    failed.forEach { say($0) }
    let summary = "\(lessons.count - failed.count) passed, \(failed.count) failed, of \(lessons.count) Python code tasks that need neither PostgreSQL nor lab"
    say(summary)
    say("solution run: median \(milliseconds(median(times))), slowest \(milliseconds(times.max() ?? 0))")
    if let out = arguments.options["out"] {
        let text = ["# Python tasks through the app's own runner", "", summary, "",
                    "| Lesson | Proved before on | Now | Solution run |", "|---|---|---|---|"] + rows
        try text.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
    }
    if !failed.isEmpty { throw CLIError.failed("Some Python lessons failed.") }
}

func pythonFaults(_ arguments: Arguments) async throws {
    let python = try arguments.url("python")
    let runner = PythonRunner(python: python, tools: try arguments.url("tools"))
    var problems: [String] = []

    let loop = try await runner.check(PythonJob(code: "while True:\n    pass\n", checks: "T('x', lambda: True)", timeout: 2))
    say("endless loop: stopped after \(milliseconds(loop.seconds ?? 0)), error \(loop.error?.type ?? "none"): \(loop.error?.message ?? "")")
    if loop.error?.type != "TimeoutError" { problems.append("an endless loop was not stopped by the lesson limit") }

    let flood = try await runner.check(PythonJob(code: "for i in range(100_000):\n    print('line', i)\n", checks: "T('x', lambda: True)", timeout: 10))
    say("100,000 lines: \(flood.stdout.count) characters kept, run took \(milliseconds(flood.seconds ?? 0))")
    if flood.stdout.count > 210_000 || !flood.stdout.hasSuffix("characters]\n") {
        problems.append("a flood of output was not cut with a note")
    }

    do {
        _ = try await runner.check(PythonJob(code: "import os\nos.abort()\n", checks: "T('x', lambda: True)", timeout: 5))
        problems.append("a crash of Python went unnoticed")
    } catch {
        say("crash (os.abort): reported as “\(error)”")
    }

    // The whole process group ends: a child that holds the output pipe open must not keep us waiting.
    let script = "import subprocess, time\nsubprocess.Popen(['sleep', '60'])\ntime.sleep(60)\n"
    let timed = try await ProcessRunner.run(python, ["-c", script], timeout: 1)
    say("timeout with a child process: returned after \(milliseconds(timed.seconds)), timedOut=\(timed.timedOut)")
    if !timed.timedOut || timed.seconds > 5 { problems.append("the timeout did not end the process group") }

    let stopped = try await ProcessRunner.run(python, ["-c", script], timeout: 30, started: { process in
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { process.stop() }
    })
    say("⌘. after 0.5 s: returned after \(milliseconds(stopped.seconds)), stopped=\(stopped.stopped)")
    if !stopped.stopped || stopped.seconds > 5 { problems.append("stop() did not end the process group at once") }

    problems.forEach { say("problem: \($0)") }
    if !problems.isEmpty { throw CLIError.failed("Python fault handling is not proved.") }
}

// MARK: - Swift

func lessonFile(_ arguments: Arguments) throws -> SwiftLessonProof.Lesson {
    let lesson = try ContentLoader.swiftUILesson(at: try arguments.url("lesson"))
    let work = lesson.exercise
    guard let starter = work.starter, let solution = work.solution, let checks = work.checks else {
        throw CLIError.failed("\(lesson.id) has no starter, solution or checks.")
    }
    return SwiftLessonProof.Lesson(
        id: lesson.id, fileName: work.fileName ?? "Lesson.swift", entry: work.entry ?? "ContentView()",
        starter: starter, solution: solution, checks: checks
    )
}

func startCanvas(_ arguments: Arguments) async throws -> (LessonBuilder, Canvas) {
    let toolchain = try await SwiftToolchain.find()
    let simulator = try await Simulator.pick(named: arguments.options["device"], notNewerThan: toolchain.sdkVersion)
    let osVersion = simulator.device.osVersion
    let deployment = osVersion.isEmpty || toolchain.sdkVersion.compare(osVersion, options: .numeric) == .orderedAscending
        ? toolchain.sdkVersion : osVersion
    say("Swift \(toolchain.swiftVersion), iOS SDK \(toolchain.sdkVersion), \(simulator.device.name) on iOS \(osVersion), lessons built for iOS \(deployment)")
    let work = FileManager.default.temporaryDirectory.appending(path: "towers-lessons", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    let builder = try LessonBuilder(toolchain: toolchain, deployment: deployment, workFolder: work)
    let support = try await builder.prepareSupport()
    support.diagnostics.forEach { say("LessonSupport \($0.severity.rawValue): \($0.file):\($0.line): \($0.message)") }
    guard support.succeeded else { throw CLIError.failed("LessonSupport did not compile:\n\(support.output)") }
    say("LessonSupport built in \(milliseconds(support.seconds)) (once per toolchain)")
    let canvas = Canvas(simulator: simulator, hostApp: try arguments.url("host-app"))
    let start = Date()
    try await canvas.start()
    say("PreviewHost running after \(milliseconds(Date().timeIntervalSince(start)))")
    return (builder, canvas)
}

func swiftVerify(_ arguments: Arguments) async throws {
    let lesson = try lessonFile(arguments)
    let (builder, canvas) = try await startCanvas(arguments)
    let proof = try await SwiftLessonProof.run(lesson, builder: builder, canvas: canvas)
    for (name, run) in [("solution", proof.solution), ("starter", proof.starter)] {
        say("\(name): compiled in \(milliseconds(run.build.seconds)), \(run.build.errors.count) errors, \(run.build.warnings.count) warnings")
        run.build.diagnostics.forEach { say("    \($0.severity.rawValue) \($0.file):\($0.line): \($0.message)") }
        for check in run.report?.checks ?? [] {
            let detail = check.ok ? "" : " — " + (check.message ?? "got \(check.got ?? "-"), expected \(check.expected ?? "-")") + " (Checks.swift line \(check.line))"
            say("    \(check.ok ? "◆ pass" : "◇ FAIL") \(check.id) in \(milliseconds(check.seconds))\(detail)")
        }
        if let failure = run.failure { say("    host: \(failure.description)") }
    }
    if proof.proved {
        say("\(lesson.id) is proved: the solution passes every check without warnings, the starter fails \(proof.starter.report?.checks.filter { !$0.ok }.count ?? 0) of \(proof.starter.report?.checks.count ?? 0).")
    } else {
        proof.problems.forEach { say("problem: \($0)") }
        throw CLIError.failed("\(lesson.id) is not proved.")
    }
}

func canvasTiming(_ arguments: Arguments) async throws {
    let lesson = try lessonFile(arguments)
    let edits = arguments.number("edits", default: 10)
    let out = try arguments.url("out")
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let (builder, canvas) = try await startCanvas(arguments)

    // A first build and show, not counted: it loads SwiftUI into the host.
    let warm = try await builder.build(source: lesson.starter, fileName: lesson.fileName, entry: lesson.entry, purpose: .preview)
    guard let warmLibrary = warm.library else { throw CLIError.failed("The starter does not compile:\n\(warm.output)") }
    _ = try await canvas.show(warmLibrary)

    struct Row: Codable { var edit: Int; var compile: Double; var show: Double; var picture: Double; var total: Double; var seen: Bool }
    var rows: [Row] = []
    for edit in 1 ... edits {
        let label = "Reset \(edit)"
        let source = lesson.starter.replacingOccurrences(of: "Button(\"Reset\")", with: "Button(\"\(label)\")")
        let start = Date()
        let build = try await builder.build(source: source, fileName: lesson.fileName, entry: lesson.entry, purpose: .preview)
        guard let library = build.library else { throw CLIError.failed("Edit \(edit) does not compile:\n\(build.output)") }
        let compiled = Date()
        let outcome = try await canvas.show(library)
        if let failure = outcome.failure { throw CLIError.failed("Edit \(edit): \(failure.description)") }
        let shown = Date()
        let picture = out.appending(path: String(format: "edit-%02d.png", edit))
        try await canvas.screenshot(to: picture)
        let pictured = Date()
        let seen = try await canvas.elements().contains { $0.label == label }
        let row = Row(
            edit: edit, compile: compiled.timeIntervalSince(start), show: shown.timeIntervalSince(compiled),
            picture: pictured.timeIntervalSince(shown), total: pictured.timeIntervalSince(start), seen: seen
        )
        rows.append(row)
        say("edit \(edit): compile \(milliseconds(row.compile)), swap \(milliseconds(row.show)), picture \(milliseconds(row.picture)), total \(milliseconds(row.total)), new label on screen: \(seen)")
    }
    let totals = rows.map(\.total)
    let summary = "\(edits) edits: median \(milliseconds(median(totals))), slowest \(milliseconds(totals.max() ?? 0)), under 3 s: \(totals.filter { $0 < 3 }.count) of \(edits)"
    say(summary)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(rows).write(to: out.appending(path: "timing.json"))
    let table = ["| Edit | Compile | Swap | Picture | Total | New label seen |", "|---|---|---|---|---|---|"]
        + rows.map { "| \($0.edit) | \(milliseconds($0.compile)) | \(milliseconds($0.show)) | \(milliseconds($0.picture)) | \(milliseconds($0.total)) | \($0.seen) |" }
    try (["# Canvas timing", "", summary, ""] + table).joined(separator: "\n").write(to: out.appending(path: "timing.md"), atomically: true, encoding: .utf8)
    if rows.contains(where: { !$0.seen }) { throw CLIError.failed("An edit did not reach the screen.") }

    // A tap sent from the canvas reaches the view: tap 3 and read the picker again.
    let elements = try await canvas.elements()
    if let three = elements.first(where: { $0.label == "3" && $0.button }) {
        let tap = try await canvas.tap(x: three.x + three.width / 2, y: three.y + three.height / 2)
        let after = try await canvas.elements()
        let selected = after.first { $0.label == "3" }?.selected ?? false
        say("canvas tap at the middle of \"3\": \(tap.failure?.description ?? "delivered"), now selected: \(selected)")
        try await canvas.screenshot(to: out.appending(path: "after-tap.png"))
        if !selected { throw CLIError.failed("A tap from the canvas did not reach the view.") }
    } else {
        throw CLIError.failed("The button \"3\" is not on the screen.")
    }
}

func canvasFaults(_ arguments: Arguments) async throws {
    let lesson = try lessonFile(arguments)
    let (builder, canvas) = try await startCanvas(arguments)
    var problems: [String] = []
    let cases: [(String, String)] = [
        ("a crash inside body", "import SwiftUI\n\nstruct FilterView: View {\n    var body: some View {\n        fatalError(\"boom\")\n    }\n}\n"),
        ("a loop that never ends inside body", "import SwiftUI\n\nstruct FilterView: View {\n    var body: some View {\n        var count = 0\n        while count >= 0 { count &+= 1 }\n        return Text(\"\\(count)\")\n    }\n}\n"),
    ]
    for (name, source) in cases {
        let build = try await builder.build(source: source, fileName: lesson.fileName, entry: "FilterView()", purpose: .preview)
        guard let library = build.library else {
            problems.append("\(name): did not compile: \(build.output)")
            continue
        }
        let before = await canvas.restarts
        let start = Date()
        let outcome = try await canvas.show(library, timeout: 4)
        let after = await canvas.restarts
        say("\(name): \(outcome.failure?.description ?? "no failure reported"); host restarted: \(after > before), in \(milliseconds(Date().timeIntervalSince(start)))")
        if outcome.failure == nil || after == before { problems.append("\(name) was not caught") }
        let good = try await builder.build(source: lesson.starter, fileName: lesson.fileName, entry: lesson.entry, purpose: .preview)
        guard let goodLibrary = good.library else { throw CLIError.failed("The starter does not compile.") }
        let recovered = try await canvas.show(goodLibrary)
        let visible = try await canvas.elements().contains { $0.label == "Reset" }
        say("    next show after it: \(recovered.failure?.description ?? "fine"), starter on screen: \(visible)")
        if !visible { problems.append("the canvas did not recover after \(name)") }
    }
    problems.forEach { say("problem: \($0)") }
    if !problems.isEmpty { throw CLIError.failed("Fault handling is not proved.") }
}

// MARK: -

let arguments = Arguments(CommandLine.arguments)
do {
    switch arguments.command {
    case "python-setup": try await pythonSetup(arguments)
    case "python-verify": try await pythonVerify(arguments)
    case "python-faults": try await pythonFaults(arguments)
    case "swift-verify": try await swiftVerify(arguments)
    case "canvas-timing": try await canvasTiming(arguments)
    case "canvas-faults": try await canvasFaults(arguments)
    default:
        say("towers-cli python-setup | python-verify | python-faults | swift-verify | canvas-timing | canvas-faults")
        say("See the top of Packages/Runtimes/Sources/towers-cli/main.swift for the options.")
    }
} catch {
    say("error: \(error)")
    exit(1)
}
