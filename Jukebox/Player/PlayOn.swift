// Playing on another device, on every client: a Chromecast, another
// Jellyfin client of the same user, a Subsonic server's own jukebox. No new
// button, so buttons do not pile up: the place AirPlay has (Now Playing's route button, the wide bar's;
// on Linux the same place in its bar) opens one list, This device, AirPlay,
// what is found, and the player's own controls drive whatever plays.
//
// How it is built: the queue (PlayQueue) stays the truth, as with the
// engines. A remote player takes the current entry and, where it can hold
// more (`capacity`), the ones after it; the queue follows it as it follows
// a gapless engine (`remoteTick`, once a second): a move on by itself
// finishes the entry and begins the next, an end by itself goes on by the
// queue's rules (`entryEnded`). The server is told of the plays as before,
// except by a Jellyfin client, which tells it itself (`reportsItself`).
// Foundation only: Linux compiles this file as it is (Package.swift).
//
// Each platform brings its Chromecasts (`PlayOn.castFinder`, `castPlayer`):
// every client speaks castv2 itself (JukeboxKit's CastSession over GIO's
// TLS on Linux, Network's on Apple's), with no SDK of Google's, and its
// Sonos rooms (`rendererFinder`): every client plays them by UPnP AV
// (UPnPPlay.swift), Linux finds other UPnP renderers too. Apple's list has
// the system's AirPlay and Bluetooth picker as its last row.

import Foundation
import JukeboxKit
import Observation

/// Somewhere the music can play other than here.
struct PlayOnDevice: Identifiable, Hashable {
    enum Kind: String, Hashable { case chromecast, upnp, jellyfin, subsonicJukebox }
    let id: String
    let name: String
    let kind: Kind
    /// A Chromecast's "host:port"; a UPnP renderer's control addresses
    /// (UPnPRooms); a Jellyfin session's id; the server's id
    /// for its jukebox.
    let address: String
    /// A second line where the name alone does not say it ("Jellyfin Web").
    var detail: String? = nil
    /// The line as a row shows it. Another device of this app on a version
    /// from before the name is a session whose client is "Jukebox"
    /// (ClientIdentity).
    var shownDetail: String? { kind == .jellyfin && detail == "Jukebox" ? "Hemony" : detail }
    /// A server's own player (a Jellyfin client, a Subsonic jukebox): how
    /// its account keeps ids, tagged while several accounts are on. It is
    /// sent that server's own ids, and plays only that server's songs.
    var ids = AccountIDs(nil)

    /// Its `play_on` target (docs/STATS.md).
    var statsTarget: String {
        switch kind {
        case .chromecast: "chromecast"
        case .upnp: "upnp"
        case .jellyfin: "jellyfin"
        case .subsonicJukebox: "subsonic_jukebox"
        }
    }
}

extension PlayOnDevice {
    /// As kept on this device (`PlayOn.kept`).
    init?(kept: [String: String]) {
        guard let id = kept["id"], let name = kept["name"], let address = kept["address"],
              let kind = kept["kind"].flatMap(Kind.init(rawValue:)) else { return nil }
        self.init(id: id, name: name, kind: kind, address: address,
                  detail: kept["detail"].flatMap { $0.isEmpty ? nil : $0 })
    }

    var kept: [String: String] {
        ["id": id, "name": name, "kind": kind.rawValue, "address": address, "detail": detail ?? ""]
    }

    /// The id its server knows the entry's song by.
    func serverID(_ entry: RemoteEntry) -> ItemID {
        ids.save(entry.track.id) ?? entry.track.id
    }
}

/// One source of devices.
protocol PlayOnFinder: AnyObject {
    /// Looks until `stop`, telling every change of what it found.
    func start(_ found: @escaping ([PlayOnDevice]) -> Void)
    func stop()
}

/// Bytes to and from a Chromecast; callbacks on the main actor.
protocol CastSocket: AnyObject {
    /// The bytes as they come; nil once the connection closed or failed.
    var received: ((Data?) -> Void)? { get set }
    func send(_ data: Data)
    func close()
}

/// A song for a remote player: the server's own id, and the plain file a
/// Chromecast fetches itself.
struct RemoteEntry {
    let track: Track
    let stream: CastStream
    let artworkURL: URL?
}

/// What a remote player says of itself.
struct RemoteStatus {
    /// Into what `load` and `append` gave it; nil when it holds nothing.
    var index: Int?
    var position: TimeInterval = 0
    var isPlaying = false
    var isBuffering = false
    /// It stopped by itself after its last entry.
    var hasEnded = false
    /// It could not play what it was given.
    var failed = false
    /// It plays something it was never given: someone chose there.
    var takenOver = false
    /// 0...1, where it says.
    var volume: Double?
}

/// A device the queue plays on, as an engine.
protocol RemotePlayer: AnyObject {
    var device: PlayOnDevice { get }
    /// It tells the server of its plays itself (a Jellyfin client), so the
    /// queue does not, or every play would count twice.
    var reportsItself: Bool { get }
    /// How many entries it holds at once: 1 plays one song and is given
    /// the next when it ends.
    var capacity: Int { get }
    /// Play `entries[0]` from `position`, the rest after it.
    func load(_ entries: [RemoteEntry], at position: TimeInterval, play: Bool) async throws
    func append(_ entries: [RemoteEntry]) async throws
    func resume() async throws
    func pause() async throws
    func seek(to position: TimeInterval) async throws
    func setVolume(_ level: Double) async throws
    func stop() async
    /// Throws once it is gone.
    func status() async throws -> RemoteStatus
    /// It can be told another song after the current one, or none, without
    /// the current one loaded again (a Sonos's queue, a Chromecast's next).
    var replacesNext: Bool { get }
    /// What follows the current entry becomes `entries` (empty: nothing).
    func replaceNext(_ entries: [RemoteEntry]) async throws
}

