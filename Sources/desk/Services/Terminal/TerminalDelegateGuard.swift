import Foundation
import SwiftTerm

/// Sits between a terminal view and SwiftTerm's default delegate behaviour to refuse
/// clipboard access requested by the program running in the terminal.
///
/// `LocalProcessTerminalView` is its own `terminalDelegate` and answers OSC 52 with the
/// system pasteboard: any program — including one on a remote host in an SSH tab — could
/// read the Mac clipboard without a prompt (`ESC ] 52 ; c ; ? BEL`) or replace it. Those
/// methods are not overridable, so this object becomes the delegate, forwards everything
/// else to the view unchanged, and denies both directions. ⌘C / ⌘V are unaffected: they
/// are user actions handled by the view itself, not by this delegate path.
@MainActor
final class TerminalDelegateGuard: TerminalViewDelegate {
    private weak var view: LocalProcessTerminalView?
    private var target: TerminalViewDelegate? { view }

    init(view: LocalProcessTerminalView) {
        self.view = view
    }

    // MARK: Denied

    func clipboardCopy(source: TerminalView, content: Data) {}
    func clipboardRead(source: TerminalView) -> Data? { nil }

    // MARK: Forwarded unchanged

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        target?.sizeChanged(source: source, newCols: newCols, newRows: newRows)
    }

    func setTerminalTitle(source: TerminalView, title: String) {
        target?.setTerminalTitle(source: source, title: title)
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        target?.hostCurrentDirectoryUpdate(source: source, directory: directory)
    }

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        target?.send(source: source, data: data)
    }

    func scrolled(source: TerminalView, position: Double) {
        target?.scrolled(source: source, position: position)
    }

    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        target?.requestOpenLink(source: source, request: request)
    }

    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        // Deprecated in SwiftTerm in favour of the request-based variant above, which
        // is the one the view calls; required by the protocol, intentionally inert.
    }

    func bell(source: TerminalView) {
        target?.bell(source: source)
    }

    func bell(source: TerminalView, style: BellStyle) {
        target?.bell(source: source, style: style)
    }

    // The kitty clipboard protocol is the same capability by another route: denied too.

    func kittyClipboardCapabilities(source: TerminalView) -> KittyClipboardCapabilities {
        KittyClipboardCapabilities(rawValue: 0)
    }

    func kittyClipboardAvailableMimeTypes(source: TerminalView, location: KittyClipboardLocation) -> [String]? {
        nil
    }

    func kittyClipboardRead(source: TerminalView, location: KittyClipboardLocation,
                            mimeType: String) -> KittyClipboardReadResult? {
        nil
    }

    func kittyClipboardWrite(source: TerminalView, location: KittyClipboardLocation,
                             content: KittyClipboardWriteContent) -> KittyClipboardWriteResult {
        .denied
    }

    func kittyClipboardRequestPermission(source: TerminalView,
                                         request: KittyClipboardPermissionRequest) -> KittyClipboardPermissionResult {
        .deny
    }

    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {
        target?.iTermContent(source: source, content: content)
    }

    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {
        target?.rangeChanged(source: source, startY: startY, endY: endY)
    }

    func programStatusChanged(source: TerminalView, records: [TerminalProgramStatus]) {
        target?.programStatusChanged(source: source, records: records)
    }

    func selectionFinished(source: TerminalView) {
        target?.selectionFinished(source: source)
    }

    func progressReport(source: TerminalView, report: Terminal.ProgressReport) {
        target?.progressReport(source: source, report: report)
    }

    func notification(source: TerminalView, title: String, body: String) {
        target?.notification(source: source, title: title, body: body)
    }
}
