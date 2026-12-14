import Foundation
import Testing
@testable import DeskCore

@Suite struct LauncherConfigTests {
    let safari = PinnedApplication(path: "/Applications/Safari.app", bundleID: "com.apple.Safari")
    let notes = PinnedApplication(path: "/System/Applications/Notes.app", bundleID: "com.apple.Notes")
    let tool = PinnedApplication(path: "/Users/me/Applications/Tool.app")

    @Test func decodesEmptyObjectWithDefaults() throws {
        let config = try JSONDecoder().decode(LauncherConfig.self, from: Data("{}".utf8))
        #expect(config == LauncherConfig())
        #expect(config.iconSize == 40)
        #expect(config.showLabels)
    }

    @Test func decodeClampsAndKeepsPinsWithoutBundleID() throws {
        let json = #"{"iconSize": 500, "pinned": [{"path": "/A.app"}, {"bundleID": "x"}]}"#
        let config = try JSONDecoder().decode(LauncherConfig.self, from: Data(json.utf8))
        #expect(config.iconSize == 72)
        #expect(config.pinned == [PinnedApplication(path: "/A.app")])
    }

    @Test func setterClamps() {
        var config = LauncherConfig()
        config.iconSize = 3
        #expect(config.iconSize == 24)
        config.iconSize = .nan
        #expect(config.iconSize == 40)
    }

    @Test func addSkipsDuplicatesByPathOrBundleID() {
        var config = LauncherConfig(pinned: [safari])
        let added = config.add([
            PinnedApplication(path: "/Applications/../Applications/Safari.app"),
            PinnedApplication(path: "/Elsewhere/Safari.app", bundleID: "com.apple.Safari"),
            notes, notes, PinnedApplication(path: ""),
        ])
        #expect(added == 1)
        #expect(config.pinned == [safari, notes])
    }

    @Test func addAtIndexInsertsInOrder() {
        var config = LauncherConfig(pinned: [safari])
        config.add([notes, tool], at: 0)
        #expect(config.pinned == [notes, tool, safari])
        config = LauncherConfig(pinned: [safari])
        config.add([notes], at: 99)
        #expect(config.pinned == [safari, notes])
    }

    @Test func moveReorders() {
        var config = LauncherConfig(pinned: [safari, notes, tool])
        config.move(from: 0, to: 2)
        #expect(config.pinned == [notes, tool, safari])
        config.move(from: 2, to: 0)
        #expect(config.pinned == [safari, notes, tool])
        config.move(from: 1, to: 50)
        #expect(config.pinned == [safari, tool, notes])
        config.move(from: 9, to: 0)
        #expect(config.pinned == [safari, tool, notes])
    }

    @Test func removeAndUpdatePathAreBoundsChecked() {
        var config = LauncherConfig(pinned: [safari, notes])
        config.remove(at: 5)
        config.updatePath(at: 7, to: "/x")
        #expect(config.pinned == [safari, notes])
        config.updatePath(at: 0, to: "/Applications/Safari 2.app")
        #expect(config.pinned[0].path == "/Applications/Safari 2.app")
        #expect(config.pinned[0].bundleID == "com.apple.Safari")
        config.remove(at: 0)
        #expect(config.pinned == [notes])
    }

    @Test func roundTrips() throws {
        let config = LauncherConfig(pinned: [safari, tool], iconSize: 56, showLabels: false)
        let data = try JSONEncoder().encode(config)
        #expect(try JSONDecoder().decode(LauncherConfig.self, from: data) == config)
    }
}