extension RemotePlayer {
    var replacesNext: Bool { false }
    func replaceNext(_ entries: [RemoteEntry]) async throws {}
}

// MARK: - The list

@Observable
final class PlayOn {
    /// What the finders see, while the list is open.
    private(set) var devices: [PlayOnDevice] = []
    /// Chromecasts, by the platform (Linux: Avahi; Apple's: Bonjour).
    @ObservationIgnored var castFinder: (any PlayOnFinder)?
    @ObservationIgnored var castPlayer: ((PlayOnDevice) -> (any RemotePlayer)?)?
    /// A Sonos and other UPnP renderers (Linux: SSDP and Avahi; Apple's:
    /// Bonjour, the Sonos rooms alone).
    @ObservationIgnored var rendererFinder: (any PlayOnFinder)?
    @ObservationIgnored var rendererPlayer: ((PlayOnDevice) -> (any RemotePlayer)?)?
    @ObservationIgnored weak var player: PlayQueue?
    @ObservationIgnored private var finders: [any PlayOnFinder] = []
    @ObservationIgnored private var found: [ObjectIdentifier: [PlayOnDevice]] = [:]
    /// The kept Sonos rooms asked this look whether they moved (`refreshKept`).
    @ObservationIgnored private var askedKept: Set<String> = []

    /// The list opened: look, and only now, so no prompt for the local
    /// network comes at launch.
    func look() {
        stopLooking()
        var all: [any PlayOnFinder] = []
        if let castFinder { all.append(castFinder) }
        if let rendererFinder { all.append(rendererFinder) }
        // Not offline: a device elsewhere plays from the server, not from
        // the songs on this one.
        // Several accounts on: each one's own (docs/MULTI-SERVER.md section 6).
        if player?.offline?.isOffline != true, let server = player?.server {
            for (member, ids) in server.accountIDs {
                if let jellyfin = member as? JellyfinServer {
                    all.append(JellyfinSessionFinder(client: jellyfin.client, ids: ids))
                } else if let subsonic = member as? SubsonicClient {
                    all.append(SubsonicJukeboxFinder(client: subsonic, ids: ids))
                }
            }
        }
        finders = all
        askedKept = []
        for finder in all {
            let key = ObjectIdentifier(finder)
            finder.start { [weak self] devices in
                guard let self else { return }
                self.found[key] = devices
                self.devices = self.finders.flatMap { self.found[ObjectIdentifier($0)] ?? [] }
                self.refreshKept(devices)
            }
        }
    }

    func stopLooking() {
        for finder in finders { finder.stop() }
        finders = []
        found = [:]
        devices = []
    }

    /// Play here (nil) or on `device`.
    func choose(_ device: PlayOnDevice?) {
        guard let player, device?.id != player.playsOn?.id else { return }
        guard let device else {
            Stats.track(.playOn, ["target": "this_device"])
            UserDefaults.standard.removeObject(forKey: Self.lastKey)
            player.playHere()
            return
        }
        Self.keep(device)
        // No question before a TV or a speaker is handed the account's
        // token or key; the notice added nothing. docs/PRIVACY.md says what
        // the device gets.
        start(device)
    }

    private func start(_ device: PlayOnDevice) {
        guard let player else { return }
        Stats.track(.playOn, ["target": device.statsTarget])
        guard let remote = remotePlayer(for: device, server: player.server) else { return }
        guard Self.handsAddresses(device), let server = player.server else {
            player.play(on: remote)
            return
        }
        // Plex's own token for the device first (PlexServer.prepareCast).
        Task { @MainActor [weak player] in
            do {
                try await server.prepareCast()
            } catch {
                player?.showError("\(device.name) could not be given a key of its own by the server. Play On stays on this device.")
                return
            }
            player?.play(on: remote)
        }
    }

    // MARK: Kept

    private static let keptKey = "playOn.kept"
    private static let lastKey = "playOn.last"

    /// The TVs and speakers chosen before, newest first, kept on this
    /// device: Siri and Shortcuts name them without a look (PlayOnIntent),
    /// and the last one is taken up again after a relaunch
    /// (`PlayQueue.rejoinSpeaker`). A Jellyfin session's id ends with the
    /// session, so those are not kept.
    // ponytail: the address as last found; a speaker given another one
    // by the router is right again at the next look.
    static var kept: [PlayOnDevice] {
        get { (UserDefaults.standard.array(forKey: keptKey) as? [[String: String]] ?? []).compactMap(PlayOnDevice.init(kept:)) }
        set { UserDefaults.standard.set(newValue.prefix(8).map(\.kept), forKey: keptKey) }
    }

    /// Where the music was sent last, unless it came back here since.
    static var last: PlayOnDevice? {
        guard let id = UserDefaults.standard.string(forKey: lastKey) else { return nil }
        return kept.first { $0.id == id }
    }

    private static func keep(_ device: PlayOnDevice) {
        UserDefaults.standard.set(device.id, forKey: lastKey)
        guard handsAddresses(device) else { return }
        kept = [device] + kept.filter { $0.id != device.id }
    }

