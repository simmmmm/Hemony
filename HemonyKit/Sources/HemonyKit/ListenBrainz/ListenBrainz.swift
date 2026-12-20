// ListenBrainz, the radio's source of who sounds like whom: open data from
// MetaBrainz, no key. Since 1 December 2026 Last.fm answers no read from a
// key whose owner has no Last.fm Pro, Hemony's included (docs/RADIO.md,
// "Outside knowledge").
//
// - acr-lookup: artist and title to MusicBrainz IDs, fifty songs a call. An
//   artist is looked up by up to three of the library's songs by them
//   (`prepare`): "Angele" and a song of hers find Angèle, where a search by
//   name finds five.
// - similar-artists and similar-recordings: who and what people play in one
//   listening session, scored by how often. The score is a count (3334 for
//   Nils Frahm's closest), so the answer is scaled to its strongest: 1.
// - MusicBrainz's genres of an artist, as votes (3, 3, 1). Scaled the same
//   way, to 100.
// - An artist's top songs (popularity/top-recordings-for-artist) answered
//   401 without a ListenBrainz token on 4 December 2026: none here.
//
// One request a second to the labs host, a small one. MusicBrainz gets its
// own pace, one request every two seconds: its limit is per address, so the
// devices of one home share it, and at one a second it answered 503 to
// every other request on 5 December 2026. Artist names and song titles go to MetaBrainz
// (docs/PRIVACY.md).

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public actor ListenBrainzClient: SimilaritySource {
    public nonisolated let name = "ListenBrainz"
    public nonisolated let hasArtistPages = false
    let transport: any HTTPTransport
    /// MusicBrainz asks for the app, its version and a way to reach whoever
    /// makes it.
    let userAgent: String
    var minimumInterval: Duration = .seconds(1)
    var musicBrainzInterval: Duration = .seconds(2)
    private var nextSlot: ContinuousClock.Instant?
    private var nextMusicBrainzSlot: ContinuousClock.Instant?
    /// By NameKey.artist, from `prepare`: the artist's MusicBrainz ID, or
    /// "" when the lookup did not name them alone. In memory: the service
    /// keeps the answers for a month, so an artist is looked up again only
    /// when theirs is stale.
    private var artistIDs: [String: String] = [:]
    /// By NameKey.artist: the songs each artist is looked up by, for one
    /// whose lookup in `prepare` got no answer.
    private var songs: [String: [String]] = [:]

    static let labs = "https://labs.api.listenbrainz.org/"
    static let musicBrainz = "https://musicbrainz.org/ws/2/"
    /// The labs host serves several datasets per question, named by how
    /// they were made, and marks none as the default. These are the ones
    /// ListenBrainz's own pages ask for (listenbrainz-server's explore.py
    /// and entity_pages.py, 4 December 2026): twenty years of listening.
    static let artistsDataset = "session_based_days_7500_session_300_contribution_5_threshold_10_limit_100_filter_True_skip_30"
    static let recordingsDataset = "session_based_days_7500_session_300_contribution_5_threshold_15_limit_50_skip_30_top_n_listeners_1000"

    public init(userAgent: String = LRCLIBClient.userAgent(
                    appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"),
                transport: any HTTPTransport = URLSessionTransport()) {
        self.userAgent = userAgent
        self.transport = transport
    }

    public func prepare(artists: [(name: String, songs: [String])]) async {
        var wanted: [(key: String, name: String, songs: [String])] = []
        var seen = Set<String>()
        for artist in artists where !artist.songs.isEmpty {
            let key = NameKey.artist(artist.name)
            guard artistIDs[key] == nil, seen.insert(key).inserted else { continue }
            songs[key] = artist.songs
            wanted.append((key, artist.name, artist.songs))
        }
        // Up to 48 songs a call, an artist's all in the same one.
        for batch in SoundService.chunks(wanted, 16) {
            // No answer: each artist is looked up alone when asked about
            // (`artistID`), and the service hears why that fails.
            guard let found = try? await lookup(batch.flatMap { artist in artist.songs.prefix(3).map { (artist.name, $0) } })
            else { return }
            var at = 0
            for artist in batch {
                let count = min(3, artist.songs.count)
                artistIDs[artist.key] = Self.soleArtist(in: found, at: at..<(at + count))
                at += count
            }
        }
    }

    public func similarArtists(to artist: String, limit: Int) async throws -> [SimilarArtist] {
        let id = try await artistID(artist)
        let rows = try await get([SimilarArtistRow].self, Self.labs + "similar-artists/json",
                                 [("artist_mbids", id), ("algorithm", Self.artistsDataset)])
        let top = rows.map(\.score).max() ?? 0
        guard top > 0 else { return [] }
        let similar = rows.compactMap { row -> SimilarArtist? in
            guard let name = LastFMClient.clean(row.name), row.score > 0 else { return nil }
            return SimilarArtist(name: name, match: row.score / top)
        }
        return Array(similar.prefix(max(0, limit)))
    }

    public func similarTracks(artist: String, title: String, limit: Int) async throws -> [SimilarTrack] {
        guard let id = try await lookup([(artist, title)])[0]?.recording_mbid, !id.isEmpty else { throw SourceFailure.notFound }
        let rows = try await get([SimilarRecordingRow].self, Self.labs + "similar-recordings/json",
                                 [("recording_mbids", id), ("algorithm", Self.recordingsDataset)])
        let top = rows.map(\.score).max() ?? 0
        guard top > 0 else { return [] }
        let similar = rows.compactMap { row -> SimilarTrack? in
            guard let title = LastFMClient.clean(row.recording_name), let artist = LastFMClient.clean(row.artist_credit_name),
                  row.score > 0 else { return nil }
            return SimilarTrack(artist: artist, title: title, match: row.score / top)
        }
        return Array(similar.prefix(max(0, limit)))
    }

    /// MusicBrainz's genres for the artist, the most voted 100.
    public func topTags(artist: String) async throws -> [ArtistTag] {
        let id = try await artistID(artist)
        // "Busy" from MusicBrainz is asked again here, a little later each
        // time, before the service hears of it: otherwise a few in a row
        // would rest ListenBrainz too.
        var answer: GenresAnswer?
        for wait in [4, 8, 16] {
            do {
                answer = try await get(GenresAnswer.self, Self.musicBrainz + "artist/" + id, [("inc", "genres"), ("fmt", "json")])
                break
            } catch SourceFailure.rateLimited {
                holdMusicBrainz(for: musicBrainzInterval * wait / 2)
            }
        }
        guard let answer else { throw SourceFailure.rateLimited }
        let genres = answer.genres ?? []
        let top = genres.map(\.count).max() ?? 0
        guard top > 0 else { return [] }
        return genres.compactMap { genre in
            guard let name = LastFMClient.clean(genre.name), genre.count > 0 else { return nil }
            return ArtistTag(name: name, count: Int((100 * Double(genre.count) / Double(top)).rounded()))
        }
    }

    // MARK: - Inside

    struct LookupRow: Decodable {
        var index: Int
        var artist_mbids: [String]?
        var recording_mbid: String?
    }

    struct SimilarArtistRow: Decodable {
        var name: String?
        var score: Double
    }

    struct SimilarRecordingRow: Decodable {
        var recording_name: String?
        var artist_credit_name: String?
        var score: Double
    }

    struct GenresAnswer: Decodable {
        struct Genre: Decodable {
            var name: String?
            var count: Int
        }

        var genres: [Genre]?
    }

    /// The artist's ID from `prepare`, or looked up now by their songs.
    func artistID(_ name: String) async throws -> String {
        let key = NameKey.artist(name)
        if artistIDs[key] == nil {
            guard let titles = songs[key]?.prefix(3), !titles.isEmpty else { throw SourceFailure.other("No song to look \(name) up by.") }
            let found = try await lookup(titles.map { (name, $0) })
            artistIDs[key] = Self.soleArtist(in: found, at: 0..<titles.count)
        }
        guard let id = artistIDs[key], !id.isEmpty else { throw SourceFailure.notFound }
        return id
    }

    /// The first of an artist's songs whose credit is one artist alone: a
    /// duet names two, and either could be the one asked about. "" when
    /// none is.
    static func soleArtist(in rows: [Int: LookupRow], at positions: Range<Int>) -> String {
        positions.lazy.compactMap { rows[$0]?.artist_mbids }.first { $0.count == 1 }?.first ?? ""
    }

    /// The lookup's rows by the position asked; a song it does not know has
    /// none.
    func lookup(_ songs: [(artist: String, title: String)]) async throws -> [Int: LookupRow] {
        guard let url = URL(string: Self.labs + "acr-lookup/json") else { throw SourceFailure.other("No ListenBrainz address.") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: songs.map {
            ["artist_credit_name": $0.artist, "recording_name": $0.title]
        })
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let rows = try Self.decode([LookupRow].self, try await send(request))
        return Dictionary(rows.map { ($0.index, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func get<T: Decodable>(_ type: T.Type, _ address: String, _ query: [(String, String)]) async throws -> T {
        var components = URLComponents(string: address)
        components?.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        guard let url = components?.url else { throw SourceFailure.other("No ListenBrainz address.") }
        return try Self.decode(type, try await send(URLRequest(url: url)))
    }

    /// The body of a 2xx answer, else the failure the service tells apart. A
    /// transport error (no network) is thrown as the transport threw it.
    func send(_ request: URLRequest) async throws -> Data {
        var request = request
        request.timeoutInterval = 30
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        try await waitForSlot(musicBrainz: request.url?.host == "musicbrainz.org")
        let response = try await transport.send(request)
        switch response.status {
        case 200..<300: return response.body
        // MusicBrainz says "busy" with 503 when asked too often.
        case 429, 503: throw SourceFailure.rateLimited
        case 401, 403: throw SourceFailure.invalidKey
        case 404: throw SourceFailure.notFound
        // 400 too: a dataset the labs host no longer serves is a failure,
        // not an empty answer kept for a month.
        default: throw SourceFailure.other("ListenBrainz answered with status \(response.status).")
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, _ body: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: body)
        } catch {
            throw SourceFailure.other("ListenBrainz's answer could not be read.")
        }
    }

    private func waitForSlot(musicBrainz: Bool) async throws {
        let clock = ContinuousClock()
        let slot: ContinuousClock.Instant
        if musicBrainz {
            slot = max(clock.now, nextMusicBrainzSlot ?? clock.now)
            nextMusicBrainzSlot = slot.advanced(by: musicBrainzInterval)
        } else {
            slot = max(clock.now, nextSlot ?? clock.now)
            nextSlot = slot.advanced(by: minimumInterval)
        }
        if slot > clock.now { try await clock.sleep(until: slot, tolerance: nil) }
        try Task.checkCancellation()
    }

    /// No MusicBrainz request before `duration` from now.
    private func holdMusicBrainz(for duration: Duration) {
        let until = ContinuousClock.now.advanced(by: duration)
        nextMusicBrainzSlot = max(until, nextMusicBrainzSlot ?? until)
    }

    // MARK: - For the tests

    func setPacing(_ interval: Duration) {
        minimumInterval = interval
        musicBrainzInterval = interval
    }
}
