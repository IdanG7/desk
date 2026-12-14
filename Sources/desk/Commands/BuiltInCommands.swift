import AppKit
import DeskCore

extension CommandCenter {
    /// Registers desk's own commands. `services` is held weakly.
    func installBuiltInProviders(services: AppServices) {
        addProvider(id: "terminal") { [weak services] in
            guard let services, services.widgets != nil else { return [] }
            return BuiltInCommands.terminal(services: services)
        }
        addProvider(id: "widgets") { [weak services] in
            guard let manager = services?.widgets else { return [] }
            return BuiltInCommands.widgets(manager: manager)
        }
        addProvider(id: "layout") { [weak services] in
            guard let manager = services?.widgets else { return [] }
            return BuiltInCommands.layout(manager: manager)
        }
        addProvider(id: "settings") { [weak services] in
            guard let open = services?.openSettings else { return [] }
            return [CommandEntry(
                CommandItem(id: "desk:settings", title: "Open Settings", keywords: ["preferences", "configure"],
                            category: .settings, symbolName: "gearshape"),
                activation: .handledByCommand) { open() }]
        }
        addProvider(id: "system") { [weak self] in
            BuiltInCommands.system(hide: self?.hideDesk)
        }
        addProvider(id: "applications") { [weak self] in
            guard let self else { return [] }
            return BuiltInCommands.applications(self.applications.entries)
        }
    }
}

@MainActor
enum BuiltInCommands {
    static func terminal(services: AppServices) -> [CommandEntry] {
        [
            CommandEntry(
                CommandItem(id: "terminal:new-tab", title: "New Terminal Tab", keywords: ["shell", "zsh", "console"],
                            category: .terminal, symbolName: "terminal"),
                activation: .handledByCommand
            ) { [weak services] in
                guard let manager = services?.widgets else { return }
                if let terminal = manager.controllers(ofType: TerminalWidgetController.self).first {
                    terminal.openShell()
                    terminal.focus()
                } else {
                    // A new terminal widget starts with one shell.
                    manager.addWidget(typeID: TerminalWidgetController.descriptor.typeID)
                    manager.controllers(ofType: TerminalWidgetController.self).last?.focus()
                }
            },
            CommandEntry(
                CommandItem(id: "terminal:new-widget", title: "New Terminal Widget", keywords: ["shell", "add", "window"],
                            category: .terminal, symbolName: "rectangle.badge.plus"),
                activation: .handledByCommand
            ) { [weak services] in
                guard let manager = services?.widgets,
                      manager.addWidget(typeID: TerminalWidgetController.descriptor.typeID) != nil else { return }
                manager.controllers(ofType: TerminalWidgetController.self).last?.focus()
            },
        ]
    }

    static func widgets(manager: WidgetManager) -> [CommandEntry] {
        manager.registry.descriptors.map { descriptor in
            let typeID = descriptor.typeID
            return CommandEntry(
                CommandItem(id: "widget:add:\(typeID)", title: "Add \(descriptor.displayName)",
                            subtitle: descriptor.summary, keywords: ["widget", "new", typeID],
                            category: .widget, symbolName: descriptor.symbolName)
            ) { [weak manager] in
                manager?.addWidget(typeID: typeID)
            }
        }
    }

    static func layout(manager: WidgetManager) -> [CommandEntry] {
        let editing = manager.isEditing
        return [CommandEntry(
            CommandItem(id: "layout:toggle-edit", title: editing ? "Done Editing" : "Edit Layout",
                        keywords: ["arrange", "move", "resize", "widgets"],
                        category: .layout, symbolName: editing ? "checkmark.circle" : "square.and.pencil")
        ) { [weak manager] in
            guard let manager else { return }
            manager.setEditing(!manager.isEditing)
        }]
    }

    static func system(hide: (() -> Void)?) -> [CommandEntry] {
        var entries: [CommandEntry] = []
        if let hide {
            entries.append(CommandEntry(
                CommandItem(id: "desk:hide", title: "Hide desk", keywords: ["widgets", "desktop"],
                            category: .system, symbolName: "eye.slash"),
                handler: { hide() }))
        }
        entries.append(CommandEntry(
            CommandItem(id: "desk:quit", title: "Quit desk", keywords: ["exit"], category: .system, symbolName: "power"),
            activation: .handledByCommand
        ) { NSApp.terminate(nil) })
        return entries
    }

    static func applications(_ apps: [ApplicationEntry]) -> [CommandEntry] {
        apps.map { app in
            var keywords: [String] = []
            // "com.microsoft.VSCode" → "VSCode": lets short internal names match.
            if let last = app.bundleID?.split(separator: ".").last, last.lowercased() != app.name.lowercased() {
                keywords.append(String(last))
            }
            let folder = ApplicationLauncher.abbreviated(app.url.deletingLastPathComponent().path)
            return CommandEntry(
                CommandItem(id: "app:\(app.bundleID ?? app.url.path)", title: app.name, subtitle: folder,
                            keywords: keywords, category: .application),
                iconURL: app.url,
                activation: .handledByCommand
            ) {
                ApplicationLauncher.launch(app.url, bundleID: app.bundleID) { failure in
                    if failure != nil { NSSound.beep() }
                }
            }
        }
    }
}
