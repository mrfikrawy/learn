import CryptoKit
import Foundation

/// The private Python of the app: CPython 3.14 and a locked environment, made by uv in
/// Application Support. It never uses the system Python or any environment of his.
public struct PythonEnvironment: Sendable {
    public let root: URL
    public let lockFile: URL

    public init(root: URL, lockFile: URL) {
        self.root = root
        self.lockFile = lockFile
    }

    public static func applicationSupport(lockFile: URL) throws -> PythonEnvironment {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return PythonEnvironment(root: base.appending(path: "Towers/Python", directoryHint: .isDirectory), lockFile: lockFile)
    }

    public var interpreters: URL { root.appending(path: "interpreters", directoryHint: .isDirectory) }
    public var cache: URL { root.appending(path: "cache", directoryHint: .isDirectory) }
    public var venv: URL { root.appending(path: "venv", directoryHint: .isDirectory) }
    public var python: URL { venv.appending(path: "bin/python") }
    var marker: URL { root.appending(path: "ready.json") }

    public enum SetupError: Error, CustomStringConvertible {
        case uvMissing
        case step(String, ProcessResult)

        public var description: String {
            switch self {
            case .uvMissing:
                "uv is not installed, so the app cannot make its own Python. Install it with `brew install uv` (or from astral.sh), then open the app again."
            case .step(let step, let result):
                "Setting up Python stopped at “\(step)”. \(result.errors.suffix(600))"
            }
        }
    }

    /// Where uv usually is on a Mac. TOWERS_UV wins, for tests and CI.
    public static func locateUV(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var places = [environment["TOWERS_UV"]].compactMap { $0 }
        places += ["\(home)/.local/bin/uv", "/opt/homebrew/bin/uv", "/usr/local/bin/uv", "\(home)/.cargo/bin/uv"]
        places += (environment["PATH"] ?? "").split(separator: ":").map { "\($0)/uv" }
        return places.first { FileManager.default.isExecutableFile(atPath: $0) }.map(URL.init(fileURLWithPath:))
    }

    public var isReady: Bool {
        guard let data = try? Data(contentsOf: marker),
              let ready = try? JSONDecoder().decode([String: String].self, from: data) else { return false }
        return ready["lock"] == (try? lockDigest()) && FileManager.default.isExecutableFile(atPath: python.path)
    }

    func lockDigest() throws -> String {
        SHA256.hash(data: try Data(contentsOf: lockFile)).map { String(format: "%02x", $0) }.joined()
    }

    /// The environment uv runs with: its own folders, and nothing from his shell that could point
    /// it at another Python.
    func uvEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        for key in ["VIRTUAL_ENV", "CONDA_PREFIX", "PYTHONPATH", "PYTHONHOME", "UV_PYTHON"] {
            env[key] = nil
        }
        env["UV_PYTHON_INSTALL_DIR"] = interpreters.path
        env["UV_CACHE_DIR"] = cache.path
        env["UV_NO_CONFIG"] = "1"
        env["UV_PYTHON_PREFERENCE"] = "only-managed"
        return env
    }

    /// Makes the environment if the lock changed or it is missing. `progress` gets one line per step.
    public func prepare(progress: @Sendable (String) -> Void = { _ in }) async throws {
        if isReady {
            progress("Python 3.14 is ready.")
            return
        }
        guard let uv = Self.locateUV() else { throw SetupError.uvMissing }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let env = uvEnvironment()
        let steps: [(String, [String])] = [
            ("Downloading Python 3.14", ["python", "install", "3.14"]),
            ("Making the lesson environment", ["venv", "--clear", "--python", "3.14", venv.path]),
            ("Installing the lesson packages", ["pip", "sync", "--require-hashes", "--python", python.path, lockFile.path]),
        ]
        for (title, arguments) in steps {
            progress(title + "…")
            let result = try await ProcessRunner.run(uv, arguments, environment: env, timeout: 900)
            guard result.succeeded else { throw SetupError.step(title, result) }
        }
        let ready = ["lock": try lockDigest(), "python": "3.14"]
        try JSONEncoder().encode(ready).write(to: marker, options: .atomic)
        progress("Python 3.14 is ready.")
    }
}

/// One run of a Python lesson's checks, as tools/check_runner.py defines it.
public struct PythonJob: Codable, Sendable {
    public var code: String
    public var checks: String
    public var files: [String: String]
    public var timeout: Double

    public init(code: String, checks: String, files: [String: String] = [:], timeout: Double = 10) {
        self.code = code
        self.checks = checks
        self.files = files
        self.timeout = timeout
    }
}

public struct PythonError: Codable, Sendable, Hashable {
    public var type: String
    public var message: String
    public var line: Int
    public var traceback: String
}

public struct PythonCheck: Codable, Sendable, Hashable {
    public var label: String
    public var ok: Bool
    public var hint: String?
    public var error: PythonError?
    public var got: String?
    public var expected: String?
}

public struct PythonCheckResult: Codable, Sendable {
    public var ran: Bool
    public var passed: Bool
    public var stdout: String
    public var stderr: String?
    public var error: PythonError?
    public var checks: [PythonCheck]
    /// Set by the app, not by the runner: how long the whole run took.
    public var seconds: Double?
}

public struct PythonRunner: Sendable {
    public let python: URL
    public let tools: URL

    public init(python: URL, tools: URL) {
        self.python = python
        self.tools = tools
    }

    public init(environment: PythonEnvironment, tools: URL) {
        self.init(python: environment.python, tools: tools)
    }

    public enum RunError: Error, CustomStringConvertible {
        case noAnswer(ProcessResult)

        public var description: String {
            switch self {
            case .noAnswer(let result) where result.timedOut:
                "The program ran for too long and was stopped. Look for a loop that never ends."
            case .noAnswer(let result) where result.stopped:
                "Stopped."
            case .noAnswer(let result):
                "Python stopped without an answer. \(result.errors.suffix(400))"
            }
        }
    }

    /// Runs the checks in a process group of its own. `started` gets the process, for ⌘. .
    public func check(_ job: PythonJob, started: (@Sendable (RunningProcess) -> Void)? = nil) async throws -> PythonCheckResult {
        let input = try JSONEncoder().encode(job)
        let result = try await ProcessRunner.run(
            python,
            ["-I", "-B", tools.appending(path: "check_runner.py").path],
            environment: ["PATH": "/usr/bin:/bin", "HOME": NSTemporaryDirectory(), "LANG": "en_US.UTF-8", "PYTHONUTF8": "1"],
            input: input,
            timeout: job.timeout + 5,
            started: started
        )
        guard result.exitStatus == 0, var answer = try? JSONDecoder().decode(PythonCheckResult.self, from: result.standardOutput) else {
            throw RunError.noAnswer(result)
        }
        answer.seconds = result.seconds
        return answer
    }
}
