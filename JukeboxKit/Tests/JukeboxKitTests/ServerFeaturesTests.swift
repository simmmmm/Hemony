// What a server can do beyond the library, asked of the real test servers,
// each both ways: a server that has it, and one that lacks it. An option
// shows only when the server is known to have it.
//
// The servers, each skipped when it is not up:
// - JELLYFIN_URL (dev/jellyfin-test-server.sh): remote control yes,
//   Playback Reporting no (the usual test server has no plugin);
// - PLAYBACK_REPORTING_URL: a Jellyfin with the plugin installed, where
//   "test" is an administrator (yes) and "second" is not (no);
// - EMBY_URL: remote control yes, Playback Reporting no;
// - NAVIDROME_URL: sharing yes (Navidrome 0.64.2's default);
//   NAVIDROME_NOSHARE_URL: a Navidrome with ND_ENABLESHARING=false (no),
//   and its library's songs tagged with moods and a tempo.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import JukeboxKit

enum FeatureServers {
    static let environment = ProcessInfo.processInfo.environment
    static func url(_ key: String) -> URL? { environment[key].flatMap { MusicServers.candidateAddresses(for: $0).first } }

    static func identity(_ device: String) -> ClientIdentity {
        ClientIdentity(clientName: "JukeboxKitTests", clientVersion: "1.0", deviceName: "Kit tests: \(device)",
                       deviceID: "kit-features-\(device)")
    }

    /// Signed in as the app signs in.
    static func open(_ url: URL, user: String = "test", password: String = "test",
                     device: String) async throws -> any MusicServer {
        let identity = identity(device)
        let found = try await MusicServers.detect(url.absoluteString, identity: identity)
        let credentials = try await MusicServers.signIn(to: found, identity: identity)
            .signIn(username: user, password: password)
        return MusicServers.open(credentials, identity: identity)
    }
}

@Suite("Server features: asked, both ways", .serialized, .timeLimit(.minutes(1)))
struct ServerCapabilityProbeTests {
    @Test("Jellyfin without the plugin: remote control, no Playback Reporting, no sharing",
          .enabled(if: FeatureServers.url("JELLYFIN_URL") != nil))
    func jellyfin() async throws {
        let server = try await FeatureServers.open(try #require(FeatureServers.url("JELLYFIN_URL")), device: "jellyfin")
        let found = try await server.currentCapabilities()
        #expect(found.contains(.remoteControl))
        // The usual test server has no plugin; the same server as
        // PLAYBACK_REPORTING_URL has it.
        let samePlugin = FeatureServers.environment["JELLYFIN_URL"] == FeatureServers.environment["PLAYBACK_REPORTING_URL"]
        #expect(found.contains(.playbackReporting) == samePlugin)
        #expect(!found.contains(.share))
        await server.signOut()
    }

    @Test("Jellyfin with Playback Reporting: an administrator has it, another user not",
          .enabled(if: FeatureServers.url("PLAYBACK_REPORTING_URL") != nil))
    func playbackReporting() async throws {
        let url = try #require(FeatureServers.url("PLAYBACK_REPORTING_URL"))
        let admin = try await FeatureServers.open(url, device: "reporting-admin")
        #expect(try await admin.currentCapabilities().contains(.playbackReporting))
        let plays = try await #require(admin as? JellyfinServer).client
            .playbackReportingPlays(in: YourYear.Period.year.interval(containing: Date()))
        // Only this user's, and only songs (the query says both).
        JellyfinTestServer.measure("playback reporting: \(plays.count) plays this year for test")
        // The plugin answers a query of its database's clock, which the
        // dates are read by (`reportingOffset`).
        let clock = try await #require(admin as? JellyfinServer).client
            .reportingQuery("SELECT datetime('now', 'localtime'), datetime('now')")
        let row = try #require(clock.results?.first)
        #expect(row.count == 2 && JellyfinClient.reportingOffset(local: row[0] ?? "", utc: row[1] ?? "") != nil)
        await admin.signOut()

        let other = try await FeatureServers.open(url, user: "second", password: "second", device: "reporting-second")
        #expect(!(try await other.currentCapabilities().contains(.playbackReporting)))
        await #expect(throws: (any Error).self) {
            _ = try await #require(other as? JellyfinServer).client.playbackReportingPlays(in: YourYear.Period.year.interval(containing: Date()))
        }
        await other.signOut()
    }

