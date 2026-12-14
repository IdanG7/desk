import AppKit
import DeskCore
import SwiftUI

/// Settings rows for the command palette's global shortcut.
struct PaletteSettingsSection: View {
    let store: SettingsStore
    /// Applies the current settings to the live hotkey registration.
    /// Returns false when the system refused the combination.
    let apply: () -> Bool
    let showPalette: () -> Void

    @State private var recording = false
    @State private var message: String?
    @State private var monitor: Any?
    @State private var resignObserver: NSObjectProtocol?

    private var combination: HotKeyCombination { store.settings.paletteHotKey }

    var body: some View {
        @Bindable var store = store
        Toggle("Global shortcut", isOn: Binding(
            get: { store.settings.paletteShortcutEnabled },
            set: { enabled in
                store.settings.paletteShortcutEnabled = enabled
                report(apply())
            }))
        LabeledContent("Shortcut") {
            HStack(spacing: 8) {
                Button(recording ? "Type a shortcut…" : combination.displayString) { toggleRecording() }
                    .frame(minWidth: 120)
                Button("Default") { set(.defaultPalette) }
                    .disabled(combination == .defaultPalette)
            }
        }
        .disabled(!store.settings.paletteShortcutEnabled)
        if let message {
            Text(message).font(.caption).foregroundStyle(.orange)
        }
        Text("Uses the system hot-key service; no Accessibility or Input Monitoring permission is involved. The palette is also in desk's menu bar menu.")
            .font(.caption).foregroundStyle(.secondary)
        Button("Open Command Palette") { showPalette() }
            .onDisappear(perform: stopRecording)
    }

    private func toggleRecording() {
        if recording { stopRecording(); return }
        recording = true
        message = nil
        // Only keys typed into the settings window are candidates; without this the
        // monitor would swallow typing in terminals and scratchpads while recording.
        let settingsWindow = NSApp.keyWindow
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: settingsWindow, queue: .main
        ) { _ in MainActor.assumeIsolated { stopRecording() } }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === settingsWindow else { return event }
            // Escape cancels; anything else is taken as the new shortcut.
            if event.keyCode == 0x35, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
                stopRecording()
                return nil
            }
            let candidate = HotKeyCombination(keyCode: UInt32(event.keyCode),
                                              modifiers: Self.carbonModifiers(event.modifierFlags))
            guard candidate.isValid else {
                message = "Include ⌘, ⌥ or ⌃ in the shortcut."
                return nil
            }
            stopRecording()
            set(candidate)
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        recording = false
    }

    private func set(_ candidate: HotKeyCombination) {
        let previous = combination
        store.settings.paletteHotKey = candidate
        if apply() {
            message = nil
        } else {
            // Keep what works: the registration falls back to the previous shortcut.
            store.settings.paletteHotKey = previous
            _ = apply()
            message = "\(candidate.displayString) is not available (another app or the system uses it)."
        }
    }

    private func report(_ success: Bool) {
        message = success ? nil : "\(combination.displayString) could not be registered."
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= HotKeyCombination.command }
        if flags.contains(.shift) { result |= HotKeyCombination.shift }
        if flags.contains(.option) { result |= HotKeyCombination.option }
        if flags.contains(.control) { result |= HotKeyCombination.control }
        return result
    }
}

extension DeskSettings {
    /// The palette shortcut, falling back to the default when unset or invalid.
    var paletteHotKey: HotKeyCombination {
        get {
            guard let paletteKeyCode, let paletteModifiers else { return .defaultPalette }
            let stored = HotKeyCombination(keyCode: paletteKeyCode, modifiers: paletteModifiers)
            return stored.isValid ? stored : .defaultPalette
        }
        set {
            paletteKeyCode = newValue.keyCode
            paletteModifiers = newValue.modifiers
        }
    }
}
