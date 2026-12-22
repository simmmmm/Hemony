// Music on the phone. Before it, the library, the covers and the lyrics
// were kept, the songs only streamed. It has three parts: download an
// album, a playlist or a mix; keep what is played often or lately, up to a
// size the listener chooses; offline, play only what is on the phone, the
// radio too. This store is the app's half of all
// three (docs/OFFLINE.md, "In the app"; JukeboxKit's Offline.swift is the
// manifest and the keep's choosing):
//
// - What is on the phone: the manifest (each song once, with every reason it
//   is there), the albums, playlists and mixes chosen, and the songs still to
//   fetch — per account, in Application Support (OfflineDisk.swift).
// - Fetching: a background URLSession (OfflineDownloader.swift), what the
//   listener chose first and at once, the keep's a couple of dozen songs at
//   a time; on Wi-Fi only unless Settings allows mobile data. A song the
//   server will not give is not asked for again; one that failed on the way
//   is tried again a while later, however often it fails.
// - The keep (KeepPolicy.plan): run a minute after the last play, at launch,
//   when Wi-Fi comes back and when its settings change; it fetches its list
//   in order and lets go of what fell out of it. It waits in Low Power Mode
//   and in Low Data Mode.
// - Offline: no network (NWPathMonitor) or a server that does not answer
//   (asked what it can do — Jellyfin's public info, a Subsonic server's
//   ping — when the network changes, when a load or a song fails, and every
//   30 s while it does not answer). The player and the radio read
//   `isOffline` and `canPlay`, and are told when it changes.
// - Linux compiles this file too (Package.swift's `shared`): what only the
//   platform knows — the network, Low Power Mode, where the folder is — is
//   OfflineStore+Apple.swift here and Platform.swift there, and the
//   downloader is each platform's own (OfflineDownloader.swift).
// - The server's admin can turn downloads off for a user (Jellyfin's "Allow
//   media downloading", a Subsonic server's download role;
//   MusicServer.downloadsAllowed, asked at sign-in and when the server
//   answers again): then nothing is fetched, the keep waits, the pages offer
//   no Download, and Settings says why. What is on the phone stays and plays.
// - Plays heard offline: their reports wait here and go to the server, in
//   order, once it answers (the play counts at `played`: Jellyfin's start
//   report, a Subsonic server's scrobble; the server's Last.fm scrobbles
//   from them), so nothing heard offline is missing there — counted when
//   they arrive, not when they were heard.
// - Several accounts on at once (docs/MULTI-SERVER.md, step 3: "downloads
//   ... per account; offline per account"): `open` takes a MergedServer, and
//   each account's state is read from its own folder, its ids tagged, and
//   joined; each is written back to its own (OfflineDisk.swift, "Several
//   accounts at once"). Each account is asked whether it answers and
//   whether it allows downloads: a song of one that answers plays while
//   another is silent. With one account on, nothing is tagged and every
//   map is the identity: the path as it was.

import Foundation
import JukeboxKit
import Observation

/// What an album's, a playlist's or a mix's download is doing.
enum OfflineDownloadState: Equatable {
    case notDownloaded
    /// `fraction` of its songs on the phone; `waiting` when nothing can move
    /// until Wi-Fi, or any network, is back.
    case downloading(fraction: Double, waiting: OfflineWait?)
    case downloaded
}

enum OfflineWait: Equatable {
    case wifi
    case network
    /// The server's admin does not let this user download.
    case notAllowed
}

@Observable
final class OfflineStore {
    /// Every song on the phone, for the account signed in.
    private(set) var manifest = OfflineManifest()
    /// The albums, playlists and mixes chosen, newest first.
    private(set) var collections: [OfflineCollection] = []
    /// Songs still to fetch: what the listener chose first, then the keep's,
    /// best first.
    private(set) var wanted: [OfflineWanted] = []
    /// Songs the server would not give (gone, or a file it cannot send in the
    /// quality asked for): not asked for again until they are chosen again.
    private(set) var failed: Set<ItemID> = []
    /// The songs downloading, 0…1, a couple of times a second.
    private(set) var progress: [ItemID: Double] = [:]
    /// Which songs those are: for a list of them, which would otherwise be
    /// made again at every step of their progress.
    private(set) var fetching: Set<ItemID> = []
    /// Moves whenever the songs on the phone change: the radio's songs on the
    /// phone are made again from it.
    private(set) var revision = 0

    private(set) var hasNetwork = true
    /// The mobile network, a hotspot, or Low Data Mode.
    private(set) var isExpensiveNetwork = false
    /// The mobile network or a hotspot (on Linux a metered connection):
    /// what Download over Cellular is asked about. Low Data Mode alone is
    /// not: what the listener chose downloads in it, on Wi-Fi too.
    private(set) var isMeteredNetwork = false
    /// Low Data Mode: the keep waits in it, as in Low Power Mode.
    @ObservationIgnored private var isConstrainedNetwork = false
    /// Every account open does not answer.
    private(set) var isServerUnreachable = false
    /// The folders of the accounts open that do not answer, while others
    /// may: their songs play only from the device (`canPlay`).
    private var silent: Set<String> = []
    private(set) var isLowPower = OfflineStore.isLowPowerNow
    /// Whether a server open lets this user download, as it said last: any
    /// of them (each account's own is its `Member`'s).
    private(set) var downloadsAllowed = true

    /// No network, or a server that does not answer: only what is on the
    /// phone can play.
    var isOffline: Bool { !hasNetwork || isServerUnreachable }

    /// AppModel's: the player and the radio follow (`isOffline` changed).
    @ObservationIgnored var onConnectivityChange: (() -> Void)?
    /// AppModel's: the songs on the phone changed.
    @ObservationIgnored var onSongsChange: (() -> Void)?
    /// AppModel's: the network began or stopped costing data
    /// (`isExpensiveNetwork`); the player follows (PlayQueue's
    /// `networkCostChanged`).
    @ObservationIgnored var onNetworkCostChange: (() -> Void)?

    private let settings: AppSettings
    private let library: LibraryStore
    private let history: HistoryStore
    /// The platform's watch of the network and of Low Power Mode
    /// (`watchSystem`: OfflineStore+Apple.swift, Linux's Platform.swift),
    /// kept as long as the store.
    @ObservationIgnored private var system: AnyObject?
    /// One writer, in order: a slow write never lands after a newer one.
    private let writer = DispatchQueue(label: "Jukebox.offline", qos: .utility)
    /// What the writer wrote last of the collections; the writer's alone.
    private let written = OfflineWritten()

