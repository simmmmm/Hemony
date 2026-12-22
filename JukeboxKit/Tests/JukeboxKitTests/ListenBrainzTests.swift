// ListenBrainz as the radio's source, on captured answers
// (ListenBrainzFixtures): the client reads them and scales the scores; an
// artist is looked up by a song, and one the lookup does not name alone is
// not asked about; the statuses the service tells apart; and the graph,
// the tags and a song station filled from them by SimilarityService.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JukeboxKit
import XCTest

final class ListenBrainzTests: XCTestCase {
    var directories: [URL] = []

    override func tearDown() {
        for directory in directories { try? FileManager.default.removeItem(at: directory) }
        directories = []
        super.tearDown()
    }

    func client(_ mock: ListenBrainzMockTransport = ListenBrainzMockTransport(), pacer: RequestPacer = RequestPacer()) async -> ListenBrainzClient {
        let client = ListenBrainzClient(userAgent: "Jukebox/test", transport: mock, labsPacer: pacer)
        await client.setPacing(.zero)
        return client
    }

    // MARK: The client

    /// The graph and the sounds are looked up side by side, from one host:
    /// its requests are spaced over both.
    func testTheLabsHostIsPacedAcrossItsTwoClients() async throws {
        final class Times: HTTPTransport, @unchecked Sendable {
            private let lock = NSLock()
            private var asked: [ContinuousClock.Instant] = []
            var labs: [ContinuousClock.Instant] { lock.withLock { asked.sorted() } }

            func send(_ request: URLRequest) async throws -> HTTPResponse {
                if request.url?.host == "labs.api.listenbrainz.org" { lock.withLock { asked.append(.now) } }
                return HTTPResponse(status: 200, body: Data("[]".utf8))
            }
        }
        let transport = Times(), pacer = RequestPacer()
        let graph = ListenBrainzClient(userAgent: "Jukebox/test", transport: transport, labsPacer: pacer)
        await graph.setPacing(.milliseconds(100))
        let directory = LastFMFixtures.directory()
        directories.append(directory)
        let sounds = SoundService(directory: directory, transport: transport, labsPacer: pacer)
        await sounds.setPacing(.milliseconds(100))
        let her = ArtistRef(id: "h", name: "Hania Rani")
        let library = LibrarySnapshot(tracks: [Track(id: "1", name: "Eden", artists: [her], albumArtist: her)])
        async let round = sounds.enrich(snapshot: library)
        for title in ["Says", "Ambre"] { _ = try await graph.lookup([("Nils Frahm", title)]) }
        _ = await round
        let times = transport.labs
        XCTAssertEqual(times.count, 4)
        // From the first to the last three turns. A single gap may be a
        // little short when a send is late.
        XCTAssertGreaterThanOrEqual(times[3] - times[0], .milliseconds(270))
    }

    func testSimilarArtistsAreScaledToTheStrongest() async throws {
        let client = await client()
        await client.prepare(artists: [("Nils Frahm", ["Says"])])
        let similar = try await client.similarArtists(to: "Nils Frahm", limit: 3)
        XCTAssertEqual(similar.map(\.name), ["Ólafur Arnalds", "Max Richter", "Jon Hopkins"])
        XCTAssertEqual(similar[0].match, 1)
        XCTAssertEqual(similar[1].match, 2900.0 / 3334, accuracy: 1e-9)
    }

    func testAnArtistIsLookedUpOnceBySongAndOnlyWhenNamedAlone() async throws {
        let mock = ListenBrainzMockTransport()
        let client = await client(mock)
        await client.prepare(artists: [("Nils Frahm", ["Duet With Somebody", "Says"]), ("Two Together", ["Duet"]), ("Nobody Known", ["Nothing"])])
        await client.prepare(artists: [("Nils Frahm", ["Says"])])
        XCTAssertEqual(mock.paths, ["/acr-lookup/json"])
        // A credit of two names neither alone; a song it does not know
        // names nobody: both "not found", kept as such by the service.
        await assertThrows(.notFound) { try await client.similarArtists(to: "Two Together", limit: 10) }
        await assertThrows(.notFound) { try await client.topTags(artist: "Nobody Known") }
        // Never given a song: a failure, not an empty answer kept for a
        // month.
        await assertThrows(.other("No song to look Somebody Else up by.")) {
            try await client.similarArtists(to: "Somebody Else", limit: 10)
        }
        XCTAssertEqual(mock.paths, ["/acr-lookup/json"])
        // Nils Frahm's first song is a duet; the second names him alone.
        let nils = try await client.artistID("Nils Frahm")
        XCTAssertEqual(nils, ListenBrainzFixtures.nils)
        XCTAssertEqual(mock.paths, ["/acr-lookup/json"])
    }

