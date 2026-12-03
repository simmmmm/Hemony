// What is played but not counted: songs, albums and playlists the listener
// marked, and Private Listening, which counts nothing while it is on (on, off,
// or until the next restart). Christmas music is the usual case: played,
// but kept out of the scrobbles and the stats.
//
// Not counted means the server hears nothing of the play (so no play count,
// no scrobble from it, no Playback Reporting row) and the device keeps no
// memory of it (the history: the radio's learning, the clock, On Your Jukebox,
// the mixes). It still plays, queues and shows in this session's Up Next.
// The app asks `counts` in one place, PlayQueue.counts.

import Foundation

public struct NotCounted: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case song
        case album
        case playlist
    }

    public struct Item: Codable, Sendable, Hashable {
        public let kind: Kind
        /// A var so each account's own can be written under its server's id
        /// (AccountIDs.own).
        public var id: ItemID
        /// For Settings' list; the name when it was marked.
        public let name: String
        /// A song's or an album's key, learnt at a load while the id was
        /// still the server's (`relink`): by it the mark finds its song or
        /// album again when the server gives new ids. Nil until then, and
        /// for a playlist.
        public let stableKey: String?

        public init(kind: Kind, id: ItemID, name: String, stableKey: String? = nil) {
            self.kind = kind
            self.id = id
            self.name = name
            self.stableKey = stableKey
        }

        /// Unique in the list: a Subsonic server may give a song and an
        /// album the same id.
        public var key: String { "\(kind.rawValue):\(id)" }
    }

    /// Newest first.
    public private(set) var items: [Item] = []

    public init(items: [Item] = []) {
        self.items = items
    }

    public func contains(_ kind: Kind, _ id: ItemID) -> Bool {
        items.contains { $0.kind == kind && $0.id == id }
    }

    /// Marked as not counted (`counted` false), or counted again.
    public mutating func set(_ item: Item, counted: Bool) {
        items.removeAll { $0.kind == item.kind && $0.id == item.id }
        if !counted { items.insert(item, at: 0) }
    }

    /// The marks as kept, read a mark at a time: one of a kind this build
    /// does not know (a newer build's, after a downgrade) is passed over,
    /// not every mark lost, and comes back in `unknown` as it was, for
    /// `encoded(keeping:)` to write back. Nil when it is not marks at all.
    public static func decode(_ data: Data) -> (marks: NotCounted, unknown: [Data])? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let elements = object["items"] as? [Any] else { return nil }
        let read = StoredList.decode(Item.self, from: elements)
        return (NotCounted(items: read.items), read.unknown)
    }

    /// As kept: these marks, then the unknown ones as they were read.
    public func encoded(keeping unknown: [Data]) -> Data? {
        StoredList.elements(items, keeping: unknown).flatMap { try? JSONSerialization.data(withJSONObject: ["items": $0]) }
    }

    /// The marks on a newly loaded library: each by its id, else by its
    /// key, so a mark follows its song or album when the server gives new
    /// ids (a library added again, a Navidrome import), and an album mark
    /// follows the album when another of its parts becomes the one whose id
    /// it has (AlbumMerge.combine). Settings and the album's page then show
    /// what `counts` does. A mark found neither way stays as it was. Whether
    /// any changed, for the app to save them.
    public mutating func relink(snapshot: LibrarySnapshot, albums: [Album]) -> Bool {
        guard !snapshot.isEmpty else { return false }
        let index = snapshot.index
        /// Title, first album artist and year: two albums of one name and
        /// artist ("Peter Gabriel") are told apart by their year, and a key
        /// two albums share finds neither.
        func albumKey(_ album: Album) -> String? {
            AlbumMerge.key(album).map { "\($0)\u{1F}\(album.year.map(String.init) ?? "")" }
        }
        var albumOfID: [ItemID: Album] = [:]
        var albumOfKey: [String: Album] = [:]
        var shared = Set<String>()
        if items.contains(where: { $0.kind == .album }) {
            for album in albums {
                for id in [album.id] + (album.mergedIDs ?? []) where albumOfID[id] == nil { albumOfID[id] = album }
                guard let key = albumKey(album) else { continue }
                if albumOfKey[key] == nil { albumOfKey[key] = album } else { shared.insert(key) }
            }
        }
        var changed = false
        var seen = Set<String>()
        items = items.compactMap { item -> Item? in
            var found: (id: ItemID, key: String?)?
            switch item.kind {
            case .song:
                let t = index.trackByID[item.id]
                    ?? item.stableKey.flatMap { index.songByKey[$0] }.map { index.songTracks[$0][0] }
                found = t.map { (id: snapshot.tracks[$0].id, key: LibrarySnapshot.Index.songKey(of: snapshot.tracks[$0])) }
            case .album:
                let album = albumOfID[item.id]
                    ?? item.stableKey.flatMap { shared.contains($0) ? nil : albumOfKey[$0] }
                found = album.map { (id: $0.id, key: albumKey($0)) }
            case .playlist:
                break
            }
            var kept = item
            if let found, found.id != item.id || found.key != item.stableKey {
                kept = Item(kind: item.kind, id: found.id, name: item.name, stableKey: found.key)
                changed = true
            }
            // Two marks that are one song or album now: the newest stays.
            guard seen.insert(kept.key).inserted else {
                changed = true
                return nil
            }
            return kept
        }
        return changed
    }

    /// Whether a play of `track` counts: not when the song, its album, or
    /// the playlist it was played from is marked.
    public func counts(_ track: Track, playlistID: ItemID?) -> Bool {
        if contains(.song, track.id) { return false }
        if let album = track.albumID, contains(.album, album) { return false }
        if let playlistID, contains(.playlist, playlistID) { return false }
        return true
    }
}

/// Private Listening: nothing counts while it is on. `untilRestart` is
/// never kept, so the next launch counts again.
public enum PrivateListening: String, Codable, Sendable, CaseIterable {
    case off
    case on
    case untilRestart

    /// What may be kept across launches: only `on`.
    public static func restored(_ saved: String?) -> PrivateListening {
        saved == PrivateListening.on.rawValue ? .on : .off
    }
}