    @ObservationIgnored private var server: (any MusicServer)?
    /// The accounts open, as one key (`key(of:)`): one account's folder, or
    /// several joined. A task that finds it changed lets go.
    @ObservationIgnored private var account: String?
    /// Each account open, in the server's order.
    @ObservationIgnored private var members: [Member] = []
    @ObservationIgnored private var reports: [PendingPlay] = []
    /// Songs the session is fetching now.
    @ObservationIgnored private var inFlight: Set<ItemID> = []
    /// The session's own list was read after sign-in: until then nothing is
    /// started, so a song it is still fetching is not asked for twice.
    @ObservationIgnored private var isAdopted = false
    /// The account's state is read from disk. Until then the session's news
    /// waits (`held`): at a launch in the background, before the sign-in is
    /// restored, a finished song would otherwise look unwanted and be thrown away.
    @ObservationIgnored private(set) var isLoaded = false
    /// Its queue goes on, the next songs started: when the system may be
    /// told that the app is done (OfflineBackgroundEvents).
    /// Nor while it asks whether this is the server's network
    /// (`waitForHome`): the next songs start only after the answer.
    var isReady: Bool { isLoaded && isAdopted && !isAskingHome }
    @ObservationIgnored private var isAskingHome = false
    @ObservationIgnored private var held: [OfflineDownloadEvent] = []
    @ObservationIgnored private var failures: [ItemID: Int] = [:]
    @ObservationIgnored private var retryAt: [ItemID: Date] = [:]
    @ObservationIgnored private var latestProgress: [ItemID: Double] = [:]
    @ObservationIgnored private var seen: SeenSettings
    @ObservationIgnored private var seenLibraryLoad: Date?
    @ObservationIgnored private var probeCount = 0
    @ObservationIgnored private var probeTask: Task<Void, Never>?
    @ObservationIgnored private var recheckTask: Task<Void, Never>?
    @ObservationIgnored private var progressTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var keepTask: Task<Void, Never>?
    @ObservationIgnored private var pumpTask: Task<Void, Never>?
    @ObservationIgnored private var flushTask: Task<Void, Never>?
    /// A flush that stopped on a report not taken, tried again a minute on.
    @ObservationIgnored private var flushRetryTask: Task<Void, Never>?

    /// One account open, as several may be.
    fileprivate struct Member {
        var server: any MusicServer
        /// How memory keeps its ids: tagged while several are on, bare with one.
        let ids: AccountIDs
        /// Its folder (OfflinePaths.account).
        let folder: String
        /// What its lists hold that this build cannot read, written back
        /// with them (OfflineUnread).
        var unread = OfflineUnread()
        /// Whether its server lets this user download, as it said last.
        var downloadsAllowed = true
    }

    /// The choices that change what the keep holds or how songs are fetched.
    private struct SeenSettings: Equatable {
        var keep: Bool
        var limit: Int
        var quality: DownloadQuality
        var cellular: Bool

        init(_ settings: AppSettings) {
            keep = settings.keepSongs
            limit = settings.keepLimitGB
            quality = settings.downloadQuality
            cellular = settings.downloadOverCellular
        }
    }

    /// The keep's songs at once in the session: its thousand go a couple of
    /// dozen at a time.
    private static let window = 24
    /// What the listener chose, at once: up to here an album, a box or a
    /// mix goes in one go, and so finishes while the app is in the
    /// background (a task the app starts there, after the system woke it,
    /// is the system's to start when it likes). A longer playlist goes
    /// this many at a time.
    private static let chosenWindow = 200

