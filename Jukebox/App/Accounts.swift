// More than one account: a home server and a shared one, or two people on
// one server, kept side by side with one signed in, switched between
// without signing in again, one of the other players' features Hemony
// lacked. Both platforms' AppModels use this file as it is (Package.swift's
// `shared`), so the order below is the same on the iPhone, the Mac and
// Linux, and Linux's AccountCheck checks it after every build.
//
// What is the account's own, kept apart by its server's id and its user's
// (the name `OfflinePaths.account` makes of them):
// - its session, in the keychain's list (Keychain.swift, Linux's Platform);
// - its library cache (LibraryStore.cacheURL), as before;
// - its songs on the device, a folder each (OfflineDisk), as before;
// - its listening history, which is the radio's learning and what Home's
//   mixes are made from (HistoryStore);
// - its recent stations and the Last.fm answers about its library, which
//   name its songs by their ids (RadioController);
// - its listener's Last.fm name, whose scrobbles teach its radio
//   (AppSettings.lastFMUser).
// Home's mixes are made again from those, so they are the account's too.
// So are its Don't Count Plays marks (NotCountedStore), which stay after a
// sign-out with the history, and Search's recent searches.
// What is the device's, the same for every account: AppSettings (the
// qualities, the pages, the appearance, the downloads' limit). Last.fm's
// key is Hemony's own, built in (AppSettings.appLastFMKey).

import Foundation
import JukeboxKit
import Observation

/// The accounts kept on this device and which is signed in: the list's
/// one owner. The AppModel asks it, and keeps the stores in step.
@Observable
final class Accounts {
    /// Every account, in the order they were added.
    private(set) var saved: [ServerCredentials] = []
    @ObservationIgnored private var list = SavedAccounts(active: nil, saved: [])
    /// True once the keychain's list was read. Until then (a keychain
    /// locked at the launch, before the first unlock; a keyring that did
    /// not answer) nothing writes it: a sign-in or sign-out reads it again
    /// first, and one that still cannot be read keeps the list as it is,
    /// the session alone written.
    @ObservationIgnored private var listKnown = false
    /// The accounts in the list a newer build kept and this one cannot read
    /// (a server kind it does not know, after a downgrade): written back
    /// after the others as they were, so that build finds them again.
    @ObservationIgnored private var unknown: [Data] = []

    /// The accounts on, in the list's order: one library made of them
    /// (docs/MULTI-SERVER.md). The first is the one the app is signed in as
    /// (AppModel.credentials).
    private(set) var on: [ServerCredentials] = []

    init() {}

    /// The one signed in as the list keeps it: a new account with its own
    /// folder name, when another had the one it would have had.
    var active: ServerCredentials? { list.active }

    func isOn(_ account: ServerCredentials) -> Bool { list.isOn(account) }

    /// UserDefaults' accountsOn: the tags of the accounts on (AccountTag),
    /// no secret in them, so not in the keychain. Gone after a reinstall,
    /// only the keychain's session is on then, as after the update that
    /// brought it: only the current account stays on.
    private static let onKey = "accountsOn"

    /// Turned on or off (Settings' switches): false when nothing changed,
    /// the last one on among it.
    @discardableResult
    func setOn(_ account: ServerCredentials, _ isOn: Bool) -> Bool {
        guard list.setOn(account, isOn) else { return false }
        if let active = list.active { Keychain.save(active) }
        published()
        return true
    }

    /// Dragged to `index` in Settings' list: false when nothing moved.
    /// Written only once the list is known, as every change of it.
    @discardableResult
    func move(_ account: ServerCredentials, to index: Int) -> Bool {
        guard list.move(account, to: index) else { return false }
        if listKnown { Keychain.saveAccounts(list.all, keeping: unknown) }
        published()
        return true
    }

    /// `saved` and `on` as the list has them, and the tags kept.
    private func published() {
        saved = list.all
        on = list.on
        UserDefaults.standard.set(list.onTags.sorted(), forKey: Self.onKey)
    }

