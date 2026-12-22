// The radio in the app: one RadioSession (JukeboxKit) for the station that
// plays, fed into the player fifteen tracks ahead. A station starts within a
// moment from the library alone; the server's mix (Jellyfin's Instant Mix, a
// Subsonic server's similar songs), an artist's top songs where the server
// has them (Subsonic's getTopSongs) and, with a key, Last.fm's similar
// tracks join it as they arrive. Feedback — a skip, a
// thumbs up or down, a track heard to the end — goes to the session, and
// after a skip or a thumbs the tracks ahead are chosen again.
//
// The radio is the app's centre, so it is built to feel instant: the first
// four tracks come from the library in memory, chosen off the main actor,
// and the first one plays before the network has been asked anything. What
// the server and Last.fm add changes only the tracks not yet loaded.
//
// A station's page (StationDetailView) shows what the station would play
// before it plays, rather than a tap starting it at once. `preview`
// chooses those songs
// as `begin` chooses a station's first, and keeps the session that chose
// them; `start(_:preview:from:)` plays that very session, so Play plays the
// list the page shows, song for song.
//
// Offline — no network, or a server that does not answer (OfflineStore) —
// the radio chooses from the songs on the phone alone, as only those can
// play (docs/OFFLINE.md: offline, the app plays only what is on the phone,
// the radio too). A station
// on the air when the network goes is chosen again from them at once, and
// from the whole library when it comes back; the server's mix and Last.fm
// are not asked while offline.

import Foundation
import JukeboxKit
import Observation

@Observable
final class RadioController {
    /// The station playing, if one is.
    private(set) var station: Station?
    /// Starting: the first tracks are being chosen.
    private(set) var isStarting = false
    /// The graph from the library and Last.fm, as far as it is known.
    private(set) var graph = SimilarityGraph() {
        didSet { previewInputs += 1 }
    }
    /// Liked and disliked in this session, for the thumbs' state.
    private(set) var liked: Set<ItemID> = []
    private(set) var disliked: Set<ItemID> = []
    /// Stations started, newest first, each once, at most 20; kept in
    /// UserDefaults by account ("recentStations.<account>", JSON,
    /// AccountFiles), so they are there after a relaunch and a switch back.
    private(set) var recentStations: [Station] = []
    /// Moves whenever what a station's preview is chosen from changes (the
    /// library's snapshot, the graph): a station's page then asks for its
    /// list again, and gets the one it shows unless the songs to choose
    /// from changed (`shownPages`). Play on a list chosen before it moved
    /// plays it all the same, with a session made then for what follows.
    /// Moved, no kept preview plays any more (`keptPreview` asks for the
    /// same number): they go, and the libraries they hold with them.
    private(set) var previewInputs = 0 {
        didSet { previews = [:] }
    }
    /// What the listener plays at this hour, for Your Station's card (and
    /// CarPlay's first row, and Linux's): "Weekday mornings: Jazz and Folk".
    /// Nil until the history shows a pattern for now (TasteProfile.timeFact):
    /// the card then says what it said before. `refreshYourStationFact`
    /// works it out again.
    private(set) var yourStationFact: TimeFact?
    /// Why the radio's source (ListenBrainz) says nothing now
    /// (`SimilarityService.trouble`), for the quiet line by Enhance Radio in
    /// Settings › Radio (Preferences › Radio on Linux) and on a station's
    /// page; nil while it answers, and when it is off. Before, a source out
    /// of reach left the radio on the library alone without a word.
    private(set) var sourceTrouble: SourceTrouble?
    /// How the library's songs sound, from AcousticBrainz (`SoundService`),
    /// as far as it is known: a station scores by it beside loudness
    /// (docs/RADIO.md, "How it sounds").
    private(set) var sound: [ItemID: SoundProfile] = [:] {
        didSet { previewInputs += 1 }
    }

    var server: (any MusicServer)?
    /// Set by AppModel: offline, what the radio may choose from.
    @ObservationIgnored weak var offline: OfflineStore?

    private let player: AudioPlayer
    private let library: LibraryStore
    private let history: HistoryStore
    private let settings: AppSettings

    /// Read by Linux's AccountCheck, which follows a copy beside it.
    @ObservationIgnored private(set) var session: RadioSession?
    @ObservationIgnored private var service: SimilarityService?
    /// The account's: where its recent stations are kept, and what Last.fm
    /// said of its library (its answers name the library's songs by id).
    /// One an account on, with how memory keeps its ids: with several on
    /// the lists are read as one, and each station written back to the
    /// account its seed's songs are on, a station by name to every one
    /// (docs/MULTI-SERVER.md, "Identity").
    @ObservationIgnored private var recentStationKeys: [(key: String, ids: AccountIDs)] = []
    /// Kept stations this build cannot read (a seed a newer build has),
    /// by key, written back after the others (StoredList).
    @ObservationIgnored private var unknownRecentStations: [String: [Data]] = [:]
    @ObservationIgnored private var similarityDirectory: URL?
    /// Bumped by every start and stop: work for an older station, still
    /// arriving, is dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var sourceTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var graphTask: Task<Void, Never>?
    @ObservationIgnored private var enrichTask: Task<Void, Never>?
    /// Asks Last.fm again once it has rested (`SimilarityService.retryAt`).
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var soundService: SoundService?
    /// Whether the network costs nothing now (Wi-Fi, Ethernet; not the
    /// mobile network, a hotspot or Low Data Mode). Set by AppModel on the
    /// iPhone and the iPad: AcousticBrainz's lookups, some 30 MB for a
    /// library of 4 000 songs, wait for such a network there.
    @ObservationIgnored var networkIsFree: () -> Bool = { true }
    @ObservationIgnored private var soundTask: Task<Void, Never>?
    /// The songs (`songsKey`) a round of AcousticBrainz last found nothing
    /// more to ask for.
    @ObservationIgnored private var soundDone: [Int]?
    @ObservationIgnored private var snapshotTask: Task<Void, Never>?
    @ObservationIgnored private var dialTask: Task<Void, Never>?
    @ObservationIgnored private var factTask: Task<Void, Never>?
    @ObservationIgnored private var isWatchingLibrary = false
    /// Set while the radio itself starts a station's songs: the end of the
    /// song before is no skip that chooses them again.
    @ObservationIgnored private var isHandlingFeedback = false
    /// The song a thumbs down skips, while the player moves on: the thumb
    /// says it all, and its end is no skip or listen beside it. Kept with
    /// the thumb's event while the skip waits for the next song's address.
    @ObservationIgnored private var thumbedDown: (track: ItemID, event: PlayEvent?)?
    /// The station was started from its page and still plays the songs the
    /// page showed: what the server's mix and Last.fm add then shapes the songs
    /// after those, not those. The listener's own skip, thumbs or dial
    /// chooses them again, as the page's footer says it will.
    @ObservationIgnored private var keepsShownPicks = false
    /// The stations' pages' previews, by station and draw ("<id> <seed>"),
    /// each with the session that chose it. A few, not one: each tab keeps
    /// its own stack, and a page under another tab's must still play what
    /// it shows, also when it is the same station's (Your Station's page on
    /// Home and on Radio): by station alone, the page chosen last took the
    /// other's place, and Play there started the station afresh.
    @ObservationIgnored private var previews: [String: KeptPreview] = [:]
    /// The newest preview asked for, by the same key: an older one that
    /// arrives after it is not kept, as it is not what the page shows.
    @ObservationIgnored private var latestPreview: [String: Int] = [:]
    @ObservationIgnored private var previewCount = 0
    /// The draw New Picks made for a station, by station id, while the app
    /// runs (`pageSeed(for:)`).
    @ObservationIgnored private var pageSeeds: [String: UInt64] = [:]
    /// The list each station's page shows, by station id, with what it was
    /// chosen from: asked again, `preview` gives it back as it was. Before,
    /// Discovery's list changed with every song clicked: the page chose
    /// again whenever `previewInputs` moved (a round of AcousticBrainz,
    /// Last.fm's graph, the play counts half a minute after a song), and
    /// then without the song just clicked and what was heard lately, so
    /// Discovery, new songs only, showed a wholly other list. Only New
    /// Picks (another seed), the dial, or other songs to choose from (the
    /// library's own, or offline the phone's) choose again.
    @ObservationIgnored private var shownPages: [String: ShownPage] = [:]
    /// The library's songs that are on the phone, as a snapshot, with what
    /// it was made from: made again only when one of those moved.
    @ObservationIgnored private var onPhone: OnPhoneSnapshot?
    /// The library as the radio reads it, with Last.fm's tags as genres
    /// (SimilarityService.radioSnapshot), and the snapshot it was made from:
    /// "Tags are the radio's weakest link" (docs/RADIO.md, "Last.fm's tags").
    @ObservationIgnored private var tagged: (source: LibrarySnapshot, radio: LibrarySnapshot)?
    /// The listener's Last.fm plays of library songs, for the clock, when
    /// Settings has their Last.fm name (SimilarityService.scrobbles).
    @ObservationIgnored private var scrobbles = ListeningHistory()

