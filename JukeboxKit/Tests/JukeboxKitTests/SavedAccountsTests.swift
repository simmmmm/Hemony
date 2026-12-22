// The accounts kept on a device (Server/SavedAccounts.swift): the one
// session of an install from before the list becomes its only entry, read
// again it stays so, and two accounts on one Jellyfin (the test server's
// test and second) are two entries that each keep their own session.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import JukeboxKit

@Suite("Servers: the saved accounts")
struct SavedAccountsTests {
    static func account(_ server: String, _ user: String, token: String = "t", version: String = "") -> ServerCredentials {
        ServerCredentials(kind: .jellyfin, serverURL: URL(string: "http://\(server).local:8096")!, serverID: server,
                          serverName: server, serverVersion: version, userID: user, userName: user,
                          secret: .jellyfinToken(token))
    }

    let home = Self.account("home", "listener")
    let shared = Self.account("shared", "listener")

    @Test("An install from before the list: its one session is the list, and is active")
    func migrates() {
        #expect(SavedAccounts.isMigrating(active: home, saved: nil))
        let made = SavedAccounts(active: home, saved: nil)
        #expect(made.all == [home])
        #expect(made.active == home)
        #expect(made.needsSaving)
    }

    @Test("Read again, the migrated list is what was saved: nothing moves twice")
    func migrationIsIdempotent() {
        let first = SavedAccounts(active: home, saved: nil)
        let second = SavedAccounts(active: first.active, saved: first.all)
        #expect(second.all == first.all)
        #expect(second.active == home)
        #expect(!second.needsSaving)
        #expect(!SavedAccounts.isMigrating(active: second.active, saved: second.all))
    }

    @Test("The Jellyfin-only app's session, as it is in the keychain, migrates too")
    func migratesTheOldestSession() throws {
        let old = Credentials(serverURL: URL(string: "http://192.168.1.10:8096")!, serverID: "ab1b921a",
                              serverName: "Home Music", userID: "f0e1d2c3", userName: "test", accessToken: "0123")
        let read = try JSONDecoder().decode(ServerCredentials.self, from: JSONEncoder().encode(old))
        let made = SavedAccounts(active: read, saved: nil)
        #expect(made.all.count == 1)
        #expect(made.active?.jellyfin == old)
        // And the list as written reads back the same.
        let written = try JSONEncoder().encode(made.all)
        #expect(try JSONDecoder().decode([ServerCredentials].self, from: written) == made.all)
    }

    @Test("The active session is newer than its copy in the list (an older build signed in again)")
    func activeWins() {
        let renewed = Self.account("home", "listener", token: "new")
        let made = SavedAccounts(active: renewed, saved: [home, shared])
        #expect(made.all == [renewed, shared])
        #expect(made.active == renewed)
        #expect(made.needsSaving)
    }

    @Test("No active session but a list: the first is active, nobody is signed out")
    func firstWhenNoneActive() {
        let made = SavedAccounts(active: nil, saved: [shared, home])
        #expect(made.active == shared)
        #expect(!made.needsSaving)
        #expect(SavedAccounts(active: nil, saved: nil).active == nil)
    }

    @Test("Signing in again to an account already here keeps its place and is no new one")
    func activateKeepsPlace() {
        var accounts = SavedAccounts(active: home, saved: [home, shared])
        let again = accounts.activate(Self.account("shared", "listener", token: "again"))
        #expect(!again)
        #expect(accounts.all.map(\.serverID) == ["home", "shared"])
        #expect(accounts.active?.secret == .jellyfinToken("again"))
        let third = Self.account("home", "anna")
        let added = accounts.activate(third)
        #expect(added)
        #expect(accounts.all.count == 3)
        #expect(accounts.active == third)
    }

    @Test("Several on: after the update only the active one, a new one comes on, the last stays on, one user a server")
    func severalOn() {
        // An install from before several could be on: only the active one.
        var accounts = SavedAccounts(active: shared, saved: [home, shared])
        #expect(accounts.on == [shared])
        // Read back with its kept tags, a tag of no account dropped.
        let kept = SavedAccounts(active: shared, saved: [home, shared],
                                 on: [AccountTag(home).value, "00000000"])
        #expect(kept.on == [home, shared])
        // Turned on: in the list's order, the active one unchanged.
        let turnedOn = accounts.setOn(home, true)
        #expect(turnedOn)
        #expect(accounts.on == [home, shared] && accounts.active == shared)
        // Off: the active one goes to the first left on.
        let turnedOff = accounts.setOn(shared, false)
        #expect(turnedOff)
        #expect(accounts.on == [home] && accounts.active == home)
        // The last one on cannot go off.
        let lastOff = accounts.setOn(home, false)
        #expect(!lastOff)
        #expect(accounts.on == [home])
        // A new account comes on at once, beside the others.
        let third = Self.account("third", "listener")
        accounts.activate(third)
        #expect(accounts.on == [home, third])
        // Dragged first: the order on follows, the active one unchanged.
        let moved = accounts.move(third, to: 0)
        #expect(moved && accounts.on == [third, home] && accounts.active == third)
        let again = accounts.move(third, to: -3)
        #expect(!again, "already first")
        accounts.move(third, to: 9)
        #expect(accounts.all.last == third && accounts.on == [home, third])
        // A second user of one server turns the first off.
        let anna = Self.account("home", "anna")
        accounts.activate(anna)
        #expect(accounts.on == [third, anna] && !accounts.isOn(home))
        // Signed out of one: the others stay on.
        accounts.remove(anna)
        #expect(accounts.on == [third] && accounts.active == third)
    }