    /// At a launch: the keychain's session and list, put together. An
    /// install from before the list has one session: it is the list now,
    /// and the device's history and stations from then are its own
    /// (`AccountFiles.adoptLegacy`). Written back once, so the next launch
    /// reads what this one made and moves nothing again. Nil when signed
    /// out, or when the keychain could not be read (then nothing is written).
    /// A list that could not be read (a keyring that did not answer, the
    /// session read from its file) is not written over: this launch has
    /// the session alone. An account in it a newer build kept is written
    /// back as it was (`unknown`).
    func restore() -> ServerCredentials? {
        guard let kept = Keychain.loadAccounts() else { return nil }
        list = SavedAccounts(active: kept.active, saved: kept.saved,
                             on: UserDefaults.standard.stringArray(forKey: Self.onKey))
        listKnown = kept.listKnown
        unknown = kept.unknown
        // The rename moves only what is not there yet, so even with the
        // list unknown it takes nothing from another account.
        if SavedAccounts.isMigrating(active: kept.active, saved: kept.saved), let active = list.active {
            AccountFiles.adoptLegacy(for: active)
        }
        // A Subsonic account keyed by its address alone takes the key its
        // server's folders make, learned while it was open last time
        // (AccountStores.open): now, before any store holds the old one.
        // The session first: were the app ended between the two writes, the
        // list's old copy is taken over by it (SavedAccounts.keep).
        var rekeyed = false
        if kept.listKnown {
            for account in list.all {
                let key = AccountFiles.identityKey(account)
                guard let serverID = UserDefaults.standard.string(forKey: key) else { continue }
                if list.rekey(account, to: serverID) { rekeyed = true }
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        if rekeyed, let active = list.active { Keychain.save(active) }
        if list.needsSaving || rekeyed, kept.listKnown { Keychain.saveAccounts(list.all, keeping: unknown) }
        // A launch after one that ended between the two writes.
        if kept.active == nil, let first = list.active { Keychain.save(first) }
        published()
        return list.active
    }

    /// Signed in, or switched to; true when it is a new account here.
    /// The list is written before the session: were the app ended between
    /// the two, the next launch joins the session to the list again.
    @discardableResult
    func activate(_ account: ServerCredentials) -> Bool {
        // A launch that could not read the list, signed in once the keychain
        // opened: written from this one account alone, it would lose the rest.
        if !listKnown { _ = restore() }
        let added = list.activate(account)
        if listKnown { Keychain.saveAccounts(list.all, keeping: unknown) }
        Keychain.save(list.active ?? account)
        published()
        return added
    }

    /// The same account with what its server said of itself since.
    func update(_ account: ServerCredentials) {
        list.update(account)
        if listKnown { Keychain.saveAccounts(list.all, keeping: unknown) }
        if let active = list.active, active.isSameAccount(as: account) { Keychain.save(active) }
        published()
    }

    #if DEBUG && os(macOS)
    /// The Mac's snapshots: Settings › Accounts with these cards, past the
    /// keychain of the Mac that takes them.
    func showForSnapshots(_ accounts: [ServerCredentials]) {
        saved = accounts
        on = Array(accounts.prefix(1))
    }
    #endif

    /// Signed out of; the account signed in after it (the first left, when
    /// it was the one signed in), or nil when none is left.
    func remove(_ account: ServerCredentials) -> ServerCredentials? {
        if !listKnown { _ = restore() }
        list.remove(account)
        if listKnown { Keychain.saveAccounts(list.all, keeping: unknown) }
        if let active = list.active { Keychain.save(active) } else { Keychain.deleteCredentials() }
        published()
        return list.active
    }
}

/// Where an account's own files are, beside its library cache and its
/// songs' folder.
enum AccountFiles {
    /// Application Support/Jukebox/history-<account>.json.
    static func history(_ account: ServerCredentials) -> URL {
        support.appendingPathComponent("history-\(name(account)).json", isDirectory: false)
    }

    /// UserDefaults' recentStations.<account>.
    static func recentStationsKey(_ account: ServerCredentials) -> String {
        "recentStations.\(name(account))"
    }

    /// UserDefaults' notCounted.<account>: its Don't Count Plays marks.
    static func notCountedKey(_ account: ServerCredentials) -> String {
        "notCounted.\(name(account))"
    }

    /// UserDefaults' subsonicIdentity.<account>: the key a Subsonic account
    /// keyed by its address alone takes at the next launch (Accounts.restore).
    static func identityKey(_ account: ServerCredentials) -> String {
        "subsonicIdentity.\(name(account))"
    }

    /// Caches/Jukebox/similarity-<account>/.
    static func similarity(_ account: ServerCredentials) -> URL {
        caches.appendingPathComponent("similarity-\(name(account))", isDirectory: true)
    }

    /// Caches/Jukebox/similarity-set-<tags>/: several accounts on. Last.fm's
    /// song answers name the merged library's ids, so the set has its own.
    static func similarity(set accounts: [ServerCredentials]) -> URL {
        let tags = accounts.map { AccountTag($0).value }.joined(separator: "-")
        return caches.appendingPathComponent(setPrefix + tags, isDirectory: true)
    }

    private static let setPrefix = "similarity-set-"

    /// The migration: the one account of an install from before the list
    /// takes what the device kept for it then, by a rename. Only what is
    /// not there yet moves, so a second run moves nothing.
    static func adoptLegacy(for account: ServerCredentials) {
        move(support.appendingPathComponent("history.json", isDirectory: false), to: history(account))
        move(caches.appendingPathComponent("similarity", isDirectory: true), to: similarity(account))
        let defaults = UserDefaults.standard
        let key = recentStationsKey(account)
        if let stations = defaults.data(forKey: "recentStations"), defaults.data(forKey: key) == nil {
            defaults.set(stations, forKey: key)
        }
        defaults.removeObject(forKey: "recentStations")
    }

    /// Signed out of an account that is not the one signed in: its library
    /// cache, Last.fm answers and recent stations go, as a sign-out of the
    /// one signed in forgets them (its songs go through OfflineStore.forget),
    /// and its recent searches. What stays, as at every sign-out, so signing
    /// in again finds it: its history (the radio's learning) and its Don't
    /// Count Plays marks (NotCountedStore.close).
    static func forget(_ account: ServerCredentials) {
        LibraryStore.removeCache(for: account)
        UserDefaults.standard.removeObject(forKey: "recentSearches." + account.folder)
        try? FileManager.default.removeItem(at: similarity(account))
        // And every set of accounts it was on in, whatever the order. The
        // set still on is without it.
        // ponytail: a look-up cancelled as the set closed can still write
        // its folder once more after this; it is a cache, and goes with the
        // next account of the set signed out of.
        let tag = AccountTag(account).value
        for name in (try? FileManager.default.contentsOfDirectory(atPath: caches.path)) ?? []
        where name.hasPrefix(setPrefix) && name.dropFirst(setPrefix.count).split(separator: "-").contains(tag[...]) {
            try? FileManager.default.removeItem(at: caches.appendingPathComponent(name, isDirectory: true))
        }
        UserDefaults.standard.removeObject(forKey: recentStationsKey(account))
        // Its Last.fm name (AppSettings.lastFMUser, one an account).
        UserDefaults.standard.removeObject(forKey: "lastFMUser." + name(account))
        UserDefaults.standard.removeObject(forKey: identityKey(account))
    }

    private static func name(_ account: ServerCredentials) -> String {
        OfflinePaths.account(for: account)
    }

    private static var support: URL {
        (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true))
            .appendingPathComponent("Jukebox", isDirectory: true)
    }

    private static var caches: URL {
        (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true))
            .appendingPathComponent("Jukebox", isDirectory: true)
    }