    init(settings: AppSettings, library: LibraryStore, history: HistoryStore) {
        self.settings = settings
        self.library = library
        self.history = history
        seen = SeenSettings(settings)
        OfflineBackgroundEvents.store = self
        OfflineDownloader.shared.attach { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        system = watchSystem()
        observeSettings()
        observeHistory()
        observeLibrary()
    }

    // MARK: The account

    /// Signed in: the account's songs from disk, then what the session is
    /// still fetching for it, then the keep.
    func open(server: any MusicServer) async {
        let account = Self.key(of: server)
        guard self.account != account else { return use(server) }
        self.server = server
        self.account = account
        members = server.accountIDs.map {
            Member(server: $0.server, ids: $0.ids, folder: OfflinePaths.account(for: $0.server.credentials))
        }
        let folders = members.map(\.folder)
        // Back on a network before this sign-in: each account waits for its
        // own answer, as one did.
        silent = isServerUnreachable ? Set(folders) : []
        isAdopted = false
        isLoaded = false
        inFlight = []
        // On the writer: after a write of this account still under way (a
        // close() just before, signing in again to the account open).
        let writer = self.writer
        let written = self.written
        let states = await Task.detached(priority: .userInitiated) {
            writer.sync {
                // The first save after a read writes everything: a file that
                // did not read is written over then.
                written.lists = [:]
                return folders.map { OfflineDisk.load($0) }
            }
        }.value
        guard self.account == account else { return }
        for at in members.indices {
            members[at].unread = states[at].unread
            members[at].downloadsAllowed = states[at].downloadsAllowed
        }
        let open = Set(members.compactMap(\.ids.tag))
        let loaded = OfflineAccountState.joined(zip(members, states).map { $1.loaded($0.ids, open: open) })
        manifest = loaded.manifest
        collections = loaded.collections
        wanted = loaded.wanted
        failed = Set(loaded.failed)
        // A play held while the disk was read stays, after those saved.
        reports = loaded.reports + reports
        downloadsAllowed = members.contains { $0.downloadsAllowed }
        isLoaded = true
        // A chosen song neither on the phone nor still to come (its file
        // gone, a manifest made again from the files) is queued again: else
        // its album stays "downloading" with nothing coming.
        for collection in collections {
            want(collection.tracks.filter { !failed.contains($0.id) }, for: collection.reason)
        }
        scheduleSave()
        // What the session said meanwhile, now that it can be read: another
        // account's files go, this one's join the manifest.
        let earlier = held
        held = []
        for event in earlier { handle(event) }
        songsChanged()
        OfflineDownloader.shared.running { [weak self] tags in
            Task { @MainActor in self?.adopt(tags, account: account) }
        }
        checkServer()
        checkDownloadsAllowed()
        scheduleKeep(after: 10)
    }

    /// The same account, with what the server said of itself since
    /// (AppModel.refreshServer); or the same accounts, merged again.
    func use(_ server: any MusicServer) {
        guard account == Self.key(of: server) else { return }
        self.server = server
        for (member, _) in server.accountIDs {
            let folder = OfflinePaths.account(for: member.credentials)
            if let at = members.firstIndex(where: { $0.folder == folder }) { members[at].server = member }
        }
    }

    /// The accounts behind a server as one key: its folder, or the
    /// members' sorted and joined (a folder is letters and digits only).
    private static func key(of server: any MusicServer) -> String {
        server.accountIDs.map { OfflinePaths.account(for: $0.server.credentials) }.sorted().joined(separator: "+")
    }

    /// Signing out: the account's songs go with it, so the next account —
    /// perhaps on another server — never plays them, and no one's gigabytes
    /// are left behind where no Settings shows them. Its plays not yet told
    /// to the server are taken first (`takeReports`).
    func signOut() {
        let folders = members.map(\.folder)
        close()
        // After close's own write of them, on the same queue.
        if !folders.isEmpty { writer.async { for folder in folders { OfflineDisk.removeAccount(folder) } } }
    }

    /// Another account switched to: this one's songs, choices, queue and
    /// plays heard offline are written to its folder first and stay there,
    /// for when it is back. Its downloads stop; what they were fetching is
    /// still in its queue, and goes on then.
    func close() {
        saveNow()
        OfflineDownloader.shared.cancel { _ in true }
        self.account = nil
        server = nil
        members = []
        if !silent.isEmpty { silent = [] }
        isAdopted = false
        isLoaded = false
        manifest = OfflineManifest()
        collections = []
        wanted = []
        failed = []
        progress = [:]
        fetching = []
        latestProgress = [:]
        inFlight = []
        failures = [:]
        retryAt = [:]
        reports = []
        downloadsAllowed = true
        for task in [saveTask, keepTask, pumpTask, flushTask, flushRetryTask, recheckTask, probeTask, progressTask] {
            task?.cancel()
        }
        flushRetryTask = nil
        saveTask = nil
        keepTask = nil
        pumpTask = nil
        isAskingHome = false
        flushTask = nil
        recheckTask = nil
        probeTask = nil
        progressTask = nil
        probeCount += 1
        if isServerUnreachable { isServerUnreachable = false }
        songsChanged()
    }

    /// Another saved account, signed out of while this one plays: its
    /// plays not yet told to its server are handed over, and its folder
    /// goes after them on the writer, not on the main thread: gigabytes of
    /// songs take seconds to remove.
    func forget(_ credentials: ServerCredentials) -> [PendingPlay] {
        let account = OfflinePaths.account(for: credentials)
        guard !members.contains(where: { $0.folder == account }) else { return [] }
        let reports = writer.sync { OfflineDisk.reports(of: account) }
        writer.async { OfflineDisk.removeAccount(account) }
        return reports
    }

    /// Whether an account not open has songs on the phone: offline, a switch
    /// to it still plays them.
    func hasSongs(of credentials: ServerCredentials) -> Bool {
        let account = OfflinePaths.account(for: credentials)
        // One open: what memory holds, not a folder its writes are still
        // on the way to.
        if members.contains(where: { $0.folder == account }) {
            return manifest.files.keys.contains { owner(of: $0)?.folder == account }
        }
        return writer.sync { OfflineDisk.hasSongs(account) }
    }

    /// The plays not yet told to the server, handed over (and forgotten here).
    /// A part a flush is sending now is not among them (`flushReports`).
    func takeReports() -> [PendingPlay] {
        let taken = reports
        reports = []
        return taken
    }

    // MARK: What is on the phone

    func has(_ trackID: ItemID) -> Bool { manifest.has(trackID) }

    /// Whether the song can play now: anything online, offline only what is
    /// on the phone; a song of an account that does not answer, while
    /// another does, only from the phone too.
    /// Several accounts on, any copy of it will do (docs/MULTI-SERVER.md
    /// section 4).
    func canPlay(_ trackID: ItemID) -> Bool {
        library.copyIDs(of: trackID).contains { manifest.has($0) || (!isOffline && !isSilent($0)) }
    }

    /// The song's file, when it is on the phone: in its own account's folder.
    func localURL(for trackID: ItemID) -> URL? {
        guard let member = owner(of: trackID), let file = manifest.file(trackID) else { return nil }
        return OfflinePaths.files(member.folder).appendingPathComponent(file.fileName, isDirectory: false)
    }

    func collection(for reason: OfflineReason) -> OfflineCollection? {
        collections.first { $0.reason == reason }
    }

    /// A song the server would not give (`failed`) leaves no tick: with
    /// nothing else still to come the page offers Download again, which
    /// asks for it once more, and its one fact says how many came
    /// (`fact(of:)`, "11 of 12 songs").
    func state(of reason: OfflineReason) -> OfflineDownloadState {
        guard let collection = collection(for: reason) else { return .notDownloaded }
        var total = 0
        var done = 0.0
        var refused = false
        for id in Set(collection.trackIDs) {
            if manifest.has(id) {
                total += 1
                done += 1
            } else if failed.contains(id) {
                refused = true
            } else {
                total += 1
                done += progress[id] ?? 0
            }
        }
        if total > 0, done < Double(total) {
            return .downloading(fraction: done / Double(total), waiting: waiting)
        }
        return refused ? .notDownloaded : .downloaded
    }

    /// Why nothing moves, when nothing can: the server does not allow it, no
    /// network, or only mobile data and Download over Cellular off.
    var waiting: OfflineWait? {
        if !downloadsAllowed { return .notAllowed }
        if !hasNetwork { return .network }
        if isMeteredNetwork && !settings.downloadOverCellular { return .wifi }
        return nil
    }

    var songCount: Int { manifest.files.count }
    var chosenBytes: Int64 { manifest.chosenBytes }
    var keptBytes: Int64 { manifest.keptBytes }
    /// The songs only the keep holds, or that the keep holds too.
    var keptTrackIDs: [ItemID] { manifest.tracks(with: .kept) }
    /// Songs still to come: not those the server would not give, which
    /// stay in the queue and would count as downloading for ever.
    var queuedCount: Int { wanted.count { !failed.contains($0.trackID) } }
    /// Whether one of them the listener chose.
    var hasChosenQueued: Bool { wanted.contains { $0.isChosen && !failed.contains($0.trackID) } }
    /// Anything queued at all, refused songs too: for Remove All.
    var hasQueue: Bool { !wanted.isEmpty }

    /// The song being fetched, 0…1, about twice a second; nil when it is
    /// not: the ring on a kept song's row in Downloaded. A tile's mark is `state(of:)`.
    func fetchProgress(of trackID: ItemID) -> Double? { progress[trackID] }

    /// Whether a page shows its Download control: not when the server does
    /// not allow downloads, unless this one is on the phone already (to
    /// remove it).
    func offersDownload(for reason: OfflineReason) -> Bool {
        downloadsAllowed || collection(for: reason) != nil
    }

    /// The bytes of a collection's songs on the phone.
    func bytes(of collection: OfflineCollection) -> Int64 {
        Set(collection.trackIDs).reduce(Int64(0)) { sum, id in sum + (manifest.file(id)?.bytes ?? 0) }
    }

    /// How many of a collection's songs are on the phone.
    func songsOnPhone(of collection: OfflineCollection) -> Int {
        Set(collection.trackIDs).filter { manifest.has($0) }.count
    }

    // MARK: Choosing

    /// An album, a playlist or a mix to the phone: its songs not there yet
    /// are fetched, those there already gain it as a reason.
    func download(_ collection: OfflineCollection) {
        guard account != nil, downloadsAllowed, !collection.tracks.isEmpty else { return }
        // What kind of thing, never which (Stats).
        Stats.track(.downloadChosen, ["kind": collection.kind])
        let reason = collection.reason
        collections.removeAll { $0.reason == reason }
        collections.insert(collection, at: 0)
        // Chosen again after a song failed: it is tried again.
        for id in collection.trackIDs {
            failed.remove(id)
            failures[id] = nil
            retryAt[id] = nil
        }
        want(collection.tracks, for: reason)
        songsChanged()
        scheduleSave()
        pump()
    }

    /// Remove Download: the reason goes from its songs; a song another
    /// download or the keep also holds stays.
    func remove(_ reason: OfflineReason) {
        release(manifest.removeReason(reason))
        dropWanted(reason, from: nil)
        collections.removeAll { $0.reason == reason }
        songsChanged()
        scheduleSave()
    }

    /// Remove All Downloads, in Settings. The keep is turned off too: else
    /// it would fetch its songs again at once.
    func removeAll() {
        guard account != nil else { return }
        if settings.keepSongs { settings.keepSongs = false }
        let folders = Set(members.map(\.folder))
        OfflineDownloader.shared.cancel { folders.contains($0.account) }
        manifest = OfflineManifest()
        collections = []
        wanted = []
        // A newer build's downloads and queue go too; its plays stay.
        for at in members.indices {
            members[at].unread.collections = []
            members[at].unread.wanted = []
        }
        failed = []
        inFlight = []
        progress = [:]
        fetching = []
        latestProgress = [:]
        failures = [:]
        retryAt = [:]
        songsChanged()
        writer.async { for folder in folders { OfflineDisk.removeAllFiles(of: folder) } }
        saveNow()
    }

    /// A playlist's page read its songs from the server: a downloaded
    /// playlist follows it — songs added there are fetched, songs taken out
    /// lose it as a reason. Playlists change in other apps too.
    func playlistLoaded(_ playlist: Playlist, tracks: [Track]) {
        let reason = OfflineReason.playlist(playlist.id)
        guard let at = collections.firstIndex(where: { $0.reason == reason }) else { return }
        let before = Set(collections[at].trackIDs)
        let after = Set(tracks.map(\.id))
        if collections[at].tracks != tracks || collections[at].item != .playlist(playlist) {
            collections[at].tracks = tracks
            collections[at].item = .playlist(playlist)
            scheduleSave()
        }
        let gone = before.subtracting(after)
        let added = tracks.filter { !before.contains($0.id) }
        guard !gone.isEmpty || !added.isEmpty else { return }
        if !gone.isEmpty {
            release(manifest.removeReason(reason, from: Array(gone)))
            dropWanted(reason, from: gone)
        }
        if !added.isEmpty { want(added, for: reason) }
        songsChanged()
        scheduleSave()
        pump()
    }

    // MARK: Plays heard offline

    /// Whether a play's reports wait here: offline, or its start waits here
    /// already (so its stop goes after it, not before).
    func holdsReports(of playSessionID: String) -> Bool {
        isOffline || reports.contains { $0.playSessionID == playSessionID }
    }

    func holdStart(_ report: PlaybackReport) {
        if let at = reports.firstIndex(where: { $0.playSessionID == report.playSessionID }) {
            // Its stop waits already: a start the server did not take, known
            // only after the song ended (`reportNotTaken`). One play, its
            // start sent before its stop.
            reports[at].startPosition = report.position
            reports[at].began = reports[at].began ?? report.began
            scheduleSave()
            return
        }
        reports.append(PendingPlay(trackID: report.trackID, playSessionID: report.playSessionID,
                                   startPosition: report.position, stopPosition: nil, began: report.began))
        // Reckoned, not measured: a month of listening offline is a few
        // thousand plays; past 5000 the oldest go.
        if reports.count > 5000 { reports.removeFirst(reports.count - 5000) }
        scheduleSave()
    }

    func holdStop(_ report: PlaybackReport) {
        if let at = reports.firstIndex(where: { $0.playSessionID == report.playSessionID }) {
            reports[at].stopPosition = report.position
            reports[at].began = reports[at].began ?? report.began
        } else {
            // Its start reached the server before it went away.
            reports.append(PendingPlay(trackID: report.trackID, playSessionID: report.playSessionID,
                                       startPosition: nil, stopPosition: report.position, began: report.began))
        }
        scheduleSave()
    }

    /// A start or a stop the server did not take while it seemed there
    /// (`MusicServer.report`'s answer, the player's): a server gone quietly,
    /// a NAS asleep while songs on the device play, is noticed by nothing
    /// else, and the history counted the play all the same. It waits with
    /// the plays heard offline and goes, in order, once the server answers,
    /// which is asked now. Not when another account is open by then: its
    /// accounts (one, or a merged server's) must all be open.
    /// ponytail: a report that arrived but whose answer did not (a
    /// timeout) is sent again, and counted twice.
    func reportNotTaken(_ event: PlaybackEvent, _ report: PlaybackReport, by server: any MusicServer) {
        let folders = Set(members.map(\.folder))
        guard server.accountIDs.allSatisfy({ folders.contains(OfflinePaths.account(for: $0.server.credentials)) })
        else { return }
        switch event {
        case .played: holdStart(report)
        case .stopped: holdStop(report)
        case .nowPlaying, .progress, .left: return
        }
        checkServer()
    }

    // MARK: The network and the server

    /// Asks whether the server answers, unless asking already: each account
    /// open, at once, so a silent one holds up none. Also from the player
    /// when a song fails on the network, and Home's Try Again.
    func checkServer(after delay: Double = 0) {
        guard !members.isEmpty, hasNetwork, probeTask == nil else { return }
        probeCount += 1
        let mine = probeCount
        let account = self.account
        let asked = members.map { ($0.folder, $0.server) }
        probeTask = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            let answers = await withTaskGroup(of: (String, Bool).self) { group in
                for (folder, server) in asked {
                    group.addTask { (folder, await OfflineStore.answers(server)) }
                }
                var answers: [String: Bool] = [:]
                for await (folder, answered) in group { answers[folder] = answered }
                return answers
            }
            guard let self, self.probeCount == mine else { return }
            self.probeTask = nil
            guard self.account == account, self.hasNetwork else { return }
            self.serverAnswered(answers)
        }
    }

