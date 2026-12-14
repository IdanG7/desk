import Foundation
import Testing
@testable import DeskCore

@Suite struct SSHCommandTests {
    let home = "/Users/tester"

    func args(_ device: Device) throws -> [String] {
        try SSHCommand.arguments(for: device, homeDirectory: home)
    }

    func rejection(_ device: Device) -> SSHCommandError? {
        do {
            _ = try SSHCommand.arguments(for: device, homeDirectory: home)
            return nil
        } catch {
            return error
        }
    }

    func isInvalid(_ device: Device, field: DeviceField) -> Bool {
        guard case .invalid(let issues)? = rejection(device) else { return false }
        return issues.contains { $0.field == field && $0.severity == .error }
    }

    // MARK: - Shape of the argument vector

    @Test func hostOnlyAlwaysPassesPortAndEndOfOptions() throws {
        #expect(try args(Device(name: "pi", host: "raspberrypi.local")) == ["-p", "22", "--", "raspberrypi.local"])
    }

    @Test func fullHostConfiguration() throws {
        let device = Device(name: "pi", host: "raspberrypi.local", username: "pi", port: 2222,
                            identityFile: "~/.ssh/id_ed25519")
        #expect(try args(device) == ["-p", "2222", "-l", "pi", "-i", "/Users/tester/.ssh/id_ed25519",
                                     "--", "raspberrypi.local"])
    }

    @Test func aliasLetsSSHConfigDecide() throws {
        let device = Device(name: "vps", host: "1.2.3.4", username: "root", port: 2200,
                            sshAlias: "vps", identityFile: "/k")
        #expect(try args(device) == ["--", "vps"])
    }

    @Test func endOfOptionsMarkerImmediatelyPrecedesDestination() throws {
        for device in [Device(name: "a", host: "h"), Device(name: "b", sshAlias: "x"),
                       Device(name: "c", osLabel: "Linux", host: "h", username: "u", remoteDirectory: "/srv")] {
            let a = try args(device)
            let marker = try #require(a.firstIndex(of: "--"))
            #expect(a.count(where: { $0 == "--" }) == 1)
            #expect(marker + 1 < a.count)
        }
    }

    @Test func neverWeakensSecurity() throws {
        let devices = [Device(name: "a", host: "h", username: "u", port: 2, identityFile: "/k"),
                       Device(name: "b", osLabel: "Linux", sshAlias: "x", remoteDirectory: "/x")]
        for device in devices {
            let joined = try args(device).joined(separator: " ")
            for forbidden in ["StrictHostKeyChecking", "UserKnownHostsFile", "BatchMode", "IdentitiesOnly",
                              "-o", "ProxyCommand", "LocalCommand", "PermitLocalCommand"] {
                #expect(!joined.contains(forbidden))
            }
        }
    }

    @Test func ipv6LiteralIsPassedBracketless() throws {
        #expect(try args(Device(name: "v6", host: "2001:db8::1")) == ["-p", "22", "--", "2001:db8::1"])
        #expect(try args(Device(name: "lo", host: "::1")) == ["-p", "22", "--", "::1"])
    }

    @Test func windowsAccountNames() throws {
        #expect(try args(Device(name: "pc", host: "pc", username: #"CORP\alice"#)).contains(#"CORP\alice"#))
        #expect(try args(Device(name: "pc", host: "pc", username: "alice@corp.example")) ==
                ["-p", "22", "-l", "alice@corp.example", "--", "pc"])
    }

    // MARK: - Not configured / invalid

    @Test func unconfiguredDeviceIsRejected() {
        #expect(rejection(Device(name: "x")) == .notConfigured)
        #expect(rejection(DeviceList.defaults.devices[0]) == .notConfigured)
    }

    @Test(arguments: [
        "-oProxyCommand=sh", "-p", "--", "ssh://evil", "user@host", "host name", "host\nname", "host\tname",
        "host;id", "host$(id)", "host`id`", "a|b", "a&b", "a>b", "h'o", "h\"o", "h\\o", "h*", "h?",
        "[::1]", "fe80::1%en0", "%h", "host:22", "host/x", "", " ", "127.1", "0x7f000001", "010.0.0.1",
        "256.1.1.1", "1.2.3.4.5", "a..b", ".a", "-a.b", "a-.b", "under_score", "1::2::3", "\u{0}host",
        "host\u{7F}", "héllo", "1234",
    ])
    func rejectsHostileOrMalformedHosts(_ host: String) {
        let device = Device(name: "x", host: host)
        if host.isEmpty {
            #expect(rejection(device) == .notConfigured)
        } else {
            #expect(isInvalid(device, field: .host), "host \(host.debugDescription) should be rejected")
        }
    }

    @Test(arguments: [
        "raspberrypi.local", "example.com", "example.com.", "a", "a-b.c-d.e", "192.168.1.20", "0.0.0.0",
        "255.255.255.255", "::1", "2001:db8::1", "::ffff:192.0.2.1", "1:2:3:4:5:6:7:8", "xn--bcher-kva.example",
        "1a.example", "host1",
    ])
    func acceptsValidHosts(_ host: String) throws {
        let a = try args(Device(name: "x", host: host))
        #expect(a.last == host)
    }

    @Test func hostLengthLimits() {
        let label63 = String(repeating: "a", count: 63)
        #expect(DeviceValidator.hostError(label63) == nil)
        #expect(DeviceValidator.hostError(label63 + "a") != nil)
        let long = Array(repeating: label63, count: 4).joined(separator: ".") // 255
        #expect(DeviceValidator.hostError(long) != nil)
    }

    @Test(arguments: [
        "-l", "-oProxyCommand=x", "a b", "a\nb", "a;b", "a$b", "a`b`", "a'b", "a\"b", "a%r", "a/b", "a:b",
        "a@b@c", #"a\b\c"#, #"a@b\c"#, "a@", #"a\"#, "@a", #"\a"#, ".hidden", "a*", "a\u{0}",
        String(repeating: "u", count: 129),
    ])
    func rejectsHostileUsernames(_ user: String) {
        #expect(isInvalid(Device(name: "x", host: "h", username: user), field: .username),
                "user \(user.debugDescription) should be rejected")
    }

    @Test(arguments: ["pi", "root", "alice.smith", "svc-backup", "_apt", "user01", "Administrator",
                      #"CORP\alice"#, "alice@corp.example", "9user"])
    func acceptsReasonableUsernames(_ user: String) throws {
        let a = try args(Device(name: "x", host: "h", username: user))
        let index = try #require(a.firstIndex(of: "-l"))
        #expect(a[index + 1] == user)
    }

    @Test func usernameWithAtIsNeverJoinedToHost() throws {
        // "@" is only allowed because the user travels in its own argv element after -l;
        // the destination never takes the user@host form.
        let a = try args(Device(name: "x", host: "h", username: "alice@corp"))
        #expect(a.last == "h")
        #expect(!a.contains { $0.contains("@") && $0.contains("h") && $0 != "alice@corp" })
    }

    @Test(arguments: [0, -1, 65536, 100_000, Int.max, Int.min])
    func rejectsPortsOutOfRange(_ port: Int) {
        #expect(isInvalid(Device(name: "x", host: "h", port: port), field: .port))
    }

    @Test(arguments: [1, 22, 2222, 65535])
    func acceptsPortsInRange(_ port: Int) throws {
        #expect(try args(Device(name: "x", host: "h", port: port)).prefix(2) == ["-p", String(port)])
    }

    @Test(arguments: [
        "-oProxyCommand=x", "-F", "a b", "a\nb", "a;b", "a*", "a?", "!a", "a,b", "a@b", "ssh://a", "%h", "a/b",
        "a:b", "a$b", "a'b", "a\"b", "a`b`", "a\u{0}", String(repeating: "a", count: 129),
    ])
    func rejectsHostileAliases(_ alias: String) {
        #expect(isInvalid(Device(name: "x", sshAlias: alias), field: .sshAlias),
                "alias \(alias.debugDescription) should be rejected")
    }

    @Test(arguments: ["pi", "home-vps", "my_box", "box.lan", "Box2"])
    func acceptsAliases(_ alias: String) throws {
        #expect(try args(Device(name: "x", sshAlias: alias)) == ["--", alias])
    }

    @Test func invalidHostBlocksEvenWhenAliasIsSet() {
        #expect(isInvalid(Device(name: "x", host: "-oProxyCommand=x", sshAlias: "ok"), field: .host))
    }

    // MARK: - Identity file

    @Test func identityPathExpansion() {
        let expand = { DeviceValidator.expandIdentityPath($0, homeDirectory: "/Users/tester") }
        #expect(expand("~/.ssh/id_ed25519") == .success("/Users/tester/.ssh/id_ed25519"))
        #expect(expand("/opt/keys/k") == .success("/opt/keys/k"))
        #expect(expand("/path with spaces/k") == .success("/path with spaces/k"))
        for bad in ["relative/key", "id_rsa", "-i", "~bob/.ssh/k", "/k\n", "/a\u{0}b", "/k%h", "/k${HOME}", ""] {
            if case .success = expand(bad) { Issue.record("identity \(bad.debugDescription) should be rejected") }
        }
    }

    @Test func identityIsNeverAnOption() throws {
        let a = try args(Device(name: "x", host: "h", identityFile: "~/k"))
        let index = try #require(a.firstIndex(of: "-i"))
        #expect(a[index + 1].hasPrefix("/"))
    }

    @Test func identityRequiredToExistIsNotChecked() throws {
        // Existence is the UI's business (a warning); validation does not touch the file system.
        #expect(try args(Device(name: "x", host: "h", identityFile: "/nonexistent/\(UUID().uuidString)")).contains("-i"))
    }

    // MARK: - Remote directory

    @Test func remoteDirectoryOnPOSIXHost() throws {
        let device = Device(name: "x", osLabel: "Linux", host: "h", remoteDirectory: "/srv/app")
        #expect(try args(device) == ["-p", "22", "-t", "--", "h", #"cd '/srv/app' && exec "${SHELL:-/bin/sh}" -l"#])
    }

    @Test func remoteDirectoryWithAlias() throws {
        let device = Device(name: "x", osLabel: "macOS", sshAlias: "mini", remoteDirectory: "~/code")
        #expect(try args(device) == ["-t", "--", "mini", #"cd 'code' && exec "${SHELL:-/bin/sh}" -l"#])
    }

    @Test func remoteDirectoryIgnoredOnNonPOSIXHosts() throws {
        for label in ["Windows", "windows 11", "", "Other", "Linux-ish"] {
            let device = Device(name: "x", osLabel: label, host: "h", remoteDirectory: "/srv")
            #expect(try args(device) == ["-p", "22", "--", "h"])
            #expect(DeviceValidator.issues(for: device).contains { $0.field == .remoteDirectory && $0.severity == .warning })
        }
    }

    @Test func remoteDirectoryQuotingNeutralisesShellSyntax() throws {
        let cases: [(String, String)] = [
            ("/a b", "'/a b'"),
            ("/srv/app-1.2_x", "'/srv/app-1.2_x'"),
            ("-rf", "'./-rf'"),
            ("~/my dir", "'my dir'"),
        ]
        for (input, expected) in cases {
            #expect(DeviceValidator.remoteDirectoryOperand(input) == .success(expected))
        }
    }

    /// Quoting alone is only safe for POSIX login shells (fish and csh parse single
    /// quotes differently), so shell syntax is rejected instead of quoted.
    @Test func remoteDirectoryRejectsShellMetacharacters() {
        for bad in ["/it's", "/$(rm -rf ~)", "/`id`", "/a;b", "/a&&b", "/a|b", "/${HOME}", "/'; exec sh; '",
                    #"\'; touch PWNED; #"#, #"/a\b"#, #"/a"b"#, "/a!b", "/a>b", "/a<b", "/(a)", "/{a}", "/a*", "/a?", "/a#b"] {
            if case .success = DeviceValidator.remoteDirectoryOperand(bad) {
                Issue.record("accepted \(bad)")
            }
            #expect(isInvalid(Device(name: "x", osLabel: "Linux", host: "h", remoteDirectory: bad), field: .remoteDirectory))
        }
    }

    @Test func posixQuoteStillEscapesSingleQuotes() {
        #expect(POSIXShell.quote("it's") == #"'it'\''s'"#)
    }

    @Test func remoteDirectoryRejectsControlCharacters() {
        for bad in ["/a\nb", "/a\rb", "/a\u{0}b", "/a\u{1B}[2J", "~bob/x"] {
            if case .success = DeviceValidator.remoteDirectoryOperand(bad) {
                Issue.record("remote directory \(bad.debugDescription) should be rejected")
            }
            #expect(isInvalid(Device(name: "x", osLabel: "Linux", host: "h", remoteDirectory: bad), field: .remoteDirectory))
        }
    }

    @Test func homeRemoteDirectoryAddsNoCommand() throws {
        #expect(try args(Device(name: "x", osLabel: "Linux", host: "h", remoteDirectory: "~")) == ["-p", "22", "--", "h"])
    }

    @Test func posixQuoteRoundTripsThroughShell() throws {
        // Ask a real POSIX shell (locally, no network) to print the quoted word back.
        for raw in ["plain", "a b", "it's", "$(echo pwned)", "`echo pwned`", "'; echo pwned; '", "\\", "*", "~"] {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", "printf '%s' " + POSIXShell.quote(raw)]
            let pipe = Pipe()
            process.standardOutput = pipe
            try process.run()
            process.waitUntilExit()
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            #expect(output == raw)
        }
    }

    // MARK: - Display

    @Test func displayStringQuotesForReading() throws {
        let device = Device(name: "x", host: "raspberrypi.local", username: "pi", port: 2222)
        #expect(SSHCommand.displayString(try args(device)) == "ssh -p 2222 -l pi -- raspberrypi.local")
        let remote = Device(name: "x", osLabel: "Linux", host: "h", remoteDirectory: "/a b")
        #expect(SSHCommand.displayString(try args(remote)) ==
                #"ssh -p 22 -t -- h 'cd '\''/a b'\'' && exec "${SHELL:-/bin/sh}" -l'"#)
    }
}
