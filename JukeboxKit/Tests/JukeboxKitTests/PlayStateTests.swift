// From one device to another (Server/PlayState.swift): what is kept of a
// queue, and that what one device saves another reads back, on every test
// server that runs — Jellyfin's DisplayPreferences, Navidrome's play queue.

import Foundation
import Testing
@testable import JukeboxKit

@Suite("Play state: the window of a queue")
struct PlayStateWindowTests {
    private func state(count: Int, index: Int) -> PlayState {
        PlayState(deviceID: "a", deviceName: "A", isPlaying: true,
                  queue: (0..<count).map { "t\($0)" }, index: index, position: 12)
    }

    @Test("A short queue is kept whole")
    func short() {
        let kept = state(count: 12, index: 5)
        #expect(kept.trackIDs.count == 12 && kept.index == 5 && kept.currentTrackID == "t5")
    }

    @Test("A long queue keeps 10 before and 50 after, the current song still current")
    func long() {
        let kept = state(count: 500, index: 200)
        #expect(kept.trackIDs.count == 61 && kept.index == 10 && kept.currentTrackID == "t200")
        #expect(kept.trackIDs.first == "t190" && kept.trackIDs.last == "t250")
        let atEnd = state(count: 500, index: 499)
        #expect(atEnd.trackIDs.count == 11 && atEnd.currentTrackID == "t499")
    }

    @Test("An index outside the queue, or no queue, never traps")
    func bounds() {
        #expect(state(count: 3, index: 9).currentTrackID == "t2")
        #expect(state(count: 3, index: -4).currentTrackID == "t0")
        #expect(state(count: 0, index: 0).currentTrackID == nil)
    }

    @Test("Own and live: by the device's id, or its name where the server keeps only that")
    func ownAndLive() {
        let now = Date()
        var kept = state(count: 3, index: 0)
        kept.updatedAt = now.addingTimeInterval(-30)
        #expect(kept.isOwn(ClientIdentity(clientVersion: "1", deviceName: "X", deviceID: "a")))
        #expect(kept.isOwn(ClientIdentity(clientVersion: "1", deviceName: "a", deviceID: "z")))
        #expect(!kept.isOwn(ClientIdentity(clientVersion: "1", deviceName: "X", deviceID: "z")))
        #expect(kept.isLive(now: now))
        kept.updatedAt = now.addingTimeInterval(-300)
        #expect(!kept.isLive(now: now))
        kept.updatedAt = now
        kept.isPlaying = nil
        #expect(!kept.isLive(now: now))
    }

    @Test("Going on: where it is by now, and who stops, only while it still plays there")
    func goingOn() {
        let now = Date()
        var kept = state(count: 3, index: 0)
        kept.updatedAt = now.addingTimeInterval(-20)
        #expect(abs(kept.positionNow(now) - 32) < 0.001)
        #expect(kept.deviceToStop(now: now) == "a")
        // A clock ahead of this one's: never back before where it was.
        kept.updatedAt = now.addingTimeInterval(90)
        #expect(kept.positionNow(now) == 12)
        // Waiting since launch and played hours later, or left off: as it
        // was, and no one is stopped.
        kept.updatedAt = now.addingTimeInterval(-3 * 3600)
        #expect(kept.positionNow(now) == 12)
        #expect(kept.deviceToStop(now: now) == nil)
        kept.updatedAt = now
        kept.isPlaying = false
        #expect(kept.deviceToStop(now: now) == nil)
    }

    private func playlist(_ count: Int) -> Station {
        let ids = (0..<count).map { String(format: "%032x", $0) }
        return Station(id: "collection:p", seed: .collection(id: "p", name: "Road Trip", trackIDs: ids), title: "Road Trip Radio")
    }

    private func saved(_ station: Station) -> PlayState {
        PlayState(deviceID: "a", deviceName: "A", isPlaying: true, queue: (0..<200).map { String(format: "%032x", $0) },
                  index: 20, position: 12, station: station)
    }

    @Test("A long playlist's station is saved with 100 of its songs, in order, the same ones each time")
    func longPlaylist() throws {
        let whole = playlist(2_000)
        let state = saved(whole)
        let station = try #require(state.station)
        guard case let .collection(id, name, trackIDs) = station.seed, case let .collection(_, _, all) = whole.seed else {
            Issue.record("not a playlist's station")
            return
        }
        #expect(id == "p" && name == "Road Trip" && station.id == whole.id && station.title == whole.title)
        #expect(trackIDs.count == 100 && trackIDs.first == all.first && trackIDs == trackIDs.sorted())
        #expect(Set(trackIDs).count == 100 && Set(trackIDs).isSubset(of: all))
        #expect(saved(whole).station == station)
        #expect(saved(station).station == station, "saved again by the device that took it over: the same")
        #expect(try JSONEncoder().encode(state).count < 12_000)
        // Read by any version: the same JSON, a shorter list.
        #expect(try JSONDecoder().decode(PlayState.self, from: JSONEncoder().encode(state)) == state)
    }