    @Test("Emby: remote control, no Playback Reporting", .enabled(if: FeatureServers.url("EMBY_URL") != nil))
    func emby() async throws {
        let server = try await FeatureServers.open(try #require(FeatureServers.url("EMBY_URL")), device: "emby")
        let found = try await server.currentCapabilities()
        #expect(found.contains(.remoteControl))
        #expect(!found.contains(.playbackReporting))
        await server.signOut()
    }

    @Test("Navidrome with sharing: a link that opens, made once per song",
          .enabled(if: FeatureServers.url("NAVIDROME_URL") != nil))
    func navidromeShares() async throws {
        let server = try await FeatureServers.open(try #require(FeatureServers.url("NAVIDROME_URL")), device: "navidrome")
        let found = try await server.currentCapabilities()
        #expect(found.contains(.share))
        #expect(!found.contains(.remoteControl))
        #expect(!found.contains(.playbackReporting))
        let client = try #require(server as? SubsonicClient)
        let track = try #require(try await server.allTracks(progress: nil).first)
        let link = try await server.shareURL(for: track.id, tracks: [track.id])
        #expect(link.path.contains("/share/"))
        #expect(try await NavidromeTestServer.fetch(link).status == 200)
        // Asked again, the same link: no second share for the same song.
        #expect(try await server.shareURL(for: track.id, tracks: [track.id]) == link)
        try await client.deleteShares(for: [track.id])
        #expect(try await client.shares().allSatisfy { $0.trackIDs != [track.id] })
    }

    @Test("Navidrome with sharing off: no Share; songs carry their moods and tempo",
          .enabled(if: FeatureServers.url("NAVIDROME_NOSHARE_URL") != nil))
    func navidromeWithout() async throws {
        let server = try await FeatureServers.open(try #require(FeatureServers.url("NAVIDROME_NOSHARE_URL")),
                                                   device: "navidrome-noshare")
        #expect(!(try await server.currentCapabilities().contains(.share)))
        await #expect(throws: (any Error).self) {
            _ = try await server.shareURL(for: "x", tracks: ["x"])
        }
        let tracks = try await server.allTracks(progress: nil)
        let byName = Dictionary(tracks.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        #expect(byName["Slow Rain"]?.moods == ["Melancholic", "Calm"])
        #expect(byName["Slow Rain"]?.bpm == 72)
        #expect(byName["Bright Run"]?.bpm == 140)
        // Untagged: nothing, not an empty list or a tempo of 0.
        #expect(byName["No Tags"]?.moods == nil)
        #expect(byName["No Tags"]?.bpm == nil)
    }

    @Test("A probe that cannot ask keeps what was known; a no is a no")
    func probeKeeps() async {
        let kept: Set<ServerCapability> = [.share]
        #expect(await ServerProbe.check(.share, kept: kept) { throw MusicServerError.transport("offline") } == .share)
        #expect(await ServerProbe.check(.share, kept: []) { throw MusicServerError.transport("offline") } == nil)
        #expect(await ServerProbe.check(.share, kept: kept) { throw MusicServerError.unsupported(.share) } == nil)
        #expect(await ServerProbe.check(.playbackReporting, kept: [.playbackReporting]) {
            throw JellyfinError.server(status: 403, message: nil)
        } == nil)
        #expect(await ServerProbe.check(.share, kept: []) {} == .share)
    }

    @Test("An unknown capability in the keychain is passed over, not the account lost")
    func lenientCapabilities() throws {
        var credentials = EmbyTestServer.credentials
        credentials.capabilities = [.share, .remoteControl]
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(credentials)) as? [String: Any])
        object["capabilities"] = ["share", "somethingNewer", "remoteControl"]
        let decoded = try JSONDecoder().decode(ServerCredentials.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.capabilities == [.share, .remoteControl])
    }
}

