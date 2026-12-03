// How the screens name a server: by the kind that was installed
// ("Jellyfin", "Navidrome", "Gonic") and its version, never by the API it
// speaks ("Subsonic API", "OpenSubsonic"), which nobody set up by that name.
// The server's own name ("Home Music"; a Subsonic server has none, so its
// host) is for the
// sign-in screen and Settings; elsewhere "your Jellyfin server", "your
// Navidrome server".

import Foundation
import JukeboxKit

extension ServerKind {
    /// What a capped stream or a download is converted to: Jellyfin makes
    /// AAC, a Subsonic server MP3 (JukeboxKit asks it for MP3, since
    /// Navidrome's own choice, Ogg Opus, does not play on the phone;
    /// docs/SERVERS.md, "Streaming, measured"), Plex MP3 too (its
    /// transcoder's progressive MP3, "Plex"). Emby makes AAC as Jellyfin
    /// does (HLS when capped, m4a for a download; "Emby").
    var convertedFormat: String {
        switch self {
        case .jellyfin, .emby: "AAC"
        case .subsonic, .plex: "MP3"
        }
    }
}

extension StreamQuality {
    /// What a quality picker offers: Efficient only where the server makes
    /// Opus (`app.can(.opusStream)`), as every option that depends on the
    /// server is offered only where that server has it.
    static func offered(opus: Bool) -> [StreamQuality] {
        allCases.filter { $0 != .efficient || opus }
    }

    /// A kept Efficient on a server without Opus reads as Low, which is
    /// what it plays as there (the same 128 kbit/s, StreamQuality).
    func shown(opus: Bool) -> StreamQuality {
        self == .efficient && !opus ? .low : self
    }

    /// The footer's sentence about Efficient, where it is offered.
    static let efficientNote = " Efficient makes Opus instead, at half of Normal's data."
}

enum ServerWords {
    /// "Jellyfin 12.4.0", "Navidrome 0.64.2": the kind and its version,
    /// without the build Navidrome adds in brackets ("0.64.2 (10114574)").
    /// The kind alone when the version is not known (a sign-in kept by the
    /// Jellyfin-only app, until the server has been asked).
    static func product(_ kind: ServerKind, version: String) -> String {
        let shown = shortVersion(version)
        guard !shown.isEmpty else { return kind.displayName }
        return "\(kind.displayName) \(shown)"
    }

    /// "Home Music", or a Subsonic server's host: what an account's row
    /// and its messages call its server.
    static func name(of account: ServerCredentials) -> String {
        return account.serverName.isEmpty ? (account.serverURL.host ?? account.serverURL.absoluteString) : account.serverName
    }

    /// "On Jellyfin and Navidrome": the last quiet line of a song's or an
    /// album's menu while several accounts are on (docs/MULTI-SERVER.md,
    /// section 8), with LibraryStore.accountNames. Nil for none.
    static func onServers(_ names: [String]) -> String? {
        guard !names.isEmpty else { return nil }
        // English as the rest of the screen, whatever language the system speaks.
        let list = names.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
        return String(localized: "On \(list)")
    }

    /// "on Navidrome": a playlist's facts, "12 songs · on Navidrome", while
    /// several accounts are on; a playlist lives on one server.
    static func onServer(_ name: String) -> String {
        String(localized: "on \(name)")
    }

    /// The station's thumbs-down, one word on every client: Linux's, since
    /// it says what happens to this song.
    static var notThis: String { String(localized: "Not This") }
    /// The same, given: tapped again, taken back.
    static var notThisUndo: String { String(localized: "Not This (Undo)") }

    /// Settings' word on Playback Reporting, under the server, on Jellyfin
    /// and Emby only (the plugin is theirs): whether Jukebox found it and
    /// what it is for.
    static func playbackReportingNote(_ account: ServerCredentials) -> String? {
        guard account.kind == .jellyfin || account.kind == .emby else { return nil }
        if account.capabilities.contains(.playbackReporting) {
            return String(localized: "Playback Reporting is installed: On Your Jukebox counts every play, from every device.")
        }
        return String(localized: "Playback Reporting was not found, or this account may not read it (it takes an administrator). With the plugin installed, On Your Jukebox counts every device; until then, only this one.")
    }

    /// The server's own mark, as the sign-in page shows them all: on an
    /// account's card and at the end of the address as it is recognised,
    /// the way a card number shows its card's brand while it is typed. The
    /// asset "Server" and this name on
    /// Apple, docs/brand/servers' file on Linux (SignInPage.logoFile). A
    /// Subsonic server with no mark of its own (Gonic, Ampache, one that
    /// does not say) shows Subsonic's.
    static func logo(_ kind: ServerKind) -> String {
        switch kind {
        case .jellyfin: "Jellyfin"
        case .emby: "Emby"
        case .plex: "Plex"
        case .subsonic(flavour: .navidrome): "Navidrome"
        case .subsonic: "Subsonic"
        }
    }

    /// Whether an address being typed is whole enough to ask while typing
    /// (the mark at the field's end): a name with a dot, a port, an IP
    /// address or localhost, so "jel" on its way to "jellyfin.example.com"
    /// asks nobody.
    static func looksLikeAddress(_ typed: String) -> Bool {
        guard let url = MusicServers.candidateAddresses(for: typed).first, let host = url.host else { return false }
        return host.contains(".") || host.contains(":") || host == "localhost" || url.port != nil
    }

    /// An account's server's logo.
    static func logo(of account: ServerCredentials) -> String {
        logo(account.kind)
    }

    static func shortVersion(_ version: String) -> String {
        var shown = version.trimmingCharacters(in: .whitespacesAndNewlines)
        if let bracket = shown.firstIndex(of: "(") {
            shown = String(shown[..<bracket]).trimmingCharacters(in: .whitespaces)
        }
        return shown
    }
}
