import Foundation
import Testing
@testable import DeskCore

@Suite struct SpotifyPlaybackTests {
    @Test func parsesAPlayingTrack() {
        let p = SpotifyPlayback.parse("playing\nSong\nArtist\nAlbum\nhttps://i.scdn.co/image/abc\n")
        #expect(p == SpotifyPlayback(isPlaying: true, title: "Song", artist: "Artist", album: "Album",
                                     artworkURL: URL(string: "https://i.scdn.co/image/abc")))
    }

    @Test func pausedAndMissingArtwork() {
        let p = SpotifyPlayback.parse("paused\nSong\nArtist\nAlbum")
        #expect(p?.isPlaying == false)
        #expect(p?.artworkURL == nil)
    }

    @Test func noTrackIsNil() {
        #expect(SpotifyPlayback.parse("stopped") == nil)
        #expect(SpotifyPlayback.parse("") == nil)
        #expect(SpotifyPlayback.parse("paused\n\n\n\n") == nil)
    }

    @Test func artworkMustBeHTTPSOnSpotifyCDN() {
        #expect(SpotifyPlayback.artworkURL("https://i.scdn.co/image/x") != nil)
        #expect(SpotifyPlayback.artworkURL("http://i.scdn.co/image/x") == nil)
        #expect(SpotifyPlayback.artworkURL("https://evil.example/scdn.co") == nil)
        #expect(SpotifyPlayback.artworkURL("https://notscdn.co/x") == nil)
        #expect(SpotifyPlayback.artworkURL("file:///etc/passwd") == nil)
    }

    @Test func commandsAreFixedScripts() {
        #expect(SpotifyPlayback.Command.next.script == "tell application id \"com.spotify.client\" to next track")
    }
}
