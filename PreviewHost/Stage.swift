import Foundation
import UIKit

/// Holds the lesson's view controller and swaps it when a new library arrives.
final class StageController: UIViewController {
    private(set) var lesson: UIViewController?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let waiting = UILabel()
        waiting.text = "Waiting for a lesson…"
        waiting.textColor = .secondaryLabel
        waiting.translatesAutoresizingMaskIntoConstraints = false
        waiting.tag = 1
        view.addSubview(waiting)
        NSLayoutConstraint.activate([
            waiting.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            waiting.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    func show(_ controller: UIViewController) {
        view.viewWithTag(1)?.removeFromSuperview()
        if let old = lesson {
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
        }
        addChild(controller)
        controller.view.frame = view.bounds
        controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(controller.view)
        controller.didMove(toParent: self)
        lesson = controller
        view.layoutIfNeeded()
    }
}

@MainActor
final class Stage {
    static let shared = Stage()
    let controller = StageController()

    typealias MakeViewController = @convention(c) () -> UnsafeMutableRawPointer?
    typealias RunChecks = @convention(c) (UnsafeRawPointer) -> Void
    typealias Report = @convention(c) (UnsafePointer<CChar>?) -> Void

    enum LoadError: Error {
        case cannotOpen(String)
        case missingEntry(String)

        var message: String {
            switch self {
            case .cannotOpen(let reason): "The lesson library could not be loaded: \(reason)"
            case .missingEntry(let name): "The lesson library has no \(name)."
            }
        }
    }

    /// Libraries are never closed: Swift code cannot be unloaded safely. Each build has a new
    /// module name, so new versions never clash with old ones.
    func open(_ path: String, symbol: String) throws -> UnsafeMutableRawPointer {
        guard let handle = dlopen(path, RTLD_NOW | RTLD_LOCAL) else {
            throw LoadError.cannotOpen(dlerror().map { String(cString: $0) } ?? "unknown reason")
        }
        guard let entry = dlsym(handle, symbol) else { throw LoadError.missingEntry(symbol) }
        return entry
    }

    /// Loads a library and shows its entry view. Returns after the new screen is laid out.
    func show(_ path: String) throws {
        let entry = try open(path, symbol: "towers_make_view_controller")
        let make = unsafeBitCast(entry, to: MakeViewController.self)
        guard let raw = make() else { throw LoadError.missingEntry("view controller") }
        let lesson = Unmanaged<UIViewController>.fromOpaque(raw).takeRetainedValue()
        controller.show(lesson)
        CATransaction.flush()
    }

    // The C callback cannot capture anything, so the waiting reply lives here.
    static var pendingReport: ((String) -> Void)?

    func runChecks(_ path: String, done: @escaping (String) -> Void) throws {
        let entry = try open(path, symbol: "towers_run_checks")
        let run = unsafeBitCast(entry, to: RunChecks.self)
        Stage.pendingReport = done
        let report: Report = hostReceivedReport
        run(unsafeBitCast(report, to: UnsafeRawPointer.self))
    }

    // MARK: What the canvas can ask

    var root: UIView { controller.view }

    func elements() -> [[String: Any]] {
        Accessibility.enable()
        return Accessibility.leaves(in: root).map { element in
            let frame = root.window.map { window in
                window.windowScene?.screen.coordinateSpace.convert(element.accessibilityFrame, to: root.coordinateSpace)
                    ?? element.accessibilityFrame
            } ?? element.accessibilityFrame
            return [
                "label": element.accessibilityLabel ?? element.accessibilityValue ?? "",
                "identifier": Accessibility.identifier(of: element) ?? "",
                "x": frame.origin.x, "y": frame.origin.y, "width": frame.width, "height": frame.height,
                "selected": element.accessibilityTraits.contains(.selected),
                "button": element.accessibilityTraits.contains(.button),
            ]
        }
    }

    /// A tap from the canvas, at a point of the screen in points: the element under the point
    /// is activated, as VoiceOver would. Drags and scrolling move the scroll view under the point.
    func tap(x: Double, y: Double) -> Bool {
        Accessibility.enable()
        let point = CGPoint(x: x, y: y)
        let hits = Accessibility.leaves(in: root).filter { element in
            let frame = root.window?.windowScene?.screen.coordinateSpace
                .convert(element.accessibilityFrame, to: root.coordinateSpace) ?? element.accessibilityFrame
            return frame.contains(point)
        }
        let ordered = hits.filter { $0.accessibilityTraits.contains(.button) } + hits
        for element in ordered where element.accessibilityActivate() {
            return true
        }
        if let control = root.hitTest(point, with: nil) as? UIControl {
            control.sendActions(for: .touchUpInside)
            return true
        }
        return false
    }

    func scroll(x: Double, y: Double, dx: Double, dy: Double) -> Bool {
        var view = root.hitTest(CGPoint(x: x, y: y), with: nil)
        while let current = view, !(current is UIScrollView) { view = current.superview }
        guard let scroll = view as? UIScrollView else { return false }
        var offset = scroll.contentOffset
        offset.x -= dx
        offset.y -= dy
        scroll.setContentOffset(offset, animated: false)
        return true
    }

    func setAppearance(dark: Bool?, rightToLeft: Bool?) {
        if let dark {
            root.window?.overrideUserInterfaceStyle = dark ? .dark : .light
        }
        if let rightToLeft {
            controller.lesson?.view.semanticContentAttribute = rightToLeft ? .forceRightToLeft : .forceLeftToRight
        }
    }
}

/// Called by the lesson library, on the main thread, when its checks are done.
func hostReceivedReport(_ pointer: UnsafePointer<CChar>?) {
    let text = pointer.map { String(cString: $0) } ?? "{}"
    MainActor.assumeIsolated {
        let done = Stage.pendingReport
        Stage.pendingReport = nil
        done?(text)
    }
}

@MainActor
enum Accessibility {
    private static var enabled = false

    /// SwiftUI publishes its accessibility tree only while accessibility automation is on.
    static func enable() {
        guard !enabled else { return }
        enabled = true
        guard let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let symbol = dlsym(library, "_AXSSetAutomationEnabled") else { return }
        typealias SetEnabled = @convention(c) (Int32) -> Void
        unsafeBitCast(symbol, to: SetEnabled.self)(1)
    }

    static func leaves(in root: NSObject) -> [NSObject] {
        if let view = root as? UIView, view.isHidden { return [] }
        if root.isAccessibilityElement { return [root] }
        var children: [NSObject] = []
        if let list = root.accessibilityElements?.compactMap({ $0 as? NSObject }), !list.isEmpty {
            children = list
        } else if root.accessibilityElementCount() > 0, root.accessibilityElementCount() != NSNotFound {
            children = (0 ..< root.accessibilityElementCount()).compactMap { root.accessibilityElement(at: $0) as? NSObject }
        } else if let view = root as? UIView {
            children = view.subviews
        }
        let below = children.flatMap { leaves(in: $0) }
        if below.isEmpty, root.accessibilityLabel?.isEmpty == false { return [root] }
        return below
    }

    static func identifier(of element: NSObject) -> String? {
        if let identified = element as? UIAccessibilityIdentification { return identified.accessibilityIdentifier }
        if element.responds(to: NSSelectorFromString("accessibilityIdentifier")) {
            return element.value(forKey: "accessibilityIdentifier") as? String
        }
        return nil
    }
}
