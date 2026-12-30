import CryptoKit
import Foundation

/// The installed Xcode toolchain and the iOS simulator SDK, found with xcrun.
public struct SwiftToolchain: Sendable {
    public let swiftc: URL
    public let simulatorSDK: URL
    public let sdkVersion: String
    public let swiftVersion: String
    public let architecture: String

    static let xcrun = URL(fileURLWithPath: "/usr/bin/xcrun")

    public enum ToolchainError: Error, CustomStringConvertible {
        case missing(String)

        public var description: String {
            switch self {
            case .missing(let what):
                "Could not find \(what). Install Xcode, open it once, and run `xcode-select -s /Applications/Xcode.app`."
            }
        }
    }

    public static func find() async throws -> SwiftToolchain {
        func ask(_ arguments: [String], _ what: String) async throws -> String {
            let result = try await ProcessRunner.run(xcrun, arguments, timeout: 60)
            let text = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            guard result.succeeded, !text.isEmpty else { throw ToolchainError.missing(what) }
            return text
        }
        let swiftc = try await ask(["--sdk", "iphonesimulator", "--find", "swiftc"], "the Swift compiler")
        let sdk = try await ask(["--sdk", "iphonesimulator", "--show-sdk-path"], "the iOS simulator SDK")
        let version = try await ask(["--sdk", "iphonesimulator", "--show-sdk-version"], "the iOS simulator SDK version")
        let swiftVersionText = try await ask(["swiftc", "--version"], "the Swift version")
        #if arch(arm64)
        let architecture = "arm64"
        #else
        let architecture = "x86_64"
        #endif
        return SwiftToolchain(
            swiftc: URL(fileURLWithPath: swiftc),
            simulatorSDK: URL(fileURLWithPath: sdk),
            sdkVersion: version,
            swiftVersion: Self.swiftVersion(in: swiftVersionText),
            architecture: architecture
        )
    }

    /// "Apple Swift version 6.3 (swiftlang-…)" → "6.3"
    static func swiftVersion(in text: String) -> String {
        guard let range = text.range(of: #"Swift version (\d+(\.\d+)*)"#, options: .regularExpression) else { return "0" }
        return String(text[range].dropFirst("Swift version ".count))
    }

    /// Swift 6.2 and later: the isolation defaults a new Xcode project uses.
    public var hasApproachableConcurrency: Bool {
        let parts = swiftVersion.split(separator: ".").compactMap { Int($0) }
        let major = parts.first ?? 0
        let minor = parts.count > 1 ? parts[1] : 0
        return major > 6 || (major == 6 && minor >= 2)
    }

    public func target(deployment: String) -> String {
        "\(architecture)-apple-ios\(deployment)-simulator"
    }
}

/// A compiler message, mapped back to the file he sees.
public struct Diagnostic: Codable, Sendable, Hashable {
    public enum Severity: String, Codable, Sendable {
        case error, warning, note
    }

    public var file: String
    public var line: Int
    public var column: Int
    public var severity: Severity
    public var message: String

    /// `path:line:column: severity: message`, the llvm style that `-diagnostic-style llvm` prints.
    static func parse(_ output: String) -> [Diagnostic] {
        output.split(separator: "\n").compactMap { raw in
            let line = String(raw)
            let pattern = #"^(.+?):(\d+):(\d+): (error|warning|note): (.*)$"#
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  match.numberOfRanges == 6 else { return nil }
            func group(_ index: Int) -> String {
                Range(match.range(at: index), in: line).map { String(line[$0]) } ?? ""
            }
            guard let severity = Severity(rawValue: group(4)) else { return nil }
            return Diagnostic(
                file: group(1), line: Int(group(2)) ?? 0, column: Int(group(3)) ?? 0,
                severity: severity, message: group(5)
            )
        }
    }
}

public struct BuildResult: Sendable {
    public var library: URL?
    public var diagnostics: [Diagnostic]
    public var seconds: Double
    public var output: String

