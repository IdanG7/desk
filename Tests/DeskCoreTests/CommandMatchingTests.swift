import Foundation
import Testing
@testable import DeskCore

@Suite struct CommandMatchingTests {
    let matcher = FuzzyMatcher()

    func app(_ title: String, id: String? = nil, keywords: [String] = []) -> CommandItem {
        CommandItem(id: id ?? "app:\(title)", title: title, keywords: keywords, category: .application)
    }

    func titles(_ query: String, _ items: [CommandItem], recents: [String] = []) -> [String] {
        matcher.rank(items, query: query, recents: recents).map(\.title)
    }

    @Test func prefixBeatsInnerMatch() {
        let items = [app("Determinism"), app("Terminal"), app("Mozilla")]
        let result = titles("term", items)
        #expect(result.first == "Terminal")
        #expect(result.contains("Determinism"))
        #expect(!result.contains("Mozilla"))
    }

    @Test func acronymMatchesWordStarts() {
        let items = [app("Visual Studio Code"), app("Voice Memos"), app("Visca Studio"), app("Activity Monitor")]
        #expect(titles("vsc", items).first == "Visual Studio Code")
        #expect(titles("am", items).first == "Activity Monitor")
    }

    @Test func camelCaseIsAWordBoundary() {
        let items = [app("Mailbox Station"), app("TextEdit")]
        #expect(titles("te", items).first == "TextEdit")
        #expect(matcher.score("ed", in: "TextEdit")! > matcher.score("ed", in: "Texedit")!)
    }

    @Test func consecutiveBeatsScattered() {
        #expect(matcher.score("note", in: "Notes")! > matcher.score("note", in: "No Time Ever")!)
        #expect(matcher.score("cal", in: "Calendar")! > matcher.score("cal", in: "Chemical")!)
    }

    @Test func noMatchReturnsEmpty() {
        #expect(titles("zzq", [app("Safari"), app("Mail")]).isEmpty)
        #expect(matcher.score("abc", in: "ab") == nil)
        #expect(matcher.score("ba", in: "ab") == nil)
    }

    @Test func caseAndDiacriticInsensitive() {
        #expect(matcher.score("cafe", in: "Café Notes") != nil)
        #expect(matcher.score("CAFÉ", in: "cafe") != nil)
        #expect(matcher.score("zurich", in: "Zürich Weather") != nil)
        #expect(matcher.score("übersicht", in: "Ubersicht") != nil)
        #expect(titles("SAFARI", [app("Safari")]) == ["Safari"])
    }

    @Test func nonLatinTextMatches() {
        #expect(matcher.score("日本", in: "日本語入力") != nil)
        #expect(matcher.score("σ", in: "Σύστημα") != nil)
    }

    @Test func keywordsMatchButTitleWins() {
        let items = [
            CommandItem(id: "a", title: "Open Settings", keywords: ["preferences"], category: .settings),
            CommandItem(id: "b", title: "Preferences Pane", category: .application),
        ]
        let result = titles("pref", items)
        #expect(result == ["Preferences Pane", "Open Settings"])
    }

    @Test func exactMatchBeatsLongerPrefix() {
        let items = [app("Notes Helper"), app("Notes")]
        #expect(titles("notes", items) == ["Notes", "Notes Helper"])
    }

    @Test func orderingIsStableRegardlessOfInputOrder() {
        let items = [app("Alpha One", id: "2"), app("Alpha One", id: "1"), app("Alpha Two"),
                     CommandItem(id: "x", title: "Alpha One", category: .terminal)]
        let forward = matcher.rank(items, query: "alpha").map(\.id)
        let backward = matcher.rank(items.reversed(), query: "alpha").map(\.id)
        #expect(forward == backward)
        // Equal scores: desk commands before applications, then by title, then id.
        #expect(forward.prefix(3) == ["x", "1", "2"])
    }

    @Test func emptyQueryPutsRecentsThenDeskCommandsThenApplications() {
        let items = [
            app("Zed"), app("Safari"),
            CommandItem(id: "quit", title: "Quit desk", category: .system),
            CommandItem(id: "tab", title: "New Terminal Tab", category: .terminal),
            CommandItem(id: "edit", title: "Edit Layout", category: .layout),
        ]
        let result = matcher.rank(items, query: "  ", recents: ["app:Zed", "unknown"]).map(\.id)
        #expect(result == ["app:Zed", "tab", "edit", "quit", "app:Safari"])
    }

    @Test func recencyBreaksNearTies() {
        let items = [app("Notes", id: "n1"), app("Notes", id: "n2")]
        #expect(matcher.rank(items, query: "notes", recents: ["n2"]).map(\.id) == ["n2", "n1"])
    }

    @Test func longTextsStayCorrect() {
        let long = String(repeating: "x", count: 500) + "terminal"
        #expect(matcher.score("term", in: long) != nil)
        #expect(matcher.score("terminalz", in: long) == nil)
    }
}

@Suite struct CommandItemTests {
    @Test func shellCommandsRequireConfirmation() {
        #expect(!CommandKind.action.requiresConfirmation)
        #expect(CommandKind.shellCommand(commandLine: "ls").requiresConfirmation)
    }

    @Test func itemRoundTrips() throws {
        let item = CommandItem(id: "ssh:pi", title: "Connect to pi", subtitle: "pi@10.0.0.2",
                               keywords: ["ssh"], category: .device, symbolName: "network",
                               kind: .shellCommand(commandLine: "uptime"))
        let data = try JSONEncoder().encode(item)
        #expect(try JSONDecoder().decode(CommandItem.self, from: data) == item)
    }
}

@Suite struct CommandRecentsTests {
    @Test func recordMovesToFrontAndBounds() {
        var recents = RecentCommands(capacity: 3)
        for id in ["a", "b", "c", "d"] { recents.record(id) }
        #expect(recents.ids == ["d", "c", "b"])
        recents.record("b")
        #expect(recents.ids == ["b", "d", "c"])
        recents.record("")
        #expect(recents.ids == ["b", "d", "c"])
        recents.remove("d")
        #expect(recents.ids == ["b", "c"])
    }

    @Test func initKeepsOrderAndDeduplicates() {
        let recents = RecentCommands(ids: ["a", "b", "a", "c"], capacity: 2)
        #expect(recents.ids == ["a", "b"])
    }

    @Test func persistsThroughJSONStore() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("desk-tests-\(UUID().uuidString)")
        let url = dir.appendingPathComponent("recent-commands.json")
        var recents = RecentCommands()
        recents.record("x"); recents.record("y")
        try JSONStore.save(recents, to: url)
        let (loaded, outcome) = JSONStore.load(RecentCommands.self, from: url,
                                               backups: dir.appendingPathComponent("backups"),
                                               default: RecentCommands())
        #expect(outcome == .loaded)
        #expect(loaded == recents)
    }

    @Test func toleratesMissingFields() throws {
        let decoded = try JSONDecoder().decode(RecentCommands.self, from: Data(#"{"ids":["q"]}"#.utf8))
        #expect(decoded.ids == ["q"])
        #expect(decoded.capacity == RecentCommands.defaultCapacity)
    }
}
