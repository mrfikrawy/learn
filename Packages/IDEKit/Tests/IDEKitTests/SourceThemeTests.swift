import Foundation
import Testing
@testable import IDEKit

@Suite("Source theme")
struct SourceThemeTests {
    @Test func hexRoundTrips() throws {
        let color = try #require(ThemeColor(hex: "#FC5FA3"))
        #expect(color.hex == "#FC5FA3")
        #expect(ThemeColor(hex: "nope") == nil)
    }

    @Test func fallbackHasEveryRole() {
        for role in SyntaxRole.allCases {
            #expect(SourceTheme.fallbackDark.syntax[role] != nil, "\(role)")
        }
        #expect(SourceTheme.fallbackDark.background.hex == "#1F1F24")
    }

    @Test func readsAnXcodeThemeFile() throws {
        let plist: [String: Any] = [
            "DVTSourceTextBackground": "0.5 0.5 0.5 1",
            "DVTSourceTextSyntaxColors": [
                "xcode.syntax.keyword": "1 0 0 1",
                "xcode.syntax.identifier.class.system": "0 1 0 1",
            ],
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        let url = FileManager.default.temporaryDirectory.appending(path: "Test \(UUID().uuidString).xccolortheme")
        try data.write(to: url)
        let theme = try SourceTheme.load(xccolortheme: url)
        #expect(theme.background.hex == "#808080")
        #expect(theme.color(.keyword).hex == "#FF0000")
        #expect(theme.color(.systemType).hex == "#00FF00")
        #expect(theme.color(.string) == SourceTheme.fallbackDark.color(.string), "roles the file leaves out keep the fallback")
    }
}