    /// A kept device found again, perhaps at another address or name. Siri
    /// and Shortcuts play there without the list, and a speaker does not
    /// prove who it is: a Sonos's kept address changes only once the room
    /// no longer answers there.
    private func refreshKept(_ devices: [PlayOnDevice]) {
        let old = Self.kept
        let new = old.map { kept in
            guard let now = devices.first(where: { $0.id == kept.id }) else { return kept }
            guard now.address != kept.address, let was = UPnPRooms.sonosDescription(of: kept) else { return now }
            guard askedKept.insert(kept.id).inserted else { return kept }
            Task {
                let answer = try? await UPnPRenderer.description(at: was)
                guard UPnPRooms.hasMoved(kept.id, answeredBy: answer?.udn) else { return }
                // Read again: another choice may have been kept meanwhile.
                Self.kept = Self.kept.map { $0.id == kept.id && $0.address == kept.address ? now : $0 }
            }
            return kept
        }
        if new != old { Self.kept = new }
    }

    /// Whether a speaker's song address is the song `id`'s: Jellyfin's
    /// and Emby's carry it in the path, Subsonic's as `id`. Plex's carry
    /// the file's part, so a Plex queue is never taken up again.
    static func names(_ uri: String, _ id: ItemID) -> Bool {
        let id = AccountTag.split(id)?.bare ?? id
        guard let address = URLComponents(string: uri) else { return false }
        return address.path.split(separator: "/").contains { $0 == id }
            || address.queryItems?.contains { $0.name == "id" && $0.value == id } == true
    }

    /// A TV or a speaker: it is handed addresses to fetch the songs itself.
    static func handsAddresses(_ device: PlayOnDevice) -> Bool {
        device.kind == .chromecast || device.kind == .upnp
    }

    /// The accounts of a server, a merged one's each.
    private static func accounts(_ server: (any MusicServer)?) -> [ServerCredentials] {
        (server as? MergedServer)?.members.map(\.credentials) ?? [server?.credentials].compactMap { $0 }
    }

    /// Counted when the system's AirPlay list is opened from ours: which
    /// speaker is chosen there is the system's.
    func airPlayOpened() {
        Stats.track(.playOn, ["target": "airplay"])
    }

    /// Whether the server's every address carries the password itself
    /// (`p=enc:`, ServerSecret.subsonicPassword): any account of it.
    static func sendsPassword(_ server: (any MusicServer)?) -> Bool {
        accounts(server).contains { account in
            if case .subsonicPassword = account.secret { return true }
            return false
        }
    }

    static func passwordStaysHere(_ device: PlayOnDevice) -> String {
        "\(device.name) would be sent your password with every song, as this server signs in with nothing else. Play On stays on this device for it."
    }

    private func remotePlayer(for device: PlayOnDevice, server: (any MusicServer)?) -> (any RemotePlayer)? {
        switch device.kind {
        case .chromecast, .upnp:
            // The TV (the speaker) fetches the songs itself: it cannot reach
            // a server on this computer's own loopback. Several on: any of
            // them, as each song comes from its own.
            if let host = Self.accounts(server).lazy.compactMap({ $0.serverURL.host?.lowercased() })
                .first(where: { $0 == "localhost" || $0.hasPrefix("127.") || $0 == "::1" || $0 == "[::1]" }) {
                player?.showError("\(device.name) cannot reach a server at \(host): use its address on this network.")
                return nil
            }
            // A server that signs in with the password itself has it in
            // every song's address (`p=enc:`, ServerSecret.subsonicPassword):
            // those addresses do not go to another device.
            if Self.sendsPassword(server) {
                player?.showError(Self.passwordStaysHere(device))
                return nil
            }
            return device.kind == .chromecast ? castPlayer?(device) : rendererPlayer?(device)
        case .jellyfin:
            guard let jellyfin = Self.member(of: device, server) as? JellyfinServer else { return nil }
            return JellyfinSessionPlayer(device: device, client: jellyfin.client)
        case .subsonicJukebox:
            guard let subsonic = Self.member(of: device, server) as? SubsonicClient else { return nil }
            return SubsonicJukeboxPlayer(device: device, client: subsonic)
        }
    }

    /// The account a server's own player belongs to: the server itself with
    /// one account on.
    private static func member(of device: PlayOnDevice, _ server: (any MusicServer)?) -> (any MusicServer)? {
        server?.accountIDs.first { $0.ids == device.ids }?.server
    }

    /// "“Song” isn’t on Navidrome.": a song a server's own player is passed
    /// over for, said as offline says a song is not on the device.
    static func notThere(_ track: Track, on device: PlayOnDevice, _ server: (any MusicServer)?) -> String {
        guard let account = member(of: device, server)?.credentials else { return "" }
        return String(localized: "“\(track.name)” isn’t on \(ServerWords.name(of: account)).")
    }

    static func nothingFurther(on device: PlayOnDevice, _ server: (any MusicServer)?) -> String {
        guard let account = member(of: device, server)?.credentials else { return "" }
        return String(localized: "Nothing further in the queue is on \(ServerWords.name(of: account)).")
    }
}

// MARK: - The queue, playing elsewhere