    @Test("One account on keeps ids bare; several tag them, and each account's files get only their own")
    func accountIDs() {
        let bare = AccountIDs(nil)
        #expect(bare.load("378") == "378" && bare.save("378") == "378")
        let tag = AccountTag(home)
        let ids = AccountIDs(tag)
        #expect(ids.load("378") == tag.wrap("378"))
        #expect(ids.save(ids.load("378")) == "378")
        #expect(ids.save(AccountTag(shared).wrap("378")) == nil)
    }

    @Test("Signed out of the active one, the next is active; of another, the active stays")
    func remove() {
        var accounts = SavedAccounts(active: home, saved: [home, shared])
        accounts.remove(shared)
        #expect(accounts.all == [home])
        #expect(accounts.active == home)
        accounts.activate(shared)
        accounts.remove(shared)
        #expect(accounts.active == home)
        accounts.remove(home)
        #expect(accounts.all.isEmpty)
        #expect(accounts.active == nil)
    }

    @Test("Two accounts whose folder names would be one: the newer gets its own, the older keeps its")
    func folderNames() throws {
        // Two Subsonic addresses that differ only in punctuation fold to
        // one name ("httpnaslocal4533-anna").
        func subsonic(_ url: String) -> ServerCredentials {
            ServerCredentials(kind: .subsonic(flavour: .navidrome), serverURL: URL(string: url)!, serverID: url,
                              serverName: "", userID: "anna", userName: "anna", secret: .subsonicAPIKey("k"))
        }
        let first = subsonic("http://nas.local:4533"), second = subsonic("http://nas-local:4533")
        #expect(first.folder == second.folder)
        var accounts = SavedAccounts(active: first, saved: nil)
        accounts.activate(second)
        let named = try #require(accounts.all.last)
        #expect(accounts.all[0].folderName == nil)
        #expect(named.folderName != nil && named.folder != accounts.all[0].folder)
        #expect(accounts.active?.folder == named.folder)
        // Stable: signed in again, read back, or after the other is gone.
        accounts.activate(second)
        #expect(accounts.all.last?.folder == named.folder)
        let read = try JSONDecoder().decode([ServerCredentials].self, from: JSONEncoder().encode(accounts.all))
        #expect(SavedAccounts(active: second, saved: read).active?.folder == named.folder)
        accounts.remove(first)
        #expect(accounts.all.first?.folder == named.folder)
        // Every account without a clash keeps the name it always had.
        #expect(home.folderName == nil && home.folder == "home-listener")
        #expect(SavedAccounts.stableHash("a") == SavedAccounts.stableHash("a"))
    }

