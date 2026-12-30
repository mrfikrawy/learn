import Foundation
import Network

/// The messages PreviewHost understands, one JSON object per line over a local TCP socket.
/// PreviewHost/HostProtocol.swift has the same shapes on the iOS side.
public struct HostRequest: Codable, Sendable {
    public var id: Int
    public var cmd: String
    public var path: String?
    public var x: Double?
    public var y: Double?
    public var dark: Bool?
    public var rightToLeft: Bool?

    public init(id: Int = 0, cmd: String, path: String? = nil, x: Double? = nil, y: Double? = nil, dark: Bool? = nil, rightToLeft: Bool? = nil) {
        self.id = id
        self.cmd = cmd
        self.path = path
        self.x = x
        self.y = y
        self.dark = dark
        self.rightToLeft = rightToLeft
    }
}

public struct HostElement: Codable, Sendable, Hashable {
    public var label: String
    public var identifier: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var selected: Bool
    public var button: Bool
}

public struct HostReply: Codable, Sendable {
    public var id: Int
    public var ok: Bool
    public var error: String?
    public var ms: Double?
    public var report: String?
    public var elements: [HostElement]?
    public var pid: Int?
    public var output: String?
}

public enum HostError: Error, CustomStringConvertible, Equatable {
    case notReachable
    case timedOut(String)
    case disconnected
    case refused(String)

    public var description: String {
        switch self {
        case .notReachable:
            "The canvas could not reach PreviewHost in the simulator. It is being restarted."
        case .timedOut(let what):
            "The lesson did not answer while \(what). It may be stuck in a loop that never ends, so the canvas restarted."
        case .disconnected:
            "The lesson crashed, so the canvas restarted. Look at the last line you changed."
        case .refused(let message):
            message
        }
    }
}

/// One connection to PreviewHost.
public actor HostLink {
    public static let defaultPort: UInt16 = 47811

    let port: UInt16
    private var connection: NWConnection?
    private var buffer = Data()
    private var waiting: [Int: CheckedContinuation<HostReply, any Error>] = [:]
    private var nextID = 1
    private let queue = DispatchQueue(label: "towers.hostlink")

    public init(port: UInt16 = HostLink.defaultPort) {
        self.port = port
    }

    /// Tries until PreviewHost listens, for up to `timeout` seconds.
    public func connect(timeout: Double = 30) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if try await attempt() {
                return
            }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        throw HostError.notReachable
    }

    private func attempt() async throws -> Bool {
        disconnect()
        guard let endpointPort = NWEndpoint.Port(rawValue: port) else { return false }
        let connection = NWConnection(host: "127.0.0.1", port: endpointPort, using: .tcp)
        let ready: Bool = await withCheckedContinuation { continuation in
            let once = Once()
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: once.run { continuation.resume(returning: true) }
                case .failed, .cancelled, .waiting: once.run { continuation.resume(returning: false) }
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 2) { once.run { continuation.resume(returning: false) } }
        }
        guard ready else {
            connection.cancel()
            return false
        }
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                Task { await self?.closed() }
            default:
                break
            }
        }
        self.connection = connection
        receive(on: connection)
        let pong = try? await send(HostRequest(cmd: "ping"), timeout: 3)
        return pong?.ok == true
    }

    public func disconnect() {
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
        buffer.removeAll()
        failAll(HostError.disconnected)
    }

    private func closed() {
        connection = nil
        failAll(HostError.disconnected)
    }

    private func failAll(_ error: HostError) {
        let all = waiting
        waiting.removeAll()
        for continuation in all.values {
            continuation.resume(throwing: error)
        }
    }

    private nonisolated func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            Task {
                if let data, !data.isEmpty {
                    await self.received(data)
                }
                if isComplete || error != nil {
                    await self.closed()
                } else {
                    self.receive(on: connection)
                }
            }
        }
    }

    private func received(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex ..< newline]
            buffer.removeSubrange(buffer.startIndex ... newline)
            guard let reply = try? JSONDecoder().decode(HostReply.self, from: Data(line)) else { continue }
            waiting.removeValue(forKey: reply.id)?.resume(returning: reply)
        }
    }

    /// Sends one request and waits for its answer for up to `timeout` seconds.
    public func send(_ request: HostRequest, timeout: Double) async throws -> HostReply {
        guard let connection else { throw HostError.disconnected }
        var request = request
        request.id = nextID
        nextID += 1
        let id = request.id
        var line = try JSONEncoder().encode(request)
        line.append(0x0A)
        let what = request.cmd
        return try await withCheckedThrowingContinuation { continuation in
            waiting[id] = continuation
            connection.send(content: line, completion: .contentProcessed { [weak self] error in
                if error != nil {
                    Task { await self?.fail(id, HostError.disconnected) }
                }
            })
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                await self?.fail(id, HostError.timedOut(Self.describe(what)))
            }
        }
    }

    private func fail(_ id: Int, _ error: HostError) {
        waiting.removeValue(forKey: id)?.resume(throwing: error)
    }

    static func describe(_ command: String) -> String {
        switch command {
        case "show": "drawing the screen"
        case "checks": "running the checks"
        default: command
        }
    }
}

/// Runs a closure once, from whichever callback comes first.
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func run(_ action: () -> Void) {
        lock.lock()
        let first = !done
        done = true
        lock.unlock()
        if first { action() }
    }
}
