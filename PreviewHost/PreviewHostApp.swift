import SwiftUI
import UIKit

/// PreviewHost stays open in the simulator. The Mac app compiles each version of a lesson into
/// a dynamic library with a new module name; PreviewHost loads it and swaps its root view.
@main
struct PreviewHostApp: App {
    @UIApplicationDelegateAdaptor(HostDelegate.self) var delegate

    var body: some Scene {
        WindowGroup {
            StageView()
                .ignoresSafeArea()
        }
    }
}

final class HostDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let port = ProcessInfo.processInfo.environment["TOWERS_PORT"].flatMap(UInt16.init) ?? 47811
        HostServer.shared.start(port: port)
        return true
    }
}

/// The screen the canvas shows: whatever lesson was loaded last.
struct StageView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> StageController {
        Stage.shared.controller
    }

    func updateUIViewController(_ controller: StageController, context: Context) {}
}
