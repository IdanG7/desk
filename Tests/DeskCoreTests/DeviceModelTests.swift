import Foundation
import Testing
@testable import DeskCore

@Suite struct DeviceModelTests {
    @Test func defaultsAreThreeUnconfiguredPlaceholdersWithStableIDs() {
        let devices = DeviceList.defaults.devices
        #expect(devices.map(\.name) == ["Desktop PC", "Raspberry Pi", "Home VPS"])
        #expect(devices.map(\.category) == [.desktop, .singleBoardComputer, .server])
        #expect(devices.map(\.osLabel) == ["Windows", "Linux", "Linux"])
        #expect(devices.allSatisfy { !$0.isConfigured })
        #expect(devices.allSatisfy { $0.host.isEmpty && $0.username.isEmpty && $0.sshAlias == nil })
        #expect(devices.allSatisfy { $0.port == 22 && $0.checkIntervalSeconds == 60 && $0.isEnabled })
        #expect(Set(devices.map(\.id)).count == 3)
        // Stable across launches: the same ids every time.
        #expect(DeviceList.defaults.devices.map(\.id) == devices.map(\.id))
        #expect(devices[0].id.uuidString == "6D65736B-0001-4000-8000-000000000001")
    }

    @Test func missingFieldsDecodeToDefaults() throws {
        let json = #"{"id":"6D65736B-0001-4000-8000-0000000000AA","name":"Box"}"#
        let device = try JSONDecoder().decode(Device.self, from: Data(json.utf8))
        #expect(device.name == "Box")
        #expect(device.port == 22)
        #expect(device.checkIntervalSeconds == 60)
        #expect(device.isEnabled)
        #expect(device.category == .other)
        #expect(device.sshAlias == nil && device.identityFile == nil && device.remoteDirectory == nil)
    }

    @Test func unknownCategoryDecodesAsOther() throws {
        let json = #"{"id":"6D65736B-0001-4000-8000-0000000000AA","name":"Box","category":"toaster"}"#
        #expect(try JSONDecoder().decode(Device.self, from: Data(json.utf8)).category == .other)
    }

    @Test func encodedDeviceHasNoSecretFields() throws {
        let data = try JSONStore.encoder().encode(Device(name: "x", host: "h", identityFile: "~/.ssh/id"))
        let text = String(decoding: data, as: UTF8.self).lowercased()
        #expect(!text.contains("password"))
        #expect(!text.contains("passphrase"))
    }

    @Test func normalizationTrimsAndClamps() {
        let device = Device(name: "  Pi  ", osLabel: " Linux ", host: " pi.local\n", username: " pi ",
                            sshAlias: "   ", identityFile: "", remoteDirectory: " /srv ",
                            checkIntervalSeconds: 1).normalized()
        #expect(device.name == "Pi")
        #expect(device.host == "pi.local")
        #expect(device.username == "pi")
        #expect(device.sshAlias == nil)
        #expect(device.identityFile == nil)
        #expect(device.remoteDirectory == "/srv")
        #expect(device.checkIntervalSeconds == 15)
        #expect(Device(name: "x", checkIntervalSeconds: 999_999).normalized().checkIntervalSeconds == 3600)
        #expect(Device(name: "   ").normalized().name == "Device")
    }

    @Test func configuredMeansAliasOrHost() {
        #expect(!Device(name: "x").isConfigured)
        #expect(!Device(name: "x", host: "  ", sshAlias: " ").isConfigured)
        #expect(Device(name: "x", host: "h").isConfigured)
        #expect(Device(name: "x", sshAlias: "a").isConfigured)
        // Configured says nothing about validity.
        #expect(Device(name: "x", host: "bad host").isConfigured)
    }

    @Test func posixLabelIsAnAllowList() {
        #expect(Device(name: "x", osLabel: "Linux").isPOSIXHost)
        #expect(Device(name: "x", osLabel: " macOS ").isPOSIXHost)
        #expect(Device(name: "x", osLabel: "freebsd").isPOSIXHost)
        #expect(!Device(name: "x", osLabel: "Windows").isPOSIXHost)
        #expect(!Device(name: "x", osLabel: "").isPOSIXHost)
        #expect(!Device(name: "x", osLabel: "Linux or Windows").isPOSIXHost)
    }

    @Test func listValidationDropsDuplicateIDsAndNormalises() {
        let id = UUID()
        let list = DeviceList(devices: [Device(id: id, name: "a", checkIntervalSeconds: 0),
                                        Device(id: id, name: "b"), Device(name: "c")]).validated()
        #expect(list.devices.map(\.name) == ["a", "c"])
        #expect(list.devices[0].checkIntervalSeconds == 15)
    }

    @Test func listRoundTripsThroughStore() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("desk-devices-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let paths = AppPaths(root: dir)
        var list = DeviceList.defaults
        list.devices[1].host = "raspberrypi.local"
        list.devices[1].username = "pi"
        list.devices[1].port = 2222
        try JSONStore.save(list, to: paths.devices)
        let (loaded, outcome) = JSONStore.load(DeviceList.self, from: paths.devices, backups: paths.backups,
                                               default: DeviceList.defaults)
        #expect(outcome == .loaded)
        #expect(loaded == list)
    }

    @Test func missingFileYieldsDefaultsAndCorruptFileIsPreserved() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("desk-devices-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let paths = AppPaths(root: dir)
        let (fresh, missing) = JSONStore.load(DeviceList.self, from: paths.devices, backups: paths.backups,
                                              default: DeviceList.defaults)
        #expect(missing == .missing)
        #expect(fresh == DeviceList.defaults)

        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: paths.devices)
        let (recovered, outcome) = JSONStore.load(DeviceList.self, from: paths.devices, backups: paths.backups,
                                                  default: DeviceList.defaults)
        guard case .recovered(let backup, _) = outcome else { Issue.record("expected recovery"); return }
        #expect(backup != nil)
        #expect(recovered == DeviceList.defaults)
    }

    @Test func aliasModeWarnsAboutIgnoredFields() {
        let issues = DeviceValidator.issues(for: Device(name: "x", host: "h", username: "u", port: 2,
                                                        sshAlias: "a", identityFile: "/k"))
        #expect(issues.allSatisfy { $0.severity == .warning })
        #expect(Set(issues.map(\.field)) == [.host, .username, .port, .identityFile])
    }

    @Test func portParsing() {
        #expect(DeviceValidator.parsePort("22") == 22)
        #expect(DeviceValidator.parsePort(" 2222 ") == 2222)
        for bad in ["", "0", "65536", "-1", "+22", "2_2", "22a", "٢٢", "1e3", "999999"] {
            #expect(DeviceValidator.parsePort(bad) == nil, "\(bad)")
        }
    }

    @Test func reachabilityTargetFromDevice() {
        #expect(ReachabilityTarget(device: Device(name: "x")) == .notConfigured)
        #expect(ReachabilityTarget(device: Device(name: "x", host: "h", isEnabled: false)) == .disabled)
        guard case .invalid = ReachabilityTarget(device: Device(name: "x", host: "bad host")) else {
            Issue.record("expected invalid"); return
        }
        #expect(ReachabilityTarget(device: Device(name: "x", host: "h", port: 2222, checkIntervalSeconds: 30))
                == .probe(.host("h", port: 2222), interval: 30))
        #expect(ReachabilityTarget(device: Device(name: "x", host: "h", sshAlias: "a", checkIntervalSeconds: 5))
                == .probe(.alias("a"), interval: 15))
    }
}
