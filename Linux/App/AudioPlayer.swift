// Linux's player: the shared queue (Jukebox/Player/PlayQueue.swift) with
// GStreamer for its engine, as the iPhone's is with AVQueuePlayer. The
// queue's rules — what plays next, shuffle and repeat, the radio's feed,
// what the server is told and when, what a play is — are that file's, so
// the shared RadioController drives either, and a screen written for one
// reads the same on the other. Songs kept on the machine (the shared
// OfflineStore) play from their files, unless kept lower than the stream
// on a network that costs nothing (the queue's `keptFile(for:)`), and
// offline only they play, as on the iPhone. What Linux leaves out: the lock screen.
//
// How it is built: the queue is the truth; `playbin3` plays one address at
// a time. For albums without a gap GStreamer asks, a moment before a song
// ends, what comes next ("about-to-finish", on its own thread): the next
// entry's address waits for it in `handover`, and when the new stream
// starts the queue follows, as it follows AVQueuePlayer on the iPhone.

import CGlue
import CGst
import Foundation
import JukeboxKit

/// The next song's address, for GStreamer's thread to take when it asks.
nonisolated final class Handover: @unchecked Sendable {
    private let lock = NSLock()
    private var uri: String?
    private var taken = false
    /// The loaded address's own stream start, not yet heard. GStreamer can
    /// ask for the next address before it: a short song over a quick
    /// network is all fetched at once, and "about-to-finish" comes as it
    /// starts, while its own start still waits on the main loop. Taken for
    /// the next song's, that start moved the queue on one song early.
    private var ownStartDue = false
    /// Held while GStreamer is given the next address, and to say the
    /// engine is stopping.
    private let gate = NSLock()
    private var stopping = false

    /// GStreamer's thread asks for the next address, which `set` gives it.
    func give(_ set: (String) -> Void) {
        gate.lock(); defer { gate.unlock() }
        guard !stopping, let uri = take() else { return }
        set(uri)
    }

    /// The engine stopped by `stop`, with no address given meanwhile. An
    /// address set on GStreamer's thread waits for the engine's state, and
    /// the engine stopping waits for that thread: a song skipped or failed
    /// just as the next one was asked for froze the app for good.
    func whileStopping(_ stop: () -> Void) {
        gate.lock()
        stopping = true
        gate.unlock()
        stop()
        gate.lock()
        stopping = false
        gate.unlock()
    }

    /// An address loaded by hand: nothing offered yet, and the next stream
    /// start is its own.
    func loaded() {
        lock.lock(); defer { lock.unlock() }
        uri = nil
        taken = false
        ownStartDue = true
    }

    func offer(_ uri: String?) {
        lock.lock(); defer { lock.unlock() }
        self.uri = uri
        taken = false
    }

    /// `offer`, unless GStreamer took the address before: the check and the
    /// offer under one lock. Asked and offered apart, a take between the two
    /// was undone, and the queue never followed the song GStreamer played.
    func offerUnlessTaken(_ uri: String?) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !taken else { return false }
        self.uri = uri
        return true
    }

    /// A stream started: whether it is the taken address's (gapless), not
    /// the loaded one's own start.
    func started() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if ownStartDue {
            ownStartDue = false
            return false
        }
        return taken
    }

    /// GStreamer's: the address, once.
    func take() -> String? {
        lock.lock(); defer { lock.unlock() }
        guard let uri, !taken else { return nil }
        taken = true
        return uri
    }

    /// Whether GStreamer took it, asked once the next stream has started.
    func wasTaken() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return taken
    }
}

final class AudioPlayer: PlayQueue {
    private let engine: UnsafeMutablePointer<GstElement>
    private let handover = Handover()
    /// The entry whose address `handover` holds, with its play session.
    private var offered: (entryID: UUID, playSessionID: String)?
    /// The entry the queue last asked to hold next, nil none: once GStreamer
    /// has taken an address, what the queue wants may have moved on (Play
    /// Next, the next song taken out, End of Song).
    private var wanted: UUID?
    /// Where to go once the stream can seek (a queue taken over from
    /// another device starts part-way).
    private var pendingSeek: TimeInterval?

