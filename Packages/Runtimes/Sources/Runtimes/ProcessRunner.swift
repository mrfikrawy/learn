import Foundation
#if canImport(Darwin)
import Darwin
#endif

public enum ProcessStream: Sendable {
    case standardOutput
    case standardError
}

public struct ProcessResult: Sendable {
    public var exitStatus: Int32?
    public var signal: Int32?
    public var standardOutput: Data
    public var standardError: Data
    public var timedOut: Bool
    public var stopped: Bool
    /// More output came than the limit allows; the rest was read and thrown away.
    public var outputCut: Bool
    public var seconds: Double

    public var succeeded: Bool { exitStatus == 0 && !timedOut && !stopped }
    public var output: String { String(decoding: standardOutput, as: UTF8.self) }
    public var errors: String { String(decoding: standardError, as: UTF8.self) }
}

public enum ProcessError: Error, CustomStringConvertible, Equatable {
    case couldNotStart(executable: String, code: Int32)

    public var description: String {
        switch self {
        case .couldNotStart(let executable, let code):
            "Could not start \(executable) (\(String(cString: strerror(code)))). Check that it exists and can run."
        }
    }
}

/// A process the app started. It runs in a process group of its own, so stop() ends the
/// learner's program and everything it started, at once.
public final class RunningProcess: @unchecked Sendable {
    public let pid: pid_t
    private let lock = NSLock()
    private var ended = false
    private var stopRequested = false

    init(pid: pid_t) {
        self.pid = pid
    }

    /// ⌘. : ends the whole group now.
    public func stop() {
        lock.lock()
        let running = !ended
        if running { stopRequested = true }
        lock.unlock()
        if running {
            killpg(pid, SIGKILL)
        }
    }

    var wasStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopRequested
    }

    func markEnded() {
        lock.lock()
        ended = true
        lock.unlock()
    }
}

/// Collects output from both pipes and tells when both are closed.
private final class Collector: @unchecked Sendable {
    private let lock = NSLock()
    private var out = Data()
    private var err = Data()
    private var openPipes = 2
    private(set) var cut = false
    let limit: Int
    let onOutput: (@Sendable (ProcessStream, Data) -> Void)?
    private var whenClosed: (@Sendable () -> Void)?

    init(limit: Int, onOutput: (@Sendable (ProcessStream, Data) -> Void)?) {
        self.limit = limit
        self.onOutput = onOutput
    }

    func append(_ data: Data, to stream: ProcessStream) {
        lock.lock()
        let room = max(0, limit - out.count - err.count)
        let kept = data.prefix(room)
        if kept.count < data.count { cut = true }
        switch stream {
        case .standardOutput: out.append(kept)
        case .standardError: err.append(kept)
        }
        lock.unlock()
        if !kept.isEmpty { onOutput?(stream, Data(kept)) }
    }

    func closed() {
        lock.lock()
        openPipes -= 1
        let done = openPipes == 0 ? whenClosed : nil
        lock.unlock()
        done?()
    }

    /// Calls `action` once both pipes are closed (at once if they already are).
    func onBothClosed(_ action: @escaping @Sendable () -> Void) {
        lock.lock()
        if openPipes == 0 {
            lock.unlock()
            action()
            return
        }
        whenClosed = action
        lock.unlock()
    }

    var result: (Data, Data, Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (out, err, cut)
    }
}

public enum ProcessRunner {
    /// Starts `executable` in its own process group and waits for it.
    ///
    /// - timeout: seconds of real time; then the whole group is killed and `timedOut` is set.
    /// - outputLimit: bytes kept from stdout and stderr together. A flood is read to the end and cut.
    /// - started: called with the running process, so the caller can stop it.
    public static func run(
        _ executable: URL,
        _ arguments: [String] = [],
        environment: [String: String]? = nil,
        directory: URL? = nil,
        input: Data? = nil,
        timeout: Double? = nil,
        outputLimit: Int = 4_000_000,
        onOutput: (@Sendable (ProcessStream, Data) -> Void)? = nil,
        started: (@Sendable (RunningProcess) -> Void)? = nil
    ) async throws -> ProcessResult {
        let begin = Date()
        var inPipe: [Int32] = [0, 0]
        var outPipe: [Int32] = [0, 0]
        var errPipe: [Int32] = [0, 0]
        guard pipe(&inPipe) == 0, pipe(&outPipe) == 0, pipe(&errPipe) == 0 else {
            throw ProcessError.couldNotStart(executable: executable.path, code: errno)
        }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, inPipe[0], 0)
        posix_spawn_file_actions_adddup2(&actions, outPipe[1], 1)
        posix_spawn_file_actions_adddup2(&actions, errPipe[1], 2)
        for fd in inPipe + outPipe + errPipe {
            posix_spawn_file_actions_addclose(&actions, fd)
        }
        if let directory {
            posix_spawn_file_actions_addchdir_np(&actions, directory.path)
        }

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // POSIX_SPAWN_SETPGROUP with group 0: the child leads a new process group.
        // POSIX_SPAWN_CLOEXEC_DEFAULT: no other descriptor of the app leaks into it.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT))
        posix_spawnattr_setpgroup(&attributes, 0)