    private static func move(_ from: URL, to: URL) {
        let files = FileManager.default
        guard files.fileExists(atPath: from.path), !files.fileExists(atPath: to.path) else { return }
        try? files.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? files.moveItem(at: from, to: to)
    }
}

/// The stores an account fills, filled and put away in the one order that
/// loses nothing: the player stops while the old server, history and
/// library still hear its last song; each store writes what it holds to
/// the account's own files before the next account's are read.
struct AccountStores {
    let player: PlayQueue
    let library: LibraryStore
    let history: HistoryStore
    let radio: RadioController
    let mixes: MixStore
    let offline: OfflineStore
    let handoff: HandoffStore
    let settings: AppSettings
    /// This device as a speaker other clients control (RemoteControl.swift).
    let remote: RemoteControl

    /// The server the accounts on make: the one account's own, as it always
    /// was, or a MergedServer of them all, in their order
    /// (docs/MULTI-SERVER.md: "with one account on, nothing is wrapped and
    /// nothing is tagged").
    static func server(for accounts: [ServerCredentials], identity: ClientIdentity) -> any MusicServer {
        let servers = accounts.map { MusicServers.open($0, identity: identity) }
        // An account is in the list once (SavedAccounts, by server and user,
        // which is what its tag is made of), as MergedServer requires.
        return servers.count == 1 ? servers[0] : MergedServer(members: servers)
    }

