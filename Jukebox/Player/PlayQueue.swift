// The queue and its rules, on every platform: what plays and in what order,
// shuffle and repeat, the radio's feed, Up Next's edits, and what the
// server, the history and the radio are told. The AudioPlayer of the iPhone,
// the iPad and the Mac (AVQueuePlayer, Jukebox/Player/AudioPlayer.swift) and
// Linux's (GStreamer, Linux/App/AudioPlayer.swift) are this class with an
// engine: each overrides the `engine…` methods at the end and tells the
// queue what its engine did. Until 15 November 2026 each kept its own copy
// of these rules, and Up Next's "Then" was Linux's alone. Foundation only:
// Package.swift compiles this file for Linux as it is.
//
// How it is built: the queue (`queue`, `currentIndex`) is the truth; the
// engine holds the current entry and the next one (`entryToPreload`), so
// albums play without a gap. When the engine moves on by itself, the queue
// follows. Every entry that stops being current is "finished" once: the
// server is told it stopped, the history gets how long it was heard (time
// while playing, so a seek does not count), the radio its feedback.
//
// Songs on the device (OfflineStore) always play from their file: no data,
// and they start at once. Offline — no network, or a server that does not
// answer — only those can play: a list starts at its first song on the
// device, the others are passed over in the queue, and a tap on one that is
// not there says so. The reports the server would have had wait in the
// store until it answers again.
//
// The server is a MusicServer, Jellyfin or Subsonic, told the moments of a
// play by PlaybackEvent (docs/SERVERS.md, "Playback reports"): `nowPlaying`
// when the entry starts to play, `played` once it is not a skip (where every
// server counts the play: one rule, the app's, on all of them), `progress`
// and `stopped` after that only. Jellyfin hears nothing at `nowPlaying` (its
// start report counts a play); a Subsonic server shows the song as playing.

import Foundation
import JukeboxKit
import Observation

enum RepeatMode: String, CaseIterable, Sendable {
    case off
    case all
    case one
}

/// What the queue was started from: its name in Now Playing ("Playing from
/// Kid A") and whether a station plays.
struct QueueContext: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case album(ItemID)
        case artist(ItemID)
        case playlist(ItemID)
        case mix(String)
        case genre(String)
        case songs
        case favorites
        case search
        case radio(Station)
        case other
    }

    var kind: Kind
    var title: String

    init(_ kind: Kind, title: String) {
        self.kind = kind
        self.title = title
    }

    var station: Station? {
        if case let .radio(station) = kind { return station }
        return nil
    }

    var isRadio: Bool { station != nil }
}

/// What the sleep timer waits for before the music stops.
enum SleepChoice: Hashable, Sendable {
    case minutes(Int)
    case endOfSong
    /// The album's, the playlist's or the queue's last song; not on a
    /// station, which has no end.
    case endOfQueue

    /// Its `sleep_timer_set` value (docs/STATS.md).
    var statsValue: String {
        switch self {
        case let .minutes(minutes): "\(minutes)"
        case .endOfSong: "end_of_song"
        case .endOfQueue: "end_of_queue"
        }
    }
}

/// One place in the queue: the same track can be in it twice.
struct QueueEntry: Identifiable, Hashable, Sendable {
    let id: UUID
    private(set) var track: Track
    /// Why the radio chose it, shown under it in Up Next.
    let reason: PickReason?

    init(track: Track, reason: PickReason? = nil) {
        id = UUID()
        self.track = track
        self.reason = reason
    }

    /// The same place in the queue, its song's ids mapped (PlayQueue.retag).
    func retagged(_ track: Track) -> QueueEntry {
        var entry = self
        entry.track = track
        return entry
    }
}

@Observable
class PlayQueue {
    /// Everything, played and to come, in play order.
    private(set) var queue: [QueueEntry] = []
    /// Into `queue`; nil when nothing is loaded.
    private(set) var currentIndex: Int?
    private(set) var context: QueueContext?
    /// The entries queued from elsewhere (Play Next, Add to Queue): Up Next
    /// shows the ones at its end under "Then" (UpNextList).
    private(set) var addedIDs: Set<UUID> = []
    /// Set by the platform's AudioPlayer, as its engine says.
    var isPlaying = false
    /// Waiting for the network. The engine's, as `isPlaying`.
    var isBuffering = false {
        didSet { if isBuffering != oldValue { bufferingChanged(isBuffering) } }
    }
    /// Seconds into the current track. The engine's, as `isPlaying`.
    var elapsed: TimeInterval = 0
    /// The current track's length, seconds. The engine's, as `isPlaying`.
    var duration: TimeInterval = 0
    private(set) var isShuffled = false
    var repeatMode: RepeatMode = .off {
        // Repeat One keeps nothing preloaded; Repeat All preloads the first
        // entry after the last.
        didSet { preloadNext() }
    }
    /// The last error, for a moment in Now Playing or the bar ("Could not play …").
    private(set) var errorMessage: String?
    /// The listener's level, 0...1, kept across launches. Linux's and the
    /// Mac's sliders set it (VolumeControl); the iPhone's volume is the
    /// phone's own, so there it stays 1. It multiplies the song's loudness
    /// (`level(for:)`), so normalising never undoes it. On Linux it is the
    /// desktop's per-app volume as GNOME's sliders show it (cubic), both
    /// ways (Linux/App/AudioPlayer.swift).
    /// Kept in the settings' defaults (a check's suite in the checks), read
    /// at init.
    var volume: Double = 1 {
        didSet {
            // @Observable keeps this didSet on its own storage, so setting
            // `volume` here runs it again: the clamp sets it once, and only
            // when out of range, else it never stops (Linux's slider crashed).
            guard (0...1).contains(volume) else { volume = min(1, max(0, volume)); return }
            settings.defaults.set(volume, forKey: "volume")
            // At once, not at the clock's next tick: a slider is being moved.
            if let playing { engineVolume(level(for: playing.entry.track)) }
        }
    }

    /// The sleep timer set, nil off (`setSleepTimer`).
    private(set) var sleepChoice: SleepChoice?
    /// When a timer of minutes stops the music: a date, not a Timer, as
    /// iOS may suspend a Timer while the app plays in the background. The
    /// player's own ticks look at it (`checkSleep`).
    private(set) var sleepDeadline: Date?
    /// The seconds left on a timer of minutes, whole, for Linux's label;
    /// set on the ticks, only when it changes. SwiftUI counts down from
    /// `sleepDeadline` itself, paused too, when the iPhone's ticks rest.
    private(set) var sleepLeft: TimeInterval?

    var server: (any MusicServer)?
    /// Set by AppModel; the radio this player asks for more.
    @ObservationIgnored weak var radio: RadioController?
    /// Set by AppModel; told when a track was heard to the end, so play
    /// counts and "Recently Played" move without asking the server.
    @ObservationIgnored var library: LibraryStore?
    /// Set by AppModel: what is on the device, and whether only that can play.
    @ObservationIgnored weak var offline: OfflineStore?

    /// Where the music plays when it is not here (PlayOn.swift): the list
    /// of devices, and the one playing; nil here.
    @ObservationIgnored let playOn = PlayOn()
    var playsOn: PlayOnDevice?
    /// The remote device's own level while it plays (the slider's then).
    var remoteVolume: Double?
    @ObservationIgnored var playingElsewhere: (any RemotePlayer)?
    /// The entries the remote holds, in its order.
    @ObservationIgnored var remoteHeld: [UUID] = []
    /// Until when what the remote says may still be from before a load.
    @ObservationIgnored var remoteSettled = Date.distantPast
    @ObservationIgnored var remoteFailures = 0
    /// The entry whose stream waits on PlainHTTPGuard (`waitForHome`).
    @ObservationIgnored private var homeWait: UUID?
    /// Whether it plays then: a Pause while it waits holds.
    @ObservationIgnored private var homeWaitPlays = false
    /// The entry whose preload waits on it (`askHomeForPreload`).
    @ObservationIgnored private var preloadWait: UUID?
    /// Where a new queue's first song is to start, while its address waits
    /// (`showWaiting`): sought there before the engine has it. Kept when it
    /// is refused, for the next Play; nil once a song has loaded.
    @ObservationIgnored private var waitingPlace: TimeInterval?
    @ObservationIgnored var remotePoll: Task<Void, Never>?
    @ObservationIgnored var remoteCalls: Task<Void, Never>?

    // MARK: Inside

    /// The current entry's play: what the server and the history are told.
    struct Playing {
        var entry: QueueEntry
        /// What the engine streams it as; the server's reports name it.
        let playSessionID: String
        /// The station it began on, kept: the context can change before it
        /// ends. Changed only by `continueAsRadio`, whose station the song
        /// then belongs to.
        var stationID: String?
        /// The playlist it was played from, kept as the station is; nil for
        /// a song queued from elsewhere into the playlist's queue.
        var playlistID: ItemID?
        /// Seconds actually heard: the clock runs only while the engine plays.
        var heard: TimeInterval = 0
        var playingSince: Date?
        /// It played at all; one never started (loaded, then replaced) is
        /// neither a play nor a skip.
        var didPlay = false
        /// `nowPlaying` went: the server shows it as playing (Subsonic).
        var nowPlayingReported = false
        /// And reached a server's request: one that ends before it counts
        /// says `left` (finishCurrent).
        var nowPlayingSent = false
        /// `played` went: the server counted the play.
        var startReported = false
        /// And it went from here, so its progress and its stop go from here
        /// too: not while a Jellyfin client played it, which tells the
        /// server its own (`reportsItself`), under a session never started
        /// here.
        var startSentHere = false
        var lastProgress = Date.distantPast
        /// Crossfade: it came on by itself after a song that faded out, so
        /// it fades in (`crossfadeLevel`). A move by hand cuts.
        var fadesIn = false
        /// In the history already, as heard so far (`recordHeardSoFar`):
        /// that event, replaced by the whole play at its end.
        var recordedEarly: PlayEvent?