extension PlayQueue {
    /// Hand the queue to `remote`, from where it is now. The play goes on as
    /// the same play here: no skip, no second count. A Jellyfin client counts
    /// the song again at its own start when it was counted here already
    /// (docs/ARCHITECTURE.md, "Playing on other devices"), and Hemony as that client hears it
    /// from where it was handed over, so a song handed over near its end
    /// is a skip in that one's history.
    func play(on remote: any RemotePlayer) {
        let old = playingElsewhere
        let wasPlaying = isPlaying || wantsToPlay
        let position = elapsed
        // A Jellyfin client reports the song itself from now on: the server
        // hears that it stopped here.
        if remote.reportsItself, let playing, playing.startSentHere, let server = reportingServer {
            let report = PlaybackReport(trackID: playing.reportID, position: position, isPaused: false,
                                        playSessionID: playing.playSessionID)
            Task { await server.report(.stopped, report) }
        }
        engineHalt()
        engineRuns(false)
        playingElsewhere = remote
        playsOn = remote.device
        remoteVolume = nil
        remoteFailures = 0
        if let old { Task { await old.stop() } }
        if let currentIndex {
            // A song its server lacks goes on from the next it has.
            if copyThere(queue[currentIndex]) == nil {
                load(currentIndex, play: wasPlaying)
            } else {
                remoteLoad(from: currentIndex, at: position, play: wasPlaying)
            }
        }
        startRemotePoll()
    }

    /// Back here, from where the remote is, playing if it played. The
    /// remote is told to stop, except when `stopping` is false: it plays
    /// what someone chose there.
    func playHere(stopping: Bool = true) {
        guard let remote = playingElsewhere else { return }
        let wasPlaying = isPlaying || wantsToPlay
        let position = elapsed
        endRemote()
        if stopping { Task { await remote.stop() } }
        guard let entry = current, let playing else { return }
        // Not cleared at once by PlainHTTPGuard: `load` waits for it, and
        // the song starts again from its start.
        guard let url = address(of: entry, playSessionID: playing.playSessionID) else {
            if let currentIndex { load(currentIndex, play: wasPlaying) }
            return
        }
        engineReplace(with: url, entry: entry, playSessionID: playing.playSessionID, play: wasPlaying)
        takeSound(of: entry)
        wantsToPlay = wasPlaying
        engineStart(wasPlaying)
        if position > 1 { seek(to: position) }
        preloadNext()
    }

    /// The remote let go (gone, or the queue stopped): nothing elsewhere.
    func endRemote() {
        remotePoll?.cancel()
        remotePoll = nil
        playingElsewhere = nil
        remoteHeld = []
        playsOn = nil
        remoteVolume = nil
    }

    /// The device's own level, set from the volume slider while it plays
    /// elsewhere; the listener's level here is not touched.
    func setRemoteVolume(_ level: Double) {
        let level = min(1, max(0, level))
        remoteVolume = level
        remoteDo { try await $0.setVolume(level) }
    }

    /// The entries the remote should hold from `index` on: one where the
    /// next must wait for the queue (Repeat One, the sleep timer's End of
    /// Song), else as many as it takes.
    private func remoteWindow(from index: Int, capacity: Int) -> [QueueEntry] {
        guard queue.indices.contains(index) else { return [] }
        let count = repeatMode == .one || sleepChoice == .endOfSong ? 1 : max(1, capacity)
        var window = Array(queue[index..<min(queue.count, index + count)])
        // A server's own player holds its server's songs up to the first it
        // lacks, which the queue passes over when it gets there.
        if playsOn?.ids.tag != nil { window = Array(window.prefix { copyThere($0) != nil }) }
        // Songs of several servers: one at a time, each from its own
        // server (docs/MULTI-SERVER.md section 6). One server's go as before.
        if server is MergedServer,
           Set(window.map { AccountTag.split(chooseCopy($0, here: false).track.id)?.tag }).count > 1 {
            return [window[0]]
        }
        return window
    }

    /// `index` from its `position`, with what follows it.
    func remoteLoad(from index: Int, at position: TimeInterval, play: Bool) {
        guard let remote = playingElsewhere, let server else { return }
        let entries = remoteWindow(from: index, capacity: remote.capacity)
        guard remoteMayFetch(from: server, entries, retry: { [weak self] in
            self?.remoteLoad(from: index, at: position, play: play)
        }), !entries.isEmpty else { return }
        remoteHeld = entries.map(\.id)
        remoteSettled = Date().addingTimeInterval(1.5)
        let items = entries.map { remoteEntry($0, server: server) }
        remoteDo { try await $0.load(items, at: position, play: play) }
    }

    /// The queue changed (an edit, the radio's picks): what the remote holds
    /// from the current entry on is brought in line. Added songs are added;
    /// anything else loads it again from where it is.
    func remoteQueueChanged() {
        guard let remote = playingElsewhere, let server, let current, let currentIndex,
              remoteMayFetch(from: server) else { return }
        let wanted = remoteWindow(from: currentIndex, capacity: remote.capacity).map(\.id)
        guard let here = remoteHeld.firstIndex(of: current.id) else {
            remoteLoad(from: currentIndex, at: elapsed, play: wantsToPlay)
            return
        }
        let held = Array(remoteHeld[here...])
        if held == wanted { return }
        if wanted.count > held.count, Array(wanted.prefix(held.count)) == held {
            let more = wanted[held.count...].compactMap { id in queue.first { $0.id == id } }
            guard remoteMayFetch(from: server, more, retry: { [weak self] in self?.remoteQueueChanged() }) else { return }
            remoteHeld += more.map(\.id)
            let items = more.map { remoteEntry($0, server: server) }
            remoteDo { try await $0.append(items) }
        } else if remote.replacesNext, held.first == wanted.first {
            // Another song next, or none (Repeat One, End of Song): only
            // the next is told again, the song playing plays on.
            let tail = wanted.dropFirst().compactMap { id in queue.first { $0.id == id } }
            guard remoteMayFetch(from: server, tail, retry: { [weak self] in self?.remoteQueueChanged() }) else { return }
            remoteHeld = Array(remoteHeld[...here]) + tail.map(\.id)
            let items = tail.map { remoteEntry($0, server: server) }
            remoteDo { try await $0.replaceNext(items) }
        } else if held.count > wanted.count, Array(held.prefix(wanted.count)) == wanted {
            // It holds more than it should (Repeat One turned on): it is told
            // when the song ends, as the engines are.
            return
        } else {
            remoteLoad(from: currentIndex, at: elapsed, play: wantsToPlay)
        }
    }

