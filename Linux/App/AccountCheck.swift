// A check of what keeps two accounts apart on one device (Jukebox/App/
// Accounts.swift), run without a server but for its last part, two
// accounts on at once against the test servers: dev/linux-errors.sh runs it after
// every build (JUKEBOX_CHECK=accounts), as the queue's. The migration of an
// install from before the list (its history and recent stations become its
// one account's, and a second run moves nothing), each account's history
// and stations read back after a switch, every saved account's songs kept
// when another opens, and a sign-out of one taking only its own files. Also
// what a station's session is told of thumbs and a network that comes back,
// as that needs an account's library, here from its cache, and that the
// mixes are made once from it.
//
// It runs in a folder of its own: XDG_DATA_HOME and XDG_CACHE_HOME are set
// to a fresh one before anything asks where to write, and the check stops
// if Foundation would still write elsewhere. The keyring is never asked
// (Accounts.restore is the kit's SavedAccounts, tested in JukeboxKit).

import CAdw
import CGlue
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import JukeboxKit

enum AccountCheck {
    static func run() -> Int32 {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("jukebox-account-check-\(UUID().uuidString)", isDirectory: true)
        setenv("XDG_DATA_HOME", root.appendingPathComponent("data").path, 1)
        setenv("XDG_CACHE_HOME", root.appendingPathComponent("cache").path, 1)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileManager.default
        guard files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.path.hasPrefix(root.path) == true,
              files.urls(for: .cachesDirectory, in: .userDomainMask).first?.path.hasPrefix(root.path) == true else {
            print("account check: Foundation does not follow XDG_DATA_HOME here; nothing was run")
            return 1
        }

        var failed: [String] = []
        var checks = 0
        func expect(_ ok: Bool, _ what: String) {
            checks += 1
            if !ok { failed.append(what) }
        }
        func account(_ server: String, _ user: String) -> ServerCredentials {
            ServerCredentials(kind: .jellyfin, serverURL: URL(string: "http://\(server).local:8096")!, serverID: server,
                              serverName: server, userID: user, userName: user, secret: .jellyfinToken("t"))
        }
        let home = account("home0123", "anna"), shared = account("shared45", "anna")
        // The stations are kept in the machine's own defaults
        // (AccountFiles): what the check writes there goes back as it was
        // after, as the queue's check does; the folders above do not move
        // UserDefaults. The settings are a suite of the check's own, so
        // the accounts opened here never take the machine's Last.fm name.
        let machineKeys = [Stats.key, "volumeIsCubic", "recentStations", AccountFiles.recentStationsKey(home),
                           AccountFiles.recentStationsKey(shared)]
        let machine = machineKeys.map { UserDefaults.standard.object(forKey: $0) }
        let suiteName = "jukebox-account-check-settings"
        defer {
            for (key, value) in zip(machineKeys, machine) {
                if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            }
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }
        UserDefaults.standard.set(false, forKey: Stats.key)
        let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Jukebox", isDirectory: true)
        let caches = files.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Jukebox", isDirectory: true)

        // The device as a build from before the list left it.
        let heard = PlayEvent(trackID: "song-1", date: Date(), listened: 200, duration: 200, outcome: .completed)
        var old = ListeningHistory()
        old.append(heard)
        try? old.save(to: support.appendingPathComponent("history.json"))
        try? files.createDirectory(at: caches.appendingPathComponent("similarity"), withIntermediateDirectories: true)
        let station = Station(seed: .personal, snapshot: .empty)
        UserDefaults.standard.set(try? JSONEncoder().encode([station]), forKey: "recentStations")

        AccountFiles.adoptLegacy(for: home)
        expect(ListeningHistory.load(from: AccountFiles.history(home)).events == [heard], "the history becomes the account's")
        expect(!files.fileExists(atPath: support.appendingPathComponent("history.json").path), "the old history is moved, not copied")
        expect(files.fileExists(atPath: AccountFiles.similarity(home).path), "Last.fm's answers become the account's")
        expect(UserDefaults.standard.data(forKey: "recentStations") == nil
               && UserDefaults.standard.data(forKey: AccountFiles.recentStationsKey(home)) != nil,
               "the recent stations become the account's")
        // Again, with a history the old build wrote since: it is not taken.
        try? ListeningHistory().save(to: support.appendingPathComponent("history.json"))
        AccountFiles.adoptLegacy(for: home)
        expect(ListeningHistory.load(from: AccountFiles.history(home)).events == [heard], "a second migration moves nothing")

        // Each account's history and stations, read back after a switch.
        let history = HistoryStore()
        // The history is read on its writer and comes back on the main
        // actor: GLib's loop is turned until it has (main.swift watches the
        // main queue before this check).
        func open(_ file: URL) {
            var done = false
            Task { @MainActor in
                await history.open(file)
                done = true
            }
            while !done {
                if g_main_context_iteration(nil, 0) == 0 { usleep(1_000) }
            }
        }
        open(AccountFiles.history(home))
        expect(history.history.events == [heard], "the history opens with its account")
        open(AccountFiles.history(shared))
        expect(history.history.events.isEmpty, "another account starts with its own, empty")
        history.record(PlayEvent(trackID: "song-2", date: Date(), listened: 10, duration: 200, outcome: .skipped))
        history.close()
        history.flush()
        open(AccountFiles.history(home))
        expect(history.history.events == [heard], "switched back, the first account's is as it was")
        open(AccountFiles.history(shared))
        expect(history.history.events.map(\.trackID) == ["song-2"], "a play written as its account was put away is kept")
        // A play recorded while the file is read comes after the file's.
        var during = false
        Task { @MainActor in
            let opening = Task { @MainActor in await history.open(AccountFiles.history(home)) }
            await Task.yield() // the open has begun and waits on its read
            history.record(PlayEvent(trackID: "song-3", date: Date(), listened: 200, duration: 200, outcome: .completed))
            _ = await opening.value
            during = true
        }
        while !during {
            if g_main_context_iteration(nil, 0) == 0 { usleep(1_000) }
        }
        expect(history.history.events.map(\.trackID) == ["song-1", "song-3"], "a play recorded while the history is read is kept")
        history.close()
        history.flush()

        let settings = AppSettings(defaults: UserDefaults(suiteName: suiteName) ?? .standard)
        // An engine that plays nothing, and nothing is played.
        setenv("JUKEBOX_AUDIO_SINK", "fakesink", 1)
        let player = AudioPlayer(settings: settings, history: history)
        let radio = RadioController(player: player, library: LibraryStore(), history: history, settings: settings)
        // The radio opens a server now (one account's, or several merged);
        // these are only opened, never asked.
        let identity = ClientIdentity(clientName: "Jukebox", clientVersion: "check", deviceName: "Account check",
                                      deviceID: "jukebox-account-check")
        func server(_ account: ServerCredentials) -> any MusicServer { MusicServers.open(account, identity: identity) }
        radio.open(server(home))
        expect(radio.recentStations.map { $0.id } == [station.id], "the account's recent stations")
        radio.open(server(shared))
        expect(radio.recentStations.isEmpty, "another account has none of them")
        radio.reset()
        radio.open(server(home))
        expect(radio.recentStations.count == 1, "a sign-out of another leaves them")

        // Songs on the device: one folder an account, each kept while
        // another opens; a sign-out of one takes its folder alone.
        for (who, file) in [(home, "song-1.mp3"), (shared, "song-9.mp3")] {
            let name = OfflinePaths.account(for: who)
            try? files.createDirectory(at: OfflinePaths.files(name), withIntermediateDirectories: true)
            _ = files.createFile(atPath: OfflinePaths.files(name).appendingPathComponent(file).path, contents: Data([1]))
        }
        let play = PendingPlay(trackID: "song-9", playSessionID: "p", startPosition: 0, stopPosition: 10)
        try? JSONEncoder().encode([play]).write(to: OfflinePaths.reports(OfflinePaths.account(for: shared)))
        _ = OfflineDisk.load(OfflinePaths.account(for: home))
        expect(OfflineDisk.hasSongs(OfflinePaths.account(for: shared)), "opening one account keeps another's songs")
        let offline = OfflineStore(settings: settings, library: LibraryStore(), history: history)
        expect(offline.hasSongs(of: shared), "an account not open has its songs, for a switch offline")
        expect(offline.forget(shared) == [play], "signed out of, an account's plays heard offline are handed over")
        offline.flush() // forget takes the folder away on the writer, after it returns
        expect(!files.fileExists(atPath: OfflinePaths.folder(OfflinePaths.account(for: shared)).path), "and its songs go")
        // (Its stray file, wanted by nothing, went at its own load, as before.)
        expect(files.fileExists(atPath: OfflinePaths.folder(OfflinePaths.account(for: home)).path), "the other's folder stays")

        expect((OfflineDisk.freeBytes() ?? 0) > 0, "the disk says what it has left, for the keep")

        // collections.json is written when the collections change, not at
        // every song that comes; the manifest is.
        let folder = OfflinePaths.account(for: home)
        let chosen = OfflineCollection(album: Album(id: "al-1", name: "Album"), tracks: [Track(id: "song-1", name: "Song")])
        var state = OfflineDisk.load(folder)
        state.collections = [chosen]
        let written = OfflineWritten()
        OfflineDisk.save(state, of: folder, written: written)
        expect(OfflineDisk.load(folder).collections == [chosen], "the collections are written, and read back")
        let list = OfflinePaths.collections(folder), manifest = OfflinePaths.manifest(folder)
        try? Data("untouched".utf8).write(to: list)
        try? files.removeItem(at: manifest)
        OfflineDisk.save(state, of: folder, written: written)
        expect((try? Data(contentsOf: list)) == Data("untouched".utf8) && files.fileExists(atPath: manifest.path),
               "a save that changes no collection leaves their file, and writes the manifest")
        try? files.removeItem(at: list)
        OfflineDisk.save(state, of: folder, written: written)
        expect(OfflineDisk.load(folder).collections == [chosen], "a collections file that is gone is written again")
        state.collections = []
        OfflineDisk.save(state, of: folder, written: written)
        expect(OfflineDisk.load(folder).collections.isEmpty, "and so is one that changed")

        // The library cache stays at a switch, goes at a sign-out.
        // In Application Support's Libraries now (LibraryStore.cacheFolder), not Caches.
        try? files.createDirectory(at: LibraryStore.cacheURL(for: shared).deletingLastPathComponent(), withIntermediateDirectories: true)
        _ = files.createFile(atPath: LibraryStore.cacheURL(for: shared).path, contents: Data([1]))
        // Last.fm's answers of the accounts on together: every set with it.
        let third = account("third678", "anna")
        let sets = [[home, shared], [shared, home], [home, third]].map { AccountFiles.similarity(set: $0) }
        for set in sets { try? files.createDirectory(at: set, withIntermediateDirectories: true) }
        AccountFiles.forget(shared)
        expect(sets.map { files.fileExists(atPath: $0.path) } == [false, false, true],
               "a sign-out of an account takes the Last.fm answers of every set it was in, and no other")
        expect(!files.fileExists(atPath: LibraryStore.cacheURL(for: shared).path), "a sign-out of an account takes its library cache")
        expect(files.fileExists(atPath: AccountFiles.history(shared).path), "and leaves its history, for a sign-in again")

        // Copy Diagnostic Info (Support.swift) says the kind of server and
        // never whose: no address, name, user or token.
        let secretive = ServerCredentials(kind: .jellyfin, serverURL: URL(string: "https://music.hidden.example:8920")!,
                                          serverID: "id-hidden", serverName: "Hidden Music", serverVersion: "10.11.0",
                                          userID: "uid-hidden", userName: "hidden-user", secret: .jellyfinToken("hidden-token"))
        let info = Support.diagnostics(version: "1.3", client: "Linux", account: secretive, enhanceRadio: true)
        expect(info.contains("Jellyfin 10.11.0") && info.contains("Enhance Radio: on"), "diagnostic info names the server's kind and Enhance Radio")
        expect(!info.lowercased().contains("hidden"), "diagnostic info holds no address, name, user or token")
        expect(!info.contains(ProcessInfo.processInfo.hostName), "nor the machine's name")
        expect(Support.contactURL("") == nil && Support.contactURL("a@b.example")?.scheme == "mailto", "no contact while empty; an address is a mailto")

        // Enhance Radio is on by default, yet asks nothing of
        // ListenBrainz, MusicBrainz or AcousticBrainz before it is answered.
        let fresh = UserDefaults(suiteName: "jukebox-account-check")!
        fresh.removePersistentDomain(forName: "jukebox-account-check")
        defer { fresh.removePersistentDomain(forName: "jukebox-account-check") }
        let unasked = AppSettings(defaults: fresh)
        expect(unasked.enhanceRadio && !unasked.radioChoiceMade && !unasked.enhancesRadio,
               "Enhance Radio waits for its answer")
        unasked.enhanceRadio = true
        expect(unasked.radioChoiceMade && unasked.enhancesRadio,
               "and once answered, it is on")

        hearts(expect)
        stationSession(settings, identity, expect)
        twoAccounts(root: root, expect)

        print("account check: \(checks - failed.count) of \(checks) passed")
        for what in failed { print("  failed: \(what)") }
        return failed.isEmpty ? 0 : 1
    }

