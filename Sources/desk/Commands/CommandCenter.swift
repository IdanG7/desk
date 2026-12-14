import AppKit
import DeskCore
import Foundation

/// What the palette should do about app activation after a command ran.
enum CommandActivation {
    /// The command shows nothing of its own (e.g. adds a widget): return focus to the
    /// application that was frontmost before the palette opened.
    case restorePreviousApp
    /// The command brings something forward itself (an app, a terminal, a window).
    case handledByCommand
}

/// A palette command together with how to perform it.
struct CommandEntry {
    var item: CommandItem
    /// File whose Finder icon represents the command (e.g. an application bundle).
    var iconURL: URL?
    var activation: CommandActivation
    var handler: @MainActor () -> Void

    init(_ item: CommandItem, iconURL: URL? = nil, activation: CommandActivation = .restorePreviousApp,
         handler: @escaping @MainActor () -> Void) {
        self.item = item
        self.iconURL = iconURL
        self.activation = activation
        self.handler = handler
    }
}

/// The registry behind the command palette.
///
/// Commands come from *providers*: closures evaluated each time the palette opens (and
/// after the application list refreshes), so they always reflect current state.
///
/// Adding commands from another module:
/// ```swift
/// services.commands.addProvider(id: "devices") { [weak store] in
///     (store?.devices ?? []).map { device in
///         CommandEntry(CommandItem(id: "device:\(device.id)", title: "Connect to \(device.name)",
///                                  subtitle: device.address, keywords: ["ssh"], category: .device,
///                                  symbolName: "network"),
///                      activation: .handledByCommand) { store?.connect(device) }
///     }
/// }
/// ```
/// Ids must be stable and unique across providers (prefix them, e.g. "device:"); on a
/// duplicate the first provider registered wins. An item whose `kind` is `.shellCommand`
/// is only ever performed after the user confirms the exact command line.
@MainActor
final class CommandCenter {
    typealias Provider = @MainActor () -> [CommandEntry]

    let applications: ApplicationCatalog
    /// Hides the desk layer. Installed by the app delegate; "Hide desk" is listed only when set.
    var hideDesk: (() -> Void)?

    private let paths: AppPaths
    private var providers: [(id: String, provider: Provider)] = []
    private var snapshot: [String: CommandEntry] = [:]
    private var recentsStore: RecentCommands?
    private lazy var palette = CommandPaletteController(center: self)

    init(paths: AppPaths, applications: ApplicationCatalog) {
        self.paths = paths
        self.applications = applications
    }

    // MARK: - Providers

    /// Registers (or replaces, when `id` is already registered) a command provider.
    func addProvider(id: String, _ provider: @escaping Provider) {
        if let index = providers.firstIndex(where: { $0.id == id }) {
            providers[index].provider = provider
        } else {
            providers.append((id, provider))
        }
    }

    func removeProvider(id: String) {
        providers.removeAll { $0.id == id }
    }

    /// Every current entry, de-duplicated by id. Also refreshes the lookup used by `perform`.
    func entries() -> [CommandEntry] {
        var seen = Set<String>()
        var result: [CommandEntry] = []
        for (providerID, provider) in providers {
            for entry in provider() {
                guard seen.insert(entry.item.id).inserted else {
                    Log.commands.notice("duplicate command id \(entry.item.id, privacy: .public) from \(providerID, privacy: .public)")
                    continue
                }
                result.append(entry)
            }
        }
        snapshot = Dictionary(uniqueKeysWithValues: result.map { ($0.item.id, $0) })
        return result
    }

    func items() -> [CommandItem] { entries().map(\.item) }

    func entry(id: String) -> CommandEntry? {
        if let entry = snapshot[id] { return entry }
        _ = entries()
        return snapshot[id]
    }

    /// Performs a command. Shell commands require confirmation first.
    /// Returns false when the id is unknown or the user declined.
    @discardableResult
    func perform(id: String) -> Bool {
        guard let entry = entry(id: id) else {
            Log.commands.notice("unknown command \(id, privacy: .public)")
            return false
        }
        if case .shellCommand(let commandLine) = entry.item.kind, !confirmShellCommand(entry.item, commandLine: commandLine) {
            return false
        }
        recordRecent(id)
        entry.handler()
        return true
    }

    private func confirmShellCommand(_ item: CommandItem, commandLine: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Run “\(item.title)”?"
        alert.informativeText = "This runs the following command:\n\n\(commandLine)"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Run")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: - Recents

    var recentIDs: [String] { loadRecents().ids }

    private var recentsURL: URL { paths.root.appendingPathComponent("recent-commands.json") }

    private func loadRecents() -> RecentCommands {
        if let recentsStore { return recentsStore }
        let (loaded, outcome) = JSONStore.load(RecentCommands.self, from: recentsURL, backups: paths.backups,
                                               default: RecentCommands())
        if case .recovered(_, let reason) = outcome {
            Log.persistence.error("recent commands unusable (\(reason, privacy: .public)); starting empty")
        }
        recentsStore = loaded
        return loaded
    }

    private func recordRecent(_ id: String) {
        var recents = loadRecents()
        recents.record(id)
        recentsStore = recents
        do {
            try JSONStore.save(recents, to: recentsURL)
        } catch {
            Log.persistence.error("failed to save recent commands: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Palette and hotkey

    /// Registers the global shortcut. Returns false if it could not be registered
    /// (typically: another application already owns the combination).
    @discardableResult
    func start(hotKey: HotKeyCombination = .defaultPalette) -> Bool {
        palette.start(hotKey: hotKey)
    }

    /// Switches to a new shortcut. On failure the previous one stays active and false is returned.
    @discardableResult
    func updateHotKey(_ hotKey: HotKeyCombination) -> Bool {
        palette.updateHotKey(hotKey)
    }

    var hotKey: HotKeyCombination? { palette.hotKey }

    func toggle() { palette.toggle() }
    func showPalette() { palette.show() }

    /// Unregisters the shortcut and closes the palette. Safe to call more than once.
    func stop() { palette.stop() }
}