    /// Asked where the addresses for a TV or a speaker are made, so an
    /// account switched to while it plays there is asked too: the password
    /// itself never goes to one (PlayOn.sendsPassword), and the music comes
    /// back here.
    private func remoteMayFetch(from server: any MusicServer, _ entries: [QueueEntry] = [],
                                retry: @escaping () -> Void = {}) -> Bool {
        guard let device = playsOn, PlayOn.handsAddresses(device) else { return true }
        // Over plain http each address carries a token, which the TV
        // fetches with on this device's network: only while that is the
        // server's own (PlainHTTPGuard), as this device's own streams. Not
        // known at once (a name not looked up lately), nothing goes yet: it
        // is asked off the main thread, then `retry`; away, back here,
        // where the song says why (`load`).
        if let unclear = entries.lazy.map({ server.castURL(for: self.chooseCopy($0, here: false).track).url })
            .first(where: { !PlainHTTPGuard.mayFetchNow($0) }) {
            let remote = playingElsewhere
            Task { [weak self] in
                let refusal = await Task.detached { PlainHTTPGuard.refusal(for: unclear) }.value
                guard let self, let remote, self.playingElsewhere === remote else { return }
                if refusal == nil { retry() } else { self.playHere() }
            }
            return false
        }
        if PlayOn.sendsPassword(server) {
            playHere()
            showError(PlayOn.passwordStaysHere(device))
            return false
        }
        return true
    }

    /// The entry's chosen copy, from its own server (`chooseCopy`); on a
    /// server's own player, that server's copy, also for the song that
    /// began here from another.
    private func remoteEntry(_ entry: QueueEntry, server: any MusicServer) -> RemoteEntry {
        let chosen = chooseCopy(entry, here: false)
        let entry = copyThere(chosen) ?? chosen
        return RemoteEntry(track: entry.track, stream: server.castURL(for: entry.track),
                    artworkURL: entry.track.artwork.map { server.castArtworkURL($0, maxPixelSize: 600) })
    }

    /// One call to the remote, in order after the ones before; a failure
    /// counts towards losing it (`remoteTick`).
    func remoteDo(_ call: @escaping (any RemotePlayer) async throws -> Void) {
        guard let remote = playingElsewhere else { return }
        let before = remoteCalls
        remoteCalls = Task { [weak self] in
            await before?.value
            do {
                try await call(remote)
            } catch {
                self?.remoteFailures += 1
            }
        }
    }

