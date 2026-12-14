import DeskCore
import Foundation
import Observation

/// Loads, publishes and persists `DeskSettings`.
@MainActor @Observable
final class SettingsStore {
    @ObservationIgnored private let paths: AppPaths
    /// Observers that need to react to a change (e.g. re-registering the hotkey).
    @ObservationIgnored var onChange: ((DeskSettings) -> Void)?

    var settings: DeskSettings {
        didSet {
            guard settings != oldValue else { return }
            save()
            onChange?(settings)
        }
    }

    init(paths: AppPaths) {
        self.paths = paths
        let (loaded, outcome) = JSONStore.load(DeskSettings.self, from: paths.settings,
                                               backups: paths.backups, default: DeskSettings())
        settings = loaded
        if case .recovered(let backup, let reason) = outcome {
            Log.config.error("settings unusable (\(reason, privacy: .public)); preserved at \(backup?.path ?? "nowhere", privacy: .public)")
        }
    }

    private func save() {
        do {
            try JSONStore.save(settings, to: paths.settings)
        } catch {
            Log.persistence.error("failed to save settings: \(error.localizedDescription, privacy: .public)")
        }
    }
}
