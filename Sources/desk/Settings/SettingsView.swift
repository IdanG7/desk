import AppKit
import DeskCore
import SwiftUI

/// The settings window. Widget-specific settings live on each widget (edit mode › gear).
struct SettingsView: View {
    let store: SettingsStore
    let dataDirectory: URL
    /// Supplied by the command palette module: shortcut recorder and status.
    let paletteSection: AnyView?

    @State private var loginState = LoginItem.state
    @State private var loginError: String?
    @State private var desktop = DesktopIntegration.snapshot()

    var body: some View {
        @Bindable var store = store
        Form {
            Section("General") {
                Toggle("Launch desk at login", isOn: Binding(
                    get: { loginState == .enabled },
                    set: { enabled in
                        loginError = LoginItem.setEnabled(enabled)
                        loginState = LoginItem.state
                    }))
                    .disabled(isLoginUnavailable)
                if let message = loginMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Keep the current app active when clicking a widget", isOn: $store.settings.nonactivatingPanels)
                Text("Off (default): clicking a widget makes desk the active app, like clicking the Finder desktop. On: widgets take keyboard focus while the other app stays frontmost. Takes effect the next time desk starts.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Appearance") {
                AppearanceSection(theme: $store.settings.theme)
            }

            if let paletteSection {
                Section("Command Palette") { paletteSection }
            }

            Section("macOS Desktop") {
                LabeledContent("Desktop icons", value: describe(hidden: desktop.desktopIconsHidden))
                LabeledContent("Apple desktop widgets", value: describe(hidden: desktop.desktopWidgetsHidden))
                LabeledContent("Click wallpaper to reveal desktop",
                               value: desktop.clickWallpaperRevealsDesktop.map { $0 ? "On" : "Off" } ?? "System default")
                Text("desk does not change these. Use System Settings › Desktop & Dock: set “Show Items › On Desktop” off to hide Finder's icons, and “Show Widgets › On Desktop” off to hide Apple's widgets. Your files are not moved or deleted.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Open Desktop & Dock Settings…") { DesktopIntegration.openDesktopSettings() }
                    Button("Refresh") { desktop = DesktopIntegration.snapshot() }
                }
            }

            Section("Data") {
                LabeledContent("Location") {
                    Text(dataDirectory.path).font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled).lineLimit(2)
                }
                Button("Show in Finder") {
                    try? FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([dataDirectory])
                }
                Text("Layouts, devices, settings and scratchpad text. No passwords or keys are stored.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development build")
            }
        }
        .formStyle(.grouped)
        .onAppear {
            loginState = LoginItem.state
            desktop = DesktopIntegration.snapshot()
        }
    }

    private var isLoginUnavailable: Bool {
        if case .unavailable = loginState { return true }
        return false
    }

    private var loginMessage: String? {
        if let loginError { return "Could not change the login item: \(loginError)" }
        switch loginState {
        case .requiresApproval: return "Waiting for approval in System Settings › General › Login Items."
        case .unavailable(let reason): return reason
        case .enabled, .disabled: return nil
        }
    }

    private func describe(hidden: Bool?) -> String {
        switch hidden {
        case true?: "Hidden"
        case false?: "Shown"
        case nil: "System default"
        }
    }
}

/// Look of every widget's frame. Changes apply immediately.
private struct AppearanceSection: View {
    @Binding var theme: WidgetTheme

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(WidgetTheme.presets) { preset in
                    Button { theme = preset.theme } label: { swatch(preset) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
        ColorPicker("Border colour", selection: color(\.borderColor), supportsOpacity: false)
        slider("Border width", value: $theme.borderWidth, in: WidgetTheme.borderWidthRange, step: 0.5,
               label: theme.borderWidth == 0 ? "None" : String(format: "%.1f pt", theme.borderWidth))
        slider("Border opacity", value: $theme.borderOpacity, in: 0...1, step: 0.05,
               label: "\(Int((theme.borderOpacity * 100).rounded()))%")
        slider("Corner radius", value: $theme.cornerRadius, in: WidgetTheme.cornerRadiusRange, step: 1,
               label: "\(Int(theme.cornerRadius)) pt")
        ColorPicker("Tint colour", selection: color(\.tintColor), supportsOpacity: false)
        slider("Tint strength", value: $theme.tintOpacity, in: WidgetTheme.tintOpacityRange, step: 0.05,
               label: "\(Int((theme.tintOpacity * 100).rounded()))%")
        Text("Applies to every widget. Each widget's own background opacity is under its gear in Edit Layout (⌘E).")
            .font(.caption).foregroundStyle(.secondary)
    }

    private func swatch(_ preset: WidgetTheme.Preset) -> some View {
        let t = preset.theme
        let shape = RoundedRectangle(cornerRadius: CGFloat(t.cornerRadius) * 0.6)
        return VStack(spacing: 4) {
            shape.fill(Color(nsColor: NSColor(t.tintColor, alpha: max(t.tintOpacity, 0.12))))
                .overlay(shape.strokeBorder(Color(nsColor: NSColor(t.borderColor, alpha: t.borderOpacity)),
                                            lineWidth: CGFloat(t.borderWidth)))
                .frame(width: 58, height: 38)
                .overlay(shape.strokeBorder(Color.accentColor, lineWidth: theme == t ? 2 : 0).padding(-3))
            Text(preset.name).font(.caption2)
        }
        .padding(3)
    }

    private func slider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double,
                        label: String) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: range, step: step).frame(width: 180)
                Text(label).font(.caption).monospacedDigit().frame(width: 46, alignment: .trailing)
            }
        }
    }

    private func color(_ keyPath: WritableKeyPath<WidgetTheme, HexColor>) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: NSColor(theme[keyPath: keyPath])) },
            set: { new in
                guard let rgb = NSColor(new).usingColorSpace(.sRGB) else { return }
                theme[keyPath: keyPath] = HexColor(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
            })
    }
}
