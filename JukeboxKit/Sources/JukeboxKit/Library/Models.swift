// The library as Jukebox thinks of it: tracks, albums, artists, playlists
// and genres, made once, at the edge, from Jellyfin's BaseItemDto
// (Jellyfin/JellyfinDTO.swift) or Subsonic's Child, AlbumID3 and ArtistID3
// (Subsonic/SubsonicDTO.swift), so nothing above the clients reads a
// server's field names.
// Codable so the whole library can be kept on disk (LibraryCache) and opened
// at once on the next launch, before the server has answered.

import Foundation

public typealias ItemID = String

/// An image the server can draw at any size: the item that has it and the
/// server's key to the image. Jellyfin: the ImageTag, which changes when the
/// image does, so a cached copy is never stale. Subsonic: the coverArt id
/// (Navidrome's album covers carry a hash of the image in it, measured);
/// without one, the item's own id, which getCoverArt takes too.
public struct Artwork: Hashable, Codable, Sendable {
    public let itemID: ItemID
    public let tag: String?

    public init(itemID: ItemID, tag: String?) {
        self.itemID = itemID
        self.tag = tag
    }
}

/// An artist as a track or an album names it: Jellyfin gives the id when it
/// knows the artist as an item, which it nearly always does.
public struct ArtistRef: Hashable, Codable, Sendable {
    public let id: ItemID?
    public let name: String

    public init(id: ItemID?, name: String) {
        self.id = id
        self.name = name
    }

    /// The name as the radio and the matching with Last.fm compare it.
    public var key: String { NameKey.artist(name) }
}

public struct Track: Identifiable, Hashable, Codable, Sendable {
    public let id: ItemID
    public var name: String
    public var albumID: ItemID?
    public var albumName: String?
    /// The track's own performers, guests included (Jellyfin's ArtistItems).
    public var artists: [ArtistRef]
    /// The album's artist (the first of AlbumArtists): who a track is filed
    /// under, and the one the radio keeps apart.
    public var albumArtist: ArtistRef?
    public var genres: [String]
    public var year: Int?
    public var trackNumber: Int?
    public var discNumber: Int?
    /// Seconds.
    public var duration: TimeInterval
    public var imageTag: String?
    public var albumImageTag: String?
    public var isFavorite: Bool
    public var playCount: Int
    public var lastPlayed: Date?
    public var dateAdded: Date?
    /// The loudness gain to the ReplayGain 2.0 reference (-18 LUFS), in dB
    /// (negative: play softer): Jellyfin 10.9+'s NormalizationGain,
    /// OpenSubsonic's replayGain.trackGain.
    public var normalizationGain: Double?
    /// The same for the whole album the track is on, where the server
    /// sends it with the song (OpenSubsonic's replayGain.albumGain).
    /// Jellyfin keeps it on the album instead (`Album.normalizationGain`).
    /// PlayQueue plays an album heard as one at this, so its quiet songs
    /// stay quieter than its loud ones, as mastered.
    public var albumNormalizationGain: Double?
    /// Set when the track came from a playlist: what removing or moving it
    /// there needs. Jellyfin's PlaylistItemId; for Subsonic, which has none,
    /// "<songID>#<n>" (SubsonicClient.playlistTracks).
    public var playlistEntryID: String?
    /// The file's format as the server names it ("mp3", "flac", "opus"):
    /// Subsonic's `suffix`, Jellyfin's `Container` ("mov,mp4,m4a,…" for an
    /// M4A). Subsonic's decides which files are converted for AVPlayer;
    /// on both it says what a cast device is told it gets (`castURL`). Nil
    /// when unknown (a library cached before 17 November 2026, on Jellyfin).
    public var container: String?
    /// Plex's `Part.key`, the file's own path on the server
    /// ("/library/parts/123/1794611181/file.mp3"): what its stream and its
    /// download are, as the file is. Plex's part id is not the track's
    /// id, and the URL is made without asking the server. Nil elsewhere.
    public var fileKey: String?

    // What classical listeners need apart (the classical research, 14
    // November 2026). All optional, so a library kept on disk before them still
    // opens (LibraryCache), and nil where the server does not say: Jellyfin
    // 12.4 passes only the composer, Navidrome all of these.

