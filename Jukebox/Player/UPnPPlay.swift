// A Sonos, and any UPnP (DLNA) renderer, in Play On on every client, as
// Spotify lists them. The app speaks UPnP AV to it
// itself (JukeboxKit's UPnP.swift), as it speaks castv2 to a Chromecast.
//
// This is what every client shares: from a speaker's description to the
// rows of Play On, and the player. Each platform finds the descriptions its
// own way: Linux by Avahi and SSDP (Linux/App/UPnP.swift), Apple's by
// Bonjour (Player/SonosNetwork.swift; SSDP there would need Apple's
// multicast entitlement). Foundation only: Linux compiles this file as it is.

import Foundation
import JukeboxKit

/// What one look learnt from the descriptions it was given. One row a Sonos
/// group (rooms playing together), played through its coordinator; a bonded
/// surround or Sub is no row.
final class UPnPRooms {
    private var found: (([PlayOnDevice]) -> Void)?
    /// Each start's own: an answer to an earlier look is dropped.
    private var generation = 0
    private var asked: Set<URL> = []
    private var descriptions: [URL: UPnPDescription] = [:]
    private var sonosAnswered = false
    private var sonos: [PlayOnDevice] = []
    private var renderers: [String: PlayOnDevice] = [:]
    /// Where each renderer's row was read, by its udn.
    private var locations: [String: URL] = [:]

    func start(_ found: @escaping ([PlayOnDevice]) -> Void) {
        stop()
        self.found = found
    }

    func stop() {
        generation += 1
        found = nil
        asked = []
        descriptions = [:]
        sonosAnswered = false
        sonos = []
        renderers = [:]
        locations = [:]
    }

    /// A description to read, once a look. One on this computer only for
    /// Linux's check: from the network it would have the app ask what
    /// listens here alone.
    func consider(_ location: URL, allowingLoopback: Bool = false) {
        guard found != nil, allowingLoopback || !UPnPRenderer.isLoopback(location), asked.insert(location).inserted else { return }
        let generation = generation
        Task {
            guard let description = try? await UPnPRenderer.description(at: location),
                  generation == self.generation else { return }
            descriptions[location] = description
            if description.isSonos {
                await askSonos(location, generation)
            } else if let control = description.avTransport {
                // A second address naming a renderer already listed: it
                // stays where it was while it still answers there as
                // itself, so another machine cannot take its row.
                if let known = locations[description.udn], known != location {
                    let again = try? await UPnPRenderer.description(at: known)
                    guard generation == self.generation, again?.udn != description.udn else { return }
                }
                locations[description.udn] = location
                renderers[description.udn] = PlayOnDevice(
                    id: "upnp-" + description.udn, name: description.name, kind: .upnp,
                    address: Self.address(control, description.renderingControl),
                    detail: description.modelName ?? description.manufacturer)
                tell()
            }
        }
    }

    /// Every Sonos knows all the rooms: the first that answers says them.
    private func askSonos(_ location: URL, _ generation: Int) async {
        guard !sonosAnswered, let groups = try? await UPnPRenderer.sonosGroups(at: location),
              generation == self.generation, !sonosAnswered else { return }
        sonosAnswered = true
        var rows: [PlayOnDevice] = []
        for group in groups {
            // The coordinator's own description says where it is played on:
            // the one this look read already where it has one, else the
            // topology's, and only when it is that speaker's.
            let known = descriptions.first { $0.value.udn == group.coordinator }
            var description = known?.value ?? descriptions[group.location]
            if description == nil, !UPnPRenderer.isLoopback(group.location) || UPnPRenderer.isLoopback(location) {
                description = try? await UPnPRenderer.description(at: group.location)
            }
            guard generation == self.generation else { return }
            guard let description, description.udn == group.coordinator,
                  let control = description.avTransport else { continue }
            descriptions[known?.key ?? group.location] = description
            rows.append(PlayOnDevice(id: "sonos-" + group.coordinator, name: group.name, kind: .upnp,
                                     address: Self.address(control, description.renderingControl), detail: "Sonos"))
        }
        sonos = rows
        tell()
    }