    /// The song's own level (gain, the sleep timer's fade, the crossfade),
    /// in a `volume` of its own before the sink: not the desktop's business.
    private let effects: UnsafeMutablePointer<GstElement>?
    /// The listener's volume last told to the stream or heard from it, so
    /// neither tells the other again what it just said.
    private var streamLevel: Double = -1

    override init(settings: AppSettings, history: HistoryStore) {
        gst_init(nil, nil)
        // playbin3 since GStreamer 1.22 is the one that is looked after;
        // playbin where a distribution's is older.
        engine = gst_element_factory_make("playbin3", "player") ?? gst_element_factory_make("playbin", "player")!
        effects = gst_element_factory_make("volume", "effects")
        super.init(settings: settings, history: history)
        // Music only: a file with a cover as video would open a window. No
        // soft-volume: playbin's volume is then the sink's stream volume,
        // the one GNOME's sliders move, so the app's slider and the
        // system's stay in step.
        jb_set_int(engine, "flags", 0x2 | 0x100)   // audio, buffering
        if let effects { jb_set_object(engine, "audio-filter", effects) }
        if let sink = Self.makeSink() { jb_set_object(engine, "audio-sink", sink) }
        watchEngine()
        convertVolumeOnce()
        tellStream()
    }

    /// PulseAudio's sink, which PipeWire serves too, and the one socket the
    /// Flatpak has (--socket=pulseaudio): one stream, named as the app, its
    /// volume the per-app one in GNOME's sound settings and the shell. It
    /// is what autoaudiosink would choose; made by name, it carries the
    /// app's id and role. JUKEBOX_AUDIO_SINK=fakesink plays to nowhere, in
    /// time (the tests).
    private static func makeSink() -> UnsafeMutablePointer<GstElement>? {
        if let name = ProcessInfo.processInfo.environment["JUKEBOX_AUDIO_SINK"],
           let sink = gst_element_factory_make(name, "sink") {
            jb_set_bool(sink, "sync", 1)
            return sink
        }
        guard let sink = gst_element_factory_make("pulsesink", "sink") else { return nil }
        jb_pulse_name(sink, "Hemony", "io.github.simmmmm.Jukebox")
        return sink
    }

    /// Before the volume was the stream's, 10 % on the slider was a tenth
    /// of the amplitude; GNOME's sliders are cubic, where the same loudness
    /// is 46 %. Once, so what was heard is heard still.
    private func convertVolumeOnce() {
        let key = "volumeIsCubic"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        volume = cbrt(volume)
    }

    /// The listener's volume is the stream's, playing or not: moved here,
    /// GNOME's slider follows (and MPRIS's, Mpris.swift).
    override var volume: Double {
        didSet { tellStream() }
    }

    private func tellStream() {
        guard abs(volume - streamLevel) > 0.001 else { return }
        streamLevel = volume
        // playbin's volume is linear, the slider cubic as GNOME's are.
        jb_set_double(engine, "volume", volume * volume * volume)
    }

    /// The stream's volume, linear as playbin has it, and the song's own:
    /// for the queue check, which moves the first as GNOME's slider does.
    var streamVolume: Double {
        get { jb_get_double(engine, "volume") }
        set { jb_set_double(engine, "volume", newValue) }
    }
    var effectsVolume: Double { effects.map { jb_get_double($0, "volume") } ?? 1 }

    /// The stream's volume moved: by GNOME's slider, or by the server
    /// giving a new stream the app's last. Heard on the main loop.
    fileprivate func streamVolumeChanged() {
        let level = min(1, max(0, cbrt(jb_get_double(engine, "volume"))))
        guard abs(level - streamLevel) > 0.002 else { return }
        streamLevel = level
        volume = level
    }

    override func stop() {
        super.stop()
        isBuffering = false
    }

