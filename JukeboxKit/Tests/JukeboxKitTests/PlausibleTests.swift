// Numbers no music library has, from a broken server or a cache kept
// before they were checked: read as not given, and never the end of the app.

import Foundation
import Testing
@testable import JukeboxKit

@Suite("Lengths and counts no library has")
struct PlausibleTests {
    typealias F = SubsonicFixtures

    static func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    @Test("A Subsonic song's length: 0 when it is none", arguments: [
        ("1e300", 0), (#""1e300""#, 0), ("-1", 0), (#""inf""#, 0), ("604801", 0), ("245.5", 245.5), (#""12""#, 12),
    ])
    func songLength(sent: String, seconds: Double) throws {
        let song = try Self.decode(SubsonicChild.self, #"{"id":"s","title":"T","duration":\#(sent)}"#)
        #expect(song.asTrack()?.duration == seconds)
    }

    @Test("A count: nil when it is none", arguments: [
        ("100000000000000", nil), (#""9223372036854775807""#, nil), ("-3", nil), ("12", 12 as Int?),
    ])
    func counts(sent: String, count: Int?) throws {
        let album = try Self.decode(SubsonicAlbum.self, #"{"id":"a","name":"A","songCount":\#(sent),"playCount":\#(sent)}"#)
        #expect(album.songCount == count)
        #expect(album.asAlbum()?.playCount == count ?? 0)
        let item = try Self.decode(JellyfinItem.self, #"{"Id":"t","UserData":{"PlayCount":\#(sent.filter { $0 != "\"" })}}"#)
        #expect(item.asTrack()?.playCount == count ?? 0)
    }

    @Test("A playlist of the whole library may last weeks")
    func longPlaylist() throws {
        let playlist = try Self.decode(SubsonicPlaylist.self, #"{"id":"p","name":"P","duration":3600000}"#)
        #expect(playlist.asPlaylist(user: "u")?.duration == 3_600_000)
    }

    @Test("Plex: milliseconds, and its numbers for ids left alone")
    func plex() throws {
        let long = try Self.decode(PlexItem.self, #"{"ratingKey":"1","type":"track","duration":1e300,"viewCount":9223372036854775807}"#)
        #expect(long.track?.duration == 0 && long.track?.playCount == 0)
        let song = try Self.decode(PlexItem.self, #"{"ratingKey":"1","type":"track","duration":700000000}"#)
        #expect(song.track?.duration == 0)
        #expect(try Self.decode(PlexItem.self, #"{"ratingKey":"1","type":"track","duration":245000}"#).track?.duration == 245)
        #expect(try Self.decode(PlexPINAnswer.self, #"{"id":1794611181,"code":"ABCD"}"#).id == 1_794_611_181)
    }

    @Test("Subsonic: every song comes, whatever its albums say they hold")
    func subsonicLibrary() async throws {
        let fake = SubsonicFake()
        fake.on("getAlbumList2") { request in
            let albums = request.value("offset") == "0"
                ? #"{"id":"a","name":"A","songCount":"9223372036854775807"},{"id":"b","name":"B","songCount":"9223372036854775807"},{"id":"c","name":"C","songCount":9000000}"# : ""
            return HTTPResponse(status: 200, body: Data(F.ok(#""albumList2":{"album":[\#(albums)]}"#).utf8))
        }
        fake.on("getAlbum", ok: #""album":{"id":"c","name":"C","song":[]}"#)
        fake.on("search3") { request in
            let songs = request.value("songOffset") == "0" ? #"{"id":"1","title":"One","duration":1e300}"# : ""
            return HTTPResponse(status: 200, body: Data(F.ok(#""searchResult3":{"song":[\#(songs)]}"#).utf8))
        }
        let tracks = try await F.client(fake).allTracks(progress: nil)
        #expect(tracks.map(\.id) == ["1"])
        #expect(tracks.first?.duration == 0)
    }

    @Test("Jellyfin: a total larger than the library ends at the first empty page",
          arguments: [Int.max, 9_000_000])
    func jellyfinTotal(total: Int) async throws {
        let transport = JellyfinMockTransport { request in
            let start = Int(request.jellyfinQuery["StartIndex"] ?? "0") ?? 0
            let items = (start..<max(start, min(start + 2, 3))).map { JellyfinFixtures.track(id: "t\($0)", name: "x") }
            return JellyfinMockTransport.respond(200, JellyfinFixtures.page(items, total: total, start: start))
        }
        let tracks = try await JellyfinFixtures.client(transport).allTracks(pageSize: 2)
        #expect(tracks.map(\.id) == ["t0", "t1", "t2"])
        #expect(transport.requests.count <= 6)
    }

    @Test("A cache from before the check opens with the lengths and counts it can use")
    func cache() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("plausible-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let library = CachedLibrary(
            savedAt: Date(),
            tracks: [Track(id: "odd", name: "Odd", duration: 1e300, playCount: .max), Track(id: "good", name: "Good", duration: 200, playCount: 3)],
            albums: [Album(id: "a", name: "A", trackCount: .max, duration: 1e300, playCount: .max)], artists: [],
            playlists: [Playlist(id: "p", name: "P", trackCount: .max, duration: 1e300)], genres: [])
        try LibraryCache.save(library, to: url)
        let read = try #require(LibraryCache.load(from: url))
        #expect(read.tracks.map(\.duration) == [0, 200] && read.tracks.map(\.playCount) == [0, 3])
        #expect(read.albums.first?.duration == nil && read.albums.first?.playCount == 0 && read.albums.first?.trackCount == nil)
        #expect(read.playlists.first?.duration == nil && read.playlists.first?.trackCount == nil)
    }

    @Test("A song kept with such a length: its size, lyrics and place are made without a trap")
    func consumers() {
        let track = Track(id: "t", name: "T", artists: [ArtistRef(id: nil, name: "A")], duration: 1e300)
        #expect(KeepPolicy.estimatedBytes(of: track, quality: .normal)
                == KeepPolicy.estimatedBytes(of: Track(id: "u", name: "U", duration: 240), quality: .normal))
        #expect(LyricsQuery(track: track)?.seconds == 360_000_000)
        #expect(UPnPTime.string(1e300) == "100000:00:00" && UPnPTime.string(.nan) == "0:00:00")
        #expect(TimeInterval.infinity.bounded == 0 && (-1.0).bounded == 0 && 12.5.bounded == 12.5)
    }

    @Test("Playback Reporting: a play of no possible length counts no minutes")
    func reportedPlay() async throws {
        let transport = JellyfinMockTransport { _ in
            JellyfinMockTransport.respond(200, #"{"colums":[],"results":[["2026-11-18 19:12:12","a","inf"],["2026-11-18 19:12:12","b","1e300"],["2026-11-18 19:12:12","c","15"]]}"#)
        }
        let plays = try await JellyfinFixtures.client(transport)
            .playbackReportingPlays(in: DateInterval(start: Date(timeIntervalSince1970: 0), end: Date()))
        #expect(plays.map(\.seconds) == [0, 0, 15])
    }
}