    /// Composer, conductor, soloists with their instrument, lyricist,
    /// arranger: Navidrome's `contributors`, Jellyfin's People (composers
    /// only, and only for classical albums: JellyfinServer.allTracks).
    public var credits: [Credit]?
    /// The work this track is part of, as tagged (WORK, TIT1, ©wrk).
    /// Picard writes the movement's own work ("…, Op. 67: I. Allegro con
    /// brio"); `Classical.workPart(of:knownComposers:)` cuts it.
    public var work: String?
    /// The movement as tagged (MOVEMENTNAME, MVNM, ©mvn).
    public var movement: Movement?
    /// GROUPING as tagged; what it means varies by tagger.
    public var grouping: String?
    /// The disc's title (DISCSUBTITLE, TSST): an opera's act. Navidrome
    /// sends it with the album, so it is set only where the album came too.
    public var discTitle: String?
    /// The listener's stars, 1 to 5; nil when unrated or the server keeps
    /// none (`ServerCapability.rating`: Subsonic's `userRating`).
    public var rating: Int?
    /// The moods as tagged (MOOD), where the server passes them:
    /// OpenSubsonic's `moods`. Nil when none, never empty. The radio's
    /// `MoodEdges` reads them.
    public var moods: [String]?
    /// Beats a minute as tagged (BPM, TBPM): OpenSubsonic's `bpm`, whose 0
    /// means untagged and is nil here.
    public var bpm: Int?

    public init(id: ItemID, name: String, albumID: ItemID? = nil, albumName: String? = nil,
                artists: [ArtistRef] = [], albumArtist: ArtistRef? = nil, genres: [String] = [],
                year: Int? = nil, trackNumber: Int? = nil, discNumber: Int? = nil,
                duration: TimeInterval = 0, imageTag: String? = nil, albumImageTag: String? = nil,
                isFavorite: Bool = false, playCount: Int = 0, lastPlayed: Date? = nil,
                dateAdded: Date? = nil, normalizationGain: Double? = nil, playlistEntryID: String? = nil,
                container: String? = nil, credits: [Credit]? = nil, work: String? = nil,
                movement: Movement? = nil, grouping: String? = nil, discTitle: String? = nil,
                rating: Int? = nil, albumNormalizationGain: Double? = nil, moods: [String]? = nil, bpm: Int? = nil) {
        self.id = id
        self.name = name
        self.albumID = albumID
        self.albumName = albumName
        self.artists = artists
        self.albumArtist = albumArtist
        self.genres = genres
        self.year = year
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.duration = duration
        self.imageTag = imageTag
        self.albumImageTag = albumImageTag
        self.isFavorite = isFavorite
        self.playCount = playCount
        self.lastPlayed = lastPlayed
        self.dateAdded = dateAdded
        self.normalizationGain = normalizationGain
        self.albumNormalizationGain = albumNormalizationGain
        self.playlistEntryID = playlistEntryID
        self.container = container
        self.credits = credits
        self.work = work
        self.movement = movement
        self.grouping = grouping
        self.discTitle = discTitle
        self.rating = rating
        self.moods = moods
        self.bpm = bpm
    }

    /// Who is credited in `role`, in the server's order.
    public func credited(_ role: Credit.Role) -> [ArtistRef] {
        (credits ?? []).filter { $0.role == role }.map(\.artist)
    }

    /// The one artist a track is by, for keeping artists apart and for
    /// "Go to Artist": the album artist, else the first performer.
    public var primaryArtist: ArtistRef? { albumArtist ?? artists.first }

    /// "Artist" or "Artist, Guest", as a row's second line.
    public var artistLine: String {
        let names = artists.map(\.name)
        if !names.isEmpty { return names.joined(separator: ", ") }
        return albumArtist?.name ?? ""
    }

    /// The track's own image, else its album's.
    public var artwork: Artwork? {
        if let imageTag { return Artwork(itemID: id, tag: imageTag) }
        if let albumID { return Artwork(itemID: albumID, tag: albumImageTag) }
        return nil
    }

