import AppKit
import DeskCore
import Foundation
import Observation

/// Owns the device list, reachability checking and SSH launching.
///
/// Reachability runs only while at least one devices widget is on the desktop
/// (`acquire`/`release`), never while the Mac sleeps, and stops at shutdown. Scheduling
/// decisions are made by the pure `ReachabilityScheduler`; this class only supplies time,
/// performs the probes and reports results back.
@MainActor @Observable
final class DeviceService {
    private(set) var devices: [Device]
    private(set) var scheduler = ReachabilityScheduler()
    /// Devices with an SSH session launched from desk whose process is still running.
    private(set) var openSessions: Set<UUID> = []
    /// A short, transient message for the widget (e.g. why SSH could not start).
    private(set) var notice: String?
    private(set) var sshClientInstalled: Bool

    @ObservationIgnored private let paths: AppPaths
    @ObservationIgnored private var users = 0
    @ObservationIgnored private var isAsleep = false
    @ObservationIgnored private var shutdownRegistered = false
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var checks: [ReachabilityScheduler.Ticket: Task<Void, Never>] = [:]
    @ObservationIgnored private var aliasCache: [String: CachedResolution] = [:]
    @ObservationIgnored private var launched: [LaunchedSession] = []
    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var rng = SystemRandomNumberGenerator()

    private struct LaunchedSession {
        let deviceID: UUID
        weak var session: TerminalSession?
    }

    struct CachedResolution: Sendable {
        let resolution: SSHAliasResolution
        let resolvedAt: Date
        let stamp: [Date?]
    }

    /// Re-run `ssh -G` at most this often for an unchanged config.
    nonisolated static let aliasCacheLifetime: TimeInterval = 15 * 60

    init(paths: AppPaths) {
        self.paths = paths
        let (list, outcome) = JSONStore.load(DeviceList.self, from: paths.devices, backups: paths.backups,
                                             default: DeviceList.defaults)
        switch outcome {
        case .loaded, .missing: break
        case .recovered(let backup, _):
            Log.devices.error("devices.json was unusable; defaults loaded, original kept at \(backup?.lastPathComponent ?? "nowhere", privacy: .public)")
        }
        devices = list.validated().devices
        sshClientInstalled = FileManager.default.isExecutableFile(atPath: SSHCommand.executablePath)
        applyTargets()
        observeSleepAndWake()
        publishAliases()
    }

    // MARK: - Widget lifecycle

    /// Called from a devices widget's `start()`. The first user starts checking.
    func acquire(services: AppServices) {
        if !shutdownRegistered {
            shutdownRegistered = true
            services.onShutdown { [weak self] in self?.shutdown() }
        }
        users += 1
        if users == 1 { resume(delay: 0) }
    }

    /// Called from a devices widget's `stop()`. The last user stops all checking.
    func release() {
        guard users > 0 else { return }
        users -= 1
        if users == 0 { suspend() }
    }

    func shutdown() {
        users = 0
        suspend()
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        workspaceObservers.removeAll()
    }

    // MARK: - Status

    func presentation(for id: UUID) -> DeviceStatusPresentation {
        let entry = scheduler.entries[id]
        return DeviceStatusPresentation(state: entry?.state ?? .pending, isChecking: entry?.isChecking ?? false,
                                        hasOpenSession: openSessions.contains(id))
    }

    func lastChecked(_ id: UUID) -> Date? { scheduler.entries[id]?.lastChecked }

    /// Why SSH cannot be started for `device`, or nil if it can.
    func sshBlockedReason(for device: Device) -> String? {
        guard sshClientInstalled else { return "OpenSSH client not found at \(SSHCommand.executablePath)." }
        do throws(SSHCommandError) {
            _ = try SSHCommand.arguments(for: device)
            return nil
        } catch {
            return error.message
        }
    }

    /// "Check now" for one device or all of them. Rate-limited by the scheduler.
    func refresh(_ id: UUID? = nil) {
        guard users > 0, !isAsleep else { return }
        scheduler.requestRefresh(id, now: Date())
        runDueChecks()
    }

    // MARK: - Editing

    func device(_ id: UUID) -> Device? { devices.first { $0.id == id } }

    func save(_ device: Device) {
        notice = nil
        let device = device.normalized()
        if let index = devices.firstIndex(where: { $0.id == device.id }) {
            devices[index] = device
        } else {
            devices.append(device)
        }
        persist()
        applyTargets()
    }

    func delete(_ id: UUID) {
        devices.removeAll { $0.id == id }
        persist()
        applyTargets()
    }

