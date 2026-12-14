import Foundation
import Testing
@testable import DeskCore

@Suite struct SSHHostAliasesTests {
    let home = "/Users/tester"

    @Test func aliasNamesAreLowercaseWordsJoinedByDashes() {
        #expect(SSHHostAliases.aliasName(for: "Desktop PC") == "desktop-pc")
        #expect(SSHHostAliases.aliasName(for: "  Home_VPS (2) ") == "home-vps-2")
        #expect(SSHHostAliases.aliasName(for: "-oProxyCommand=x") == "oproxycommand-x")
        #expect(SSHHostAliases.aliasName(for: "* ?!") == "device")
    }

    @Test func onlyConfiguredValidDevicesWithoutTheirOwnAliasGetEntries() {
        let devices = [
            Device(name: "Pi", host: "10.0.0.2"),
            Device(name: "Empty"),
            Device(name: "Own alias", host: "10.0.0.3", sshAlias: "work"),
            Device(name: "Bad", host: "-oProxyCommand=x"),
            Device(name: "pi", host: "10.0.0.4"),
        ]
        let entries = SSHHostAliases.entries(for: devices, homeDirectory: home)
        #expect(entries.map(\.alias) == ["pi", "pi-2"])
        #expect(entries.map(\.device.host) == ["10.0.0.2", "10.0.0.4"])
    }

    @Test func renderWritesOnlyConnectionFacts() {
        let device = Device(name: "Desktop PC", host: "192.0.2.7", username: "me", port: 2222,
                            identityFile: "~/.ssh/my key")
        let text = SSHHostAliases.render(SSHHostAliases.entries(for: [device], homeDirectory: home),
                                         homeDirectory: home)
        #expect(text.contains("Host desktop-pc\n    HostName 192.0.2.7\n    User me\n    Port 2222\n    IdentityFile \"/Users/tester/.ssh/my key\"\n"))
        #expect(!text.lowercased().contains("stricthostkeychecking"))
        #expect(!text.lowercased().contains("proxycommand"))
    }

    @Test func userIsOmittedWhenUnset() {
        let text = SSHHostAliases.render(SSHHostAliases.entries(for: [Device(name: "a", host: "h.example")], homeDirectory: home))
        #expect(!text.contains("User"))
    }

    @Test func includeIsAddedOnceAtTheTopAndKeepsExistingConfig() {
        let existing = "Host work\n    HostName w.example\n"
        let updated = SSHHostAliases.addingInclude(to: existing)
        #expect(updated?.hasSuffix(existing) == true)
        let includeIndex = updated?.range(of: "Include desk_hosts")?.lowerBound
        let hostIndex = updated?.range(of: "Host work")?.lowerBound
        #expect(includeIndex != nil && hostIndex != nil && includeIndex! < hostIndex!)
        #expect(SSHHostAliases.addingInclude(to: updated!) == nil)
        #expect(SSHHostAliases.addingInclude(to: "  include DESK_HOSTS  \n") == nil)
        #expect(SSHHostAliases.addingInclude(to: "") != nil)
    }

    @Test func namesAlreadyInTheUsersConfigAreNeverReused() {
        let config = "Host prod bastion *.internal\n  HostName x\nhost=Pi\nHost \"quoted\"\n# Host commented\n"
        let reserved = SSHHostAliases.definedHosts(in: config)
        #expect(reserved == ["prod", "bastion", "pi", "quoted"])
        let entries = SSHHostAliases.entries(for: [Device(name: "Prod", host: "10.0.0.9"), Device(name: "pi", host: "10.0.0.2")],
                                             reserved: reserved, homeDirectory: home)
        #expect(entries.map(\.alias) == ["prod-2", "pi-2"])
    }

    @Test func identityPathsThatWouldBreakQuotingAreLeftOut() {
        let device = Device(name: "a", host: "h.example", identityFile: "/keys/odd\\")
        let text = SSHHostAliases.render(SSHHostAliases.entries(for: [device], homeDirectory: home), homeDirectory: home)
        #expect(!text.contains("IdentityFile"))
    }
}
