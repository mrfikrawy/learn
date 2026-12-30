import Foundation

/// The live canvas: PreviewHost open in the simulator, lesson libraries swapped in without a
/// rebuild of the host (option 1 of PROMPT.md section 5).
///
/// A crash or an endless loop in his code takes down PreviewHost only. The canvas notices a
/// closed connection or a request that never answers, restarts the host, and reports it.
public actor Canvas {
    public static let bundleID = "app.towers.PreviewHost"

    public let simulator: Simulator
    public let hostApp: URL
    let link = HostLink()
    public private(set) var restarts = 0
    private var running = false

    public init(simulator: Simulator, hostApp: URL) {
        self.simulator = simulator
        self.hostApp = hostApp
    }

    /// Boots the simulator, installs PreviewHost and connects to it.
    public func start(install: Bool = true) async throws {
        try await simulator.boot()
        if install {
            try await simulator.install(hostApp)
        }
        try await launch()
    }

    private func launch() async throws {
        try await simulator.launch(Self.bundleID, environment: ["TOWERS_PORT": String(HostLink.defaultPort)])
        try await link.connect(timeout: 30)
        running = true
    }

    /// Ends the host and opens it again. Used after a crash or a loop that never ends.
    public func restart() async throws {
        restarts += 1
        running = false
        await link.disconnect()
        await simulator.terminate(Self.bundleID)
        try await launch()
    }

    public struct Outcome: Sendable {
        public var reply: HostReply?
        /// Set when his code took the host down; the canvas has already restarted.
        public var failure: HostError?
    }

    /// Sends a request; on a crash or a timeout, restarts the host and reports what happened.
    public func perform(_ request: HostRequest, timeout: Double) async throws -> Outcome {
        if !running { try await launch() }
        do {
            let reply = try await link.send(request, timeout: timeout)
            if !reply.ok, let message = reply.error {
                return Outcome(reply: reply, failure: .refused(message))
            }
            return Outcome(reply: reply, failure: nil)
        } catch let error as HostError {
            try await restart()
            return Outcome(reply: nil, failure: error)
        }
    }

    /// Shows a lesson library on the simulator's screen.
    public func show(_ library: URL, timeout: Double = 5) async throws -> Outcome {
        try await perform(HostRequest(cmd: "show", path: library.path), timeout: timeout)
    }

    /// Runs the checks in a library built for `.checks`.
    public func runChecks(_ library: URL, timeout: Double = 60) async throws -> Outcome {
        try await perform(HostRequest(cmd: "checks", path: library.path), timeout: timeout)
    }

    /// What the screen shows, as VoiceOver reads it, with frames in points.
    public func elements() async throws -> [HostElement] {
        try await perform(HostRequest(cmd: "elements"), timeout: 5).reply?.elements ?? []
    }

    /// A tap from the canvas at a point of the simulator's screen, in points.
    public func tap(x: Double, y: Double) async throws -> Outcome {
        try await perform(HostRequest(cmd: "tap", x: x, y: y), timeout: 5)
    }

    public func screenshot(to file: URL) async throws {
        try await simulator.screenshot(to: file)
    }
}