    /// Asks each server whether this user may download (Jellyfin's "Allow
    /// media downloading", a Subsonic server's download role); an answer
    /// that does not come leaves it as it was. Off, that account's
    /// downloads under way are cancelled and wait in the queue; the store
    /// allows while any account does.
    func checkDownloadsAllowed() {
        guard let account else { return }
        for member in members {
            let folder = member.folder
            let server = member.server
            Task { [weak self] in
                guard let allowed = try? await server.downloadsAllowed() else { return }
                guard let self, self.account == account,
                      let at = self.members.firstIndex(where: { $0.folder == folder }),
                      self.members[at].downloadsAllowed != allowed else { return }
                self.members[at].downloadsAllowed = allowed
                let any = self.members.contains { $0.downloadsAllowed }
                if self.downloadsAllowed != any { self.downloadsAllowed = any }
                self.scheduleSave()
                if allowed {
                    self.pump()
                    self.scheduleKeep(after: 2)
                } else {
                    self.cancelDownloads(self.inFlight.filter { self.owner(of: $0)?.folder == folder })
                }
            }
        }
    }

    /// The app is in front again: the server may have come back, or gone,
    /// while it was away.
    func appBecameActive() {
        checkServer()
        pump()
    }

    // MARK: Saving

    /// After the downloads' background news (OfflineBackgroundEvents): saved
    /// at once, and the system told once it is on disk.
    func saveNowThenTellSystem() {
        saveNow()
        writer.async {
            Task { @MainActor in OfflineBackgroundEvents.tellSystem() }
        }
    }

    /// Also as the app goes to the background or quits (AccountStores.flush).
    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        // Not before the account's state is read: what is in memory then is
        // empty, and would be written over its folder (a close() while
        // open() still reads).
        guard account != nil, isLoaded else { return }
        let state = OfflineAccountState(manifest: manifest, collections: collections, wanted: wanted,
                                        failed: Array(failed), reports: reports, downloadsAllowed: downloadsAllowed)
        // Each account's part to its own folder (with one, the whole).
        for member in members {
            let folder = member.folder
            var part = state.saved(member.ids, owns: { owner(of: $0)?.folder == folder })
            part.downloadsAllowed = member.downloadsAllowed
            part.unread = member.unread
            let mine = part
            let written = self.written
            writer.async { OfflineDisk.save(mine, of: folder, written: written) }
        }
    }


    /// Waits for the writes under way: at a quit, exit() would cut them off
    /// (AccountStores.flush).
    func flush() {
        writer.sync {}
    }

    /// Some account open does not answer: its songs play only from the
    /// device, or from another account's copy.
    var hasSilent: Bool { !silent.isEmpty }

    /// Whether an account on does not answer while others may: its row in
    /// Settings says "Not answering". False with one account on, where
    /// being offline says it all.
    func isNotAnswering(_ account: ServerCredentials) -> Bool {
        members.count > 1 && silent.contains(OfflinePaths.account(for: account))
    }

    /// Whether the song's own account answers now: one of the rules of
    /// which copy plays (PlayQueue.chooseCopy).
    func answers(_ id: ItemID) -> Bool { !isOffline && !isSilent(id) }

    /// A stream of `id`'s account failed on the network while others are
    /// on: that account is taken as silent now, so the next song does not
    /// try it too, until `checkServer` hears it again. One account on:
    /// nothing changes, the check decides as before.
    func presumeSilent(_ id: ItemID) {
        guard members.count > 1, let member = owner(of: id), !silent.contains(member.folder) else { return }
        serverAnswered([member.folder: false])
    }

    /// The bytes of an account's songs on the device, for Settings ›
    /// Downloads with several on.
    func bytes(of account: ServerCredentials) -> Int64 {
        let folder = OfflinePaths.account(for: account)
        return manifest.files.reduce(Int64(0)) { sum, file in
            owner(of: file.key)?.folder == folder ? sum + file.value.bytes : sum
        }
    }
}