    /// Signed in, or switched to.
    func open(_ server: any MusicServer) async {
        let accounts = server.accountIDs
        let tags = server.accountTags
        learnIdentity(server)
        // Read off the main actor; another account opened, or this one
        // closed, while it read: that one's, not this. Each account on its
        // own file, read together (HistoryStore).
        guard await history.open(accounts.map { (AccountFiles.history($0.server.credentials), $0.ids) }) else { return }
        player.notCounted.open(accounts.map { (AccountFiles.notCountedKey($0.server.credentials), $0.ids) })
        radio.open(server)
        player.server = server
        radio.server = server
        // The songs on the device first: they play before the library from
        // the server has come, or without it.
        await offline.open(server: server)
        // After each wait: another account may have been switched to, or
        // signed out of this one, meanwhile (a first load without a cache
        // takes the whole library). What follows is this account's, and
        // would put its server in the next one's handoff and remote.
        guard isOpen(tags) else { return }
        await library.open(server: server)
        guard isOpen(tags) else { return }
        // What another device plays, or this one played last: once the
        // library is in, since what is offered is a song in it.
        handoff.server = server
        handoff.start()
        remote.server = server
        // The radio first: its graph is made in the background and needs
        // nothing from the mixes, so it does not wait for them to be made.
        radio.prepare()
        await mixes.rebuild(library: library, history: history, settings: settings)
    }

    /// Accounts turned on or off (Settings' switches): the music plays on.
    /// Every id in memory goes from the old set's form to the new one's
    /// (tagged with several on, bare with one): the queue and the station
    /// in place, the stores read again from each account's own files. A
    /// song of an account going off leaves the queue, and stops when it is
    /// the one playing (docs/MULTI-SERVER.md step 4).
    func reopen(_ server: any MusicServer) async {
        guard let old = player.server else { return await open(server) }
        let map = Self.idMap(from: old, to: server)
        let onAir = player.context?.station.map { $0.retagged { map($0) ?? $0 } }
        // The handoff's "left off" is the old set's: saved as it was.
        handoff.leaveOff()
        handoff.server = nil
        handoff.reset()
        remote.server = nil
        player.retag(map)
        player.server = server
        // Each store writes the old set's to its accounts' files, then reads
        // the new set's (an account staying on finds its own again).
        player.notCounted.close()
        radio.close()
        radio.server = nil
        history.close()
        offline.close()
        await open(server)
        if let onAir, player.hasTrack, player.context?.station != nil { radio.resume(onAir) }
    }

