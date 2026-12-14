import DeskCore
import Foundation
import Network
import Synchronization

/// A single TCP connect to `host:port` with Network.framework.
///
/// Success means the TCP handshake completed (`.ready`); the connection is cancelled at
/// once. Nothing is ever sent: no SSH banner exchange, no authentication. Every path —
/// success, failure, timeout, task cancellation — cancels the connection exactly once.
enum TCPProbe {
    static let defaultTimeout: Duration = .seconds(5)

    /// The outcome, or nil if the calling task was cancelled first.
    static func check(host: String, port: Int, timeout: Duration = defaultTimeout) async -> ProbeOutcome? {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)), (1...65535).contains(port) else {
            return .failed("Invalid port.")
        }
        let attempt = ProbeAttempt(host: NWEndpoint.Host(host), port: nwPort, timeout: timeout)
        return await attempt.run()
    }

    /// Maps what Network.framework reported to what desk claims. Only categories the error
    /// actually supports; anything else is "connection failed".
    static func outcome(for error: NWError, path: NWPath?) -> ProbeOutcome {
        if let path, path.status == .unsatisfied, path.unsatisfiedReason == .localNetworkDenied {
            return .failed("Local network access is off for desk (System Settings › Privacy & Security › Local Network).")
        }
        switch error {
        case .posix(let code):
            switch code {
            case .ECONNREFUSED: return .unreachable(.refused)
            case .ETIMEDOUT: return .unreachable(.timedOut)
            case .EHOSTUNREACH, .ENETUNREACH, .EHOSTDOWN, .ENETDOWN: return .unreachable(.noRoute)
            default: return .unreachable(.other)
            }
        case .dns:
            return .unreachable(.hostNotFound)
        default:
            return .unreachable(.other)
        }
    }
}

/// One connection attempt. All mutable state is behind a `Mutex`; Network.framework
/// callbacks run on a private serial queue.
private final class ProbeAttempt: Sendable {
    private enum Phase {
        case idle
        case running(CheckedContinuation<ProbeOutcome?, Never>)
        case finished
    }

    private let connection: NWConnection
    private let queue = DispatchQueue(label: "local.desk.reachability.probe")
    private let timeout: Duration
    private let phase = Mutex<Phase>(.idle)

    init(host: NWEndpoint.Host, port: NWEndpoint.Port, timeout: Duration) {
        let tcp = NWProtocolTCP.Options()
        // Backstop only. Our own timer is authoritative so that a timeout is reported as
        // "timed out" (Network.framework's own connect timeout surfaces as other errors).
        tcp.connectionTimeout = Int(timeout.components.seconds) + 5
        let parameters = NWParameters(tls: nil, tcp: tcp)
        // Probe the host itself, not whatever a system-wide proxy can reach.
        parameters.preferNoProxies = true
        connection = NWConnection(host: host, port: port, using: parameters)
        self.timeout = timeout
    }

    func run() async -> ProbeOutcome? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                begin(continuation)
            }
        } onCancel: {
            finish(nil)
        }
    }

    private func begin(_ continuation: CheckedContinuation<ProbeOutcome?, Never>) {
        let cancelledEarly = phase.withLock { phase -> Bool in
            guard case .idle = phase else { return true }
            phase = .running(continuation)
            return false
        }
        if cancelledEarly {
            continuation.resume(returning: nil)
            return
        }
        // Start and cancel both happen on the serial queue, so a cancellation that races
        // with starting is always ordered after it (or prevents it).
        queue.async { [self] in
            guard isRunning else { return }
            connection.stateUpdateHandler = { [weak self] state in
                self?.handle(state)
            }
            connection.start(queue: queue)
            let milliseconds = Int(timeout / .milliseconds(1))
            queue.asyncAfter(deadline: .now() + .milliseconds(milliseconds)) { [weak self] in
                self?.finish(.unreachable(.timedOut))
            }
        }
    }

    private var isRunning: Bool {
        phase.withLock { phase in
            if case .running = phase { return true }
            return false
        }
    }

    /// Runs on `queue`.
    private func handle(_ state: NWConnection.State) {
        switch state {
        case .ready:
            finish(.reachable)
        case .waiting(let error), .failed(let error):
            // `.waiting` would retry forever on network changes; a probe reports and stops.
            finish(TCPProbe.outcome(for: error, path: connection.currentPath))
        case .cancelled:
            connection.stateUpdateHandler = nil
        default:
            break
        }
    }

    /// First caller wins: resumes the waiting task (if any) and cancels the connection.
    private func finish(_ outcome: ProbeOutcome?) {
        let (first, continuation) = phase.withLock { phase -> (Bool, CheckedContinuation<ProbeOutcome?, Never>?) in
            switch phase {
            case .idle:
                phase = .finished
                return (true, nil)
            case .running(let continuation):
                phase = .finished
                return (true, continuation)
            case .finished:
                return (false, nil)
            }
        }
        guard first else { return }
        continuation?.resume(returning: outcome)
        // Graceful close (FIN). Safe on a connection that was never started.
        queue.async { [self] in connection.cancel() }
    }
}
