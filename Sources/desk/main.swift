import AppKit

// Top-level code in main.swift is MainActor-isolated.
let application = NSApplication.shared
let appDelegate = AppDelegate(options: LaunchOptions(arguments: CommandLine.arguments))
application.delegate = appDelegate
application.run()