    /// A heart and a star tapped again before the server answered, against
    /// a server that answers when told to (LibraryStore.choose).
    private static func hearts(_ expect: (Bool, String) -> Void) {
        let slow = SlowServer()
        let who = ServerCredentials(kind: .subsonic(flavour: .navidrome), serverURL: URL(string: "https://slow.local")!, serverID: "slow01",
                                    serverName: "Slow", userID: "anna", userName: "anna",
                                    secret: .subsonicToken(token: "t", salt: "s"))
        let identity = ClientIdentity(clientName: "Jukebox", clientVersion: "check", deviceName: "Account check", deviceID: "check")
        let server = MusicServers.open(who, identity: identity, transport: slow)
        let song = ItemRef.track("song-1")
        try? LibraryCache.save(CachedLibrary(savedAt: Date(), tracks: [Track(id: "song-1", name: "Song")], albums: [],
                                             artists: [], playlists: [], genres: []), to: LibraryStore.cacheURL(for: who))
        let library = LibraryStore()
        func turn(until done: () -> Bool) {
            let deadline = Date().addingTimeInterval(10)
            while !done(), Date() < deadline {
                if g_main_context_iteration(nil, 0) == 0 { usleep(1_000) }
            }
        }
        var isOpen = false
        Task { @MainActor in
            await library.open(server: server)
            isOpen = true
        }
        turn { isOpen && !library.tracks.isEmpty }

        /// `taps` one after another, the first answered only after the last
        /// came; `answers` in the order the server is asked.
        func tap<Choice: Sendable>(_ taps: [Choice], answers: [Bool],
                                   _ choose: @escaping @MainActor (Choice) async -> Bool) -> [String] {
            slow.reset(answers)
            var left = taps.count
            for tap in taps {
                Task { @MainActor in
                    _ = await choose(tap)
                    left -= 1
                }
                // Each is on its way before the next, as two taps are.
                let soon = Date().addingTimeInterval(0.05)
                turn { Date() > soon }
            }
            slow.go()
            turn { left == 0 }
            return slow.asked
        }
        func heart(_ taps: [Bool], answers: [Bool]) -> [String] {
            tap(taps, answers: answers) { await library.setFavorite($0, item: song) }
        }
        expect(heart([true, false], answers: [true, true]) == ["star", "unstar"] && !library.isFavorite(song),
               "a heart on and off again: asked in order, and off")
        expect(heart([true, false], answers: [true, false]) == ["star", "unstar"] && library.isFavorite(song),
               "and off refused: on, as the server has it")
        expect(heart([false, true], answers: [false, false]) == ["unstar", "star"] && library.isFavorite(song),
               "both refused: as it was")
        expect(heart([false, true, false], answers: [true, true]) == ["unstar", "unstar"] && !library.isFavorite(song),
               "three taps: the one in the middle is not sent")
        func rate(_ taps: [Int], answers: [Bool]) -> [String] {
            tap(taps, answers: answers) { await library.setRating($0, item: song) }
        }
        expect(rate([2, 4, 5], answers: [true, true]) == ["setRating 2", "setRating 5"] && library.rating(song) == 5,
               "stars the same: the last one stays")
        expect(rate([2, 4], answers: [true, false]).count == 2 && library.rating(song) == 2,
               "and the last refused: the stars the server took")
        library.reset()
    }

