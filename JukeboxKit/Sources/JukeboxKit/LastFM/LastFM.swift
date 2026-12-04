// Last.fm, with Jukebox's own key, built in, and only while Enhance Radio
// is on (AppSettings.enhancesRadio): the radio works from the library
// alone, and knows who sounds like whom far better with Last.fm. Artist names and track titles leave the
// phone, and the listener's Last.fm name when they gave one, for their
// scrobbles (`recentTracks`).
//
// https://ws.audioscrobbler.com/2.0/?method=artist.getsimilar&artist=…&api_key=…&format=json
// Note: artist.getsimilar gives `match` as a string ("0.87"), track.getsimilar
// as a number; an error is {"error": 10, "message": "Invalid API key"} with
// status 200 or 403. LastFM/LastFMAnswers.swift reads all of it leniently;
// LastFM/LastFMStore.swift is what the service keeps on disk.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct LastFMClient: Sendable {
    // The answers' types are the radio's, shared with ListenBrainz
    // (Radio/SimilaritySource.swift).
    public typealias SimilarArtist = JukeboxKit.SimilarArtist
    public typealias SimilarTrack = JukeboxKit.SimilarTrack
    public typealias TopTrack = JukeboxKit.TopTrack
    public typealias Tag = ArtistTag
    public typealias ArtistPage = JukeboxKit.ArtistPage
    public typealias Failure = SourceFailure

    /// A song the listener played elsewhere, as Last.fm has it.
    public struct Scrobble: Codable, Sendable, Hashable {
        public var artist: String
        public var title: String
        public var date: Date

        public init(artist: String, title: String, date: Date) {
            self.artist = artist
            self.title = title
            self.date = date
        }
    }

    public let apiKey: String
    public let transport: any HTTPTransport
    /// Who asks, as LRCLIB is told: Last.fm asks clients to say who they
    /// are, and the key is one for every listener. The default reads the
    /// app's version from its Info.plist; Linux, which has none, passes its
    /// own (Linux/App/Version.swift).
    public let userAgent: String

    public init(apiKey: String, userAgent: String = LRCLIBClient.userAgent(
                    appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"),
                transport: any HTTPTransport = URLSessionTransport()) {
        self.apiKey = apiKey
        self.userAgent = userAgent
        self.transport = transport
    }

    /// artist.getSimilar, with autocorrect.
    public func similarArtists(to artist: String, limit: Int = 50) async throws -> [SimilarArtist] {
        let body = try await call("artist.getsimilar", [("artist", artist), ("limit", Self.limit(limit))])
        let answer = try Self.decode(LastFMSimilarArtistsAnswer.self, body)
        let items = answer.similarartists?.artist?.items ?? []
        let similar = items.compactMap { item -> SimilarArtist? in
            guard let name = Self.clean(item.name?.value), let match = Self.unit(item.match?.value) else { return nil }
            return SimilarArtist(name: name, match: match)
        }
        return Array(similar.prefix(max(0, limit)))
    }

    /// track.getSimilar, with autocorrect.
    public func similarTracks(artist: String, title: String, limit: Int = 50) async throws -> [SimilarTrack] {
        let body = try await call("track.getsimilar", [("artist", artist), ("track", title), ("limit", Self.limit(limit))])
        let answer = try Self.decode(LastFMSimilarTracksAnswer.self, body)
        let items = answer.similartracks?.track?.items ?? []
        let similar = items.compactMap { item -> SimilarTrack? in
            guard let title = Self.clean(item.name?.value), let artist = Self.clean(item.artist?.value),
                  let match = Self.unit(item.match?.value) else { return nil }
            return SimilarTrack(artist: artist, title: title, match: match)
        }
        return Array(similar.prefix(max(0, limit)))
    }

    /// artist.getTopTracks: an artist page's "Top Songs", by Last.fm's
    /// play counts rather than only this listener's.
    public func topTracks(artist: String, limit: Int = 20) async throws -> [TopTrack] {
        let body = try await call("artist.gettoptracks", [("artist", artist), ("limit", Self.limit(limit))])
        let answer = try Self.decode(LastFMTopTracksAnswer.self, body)
        let items = answer.toptracks?.track?.items ?? []
        var tracks: [TopTrack] = []
        for (position, item) in items.enumerated() {
            guard let title = Self.clean(item.name?.value) else { continue }
            // A rank Last.fm left out is the place in its list.
            let rank = item.attributes?.rank?.value.flatMap(Self.int) ?? position + 1
            let plays = item.playcount?.value.flatMap(Self.int) ?? 0
            tracks.append(TopTrack(title: title, playcount: max(0, plays), rank: max(1, rank)))
        }
        tracks.sort { $0.rank != $1.rank ? $0.rank < $1.rank : $0.playcount > $1.playcount }
        return Array(tracks.prefix(max(0, limit)))
    }

    /// artist.getTopTags: what listeners call the artist ("shoegaze",
    /// "dream pop"), strongest first. The radio reads them as genres where a
    /// library's own tags say little (docs/RADIO.md, "Last.fm's tags").
    public func topTags(artist: String) async throws -> [Tag] {
        let body = try await call("artist.gettoptags", [("artist", artist)])
        let answer = try Self.decode(LastFMTopTagsAnswer.self, body)
        let items = answer.toptags?.tag?.items ?? []
        return items.compactMap { item -> Tag? in
            guard let name = Self.clean(item.name?.value) else { return nil }
            let count = item.count?.value.flatMap(Self.int) ?? 0
            return Tag(name: name, count: min(100, max(0, count)))
        }
    }

    /// artist.search: the pages whose name is like `artist`, as Last.fm
    /// ranks them. "Angele" and "Angèle" are two pages there, and
    /// autocorrect (and artist.getCorrection) answers "Angele" with itself,
    /// so only a search finds the other (docs/RADIO.md, "Last.fm's tags").
    public func searchArtists(_ artist: String, limit: Int = 10) async throws -> [ArtistPage] {
        let body = try await call("artist.search", [("artist", artist), ("limit", Self.limit(limit))])
        let answer = try Self.decode(LastFMArtistSearchAnswer.self, body)
        let items = answer.results?.artistmatches?.artist?.items ?? []
        return items.compactMap { item -> ArtistPage? in
            guard let name = Self.clean(item.name?.value) else { return nil }
            return ArtistPage(name: name, listeners: max(0, item.listeners?.value.flatMap(Self.int) ?? 0))
        }
    }

    /// user.getRecentTracks, one page, newest first: what the listener
    /// played since `from`, for the clock (docs/RADIO.md, "Scrobbles").
    /// The song playing now has no date yet and is left out. Read only:
    /// nothing is ever written to Last.fm.
    public func recentTracks(user: String, from: Date? = nil, page: Int = 1,
                             limit: Int = 200) async throws -> (scrobbles: [Scrobble], pages: Int) {
        var parameters = [("user", user), ("limit", String(min(200, max(1, limit)))), ("page", String(max(1, page)))]
        if let from, from.timeIntervalSince1970.isFinite {
            parameters.append(("from", String(Int(max(0, from.timeIntervalSince1970)))))
        }
        let body = try await call("user.getrecenttracks", parameters)
        let answer = try Self.decode(LastFMRecentTracksAnswer.self, body)
        let scrobbles = (answer.recenttracks?.track?.items ?? []).compactMap { item -> Scrobble? in
            guard let title = Self.clean(item.name?.value), let artist = Self.clean(item.artist?.value),
                  let uts = item.date?.uts?.value, uts.isFinite, uts > 0 else { return nil }
            return Scrobble(artist: artist, title: title, date: Date(timeIntervalSince1970: uts))
        }
        let pages = answer.recenttracks?.attributes?.totalPages?.value.flatMap(Self.int) ?? 1
        return (scrobbles, max(1, pages))
    }

    /// What Last.fm said of a username, in the same words on every client.
    public enum UserCheck: Sendable, Equatable {
        case accepted
        case unknown
        case hidden
        /// The key itself was turned down.
        case refusedKey
        case unreachable

        public var problem: String? {
            switch self {
            case .accepted: nil
            case .unknown: "Last.fm has no listener by this name"
            case .hidden: "This listener keeps their plays private on Last.fm"
            case .refusedKey: "Last.fm isn’t taking Jukebox’s questions, so your scrobbles can’t be read for now"
            case .unreachable: "Could not reach Last.fm; try again"
            }
        }
    }

    /// Whether Last.fm shows this listener's plays (one cheap call, the one
    /// the clock makes), for Settings.
    public func validateUser(_ user: String) async -> UserCheck {
        let name = user.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains(where: \.isWhitespace) else { return .unknown }
        do {
            _ = try await recentTracks(user: name, limit: 1)
            return .accepted
        } catch let failure as Failure {
            switch failure {
            case .rateLimited: return .accepted
            case .notFound: return .unknown
            case .hidden: return .hidden
            case .invalidKey: return .refusedKey
            case .other: return .unreachable
            }
        } catch {
            return .unreachable
        }
    }

    // MARK: - The request

    static let endpoint = "https://ws.audioscrobbler.com/2.0/"

    /// RFC 3986's unreserved characters, and everything else escaped. Not
    /// URLComponents' query encoding, which leaves "+" as it is: Last.fm
    /// reads "+" as a space, and "Simon + Garfunkel" must reach it as spelt.
    static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    /// Last.fm takes 1 … 1000.
    static func limit(_ limit: Int) -> String {
        String(min(1000, max(1, limit)))
    }

    func request(_ method: String, _ parameters: [(String, String)]) throws -> URLRequest {
        // autocorrect=1: "Beatles" is answered as The Beatles. format=json:
        // the default is XML.
        let pairs = [("method", method)] + parameters + [("autocorrect", "1"), ("api_key", apiKey), ("format", "json")]
        let query = pairs.map { Self.encode($0.0) + "=" + Self.encode($0.1) }.joined(separator: "&")
        guard let url = URL(string: Self.endpoint + "?" + query) else {
            throw Failure.other("Could not make a Last.fm address.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// The answer's body, or Last.fm's error as a Failure. A transport error
    /// (no network) is thrown as the transport threw it, so a caller can
    /// tell "Last.fm said no" from "nothing answered".
    func call(_ method: String, _ parameters: [(String, String)]) async throws -> Data {
        let response = try await transport.send(try request(method, parameters))
        // The error object first: Last.fm sends it with 200 as well as 403.
        if let failure = Self.failure(in: response.body) { throw failure }
        if response.status == 429 { throw Failure.rateLimited }
        guard (200..<300).contains(response.status) else {
            throw Failure.other("Last.fm answered with status \(response.status).")
        }
        return response.body
    }

    /// Last.fm's error codes (last.fm/api/errorcodes) as the four cases the
    /// app tells apart.
    static func failure(in body: Data) -> Failure? {
        guard let answer = try? JSONDecoder().decode(LastFMErrorAnswer.self, from: body),
              let code = answer.error?.value.flatMap(int) else { return nil }
        let message = answer.message?.value ?? ""
        switch code {
        // 10 invalid key, 26 suspended key, 4 authentication failed, 33 a
        // key whose owner has no Last.fm Pro (every read, from 1 December
        // 2026): none goes away by asking again.
        case 10, 26, 4, 33: return .invalidKey
        case 29: return .rateLimited
        // 6: "The artist you supplied could not be found", "Track not found".
        case 6: return .notFound
        // 17: "Login: User required to be logged in", a listener who hides
        // their recent plays.
        case 17: return .hidden
        default: return .other(message.isEmpty ? "Last.fm error \(code)." : message)
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, _ body: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: body)
        } catch {
            throw Failure.other("Last.fm's answer could not be read.")
        }
    }

    static func clean(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    /// A match in 0 … 1; nothing when it is missing.
    static func unit(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return min(1, max(0, value))
    }

    static func int(_ value: Double) -> Int? {
        guard value.isFinite, abs(value) < 1e15 else { return nil }
        return Int(value.rounded())
    }
}

extension LastFMClient: SimilaritySource {
    public var name: String { "Last.fm" }
    public var hasArtistPages: Bool { true }
}

/// Builds and keeps the SimilarityGraph: the library's own edges, and the
/// source's (ListenBrainz in the app, Last.fm before) for the artists the
/// listener plays most, a few a second, kept on disk for 30 days so a launch
/// asks again only for what is new or stale. The answers keep Last.fm's
/// shape and files (LastFMStore), whichever source gave them.
public actor SimilarityService {
    let directory: URL
    let source: (any SimilaritySource)?
    /// For the listener's scrobbles alone (`scrobbles(for:)`).
    let lastFM: LastFMClient?

    // How it paces itself; internal, so the tests can make it quick.
    /// Between two requests: four a second, under Last.fm's five.
    var minimumInterval: Duration = .milliseconds(250)
    /// After "rate limit exceeded": this, then twice this, then the round
    /// stops (`maxAttempts` requests in all).
    var backoff: Duration = .seconds(2)
    var maxAttempts = 3
    /// An answer older than this is asked again (when its artist is among
    /// those enrich is given, or its song starts a station).
    var maxAge: TimeInterval = 30 * 86_400
    var currentDate: @Sendable () -> Date = { Date() }
    /// How many similar artists to ask for: the more, the more of them a
    /// personal library has. 100 is Last.fm's own default, about 40 kB.
    var similarArtistLimit = 100

    private var store = LastFMStore()
    private var loaded = false
    /// The source said the key is not valid: nothing more is asked of it.
    private(set) var keyRejected = false
    private var nextSlot: ContinuousClock.Instant?
    /// Why the source says nothing now, for Settings and a station's page;
    /// nil while it answers. Before, a refused key or a source out of reach
    /// left the radio on the library alone without a word.
    public private(set) var trouble: SourceTrouble?
    /// While Last.fm rests after "rate limit" or no answer: nothing is
    /// asked before this, and the app asks again from then
    /// (`RadioController`). Nil for a refused key: that one stays off.
    public private(set) var retryAt: Date?
    /// The first rest, doubled after each that ends without an answer, up
    /// to `longestRest`; back to this after an answer.
    let firstRest: TimeInterval = 60
    let longestRest: TimeInterval = 3600
    private var nextRest: TimeInterval?
    /// Last.fm's own errors in a row, over every question: three say it is
    /// Last.fm that is unwell, not the one artist.
    private var failuresInARow = 0
    /// Last.fm refused the key for the scrobbles (`askLastFM`).
    private var lastFMRefused = false
    /// Bumped whenever an answer is added, so the graph is made again.
    private var answersVersion = 0
    private var libraryGraph: (index: LibrarySnapshot.Index, graph: SimilarityGraph)?
    private var merged: (index: LibrarySnapshot.Index, version: Int, lastFM: SimilarityGraph, graph: SimilarityGraph)?

    /// The listener's Last.fm name, for their scrobbles; nil or empty: none.
    let user: String?
    /// An artist's tags change slowly: asked again after half a year.
    var tagMaxAge: TimeInterval = 183 * 86_400
    /// What a tag of strength 100 counts against a genre of the files' own
    /// (1); weaker tags by their share of it. Measured in docs/RADIO.md
    /// ("Last.fm's tags").
    var tagWeight = 0.5
    /// The scrobbles kept: the clock's 21-day fade leaves 5% of a play this
    /// old.
    var scrobbleDays = 90.0
    /// At most this many pages of 200 a round.
    var scrobblePages = 10
    /// Asked again after this.
    var scrobbleRefresh: TimeInterval = 6 * 3600
    private var tagsVersion = 0
    private var tagged: (index: LibrarySnapshot.Index, version: Int, snapshot: LibrarySnapshot)?

    /// - Parameter directory: where the graph and the source's answers are
    ///   kept (the app's Caches).
    /// - Parameter source: who is asked who sounds like whom; nil, nobody.
    /// - Parameter lastFM: read for the listener's scrobbles only.
    /// - Parameter user: the listener's Last.fm name, whose scrobbles the
    ///   clock reads (`scrobbles(for:)`); nothing is ever written to Last.fm.
    public init(directory: URL, source: (any SimilaritySource)?, lastFM: LastFMClient? = nil, user: String? = nil) {
        self.directory = directory
        self.source = source
        self.lastFM = lastFM
        self.user = LastFMClient.clean(user)
    }

    /// Last.fm for everything, as before ListenBrainz.
    public init(directory: URL, lastFM: LastFMClient?, user: String? = nil) {
        self.init(directory: directory, source: lastFM, lastFM: lastFM, user: user)
    }

    // MARK: - Last.fm's tags

    /// The library as the radio reads it: with a key, each artist's Last.fm
    /// tags on disk as extra genres (LibrarySnapshot.init(tracks:artistTags:));
    /// without one, or with no tags yet, `snapshot` itself. Made once per
    /// snapshot and set of tags.
    public func radioSnapshot(for snapshot: LibrarySnapshot) -> LibrarySnapshot {
        loadIfNeeded()
        guard source != nil, !store.tags.isEmpty else { return snapshot }
        // The same library with other play counts (`withTracks`): the tags
        // made for it, on its tracks as they are now.
        if let tagged, tagged.index === snapshot.index, tagged.version == tagsVersion {
            return LibrarySnapshot(tracks: snapshot.tracks, sharingIndexOf: tagged.snapshot)
        }
        var artistTags: [String: [LibrarySnapshot.GenreTag]] = [:]
        for (key, answer) in store.tags where snapshot.index.artistByKey[key] != nil {
            let tags = Self.genreTags(answer.tags, artist: answer.name, weight: tagWeight)
            if !tags.isEmpty { artistTags[key] = tags }
        }
        let made = artistTags.isEmpty ? snapshot : LibrarySnapshot(tracks: snapshot.tracks, artistTags: artistTags)
        tagged = (snapshot.index, tagsVersion, made)
        return made
    }

    /// Asks Last.fm for the tags of up to `maxArtists` artists not asked
    /// lately: the `priority` ones first (the most liked), then the rest of
    /// the library, most songs first. Returns `radioSnapshot(for:)` with
    /// them. Stops quietly on a network error.
    public func enrichTags(snapshot: LibrarySnapshot, priority artistKeys: [String],
                           maxArtists: Int = 150) async -> LibrarySnapshot {
        loadIfNeeded()
        guard let source, !keyRejected, maxArtists > 0 else { return radioSnapshot(for: snapshot) }
        let index = snapshot.index
        let rest = index.artistKeys.indices
            .sorted { x, y in
                let cx = index.artistOwnTracks[x].count, cy = index.artistOwnTracks[y].count
                return cx != cy ? cx > cy : index.artistKeys[x] < index.artistKeys[y]
            }
            .map { index.artistKeys[$0] }
        var due: [(key: String, name: String)] = []
        var seen = Set<String>()
        for key in artistKeys + rest where seen.insert(key).inserted {
            guard let ref = snapshot.artist(key: key), !LibrarySnapshot.Index.isVarious(ref.name),
                  let name = LastFMClient.clean(ref.name) else { continue }
            if let known = store.tags[key], known.page != nil, isFresh(known.fetched, maxAge: tagMaxAge) { continue }
            due.append((key, name))
            if due.count == maxArtists { break }
        }
        if !isResting { await source.prepare(artists: Self.songs(of: due, in: snapshot)) }
        var unsaved = 0
        var failuresInARow = 0
        asking: for (key, name) in due {
            if Task.isCancelled { break }
            if let known = store.tags[key], known.page != nil, isFresh(known.fetched, maxAge: tagMaxAge) { continue }
            switch await pageAndTags(name: name, key: key, in: snapshot) {
            case let .answer(found):
                store.tags[key] = LastFMStore.TagAnswer(name: name, fetched: currentDate(), tags: found.tags, page: found.page)
                failuresInARow = 0
            case .notFound:
                store.tags[key] = LastFMStore.TagAnswer(name: name, fetched: currentDate(), tags: [], page: name)
                failuresInARow = 0
            case .failed:
                failuresInARow += 1
                if failuresInARow >= 3 { break asking }
                continue
            case .unavailable, .rateLimited, .offline:
                break asking
            }
            tagsVersion += 1
            unsaved += 1
            if unsaved >= 20 {
                store.saveTags(to: directory)
                unsaved = 0
            }
        }
        if unsaved > 0 { store.saveTags(to: directory) }
        settleRest()
        return radioSnapshot(for: snapshot)
    }

    /// Which of Last.fm's pages for a name is the artist's, and its tags.
    /// Last.fm keeps a page per spelling, and autocorrect leaves a name that
    /// has one as it is: a library's "Angele", without the accent, is a page of
    /// 2 345 listeners tagged "Slayer" and "Megadeth", hers is "Angèle", of
    /// 508 456 (20 November 2026, `radio-alternatives.md`). So a search, and
    /// of the pages with the same name but for accents, case and spacing
    /// (NameKey), the one whose tags agree best with what the library says
    /// of the artist: its files' genres, its neighbours' tags. Where the
    /// library says nothing, as of her songs (no genre, no neighbour in
    /// it), the page most listen to.
    private func pageAndTags(name: String, key: String, in snapshot: LibrarySnapshot)
        async -> Asked<(page: String, tags: [LastFMClient.Tag])> {
        let own = NameKey.artist(name)
        var pages: [LastFMClient.ArtistPage] = []
        // A source without pages (ListenBrainz) knows the artist by ID:
        // the name as filed, and nothing asked.
        let searched: Asked<[ArtistPage]> = source?.hasArtistPages == true
            ? await ask({ try await $0.searchArtists(name, limit: 10) }) : .notFound
        switch searched {
        case let .answer(found):
            var seen = Set<String>()
            pages = found.filter { NameKey.artist($0.name) == own && seen.insert($0.name).inserted }
                .sorted { $0.listeners != $1.listeners ? $0.listeners > $1.listeners : $0.name < $1.name }
        // Last.fm knows no page like it: the name as filed, as before.
        case .notFound: break
        // Last.fm's own trouble: asked again next round, not settled on
        // the filed spelling for half a year.
        case .failed: return .failed
        case .unavailable: return .unavailable
        case .rateLimited: return .rateLimited
        case .offline: return .offline
        }
        // The files' own spelling (Last.fm reads names in any case) first,
        // unless another has twice its listeners: on a real library the pages
        // a little bigger were the same artist joined otherwise ("A & B" for
        // "A, B") or a stray bracket ("Jahaan Sweet)"), and the far bigger
        // ones the right page ("Blue Öyster Cult", "Angèle").
        if let filed = pages.firstIndex(where: { $0.name.lowercased() == name.lowercased() }),
           pages[0].listeners < 2 * pages[filed].listeners {
            pages.insert(pages.remove(at: filed), at: 0)
        }
        // Three at most: past that the pages are a handful of listeners.
        let candidates = pages.isEmpty ? [LastFMClient.ArtistPage(name: name, listeners: 0)] : Array(pages.prefix(3))
        let evidence = candidates.count > 1 ? libraryGenres(of: key, in: snapshot) : [:]
        var best: (page: String, tags: [LastFMClient.Tag], agreement: Double)?
        var anyFound = false
        for page in candidates {
            let tags: [LastFMClient.Tag]
            switch await ask({ try await $0.topTags(artist: page.name) }) {
            case let .answer(answer):
                tags = answer
                anyFound = true
            case .notFound: tags = []
            case .failed: continue
            case .unavailable: return .unavailable
            case .rateLimited: return .rateLimited
            case .offline: return .offline
            }
            let agreement = Self.agreement(tags, artist: page.name, with: evidence)
            // In listeners' order: a later page must agree better to win.
            if best == nil || agreement > best!.agreement + 1e-9 { best = (page.name, tags, agreement) }
        }
        guard let best else { return .failed }
        return anyFound ? .answer((best.page, best.tags)) : .notFound
    }

    /// What the library says an artist is, by genre key: the files' genres
    /// of their own songs (1 each), and the tags Last.fm gave their
    /// neighbours, by the edge's weight and the tag's strength.
    func libraryGenres(of key: String, in snapshot: LibrarySnapshot) -> [String: Double] {
        var weights: [String: Double] = [:]
        for track in snapshot.ownTracks(artistKey: key) {
            for genre in snapshot.genreKeys(of: track) { weights[genre] = 1 }
        }
        for neighbor in parts(for: snapshot).graph.similarArtists(to: key, limit: 20) {
            guard let answer = store.tags[neighbor.key] else { continue }
            for tag in Self.genreTags(answer.tags, artist: answer.name, weight: neighbor.weight) {
                let genre = NameKey.genre(tag.name)
                weights[genre] = min(1, (weights[genre] ?? 0) + tag.weight)
            }
        }
        return weights
    }

    /// The share of a page's genre tags, by strength, that the library's
    /// genres for the artist bear out: 0 … 1, and 0 with nothing to go by.
    static func agreement(_ tags: [LastFMClient.Tag], artist: String, with genres: [String: Double]) -> Double {
        guard !genres.isEmpty else { return 0 }
        let kept = genreTags(tags, artist: artist, weight: 1)
        let total = kept.reduce(0) { $0 + $1.weight }
        guard total > 0 else { return 0 }
        return kept.reduce(0) { $0 + $1.weight * (genres[NameKey.genre($1.name)] ?? 0) } / total
    }

    /// The page asked about an artist, for every question about them:
    /// the one their tags were chosen from, else the name as filed.
    func pageName(key: String, filed name: String) -> String {
        store.tags[key]?.page ?? name
    }

    /// Tags that name no genre: "seen live", "favorites", where the artist
    /// is from, who sings.
    static let notGenres: Set<String> = [
        "seen live", "favorites", "favourites", "favorite", "favourite", "my favorite", "favorite artists",
        "love", "awesome", "beautiful", "amazing", "cool", "good", "albums i own", "spotify", "all",
        "male vocalists", "female vocalists", "male vocalist", "female vocalist", "vocalists",
        "american", "british", "english", "uk", "usa", "canadian", "australian", "german", "dutch",
        "french", "swedish", "norwegian", "japanese", "icelandic", "irish", "scottish", "belgian",
    ]

    /// An artist's tags as genres: the five strongest that name one, at
    /// `weight` × their strength. A decade ("80s") is left to the radio's
    /// own eras; the artist's own name is no genre.
    static func genreTags(_ tags: [LastFMClient.Tag], artist: String, weight: Double) -> [LibrarySnapshot.GenreTag] {
        let own = NameKey.artist(artist)
        var kept: [LibrarySnapshot.GenreTag] = []
        var keys = Set<String>()
        for tag in tags.sorted(by: { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }) where tag.count >= 10 {
            let name = tag.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = name.lowercased()
            guard !lower.isEmpty, !notGenres.contains(lower), !lower.contains(where: \.isNumber),
                  NameKey.artist(name) != own, keys.insert(NameKey.genre(name)).inserted else { continue }
            // Last.fm writes tags in lower case; a genre the files have
            // keeps the files' spelling (LibrarySnapshot).
            kept.append(LibrarySnapshot.GenreTag(name: lower.capitalized, weight: weight * Double(tag.count) / 100))
            if kept.count == 5 { break }
        }
        return kept
    }

    // MARK: - Scrobbles

    /// The listener's Last.fm plays of the last `scrobbleDays` that are
    /// library songs, as completed plays, oldest first: for the clock
    /// (TasteProfile's `scrobbles`), never written anywhere. Asked again
    /// after `scrobbleRefresh`, only what is newer. Empty without a key or a
    /// name.
    public func scrobbles(for snapshot: LibrarySnapshot) async -> ListeningHistory {
        loadIfNeeded()
        guard let user, lastFM != nil else { return ListeningHistory() }
        // Another name is another listener.
        if let kept = store.scrobbles, kept.user != user { store.scrobbles = nil }
        let now = currentDate()
        let window = now.addingTimeInterval(-scrobbleDays * 86_400)
        if store.scrobbles.map({ !isFresh($0.fetched, maxAge: scrobbleRefresh) }) ?? true {
            await fetchScrobbles(user: user, since: window)
        }
        guard let kept = store.scrobbles else { return ListeningHistory() }
        var events: [PlayEvent] = []
        for play in kept.plays.reversed() where play.date >= window {
            guard let track = snapshot.matchKeyed(artist: play.artist, artistKey: play.artistKey, titleKey: play.titleKey) else { continue }
            events.append(PlayEvent(trackID: track.id, date: play.date, listened: track.duration,
                                    duration: track.duration, outcome: .completed))
        }
        return ListeningHistory(events: events)
    }

    /// The plays since the newest kept (or since `window`), all pages or
    /// none: a page missing would leave a hole the next round never fills.
    /// More than `scrobblePages`: the oldest that many (Last.fm gives the
    /// newest first), so the newest kept moves on with no hole behind it,
    /// and the next round, asked at once, goes on from there. The newest
    /// pages first left the oldest part of the window out for good.
    private func fetchScrobbles(user: String, since window: Date) async {
        let old = store.scrobbles?.plays.filter { $0.date >= window } ?? []
        let from = max(window, old.first.map { $0.date.addingTimeInterval(1) } ?? window)
        var fresh: [LastFMClient.Scrobble] = []
        var wanted = [1]
        var more = false
        var k = 0
        while k < wanted.count {
            if Task.isCancelled { return }
            let asking = wanted[k]
            switch await askLastFM({ try await $0.recentTracks(user: user, from: from, page: asking) }) {
            case let .answer(answer):
                if asking == 1, answer.pages > scrobblePages {
                    // Page 1 is the newest: left for a later round.
                    more = true
                    wanted += Array((answer.pages - scrobblePages + 1)...answer.pages)
                } else {
                    fresh += answer.scrobbles
                    if asking == 1, answer.pages >= 2 { wanted += Array(2...answer.pages) }
                }
            case .notFound:
                // No such listener, or plays kept private: nothing, asked
                // again later.
                fresh = []
                wanted = []
            case .failed, .unavailable, .rateLimited, .offline:
                return
            }
            k += 1
        }
        var seen = Set<String>()
        var plays: [LastFMStore.ScrobbleAnswer.Play] = []
        let made = fresh.map { s in
            LastFMStore.ScrobbleAnswer.Play(artist: s.artist, title: s.title, date: s.date,
                                            artistKey: NameKey.artist(s.artist), titleKey: NameKey.title(s.title))
        }
        for play in (made + old).sorted(by: { $0.date > $1.date })
        where play.date >= window && seen.insert("\(play.date.timeIntervalSince1970)|\(play.artistKey)|\(play.titleKey)").inserted {
            plays.append(play)
        }
        store.scrobbles = LastFMStore.ScrobbleAnswer(user: user, fetched: more ? Date(timeIntervalSince1970: 0) : currentDate(), plays: plays)
        store.saveScrobbles(to: directory)
    }

    /// The graph as it is now: the library's edges, plus what is on disk.
    public func graph(for snapshot: LibrarySnapshot) -> SimilarityGraph {
        parts(for: snapshot).graph
    }

    /// Asks Last.fm about up to `maxArtists` artists, most liked first, that
    /// are not on disk or are stale, and returns the graph with them.
    /// Nothing when there is no key. Stops quietly on a network error.
    public func enrich(snapshot: LibrarySnapshot, priority artistKeys: [String],
                       maxArtists: Int = 150) async -> SimilarityGraph {
        loadIfNeeded()
        guard let source, !keyRejected, maxArtists > 0 else { return graph(for: snapshot) }

        let due = dueArtists(in: snapshot, priority: artistKeys, max: maxArtists)
        if !isResting { await source.prepare(artists: Self.songs(of: due, in: snapshot)) }
        var answered = 0
        var unsaved = 0
        var failuresInARow = 0
        asking: for (key, name) in due {
            if Task.isCancelled { break }
            // Another round may have asked meanwhile: the actor serves other
            // calls while this one waits for Last.fm.
            if let known = store.artists[key], isFresh(known.fetched), known.name == name { continue }
            let limit = similarArtistLimit
            switch await ask({ try await $0.similarArtists(to: name, limit: limit) }) {
            case let .answer(similar):
                store.artists[key] = LastFMStore.ArtistAnswer(
                    name: name, fetched: currentDate(),
                    similar: similar.map { .init(name: $0.name, match: $0.match, key: NameKey.artist($0.name)) })
                failuresInARow = 0
            case .notFound:
                store.artists[key] = LastFMStore.ArtistAnswer(name: name, fetched: currentDate(), similar: [])
                failuresInARow = 0
            case .failed:
                // Last.fm's own error about one artist: the next may work;
                // three in a row say it is Last.fm that is unwell.
                failuresInARow += 1
                if failuresInARow >= 3 { break asking }
                continue
            case .unavailable, .rateLimited, .offline:
                break asking
            }
            answersVersion += 1
            answered += 1
            unsaved += 1
            // Now and then, so an app closed halfway keeps most of it.
            if unsaved >= 20 {
                store.saveArtists(to: directory)
                unsaved = 0
            }
        }
        if unsaved > 0 { store.saveArtists(to: directory) }
        let parts = parts(for: snapshot)
        if answered > 0 { LastFMStore.saveGraph(parts.lastFM, to: directory) }
        settleRest()
        return parts.graph
    }

    /// The source's similar tracks for one track, as library tracks, for a
    /// song station. Empty when there is no source or nothing matches.
    public func similarTracks(to track: Track, in snapshot: LibrarySnapshot) async -> [Neighbor] {
        loadIfNeeded()
        guard source != nil else { return [] }
        // The artist it is filed under, as one name: "MC Polder", not "MC
        // Polder; Lyric Engine", which Last.fm does not know.
        let artistName = snapshot.primaryArtistKey(of: track).flatMap { snapshot.artist(key: $0)?.name }
            ?? track.primaryArtist?.name
        guard let filed = LastFMClient.clean(artistName), let title = LastFMClient.clean(track.name) else { return [] }
        let artist = pageName(key: NameKey.artist(filed), filed: filed)
        let cacheKey = NameKey.artist(filed) + "|" + NameKey.title(title)

        var answer = store.tracks[cacheKey]
        if answer.map({ !isFresh($0.fetched) || $0.artist != artist }) ?? true {
            var fresh: [LastFMClient.SimilarTrack]?
            switch await ask({ try await $0.similarTracks(artist: artist, title: title, limit: 100) }) {
            case let .answer(similar): fresh = similar
            case .notFound: fresh = []
            // A stale answer is better than none.
            case .failed, .unavailable, .rateLimited, .offline: fresh = nil
            }
            if let fresh {
                let made = LastFMStore.TrackAnswer(
                    trackID: track.id, artist: artist, title: title, fetched: currentDate(),
                    similar: fresh.map { .init(artist: $0.artist, title: $0.title, match: $0.match,
                                               artistKey: NameKey.artist($0.artist), titleKey: NameKey.title($0.title)) })
                answer = made
                store.tracks[cacheKey] = made
                answersVersion += 1
                store.saveTracks(to: directory)
            }
        }
        guard let answer else { return [] }

        var seen: Set<ItemID> = [track.id]
        var neighbors: [Neighbor] = []
        for similar in answer.similar.sorted(by: { $0.match > $1.match }) where similar.match > 0 {
            guard let match = snapshot.matchKeyed(artist: similar.artist, artistKey: similar.artistKey, titleKey: similar.titleKey),
                  seen.insert(match.id).inserted else { continue }
            neighbors.append(Neighbor(key: match.id, weight: similar.match))
        }
        return neighbors
    }

    /// The source's top tracks of an artist, as library tracks, most played
    /// first. Empty when there is no source, or it has none (ListenBrainz).
    public func topTracks(artist: ArtistRef, in snapshot: LibrarySnapshot, limit: Int = 10) async -> [Track] {
        loadIfNeeded()
        guard source?.hasArtistPages == true, limit > 0, let filed = LastFMClient.clean(artist.name) else { return [] }
        let artistKey = NameKey.artist(filed)
        let name = pageName(key: artistKey, filed: filed)

        var answer = store.top[artistKey]
        if answer.map({ !isFresh($0.fetched) || $0.artist != name }) ?? true {
            // More than asked for: not every song Last.fm knows is in the
            // library.
            let wanted = max(50, limit * 3)
            var fresh: [LastFMClient.TopTrack]?
            switch await ask({ try await $0.topTracks(artist: name, limit: wanted) }) {
            case let .answer(tracks): fresh = tracks
            case .notFound: fresh = []
            case .failed, .unavailable, .rateLimited, .offline: fresh = nil
            }
            if let fresh {
                let made = LastFMStore.TopAnswer(
                    artist: name, fetched: currentDate(),
                    tracks: fresh.map { .init(title: $0.title, playcount: $0.playcount, rank: $0.rank, titleKey: NameKey.title($0.title)) })
                answer = made
                store.top[artistKey] = made
                store.saveTop(to: directory)
            }
        }
        guard let answer else { return [] }

        var seen = Set<ItemID>()
        var tracks: [Track] = []
        for top in answer.tracks.sorted(by: { $0.rank < $1.rank }) {
            guard let match = snapshot.matchKeyed(artist: name, artistKey: artistKey, titleKey: top.titleKey),
                  seen.insert(match.id).inserted else { continue }
            tracks.append(match)
            if tracks.count == limit { break }
        }
        return tracks
    }

    // MARK: - For the tests

    func setPacing(minimumInterval: Duration, backoff: Duration) {
        self.minimumInterval = minimumInterval
        self.backoff = backoff
        nextSlot = nil
    }

    func setDate(_ date: @escaping @Sendable () -> Date) {
        currentDate = date
    }

    func setTagWeight(_ weight: Double) {
        tagWeight = weight
        tagsVersion += 1
    }

    // MARK: - Inside

    /// What one request came to.
    enum Asked<Value: Sendable>: Sendable {
        case answer(Value)
        /// The source does not know it: an answer of nothing, and kept as one.
        case notFound
        /// No source, or it turned the key down.
        case unavailable
        /// Still "rate limit exceeded" after backing off.
        case rateLimited
        /// The source's own error, for this request.
        case failed
        /// No answer: no network, or the task was cancelled.
        case offline
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        store = LastFMStore.load(from: directory)
    }

    func isFresh(_ fetched: Date, maxAge: TimeInterval? = nil) -> Bool {
        let age = currentDate().timeIntervalSince(fetched)
        // A date well ahead of now (the clock was changed) is stale too.
        return age >= -3600 && age < (maxAge ?? self.maxAge)
    }

    /// One question at the source's pace, backing off when it asks to.
    private func ask<Value: Sendable>(_ work: @Sendable (any SimilaritySource) async throws -> Value) async -> Asked<Value> {
        guard let source, !keyRejected else { return .unavailable }
        // Resting: not asked again before its time, by any round.
        if let retryAt, currentDate() < retryAt { return .rateLimited }
        var attempt = 0
        while true {
            do {
                try await waitForSlot()
                let value = try await work(source)
                answered()
                return .answer(value)
            } catch let failure as SourceFailure {
                switch failure {
                case .invalidKey:
                    keyRejected = true
                    trouble = .keyRefused(source: source.name)
                    retryAt = nil
                    return .unavailable
                case .notFound, .hidden:
                    answered()
                    return .notFound
                case .other:
                    failuresInARow += 1
                    if failuresInARow >= 3 { rest() }
                    return .failed
                case .rateLimited:
                    attempt += 1
                    guard attempt < maxAttempts else {
                        rest()
                        return .rateLimited
                    }
                    // Every request waits, not only this one: they share the slot.
                    holdRequests(for: backoff * (1 << (attempt - 1)))
                }
            } catch {
                // Cancelled (a newer round, the switch turned off) says
                // nothing about the source; no answer does.
                if !Task.isCancelled, !(error is CancellationError) { rest() }
                return .offline
            }
        }
    }

    /// One scrobbles request, at the same pace. Apart from `ask`: Last.fm
    /// refusing the key (as it does every key without Pro since 1 December
    /// 2026) leaves the radio's source and its trouble line as they are.
    private func askLastFM<Value: Sendable>(_ work: @Sendable (LastFMClient) async throws -> Value) async -> Asked<Value> {
        guard let lastFM, !lastFMRefused else { return .unavailable }
        do {
            try await waitForSlot()
            return .answer(try await work(lastFM))
        } catch let failure as SourceFailure {
            // Refused once: not asked again until the app opens again.
            if failure == .invalidKey { lastFMRefused = true }
            return failure == .notFound || failure == .hidden ? .notFound : .failed
        } catch {
            return .offline
        }
    }

    /// Up to three of the library's songs by each artist, for a source
    /// that looks artists up by a song (`SimilaritySource.prepare`): theirs
    /// alone first, so the answer names them and nobody else. Three, as one
    /// song the lookup does not know would leave the artist unknown for a
    /// month.
    static func songs(of artists: [(key: String, name: String)], in snapshot: LibrarySnapshot) -> [(name: String, songs: [String])] {
        artists.compactMap { artist in
            let own = snapshot.ownTracks(artistKey: artist.key)
            let titles = (own.filter { $0.artists.count <= 1 } + own.filter { $0.artists.count > 1 }).map(\.name)
            var seen = Set<String>()
            let three = Array(titles.filter { seen.insert(NameKey.title($0)).inserted }.prefix(3))
            return three.isEmpty ? nil : (artist.name, three)
        }
    }

    /// Resting after "rate limit" or no answer (`retryAt`).
    private var isResting: Bool {
        retryAt.map { currentDate() < $0 } ?? false
    }

    /// The source answered: whatever was wrong is over.
    private func answered() {
        failuresInARow = 0
        nextRest = nil
        retryAt = nil
        trouble = nil
    }

    /// A round after the rest that had nothing to ask: nothing was refused,
    /// so nothing to say, and no reason to try again on a timer (which
    /// would wake every second, asking nothing).
    private func settleRest() {
        guard let retryAt, currentDate() >= retryAt else { return }
        self.retryAt = nil
        trouble = nil
    }

    /// No answer, or still "rate limit": nothing asked for a while, longer
    /// each time.
    private func rest() {
        let rest = nextRest ?? firstRest
        nextRest = min(longestRest, rest * 2)
        retryAt = currentDate().addingTimeInterval(rest)
        trouble = source.map { .notAnswering(source: $0.name) }
        failuresInARow = 0
    }

    /// Requests start at least `minimumInterval` apart, whoever asks: the
    /// slot is taken before the wait, so two rounds interleaving on the actor
    /// still keep the pace; and counted again from when the wait ended, so
    /// one that woke late does not leave the next less room (measured: 36 ms
    /// between two requests 40 ms apart, before).
    private func waitForSlot() async throws {
        let clock = ContinuousClock()
        let now = clock.now
        let slot = max(now, nextSlot ?? now)
        nextSlot = slot.advanced(by: minimumInterval)
        if slot > now { try await clock.sleep(until: slot, tolerance: nil) }
        try Task.checkCancellation()
        let woke = clock.now.advanced(by: minimumInterval)
        if let next = nextSlot, next < woke { nextSlot = woke }
    }

    private func holdRequests(for duration: Duration) {
        let now = ContinuousClock().now
        nextSlot = max(nextSlot ?? now, now.advanced(by: duration))
    }

    /// The priority artists that are in the library and not freshly asked
    /// about, in the order given, at most `max`.
    private func dueArtists(in snapshot: LibrarySnapshot, priority: [String], max: Int) -> [(key: String, name: String)] {
        var due: [(key: String, name: String)] = []
        var seen = Set<String>()
        for key in priority where seen.insert(key).inserted {
            guard let ref = snapshot.artist(key: key), !LibrarySnapshot.Index.isVarious(ref.name),
                  let filed = LastFMClient.clean(ref.name) else { continue }
            // Last.fm's own page for them, once the tags found it: an answer
            // asked under the files' spelling is asked again there.
            let name = pageName(key: key, filed: filed)
            if let known = store.artists[key], isFresh(known.fetched), known.name == name { continue }
            due.append((key, name))
            if due.count == max { break }
        }
        return due
    }

    private func libraryEdges(for snapshot: LibrarySnapshot) -> SimilarityGraph {
        if let libraryGraph, libraryGraph.index === snapshot.index { return libraryGraph.graph }
        var graph = SimilarityGraph.fromLibrary(snapshot)
        // Moods and tempo where the server passes them (Navidrome): songs
        // in the same mood are near. Nothing for an untagged library.
        graph.merge(MoodEdges.graph(for: snapshot.tracks))
        libraryGraph = (snapshot.index, graph)
        return graph
    }

    /// Last.fm's edges mapped onto this library, and merged with the
    /// library's own; made once per snapshot and set of answers.
    private func parts(for snapshot: LibrarySnapshot) -> (lastFM: SimilarityGraph, graph: SimilarityGraph) {
        loadIfNeeded()
        if let merged, merged.index === snapshot.index, merged.version == answersVersion {
            return (merged.lastFM, merged.graph)
        }
        let lastFM = lastFMEdges(for: snapshot)
        var graph = libraryEdges(for: snapshot)
        graph.merge(lastFM)
        merged = (snapshot.index, answersVersion, lastFM, graph)
        return (lastFM, graph)
    }

    /// Last.fm's answers as edges between this library's artists and
    /// tracks: from the artist asked about to each similar artist the
    /// library has, weighted by Last.fm's match.
    private func lastFMEdges(for snapshot: LibrarySnapshot) -> SimilarityGraph {
        var graph = SimilarityGraph()
        let index = snapshot.index
        if !store.hasArtistFile, store.artists.isEmpty, let saved = store.savedGraph {
            // Only the graph is left (the answers' file is gone or from
            // another version): its edges between artists still here.
            for (a, edges) in saved.artistEdges where index.artistByKey[a] != nil {
                for (b, weight) in edges where index.artistByKey[b] != nil {
                    if saved.isEnriched(a) {
                        graph.addArtistEdge(a, b, weight: weight)
                    } else {
                        graph.setArtistEdge(a, b, weight: weight)
                    }
                }
            }
        }
        for (asked, answer) in store.artists where index.artistByKey[asked] != nil {
            for similar in answer.similar {
                guard let key = snapshot.matchArtistKeyed(similar.name, key: similar.key), key != asked else { continue }
                graph.addArtistEdge(asked, key, weight: similar.match)
            }
        }
        // Song stations' answers, for tracks still in the library: a song
        // station started again has Last.fm's songs from its first pick.
        for answer in store.tracks.values where index.trackByID[answer.trackID] != nil {
            for similar in answer.similar where similar.match > 0 {
                if let match = snapshot.matchKeyed(artist: similar.artist, artistKey: similar.artistKey, titleKey: similar.titleKey),
                   match.id != answer.trackID {
                    graph.addTrackEdge(from: answer.trackID, to: match.id, weight: similar.match)
                }
            }
        }
        return graph
    }
}

// MARK: - Matching with the keys already made

extension LibrarySnapshot {
    /// `matchArtist(_:)` for a name whose NameKey is known: NameKey is about
    /// 25 µs a name on Linux, and the graph matches every answer again for
    /// every snapshot.
    func matchArtistKeyed(_ name: String, key: String) -> String? {
        if index.artistByKey[key] != nil { return key }
        // "A feat. B" or "A; B": matchArtist splits it (and keys it again,
        // so only for names that are joined).
        guard Index.splitArtistNames(name).count > 1 else { return nil }
        return matchArtist(name)
    }

    /// `match(artist:title:)` with the keys already made.
    func matchKeyed(artist name: String, artistKey: String, titleKey: String) -> Track? {
        guard !titleKey.isEmpty, let key = matchArtistKeyed(name, key: artistKey), let a = index.artistByKey[key] else { return nil }
        let candidates = index.titles.tracks(artist: a, titleKey: titleKey, index: index, tracks: tracks)
        return candidates.min { index.prefer(tracks[$0], over: tracks[$1], $0, $1) }.map { tracks[$0] }
    }
}
