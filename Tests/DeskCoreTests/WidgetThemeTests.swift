import Foundation
import Testing
@testable import DeskCore

@Suite struct WidgetThemeTests {
    @Test func hexRoundTrips() {
        #expect(HexColor(hex: "#FF2D95")?.hex == "#FF2D95")
        #expect(HexColor(hex: "00ff00")?.hex == "#00FF00")
        #expect(HexColor(hex: "#FFF") == nil)
        #expect(HexColor(hex: "#GGGGGG") == nil)
        #expect(HexColor(red: 2, green: -1, blue: .nan).hex == "#FF0000")
    }

    @Test func themeDecodingClampsAndDefaults() throws {
        let theme = try JSONDecoder().decode(WidgetTheme.self, from: Data(
            #"{"borderWidth":99,"cornerRadius":-3,"tintOpacity":5,"borderColor":"nonsense"}"#.utf8))
        #expect(theme.borderWidth == 6)
        #expect(theme.cornerRadius == 0)
        #expect(theme.tintOpacity == 0.8)
        #expect(theme.borderColor == .white)
        #expect(try JSONDecoder().decode(WidgetTheme.self, from: Data("{}".utf8)) == WidgetTheme())
    }

    @Test func themeRoundTripsAndOldSettingsStillLoad() throws {
        var settings = DeskSettings()
        settings.theme = WidgetTheme.presets[2].theme
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(DeskSettings.self, from: data) == settings)
        let old = try JSONDecoder().decode(DeskSettings.self, from: Data(#"{"schemaVersion":1}"#.utf8))
        #expect(old.theme == WidgetTheme())
    }

    @Test func presetsAreValidAndUniquelyNamed() {
        #expect(Set(WidgetTheme.presets.map(\.name)).count == WidgetTheme.presets.count)
        #expect(WidgetTheme.presets.first?.theme == WidgetTheme())
    }
}
