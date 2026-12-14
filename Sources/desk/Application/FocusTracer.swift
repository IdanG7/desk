import AppKit

/// Diagnostic (`--trace-focus <file>`): appends activation, key-window and
/// Command-key events to a file so focus problems can be diagnosed without a debugger.
@MainActor
final class FocusTracer {
    private let handle: FileHandle
    private var tokens: [Any] = []

    init?(url: URL) {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: url) else { return nil }
        self.handle = handle
        let center = NotificationCenter.default
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                     NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let name = note.name.rawValue
                MainActor.assumeIsolated { self?.write(name) }
            })
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown], handler: { [weak self] event in
            if event.type == .leftMouseDown {
                self?.write("mouseDown window=\(event.window.map { String(describing: type(of: $0)) } ?? "nil")")
            } else if event.modifierFlags.contains(.command) {
                self?.write("cmd-key '\(event.charactersIgnoringModifiers ?? "")'")
            }
            return event
        }) { tokens.append(monitor) }
        write("tracer started")
    }

    private func write(_ what: String) {
        let key = NSApp.keyWindow
        let responder = key?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        let line = "\(Date().timeIntervalSince1970) \(what) | active=\(NSApp.isActive) "
            + "key=\(key.map { String(describing: type(of: $0)) } ?? "nil") firstResponder=\(responder)\n"
        handle.write(Data(line.utf8))
    }
}