    /// Every artist key on the track (performers and album artist), for the
    /// radio's matching.
    public var artistKeys: Set<String> {
        var keys = Set(artists.map(\.key))
        if let albumArtist { keys.insert(albumArtist.key) }
        return keys
    }
}

/// Someone credited on a recording besides its artists. In classical four
/// or five people make one recording, and each matters (the classical
/// research's need 5).
public struct Credit: Hashable, Codable, Sendable {
    /// The roles both servers name alike (Navidrome's contributor roles,
    /// Jellyfin's person types, lower-cased); others are left out.
    public enum Role: String, Hashable, Codable, Sendable, CaseIterable {
        case composer, conductor, performer, lyricist, arranger
    }

    public var role: Role
    public var artist: ArtistRef
    /// A performer's instrument or voice as the server names it ("Violin",
    /// "Soprano", "Orchestra", "Choir Vocals": Navidrome's subRole).
    public var instrument: String?

    public init(role: Role, artist: ArtistRef, instrument: String? = nil) {
        self.role = role
        self.artist = artist
        self.instrument = instrument
    }
}

/// A movement as tagged. Navidrome loses the number from an MP3's MVIN
/// ("1/4": the name came, the number did not; measured on 0.64.2).
public struct Movement: Hashable, Codable, Sendable {
    public var name: String
    public var number: Int?
    public var count: Int?

    public init(name: String, number: Int? = nil, count: Int? = nil) {
        self.name = name
        self.number = number
        self.count = count
    }
}

public struct Album: Identifiable, Hashable, Codable, Sendable {
    public let id: ItemID
    public var name: String
    public var artists: [ArtistRef]
    public var year: Int?
    public var genres: [String]
    public var imageTag: String?
    public var trackCount: Int?
    /// Seconds.
    public var duration: TimeInterval?
    public var isFavorite: Bool
    public var dateAdded: Date?
    public var playCount: Int
    public var lastPlayed: Date?
    /// The listener's stars, 1 to 5, as on `Track`.
    public var rating: Int?
    /// The album's loudness gain as one record, in dB, as
    /// `Track.normalizationGain` (Jellyfin 10.9+'s NormalizationGain on a
    /// MusicAlbum, from its LUFS scan). Nil where the server gives none.
    public var normalizationGain: Double?
    /// The ids of the other parts of an album the server split by its
    /// album-artist tags (AlbumMerge), so a download, a station or a queue
    /// that kept one of them still finds the album. Nil for most albums.
    public var mergedIDs: [ItemID]?

    public init(id: ItemID, name: String, artists: [ArtistRef] = [], year: Int? = nil,
                genres: [String] = [], imageTag: String? = nil, trackCount: Int? = nil,
                duration: TimeInterval? = nil, isFavorite: Bool = false, dateAdded: Date? = nil,
                playCount: Int = 0, lastPlayed: Date? = nil, rating: Int? = nil,
                normalizationGain: Double? = nil) {
        self.id = id
        self.name = name
        self.artists = artists
        self.year = year
        self.genres = genres
        self.imageTag = imageTag
        self.trackCount = trackCount
        self.duration = duration
        self.isFavorite = isFavorite
        self.dateAdded = dateAdded
        self.playCount = playCount
        self.lastPlayed = lastPlayed
        self.rating = rating
        self.normalizationGain = normalizationGain
    }

    public var artistLine: String { artists.map(\.name).joined(separator: ", ") }
    public var primaryArtist: ArtistRef? { artists.first }
    public var artwork: Artwork? { Artwork(itemID: id, tag: imageTag) }
}

public struct Artist: Identifiable, Hashable, Codable, Sendable {
    public let id: ItemID
    public var name: String
    public var imageTag: String?
    public var genres: [String]
    public var isFavorite: Bool
    public var albumCount: Int?
    public var songCount: Int?
    public var overview: String?

    public init(id: ItemID, name: String, imageTag: String? = nil, genres: [String] = [],
                isFavorite: Bool = false, albumCount: Int? = nil, songCount: Int? = nil,
                overview: String? = nil) {
        self.id = id
        self.name = name
        self.imageTag = imageTag
        self.genres = genres
        self.isFavorite = isFavorite
        self.albumCount = albumCount
        self.songCount = songCount
        self.overview = overview
    }

