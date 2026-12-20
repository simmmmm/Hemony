// The same music on two servers as one library (docs/MULTI-SERVER.md,
// "Identity" and "Step 2"). The same album on two servers shows as one.
//
// The input is each account's library, tagged (MergedServer, Retag) and
// already put back together on its own (AlbumMerge), in the accounts' order
// in Settings. Never the joined list through AlbumMerge: that joins on title
// and year alone and drops a second server's songs as duplicates, where here
// they are copies.
//
// The rule is strict, since a wrong merge hides music:
// - an artist: the same name key (NameKey.artist), as the index does;
// - an album: AlbumMerge's key (title and first album artist), years that
//   agree (equal, or one has none), and at least half of the smaller one's
//   songs the same;
// - a song: in such an album, the same disc (none is 1), track number (none
//   is 0), title key (NameKey.title) and length within 2 s.
// Never two items of one account, and at most one copy per account. A song
// only one side has (a bonus track) stays, in the merged album. Songs
// outside an album are not matched.
//
// The first account's item is the one shown, with its id and its cover;
// the others become its copies. Counts merge as section 3 says: plays
// added up (each server counts only what it streamed), last played the
// latest, added the earliest, a favourite on any copy, the rest from the
// first copy that has it.

import Foundation

public enum LibraryMerge {
    public struct Library: Sendable {
        public var tracks: [Track]
        public var albums: [Album]
        public var artists: [Artist]

        public init(tracks: [Track] = [], albums: [Album] = [], artists: [Artist] = []) {
            self.tracks = tracks
            self.albums = albums
            self.artists = artists
        }
    }

    public struct Merged: Sendable {
        /// Each song, album and artist once.
        public var library: Library
        /// A song on two or more servers: every copy's id, the shown one
        /// first, in the accounts' order. Which one plays is section 4's.
        /// A merged album or artist: the shown id, then every id that went
        /// into it, in the accounts' order (an album's later parts by
        /// AlbumMerge too): what a favourite and `can(_:for:)` ask. Not
        /// Album.mergedIDs: it holds the shown account's own parts too.
        public var copies: [ItemID: [ItemID]]
        /// Every id that went into another (a song's copy, an album, an
        /// artist) and the id it went into: a queue, a download, a history
        /// event or a station that names one finds the item.
        public var mergedInto: [ItemID: ItemID]
    }

    /// The libraries as one. One library (one account on) comes back as it
    /// is, nothing copied.
    public static func merge(_ libraries: [Library]) -> Merged {
        guard libraries.count > 1 else {
            return Merged(library: libraries.first ?? Library(), copies: [:], mergedInto: [:])
        }
        var state = State()
        for (account, library) in libraries.enumerated() {
            state.addArtists(library.artists, account: account)
            state.add(library, account: account)
        }
        return state.finish()
    }

    /// A song of a merged album, where a later account's copy can land.
    struct Slot {
        let disc: Int
        let number: Int
        let duration: TimeInterval
        var title: String?
        /// Where the shown song is in the output.
        let out: Int
        var accounts: [Int]
    }

    struct Cluster {
        var year: Int?
        /// Where the shown album is in the output.
        let out: Int
        var accounts: [Int]
        var slots: [Slot] = []
    }

    struct State {
        var tracks: [Track] = []
        var albums: [Album] = []
        var artists: [Artist] = []
        var copies: [ItemID: [ItemID]] = [:]
        var mergedInto: [ItemID: ItemID] = [:]
        /// An album's and an artist's copies, apart from the songs' until
        /// `finish`: a Subsonic song and album may share an id, and the
        /// song's list wins.
        var itemCopies: [ItemID: [ItemID]] = [:]

        var artistByKey: [String: (out: Int, accounts: [Int])] = [:]
        var clusters: [Cluster] = []
        var clustersByKey: [String: [Int]] = [:]
        var mergedAlbums = Set<Int>()

        mutating func addArtists(_ list: [Artist], account: Int) {
            for artist in list {
                let key = artist.key
                if let kept = artistByKey[key], !kept.accounts.contains(account) {
                    artistByKey[key]?.accounts.append(account)
                    var whole = artists[kept.out]
                    whole.isFavorite = whole.isFavorite || artist.isFavorite
                    for genre in artist.genres where !whole.genres.contains(genre) { whole.genres.append(genre) }
                    // Two servers' counts overlap: the larger is the nearer.
                    whole.albumCount = max(whole.albumCount ?? 0, artist.albumCount ?? 0)
                    whole.songCount = max(whole.songCount ?? 0, artist.songCount ?? 0)
                    whole.overview = whole.overview ?? artist.overview
                    artists[kept.out] = whole
                    mergedInto[artist.id] = whole.id
                    itemCopies[whole.id, default: [whole.id]].append(artist.id)
                } else {
                    if artistByKey[key] == nil { artistByKey[key] = (artists.count, [account]) }
                    artists.append(artist)
                }
            }
        }