    public var succeeded: Bool { library != nil }
    public var errors: [Diagnostic] { diagnostics.filter { $0.severity == .error } }
    public var warnings: [Diagnostic] { diagnostics.filter { $0.severity == .warning } }
}

/// Text changes made to the compiled copy, never to his file.
public enum LessonSource {
    /// Blanks out `#Preview { … }` blocks but keeps every line, so line numbers stay true.
    /// The canvas shows the lesson's entry instead, and the preview macro needs no plugin.
    public static func removingPreviews(_ source: String) -> String {
        var characters = Array(source)
        var index = 0
        let marker = Array("#Preview")
        while index + marker.count <= characters.count {
            guard Array(characters[index ..< index + marker.count]) == marker else {
                index += 1
                continue
            }
            var cursor = index + marker.count
            var depth = 0
            var opened = false
            var inString = false
            while cursor < characters.count {
                let character = characters[cursor]
                if inString {
                    if character == "\\" { cursor += 1 } else if character == "\"" { inString = false }
                } else if character == "\"" {
                    inString = true
                } else if character == "{" {
                    depth += 1
                    opened = true
                } else if character == "}" {
                    depth -= 1
                    if opened, depth == 0 { break }
                }
                cursor += 1
            }
            let end = min(cursor, characters.count - 1)
            for position in index ... end where characters[position] != "\n" {
                characters[position] = " "
            }
            index = end + 1
        }
        return String(characters)
    }

    /// The `_printChanges()` line for the View Updates tab, added to each watched view's body.
    public static func addingPrintChanges(_ source: String, views: [String]) -> String {
        var text = source
        for view in views {
            let pattern = "(struct\\s+\(NSRegularExpression.escapedPattern(for: view))\\s*:[^{]*\\{[\\s\\S]*?var\\s+body\\s*:\\s*some\\s+View\\s*\\{)"
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(text.startIndex..., in: text)
            // Same line as the opening brace, so line numbers stay true.
            text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "$1 let _ = Self._printChanges();")
        }
        return text
    }
}