// MARK: - Inside

private extension OfflineStore {
    func songsChanged() {
        revision += 1
        onSongsChange?()
    }

    // MARK: The accounts

    /// The account a song in memory is of: the one whose tag it carries;
    /// with one account on, that one. An id no account claims (one held
    /// from before a second came on) is the first's, so nothing is lost.
    func owner(of id: ItemID) -> Member? {
        members.first { $0.ids.save(id) != nil } ?? members.first
    }

    /// A download's song as memory knows it, by its account's folder and
    /// the server's own id; nil for an account not open.
    func local(_ tag: OfflineDownloadTag) -> ItemID? {
        members.first { $0.folder == tag.account }.map { $0.ids.load(tag.trackID) }
    }

    /// Whether the song's account does not answer, while another may.
    func isSilent(_ id: ItemID) -> Bool {
        !silent.isEmpty && owner(of: id).map { silent.contains($0.folder) } == true
    }

    /// Jellyfin's public info, a Subsonic server's ping: the smallest
    /// question each answers.
    nonisolated static func answers(_ server: any MusicServer) async -> Bool {
        do {
            _ = try await server.currentCapabilities()
            return true
        } catch MusicServerError.unauthorized {
            // There, only no longer taking the session (a Subsonic
            // password changed): that is no network to wait for.
            return true
        } catch MusicServerError.notAllowed {
            return true
        } catch {
            return false
        }
    }

    // MARK: The queue

    /// `tracks` wanted for `reason`: on the phone already, they gain it;
    /// else they join the queue, or gain it there.
    func want(_ tracks: [Track], for reason: OfflineReason) {
        let quality = settings.downloadQuality
        var position: [ItemID: Int] = [:]
        for (at, item) in wanted.enumerated() { position[item.trackID] = at }
        for track in tracks {
            if manifest.has(track.id) {
                manifest.addReason(reason, to: track.id)
                continue
            }
            if let at = position[track.id] {
                wanted[at].reasons.insert(reason)
            } else {
                position[track.id] = wanted.count
                let estimate = KeepPolicy.estimatedBytes(of: track, quality: quality)
                wanted.append(OfflineWanted(trackID: track.id, reasons: [reason], quality: quality, estimate: estimate))
            }
        }
        // What the listener chose goes before what the keep would like.
        if reason.isChosen { wanted = OfflineQueue.ordered(wanted, isChosen: \.isChosen) }
    }

    /// `reason` taken from the songs still to come (all of them, or those
    /// in `ids`); a song left with no reason is not fetched.
    func dropWanted(_ reason: OfflineReason, from ids: Set<ItemID>?) {
        var dropped = Set<ItemID>()
        for at in wanted.indices {
            let id = wanted[at].trackID
            guard ids?.contains(id) ?? true, wanted[at].reasons.contains(reason) else { continue }
            wanted[at].reasons.remove(reason)
            if wanted[at].reasons.isEmpty { dropped.insert(id) }
        }
        guard !dropped.isEmpty else { return }
        wanted.removeAll { $0.reasons.isEmpty }
        cancelDownloads(dropped)
    }

    func cancelDownloads(_ ids: Set<ItemID>) {
        guard !ids.isEmpty, account != nil else { return }
        // The session knows a song by its account's folder and the
        // server's own id.
        var bare: [String: Set<ItemID>] = [:]
        for id in ids {
            if let member = owner(of: id), let own = member.ids.save(id) { bare[member.folder, default: []].insert(own) }
        }
        let tags = bare
        OfflineDownloader.shared.cancel { tags[$0.account]?.contains($0.trackID) == true }
        inFlight.subtract(ids)
        for id in ids { clearProgress(id) }
    }

    /// The keep is on and its songs can come now: not in Low Data Mode,
    /// where its requests may not go (`pump`).
    var keepCanRun: Bool {
        // Not while an account is silent either: the plan would let go of
        // its songs, the only ones of it that play, for ones that cannot come.
        settings.keepSongs && !isOffline && silent.isEmpty && waiting == nil && !isLowPower && !isConstrainedNetwork
    }

    /// The keep's downloads under way stop (Low Power Mode, Low Data
    /// Mode); what the listener chose goes on.
    func cancelKeepOnly() {
        cancelDownloads(Set(wanted.filter { !$0.isChosen }.map(\.trackID)).intersection(inFlight))
    }

    /// Songs a removed download left with no reason. The keep may want some
    /// of them: while it can run they go to it, and its plan, a moment
    /// later, lets go of those it does not want — rather than delete them
    /// and fetch them again (the kit's OFFLINE.md, "For the app"). Else they
    /// go, as do those the library no longer has: the plan would hold them
    /// as a load come back short, when the listener asked them gone.
    func release(_ files: [OfflineFile]) {
        guard !files.isEmpty else { return }
        guard keepCanRun else {
            deleteFiles(files)
            return
        }
        let hasLibrary = !library.tracks.isEmpty
        let gone = files.filter { hasLibrary && library.track(id: $0.trackID) == nil }
        deleteFiles(gone)
        for file in files where !gone.contains(file) {
            var kept = file
            kept.reasons = [.kept]
            manifest.add(kept)
        }
        scheduleKeep(after: 2)
    }

    func deleteFiles(_ files: [OfflineFile]) {
        guard !files.isEmpty, account != nil else { return }
        // Each from its own account's folder.
        for member in members {
            let folder = member.folder
            let names = files.filter { owner(of: $0.trackID)?.folder == folder }.map(\.fileName)
            guard !names.isEmpty else { continue }
            writer.async { OfflineDisk.removeFiles(names, of: folder) }
        }
    }

    /// What the session still fetches since before this launch, taken as
    /// ours, for any account open; what it fetches for no one is cancelled.
    func adopt(_ tags: [OfflineDownloadTag], account: String) {
        guard self.account == account else { return }
        let wantedIDs = Set(wanted.map(\.trackID))
        var stray = Set<OfflineDownloadTag>()
        for tag in tags {
            if let id = local(tag), wantedIDs.contains(id), !manifest.has(id) {
                inFlight.insert(id)
            } else {
                stray.insert(tag)
            }
        }
        let strays = stray
        if !strays.isEmpty { OfflineDownloader.shared.cancel { strays.contains($0) } }
        isAdopted = true
        pump()
    }

