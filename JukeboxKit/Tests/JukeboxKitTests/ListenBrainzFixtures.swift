// ListenBrainz and MusicBrainz for the tests, which do not reach them: real
// answers captured on 4 December 2026 (the first rows of each), and a
// transport that answers by the path asked, keeping every request.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JukeboxKit

/// Answers instead of ListenBrainz and MusicBrainz, and keeps what it was asked.
final class ListenBrainzMockTransport: HTTPTransport, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> HTTPResponse

    private let lock = NSLock()
    private let handler: Handler
    private var sent: [URLRequest] = []

    init(_ handler: @escaping Handler = { ListenBrainzFixtures.answer($0) }) {
        self.handler = handler
    }

    var requests: [URLRequest] { lock.withLock { sent } }
    var paths: [String] { requests.compactMap { $0.url?.path } }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        lock.withLock { sent.append(request) }
        return try handler(request)
    }
}

enum ListenBrainzFixtures {
    static func respond(_ status: Int, _ body: String) -> HTTPResponse {
        HTTPResponse(status: status, headers: ["Content-Type": "application/json"], body: Data(body.utf8))
    }

    /// The labs host's and MusicBrainz's answers, by path: the lookup by
    /// artist as asked, the rest for Nils Frahm and "Says".
    static func answer(_ request: URLRequest) -> HTTPResponse {
        switch request.url?.path ?? "" {
        case "/acr-lookup/json": respond(200, lookup(request.httpBody ?? Data()))
        case "/similar-artists/json": respond(200, nilsSimilarArtists)
        case "/similar-recordings/json": respond(200, saysSimilarRecordings)
        case "/ws/2/artist/" + nils: respond(200, nilsGenres)
        default: respond(404, #"{"error":"Not Found"}"#)
        }
    }

    static let nils = "d03a54bc-6e07-4c04-a8d4-7fbf2bd07a01"

    /// The rows the lookup knows, by "artist|title" or else by artist: real
    /// ones for Nils Frahm and Gorillaz; made-up credits of two artists,
    /// which name nobody alone.
    static let known: [String: String] = [
        "Nils Frahm": #"{"artist_credit_arg": "Nils Frahm", "recording_arg": "Says", "artist_credit_name": "Nils Frahm", "release_name": "Spaces", "recording_name": "Says", "artist_credit_id": 581000, "artist_mbids": ["d03a54bc-6e07-4c04-a8d4-7fbf2bd07a01"], "release_mbid": "23847387-4be6-4a19-9430-b0a92d8df5b2", "recording_mbid": "dcb587df-513b-4279-9ffb-c7df943bbd10"}"#,
        "Gorillaz": #"{"artist_credit_arg": "Gorillaz", "recording_arg": "Feel Good Inc.", "artist_credit_name": "Gorillaz", "release_name": "Demon Days", "recording_name": "Feel Good Inc.", "artist_credit_id": 22532, "artist_mbids": ["e21857d5-3256-4547-afb3-4b6ded592596"], "release_mbid": "2968b394-7ca8-3b6a-a3ec-a0239adb01c9", "recording_mbid": "084982b8-926c-49f8-87c0-839635655676"}"#,
        "Two Together": #"{"artist_credit_name": "Two Together", "recording_name": "Duet", "artist_mbids": ["11111111-1111-1111-1111-111111111111", "22222222-2222-2222-2222-222222222222"], "recording_mbid": "33333333-3333-3333-3333-333333333333"}"#,
        "Nils Frahm|Duet With Somebody": #"{"artist_credit_name": "Nils Frahm & Somebody", "recording_name": "Duet With Somebody", "artist_mbids": ["d03a54bc-6e07-4c04-a8d4-7fbf2bd07a01", "22222222-2222-2222-2222-222222222222"], "recording_mbid": "44444444-4444-4444-4444-444444444444"}"#,
    ]

    /// acr-lookup's answer to a POST of rows: a row for each it knows, with
    /// the position asked as `index`, in no particular order (as the real
    /// one, which answered 2 before 0); nothing for the rest.
    static func lookup(_ body: Data) -> String {
        let asked = (try? JSONSerialization.jsonObject(with: body) as? [[String: String]]) ?? []
        let rows = asked.enumerated().reversed().compactMap { i, row -> String? in
            let artist = row["artist_credit_name"] ?? ""
            guard let known = known[artist + "|" + (row["recording_name"] ?? "")] ?? known[artist] else { return nil }
            return #"{"index": \#(i), "# + known.dropFirst()
        }
        return "[" + rows.joined(separator: ", ") + "]"
    }

    static let nilsSimilarArtists = #"""
    [{"artist_mbid": "6655955b-1c1e-4bcb-84e4-81bcd9efab30", "name": "Ólafur Arnalds", "comment": "Icelandic multi‐instrumentalist and producer", "type": "Person", "gender": "Male", "score": 3334, "reference_mbid": "d03a54bc-6e07-4c04-a8d4-7fbf2bd07a01"}, {"artist_mbid": "509f20b2-5df3-4aec-9bbc-002131fb3f99", "name": "Max Richter", "comment": "German pianist and score composer", "type": "Person", "gender": "Male", "score": 2900, "reference_mbid": "d03a54bc-6e07-4c04-a8d4-7fbf2bd07a01"}, {"artist_mbid": "0b0c25f4-f31c-46a5-a4fb-ccbf53d663bd", "name": "Jon Hopkins", "comment": "", "type": "Person", "gender": "Male", "score": 2613, "reference_mbid": "d03a54bc-6e07-4c04-a8d4-7fbf2bd07a01"}, {"artist_mbid": "6ea0f255-4920-44e4-89ff-586c27b219a0", "name": "Goldmund", "comment": "Keith Kenniff", "type": "Person", "gender": "Male", "score": 2163, "reference_mbid": "d03a54bc-6e07-4c04-a8d4-7fbf2bd07a01"}, {"artist_mbid": "f22942a1-6f70-4f48-866e-238cb2308fbd", "name": "Aphex Twin", "comment": "", "type": "Person", "gender": "Male", "score": 1901, "reference_mbid": "d03a54bc-6e07-4c04-a8d4-7fbf2bd07a01"}]
    """#

    static let saysSimilarRecordings = #"""
    [{"recording_mbid": "2f69176a-5a5e-4b08-94c4-142da725d74c", "recording_name": "Near Light", "artist_credit_name": "Ólafur Arnalds", "artist_credit_mbids": null, "release_name": "Living Room Songs", "release_mbid": "eff8b751-a6ca-4312-ab05-772e99796dbe", "caa_id": 5930050424, "caa_release_mbid": "f2bccdf5-f18d-46bb-9bfb-0296b27b46b8", "score": 46, "reference_mbid": "dcb587df-513b-4279-9ffb-c7df943bbd10"}, {"recording_mbid": "afcb8fec-0767-4d20-a586-902756e1292e", "recording_name": "Steep Hills of Vicodin Tears", "artist_credit_name": "A Winged Victory for The Sullen", "artist_credit_mbids": null, "release_name": "A Winged Victory for the Sullen", "release_mbid": "e8a658ae-9c4d-4e4f-b5e2-2981efaa55a0", "caa_id": 39370496283, "caa_release_mbid": "1b77d612-7fc5-404a-b53a-36ef02793f61", "score": 41, "reference_mbid": "dcb587df-513b-4279-9ffb-c7df943bbd10"}, {"recording_mbid": "e9958c16-b961-4f49-a595-74cab94dbe64", "recording_name": "Looped", "artist_credit_name": "Kiasmos", "artist_credit_mbids": null, "release_name": "Kiasmos", "release_mbid": "73e4a3e9-bb1d-4243-9c1b-f285fc842248", "caa_id": 8779262560, "caa_release_mbid": "dac46d09-412c-4e23-a3a6-9348ec554d7e", "score": 40, "reference_mbid": "dcb587df-513b-4279-9ffb-c7df943bbd10"}, {"recording_mbid": "27c00327-8bac-497b-a925-b73c281ae5e3", "recording_name": "Sleepers Beat Theme", "artist_credit_name": "Ben Lukas Boysen", "artist_credit_mbids": null, "release_name": "Spells", "release_mbid": "e13e9e75-456f-4c1b-83c6-2ff3f54cd8ed", "caa_id": 14054349043, "caa_release_mbid": "60d67abf-e386-4a6e-a828-f386dd6be58d", "score": 35, "reference_mbid": "dcb587df-513b-4279-9ffb-c7df943bbd10"}]
    """#

    /// MusicBrainz's artist with `inc=genres`, without the fields not read.
    static let nilsGenres = #"""
    {"id": "d03a54bc-6e07-4c04-a8d4-7fbf2bd07a01", "name": "Nils Frahm", "type": "Person", "country": "DE", "disambiguation": "German pianist and score composer", "genres": [{"disambiguation": "", "name": "ambient", "id": "608b0471-7531-4854-a348-e698c69cb699", "count": 1}, {"disambiguation": "", "name": "electronic", "id": "89255676-1f14-4dd8-bbad-fca839d6aff4", "count": 1}, {"disambiguation": "", "name": "instrumental", "id": "4ae63770-68af-4fae-b0f1-5e53f372c743", "count": 3}, {"count": 1, "disambiguation": "", "name": "minimalism", "id": "8d9a00db-0b8b-41ff-9af7-d0f96793bdc5"}, {"disambiguation": "", "name": "modern classical", "id": "e328c306-8e35-46d2-93c3-623412ec7c13", "count": 3}]}
    """#

    /// MusicBrainz when asked too often.
    static let busy = #"{"error": "The MusicBrainz web server is currently busy. Please try again later."}"#
    /// The labs host for a dataset it does not serve (shortened).
    static let badDataset = "<!doctype html>\n<html lang=en>\n<title>400 Bad Request</title>\n<h1>Bad Request</h1>"
}