    /// An id of the `from` set as the `to` set keeps it; nil for an id of an
    /// account that is not in `to`. An id no account claims (a mix's, a
    /// collection station's) stays as it is.
    static func idMap(from old: any MusicServer, to new: any MusicServer) -> (ItemID) -> ItemID? {
        let before = old.accountTags, after = new.accountTags
        return { id in
            let tag: AccountTag, bare: ItemID
            if before.count == 1 {
                (tag, bare) = (before[0], id)
            } else if let split = AccountTag.split(id), before.contains(split.tag) {
                (tag, bare) = split
            } else {
                return id
            }
            guard after.contains(tag) else { return nil }
            return after.count == 1 ? bare : tag.wrap(bare)
        }
    }

    /// A Subsonic account keyed by its address alone asks its server's
    /// music folders now, for the next launch to rekey it with them
    /// (Accounts.restore). Not now: every store has the old key open. Each
    /// member of a merged server too.
    private func learnIdentity(_ server: any MusicServer) {
        let members = (server as? MergedServer)?.members ?? [server]
        for case let client as SubsonicClient in members where client.credentials.isKeyedByAddressAlone {
            let key = AccountFiles.identityKey(client.credentials)
            Task {
                if let serverID = await client.identity() { UserDefaults.standard.set(serverID, forKey: key) }
            }
        }
    }

    /// Still the accounts signed in: the player has their server until close.
    private func isOpen(_ tags: [AccountTag]) -> Bool {
        player.server?.accountTags == tags
    }

    /// The app going to the background, or quitting: what waits to be
    /// written is written now, not a second or two on, when the system may
    /// have suspended or ended it. Quitting, the music is saved as left off
    /// (no device says "Playing on" it for two minutes after, nor goes on
    /// from where it would be by now) and the song playing is finished: its
    /// time heard so far in the history, its stop to the server. Merely in
    /// the background nothing of the music ends: on the iPhone it plays on.
    /// Returned: what is on its way, for a quitting app to wait on a moment.
    func flush(quitting: Bool) -> [Task<Void, Never>] {
        var waits: [Task<Void, Never>] = []
        // Not while it plays on a speaker: that plays on after a quit, as it
        // did before, and stop() would stop it.
        if quitting, player.playsOn == nil {
            // Before the stop: only music that plays is saved as left off.
            if let leaving = handoff.leaveOff() { waits.append(leaving) }
            if player.hasTrack {
                player.stop()
                // A stop the server does not take is held by the store
                // (reportNotTaken) once its request is answered: saved
                // again then, or it went with the quit.
                if let stopped = player.stopReport {
                    waits.append(Task { [offline] in
                        await stopped.value
                        offline.saveNow()
                        offline.flush()
                    })
                }
            }
        } else if !quitting, !player.isPlaying {
            // Paused: the system may end the app while it sleeps.
            player.recordHeardSoFar()
        }
        history.saveIfPending()
        history.flush()
        // Now too, for a quit that waits on nothing (the iPhone's).
        offline.saveNow()
        offline.flush()
        if let cache = library.saveCacheIfPending() { waits.append(cache) }
        return waits
    }

    /// The same account, with what its server said of itself since.
    func use(_ server: any MusicServer) {
        player.server = server
        radio.server = server
        library.use(server)
        offline.use(server)
        handoff.server = server
        // Asked since sign-in: remote control may have come (or gone).
        remote.server = server
    }

