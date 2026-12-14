import os

/// Unified-logging categories. View with:
///   log stream --predicate 'subsystem == "local.desk"' --level debug
///
/// Never log terminal input/scrollback, scratchpad contents, or credentials.
public enum Log {
    public static let subsystem = "local.desk"

    public static let lifecycle = Logger(subsystem: subsystem, category: "lifecycle")
    public static let desktop = Logger(subsystem: subsystem, category: "desktop")
    public static let display = Logger(subsystem: subsystem, category: "display")
    public static let terminal = Logger(subsystem: subsystem, category: "terminal")
    public static let devices = Logger(subsystem: subsystem, category: "devices")
    public static let network = Logger(subsystem: subsystem, category: "network")
    public static let persistence = Logger(subsystem: subsystem, category: "persistence")
    public static let widgets = Logger(subsystem: subsystem, category: "widgets")
    public static let config = Logger(subsystem: subsystem, category: "config")
}
