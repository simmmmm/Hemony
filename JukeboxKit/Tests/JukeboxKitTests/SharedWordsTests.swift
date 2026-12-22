// Words held once (SharedWords): nothing a reader sees may change, and the
// same list on two songs must be one list in memory.

import Foundation
@testable import JukeboxKit
import Testing

@Suite("Words held once")
struct SharedWordsTests {
    /// A song as a server's answer gives it: every word a String of its own.
    private func track(_ n: Int, artist: String = "The Artist With A Long Name") -> Track {
        func own(_ s: String) -> String { String(decoding: Array(s.utf8), as: UTF8.self) }
        let by = ArtistRef(id: own("artist-0123456789abcdef"), name: own(artist))
        var track = Track(id: "song-0123456789abcdef-\(n)", name: "A song by name \(n)", duration: 200)
        track.albumID = own("album-0123456789abcdef")
        track.albumName = own("An album of some length")
        track.artists = [by]
        track.albumArtist = by
        track.genres = [own("Alternative Rock"), "Pop"]
        track.imageTag = own("tag-0123456789abcdef")
        track.moods = [own("Rather melancholy")]
        track.work = own("A symphony in some key")
        track.credits = [Credit(role: .performer, artist: by, instrument: own("Mezzo-soprano voice"))]
        return track
    }

    private func bytes(_ tracks: [Track]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(tracks)
    }

    private func address<T>(_ list: [T]) -> UnsafeRawPointer? { list.withUnsafeBytes { $0.baseAddress } }

    @Test("The library reads the same, byte for byte, and its songs share their lists")
    func same() throws {
        let before = (0..<5).map { track($0) }
        var tracks = before
        var albums = [Album(id: "album-0123456789abcdef", name: "An album of some length",
                            artists: before[0].artists, genres: before[0].genres, imageTag: before[0].imageTag)]
        var artists = [Artist(id: "artist-0123456789abcdef", name: "The Artist With A Long Name", genres: before[0].genres)]
        let (albumsBefore, artistsBefore) = (albums, artists)
        SharedWords.share(tracks: &tracks, albums: &albums, artists: &artists)
        #expect(tracks == before)
        #expect(albums == albumsBefore)
        #expect(artists == artistsBefore)
        #expect(try bytes(tracks) == bytes(before))
        #expect(address(before[0].artists) != address(before[1].artists))
        #expect(address(tracks[0].artists) == address(tracks[4].artists))
        #expect(address(tracks[0].genres) == address(tracks[4].genres))
        #expect(address(tracks[0].artists) == address(albums[0].artists))
    }

    @Test("Two spellings Swift calls equal stay as each song has them")
    func spellings() throws {
        let before = [track(0, artist: "Andr\u{e9} and his orchestra"), track(1, artist: "Andre\u{301} and his orchestra")]
        #expect(before[0].artists == before[1].artists)
        var tracks = before, albums: [Album] = [], artists: [Artist] = []
        SharedWords.share(tracks: &tracks, albums: &albums, artists: &artists)
        #expect(try bytes(tracks) == bytes(before))
    }

    @Test("The listening history reads as it was saved")
    func history() throws {
        let events = (0..<4).map { n in
            PlayEvent(track: track(n % 2), date: Date(timeIntervalSince1970: Double(n)), listened: 200, outcome: .completed,
                      stationID: "station-0123456789abcdef")
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try ListeningHistory(events: events).save(to: url)
        let read = try #require(ListeningHistory.read(from: url))
        #expect(read.events == events)
        #expect(address(read.events[0].artistKeys) == address(read.events[3].artistKeys))
    }
}