    private func tell() {
        let others = renderers.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        found?(sonos + others)
    }

    /// The two control addresses in the device's one string.
    static func address(_ transport: URL, _ rendering: URL?) -> String {
        [transport.absoluteString, rendering?.absoluteString].compactMap { $0 }.joined(separator: " ")
    }

    /// Where a Sonos room's coordinator describes itself, by its control
    /// address; nil for any other device.
    static func sonosDescription(of device: PlayOnDevice) -> URL? {
        guard device.id.hasPrefix("sonos-"), let control = renderer(for: device)?.avTransport else { return nil }
        return URL(string: "/xml/device_description.xml", relativeTo: control)?.absoluteURL
    }

    /// Whether the Sonos room `id` left its address: `udn` is who answers
    /// there now, nil for no one.
    static func hasMoved(_ id: String, answeredBy udn: String?) -> Bool { udn.map { "sonos-" + $0 } != id }

    static func renderer(for device: PlayOnDevice) -> UPnPRenderer? {
        let parts = device.address.split(separator: " ").map(String.init)
        guard let transport = parts.first.flatMap(URL.init(string:)) else { return nil }
        return UPnPRenderer(avTransport: transport, renderingControl: parts.dropFirst().first.flatMap(URL.init(string:)))
    }
}

/// A renderer the queue plays on, so it goes on by itself while this
/// device sleeps. Before, when another app took over the media controls,
/// the Sonos stopped after one song until it was started again.
///
/// A Sonos is given the queue itself, up to `capacity` songs, in its own
/// queue (Q:0), and plays it from there (x-rincon-queue); Up Next's changes
/// are made in it, and GetPositionInfo's Track says where it is. Its queue
/// mirrors `held` one to one, the played songs kept, so Track 1 is held[0].
/// Any other renderer gets the song playing and the next ahead
/// (SetNextAVTransportURI), which one plays read off GetPositionInfo's
/// TrackURI; one with no SetNext plays one song at a time, the queue giving
/// it the next at the end. Every rule and report stays the queue's.
// ponytail: a group's volume is its coordinator's (Sonos's
// GroupRenderingControl sets the whole group's).
final class UPnPPlayer: RemotePlayer {
    let device: PlayOnDevice
    let reportsItself = false
    var capacity: Int { sonos == nil ? 2 : 100 }
    let replacesNext = true
    private let renderer: UPnPRenderer
    /// The coordinator's id (RINCON_…) while its own queue plays: a Sonos
    /// row's (UPnPRooms). Nil for another renderer, or a Sonos whose queue
    /// faulted at a load: it plays on with the next ahead.
    private var sonos: String?
    /// A Sonos's row, its queue faulted or not: a stop clears it.
    private let isSonos: Bool
    private var wantsToPlay = false
    /// Told to stop: a load still under way sends no Play after it. The
    /// stop is not in line behind the load (`PlayQueue.play(on:)`), so a
    /// quick switch to another speaker left this one playing the same song.
    private var stopped = false
    /// It played the song it holds: STOPPED is its end, not its start.
    private var sawPlaying = false
    private var loadFailed = false
    private var loadedAt = Date.distantPast
    /// Counted at every load, and set while one is under way: what the
    /// speaker says then may be of the song before (still PLAYING, then
    /// STOPPED by the new address), which would end the new one unheard.
    private var loads = 0
    private var loading: TimeInterval?
    /// The addresses given since the last load, in order, and which of them
    /// it plays: `RemoteStatus.index`.
    private var held: [URL] = []
    private var index = 0
    /// It faulted on SetNextAVTransportURI: not asked again until the next
    /// load, and the queue gives it each song at the end.
    private var takesNoNext = false
    /// The songs after the first on their way into a Sonos's queue, a call
    /// each: up to 99, so beside the queue's own calls (`remoteDo`), which
    /// Pause and Next would wait behind. A newer `fill` ends an older one
    /// between two songs. It is not cancelled: a cancelled call still
    /// reaches the speaker (HTTPTransport.swift), its song perhaps after
    /// the queue was cleared.
    private var filling: Task<Void, Never>?
    private var fill = 0
    /// A song did not get into the queue: nothing goes in after it, so
    /// `held` stays the start of what the app's queue believes is there,
    /// place for place. At its end the queue loads the next song itself.
    private var short = false
    /// Each speaker's last stop, by its id: played on again at once, the
    /// new player waits for what the old one still clears.
    private static var stops: [String: Task<Void, Never>] = [:]