    private func startRemotePoll() {
        remotePoll?.cancel()
        remotePoll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                await self.remoteTick()
            }
        }
    }

    /// Once a second: where the remote is, followed.
    private func remoteTick() async {
        guard let remote = playingElsewhere else { return }
        // The sleep timer runs on the player's ticks; the iPhone's engine,
        // empty now, gives none.
        checkSleep()
        let status: RemoteStatus
        do {
            status = try await remote.status()
        } catch {
            remoteFailures += 1
            guard remoteFailures >= 3, playingElsewhere === remote else { return }
            // A Chromecast's connection lost while it played on (this device
            // asleep): taken up again on a fresh one, once.
            if let cast = remote as? CastPlayer, cast.connected,
               let fresh = playOn.castPlayer?(remote.device) as? CastPlayer {
                fresh.rejoin(from: cast)
                cast.drop()
                playingElsewhere = fresh
                remoteFailures = 0
            } else {
                lost(remote)
            }
            return
        }
        guard playingElsewhere === remote else { return }
        remoteFailures = 0
        if let volume = status.volume { remoteVolume = volume }
        // Just loaded: what it says may still be the song before.
        let settling = Date() < remoteSettled
        if !settling, status.failed {
            entryFailed(reason: "network")
            // A TV or a speaker fetches the songs itself, and trusts only
            // certificates it knows: a home server's own one it refuses,
            // without a word.
            if remote.device.kind == .chromecast || remote.device.kind == .upnp,
               server?.credentials.serverURL.scheme == "https" {
                showError("\(remote.device.name) could not play from the server: it needs the server's address on this network, with a certificate it trusts.")
            }
            return
        }
        if !settling, status.takenOver {
            letGo(remote)
            return
        }
        // Moved on by itself, as a gapless engine does (or back, by
        // Previous on the device itself).
        if !settling, let index = status.index, let current, let here = remoteHeld.firstIndex(of: current.id),
           index != here, index < remoteHeld.count,
           let next = queue.firstIndex(where: { $0.id == remoteHeld[index] }) {
            let finished = finishCurrent()
            begin(queue[next], at: next, playSessionID: UUID().uuidString)
            deliver(finished)
            checkRadioSupply()
        }
        if !settling, status.hasEnded {
            remoteSettled = Date().addingTimeInterval(1.5)
            entryEnded()
            return
        }
        if isBuffering != status.isBuffering { isBuffering = status.isBuffering }
        // Before showPlaying, so what it tells the lock screen has the new
        // place. Holding nothing yet (a Chromecast between a LOAD and its
        // answer): its 0 is no place, and a save then would keep it.
        if status.index != nil, let position = status.position.plausibleSeconds, abs(position - elapsed) > 0.5 {
            let jumped = abs(position - elapsed) > 2
            elapsed = position
            // Sought on the TV or the speaker itself: the lock screen's
            // time follows (AudioPlayer; Linux's MPRIS follows by itself).
            if jumped { publishNowPlaying() }
        }
        let justStarted = engineRuns(status.isPlaying)
        showPlaying(status.isPlaying || (status.isBuffering && wantsToPlay), justStarted: justStarted)
        if status.isPlaying { reportWhilePlaying() }
    }

    /// Someone chose something else on the device itself: here again,
    /// paused, and what plays there is left to play. Before (the audit),
    /// Now
    /// Playing kept the old song with the other one's time, and Next here
    /// replaced their choice.
    private func letGo(_ remote: any RemotePlayer) {
        let name = remote.device.name
        wantsToPlay = false
        isPlaying = false
        playHere(stopping: false)
        pause()
        showError("\(name) is playing something else now.")
    }

    /// Gone (switched off, out of reach): here again, paused where it was.
    private func lost(_ remote: any RemotePlayer) {
        let name = remote.device.name
        wantsToPlay = false
        isPlaying = false
        playHere()
        pause()
        showError("Lost the connection to \(name).")
        // A Sonos holds the songs after this one and may play on, out of
        // reach for a moment only (the phone waking): taken up again then,
        // or Play here starts the same song a second time.
        if remote.device.kind == .upnp {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                self?.rejoinSpeaker()
            }
        }
    }

    /// The speaker chosen last (`PlayOn.last`) plays this queue's songs by
    /// itself: the app was closed, or lost it for a moment, while it played
    /// its own queue on. The queue goes back to it, at the song and the
    /// place it is at, rather than playing the same song here too. Only a
    /// UPnP renderer: a Chromecast's session ends with the app.
    // ponytail: the speaker is given its songs again from where it is, a
    // second's gap; reading its own queue (Browse Q:0) would spare it.
    func rejoinSpeaker() {
        guard playingElsewhere == nil, !isPlaying, let device = PlayOn.last, device.kind == .upnp,
              let renderer = UPnPRooms.renderer(for: device) else { return }
        Task { [weak self] in
            guard let state = try? await renderer.state(), state == .playing,
                  let position = try? await renderer.position(), let uri = position.trackURI,
                  let self, self.playingElsewhere == nil, !self.isPlaying,
                  let index = self.queue.firstIndex(where: { PlayOn.names(uri, $0.track.id) }),
                  let remote = self.playOn.rendererPlayer?(device) else { return }
            if index != self.currentIndex { self.load(index, play: false) }
            self.elapsed = position.elapsed
            self.wantsToPlay = true
            self.play(on: remote)
        }
    }
}

extension PlayQueue {
    /// The entry as the server of the player it plays on has it, nil when
    /// that server lacks the song: several accounts on, a Jellyfin client
    /// or a Subsonic jukebox plays only its own server's songs
    /// (docs/MULTI-SERVER.md section 6). The entry itself anywhere else.
    func copyThere(_ entry: QueueEntry) -> QueueEntry? {
        guard let ids = playsOn?.ids, ids.tag != nil, ids.save(entry.track.id) == nil else { return entry }
        return library?.copyTracks(of: entry.track.id).first { ids.save($0.id) != nil }.map(entry.retagged)
    }
}

// MARK: - Jellyfin's other clients

/// The user's other Jellyfin clients that take remote control (Jellyfin
/// Web, the Android app, a TV), asked every 5 s while the list is open.
final class JellyfinSessionFinder: PlayOnFinder {
    private let client: JellyfinClient
    private let ids: AccountIDs
    private var task: Task<Void, Never>?

    init(client: JellyfinClient, ids: AccountIDs = AccountIDs(nil)) {
        self.client = client
        self.ids = ids
    }