    /// Why an account cannot come on beside the others (the switches, the
    /// menus' check items), its server asked first; nil when it can.
    /// Offline, an account with songs on the device comes on all the same,
    /// to play them.
    func whyNotOn(_ account: ServerCredentials, identity: ClientIdentity) async -> String? {
        let name = ServerWords.name(of: account)
        switch await Self.reach(MusicServers.open(account, identity: identity)) {
        case .answers:
            return nil
        case .refuses:
            // Signed in to again with Add Account, the account keeps its
            // place, its downloads and the plays they wait to report
            // (SavedAccounts.activate); signed out of, those went with it.
            return String(localized: "\(name) no longer accepts this sign-in. Sign in to it again with Add Account; its downloads stay.")
        case .silent:
            return offline.hasSongs(of: account) ? nil : String(localized: "\(name) isn’t answering, so it stays off.")
        }
    }

    /// What the server can do now, asked in the background at each open:
    /// it may have been upgraded since sign-in (a Jellyfin past 10.9 has
    /// lyrics, a Navidrome a new extension), and the sign-in the
    /// Jellyfin-only app kept has no version for Settings. Several on: each
    /// account asked on its own. A changed session is saved, and the server
    /// made again of it returned, for every store to go on with (`use`).
    /// Nil when nothing changed (offline, no answer), or when `current` is
    /// another session by then: signed out, in again, or an account turned
    /// on or off meanwhile, whose own open asks again.
    static func refreshed(_ server: any MusicServer, accounts: Accounts, identity: ClientIdentity,
                          current: () -> (any MusicServer)?) async -> (any MusicServer)? {
        let members = (server as? MergedServer)?.members ?? [server]
        let before = members.map { $0.credentials }
        var fresh = before
        for (at, member) in members.enumerated() {
            guard let capabilities = try? await member.currentCapabilities() else { continue }
            fresh[at].capabilities = capabilities
            if fresh[at].serverVersion.isEmpty, let jellyfin = member as? JellyfinServer,
               let info = try? await jellyfin.client.publicInfo() {
                fresh[at].serverVersion = info.version
            }
        }
        guard fresh != before, let now = current(), now.accountTags == server.accountTags,
              now.credentials == server.credentials else { return nil }
        for (account, was) in zip(fresh, before) where account != was { accounts.update(account) }
        return Self.server(for: fresh, identity: identity)
    }

    /// The account signed in, put away. `forgetting` at a sign-out: its
    /// library cache, songs and recent stations go too (its history and
    /// marks stay, AccountFiles.forget),
    /// and its plays heard offline and not yet told come back, the stop of
    /// its last song among them, to be sent on the way out.
    @discardableResult
    func close(forgetting: Bool) -> [PendingPlay] {
        // Music playing is saved as left off first, while the handoff still
        // has the server: else its last save said "playing" for two minutes.
        handoff.leaveOff()
        // Nothing more is saved as this account's "left off": with no
        // server the handoff saves nothing, and the stop below is no news.
        handoff.server = nil
        handoff.reset()
        // No longer listed as this account's speaker.
        remote.server = nil
        // Its last song is told to its own server and history.
        player.stop()
        player.server = nil
        player.notCounted.close()
        if forgetting { radio.reset() } else { radio.close() }
        radio.server = nil
        history.close()
        let unsent = forgetting ? offline.takeReports() : []
        if forgetting { offline.signOut() } else { offline.close() }
        if forgetting { library.reset() } else { library.close() }
        mixes.reset()
        return unsent
    }

    /// Whether an account's server answers it, asked before switching to
    /// it: with its own session (downloads' permission is the user's, so a
    /// token the server no longer takes shows), and for 10 seconds at most.
    nonisolated enum Reach: Sendable {
        case answers
        /// There, but not taking this session any more.
        case refuses
        case silent
    }

    static func reach(_ server: any MusicServer) async -> Reach {
        await withTaskGroup(of: Reach.self) { group in
            group.addTask {
                do {
                    _ = try await server.downloadsAllowed()
                    return .answers
                } catch MusicServerError.unauthorized {
                    return .refuses
                } catch MusicServerError.notAllowed {
                    return .answers
                } catch {
                    return .silent
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(10))
                return .silent
            }
            let first = await group.next() ?? .silent
            group.cancelAll()
            return first
        }
    }
}
