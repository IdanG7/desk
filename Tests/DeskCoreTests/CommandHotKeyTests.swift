import Carbon.HIToolbox
import Foundation
import Testing
@testable import DeskCore

@Suite struct CommandHotKeyTests {
    @Test func mirroredConstantsMatchCarbon() {
        #expect(HotKeyCombination.command == UInt32(cmdKey))
        #expect(HotKeyCombination.shift == UInt32(shiftKey))
        #expect(HotKeyCombination.option == UInt32(optionKey))
        #expect(HotKeyCombination.control == UInt32(controlKey))
        #expect(HotKeyCombination.spaceKeyCode == UInt32(kVK_Space))
    }

    @Test func keyNamesMatchCarbonKeyCodes() {
        let expected: [(Int, String)] = [
            (kVK_ANSI_A, "A"), (kVK_ANSI_K, "K"), (kVK_ANSI_Z, "Z"), (kVK_ANSI_5, "5"),
            (kVK_Return, "↩"), (kVK_Escape, "⎋"), (kVK_F1, "F1"), (kVK_F12, "F12"),
            (kVK_UpArrow, "↑"), (kVK_ANSI_Slash, "/"),
        ]
        for (code, name) in expected {
            #expect(HotKeyCombination.keyName(for: UInt32(code)) == name)
        }
    }

    @Test func defaultIsControlOptionSpace() {
        #expect(HotKeyCombination.defaultPalette.displayString == "⌃⌥Space")
        #expect(HotKeyCombination.defaultPalette.isValid)
    }

    @Test func displayUsesAppleModifierOrder() {
        let all = HotKeyCombination(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(cmdKey | shiftKey | optionKey | controlKey))
        #expect(all.displayString == "⌃⌥⇧⌘K")
        #expect(HotKeyCombination(keyCode: 0xFF, modifiers: UInt32(cmdKey)).displayString == "⌘Key 255")
    }

    @Test func validity() {
        #expect(!HotKeyCombination(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(shiftKey)).isValid)
        #expect(!HotKeyCombination(keyCode: UInt32(kVK_ANSI_A), modifiers: 0).isValid)
        #expect(HotKeyCombination(keyCode: UInt32(kVK_F5), modifiers: 0).isValid)
        #expect(!HotKeyCombination(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(cmdKey) | 1).isValid)
    }

    @Test func roundTrips() throws {
        let combo = HotKeyCombination.defaultPalette
        let data = try JSONEncoder().encode(combo)
        #expect(try JSONDecoder().decode(HotKeyCombination.self, from: data) == combo)
    }
}
