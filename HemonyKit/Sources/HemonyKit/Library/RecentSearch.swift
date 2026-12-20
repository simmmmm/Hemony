// What search remembers, the same on every client: the item chosen (an
// artist, an album, a song, a playlist), not the letters typed to find it: Fleetwood Mac, not
// "fle". A search submitted without a choice keeps its text, as before.
// Ten, newest first, one list per account on the device.

import Foundation

public struct RecentSearch: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case text, artist, album, song, playlist
    }

    public var kind: Kind
    /// The item's id. `.text`: the text typed.
    public var id: String
    /// What the row says: the item's name, or the text.
    public var name: String
    /// An album's or a song's artists.
    public var subtitle: String?
    public var artwork: Artwork?

    public init(kind: Kind, id: String, name: String, subtitle: String? = nil, artwork: Artwork? = nil) {
        self.kind = kind
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.artwork = artwork
    }

    public static func text(_ typed: String) -> RecentSearch {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return RecentSearch(kind: .text, id: typed, name: typed)
    }

    public init(artist: Artist) {
        self.init(kind: .artist, id: artist.id, name: artist.name, artwork: artist.artwork)
    }

    public init(album: Album) {
        self.init(kind: .album, id: album.id, name: album.name, subtitle: album.artistLine, artwork: album.artwork)
    }

    public init(song: Track) {
        self.init(kind: .song, id: song.id, name: song.name, subtitle: song.artistLine, artwork: song.artwork)
    }

    public init(playlist: Playlist) {
        self.init(kind: .playlist, id: playlist.id, name: playlist.name, artwork: playlist.artwork)
    }

    /// The same search: same kind and id; text alike but for case and
    /// accents ("radiohead", "Radiohead").
    func isSame(as other: RecentSearch) -> Bool {
        guard kind == other.kind else { return false }
        guard kind == .text else { return id == other.id }
        return id.compare(other.id, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
}

public enum RecentSearches {
    public static let limit = 10

    /// The account's, newest first. Lists of typed text from before are
    /// read as `.text` items; one kept by the user's id alone (a Subsonic
    /// server's is the user's name, so two servers' "admin" shared one) is
    /// taken over once by the account that reads it.
    public static func load(for account: ServerCredentials?, defaults: UserDefaults = .standard) -> [RecentSearch] {
        let key = key(for: account)
        if let data = defaults.data(forKey: key) { return decode(data) }
        if let terms = defaults.stringArray(forKey: key) { return terms.map(RecentSearch.text) }
        guard let account, let old = defaults.stringArray(forKey: "recentSearches." + account.userID) else { return [] }
        let items = old.map(RecentSearch.text)
        save(items, for: account, defaults: defaults)
        defaults.removeObject(forKey: "recentSearches." + account.userID)
        return items
    }

    public static func save(_ items: [RecentSearch], for account: ServerCredentials?,
                            defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(Array(items.prefix(limit))), forKey: key(for: account))
    }

    /// `item` on top, the same search kept once, as last chosen or typed.
    public static func adding(_ item: RecentSearch, to items: [RecentSearch]) -> [RecentSearch] {
        guard !item.id.isEmpty else { return items }
        return Array(([item] + items.filter { !$0.isSame(as: item) }).prefix(limit))
    }

    /// Each entry on its own: one this build cannot read (a later build's,
    /// or a genre or a station an earlier one kept) is skipped, not the
    /// whole list.
    static func decode(_ data: Data) -> [RecentSearch] {
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return entries.compactMap(\.item)
    }

    private struct Entry: Decodable {
        let item: RecentSearch?
        init(from decoder: any Decoder) throws { item = try? RecentSearch(from: decoder) }
    }

    /// By the account's folder (its server's id and its user's), as its
    /// other files on the device are (AccountFiles); Accounts.swift removes
    /// it when the account goes.
    static func key(for account: ServerCredentials?) -> String {
        "recentSearches." + (account?.folder ?? "")
    }
}
