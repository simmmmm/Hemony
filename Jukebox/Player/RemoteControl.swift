// Hemony as a speaker the phone controls, like Spotify Connect: with
// Jellyfin or Emby, this device is listed in every other client's Play On
// (another Hemony's, Jellyfin's own apps'), and what they send plays here.
// From features.md's second point: control Hemony on a computer from a
// phone, as Spotify Connect does. No button: it is there while the app is
// open and signed in to a server that has it (`ServerCapability.remoteControl`).
//
// The socket is each platform's (`connect`): URLSession's on Apple's,
// libsoup's on Linux. The rest is here, one file for both (Package.swift's
// `shared`). On the iPhone the system suspends the app in the background
// unless it plays, and the socket with it: the phone is a speaker only
// while it plays or is open, and comes back when it opens again. So a
// controller that paused it finds it gone soon after: its Play does
// nothing until the server drops the session (about a minute), then
// "Lost the connection" brings the music back there (docs/ARCHITECTURE.md).
//
// The controller follows what this device tells the server (Play On's
// JellyfinSessionPlayer reads NowPlayingItem, PositionTicks, IsPaused and
// VolumeLevel once a second), so while controlled it says it at once on
// every change, as a progress report: a start report would count a play
// before it is heard (JellyfinClient.reportStart), a progress report does
// not (measured on 12.4, 18 November 2026). The queue's own reports go on
// as always and count the plays.

import Foundation
import JukeboxKit

/// A websocket's text, each platform's; callbacks on the main actor.
protocol CommandSocket: AnyObject {
    /// Each text message; nil once the socket closed or failed.
    var received: ((String?) -> Void)? { get set }
    func send(_ text: String)
    func close()
}

final class RemoteControl {
    /// The platform's socket to an address.
    var connect: ((URL) -> any CommandSocket)?
    private let player: PlayQueue
    private let library: LibraryStore

    var server: (any MusicServer)? {
        didSet {
            // Several accounts on: a session on each Jellyfin and Emby
            // (docs/MULTI-SERVER.md section 6), this one on the `place`th,
            // and the first keeps one more for each of the others.
            let jellyfins = (server?.accountIDs ?? []).compactMap { member in
                (member.server as? JellyfinServer).map { (server: $0, ids: member.ids) }
            }
            if place == 0 {
                while others.count > max(0, jellyfins.count - 1) { others.removeLast().server = nil }
                while others.count < jellyfins.count - 1 {
                    others.append(RemoteControl(player: player, library: library, place: others.count + 1))
                }
                for other in others {
                    other.connect = connect
                    other.server = server
                }
            }
            let before = account?.server.credentials
            account = jellyfins.indices.contains(place) ? jellyfins[place] : nil
            guard before != account?.server.credentials else { return }
            failures = 0
            restart()
        }
    }
    /// Which Jellyfin or Emby of the accounts on this session is on, and
    /// the others' sessions (on the first).
    private let place: Int
    private var others: [RemoteControl] = []
    private var account: (server: JellyfinServer, ids: AccountIDs)?

    private var socket: (any CommandSocket)?
    private var keepAlive: Task<Void, Never>?
    private var again: Task<Void, Never>?
    private var reporting: Task<Void, Never>?
    /// The last command received, run in turn (`perform`).
    private var commands: Task<Void, Never>?
    private var keepAliveEvery: TimeInterval = 30
    /// When the socket last said anything: the server answers each
    /// keep-alive, so a socket silent for two rounds is gone.
    private var lastHeard = Date()
    private var failures = 0
    private var offered = false
    /// Since a command played something here: this device says what it
    /// plays on every change, for the controller to follow.
    private var isControlled = false
    private var lastSaid: (id: ItemID, paused: Bool, volume: Double, at: Date)?
    private var reportSession = UUID().uuidString
    private var songSince = Date.distantPast
    private var lastTrackID: ItemID?

    init(player: PlayQueue, library: LibraryStore, place: Int = 0) {
        self.player = player
        self.library = library
        self.place = place
    }

    private var jellyfin: JellyfinServer? {
        guard let server = account?.server, server.capabilities.contains(.remoteControl) else { return nil }
        return server
    }