    /// Kept to the end: the engine's timer goes on for as long as the app.
    private static var stationPlayer: AudioPlayer?

    /// What the radio's session is told (RadioController), against a copy
    /// of it told by hand: the same seed and the same words give the same
    /// songs ahead, so one word more, or in another order, shows.
    private static func stationSession(_ settings: AppSettings, _ identity: ClientIdentity, _ expect: (Bool, String) -> Void) {
        // The songs' address: a port that takes the connection and never
        // answers, so the engine waits and no error moves the queue on.
        let port = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        defer { close(port) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = bind(port, $0, size)
                _ = listen(port, 64)
                _ = getsockname(port, $0, &size)
            }
        }
        let account = ServerCredentials(kind: .jellyfin, serverURL: URL(string: "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))")!,
                                        serverID: "silent", serverName: "silent", userID: "anna", userName: "anna",
                                        secret: .jellyfinToken("t"))

        func until(_ done: () -> Bool) {
            let deadline = Date().addingTimeInterval(20)
            while !done(), Date() < deadline {
                if g_main_context_iteration(nil, 0) == 0 { usleep(1_000) }
            }
        }

        // Ten artists of twelve songs, in three genres, read while the clock
        // ran an hour ahead.
        let genres = [["Rock"], ["Rock", "Indie"], ["Folk"]]
        let songs = (0..<120).map { k -> Track in
            let artist = ArtistRef(id: "a\(k / 12)", name: "Artist \(k / 12)")
            return Track(id: "s\(k)", name: "Song \(k)", albumID: "al\(k / 6)", albumName: "Album \(k / 6)", artists: [artist],
                         albumArtist: artist, genres: genres[(k / 12) % 3], year: 2000, trackNumber: k % 6 + 1, duration: 200)
        }
        let part = CachedLibrary(savedAt: Date().addingTimeInterval(3600), tracks: songs, albums: [], artists: [], playlists: [], genres: [])
        try? FileManager.default.createDirectory(at: LibraryStore.cacheURL(for: account).deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        _ = try? LibraryCache.save(part, to: LibraryStore.cacheURL(for: account))
        let server = MusicServers.open(account, identity: identity)
        let library = LibraryStore()
        Task { @MainActor in await library.open(server: server) }
        until { !library.tracks.isEmpty }
        settings.adventurousness = 0.35
        let history = HistoryStore()
        let mixes = MixStore()
        var made = false
        Task { @MainActor in
            await mixes.rebuild(library: library, history: history, settings: settings)
            made = true
        }
        until { made }
        expect(made && !mixes.isBuilding, "the mixes are made once, though the library's date lies ahead")
        let builtAt = mixes.builtAt
        made = false
        Task { @MainActor in
            await mixes.rebuildIfStale(library: library, history: history, settings: settings)
            made = true
        }
        until { made }
        expect(mixes.builtAt == builtAt, "nor again while it is the same library")
        mixes.reset() // ends a build still going round
        let player = AudioPlayer(settings: settings, history: history)
        let radio = RadioController(player: player, library: library, history: history, settings: settings)
        stationPlayer = player
        player.radio = radio
        player.library = library
        player.server = server
        defer {
            player.stop()
            radio.stop()
        }
        func ahead() -> [ItemID] { player.upNext.map(\.track.id) }

        // A station from a song, which opens it.
        radio.start(radio.station(for: .track("s0")))
        until { player.current != nil }
        guard var session = radio.session, let first = player.currentTrack, ahead().count == RadioController.ahead else {
            expect(false, "a station starts, with \(RadioController.ahead) ahead")
            return
        }
        expect(first.id == "s0", "a song's station opens with the song")

        // A thumbs up: what was queued goes back, then the thumb.
        session.returnUnplayed(ahead())
        session.record(.liked(first.id))
        var expected = session.next(RadioController.ahead).map(\.id)
        radio.like(first)
        expect(ahead() == expected, "a thumbs up is told once the songs ahead are back")

        // A thumbs down on the song playing: the thumb alone, though the
        // player moves on, and the song's own end is in the history.
        player.engineRuns(true)
        session.returnUnplayed(Array(expected.dropFirst()))
        session.record(.disliked(first.id))
        let next = expected[0]
        expected = session.next(RadioController.ahead).map(\.id)
        radio.dislike(first)
        expect(player.currentTrack?.id == next, "a thumbs down moves on")
        expect(ahead() == expected, "and is told alone, not as a skip too")
        expect(history.history.events.suffix(2).map(\.outcome) == [.skipped, .disliked], "the history has both")

        // The network came back: the station goes on, and does not open again.
        radio.start(radio.station(for: .track("s0")))
        until { player.currentTrack?.id == "s0" }
        let before = player.upNext.map(\.id)
        radio.connectivityChanged()
        until { player.upNext.map(\.id) != before }
        expect(ahead().count == RadioController.ahead && !ahead().contains("s0"),
               "back online, a song's station does not play the song again")

        // The dial let go while the first songs are chosen, or chosen again.
        radio.start(radio.station(for: .personal))
        settings.adventurousness = 0.9
        radio.adventurousnessChanged()
        until { player.context?.station?.seed == .personal }
        expect(radio.session?.settings.adventurousness == 0.9, "the dial moved as a station starts is its dial")
        let started = player.upNext.map(\.id)
        radio.connectivityChanged()
        settings.adventurousness = 0.1
        radio.adventurousnessChanged()
        until { player.upNext.map(\.id) != started }
        expect(radio.session?.settings.adventurousness == 0.1, "and as one goes on after the network came back")
    }