    init?(device: PlayOnDevice) {
        guard let renderer = UPnPRooms.renderer(for: device) else { return nil }
        self.device = device
        self.renderer = renderer
        isSonos = device.id.hasPrefix("sonos-")
        if isSonos { sonos = String(device.id.dropFirst("sonos-".count)) }
    }

    private static func metadata(_ entry: RemoteEntry) -> String {
        let track = entry.track
        return DIDLLite.metadata(url: entry.stream.url, contentType: entry.stream.contentType, title: track.name,
                                 artist: track.artistLine, album: track.albumName, artworkURL: entry.artworkURL,
                                 duration: track.duration > 0 ? track.duration : nil)
    }

    private static func songs(_ entries: some Sequence<RemoteEntry>) -> [(url: URL, metadata: String)] {
        entries.map { ($0.stream.url, metadata($0)) }
    }

    func load(_ entries: [RemoteEntry], at position: TimeInterval, play: Bool) async throws {
        guard !stopped, let entry = entries.first else { return }
        wantsToPlay = play
        sawPlaying = false
        loadFailed = false
        takesNoNext = false
        loads += 1
        loading = position
        defer {
            loading = nil
            loadedAt = Date()
        }
        await Self.stops[device.id]?.value
        fill += 1
        await filling?.value
        guard !stopped else { return }
        held = [entry.stream.url]
        index = 0
        short = false
        if let sonos {
            do {
                // The first song alone, so it starts at once; the rest after.
                // Empty already, it faults (804): no matter.
                try? await renderer.clearQueue()
                try await renderer.enqueue(Self.songs([entry]))
                try await renderer.playQueue(of: sonos, at: 1)
            } catch {
                // Not measured on every Sonos: one whose queue faults plays
                // on with the next ahead, as before.
                self.sonos = nil
            }
            if await leftStopped() { return }
        }
        do {
            if sonos == nil { try await renderer.load(entry.stream.url, metadata: Self.metadata(entry)) }
            if await leftStopped() { return }
            if play { try await renderer.play() }
        } catch {
            if await leftStopped() { return }
            loadFailed = true
            throw error
        }
        // Not every renderer seeks before it plays; where it will not, the
        // song starts from its start.
        if position > 1 { try? await renderer.seek(to: position) }
        if await leftStopped() { return }
        let rest = Array(entries.dropFirst().prefix(capacity - 1))
        guard !rest.isEmpty else { return }
        if sonos != nil {
            fillUp(rest)
        } else {
            held += rest.map(\.stream.url)
            await giveNext(rest[0])
        }
    }

    /// `entries` at the end of its queue, after the ones on their way.
    private func fillUp(_ entries: [RemoteEntry]) {
        let before = filling, mine = fill
        filling = Task {
            await before?.value
            for entry in entries {
                guard mine == fill, !stopped, !short else { return }
                do {
                    try await renderer.enqueue(Self.songs([entry]))
                    // Held once the speaker has it: its queue and `held`
                    // stay one to one, so a song it never got is never
                    // skipped to.
                    held.append(entry.stream.url)
                } catch {
                    // Its answer may be all that was lost: out again.
                    try? await renderer.dequeue(from: held.count + 1, count: 1)
                    short = true
                }
                if await leftStopped() { return }
            }
        }
    }

    /// Told to stop while a call was under way: what that call did after
    /// the stop is undone, a song in the queue or a Play.
    private func leftStopped() async -> Bool {
        guard stopped else { return false }
        await silence()
        return true
    }

    private func silence() async {
        try? await renderer.stop()
        // The songs' addresses, the account's token in each, do not stay
        // on the speaker.
        if isSonos { try? await renderer.clearQueue() }
    }

    func append(_ entries: [RemoteEntry]) async throws {
        guard !stopped else { return }
        guard sonos != nil else {
            guard let next = entries.first else { return }
            held.append(next.stream.url)
            await giveNext(next)
            return
        }
        fillUp(entries)
    }

