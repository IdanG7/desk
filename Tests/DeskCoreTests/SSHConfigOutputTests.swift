import Foundation
import Testing
@testable import DeskCore

@Suite struct SSHConfigOutputTests {
    @Test func directHostAndPort() {
        let output = """
        user someone
        hostname pi.example.lan
        port 2222
        identityfile ~/.ssh/id_ed25519
        proxyusefdpass no
        """
        #expect(SSHConfigOutput.parse(output) == .direct(host: "pi.example.lan", port: 2222))
    }

    @Test func missingPortDefaultsTo22() {
        #expect(SSHConfigOutput.parse("hostname 192.168.1.20\n") == .direct(host: "192.168.1.20", port: 22))
    }

    @Test func proxyJumpOrCommandIsNotProbedDirectly() {
        guard case .indeterminate = SSHConfigOutput.parse("hostname inner\nport 22\nproxyjump bastion\n") else {
            Issue.record("ProxyJump should be indeterminate"); return
        }
        guard case .indeterminate = SSHConfigOutput.parse("hostname inner\nproxycommand nc %h %p\n") else {
            Issue.record("ProxyCommand should be indeterminate"); return
        }
        #expect(SSHConfigOutput.parse("hostname h\nproxycommand none\nproxyjump none\n") == .direct(host: "h", port: 22))
    }

    @Test func unsupportedResolvedAddressIsIndeterminate() {
        guard case .indeterminate = SSHConfigOutput.parse("hostname fe80::1%en0\nport 22\n") else {
            Issue.record("zone id should be indeterminate"); return
        }
        guard case .indeterminate = SSHConfigOutput.parse("hostname -oProxyCommand=x\n") else {
            Issue.record("option-like hostname should be indeterminate"); return
        }
    }

    @Test func garbageIsRejected() {
        #expect(SSHConfigOutput.parse("") == nil)
        #expect(SSHConfigOutput.parse("hostname\n") == nil)
        #expect(SSHConfigOutput.parse("hostname h\nport 0\n") == nil)
        #expect(SSHConfigOutput.parse("hostname h\nport abc\n") == nil)
    }

    @Test func firstValueWinsAndKeysAreCaseInsensitive() {
        #expect(SSHConfigOutput.parse("HostName a\nhostname b\nPort 2\n") == .direct(host: "a", port: 2))
    }

    @Test func realSSHOutputForUnknownAliasParses() throws {
        // `ssh -G` evaluates configuration only; it makes no network connection. `-F /dev/null`
        // keeps the test hermetic (no user or system config). A made-up alias falls through
        // to hostname = alias. Skipped if the system ssh is missing.
        guard FileManager.default.isExecutableFile(atPath: SSHCommand.executablePath) else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: SSHCommand.executablePath)
        process.arguments = ["-G", "-F", "/dev/null", "--", "desk-test-alias-that-does-not-exist"]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let result = SSHConfigOutput.parse(String(decoding: data, as: UTF8.self))
        #expect(result == .direct(host: "desk-test-alias-that-does-not-exist", port: 22))
    }
}
