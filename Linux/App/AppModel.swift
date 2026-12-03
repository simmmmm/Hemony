// Linux's root object: the session and the stores every screen reads. The
// iPhone's AppModel (Jukebox/App/AppModel.swift) without SwiftUI's
// navigation paths, and with the same stores, which are the same files
// (Package.swift's `shared`), the songs kept on the machine among them, and
// the same accounts (Accounts.swift): MainWindow goes Home when the account
// changes.

import Foundation
import JukeboxKit
import Observation

/// The one there is, for every screen.
let app = AppModel()

@Observable
final class AppModel {
    enum Phase: Equatable {
        /// Reading the keyring; a blank window for a moment.
        case launching
        case signedOut
        case signedIn
    }

    private(set) var phase: Phase = .launching
    /// Nil for a moment while another account is switched to.
    private(set) var credentials: ServerCredentials?
    private(set) var server: (any MusicServer)?
    /// Asking the server of the account being switched to.
    private(set) var isSwitching = false
    /// One more for each sign-in from the sign-in page: the window leaves
    /// that page then, also when it signed in again as the account already
    /// signed in (Add Account), which changes no account it could see.
    private(set) var signIns = 0

    /// Every account kept on this computer, the one signed in among them.
    let accounts = Accounts()
    let identity: ClientIdentity
    let settings: AppSettings
    let library: LibraryStore
    let history: HistoryStore
    let player: AudioPlayer
    let radio: RadioController
    let mixes: MixStore
    let handoff: HandoffStore
    /// This device as a speaker the phone controls (RemoteControl.swift).
    let remote: RemoteControl
    let offline: OfflineStore
    /// The window's right panel: open or not, Up next or the lyrics.
    let panel = PanelState()

    init() {
        identity = ClientIdentity(clientName: "Jukebox", clientVersion: appVersion,
                                  // Not the host's name, which would go to every server asked.
                                  deviceName: "Linux", deviceID: Self.deviceID())
        settings = AppSettings()
        library = LibraryStore()
        history = HistoryStore()
        offline = OfflineStore(settings: settings, library: library, history: history)
        player = AudioPlayer(settings: settings, history: history)
        radio = RadioController(player: player, library: library, history: history, settings: settings)
        mixes = MixStore()
        handoff = HandoffStore(player: player, radio: radio, library: library, settings: settings, identity: identity)
        remote = RemoteControl(player: player, library: library)
        player.radio = radio
        // What moves play counts and "Played lately" when a song is heard
        // to the end.
        player.library = library
        // Don't Count Plays marks follow songs given new ids at each load.
        player.notCounted.follow(library)
        // Songs on the machine play from their files; offline only they play,
        // and the radio chooses among them.
        player.offline = offline
        radio.offline = offline
        // AcousticBrainz's lookups off a metered connection, as the
        // iPhone's wait for Wi-Fi (DataCost).
        radio.networkIsFree = { [weak self] in !(self?.offline.isExpensiveNetwork ?? false) }
        offline.onConnectivityChange = { [weak self] in self?.connectivityChanged() }
        // A metered connection or not: the player's Adjust to the Connection
        // follows (it adjusts only on a network that costs data).
        offline.onNetworkCostChange = { [weak self] in self?.player.networkCostChanged() }
        offline.onSongsChange = { [weak self] in self?.radio.offlineSongsChanged() }
        // Chromecasts: Avahi finds them, castv2 over GIO's TLS plays on them
        // (Cast.swift, PlayOn.swift).
        player.playOn.castFinder = AvahiCastFinder()
        player.playOn.castPlayer = { device in
            guard let (host, port) = AvahiCastFinder.split(device.address) else { return nil }
            return CastPlayer(device: device, socket: GioCastSocket(host: host, port: port))
        }
        // A Sonos and other UPnP renderers: Avahi and SSDP find them, UPnP AV
        // plays on them (UPnP.swift); where the Mac has AirPlay for them.
        player.playOn.rendererFinder = UPnPFinder()
        player.playOn.rendererPlayer = { UPnPPlayer(device: $0) }
        // Foundation's websocket has no libcurl support on Linux: libsoup's.
        remote.connect = { SoupCommandSocket(url: $0) }
    }

    func can(_ capability: ServerCapability) -> Bool {
        // Several on: any of them (the iPhone's AppModel.can).
        if let merged = server as? MergedServer { return merged.capabilities.contains(capability) }
        return credentials?.capabilities.contains(capability) ?? false
    }