    /// What the radio chooses from online: the library with its tags, once
    /// they are made for the library as it is now; else the library itself.
    private var radioSnapshot: LibrarySnapshot {
        let snapshot = library.snapshot
        // The same index with other play counts (LibrarySnapshot.withTracks):
        // the tags made for it, on the tracks as they are now.
        if let tagged, tagged.source.isSameSnapshot(as: snapshot) {
            return LibrarySnapshot(tracks: snapshot.tracks, sharingIndexOf: tagged.radio)
        }
        return snapshot
    }

    private struct OnPhoneSnapshot {
        let revision: Int
        let count: Int
        let loaded: Date?
        let snapshot: LibrarySnapshot
    }

    init(player: AudioPlayer, library: LibraryStore, history: HistoryStore, settings: AppSettings) {
        self.player = player
        self.library = library
        self.history = history
        self.settings = settings
    }

    /// Signed in, or switched to: the account's recent stations, and its
    /// own Last.fm answers for the graph `prepare` makes.
    func open(_ server: any MusicServer) {
        close()
        let accounts = server.accountIDs
        let first = accounts[0].server.credentials
        // Its Last.fm name, before makeService reads it: the first account
        // on's, with several.
        settings.account = first
        recentStationKeys = accounts.map { (AccountFiles.recentStationsKey($0.server.credentials), $0.ids) }
        // Last.fm's song answers name ids: a set of accounts has its own
        // folder (a cache, asked again).
        similarityDirectory = accounts.count == 1 ? AccountFiles.similarity(first)
            : AccountFiles.similarity(set: accounts.map(\.server.credentials))
        var stations: [Station] = []
        for (key, ids) in recentStationKeys {
            let kept = Self.loadRecentStations(key)
            unknownRecentStations[key] = kept.unknown
            // ponytail: one account's list after the other's, not by date
            // (a Station keeps none); add a date to Station if the order shows.
            for station in kept.stations.map({ $0.retagged(ids.load) }) where !stations.contains(where: { $0.id == station.id }) {
                stations.append(station)
            }
        }
        recentStations = Array(stations.prefix(Self.recentStationLimit))
    }

    /// After sign-in: the graph from the library, then Last.fm in the
    /// background when there is a key.
    func prepare() {
        if service == nil { service = makeService() }
        rebuildGraph()
        lookUpSound()
        watchLibrary()
        refreshYourStationFact()
        dropGoneStations()
    }

    /// Your Station's fact for now, from the library and this device's
    /// history, off the main actor (a TasteProfile: some 30 ms on 20 000
    /// tracks). At sign-in and when the library changes; a screen showing
    /// the card calls it as it appears, as the hour moves on.
    func refreshYourStationFact() {
        let snapshot = radioSnapshot
        let events = history.history
        let scrobbles = self.scrobbles
        factTask?.cancel()
        factTask = Task { [weak self] in
            let fact = await Task.detached(priority: .utility) {
                TasteProfile(snapshot: snapshot, history: events, scrobbles: scrobbles, now: Date()).timeFact
            }.value
            guard !Task.isCancelled, let self else { return }
            if self.yourStationFact != fact { self.yourStationFact = fact }
        }
    }

    func start(_ seed: StationSeed) {
        start(station(for: seed))
    }

    func start(_ station: Station) {
        // "Start Radio" on the song that plays (Now Playing's "…", the mini
        // player, a track's menu, Search): the song goes on where it is, as
        // the station's first, rather than start again from 0:00 with the
        // part already heard written down as a skip of it.
        if case let .track(id) = station.seed, player.currentTrack?.id == id {
            begin(station, excluding: id, continuing: true)
        } else {
            begin(station, excluding: nil, continuing: false)
        }
    }

    /// A station that was on the air on another device, taken over with
    /// its queue (HandoffStore): the song that plays goes on where it is,
    /// and the station chooses what comes after it, as it would have there.
    /// A long playlist's comes with some of its songs (PlayState.carried):
    /// this device's own of it, when it has one, holds them all.
    func continueStation(_ station: Station) {
        let station = PlayState.whole(station, kept: recentStations.first { $0.id == station.id })
        begin(station, excluding: player.currentTrack?.id, continuing: true, joining: true)
    }

    /// Music's Autoplay, from the player when an album or a playlist ends:
    /// a station from its last track that does not play that track again.
    /// That track is still the player's current one, but it has ended: the
    /// station starts after it, never continues it.
    func autoplay(after track: Track) {
        Stats.track(.stationStarted, ["seed": "track", "from": "autoplay"])
        begin(station(for: .track(track.id)), excluding: track.id, continuing: false)
    }

    /// Accounts turned on or off while a station played (AccountStores
    /// .reopen): the same station, its seed retagged, chooses what comes
    /// after the song playing from the library now on; that song goes on.
    func resume(_ station: Station) {
        guard let current = player.currentTrack else { return }
        begin(station, excluding: current.id, continuing: true, joining: true)
    }