    func testARefusedLastFMKeyStopsTheScrobblesAndLeavesTheRadioBe() async {
        let directory = LastFMFixtures.directory()
        directories.append(directory)
        let lastFM = LastFMMockTransport { _ in LastFMFixtures.respond(403, LastFMFixtures.proRequired) }
        let service = SimilarityService(directory: directory, source: await client(),
                                        lastFM: LastFMClient(apiKey: "key", transport: lastFM), user: "listener")
        await service.setPacing(minimumInterval: .milliseconds(1), backoff: .milliseconds(5))
        let snapshot = LibrarySnapshot(tracks: Self.library)
        let first = await service.scrobbles(for: snapshot)
        let second = await service.scrobbles(for: snapshot)
        XCTAssertTrue(first.events.isEmpty && second.events.isEmpty)
        XCTAssertEqual(lastFM.count, 1)
        let trouble = await service.trouble
        XCTAssertNil(trouble)
    }

    func testGenresAreScaledTo100() async throws {
        let mock = ListenBrainzMockTransport()
        let client = await client(mock)
        await client.prepare(artists: [("Nils Frahm", ["Says"])])
        let tags = try await client.topTags(artist: "Nils Frahm")
        XCTAssertEqual(tags, [.init(name: "ambient", count: 33), .init(name: "electronic", count: 33),
                              .init(name: "instrumental", count: 100), .init(name: "minimalism", count: 33),
                              .init(name: "modern classical", count: 100)])
        let asked = try XCTUnwrap(mock.requests.last?.url)
        XCTAssertEqual(asked.host, "musicbrainz.org")
        XCTAssertEqual(asked.query, "inc=genres&fmt=json")
        XCTAssertEqual(mock.requests.last?.value(forHTTPHeaderField: "User-Agent"), "Jukebox/test")
    }

    func testSimilarTracksBySong() async throws {
        let mock = ListenBrainzMockTransport()
        let client = await client(mock)
        let similar = try await client.similarTracks(artist: "Nils Frahm", title: "Says", limit: 2)
        XCTAssertEqual(similar.map(\.title), ["Near Light", "Steep Hills of Vicodin Tears"])
        XCTAssertEqual(similar[1].artist, "A Winged Victory for The Sullen")
        XCTAssertEqual(similar[1].match, 41.0 / 46, accuracy: 1e-9)
        XCTAssertEqual(mock.paths, ["/acr-lookup/json", "/similar-recordings/json"])
        XCTAssertTrue(mock.requests[1].url?.query?.contains("recording_mbids=dcb587df-513b-4279-9ffb-c7df943bbd10") == true)
        await assertThrows(.notFound) { try await client.similarTracks(artist: "Nobody Known", title: "Nothing", limit: 2) }
    }

    func testMusicBrainzBusyIsAskedAgainBeforeGivingUp() async throws {
        let busy = Counter()
        let mock = ListenBrainzMockTransport { request in
            guard request.url?.host == "musicbrainz.org" else { return ListenBrainzFixtures.answer(request) }
            return busy.next() < 2 ? ListenBrainzFixtures.respond(503, ListenBrainzFixtures.busy) : ListenBrainzFixtures.answer(request)
        }
        let client = await client(mock)
        await client.prepare(artists: [("Nils Frahm", ["Says"])])
        let tags = try await client.topTags(artist: "Nils Frahm")
        XCTAssertFalse(tags.isEmpty)
        XCTAssertEqual(mock.paths.filter { $0.hasPrefix("/ws/2/") }.count, 3)
    }

