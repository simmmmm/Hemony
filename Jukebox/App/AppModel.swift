// The app's one root object: the session (signed out, or signed in to a
// server as a user), and the stores every screen reads — the library, the
// player, the radio, the mixes, the history, the songs on the phone and the
// settings. Made once in JukeboxApp and handed down through the environment,
// each store on its own (`@Environment(LibraryStore.self)` and so on), so a
// view reads only what it draws.
//
// The session is a MusicServer (JukeboxKit's Server/MusicServer.swift):
// Jellyfin, or Navidrome and the other Subsonic servers, one protocol for
// all, so nothing below this file asks which. What a
// server lacks is hidden, not offered and failed (`can`, ServerCapability).

import Foundation
import JukeboxKit
import Observation
// NavigationPath, for clearing the Navigator's stacks at sign-out.
import SwiftUI

@Observable
final class AppModel {
    /// The one model, for the phone's window and the car's screen
    /// (CarPlay/CarPlayScene.swift) alike: CarPlay can launch the app
    /// without its window, and both play the same queue.
    static let shared = AppModel()

    enum Phase: Equatable {
        /// Reading the keychain; a blank screen for a moment.
        case launching
        case signedOut
        case signedIn
    }

    private(set) var phase: Phase = .launching
    /// The session as the keychain keeps it: the server's kind, name and
    /// version, the user, what the server can do. Nil for a moment while
    /// another account is switched to.
    private(set) var credentials: ServerCredentials?
    private(set) var server: (any MusicServer)?
    /// Asking the server of an account being turned on (`setAccount`).
    private(set) var isSwitching = false
    /// Raised at every sign-in, for Add Account's sheet to close on: an
    /// account coming on beside another leaves `credentials` the first's.
    private(set) var signIns = 0
    /// Why the last account did not come on, for the alert RootView shows
    /// (a switch from a menu has no place of its own to say it).
    var switchProblem: String?

    /// Every account kept on this device (Accounts.swift), the one signed
    /// in among them.
    let accounts = Accounts()
    let identity: ClientIdentity
    let settings: AppSettings
    let navigator: Navigator
    let library: LibraryStore
    let history: HistoryStore
    let player: AudioPlayer
    let radio: RadioController
    let mixes: MixStore
    let offline: OfflineStore
    /// What plays here, kept for the listener's other devices, and what
    /// plays there, offered here (HandoffStore).
    let handoff: HandoffStore
    /// This device as a speaker the phone controls (RemoteControl.swift).
    let remote: RemoteControl

    init() {
        identity = ClientIdentity(
            clientName: "Hemony",
            clientVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0",
            deviceName: Device.name,
            deviceID: Self.deviceID()
        )
        settings = AppSettings()
        navigator = Navigator()
        library = LibraryStore()
        history = HistoryStore()
        player = AudioPlayer(settings: settings, history: history)
        radio = RadioController(player: player, library: library, history: history, settings: settings)
        mixes = MixStore()
        offline = OfflineStore(settings: settings, library: library, history: history)
        handoff = HandoffStore(player: player, radio: radio, library: library, settings: settings, identity: identity)
        remote = RemoteControl(player: player, library: library)
        player.radio = radio
        // What moves play counts and "Recently Played" when a song is heard
        // to the end (AudioPlayer calls library.notePlayed).
        player.library = library
        // Don't Count Plays marks follow songs given new ids at each load.
        player.notCounted.follow(library)
        // Songs on the phone play from their files; offline only they play,
        // and the radio chooses from them alone.
        player.offline = offline
        radio.offline = offline
        offline.onConnectivityChange = { [weak self] in self?.connectivityChanged() }
        // Wi-Fi to mobile data or back: the player's Adjust to the Connection
        // follows (it adjusts only on a network that costs data).
        offline.onNetworkCostChange = { [weak self] in self?.player.networkCostChanged() }
        // AcousticBrainz's lookups on Wi-Fi or Ethernet only (NetworkCost):
        // the Mac's on a hotspot wait too, as Linux's on a metered connection.
        radio.networkIsFree = { [weak self] in !(self?.player.isNetworkExpensive ?? false) }
        offline.onSongsChange = { [weak self] in self?.radio.offlineSongsChanged() }
        // Chromecasts (PlayOn.swift): castv2 spoken by the app itself over
        // Network's TLS, found by Bonjour, on the iPhone, the iPad and the
        // Mac alike; no SDK of Google's.
        player.playOn.castFinder = BonjourCastFinder()
        player.playOn.castPlayer = { device in
            CastPlayer(device: device, socket: NetworkCastSocket(service: device.address))
        }
        // The Sonos rooms, by Bonjour and UPnP AV as Linux plays them.
        player.playOn.rendererFinder = BonjourSonosFinder()
        player.playOn.rendererPlayer = { UPnPPlayer(device: $0) }
        remote.connect = { URLSessionCommandSocket(url: $0) }
    }

