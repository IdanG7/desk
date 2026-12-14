import Foundation
import Testing
@testable import DeskCore

@Suite struct ScratchpadTests {
    private func tempDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-scratchpad-tests-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func missingFileIsEmptyNote() throws {
        let store = ScratchpadStore(directory: tempDirectory())
        #expect(try store.load(UUID()) == "")
    }

    @Test func roundTripPreservesUnicodeAndEmoji() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ScratchpadStore(directory: dir)
        let id = UUID()
        let text = "héllo wörld\n日本語 — “quotes” 👩🏽‍💻🚀\n\ttabbed  \n"
        try store.save(text, for: id)
        #expect(try store.load(id) == text)
    }

    @Test func overwriteReplacesContent() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ScratchpadStore(directory: dir)
        let id = UUID()
        try store.save("a long first version of the note", for: id)
        try store.save("short", for: id)
        #expect(try store.load(id) == "short")
        try store.save("", for: id)
        #expect(try store.load(id) == "")
    }

    @Test func saveCreatesNestedDirectory() throws {
        let root = tempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScratchpadStore(directory: root.appendingPathComponent("a/b/scratchpads", isDirectory: true))
        let id = UUID()
        try store.save("x", for: id)
        #expect(FileManager.default.fileExists(atPath: store.url(for: id).path))
    }

    @Test func instancesAreIndependentAndNamedByID() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ScratchpadStore(directory: dir)
        let a = UUID(), b = UUID()
        try store.save("one", for: a)
        try store.save("two", for: b)
        #expect(try store.load(a) == "one")
        #expect(try store.load(b) == "two")
        #expect(store.url(for: a).lastPathComponent == a.uuidString + ".txt")
    }

    @Test func invalidUTF8Throws() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ScratchpadStore(directory: dir)
        let id = UUID()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data([0xff, 0xfe, 0xfd]).write(to: store.url(for: id))
        #expect(throws: ScratchpadStore.StoreError.self) { try store.load(id) }
    }

    @Test func configDefaultsAndClamping() throws {
        let c = try JSONDecoder().decode(ScratchpadConfig.self, from: Data("{}".utf8))
        #expect(c == ScratchpadConfig())
        let big = try JSONDecoder().decode(ScratchpadConfig.self, from: Data(#"{"fontSize":500,"monospaced":true}"#.utf8))
        #expect(big.fontSize == ScratchpadConfig.fontSizeRange.upperBound && big.monospaced)
    }
}
