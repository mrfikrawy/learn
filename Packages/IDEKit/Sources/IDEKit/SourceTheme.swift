import Foundation

/// A colour as Xcode keeps it: red, green, blue and alpha from 0 to 1.
public struct ThemeColor: Hashable, Sendable, CustomStringConvertible {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// `#1F1F24`
    public init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    /// `"0.988 0.373 0.639 1"`, the form inside an `.xccolortheme` file.
    public init?(xcode text: String) {
        let parts = text.split(separator: " ").compactMap { Double($0) }
        guard parts.count >= 3 else { return nil }
        self.init(red: parts[0], green: parts[1], blue: parts[2], alpha: parts.count > 3 ? parts[3] : 1)
    }

    public var hex: String {
        func byte(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    public var description: String { hex }
}

/// The colour roles of section 3. Python uses the same roles as Swift.
public enum SyntaxRole: String, CaseIterable, Sendable {
    case plain, keyword, string, number, comment
    case ownType, systemType, ownFunction, systemFunction, attribute

    /// The key Xcode uses for this role in `DVTSourceTextSyntaxColors`.
    public var xcodeKeys: [String] {
        switch self {
        case .plain: ["xcode.syntax.plain"]
        case .keyword: ["xcode.syntax.keyword"]
        case .string: ["xcode.syntax.string"]
        case .number: ["xcode.syntax.number"]
        case .comment: ["xcode.syntax.comment"]
        case .ownType: ["xcode.syntax.identifier.type", "xcode.syntax.identifier.class"]
        case .systemType: ["xcode.syntax.identifier.type.system", "xcode.syntax.identifier.class.system"]
        case .ownFunction: ["xcode.syntax.identifier.function", "xcode.syntax.identifier.variable"]
        case .systemFunction: ["xcode.syntax.identifier.function.system", "xcode.syntax.identifier.variable.system"]
        case .attribute: ["xcode.syntax.attribute"]
        }
    }
}

public struct SourceTheme: Hashable, Sendable {
    public var name: String
    public var background: ThemeColor
    public var currentLine: ThemeColor
    public var selection: ThemeColor
    public var syntax: [SyntaxRole: ThemeColor]

    public func color(_ role: SyntaxRole) -> ThemeColor {
        syntax[role] ?? syntax[.plain] ?? ThemeColor(red: 0.87, green: 0.87, blue: 0.87)
    }

    /// The starting point from PROMPT.md section 3, used when no Xcode theme can be read.
    public static let fallbackDark: SourceTheme = {
        func color(_ hex: String) -> ThemeColor { ThemeColor(hex: hex) ?? ThemeColor(red: 0, green: 0, blue: 0) }
        return SourceTheme(
            name: "Default (Dark)",
            background: color("#1F1F24"),
            currentLine: color("#23252B"),
            selection: color("#515B70"),
            syntax: [
                .plain: color("#DDDDDE"),
                .keyword: color("#FC5FA3"),
                .string: color("#FC6A5D"),
                .number: color("#D0BF69"),
                .comment: color("#6C7986"),
                .ownType: color("#9EF1DD"),
                .systemType: color("#D0A8FF"),
                .ownFunction: color("#67B7A4"),
                .systemFunction: color("#A167E6"),
                .attribute: color("#BF8555"),
            ]
        )
    }()

    /// Reads an `.xccolortheme` file. Roles the file does not name keep the fallback colour.
    public static func load(xccolortheme url: URL) throws -> SourceTheme {
        let data = try Data(contentsOf: url)
        guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw ThemeError.notATheme(url.lastPathComponent)
        }
        var theme = fallbackDark
        theme.name = url.deletingPathExtension().lastPathComponent
        func read(_ key: String) -> ThemeColor? { (plist[key] as? String).flatMap(ThemeColor.init(xcode:)) }
        if let value = read("DVTSourceTextBackground") { theme.background = value }
        if let value = read("DVTSourceTextCurrentLineHighlightColor") { theme.currentLine = value }
        if let value = read("DVTSourceTextSelectionColor") { theme.selection = value }
        let colors = plist["DVTSourceTextSyntaxColors"] as? [String: String] ?? [:]
        for role in SyntaxRole.allCases {
            if let value = role.xcodeKeys.lazy.compactMap({ colors[$0].flatMap(ThemeColor.init(xcode:)) }).first {
                theme.syntax[role] = value
            }
        }
        return theme
    }

    /// The places PROMPT.md names, in order: his own themes, then the one inside Xcode.
    public static func candidates(home: URL, xcode: URL?) -> [URL] {
        var urls = [home.appending(path: "Library/Developer/Xcode/UserData/FontAndColorThemes/Default (Dark).xccolortheme")]
        if let xcode {
            urls.append(xcode.appending(path: "Contents/SharedFrameworks/DVTUserInterfaceKit.framework/Versions/A/Resources/FontAndColorThemes/Default (Dark).xccolortheme"))
        }
        return urls
    }

    public static func best(home: URL, xcode: URL?) -> SourceTheme {
        for url in candidates(home: home, xcode: xcode) where FileManager.default.fileExists(atPath: url.path) {
            if let theme = try? load(xccolortheme: url) { return theme }
        }
        return fallbackDark
    }
}

public enum ThemeError: Error, Equatable {
    case notATheme(String)
}