        /// When the engine first played it: the play's time, for a server
        /// that keeps one (PlaybackReport.began), also when its start is
        /// told hours later from offline.
        var began: Date?
        /// Several accounts on: the copy it plays from (`chooseCopy`), when
        /// another than the song shown. Its server alone hears of the play,
        /// so no play is told twice.
        var copyID: ItemID?
        /// The id the server's reports name.
        var reportID: ItemID { copyID ?? entry.track.id }

        mutating func startClock(_ now: Date) {
            if playingSince == nil { playingSince = now }
            if began == nil { began = now }
            didPlay = true
        }

        mutating func stopClock(_ now: Date) {
            guard let since = playingSince else { return }
            heard += max(0, now.timeIntervalSince(since))
            playingSince = nil
        }
    }

    /// An entry that stopped being current, for the history and the radio.
    struct Finished {
        let track: Track
        let listened: TimeInterval
        let stationID: String?
        /// False for a play not counted (`counts`): no history, no radio.
        let counts: Bool
        /// Its event recorded early, which this one replaces.
        var replaces: PlayEvent?
        /// The copy it played from, whose account counts the play.
        var copyID: ItemID?
    }

    let settings: AppSettings
    private let history: HistoryStore
    /// Don't Count Plays and Private Listening (`counts`).
    let notCounted: NotCountedStore

    /// The current entry's play; its clock runs as the engine says.
    @ObservationIgnored var playing: Playing?
    /// The last stop on its way to the server: a quitting app waits on it
    /// (AccountStores.flush).
    @ObservationIgnored private(set) var stopReport: Task<Void, Never>?
    /// Every entry's id in the order before shuffling, to go back to.
    @ObservationIgnored private var originalOrder: [UUID]?
    /// What the listener asked for, whatever the engine is doing (it pauses
    /// itself for a call, or waits for the network): what goes on after.
    @ObservationIgnored var wantsToPlay = false
    @ObservationIgnored private var consecutiveFailures = 0
    @ObservationIgnored private var isAskingRadio = false
    /// Set while the listener goes back to an earlier entry (`goBack`).
    @ObservationIgnored private var isGoingBack = false
    @ObservationIgnored private var errorGeneration = 0
    /// The sleep timer's fade, 1 to 0 over its last `sleepFade` seconds;
    /// in `level(for:)`, so the listener's own volume is never touched.
    @ObservationIgnored private var sleepFadeLevel: Double = 1
    static let sleepFade: TimeInterval = 8
    /// Adjust to the Connection: how far below the target the next songs
    /// stream. Not kept: each launch starts at the target.
    @ObservationIgnored private var qualitySteps = QualitySteps()
    /// When the current song began, and when it was last sought or resumed
    /// by hand: a wait soon after either is the start's, not the network
    /// running dry (`bufferingChanged`).
    @ObservationIgnored private var songSince = Date.distantPast
    @ObservationIgnored private var handSince = Date.distantPast
    static let settled: TimeInterval = 5
    /// Entries `address(of:)` last gave as a stream although a copy is
    /// kept (`keptFile(for:)`): decided then, so a failure after the
    /// network went still finds the copy to fall back to.
    @ObservationIgnored private var streamedPastKept: Set<UUID> = []
    /// Several accounts on: the copy of each entry's song chosen at its
    /// address (`chooseCopy`), when another than the song shown.
    @ObservationIgnored private var playedCopy: [UUID: Track] = [:]
    /// Entries whose stream failed while their kept copy waited: they play
    /// that copy from then on (`fallBackToKept`).
    @ObservationIgnored private var streamFailed: Set<UUID> = []
    /// The entry whose failed Plex stream has the addresses asked again
    /// before the next song loads (`entryFailed`).
    @ObservationIgnored private var rechecking: UUID?
    /// Whether the network cost data when `address(of:)` last chose, for
    /// `networkCostChanged`.
    @ObservationIgnored private var costAsked: Bool?

    init(settings: AppSettings, history: HistoryStore) {
        _volume = settings.defaults.object(forKey: "volume") as? Double ?? 1
        self.settings = settings
        self.history = history
        notCounted = NotCountedStore(defaults: settings.defaults)
        playOn.player = self
    }

    var current: QueueEntry? { currentIndex.flatMap { queue.indices.contains($0) ? queue[$0] : nil } }
    var currentTrack: Track? { current?.track }
    /// After the current one, in order.
    var upNext: [QueueEntry] {
        guard let currentIndex else { return queue }
        return Array(queue[(currentIndex + 1)...])
    }
    /// Where these entries are in `upNext`, for `removeUpcoming` and
    /// `moveUpcoming`. `upNext` is read once: each read copies it, and a
    /// shuffled library is 20 000 songs.
    func upNextOffsets(_ ids: Set<UUID>) -> IndexSet {
        IndexSet(upNext.enumerated().filter { ids.contains($0.element.id) }.map(\.offset))
    }
    /// Before the current one, oldest first.
    var played: [QueueEntry] {
        guard let currentIndex else { return [] }
        return Array(queue[..<currentIndex])
    }
    var hasTrack: Bool { current != nil }

    // MARK: Starting

    /// Replace the queue with `tracks` and play from `index`; shuffled
    /// starts at a random track unless `index` is given explicitly as
    /// anything but 0. `paused`: loaded, waiting for Play (HandoffStore's
    /// music from last time, at launch).
    func play(_ tracks: [Track], startingAt index: Int = 0, context: QueueContext, shuffled: Bool = false,
              paused: Bool = false) {
        // Siri's start, or the page's kind (Stats); taken at once, so a play
        // that does not start leaves nothing for the next.
        let from = Stats.takeFrom(context.kind)
        guard !tracks.isEmpty else { return }
        var tracks = tracks
        var index = index
        if let offline, offline.isOffline {
            // Made ready unasked: offline, nothing, rather than another song
            // or an error no one asked for (Home's notice still offers it).
            guard !paused else { return }
            // Offline, the songs on the device, in their order. Play (from
            // the top) starts at the first of them; a song tapped further
            // down that is not on the device says why, and nothing changes.
            let start = min(max(index, 0), tracks.count - 1)
            let here = tracks.filter { offline.canPlay($0.id) }
            guard !here.isEmpty else {
                showError(tracks.count == 1 ? OfflineText.notOnPhone(tracks[0]) : OfflineText.noneOnPhone)
                return
            }
            if offline.canPlay(tracks[start].id) {
                index = tracks[..<start].filter { offline.canPlay($0.id) }.count
            } else if start == 0 {
                index = 0
            } else {
                showError(OfflineText.notOnPhone(tracks[start]))
                return
            }
            tracks = here
            // That music is played offline, and from what kind of thing (Stats).
            Stats.track(.offlinePlayStarted, ["from": from])
        }
        // What music is started from, by its kind (Stats); never the album.
        // Music only made ready has not started.
        if !paused { Stats.track(.playStarted, ["from": from, "shuffled": shuffled]) }
        // Anything but a station ends the station that played.
        if !context.isRadio { radio?.stop() }
        let entries = tracks.map { QueueEntry(track: $0) }
        let start = min(max(index, 0), entries.count - 1)
        // The index first, then the queue: `upNext` is never out of range.
        currentIndex = nil
        self.context = context
        addedIDs = []
        if shuffled {
            var rest = entries
            let first = rest.remove(at: index == 0 ? Int.random(in: entries.indices) : start)
            rest.shuffle()
            queue = [first] + rest
            originalOrder = entries.map(\.id)
            isShuffled = true
            load(0, play: !paused)
        } else {
            queue = entries
            originalOrder = nil
            isShuffled = false
            load(start, play: !paused)
        }
    }

    /// The radio's picks as a new queue (RadioController calls this).
    func playRadio(_ picks: [RadioPick], station: Station) {
        guard !picks.isEmpty else { return }
        Stats.track(.playStarted, ["from": "station", "shuffled": false])
        if offline?.isOffline == true { Stats.track(.offlinePlayStarted, ["from": "station"]) }
        currentIndex = nil
        context = QueueContext(.radio(station), title: station.title)
        addedIDs = []
        queue = picks.map { QueueEntry(track: $0.track, reason: $0.reason) }
        originalOrder = nil
        isShuffled = false
        // The radio chooses the order: a Repeat One left on from an album
        // would play its first song for ever, and Up Next has no repeat
        // button while a station plays to turn it off again.
        repeatMode = .off
        // A station has no end to wait for.
        if sleepChoice == .endOfQueue { endSleep() }
        load(0, play: true)
    }

