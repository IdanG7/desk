import Foundation
import Testing
@testable import DeskCore

@Suite struct MediaLocationTests {
    func resolve(_ text: String) -> MediaLocation? { MediaLocation.resolve(text, homeDirectory: "/Users/tester") }

    @Test func webAddressesBecomeHTTPS() {
        #expect(resolve("https://www.youtube.com/watch?v=abc") == .web(URL(string: "https://www.youtube.com/watch?v=abc")!))
        #expect(resolve("  youtube.com/watch?v=abc ") == .web(URL(string: "https://youtube.com/watch?v=abc")!))
        #expect(resolve("http://example.com/v") == .web(URL(string: "https://example.com/v")!))
    }

    @Test func pathsBecomeFiles() {
        #expect(resolve("/Movies/a b.mp4") == .file(URL(fileURLWithPath: "/Movies/a b.mp4")))
        #expect(resolve("~/Movies/x.mov") == .file(URL(fileURLWithPath: "/Users/tester/Movies/x.mov")))
        #expect(resolve("file:///Movies/x.mp4") == .file(URL(fileURLWithPath: "/Movies/x.mp4")))
    }

    @Test func everythingElseIsRejected() {
        #expect(resolve("") == nil)
        #expect(resolve("some words") == nil)
        #expect(resolve("localhost") == nil)
        #expect(resolve("javascript:alert(1)") == nil)
        #expect(resolve("ftp://example.com/x") == nil)
        #expect(resolve("https://") == nil)
    }

    @Test func playableFilesAreKnownTypesOnly() {
        #expect(resolve("/a/b.MP4")?.isPlayableFile == true)
        #expect(resolve("/a/b.mkv")?.isPlayableFile == false)
        #expect(resolve("https://example.com/b.mp4")?.isPlayableFile == false)
    }

    @Test func navigationIsHTTPSOnly() {
        #expect(MediaLocation.allowsNavigation(to: URL(string: "https://example.com")!))
        #expect(MediaLocation.allowsNavigation(to: URL(string: "about:blank")!))
        #expect(!MediaLocation.allowsNavigation(to: URL(string: "http://example.com")!))
        #expect(!MediaLocation.allowsNavigation(to: URL(string: "file:///etc/passwd")!))
        #expect(!MediaLocation.allowsNavigation(to: URL(string: "javascript:alert(1)")!))
    }

    @Test func youTubeLinksBecomeTheEmbeddedPlayer() {
        func player(_ s: String) -> String { MediaLocation.playerURL(for: URL(string: s)!).absoluteString }
        let embed = "https://www.youtube.com/embed/aqz-KE-bpKQ?autoplay=1&playsinline=1&rel=0"
        #expect(player("https://www.youtube.com/watch?v=aqz-KE-bpKQ&t=10s") == embed)
        #expect(player("https://youtu.be/aqz-KE-bpKQ?si=x") == embed)
        #expect(player("https://m.youtube.com/shorts/aqz-KE-bpKQ") == embed)
        #expect(player("https://www.youtube.com/embed/aqz-KE-bpKQ") == embed)
        #expect(resolve("youtube.com/watch?v=aqz-KE-bpKQ&u=https://x.example") == .web(URL(string: "https://youtube.com/watch?v=aqz-KE-bpKQ&u=https://x.example")!))
        #expect(player("https://www.youtube.com/watch?v=bad\"id<script>") != embed)
        #expect(player("https://notyoutube.com/watch?v=aqz-KE-bpKQ") == "https://notyoutube.com/watch?v=aqz-KE-bpKQ")
        #expect(player("https://vimeo.com/123") == "https://vimeo.com/123")
    }

    @Test func configDefaults() throws {
        #expect(try JSONDecoder().decode(MediaConfig.self, from: Data("{}".utf8)) == MediaConfig())
    }
}
