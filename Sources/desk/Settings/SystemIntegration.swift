import AppKit
import DeskCore
import ServiceManagement

/// Launch-at-login through `SMAppService` (the supported API since macOS 13).
/// desk only asks the system to add or remove itself; the user can also manage it in
/// System Settings › General › Login Items.
@MainActor
enum LoginItem {
    enum State: Equatable {
        case enabled
        case disabled
        case requiresApproval
        case unavailable(String)
    }

    static var state: State {
        // Registration is tied to the bundle; a bare executable cannot be a login item.
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            return .unavailable("Run desk from its app bundle to use this.")
        }
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notRegistered, .notFound: return .disabled
        @unknown default: return .disabled
        }
    }

    /// Returns an error message on failure, nil on success.
    static func setEnabled(_ enabled: Bool) -> String? {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            Log.lifecycle.error("login item change failed: \(error.localizedDescription, privacy: .public)")
            return error.localizedDescription
        }
    }
}

/// Read-only view of the macOS desktop options that affect how desk looks.
///
/// desk deliberately does not write these. The supported way to change them is
/// System Settings › Desktop & Dock, which `openDesktopSettings()` opens. The
/// underlying preference keys are undocumented, so their values are shown as
/// "reported" and may be absent.
@MainActor
enum DesktopIntegration {
    struct Snapshot: Equatable {
        /// nil when the preference has never been written (system default applies).
        var desktopIconsHidden: Bool?
        var desktopWidgetsHidden: Bool?
        var clickWallpaperRevealsDesktop: Bool?
    }

    static func snapshot() -> Snapshot {
        let defaults = UserDefaults(suiteName: "com.apple.WindowManager")
        func bool(_ key: String) -> Bool? { defaults?.object(forKey: key) as? Bool }
        return Snapshot(desktopIconsHidden: bool("StandardHideDesktopIcons"),
                        desktopWidgetsHidden: bool("StandardHideWidgets"),
                        clickWallpaperRevealsDesktop: bool("EnableStandardClickToShowDesktop"))
    }

    static func openDesktopSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }

    static func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