        func artistID(_ id: ItemID?) -> ItemID? {
            guard let id else { return nil }
            return mergedInto[id] ?? id
        }

        func remapped(_ ref: ArtistRef) -> ArtistRef {
            ArtistRef(id: artistID(ref.id), name: ref.name)
        }

        mutating func add(_ library: Library, account: Int) {
            var songsByAlbum: [ItemID: [Int]] = [:]
            for (i, track) in library.tracks.enumerated() {
                if let album = track.albumID { songsByAlbum[album, default: []].append(i) }
            }

            // The albums first: each joins an earlier account's or starts its own.
            var clusterOf: [ItemID: Int] = [:]
            /// A song of this account that is a copy: the slot it went to.
            var copyOf: [Int: (cluster: Int, slot: Int)] = [:]
            for album in library.albums {
                let songs = songsByAlbum[album.id] ?? []
                let key = AlbumMerge.key(album)
                var joined: Int?
                for c in key.flatMap({ clustersByKey[$0] }) ?? [] {
                    guard !clusters[c].accounts.contains(account),
                          clusters[c].year == nil || album.year == nil || clusters[c].year == album.year,
                          let pairs = match(songs, of: library.tracks, in: c) else { continue }
                    joined = c
                    for (song, slot) in pairs {
                        copyOf[song] = (c, slot)
                        clusters[c].slots[slot].accounts.append(account)
                    }
                    break
                }
                if let c = joined {
                    clusters[c].accounts.append(account)
                    clusters[c].year = clusters[c].year ?? album.year
                    clusterOf[album.id] = c
                    mergedAlbums.insert(c)
                    var whole = albums[clusters[c].out]
                    whole.isFavorite = whole.isFavorite || album.isFavorite
                    whole.playCount += album.playCount
                    whole.lastPlayed = [whole.lastPlayed, album.lastPlayed].compactMap { $0 }.max()
                    whole.dateAdded = [whole.dateAdded, album.dateAdded].compactMap { $0 }.min()
                    whole.rating = whole.rating ?? album.rating
                    whole.normalizationGain = whole.normalizationGain ?? album.normalizationGain
                    whole.year = whole.year ?? album.year
                    for genre in album.genres where !whole.genres.contains(genre) { whole.genres.append(genre) }
                    whole.mergedIDs = (whole.mergedIDs ?? []) + [album.id] + (album.mergedIDs ?? [])
                    albums[clusters[c].out] = whole
                    mergedInto[album.id] = whole.id
                    for other in album.mergedIDs ?? [] { mergedInto[other] = whole.id }
                    itemCopies[whole.id, default: [whole.id]] += [album.id] + (album.mergedIDs ?? [])
                } else {
                    var own = album
                    own.artists = own.artists.map(remapped)
                    let c = clusters.count
                    clusters.append(Cluster(year: album.year, out: albums.count, accounts: [account]))
                    if let key { clustersByKey[key, default: []].append(c) }
                    clusterOf[album.id] = c
                    albums.append(own)
                }
            }

            // Then the songs, in this account's order: a copy goes into its
            // shown song, the rest are added.
            for (i, track) in library.tracks.enumerated() {
                if let hit = copyOf[i] {
                    let out = clusters[hit.cluster].slots[hit.slot].out
                    tracks[out] = Self.combined(tracks[out], track)
                    copies[tracks[out].id, default: [tracks[out].id]].append(track.id)
                    mergedInto[track.id] = tracks[out].id
                    continue
                }
                var own = track
                own.artists = own.artists.map(remapped)
                own.albumArtist = own.albumArtist.map(remapped)
                own.credits = own.credits?.map { Credit(role: $0.role, artist: remapped($0.artist), instrument: $0.instrument) }
                if let album = track.albumID, let c = clusterOf[album] {
                    let shown = albums[clusters[c].out]
                    if shown.id != album {
                        // A bonus track: in the merged album, under its cover.
                        own.albumID = shown.id
                        own.albumImageTag = shown.imageTag
                    }
                    clusters[c].slots.append(Slot(disc: track.discNumber ?? 1, number: track.trackNumber ?? 0,
                                                  duration: track.duration, title: nil, out: tracks.count,
                                                  accounts: [account]))
                }
                tracks.append(own)
            }
        }