    func start(_ found: @escaping ([PlayOnDevice]) -> Void) {
        let client = client, ids = ids
        task = Task {
            while !Task.isCancelled {
                if let sessions = try? await client.remoteSessions() {
                    found(sessions.map {
                        PlayOnDevice(id: "jellyfin-" + $0.id, name: $0.deviceName, kind: .jellyfin,
                                     address: $0.id, detail: $0.client, ids: ids)
                    })
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }
}

/// A Jellyfin client plays the queue itself and reports its plays; it is
/// sent up to 100 songs at once (3.3 kB of ids, within a proxy's 8 kB line,
/// as JellyfinClient.idsPerRequest).
final class JellyfinSessionPlayer: RemotePlayer {
    let device: PlayOnDevice
    let reportsItself = true
    let capacity = 100
    private let client: JellyfinClient
    private var held: [ItemID] = []
    private var index: Int?
    private var wasPlaying = false
    /// Looks in a row at a song it was never given.
    private var strangers = 0

    init(device: PlayOnDevice, client: JellyfinClient) {
        self.device = device
        self.client = client
    }

    func load(_ entries: [RemoteEntry], at position: TimeInterval, play: Bool) async throws {
        held = entries.map(device.serverID)
        index = 0
        wasPlaying = false
        strangers = 0
        try await client.play(held, startIndex: 0, at: position, onSession: device.address)
        if !play { try await client.send(.pause, toSession: device.address) }
    }

    func append(_ entries: [RemoteEntry]) async throws {
        let ids = entries.map(device.serverID)
        held += ids
        try await client.add(ids, toSession: device.address)
    }

    func resume() async throws { try await client.send(.unpause, toSession: device.address) }
    func pause() async throws { try await client.send(.pause, toSession: device.address) }
    func seek(to position: TimeInterval) async throws { try await client.seek(to: position, onSession: device.address) }
    func setVolume(_ level: Double) async throws { try await client.setVolume(level, onSession: device.address) }

    func stop() async {
        try? await client.send(.stop, toSession: device.address)
    }

    func status() async throws -> RemoteStatus {
        guard let session = try await client.remoteSession(id: device.address) else {
            throw MusicServerError.notFound
        }
        var status = RemoteStatus(volume: session.volume)
        guard let id = session.nowPlayingID else {
            // Nothing playing after the last song played: the end.
            status.hasEnded = wasPlaying && index == held.count - 1
            status.index = index
            return status
        }
        // The same song can be in the queue twice: looked for from where
        // it was, forwards, then back (Previous there).
        let from = min(index ?? 0, held.count)
        guard let found = held[from...].firstIndex(of: id) ?? held[..<from].lastIndex(of: id) else {
            // A song it was never given: chosen there, or the far client
            // still saying the one before. Waiting meanwhile, and let go
            // after 5 looks in a row.
            // ponytail: 5 s, a guess at the slowest client's report.
            strangers += 1
            status.isBuffering = true
            status.takenOver = strangers >= 5
            return status
        }
        strangers = 0
        index = found
        wasPlaying = true
        status.index = index
        status.position = session.position
        status.isPlaying = !session.isPaused
        return status
    }
}

// MARK: - A Subsonic server's jukebox

/// The server's own speakers, where the user has the jukebox role and the
/// server answers for it (Navidrome only with Jukebox.Enabled).
final class SubsonicJukeboxFinder: PlayOnFinder {
    private let client: SubsonicClient
    private let ids: AccountIDs
    private var task: Task<Void, Never>?

    init(client: SubsonicClient, ids: AccountIDs = AccountIDs(nil)) {
        self.client = client
        self.ids = ids
    }

    func start(_ found: @escaping ([PlayOnDevice]) -> Void) {
        let client = client, ids = ids
        task = Task {
            guard await client.jukeboxAvailable(), !Task.isCancelled else { return }
            let credentials = client.credentials
            found([PlayOnDevice(id: "jukebox-" + credentials.serverID, name: "\(credentials.kind.displayName) Jukebox",
                                kind: .subsonicJukebox, address: credentials.serverID,
                                detail: credentials.serverURL.host, ids: ids)])
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }
}

final class SubsonicJukeboxPlayer: RemotePlayer {
    let device: PlayOnDevice
    // ponytail: whether a jukebox's plays are scrobbled by the server is not
    // measured (no test server has one on); the app reports them.
    let reportsItself = false
    let capacity = 100
    private let client: SubsonicClient
    private var count = 0
    private var wantsToPlay = false
    private var index = 0

    init(device: PlayOnDevice, client: SubsonicClient) {
        self.device = device
        self.client = client
    }

    func load(_ entries: [RemoteEntry], at position: TimeInterval, play: Bool) async throws {
        count = entries.count
        index = 0
        wantsToPlay = play
        try await client.jukeboxSet(entries.map(device.serverID))
        if position > 1 { try await client.jukeboxSkip(to: 0, offset: position) }
        if play { try await client.jukeboxStart() }
    }

    func append(_ entries: [RemoteEntry]) async throws {
        count += entries.count
        try await client.jukeboxAdd(entries.map(device.serverID))
    }

    func resume() async throws {
        wantsToPlay = true
        try await client.jukeboxStart()
    }

    func pause() async throws {
        wantsToPlay = false
        try await client.jukeboxStop()
    }

    func seek(to position: TimeInterval) async throws {
        try await client.jukeboxSkip(to: index, offset: position)
    }

    func setVolume(_ level: Double) async throws { try await client.jukeboxGain(level) }

    func stop() async {
        try? await client.jukeboxStop()
        try? await client.jukeboxSet([])
    }

    func status() async throws -> RemoteStatus {
        let jukebox = try await client.jukeboxStatus()
        if let current = jukebox.currentIndex { index = current }
        var status = RemoteStatus(index: jukebox.currentIndex, position: jukebox.position,
                                  isPlaying: jukebox.playing, volume: jukebox.gain)
        // Stopped though it was asked to play, at the last song or past it.
        status.hasEnded = wantsToPlay && !jukebox.playing && (jukebox.currentIndex.map { $0 >= count - 1 } ?? true)
        if status.hasEnded { wantsToPlay = false }
        return status
    }
}

// MARK: - A Chromecast, spoken to by the app itself (Linux, the Mac)

/// The Default Media Receiver, given the song playing and the next in its
/// own queue (CastSession): it goes on by itself while this device sleeps,
/// and the queue follows it there (`status`) and hands it the one after.
/// Every rule and report stays the queue's. A connection lost meanwhile (a
/// long sleep) is taken up again on a fresh one (`rejoin(from:)`, from
/// `remoteTick`), and the queue follows what it played meanwhile.
// ponytail: one song ahead; asleep past it, the TV stops after the next and
// the queue goes on from there on waking.
final class CastPlayer: RemotePlayer {
    let device: PlayOnDevice
    let reportsItself = false
    let capacity = 2
    let replacesNext = true
    private let socket: any CastSocket
    private var session = CastSession()
    private var buffer = Data()
    private var closed = false
    private var heartbeat: Task<Void, Never>?
    /// The receiver's app was launched, or rejoined: what it says is ours.
    private var started = false
    /// Its app answered us on this connection: one lost after that may be
    /// rejoined once (the queue asks), and a rejoin that never got through
    /// is not tried again.
    private(set) var connected = false
    /// When it last said anything: it pings every few seconds, so a long
    /// silence is a connection gone without a word (asleep, out of reach).
    private var lastHeard = Date()
    /// The end it reached while we were away, told once.
    private var toldPlayedOut = false
    /// The addresses given since the last load, in order, and which of them
    /// it plays: `RemoteStatus.index`.
    private var held: [String] = []
    private var index = 0

    init(device: PlayOnDevice, socket: any CastSocket) {
        self.device = device
        self.socket = socket
        listen()
        // The receiver drops a sender it has not heard from in a while.
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self else { return }
                if !self.closed { self.send([self.session.ping()]) }
            }
        }
    }

    private func listen() {
        socket.received = { [weak self] data in
            guard let self else { return }
            guard let data else {
                self.closed = true
                return
            }
            self.lastHeard = Date()
            self.buffer.append(data)
            guard let messages = try? CastFrame.take(from: &self.buffer) else {
                self.closed = true
                self.socket.close()
                return
            }
            for message in messages { self.send(self.session.receive(message)) }
        }
    }

    /// Taken up where `old` lost its connection: what it was given and the
    /// conversation so far, its app not launched again.
    func rejoin(from old: CastPlayer) {
        held = old.held
        index = old.index
        session = old.session
        started = true
        lastHeard = Date()
        send(session.rejoin())
    }

    /// Let go without a word to the receiver: it plays on for the one that
    /// takes over.
    func drop() {
        heartbeat?.cancel()
        closed = true
        socket.close()
    }

    private func send(_ messages: [CastMessage]) {
        for message in messages { socket.send(CastFrame.encode(message)) }
    }

    private static func media(_ entry: RemoteEntry) -> CastMedia {
        let track = entry.track
        return CastMedia(url: entry.stream.url, contentType: entry.stream.contentType, title: track.name,
                         artist: track.artistLine, album: track.albumName, artworkURL: entry.artworkURL,
                         duration: track.duration > 0 ? track.duration : nil)
    }

    func load(_ entries: [RemoteEntry], at position: TimeInterval, play: Bool) async throws {
        guard let entry = entries.first else { return }
        let next = entries.dropFirst().first
        held = [entry, next].compactMap { $0?.stream.url.absoluteString }
        index = 0
        toldPlayedOut = false
        if !started {
            started = true
            lastHeard = Date()
            send(session.start())
        }
        send(session.load(Self.media(entry), next: next.map(Self.media), at: position, autoplay: play))
    }

    func append(_ entries: [RemoteEntry]) async throws {
        guard let next = entries.first else { return }
        held.append(next.stream.url.absoluteString)
        send(session.setNext(Self.media(next)))
    }

    func replaceNext(_ entries: [RemoteEntry]) async throws {
        held = Array(held.prefix(index + 1)) + entries.prefix(1).map(\.stream.url.absoluteString)
        send(session.setNext(entries.first.map(Self.media)))
    }
    func resume() async throws { send(session.play()) }
    func pause() async throws { send(session.pause()) }
    func seek(to position: TimeInterval) async throws { send(session.seek(to: position)) }
    func setVolume(_ level: Double) async throws { send(session.setVolume(level)) }

    func stop() async {
        send(session.stop())
        // A connection cancelled at once drops what it has not sent yet.
        try? await Task.sleep(for: .seconds(1))
        drop()
    }

    func status() async throws -> RemoteStatus {
        // ponytail: 15 s, three of its pings; not measured on a Chromecast.
        if started, !closed, Date().timeIntervalSince(lastHeard) > 15 {
            closed = true
            socket.close()
        }
        if closed || session.isClosed { throw MusicServerError.transport("the cast device closed the connection") }
        if session.isConnected { connected = true }
        var status = RemoteStatus(volume: session.volume)
        if session.playedOut, session.media == nil {
            // Back after a long sleep, it had played all it was given.
            index = max(0, held.count - 1)
            status.index = index
            status.hasEnded = !toldPlayedOut
            toldPlayedOut = true
            return status
        }
        // A LOAD never answered fails as one refused does: the queue goes on.
        if session.loadError != nil || session.loadIsOverdue() { status.failed = true }
        guard let media = session.media else {
            // Loaded, not answered yet: on its way, not paused (which the
            // handoff would save as a pause between songs).
            status.isBuffering = session.isLoading
            return status
        }
        // On to the next by itself: which one, by its address. One not
        // given (another sender's) leaves the index where it was.
        if let content = media.contentID, index < held.count,
           let found = held[index...].firstIndex(of: content) { index = found }
        status.index = index
        status.position = media.position()
        switch media.state {
        case .playing: status.isPlaying = true
        case .buffering: status.isBuffering = true
        case .paused: break
        case .idle:
            // Not between two songs of its queue, loading the next.
            if media.idleReason == "FINISHED", media.loadingItemID == nil { status.hasEnded = true }
            if media.idleReason == "ERROR" { status.failed = true }
        }
        return status
    }
}
