// The addresses that leave the transport (a song's stream, a cast's, a
// download, the remote control's websocket) wait for the home network as
// every call does: each server's own, run through PlainHTTPGuard at home
// and in the café (SignInFailureTests.home, .cafe).

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JukeboxKit
import Testing

@Suite("Plain http addresses outside the transport")
struct PlainHTTPAddressesTests {
    static let identity = SubsonicFixtures.identity

    /// Every address a server hands a player, a TV, a download or a socket,
    /// each with the account's token in it.
    static func addresses() throws -> [URL] {
        let track = Track(id: "s1", name: "Song")
        let jellyfin = JellyfinClient(serverURL: try #require(URL(string: "http://192.168.1.10:8096")), identity: identity,
                                      accessToken: "tok", userID: "u")
        let subsonic = SubsonicClient(credentials: SubsonicFixtures.credentials(url: try #require(URL(string: "http://192.168.1.20:4533"))),
                                      identity: identity)
        let plex = PlexServer(credentials: PlexSignInTests.signedInAtHome(), identity: identity)
        return [
            jellyfin.streamURL(trackID: "s1", quality: .original, playSessionID: "p"),
            jellyfin.castURL(for: track).url,
            jellyfin.downloadURL(trackID: "s1", quality: .original),
            try #require(jellyfin.sessionSocketURL),
            subsonic.streamURL(for: track, quality: .original, playSessionID: "p"),
            subsonic.castURL(for: track).url,
            subsonic.downloadURL(for: track, quality: .original),
            plex.streamURL(for: track, quality: .low, playSessionID: "p"),
            plex.downloadURL(for: track, quality: .normal),
        ]
    }

    @Test("Each carries its token, and goes at home only")
    func homeOnly() throws {
        for url in try Self.addresses() {
            #expect(PlainHTTPGuard.carriesCredentials(URLRequest(url: url)), "\(url)")
            LocalNetwork.$standIn.withValue(SignInFailureTests.cafe) {
                #expect(!PlainHTTPGuard.mayFetch(url), "café: \(url)")
                #expect(!PlainHTTPGuard.mayFetchNow(url), "café: \(url)")
                #expect(PlainHTTPGuard.refusal(for: url)?.contains("isn't on the network") == true, "\(url)")
            }
            LocalNetwork.$standIn.withValue(SignInFailureTests.home) {
                #expect(PlainHTTPGuard.mayFetch(url), "home: \(url)")
                // A literal address needs no lookup: known at once.
                #expect(PlainHTTPGuard.mayFetchNow(url), "home: \(url)")
            }
        }
    }

    @Test("At home by the addresses, the token goes only to the server that says it is the account's")
    func homeByIdentity() throws {
        let jellyfin = ServerCredentials(kind: .jellyfin, serverURL: try #require(URL(string: "http://192.168.1.77:8096")),
                                         serverID: "ab12cd", serverName: "Home", userID: "u", userName: "u",
                                         secret: .jellyfinToken("tok"))
        var plex = ServerCredentials(kind: .plex, serverURL: try #require(URL(string: "http://192.168.1.78:32400")),
                                     serverID: "plex-home", serverName: "Home", userID: "1", userName: "me",
                                     secret: .plexToken("tok"))
        plex.addresses = [plex.serverURL]
        _ = MusicServers.open(jellyfin, identity: Self.identity)
        _ = MusicServers.open(plex, identity: Self.identity)
        let stream = try #require(URL(string: "http://192.168.1.77:8096/Audio/s1/universal?ApiKey=tok"))
        let plexStream = try #require(URL(string: "http://192.168.1.78:32400/library/parts/1/file.flac?X-Plex-Token=tok"))
        // The same addresses as home; the server there answers `ids` by its question's path.
        func home(_ ids: [String: String]?) -> LocalNetwork {
            var network = SignInFailureTests.home
            network.identify = { url in ids.map { $0[url.path] ?? "" } }
            return network
        }
        let info = try #require(URL(string: "http://192.168.1.77:8096/System/Info/Public"))
        let own = ["/System/Info/Public": "AB12CD", "/identity": "plex-home"]
        LocalNetwork.$standIn.withValue(home(own)) {
            #expect(PlainHTTPGuard.mayFetch(stream))
            #expect(PlainHTTPGuard.mayFetch(plexStream))
            // Not asked yet on this network: not cleared at once.
            #expect(!PlainHTTPGuard.mayFetchNow(stream))
        }
        LocalNetwork.$standIn.withValue(home(["/System/Info/Public": "someone-else", "/identity": "another"])) {
            #expect(PlainHTTPGuard.refusal(for: stream)?.contains("isn't on the network") == true)
            #expect(!PlainHTTPGuard.mayFetch(plexStream))
            // Without the token nothing is asked, and it goes.
            #expect(PlainHTTPGuard.mayFetch(info))
        }
        LocalNetwork.$standIn.withValue(home(nil)) {
            #expect(PlainHTTPGuard.refusal(for: stream)?.contains("isn't answering") == true)
        }
        // A Subsonic server says nothing of itself without a credential:
        // the addresses alone, as before.
        let subsonic = SubsonicFixtures.credentials(url: try #require(URL(string: "http://192.168.1.79:4533")))
        let song = SubsonicClient(credentials: subsonic, identity: Self.identity)
            .streamURL(for: Track(id: "s1", name: "Song"), quality: .original, playSessionID: "p")
        _ = MusicServers.open(subsonic, identity: Self.identity)
        LocalNetwork.$standIn.withValue(home(nil)) {
            #expect(PlainHTTPGuard.mayFetchNow(song))
        }
    }

    @Test("Asked async, the answers are the same")
    func asyncAnswers() async throws {
        let account = ServerCredentials(kind: .jellyfin, serverURL: try #require(URL(string: "http://192.168.1.76:8096")),
                                        serverID: "ab12cd", serverName: "Home", userID: "u", userName: "u",
                                        secret: .jellyfinToken("tok"))
        _ = MusicServers.open(account, identity: Self.identity)
        let known = try #require(URL(string: "http://192.168.1.76:8096/Audio/s1/universal?ApiKey=tok"))
        let named = try #require(URL(string: "http://nas.local:4533/rest/stream?u=a&t=b&s=c&id=s1"))
        func home(_ id: String?) -> LocalNetwork {
            var network = SignInFailureTests.home
            network.identify = { _ in id }
            return network
        }
        for network in [SignInFailureTests.cafe, home("AB12CD"), home("someone-else"), home(nil)] {
            await LocalNetwork.$standIn.withValue(network) {
                for url in [known, named] {
                    let answer = await PlainHTTPGuard.refusal(asking: URLRequest(url: url))
                    #expect(answer == PlainHTTPGuard.refusal(for: url), "\(url)")
                    let may = await PlainHTTPGuard.mayFetchWaiting(url)
                    #expect(may == (answer == nil), "\(url)")
                }
            }
        }
    }

    @Test("Calls waiting on a server that does not answer leave other async work running")
    func waitingHoldsNoThread() async throws {
        let account = ServerCredentials(kind: .jellyfin, serverURL: try #require(URL(string: "http://192.168.1.75:8096")),
                                        serverID: "ab12cd", serverName: "Home", userID: "u", userName: "u",
                                        secret: .jellyfinToken("tok"))
        _ = MusicServers.open(account, identity: Self.identity)
        let request = URLRequest(url: try #require(URL(string: "http://192.168.1.75:8096/Items?ApiKey=tok")))
        let asks = 50
        // The server "answers" once another task has run: with every thread
        // of the pool held by the asks, that task never does.
        let other = DispatchSemaphore(value: 0)
        var network = SignInFailureTests.home
        network.identify = { _ in other.wait(timeout: .now() + 10) == .success ? "ab12cd" : nil }
        await LocalNetwork.$standIn.withValue(network) {
            await withTaskGroup(of: String?.self) { group in
                for _ in 0..<asks { group.addTask { await PlainHTTPGuard.refusal(asking: request) } }
                group.addTask {
                    for _ in 0..<asks { other.signal() }
                    return nil
                }
                for await refusal in group { #expect(refusal == nil) }
            }
        }
    }

    @Test("A websocket is plain http as ws://, and secure as wss://")
    func websocket() throws {
        let plain = try #require(URL(string: "ws://192.168.1.10:8096/socket?ApiKey=tok&deviceId=d"))
        let secure = try #require(URL(string: "wss://192.168.1.10:8096/socket?ApiKey=tok&deviceId=d"))
        LocalNetwork.$standIn.withValue(SignInFailureTests.cafe) {
            #expect(!PlainHTTPGuard.mayFetch(plain))
            #expect(PlainHTTPGuard.mayFetch(secure) && PlainHTTPGuard.mayFetchNow(secure))
        }
        let https = JellyfinClient(serverURL: try #require(URL(string: "https://192.168.1.10:8920")), identity: Self.identity,
                                   accessToken: "tok")
        #expect(https.sessionSocketURL?.scheme == "wss")
    }

    @Test("A name not looked up lately is not cleared at once; looked up, it is")
    func nameWaitsForLookup() throws {
        let url = try #require(URL(string: "http://nas.local:4533/rest/stream?u=a&t=b&s=c&id=s1"))
        LocalNetwork.$standIn.withValue(SignInFailureTests.home) {
            #expect(!PlainHTTPGuard.mayFetchNow(url))
            #expect(PlainHTTPGuard.mayFetch(url))
        }
        // Without its token it goes as it is, looked up or not.
        let bare = try #require(URL(string: "http://nas.local:4533/rest/ping"))
        LocalNetwork.$standIn.withValue(SignInFailureTests.cafe) {
            #expect(PlainHTTPGuard.mayFetchNow(bare))
        }
    }

    @Test("Sign In Anyway clears an address away from home, the websocket's too")
    func acceptedOrigin() throws {
        let accepted = PlainHTTPConsent(defaults: try #require(UserDefaults(suiteName: "consent-\(UUID().uuidString)")))
        let asked = PlainHTTPConsent(defaults: try #require(UserDefaults(suiteName: "consent-\(UUID().uuidString)")))
        accepted.accept(try #require(URL(string: "http://192.168.1.10:8096")))
        let socket = URLRequest(url: try #require(URL(string: "ws://192.168.1.10:8096/socket?ApiKey=tok")))
        LocalNetwork.$standIn.withValue(SignInFailureTests.cafe) {
            #expect(PlainHTTPGuard.refusal(socket, consent: accepted) == nil)
            #expect(PlainHTTPGuard.refusal(socket, consent: asked) != nil)
        }
    }
}