    func detectServer(at typed: String) async throws -> DetectedServer {
        try await MusicServers.detect(typed, identity: identity)
    }

    func signIn(to server: DetectedServer) -> any ServerSignIn {
        MusicServers.signIn(to: server, identity: identity)
    }

    /// Signed in last time: open as it was, the library from disk at once.
    /// An install from before the list of accounts has its one session as
    /// the list's only entry (Accounts.restore).
    func restore() async {
        guard phase == .launching else { return }
        let saved = accounts.restore()
        Stats.track(.appOpen, ["server": Stats.server(saved?.kind)])
        if let saved {
            await begin(saved)
        } else {
            phase = .signedOut
        }
    }

    /// The first account, one more (Preferences' Add Account), or one
    /// already here signed in again; over an account signed in, that one is
    /// put away first, as a switch does.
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

    /// A saved account turned on or off (Preferences' switches, the
    /// primary menu's check items; the iPhone's AppModel.setAccount has the
    /// reasons): nil when done or nothing to do, else the words why not
    /// (AccountStores.whyNotOn).
    func setAccount(_ account: ServerCredentials, on: Bool) async -> String? {
        guard credentials != nil, !isSwitching, accounts.isOn(account) != on else { return nil }
        guard on || accounts.on.count > 1 else { return nil }
        isSwitching = true
        defer { isSwitching = false }
        if on, let why = await AccountStores(app: self).whyNotOn(account, identity: identity) { return why }
        guard credentials != nil, accounts.setOn(account, on) else { return nil }
        Stats.track(.accountSwitched)
        await applyAccountsOn()
        return nil
    }

    /// One more each time the accounts on change: MainWindow goes Home,
    /// the pages open were of the old ids.
    private(set) var accountsChanged = 0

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
    /// (AccountStores.reopen).
    private func applyAccountsOn() async {
        let server = AccountStores.server(for: accounts.on, identity: identity)
        credentials = server.credentials
        self.server = server
        accountsChanged += 1
        await AccountStores(app: self).reopen(server)
        refreshServer(server)
    }

    /// Signs out of an account, the one signed in when none is named (the
    /// iPhone's AppModel.signOut has what goes and what stays).
    func signOut(_ account: ServerCredentials? = nil) async {
        guard let first = credentials else { return }
        let leaving = account ?? first
        Stats.track(.signedOut)
        // Its covers go too (all accounts', ArtworkLoader.removeAll).
        ArtworkLoader.shared.removeAll()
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
        // What was heard offline goes to the server on the way out; then the
        // account's downloads go (OfflineStore.signOut), as on the iPhone.
        let unsent = AccountStores(app: self).close(forgetting: true)
        // Its recent searches, Last.fm name and the rest go as they do for
        // an account signed out of from the list (AccountFiles.forget); the
        // unsent plays are already in hand.
        AccountFiles.forget(current)
        credentials = nil
        self.server = nil
        if let next = accounts.remove(current) {
            await begin(next)
        } else {
            phase = .signedOut
        }
        if let server, !unsent.isEmpty { await OfflineReports.send(unsent, with: server) }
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

    /// The account signed in, put away for another: everything of it stays.
    private func putAway() {
        AccountStores(app: self).close(forgetting: false)
        credentials = nil
        server = nil
    }

    /// What the server can do now, asked once a launch, in the background
    /// (AccountStores.refreshed): a changed session and every store go on
    /// with it.
    private func refreshServer(_ server: any MusicServer) {
        Task {
            guard let fresh = await AccountStores.refreshed(server, accounts: accounts, identity: identity,
                                                            current: { self.server }) else { return }
            credentials = fresh.credentials
            self.server = fresh
            AccountStores(app: self).use(fresh)
        }
    }

    /// The network went, or came back (OfflineStore): the player and the
    /// radio play what can play now, and back online the library is read
    /// again (the iPhone's AppModel.connectivityChanged).
    private func connectivityChanged() {
        player.connectivityChanged()
        radio.connectivityChanged()
        if !offline.isOffline, case .failed = library.state {
            Task { await library.refresh() }
        }
    }

    /// One id per installation: Jellyfin lists the device by it.
    private static func deviceID() -> String {
        let key = "deviceID"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString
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