    /// "Start Radio" on the song that plays (RadioController calls this):
    /// the song goes on from where it is, as the station's first, and the
    /// picks replace what came after it. Through `playRadio` it started
    /// again from 0:00, and the part already heard went to the history as
    /// a skip (or a half listen) of the very song the station was asked for.
    func continueAsRadio(_ picks: [RadioPick], station: Station) {
        guard let currentIndex, queue.indices.contains(currentIndex) else {
            playRadio(picks, station: station)
            return
        }
        context = QueueContext(.radio(station), title: station.title)
        // What was played before it stays, as Up Next's history; nothing is
        // shuffled on a station.
        queue = Array(queue[...currentIndex]) + picks.map { QueueEntry(track: $0.track, reason: $0.reason) }
        originalOrder = nil
        isShuffled = false
        // As in playRadio: the radio chooses the order.
        repeatMode = .off
        if sleepChoice == .endOfQueue { endSleep() }
        // Its end, heard or skipped, is the station's feedback now (deliver).
        playing?.stationID = station.id
        queueChanged()
        refreshRemoteFeedback()
        // Starting a station plays, as playRadio does: from where it is
        // when paused, or loaded again when the engine has nothing.
        resume()
    }

    /// The radio's further picks at the end of the queue.
    func appendRadio(_ picks: [RadioPick]) {
        if !picks.isEmpty {
            let entries = picks.map { QueueEntry(track: $0.track, reason: $0.reason) }
            queue.append(contentsOf: entries)
            if isShuffled { originalOrder?.append(contentsOf: entries.map(\.id)) }
            trimLongRadioHistory()
        }
        preloadNext()
        publishNowPlaying()
    }

    /// Drop everything after the current track that the radio chose, so it
    /// can choose again after feedback; returns those tracks' ids.
    @discardableResult
    func removeUpcomingRadioPicks() -> [ItemID] {
        removeUpcomingRadioPicks(keepingNext: false)
    }

    /// The same, but with `keepingNext` the entry right after the current
    /// one stays when the engine already holds it: what the radio uses when
    /// new sources arrive, so a track about to start is not swapped for no
    /// reason the listener gave.
    @discardableResult
    func removeUpcomingRadioPicks(keepingNext: Bool) -> [ItemID] {
        guard let currentIndex else { return [] }
        var start = currentIndex + 1
        if keepingNext, let held = engineHeldNext, start < queue.count, queue[start].id == held {
            start += 1
        }
        guard start < queue.count else { return [] }
        let upcoming = queue[start...]
        let removed = upcoming.filter { $0.reason != nil }
        guard !removed.isEmpty else { return [] }
        queue = Array(queue[..<start]) + upcoming.filter { $0.reason == nil }
        preloadNext()
        return removed.map(\.track.id)
    }

    func playNext(_ tracks: [Track]) {
        guard let tracks = playableNow(tracks) else { return }
        guard let currentIndex, hasTrack else {
            play(tracks, context: QueueContext(.other, title: "Up Next"))
            return
        }
        let entries = tracks.map { QueueEntry(track: $0) }
        addedIDs.formUnion(entries.map(\.id))
        queue.insert(contentsOf: entries, at: currentIndex + 1)
        if isShuffled, var order = originalOrder {
            let at = order.firstIndex(of: queue[currentIndex].id).map { $0 + 1 } ?? order.count
            order.insert(contentsOf: entries.map(\.id), at: at)
            originalOrder = order
        }
        queueChanged()
    }

    func addToQueue(_ tracks: [Track]) {
        guard let tracks = playableNow(tracks) else { return }
        guard hasTrack else {
            play(tracks, context: QueueContext(.other, title: "Up Next"))
            return
        }
        let entries = tracks.map { QueueEntry(track: $0) }
        addedIDs.formUnion(entries.map(\.id))
        queue.append(contentsOf: entries)
        if isShuffled { originalOrder?.append(contentsOf: entries.map(\.id)) }
        queueChanged()
    }

    // MARK: Transport

    func togglePlayPause() {
        if isPlaying { pause() } else { resume() }
    }

    func resume() {
        guard let currentIndex else { return }
        // A deadline that passed while paused (the iPhone's ticks rest
        // then): the timer is over, not a reason to stop again at once.
        if let sleepDeadline, sleepDeadline <= Date() { endSleep() }
        handSince = Date()
        // Nothing in the engine (the queue ended, or an error stopped it):
        // load the current entry again.
        if playing == nil || (playingElsewhere == nil && !engineHasItem) {
            load(currentIndex, play: true)
            return
        }
        wantsToPlay = true
        homeWaitPlays = true
        if playingElsewhere != nil { remoteDo { try await $0.resume() } } else { engineResume() }
    }

    func pause() {
        wantsToPlay = false
        homeWaitPlays = false
        if playingElsewhere != nil { remoteDo { try await $0.pause() } } else { enginePause() }
    }

    func next() {
        guard let currentIndex else { return }
        // Repeat One repeats a track that ends, not one that is skipped.
        if let next = indexAfter(currentIndex, wrapping: wraps) {
            load(next, play: true)
        } else {
            queueEnded()
        }
    }

    /// Back to the start of the track after 3 s, else the track before.
    func previous() {
        guard let currentIndex else { return }
        if elapsed > 3 || (currentIndex == 0 && repeatMode != .all) {
            // Also the place kept for a song that waits (`waitingPlace`).
            seek(to: 0)
            if playing == nil { load(currentIndex, play: true) }
        } else if currentIndex > 0 {
            goBack(to: currentIndex - 1)
        } else {
            goBack(to: queue.count - 1)
        }
    }

    func seek(to seconds: TimeInterval) {
        guard playing != nil || waitingPlace != nil else { return }
        let upper = duration > 0 ? duration : max(seconds, 0)
        let target = max(0, min(seconds, upper))
        elapsed = target
        if playing == nil {
            waitingPlace = target
            return
        }
        // Back to its start by hand: no fade in again.
        playing?.fadesIn = false
        handSince = Date()
        if playingElsewhere != nil { remoteDo { try await $0.seek(to: target) } } else { engineSeek(to: target) }
    }

    func skip(to entry: QueueEntry) {
        guard let index = queue.firstIndex(where: { $0.id == entry.id }) else { return }
        if let offline, !offline.canPlay(entry.track.id) {
            showError(OfflineText.notOnPhone(entry.track))
            return
        }
        if let currentIndex, index < currentIndex {
            goBack(to: index)
        } else {
            load(index, play: true)
        }
    }

    func toggleShuffle() {
        guard let currentIndex, queue.indices.contains(currentIndex) else { return }
        let head = Array(queue[...currentIndex])
        var upcoming = Array(queue[(currentIndex + 1)...])
        if isShuffled {
            // Back to the order it had: what is still to come, in album or
            // playlist order again.
            if let order = originalOrder {
                var rank: [UUID: Int] = [:]
                for (position, id) in order.enumerated() { rank[id] = position }
                upcoming = upcoming.enumerated()
                    .sorted { a, b in
                        let ra = rank[a.element.id] ?? Int.max
                        let rb = rank[b.element.id] ?? Int.max
                        return ra != rb ? ra < rb : a.offset < b.offset
                    }
                    .map { $0.element }
            }
            originalOrder = nil
            isShuffled = false
        } else {
            originalOrder = queue.map(\.id)
            upcoming.shuffle()
            isShuffled = true
        }
        queue = head + upcoming
        queueChanged()
    }

    /// off → all → one → off.
    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    /// Nothing loaded, nothing queued. Each platform's AudioPlayer adds
    /// what its system shows of the player.
    func stop() {
        // Before the remote lets go: the song ends where the remote last
        // said, not where this device's engine left it.
        let finished = finishCurrent()
        // Stopped here and there: a switch of account, a sign-out.
        if let remote = playingElsewhere {
            endRemote()
            Task { await remote.stop() }
        }
        wantsToPlay = false
        engineHalt()
        currentIndex = nil
        waitingPlace = nil
        queue = []
        context = nil
        elapsed = 0
        duration = 0
        isShuffled = false
        originalOrder = nil
        endSleep()
        deliver(finished)
    }

    /// Accounts turned on or off (AccountStores.reopen): every id in the
    /// queue mapped to the new set's form (tagged with several on, bare
    /// with one), the places and the play kept, so the music plays on.
    /// A song of an account going off leaves the queue; when it is the
    /// one playing, the music stops (docs/MULTI-SERVER.md section 8).
    func retag(_ map: (ItemID) -> ItemID?) {
        func mapped(_ id: ItemID) -> ItemID { map(id) ?? id }
        let kept = queue.compactMap { entry -> QueueEntry? in
            guard map(entry.track.id) != nil else { return nil }
            return entry.retagged(entry.track.retagged(mapped))
        }
        if let current, !kept.contains(where: { $0.id == current.id }) {
            stop()
            return
        }
        let currentID = current?.id
        queue = kept
        currentIndex = currentID.flatMap { id in kept.firstIndex { $0.id == id } }
        let keptIDs = Set(kept.map(\.id))
        originalOrder = originalOrder?.filter { keptIDs.contains($0) }
        addedIDs = addedIDs.intersection(keptIDs)
        playedCopy = playedCopy.compactMapValues { copy in map(copy.id).map { _ in copy.retagged(mapped) } }
        if var playing, let entry = kept.first(where: { $0.id == playing.entry.id }) {
            playing.entry = entry
            playing.copyID = playing.copyID.flatMap(map)
            playing.playlistID = playing.playlistID.map(mapped)
            playing.stationID = playing.stationID.map { Station.retagged(id: $0, mapped) }
            self.playing = playing
        }
        if let context {
            let kind: QueueContext.Kind = switch context.kind {
            case let .album(id): .album(mapped(id))
            case let .artist(id): .artist(mapped(id))
            case let .playlist(id): .playlist(mapped(id))
            case let .radio(station): .radio(station.retagged(mapped))
            default: context.kind
            }
            self.context = QueueContext(kind, title: context.title)
        }
        preloadNext()
    }

