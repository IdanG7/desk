import DeskCore
import Foundation
import Synchronization

/// Resolves an ssh_config `Host` alias to the address ssh would connect to, by running
/// `/usr/bin/ssh -G -- <alias>`.
///
/// `ssh -G` prints the effective configuration and exits without connecting. Caveats,
/// all of which concern the user's *own* configuration (ssh evaluates the same config when
/// the user presses SSH):
/// - `Match exec "<command>"` directives run their command during evaluation;
/// - `CanonicalizeHostname yes` performs DNS lookups.
/// The process gets an argument vector (no shell), /dev/null as stdin and stderr, a hard
/// timeout, and its output is capped. Results are cached by the caller.
enum SSHAliasResolver {
    enum Failure: Error, Equatable {
        case notInstalled
        case launchFailed
        case timedOut
        case exitStatus(Int32)
        case unreadableOutput
    }

    static let timeout: Duration = .seconds(3)

    /// Nil if the calling task was cancelled.
    static func resolve(alias: String) async -> Result<SSHAliasResolution, Failure>? {
        guard DeviceValidator.aliasError(alias) == nil, !alias.isEmpty else { return .failure(.unreadableOutput) }
        guard FileManager.default.isExecutableFile(atPath: SSHCommand.executablePath) else {
            return .failure(.notInstalled)
        }
        return await AliasLookup(arguments: ["-G", "--", alias], timeout: timeout).run()
    }

    /// Modification dates of the ssh configuration files. A change invalidates cached
    /// resolutions. Only file metadata is read, never the contents.
    static func configurationStamp() -> [Date?] {
        let files = [NSHomeDirectory() + "/.ssh/config", "/etc/ssh/ssh_config"]
        return files.map { path in
            (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        }
    }
}

private final class AliasLookup: Sendable {
    private struct State {
        var continuation: CheckedContinuation<Result<SSHAliasResolution, SSHAliasResolver.Failure>?, Never>?
        var output = Data()
        var reachedEOF = false
        var exitStatus: Int32?
        var finished = false
    }

    private let process = Process()
    private let stdout = Pipe()
    private let timeout: Duration
    private let state = Mutex(State())

    init(arguments: [String], timeout: Duration) {
        process.executableURL = URL(fileURLWithPath: SSHCommand.executablePath)
        process.arguments = arguments
        // Terminal children are started with forkpty + exec, which inherits every
        // descriptor not marked close-on-exec. An inherited write end would keep this
        // pipe open and the lookup would never see end-of-file.
        for handle in [stdout.fileHandleForReading, stdout.fileHandleForWriting] {
            _ = fcntl(handle.fileDescriptor, F_SETFD, FD_CLOEXEC)
        }
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardOutput = stdout
        self.timeout = timeout
    }

    func run() async -> Result<SSHAliasResolution, SSHAliasResolver.Failure>? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                begin(continuation)
            }
        } onCancel: {
            finish(nil)
        }
    }

    private func begin(_ continuation: CheckedContinuation<Result<SSHAliasResolution, SSHAliasResolver.Failure>?, Never>) {
        let alreadyFinished = state.withLock { state -> Bool in
            if state.finished { return true }
            state.continuation = continuation
            return false
        }
        if alreadyFinished {
            continuation.resume(returning: nil)
            return
        }
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            // At EOF the handler would otherwise be called again and again.
            if data.isEmpty { handle.readabilityHandler = nil }
            self?.received(data)
        }
        process.terminationHandler = { [weak self] process in
            self?.exited(process.terminationStatus)
        }
        guard !state.withLock({ $0.finished }) else { return }
        do {
            try process.run()
        } catch {
            finish(.failure(.launchFailed))
            return
        }
        let milliseconds = Int(timeout / .milliseconds(1))
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(milliseconds)) { [weak self] in
            self?.finish(.failure(.timedOut))
        }
    }

    private func received(_ data: Data) {
        let overflow = state.withLock { state -> Bool in
            if data.isEmpty {
                state.reachedEOF = true
            } else {
                state.output.append(data)
            }
            return state.output.count > SSHConfigOutput.maximumOutputBytes
        }
        if overflow { finish(.failure(.unreadableOutput)) } else { completeIfDone() }
    }

    private func exited(_ status: Int32) {
        state.withLock { $0.exitStatus = status }
        completeIfDone()
    }

    private func completeIfDone() {
        let snapshot = state.withLock { state -> (Data, Int32)? in
            guard state.reachedEOF, let status = state.exitStatus else { return nil }
            return (state.output, status)
        }
        guard let (data, status) = snapshot else { return }
        guard status == 0 else {
            finish(.failure(.exitStatus(status)))
            return
        }
        guard let text = String(data: data, encoding: .utf8), let resolution = SSHConfigOutput.parse(text) else {
            finish(.failure(.unreadableOutput))
            return
        }
        finish(.success(resolution))
    }

    /// First caller wins. Stops reading and terminates ssh if it is still running.
    private func finish(_ result: Result<SSHAliasResolution, SSHAliasResolver.Failure>?) {
        let (first, continuation) = state.withLock { state in
            let previous = (!state.finished, state.continuation)
            state.finished = true
            state.continuation = nil
            return previous
        }
        guard first else { return }
        stdout.fileHandleForReading.readabilityHandler = nil
        if process.isRunning { process.terminate() }
        continuation?.resume(returning: result)
    }
}