    private func persist() {
        do {
            try JSONStore.save(DeviceList(devices: devices), to: paths.devices)
        } catch {
            Log.devices.error("could not save devices: \(error.localizedDescription, privacy: .public)")
            notice = "Couldn’t save devices."
        }
        publishAliases()
    }

    /// Where the user's ssh configuration lives. Nil in development runs that redirect
    /// the data directory, so tests and diagnostics never touch the real `~/.ssh`.
    private static var sshDirectory: URL? {
        let environment = ProcessInfo.processInfo.environment
        if let override = environment["DESK_SSH_DIR"], override.hasPrefix("/") {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        if let data = environment["DESK_DATA_DIR"], !data.isEmpty { return nil }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh", isDirectory: true)
    }

    /// Writes `~/.ssh/desk_hosts` from the device list and makes sure `~/.ssh/config`
    /// includes it (see `SSHHostAliases`). Does nothing until a device is configured.
    private func publishAliases() {
        guard let directory = Self.sshDirectory else { return }
        let fm = FileManager.default
        let hostsFile = directory.appendingPathComponent(SSHHostAliases.fileName)
        let hostsExisted = fm.fileExists(atPath: hostsFile.path)
        do {
            // A dotfiles-managed config is usually a symlink: edit what it points at.
            let config = directory.appendingPathComponent("config").resolvingSymlinksInPath()
            var existing = ""
            if fm.fileExists(atPath: config.path) {
                // An unreadable config is left alone rather than replaced.
                existing = try String(contentsOf: config, encoding: .utf8)
            }
            let entries = SSHHostAliases.entries(for: devices, reserved: SSHHostAliases.definedHosts(in: existing))
            guard !entries.isEmpty || hostsExisted else { return }

            try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            let rendered = SSHHostAliases.render(entries)
            if (try? String(contentsOf: hostsFile, encoding: .utf8)) != rendered {
                try Self.writePrivate(rendered, to: hostsFile, mode: 0o600)
            }
            guard let updated = SSHHostAliases.addingInclude(to: existing) else { return }
            // desk adds the include once, when it first creates desk_hosts. If that file
            // was already there and the line is gone, the user removed it: respect that.
            guard !hostsExisted else {
                Log.devices.notice("ssh config has no desk_hosts include; leaving it that way")
                return
            }
            let backup = directory.appendingPathComponent("config.before-desk")
            if !existing.isEmpty, !fm.fileExists(atPath: backup.path) {
                try Self.writePrivate(existing, to: backup, mode: 0o600)
            }
            let mode = (try? fm.attributesOfItem(atPath: config.path))?[.posixPermissions] as? Int ?? 0o600
            try Self.writePrivate(updated, to: config, mode: mode)
            Log.devices.notice("added the desk_hosts include to the ssh config")
        } catch {
            Log.devices.error("could not publish ssh aliases: \(error.localizedDescription, privacy: .public)")
            notice = "Couldn’t update SSH aliases."
        }
    }

    private static func writePrivate(_ text: String, to url: URL, mode: Int) throws {
        try Data(text.utf8).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }

    // MARK: - SSH

    /// Opens an interactive ssh session for the device in a terminal widget. ssh is run
    /// directly with an argument vector; no shell is involved on this Mac.
    func connect(_ id: UUID, services: AppServices) {
        guard let device = device(id) else { return }
        notice = nil
        sshClientInstalled = FileManager.default.isExecutableFile(atPath: SSHCommand.executablePath)
        guard sshClientInstalled else {
            notice = "OpenSSH client not found at \(SSHCommand.executablePath)."
            return
        }
        let arguments: [String]
        do throws(SSHCommandError) {
            arguments = try SSHCommand.arguments(for: device)
        } catch {
            notice = error.message
            return
        }
        let session = services.terminals.makeCommandSession(
            executable: SSHCommand.executablePath, arguments: arguments,
            kind: .ssh(deviceName: device.name), title: device.name, appearance: TerminalAppearance())
        guard services.openInTerminal(session) else {
            notice = "Couldn’t open a terminal for the SSH session."
            return
        }
        // Device ids are not user data; host and user name are never logged.
        Log.devices.info("ssh session opened for device \(id.uuidString, privacy: .public)")
        launched.append(LaunchedSession(deviceID: id, session: session))
        trackSessions()
    }

    /// Recomputes `openSessions` and re-arms observation of the tracked sessions' state.
    /// Event-driven via Observation: no polling.
    private func trackSessions() {
        launched.removeAll { $0.session?.isRunning != true }
        let open = Set(launched.map(\.deviceID))
        if open != openSessions { openSessions = open }
        guard !launched.isEmpty else { return }
        let sessions = launched.compactMap(\.session)
        withObservationTracking {
            for session in sessions { _ = session.state }
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackSessions() }
        }
    }

