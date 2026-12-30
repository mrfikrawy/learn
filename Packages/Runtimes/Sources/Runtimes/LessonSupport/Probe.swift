// Probe drives a SwiftUI view inside PreviewHost, in the same process, through the
// accessibility tree, the way a person taps and reads. It never looks at the source.
//
// This file is compiled for the iOS simulator into libLessonSupport.dylib, which every
// lesson library links against. It is not part of the Mac app.
//
// The technique (turning on accessibility automation so that SwiftUI publishes its element
// tree, then walking accessibilityElements and calling accessibilityActivate) follows
// SemanticsTesting by Apps with love AG (MIT). This is an independent, smaller implementation.

import SwiftUI
import UIKit

public struct ProbeError: Error, CustomStringConvertible, Sendable {
    public let message: String
    public let line: Int

    public init(_ message: String, line: Int) {
        self.message = message
        self.line = line
    }

    public var description: String { message }
}

public enum SwipeDirection: Sendable {
    case left, right, up, down
}

/// One element of the screen as VoiceOver would read it.
@MainActor
public struct ProbeElement {
    public let object: NSObject
    public let owner: UIView?

    public var label: String? { object.accessibilityLabel }
    public var value: String? { object.accessibilityValue }
    public var traits: UIAccessibilityTraits { object.accessibilityTraits }

    public var identifier: String? {
        if let identified = object as? UIAccessibilityIdentification {
            return identified.accessibilityIdentifier
        }
        if object.responds(to: NSSelectorFromString("accessibilityIdentifier")) {
            return object.value(forKey: "accessibilityIdentifier") as? String
        }
        return nil
    }

    /// The words a person would use for it: the label, or the value of a field with no label.
    public var spoken: String {
        if let label, !label.isEmpty { return label }
        return value ?? ""
    }

    func matches(_ name: String) -> Bool {
        identifier == name || label == name || value == name
    }
}

@MainActor
enum Accessibility {
    /// SwiftUI builds its accessibility tree only while accessibility automation is on, the
    /// same switch UI tests turn on. Without it the hosting view has no elements at all.
    static let automationOn: Bool = {
        guard let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let symbol = dlsym(library, "_AXSSetAutomationEnabled") else { return false }
        typealias SetEnabled = @convention(c) (Int32) -> Void
        unsafeBitCast(symbol, to: SetEnabled.self)(1)
        return true
    }()

    static func elements(in root: NSObject, owner: UIView? = nil) -> [ProbeElement] {
        if let view = root as? UIView, view.isHidden || view.alpha < 0.01 {
            return []
        }
        let owner = (root as? UIView) ?? owner
        if root.isAccessibilityElement {
            return [ProbeElement(object: root, owner: owner)]
        }
        let below = children(of: root).flatMap { elements(in: $0, owner: owner) }
        if below.isEmpty, root.accessibilityLabel?.isEmpty == false {
            return [ProbeElement(object: root, owner: owner)]
        }
        return below
    }

    static func children(of object: NSObject) -> [NSObject] {
        if object.accessibilityElementsHidden { return [] }
        if let list = object.accessibilityElements?.compactMap({ $0 as? NSObject }), !list.isEmpty {
            return list
        }
        let count = object.accessibilityElementCount()
        if count > 0, count != NSNotFound {
            return (0 ..< count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
        }
        return (object as? UIView)?.subviews ?? []
    }
}

/// A view on a screen of its own, driven like a person drives it.
///
///     let screen = try await Probe(FilterView(rooms: 4), width: 402, locale: "ar", textSize: .large)
///     try await screen.tap("3")
///     try expect(screen.text("summary"), is: "3 rooms")
@MainActor
public final class Probe {
    public let window: UIWindow
    private static var windows: [UIWindow] = []

