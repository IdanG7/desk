import CoreGraphics
import Foundation
import Testing
@testable import DeskCore

@Suite struct LayoutPersistenceTests {
    let dir: URL
    var backups: URL { dir.appendingPathComponent("backups") }

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("desk-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    struct TerminalishConfig: Codable, Equatable { var fontSize: Double; var title: String? }

    @Test func layoutRoundTrips() throws {
        let config = try JSONValue(encoding: TerminalishConfig(fontSize: 13, title: "main"))
        let layout = DeskLayout(widgets: [
            WidgetInstance(type: "terminal", frame: CGRect(x: 10, y: 20, width: 600, height: 400), config: config),
            WidgetInstance(type: "clock", frame: CGRect(x: 700, y: 20, width: 200, height: 90),
                           displayUUID: "ABC", backgroundOpacity: 0.4),
        ])
        let url = dir.appendingPathComponent("layouts/default.json")
        try JSONStore.save(layout, to: url)
        let (loaded, outcome) = JSONStore.load(DeskLayout.self, from: url, backups: backups, default: DeskLayout())
        #expect(outcome == .loaded)
        #expect(loaded == layout)
        #expect(try loaded.widgets[0].config.decode(TerminalishConfig.self) == TerminalishConfig(fontSize: 13, title: "main"))
    }

    @Test func missingFileYieldsDefault() {
        let (loaded, outcome) = JSONStore.load(DeskLayout.self, from: dir.appendingPathComponent("nope.json"),
                                               backups: backups, default: DeskLayout(name: "fallback"))
        #expect(outcome == .missing)
        #expect(loaded.name == "fallback")
    }

    @Test func malformedFileIsBackedUpAndDefaultUsed() throws {
        let url = dir.appendingPathComponent("layout.json")
        try Data("{ this is not json".utf8).write(to: url)
        let (loaded, outcome) = JSONStore.load(DeskLayout.self, from: url, backups: backups, default: DeskLayout())
        guard case .recovered(let backup, _) = outcome else { Issue.record("expected recovery"); return }
        #expect(loaded.widgets.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        let preserved = try #require(backup)
        #expect(try String(contentsOf: preserved, encoding: .utf8) == "{ this is not json")
    }

    @Test func newerSchemaIsPreservedNotOverwritten() throws {
        let url = dir.appendingPathComponent("layout.json")
        try Data(#"{"schemaVersion": 999, "future": true}"#.utf8).write(to: url)
        let (_, outcome) = JSONStore.load(DeskLayout.self, from: url, backups: backups, default: DeskLayout())
        guard case .recovered(let backup, let reason) = outcome else { Issue.record("expected recovery"); return }
        #expect(backup != nil)
        #expect(reason.contains("999"))
    }

    @Test func missingOptionalFieldsGetDefaults() throws {
        let json = #"{"schemaVersion":1,"name":"x","snapToGrid":false,"gridSize":8,"widgets":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","type":"clock","frame":[[1,2],[300,100]]}]}"#
        let url = dir.appendingPathComponent("layout.json")
        try Data(json.utf8).write(to: url)
        let (loaded, outcome) = JSONStore.load(DeskLayout.self, from: url, backups: backups, default: DeskLayout())
        #expect(outcome == .loaded)
        #expect(loaded.widgets.first?.backgroundOpacity == 1)
        #expect(loaded.widgets.first?.isVisible == true)
        #expect(loaded.widgets.first?.config == .object([:]))
    }

    @Test func validationRepairsBadValues() {
        let id = UUID()
        let layout = DeskLayout(widgets: [
            WidgetInstance(id: id, type: "a", frame: CGRect(x: 0, y: 0, width: 1, height: 1), backgroundOpacity: 7),
            WidgetInstance(id: id, type: "duplicate-id", frame: CGRect(x: 0, y: 0, width: 100, height: 100)),
            WidgetInstance(type: "nan", frame: CGRect(x: CGFloat.nan, y: 0, width: 100, height: 100)),
        ], gridSize: -5)
        let valid = layout.validated()
        #expect(valid.widgets.count == 1)
        #expect(valid.widgets[0].frame.size == CGSize(width: 80, height: 40))
        #expect(valid.widgets[0].backgroundOpacity == 1)
        #expect(valid.gridSize == 2)
    }

    @Test func safeFileNameBlocksTraversal() {
        #expect(AppPaths.safeFileName("../../etc/passwd") == "------etc-passwd")
        #expect(AppPaths.safeFileName("") == "untitled")
        #expect(AppPaths.safeFileName("Dev Profile") == "Dev-Profile")
    }

    @Test func dataDirOverride() {
        #expect(AppPaths.standard(environment: ["DESK_DATA_DIR": "/tmp/x"]).root.path == "/tmp/x")
    }
}

@Suite struct GridTests {
    @Test func snapsToNearestStep() {
        #expect(Grid.snap(14, to: 10) == 10)
        #expect(Grid.snap(15, to: 10) == 20)
        #expect(Grid.snap(14, to: 0) == 14)
    }

    @Test func snapsRectAndHonoursMinimum() {
        let snapped = Grid.snap(CGRect(x: 13, y: 27, width: 4, height: 96), to: 10,
                                minimumSize: CGSize(width: 50, height: 50))
        #expect(snapped == CGRect(x: 10, y: 30, width: 50, height: 100))
    }

    @Test func constrainsSize() {
        let size = Grid.constrain(CGSize(width: 10, height: 5000), minimum: CGSize(width: 100, height: 50),
                                  maximum: CGSize(width: 400, height: 300))
        #expect(size == CGSize(width: 100, height: 300))
    }

    @Test func localGlobalRoundTrip() {
        let display = CGRect(x: -1920, y: 200, width: 1920, height: 1080)
        let local = CGRect(x: 100, y: 50, width: 400, height: 300)
        let global = DisplayGeometry.global(fromLocal: local, displayFrame: display)
        #expect(global == CGRect(x: -1820, y: 930, width: 400, height: 300))
        #expect(DisplayGeometry.local(fromGlobal: global, displayFrame: display) == local)
    }
}

@Suite struct ShellLaunchTests {
    @Test func prefersPasswdShellThenEnvThenZsh() {
        let exists: (String) -> Bool = { $0 == "/bin/fish" || $0 == "/bin/bash" }
        #expect(ShellLaunch.userShell(passwdShell: "/bin/fish", environment: ["SHELL": "/bin/bash"], isExecutable: exists) == "/bin/fish")
        #expect(ShellLaunch.userShell(passwdShell: "/gone", environment: ["SHELL": "/bin/bash"], isExecutable: exists) == "/bin/bash")
        #expect(ShellLaunch.userShell(passwdShell: nil, environment: ["SHELL": "relative"], isExecutable: { _ in true }) == "/bin/zsh")
    }

    @Test func environmentSetsTerminalVariablesAndDropsParentOnes() {
        let env = ShellLaunch.environment(
            base: ["SSH_AUTH_SOCK": "/s", "TERM_PROGRAM": "iTerm.app", "TMUX": "x", "PATH": "/usr/bin"],
            home: "/Users/u", user: "u", shell: "/bin/zsh", appVersion: "0.1.0")
        #expect(env.contains("SSH_AUTH_SOCK=/s"))
        #expect(env.contains("TERM=xterm-256color"))
        #expect(env.contains("TERM_PROGRAM=desk"))
        #expect(env.contains("LANG=en_US.UTF-8"))
        #expect(!env.contains { $0.hasPrefix("TMUX=") })
        #expect(env.contains("SHELL=/bin/zsh"))
    }

    @Test func existingLocaleIsKept() {
        let env = ShellLaunch.environment(base: ["LC_ALL": "de_DE.UTF-8"], home: "/h", user: "u",
                                          shell: "/bin/zsh", appVersion: "1")
        #expect(!env.contains { $0.hasPrefix("LANG=") })
    }

    @Test func loginShellUsesDashArgv0() {
        let launch = ShellLaunch.loginShell(shell: "/bin/zsh", environment: [], workingDirectory: "/tmp")
        #expect(launch.argv0 == "-zsh")
        #expect(launch.arguments.isEmpty)
    }
}