    // MARK: Editing Up Next

    /// Offsets into `upNext`. On a station, a song the radio chose and the
    /// listener takes out before it plays is the station's to learn from
    /// (RadioController.removedFromUpcoming), so a loud metal song can be
    /// taken out of a quiet office station before it plays. The swipe, Edit's delete and the menus all come here.
    func removeUpcoming(atOffsets offsets: IndexSet) {
        let base = (currentIndex ?? -1) + 1
        let indices = offsets.map { base + $0 }.filter { queue.indices.contains($0) }.sorted(by: >)
        guard !indices.isEmpty else { return }
        let picks = indices.map { queue[$0] }.filter { $0.reason != nil }.map(\.track.id)
        for index in indices { queue.remove(at: index) }
        if context?.isRadio == true, !picks.isEmpty, let radio {
            isAskingRadio = true
            radio.removedFromUpcoming(picks)
            isAskingRadio = false
        }
        queueChanged()
    }

    /// The radio's picks with these ids, wherever they are after the
    /// current one: what a removal rules out besides the song itself.
    /// Returns those taken out, in their order.
    @discardableResult
    func removeUpcomingRadioPicks(_ ids: Set<ItemID>) -> [ItemID] {
        guard let currentIndex, !ids.isEmpty else { return [] }
        let start = currentIndex + 1
        guard start < queue.count else { return [] }
        let upcoming = queue[start...]
        let removed = upcoming.filter { $0.reason != nil && ids.contains($0.track.id) }
        guard !removed.isEmpty else { return [] }
        queue = Array(queue[..<start]) + upcoming.filter { !($0.reason != nil && ids.contains($0.track.id)) }
        preloadNext()
        return removed.map(\.track.id)
    }

    /// Offsets into `upNext`, as List's onMove gives them.
    func moveUpcoming(fromOffsets source: IndexSet, toOffset destination: Int) {
        let base = (currentIndex ?? -1) + 1
        guard base <= queue.count else { return }
        var upcoming = Array(queue[base...])
        let moving: [Int] = source.filter { upcoming.indices.contains($0) }
        guard !moving.isEmpty else { return }
        let entries = moving.map { upcoming[$0] }
        let target = destination - moving.filter { $0 < destination }.count
        for index in moving.sorted(by: >) { upcoming.remove(at: index) }
        upcoming.insert(contentsOf: entries, at: max(0, min(target, upcoming.count)))
        queue = Array(queue[..<base]) + upcoming
        queueChanged()
    }

    func clearUpcoming() {
        guard let currentIndex else {
            queue = []
            return
        }
        guard currentIndex + 1 < queue.count else { return }
        let cleared = queue[(currentIndex + 1)...].filter { $0.reason != nil }.map(\.track.id)
        queue.removeSubrange((currentIndex + 1)...)
        // On a station its picks go back unheard before it refills
        // (`queueChanged`), or the radio counts them as played.
        if context?.isRadio == true, !cleared.isEmpty { radio?.clearedFromUpcoming(cleared) }
        queueChanged()
    }

    // MARK: For the radio and the screens