@Suite("Remote control: Hemony as a controllable session", .serialized, .timeLimit(.minutes(3)))
struct RemoteControlTests {
    @Test("Messages as Jellyfin and Emby send them")
    func parse() {
        #expect(RemoteControlMessage.parse(#"{"MessageType":"ForceKeepAlive","Data":60}"#) == .keepAlive(60))
        // Whatever the number, a sleep the app can take.
        #expect(RemoteControlMessage.parse(#"{"MessageType":"ForceKeepAlive","Data":1e300}"#) == .keepAlive(600))
        #expect(RemoteControlMessage.parse(#"{"MessageType":"ForceKeepAlive","Data":-5}"#) == .keepAlive(10))
        #expect(RemoteControlMessage.parse(#"{"MessageType":"ForceKeepAlive","Data":"x"}"#) == .keepAlive(60))
        let many = (0..<2000).map { "\"\($0)\"" }.joined(separator: ",")
        let long = #"{"MessageType":"Play","Data":{"ItemIds":["# + many
            + #"],"StartIndex":1e300,"StartPositionTicks":1e300}}"#
        if case let .play(ids, start, _, _)? = RemoteControlMessage.parse(long) {
            #expect(ids.count == 500 && start >= 0 && start < 500)
        } else {
            Issue.record("a long Play was not read")
        }
        #expect(RemoteControlMessage.parse(
            #"{"MessageType":"Play","Data":{"ItemIds":["a","b","c"],"StartIndex":1,"StartPositionTicks":50000000,"PlayCommand":"PlayNow"}}"#)
            == .play(ids: ["a", "b", "c"], startIndex: 1, position: 5, placement: .now))
        #expect(RemoteControlMessage.parse(#"{"MessageType":"Play","Data":{"ItemIds":[378,89],"PlayCommand":"PlayLast"}}"#)
            == .play(ids: ["378", "89"], startIndex: 0, position: 0, placement: .last))
        #expect(RemoteControlMessage.parse(#"{"MessageType":"Playstate","Data":{"Command":"PlayPause"}}"#) == .playPause)
        #expect(RemoteControlMessage.parse(#"{"MessageType":"Playstate","Data":{"Command":"Seek","SeekPositionTicks":120000000}}"#)
            == .seek(12))
        #expect(RemoteControlMessage.parse(#"{"MessageType":"GeneralCommand","Data":{"Name":"SetVolume","Arguments":{"Volume":"30"}}}"#)
            == .setVolume(0.3))
        #expect(RemoteControlMessage.parse(#"{"MessageType":"GeneralCommand","Data":{"Name":"DisplayMessage"}}"#) == nil)
        #expect(RemoteControlMessage.parse(#"{"MessageType":"Sessions","Data":[]}"#) == nil)
        #expect(RemoteControlMessage.parse("not json") == nil)
    }

    @Test("Jellyfin: this session offers itself, is listed to another, and its commands arrive",
          .enabled(if: JellyfinTestServer.url != nil))
    func jellyfin() async throws {
        try await roundTrip(url: try #require(JellyfinTestServer.url), isEmby: false)
    }

    @Test("Emby: the same", .enabled(if: EmbyTestServer.url != nil))
    func emby() async throws {
        try await roundTrip(url: try #require(EmbyTestServer.url), isEmby: true)
    }

    func roundTrip(url: URL, isEmby: Bool) async throws {
        let speaker = FeatureServers.identity("remote-speaker")
        let phone = FeatureServers.identity("remote-phone")
        let speakerClient = JellyfinClient(
            credentials: try await JellyfinClient(serverURL: url, identity: speaker, isEmby: isEmby)
                .signIn(username: "test", password: "test"),
            identity: speaker, isEmby: isEmby)
        let phoneClient = JellyfinClient(
            credentials: try await JellyfinClient(serverURL: url, identity: phone, isEmby: isEmby)
                .signIn(username: "test", password: "test"),
            identity: phone, isEmby: isEmby)
        // Signed out whatever happens, awaited, so no test session stays on
        // the server.
        do {
            try await drive(speakerClient, phoneClient, speaker: speaker, isEmby: isEmby)
        } catch {
            await speakerClient.signOut(); await phoneClient.signOut()
            throw error
        }
        await speakerClient.signOut(); await phoneClient.signOut()
    }

    func drive(_ speakerClient: JellyfinClient, _ phoneClient: JellyfinClient, speaker: ClientIdentity,
               isEmby: Bool) async throws {

        let socketURL = try #require(speakerClient.sessionSocketURL)
        #expect(socketURL.scheme == "ws")
        let socket = try ListeningSocket(host: try #require(socketURL.host), port: socketURL.port ?? 80,
                                         path: socketURL.path + "?" + (socketURL.query ?? ""))
        try await speakerClient.offerRemoteControl()

        var listed: RemoteSession?
        for _ in 0..<25 where listed == nil {
            listed = try await phoneClient.remoteSessions().first { $0.deviceID == speaker.deviceID }
            if listed == nil { try await Task.sleep(for: .milliseconds(200)) }
        }
        let session = try #require(listed, "the speaker is listed in the phone's Play On")

        // What the server sends first, then each command read as the app
        // reads it.
        func next() async throws -> RemoteControlCommand {
            for _ in 0..<20 {
                let text = try await Task.detached { try socket.receive() }.value
                if let command = RemoteControlMessage.parse(text), command != .keepAlive(60) {
                    if case .keepAlive = command {
                        JellyfinTestServer.measure("remote control (\(isEmby ? "Emby" : "Jellyfin")): \(text)")
                        continue
                    }
                    return command
                }
            }
            throw JellyfinError.decoding("no command came")
        }
        let ids = try await phoneClient.tracks(TrackQuery(limit: 3)).items.map(\.id)
        try await phoneClient.play(ids, startIndex: 2, at: 4, onSession: session.id)
        #expect(try await next() == .play(ids: ids, startIndex: 2, position: 4, placement: .now))
        try await phoneClient.send(.pause, toSession: session.id)
        #expect(try await next() == .pause)
        try await phoneClient.send(.next, toSession: session.id)
        #expect(try await next() == .next)
        try await phoneClient.seek(to: 7, onSession: session.id)
        #expect(try await next() == .seek(7))
        try await phoneClient.setVolume(0.25, onSession: session.id)
        #expect(try await next() == .setVolume(0.25))
        try await phoneClient.add([ids[0]], toSession: session.id)
        #expect(try await next() == .play(ids: [ids[0]], startIndex: 0, position: 0, placement: .last))

        // The speaker says what it plays with a progress report (no start:
        // that would count a play), and the phone reads it, volume too.
        await speakerClient.reportProgress(PlaybackReport(trackID: ids[1], position: 3, isPaused: true,
                                                          playSessionID: UUID().uuidString, volume: 0.4))
        let seen = try await phoneClient.remoteSession(id: session.id)
        #expect(seen?.nowPlayingID == ids[1])
        #expect(seen?.isPaused == true)
        #expect(seen?.volume == 0.4)
    }
}

@Suite("On Your Hemony")
struct YourYearTests {
    static func track(_ id: String, artist: String, album: String, genres: [String]) -> Track {
        Track(id: id, name: "Song \(id)", albumID: album, albumName: "Album \(album)",
              artists: [ArtistRef(id: artist, name: artist)], genres: genres, duration: 200)
    }

    @Test("Tops by plays, minutes and months; another year and unknown songs counted rightly")
    func make() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func day(_ month: Int, _ year: Int = 2026) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: 10))!
        }
        let library = [
            "a": Self.track("a", artist: "Mira Lux", album: "x", genres: ["Rock; Shoegaze"]),
            "b": Self.track("b", artist: "Mira Lux", album: "x", genres: ["Rock"]),
            "c": Self.track("c", artist: "Blue Room Trio", album: "y", genres: ["Jazz"]),
        ]
        let plays = [
            YearPlay(trackID: "a", date: day(1), seconds: 120),
            YearPlay(trackID: "a", date: day(1), seconds: 120),
            YearPlay(trackID: "b", date: day(3), seconds: 60),
            YearPlay(trackID: "c", date: day(3), seconds: 600),
            YearPlay(trackID: "gone", date: day(12), seconds: 300),
            YearPlay(trackID: "c", date: day(5, 2025), seconds: 999),
        ]
        let year = YourYear.make(period: .year, now: day(6), source: .server, plays: plays, track: { library[$0] },
                                 calendar: calendar)
        #expect(year.plays == 5)
        #expect(year.minutes == 20)
        #expect(year.spread == [4, 0, 11, 0, 0, 0, 0, 0, 0, 0, 0, 5])
        #expect(year.songs.map(\.id) == ["a", "c", "b"])
        #expect(year.artists.map(\.name) == ["Mira Lux", "Blue Room Trio"])
        #expect(year.artists.first?.plays == 3)
        #expect(year.albums.map(\.id) == ["x", "y"])
        #expect(year.genres.map(\.name) == ["Rock", "Shoegaze", "Jazz"])
        #expect(!year.isEmpty)
        #expect(YourYear.make(period: .year, now: day(6, 2024), source: .thisDevice, plays: plays,
                              track: { library[$0] }, calendar: calendar).isEmpty)
    }

    @Test("Several accounts: the servers' plays and this device's that none of them holds, each once")
    func severalAccounts() {
        let now = Date(timeIntervalSinceReferenceDate: 815_800_000)
        // "j:a" and "n:a" are one song on two servers; "n:b" is only on one.
        let copies = ["j:a": ["j:a", "n:a"], "n:a": ["j:a", "n:a"], "n:b": ["n:b"]]
        var history = ListeningHistory()
        // Shown from one server, streamed from the other's copy, which
        // reported it: counted there, not again here.
        history.append(PlayEvent(track: Self.track("n:a", artist: "A", album: "x", genres: []),
                                 date: now, listened: 200, outcome: .completed))
        // Another play of it an hour on that no server reported: kept.
        history.append(PlayEvent(track: Self.track("n:a", artist: "A", album: "x", genres: []),
                                 date: now.addingTimeInterval(3600), listened: 200, outcome: .completed))
        history.append(PlayEvent(track: Self.track("n:b", artist: "A", album: "x", genres: []),
                                 date: now, listened: 200, outcome: .completed))
        let reported = [YearPlay(trackID: "j:a", date: now.addingTimeInterval(-190), seconds: 200)]
        let plays = YourYear.plays(reported: reported, history: history) { copies[$0] ?? [$0] }
        #expect(plays.map(\.trackID) == ["j:a", "n:a", "n:b"])
        #expect(plays[1].date == now.addingTimeInterval(3600))
    }

    @Test("This device's plays: a joined artist tag split, new ids found by key, a song gone still its artist's")
    func byKey() {
        let now = Date(timeIntervalSinceReferenceDate: 815_800_000)
        let duet = Self.track("d", artist: "MC Polder; Lyric Engine", album: "x", genres: ["Hip-Hop"])
        let polder = Self.track("p", artist: "MC Polder", album: "y", genres: ["Hip-Hop"])
        // The same song, its id new.
        let renewed = Track(id: "n-p", name: polder.name, albumID: "y", artists: polder.artists, genres: ["Hip-Hop"], duration: 200)
        let gone = Self.track("g", artist: "Lyric Engine", album: "z", genres: ["Soul"])
        let snapshot = LibrarySnapshot(tracks: [duet, renewed])
        var history = ListeningHistory()
        for track in [duet, polder, gone] {
            history.append(PlayEvent(track: track, date: now.addingTimeInterval(-60), listened: 200, outcome: .completed))
        }
        let week = YourYear.make(period: .week, now: now, source: .thisDevice, plays: YourYear.plays(from: history),
                                 track: { snapshot.track(id: $0) }, snapshot: snapshot, calendar: Self.calendar())
        #expect(week.songs.map(\.id).sorted() == ["d", "n-p"])
        #expect(week.artists.map(\.name) == ["Lyric Engine", "MC Polder"])
        #expect(week.artists.map(\.plays) == [2, 2])
        #expect(week.genres.map(\.name) == ["Hip-Hop"])
    }

    /// Gregorian in `zone`, its weeks starting on `firstWeekday` (1 Sunday,
    /// 2 Monday), as a device's locale sets it.
    static func calendar(_ zone: String = "UTC", firstWeekday: Int? = nil, locale: String? = nil) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        if let locale { calendar.locale = Locale(identifier: locale) }
        if let firstWeekday { calendar.firstWeekday = firstWeekday }
        return calendar
    }

    static func date(_ text: String, _ calendar: Calendar) -> Date {
        let parts = text.split(separator: "-").map { Int($0)! }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: parts.count > 3 ? parts[3] : 0))!
    }

    @Test("A week starts on the calendar's first weekday: Sunday in the US, Monday in the Netherlands")
    func weekStart() {
        // Tuesday 24 November 2026.
        for (calendar, start) in [(Self.calendar(locale: "en_US"), "2026-11-22"), (Self.calendar(locale: "nl_NL"), "2026-11-23"),
                                  (Self.calendar(firstWeekday: 1), "2026-11-22"), (Self.calendar(firstWeekday: 2), "2026-11-23")] {
            let week = YourYear.Period.week.interval(containing: Self.date("2026-11-24-15", calendar), calendar: calendar)
            #expect(week.start == Self.date(start, calendar))
            #expect(week.duration == 7 * 86400)
        }
    }

    @Test("Month and year bounds; the spread has a bucket a day or a month", arguments: [
        ("2026-02-14", YourYear.Period.month, "2026-02-01", "2026-03-01", 28),
        ("2028-02-14", YourYear.Period.month, "2028-02-01", "2028-03-01", 29),
        ("2026-12-31", YourYear.Period.month, "2026-12-01", "2027-01-01", 31),
        ("2026-11-24", YourYear.Period.month, "2026-11-01", "2026-12-01", 30),
        ("2026-01-01", YourYear.Period.year, "2026-01-01", "2027-01-01", 12),
        ("2026-11-24", YourYear.Period.week, "2026-11-23", "2026-11-30", 7),
    ])
    func bounds(now: String, period: YourYear.Period, start: String, end: String, buckets: Int) {
        let calendar = Self.calendar(firstWeekday: 2)
        let made = YourYear.make(period: period, now: Self.date(now, calendar), source: .thisDevice, plays: [],
                                 track: { _ in nil }, calendar: calendar)
        #expect(made.interval.start == Self.date(start, calendar))
        #expect(made.interval.end == Self.date(end, calendar))
        #expect(made.spread.count == buckets)
        #expect(made.isEmpty)
    }

    @Test("A week's days by the listener's clock: the clock change, its last moment, the next week's first")
    func weekSpread() {
        // Amsterdam's clocks went back on Sunday 25 October 2026: that week
        // (Monday 19 to Sunday 25) is 169 hours long and still seven days.
        let calendar = Self.calendar("Europe/Amsterdam", firstWeekday: 2)
        let plays = [
            YearPlay(trackID: "a", date: Self.date("2026-10-19", calendar), seconds: 60),
            YearPlay(trackID: "a", date: Self.date("2026-10-21-23", calendar), seconds: 120),
            YearPlay(trackID: "a", date: Self.date("2026-10-25-23", calendar), seconds: 180),
            YearPlay(trackID: "a", date: Self.date("2026-10-26", calendar), seconds: 999),
            YearPlay(trackID: "a", date: Self.date("2026-10-18-23", calendar), seconds: 999),
        ]
        let week = YourYear.make(period: .week, now: Self.date("2026-10-22-12", calendar), source: .server,
                                 plays: plays, track: { _ in nil }, calendar: calendar)
        #expect(week.interval.duration == 169 * 3600)
        #expect(week.spread == [1, 0, 2, 0, 0, 0, 3])
        #expect(week.plays == 3)
        #expect(week.minutes == 6)
    }

    @Test("Playback Reporting's bounds are written in UTC, to the second")
    func reportingText() {
        let calendar = Self.calendar("Europe/Amsterdam")
        #expect(JellyfinClient.reportingText(Self.date("2026-11-23", calendar)) == "2026-11-22 23:00:00")
    }

    @Test("Playback Reporting on a server in Amsterdam: its local times read back as UTC")
    func reportingOffset() throws {
        let winter = try #require(JellyfinClient.reportingOffset(local: "2026-11-30 13:00:02", utc: "2026-11-30 12:00:00"))
        #expect(winter == 3600)
        #expect(JellyfinClient.reportingText(try #require(JellyfinClient.reportingDate("2026-11-18 19:12:12", offset: winter)),
                                             offset: winter) == "2026-11-18 19:12:12")
        #expect(JellyfinClient.reportingDate("2026-11-18 19:12:12", offset: winter) == JellyfinClient.reportingDate("2026-11-18 18:12:12"))
        #expect(JellyfinClient.reportingOffset(local: "now", utc: "2026-11-30 12:00:00") == nil)
    }

    @Test("This device's history: what was heard, not skips or thumbs")
    func fromHistory() {
        var history = ListeningHistory()
        let now = Date()
        history.append(PlayEvent(trackID: "a", date: now, listened: 200, duration: 200, outcome: .completed))
        history.append(PlayEvent(trackID: "b", date: now, listened: 5, duration: 200, outcome: .skipped))
        history.append(PlayEvent(trackID: "a", date: now, listened: 0, duration: 200, outcome: .liked))
        history.append(PlayEvent(trackID: "c", date: now, listened: 90, duration: 200, outcome: .partial))
        #expect(YourYear.plays(from: history).map(\.trackID) == ["a", "c"])
    }

    @Test("Playback Reporting's dates", arguments: [
        ("2026-11-18 19:12:12.4449127", true), ("nonsense", false), ("2026-11-18", false), ("2026-11-18 19:12", false),
        ("2026-02-30 19:12:12", false),
    ])
    func reportingDate(text: String, valid: Bool) {
        #expect((JellyfinClient.reportingDate(text) != nil) == valid)
    }

    @Test("Playback Reporting's dates: a leap day, a summer's hour and the year's last second read back as written",
          arguments: ["2028-02-29 12:00:00", "2026-03-29 02:30:00", "2026-12-31 23:59:59"])
    func reportingDateReadsBack(text: String) throws {
        #expect(JellyfinClient.reportingText(try #require(JellyfinClient.reportingDate(text))) == text)
    }

    @Test("Playback Reporting: a user id that is not hex never reaches the SQL; a row without a date is left out")
    func reportingQuery() async throws {
        let transport = JellyfinMockTransport { _ in
            JellyfinMockTransport.respond(200, #"{"colums":["DateCreated","ItemId","PlayDuration"],"results":[["2026-11-18 19:12:12.44","id","15"],[null,"id","3"]]}"#)
        }
        let year = DateInterval(start: Date(timeIntervalSince1970: 0), end: Date())
        let injected = JellyfinClient(serverURL: JellyfinFixtures.server, identity: JellyfinFixtures.identity,
                                      accessToken: JellyfinFixtures.token, userID: "x' OR '1'='1", transport: transport)
        await #expect(throws: (any Error).self) { _ = try await injected.playbackReportingPlays(in: year) }
        #expect(transport.requests.isEmpty)

        let plays = try await JellyfinFixtures.client(transport).playbackReportingPlays(in: year)
        #expect(plays == [ServerPlay(date: try #require(JellyfinClient.reportingDate("2026-11-18 19:12:12")), itemID: "id", seconds: 15)])
        // Its clock first (this answer does not read as one: UTC), then the plays.
        #expect(transport.requests.count == 2)
        let sql = String(decoding: try #require(transport.requests.last?.httpBody), as: UTF8.self)
        #expect(sql.contains("WHERE UserId = '\(JellyfinFixtures.userID)' AND ItemType = 'Audio'"))
    }
}

@Suite("Moods and tempo")
struct MoodEdgesTests {
    @Test("A song is near those that share its moods and tempo, and not the untagged")
    func edges() {
        let tracks = [
            Track(id: "rain", name: "Slow Rain", genres: ["Jazz"], moods: ["Melancholic", "Calm"], bpm: 72),
            Track(id: "harbour", name: "Grey Harbour", genres: ["Jazz"], moods: ["Melancholic"], bpm: 76),
            Track(id: "run", name: "Bright Run", genres: ["Jazz"], moods: ["Happy", "Energetic"], bpm: 140),
            Track(id: "plain", name: "No Tags", genres: ["Jazz"]),
        ]
        let graph = MoodEdges.graph(for: tracks)
        let near = graph.similarTracks(to: "rain")
        #expect(near.first?.key == "harbour")
        #expect(!near.contains { $0.key == "plain" })
        #expect(!near.contains { $0.key == "run" })
        #expect(near.allSatisfy { $0.weight <= MoodEdges.strongest })
        #expect(graph.similarTracks(to: "plain").isEmpty)
        #expect(MoodEdges.graph(for: [Track(id: "x", name: "x"), Track(id: "y", name: "y")]).similarTracks(to: "x").isEmpty)
    }

    static let moods = ["Happy", "Sad", "Calm", "Energetic", "Dark", "Warm", "Dreamy", "Angry", "Tender", "Party",
                        "Melancholic", "Relaxed", "not Relaxed", "Epic"]

    static func library(_ count: Int, seed: UInt64, tempos: [Int?]) -> [Track] {
        var random = SplitMix64(seed: seed)
        return (0..<count).map { i in
            var own: [String] = []
            for _ in 0..<Int(random.next() % 5) { own.append(moods[Int(random.next() % UInt64(moods.count))]) }
            return Track(id: "t\(i)", name: "x", moods: own.isEmpty ? nil : own, bpm: tempos[Int(random.next() % UInt64(tempos.count))])
        }
    }

    /// Every pair weighed, as the rule is written.
    static func pairwise(_ tracks: [Track]) -> [ItemID: [ItemID: Double]] {
        let moods = tracks.map { Set(($0.moods ?? []).map(NameKey.genre)) }
        var edges: [ItemID: [ItemID: Double]] = [:]
        for i in tracks.indices {
            let near = tracks.indices.compactMap { j -> (song: Int, weight: Double)? in
                let shared = moods[i].intersection(moods[j]).count
                guard i != j, shared > 0 else { return nil }
                let weight = MoodEdges.strongest * (Double(shared) / Double(moods[i].union(moods[j]).count))
                    * MoodEdges.tempo(tracks[i].bpm, tracks[j].bpm)
                return weight > 0.02 ? (j, weight) : nil
            }.sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.song < $1.song }
            for one in near.prefix(MoodEdges.perTrack) { edges[tracks[i].id, default: [:]][tracks[one.song].id] = one.weight }
        }
        return edges
    }

    @Test("The same edges as weighing every pair: ties, songs without a tempo, half and double time", arguments: [
        [nil, 60, 70, 72, 90, 120, 140, 144], [nil], [100], Array(50...200),
    ] as [[Int?]])
    func asEveryPair(tempos: [Int?]) {
        for seed in 1...3 as ClosedRange<UInt64> {
            for count in [25, 400] {
                let tracks = Self.library(count, seed: seed, tempos: tempos)
                #expect(MoodEdges.graph(for: tracks).trackEdges == Self.pairwise(tracks))
            }
        }
    }

    @Test("50 000 songs in 14 moods: groups are weighed, not pairs")
    func manySongs() {
        let tracks = Self.library(50_000, seed: 7, tempos: [nil] + Array(60...180))
        let clock = ContinuousClock()
        var graph = SimilarityGraph()
        let took = clock.measure { graph = MoodEdges.graph(for: tracks) }
        print("MoodEdges: 50 000 songs in \(took)")
        #expect(graph.trackEdges.count > 35_000)
        #expect(took < .seconds(60))
    }
}
