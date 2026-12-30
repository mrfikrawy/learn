import Foundation

/// One iOS simulator, driven with `xcrun simctl`. Everything that touches private simulator
/// frameworks would live behind `CanvasInput`; this file uses only simctl.
public struct Simulator: Sendable {
    public struct Device: Codable, Sendable, Hashable {
        public var udid: String
        public var name: String
        public var state: String
        public var isAvailable: Bool?
        public var runtime: String = ""

        enum CodingKeys: String, CodingKey { case udid, name, state, isAvailable }

        /// "com.apple.CoreSimulator.SimRuntime.iOS-27-0" → "27.0"
        public var osVersion: String {
            guard let range = runtime.range(of: #"iOS-(\d+)-(\d+)"#, options: .regularExpression) else { return "" }
            return runtime[range].dropFirst(4).replacingOccurrences(of: "-", with: ".")
        }
    }

    public let device: Device
    static let xcrun = URL(fileURLWithPath: "/usr/bin/xcrun")

    public enum SimulatorError: Error, CustomStringConvertible {
        case noDevice
        case command(String, ProcessResult)

        public var description: String {
            switch self {
            case .noDevice:
                "No iPhone simulator is installed. In Xcode open Settings > Components and add an iOS simulator."
            case .command(let what, let result):
                "The simulator could not \(what). \(result.errors.suffix(400))"
            }
        }
    }

    @discardableResult
    static func simctl(_ arguments: [String], _ what: String, timeout: Double = 120) async throws -> ProcessResult {
        let result = try await ProcessRunner.run(xcrun, ["simctl"] + arguments, timeout: timeout)
        guard result.succeeded else { throw SimulatorError.command(what, result) }
        return result
    }

    public static func devices() async throws -> [Device] {
        struct List: Decodable { var devices: [String: [Device]] }
        let result = try await simctl(["list", "devices", "available", "-j"], "list its devices")
        let list = try JSONDecoder().decode(List.self, from: result.standardOutput)
        return list.devices.flatMap { runtime, devices in
            devices.map { device in
                var copy = device
                copy.runtime = runtime
                return copy
            }
        }
    }

    /// A booted iPhone if there is one, else the newest iPhone on the newest iOS.
    /// - newest: the SDK's iOS version; simulators on a newer iOS than the SDK are left out.
    public static func pick(named name: String? = nil, notNewerThan newest: String? = nil) async throws -> Simulator {
        var phones = try await devices().filter { $0.runtime.contains("iOS") && $0.name.contains("iPhone") }
        if let newest {
            let fitting = phones.filter { $0.osVersion.compare(newest, options: .numeric) != .orderedDescending }
            if !fitting.isEmpty { phones = fitting }
        }
        if let name, let match = phones.first(where: { $0.name == name || $0.udid == name }) {
            return Simulator(device: match)
        }
        if let booted = phones.first(where: { $0.state == "Booted" }) {
            return Simulator(device: booted)
        }
        // The 402-point iPhone Pro is the size the lessons are written for.
        func fit(_ device: Device) -> Int {
            device.name.contains("Pro") && !device.name.contains("Max") ? 0 : 1
        }
        let sorted = phones.sorted { a, b in
            let order = a.osVersion.compare(b.osVersion, options: .numeric)
            if order != .orderedSame { return order == .orderedDescending }
            if fit(a) != fit(b) { return fit(a) < fit(b) }
            return a.name > b.name
        }
        guard let first = sorted.first else { throw SimulatorError.noDevice }
        return Simulator(device: first)
    }

    public func boot() async throws {
        if device.state != "Booted" {
            _ = try? await Self.simctl(["boot", device.udid], "start", timeout: 300)
        }
        try await Self.simctl(["bootstatus", device.udid, "-b"], "finish starting", timeout: 600)
    }

    public func install(_ app: URL) async throws {
        try await Self.simctl(["install", device.udid, app.path], "install \(app.lastPathComponent)", timeout: 300)
    }

    public func launch(_ bundleID: String, environment: [String: String] = [:]) async throws {
        var env = ProcessInfo.processInfo.environment
        for (key, value) in environment {
            env["SIMCTL_CHILD_" + key] = value
        }
        let result = try await ProcessRunner.run(
            Self.xcrun, ["simctl", "launch", "--terminate-running-process", device.udid, bundleID],
            environment: env, timeout: 120
        )
        guard result.succeeded else { throw SimulatorError.command("open \(bundleID)", result) }
    }

    public func terminate(_ bundleID: String) async {
        _ = try? await Self.simctl(["terminate", device.udid, bundleID], "close \(bundleID)", timeout: 30)
    }

    /// A picture of the simulator's screen, as PNG.
    public func screenshot(to file: URL) async throws {
        try await Self.simctl(["io", device.udid, "screenshot", "--type=png", file.path], "take a picture", timeout: 30)
    }

    public func setAppearance(dark: Bool) async {
        _ = try? await Self.simctl(["ui", device.udid, "appearance", dark ? "dark" : "light"], "change appearance", timeout: 30)
    }

    /// Text size, from extra-small to accessibility-extra-extra-extra-large.
    public func setContentSize(_ size: String) async {
        _ = try? await Self.simctl(["ui", device.udid, "content_size", size], "change the text size", timeout: 30)
    }
}