    /// An error to show for a moment ("Could not play …").
    func showError(_ message: String) {
        errorMessage = message
        errorGeneration += 1
        let generation = errorGeneration
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, self.errorGeneration == generation else { return }
            self.errorMessage = nil
        }
    }

    /// The lock screen's thumbs, on Apple's platforms (AudioPlayer
    /// overrides it); Linux has none. The radio calls it after the
    /// listener's thumbs; the queue whenever the track or the queue changes.
    func refreshRemoteFeedback() {}

    /// The system's Now Playing, on Apple's platforms (AudioPlayer
    /// overrides it): the song, its place in the queue, its time. Linux's
    /// MPRIS follows the player by itself.
    func publishNowPlaying() {}

    // MARK: Loading

    /// A stream over plain http that PlainHTTPGuard could not clear at
    /// once (a name not looked up lately, or away from home): asked off
    /// the main thread, as a lookup may wait, then the entry plays, or the
    /// listener reads why not, in a refused library call's own words.
    /// Another song chosen meanwhile wins (`homeWait`).
    private func waitForHome(_ url: URL, entry: QueueEntry, at index: Int, play: Bool, fadesIn: Bool) {
        homeWait = entry.id
        homeWaitPlays = play
        Task { [weak self] in
            let refusal = await Task.detached { PlainHTTPGuard.refusal(for: url) }.value
            guard let self, self.homeWait == entry.id, self.queue.indices.contains(index) else { return }
            guard self.queue[index].id == entry.id else {
                // A skip to a song taken out since (a thumbs down chooses
                // the station's next ones again): to the one in its place.
                guard index - 1 == self.currentIndex, !self.queue.contains(where: { $0.id == entry.id }) else { return }
                self.load(index, play: self.homeWaitPlays, fadesIn: fadesIn)
                return
            }
            self.homeWait = nil
            if let refusal {
                if !self.fallBackToKept(entry, at: index, play: self.homeWaitPlays) { self.showError(refusal) }
            } else {
                self.load(index, play: self.homeWaitPlays, fadesIn: fadesIn)
            }
        }
    }

    /// A new queue whose first song waits for `waitForHome`: the song
    /// before stops now and this one shows, paused, or that one would play
    /// on under a player that shows nothing and stops nothing. Refused, it
    /// stays so, and Play asks again.
    private func showWaiting(_ entry: QueueEntry, at index: Int, play: Bool) {
        let finished = finishCurrent()
        if playingElsewhere != nil { remoteDo { try await $0.pause() } } else { engineHalt() }
        currentIndex = index
        wantsToPlay = play
        isPlaying = false
        elapsed = 0
        duration = entry.track.duration
        waitingPlace = 0
        deliver(finished)
        publishNowPlaying()
        refreshRemoteFeedback()
    }

    /// Make `index` the current entry, from its start, in a fresh engine.
    /// `fadesIn`: the song before ended by itself (Crossfade).
    func load(_ index: Int, play: Bool, fadesIn: Bool = false) {
        guard queue.indices.contains(index) else { return }
        homeWait = nil
        // Left while it waited: a start that never came is judged now,
        // before the next song's address is asked.
        _ = qualitySteps.waitEnded(Date())
        // Offline, a song not on the device cannot play: the next one that
        // is, in its place; none, and the music stops here.
        guard let start = playableIndex(from: index) else {
            noMorePlayable()
            return
        }
        if start != index, let device = playsOn, copyThere(queue[index]) == nil {
            showError(PlayOn.notThere(queue[index].track, on: device, server))
        }
        let entry = queue[start]
        let playSessionID = UUID().uuidString
        guard let url = address(of: entry, playSessionID: playSessionID) else {
            if let server {
                if currentIndex == nil { showWaiting(entry, at: start, play: play) }
                waitForHome(server.streamURL(for: entry.track, quality: streamingQuality, playSessionID: playSessionID),
                            entry: entry, at: start, play: play, fadesIn: fadesIn)
            } else {
                showError("Not signed in to a server.")
            }
            return
        }
        let place = playing == nil && start == currentIndex ? waitingPlace : nil
        waitingPlace = nil
        let finished = finishCurrent()
        if playingElsewhere != nil {
            remoteLoad(from: start, at: 0, play: play)
        } else {
            // Before the engine is told: what it waits for from here is
            // this song's start, never the middle of the one left (a skip
            // is not a slow network, `bufferingChanged`).
            songSince = Date()
            engineReplace(with: url, entry: entry, playSessionID: playSessionID, play: play)
        }
        wantsToPlay = play
        begin(entry, at: start, playSessionID: playSessionID, fadesIn: fadesIn)
        if playingElsewhere == nil { engineStart(play) }
        deliver(finished)
        checkRadioSupply()
        if let place, place > 1 { seek(to: place) }
    }

    /// Back to an entry before the current one. Going back is not "not
    /// this": the station is not told the track left was skipped, which
    /// would drop it from Up Next and count against its artist.
    private func goBack(to index: Int) {
        // Offline, back to the nearest song before it that is on the
        // device; none, and the song playing starts again.
        guard let target = playableIndex(atOrBefore: index) else {
            if playing != nil {
                seek(to: 0)
            } else if let currentIndex {
                load(currentIndex, play: true)
            }
            return
        }
        isGoingBack = true
        load(target, play: true)
        isGoingBack = false
    }

    /// `entry` is current now, already the engine's: loaded by `load`, or
    /// moved on to by the engine itself (gapless), which is never by hand.
    func begin(_ entry: QueueEntry, at index: Int, playSessionID: String, fadesIn: Bool = true) {
        // The song before, while `currentIndex` is still its.
        let before = currentTrack
        currentIndex = index
        var playlistID: ItemID?
        if case let .playlist(id) = context?.kind, !addedIDs.contains(entry.id) { playlistID = id }
        playing = Playing(entry: entry, playSessionID: playSessionID, stationID: context?.station?.id,
                          playlistID: playlistID)
        playing?.copyID = playedCopy[entry.id]?.id
        // Never on another device: its own player starts each song at its
        // own volume, and a fade begun there would follow it home.
        playing?.fadesIn = fadesIn && playingElsewhere == nil
            && before.map { Self.crossfades(from: $0, to: entry.track) } == true
        engineBegan()
        takeSound(of: entry)
        elapsed = 0
        duration = entry.track.duration
        engineVolume(level(for: entry.track))
        songSince = Date()
        // Before the preload, so a step back up reaches the next song.
        if playingElsewhere == nil, streams(entry) { qualitySteps.songBegan(songSince) }
        // Still waiting from the song left (Linux's engine never says it
        // stopped): the wait is this song's start now.
        if isBuffering { bufferingChanged(true) }
        preloadNext()
        publishNowPlaying()
        refreshRemoteFeedback()
    }

    /// The entry the engine should hold after the current one, by the
    /// queue and the repeat mode.
    private var entryToPreload: QueueEntry? {
        // End of Song: nothing held, so the song ends by itself and
        // `entryEnded` stops there.
        guard !repeatsOne, sleepChoice != .endOfSong, let currentIndex, playing != nil,
              let next = indexAfter(currentIndex, wrapping: wraps) else { return nil }
        return queue[next]
    }

    /// Repeat All goes round, unless the sleep timer waits for the end.
    private var wraps: Bool { repeatMode == .all && sleepChoice != .endOfQueue }
    /// And Repeat One goes on to the next: the song would never reach it.
    var repeatsOne: Bool { repeatMode == .one && sleepChoice != .endOfQueue }

    /// The engine is told the next entry whenever it may have changed (an
    /// edit, shuffle, repeat, the radio choosing again).
    func preloadNext() {
        if playingElsewhere != nil { remoteQueueChanged() } else { enginePreload(entryToPreload) }
    }

    /// Each engine's, when `address(of:)` gave its preload none: a stream
    /// over plain http that PlainHTTPGuard could not clear at once. Asked
    /// off the main thread, as `waitForHome` does, then the entry is held
    /// if it is still the next; without it the gapless move was a gap.
    /// Refused, nothing is said: `load` says it at the song's own turn.
    func askHomeForPreload(_ entry: QueueEntry, playSessionID: String) {
        guard let server, preloadWait != entry.id else { return }
        // The copy that plays, whose server was refused (`chooseCopy`).
        let url = server.streamURL(for: playedAs(entry).track, quality: streamingQuality, playSessionID: playSessionID)
        preloadWait = entry.id
        Task { [weak self] in
            let home = await Task.detached { PlainHTTPGuard.mayFetch(url) }.value
            guard let self, self.preloadWait == entry.id else { return }
            // Still set while it is asked again: once a wait, never a loop.
            if home, self.playingElsewhere == nil, self.entryToPreload?.id == entry.id { self.preloadNext() }
            self.preloadWait = nil
        }
    }

    /// Nil while a Jellyfin client plays the queue: it tells the server itself.
    var reportingServer: (any MusicServer)? { playingElsewhere?.reportsItself == true ? nil : server }
    /// Where the song is for the reports: elsewhere, as the remote last said.
    private var reportPosition: TimeInterval { playingElsewhere == nil ? position : elapsed }

    /// Where the entry's song is: its file when it is on the device and
    /// as good as the stream (`keptFile(for:)`), else the server's stream.
    /// Nil signed out, and nil where the stream would
    /// carry the account's token over plain http and PlainHTTPGuard cannot
    /// say at once that this device is on the server's network: AVPlayer
    /// and GStreamer fetch it themselves, past the transport's own check.
    /// `load` then waits for the answer, and so does a preload
    /// (`askHomeForPreload`).
    /// ponytail: a stream handed over at home keeps being fetched (range
    /// requests, the preload) after the device moves; asked again at the
    /// next song.
    func address(of entry: QueueEntry, playSessionID: String) -> URL? {
        let entry = chooseCopy(entry)
        costAsked = isNetworkExpensive
        if let file = keptFile(for: entry) {
            streamedPastKept.remove(entry.id)
            noteSound(of: entry, keptAt: offline?.manifest.file(entry.track.id)?.quality)
            return file
        }
        if offline?.localURL(for: entry.track.id) != nil {
            streamedPastKept.insert(entry.id)
        } else {
            streamedPastKept.remove(entry.id)
        }
        let quality = streamingQuality
        noteSound(of: entry, streamedAt: quality)
        guard let url = server?.streamURL(for: entry.track, quality: quality, playSessionID: playSessionID),
              PlainHTTPGuard.mayFetchNow(url) else { return nil }
        return url
    }

    /// The kept file the entry plays from; nil when it streams. Kept
    /// plays at once and costs no data, which the phone wants on the
    /// mobile network and offline. But Keep saves at High by default (AAC
    /// 256), so a machine on a network that costs nothing heard its most
    /// played songs converted while it asked for Original (noticed on
    /// Linux). So a copy lower than the stream (`DownloadQuality.isBelow`)
    /// streams instead, online on such a network, until that stream fails
    /// once (`fallBackToKept`). The stream's quality there is the target
    /// itself: Adjust to the Connection steps down only where data costs.
    private func keptFile(for entry: QueueEntry) -> URL? {
        guard let offline, let file = offline.localURL(for: entry.track.id) else { return nil }
        guard !offline.isOffline, !isNetworkExpensive, !streamFailed.contains(entry.id),
              offline.manifest.file(entry.track.id)?.quality.isBelow(streamQuality) == true else { return file }
        return nil
    }

    /// Whether the engine was given `entry` as a stream: what
    /// `address(of:)` chose then, not what it would choose on the network
    /// now, since the engine plays on what it was given.
    private func streams(_ entry: QueueEntry) -> Bool {
        let entry = playedAs(entry)
        return offline?.localURL(for: entry.track.id) == nil || streamsPastKept(entry)
    }

    /// Several accounts on: the copy of the entry's song that plays
    /// (LibraryMerge.pick, docs/MULTI-SERVER.md section 4), kept for the
    /// entry; the entry as it is when the song shown wins or has no other
    /// copy. Asked again at each address, so a song after a server went
    /// silent plays from another. The entry playing keeps the copy it
    /// began with: its reports go to that one server. `here` is false for
    /// a TV or a speaker, which cannot play this device's files.
    func chooseCopy(_ entry: QueueEntry, here: Bool = true) -> QueueEntry {
        guard playing?.entry.id != entry.id else { return playedAs(entry) }
        playedCopy[entry.id] = nil
        // On a server's own player: that server's copy (PlayOn.swift).
        if playsOn?.ids.tag != nil, let there = copyThere(entry) {
            if there.track.id != entry.track.id { playedCopy[entry.id] = there.track }
            return there
        }
        guard let merged = server as? MergedServer, let copies = library?.copyTracks(of: entry.track.id),
              let pick = LibraryMerge.pick(copies, original: streamingQuality == .original,
                                           kept: { here && self.offline?.localURL(for: $0.id) != nil },
                                           answers: { self.offline?.answers($0.id) ?? true },
                                           address: { merged.member(for: $0.id)?.credentials.serverURL }),
              pick.id != entry.track.id else { return entry }
        playedCopy[entry.id] = pick
        return entry.retagged(pick)
    }

    /// The entry as it plays: with the copy chosen for it, else itself.
    func playedAs(_ entry: QueueEntry) -> QueueEntry {
        playedCopy[entry.id].map(entry.retagged) ?? entry
    }

    /// `entry` was last given as a stream although a copy is kept.
    func streamsPastKept(_ entry: QueueEntry) -> Bool { streamedPastKept.contains(entry.id) }

    /// The entry at `index` was streamed past its kept copy and the stream
    /// failed, stalled offline (AudioPlayer's `watchOfflineStall`), or was
    /// refused: the copy plays rather than the song being passed over.
    /// Mid-song it takes the stream's place as the same play, from where
    /// the stream was (its session, its reports, what was heard), the way
    /// Play Here takes a song back (PlayOn.swift): counted once. Refused
    /// before it began, the copy simply loads. False when it had no copy.
    func fallBackToKept(_ entry: QueueEntry, at index: Int, play: Bool) -> Bool {
        guard streamedPastKept.contains(entry.id) else { return false }
        streamFailed.insert(entry.id)
        guard playingElsewhere == nil, let playing, playing.entry.id == entry.id,
              let url = address(of: entry, playSessionID: playing.playSessionID) else {
            load(index, play: play)
            return true
        }
        let position = elapsed
        engineReplace(with: url, entry: entry, playSessionID: playing.playSessionID, play: play)
        takeSound(of: entry)
        wantsToPlay = play
        engineStart(play)
        if position > 1 { seek(to: position) }
        preloadNext()
        return true
    }

    /// The network began or stopped costing data (each AudioPlayer, and
    /// OfflineStore's `pathChanged`): the next song held is asked again.
    /// A stream held where data now costs takes the mobile quality, or the
    /// kept copy; a copy held where data is free now may stream better
    /// (`keptFile(for:)`). Nothing when the cost is what it was when last
    /// asked, so every caller may call it freely.
    func networkCostChanged() {
        guard let costAsked, costAsked != isNetworkExpensive else { return }
        self.costAsked = isNetworkExpensive
        askNextAgain()
    }

    /// Now Playing's "Lossless": the song playing is heard lossless here,
    /// as the engine was given it (Lossless.heard), not as the quality is
    /// now. Never while it plays elsewhere.
    var playsLossless: Bool { losslessHere && playsOn == nil && current != nil }
    private(set) var losslessHere = false
    /// The entries last given to the engine lossless, the one held next
    /// among them: its quality may differ from the one playing.
    @ObservationIgnored private var givenLossless: Set<UUID> = []

    /// What `entry`'s address gives the engine, at `address(of:)`: kept at
    /// `keptAt`, or streamed at `streamedAt`. Kept until it plays: the
    /// entry held next may be the one playing (Repeat All on one song).
    func noteSound(of entry: QueueEntry, streamedAt: StreamQuality? = nil, keptAt: DownloadQuality? = nil) {
        let lossless = Lossless.heard(entry.track.container, streamedAt: streamedAt, keptAt: keptAt)
        if lossless { givenLossless.insert(entry.id) } else { givenLossless.remove(entry.id) }
    }

    /// `entry` plays now as its address gave it: at `begin`, or given
    /// again by Play Here (PlayOn.swift).
    func takeSound(of entry: QueueEntry) {
        let lossless = givenLossless.remove(entry.id) != nil
        if losslessHere != lossless { losslessHere = lossless }
    }

    /// What the next stream is asked at: the target, `streamQuality`, or
    /// lower while the network is too slow for it (QualitySteps).
    ///
    /// Only on a network that costs data: on Wi-Fi it stepped down to
    /// very poor quality for a whole morning. And never
    /// down to Opus by itself: Efficient is not yet heard on a phone, so
    /// the floor is Low, what every server and player is known to play;
    /// Efficient is for whoever chooses it.
    var streamingQuality: StreamQuality {
        guard settings.adjustsToConnection, isNetworkExpensive else {
            qualitySteps.reset()
            return streamQuality
        }
        return qualitySteps.quality(for: streamQuality, opus: false)
    }

    /// The engine began or stopped waiting for the network. A wait that
    /// is not the network's speed is not told: paused, offline, a kept
    /// file, another device playing, or just after a seek or a resume by
    /// hand. Mid-song is a few seconds after the song began and before its
    /// last few: at AVQueuePlayer's handover the engine may wait a moment
    /// before the queue has followed it, which is the next song's start.
    func bufferingChanged(_ waiting: Bool, now: Date = Date()) {
        let stepped: Bool
        if waiting {
            guard settings.adjustsToConnection, isNetworkExpensive, wantsToPlay, playingElsewhere == nil,
                  offline?.isOffline != true,
                  !engineFetchesNext,
                  let entry = current, streams(entry),
                  now.timeIntervalSince(handSince) >= Self.settled else { return }
            let midSong = now.timeIntervalSince(songSince) >= Self.settled
                && (duration <= 0 || elapsed < duration - Self.settled)
            stepped = qualitySteps.waitBegan(now, midSong: midSong)
        } else {
            stepped = qualitySteps.waitEnded(now)
        }
        // ponytail: the song that waited plays on at its quality, so the
        // first stall is still heard: a converted MP3 (Navidrome, Plex) has
        // no ranges to reload it from at its place. Where the server can
        // start a stream part-way (`transcodeOffset`, Jellyfin's HLS),
        // reloading the current song lower would spare that.
        if stepped { askNextAgain() }
    }

    /// The network changed (OfflineStore, through each AudioPlayer): the
    /// target again, and the next song held asked again with it.
    /// A next song held as a stream past its kept copy is asked again too:
    /// offline, or on a network that costs, the copy is the one to hold.
    func networkChanged() {
        let heldPastKept = entryToPreload.map { streamedPastKept.contains($0.id) } ?? false
        guard qualitySteps.down > 0 || heldPastKept else { return }
        qualitySteps.reset()
        askNextAgain()
    }

    /// The next song the engine holds, asked for again at the quality now:
    /// both engines keep one whose entry has not changed. On Linux one
    /// GStreamer has already taken (a moment before the song ends) stays
    /// as it was asked.
    private func askNextAgain() {
        guard playingElsewhere == nil else { return }
        enginePreload(nil)
        preloadNext()
    }

    /// Offline, the next song that is on the device: once round the queue
    /// at most (the kit's QueueWalk, tested there).
    private func indexAfter(_ index: Int, wrapping: Bool) -> Int? {
        guard let offline, offline.isOffline || offline.hasSilent else {
            return QueueWalk.next(after: index, count: queue.count, wrapping: wrapping) { _ in true }
        }
        return QueueWalk.next(after: index, count: queue.count, wrapping: wrapping) { at in
            offline.canPlay(queue[at].track.id)
        }
    }

    /// `tracks` as far as they can play now: offline, those on the device;
    /// nil, and why, briefly, when none of them can.
    private func playableNow(_ tracks: [Track]) -> [Track]? {
        guard !tracks.isEmpty else { return nil }
        guard let offline, offline.isOffline else { return tracks }
        let here = tracks.filter { offline.canPlay($0.id) }
        guard !here.isEmpty else {
            showError(tracks.count == 1 ? OfflineText.notOnPhone(tracks[0]) : OfflineText.noneOnPhone)
            return nil
        }
        return here
    }

    /// `index`, or offline the first entry from it on that is on the device.
    private func playableIndex(from index: Int) -> Int? {
        guard passesOver else { return index }
        return (index..<queue.count).first { canPlay(queue[$0]) }
    }

    /// `index`, or offline the last entry up to it that is on the device.
    private func playableIndex(atOrBefore index: Int) -> Int? {
        guard passesOver else { return index }
        guard queue.indices.contains(index) else { return nil }
        return stride(from: index, through: 0, by: -1).first { canPlay(queue[$0]) }
    }

    /// Songs are passed over: offline, with a server silent, or on a
    /// server's own player with several accounts on (`copyThere`).
    private var passesOver: Bool {
        offline?.isOffline == true || offline?.hasSilent == true || playsOn?.ids.tag != nil
    }

    private func canPlay(_ entry: QueueEntry) -> Bool {
        offline?.canPlay(entry.track.id) != false && copyThere(entry) != nil
    }

    /// Offline, nothing from here on is on the device: the music stops
    /// where it is, and says why.
    private func noMorePlayable() {
        let finished = finishCurrent()
        wantsToPlay = false
        engineHalt()
        deliver(finished)
        if offline?.isOffline != true, let device = playsOn, device.ids.tag != nil {
            showError(PlayOn.nothingFurther(on: device, server))
        } else {
            showError(OfflineText.nothingFurther)
        }
    }

    /// The engine's one volume: the listener's level times the server's
    /// loudness for the song (Jellyfin's NormalizationGain, a Subsonic
    /// server's ReplayGain), which is only ever softer, since an engine
    /// cannot go above 1.
    func level(for track: Track) -> Double {
        volume * effectsLevel(for: track)
    }

    /// `level(for:)` without the listener's volume: the song's gain, the
    /// sleep timer's fade and the crossfade. Linux keeps these apart from
    /// the listener's volume, which there is the desktop's own per-app
    /// volume (Linux/App/AudioPlayer.swift): normalising is not the mixer's.
    func effectsLevel(for track: Track) -> Double {
        let level = sleepFadeLevel * crossfadeLevel
        guard settings.normalizeVolume, let gain = gain(for: track) else { return level }
        return level * min(1, pow(10, gain / 20))
    }

    /// The song's gain, or its album's while the album is heard as one: in
    /// order from its own page, or a queue of that album alone. Track gain
    /// there would bring the loud songs down and leave the quiet ones, and
    /// the album would flatten; Finamp does the same. No switch: Normalize Volume does what fits.
    func gain(for track: Track) -> Double? {
        let albumGain = track.albumNormalizationGain
            ?? track.albumID.flatMap { library?.album(id: $0)?.normalizationGain }
        // Stops at the first other album: asked on every tick, and a
        // shuffled library is 20 000 songs.
        let oneAlbum = track.albumID != nil && queue.allSatisfy { $0.track.albumID == track.albumID }
        return Self.gain(for: track, albumGain: albumGain, context: context, isShuffled: isShuffled,
                         queueIsItsAlbum: oneAlbum)
    }

    /// `gain(for:)`'s rule, without the store, for QueueCheck.
    static func gain(for track: Track, albumGain: Double?, context: QueueContext?, isShuffled: Bool,
                     queueIsItsAlbum: Bool) -> Double? {
        guard let albumGain, let album = track.albumID else { return track.normalizationGain }
        let inOrder: Bool = {
            guard case let .album(id)? = context?.kind else { return false }
            return id == album && !isShuffled
        }()
        return inOrder || queueIsItsAlbum ? albumGain : track.normalizationGain
    }

    /// Settings' Crossfade: the song's last half of it fades out and the
    /// next one's first half fades in, on the engine's own ticks. One
    /// engine plays one song at a time, so the two do not overlap.
    private var crossfadeLevel: Double {
        let half = Double(settings.crossfade) / 2
        // Playing elsewhere, the device has the volume (Play On): no fade.
        guard half > 0, playingElsewhere == nil, let playing, duration > 0 else { return 1 }
        var level = 1.0
        if playing.fadesIn { level = elapsed / half }
        if let next = entryToPreload, Self.crossfades(from: playing.entry.track, to: next.track) {
            // Silent a tick (half a second, both players) before the end:
            // the last tick's level would otherwise carry into the next
            // song's first moment, before `begin` turns it down.
            level = min(level, (duration - elapsed - 0.5) / half)
        }
        return max(0, min(1, level))
    }

    /// Songs that follow each other on their album never fade: gapless
    /// albums are the point of Hemony. Of the same album without track
    /// numbers, neither, to be safe; shuffled, they do.
    static func crossfades(from song: Track, to next: Track) -> Bool {
        guard let album = song.albumID, album == next.albumID else { return true }
        guard let number = song.trackNumber, let nextNumber = next.trackNumber else { return false }
        let disc = song.discNumber ?? 1, nextDisc = next.discNumber ?? 1
        let follows = nextDisc == disc ? nextNumber == number + 1 : nextDisc == disc + 1 && nextNumber == 1
        return !follows
    }

    private func queueChanged() {
        preloadNext()
        publishNowPlaying()
        checkRadioSupply()
    }

    /// A station's queue keeps some fifteen tracks ahead, so what is coming
    /// can be seen, and taken out, before it plays: below
    /// `RadioController.refillBelow`, the radio is asked for more.
    func checkRadioSupply() {
        guard context?.isRadio == true, !isAskingRadio, let currentIndex,
              queue.count - currentIndex - 1 < RadioController.refillBelow else { return }
        isAskingRadio = true
        radio?.playerNeedsMore()
        isAskingRadio = false
    }

    /// A station plays for hours; the played part of its queue is kept to
    /// the last hundred or so.
    private func trimLongRadioHistory() {
        guard context?.isRadio == true, let currentIndex, currentIndex > 200 else { return }
        let drop = currentIndex - 100
        // The index first: it is never past the end of the queue.
        self.currentIndex = currentIndex - drop
        queue.removeFirst(drop)
    }

    // MARK: Ending

    /// The current entry stops being current: the server is told, and what
    /// was heard is returned for `deliver` (called once the next entry is
    /// set up, so the radio sees the queue as it now is).
    func finishCurrent() -> Finished? {
        guard var playing else { return nil }
        // Where it stopped and how long it is, as its engine knows, read
        // while the engine still holds it.
        let position = playingElsewhere == nil ? stoppedPosition : elapsed
        let length = playingElsewhere == nil ? playingLength : duration
        self.playing = nil
        playing.stopClock(Date())
        if playing.startSentHere, let server = reportingServer {
            let report = PlaybackReport(trackID: playing.reportID, position: position, isPaused: false,
                                        playSessionID: playing.playSessionID, began: playing.began)
            if let offline, offline.holdsReports(of: report.playSessionID) {
                // Told to the server, after its start, once it answers.
                offline.holdStop(report)
            } else {
                stopReport = Task { [offline = self.offline] in
                    if await !server.report(.stopped, report) { offline?.reportNotTaken(.stopped, report, by: server) }
                }
            }
        } else if playing.nowPlayingSent, !playing.startReported, let server = reportingServer,
                  offline?.holdsReports(of: playing.playSessionID) != true {
            // Ended before it counted: Plex and Navidrome stop showing it
            // as playing now, not at their own timeout (PlaybackEvent.left).
            let report = PlaybackReport(trackID: playing.reportID, position: position, isPaused: false,
                                        playSessionID: playing.playSessionID)
            Task { await server.report(.left, report) }
        }
        guard playing.didPlay else { return nil }
        var track = playing.entry.track
        if track.duration <= 0, length > 0 { track.duration = length }
        // Counted at the server already, it is counted here too.
        return Finished(track: track, listened: playing.heard, stationID: playing.stationID,
                        counts: playing.startReported || counts(playing), replaces: playing.recordedEarly,
                        copyID: playing.copyID)
    }

    /// Paused as the app goes to the background: the iPhone may end it
    /// later without a word, and the song then never ended here. What was
    /// heard so far goes into the history now; played on, that event is
    /// replaced at the song's end by the whole play, so it counts once.
    /// Only the history: the radio and the usage counts hear of it at its end.
    func recordHeardSoFar() {
        guard let playing, playing.didPlay, playing.playingSince == nil,
              playing.startReported || counts(playing) else { return }
        let track = playing.entry.track
        let outcome = PlayOutcome.of(listened: playing.heard, duration: track.duration)
        // Gone to the background twice while paused: one event, the latest.
        if let early = playing.recordedEarly { history.remove(early) }
        let event = PlayEvent(track: track, date: Date(), listened: playing.heard, outcome: outcome,
                              stationID: playing.stationID)
        history.record(event)
        self.playing?.recordedEarly = event
    }

    func deliver(_ finished: Finished?) {
        guard let finished else { return }
        if let early = finished.replaces { history.remove(early) }
        let now = Date()
        let outcome = PlayOutcome.of(listened: finished.listened, duration: finished.track.duration)
        // Heard to the end, partly, or skipped, and whether on a station
        // (Stats). Not while Private Listening is on: then nothing leaves
        // the device.
        if !notCounted.isPrivate {
            Stats.track(.trackEnded, ["outcome": outcome.rawValue, "station": finished.stationID != nil])
        }
        guard finished.counts else { return }
        history.record(PlayEvent(track: finished.track, date: now, listened: finished.listened,
                                 outcome: outcome, stationID: finished.stationID))
        if outcome == .completed {
            library?.notePlayed(finished.copyID ?? finished.track.id, at: now)
        }
        // Only to the station it played on: a track of the station before
        // says nothing about this one. Nor a skip made by going back.
        if let stationID = finished.stationID, let radio, radio.station?.id == stationID,
           !(isGoingBack && outcome == .skipped) {
            radio.trackEnded(finished.track, listened: finished.listened)
        }
    }

    /// Nothing after the current entry.
    private func queueEnded() {
        if context?.isRadio == true {
            // The radio is a few tracks ahead; if it is not, ask once more.
            radio?.playerNeedsMore()
            if let currentIndex, currentIndex + 1 < queue.count {
                load(currentIndex + 1, play: true)
                return
            }
        } else if repeatMode == .off, sleepChoice != .endOfQueue, settings.autoplay, let radio, let last = currentTrack {
            // Music's Autoplay: an album or a playlist plays on as a station
            // from its last track.
            let finished = finishCurrent()
            wantsToPlay = false
            engineHalt()
            deliver(finished)
            radio.autoplay(after: last)
            return
        }
        // The end: the last track stays, paused at its start, as Music leaves it.
        if sleepChoice == .endOfQueue { endSleep() }
        if let currentIndex { load(currentIndex, play: false) }
    }

    // MARK: What the engine says

    /// The engine began or stopped running: the play's clock follows, and
    /// the first moments may count already. True when `played` went now.
    @discardableResult
    func engineRuns(_ running: Bool) -> Bool {
        let now = Date()
        guard running else {
            playing?.stopClock(now)
            return false
        }
        consecutiveFailures = 0
        playing?.startClock(now)
        return reportStartIfNeeded()
    }

    /// What the play button shows; a change goes to the server (paused or
    /// resumed, for its dashboard), unless `played` just went.
    func showPlaying(_ playingNow: Bool, justStarted: Bool) {
        guard isPlaying != playingNow else { return }
        isPlaying = playingNow
        if !justStarted { reportProgress() }
    }

    /// The current entry's stream ended, with nothing after it in the
    /// engine: the next by the repeat mode.
    func entryEnded() {
        guard let currentIndex else { return }
        if sleepChoice == .endOfSong {
            // The song ended by itself, its own fade: the next waits, paused
            // at its start, for the morning.
            endSleep()
            load(indexAfter(currentIndex, wrapping: wraps) ?? currentIndex, play: false)
        } else if repeatsOne {
            load(currentIndex, play: true)
        } else if let next = indexAfter(currentIndex, wrapping: wraps) {
            load(next, play: true, fadesIn: true)
        } else {
            queueEnded()
        }
    }

    /// The current entry could not play; `reason` is its kind
    /// (Stats.playbackFailure), never the song or the error's words.
    func entryFailed(reason: String) {
        // Told twice of one failure while its Plex address is asked again
        // (an engine may say so more than once): once is enough.
        guard let playing, rechecking != playing.entry.id else { return }
        Stats.track(.playbackError, ["reason": reason])
        // The network: is the server still there? If not, offline, and the
        // next song is one on the device.
        if reason == "network" {
            offline?.checkServer()
            // Several on: that song's server is passed over at once, so the
            // next song does not wait on it too; the check sets it right.
            offline?.presumeSilent(playing.reportID)
        }
        if let currentIndex, fallBackToKept(playing.entry, at: currentIndex, play: wantsToPlay) { return }
        showError("Could not play “\(playing.entry.track.name)”.")
        consecutiveFailures += 1
        // Plex signed in at home and now away (or the reverse): the stream
        // had the address the session last spoke to, so the server's
        // addresses are asked again (PlexServer.recheckAddress), also when
        // the music stops here, for the next tap; the next song waits for it.
        let recheck: Task<Void, Never>? = if let plex = plexServer(of: playing.entry), streams(playing.entry) {
            Task { await plex.recheckAddress() }
        } else {
            nil
        }
        // Five in a row is the server or the network, not a file: stop
        // there rather than run through the whole queue.
        guard consecutiveFailures < 5, let currentIndex,
              let next = indexAfter(currentIndex, wrapping: repeatMode == .all), next != currentIndex else {
            let finished = finishCurrent()
            wantsToPlay = false
            engineHalt()
            deliver(finished)
            return
        }
        // Paused (music waiting at launch, HandoffStore), the next waits too.
        guard let recheck else {
            load(next, play: wantsToPlay)
            return
        }
        let failed = playing.entry.id
        rechecking = failed
        Task { [weak self] in
            await recheck.value
            guard let self, self.rechecking == failed else { return }
            self.rechecking = nil
            guard self.playing?.entry.id == failed else { return }
            self.load(next, play: self.wantsToPlay)
        }
    }

    /// The Plex server `entry` streams from, also as a member of merged
    /// accounts; nil on every other server.
    private func plexServer(of entry: QueueEntry) -> PlexServer? {
        if let merged = server as? MergedServer { return merged.member(for: playedAs(entry).track.id) as? PlexServer }
        return server as? PlexServer
    }

    // MARK: The sleep timer

    /// What the timer offers now: End of Queue not on a station.
    var sleepChoices: [SleepChoice] {
        var choices: [SleepChoice] = [15, 30, 45, 60].map { .minutes($0) }
        if hasTrack { choices.append(.endOfSong) }
        if hasTrack, context?.isRadio != true { choices.append(.endOfQueue) }
        return choices
    }

    /// "30 Minutes", "End of Album".
    func sleepTitle(_ choice: SleepChoice) -> String {
        switch choice {
        case .minutes(60): return "1 Hour"
        case let .minutes(minutes): return "\(minutes) Minutes"
        case .endOfSong: return "End of Song"
        case .endOfQueue:
            switch context?.kind {
            case .album: return "End of Album"
            case .playlist: return "End of Playlist"
            default: return "End of Queue"
            }
        }
    }

    /// The listener sets the timer, or turns it off (nil).
    func setSleepTimer(_ choice: SleepChoice?, now: Date = Date()) {
        // What was chosen, coarsely (Stats); a timer ending by itself is
        // not counted.
        Stats.track(.sleepTimerSet, ["value": choice?.statsValue ?? "off"])
        endSleep()
        sleepChoice = choice
        if case let .minutes(minutes) = choice {
            sleepDeadline = now.addingTimeInterval(TimeInterval(minutes * 60))
            sleepLeft = TimeInterval(minutes * 60)
        }
        preloadNext()
    }

    /// On the player's ticks: the volume fades over the timer's last
    /// seconds, and at its deadline the music pauses and the volume is the
    /// listener's again.
    func checkSleep(now: Date = Date()) {
        guard let sleepDeadline else { return }
        let left = sleepDeadline.timeIntervalSince(now)
        let shown = max(0, left.rounded(.up))
        if sleepLeft != shown { sleepLeft = shown }
        guard left <= Self.sleepFade else { return }
        if left > 0 {
            // Paused in the fade, it waits where it was.
            guard isPlaying else { return }
            sleepFadeLevel = left / Self.sleepFade
            if let playing { engineVolume(level(for: playing.entry.track)) }
            return
        }
        // Paused first, then the volume back, so nothing is heard loud.
        if isPlaying { pause() }
        endSleep()
    }

    /// The timer off, without a word to Stats; the volume whole again.
    private func endSleep() {
        guard sleepChoice != nil || sleepDeadline != nil else { return }
        let wasEndOfSong = sleepChoice == .endOfSong
        sleepChoice = nil
        sleepDeadline = nil
        sleepLeft = nil
        sleepFadeLevel = 1
        if let playing { engineVolume(level(for: playing.entry.track)) }
        if wasEndOfSong { preloadNext() }
    }

    // MARK: Telling the server

    /// The one check of Don't Count Plays and Private Listening
    /// (NotCountedStore): a play that does not count is never told to the
    /// server (no `nowPlaying`, `played`, `progress` or `stopped`, so no
    /// play count, no scrobble, no Playback Reporting row) nor kept in the
    /// history. Asked at the moment it would count, so Private Listening
    /// turned on mid-song keeps that song out too.
    func counts(_ playing: Playing) -> Bool {
        notCounted.counts(playing.entry.track, playlistID: playing.playlistID)
    }

    /// The play counted (`played`), once the entry has played long enough
    /// not to be a skip by PlayOutcome's rule. Jellyfin counts the play at
    /// its start report (measured on 12.4, JellyfinClient.reportStart), a
    /// Subsonic server at `scrobble submission=true`: sent at once, every
    /// skip would gain a play count, and the next library load would cancel
    /// that skip in the radio's taste. `reportWhilePlaying` asks again.
    /// Called only while the engine plays, so the first call is also the
    /// moment the entry began: `nowPlaying` goes then.
    @discardableResult
    func reportStartIfNeeded() -> Bool {
        reportNowPlayingIfNeeded()
        guard var playing, !playing.startReported else { return false }
        let now = Date()
        var heard = playing.heard
        if let since = playing.playingSince { heard += max(0, now.timeIntervalSince(since)) }
        // The length deliver() judges the play by.
        var length = playing.entry.track.duration
        if length <= 0 { length = playingLength }
        guard PlayOutcome.of(listened: heard, duration: length) != .skipped else { return false }
        // Not counted: `startReported` stays false, so no progress or stop
        // follows either.
        guard counts(playing) else { return false }
        playing.startReported = true
        playing.startSentHere = reportingServer != nil
        playing.lastProgress = now
        self.playing = playing
        guard let server = reportingServer else { return true }
        let report = PlaybackReport(trackID: playing.reportID, position: reportPosition, isPaused: false,
                                    playSessionID: playing.playSessionID, began: playing.began)
        if let offline, offline.holdsReports(of: report.playSessionID) {
            // Offline: kept, and sent when the server answers, so the play
            // is counted (and scrobbled) all the same.
            offline.holdStart(report)
        } else {
            // Not taken (the server gone without a word, songs on the
            // device playing on): kept as if heard offline.
            Task { [offline = self.offline] in
                if await !server.report(.played, report) { offline?.reportNotTaken(.played, report, by: server) }
            }
        }
        return true
    }

    /// The server's "now playing" as the entry begins to play, before it
    /// counts: a Subsonic server lists it as playing (Jellyfin is told
    /// nothing here). Once an entry; not offline, where nothing would hear
    /// it, and not kept for later, when it would be over.
    private func reportNowPlayingIfNeeded() {
        guard var playing, !playing.nowPlayingReported else { return }
        playing.nowPlayingReported = true
        self.playing = playing
        // Navidrome passes "now playing" on to Last.fm; Plex's timeline
        // counts a play of its own at the end.
        guard counts(playing), let server = reportingServer else { return }
        if let offline, offline.holdsReports(of: playing.playSessionID) { return }
        self.playing?.nowPlayingSent = true
        let report = PlaybackReport(trackID: playing.reportID, position: reportPosition, isPaused: false,
                                    playSessionID: playing.playSessionID)
        Task { await server.report(.nowPlaying, report) }
    }

    func reportProgress() {
        guard let playing, playing.startReported else { return }
        self.playing?.lastProgress = Date()
        guard playing.startSentHere, let server = reportingServer else { return }
        // Offline the server hears of the play when it is back; how far it
        // got on the way is not kept.
        if let offline, offline.holdsReports(of: playing.playSessionID) { return }
        let report = PlaybackReport(trackID: playing.reportID, position: reportPosition,
                                    isPaused: playingElsewhere == nil ? engineIsPaused : !isPlaying,
                                    playSessionID: playing.playSessionID)
        Task { await server.report(.progress, report) }
    }

    /// Every half second while the engine plays: the play counted once it
    /// is not a skip, then the server's progress every 10 s.
    func reportWhilePlaying() {
        guard let playing else { return }
        if !playing.startReported {
            reportStartIfNeeded()
        } else if Date().timeIntervalSince(playing.lastProgress) >= 10 {
            reportProgress()
        }
    }

    // MARK: The engine's (each platform's AudioPlayer overrides these)

    /// Hold `entry` alone, from its start, at `url`; `play` follows in
    /// `engineStart`, once the queue has begun it.
    func engineReplace(with url: URL, entry: QueueEntry, playSessionID: String, play: Bool) {}
    /// Play what `engineReplace` loaded, or hold it paused.
    func engineStart(_ play: Bool) {}
    /// Hold `entry` ready after the current one, for the gapless move; nil
    /// none. Called whenever it may have changed.
    func enginePreload(_ entry: QueueEntry?) {}
    /// The entry the engine has already taken as the next, which the radio
    /// leaves in place (`removeUpcomingRadioPicks(keepingNext:)`).
    var engineHeldNext: UUID? { nil }
    /// False when the engine let go of the current entry by itself.
    var engineHasItem: Bool { true }
    func engineResume() {}
    func enginePause() {}
    /// After `elapsed` is the target.
    func engineSeek(to seconds: TimeInterval) {}
    /// Nothing in the engine: stopped, or nothing more to play.
    func engineHalt() {}
    func engineVolume(_ level: Double) {}
    /// The new current entry's `playing` is set; `elapsed` is still the last.
    func engineBegan() {}
    /// Where the current track is, as exactly as the engine knows: for the
    /// reports.
    var position: TimeInterval { elapsed }
    /// Where the current entry stopped, for its `stopped` report.
    var stoppedPosition: TimeInterval { elapsed }
    /// The current entry's length as the engine found it, for a track whose
    /// server gave none.
    var playingLength: TimeInterval { duration }
    var engineIsPaused: Bool { !isPlaying }
    /// The engine has all of the current song and is fetching the next
    /// one: what it waits for then is not this song's network
    /// (`bufferingChanged`). GStreamer says so; AVQueuePlayer does not.
    var engineFetchesNext: Bool { false }
    /// The mobile network, a hotspot or Low Data Mode; a metered
    /// connection on Linux. Each player's own watch says.
    var isNetworkExpensive: Bool { false }
    /// What the server streams at: the target, which Adjust to the
    /// Connection may stream below (`streamingQuality`).
    var streamQuality: StreamQuality { settings.wifiQuality }
}