    /// Whether the signed-in server can do this (Quick Connect and API keys
    /// are the sign-in screen's own questions, never here).
    func can(_ capability: ServerCapability) -> Bool {
        // Several on: any of them, as a setting for the whole app is
        // (docs/MULTI-SERVER.md section 2).
        if let merged = server as? MergedServer { return merged.capabilities.contains(capability) }
        return credentials?.capabilities.contains(capability) ?? false
    }

    /// "Jellyfin", "Navidrome": what the screens call the server ("your
    /// Navidrome server"), ServerWords.swift.
    var serverKindName: String {
        credentials?.kind.displayName ?? String(localized: "music")
    }

    /// What is at the address typed on the sign-in screen, before anyone
    /// has signed in: Jellyfin or a Subsonic server, its name and what it
    /// offers. The kit asks every address it makes of it both ways at once.
    func detectServer(at typed: String) async throws -> DetectedServer {
        try await MusicServers.detect(typed, identity: identity)
    }

    /// Signing in to the server that answered: user name and password, and
    /// Quick Connect or an API key where it offers them (`as? any
    /// QuickConnectSignIn`, `as? any APIKeySignIn`).
    func signIn(to server: DetectedServer) -> any ServerSignIn {
        MusicServers.signIn(to: server, identity: identity)
    }

    /// Signed in last time: open as it was, the library from disk at once.
    /// The keychain's entry of the Jellyfin-only app reads as a Jellyfin
    /// session (ServerCredentials decodes its Credentials), and an install
    /// from before the list of accounts has its one session as the list's
    /// only entry (Accounts.restore), so the update signs nobody out.
    func restore() async {
        guard phase == .launching else { return }
        let saved = accounts.restore()
        // Once a launch (Stats): how many starts, on which system, and on
        // which kind of server — jellyfin, navidrome or subsonic, no more.
        Stats.track(.appOpen, ["server": Stats.server(saved?.kind)])
        if let saved {
            await begin(saved)
        } else {
            phase = .signedOut
        }
    }

    /// After the sign-in screen has credentials: the first account, one
    /// more (Settings' Add Account), or one already here signed in again.
    /// Over an account signed in, that one is put away first, as a switch
    /// does.
    func signIn(_ credentials: ServerCredentials) async {
        let wasSignedIn = self.credentials != nil
        if accounts.activate(credentials) {
            Stats.track(.accountAdded, ["server": Stats.server(credentials.kind),
                                        "count": Stats.accountCount(accounts.saved.count)])
        }
        signIns += 1
        // A new account comes on beside the others, merged, and the music
        // plays on (docs/MULTI-SERVER.md section 8, "Add Account").
        if wasSignedIn, accounts.on.count > 1 {
            await applyAccountsOn()
            return
        }
        if wasSignedIn { putAway() }
        // As the list keeps it: perhaps with a folder name of its own.
        await begin(accounts.active ?? credentials)
    }

    /// A saved account turned on or off (Settings' switches, the Account
    /// menu's check items): several on are one library, and the music plays
    /// on unless its song was only on the account going off
    /// (docs/MULTI-SERVER.md step 4). One coming on is asked first: one that
    /// does not answer stays off, and the words why come back
    /// (AccountStores.whyNotOn). The last one on does not go off. Nil when
    /// done, or nothing to do.
    func setAccount(_ account: ServerCredentials, on: Bool) async -> String? {
        guard credentials != nil, !isSwitching, accounts.isOn(account) != on else { return nil }
        guard on || accounts.on.count > 1 else { return nil }
        isSwitching = true
        defer { isSwitching = false }
        if on, let why = await AccountStores(app: self).whyNotOn(account, identity: identity) { return why }
        // Signed out while the server was asked.
        guard credentials != nil, accounts.setOn(account, on) else { return nil }
        Stats.track(.accountSwitched)
        await applyAccountsOn()
        return nil
    }