    /// In the queue's order: what the listener chose at once (up to
    /// `chosenWindow`), the keep's as its window has room. The keep's wait
    /// while it is off, in Low Power Mode or in Low Data Mode; a song that
    /// failed on the way waits its turn to be tried again.
    func pump() {
        guard isAdopted, downloadsAllowed, let server else { return }
        let chosenIDs = Set(wanted.lazy.filter(\.isChosen).map(\.trackID))
        var chosenRunning = inFlight.intersection(chosenIDs).count
        var keepRunning = inFlight.count - chosenRunning
        let keepMayRun = settings.keepSongs && !isLowPower && !isConstrainedNetwork
        let cellular = settings.downloadOverCellular
        #if os(Linux)
        // Apple's request waits for a network that costs nothing by itself
        // (allowsExpensiveNetworkAccess); Linux's has no such leave to ask.
        // On a metered connection without Download on a Metered Connection
        // nothing starts, chosen or kept, as `waiting` says.
        if isExpensiveNetwork && !cellular { return }
        #endif
        let now = Date()
        var nextRetry: Date?
        var notHome: URL?
        for item in wanted {
            // Each its own window. Not a break at a full one: a song can be
            // the keep's alone before chosen ones (its album removed while
            // the keep still wants it).
            if item.isChosen {
                guard chosenRunning < Self.chosenWindow else { continue }
            } else {
                guard keepMayRun, keepRunning < Self.window else { continue }
            }
            let id = item.trackID
            guard !inFlight.contains(id), !failed.contains(id), !manifest.has(id) else { continue }
            // Its account's: one whose server does not let this user
            // download is passed over, the others' go on.
            guard let member = owner(of: id), member.downloadsAllowed, let own = member.ids.save(id) else { continue }
            if let at = retryAt[id], at > now {
                nextRetry = min(nextRetry ?? at, at)
                continue
            }
            let tag = OfflineDownloadTag(account: member.folder, trackID: own, quality: item.quality)
            let url = server.downloadURL(for: song(id), quality: item.quality)
            // Its address carries the token: over plain http only while
            // this device is on the server's network (PlainHTTPGuard), as
            // every call to it. Not known at once, the song waits for the
            // answer below; it has not failed.
            guard PlainHTTPGuard.mayFetchNow(url) else {
                notHome = notHome ?? url
                continue
            }
            // Low Data Mode holds back the keep, not what was chosen.
            OfflineDownloader.shared.start(tag, from: url, overCellular: cellular, inLowDataMode: item.isChosen,
                                           expectedBytes: item.estimate, isChosen: item.isChosen)
            inFlight.insert(id)
            if item.isChosen { chosenRunning += 1 } else { keepRunning += 1 }
        }
        if let notHome {
            waitForHome(notHome)
        } else if let nextRetry {
            schedulePump(at: nextRetry)
        }
    }

    /// Asked off the main thread, as a lookup may wait: at home, the pump
    /// at once; away, again in a minute, as a refused call would be.
    /// ponytail: Apple's background session resumes a download begun at
    /// home by itself, wherever the device is then.
    private func waitForHome(_ url: URL) {
        pumpTask?.cancel()
        isAskingHome = true
        pumpTask = Task { [weak self] in
            let home = await PlainHTTPGuard.mayFetchWaiting(url)
            // Another wait took this one's place: the flag is its own.
            guard !Task.isCancelled else { return }
            self?.isAskingHome = false
            if !home { try? await Task.sleep(for: .seconds(60)) }
            guard !Task.isCancelled else { return }
            self?.pump()
        }
    }

    /// The song, for its download URL: a Subsonic server's depends on its
    /// file (`container`: one the phone cannot play is converted). From the
    /// library, else from the album, playlist or mix it was chosen with
    /// (before the library is in); else its id alone, all Jellyfin needs.
    func song(_ id: ItemID) -> Track {
        if let track = library.track(id: id) { return track }
        for collection in collections {
            if let track = collection.tracks.first(where: { $0.id == id }) { return track }
        }
        return Track(id: id, name: "")
    }

