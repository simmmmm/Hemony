// A check of the queue's rules (Jukebox/Player/PlayQueue.swift), the ones
// both players share, run with an engine that does nothing:
// dev/linux-errors.sh runs it after every build (JUKEBOX_CHECK=queue). Next
// and previous, repeat, Play Next and Add to Queue with Up Next's "Then",
// move and remove, shuffle and back, a station chosen again and trimmed,
// the sleep timer, album gain; Linux's volume, the stream's; a few of the
// words every client shares; the letters of Songs, the library's index
// (LibraryIndex.swift); and the names of On Your Hemony's bars
// (YourYearLoader.swift).
// Nothing is sent (Stats off, no server), and nothing is left written: no
// song plays, so none is finished into the history, the settings are a
// suite of the check's own, and what it changes of the machine's own
// defaults goes back after.

import CGst
import Foundation
import JukeboxKit

/// A device elsewhere that takes everything and says nothing.
private final class SilentRemote: RemotePlayer {
    let device = PlayOnDevice(id: "check", name: "Check", kind: .chromecast, address: "")
    var reportsItself: Bool { false }
    var capacity: Int { 1 }
    func load(_ entries: [RemoteEntry], at position: TimeInterval, play: Bool) async throws {}
    func append(_ entries: [RemoteEntry]) async throws {}
    func resume() async throws {}
    func pause() async throws {}
    func seek(to position: TimeInterval) async throws {}
    func setVolume(_ level: Double) async throws {}
    func stop() async {}
    func status() async throws -> RemoteStatus { RemoteStatus() }
}

/// The queue with no engine: every song has an address, none plays.
private final class Bench: PlayQueue {
    /// What the engine was told to hold next, and at what quality.
    var held: UUID?
    var heldAt: StreamQuality?
    /// A network that costs data, where Adjust to the Connection works.
    var costly = false
    override var isNetworkExpensive: Bool { costly }

    /// Streamed, as the queue's own would ask it (`noteSound`).
    override func address(of entry: QueueEntry, playSessionID: String) -> URL? {
        noteSound(of: entry, streamedAt: streamingQuality)
        return URL(fileURLWithPath: "/dev/null")
    }

    override func enginePreload(_ entry: QueueEntry?) {
        held = entry?.id
        heldAt = entry == nil ? nil : streamingQuality
        if let entry { _ = address(of: entry, playSessionID: "held") }
    }

    /// The target, whatever this machine's settings say.
    override var streamQuality: StreamQuality { .original }
}

/// The queue over plain http: the first `unclear` addresses asked for are
/// not cleared at once (PlainHTTPGuard); `away`, the queue's own answer.
private final class WaitingBench: PlayQueue {
    var unclear = 0
    var away = false
    var loaded: UUID?
    var halts = 0
    var seeks: [TimeInterval] = []
    /// The next entry held, and how often any was asked for.
    var held: UUID?
    var preloads = 0

    override func enginePreload(_ entry: QueueEntry?) {
        held = nil
        guard let entry else { return }
        preloads += 1
        if address(of: entry, playSessionID: "held") != nil {
            held = entry.id
        } else {
            askHomeForPreload(entry, playSessionID: "held")
        }
    }

    override func address(of entry: QueueEntry, playSessionID: String) -> URL? {
        if away { return super.address(of: entry, playSessionID: playSessionID) }
        guard unclear == 0 else {
            unclear -= 1
            return nil
        }
        return URL(fileURLWithPath: "/dev/null")
    }

    override func engineReplace(with url: URL, entry: QueueEntry, playSessionID: String, play: Bool) { loaded = entry.id }
    override func engineHalt() { halts += 1; loaded = nil }
    override func engineSeek(to seconds: TimeInterval) { seeks.append(seconds) }
}

enum QueueCheck {
    /// The main actor's tasks run until `done`, three seconds at most.
    private static func settle(_ done: () -> Bool) {
        let end = Date().addingTimeInterval(3)
        while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    }