    /// The network went or came back (OfflineStore, through AppModel): the
    /// next song waiting for GStreamer is chosen again, offline perhaps a
    /// later one, back online the very next again. A stream stepped down
    /// for a slow network starts at the target again (`networkChanged`).
    func connectivityChanged() {
        networkChanged()
        if handover.offerUnlessTaken(nil) { offered = nil }
        preloadNext()
    }

    // MARK: The engine, for the queue

    override func engineReplace(with url: URL, entry: QueueEntry, playSessionID: String, play: Bool) {
        // NULL drops what the bus still held of the stream before.
        handover.whileStopping { _ = gst_element_set_state(engine, GST_STATE_NULL) }
        handover.loaded()
        offered = nil
        jb_set_string(engine, "uri", url.absoluteString)
        pendingSeek = nil
    }

    override func engineStart(_ play: Bool) {
        gst_element_set_state(engine, play ? GST_STATE_PLAYING : GST_STATE_PAUSED)
    }

    /// A metered connection streams at its own quality, as the iPhone's
    /// mobile network does (Platform.swift's watch, DataCost). Before, every
    /// network had the Wi-Fi quality, Original unless changed.
    override var isNetworkExpensive: Bool { offline?.isExpensiveNetwork ?? false }

    override var streamQuality: StreamQuality {
        DataCost.quality(expensive: isNetworkExpensive,
                         wifi: settings.wifiQuality, cellular: settings.cellularQuality)
    }

    /// The entry after the current one waits in `handover` for GStreamer
    /// to ask for it.
    override func enginePreload(_ entry: QueueEntry?) {
        wanted = entry?.id
        guard let entry else {
            if handover.offerUnlessTaken(nil) { offered = nil }
            return
        }
        // Already offered, or already taken (GStreamer plays it next; if
        // the queue no longer wants it, `streamStarted` loads what it does).
        if offered?.entryID == entry.id || handover.wasTaken() { return }
        let playSessionID = UUID().uuidString
        guard let url = address(of: entry, playSessionID: playSessionID) else {
            askHomeForPreload(entry, playSessionID: playSessionID)
            return
        }
        guard handover.offerUnlessTaken(url.absoluteString) else { return }
        offered = (entry.id, playSessionID)
    }

    override var engineHeldNext: UUID? { handover.wasTaken() ? offered?.entryID : nil }
    /// GStreamer asks for the next address once it has read the current
    /// song to its end, and posts BUFFERING again while that one fills
    /// (measured on a fast link, 24 November 2026): not a slow network.
    override var engineFetchesNext: Bool { handover.wasTaken() }

    override func engineResume() {
        gst_element_set_state(engine, GST_STATE_PLAYING)
    }

    override func enginePause() {
        gst_element_set_state(engine, GST_STATE_PAUSED)
    }

    override func engineSeek(to target: TimeInterval) {
        // Just loaded, the stream cannot seek yet (a queue taken over from
        // another device starts part-way): `stateChanged` goes there once
        // it can.
        var state = GST_STATE_NULL
        gst_element_get_state(engine, &state, nil, 0)
        guard state == GST_STATE_PAUSED || state == GST_STATE_PLAYING else {
            pendingSeek = target
            return
        }
        gst_element_seek_simple(engine, GST_FORMAT_TIME,
                                GstSeekFlags(GST_SEEK_FLAG_FLUSH.rawValue | GST_SEEK_FLAG_KEY_UNIT.rawValue),
                                jb_seconds(target))
        startTicks()
        reportProgress()
    }

    override func engineHalt() {
        handover.whileStopping { _ = gst_element_set_state(engine, GST_STATE_NULL) }
        handover.offer(nil)
        offered = nil
        // In NULL GStreamer says nothing more, so not that it stopped.
        isPlaying = false
    }

    /// The song's own level, in its `volume` before the sink; the
    /// listener's is the stream's (`tellStream`), so what normalising
    /// does never shows in GNOME's mixer.
    override func engineVolume(_ level: Double) {
        guard let effects, let playing else { return }
        jb_set_double(effects, "volume", effectsLevel(for: playing.entry.track))
    }