    func schedulePump(at date: Date) {
        pumpTask?.cancel()
        isAskingHome = false
        let wait = max(1, date.timeIntervalSinceNow)
        pumpTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.pump()
        }
    }

    // MARK: The session's news

    func handle(_ event: OfflineDownloadEvent) {
        guard isLoaded else {
            if case .progress = event { return }
            held.append(event)
            return
        }
        switch event {
        case let .progress(tag, written: written, expected: expected):
            guard let id = local(tag), inFlight.contains(id) else { return }
            // A song Jellyfin converts comes without a length: its estimate
            // (the rate it is asked for and a little over) stands in.
            let estimate = wanted.first(where: { $0.trackID == id })?.estimate ?? 0
            let total = expected > 0 ? expected : estimate
            guard total > 0 else { return }
            latestProgress[id] = min(0.99, Double(written) / Double(total))
            scheduleProgress()
        case let .finished(tag, fileName: fileName, bytes: bytes):
            downloadFinished(tag, fileName: fileName, bytes: bytes)
        case let .failed(tag, permanent: permanent):
            downloadFailed(tag, permanent: permanent)
        case let .refused(tag):
            // Downloads may be off for this user now: asked, and while they
            // are, the queue waits (`checkDownloadsAllowed`) rather than
            // trying each song in turn.
            downloadFailed(tag, permanent: false)
            if local(tag) != nil { checkDownloadsAllowed() }
        case let .cancelled(tag):
            guard let id = local(tag) else { return }
            inFlight.remove(id)
            clearProgress(id)
            // Still wanted (Download over Cellular changed, which cancels
            // every download to ask again): it starts again.
            pump()
        }
    }

    func downloadFinished(_ tag: OfflineDownloadTag, fileName: String, bytes: Int64) {
        guard let member = members.first(where: { $0.folder == tag.account }) else {
            // Another account's, come as it was switched from: its folder
            // stays, and its next opening takes the song or lets it go
            // (OfflineDisk.load). A folder a sign-out removed and this
            // download made again goes again.
            let other = tag.account
            writer.async { if !OfflineDisk.isKept(other) { OfflineDisk.removeAccount(other) } }
            return
        }
        let account = member.folder
        let id = member.ids.load(tag.trackID)
        inFlight.remove(id)
        clearProgress(id)
        failures[id] = nil
        retryAt[id] = nil
        var item: OfflineWanted?
        if let at = wanted.firstIndex(where: { $0.trackID == id }) { item = wanted.remove(at: at) }
        let old = manifest.file(id)
        guard item != nil || old != nil else {
            // No longer wanted (removed while it came).
            writer.async { OfflineDisk.removeFiles([fileName], of: account) }
            pump()
            return
        }
        // The newest save is the file, with the reasons of both (the kit's
        // `add`); the older one goes when its name differs, else it was
        // overwritten as this one came.
        manifest.add(OfflineFile(trackID: id, fileName: fileName, bytes: bytes, savedAt: Date(),
                                 quality: tag.quality, reasons: item?.reasons ?? []))
        if let old, old.fileName != fileName {
            let stale = old.fileName
            writer.async { OfflineDisk.removeFiles([stale], of: account) }
        }
        songsChanged()
        saveFinished()
        pump()
    }

    func downloadFailed(_ tag: OfflineDownloadTag, permanent: Bool) {
        guard let id = local(tag) else { return }
        inFlight.remove(id)
        clearProgress(id)
        if permanent {
            failed.insert(id)
            scheduleSave()
        } else if isOffline || isSilent(id) {
            // The server is away, not the song: tried again once it is back
            // (`connectivityChanged` clears the waits), not counted against it.
            retryAt[id] = Date().addingTimeInterval(60)
        } else {
            // A passing failure (5xx, a timeout, a full disk) is never given
            // up: it waits longer each time, and a launch tries it anew.
            let count = (failures[id] ?? 0) + 1
            failures[id] = count
            retryAt[id] = Date().addingTimeInterval(OfflineQueue.wait(afterFailures: count))
            checkServer()
        }
        pump()
    }

    func scheduleProgress() {
        guard progressTask == nil else { return }
        progressTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled else { return }
            self.progressTask = nil
            self.progress = self.latestProgress
            let now = Set(self.progress.keys)
            if self.fetching != now { self.fetching = now }
        }
    }

    func clearProgress(_ id: ItemID) {
        latestProgress[id] = nil
        if progress[id] != nil { progress[id] = nil }
        if fetching.contains(id) { fetching.remove(id) }
    }

    // MARK: The keep

    func scheduleKeep(after seconds: Double) {
        keepTask?.cancel()
        keepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self?.runKeep()
        }
    }

    func runKeep() async {
        guard let account else { return }
        guard settings.keepSongs else {
            dropKeep()
            return
        }
        // Only when its songs can come. Offline, on mobile data without
        // leave, in Low Power Mode or in Low Data Mode, the plan would let
        // songs go to make room for ones that cannot be fetched — and
        // offline the songs it let go of are the only ones that play. It
        // runs again when Wi-Fi or the server is back, and when Low Power
        // Mode or Low Data Mode ends.
        guard keepCanRun else { return }
        // The plan needs the library; it runs again once that has loaded.
        guard !library.tracks.isEmpty else { return }
        let tracks = library.tracks
        let events = history.history
        let current = manifest
        let limit = settings.keepLimitBytes
        let quality = settings.downloadQuality
        let shown = library.mergedInto
        let refused = failed
        let coming = wanted.reduce(Int64(0)) { $1.isChosen && !refused.contains($1.trackID) ? $0 + $1.estimate : $0 }
        let plan = await Task.detached(priority: .utility) {
            KeepPolicy.plan(tracks: tracks, history: events, manifest: current, limitBytes: limit,
                            quality: quality, now: Date(), shown: shown, refused: refused,
                            freeBytes: OfflineDisk.freeBytes(), comingBytes: coming)
        }.value
        guard self.account == account, settings.keepSongs else { return }
        applyKeep(plan)
    }

    /// The plan: what fell out of the keep goes first, then its songs are
    /// queued in its order, after what the listener chose.
    func applyKeep(_ plan: KeepPlan) {
        var changed = false
        if !plan.remove.isEmpty {
            deleteFiles(manifest.removeReason(.kept, from: plan.remove))
            changed = true
        }
        let planned = Set(plan.download)
        let leaving = Set(wanted.filter { $0.reasons.contains(.kept) && !planned.contains($0.trackID) }.map(\.trackID))
        if !leaving.isEmpty { dropWanted(.kept, from: leaving) }
        let tracks = plan.download.compactMap { library.track(id: $0) }
        if !tracks.isEmpty { want(tracks, for: .kept) }
        var rank: [ItemID: Int] = [:]
        for (at, id) in plan.download.enumerated() { rank[id] = at }
        wanted = OfflineQueue.ordered(wanted, isChosen: \.isChosen, rank: { rank[$0.trackID] })
        if changed { songsChanged() }
        scheduleSave()
        pump()
    }

    /// Keep Songs I Play off: what it alone held goes, and it fetches nothing more.
    func dropKeep() {
        let holds = !manifest.tracks(with: .kept).isEmpty
        let queued = wanted.contains { $0.reasons.contains(.kept) }
        guard holds || queued else { return }
        if holds { deleteFiles(manifest.removeReason(.kept)) }
        if queued { dropWanted(.kept, from: nil) }
        songsChanged()
        scheduleSave()
    }

    // MARK: Watching

    func observeSettings() {
        withObservationTracking {
            _ = settings.keepSongs
            _ = settings.keepLimitGB
            _ = settings.downloadQuality
            _ = settings.downloadOverCellular
        } onChange: { [weak self] in
            Task { @MainActor in self?.settingsChanged() }
        }
    }

    func settingsChanged() {
        observeSettings()
        let now = SeenSettings(settings)
        let before = seen
        seen = now
        if now.cellular != before.cellular, account != nil {
            // A download asks once whether it may use mobile data: every one
            // is cancelled, and starts again asking anew (`handle`, cancelled).
            let folders = Set(members.map(\.folder))
            OfflineDownloader.shared.cancel { folders.contains($0.account) }
            // With none under way no cancel comes back to start them: on
            // Linux, turned on while metered, what waited starts now.
            pump()
        }
        if now.keep != before.keep || now.limit != before.limit || now.quality != before.quality {
            scheduleKeep(after: now.keep ? 2 : 0)
        }
    }

    /// A play, a skip, a thumb: the keep is made again a minute after the
    /// last of them, not after each.
    func observeHistory() {
        withObservationTracking {
            _ = history.history
        } onChange: { [weak self] in
            Task { @MainActor in self?.historyChanged() }
        }
    }

    func historyChanged() {
        observeHistory()
        if settings.keepSongs { scheduleKeep(after: 60) }
    }

    /// The library from the server (play counts): the keep again. A load
    /// that failed: is the server there?
    func observeLibrary() {
        withObservationTracking {
            _ = library.lastLoaded
            _ = library.state
        } onChange: { [weak self] in
            Task { @MainActor in self?.libraryChanged() }
        }
    }

    func libraryChanged() {
        observeLibrary()
        if case .failed = library.state { checkServer() }
        if library.lastLoaded != seenLibraryLoad {
            seenLibraryLoad = library.lastLoaded
            if library.lastLoaded != nil { scheduleKeep(after: 15) }
        }
    }

    func stopProbe() {
        probeTask?.cancel()
        probeTask = nil
        probeCount += 1
    }

    /// Each account's answer, by its folder.
    func serverAnswered(_ answers: [String: Bool]) {
        let wasOffline = isOffline
        var now = silent
        for (folder, answered) in answers {
            if answered { now.remove(folder) } else { now.insert(folder) }
        }
        let changed = now != silent
        if changed { silent = now }
        let unreachable = members.allSatisfy { now.contains($0.folder) }
        if isServerUnreachable != unreachable { isServerUnreachable = unreachable }
        // One account of several gone silent or back changes which songs
        // play too: the player and the radio follow.
        if isOffline != wasOffline || changed { connectivityChanged() }
        // Not only when it comes back: plays read at a launch already online,
        // or left by a flush that stopped, go whenever it answers. Never
        // asked again on a flush's failure, so a server that answers but
        // refuses the reports (401) is not asked in a loop.
        if !isOffline { flushReports() }
        recheckTask?.cancel()
        recheckTask = nil
        guard !now.isEmpty else { return }
        // Asked again every 30 s while one does not answer: the server back
        // (a restart, the router) ends offline by itself.
        recheckTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            self?.recheckTask = nil
            self?.checkServer()
        }
    }

    func connectivityChanged() {
        if !isOffline {
            // Back: what waited for the server is tried again now, and what
            // was heard meanwhile is told to it.
            retryAt = [:]
            failures = [:]
            flushReports()
            checkDownloadsAllowed()
            pump()
            scheduleKeep(after: 5)
        }
        onConnectivityChange?()
    }

    // MARK: Reports

    /// The plays heard offline, in order: `played` (where the server counts
    /// the play, and its Last.fm scrobbles), then `stopped`. A play leaves
    /// the queue only once the server took it (`MusicServer.report`'s
    /// answer); at the first that does not arrive the flush stops, and the
    /// rest wait for the server's next answer (`serverAnswered`).
    /// Each part is marked sent, and saved, before it goes, and put back
    /// when it did not arrive: a flush cut short (the app ended, the
    /// account closed or signed out under it, `takeReports`) never sends a
    /// part twice, which would count the play twice and scrobble it twice.
    /// Only reports.json is written as it goes (`saveReportsNow`).
    /// ponytail: the one part on its way when the flush is cut short is
    /// sent at most once, so it is lost if that request did not arrive.
    func flushReports() {
        guard flushTask == nil, !reports.isEmpty, let server, !isOffline else { return }
        let account = self.account
        flushTask = Task { [weak self] in
            while true {
                // The first play of an account that answers: a silent
                // one's wait, and hold up none of the others'.
                guard let self, !Task.isCancelled, self.account == account, !self.isOffline,
                      let head = self.reports.firstIndex(where: { !self.isSilent($0.trackID) }) else { break }
                let play = self.reports[head]
                let session = play.playSessionID
                if let start = play.startPosition {
                    self.reports[head].startPosition = nil
                    self.saveReportsNow()
                    let sent = await server.report(.played, PlaybackReport(trackID: play.trackID, position: start,
                                                                           isPaused: false, playSessionID: session,
                                                                           began: play.began))
                    guard !Task.isCancelled, self.account == account else { break }
                    guard sent else {
                        if let at = self.reports.firstIndex(where: { $0.playSessionID == session }) {
                            self.reports[at].startPosition = start
                        }
                        self.saveReportsNow()
                        self.retryFlush()
                        break
                    }
                }
                // The stop can have come while the start went.
                guard let at = self.reports.firstIndex(where: { $0.playSessionID == session }) else { continue }
                let rest = self.reports.remove(at: at)
                self.saveReportsNow()
                guard let stop = rest.stopPosition else { continue }
                let sent = await server.report(.stopped, PlaybackReport(trackID: play.trackID, position: stop,
                                                                        isPaused: false, playSessionID: session,
                                                                        began: rest.began))
                guard !Task.isCancelled, self.account == account else { break }
                guard sent else {
                    self.reports.insert(rest, at: 0)
                    self.saveReportsNow()
                    self.retryFlush()
                    break
                }
            }
            // Cancelled, or another account's now: close() let go of it.
            guard let self, !Task.isCancelled, self.account == account else { return }
            self.flushTask = nil
        }
    }

    /// A report not taken (a restart, a timeout, 429) is asked again in a
    /// minute: an always-on desktop may not see the server answer anew
    /// for hours. Not through checkServer, whose probe would hold back the
    /// player's own question meanwhile.
    /// ponytail: a server that keeps refusing (401) is asked once a minute.
    func retryFlush() {
        flushRetryTask?.cancel()
        flushRetryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled else { return }
            self?.flushRetryTask = nil
            self?.flushReports()
        }
    }

    // MARK: Writing

    func scheduleSave(after seconds: Double = 1) {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// A song came: saved with those of the next five seconds, not each on
    /// its own, unless a save waits already. The app ended meanwhile loses
    /// none: a file the manifest does not know joins it by the queue's
    /// reasons (OfflineDisk.load), and the background's news is saved at
    /// once (`saveNowThenTellSystem`).
    func saveFinished() {
        guard saveTask == nil else { return }
        scheduleSave(after: 5)
    }

    /// The plays alone, in the writer's order with every other save: each
    /// account's to its own folder, under its server's own ids.
    func saveReportsNow() {
        guard account != nil, isLoaded else { return }
        for member in members {
            let folder = member.folder
            let ids = member.ids
            let reports = ids.tag == nil ? self.reports : self.reports.compactMap { play -> PendingPlay? in
                guard owner(of: play.trackID)?.folder == folder else { return nil }
                var mine = play
                mine.trackID = ids.save(play.trackID) ?? play.trackID
                return mine
            }
            let unread = member.unread.reports
            writer.async { OfflineDisk.saveReports(reports, keeping: unread, of: folder) }
        }
    }

}