        /// This album's songs against a merged album's: each song's slot
        /// when at least half of the smaller one's songs are the same; nil
        /// otherwise, and for an album without songs.
        mutating func match(_ songs: [Int], of list: [Track], in c: Int) -> [(song: Int, slot: Int)]? {
            let slotCount = clusters[c].slots.count
            guard !songs.isEmpty, slotCount > 0 else { return nil }
            var taken = Set<Int>()
            var pairs: [(song: Int, slot: Int)] = []
            for song in songs {
                let track = list[song]
                let disc = track.discNumber ?? 1, number = track.trackNumber ?? 0
                var title: String?
                for s in 0..<slotCount where !taken.contains(s) {
                    let slot = clusters[c].slots[s]
                    // The cheap tests first; the title key only for the few left.
                    guard slot.disc == disc, slot.number == number, abs(slot.duration - track.duration) <= 2 else { continue }
                    if title == nil { title = NameKey.title(track.name) }
                    if slot.title == nil { clusters[c].slots[s].title = NameKey.title(tracks[slot.out].name) }
                    guard clusters[c].slots[s].title == title else { continue }
                    taken.insert(s)
                    pairs.append((song, s))
                    break
                }
            }
            guard !pairs.isEmpty, pairs.count * 2 >= min(songs.count, slotCount) else { return nil }
            return pairs
        }

        /// The shown song with a copy's counts in it (section 3, "Merged value").
        static func combined(_ shown: Track, _ copy: Track) -> Track {
            var whole = shown
            whole.playCount += copy.playCount
            whole.lastPlayed = [shown.lastPlayed, copy.lastPlayed].compactMap { $0 }.max()
            whole.dateAdded = [shown.dateAdded, copy.dateAdded].compactMap { $0 }.min()
            whole.isFavorite = shown.isFavorite || copy.isFavorite
            whole.rating = shown.rating ?? copy.rating
            whole.normalizationGain = shown.normalizationGain ?? copy.normalizationGain
            whole.albumNormalizationGain = shown.albumNormalizationGain ?? copy.albumNormalizationGain
            whole.credits = shown.credits ?? copy.credits
            whole.work = shown.work ?? copy.work
            whole.movement = shown.movement ?? copy.movement
            whole.moods = shown.moods ?? copy.moods
            whole.bpm = shown.bpm ?? copy.bpm
            return whole
        }

        /// A merged album's songs and length counted again: the copies are one song.
        mutating func finish() -> Merged {
            let ids = Set(mergedAlbums.map { albums[clusters[$0].out].id })
            var counted: [ItemID: (count: Int, duration: TimeInterval)] = [:]
            for track in tracks {
                guard let id = track.albumID, ids.contains(id) else { continue }
                counted[id, default: (0, 0)].count += 1
                counted[id, default: (0, 0)].duration += track.duration
            }
            for c in mergedAlbums {
                let out = clusters[c].out
                guard let own = counted[albums[out].id] else { continue }
                albums[out].trackCount = own.count
                albums[out].duration = own.duration
            }
            for (id, list) in itemCopies where copies[id] == nil { copies[id] = list }
            return Merged(library: Library(tracks: tracks, albums: albums, artists: artists),
                          copies: copies, mergedInto: mergedInto)
        }
    }
}

extension LibraryMerge {
    /// Which copy of a song plays (docs/MULTI-SERVER.md section 4). In
    /// order: one on this device, then one whose server answers, then one
    /// whose server has a home address (`ServerAddress.isHomeNetwork`, by
    /// its shape: asking the network may wait on a lookup, and this is
    /// asked as a song loads), then at Original a lossless container over
    /// a lossy one. Ties go to the first in `copies`, which is in the
    /// accounts' order in Settings. Nil for no copies.
    /// `address` is the copy's server address, nil when not known.
    public static func pick(_ copies: [Track], original: Bool, kept: (Track) -> Bool,
                            answers: (Track) -> Bool, address: (Track) -> URL?) -> Track? {
        let scores = copies.map { copy in
            (kept(copy) ? 8 : 0) + (answers(copy) ? 4 : 0)
                + (address(copy).map(ServerAddress.isHomeNetwork) == true ? 2 : 0)
                + (original && Lossless.isLossless(copy.container) ? 1 : 0)
        }
        guard let best = scores.max(), let at = scores.firstIndex(of: best) else { return nil }
        return copies[at]
    }
}