    /// An account dragged to `index` in the list. With several on, their
    /// order decides which copy of a song shows and plays, so the library
    /// is made again in the new order, the music playing on.
    func moveAccount(_ account: ServerCredentials, to index: Int) async {
        guard credentials != nil, !isSwitching else { return }
        let before = accounts.on
        guard accounts.move(account, to: index), accounts.on != before else { return }
        isSwitching = true
        defer { isSwitching = false }
        await applyAccountsOn()
    }

    /// The accounts on as one server now, every store taken along in place
    /// (AccountStores.reopen). The pages open were of the old ids: Home.
    private func applyAccountsOn() async {
        let server = AccountStores.server(for: accounts.on, identity: identity)
        credentials = server.credentials
        self.server = server
        popToRoot()
        await AccountStores(app: self).reopen(server)
        refreshServer(server)
    }

    /// Signs out of an account (the one signed in when none is named). It
    /// goes from the list with what this device kept of it: its library,
    /// recent stations and downloaded songs (its history and Don't Count
    /// Plays marks stay, for a sign-in again). The one signed
    /// in: the next saved account opens, or
    /// the sign-in screen when none is left. Another: the one signed in
    /// plays on.
    func signOut(_ account: ServerCredentials? = nil) async {
        guard let first = credentials else { return }
        let leaving = account ?? first
        Stats.track(.signedOut)
        // Its covers go too (all accounts', ImagePipeline.removeAll).
        ImagePipeline.shared.removeAll()
        // And the lyrics found for its songs (all accounts', LyricsFinder).
        Task { await LyricsFinder.shared.removeAll() }
        // One of several on: turned off first, the others play on; then it
        // goes as one that was off does.
        if accounts.on.count > 1, accounts.isOn(leaving), accounts.setOn(leaving, false) {
            await applyAccountsOn()
        }
        guard let current = credentials else { return }
        guard leaving.isSameAccount(as: current) else {
            _ = accounts.remove(leaving)
            let unsent = offline.forget(leaving)
            AccountFiles.forget(leaving)
            let server = MusicServers.open(leaving, identity: identity)
            if !unsent.isEmpty { await OfflineReports.send(unsent, with: server) }
            await server.signOut()
            return
        }
        let server = self.server
        // What was heard offline and not yet told to the server goes on the
        // way out, when the server answers. Then the account's downloads go
        // (OfflineStore.signOut): the next account never plays its songs.
        let unsent = AccountStores(app: self).close(forgetting: true)
        // Its recent searches, Last.fm name and the rest go as they do for
        // an account signed out of from the list (AccountFiles.forget); the
        // unsent plays are already in hand.
        AccountFiles.forget(current)
        credentials = nil
        self.server = nil
        if let next = accounts.remove(current) {
            resetNavigation()
            await begin(next)
        } else {
            phase = .signedOut
            // After the tabs have gone, so nothing pops on screen: the next
            // sign-in, perhaps to another server, starts on Home rather than
            // on the last account's album pages.
            resetNavigation()
        }
        if let server, !unsent.isEmpty { await OfflineReports.send(unsent, with: server) }
        // Jellyfin forgets the token; a Subsonic server has no sign-out, and
        // its token, forgotten here, holds until the password changes.
        await server?.signOut()
    }

    /// The accounts on opened; with one, `credentials`, as it always was.
    private func begin(_ credentials: ServerCredentials) async {
        let on = accounts.on.contains { $0.isSameAccount(as: credentials) } ? accounts.on : [credentials]
        let server = on.count == 1 ? MusicServers.open(credentials, identity: identity)
            : AccountStores.server(for: on, identity: identity)
        self.credentials = server.credentials
        self.server = server
        phase = .signedIn
        await AccountStores(app: self).open(server)
        refreshServer(server)
    }