// MARK: - The system's news

/// Told by the platform's watch (`watchSystem`): Low Power Mode, and the
/// network as it changes.
extension OfflineStore {
    func powerChanged(isLowPower low: Bool) {
        guard low != isLowPower else { return }
        isLowPower = low
        if low {
            // The keep waits; what the listener chose goes on.
            cancelKeepOnly()
        } else {
            scheduleKeep(after: 5)
            pump()
        }
    }

    func pathChanged(_ path: OfflinePathState) {
        let wasOffline = isOffline
        let hadNetwork = hasNetwork
        let wasWiFi = hasNetwork && !isMeteredNetwork
        let wasConstrained = isConstrainedNetwork
        if hasNetwork != path.isSatisfied { hasNetwork = path.isSatisfied }
        if isMeteredNetwork != path.isExpensive { isMeteredNetwork = path.isExpensive }
        isConstrainedNetwork = path.isConstrained
        // For the player, the radio and the library, Low Data Mode costs
        // data too, as NetworkCost has it.
        let expensive = path.isExpensive || path.isConstrained
        if isExpensiveNetwork != expensive {
            isExpensiveNetwork = expensive
            onNetworkCostChange?()
        }
        // Low Data Mode now: the keep waits, as in Low Power Mode. Its
        // requests may not go there, and would hold its window meanwhile.
        if path.isConstrained && !wasConstrained { cancelKeepOnly() }
        #if os(Linux)
        // Metered now, without leave: what is under way stops and waits in
        // the queue (`pump`); on Apple's systems the session holds its tasks
        // back by their requests' leave.
        if path.isExpensive && !settings.downloadOverCellular { cancelDownloads(inFlight) }
        #endif
        if path.isSatisfied {
            // Back after none: offline until the server has answered, as a
            // server at home is not there from the mobile network.
            if !hadNetwork && !isServerUnreachable {
                isServerUnreachable = true
                silent = Set(members.map(\.folder))
            }
            // A new network, or the same one changed: is the server on it?
            stopProbe()
            checkServer(after: hadNetwork ? 0 : 1)
        } else {
            stopProbe()
            recheckTask?.cancel()
            recheckTask = nil
        }
        if isOffline != wasOffline { connectivityChanged() }
        if path.isSatisfied && ((!path.isExpensive && !wasWiFi) || (wasConstrained && !path.isConstrained)) {
            // Wi-Fi again, or Low Data Mode over: the keep, and whatever
            // waited for it.
            scheduleKeep(after: 5)
            pump()
        }
    }
}

/// What the network's watch said (NWPathMonitor on Apple's systems, GLib's
/// network monitor on Linux), as values that cross to the main actor.
nonisolated struct OfflinePathState: Sendable {
    let isSatisfied: Bool
    /// The mobile network or a hotspot; on Linux a metered connection.
    let isExpensive: Bool
    /// Low Data Mode (Apple's `isConstrained`); never on Linux.
    var isConstrained = false
}

/// The plays of an account signing out, told to its server on the way out
/// when it answers (AppModel.signOut).
enum OfflineReports {
    static func send(_ plays: [PendingPlay], with server: any MusicServer) async {
        for play in plays {
            if let start = play.startPosition {
                await server.report(.played, PlaybackReport(trackID: play.trackID, position: start,
                                                            isPaused: false, playSessionID: play.playSessionID,
                                                            began: play.began))
            }
            if let stop = play.stopPosition {
                await server.report(.stopped, PlaybackReport(trackID: play.trackID, position: stop,
                                                             isPaused: false, playSessionID: play.playSessionID,
                                                             began: play.began))
            }
        }
    }
}