    /// The app came to the front again (the iPhone's socket may have died
    /// while it slept).
    func wake() {
        if socket == nil { failures = 0; restart() }
        for other in others { other.wake() }
    }

    func stop() {
        // Commands still waiting are the session's that ended.
        commands?.cancel()
        commands = nil
        again?.cancel()
        keepAlive?.cancel()
        stopReporting()
        socket?.received = nil
        socket?.close()
        socket = nil
        isControlled = false
        lastSaid = nil
    }

    private func restart() {
        stop()
        guard let jellyfin, let url = jellyfin.client.sessionSocketURL, let connect else { return }
        // The socket's address carries the token: over plain http (ws://)
        // only while this device is on the server's network, as every call
        // to it (PlainHTTPGuard). Not known at once, it is asked off the
        // main thread; away, the socket waits as a closed one does.
        guard PlainHTTPGuard.mayFetchNow(url) else {
            again = Task { [weak self] in
                let home = await Task.detached { PlainHTTPGuard.mayFetch(url) }.value
                guard !Task.isCancelled, let self else { return }
                if home { self.restart() } else { self.closed() }
            }
            return
        }
        let socket = connect(url)
        self.socket = socket
        offered = false
        lastHeard = Date()
        socket.received = { [weak self] text in
            guard let self, self.socket === socket else { return }
            guard let text else { return self.closed() }
            self.lastHeard = Date()
            self.failures = 0
            // Once the socket answers, the server is told what this session
            // takes, so it is listed as controllable.
            if !self.offered { self.offered = true; self.offer() }
            if let command = RemoteControlMessage.parse(text) { self.perform(command) }
        }
        offer()
        keepAlive = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(self?.keepAliveEvery ?? 30))
                guard !Task.isCancelled, let self, self.socket === socket else { return }
                // Nothing heard for two rounds: the connection died without
                // a word (another network after a sleep, a router started
                // again), which a send notices only some 15 minutes on.
                if Date().timeIntervalSince(self.lastHeard) > 2 * self.keepAliveEvery + 5 {
                    socket.received = nil
                    socket.close()
                    return self.closed()
                }
                socket.send(RemoteControlMessage.keepAlive)
            }
        }
    }

    /// The loop of `sayWhatPlays`, only from a controller's Play to its
    /// end: a session nobody controls wakes nothing each second.
    private func startReporting() {
        guard reporting == nil else { return }
        reporting = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.sayWhatPlays()
            }
        }
    }

    private func stopReporting() {
        reporting?.cancel()
        reporting = nil
    }

    private func offer() {
        guard let client = jellyfin?.client else { return }
        Task { try? await client.offerRemoteControl() }
    }

    /// Closed or failed: again after 5 s, then longer, up to a minute.
    private func closed() {
        socket = nil
        commands?.cancel()
        commands = nil
        keepAlive?.cancel()
        stopReporting()
        failures += 1
        let wait = min(60, 5 * pow(2, Double(min(failures - 1, 4))))
        again = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.restart()
        }
    }

    // MARK: Commands

    private func perform(_ command: RemoteControlCommand) {
        // A PlayNow plays here, at once: this queue may itself be playing on
        // another client (Play On), and then it would be sent on there. When
        // that client is the one that sent it (music sent back from the
        // speaker), the two sent each other PlayNow without end.
        if case .play(_, _, _, .now) = command { playHere() }
        // In the order they came, as the controller sends them (remoteDo): a
        // PlayNow waiting on the server for songs the library lacks is not
        // overtaken by the PlayLast, Pause or Seek sent after it. Those wait
        // for it, up to a lookup per song (100 at most).
        // One still waiting when the socket went (a switch of account,
        // signed out) is dropped: it was the account before's.
        let before = commands, socket = socket
        commands = Task { [weak self] in
            await before?.value
            guard let self, self.socket === socket else { return }
            await self.run(command)
        }
    }

    /// The queue's remote let go, here again. A Jellyfin client is not told
    /// to stop: it may be the sender, whose Stop would come back as one
    /// here. A TV or a speaker is.
    // ponytail: a third Jellyfin client this queue played on plays on until
    // stopped there; telling it needs the command's sender, which Jellyfin
    // does not say.
    private func playHere() {
        guard let remote = player.playingElsewhere else { return }
        player.endRemote()
        player.isPlaying = false
        if !(remote is JellyfinSessionPlayer) { Task { await remote.stop() } }
    }

    private func run(_ command: RemoteControlCommand) async {
        switch command {
        case let .keepAlive(seconds):
            keepAliveEvery = max(5, seconds / 2)
        case let .play(ids, startIndex, position, placement):
            await play(ids, from: startIndex, at: position, placement: placement)
        case .pause: player.pause()
        case .unpause: player.resume()
        case .playPause: player.togglePlayPause()
        case .stop:
            player.stop()
            isControlled = false
            stopReporting()
        case .next: player.next()
        case .previous: player.previous()
        case let .seek(seconds): player.seek(to: seconds)
        case let .setVolume(level):
            #if os(iOS)
            // The iPhone's and the iPad's level is the system's, and the app
            // has no slider of its own there (SystemControls' VolumeControl):
            // a controller's level would stay, kept across launches, under
            // the phone's own buttons long after the control ended.
            guard ProcessInfo.processInfo.isiOSAppOnMac else { break }
            #endif
            player.volume = level
        }
        lastSaid = nil
    }

    private func play(_ sent: [ItemID], from start: Int, at position: TimeInterval,
                      placement: RemoteControlCommand.Placement) async {
        // The account the ids are of, and the socket they came on: after a
        // switch while songs are asked for, nothing of the next account's
        // library or server is mixed in, and after the socket went (closed,
        // opened again) the command is over.
        guard let account = self.account?.server.credentials, let ids = self.account?.ids else { return }
        let socket = self.socket
        func sameAccount() -> Bool {
            !Task.isCancelled && self.socket === socket && self.account?.ids == ids
                && self.account?.server.credentials.isSameAccount(as: account) == true
        }
        // ponytail: songs not in the library are asked for one by one; a
        // controller sends 100 at most (Play On's capacity).
        var tracks: [Track] = []
        // The songs found before the start: the start's place, or, when it
        // is not to be found, the first song after it.
        var index = 0
        for (i, bare) in sent.enumerated() {
            // The server's own id, as memory keeps it (tagged with several on).
            let id = ids.load(bare)
            var track = library.track(id: id)
            if track == nil {
                track = try? await server?.track(id: id)
                guard sameAccount() else { return }
            }
            guard let track else { continue }
            if i < start { index += 1 }
            tracks.append(track)
        }
        guard !tracks.isEmpty else { return }
        isControlled = true
        startReporting()
        lastSaid = nil
        switch placement {
        case .now:
            index = min(index, tracks.count - 1)
            player.play(tracks, startingAt: index, context: QueueContext(.other, title: String(localized: "Played from another device")))
            if position > 1 {
                // Once the engine holds the song: a seek before has nothing to move.
                try? await Task.sleep(for: .milliseconds(500))
                guard sameAccount() else { return }
                player.seek(to: position)
            }
        case .next: player.playNext(tracks)
        case .last: player.addToQueue(tracks)
        }
    }

    /// While controlled: what plays, paused or not, where, at what level,
    /// at once on a change and every 5 s while it plays.
    private func sayWhatPlays() {
        guard isControlled, let client = jellyfin?.client, let ids = account?.ids, player.playingElsewhere == nil,
              let track = player.currentTrack,
              // This server's copy of the song, by its own id; none: not said.
              let own = library.copyIDs(of: track.id).lazy.compactMap(ids.save).first else { return }
        let paused = !player.isPlaying
        let now = Date()
        // Each second for the first 3 s of a song: the queue's Stopped report
        // of the song before can land after this one's and empty the
        // session's NowPlayingItem (measured on 12.4), and the controller
        // would see nothing playing until the next.
        if track.id != lastTrackID {
            lastTrackID = track.id
            songSince = now
            reportSession = UUID().uuidString
        }
        let settling = now.timeIntervalSince(songSince) < 3
        if let last = lastSaid, last.id == track.id, last.paused == paused, last.volume == player.volume,
           !settling, paused || now.timeIntervalSince(last.at) < 5 {
            return
        }
        lastSaid = (track.id, paused, player.volume, now)
        let report = PlaybackReport(trackID: own, position: player.elapsed, isPaused: paused,
                                    playSessionID: reportSession, volume: player.volume)
        Task { await client.reportProgress(report) }
    }
}