    /// - Parameter continuing: the station is the song that plays, which
    ///   goes on (`excluded` is its id); else the station's first pick
    ///   replaces it.
    /// - Parameter shown: a station's page's songs from the one tapped on,
    ///   when its list is no longer the kept one: they play first, and the
    ///   station chooses what comes after them.
    /// - Parameter joining: the station was playing already, so it does not
    ///   open with its seed song again.
    private func begin(_ station: Station, excluding excluded: ItemID?, continuing: Bool, joining: Bool = false,
                       shown: [RadioPick] = []) {
        generation += 1
        let generation = self.generation
        cancelSources()
        let previous = (station: self.station, session: self.session)
        self.station = station
        session = nil
        isStarting = true
        keepsShownPicks = !shown.isEmpty

        // The song playing reaches the history only when it ends: until
        // then an artist or album station could open with it, the song
        // that was just interrupted for the station.
        let inputs = startInputs(playingNow: continuing ? nil : player.currentTrack?.id, shown: shown.map(\.id))
        let wasOffline = offline?.isOffline == true
        let randomSeed = UInt64.random(in: 0...UInt64.max)
        // A page's songs open the station themselves.
        let joining = joining || !shown.isEmpty

        Task { [weak self] in
            let (session, picks, index) = await Task.detached(priority: .userInitiated) {
                () async -> (RadioSession, [RadioPick], LibrarySnapshot) in
                let made = inputs.session(for: station, randomSeed: randomSeed, joining: joining)
                var session = made.session
                var picks = session.next(4)
                if let excluded {
                    // Handed out and dropped, so the session never offers it again here.
                    picks.removeAll { $0.track.id == excluded }
                    if picks.count < 4 { picks += session.next(4 - picks.count) }
                }
                return (session, picks, made.index)
            }.value
            guard let self, self.generation == generation else { return }
            self.isStarting = false
            guard !picks.isEmpty || !shown.isEmpty else {
                // Nothing fits (an empty or still-loading library): whatever
                // played goes on as it was.
                self.station = previous.station
                self.session = previous.session
                self.session?.settings.adventurousness = self.settings.adventurousness
                if self.offline?.isOffline == true {
                    self.player.showError(OfflineText.nothingForStation(station.title))
                } else if self.library.tracks.isEmpty {
                    if case .loading = self.library.state {
                        self.player.showError("Your library is still loading.")
                    } else {
                        self.player.showError("There is no music in your library yet.")
                    }
                } else {
                    self.player.showError("Could not find anything to play on \(station.title).")
                }
                return
            }
            self.session = session
            // The dial moved while these were chosen, when there was no
            // session to tell.
            let dialMoved = session.settings.adventurousness != self.settings.adventurousness
            self.remember(station)
            self.isHandlingFeedback = true
            if continuing, self.player.currentTrack?.id == excluded {
                // The song goes on where it is; the picks come after it.
                self.player.continueAsRadio(shown.dropFirst() + picks, station: station)
            } else {
                // The track that was playing ends here; it belongs to
                // whatever played before, not to this station. So too the
                // song "Start Radio" was asked on, if it ended or was
                // skipped while the first picks were chosen.
                self.player.playRadio(shown + picks, station: station)
            }
            self.isHandlingFeedback = false
            if dialMoved { self.adventurousnessChanged() }
            self.gatherSources(for: station, in: index, generation: generation)
            // Last.fm's tags and similar artists for the station's own
            // artists before anyone else's, and the station takes them up
            // when they come (`takeUpLateData`).
            if let service = self.service {
                self.enrich(self.library.snapshot, with: service, first: Self.ownArtistKeys(of: station, in: index))
            }
            // The network went or came back while the first picks were
            // chosen, and `connectivityChanged` waited for the start: the
            // songs ahead are chosen again from what can play now.
            if (self.offline?.isOffline == true) != wasOffline { self.connectivityChanged() }
        }
    }

    /// The artists a station is about: a song's, an artist, an album's, a
    /// playlist's (its first 50 songs'); at most ten. None for the others.
    private static func ownArtistKeys(of station: Station, in snapshot: LibrarySnapshot) -> [String] {
        let tracks: [Track]
        switch station.seed {
        case let .track(id): tracks = snapshot.track(id: id).map { [$0] } ?? []
        case let .artist(key, _, _): return [key]
        case let .album(id): tracks = snapshot.tracks(albumID: id)
        case let .collection(_, _, ids): tracks = ids.prefix(50).compactMap { snapshot.track(id: $0) }
        case .genre, .decade, .personal, .discovery, .favorites: return []
        }
        var keys: [String] = []
        for track in tracks {
            for key in snapshot.artistKeys(of: track) where !keys.contains(key) { keys.append(key) }
        }
        return Array(keys.prefix(10))
    }

    /// Last.fm answered for the artists of the station on the air after it
    /// started: its session takes up the newer library and graph, and what
    /// is ahead after the next song is chosen again with them. The song
    /// playing, the one after it, the history and the listener's own songs
    /// in Up Next stay (`rechooseUpcoming`). Bunker Radio started a moment
    /// before Last.fm knew Balthazar and never saw it after, so it played
    /// Bring Me the Horizon and Maruja (RadioLateDataTests).
    private func takeUpLateData() {
        guard !isStarting, let station, session != nil, player.context?.station?.id == station.id,
              offline?.isOffline != true else { return }
        let generation = self.generation
        let inputs = startInputs(playingNow: player.currentTrack?.id)
        guard !inputs.snapshot.isEmpty else { return }
        Task { [weak self] in
            let taste = await Task.detached(priority: .userInitiated) {
                TasteProfile(snapshot: inputs.snapshot, history: inputs.history, scrobbles: inputs.scrobbles, now: inputs.now)
            }.value
            guard let self, self.generation == generation, self.station?.id == station.id, self.session != nil,
                  self.session?.takeUp(snapshot: inputs.snapshot, graph: inputs.graph, taste: taste) == true else { return }
            // Started from its page, the page's songs play on; the songs
            // after them are chosen with it.
            if !self.keepsShownPicks { self.rechooseUpcoming(keepingNext: true) }
        }
    }

    func stop() {
        generation += 1
        cancelSources()
        dialTask?.cancel()
        dialTask = nil
        station = nil
        session = nil
        isStarting = false
        keepsShownPicks = false
    }

    /// At sign-out (AppModel): nothing of this account's radio stays — the
    /// station, the thumbs, the stations started, Last.fm's answers. The
    /// next account may be on another server, where those tracks and
    /// stations mean nothing.
    func reset() {
        for (key, _) in recentStationKeys { UserDefaults.standard.removeObject(forKey: key) }
        let directory = similarityDirectory
        let writers = sourceTasks + [graphTask, enrichTask, retryTask, soundTask].compactMap { $0 }
        close()
        settings.account = nil
        guard let directory else { return }
        try? FileManager.default.removeItem(at: directory)
        // Cancelled, a round of Last.fm's or AcousticBrainz's still saves
        // what it had as it stops, which makes the folder again: it goes
        // once more when they have.
        Task { [weak self] in
            for task in writers { await task.value }
            // Not when the same account was signed in again meanwhile.
            guard self?.similarityDirectory != directory else { return }
            try? FileManager.default.removeItem(at: directory)
        }
    }

    /// Another account switched to (AppModel): this one's radio is put
    /// away, its recent stations kept for when it is back.
    func close() {
        stop()
        graphTask?.cancel()
        enrichTask?.cancel()
        graphTask = nil
        enrichTask = nil
        retryTask?.cancel()
        retryTask = nil
        sourceTrouble = nil
        soundTask?.cancel()
        soundTask = nil
        soundService = nil
        soundDone = nil
        // A library change of this account's is not acted on for the next.
        snapshotTask?.cancel()
        snapshotTask = nil
        sound = [:]
        factTask?.cancel()
        factTask = nil
        yourStationFact = nil
        service = nil
        graph = SimilarityGraph()
        onPhone = nil
        tagged = nil
        scrobbles = ListeningHistory()
        liked = []
        disliked = []
        recentStations = []
        unknownRecentStations = [:]
        previews = [:]
        latestPreview = [:]
        pageSeeds = [:]
        // The next account may be on the same server, with the same songs:
        // its pages are chosen from its own history and taste.
        shownPages = [:]
        recentStationKeys = []
        similarityDirectory = nil
        player.refreshRemoteFeedback()
    }

    /// How many songs a station keeps ahead: enough to see what is coming
    /// and take one out before it plays, a screen of the queue
    /// and a little more. Not more: each skip, thumb or turn of the dial
    /// chooses them all again (`rechooseUpcoming`), and what is queued
    /// counts as heard for the rules (an artist's three songs apart).
    static let ahead = 15
    /// Below this many ahead, the queue asks for more (PlayQueue), and gets
    /// as many as make `ahead` again: five at a time rather than one.
    static let refillBelow = 11

    /// The player is this many tracks from the end of a station's queue.
    func playerNeedsMore() {
        guard !isStarting, session != nil else { return }
        let picks = session?.next(max(3, Self.ahead - player.upNext.count)) ?? []
        if !picks.isEmpty { player.appendRadio(picks) }
    }

