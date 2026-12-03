// Where Now Playing's lyrics come from: the listener's own server first
// (Jellyfin reads them from the files and from .lrc files beside them;
// Navidrome too, and an older Subsonic server by artist and title), and
// when it has none and Settings' "Find Lyrics Online" is on, LRCLIB — a free,
// open lyrics database, mostly synced, that Feishin asks too. Most libraries
// have no lyrics of their own, so without it Now Playing said "No Lyrics"
// nearly always.
//
// The server is asked once a launch for each song; LRCLIB's answers are also
// kept on disk (the kit's LyricsCache: found for 90 days, not found for 3),
// so a song is not looked up again each time it comes round on a station.
// The song playing is asked of the listener's own server where its Lyrics
// button shows (Now Playing on the iPhone, the wide bar, Linux's bar), so
// the button is off for a song with none, in place of a "No lyrics for
// this song" behind it. LRCLIB hears of a song only once its lyrics are
// opened, and of the song after it while they stay open (LyricsView): a
// song that only plays tells no one outside the listener's server what is
// on (the audit's choice).
// So with Find Lyrics Online on, the button stays on for a song the server
// has none for, until LRCLIB has been asked. A server without lyrics of any
// kind (ServerCapability.lyrics: a Jellyfin before 10.9) is not asked:
// LRCLIB answers at once.

import Foundation
import JukeboxKit
import Observation

/// What Now Playing shows for a song.
enum LyricsAnswer: Equatable {
    /// `fromLRCLIB`: the server had none and LRCLIB had them, so the view
    /// says where they are from.
    case lyrics(Lyrics, fromLRCLIB: Bool)
    /// LRCLIB lists the song as having no words.
    case instrumental
    /// Neither the server nor, when it may be asked, LRCLIB has lyrics.
    case notFound
    /// Nothing answered (`server`: the listener's server did not; else
    /// LRCLIB did not). Not remembered: asked again next time.
    case failed(server: Bool)
}

@Observable
final class LyricsFinder {
    static let shared = LyricsFinder()

    @ObservationIgnored private let lrclib: LRCLIBClient
    @ObservationIgnored private let cache: LyricsCache

    /// The server's lyrics, by track, this launch.
    @ObservationIgnored private var fromServer: [Song: Lyrics] = [:]
    /// Tracks the server has no lyrics for.
    @ObservationIgnored private var notOnServer: Set<Song> = []
    /// LRCLIB's answers, by track, this launch (and on disk for longer).
    @ObservationIgnored private var fromLRCLIB: [Song: LyricsLookup] = [:]
    /// The next song's lookups under way, so when that song starts
    /// mid-lookup the view waits for it rather than asking twice.
    @ObservationIgnored private var asking: [Asked: Task<LyricsAnswer, Never>] = [:]
    /// Songs found to have no words to show (none anywhere, or
    /// instrumental), as asked with LRCLIB or without: what turns their
    /// Lyrics button and tab off. Observed, so the button follows.
    private var wordless: Set<Asked> = []
    /// The account last asked for (ServerCredentials.folder), whose songs
    /// `hasNone` answers for. Observed: after a switch the button follows
    /// the new account's answer, not the last one's.
    private var account = ""

    /// A song of one account. Ids are each server's own, and an Emby's or a
    /// Plex's are small numbers ("48213") another server has too: without
    /// the account, a song of the account before would lend this one its
    /// words, or turn its Lyrics button off.
    private struct Song: Hashable {
        var account: String
        var trackID: ItemID
    }

    private struct Asked: Hashable {
        var song: Song
        var online: Bool
    }

    init() {
        // LRCLIB asks for the app's name, version and a link.
        #if os(Linux)
        let version = appVersion // no Info.plist there (Version.swift)
        #else
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        #endif
        lrclib = LRCLIBClient(userAgent: LRCLIBClient.userAgent(appVersion: version))
        // Caches, not Application Support: the system may clear it when the
        // phone runs short of space, and a song is then only asked again.
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        cache = LyricsCache(directory: caches.appendingPathComponent("Lyrics", isDirectory: true))
    }

    /// The answer already known this launch, without asking anyone: what
    /// the view shows at once, with no spinner in between.
    func known(_ track: Track, server: any MusicServer, online: Bool) -> LyricsAnswer? {
        known(Song(account: server.credentials.folder, trackID: track.id), online: online)
    }

    private func known(_ song: Song, online: Bool) -> LyricsAnswer? {
        if let lyrics = fromServer[song] {
            return .lyrics(lyrics, fromLRCLIB: false)
        }
        guard notOnServer.contains(song) else { return nil }
        guard online else { return .notFound }
        guard let lookup = fromLRCLIB[song] else { return nil }
        return Self.answer(lookup)
    }

    /// The song's lyrics: the server's, else LRCLIB's when `online`.
    /// Asked in the caller's task, so when the view goes or the song
    /// changes, its requests are cancelled with it: skipping through ten
    /// songs with the lyrics open leaves no ten lookups running, and none
    /// is begun with LRCLIB for a song already gone.
    func lyrics(for track: Track, server: any MusicServer, online: Bool) async -> LyricsAnswer {
        let asked = ask(track, server: server, online: online)
        let answer = await look(for: track, asked: asked, server: server)
        note(answer, for: asked)
        return answer
    }

