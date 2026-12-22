// A check of Play On's UPnP side (UPnP.swift), JUKEBOX_CHECK=upnp:
// - with JUKEBOX_UPNP_DEVICE (a fake renderer's description on this
//   computer, dev/fake-upnp-renderer.py): found as a Sonos room, then a
//   song loaded with the next ahead, paused, played, sought, its volume
//   set; then not asked for 12 s, as an iPhone asleep, and one look must
//   find it went on to the next by itself and ended there. A Sonos (the
//   fake's device_description.xml) is given its queue instead: three songs,
//   Up Next changed (one kept, one out, one in) and one added, then asleep
//   through all four, and it must be found at the fourth, ended. Exit 0
//   when all of that came.
// - without: only looks, 10 s, and prints what Avahi and SSDP found on the
//   network. Nothing is played on a real speaker, ever. Exit 2: nothing
//   was checked, so a script never takes the look for a pass.

import CAdw
import Foundation
import JukeboxKit

enum UPnPCheck {
    private static var result: Int32 = 1
    private static var loop: OpaquePointer?
    private static let finder = UPnPFinder()

    static func run() -> Int32 {
        // A speaker's address read back as the queue's song (rejoinSpeaker).
        guard PlayOn.names("http://h:8096/Audio/abc/universal?api_key=t", "abc"),
              PlayOn.names("http://h/rest/stream?id=123&t=x", "123"),
              !PlayOn.names("http://h/rest/stream?id=123&t=x", "12"),
              !PlayOn.names("http://h:8096/Audio/abcd/universal", "abc") else {
            print("upnp check: a song's address misread")
            return 1
        }
        // A kept Sonos room keeps its address while it answers there.
        let kept = PlayOnDevice(id: "sonos-RINCON_1", name: "Room", kind: .upnp,
                                address: "http://10.0.0.5:1400/MediaRenderer/AVTransport/Control")
        guard UPnPRooms.sonosDescription(of: kept)?.absoluteString == "http://10.0.0.5:1400/xml/device_description.xml",
              !UPnPRooms.hasMoved(kept.id, answeredBy: "RINCON_1"), UPnPRooms.hasMoved(kept.id, answeredBy: "RINCON_2"),
              UPnPRooms.hasMoved(kept.id, answeredBy: nil) else {
            print("upnp check: a kept room's address given up or held wrongly")
            return 1
        }
        loop = g_main_loop_new(nil, 0)
        if UPnPFinder.testLocation == nil {
            finder.start { devices in
                for device in devices {
                    let host = UPnPFinder.renderer(for: device)?.avTransport.host ?? "?"
                    print("upnp check: found \(device.name) (\(device.detail ?? "")) at \(host)")
                }
            }
            g_timeout_add_seconds(10, { _ in
                MainActor.assumeIsolated { UPnPCheck.finish("looked for 10 s, nothing checked", 2) }
                return 0
            }, nil)
        } else {
            finder.start { devices in
                guard let device = devices.first else { return }
                print("upnp check: found \(device.name) (\(device.detail ?? "")), \(device.address)")
                Task { await play(on: device) }
            }
            g_timeout_add_seconds(90, { _ in
                MainActor.assumeIsolated { UPnPCheck.finish("timed out", 1) }
                return 0
            }, nil)
        }
        g_main_loop_run(loop)
        return result
    }

    private static func play(on device: PlayOnDevice) async {
        guard let player = UPnPPlayer(device: device) else { return finish("no control address", 1) }
        let track = Track(id: "check", name: "Check & Co", albumName: "Checks", artists: [ArtistRef(id: "a", name: "Jukebox")], duration: 6)
        let url = URL(string: "http://192.0.2.1:8096/Audio/check/universal?Container=mp3&api_key=t")!
        let entry = RemoteEntry(track: track, stream: CastStream(url: url, contentType: "audio/mpeg"), artworkURL: nil)
        func song(_ name: String) -> RemoteEntry {
            RemoteEntry(track: Track(id: name, name: name, duration: 6),
                        stream: CastStream(url: URL(string: "http://192.0.2.1:8096/Audio/\(name)?api_key=t")!,
                                           contentType: "audio/mpeg"), artworkURL: nil)
        }
        do {
            // A plain renderer takes the first two; a Sonos whose queue
            // faulted (FAKE_NO_QUEUE) too, and then plays as one.
            try await player.load([entry, song("b"), song("c")], at: 0, play: true)
            let sonos = player.capacity > 2
            guard try await waitFor(player, "playing", { $0.isPlaying }) else { return }
            try await player.pause()
            guard try await waitFor(player, "paused", { !$0.isPlaying && !$0.hasEnded }) else { return }
            try await player.resume()
            guard try await waitFor(player, "playing again", { $0.isPlaying }) else { return }
            try await player.seek(to: 2)
            guard try await waitFor(player, "at 2 s", { $0.position >= 2 }) else { return }
            try await player.setVolume(0.3)
            guard try await waitFor(player, "volume 0.3", { abs(($0.volume ?? 0) - 0.3) < 0.01 }) else { return }
            if sonos {
                // Up Next: b kept, c out, d in; then e added. The fake's
                // queue is printed: Check, b, d, e.
                try await player.replaceNext([song("b"), song("d")])
                try await player.append([song("e")])
                // Into b by itself, read off its Track.
                try? await Task.sleep(for: .seconds(7))
                let inB = try await player.status()
                guard inB.index == 1, inB.isPlaying else {
                    return finish("after 7 s: index \(String(describing: inB.index)), playing \(inB.isPlaying)", 1)
                }
                print("upnp check: on to b by itself")
            }
            // Asleep through the rest of this song and all after it.
            try? await Task.sleep(for: .seconds(sonos ? 19 : 12))
            let woken = try await player.status()
            let last = sonos ? 3 : 1
            guard woken.index == last, woken.hasEnded else {
                return finish("on waking: index \(String(describing: woken.index)), ended \(woken.hasEnded)", 1)
            }
            print("upnp check: went on by itself to song \(last + 1), and ended there")
            await player.stop()
            finish(sonos ? "its own queue, paused, played, sought, volume 0.3, Up Next changed, played on alone, ended"
                         : "loaded with the next, paused, played, sought, volume 0.3, played on alone, ended", 0)
        } catch {
            finish("\(error)", 1)
        }
    }

    private static func waitFor(_ player: UPnPPlayer, _ what: String, _ test: (RemoteStatus) -> Bool,
                                seconds: Int = 5) async throws -> Bool {
        for _ in 0..<(seconds * 4) {
            let status = try await player.status()
            if test(status) {
                print("upnp check: \(what) (\(status.position) s)")
                return true
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        finish("never \(what)", 1)
        return false
    }

    private static func finish(_ what: String, _ code: Int32) {
        print("upnp check: \(code == 0 ? "ok" : code == 2 ? "only looked" : "FAILED"), \(what)")
        result = code
        finder.stop()
        if let loop { g_main_loop_quit(loop) }
    }
}