    /// The listener took songs the radio chose out of Up Next before they
    /// played (PlayQueue.removeUpcoming: the swipe, the menu). The session
    /// learns it as a strong skip of each (RadioFeedback.removed), so more
    /// like them stays out; songs already queued that this now rules out go
    /// too, and the rest stay where they are, as the listener is looking at
    /// them. The queue is topped up at its end.
    func removedFromUpcoming(_ ids: [ItemID]) {
        guard session != nil, let station, player.context?.station?.id == station.id else { return }
        Stats.track(.radioFeedback, ["kind": "remove"])
        for id in ids { session?.record(.removed(id)) }
        // Handed out and not heard: the rules count them no longer.
        session?.returnUnplayed(ids)
        let queued = player.upNext.filter { $0.reason != nil }.map(\.track.id)
        let out = session?.ruledOut(queued) ?? []
        let removed = player.removeUpcomingRadioPicks(Set(out))
        session?.returnUnplayed(removed)
        let picks = session?.next(max(0, Self.ahead - player.upNext.count)) ?? []
        if !picks.isEmpty { player.appendRadio(picks) }
    }

    /// The listener cleared Up Next on a station (PlayQueue.clearUpcoming):
    /// the picks go back unheard, no skip of any (Clear says nothing of the
    /// songs), and the queue refills after.
    func clearedFromUpcoming(_ ids: [ItemID]) {
        guard session != nil, let station, player.context?.station?.id == station.id else { return }
        session?.returnUnplayed(ids)
    }

    /// The listener's "Not This Artist" on a song of a station's Up Next:
    /// that artist leaves this station (RadioFeedback.removedArtist), the
    /// song and the others of theirs queued go, and the queue is topped up.
    /// Only this station's: on another, or tomorrow, they are welcome.
    func removeArtistFromStation(of track: Track) {
        guard session != nil, let station, player.context?.station?.id == station.id else { return }
        Stats.track(.radioFeedback, ["kind": "removeArtist"])
        session?.record(.removedArtist(track.id))
        let queued = player.upNext.filter { $0.reason != nil }.map(\.track.id)
        let out = Set(session?.ruledOut(queued) ?? []).union([track.id])
        let removed = player.removeUpcomingRadioPicks(out)
        session?.returnUnplayed(removed)
        let picks = session?.next(max(0, Self.ahead - player.upNext.count)) ?? []
        if !picks.isEmpty { player.appendRadio(picks) }
    }

    /// From the player, for every track of a station that ended: heard to
    /// the end, or left after `listened` seconds.
    func trackEnded(_ track: Track, listened: TimeInterval) {
        if let thumb = thumbedDown, thumb.track == track.id {
            // It is told already. A skip that waited for an address ends the
            // song only now, after the thumb: written again, the thumb is
            // the song's newest event, and taking it back finds it.
            if let event = thumb.event {
                thumbedDown = nil
                history.remove(event)
                history.record(PlayEvent(track: track, date: Date(), listened: 0, outcome: .disliked, stationID: event.stationID))
            }
            return
        }
        thumbedDown = nil
        guard session != nil else { return }
        switch PlayOutcome.of(listened: listened, duration: track.duration) {
        case .completed:
            session?.record(.finished(track.id))
        case .skipped:
            if isHandlingFeedback {
                session?.record(.skipped(track.id, after: listened))
            } else {
                // A skip says "not this": what comes next is chosen again
                // with that known, at once. Told once what was queued is
                // back, so the skip is marked where the station then stands
                // (with fifteen ahead, told first it kept 0.98^14 of what
                // came before: RadioQueueTests).
                rechooseUpcoming(keepingNext: false) { $0.record(.skipped(track.id, after: listened)) }
                Stats.track(.radioFeedback, ["kind": "skip"])
            }
        case .partial:
            // Left halfway: the session weighs it by how long was heard; not
            // enough to throw away what is queued.
            session?.record(.skipped(track.id, after: listened))
        case .liked, .disliked:
            break
        }
    }

    /// Thumbs up. A second time takes the thumb back, as Music's Love does,
    /// and out of the history, so tomorrow's taste does not count it; what
    /// this station's session learnt from the first stays. Only while the
    /// like is the track's newest event (ListeningHistory.removeLatest): a
    /// like taken back after the song ended stays in the history.
    func like(_ track: Track) {
        Stats.track(.radioFeedback, ["kind": liked.contains(track.id) ? "undo" : "like"])
        if liked.contains(track.id) {
            liked.remove(track.id)
            history.removeLatest(.liked, of: track)
            player.refreshRemoteFeedback()
            return
        }
        liked.insert(track.id)
        disliked.remove(track.id)
        // Its thumbs down, whose skip still waits, is not written again.
        if thumbedDown?.track == track.id { thumbedDown = nil }
        // Kept in the history too, so the taste remembers it tomorrow.
        history.record(PlayEvent(track: track, date: Date(), listened: 0, outcome: .liked, stationID: station?.id))
        player.refreshRemoteFeedback()
        // Told once what was queued is back, as a skip is (`trackEnded`):
        // marked before, its fade began only after as many songs again.
        rechooseUpcoming(keepingNext: false) { $0.record(.liked(track.id)) }
    }

    /// Thumbs down: skip it if it plays, and less like it from here. A
    /// second time takes it back, out of the history too: a thumbs down left
    /// there keeps the song off every station for half a year
    /// (TasteData.thumbsDownDays), whatever the button shows. That second
    /// tap is on the song playing: Now Playing's thumbs (and the lock
    /// screen's) are the current song's, and a disliked song is current
    /// again when the listener went back to it (Previous, Up Next) or
    /// nothing came after it to skip to. So it takes the thumb back there
    /// too, rather than skip the song again.
    func dislike(_ track: Track) {
        let isCurrent = player.currentTrack?.id == track.id
        Stats.track(.radioFeedback, ["kind": disliked.contains(track.id) ? "undo" : "dislike"])
        if disliked.contains(track.id) {
            disliked.remove(track.id)
            thumbedDown = nil
            history.removeLatest(.disliked, of: track)
            player.refreshRemoteFeedback()
            return
        }
        disliked.insert(track.id)
        liked.remove(track.id)
        // The station as it was before the skip, which can move the player
        // on to something else.
        let stationID = station?.id
        if isCurrent {
            thumbedDown = (track.id, nil)
            player.next()
        }
        // Written after the skip, whose own event (the seconds heard) the
        // player writes as the song stops: so the thumb is the song's newest
        // event, and taking it back finds it.
        let thumb = PlayEvent(track: track, date: Date(), listened: 0, outcome: .disliked, stationID: stationID)
        history.record(thumb)
        // Still playing: the skip waits for an address, or nothing follows.
        thumbedDown = isCurrent && player.currentTrack?.id == track.id ? (track.id, thumb) : nil
        player.refreshRemoteFeedback()
        rechooseUpcoming(keepingNext: false) { $0.record(.disliked(track.id)) }
    }

