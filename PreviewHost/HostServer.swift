import Foundation
import Network
import UIKit

/// Listens on 127.0.0.1 for the Mac app. One JSON object per line each way; every request has
/// an id and gets exactly one reply with the same id. Runtimes/HostLink.swift is the other end.
final class HostServer: @unchecked Sendable {
    static let shared = HostServer()

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "towers.host.server")

    func start(port: UInt16) {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        guard let endpointPort = NWEndpoint.Port(rawValue: port) else { return }
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: endpointPort)
        guard let listener = try? NWListener(using: parameters) else {
            NSLog("PreviewHost: could not listen on port %d", Int(port))
            return
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: queue)
        self.listener = listener
        NSLog("PreviewHost: listening on 127.0.0.1:%d", Int(port))
    }

    private func accept(_ connection: NWConnection) {
        let session = Session(connection: connection, queue: queue)
        session.start()
    }
}

private final class Session: @unchecked Sendable {
    let connection: NWConnection
    let queue: DispatchQueue
    private var buffer = Data()

    init(connection: NWConnection, queue: DispatchQueue) {
        self.connection = connection
        self.queue = queue
    }

    func start() {
        connection.start(queue: queue)
        receive()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [self] data, _, isComplete, error in
            if let data { buffer.append(data) }
            while let newline = buffer.firstIndex(of: 0x0A) {
                let line = Data(buffer[buffer.startIndex ..< newline])
                buffer.removeSubrange(buffer.startIndex ... newline)
                handle(line)
            }
            if isComplete || error != nil {
                connection.cancel()
            } else {
                receive()
            }
        }
    }

    private func handle(_ line: Data) {
        guard let request = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return }
        let id = request["id"] as? Int ?? 0
        let command = request["cmd"] as? String ?? ""
        let path = request["path"] as? String
        let x = request["x"] as? Double ?? 0
        let y = request["y"] as? Double ?? 0
        let dark = request["dark"] as? Bool
        let rightToLeft = request["rightToLeft"] as? Bool
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated {
                perform(id: id, command: command, path: path, x: x, y: y, dark: dark, rightToLeft: rightToLeft)
            }
        }
    }

    @MainActor
    private func perform(id: Int, command: String, path: String?, x: Double, y: Double, dark: Bool?, rightToLeft: Bool?) {
        let start = Date()
        switch command {
        case "ping":
            reply(["id": id, "ok": true, "pid": Int(ProcessInfo.processInfo.processIdentifier)])
        case "show":
            do {
                try Stage.shared.show(path ?? "")
                // One more turn of the main loop, so the new screen is drawn before we answer.
                DispatchQueue.main.async { [self] in
                    reply(["id": id, "ok": true, "ms": Date().timeIntervalSince(start) * 1000])
                }
            } catch let error as Stage.LoadError {
                reply(["id": id, "ok": false, "error": error.message])
            } catch {
                reply(["id": id, "ok": false, "error": String(describing: error)])
            }
        case "checks":
            do {
                try Stage.shared.runChecks(path ?? "") { [self] report in
                    reply(["id": id, "ok": true, "report": report, "ms": Date().timeIntervalSince(start) * 1000])
                }
            } catch let error as Stage.LoadError {
                reply(["id": id, "ok": false, "error": error.message])
            } catch {
                reply(["id": id, "ok": false, "error": String(describing: error)])
            }
        case "elements":
            reply(["id": id, "ok": true, "elements": Stage.shared.elements()])
        case "tap":
            let done = Stage.shared.tap(x: x, y: y)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [self] in
                let error: Any = done ? NSNull() : "Nothing to tap there."
                reply(["id": id, "ok": done, "error": error])
            }
        case "appearance":
            Stage.shared.setAppearance(dark: dark, rightToLeft: rightToLeft)
            reply(["id": id, "ok": true])
        default:
            reply(["id": id, "ok": false, "error": "PreviewHost does not know the command \(command)."])
        }
    }

    private func reply(_ object: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: object) else { return }
        data.append(0x0A)
        connection.send(content: data, completion: .contentProcessed { _ in })
    }
}