    func replaceNext(_ entries: [RemoteEntry]) async throws {
        guard !stopped else { return }
        guard sonos != nil else {
            held = Array(held.prefix(index + 1)) + entries.prefix(1).map(\.stream.url)
            await giveNext(entries.first)
            return
        }
        fill += 1
        await filling?.value
        guard !stopped else { return }
        // What already follows in the same order stays; from the first
        // difference on, out, and the new songs in at the end.
        let after = Array(held.dropFirst(index + 1))
        let same = zip(after, entries).prefix { $0.0 == $0.1.stream.url }.count
        let keep = index + 1 + same
        try await renderer.dequeue(from: keep + 1, count: held.count - keep)
        held = Array(held.prefix(keep))
        short = false
        fillUp(Array(entries.dropFirst(same)))
    }

    /// Never a throw: a renderer without SetNext is no lost speaker.
    private func giveNext(_ entry: RemoteEntry?) async {
        guard !takesNoNext else { return }
        do {
            try await renderer.setNext(entry?.stream.url, metadata: entry.map(Self.metadata) ?? "")
        } catch {
            takesNoNext = true
        }
    }

    func resume() async throws {
        // A Play that waited behind a load, the speaker left meanwhile.
        guard !stopped else { return }
        wantsToPlay = true
        try await renderer.play()
        _ = await leftStopped()
    }

    func pause() async throws {
        wantsToPlay = false
        try await renderer.pause()
    }

    func seek(to position: TimeInterval) async throws { try await renderer.seek(to: position) }
    func setVolume(_ level: Double) async throws { try await renderer.setVolume(Int((level * 100).rounded())) }

    func stop() async {
        stopped = true
        wantsToPlay = false
        let filling = filling
        let stop = Task {
            await silence()
            await filling?.value
        }
        Self.stops[device.id] = stop
        await stop.value
    }

    func status() async throws -> RemoteStatus {
        let load = loads
        let state = try await renderer.state()
        let position = try await renderer.position()
        let volume = try? await renderer.volume()
        var status = RemoteStatus(volume: volume.map { Double($0) / 100 })
        // A load under way, or one begun while it was asked: nothing it said
        // is of the song it is given.
        if let starting = loading ?? (load == loads ? nil : 0) {
            status.index = 0
            status.position = starting
            status.isBuffering = wantsToPlay
            return status
        }
        if loadFailed {
            status.failed = true
            return status
        }
        let stopped = state == .stopped || state == .noMedia
        if sonos != nil, !stopped, let track = position.track, held.indices.contains(track - 1),
           position.trackURI == nil || position.trackURI == held[track - 1].absoluteString {
            // In its queue: the place says it, the same song twice too.
            index = track - 1
        } else if sonos == nil || !stopped, let uri = position.trackURI, index < held.count,
                  let found = held[index...].firstIndex(where: { $0.absoluteString == uri }) {
            // On to the next by itself: which one, by its address. An
            // address not given (another app's) leaves the index where it was.
            index = found
        }
        status.index = index
        status.position = position.elapsed
        switch state {
        case .playing:
            status.isPlaying = true
            sawPlaying = true
        case .transitioning:
            status.isBuffering = true
        case .stopped, .noMedia:
            if wantsToPlay, sawPlaying {
                // Once: the queue loads the next, or stops. A Sonos at its
                // queue's end stops at the last song or back at Track 1 (not
                // measured): the end of the last song it holds. Stopped
                // anywhere else (a song it could not fetch), the queue goes
                // on from the one it was at.
                if sonos != nil, let track = position.track,
                   track == held.count || (track == 1 && index > 0) {
                    index = held.count - 1
                    status.index = index
                }
                status.hasEnded = true
                sawPlaying = false
                wantsToPlay = false
            } else if wantsToPlay, Date().timeIntervalSince(loadedAt) > 20 {
                // Asked to play and never did: it could not fetch the song.
                status.failed = true
                wantsToPlay = false
            }
        case .paused, nil:
            break
        }
        return status
    }
}
