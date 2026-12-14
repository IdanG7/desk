import AppKit
import SwiftTerm

/// Commands the Shell menu sends down the responder chain to the focused terminal.
enum TerminalCommand {
    case newTab, closeTab, nextTab, previousTab, biggerText, smallerText, defaultTextSize
}

/// SwiftTerm's local-process terminal with desk's menu commands and first-click handling.
final class DeskTerminalView: LocalProcessTerminalView {
    var onCommand: ((TerminalCommand) -> Void)?

    /// Deliver the click that focuses desk to the terminal as well.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// SwiftTerm's validation rejects every action it does not know, which would
    /// disable the whole Shell menu (and its key equivalents).
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(deskNewTab(_:)), #selector(deskCloseTab(_:)),
             #selector(deskNextTab(_:)), #selector(deskPreviousTab(_:)),
             #selector(deskBiggerText(_:)), #selector(deskSmallerText(_:)),
             #selector(deskDefaultTextSize(_:)):
            return true
        default:
            return super.validateUserInterfaceItem(item)
        }
    }

    @objc func deskNewTab(_ sender: Any?) { onCommand?(.newTab) }
    @objc func deskCloseTab(_ sender: Any?) { onCommand?(.closeTab) }
    @objc func deskNextTab(_ sender: Any?) { onCommand?(.nextTab) }
    @objc func deskPreviousTab(_ sender: Any?) { onCommand?(.previousTab) }
    @objc func deskBiggerText(_ sender: Any?) { onCommand?(.biggerText) }
    @objc func deskSmallerText(_ sender: Any?) { onCommand?(.smallerText) }
    @objc func deskDefaultTextSize(_ sender: Any?) { onCommand?(.defaultTextSize) }
}