    func testTheStatusesTheServiceTellsApart() async {
        let cases: [(Int, String, SourceFailure)] = [
            (503, ListenBrainzFixtures.busy, .rateLimited),
            (429, "{}", .rateLimited),
            (403, "{}", .invalidKey),
            (400, ListenBrainzFixtures.badDataset, .other("ListenBrainz answered with status 400.")),
            (200, ListenBrainzFixtures.badDataset, .other("ListenBrainz's answer could not be read.")),
        ]
        for (status, body, expected) in cases {
            let client = await client(ListenBrainzMockTransport { request in
                request.url?.path == "/acr-lookup/json"
                    ? ListenBrainzFixtures.answer(request) : ListenBrainzFixtures.respond(status, body)
            })
            await client.prepare(artists: [("Nils Frahm", ["Says"])])
            await assertThrows(expected) { try await client.similarArtists(to: "Nils Frahm", limit: 10) }
        }
    }

    // MARK: The service

    static let library: [Track] = {
        func track(_ id: String, _ title: String, _ artist: String) -> Track {
            let ref = ArtistRef(id: "artist-" + NameKey.artist(artist), name: artist)
            return Track(id: id, name: title, albumID: "album-" + id, albumName: "Album " + id,
                         artists: [ref], albumArtist: ref, genres: [], duration: 300)
        }
        return [
            track("1", "Says", "Nils Frahm"),
            track("2", "Near Light", "Olafur Arnalds"), // without the accent ListenBrainz has
            track("3", "On the Nature of Daylight", "Max Richter"),
            track("4", "Borderlands", "Tim Hecker"),
            track("5", "Feel Good Inc.", "Gorillaz"),
        ]
    }()

    func service(_ mock: ListenBrainzMockTransport) async -> SimilarityService {
        let directory = LastFMFixtures.directory()
        directories.append(directory)
        let source = await client(mock)
        let service = SimilarityService(directory: directory, source: source)
        await service.setPacing(minimumInterval: .milliseconds(1), backoff: .milliseconds(5))
        return service
    }

    func testTheGraphFillsFromListenBrainz() async {
        let snapshot = LibrarySnapshot(tracks: Self.library)
        let mock = ListenBrainzMockTransport()
        let service = await service(mock)
        let nils = NameKey.artist("Nils Frahm")
        let graph = await service.enrich(snapshot: snapshot, priority: [nils])
        let near = Dictionary(uniqueKeysWithValues: graph.similarArtists(to: nils).map { ($0.key, $0.weight) })
        XCTAssertEqual(near[NameKey.artist("Olafur Arnalds")] ?? 0, 1, accuracy: 1e-9)
        XCTAssertEqual(near[NameKey.artist("Max Richter")] ?? 0, 2900.0 / 3334, accuracy: 1e-9)
        XCTAssertNil(near[NameKey.artist("Gorillaz")])
        XCTAssertEqual(mock.paths, ["/acr-lookup/json", "/similar-artists/json"])
        // Kept: a second round asks nothing.
        _ = await service.enrich(snapshot: snapshot, priority: [nils])
        XCTAssertEqual(mock.requests.count, 2)
        let trouble = await service.trouble
        XCTAssertNil(trouble)

        // MusicBrainz's genres as the artist's tags.
        let radio = await service.enrichTags(snapshot: snapshot, priority: [nils], maxArtists: 1)
        let says = Self.library[0]
        XCTAssertEqual(radio.genreKeys(of: says).first, NameKey.genre("Instrumental"))
        XCTAssertTrue(radio.genreKeys(of: says).contains(NameKey.genre("Modern Classical")))

        // A song station: ListenBrainz's songs the library has.
        let neighbors = await service.similarTracks(to: says, in: snapshot)
        XCTAssertEqual(neighbors.map(\.key), ["2"])
        XCTAssertEqual(neighbors.first?.weight ?? 0, 1, accuracy: 1e-9)
    }

    func testABusyListenBrainzIsSaidByName() async {
        let snapshot = LibrarySnapshot(tracks: Self.library)
        let service = await service(ListenBrainzMockTransport { _ in ListenBrainzFixtures.respond(503, ListenBrainzFixtures.busy) })
        _ = await service.enrich(snapshot: snapshot, priority: [NameKey.artist("Nils Frahm")])
        let trouble = await service.trouble
        XCTAssertEqual(trouble, .notAnswering(source: "ListenBrainz"))
        XCTAssertEqual(trouble?.text, "ListenBrainz isn’t answering; stations use your library for now")
    }

    func assertThrows(_ expected: SourceFailure, file: StaticString = #filePath, line: UInt = #line,
                      _ work: () async throws -> some Any) async {
        do {
            _ = try await work()
            XCTFail("no error", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? SourceFailure, expected, file: file, line: line)
        }
    }
}
