// One copy in memory of words many songs say alike. Read from a server or
// from the cache, each song comes with an album name, an artist, genres and
// ids of its own, though its album's other songs have the same: for 20 000
// songs that is most of what the library takes. Here each song is given
// the first one's instead. Nothing a reader of the library sees changes.

import Foundation

public struct SharedWords {
    private var words: Set<String> = []
    private var lists: Set<[String]> = []
    private var artistLists: Set<[ArtistRef]> = []
    private var creditLists: Set<[Credit]> = []

    public init() {}

    /// The library with every repeated word held once. Off the main actor:
    /// a pass over every song.
    public static func share(tracks: inout [Track], albums: inout [Album], artists: inout [Artist]) {
        var shared = SharedWords()
        for i in artists.indices {
            artists[i].name = shared.word(artists[i].name)
            artists[i].genres = shared.list(artists[i].genres)
        }
        for i in albums.indices {
            albums[i].name = shared.word(albums[i].name)
            albums[i].artists = shared.artists(albums[i].artists)
            albums[i].genres = shared.list(albums[i].genres)
            albums[i].imageTag = albums[i].imageTag.map { shared.word($0) }
        }
        for i in tracks.indices { shared.share(&tracks[i]) }
    }

    private mutating func share(_ track: inout Track) {
        track.albumID = track.albumID.map { word($0) }
        track.albumName = track.albumName.map { word($0) }
        track.artists = artists(track.artists)
        track.albumArtist = track.albumArtist.map { artist($0) }
        track.genres = list(track.genres)
        track.imageTag = track.imageTag.map { word($0) }
        track.albumImageTag = track.albumImageTag.map { word($0) }
        track.credits = track.credits.map { credits($0) }
        track.work = track.work.map { word($0) }
        track.grouping = track.grouping.map { word($0) }
        track.discTitle = track.discTitle.map { word($0) }
        track.moods = track.moods.map { list($0) }
    }

    /// The first copy of `word` seen. Up to 15 bytes a String holds its
    /// text in itself: nothing to share.
    public mutating func word(_ word: String) -> String {
        guard word.utf8.count > 15 else { return word }
        let first = words.insert(word).memberAfterInsert
        // Swift calls two ways of writing "é" equal; a server's ids are not.
        return first.utf8.elementsEqual(word.utf8) ? first : word
    }

    private mutating func artist(_ artist: ArtistRef) -> ArtistRef {
        ArtistRef(id: artist.id.map { word($0) }, name: word(artist.name))
    }

    private mutating func artists(_ list: [ArtistRef]) -> [ArtistRef] {
        guard !list.isEmpty else { return list }
        let own = list.map { artist($0) }
        let first = artistLists.insert(own).memberAfterInsert
        return first.elementsEqual(own, by: Self.isSame) ? first : own
    }

    mutating func list(_ list: [String]) -> [String] {
        guard !list.isEmpty else { return list }
        let own = list.map { word($0) }
        let first = lists.insert(own).memberAfterInsert
        return first.elementsEqual(own, by: { $0.utf8.elementsEqual($1.utf8) }) ? first : own
    }

    private mutating func credits(_ list: [Credit]) -> [Credit] {
        guard !list.isEmpty else { return list }
        let own = list.map { Credit(role: $0.role, artist: artist($0.artist), instrument: $0.instrument.map { word($0) }) }
        let first = creditLists.insert(own).memberAfterInsert
        return first.elementsEqual(own, by: { Self.isSame($0.artist, $1.artist) }) ? first : own
    }

    /// Byte for byte, as `word` tells them apart.
    private static func isSame(_ a: ArtistRef, _ b: ArtistRef) -> Bool {
        (a.id ?? "").utf8.elementsEqual((b.id ?? "").utf8) && a.name.utf8.elementsEqual(b.name.utf8)
    }
}