    // MARK: What the engine says

    private func watchEngine() {
        let box = Unmanaged.passUnretained(self).toOpaque()
        // On GStreamer's own thread, a moment before a song ends: the next
        // address, if one waits. Nothing of the player is touched there.
        let handover = Unmanaged.passRetained(self.handover).toOpaque()
        g_signal_connect_data(engine, "about-to-finish", unsafeBitCast({ engine, data in
            guard let engine, let data else { return }
            let handover = Unmanaged<Handover>.fromOpaque(data).takeUnretainedValue()
            handover.give { jb_set_string(engine, "uri", $0) }
        } as @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void, to: GCallback.self),
                              handover, nil, GConnectFlags(rawValue: 0))
        // GNOME's slider, or the server's, moved the stream's volume: told
        // on GStreamer's thread, heard on the main loop.
        jb_watch_volume(engine, { data in
            guard let data else { return }
            let player = Unmanaged<AudioPlayer>.fromOpaque(data).takeUnretainedValue()
            MainActor.assumeIsolated { player.streamVolumeChanged() }
        }, box)
        // Messages on the main loop: the player lives as long as the app.
        let bus = gst_element_get_bus(engine)
        gst_bus_add_watch(bus, { _, message, data in
            guard let message, let data else { return 1 }
            let player = Unmanaged<AudioPlayer>.fromOpaque(data).takeUnretainedValue()
            MainActor.assumeIsolated { player.engineSaid(message) }
            return 1
        }, box)
        gst_object_unref(bus)
    }

    /// The clock's source, 0 while it rests.
    private var ticks: guint = 0
    /// For the queue check.
    var isTicking: Bool { ticks != 0 }

