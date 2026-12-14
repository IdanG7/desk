import AppKit
import DeskCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let options: LaunchOptions
    private var engine: DesktopEngine?
    private var statusItem: StatusItemController?
    private var signalSources: [DispatchSourceSignal] = []

    init(options: LaunchOptions) {
        self.options = options
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !anotherInstanceIsRunning() else {
            Log.lifecycle.notice("another desk instance is already running; exiting")
            NSApp.terminate(nil)
            return
        }

        // A bare SwiftPM executable starts as `.prohibited`. `.accessory` = no Dock icon,
        // not in Cmd-Tab, but windows can become key and the app can be activated by a click.
        NSApp.setActivationPolicy(.accessory)
        NSApp.mainMenu = MainMenu.make()
        installSignalHandlers()

        let engine = DesktopEngine(nonactivatingPanels: options.nonactivatingPanels)
        self.engine = engine
        engine.start()
        engine.installProbePanel()

        statusItem = StatusItemController(engine: engine)
        Log.lifecycle.notice("desk launched")

        if let url = options.diagnosticsFile {
            scheduleDiagnostics(to: url)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        engine?.stop()
        Log.lifecycle.notice("desk terminating")
    }

    // MARK: - Private

    private func anotherInstanceIsRunning() -> Bool {
        guard let identifier = Bundle.main.bundleIdentifier else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .contains { $0.processIdentifier != me && !$0.isTerminated }
    }

    /// SIGTERM / SIGINT terminate through the normal AppKit path so that state is
    /// persisted and child processes are cleaned up. This is also the scripted escape hatch.
    private func installSignalHandlers() {
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated { NSApp.terminate(nil) }
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private func scheduleDiagnostics(to url: URL) {
        let exitAfter = options.exitAfterDiagnostics
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, let engine = self.engine else { return }
            do {
                let data = try JSONSerialization.data(
                    withJSONObject: engine.diagnosticsSnapshot(),
                    options: [.prettyPrinted, .sortedKeys])
                try data.write(to: url, options: .atomic)
            } catch {
                Log.lifecycle.error("failed to write diagnostics: \(error.localizedDescription, privacy: .public)")
            }
            if exitAfter { NSApp.terminate(nil) }
        }
    }
}