    @Test("Subsonic: keyed by address and folders, folders of its own; an older account rekeyed once, keeping its folders")
    func subsonicIdentity() throws {
        let url = try #require(URL(string: "http://192.168.178.20:4533"))
        func folders(_ json: String) throws -> [SubsonicMusicFolder] {
            try JSONDecoder().decode([SubsonicMusicFolder].self, from: Data(json.utf8))
        }
        func subsonic(_ serverID: String) -> ServerCredentials {
            ServerCredentials(kind: .subsonic(flavour: .navidrome), serverURL: url, serverID: serverID,
                              serverName: "", userID: "anna", userName: "anna", secret: .subsonicAPIKey("k"))
        }
        let mine = SubsonicSignIn.identity(url, folders: try folders(#"[{"id":1,"name":"Music"},{"id":2,"name":"Live"}]"#))
        #expect(mine.hasPrefix(url.absoluteString + "#"))
        // The folders' order, and an id as a number or as text, change nothing.
        #expect(mine == SubsonicSignIn.identity(url, folders: try folders(#"[{"id":"2","name":"Live"},{"id":"1","name":"Music"}]"#)))
        let friends = SubsonicSignIn.identity(url, folders: try folders(#"[{"id":1,"name":"Muziek"}]"#))
        #expect(friends != mine)

        // Two servers on one address, one after the other: two accounts,
        // each with folders of its own, the same again after a sign-out.
        var accounts = SavedAccounts(active: nil, saved: [])
        accounts.activate(subsonic(mine))
        accounts.activate(subsonic(friends))
        #expect(accounts.all.count == 2 && accounts.all[0].folder != accounts.all[1].folder)
        #expect(accounts.all.allSatisfy { $0.folderName != nil })
        let folder = accounts.all[1].folder
        accounts.remove(subsonic(friends))
        accounts.activate(subsonic(friends))
        #expect(accounts.all.last?.folder == folder)

        // An account from before: rekeyed once, its folders' name kept;
        // read back at the next launch, nothing moves again.
        let old = subsonic(url.absoluteString)
        #expect(old.isKeyedByAddressAlone && old.folderName == nil)
        var before = SavedAccounts(active: old, saved: [old])
        let rekeyed = before.rekey(old, to: mine)
        #expect(rekeyed)
        #expect(before.active?.serverID == mine && before.active?.folder == old.baseFolder)
        let again = before.rekey(old, to: mine)
        #expect(!again)
        let read = SavedAccounts(active: before.active, saved: before.all)
        #expect(!read.needsSaving && read.active?.folder == old.baseFolder)

        // Signed in again before it was rekeyed (its session refused): it
        // takes the old one's place and folders, as the address key did.
        var refused = SavedAccounts(active: old, saved: [old])
        let added = refused.activate(subsonic(mine))
        #expect(!added)
        #expect(refused.all.count == 1 && refused.active?.serverID == mine && refused.active?.folder == old.baseFolder)
    }

    @Test("What the server said of itself since replaces the account's entry")
    func update() {
        var accounts = SavedAccounts(active: home, saved: [home, shared])
        let newer = Self.account("shared", "listener", version: "12.4.0")
        accounts.update(newer)
        #expect(accounts.all[1].serverVersion == "12.4.0")
        #expect(accounts.active == home)
    }

    @Test("An account a newer build kept (a kind this one does not know) is passed over, and written back as it was")
    func unknownKindAmongKnown() throws {
        var list = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode([home, shared])) as? [[String: Any]])
        var newer = list[0]
        newer["kind"] = ["jukeboxServer": [:] as [String: Any]]
        newer["serverID"] = "newer"
        list.insert(newer, at: 1)
        let read = try #require(SavedAccounts.decode(JSONSerialization.data(withJSONObject: list)))
        #expect(read.accounts == [home, shared])
        #expect(read.unknown.count == 1)
        // Written again with one more account: the newer build's comes back
        // unchanged, after the others.
        let third = Self.account("third", "listener")
        let written = try #require(SavedAccounts.encode(read.accounts + [third], keeping: read.unknown))
        let back = try #require(JSONSerialization.jsonObject(with: written) as? [[String: Any]])
        #expect(back.count == 4)
        #expect(try JSONSerialization.data(withJSONObject: back[3], options: .sortedKeys)
            == JSONSerialization.data(withJSONObject: newer, options: .sortedKeys))
        #expect(SavedAccounts.decode(written)?.accounts == [home, shared, third])
        // Not a list: nil, never an empty one.
        #expect(SavedAccounts.decode(Data("{}".utf8)) == nil)
    }

    /// Two users of the test Jellyfin, signed in from one device as the app
    /// does (one DeviceId): two accounts, and neither sign-in ends the
    /// other's session (Jellyfin 12.4 ends only the same user's older token
    /// on that device), so a switch back finds the first still signed in.
    @Test("Two users of one Jellyfin are two accounts, each still signed in",
          .enabled(if: JellyfinTestServer.url != nil))
    func twoUsersOnOneServer() async throws {
        let url = try #require(JellyfinTestServer.url)
        let identity = JellyfinTestServer.identity("accounts")
        let found = try await MusicServers.detect(url.absoluteString, identity: identity)
        let first = try await MusicServers.signIn(to: found, identity: identity)
            .signIn(username: JellyfinTestServer.user, password: JellyfinTestServer.password)
        let second: ServerCredentials
        do {
            second = try await MusicServers.signIn(to: found, identity: identity).signIn(username: "second", password: "second")
        } catch {
            // A test server from before dev/jellyfin-test-server.sh made the second user.
            print("SKIP: no user \"second\" on the test Jellyfin")
            return
        }
        var accounts = SavedAccounts(active: first, saved: nil)
        let added = accounts.activate(second)
        #expect(added)
        #expect(accounts.all.count == 2)
        #expect(!first.isSameAccount(as: second))
        for account in accounts.all {
            let server = MusicServers.open(account, identity: identity)
            #expect(try await server.downloadsAllowed())
            #expect(try await server.allAlbums().count > 0)
        }
        // Signing out of one ends its session alone: the other plays on.
        await MusicServers.open(second, identity: identity).signOut()
        #expect(try await MusicServers.open(first, identity: identity).downloadsAllowed())
        await MusicServers.open(first, identity: identity).signOut()
    }
}