    /// Two accounts on at once, one library (docs/MULTI-SERVER.md step 4),
    /// through the app's own AppModel, against the test servers of
    /// dev/jellyfin-test-server.sh and dev/navidrome-test-server.sh (user
    /// test/test): JELLYFIN_URL and NAVIDROME_URL, else their ports here.
    /// Jellyfin and Navidrome, not two users of one Jellyfin: the same
    /// server twice cannot both be on. Both on are kept for the next
    /// launch; the library is both servers' songs, every id tagged; one
    /// turned off gives the ids back bare; and nothing written, on disk or
    /// in the defaults, holds a tagged id: what is kept is each account's
    /// own, bare (section 3). Skipped, and said, when a server does not
    /// answer, or a keyring would be asked: every file must land in the
    /// check's own folder.
    private static func twoAccounts(root: URL, _ expect: (Bool, String) -> Void) {
        let environment = ProcessInfo.processInfo.environment
        let jellyfinURL = environment["JELLYFIN_URL"] ?? "http://localhost:8096"
        let navidromeURL = environment["NAVIDROME_URL"] ?? "http://localhost:4533"
        guard jb_secret_available() == 0 else {
            print("account check: two accounts skipped, a keyring is there (DBUS_SESSION_BUS_ADDRESS=disabled: runs it)")
            return
        }
        // The main actor's work, with GLib's loop turned until it is done
        // (as `open` above), for two minutes at most: a first load of a
        // library takes a while.
        func wait<T>(_ body: @escaping @MainActor () async -> T) -> T? {
            var result: T?
            var done = false
            Task { @MainActor in
                result = await body()
                done = true
            }
            let deadline = Date().addingTimeInterval(120)
            while !done, Date() < deadline {
                if g_main_context_iteration(nil, 0) == 0 { usleep(1_000) }
            }
            return result
        }
        let identity = app.identity
        func signIn(_ typed: String) async -> ServerCredentials? {
            guard let found = try? await MusicServers.detect(typed, identity: identity) else { return nil }
            return try? await MusicServers.signIn(to: found, identity: identity).signIn(username: "test", password: "test")
        }
        guard let jellyfin = wait({ await signIn(jellyfinURL) }) ?? nil,
              let signedIn = wait({ await signIn(navidromeURL) }) ?? nil else {
            print("account check: two accounts skipped, no test servers at \(jellyfinURL) and \(navidromeURL)")
            return
        }
        // What the defaults held before: what the run adds or changes is
        // read for tags, then put back as it was, whatever happens (the
        // app's own model writes the machine's defaults).
        let defaultsBefore = UserDefaults.standard.dictionaryRepresentation()
        defer {
            let defaultsLast = UserDefaults.standard.dictionaryRepresentation()
            for (key, _) in defaultsLast where defaultsBefore[key] == nil { UserDefaults.standard.removeObject(forKey: key) }
            for (key, value) in defaultsBefore where defaultsLast[key].map({ "\($0)" }) != "\(value)" {
                UserDefaults.standard.set(value, forKey: key)
            }
        }

        _ = wait { await app.signIn(jellyfin) }
        // Its server asked what it can do (AppModel.refreshServer) before
        // the second comes: that answer, come after the merge, put the one
        // server back in its place.
        _ = wait { try? await Task.sleep(for: .seconds(3)) }
        _ = wait { await app.signIn(signedIn) }
        // As the list keeps it: with a folder name of its own, perhaps.
        let navidrome = app.accounts.saved.first { $0.isSameAccount(as: signedIn) } ?? signedIn
        expect(app.accounts.on.count == 2, "two accounts: both on")
        let kept = Accounts()
        _ = kept.restore()
        expect(kept.on.count == 2, "two accounts: both on are kept for the next launch")
        let tags = [AccountTag(jellyfin), AccountTag(navidrome)]
        // The caches first, the servers behind them (LibraryStore.open):
        // until both servers' songs are in, for a minute at most.
        func both() -> Bool {
            let held = Set((app.library.tracks.map(\.id) + app.library.copies.values.joined()).compactMap { AccountTag.split($0)?.tag })
            return tags.allSatisfy(held.contains)
        }
        let loading = Date().addingTimeInterval(60)
        while !both(), Date() < loading {
            if g_main_context_iteration(nil, 0) == 0 { usleep(1_000) }
        }
        let merged = app.library.tracks
        expect(!merged.isEmpty && merged.allSatisfy { AccountTag.split($0.id) != nil },
               "two accounts: the library is merged, every id tagged")
        // The test servers hold the same songs: one shows, Jellyfin's (the
        // first on), and Navidrome's is its copy.
        let ids = merged.map(\.id) + app.library.copies.values.joined()
        let first = tags.map { tag in ids.first { AccountTag.split($0)?.tag == tag } }
        expect(first.allSatisfy { $0 != nil }, "two accounts: both servers' songs are in it")

        // A song on both: its menu's last line names both servers.
        let shared = app.library.copies.keys.first
        expect(shared.map { app.library.accountNames(of: $0).count } == 2,
               "two accounts: a song on both servers is said to be on both")

        // GLib's loop turned until `done`, for `seconds` at most.
        func until(_ seconds: Double, _ done: () -> Bool) {
            let deadline = Date().addingTimeInterval(seconds)
            while !done(), Date() < deadline {
                if g_main_context_iteration(nil, 0) == 0 { usleep(1_000) }
            }
        }
        let jellyfinPort = jellyfin.serverURL.port, navidromePort = navidrome.serverURL.port
        // Which copy plays (section 4): both answer and both are at home,
        // so the first in order, Jellyfin's; with Jellyfin silent,
        // Navidrome's, and the song still plays. A TV is handed Jellyfin's
        // song alone while the next would come from Navidrome: a mixed
        // queue goes one song at a time (section 6).
        let songs = Array(app.library.copies.keys.lazy.compactMap { app.library.track(id: $0) }.prefix(2))
        if songs.count == 2 {
            func port(_ track: Track) -> Int? {
                app.player.address(of: QueueEntry(track: track), playSessionID: "check")?.port
            }
            expect(port(songs[0]) == jellyfinPort, "copies: the first account's copy plays")
            let remote = CaptureRemote()
            app.player.play(songs, context: QueueContext(.songs, title: "Check"), paused: true)
            app.player.play(on: remote)
            until(10) { remote.loaded.count == 2 }
            expect(remote.loaded.map { $0.stream.url.port } == [jellyfinPort, jellyfinPort],
                   "play on: one server's songs go together, each from its server")
            app.offline.presumeSilent(songs[0].id)
            expect(app.offline.isNotAnswering(jellyfin) && !app.offline.isNotAnswering(navidrome),
                   "copies: a silent account says it is not answering")
            expect(port(songs[1]) == navidromePort && app.offline.canPlay(songs[1].id),
                   "copies: with the first silent, the other's copy plays")
            remote.loaded = []
            app.player.remoteLoad(from: 0, at: 0, play: false)
            until(10) { !remote.loaded.isEmpty }
            expect(remote.loaded.map { $0.stream.url.port } == [jellyfinPort],
                   "play on: a queue of two servers goes one song at a time")
            app.player.endRemote()
            app.player.stop()
            app.offline.checkServer()
            until(20) { !app.offline.isNotAnswering(jellyfin) }
            expect(!app.offline.isNotAnswering(jellyfin), "copies: answering again, it is heard")

            // A server's own player (section 6): Navidrome's jukebox is
            // handed Navidrome's copies, by Navidrome's own ids, and the
            // play is reported to Navidrome. A song Navidrome lacks is
            // passed over, and said.
            let navidromeIDs = AccountIDs(tags[1])
            let fake = tags[0].wrap("not-on-navidrome")
            let lacking = songs[0].retagged { $0 == songs[0].id ? fake : $0 }
            let jukebox = CaptureRemote(PlayOnDevice(id: "check-jukebox", name: "Jukebox", kind: .subsonicJukebox,
                                                     address: "", ids: navidromeIDs))
            app.player.play([lacking, songs[1]], context: QueueContext(.songs, title: "Check"), paused: true)
            app.player.play(on: jukebox)
            until(10) { !jukebox.loaded.isEmpty }
            let sent = jukebox.loaded.map(jukebox.device.serverID)
            expect(sent.count == 1 && tags[1].wrap(sent[0]) == app.player.playing?.reportID
                   && app.library.copyIDs(of: songs[1].id).contains(tags[1].wrap(sent[0])),
                   "play on, a server's own player: its own copy, by its own id, reported to it")
            expect(app.player.currentIndex == 1 && app.player.errorMessage?.contains("isn’t on") == true,
                   "play on, a server's own player: a song its server lacks is passed over, and said")
            app.player.endRemote()
            app.player.stop()
        }

        // Dragged first, Navidrome's copy is the one shown; and back.
        func shownTag() -> AccountTag? { app.library.copies.keys.first.flatMap { AccountTag.split($0)?.tag } }
        _ = wait { await app.moveAccount(navidrome, to: 0) }
        until(60) { both() && shownTag() == tags[1] }
        expect(app.accounts.on.first?.isSameAccount(as: navidrome) == true && shownTag() == tags[1],
               "order: dragged first, its copies are shown")
        _ = wait { await app.moveAccount(jellyfin, to: 0) }
        until(60) { both() && shownTag() == tags[0] }
        expect(shownTag() == tags[0], "order: and back")

        // Handoff of a mixed queue (section 6): kept whole on Jellyfin, its
        // own song bare and Navidrome's tagged, and read back as saved.
        if let server = app.server as? MergedServer, let j = first[0], let n = first[1] {
            let state = PlayState(deviceID: "account-check", deviceName: "Account check", isPlaying: false,
                                  queue: [j, n], index: 1, position: 12)
            let back = wait { () async -> PlayState? in
                try? await server.savePlayState(state)
                return try? await server.playState()
            } ?? nil
            let kept = wait { try? await server.members[0].playState() } ?? nil
            expect(back?.trackIDs == [j, n] && back?.index == 1, "handoff: a mixed queue comes back whole")
            expect(kept?.trackIDs == [tags[0].unwrap(j) ?? "", n], "handoff: Jellyfin keeps it, its own song bare")
        }

        // Being controlled (section 6): Jellyfin lists this device to
        // another of its clients, whose Play of Jellyfin's own id plays
        // here, tagged.
        let phoneIdentity = ClientIdentity(clientName: "Jukebox", clientVersion: "check", deviceName: "Account check phone",
                                           deviceID: "jukebox-account-check-phone")
        let phone = wait { () async -> JellyfinServer? in
            guard let found = try? await MusicServers.detect(jellyfinURL, identity: phoneIdentity),
                  let signed = try? await MusicServers.signIn(to: found, identity: phoneIdentity)
                    .signIn(username: "test", password: "test") else { return nil }
            return MusicServers.open(signed, identity: phoneIdentity) as? JellyfinServer
        } ?? nil
        if let phone, let j = first[0], let bare = tags[0].unwrap(j) {
            let session = wait { () async -> RemoteSession? in
                for _ in 0..<50 {
                    if let found = try? await phone.client.remoteSessions().first(where: { $0.deviceID == identity.deviceID }) {
                        return found
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                }
                return nil
            } ?? nil
            expect(session != nil, "being controlled: Jellyfin lists this device with two accounts on")
            if let session {
                _ = wait { try? await phone.client.play([bare], startIndex: 0, at: 0, onSession: session.id) }
                until(10) { app.player.currentTrack?.id == j }
                expect(app.player.currentTrack?.id == j, "being controlled: a Play of Jellyfin's own id plays here, tagged")
            }
            app.player.stop()
            _ = wait { await phone.signOut() }
        } else {
            expect(false, "being controlled: a second Jellyfin client signs in")
        }

        // A play, a Don't Count mark and a station on each server's song
        // while merged: each goes to its own account's files, bare.
        if let id = first[0] {
            app.radio.start(.track(id))
            // Its first songs are chosen off the main actor, then it is kept.
            let choosing = Date().addingTimeInterval(30)
            while app.radio.recentStations.isEmpty, Date() < choosing {
                if g_main_context_iteration(nil, 0) == 0 { usleep(1_000) }
            }
        }
        for id in first.compactMap({ $0 }) {
            app.history.record(PlayEvent(trackID: id, date: Date(), listened: 200, duration: 200, outcome: .completed))
            app.player.notCounted.set(.song, id: id, name: "Check", counted: false)
        }
        // On Your Hemony added up (section 6): each account's source named,
        // this device's plays of both counted.
        let week = wait {
            await YourYearLoader.load(period: .week, server: app.server, history: app.history.history, library: app.library)
        }
        expect(week?.sources.map(\.name) == [ServerWords.name(of: jellyfin), ServerWords.name(of: navidrome)]
               && (week?.plays ?? 0) >= 2, "On Your Hemony: both accounts added up, each one's source named")

        let problem = wait { await app.setAccount(navidrome, on: false) }
        expect(problem == .some(nil), "two accounts: one turns off")
        let alone = app.library.tracks
        expect(app.accounts.on.count == 1 && !alone.isEmpty && alone.allSatisfy { AccountTag.split($0.id) == nil },
               "two accounts: one off, the ids are bare again")
        for task in AccountStores(app: app).flush(quitting: false) { _ = wait { await task.value } }
        app.history.flush()
        if let heard = first[1].flatMap({ AccountTag.split($0)?.bare }) {
            expect(ListeningHistory.load(from: AccountFiles.history(navidrome)).events.map(\.trackID).contains(heard),
                   "two accounts: a play while merged is in its own account's history, bare")
        }

        expect(UserDefaults.standard.data(forKey: AccountFiles.recentStationsKey(jellyfin)) != nil,
               "two accounts: a station started while merged is in its own account's recent stations")

        // Nothing written holds a tag: every file in the check's folder,
        // every default added or changed.
        let needles = tags.map { "\($0):" }
        var tagged: [String] = []
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        while let file = files?.nextObject() as? URL {
            guard let data = try? Data(contentsOf: file) else { continue }
            let text = String(decoding: data, as: UTF8.self)
            if needles.contains(where: text.contains) { tagged.append(file.lastPathComponent) }
        }
        let defaultsAfter = UserDefaults.standard.dictionaryRepresentation()
        for (key, value) in defaultsAfter {
            let before = defaultsBefore[key]
            let text = (value as? Data).map { String(decoding: $0, as: UTF8.self) } ?? "\(value)"
            if before.map({ "\($0)" }) != "\(value)", needles.contains(where: text.contains) { tagged.append("defaults: \(key)") }
        }
        expect(tagged.isEmpty, "two accounts: nothing written holds a tagged id (\(tagged.joined(separator: ", ")))")

        // Signed out of both, so no check session stays on the servers.
        _ = wait { await app.signOut(navidrome) }
        _ = wait { await app.signOut() }
    }
}

/// A TV that keeps what it is handed: the addresses Play On gives.
private final class CaptureRemote: RemotePlayer {
    let device: PlayOnDevice
    init(_ device: PlayOnDevice = PlayOnDevice(id: "check", name: "Check", kind: .upnp, address: "")) {
        self.device = device
    }
    var loaded: [RemoteEntry] = []
    var reportsItself: Bool { false }
    var capacity: Int { 100 }
    func load(_ entries: [RemoteEntry], at position: TimeInterval, play: Bool) async throws { loaded = entries }
    func append(_ entries: [RemoteEntry]) async throws { loaded += entries }
    func resume() async throws {}
    func pause() async throws {}
    func seek(to position: TimeInterval) async throws {}
    func setVolume(_ level: Double) async throws {}
    func stop() async {}
    func status() async throws -> RemoteStatus { RemoteStatus() }
}

/// A Subsonic server that holds each heart and star until told to answer,
/// and knows no other call.
private final class SlowServer: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [Bool] = []
    private var calls: [String] = []
    private var isHeld = true

    /// What was asked, in order: "star", "setRating 4".
    var asked: [String] { lock.withLock { calls } }

    func reset(_ answers: [Bool]) {
        lock.withLock {
            self.answers = answers
            calls = []
            isHeld = true
        }
    }

    func go() { lock.withLock { isHeld = false } }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        guard let url = request.url else { throw URLError(.badURL) }
        let name = url.deletingPathExtension().lastPathComponent
        var isTaken = false
        if ["star", "unstar", "setRating"].contains(name) {
            let stars = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "rating" }?.value
            isTaken = lock.withLock {
                calls.append(name + (stars.map { " " + $0 } ?? ""))
                return answers.isEmpty ? false : answers.removeFirst()
            }
            while lock.withLock({ isHeld }) { try await Task.sleep(for: .milliseconds(5)) }
        }
        let body = isTaken ? #"{"subsonic-response":{"status":"ok","version":"1.16.1"}}"#
            : #"{"subsonic-response":{"status":"failed","version":"1.16.1","error":{"code":0,"message":"no"}}}"#
        return HTTPResponse(status: 200, body: Data(body.utf8), url: url)
    }
}
