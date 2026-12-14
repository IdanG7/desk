import os

public extension Log {
    /// Command palette, global shortcut and application launching.
    static let commands = Logger(subsystem: subsystem, category: "commands")
}