/// Compiles lessons for the iOS simulator into dynamic libraries that PreviewHost loads.
public actor LessonBuilder {
    public let toolchain: SwiftToolchain
    public let deployment: String
    public let workFolder: URL
    let supportSources: [URL]
    private var builds = 0

    public init(toolchain: SwiftToolchain, deployment: String, workFolder: URL) throws {
        self.toolchain = toolchain
        self.deployment = deployment
        self.workFolder = workFolder
        guard let folder = Bundle.module.url(forResource: "LessonSupport", withExtension: nil) else {
            throw SwiftToolchain.ToolchainError.missing("the LessonSupport sources inside the app")
        }
        supportSources = ["Probe.swift", "Checks.swift"].map { folder.appending(path: $0) }
    }

    var supportFolder: URL { workFolder.appending(path: "LessonSupport-\(supportKey)", directoryHint: .isDirectory) }

    var supportKey: String {
        let parts = [toolchain.swiftVersion, toolchain.sdkVersion, deployment, toolchain.architecture]
        let sources = supportSources.compactMap { try? Data(contentsOf: $0) }.reduce(Data(), +)
        let digest = SHA256.hash(data: Data(parts.joined(separator: "|").utf8) + sources)
        return digest.prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    var commonFlags: [String] {
        [
            "-sdk", toolchain.simulatorSDK.path,
            "-target", toolchain.target(deployment: deployment),
            "-swift-version", "6",
            "-Onone",
            "-diagnostic-style", "llvm",
            "-parse-as-library",
        ]
    }

    /// Builds libLessonSupport (Probe and the check functions) once per toolchain.
    public func prepareSupport() async throws -> BuildResult {
        let folder = supportFolder
        let library = folder.appending(path: "libLessonSupport.dylib")
        if FileManager.default.fileExists(atPath: library.path) {
            return BuildResult(library: library, diagnostics: [], seconds: 0, output: "")
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let arguments = commonFlags + [
            "-emit-library", "-emit-module",
            "-module-name", "LessonSupport",
            "-emit-module-path", folder.appending(path: "LessonSupport.swiftmodule").path,
            "-o", library.path,
            "-Xlinker", "-install_name", "-Xlinker", "@rpath/libLessonSupport.dylib",
        ] + supportSources.map(\.path)
        let result = try await ProcessRunner.run(toolchain.swiftc, arguments, timeout: 300)
        let diagnostics = Diagnostic.parse(result.errors + result.output)
        return BuildResult(
            library: result.succeeded ? library : nil, diagnostics: diagnostics,
            seconds: result.seconds, output: result.errors + result.output
        )
    }

    public enum Purpose: Sendable {
        /// The canvas: the lesson and its entry view.
        case preview
        /// ⌘U: the lesson, its checks and the entry view.
        case checks(String)
    }

    /// Compiles one lesson file. `fileName` is the name he sees (FilterView.swift).
    public func build(
        source: String, fileName: String, entry: String, purpose: Purpose, watch: [String] = []
    ) async throws -> BuildResult {
        let support = try await prepareSupport()
        guard support.succeeded else { return support }
        builds += 1
        let module = "Lesson_\(builds)_\(UInt32.random(in: 0 ..< UInt32.max))"
        let folder = workFolder.appending(path: module, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var lesson = LessonSource.removingPreviews(source)
        if !watch.isEmpty, case .preview = purpose {
            lesson = LessonSource.addingPrintChanges(lesson, views: watch)
        }
        let lessonFile = folder.appending(path: fileName)
        try lesson.write(to: lessonFile, atomically: true, encoding: .utf8)
        var files = [lessonFile]

        let isolated = toolchain.hasApproachableConcurrency ? "nonisolated " : ""
        var glue = """
        import SwiftUI
        import UIKit
        import LessonSupport

        @_cdecl("towers_make_view_controller")
        public \(isolated)func towersMakeViewController() -> UnsafeMutableRawPointer? {
            let address: UInt = MainActor.assumeIsolated {
                let controller: UIViewController = UIHostingController(rootView: \(entry))
                return UInt(bitPattern: Unmanaged.passRetained(controller).toOpaque())
            }
            return UnsafeMutableRawPointer(bitPattern: address)
        }

        """
        if case .checks(let checks) = purpose {
            let checksFile = folder.appending(path: "Checks.swift")
            try (Self.checksPrefix + checks + "\n}\n").write(to: checksFile, atomically: true, encoding: .utf8)
            files.append(checksFile)
            glue += """

            \(isolated)private struct TowersReporter: @unchecked Sendable {
                typealias Report = @convention(c) (UnsafePointer<CChar>?) -> Void
                let report: Report
            }

            @_cdecl("towers_run_checks")
            public \(isolated)func towersRunChecks(_ reportAddress: UnsafeRawPointer) {
                let reporter = TowersReporter(report: unsafeBitCast(reportAddress, to: TowersReporter.Report.self))
                MainActor.assumeIsolated {
                    Task { @MainActor in
                        let json = await CheckSuite.run(register: towersRegisterChecks)
                        json.withCString { reporter.report($0) }
                    }
                }
            }

            """
        }
        let glueFile = folder.appending(path: "TowersGlue.swift")
        try glue.write(to: glueFile, atomically: true, encoding: .utf8)
        files.append(glueFile)

        let library = folder.appending(path: "lib\(module).dylib")
        var arguments = commonFlags + [
            "-emit-library",
            "-module-name", module,
            "-o", library.path,
            "-I", supportFolder.path,
            "-L", supportFolder.path,
            "-lLessonSupport",
            "-Xlinker", "-rpath", "-Xlinker", supportFolder.path,
            "-Xlinker", "-install_name", "-Xlinker", "@rpath/lib\(module).dylib",
        ]
        if toolchain.hasApproachableConcurrency {
            // What a new Xcode project sets: MainActor by default, and Approachable Concurrency.
            arguments += [
                "-default-isolation", "MainActor",
                "-enable-upcoming-feature", "NonisolatedNonsendingByDefault",
                "-enable-upcoming-feature", "InferIsolatedConformances",
            ]
        }
        arguments += files.map(\.path)
        let result = try await ProcessRunner.run(toolchain.swiftc, arguments, directory: folder, timeout: 120)
        let text = result.errors + result.output
        let diagnostics = Diagnostic.parse(text).map { Self.mapped($0, folder: folder, fileName: fileName) }
        return BuildResult(
            library: result.succeeded ? library : nil, diagnostics: diagnostics, seconds: result.seconds, output: text
        )
    }

    /// The checks become the body of one function; this many lines come before them.
    static let checksPrefix = "import SwiftUI\nimport LessonSupport\n\n@MainActor func towersRegisterChecks() {\n"
    static var checksLineOffset: Int { checksPrefix.filter { $0 == "\n" }.count }

    static func mapped(_ diagnostic: Diagnostic, folder: URL, fileName: String) -> Diagnostic {
        var copy = diagnostic
        let name = URL(fileURLWithPath: diagnostic.file).lastPathComponent
        if name == "Checks.swift" {
            copy.line = max(1, diagnostic.line - checksLineOffset)
        }
        copy.file = diagnostic.file.hasPrefix(folder.path) ? name : diagnostic.file
        return copy
    }
}