    #if DEBUG && os(macOS)
    /// The Mac's snapshots (JukeboxSnapshots/): signed in as `begin` does,
    /// but past the list of accounts and the keychain, and without asking
    /// the server again (refreshServer saves to the keychain). The snapshots
    /// run on a developer's Mac, whose keychain holds real sign-ins.
    /// What the server can do is asked here, as refreshServer would, but
    /// kept in memory only: without it On Your Hemony never saw the fake
    /// server's Playback Reporting and the picture said "Nothing played yet".
    func openForSnapshots(_ credentials: ServerCredentials) async {
        var credentials = credentials
        if let fresh = try? await MusicServers.open(credentials, identity: identity).currentCapabilities() {
            credentials.capabilities = fresh
        }
        let server = MusicServers.open(credentials, identity: identity)
        self.credentials = credentials
        self.server = server
        phase = .signedIn
        await AccountStores(app: self).open(server)
    }
    #endif

    /// The account signed in, put away for another: everything of it stays
    /// on the device.
    private func putAway() {
        AccountStores(app: self).close(forgetting: false)
        credentials = nil
        server = nil
        resetNavigation()
    }

    /// Home in every tab, Settings left open: turned on or off there, the
    /// pages behind held the old set's ids.
    private func popToRoot() {
        navigator.addToPlaylist = nil
        navigator.playOn = nil
        navigator.homePath = NavigationPath()
        navigator.radioPath = NavigationPath()
        navigator.libraryPath = NavigationPath()
        navigator.searchPath = NavigationPath()
        navigator.widePath = NavigationPath()
    }

    /// Home, with nothing over it: the next account's pages are not the
    /// last one's.
    private func resetNavigation() {
        navigator.isNowPlayingPresented = false
        navigator.isSettingsPresented = false
        navigator.isAddingAccount = false
        navigator.tab = .home
        navigator.place = .home
        navigator.searchQuery = ""
        popToRoot()
    }

    /// What the server can do now, asked once a launch, in the background
    /// (AccountStores.refreshed): a changed session and every store go on
    /// with it.
    private func refreshServer(_ server: any MusicServer) {
        Task {
            if let fresh = await AccountStores.refreshed(server, accounts: accounts, identity: identity,
                                                         current: { self.server }) {
                use(fresh)
            }
        }
    }

    /// The same session with what the server said of itself just now.
    private func use(_ server: any MusicServer) {
        credentials = server.credentials
        self.server = server
        AccountStores(app: self).use(server)
    }

    /// The network went, or came back (OfflineStore): the player and the
    /// radio play what can play now, and back online the library is read
    /// from the server again, so Home's notice goes by itself.
    private func connectivityChanged() {
        player.connectivityChanged()
        radio.connectivityChanged()
        if !offline.isOffline, case .failed = library.state {
            Task { await library.refresh() }
        }
    }

    /// One id per device: Jellyfin lists the device by it, and a new one
    /// each launch would fill its device list. (Subsonic servers list a
    /// player by its name, `c`, alone.) The keychain's first, which a
    /// reinstall keeps: with a new id, Home offered the iPhone's own last
    /// session as another device's. Then UserDefaults', which seeds the
    /// keychain once. While the keychain cannot be read, no id is made to
    /// be kept: one made then would replace the kept one at the next launch.
    private static func deviceID() -> String {
        let key = "deviceID"
        let kept = UserDefaults.standard.string(forKey: key)
        let keychain = Keychain.deviceID()
        if let id = keychain.id {
            if kept != id { UserDefaults.standard.set(id, forKey: key) }
            return id
        }
        guard keychain.readable else { return kept ?? UUID().uuidString }
        let id = kept ?? UUID().uuidString
        Keychain.saveDeviceID(id)
        UserDefaults.standard.set(id, forKey: key)
        return id
    }
}

extension AccountStores {
    init(app: AppModel) {
        self.init(player: app.player, library: app.library, history: app.history, radio: app.radio,
                  mixes: app.mixes, offline: app.offline, handoff: app.handoff, settings: app.settings, remote: app.remote)
    }
}
