import Foundation

/// Single-instance guard: an advisory `flock` on a file in the data directory.
/// The kernel releases it when the process dies, however it dies, so there is no
/// stale-lock state and no race with LaunchServices bookkeeping.
final class InstanceLock {
    private var descriptor: Int32 = -1

    /// Returns false when another desk process using the same data directory holds the lock.
    func acquire(in directory: URL) -> Bool {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent(".lock").path
        let fd = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return true } // cannot lock at all: do not block launching
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            close(fd)
            return false
        }
        descriptor = fd
        return true
    }
}