    /// The clock, twice a second while there is something to follow: the
    /// music, a wait, a sleep timer. Paused it rests, after one more tick
    /// for the place and the length a seek or a stream just loaded has, so
    /// Hemony left open wakes nothing. Every change of the engine's state
    /// starts it again.
    private func startTicks() {
        guard ticks == 0 else { return }
        // Normalisation may have been turned on or off while it rested.
        if let playing { engineVolume(level(for: playing.entry.track)) }
        ticks = g_timeout_add(500, { data in
            guard let data else { return 0 }
            let player = Unmanaged<AudioPlayer>.fromOpaque(data).takeUnretainedValue()
            return MainActor.assumeIsolated {
                player.tick()
                guard !player.isPlaying, !player.isBuffering, player.sleepDeadline == nil else { return 1 }
                player.ticks = 0
                return 0
            }
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    override func setSleepTimer(_ choice: SleepChoice?, now: Date = Date()) {
        super.setSleepTimer(choice, now: now)
        if sleepDeadline != nil { startTicks() }
    }

    private func engineSaid(_ message: UnsafeMutablePointer<GstMessage>) {
        switch jb_message_type(message) {
        case GST_MESSAGE_EOS:
            // The stream ended with nothing taken to follow it.
            if playing != nil { entryEnded() }
        case GST_MESSAGE_ERROR:
            let text = jb_message_error(message)
            let words = text.map { String(cString: $0) } ?? ""
            g_free(text)
            guard playing != nil else { return }
            // GStreamer asks for the next address only once it has read the
            // song playing to its end: an error after it took one is the
            // next song's, which then loads by hand and, if it fails again,
            // fails under its own name. Before, the toast named the song
            // that played well. ponytail: the error ends that song's tail;
            // reloading it at its place needs ranges a converted stream has
            // not (PlayQueue's `bufferingChanged`).
            if handover.wasTaken() {
                entryEnded()
            } else {
                entryFailed(reason: Stats.playbackFailure(words))
            }
        case GST_MESSAGE_STREAM_START:
            streamStarted()
        case GST_MESSAGE_BUFFERING:
            var percent: Int32 = 100
            gst_message_parse_buffering(message, &percent)
            let buffering = percent < 100
            if isBuffering != buffering { isBuffering = buffering }
            // As GStreamer asks of its applications: wait, paused, for a
            // stream that has run dry, and go on when it has filled. Not
            // paused for the next song filling (`engineFetchesNext`): the
            // one playing is all read, and would stop short of its end.
            // Going on always, so a 100% that comes after the take still
            // wakes a stream paused before it.
            // Not a stream that has failed, whose error waits on the bus
            // behind this: started again half-way down, playbin3 (1.24)
            // ends the app with an assertion at the song after it.
            if wantsToPlay, !(buffering && engineFetchesNext),
               gst_element_get_state(engine, nil, nil, 0) != GST_STATE_CHANGE_FAILURE {
                gst_element_set_state(engine, buffering ? GST_STATE_PAUSED : GST_STATE_PLAYING)
            }
        case GST_MESSAGE_STATE_CHANGED:
            guard jb_message_is_from(message, engine) != 0 else { return }
            var old = GST_STATE_NULL, new = GST_STATE_NULL
            gst_message_parse_state_changed(message, &old, &new, nil)
            stateChanged(to: new)
        default:
            break
        }
    }

    /// A stream began. The one `load` asked for, or — GStreamer having
    /// taken the next address by itself — the next entry's: gapless, and
    /// the queue follows. GStreamer may ask what follows a short song
    /// before that song's start is heard here, with nothing offered yet:
    /// then the song ends, and the next loads by hand (`entryEnded`), a
    /// moment's gap in the right order. The same when the queue changed
    /// after GStreamer took the next address (Play Next, that song taken
    /// out, End of Song): what the queue wants now loads by hand, and
    /// nothing it put first is skipped.
    /// ponytail: the taken song is heard for a moment before the load.
    private func streamStarted() {
        guard handover.started() else { return }
        guard let offered, offered.entryID == wanted,
              let index = queue.firstIndex(where: { $0.id == offered.entryID }) else {
            self.offered = nil
            handover.offer(nil)
            entryEnded()
            return
        }
        let finished = finishCurrent()
        self.offered = nil
        handover.offer(nil)
        begin(queue[index], at: index, playSessionID: offered.playSessionID)
        playing?.startClock(Date())
        reportStartIfNeeded()
        deliver(finished)
        checkRadioSupply()
    }

    private func stateChanged(to state: GstState) {
        let justStarted = engineRuns(state == GST_STATE_PLAYING)
        // Where a queue taken over from another device was left: a stream
        // can seek once it is paused or playing.
        if state == GST_STATE_PAUSED || state == GST_STATE_PLAYING, let target = pendingSeek {
            pendingSeek = nil
            gst_element_seek_simple(engine, GST_FORMAT_TIME,
                                    GstSeekFlags(GST_SEEK_FLAG_FLUSH.rawValue | GST_SEEK_FLAG_KEY_UNIT.rawValue),
                                    jb_seconds(target))
        }
        // Playing while waiting for the network too: the button shows Pause.
        showPlaying(playing != nil && (state == GST_STATE_PLAYING || (isBuffering && wantsToPlay)),
                    justStarted: justStarted)
        startTicks()
    }

    private func tick() {
        // The sleep timer's deadline and fade, before anything else.
        checkSleep()
        guard let playing else { return }
        var position: gint64 = 0
        if pendingSeek == nil, gst_element_query_position(engine, GST_FORMAT_TIME, &position) != 0 {
            let value = max(0, jb_from_nanoseconds(position))
            if abs(value - elapsed) > 0.01 { elapsed = value }
        }
        var total: gint64 = 0
        let known = gst_element_query_duration(engine, GST_FORMAT_TIME, &total) != 0 ? jb_from_nanoseconds(total) : 0
        let length = known > 0 ? known : playing.entry.track.duration
        if abs(length - duration) > 0.5 { duration = length }
        // Normalisation turned on or off in Preferences takes effect at once.
        engineVolume(level(for: playing.entry.track))
        if isPlaying, !isBuffering { reportWhilePlaying() }
    }
}
