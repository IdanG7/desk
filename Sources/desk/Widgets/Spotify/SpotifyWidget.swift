import AppKit
import DeskCore
import Observation
import SwiftUI

@MainActor
@Observable
final class SpotifyModel {
    enum Status: Equatable {
        case notRunning
        case idle                 // running, nothing loaded
        case denied               // macOS Automation permission refused
        case track(SpotifyPlayback)
    }
    var status: Status = .notRunning
    var artwork: NSImage?
}

/// Now-playing and transport controls for the Spotify desktop app.
///
/// Talks only to the local app, through `/usr/bin/osascript` with constant scripts
/// (macOS asks once for permission to control Spotify). Updates arrive from the app's
/// own playback notification, so nothing polls. Never launches Spotify by itself.
@MainActor
final class SpotifyWidgetController: WidgetController {
    static let descriptor = WidgetDescriptor(
        typeID: "spotify",
        displayName: "Spotify",
        summary: "Now playing and controls for the Spotify app",
        symbolName: "music.note",
        defaultSize: CGSize(width: 320, height: 110),
        minimumSize: CGSize(width: 220, height: 90),
        make: { _ in SpotifyWidgetController() })

    private let model = SpotifyModel()
    private var observers: [NSObjectProtocol] = []
    private var artworkURL: URL?
    private var artworkTask: Task<Void, Never>?
    private var running = false
    private(set) lazy var contentView: NSView = FirstMouseHostingView.fixed(SpotifyView(
        model: model,
        send: { [weak self] in self?.send($0) },
        open: { [weak self] in self?.openSpotify() }))

    func start() {
        guard !running else { return }
        running = true
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } })
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == SpotifyPlayback.bundleIdentifier else { return }
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        refresh()
    }

    func stop() {
        running = false
        DistributedNotificationCenter.default().removeObserver(observers.first as Any)
        observers.dropFirst().forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers.removeAll()
        artworkTask?.cancel()
    }

    private var isSpotifyRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: SpotifyPlayback.bundleIdentifier).isEmpty
    }

    private func refresh() {
        guard running else { return }
        guard isSpotifyRunning else {
            model.status = .notRunning
            return
        }
        Task { [weak self] in
            let result = await Self.runAppleScript(SpotifyPlayback.queryScript)
            self?.apply(result)
        }
    }

    private func apply(_ result: (status: Int32, output: String, error: String)) {
        guard running else { return }
        if result.status != 0 {
            // -1743: the user declined "desk wants to control Spotify".
            model.status = result.error.contains("-1743") ? .denied : (isSpotifyRunning ? .idle : .notRunning)
            return
        }
        guard let playback = SpotifyPlayback.parse(result.output) else {
            model.status = .idle
            return
        }
        model.status = .track(playback)
        loadArtwork(playback.artworkURL)
    }

    private func loadArtwork(_ url: URL?) {
        guard url != artworkURL else { return }
        artworkURL = url
        artworkTask?.cancel()
        guard let url else {
            model.artwork = nil
            return
        }
        artworkTask = Task { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url), !Task.isCancelled,
                  data.count < 5_000_000, let image = NSImage(data: data) else { return }
            self?.model.artwork = image
        }
    }

    private func send(_ command: SpotifyPlayback.Command) {
        guard isSpotifyRunning else { return }
        Task { [weak self] in
            _ = await Self.runAppleScript(command.script)
            self?.refresh()
        }
    }

    private func openSpotify() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: SpotifyPlayback.bundleIdentifier) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Runs a constant script with osascript, off the main thread.
    nonisolated private static func runAppleScript(_ script: String) async -> (status: Int32, output: String, error: String) {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            let out = Pipe(), err = Pipe()
            process.standardOutput = out
            process.standardError = err
            process.standardInput = FileHandle.nullDevice
            process.terminationHandler = { finished in
                let output = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let error = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                continuation.resume(returning: (finished.terminationStatus, output, error))
            }
            do { try process.run() } catch { continuation.resume(returning: (-1, "", "\(error)")) }
        }
    }
}

private struct SpotifyView: View {
    let model: SpotifyModel
    let send: (SpotifyPlayback.Command) -> Void
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            artwork
            switch model.status {
            case .track(let playback):
                VStack(alignment: .leading, spacing: 3) {
                    Text(playback.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(playback.artist).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 2)
                    controls(isPlaying: playback.isPlaying)
                }
            case .idle:
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nothing playing").font(.system(size: 12)).foregroundStyle(.secondary)
                    controls(isPlaying: false)
                }
            case .notRunning:
                VStack(alignment: .leading, spacing: 6) {
                    Text("Spotify isn’t running").font(.system(size: 12)).foregroundStyle(.secondary)
                    Button("Open Spotify", action: open).controlSize(.small)
                }
            case .denied:
                Text("desk isn’t allowed to control Spotify. Allow it in System Settings › Privacy & Security › Automation.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var artwork: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            Group {
                if let image = model.artwork, case .track = model.status {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Color.white.opacity(0.08)
                        Image(systemName: "music.note").font(.system(size: side * 0.35)).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func controls(isPlaying: Bool) -> some View {
        HStack(spacing: 18) {
            button("backward.fill", "Previous", .previous)
            button(isPlaying ? "pause.fill" : "play.fill", isPlaying ? "Pause" : "Play", .playPause, size: 18)
            button("forward.fill", "Next", .next)
        }
    }

    private func button(_ symbol: String, _ label: String, _ command: SpotifyPlayback.Command, size: CGFloat = 13) -> some View {
        Button { send(command) } label: {
            Image(systemName: symbol).font(.system(size: size)).frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
