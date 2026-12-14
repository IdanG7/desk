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

    /// AppleScript that prints state, title, artist, album and artwork URL separated by the
    /// ASCII record separator (30), which cannot be confused with text inside a title.
    /// A constant: nothing is ever interpolated into it.
    public static let queryScript = """
        if application id "com.spotify.client" is not running then return "stopped"
        tell application id "com.spotify.client"
            set s to (player state as text)
            set d to (character id 30)
            set n to ""
            set a to ""
            set al to ""
            set u to ""
            try
                set n to (name of current track)
            end try
            try
                set a to (artist of current track)
            end try
            try
                set al to (album of current track)
            end try
            try
                set u to (artwork url of current track)
            end try
            return s & d & n & d & a & d & al & d & u
        end tell
        """

    public enum Command: String, Sendable, CaseIterable {
        case playPause = "playpause"
        case next = "next track"
        case previous = "previous track"

        /// The running check comes first: a bare `tell` would launch Spotify, including
        /// straight after the user quit it.
        public var script: String {
            "if application id \"com.spotify.client\" is running then tell application id \"com.spotify.client\" to \(rawValue)"
        }
    }

    /// Parses `queryScript` output. Nil when there is no current track.
    public static func parse(_ output: String) -> SpotifyPlayback? {
        let lines = output.split(separator: "\u{1E}", omittingEmptySubsequences: false).map { field in
            String(String.UnicodeScalarView(field.unicodeScalars.map {
                CharacterSet.controlCharacters.contains($0) ? " " : $0
            })).trimmingCharacters(in: .whitespaces)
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