    static func run() -> Int32 {
        // The settings in a suite of the check's own, wiped after. What the
        // queue and Stats keep in the machine's own defaults (the volume's
        // cubic step, sharing usage) goes back as it was: run after
        // every build, the check left the developer's Hemony at 30 %, with
        // usage sharing and Normalize Volume off.
        let suiteName = "jukebox-queue-check"
        let suite = UserDefaults(suiteName: suiteName) ?? .standard
        let machineKeys = [Stats.key, "volumeIsCubic"]
        let machine = machineKeys.map { UserDefaults.standard.object(forKey: $0) }
        defer {
            for (key, value) in zip(machineKeys, machine) {
                if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            }
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }
        UserDefaults.standard.set(false, forKey: Stats.key)
        var failed: [String] = []
        var checks = 0
        func expect(_ ok: Bool, _ what: String) {
            checks += 1
            if !ok { failed.append(what) }
        }
        func ids(_ entries: [QueueEntry]) -> [ItemID] { entries.map(\.track.id) }
        let tracks = (1...5).map { Track(id: "t\($0)", name: "Song \($0)", duration: 200) }
        let album = QueueContext(.album("a"), title: "Album")
        let q = Bench(settings: AppSettings(defaults: suite), history: HistoryStore())

        // The words every client shares.
        expect([0, 1, 2].map(YourYearLoader.plays) == ["0 plays", "1 play", "2 plays"], "On Your Hemony: 1 play, 2 plays")
        let year = YourYear.make(period: .year, source: .thisDevice,
                                 plays: [YearPlay(trackID: "t1", date: Date(), seconds: 60)], track: { _ in nil })
        expect(YourYearLoader.facts(year) == "1 minute · 1 play", "and 1 minute")
        expect(TimeInterval(187).clock == "3:07" && TimeInterval(1e300).clock == "100000:00:00"
               && LibraryText.length(count: 1, duration: 1e300) == "1 song, 100000 hr 0 min", "a length no song has is still written")

        q.play(tracks, context: album)
        expect(q.currentIndex == 0 && q.upNext.count == 4, "an album starts at its first")
        q.next()
        expect(q.currentIndex == 1, "Next")
        q.previous()
        expect(q.currentIndex == 0, "Previous in the first 3 s goes back")
        q.previous()
        expect(q.currentIndex == 0, "Previous on the first stays")
        q.repeatMode = .all
        q.previous()
        expect(q.currentIndex == 4, "Previous on the first, Repeat All: the last")
        q.next()
        expect(q.currentIndex == 0, "Next on the last, Repeat All: the first")
        q.repeatMode = .off
        q.skip(to: q.queue[4])
        q.next()
        expect(q.currentIndex == 4, "Next on the last: it stays, at its start")
        q.cycleRepeat()
        q.cycleRepeat()
        expect(q.repeatMode == .one, "Repeat: off, all, one")
        q.cycleRepeat()
        expect(q.repeatMode == .off, "and off again")

        // Play Next after the playing song, Add to Queue at the end: only
        // the queued songs at the end come under "Then".
        q.play(tracks, context: album)
        q.playNext([Track(id: "x", name: "X")])
        q.addToQueue([Track(id: "y", name: "Y")])
        expect(ids(q.upNext) == ["x", "t2", "t3", "t4", "t5", "y"], "Play Next, Add to Queue")
        var underThen: [ItemID] = []
        var seenThen = false
        for row in UpNextList.items(current: q.current, upNext: q.upNext, context: q.context,
                                    currentIndex: q.currentIndex, added: q.addedIDs, autoplay: false,
                                    repeatMode: q.repeatMode) {
            if case .then = row { seenThen = true }
            if seenThen, case let .song(entry, _, style, _, _) = row, style == .covered { underThen.append(entry.track.id) }
        }
        expect(underThen == ["y"], "\"Then\": the song added at the end")

        q.moveUpcoming(fromOffsets: [0], toOffset: 3)
        expect(ids(q.upNext) == ["t2", "t3", "x", "t4", "t5", "y"], "Move: before the offset given")
        q.removeUpcoming(atOffsets: [1])
        expect(ids(q.upNext) == ["t2", "x", "t4", "t5", "y"], "Remove")

        // Several picked, found by id: taken out, or moved together.
        let several = Bench(settings: AppSettings(defaults: suite), history: HistoryStore())
        several.play(tracks, startingAt: 1, context: album)
        let picked = Set([several.queue[2].id, several.queue[4].id])
        expect(several.upNextOffsets(picked) == [0, 2], "picked entries: their places in Up Next")
        several.moveUpcoming(fromOffsets: several.upNextOffsets(picked), toOffset: several.upNext.count)
        expect(ids(several.upNext) == ["t4", "t3", "t5"], "moved to the bottom together")
        several.removeUpcoming(atOffsets: several.upNextOffsets(picked))
        expect(ids(several.queue) == ["t1", "t2", "t4"], "and taken out together")

        let order = ids(q.queue)
        q.toggleShuffle()
        expect(q.isShuffled && q.current?.track.id == "t1" && Set(ids(q.queue)) == Set(order),
               "Shuffle keeps the playing song and every other")
        q.toggleShuffle()
        expect(!q.isShuffled && ids(q.queue) == order, "and back to the order it had")

        q.play(tracks, startingAt: 2, context: album, shuffled: true)
        expect(q.isShuffled && q.current?.track.id == "t3" && q.queue.count == 5, "shuffled, from the song asked for")
        q.addToQueue([Track(id: "y", name: "Y")])
        q.toggleShuffle()
        expect(ids(q.upNext) == ["t1", "t2", "t4", "t5", "y"], "unshuffled: the album's order, then what was added")

        // A station: the radio's order, chosen again around what the
        // listener queued, and its played part trimmed on a long evening.
        let station = Station(id: "s", seed: .track("t1"), title: "Song 1 Radio")
        func picks(_ tracks: [Track]) -> [RadioPick] { tracks.map { RadioPick(track: $0, reason: .discovery, score: 1) } }
        q.repeatMode = .one
        q.playRadio(picks(tracks), station: station)
        expect(q.context?.isRadio == true && q.repeatMode == .off && q.currentIndex == 0, "a station: its first, no repeat")
        q.playNext([Track(id: "x", name: "X")])
        let removed = q.removeUpcomingRadioPicks()
        expect(removed == ["t2", "t3", "t4", "t5"] && ids(q.upNext) == ["x"], "chosen again: what was queued stays")
        q.appendRadio(picks((1...250).map { Track(id: "r\($0)", name: "R\($0)") }))
        q.skip(to: q.queue[205])
        let playing = q.current?.id
        q.appendRadio(picks([Track(id: "z", name: "Z")]))
        expect(q.currentIndex == 100 && q.current?.id == playing && q.queue.last?.track.id == "z",
               "a long station keeps the last hundred played")

        // The volume, clamped to 0...1 (it crashed the app once its own
        // didSet set it again under @Observable, 16 November 2026).
        let volume = q.volume
        q.volume = 0.5
        expect(q.volume == 0.5, "Volume 0.5")
        q.volume = 2
        expect(q.volume == 1, "Volume above 1: 1")
        q.volume = -1
        expect(q.volume == 0, "Volume below 0: 0")
        q.volume = volume

        // The sleep timer: a timer of minutes fades over its last seconds
        // and pauses at its deadline, the volume whole again; End of Song
        // holds nothing after the song and waits for it to end; End of
        // Queue beats Repeat All; Off stops nothing. The engine "plays".
        let start = Date()
        let whole = q.level(for: tracks[0])
        q.play(tracks, context: album)
        q.isPlaying = true
        q.setSleepTimer(.minutes(15), now: start)
        q.checkSleep(now: start.addingTimeInterval(14 * 60))
        expect(q.sleepChoice == .minutes(15) && q.sleepLeft == 60 && q.wantsToPlay, "15 minutes: one left after 14")
        q.checkSleep(now: start.addingTimeInterval(15 * 60 - PlayQueue.sleepFade / 2))
        expect(abs(q.level(for: tracks[0]) - whole / 2) < 0.001, "half as loud halfway through its fade")
        q.checkSleep(now: start.addingTimeInterval(15 * 60 + 0.5))
        expect(q.sleepChoice == nil && q.sleepLeft == nil && !q.wantsToPlay && q.level(for: tracks[0]) == whole,
               "at its deadline: paused, the volume whole again")

        q.play(tracks, context: album)
        q.setSleepTimer(.endOfSong)
        expect(q.held == nil, "End of Song: nothing held after the song")
        q.checkSleep(now: start.addingTimeInterval(24 * 3600))
        expect(q.sleepChoice == .endOfSong && q.wantsToPlay, "End of Song waits for the song, however long")
        q.entryEnded()
        expect(q.currentIndex == 1 && !q.wantsToPlay && q.sleepChoice == nil && q.held == q.queue[2].id,
               "and then the next waits, paused, and is held again")

        q.play(tracks, startingAt: 4, context: album)
        q.repeatMode = .all
        q.setSleepTimer(.endOfQueue)
        expect(q.sleepTitle(.endOfQueue) == "End of Album" && q.held == nil, "End of Album: Repeat All does not go round")
        q.entryEnded()
        expect(q.currentIndex == 4 && !q.wantsToPlay && q.sleepChoice == nil, "and at its end it stops there")
        q.play(tracks, startingAt: 3, context: album)
        q.repeatMode = .one
        expect(q.held == nil, "Repeat One holds nothing after the song")
        q.setSleepTimer(.endOfQueue)
        expect(q.held == q.queue[4].id, "End of Album: Repeat One does not stay on the song")
        q.entryEnded()
        expect(q.currentIndex == 4 && q.wantsToPlay, "the next plays")
        q.entryEnded()
        expect(q.currentIndex == 4 && !q.wantsToPlay && q.sleepChoice == nil, "and at the album's end it stops")
        q.entryEnded()
        expect(q.currentIndex == 4 && q.wantsToPlay, "the timer over, Repeat One repeats again")
        q.repeatMode = .off

        q.play(tracks, context: album)
        q.setSleepTimer(.minutes(15), now: start)
        q.setSleepTimer(nil)
        q.checkSleep(now: start.addingTimeInterval(16 * 60))
        expect(q.sleepChoice == nil && q.sleepDeadline == nil && q.wantsToPlay, "Off: nothing stops")
        q.playRadio(picks(tracks), station: station)
        expect(!q.sleepChoices.contains(.endOfQueue), "a station has no end to wait for")
        q.isPlaying = false

        // Crossfade (4 s: 2 out, 2 in), through `level(for:)` as the sleep
        // timer's fade: never between songs that follow each other on
        // their album; across albums the tail fades and the next, come on
        // by itself, fades in; a move by hand cuts.
        let saved = q.settings.crossfade
        q.settings.crossfade = 4
        func song(_ id: String, album: String, _ number: Int) -> Track {
            var track = Track(id: id, name: id, duration: 200)
            track.albumID = album
            track.trackNumber = number
            return track
        }
        let mixed = [song("a1", album: "A", 1), song("a2", album: "A", 2), song("b1", album: "B", 1)]
        q.play(mixed, context: QueueContext(.songs, title: "Songs"))
        q.elapsed = 198.5
        expect(q.level(for: mixed[0]) == whole, "Crossfade: the next on its album, no fade")
        q.entryEnded()
        q.elapsed = 198.5
        expect(abs(q.level(for: mixed[1]) - whole / 2) < 0.001, "across albums: half as loud halfway through its fade")
        q.entryEnded()
        q.elapsed = 1
        expect(q.currentIndex == 2 && abs(q.level(for: mixed[2]) - whole / 2) < 0.001, "and the next fades in")
        q.play(mixed, startingAt: 1, context: QueueContext(.songs, title: "Songs"))
        q.elapsed = 198.5
        q.next()
        q.elapsed = 0
        expect(q.level(for: mixed[2]) == whole, "a skip by hand cuts")
        q.play(mixed, startingAt: 1, context: QueueContext(.songs, title: "Songs"))
        q.isPlaying = true
        q.setSleepTimer(.minutes(15), now: start)
        q.elapsed = 198.5
        q.checkSleep(now: start.addingTimeInterval(15 * 60 - PlayQueue.sleepFade / 2))
        expect(abs(q.level(for: mixed[1]) - whole / 4) < 0.001, "the sleep timer's fade and the crossfade together")
        q.setSleepTimer(nil)
        q.isPlaying = false
        // Playing on another device, the device has the volume: no fade.
        q.play(mixed, startingAt: 1, context: QueueContext(.songs, title: "Songs"))
        q.playingElsewhere = SilentRemote()
        q.elapsed = 198.5
        expect(q.level(for: mixed[1]) == whole, "Crossfade: none while it plays elsewhere")
        q.playingElsewhere = nil
        q.settings.crossfade = saved

        q.stop()
        expect(q.queue.isEmpty && !q.hasTrack && q.context == nil, "Stop")

        // Linux's gapless handover (AudioPlayer.swift): GStreamer took the
        // next address before the loaded song's own start was heard (a
        // short song, all fetched at once). That start is still the loaded
        // song's; only the one after it is the next's.
        let handover = Handover()
        handover.loaded()
        handover.offer("next")
        _ = handover.take()
        expect(!handover.started() && handover.started(), "a short song's own start is not the next one's")
        // Stopping, the engine is given nothing: the two would wait for
        // each other.
        handover.offer("next")
        var given: [String] = []
        handover.whileStopping { handover.give { given.append($0) } }
        expect(given.isEmpty && !handover.wasTaken(), "no address is given to an engine that is stopping")
        handover.give { given.append($0) }
        expect(given == ["next"], "and one is once it has stopped")

        // Songs added on the server play without a relaunch: back at the
        // window, a library read a while ago is read again
        // (LibraryStore.refreshIfStale); one just read, or not yet, is not.
        let now = Date()
        expect(LibraryStore.isStale(now.addingTimeInterval(-LibraryStore.staleAfter), now: now),
               "a library read a while ago is read again")
        expect(!LibraryStore.isStale(now.addingTimeInterval(-60), now: now), "nor one read a minute ago")
        expect(!LibraryStore.isStale(nil, now: now), "nor one not read yet")

        // Songs' letters, made with the index: the letters each title has
        // by itself, "The" skipped, accents folded, "#" last.
        let titles = ["The Beatles", "Ångström", "1999", "Дорога", "apple", "Zoo", " Blue"]
        let lettered = LibraryIndex(tracks: titles.map { Track(id: $0, name: $0, duration: 200) },
                                    albums: [], artists: [], genres: [])
        expect(lettered.titleSections.map(\.letter) == ["A", "B", "Z", "#"], "Songs: A to Z, then #")
        expect(lettered.titleSections.allSatisfy { section in
            section.positions.allSatisfy { LibraryIndex.sectionLetter(titles[$0]) == section.letter }
                && section.positions == lettered.tracksByTitle.filter { section.positions.contains($0) }
        }, "Songs: each under its own letter, in the titles' order")
        expect(lettered.titleSections.flatMap(\.positions).sorted() == Array(titles.indices), "Songs: every song once")

        // A collage's covers: an album without one is passed over, unless
        // none has one.
        let tags: [String?] = [nil, "a", "a", nil, "b", "c", "d", "e"]
        let covered = tags.enumerated().map { i, tag in Artwork(itemID: tag ?? "none \(i)", tag: tag) }
        expect(LibraryIndex.firstCovers(of: covered).map(\.itemID) == ["a", "b", "c", "d"], "a collage: four albums that have a cover")
        expect(LibraryIndex.firstCovers(of: covered.prefix(4)).map(\.itemID) == ["a"], "one of four has a cover: that one alone")
        expect(LibraryIndex.firstCovers(of: covered.filter { $0.tag == nil }).count == 2, "none has one: as they are")

        // On Your Hemony's bars, read out: one full name a bar, a week from
        // the calendar's first day, across a clock change too.
        var dutch = Calendar(identifier: .gregorian)
        dutch.locale = Locale(identifier: "en_NL")
        dutch.timeZone = TimeZone(identifier: "Europe/Amsterdam") ?? .current
        dutch.firstWeekday = 2
        let october = dutch.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 12)) ?? Date()
        func bars(_ period: YourYear.Period) -> (names: [String], count: Int) {
            let made = YourYear.make(period: period, now: october, source: .thisDevice, plays: [], track: { _ in nil }, calendar: dutch)
            return (YourYearLoader.spreadNames(made, calendar: dutch), made.spread.count)
        }
        let week = bars(.week), month = bars(.month), months = bars(.year)
        expect(week.count == 7 && week.names == ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"],
               "a week's bars by their days")
        expect(month.count == 31 && month.names.count == 31 && Set(month.names).count == 31
               && month.names[0].contains("1") && month.names[30].contains("31"), "a month's by their dates")
        expect(months.count == 12 && months.names.count == 12 && months.names.last == "December", "a year's by their months")

        // Album gain while the album is heard as one, the song's own
        // otherwise, and the song's when the album has none.
        let song = Track(id: "g", name: "G", albumID: "a", normalizationGain: -9)
        func gain(_ context: QueueContext?, shuffled: Bool = false, oneAlbum: Bool = false, album: Double? = -6) -> Double? {
            PlayQueue.gain(for: song, albumGain: album, context: context, isShuffled: shuffled, queueIsItsAlbum: oneAlbum)
        }
        expect(gain(album) == -6, "an album in order plays at its album gain")
        expect(gain(album, shuffled: true) == -9, "shuffled, at the song's")
        expect(gain(album, shuffled: true, oneAlbum: true) == -6, "a queue of one album, at the album's")
        expect(gain(QueueContext(.playlist("p"), title: "P")) == -9, "a playlist, at the song's")
        expect(gain(album, album: nil) == -9, "no album gain: the song's")

        // Songs picked in a list (TrackPicks): Ctrl one by one, Shift a run,
        // the menu on a pick for all of them, on another row for that row.
        var picks = TrackPicks()
        picks.plain(1)
        picks.click(3, .extend)
        expect(picks.rows == [1, 2, 3], "Shift after a plain click picks the run from it")
        picks.click(2, .toggle)
        picks.click(0, .toggle)
        expect(picks.rows == [0, 1, 3], "Ctrl takes one out and puts one in")
        expect(picks.tracks(at: 3, in: tracks).map(\.id) == ["t1", "t2", "t4"], "the menu on a pick is for every pick, in order")
        expect(picks.tracks(at: 4, in: tracks).map(\.id) == ["t5"], "and on another row for that row")
        expect(picks.moved(tracks, toTop: true).map(\.id).prefix(4) == ["t1", "t2", "t4", "t3"], "Move to Top takes the picks up, in order")
        expect(picks.moved(tracks, toTop: false).map(\.id).suffix(3) == ["t1", "t2", "t4"], "Move to Bottom takes them down, in order")
        expect(picks.moved(tracks, toTop: true).count == tracks.count, "and loses none")
        picks.click(4, .extend)
        expect(picks.rows == [0, 1, 2, 3, 4], "Shift runs from the last Ctrl-click")
        picks.clear()
        expect(picks.isEmpty && picks.tracks(at: 9, in: tracks).isEmpty, "cleared, and a row past the end is nothing")

        // Don't Count Plays (NotCountedStore, PlayQueue.counts): a marked
        // song plays, but its play is neither told to the server nor kept
        // in the history. No account is open, so nothing is written.
        let heard = HistoryStore()
        let c = Bench(settings: AppSettings(defaults: suite), history: heard)
        c.notCounted.set(.song, id: "t2", name: "Song 2", counted: false)
        c.play(tracks, context: album)
        c.engineRuns(true)
        c.playing?.heard = 150
        // Private Listening is the suite's, so off whatever the machine has.
        expect(c.reportStartIfNeeded(), "an unmarked song counts")
        c.next()
        c.engineRuns(true)
        c.playing?.heard = 150
        expect(c.current?.track.id == "t2" && !c.reportStartIfNeeded(), "a marked song plays, not told to the server")
        c.next()
        expect(heard.history.events.map(\.trackID) == ["t1"], "nor kept in the history")
        c.stop()

        // Adjust to the Connection (QualitySteps): a wait mid-song asks the
        // next song lower at once, the one already held too; three songs
        // without a wait ask it at the target again.
        // The switch as it starts, whatever this machine's settings say.
        let a = Bench(settings: AppSettings(defaults: suite),
                      history: HistoryStore())
        a.play(tracks, context: album)
        a.bufferingChanged(true, now: Date().addingTimeInterval(10))
        a.bufferingChanged(false, now: Date().addingTimeInterval(11))
        expect(a.streamingQuality == .original, "on Wi-Fi a wait mid-song changes nothing")
        a.costly = true
        a.play(tracks, context: album)
        a.isBuffering = true
        a.isBuffering = false
        expect(a.streamingQuality == .original, "a wait as a song starts is its start, not a slow network")
        a.bufferingChanged(true, now: Date().addingTimeInterval(10))
        a.bufferingChanged(false, now: Date().addingTimeInterval(11))
        expect(a.streamingQuality == .normal && a.heldAt == .normal, "a wait mid-song: the next song, already held, is asked lower")
        for _ in 1...4 { a.next() }
        expect(a.current?.track.id == "t5" && a.streamingQuality == .original, "three songs without a wait: the target again")
        a.play(tracks, context: album)
        a.isBuffering = true
        a.next()
        a.bufferingChanged(false, now: Date().addingTimeInterval(9))
        expect(a.streamingQuality == .normal, "a song left while it waited: the next one's start, 9 s, steps down")
        a.stop()

        // Now Playing's "Lossless": the song playing as the engine was
        // given it, the one held next too, never elsewhere.
        let flac = (1...3).map { Track(id: "f\($0)", name: "Flac \($0)", duration: 200, container: "flac") }
        let l = Bench(settings: AppSettings(defaults: suite),
                      history: HistoryStore())
        l.costly = true
        l.play(flac, context: album)
        expect(l.playsLossless, "a FLAC streamed as it is plays lossless")
        l.playsOn = PlayOnDevice(id: "check", name: "Check", kind: .chromecast, address: "")
        expect(!l.playsLossless, "nothing while it plays elsewhere")
        l.playsOn = nil
        expect(l.playsLossless, "and here again, as it was given")
        // One song on Repeat All: the entry held next is the one playing.
        l.play([flac[0]], context: album)
        l.repeatMode = .all
        l.bufferingChanged(true, now: Date().addingTimeInterval(10))
        l.bufferingChanged(false, now: Date().addingTimeInterval(11))
        expect(l.streamingQuality == .normal && l.playsLossless,
               "a step down: the song playing stays as it was given, though held again lower after itself")
        l.begin(l.queue[0], at: 0, playSessionID: "again")
        expect(!l.playsLossless, "round again by itself, as held at Normal: converted")
        l.repeatMode = .off
        l.play(tracks, context: album)
        expect(!l.playsLossless, "a song of no known container is not")
        l.stop()

        // A second account turned on while a song plays (AccountStores.reopen):
        // every id tagged in place, and the music plays on where it was.
        // The servers are only opened, never asked.
        func account(_ server: String) -> ServerCredentials {
            ServerCredentials(kind: .jellyfin, serverURL: URL(string: "http://\(server).local:8096")!, serverID: server,
                              serverName: server, userID: "anna", userName: "anna", secret: .jellyfinToken("t"))
        }
        let identity = ClientIdentity(clientName: "Jukebox", clientVersion: "check", deviceName: "Queue check", deviceID: "queue-check")
        let one = MusicServers.open(account("home0123"), identity: identity)
        let two = MergedServer(members: [one, MusicServers.open(account("shared45"), identity: identity)])
        let r = Bench(settings: AppSettings(defaults: suite), history: HistoryStore())
        r.play(tracks, startingAt: 2, context: album)
        r.elapsed = 73
        let entries = r.queue.map(\.id)
        r.retag(AccountStores.idMap(from: one, to: two))
        let tag = AccountTag(one.credentials)
        expect(r.currentIndex == 2 && r.queue.map(\.id) == entries && r.elapsed == 73,
               "a retag while playing keeps the place, the entries and the time")
        expect(ids(r.queue) == tracks.map { tag.wrap($0.id) }, "and every song's id is tagged with its account")
        r.retag(AccountStores.idMap(from: two, to: one))
        expect(r.currentIndex == 2 && ids(r.queue) == tracks.map(\.id) && r.elapsed == 73, "and back, bare")
        r.stop()

        // A new queue whose first address waits on PlainHTTPGuard: the song
        // before stops and the new one shows, with its player, at once. The
        // server here is the loopback, cleared as soon as it is asked, or an
        // address on no network of this machine, refused; neither is called.
        func subsonic(_ host: String) -> any MusicServer {
            MusicServers.open(ServerCredentials(kind: .subsonic(flavour: .navidrome), serverURL: URL(string: "http://\(host):4533")!, serverID: host,
                                                serverName: host, userID: "anna", userName: "anna",
                                                secret: .subsonicPassword("t")), identity: identity)
        }
        let w = WaitingBench(settings: AppSettings(defaults: suite), history: HistoryStore())
        w.server = subsonic("127.0.0.1")
        w.play(tracks, context: album)
        expect(w.loaded == w.queue[0].id, "a clear address loads at once")
        w.unclear = 1
        w.play(tracks, startingAt: 2, context: album)
        expect(w.current?.track.id == "t3" && w.playing == nil && w.halts == 1, "one that waits: the song before stops, the new one shows")
        w.seek(to: 73)
        w.pause()
        settle { w.playing != nil }
        expect(w.loaded == w.queue[2].id && !w.wantsToPlay && w.seeks == [73] && w.elapsed == 73,
               "paused and sought while it waits: it loads paused, at that place")
        w.unclear = 1
        w.next()
        expect(w.current?.track.id == "t3" && w.playing != nil, "a skip that waits leaves the song before playing")
        settle { w.current?.track.id == "t4" }
        expect(w.current?.track.id == "t4" && w.wantsToPlay, "and then goes on")
        // The song a skip waits for taken out meanwhile, as the radio's own
        // are at a thumbs down: the skip goes to the one in its place.
        w.play(tracks, context: album)
        w.unclear = 1
        w.next()
        w.removeUpcoming(atOffsets: [0])
        settle { w.current?.track.id == "t3" }
        expect(w.current?.track.id == "t3" && w.loaded == w.queue[1].id, "a skip outlasts the song it waited for")
        // Previous while a song waits part-way: from its start.
        w.unclear = 1
        w.play(tracks, startingAt: 2, context: album)
        w.seek(to: 73)
        w.seeks = []
        w.previous()
        settle { w.playing != nil }
        expect(w.current?.track.id == "t3" && w.elapsed == 0 && !w.seeks.contains(73), "Previous starts a waiting song over")
        w.play(tracks, startingAt: 3, context: album)
        // The next song's address waits: held once it is cleared, asked
        // once more only, and not when another song is next by then.
        w.unclear = 1
        w.preloadNext()
        expect(w.held == nil, "a preload that waits is not held yet")
        settle { w.held != nil }
        expect(w.held == w.queue[4].id, "and is once its address is cleared")
        w.unclear = 100
        w.preloads = 0
        w.preloadNext()
        settle { w.preloads > 1 }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        expect(w.held == nil && w.preloads == 2, "one never cleared is asked for once more, not for ever")
        w.unclear = 1
        w.preloadNext()
        w.preloads = 0
        w.playNext([Track(id: "x", name: "X", duration: 200)])
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        expect(w.held == w.queue[4].id && w.queue[4].track.id == "x" && w.preloads == 1, "a song no longer next is not held")
        w.server = subsonic("192.168.213.77")
        w.away = true
        w.play(tracks, context: album)
        settle { w.errorMessage != nil }
        expect(w.current?.track.id == "t1" && w.playing == nil && w.errorMessage != nil, "refused: it stays, paused, and says why")
        w.away = false
        w.resume()
        expect(w.loaded == w.queue[0].id && w.wantsToPlay, "and Play asks again")
        w.stop()

        // Linux's engine (AudioPlayer.swift): the listener's volume is the
        // stream's, GNOME's per-app volume, both ways; the song's gain is
        // in Hemony's own `volume` element, never in the stream.
        setenv("JUKEBOX_AUDIO_SINK", "fakesink", 1)
        let engineSettings = AppSettings(defaults: suite)
        let player = AudioPlayer(settings: engineSettings, history: HistoryStore())
        player.volume = 0.5
        expect(abs(player.streamVolume - 0.125) < 0.0001, "the listener's volume is the stream's, cubic as GNOME's")
        player.streamVolume = 0.027
        while g_main_context_iteration(nil, 0) != 0 {}
        expect(abs(player.volume - 0.3) < 0.001, "GNOME's slider moves the listener's volume")
        engineSettings.normalizeVolume = true
        player.begin(QueueEntry(track: Track(id: "g", name: "G", normalizationGain: -6)), at: 0, playSessionID: "c")
        expect(abs(player.effectsVolume - 0.501) < 0.001, "the song's gain in Hemony's own volume")
        expect(abs(player.streamVolume - 0.027) < 0.0001 && abs(player.volume - 0.3) < 0.001,
               "and never in the stream")
        engineSettings.normalizeVolume = false

        // Its clock runs while a song plays and rests while it is paused; a
        // seek then still ends at the place the engine landed on. Four
        // seconds of silence, played to nowhere.
        func followed(_ done: () -> Bool) {
            let end = Date().addingTimeInterval(5)
            while !done(), Date() < end {
                while g_main_context_iteration(nil, 0) != 0 {}
                usleep(5_000)
            }
        }
        // A WAV header: PCM, one channel, 8000 samples a second of 8 bits.
        let length: UInt32 = 4 * 8000
        var wave = Data()
        func put(_ text: String) { wave.append(contentsOf: Array(text.utf8)) }
        func put(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { wave.append(contentsOf: Array($0)) } }
        put("RIFF"); put(36 + length); put("WAVEfmt "); put(16); put(0x0001_0001)
        put(8000); put(8000); put(0x0008_0001); put("data"); put(length)
        wave.append(Data(repeating: 128, count: Int(length)))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("jukebox-queue-check.wav")
        defer { try? FileManager.default.removeItem(at: file) }
        try? wave.write(to: file)
        expect(!player.isTicking, "nothing played: the clock rests")
        player.engineReplace(with: file, entry: QueueEntry(track: tracks[0]), playSessionID: "c", play: true)
        player.engineStart(true)
        followed { player.elapsed > 0.2 }
        expect(player.elapsed > 0.2 && player.isTicking && abs(player.duration - 4) < 0.1, "a song that plays is followed")
        player.enginePause()
        followed { !player.isTicking }
        expect(!player.isTicking, "paused, the clock rests")
        player.engineSeek(to: 3)
        followed { abs(player.elapsed - 3) < 0.1 && !player.isTicking }
        expect(abs(player.elapsed - 3) < 0.1 && !player.isTicking, "a seek while paused is followed, then it rests again")
        player.setSleepTimer(.minutes(15))
        expect(player.isTicking, "and a sleep timer runs while paused")
        player.setSleepTimer(nil)
        player.engineHalt()

        for what in failed { print("queue check failed: \(what)") }
        print("queue rules: \(checks - failed.count) of \(checks) checks pass")
        return failed.isEmpty ? 0 : 1
    }
}