    public init<V: View>(
        _ view: V,
        width: CGFloat = 402,
        height: CGFloat = 874,
        locale: String = "en",
        textSize: DynamicTypeSize = .large,
        colorScheme: ColorScheme = .light,
        line: Int = #line
    ) async throws {
        guard Accessibility.automationOn else {
            throw ProbeError("The simulator did not let the checks read the screen (accessibility automation is off).", line: line)
        }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw ProbeError("PreviewHost has no window scene. Restart the canvas.", line: line)
        }
        let rightToLeft = Locale.Language(identifier: locale).characterDirection == .rightToLeft
        let root = view
            .environment(\.locale, Locale(identifier: locale))
            .environment(\.layoutDirection, rightToLeft ? .rightToLeft : .leftToRight)
            .environment(\.colorScheme, colorScheme)
            .dynamicTypeSize(textSize)
        let controller = UIHostingController(rootView: root)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: width, height: height)
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1)
        window.rootViewController = controller
        window.isHidden = false
        Probe.windows.append(window)
        UIView.setAnimationsEnabled(false)
        window.layoutIfNeeded()
        await settle(0.15)
    }

    /// Hides every screen a check opened. CheckSuite calls it after each check.
    public static func closeAll() {
        for window in windows {
            window.endEditing(true)
            window.isHidden = true
            window.rootViewController = nil
        }
        windows.removeAll()
        UIView.setAnimationsEnabled(true)
    }

    // MARK: Reading

    public var elements: [ProbeElement] {
        Accessibility.elements(in: window)
    }

    func find(_ name: String) -> [ProbeElement] {
        let all = elements
        let byID = all.filter { $0.identifier == name }
        if !byID.isEmpty { return byID }
        return all.filter { $0.label == name } + all.filter { $0.label != name && $0.value == name }
    }

    func first(_ name: String, line: Int) throws -> ProbeElement {
        if let element = find(name).first { return element }
        let visible = elements.map(\.spoken).filter { !$0.isEmpty }
        let list = visible.isEmpty ? "nothing readable" : visible.map { "\"\($0)\"" }.joined(separator: ", ")
        throw ProbeError("Nothing on the screen is called \"\(name)\". The screen shows: \(list).", line: line)
    }

    /// The text of an element, found by visible text, label or identifier. Throws if there is none.
    public func text(_ name: String, line: Int = #line) throws -> String {
        let element = try first(name, line: line)
        if let label = element.label, !label.isEmpty { return label }
        return element.value ?? ""
    }

    public func exists(_ name: String) -> Bool {
        !find(name).isEmpty
    }

    public func isSelected(_ name: String) -> Bool {
        find(name).first?.traits.contains(.selected) ?? false
    }

    public func isEnabled(_ name: String) -> Bool {
        guard let element = find(name).first else { return false }
        return !element.traits.contains(.notEnabled)
    }

    /// Where it is on the screen, in points from the top left of the screen.
    public func frame(_ name: String, line: Int = #line) throws -> CGRect {
        let element = try first(name, line: line)
        let onScreen = element.object.accessibilityFrame
        guard let screen = window.windowScene?.screen else { return onScreen }
        return screen.coordinateSpace.convert(onScreen, to: window.coordinateSpace)
    }

    /// The calls that reached the practice server since the check started.
    public func requests(_ route: String) -> Int {
        PracticeRequests.count(route)
    }

    // MARK: Acting

    public func tap(_ name: String, line: Int = #line) async throws {
        let found = find(name)
        if found.isEmpty { _ = try first(name, line: line) }
        let matches = found.filter { $0.traits.contains(.button) } + found.filter { !$0.traits.contains(.button) }
        for element in matches {
            if element.traits.contains(.notEnabled) { continue }
            if element.object.accessibilityActivate() {
                await settle()
                return
            }
            if let control = element.object as? UIControl, control.isEnabled {
                control.sendActions(for: .touchUpInside)
                await settle()
                return
            }
            if let field = Self.textField(around: element) {
                field.becomeFirstResponder()
                await settle()
                return
            }
        }
        if matches.allSatisfy({ $0.traits.contains(.notEnabled) }) {
            throw ProbeError("\"\(name)\" is on the screen but turned off, so a tap does nothing.", line: line)
        }
        throw ProbeError("\"\(name)\" is on the screen, but tapping it did nothing.", line: line)
    }

    public func type(_ text: String, into name: String, line: Int = #line) async throws {
        let element = try first(name, line: line)
        guard let field = Self.textField(around: element) else {
            throw ProbeError("\"\(name)\" is not a text field, so nothing can be typed into it.", line: line)
        }
        if !field.isFirstResponder {
            field.becomeFirstResponder()
            await settle()
        }
        field.insertText(text)
        await settle(0.2)
        field.resignFirstResponder()
        await settle()
    }

    public func swipe(_ name: String, _ direction: SwipeDirection, line: Int = #line) async throws {
        let element = try first(name, line: line)
        // A swipe on a row shows its swipe actions; VoiceOver offers the same actions as custom actions.
        if direction == .left || direction == .right, let action = element.object.accessibilityCustomActions?.first {
            if let handler = action.actionHandler {
                _ = handler(action)
            } else if let target = action.target as? NSObject {
                _ = target.perform(action.selector, with: action)
            }
            await settle()
            return
        }
        var view: UIView? = element.owner
        while let current = view, !(current is UIScrollView) { view = current.superview }
        guard let scroll = view as? UIScrollView else {
            throw ProbeError("\"\(name)\" cannot be swiped: it has no swipe actions and is not in a scrolling list.", line: line)
        }
        let page = scroll.bounds.size
        var offset = scroll.contentOffset
        switch direction {
        case .up: offset.y += page.height * 0.7
        case .down: offset.y -= page.height * 0.7
        case .left: offset.x += page.width * 0.7
        case .right: offset.x -= page.width * 0.7
        }
        let maxX = max(0, scroll.contentSize.width - page.width)
        let maxY = max(0, scroll.contentSize.height - page.height + scroll.adjustedContentInset.bottom)
        offset.x = min(max(offset.x, -scroll.adjustedContentInset.left), maxX)
        offset.y = min(max(offset.y, -scroll.adjustedContentInset.top), maxY)
        scroll.setContentOffset(offset, animated: false)
        await settle()
    }

    /// Waits until the screen answers yes, for up to `timeout` seconds of real time.
    public func wait(
        timeout: Double = 3, line: Int = #line, until condition: (Probe) throws -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if (try? condition(self)) == true { return }
            await settle(0.05)
        }
        throw ProbeError("The screen did not reach the expected state within \(Int(timeout)) seconds.", line: line)
    }

    /// Lets SwiftUI apply the change and lay the screen out again.
    public func settle(_ seconds: Double = 0.08) async {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
            window.layoutIfNeeded()
        } while Date() < deadline
    }

    static func textField(around element: ProbeElement) -> UITextField? {
        if let field = element.object as? UITextField { return field }
        var view: UIView? = element.owner
        while let current = view {
            if let field = current as? UITextField { return field }
            view = current.superview
        }
        func search(_ view: UIView) -> UITextField? {
            if let field = view as? UITextField { return field }
            for child in view.subviews { if let found = search(child) { return found } }
            return nil
        }
        return element.owner.flatMap(search)
    }
}

/// What the practice server saw. The server arrives with the floors that use it; until then
/// nothing calls it and every count is 0.
@MainActor
public enum PracticeRequests {
    static var log: [String] = []

    public static func record(_ route: String) { log.append(route) }
    public static func reset() { log.removeAll() }
    public static func count(_ route: String) -> Int { log.filter { $0 == route }.count }
}