    public var ref: ArtistRef { ArtistRef(id: id, name: name) }
    public var key: String { NameKey.artist(name) }
    /// Nil when the server has no image of the artist: the view draws its
    /// initials then, as Music does.
    public var artwork: Artwork? { imageTag.map { Artwork(itemID: id, tag: $0) } }
}

public struct Playlist: Identifiable, Hashable, Codable, Sendable {
    public let id: ItemID
    public var name: String
    public var imageTag: String?
    public var trackCount: Int?
    /// Seconds.
    public var duration: TimeInterval?
    public var dateAdded: Date?
    /// The server would refuse a change: someone else's playlist
    /// (OpenSubsonic's `readonly`, else Subsonic's `owner` not the user).
    /// False for Jellyfin, which lists the user's own playlists.
    public var isReadOnly: Bool

    public init(id: ItemID, name: String, imageTag: String? = nil, trackCount: Int? = nil,
                duration: TimeInterval? = nil, dateAdded: Date? = nil, isReadOnly: Bool = false) {
        self.id = id
        self.name = name
        self.imageTag = imageTag
        self.trackCount = trackCount
        self.duration = duration
        self.dateAdded = dateAdded
        self.isReadOnly = isReadOnly
    }

    enum CodingKeys: String, CodingKey {
        case id, name, imageTag, trackCount, duration, dateAdded, isReadOnly
    }

    /// A library kept on disk before there was `isReadOnly` (LibraryCache)
    /// still opens: absent is false.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(ItemID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        imageTag = try c.decodeIfPresent(String.self, forKey: .imageTag)
        trackCount = try c.decodeIfPresent(Int.self, forKey: .trackCount)
        duration = try c.decodeIfPresent(TimeInterval.self, forKey: .duration)
        dateAdded = try c.decodeIfPresent(Date.self, forKey: .dateAdded)
        isReadOnly = try c.decodeIfPresent(Bool.self, forKey: .isReadOnly) ?? false
    }

    public var artwork: Artwork? { imageTag.map { Artwork(itemID: id, tag: $0) } }
}

public struct Genre: Identifiable, Hashable, Codable, Sendable {
    public let id: ItemID
    public var name: String
    public var imageTag: String?
    public var songCount: Int?
    public var albumCount: Int?

    public init(id: ItemID, name: String, imageTag: String? = nil, songCount: Int? = nil,
                albumCount: Int? = nil) {
        self.id = id
        self.name = name
        self.imageTag = imageTag
        self.songCount = songCount
        self.albumCount = albumCount
    }

    public var key: String { NameKey.genre(name) }
}

/// A page of a longer list, as JellyfinClient returns it.
public struct Page<Element: Sendable>: Sendable {
    public var items: [Element]
    public var totalCount: Int
    public var startIndex: Int

    public init(items: [Element], totalCount: Int, startIndex: Int) {
        self.items = items
        self.totalCount = totalCount
        self.startIndex = startIndex
    }
}

/// What one search finds, by kind, in the order the server ranks them.
public struct SearchResults: Sendable {
    public var artists: [Artist]
    public var albums: [Album]
    public var tracks: [Track]
    public var playlists: [Playlist]

    public init(artists: [Artist] = [], albums: [Album] = [], tracks: [Track] = [], playlists: [Playlist] = []) {
        self.artists = artists
        self.albums = albums
        self.tracks = tracks
        self.playlists = playlists
    }

    public var isEmpty: Bool { artists.isEmpty && albums.isEmpty && tracks.isEmpty && playlists.isEmpty }
}

/// A track's lyrics: timed lines when the file or the server has them
/// synced, plain lines otherwise.
public struct Lyrics: Sendable, Hashable {
    public struct Line: Sendable, Hashable {
        /// Seconds from the start; nil for unsynced lyrics.
        public var start: TimeInterval?
        public var text: String

        public init(start: TimeInterval?, text: String) {
            self.start = start
            self.text = text
        }
    }

    public var lines: [Line]
    public var isSynced: Bool { lines.contains { $0.start != nil } }

    public init(lines: [Line]) {
        self.lines = lines
    }
}
