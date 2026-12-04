// Where the radio's outside knowledge comes from: who sounds like whom,
// which songs go together, what an artist's music is called. SimilarityService
// asks one source and keeps its answers in the same shape whichever it is.
// ListenBrainz is the app's (ListenBrainz/ListenBrainz.swift, no key);
// Last.fm's client answers the same questions (LastFM/LastFM.swift), and
// since 1 December 2026 refuses them to a key without Last.fm Pro.

import Foundation

public protocol SimilaritySource: Sendable {
    /// The service's name, for the line that says it is not answering.
    var name: String { get }
    /// Whether the source keeps a page per artist name, with a search and
    /// the artist's top songs (Last.fm, where "Angele" and "Angèle" are two
    /// pages). Without, `searchArtists` and `topTracks` are never asked.
    var hasArtistPages: Bool { get }
    /// Before a round asks about these artists: a source that knows
    /// artists by ID looks them up here, all at once, by a few of the
    /// library's titles by each. Nothing for Last.fm, which takes names.
    func prepare(artists: [(name: String, songs: [String])]) async
    func similarArtists(to artist: String, limit: Int) async throws -> [SimilarArtist]
    func similarTracks(artist: String, title: String, limit: Int) async throws -> [SimilarTrack]
    /// The artist's songs most listened to, most first.
    func topTracks(artist: String, limit: Int) async throws -> [TopTrack]
    func topTags(artist: String) async throws -> [ArtistTag]
    /// The source's pages by a name like this one.
    func searchArtists(_ artist: String, limit: Int) async throws -> [ArtistPage]
}

extension SimilaritySource {
    public func prepare(artists: [(name: String, songs: [String])]) async {}
    public func topTracks(artist: String, limit: Int) async throws -> [TopTrack] { [] }
    public func searchArtists(_ artist: String, limit: Int) async throws -> [ArtistPage] { [] }
}

public struct SimilarArtist: Codable, Sendable, Hashable {
    public var name: String
    /// 0 … 1.
    public var match: Double

    public init(name: String, match: Double) {
        self.name = name
        self.match = match
    }
}

public struct SimilarTrack: Codable, Sendable, Hashable {
    public var artist: String
    public var title: String
    /// 0 … 1.
    public var match: Double

    public init(artist: String, title: String, match: Double) {
        self.artist = artist
        self.title = title
        self.match = match
    }
}

public struct TopTrack: Codable, Sendable, Hashable {
    public var title: String
    public var playcount: Int
    /// 1 is the most played.
    public var rank: Int

    public init(title: String, playcount: Int, rank: Int) {
        self.title = title
        self.playcount = playcount
        self.rank = rank
    }
}

/// An artist's tag or genre, as many listeners gave it: 100 for the
/// artist's strongest, the rest relative to it.
public struct ArtistTag: Codable, Sendable, Hashable {
    public var name: String
    /// 0 … 100.
    public var count: Int

    public init(name: String, count: Int) {
        self.name = name
        self.count = count
    }
}

/// A page a source has for a name, and how many listen to it.
public struct ArtistPage: Codable, Sendable, Hashable {
    public var name: String
    public var listeners: Int

    public init(name: String, listeners: Int) {
        self.name = name
        self.listeners = listeners
    }
}

/// What went wrong with a question, as the service tells them apart.
public enum SourceFailure: Error, Sendable, Equatable, LocalizedError {
    /// The key, or the client, was turned down: asking again will not help.
    case invalidKey
    case rateLimited
    case notFound
    /// The listener keeps their plays to themselves (Last.fm's error 17).
    case hidden
    case other(String)

    public var errorDescription: String? {
        switch self {
        case .invalidKey: "The service did not accept Jukebox's questions."
        case .rateLimited: "The service asks to wait a moment."
        case .notFound: "The service does not know that."
        case .hidden: "These plays are private."
        case let .other(message): message
        }
    }
}

/// Why the radio hears nothing from its source, in the same words on every
/// client: by the switch in Settings › Radio (Preferences › Radio on
/// Linux), and on a station's page. Calm, no pop-up: the radio plays on
/// from the library and what the source said before.
public enum SourceTrouble: Sendable, Equatable {
    /// The source turned Jukebox down: off until the app is opened again.
    case keyRefused(source: String)
    /// "Rate limit", or no answer: asked again later, a little later each
    /// time (`SimilarityService.retryAt`).
    case notAnswering(source: String)

    public var text: String {
        switch self {
        case let .keyRefused(source): "\(source) isn’t taking Jukebox’s questions; stations use your library for now"
        case let .notAnswering(source): "\(source) isn’t answering; stations use your library for now"
        }
    }
}