    /// Whether the song is known to have no words to show: its Lyrics
    /// button and tab off. Not known yet (still asking, or never asked), or
    /// a lookup that failed: on.
    func hasNone(_ track: Track?, online: Bool) -> Bool {
        guard let track else { return false }
        return wordless.contains(Asked(song: Song(account: account, trackID: track.id), online: online))
    }

    /// The key of `track` on `server`, which becomes the account `hasNone`
    /// answers for.
    private func ask(_ track: Track, server: any MusicServer, online: Bool) -> Asked {
        let folder = server.credentials.folder
        if account != folder { account = folder }
        return Asked(song: Song(account: account, trackID: track.id), online: online)
    }

    private func look(for track: Track, asked: Asked, server: any MusicServer) async -> LyricsAnswer {
        if let known = known(asked.song, online: asked.online) { return known }
        // The next song's lookup, begun while the one before it played:
        // waited for, not asked again.
        if let running = asking[asked] { return await running.value }
        return await find(track, asked: asked, server: server)
    }

    private func note(_ answer: LyricsAnswer, for asked: Asked) {
        switch answer {
        case .notFound, .instrumental:
            guard !wordless.contains(asked) else { return }
            if wordless.count >= 2_000 { wordless.removeAll() }
            wordless.insert(asked)
        case .lyrics, .failed:
            break
        }
    }

    /// Looks up `track` in the background if nothing is known of it yet:
    /// the next song's while the lyrics are open, so they are there when it
    /// starts (and the song playing's, server only: prefetchFromServer).
    /// A task of its own, so it ends and is remembered even when the song
    /// playing ends first.
    func prefetch(_ track: Track?, server: any MusicServer, online: Bool) {
        guard let track else { return }
        let asked = ask(track, server: server, online: online)
        if let known = known(asked.song, online: online) {
            note(known, for: asked)
            return
        }
        guard asking[asked] == nil else { return }
        asking[asked] = Task {
            let answer = await self.find(track, asked: asked, server: server)
            self.asking[asked] = nil
            self.note(answer, for: asked)
            return answer
        }
    }

    /// The song playing's lookup, for its Lyrics button: of the listener's
    /// own server only, never LRCLIB (see the top of this file). Kept apart
    /// from the online answer (`Asked.online`), so a song the server has
    /// none for turns the button off only while Find Lyrics Online is off.
    func prefetchFromServer(_ track: Track?, server: any MusicServer) {
        prefetch(track, server: server, online: false)
    }

    private func find(_ track: Track, asked: Asked, server: any MusicServer) async -> LyricsAnswer {
        let song = asked.song
        if !server.capabilities.contains(.lyrics), fromServer[song] == nil {
            if notOnServer.count >= 2_000 { notOnServer.removeAll() }
            notOnServer.insert(song)
        }
        if fromServer[song] == nil, !notOnServer.contains(song) {
            do {
                // The track, not its id: a Subsonic server's classic
                // getLyrics asks by artist and title.
                if let lyrics = try await server.lyrics(for: track), !lyrics.lines.isEmpty {
                    remember(lyrics, for: song)
                    return .lyrics(lyrics, fromLRCLIB: false)
                }
                if notOnServer.count >= 2_000 { notOnServer.removeAll() }
                notOnServer.insert(song)
            } catch MusicServerError.unsupported {
                // It has no such call after all (a Subsonic server's 404):
                // as having none.
                notOnServer.insert(song)
            } catch MusicServerError.notFound {
                // The server does not know the song (Subsonic's 70): none.
                notOnServer.insert(song)
            } catch {
                // The server did not answer: perhaps it has lyrics, so
                // LRCLIB's are not shown in their place.
                return .failed(server: true)
            }
        }
        if let known = known(song, online: asked.online) { return known }
        // A song with no artist or title cannot be looked up.
        guard let query = LyricsQuery(track: track) else { return .notFound }
        do {
            let lookup: LyricsLookup
            if let kept = await cache.lookup(query) {
                lookup = kept
            } else {
                // Not asked for a song whose view has gone while the cache
                // was read (as failed: not remembered).
                guard !Task.isCancelled else { return .failed(server: false) }
                lookup = try await lrclib.lyrics(query)
                await cache.store(lookup, for: query)
            }
            remember(lookup, for: song)
            return Self.answer(lookup)
        } catch {
            return .failed(server: false)
        }
    }

    private func remember(_ lyrics: Lyrics, for song: Song) {
        // A few hundred songs' lyrics are a few hundred kilobytes; past
        // that, start again rather than keep a whole evening's.
        if fromServer.count >= 200 { fromServer.removeAll() }
        fromServer[song] = lyrics
    }

    private func remember(_ lookup: LyricsLookup, for song: Song) {
        if fromLRCLIB.count >= 200 { fromLRCLIB.removeAll() }
        fromLRCLIB[song] = lookup
    }

    /// Everything known of songs, on disk too, at a sign-out: each file
    /// there names a song that played (its artist, title and album), so
    /// none stays behind the account, as its covers do not
    /// (ImagePipeline.removeAll).
    func removeAll() async {
        for running in asking.values { running.cancel() }
        asking.removeAll()
        fromServer.removeAll()
        notOnServer.removeAll()
        fromLRCLIB.removeAll()
        wordless.removeAll()
        await cache.removeAll()
    }

    private static func answer(_ lookup: LyricsLookup) -> LyricsAnswer {
        switch lookup {
        case let .found(lyrics, _): .lyrics(lyrics, fromLRCLIB: true)
        case .instrumental: .instrumental
        case .notFound: .notFound
        }
    }
}