    /// The dial moved: the tracks ahead are chosen again.
    func adventurousnessChanged() {
        session?.settings.adventurousness = settings.adventurousness
        // A slider sends every step of a drag: choose again once it rests.
        dialTask?.cancel()
        dialTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.rechooseUpcoming(keepingNext: false)
        }
    }

    /// Settings changed the listener's Last.fm name, or Enhance Radio.
    /// Switched off, the files' genres and this device's history alone.
    /// Off, a station's
    /// questions still waiting for their turn are dropped too, so no call
    /// leaves after the switch (each waits for its slot, then checks).
    func lastFMKeyChanged() {
        if !settings.enhancesRadio { cancelSources() }
        enrichTask?.cancel()
        enrichTask = nil
        retryTask?.cancel()
        retryTask = nil
        sourceTrouble = nil
        tagged = nil
        scrobbles = ListeningHistory()
        previewInputs += 1
        service = makeService()
        rebuildGraph()
        refreshYourStationFact()
    }

    /// The station seed for a track, artist, album …, named and with
    /// artwork, for "Start Radio" buttons.
    func station(for seed: StationSeed) -> Station {
        Station(seed: seed, snapshot: library.snapshot)
    }

    // MARK: A station's page

    /// The songs `station` would start with, for its page: chosen off the
    /// main actor exactly as `begin` chooses a station's first (the same
    /// library, taste, graph, dial, and what was heard lately, the song
    /// playing now too), only more of them. The session that chose them is
    /// kept, so `start(_:preview:from:)` plays these and no others. The
    /// same `randomSeed` with the same songs to choose from and the same
    /// dial gives the list the page has shown, as it was (`shownPages`): a
    /// page chooses with its station's draw (`pageSeed(for:)`), so the page
    /// opened again, or asking again because the graph or a song played
    /// moved, shows the list seen before; New Picks is a new seed, another
    /// list as near the station.
    func preview(_ station: Station, count: Int = 25,
                 randomSeed: UInt64 = UInt64.random(in: 0...UInt64.max)) async -> [RadioPick] {
        let inputs = startInputs(playingNow: player.currentTrack?.id)
        let dial = inputs.settings.adventurousness
        let songs = Self.songsKey(inputs.snapshot)
        if let shown = shownPages[station.id], shown.randomSeed == randomSeed, shown.dial == dial, shown.songs == songs {
            return shown.picks
        }
        previewCount += 1
        let request = previewCount
        let slot = "\(station.id) \(randomSeed)"
        latestPreview[slot] = request
        let stamp = previewInputs
        let (session, picks, index) = await Task.detached(priority: .userInitiated) {
            () async -> (RadioSession, [RadioPick], LibrarySnapshot) in
            let made = inputs.session(for: station, randomSeed: randomSeed)
            var session = made.session
            let picks = session.next(count)
            return (session, picks, made.index)
        }.value
        // A newer one was asked for while this was chosen: that one is what
        // the page will show.
        guard latestPreview[slot] == request else { return picks }
        shownPages[station.id] = ShownPage(randomSeed: randomSeed, dial: dial, songs: songs, picks: picks)
        // Not kept when what it was chosen from moved meanwhile: it would
        // never play, and would hold a library gone by.
        guard stamp == previewInputs else { return picks }
        previews[slot] = KeptPreview(station: station.id, request: request, picks: picks.map(\.id),
                                     session: session, index: index, inputs: stamp,
                                     adventurousness: inputs.settings.adventurousness)
        // A session holds some ten numbers for every track (reckoned, not
        // measured: under 2 MB for 20 000), beside the library it chose
        // from, the same one for all of them (`previewInputs` clears the
        // others): the newest four pages' are enough, one per tab.
        while previews.count > Self.keptPreviewLimit,
              let oldest = previews.min(by: { $0.value.request < $1.value.request })?.key {
            previews[oldest] = nil
        }
        return picks
    }

    /// Whether Play on a page showing `picks` would play them: they are the
    /// kept preview, and nothing it was chosen from has moved since.
    func isPreviewCurrent(_ station: Station, _ picks: [RadioPick]) -> Bool {
        keptPreview(of: station, matching: picks) != nil
    }

    /// The station from its page: `picks` from `index` on, as the page
    /// showed them, when they are its kept preview and it is not stale (the
    /// library, the graph and the dial as they were). Else they play all
    /// the same, with a session made now to choose what comes after them:
    /// a double-click on a song in the list played a different song each
    /// time, because a list that had started its station once was no longer the
    /// kept one, and every click on it after that started the station anew
    /// with other songs.
    func start(_ station: Station, preview picks: [RadioPick], from index: Int = 0) {
        guard picks.indices.contains(index) else {
            start(station)
            return
        }
        let tapped = picks[index]
        let current = player.currentTrack?.id
        // The song is this station's, and playing: a second click on it.
        if tapped.id == current, !isStarting, stationOnAir(player: player)?.id == station.id {
            player.resume()
            return
        }
        // The song playing was left out when these were chosen. Another
        // playing now, further down the list, would come round twice.
        let comesRoundTwice = current.map { id in picks[(index + 1)...].contains { $0.id == id } } ?? false
        guard !comesRoundTwice, let found = keptPreview(of: station, matching: picks) else {
            let shown = picks[index...].filter { $0.id != current || $0.id == tapped.id }
            begin(station, excluding: tapped.id, continuing: tapped.id == current, shown: shown)
            return
        }
        let kept = found.kept
        previews[found.slot] = nil
        generation += 1
        let generation = self.generation
        cancelSources()
        // A dial moved a moment ago would choose these again as they start.
        dialTask?.cancel()
        dialTask = nil

        var session = kept.session
        // The songs above the one tapped were handed out, not heard: back,
        // so the station can still play them later.
        if index > 0 { session.returnUnplayed(picks[..<index].map(\.id)) }
        self.station = station
        self.session = session
        isStarting = false
        keepsShownPicks = true
        remember(station)
        isHandlingFeedback = true
        if tapped.id == current {
            // A song station's own song, playing already: it goes on where
            // it is, as "Start Radio" on it does.
            player.continueAsRadio(Array(picks[(index + 1)...]), station: station)
        } else {
            player.playRadio(Array(picks[index...]), station: station)
        }
        isHandlingFeedback = false
        gatherSources(for: station, in: kept.index, generation: generation)
        // Last.fm for the station's own artists first, as `begin` asks: the
        // songs after the page's are chosen with what it says of them.
        if let service {
            enrich(library.snapshot, with: service, first: Self.ownArtistKeys(of: station, in: kept.index))
        }
    }

    /// A station's draw for its page: the same each time its page opens
    /// while the app runs, so the list the listener looked at is the one
    /// they come back to (`shownPages` holds it as it was), until New Picks
    /// draws another (`drawPageSeed(for:)`). Before that, the id's hash,
    /// which Swift seeds anew at every launch: the same until the app is
    /// closed, another after, and nothing to store.
    func pageSeed(for station: Station) -> UInt64 {
        pageSeeds[station.id] ?? UInt64(bitPattern: Int64(station.id.hashValue))
    }

    /// New Picks: another draw, the station's own from now on.
    func drawPageSeed(for station: Station) -> UInt64 {
        let seed = UInt64.random(in: 0...UInt64.max)
        pageSeeds[station.id] = seed
        return seed
    }

    private static let keptPreviewLimit = 4

    /// A station's page's list and what it was chosen from (`shownPages`).
    private struct ShownPage {
        let randomSeed: UInt64
        let dial: Double
        let songs: [Int]
        let picks: [RadioPick]
    }

    /// Which songs a snapshot has, in any order: the same for one made
    /// again for play counts or Last.fm's tags. A number, not the snapshot,
    /// so a page kept does not keep a library gone by.
    private static func songsKey(_ snapshot: LibrarySnapshot) -> [Int] {
        [snapshot.tracks.count, snapshot.tracks.reduce(0) { $0 &+ $1.id.hashValue }]
    }

    /// What a station's page showed, with the session that chose it.
    private struct KeptPreview {
        /// The station's id.
        let station: String
        let request: Int
        let picks: [ItemID]
        let session: RadioSession
        let index: LibrarySnapshot
        /// `previewInputs` and the dial when it was chosen: if either has
        /// moved, the station would now choose otherwise.
        let inputs: Int
        let adventurousness: Double
    }

    /// The kept preview that is `picks`, with its key, when nothing it was
    /// chosen from has moved since.
    private func keptPreview(of station: Station, matching picks: [RadioPick]) -> (slot: String, kept: KeptPreview)? {
        let ids = picks.map(\.id)
        let inputs = previewInputs
        let dial = settings.adventurousness
        guard let found = previews.first(where: {
            $0.value.station == station.id && $0.value.picks == ids
                && $0.value.inputs == inputs && $0.value.adventurousness == dial
        }) else { return nil }
        return (found.key, found.value)
    }

    /// What a station's first songs are chosen from, now: offline, the
    /// songs on the phone alone.
    private func startInputs(playingNow: ItemID?, shown: [ItemID] = []) -> RadioStartInputs {
        let phone = offline?.isOffline == true ? onPhoneSnapshot() : nil
        let snapshot = phone ?? radioSnapshot
        return RadioStartInputs(snapshot: snapshot,
                                // The library's index is built after its
                                // tracks arrive; a station started in that
                                // moment builds its own rather than find
                                // nothing. Not offline: none on the phone is none.
                                fallback: phone == nil && snapshot.isEmpty ? library.tracks : [],
                                history: history.history,
                                scrobbles: scrobbles,
                                graph: graph,
                                sound: settings.enhancesRadio ? sound : [:],
                                settings: RadioSettings(adventurousness: settings.adventurousness),
                                now: Date(),
                                playingNow: [playingNow].compactMap { $0 } + shown)
    }

    // MARK: Recent stations

    private static let recentStationLimit = 20

    /// A station that started goes first, once: started again, it moves up
    /// rather than show twice. Autoplay's stations too, since they played.
    private func remember(_ station: Station) {
        var stations = recentStations.filter { $0.id != station.id }
        stations.insert(station, at: 0)
        if stations.count > Self.recentStationLimit {
            stations.removeLast(stations.count - Self.recentStationLimit)
        }
        recentStations = stations
        saveRecentStations()
    }

    /// The stations whose own songs left the library go: the album
    /// deleted, the library added again under new ids. RadioEngine plays
    /// Your Station for a seed it cannot find, which Home and CarPlay showed
    /// under the old name. Not while the library is empty, as it is while
    /// it loads.
    private func dropGoneStations() {
        let snapshot = library.snapshot
        guard !snapshot.isEmpty else { return }
        let kept = recentStations.filter { Self.seedIsIn(snapshot, $0.seed) }
        guard kept.count != recentStations.count else { return }
        recentStations = kept
        saveRecentStations()
    }

    private func saveRecentStations() {
        for (key, ids) in recentStationKeys {
            // A station is this account's when none of its seed's ids is
            // another's: one by name (artist, genre, decade) is every one's.
            let own = recentStations.compactMap { station -> Station? in
                var foreign = false
                let bare = station.retagged { id in
                    if let own = ids.save(id) { return own }
                    foreign = true
                    return id
                }
                return foreign ? nil : bare
            }
            guard let elements = StoredList.elements(own, keeping: unknownRecentStations[key] ?? []),
                  let data = try? JSONSerialization.data(withJSONObject: elements) else { continue }
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// Whether the station's own songs are in `snapshot`, as RadioEngine
    /// looks for them. The library-wide stations always are.
    private static func seedIsIn(_ snapshot: LibrarySnapshot, _ seed: StationSeed) -> Bool {
        switch seed {
        case let .track(id): return snapshot.track(id: id) != nil
        case let .artist(key, name, _): return snapshot.artist(key: key) != nil || snapshot.matchArtist(name) != nil
        case let .album(id): return !snapshot.tracks(albumID: id).isEmpty
        case let .collection(_, _, ids): return ids.contains { snapshot.track(id: $0) != nil }
        case .genre, .decade, .personal, .discovery, .favorites: return true
        }
    }

    /// What was kept, a station at a time: one a newer build wrote that
    /// this one cannot read is passed over, not the whole list lost, and
    /// comes back in `unknown` to be written back (StoredList).
    private static func loadRecentStations(_ key: String) -> (stations: [Station], unknown: [Data]) {
        guard let data = UserDefaults.standard.data(forKey: key),
              let elements = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return ([], []) }
        let read = StoredList.decode(Station.self, from: elements)
        return (Array(read.items.prefix(recentStationLimit)), read.unknown)
    }

    // MARK: Feeding the station

    /// The sources beyond the library, each applied as it arrives, without
    /// holding up the first track.
    private func gatherSources(for station: Station, in index: LibrarySnapshot, generation: Int) {
        // Offline neither answers, and the station chooses from the phone.
        if offline?.isOffline == true { return }
        // Not asked of a server without one (a Subsonic server before API
        // 1.11): the library's own picks carry the station, as they do when
        // a mix comes back empty (Navidrome without its agents, a genre
        // Jellyfin has no item for). Nor with Enhance Radio on: then the
        // outside source's similar artists and songs lead, and on the test
        // library (with Last.fm as the source) the server's mix moved a
        // station by nothing at Familiar and under 0.02 at any dial
        // (docs/RADIO.md, "The server's mix"). Off-key picks such as Gorillaz
        // and Cocteau Twins were all Jellyfin's mix, on a station Last.fm knew.
        if !settings.enhancesRadio, let server, server.capabilities.contains(.instantMix), let seed = mixSeed(for: station.seed) {
            sourceTasks.append(Task { [weak self] in
                let tracks = (try? await server.instantMix(from: seed, limit: 100)) ?? []
                guard let self, self.generation == generation, !tracks.isEmpty else { return }
                self.addCandidates(tracks.map(\.id), weight: 0.5, reason: .instantMix)
            })
        }
        let outside = settings.enhancesRadio ? service : nil
        switch station.seed {
        case let .track(id):
            guard let outside, let track = index.track(id: id) else { return }
            sourceTasks.append(Task { [weak self] in
                let neighbors = await outside.similarTracks(to: track, in: index)
                await self?.noteTrouble(of: outside)
                guard let self, self.generation == generation, !neighbors.isEmpty else { return }
                self.addCandidates(neighbors.map(\.key), weight: 0.8, reason: .similarTrack(track.name))
            })
        case let .artist(key, name, _):
            // An artist's station leans on the songs people know them by:
            // the server's top songs where it has them (a Subsonic server's,
            // from Last.fm there), else, or when it had none (Navidrome
            // without its agents answers nothing), the outside source's
            // (ListenBrainz has none to give without a token).
            guard let artist = index.artist(key: key) else { return }
            let topServer = server?.capabilities.contains(.topSongs) == true ? server : nil
            guard topServer != nil || outside != nil else { return }
            sourceTasks.append(Task { [weak self] in
                var top: [Track] = []
                if let topServer { top = (try? await topServer.topSongs(of: artist, limit: 10)) ?? [] }
                if top.isEmpty, let outside {
                    top = await outside.topTracks(artist: artist, in: index, limit: 10)
                    await self?.noteTrouble(of: outside)
                }
                guard let self, self.generation == generation, !top.isEmpty else { return }
                self.addCandidates(top.map(\.id), weight: 0.6, reason: .byArtist(name))
            })
        default:
            break
        }
    }

    private func addCandidates(_ ids: [ItemID], weight: Double, reason: PickReason) {
        guard session != nil else { return }
        session?.addCandidates(ids, weight: weight, reason: reason)
        // Started from its page, the station plays the songs the page
        // showed: what arrives now chooses the songs after them.
        guard !keepsShownPicks else { return }
        // The track playing and the one loaded after it stay; the rest
        // benefit from what just arrived.
        rechooseUpcoming(keepingNext: true)
    }

    /// The radio's tracks after the current one go back to the session and
    /// are chosen again with what it knows now. All of them: a station
    /// started from its page has some twenty queued, and a skip says "not
    /// this" of what is ahead too. As many again, so the queue the listener
    /// saw keeps its length.
    /// `learning`: what to tell the session once the queued are back.
    private func rechooseUpcoming(keepingNext: Bool, learning: ((inout RadioSession) -> Void)? = nil) {
        // The listener's skip, thumbs or dial: the page's songs make way.
        if !keepingNext { keepsShownPicks = false }
        guard session != nil, let station, player.context?.station?.id == station.id else {
            if session != nil, let learning { learning(&session!) }
            return
        }
        let removed = player.removeUpcomingRadioPicks(keepingNext: keepingNext)
        session?.returnUnplayed(removed)
        if session != nil, let learning { learning(&session!) }
        let picks = session?.next(max(removed.count, Self.ahead - player.upNext.count)) ?? []
        player.appendRadio(picks)
    }

    /// What the server's mix starts from, when the seed has anything. The
    /// seed says what it is, so no id is guessed at (Jellyfin's GUIDs were,
    /// before Subsonic's ids, which are not).
    private func mixSeed(for seed: StationSeed) -> MixSeed? {
        switch seed {
        case let .track(id):
            return MixSeed.track(id)
        case let .artist(_, _, id):
            guard let id else { return nil }
            return MixSeed.artist(id)
        case let .album(id):
            return MixSeed.album(id)
        case let .genre(_, name):
            // A genre split out of a joined tag ("Shoegaze" of "Rock;
            // Shoegaze") has a made-up id ("genre:" and its key,
            // LibraryIndex.libraryGenres): no item on Jellyfin, so its mix
            // gives nothing and the library's own picks carry the station;
            // a Subsonic server mixes a genre by its name.
            var serverID: ItemID?
            if let id = library.genre(named: name)?.id, !id.hasPrefix(LibraryIndex.syntheticGenrePrefix) {
                serverID = id
            }
            return MixSeed.genre(name: name, id: serverID)
        case let .collection(id, _, trackIDs):
            // A playlist is the server's; a mix Home made up is not, so it
            // starts from its first track.
            if library.playlists.contains(where: { $0.id == id }) { return MixSeed.playlist(id) }
            guard let first = trackIDs.first else { return nil }
            return MixSeed.track(first)
        case .decade, .personal, .discovery, .favorites:
            return nil
        }
    }

    private func cancelSources() {
        for task in sourceTasks { task.cancel() }
        sourceTasks = []
    }

    // MARK: Offline

    /// The network went or came back (OfflineStore, through AppModel). The
    /// stations' pages choose again; a station on the air gets a session
    /// made from what can play now — offline the songs on the phone, back
    /// online the whole library — and its songs ahead are chosen from that.
    /// The song playing stays. What this station's session had learnt from
    /// skips and thumbs goes with the old session; the history keeps the
    /// thumbs, and what was heard lately still waits (noRepeatHours).
    func connectivityChanged() {
        previewInputs += 1
        guard !isStarting, let station, session != nil, player.context?.station?.id == station.id else { return }
        generation += 1
        let generation = self.generation
        cancelSources()
        keepsShownPicks = false
        let inputs = startInputs(playingNow: player.currentTrack?.id)
        let randomSeed = UInt64.random(in: 0...UInt64.max)
        Task { [weak self] in
            let (made, index) = await Task.detached(priority: .userInitiated) {
                () async -> (RadioSession, LibrarySnapshot) in
                let made = inputs.session(for: station, randomSeed: randomSeed, joining: true)
                return (made.session, made.index)
            }.value
            guard let self, self.generation == generation, self.station?.id == station.id else { return }
            var session = made
            // The dial may have moved while it was made.
            session.settings.adventurousness = self.settings.adventurousness
            let removed = self.player.removeUpcomingRadioPicks()
            let picks = session.next(max(removed.count, Self.ahead - self.player.upNext.count))
            self.session = session
            self.player.appendRadio(picks)
            self.gatherSources(for: station, in: index, generation: generation)
        }
    }

    /// The songs on the phone changed: offline, the stations' pages choose
    /// again from what is there now.
    func offlineSongsChanged() {
        if offline?.isOffline == true { previewInputs += 1 }
    }

    /// The library's songs that are on the phone, as a snapshot for the
    /// radio: made here, on the main actor, only when what it is made from
    /// moved (not measured on a phone yet: one look-up a song of the
    /// library, then the index of those on the phone), else the one made
    /// before.
    private func onPhoneSnapshot() -> LibrarySnapshot {
        guard let offline else { return library.snapshot }
        let revision = offline.revision
        let count = library.tracks.count
        let loaded = library.lastLoaded
        if let made = onPhone, made.revision == revision, made.count == count, made.loaded == loaded {
            return made.snapshot
        }
        let snapshot = LibrarySnapshot(tracks: library.tracks.filter { offline.has($0.id) })
        onPhone = OnPhoneSnapshot(revision: revision, count: count, loaded: loaded, snapshot: snapshot)
        return snapshot
    }

    // MARK: The graph

    /// None while no account is open (`open`). ListenBrainz says who sounds
    /// like whom; Last.fm, with Hemony's own key (`AppSettings.appLastFMKey`),
    /// is asked only for the scrobbles of the account's Last.fm name
    /// (`settings.account`, set in `open`), when there is one.
    private func makeService() -> SimilarityService? {
        guard let directory = similarityDirectory else { return nil }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard settings.enhancesRadio else { return SimilarityService(directory: directory, source: nil) }
        #if os(Linux)
        // Bundle has no version on Linux: Version.swift's.
        let userAgent = LRCLIBClient.userAgent(appVersion: appVersion)
        #else
        let userAgent = LRCLIBClient.userAgent(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1")
        #endif
        let user = settings.lastFMUser.trimmingCharacters(in: .whitespacesAndNewlines)
        let lastFM = !AppSettings.offersLastFMUser || user.isEmpty || AppSettings.appLastFMKey.isEmpty
            ? nil : LastFMClient(apiKey: AppSettings.appLastFMKey, userAgent: userAgent)
        return SimilarityService(directory: directory, source: ListenBrainzClient(userAgent: userAgent),
                                 lastFM: lastFM, user: user)
    }

    /// The library's own edges at once (with what Last.fm said before, from
    /// disk, its tags too), then Last.fm's for the artists the listener
    /// likes most.
    private func rebuildGraph() {
        guard let service else { return }
        let snapshot = library.snapshot
        graphTask?.cancel()
        graphTask = Task { [weak self] in
            let radio = await service.radioSnapshot(for: snapshot)
            let graph = await service.graph(for: radio)
            guard !Task.isCancelled, let self, self.service === service else { return }
            self.tagged = (snapshot, radio)
            self.graph = graph
            self.enrich(snapshot, with: service)
        }
    }

    /// One enrichment at a time: a newer one waits for the one before, so
    /// Last.fm is never asked twice over at once. The listener's scrobbles
    /// first (a few requests, and the clock's cold start), then who sounds
    /// like whom, then the artists' tags.
    /// - Parameter first: a station's own artists (`ownArtistKeys`), asked
    ///   before all of that: their tags, then their similar artists, which
    ///   the station takes up at once (`takeUpLateData`). Before, they
    ///   waited for the 150 artists most played.
    private func enrich(_ snapshot: LibrarySnapshot, with service: SimilarityService, first: [String] = []) {
        guard settings.enhancesRadio, !snapshot.isEmpty else { return }
        let events = history.history
        let previous = enrichTask
        previous?.cancel()
        enrichTask = Task { [weak self] in
            _ = await previous?.value
            guard !Task.isCancelled else { return }
            if !first.isEmpty {
                // The tags first: they find Last.fm's own page for a name
                // ("Angèle"), which the similar artists are asked under.
                let radio = await service.enrichTags(snapshot: snapshot, priority: first, maxArtists: first.count)
                let graph = await service.enrich(snapshot: radio, priority: first, maxArtists: first.count)
                guard !Task.isCancelled else { return }
                self?.lateDataArrived(for: snapshot, radio: radio, graph: graph, from: service)
            }
            guard let self else { return }
            // The rest is the library's, round after round: on a network
            // that costs data it waits for one that does not, as
            // AcousticBrainz's lookups do (docs/PRIVACY.md). A station's own
            // artists above are a few requests.
            guard await self.waitForFreeNetwork() else { return }
            let plays = await service.scrobbles(for: snapshot)
            guard !Task.isCancelled, self.service === service else { return }
            if plays.events != self.scrobbles.events {
                self.scrobbles = plays
                self.previewInputs += 1
                self.refreshYourStationFact()
            }
            let priority = await Task.detached(priority: .utility) {
                TasteProfile(snapshot: snapshot, history: events, now: Date()).topArtists(150)
            }.value
            let before = await service.radioSnapshot(for: snapshot)
            let graph = await service.enrich(snapshot: before, priority: priority)
            guard !Task.isCancelled, self.service === service else { return }
            self.graph = graph
            let radio = await service.enrichTags(snapshot: snapshot, priority: priority)
            let radioGraph = await service.graph(for: radio)
            guard !Task.isCancelled, self.service === service else { return }
            await self.noteTrouble(of: service)
            guard self.library.snapshot.isSameSnapshot(as: snapshot) else { return }
            self.lateDataArrived(for: snapshot, radio: radio, graph: radioGraph, from: service)
            self.refreshYourStationFact()
        }
    }

    /// Last.fm's tags and graph as they are now: the radio's from here on,
    /// and the station on the air's too when they say more of its own
    /// artists.
    private func lateDataArrived(for snapshot: LibrarySnapshot, radio: LibrarySnapshot, graph: SimilarityGraph,
                                 from service: SimilarityService) {
        guard self.service === service, library.snapshot.isSameSnapshot(as: snapshot) else { return }
        tagged = (snapshot, radio)
        self.graph = graph
        takeUpLateData()
    }

    /// Enhance Radio was switched (Settings › Radio, Preferences › Radio
    /// on Linux, Better Radio after signing in): ListenBrainz and AcousticBrainz
    /// together: both on or both off.
    func enhanceRadioChanged() {
        lastFMKeyChanged()
        acousticBrainzChanged()
    }

    private func acousticBrainzChanged() {
        soundTask?.cancel()
        soundTask = nil
        if settings.enhancesRadio {
            lookUpSound()
        } else {
            previewInputs += 1
        }
    }

    /// What is on disk at once, then the songs not looked up yet, 500 a
    /// round (about a minute at MetaBrainz's one call a second), round
    /// after round until the library is done. Quiet: a round that fails
    /// stops, and the next launch or library change goes on.
    private func lookUpSound() {
        guard settings.enhancesRadio, let directory = similarityDirectory else { return }
        #if os(Linux)
        let version = appVersion
        #else
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
        #endif
        let service = soundService ?? SoundService(directory: directory, appVersion: version)
        soundService = service
        let snapshot = library.snapshot
        guard !snapshot.isEmpty else { return }
        let songs = Self.songsKey(snapshot)
        soundTask?.cancel()
        soundTask = Task { [weak self] in
            let known = await service.profiles(for: snapshot)
            guard !Task.isCancelled, let self, self.soundService === service else { return }
            if known != self.sound { self.sound = known }
            // On a network that costs, the same songs as when a round said
            // there was nothing more (a snapshot made again for a play
            // count) wait for nothing, every 30 seconds. On one that does
            // not, a round is asked as before: one that stopped on no
            // answer says "nothing more" too.
            // ponytail: by the songs' ids, so a tag edited on the server
            // waits for a free network or the next launch.
            guard self.soundDone != songs || self.networkIsFree() else { return }
            // The songs Your Station and the listener's favourites play
            // first, then the library.
            let priority = snapshot.tracks.filter { $0.isFavorite || $0.playCount > 0 }.map(\.id)
            var more = true
            while more, !Task.isCancelled {
                guard await self.waitForFreeNetwork() else { return }
                let round = await service.enrich(snapshot: snapshot, priority: priority)
                guard !Task.isCancelled, self.soundService === service, self.settings.enhancesRadio else { return }
                if round.profiles != self.sound { self.sound = round.profiles }
                more = round.more
            }
            if !Task.isCancelled { self.soundDone = songs }
        }
    }

    /// Back once the network costs nothing (`networkIsFree`), looked at
    /// every 30 seconds; false when the task was cancelled first.
    private func waitForFreeNetwork() async -> Bool {
        while !networkIsFree() {
            try? await Task.sleep(for: .seconds(30))
            if Task.isCancelled { return false }
        }
        return !Task.isCancelled
    }

    /// What the round left Last.fm at: said in Settings and on a station's
    /// page, and, after "rate limit" or no answer, the next round once it
    /// has rested (a minute, then longer each time, at most an hour). A
    /// refused key is not asked again until the app is opened again or the
    /// key changes.
    private func noteTrouble(of service: SimilarityService) async {
        let trouble = await service.trouble
        let retryAt = await service.retryAt
        guard self.service === service else { return }
        if sourceTrouble != trouble { sourceTrouble = trouble }
        retryTask?.cancel()
        retryTask = nil
        guard let retryAt else { return }
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1, retryAt.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self, self.service === service else { return }
            self.enrich(self.library.snapshot, with: service)
        }
    }

    /// The library sets its snapshot when its tracks change (the cache at
    /// launch, then the server): the graph follows.
    private func watchLibrary() {
        guard !isWatchingLibrary else { return }
        isWatchingLibrary = true
        observeSnapshot()
    }

    private func observeSnapshot() {
        withObservationTracking {
            _ = library.snapshot
        } onChange: { [weak self] in
            Task { @MainActor in self?.snapshotChanged() }
        }
    }

    private func snapshotChanged() {
        observeSnapshot()
        previewInputs += 1
        snapshotTask?.cancel()
        snapshotTask = Task { [weak self] in
            // It can be set twice in a moment; build once.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            // Only play counts or hearts changed: the index is the one the
            // graph, the tags and the sound were made for, and they hold
            // (radioSnapshot takes the new numbers). Before, every song's
            // play count made them all again, seconds of work for nothing.
            if let tagged = self.tagged, tagged.source.isSameSnapshot(as: self.library.snapshot) {
                self.refreshYourStationFact()
                return
            }
            self.rebuildGraph()
            self.lookUpSound()
            self.refreshYourStationFact()
            self.dropGoneStations()
        }
    }
}

