import Foundation

/// What the Spotify desktop app is playing, as reported by the app itself over
/// AppleScript. desk never talks to Spotify's servers or needs a Spotify login.
public struct SpotifyPlayback: Equatable, Sendable {
    public var isPlaying: Bool
    public var title: String
    public var artist: String
    public var album: String
    /// Cover art address, kept only when it is an https address on Spotify's image CDN.
    public var artworkURL: URL?

    public static let bundleIdentifier = "com.spotify.client"

    /// AppleScript that prints five lines: state, title, artist, album, artwork URL.
    /// A constant: nothing is ever interpolated into it.
    public static let queryScript = """
        tell application id "com.spotify.client"
            set s to (player state as text)
            try
                set t to current track
                return s & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (album of t) & linefeed & (artwork url of t)
            on error
                return s
            end try
        end tell
        """

    public enum Command: String, Sendable, CaseIterable {
        case playPause = "playpause"
        case next = "next track"
        case previous = "previous track"

        public var script: String { "tell application id \"com.spotify.client\" to \(rawValue)" }
    }

    /// Parses `queryScript` output. Nil when there is no current track.
    public static func parse(_ output: String) -> SpotifyPlayback? {
        let lines = output.split(separator: "\n", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard lines.count >= 4, !lines[1].isEmpty else { return nil }
        return SpotifyPlayback(isPlaying: lines[0] == "playing", title: lines[1], artist: lines[2],
                               album: lines[3], artworkURL: lines.count > 4 ? artworkURL(lines[4]) : nil)
    }

    static func artworkURL(_ string: String) -> URL? {
        guard let url = URL(string: string), url.scheme == "https", let host = url.host?.lowercased(),
              host == "scdn.co" || host.hasSuffix(".scdn.co") || host.hasSuffix(".spotifycdn.com") else { return nil }
        return url
    }
}
