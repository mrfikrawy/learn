import CourseKit
import IDEKit
import Runtimes
import SwiftUI

/// Milestone 0 has no interface: the Xcode-like window comes in milestone 1. This window only
/// shows the first-launch setup of the private Python with its progress, and the course it found.
@main
struct TowersApp: App {
    @State private var setup = Setup()

    var body: some Scene {
        Window("Let's Build the Tower", id: "main") {
            SetupView(setup: setup)
                .frame(minWidth: 520, minHeight: 320)
                .task { await setup.run() }
                .preferredColorScheme(.dark)
        }
    }
}

@MainActor
@Observable
final class Setup {
    var lines: [String] = []
    var failed = false

    func run() async {
        guard lines.isEmpty else { return }
        guard let resources = Bundle.main.resourceURL else { return }
        do {
            let tower = try ContentLoader.pythonTower(in: resources.appending(path: "content/python"))
            lines.append("\(tower.title.en): \(tower.floors.count) floors.")
            let lock = resources.appending(path: "tools/python-env/requirements.lock")
            let environment = try PythonEnvironment.applicationSupport(lockFile: lock)
            try await environment.prepare { line in
                Task { @MainActor in self.lines.append(line) }
            }
            let runner = PythonRunner(environment: environment, tools: resources.appending(path: "tools"))
            let result = try await runner.check(PythonJob(code: "rooms = 3\nprint(rooms)\n", checks: "T('rooms', lambda: rooms == 3)"))
            lines.append("First run: printed \(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)), checks passed: \(result.passed), in \(Int((result.seconds ?? 0) * 1000)) ms.")
        } catch {
            failed = true
            lines.append(String(describing: error))
        }
    }
}

struct SetupView: View {
    let setup: Setup
    private let theme = SourceTheme.fallbackDark

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("يلا نبني البرج")
                .font(.title2.bold())
            ForEach(Array(setup.lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(setup.failed ? Color.red : Color.primary)
                    .textSelection(.enabled)
            }
            if setup.lines.isEmpty {
                ProgressView()
            }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(red: theme.background.red, green: theme.background.green, blue: theme.background.blue))
    }
}