// Moved from Home/HomeParts.swift, so Linux lights the same station at the
// same moments as the iPhone.
extension RadioController {
    /// The station on the air: one is starting, or the player is playing
    /// its queue. `station` alone can outlive the music (the player was
    /// stopped from the lock screen), so the player's context decides.
    func stationOnAir(player: AudioPlayer) -> Station? {
        guard let station else { return nil }
        if isStarting || player.context?.station?.id == station.id { return station }
        return nil
    }
}

/// Everything a station's first songs are chosen from, taken on the main
/// actor as values, so the choosing runs off it while the screen stays
/// responsive. `begin` and a page's preview both choose from one of these,
/// in the same way, so the page shows what the station plays.
nonisolated private struct RadioStartInputs: Sendable {
    let snapshot: LibrarySnapshot
    /// The library's tracks while its index is not built yet, else none.
    let fallback: [Track]
    let history: ListeningHistory
    /// The listener's Last.fm plays, for the clock; empty without a name.
    let scrobbles: ListeningHistory
    let graph: SimilarityGraph
    /// How songs sound, from AcousticBrainz; empty when it is off.
    let sound: [ItemID: SoundProfile]
    let settings: RadioSettings
    let now: Date
    /// The song playing, and a page's songs about to: they reach the
    /// history only when they end.
    let playingNow: [ItemID]

    func session(for station: Station, randomSeed: UInt64, joining: Bool = false) -> (session: RadioSession, index: LibrarySnapshot) {
        let index = snapshot.isEmpty && !fallback.isEmpty ? LibrarySnapshot(tracks: fallback) : snapshot
        let taste = TasteProfile(snapshot: index, history: history, scrobbles: scrobbles, now: now)
        // Heard anywhere in the last hours: it waits (RadioSettings).
        var recent = history.trackIDs(since: now.addingTimeInterval(-settings.noRepeatHours * 3600), in: index)
        recent.formUnion(playingNow)
        let session = RadioSession(station: station, snapshot: index, taste: taste, graph: graph,
                                   settings: settings, recentlyPlayed: recent, randomSeed: randomSeed, sound: sound,
                                   joining: joining)
        return (session, index)
    }
}