    @Test("Other stations are saved as they are")
    func otherStations() {
        let short = playlist(12)
        #expect(saved(short).station == short)
        let own = Station(seed: .personal, snapshot: .empty)
        #expect(saved(own).station == own)
    }

    @Test("Going on with a long playlist's station: this device's whole one, else as it came")
    func wholeStation() throws {
        let whole = playlist(2_000)
        let sample = try #require(saved(whole).station)
        #expect(PlayState.whole(sample, kept: whole) == whole)
        #expect(PlayState.whole(sample, kept: nil) == sample)
        // One an older version saved whole, or a short one, is the newest there is.
        #expect(PlayState.whole(playlist(1_900), kept: whole) == playlist(1_900))
        #expect(PlayState.whole(playlist(12), kept: whole) == playlist(12))
    }

    @Test("A newer client's station this build does not know is no station; the rest, the taking over too, reads")
    func unknownStation() throws {
        var saved = state(count: 3, index: 1)
        saved.station = Station(seed: .personal, snapshot: .empty)
        saved.takenFrom = "b"
        saved.takenAt = Date(timeIntervalSince1970: 1_800_000_000)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
        var station = try #require(json["station"] as? [String: Any])
        station["seed"] = ["moodOfTheDay": [:] as [String: Any]]
        json["station"] = station
        let read = try JSONDecoder().decode(PlayState.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(read.station == nil)
        #expect(read.trackIDs == saved.trackIDs && read.index == 1)
        #expect(read.takenFrom == "b" && read.takenAt == saved.takenAt)
    }
}

@Suite("Play state: saved by one device, read by another", .serialized, .timeLimit(.minutes(1)), .enabled(if: !TestServers.available.isEmpty))
struct PlayStateServerTests {
    @Test("What is saved comes back: the songs, the current one, the position, the device",
          arguments: TestServers.available)
    func roundTrip(_ test: TestServers.Case) async throws {
        let server = try await test.open()
        let tracks = try await server.allTracks(progress: nil).sorted { $0.id < $1.id }
        let queue = Array(tracks.prefix(8).map(\.id))
        let saved = PlayState(deviceID: "device-1", deviceName: "studio-pc", isPlaying: true,
                              queue: queue, index: 3, position: 42.5, title: "Kid A")
        try await server.savePlayState(saved)
        let read = try #require(try await server.playState())
        #expect(read.trackIDs == queue)
        #expect(read.index == 3 && read.currentTrackID == queue[3])
        #expect(abs(read.position - 42.5) < 0.01)
        #expect(read.deviceName == "studio-pc")
        #expect(abs(read.updatedAt.timeIntervalSinceNow) < 120)
        // A device knows its own save, by id or (Subsonic) by name.
        #expect(read.isOwn(ClientIdentity(clientVersion: "1", deviceName: "studio-pc", deviceID: "device-1")))
        #expect(!read.isOwn(ClientIdentity(clientVersion: "1", deviceName: "iPhone", deviceID: "device-2")))
        if server.kind == .jellyfin {
            // Jellyfin keeps all of it; a Subsonic server its API's part.
            #expect(read == saved || abs(read.updatedAt.timeIntervalSince(saved.updatedAt)) < 0.001)
            #expect(read.isPlaying == true && read.title == "Kid A" && read.deviceID == "device-1")
        }

        // A second save replaces the first: one state a user.
        let later = PlayState(deviceID: "device-2", deviceName: "iPhone", isPlaying: false,
                              queue: Array(queue.reversed()), index: 0, position: 0)
        try await server.savePlayState(later)
        let again = try #require(try await server.playState())
        #expect(again.deviceName == "iPhone" && again.trackIDs == Array(queue.reversed()) && again.index == 0)
    }

    @Test("A station that played comes back with its queue (Jellyfin keeps it)",
          .enabled(if: TestServers.available.contains { $0.name == "Jellyfin" }))
    func station() async throws {
        let jellyfin = try #require(TestServers.available.first { $0.name == "Jellyfin" })
        let server = try await jellyfin.open()
        let ids = try await server.allTracks(progress: nil).prefix(3).map(\.id)
        let station = Station(id: "personal", seed: .personal, title: "Your Station")
        try await server.savePlayState(PlayState(deviceID: "d", deviceName: "pc", isPlaying: true,
                                                 queue: Array(ids), index: 1, position: 3, station: station))
        #expect(try await server.playState()?.station == station)
    }
}