        let argv = [executable.path] + arguments
        let env = (environment ?? ProcessInfo.processInfo.environment).map { "\($0.key)=\($0.value)" }
        var pid: pid_t = 0
        let code = withCStrings(argv) { argvPointer in
            withCStrings(env) { envPointer in
                posix_spawn(&pid, executable.path, &actions, &attributes, argvPointer, envPointer)
            }
        }
        close(inPipe[0])
        close(outPipe[1])
        close(errPipe[1])
        guard code == 0 else {
            close(inPipe[1])
            close(outPipe[0])
            close(errPipe[0])
            throw ProcessError.couldNotStart(executable: executable.path, code: code)
        }

        let childPID = pid
        let process = RunningProcess(pid: childPID)
        started?(process)
        let collector = Collector(limit: outputLimit, onOutput: onOutput)
        read(outPipe[0], into: collector, as: .standardOutput)
        read(errPipe[0], into: collector, as: .standardError)

        let writeEnd = inPipe[1]
        DispatchQueue.global(qos: .userInitiated).async {
            if let input, !input.isEmpty {
                input.withUnsafeBytes { buffer in
                    var offset = 0
                    while offset < buffer.count {
                        let written = Darwin.write(writeEnd, buffer.baseAddress?.advanced(by: offset), buffer.count - offset)
                        if written <= 0 { break }
                        offset += written
                    }
                }
            }
            close(writeEnd)
        }

        let timer = KillTimer(seconds: timeout, process: process)

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var status: Int32 = 0
                while waitpid(childPID, &status, 0) == -1, errno == EINTR {}
                process.markEnded()
                // The group may still hold children that keep the pipes open; end them too.
                killpg(childPID, SIGKILL)
                timer.cancel()
                let finalStatus = status
                collector.onBothClosed {
                    let (out, err, cut) = collector.result
                    let exited = (finalStatus & 0x7F) == 0
                    continuation.resume(returning: ProcessResult(
                        exitStatus: exited ? (finalStatus >> 8) & 0xFF : nil,
                        signal: exited ? nil : finalStatus & 0x7F,
                        standardOutput: out,
                        standardError: err,
                        timedOut: timer.fired,
                        stopped: process.wasStopped && !timer.fired,
                        outputCut: cut,
                        seconds: Date().timeIntervalSince(begin)
                    ))
                }
            }
        }
    }

    /// Reads a pipe to its end on a thread of its own. A blocking read cannot miss the end of the
    /// pipe, and nothing has to keep a file handle alive while the program runs.
    private static func read(_ fd: Int32, into collector: Collector, as stream: ProcessStream) {
        DispatchQueue.global(qos: .userInitiated).async {
            let size = 64 * 1024
            let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
            defer {
                buffer.deallocate()
                close(fd)
                collector.closed()
            }
            while true {
                let count = Darwin.read(fd, buffer, size)
                if count > 0 {
                    collector.append(Data(bytes: buffer, count: count), to: stream)
                } else if count == 0 || errno != EINTR {
                    return
                }
            }
        }
    }

    private static func withCStrings<Result>(
        _ strings: [String], _ body: (UnsafePointer<UnsafeMutablePointer<CChar>?>?) -> Result
    ) -> Result {
        var pointers: [UnsafeMutablePointer<CChar>?] = strings.map { strdup($0) }
        pointers.append(nil)
        defer { pointers.forEach { free($0) } }
        return pointers.withUnsafeBufferPointer { body($0.baseAddress) }
    }
}

/// Kills the group when the time is up.
private final class KillTimer: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var didFire = false

    init(seconds: Double?, process: RunningProcess) {
        guard let seconds else { return }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [self] in
            lock.lock()
            let fire = !cancelled
            if fire { didFire = true }
            lock.unlock()
            if fire { killpg(process.pid, SIGKILL) }
        }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var fired: Bool {
        lock.lock()
        defer { lock.unlock() }
        return didFire
    }
}