    // MARK: - Scheduling

    private func applyTargets() {
        let targets = devices.map { (id: $0.id, target: ReachabilityTarget(device: $0)) }
        scheduler.update(targets: targets, now: Date(), rng: &rng)
        cancelStaleChecks()
        runDueChecks()
    }

    private func resume(delay: TimeInterval) {
        guard users > 0, !isAsleep else { return }
        scheduler.activate(now: Date(), delay: delay, rng: &rng)
        runDueChecks()
    }

    private func suspend() {
        scheduler.deactivate()
        cancelStaleChecks()
        timer?.invalidate()
        timer = nil
    }

    private func cancelStaleChecks() {
        for (ticket, task) in checks where !scheduler.isCurrent(ticket) {
            task.cancel()
            checks[ticket] = nil
        }
    }

    private func runDueChecks() {
        for ticket in scheduler.takeDueChecks(now: Date()) {
            start(ticket)
        }
        armTimer()
    }

    private func armTimer() {
        timer?.invalidate()
        timer = nil
        guard let next = scheduler.nextWake() else { return }
        let interval = max(next.timeIntervalSinceNow, 0.05)
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.runDueChecks() }
        }
        // Coalescing-friendly: a check a few seconds late costs nothing.
        timer.tolerance = min(max(interval * 0.1, 0.5), 30)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func start(_ ticket: ReachabilityScheduler.Ticket) {
        let cached: CachedResolution? = if case .alias(let alias) = ticket.endpoint { aliasCache[alias] } else { nil }
        checks[ticket] = Task { [weak self] in
            let (outcome, resolved) = await Self.performCheck(ticket.endpoint, cached: cached)
            guard let outcome, !Task.isCancelled else { return }
            self?.finish(ticket, outcome: outcome, resolved: resolved)
        }
    }

    private func finish(_ ticket: ReachabilityScheduler.Ticket, outcome: ProbeOutcome, resolved: CachedResolution?) {
        checks[ticket] = nil
        if let resolved, case .alias(let alias) = ticket.endpoint { aliasCache[alias] = resolved }
        guard scheduler.complete(ticket, outcome: outcome, now: Date(), rng: &rng) else { return }
        // Device id and outcome category only; never the host name or user.
        Log.network.debug("reachability \(ticket.deviceID.uuidString, privacy: .public): \(Self.category(of: outcome), privacy: .public)")
        runDueChecks()
    }

    private static func category(of outcome: ProbeOutcome) -> String {
        switch outcome {
        case .reachable: "reachable"
        case .unreachable(let reason): "unreachable (\(reason.rawValue))"
        case .indeterminate: "indeterminate"
        case .failed: "failed"
        }
    }

    /// Resolves (for aliases) and probes. Runs off the main actor.
    /// Returns nil as outcome when cancelled; returns a fresh cache entry when it ran `ssh -G`.
    @concurrent
    nonisolated private static func performCheck(_ endpoint: ProbeEndpoint, cached: CachedResolution?)
        async -> (ProbeOutcome?, CachedResolution?) {
        switch endpoint {
        case .host(let host, let port):
            return (await TCPProbe.check(host: host, port: port), nil)

        case .alias(let alias):
            let stamp = SSHAliasResolver.configurationStamp()
            var fresh: CachedResolution?
            let resolution: SSHAliasResolution
            if let cached, cached.stamp == stamp, Date().timeIntervalSince(cached.resolvedAt) < aliasCacheLifetime {
                resolution = cached.resolution
            } else {
                switch await SSHAliasResolver.resolve(alias: alias) {
                case nil:
                    return (nil, nil)
                case .failure(.notInstalled):
                    return (.failed("OpenSSH client not found."), nil)
                case .failure(.timedOut):
                    return (.failed("Reading the SSH configuration timed out."), nil)
                case .failure:
                    return (.failed("ssh could not evaluate this alias; check ~/.ssh/config."), nil)
                case .success(let value):
                    resolution = value
                    fresh = CachedResolution(resolution: value, resolvedAt: Date(), stamp: stamp)
                }
            }
            switch resolution {
            case .indeterminate(let reason):
                return (.indeterminate(reason), fresh)
            case .direct(let host, let port):
                return (await TCPProbe.check(host: host, port: port), fresh)
            }
        }
    }

    // MARK: - Sleep and wake

    private func observeSleepAndWake() {
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil,
                                                     queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.willSleep() }
        })
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil,
                                                     queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didWake() }
        })
    }

    private func willSleep() {
        isAsleep = true
        suspend()
    }

    private func didWake() {
        isAsleep = false
        resume(delay: scheduler.policy.wakeDelay)
    }
}
