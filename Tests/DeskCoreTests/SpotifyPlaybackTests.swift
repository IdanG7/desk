import Foundation
import Testing
@testable import DeskCore

@Suite struct SpotifyPlaybackTests {
    @Test func parsesAPlayingTrack() {
        let p = SpotifyPlayback.parse("playing\u{1E}Song\u{1E}Artist\u{1E}Album\u{1E}https://i.scdn.co/image/abc\n")
        #expect(p == SpotifyPlayback(isPlaying: true, title: "Song", artist: "Artist", album: "Album",
                                     artworkURL: URL(string: "https://i.scdn.co/image/abc")))
    }

    @Test func pausedAndMissingArtwork() {
        let p = SpotifyPlayback.parse("paused\u{1E}Song\u{1E}Artist\u{1E}Album")
        #expect(p?.isPlaying == false)
        #expect(p?.artworkURL == nil)
    }

    @Test func noTrackIsNil() {
        #expect(SpotifyPlayback.parse("stopped") == nil)
        #expect(SpotifyPlayback.parse("") == nil)
        #expect(SpotifyPlayback.parse("paused\u{1E}\u{1E}\u{1E}\u{1E}") == nil)
    }

    @Test func newlinesInsideATitleCannotShiftFields() {
        let p = SpotifyPlayback.parse("playing\u{1E}Line one\nhttps://evil.example/x\u{1E}Artist\u{1E}Album\u{1E}https://i.scdn.co/image/abc")
        #expect(p?.title == "Line one https://evil.example/x")
        #expect(p?.artist == "Artist")
        #expect(p?.artworkURL?.host == "i.scdn.co")
    }

    @Test func artworkMustBeHTTPSOnSpotifyCDN() {
        #expect(SpotifyPlayback.artworkURL("https://i.scdn.co/image/x") != nil)
        #expect(SpotifyPlayback.artworkURL("http://i.scdn.co/image/x") == nil)
        #expect(SpotifyPlayback.artworkURL("https://evil.example/scdn.co") == nil)
        #expect(SpotifyPlayback.artworkURL("https://notscdn.co/x") == nil)
        #expect(SpotifyPlayback.artworkURL("file:///etc/passwd") == nil)
    }

    @Test func commandsAreFixedScripts() {
        #expect(SpotifyPlayback.Command.next.script.hasSuffix("to next track"))
        #expect(SpotifyPlayback.Command.allCases.allSatisfy { $0.script.hasPrefix("if application id \"com.spotify.client\" is running then ") })
        #expect(SpotifyPlayback.queryScript.contains("is not running then return"))
    }
}
