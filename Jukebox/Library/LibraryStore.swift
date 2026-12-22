// The whole library in memory: every track, album, artist, playlist and
// genre, from the disk cache at once and then from the server. Screens read
// from here, not from the server, so lists open without a spinner and the
// radio and the mixes see everything. Changes the listener makes (a
// favourite, a playlist) go to the server and are mirrored here at once.
//
// How it is kept: the five arrays below are the one copy of each item;
// LibraryIndex (built off the main actor, with the LibrarySnapshot) holds
// positions into them. A favourite or a play changes one element in place,
// so every list, the hearts and the next snapshot agree without a reload.
// The snapshot is made from its own copy of the tracks (`.map { $0 }`
// below): one sharing their storage would make that one change a copy of
// every track on the main actor. The words songs repeat are held once
// (SharedWords): for 20 000 songs 20 MB, not 45.
//
// The server is a MusicServer, Jellyfin or Subsonic (docs/SERVERS.md): each
// gives "everything" in the pages that suit it, and every change here is the
// same call to both. Errors are MusicServerError.

import Foundation
import JukeboxKit
import Observation

@Observable
final class LibraryStore {
    enum LoadState: Equatable {
        case empty
        /// Loading from the server; `progress` 0 … 1 when known. The cached
        /// library, if any, is shown meanwhile.
        case loading(progress: Double?)
        case loaded
        case failed(String)
    }

    private(set) var state: LoadState = .empty
    private(set) var tracks: [Track] = []
    private(set) var albums: [Album] = []
    private(set) var artists: [Artist] = []
    private(set) var playlists: [Playlist] = []
    /// The library's genres as the snapshot splits them ("Rock" and
    /// "Shoegaze", not the server's "Rock; Shoegaze"), by name, each with
    /// the server's id when it has a genre of exactly that name and
    /// "genre:" + key when not (LibraryIndex.libraryGenres).
    private(set) var genres: [Genre] = []
    /// The index the radio and the mixes work from; rebuilt off the main
    /// actor when `tracks` changes.
    private(set) var snapshot: LibrarySnapshot = .empty
    /// When the library last changed here: what screens and tasks key on.
    private(set) var lastLoaded: Date?
    /// When the server last gave the whole library, changed or not
    /// (Settings' Last Loaded): a load that brings nothing new leaves
    /// `lastLoaded`, so nothing is made again.
    private(set) var lastChecked: Date?
    private(set) var server: (any MusicServer)?
    /// With several accounts on (docs/MULTI-SERVER.md, step 3): a song on
    /// two or more servers, every copy's id, the shown one first
    /// (LibraryMerge); an album's or an artist's, the ids that went into
    /// it, in the accounts' order. Empty with one account on.
    private(set) var copies: [ItemID: [ItemID]] = [:]
    /// Every id that went into another (LibraryMerge): a queue, a download
    /// or a history event that names a copy finds the shown item. Empty
    /// with one account on.
    private(set) var mergedInto: [ItemID: ItemID] = [:]

    /// Favourite tracks, albums and artists: what every heart reads,
    /// changed at once when one is tapped. By kind, not id alone: a
    /// Subsonic server may give a song and an album the same id
    /// (NotCounted.Item.key), and a heart on album 12 landed on song 12.
    private var favorites: Set<ItemRef> = []
    /// Positions into the arrays above; replaced together with them.
    private var index = LibraryIndex()
    /// Artists' About from the server this session (`loadOverview`), ""
    /// for one it had none for, so it is asked once. Apart from `artists`:
    /// written into them, every refresh would differ from the server's
    /// list and build the whole library again.
    private var biographies: [ItemID: String] = [:]

    @ObservationIgnored private var credentials: ServerCredentials?
    /// The accounts behind `server`, in their order in Settings, each with
    /// how memory keeps its ids: one, bare, with one account on.
    @ObservationIgnored private var members: [(server: any MusicServer, ids: AccountIDs)] = []
    /// Each account's own library while several are on, in the members'
    /// order, tagged as memory keeps it: the shown arrays drop copies and
    /// add plays up, so each account's cache is saved from its part, never
    /// from them. Empty with one account on: its cache is the shown arrays,
    /// and a second copy would double every track in memory at the first
    /// heart.
    @ObservationIgnored private var parts: [AccountLibrary] = []
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var snapshotTask: Task<Void, Never>?
    /// Bumped by `open` and `reset`: a load that ends after a sign-out (or
    /// after signing in as someone else) is dropped, not shown.
    @ObservationIgnored private var generation = 0
    /// When the server was last asked for the library, answered or not:
    /// `refreshIfStale` waits from it, so a server that is down is not
    /// asked again at every return to the window.
    @ObservationIgnored private var lastAsked: Date?
    /// Changes the server took while a load was under way (`keep`): its
    /// pages may have been read before them, so they are made again on
    /// what it brings.
    @ObservationIgnored private var changedDuringLoad: [() -> Void] = []
    /// Each playlist's edit under way, the next one waiting for it (`editing`).
    @ObservationIgnored private var playlistEdits: [ItemID: Task<Void, Error>] = [:]
    /// Each heart's and each rating's last choice under way (`choose`).
    @ObservationIgnored private var choices: [ChoiceKey: Choice] = [:]

    private struct ChoiceKey: Hashable {
        var isRating: Bool
        var item: ItemRef
    }

    /// One tap on a heart or a star, from the tap to the server's answer.
    private final class Choice {
        /// Shows what the server has: for when it says no.
        var undo: () -> Void
        /// A later tap on the same item came.
        var isReplaced = false
        var task: Task<Bool, Never>?

        init(undo: @escaping () -> Void) { self.undo = undo }
    }

    init() {}

    /// Signed in: the cache at once, then the server.
    /// Several accounts on: `server` is a MergedServer, each account's cache
    /// is read and the libraries merged (docs/MULTI-SERVER.md, step 3).
    func open(server: any MusicServer) async {
        let credentials = server.credentials
        let members = server.accountIDs
        let started = Date()
        if self.credentials != nil, server.accountTags != self.server?.accountTags {
            clearLibrary()
        }
        generation += 1
        let generation = self.generation
        loadTask?.cancel()
        loadTask = nil
        // The last account's changes are not made again on this one's.
        changedDuringLoad = []
        choices = [:]
        self.server = server
        self.credentials = credentials
        self.members = members

        let sources = members.map { (url: Self.cacheURL(for: $0.server.credentials), ids: $0.ids) }
        // After the writes queued before it: the move out of Caches at the
        // first launch of this build, a save at the last switch.
        Self.prepareCacheFolder()
        await Self.cacheWritesDone()
        // Every account's cache, then one merge of them all: the first that
        // is in is not shown before the rest (simple; not measured).
        let cached = await Task.detached(priority: .userInitiated) { () -> ([AccountLibrary], LibraryMerge.Merged, LibraryIndex)? in
            let read = sources.map { Self.readCache(from: $0.url, ids: $0.ids) }
            guard read.contains(where: { $0 != nil }) else { return nil }
            let parts = read.map { $0 ?? AccountLibrary() }
            let (merged, index) = Self.combine(parts)
            return (parts, merged, index)
        }.value
        guard generation == self.generation else { return }

        if let cached {
            let (parts, merged, index) = cached
            apply(merged, index: index, playlists: parts.flatMap(\.playlists), parts: parts)
            lastLoaded = parts.compactMap(\.savedAt).max()
            lastChecked = lastLoaded
            state = .loaded
            // How large, from where and how quickly (Stats): buckets only.
            Stats.track(.libraryLoaded, ["tracks": Stats.trackCount(merged.library.tracks.count), "from": "cache", "seconds": Stats.duration(Date().timeIntervalSince(started))])
            // The server behind the cache, without holding up the caller:
            // Home's mixes and the radio start from the cache at once, and
            // `lastLoaded` changes when the fresh library is in.
            startLoad(generation: generation)
            return
        }
        // First launch on this server: nothing to show until the server
        // answers, so the caller (and Home's mixes) wait for it.
        await refresh()
    }

    /// The same session, with what the server said of itself since
    /// (AppModel.refreshServer): nothing is loaded again.
    /// A merged server of the same accounts too.
    func use(_ server: any MusicServer) {
        let members = server.accountIDs
        guard credentials != nil, server.accountTags == self.server?.accountTags else { return }
        self.server = server
        self.credentials = server.credentials
        self.members = members
    }

    /// Whether the server can do this, for the screens that offer it only
    /// then (a playlist's move handles, an artist's similar artists). With
    /// several accounts on: any of them (MergedServer's union).
    func can(_ capability: ServerCapability) -> Bool {
        server?.capabilities.contains(capability) ?? false
    }

    /// Whether the item's account can do this (docs/MULTI-SERVER.md,
    /// section 2): with copies on several servers, any copy's account. With
    /// one account on, `can(_:)`.
    func can(_ capability: ServerCapability, for id: ItemID) -> Bool {
        guard let merged = server as? MergedServer else { return can(capability) }
        return copyIDs(of: id).contains { merged.capabilities(for: $0).contains(capability) }
    }

    /// Several accounts on, shown as one library.
    var isMerged: Bool { server is MergedServer }

    /// The servers an item is on, by their accounts' names, in the order in
    /// Settings: a song's or album's copies, a playlist's one server. Empty
    /// with one account on, where no server's name shows (section 8).
    func accountNames(of id: ItemID) -> [String] {
        guard isMerged else { return [] }
        let held = Set(copyIDs(of: id).compactMap { memberIndex(of: $0) })
        return members.indices.filter { held.contains($0) }.map { ServerWords.name(of: members[$0].server.credentials) }
    }

    /// "Jellyfin", "Navidrome": the server's kind, as the screens name it
    /// ("Albums on your Navidrome server appear here").
    var serverKind: String {
        server?.kind.displayName ?? String(localized: "music")
    }

    /// Everything again from the server (pull to refresh, and a launch).
    func refresh() async {
        guard server != nil else { return }
        if let loadTask {
            await loadTask.value
            return
        }
        startLoad(generation: generation)
        await loadTask?.value
    }

    /// Everything again when the app comes to the front and the server was
    /// last asked `staleAfter` ago: the library was read only at a launch,
    /// so music added on the server since could not be found or played
    /// until the app started again (seen on Linux, where nothing pulls to
    /// refresh). Nothing before the first read; a load
    /// under way is waited for, not doubled. Not on a network that costs
    /// (`expensive`, DataCost): "streaming data kosten optimaliseren".
    func refreshIfStale(now: Date = Date(), expensive: Bool) async {
        guard Self.isStale(lastAsked, now: now, expensive: expensive) else { return }
        await refresh()
    }

    /// A read costs what a launch's does: not at every glance at the window.
    static let staleAfter = DataCost.libraryRefreshAfter

    static func isStale(_ lastAsked: Date?, now: Date, expensive: Bool = false) -> Bool {
        DataCost.libraryRefreshIsDue(lastAsked: lastAsked, now: now, expensive: expensive)
    }

    /// Signed out: forget everything.
    func reset() {
        // "Forget everything": the cached library goes too, and close
        // writes no play counts back into it.
        snapshotTask?.cancel()
        snapshotTask = nil
        // Every account that was open: several, while several are on.
        for member in members { Self.removeCache(for: member.server.credentials) }
        close()
    }

    /// Another account switched to: nothing of this one shows, and its
    /// cache stays for when it is back.
    func close() {
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        // Play counts waiting for their snapshot (notePlayed waits up to
        // ten minutes) reach this account's cache before it closes.
        if snapshotTask != nil { saveCache() }
        snapshotTask?.cancel()
        snapshotTask = nil
        credentials = nil
        server = nil
        members = []
        changedDuringLoad = []
        choices = [:]
        playlistEdits = [:]
        clearLibrary()
    }

    /// Play counts and favourites waiting for their snapshot (notePlayed
    /// waits up to ten minutes), written now: the app goes to the background
    /// or quits (AccountStores.flush). Nothing while none waits, nor before
    /// the library is in, so a quit while the cache is read writes nothing
    /// over it. Returned for a quitting app to wait on.
    func saveCacheIfPending() -> Task<Void, Never>? {
        guard snapshotTask != nil, !tracks.isEmpty else { return nil }
        return saveCache()
    }

    // MARK: Lookups (instant, from memory)

    // By an id that went into another (a copy on a second server), the
    // shown one. The id itself first: `mergedInto` holds every kind under
    // one id, and a Subsonic song and album may share one.
    func album(id: ItemID) -> Album? { item(index.albumPosition[id] ?? index.albumPosition[shown(id)], in: albums) }
    func artist(id: ItemID) -> Artist? { item(index.artistPosition[id] ?? index.artistPosition[shown(id)], in: artists) }

    /// The artist by a track's or album's reference: by id, else by name.
    func artist(_ ref: ArtistRef) -> Artist? {
        if let id = ref.id, let found = artist(id: id) { return found }
        return item(index.artistByKey[ref.key], in: artists)
    }

    func genre(named name: String) -> Genre? { item(index.genreByKey[NameKey.genre(name)], in: genres) }
    func track(id: ItemID) -> Track? { item(index.trackPosition[id] ?? index.trackPosition[shown(id)], in: tracks) }

    /// In disc and track order.
    func tracks(inAlbum albumID: ItemID) -> [Track] {
        // By the album's own id: a merged part's id (AlbumMerge) gives the whole.
        items(index.albumTracks[album(id: albumID)?.id ?? albumID], in: tracks)
    }

    /// Newest first.
    func albums(by artist: Artist) -> [Album] { items(index.artistAlbums[artist.key], in: albums) }

    /// Albums the artist is a guest on, but not the album artist of.
    func appearances(of artist: Artist) -> [Album] {
        let key = artist.key
        var seen = Set<ItemID>()
        var result: [Album] = []
        for track in items(index.artistTracks[key], in: tracks) {
            guard let albumID = track.albumID, seen.insert(albumID).inserted,
                  let found = album(id: albumID),
                  !found.artists.contains(where: { $0.key == key }) else { continue }
            result.append(found)
        }
        return result.sorted(by: LibraryIndex.newestFirst)
    }

    /// The artist's tracks, most played first (the listener's own top songs).
    func topTracks(by artist: Artist, limit: Int = 10) -> [Track] {
        let all = tracks(by: artist)
        // Ties (nothing played yet, the usual first week) keep the newest
        // album's order, so the list is never a random draw.
        let ranked = all.indices.sorted { a, b in
            let x = all[a], y = all[b]
            if x.playCount != y.playCount { return x.playCount > y.playCount }
            let fx = favorites.contains(.track(x.id)), fy = favorites.contains(.track(y.id))
            if fx != fy { return fx }
            let lx = x.lastPlayed ?? .distantPast, ly = y.lastPlayed ?? .distantPast
            if lx != ly { return lx > ly }
            return a < b
        }
        return ranked.prefix(max(0, limit)).map { all[$0] }
    }

    func tracks(by artist: Artist) -> [Track] { items(index.artistTracks[artist.key], in: tracks) }
    func albums(inGenre genre: Genre) -> [Album] { items(index.genreAlbums[genre.key], in: albums) }
    func tracks(inGenre genre: Genre) -> [Track] { items(index.genreTracks[genre.key], in: tracks) }

    var favoriteTracks: [Track] {
        favorites.compactMap { ref -> Track? in
            guard case .track(let id) = ref else { return nil }
            return track(id: id)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var favoriteAlbums: [Album] {
        favorites.compactMap { ref -> Album? in
            guard case .album(let id) = ref else { return nil }
            return album(id: id)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var favoriteArtists: [Artist] {
        favorites.compactMap { ref -> Artist? in
            guard case .artist(let id) = ref else { return nil }
            return artist(id: id)
        }
        .sorted { LibraryIndex.sortKey($0.name) < LibraryIndex.sortKey($1.name) }
    }

    /// Newest first.
    var recentlyAddedAlbums: [Album] { items(index.albumOrders[.recentlyAdded], in: albums) }

    /// Albums with a track played most recently first (the server's last-played dates).
    var recentlyPlayedAlbums: [Album] {
        var latest: [ItemID: Date] = [:]
        for album in albums {
            if let date = album.lastPlayed { latest[album.id] = date }
        }
        for track in tracks {
            guard let date = track.lastPlayed, let albumID = track.albumID else { continue }
            if let known = latest[albumID], known >= date { continue }
            latest[albumID] = date
        }
        return latest.sorted { $0.value > $1.value }.compactMap { album(id: $0.key) }
    }

    /// Search the library in memory: names that start with or contain
    /// `term`, by NameKey-like folding, best first, `limit` of each kind.
    func search(_ term: String, limit: Int = 25) -> SearchResults {
        SearchResults(artists: matchingArtists(term, limit: limit),
                      albums: matchingAlbums(term, limit: limit),
                      tracks: matchingTracks(term, limit: limit),
                      playlists: matchingPlaylists(term, limit: limit))
    }

    // MARK: Changes (to the server, mirrored here)

    /// By kind, never by id alone: a Subsonic song and album may share one.
    func isFavorite(_ item: ItemRef) -> Bool { favorites.contains(shown(item)) }

    /// Track, album or artist: the caller says which, as a Subsonic server
    /// stars each in its own way (`id`, `albumId`, `artistId`); Jellyfin
    /// takes the id alone. False when the server said no, so a caller
    /// (Siri) does not say it was done.
    @discardableResult
    func setFavorite(_ isFavorite: Bool, item: ItemRef) async -> Bool {
        let item = shown(item)
        let was = favorites.contains(item)
        guard was != isFavorite else { return true }
        guard let server else { return false }
        let copies = copies(of: item)
        let generation = self.generation
        let done = await choose(ChoiceKey(isRating: false, item: item),
                                show: { self.mirrorFavorite(isFavorite, item: item) },
                                undo: { self.mirrorFavorite(was, item: item) }) {
            try await self.sendToEach(copies) { try await server.setFavorite(isFavorite, item: $0) }
            // What kind of thing, never which (Stats).
            Stats.track(.favoriteSet, ["item": Self.favoriteKind(of: item), "on": isFavorite])
        }
        // The radio's taste reads favourites from the snapshot.
        if done, generation == self.generation { scheduleSnapshotRebuild(after: 2) }
        return done
    }

    @discardableResult
    func toggleFavorite(_ item: ItemRef) async -> Bool {
        await setFavorite(!isFavorite(item), item: item)
    }

    /// A track's or album's stars, 1 to 5, from the library's own copy: a
    /// menu may hold an older copy (the queue's, a playlist's).
    func rating(_ item: ItemRef) -> Int? {
        switch item {
        case .track(let id): track(id: id)?.rating
        case .album(let id): album(id: id)?.rating
        case .artist: nil
        }
    }

    /// 1 to 5 stars, 0 for none, on a server with `.rating`. Shown at once
    /// and put back if the server says no, as a favourite. The radio does
    /// not read ratings, so no snapshot is made again.
    @discardableResult
    func setRating(_ stars: Int, item: ItemRef) async -> Bool {
        let item = shown(item)
        let was = rating(item)
        let new = stars > 0 ? stars : nil
        guard was != new else { return true }
        guard let server else { return false }
        // Every copy whose account keeps ratings (section 5).
        let rated = copies(of: item).filter { hasRatings($0.id) }
        guard !rated.isEmpty else { return false }
        return await choose(ChoiceKey(isRating: true, item: item),
                            show: { self.mirrorRating(new, item: item) },
                            undo: { self.mirrorRating(was, item: item) }) {
            try await self.sendToEach(rated) { try await server.setRating(stars, item: $0) }
            // What kind of thing and how many stars, never which (Stats).
            Stats.track(.ratingSet, ["item": Self.favoriteKind(of: item), "stars": String(stars)])
        }
    }

    /// A heart or a star tapped: shown at once, before the server answers,
    /// as one that waits for the network feels broken, and sent once the
    /// item's choice before it was answered. Two on their way together had
    /// no order, at the server or back, and a heart tapped on and off
    /// could stay on. Only the last choice's answer changes what shows: a
    /// no puts back what the server has. One replaced before its turn is
    /// not sent, and counts as done.
    private func choose(_ key: ChoiceKey, show: @escaping () -> Void, undo: @escaping () -> Void,
                        send: @escaping @MainActor () async throws -> Void) async -> Bool {
        let before = choices[key]
        before?.isReplaced = true
        // What shows now may be a choice the server never took: the one
        // before knows what it has.
        let choice = Choice(undo: before?.undo ?? undo)
        choices[key] = choice
        show()
        // An answer after another account was signed in to is not this
        // library's: nothing of it is mirrored here.
        let generation = self.generation
        let task = Task { () -> Bool in
            _ = await before?.task?.value
            guard !choice.isReplaced else { return true }
            var isTaken = true
            do { try await send() } catch { isTaken = false }
            guard generation == self.generation else { return isTaken }
            if choice.isReplaced {
                if isTaken {
                    self.choices[key]?.undo = show
                    if self.loadTask != nil { self.changedDuringLoad.append(show) }
                }
            } else {
                self.choices[key] = nil
                if isTaken { self.keep(show) } else { choice.undo() }
            }
            return isTaken
        }
        choice.task = task
        return await task.value
    }

    /// A change to every copy (docs/MULTI-SERVER.md, section 5): done when
    /// any server took it, else the last refusal. One that did not gets it
    /// at its next load only if asked again: holding it for a silent server
    /// is later.
    private func sendToEach(_ copies: [ItemRef], _ send: (ItemRef) async throws -> Void) async throws {
        var took: Error? = MusicServerError.notFound
        for copy in copies {
            do { try await send(copy); took = nil } catch { if took != nil { took = error } }
        }
        if let took { throw took }
    }

    /// A playlist's tracks, from the server (playlists change elsewhere too).
    /// `offline`: a downloaded playlist plays where downloading is for, the
    /// car out of reach of the server, on every way in (its page, Siri,
    /// CarPlay, both clients): the songs it was saved with at once while
    /// offline, and when the server cannot be asked. Read from the server,
    /// the download follows (OfflineStore.playlistLoaded).
    func tracks(in playlist: Playlist, offline: OfflineStore? = nil) async throws -> [Track] {
        let saved = offline?.collection(for: .playlist(playlist.id))?.tracks
        if let saved, offline?.isOffline == true { return saved }
        do {
            guard let server else { throw MusicServerError.notSignedIn }
            let entries = try await server.playlistTracks(playlistID: playlist.id)
            let count = entries.count
            let total = entries.reduce(0) { $0 + $1.duration }
            updatePlaylist(playlist.id) { playlist in
                playlist.trackCount = count
                playlist.duration = total
            }
            let shown = playlists.first { $0.id == playlist.id } ?? playlist
            offline?.playlistLoaded(shown, tracks: entries)
            return entries
        } catch {
            // Asked again: at a launch in the background (Siri, the car)
            // the downloads may have been read from disk only meanwhile.
            // A page left cancels its read: no failure to cover. Gone on
            // the server is no failure either: it does not play on from
            // its download, and Siri says it is gone.
            guard let saved = offline?.collection(for: .playlist(playlist.id))?.tracks ?? saved,
                  !Task.isCancelled, (error as? MusicServerError) != .notFound else { throw error }
            return saved
        }
    }

    @discardableResult
    /// With several accounts on, made on the first song's server; the
    /// others go in by their copy there, else they are left out (section
    /// 10, answer 2). Its `trackCount` is the songs that went in, so
    /// `tracks.count - trackCount` were left out, and the sheet says so.
    func createPlaylist(named name: String, with tracks: [Track]) async throws -> Playlist {
        guard let server else { throw MusicServerError.notSignedIn }
        let generation = self.generation
        let kept = songs(tracks, on: tracks.first.flatMap { memberIndex(of: $0.id) })
        let id = try await server.createPlaylist(name: name, trackIDs: kept.map(\.id))
        let total = kept.reduce(0) { $0 + $1.track.duration }
        let playlist = Playlist(id: id, name: name, trackCount: kept.count, duration: total, dateAdded: Date())
        // Made for the account it was asked of, not one signed in since.
        guard generation == self.generation else { return playlist }
        keep {
            guard !self.playlists.contains(where: { $0.id == id }) else { return }
            self.playlists.append(playlist)
            self.playlists.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        return playlist
    }

    /// Only songs the playlist's server has: another server's by its copy
    /// there, else left out. How many were left out, for the sheet to say.
    @discardableResult
    func add(_ tracks: [Track], to playlist: Playlist) async throws -> Int {
        guard let server else { throw MusicServerError.notSignedIn }
        let kept = songs(tracks, on: memberIndex(of: playlist.id))
        guard !kept.isEmpty else { return tracks.count }
        try await editing(playlist.id) {
            try await server.addToPlaylist(playlistID: playlist.id, trackIDs: kept.map(\.id))
        }
        let count = kept.count
        let added = kept.reduce(0) { $0 + $1.track.duration }
        updatePlaylist(playlist.id) { playlist in
            playlist.trackCount = (playlist.trackCount ?? 0) + count
            playlist.duration = (playlist.duration ?? 0) + added
        }
        return tracks.count - count
    }

    /// `tracks` as `tracks(in:)` gave them, with their playlist entry ids
    /// (Jellyfin's own; on Subsonic "<songID>#<n>", made by the kit).
    func remove(_ tracks: [Track], from playlist: Playlist) async throws {
        guard let server else { throw MusicServerError.notSignedIn }
        let entryIDs = tracks.compactMap(\.playlistEntryID)
        guard !entryIDs.isEmpty else { return }
        try await editing(playlist.id) {
            try await server.removeFromPlaylist(playlistID: playlist.id, entryIDs: entryIDs)
        }
        let count = entryIDs.count
        let removed = tracks.reduce(0) { $0 + $1.duration }
        updatePlaylist(playlist.id) { playlist in
            playlist.trackCount = max(0, (playlist.trackCount ?? count) - count)
            playlist.duration = max(0, (playlist.duration ?? removed) - removed)
        }
    }

    func move(_ track: Track, in playlist: Playlist, to index: Int) async throws {
        try await editing(playlist.id) { try await self.moveNow(track, in: playlist, to: index) }
    }

    /// Several songs moved together to the top or the end (Move to Top,
    /// Move to Bottom on picked songs), in the order given: the server
    /// moves one entry at a time, so one after the other, each to its
    /// place in the order the page already shows. To the top the first
    /// first, to the end the last first: each move then leaves the ones
    /// still to go in their places, and a song in twice keeps its "#n" (its
    /// n-th place of that song, SubsonicClient.parse). `count`: the
    /// playlist's. All of them as one edit (`editing`): another between
    /// two of these moves would shift the places still to go.
    func move(_ tracks: [Track], in playlist: Playlist, toTop: Bool, count: Int) async throws {
        let places = tracks.indices.map { toTop ? $0 : count - tracks.count + $0 }
        try await editing(playlist.id) {
            for k in toTop ? Array(tracks.indices) : tracks.indices.reversed() {
                try await self.moveNow(tracks[k], in: playlist, to: places[k])
            }
        }
    }

    func delete(_ playlist: Playlist) async throws {
        guard let server else { throw MusicServerError.notSignedIn }
        let generation = self.generation
        try await server.deletePlaylist(id: playlist.id)
        guard generation == self.generation else { return }
        keep { self.playlists.removeAll { $0.id == playlist.id } }
    }

    /// A track's play count and last-played date after a play, without
    /// asking the server.
    /// `trackID`: the copy that played, which may be a second server's.
    func notePlayed(_ trackID: ItemID, at date: Date) {
        guard let i = index.trackPosition[trackID] ?? index.trackPosition[shown(trackID)],
              tracks.indices.contains(i) else { return }
        tracks[i].playCount += 1
        tracks[i].lastPlayed = date
        if let albumID = tracks[i].albumID, let a = index.albumPosition[albumID], albums.indices.contains(a) {
            albums[a].lastPlayed = date
        }
        // The account that streamed it counts it in its own cache too: the
        // shown count is the sum of them (LibraryMerge).
        if !parts.isEmpty, let p = memberIndex(of: trackID),
           let t = parts[p].tracks.firstIndex(where: { $0.id == trackID }) {
            parts[p].tracks[t].playCount += 1
            parts[p].tracks[t].lastPlayed = date
            if let albumID = parts[p].tracks[t].albumID, let a = parts[p].albums.firstIndex(where: { $0.id == albumID }) {
                parts[p].albums[a].lastPlayed = date
            }
        }
        // Not after every song: a snapshot of a large library is a moment's
        // work and the cache a write of all of it, and the radio only needs
        // it roughly current. So one a while after a play, not put off by
        // the next: a wait that starts again at every song (it was 30
        // seconds) ended after every song, as none is that short.
        if snapshotTask == nil { scheduleSnapshotRebuild(after: 600) }
    }
}

// MARK: - Who sounds like an artist

extension LibraryStore {
    /// An artist's page's Similar artists, the same on every client: the
    /// radio's graph first (the library's own edges, and Last.fm's with a
    /// key); `fromServer` when the graph knows nobody. Only artists in the
    /// library: a tile must open a page with music.
    func similarArtists(to artist: Artist, graph: SimilarityGraph, fromServer: [Artist]) -> [Artist] {
        var result: [Artist] = []
        var seen: Set<ItemID> = [artist.id]
        for neighbor in graph.similarArtists(to: artist.key, limit: 40) {
            guard let ref = snapshot.artist(key: neighbor.key),
                  let found = self.artist(ref),
                  seen.insert(found.id).inserted else { continue }
            result.append(found)
            if result.count == 12 { break }
        }
        return result.isEmpty ? fromServer.filter { $0.id != artist.id } : result
    }

    /// The artist's About: the library's overview (Jellyfin, Emby, Plex),
    /// else what the server gave this session (`loadOverview`).
    func overview(of artist: Artist) -> String? {
        let own = (self.artist(id: artist.id) ?? artist).overview?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let own, !own.isEmpty { return own }
        return biographies[artist.id].flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Fills `overview(of:)` from the server when the library has none (a
    /// Subsonic server's getArtistInfo2, Last.fm's text there), once a
    /// session: when the artist's page opens, so the About is there on
    /// every client.
    func loadOverview(of artist: Artist) async {
        guard overview(of: artist) == nil, biographies[artist.id] == nil, let server, can(.similarArtists) else { return }
        let generation = self.generation
        let text: String?
        do {
            text = try await server.artistBiography(artistID: artist.id)
        } catch {
            // A failure is not "none": asked again at the next opening.
            return
        }
        // Another account since: not this one's artist.
        guard generation == self.generation else { return }
        biographies[artist.id] = text ?? ""
    }

    /// The server's own idea of who is alike (Jellyfin's /Similar, a
    /// Subsonic server's getArtistInfo2, from Last.fm there), as the
    /// library's own artists. Not asked of a server without such a call (a
    /// Subsonic server before API 1.11): the graph's are all there is then.
    func serverSimilarArtists(to artist: Artist) async -> [Artist] {
        guard let server, can(.similarArtists) else { return [] }
        let found = (try? await server.similarArtists(artistID: artist.id, limit: 20)) ?? []
        var seen = Set<ItemID>()
        return found.compactMap { candidate in
            guard let own = self.artist(id: candidate.id) ?? self.artist(candidate.ref),
                  seen.insert(own.id).inserted else { return nil }
            return own
        }
    }
}

// MARK: - Beyond the contract, for the library's screens

extension LibraryStore {
    /// By server and user, as before: a Jellyfin sign-in of the
    /// Jellyfin-only app keeps its cache. A Subsonic server's id is its URL
    /// (DetectedServer.id), which LibraryCache folds to letters and digits.
    /// One an account, so each saved account keeps its own (Accounts.swift).
    static func cacheURL(for credentials: ServerCredentials) -> URL {
        // An account whose name another saved one had (SavedAccounts).
        if let name = credentials.folderName {
            return cacheFolder.appendingPathComponent("library-\(name).json", isDirectory: false)
        }
        return LibraryCache.url(in: cacheFolder, serverID: credentials.serverID, userID: credentials.userID)
    }

    /// Application Support/Jukebox/Libraries, not Caches: iOS empties Caches
    /// when the phone runs short of space, often because of the songs kept,
    /// and offline the library is only this file. Without it the radio had
    /// nothing to choose from and Downloaded's songs were gone from the
    /// list, their files still there.
    private static var cacheFolder: URL {
        (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("Jukebox/Libraries", isDirectory: true)
    }

    /// One writer for every account's cache, in order: a save of 20 000
    /// songs takes a while, and as a task of its own it could land after
    /// the sign-out that removed the file, bringing the library back.
    private static let cacheWriter = DispatchQueue(label: "Jukebox.libraryCache", qos: .utility)

    /// Waits for the cache writes queued so far.
    static func cacheWritesDone() async {
        await withCheckedContinuation { done in cacheWriter.async { done.resume() } }
    }

    /// Signed out of: the account's cache gone, after a save of it under
    /// way. Waited for, so the file is gone when this returns.
    static func removeCache(for credentials: ServerCredentials) {
        let url = cacheURL(for: credentials)
        cacheWriter.sync { _ = try? FileManager.default.removeItem(at: url) }
    }

    private static var isCacheFolderReady = false

    /// Once a launch, first in the writer's order: the folder made and
    /// kept out of backups (the folder's flag holds for every file in it,
    /// as a file's own would not over an atomic write), since the library
    /// comes again from the server; and every account's cache a build
    /// before this one kept in Caches moved in.
    private static func prepareCacheFolder() {
        guard !isCacheFolderReady else { return }
        isCacheFolderReady = true
        let folder = cacheFolder
        let old = (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("Jukebox", isDirectory: true)
        cacheWriter.async {
            let files = FileManager.default
            try? files.createDirectory(at: folder, withIntermediateDirectories: true)
            #if !os(Linux)
            var flagged = folder
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? flagged.setResourceValues(values)
            #endif
            let names = (try? files.contentsOfDirectory(atPath: old.path)) ?? []
            for name in names where name.hasPrefix("library-") && name.hasSuffix(".json") {
                let from = old.appendingPathComponent(name, isDirectory: false)
                let to = folder.appendingPathComponent(name, isDirectory: false)
                if files.fileExists(atPath: to.path) {
                    try? files.removeItem(at: from)
                } else {
                    try? files.moveItem(at: from, to: to)
                }
            }
        }
    }

    /// Songs: every track by title.
    var songsByTitle: [Track] { items(index.tracksByTitle, in: tracks) }

    /// The same by letter, "#" at the end (LibraryIndex.titleSections).
    var songSections: [(letter: String, tracks: [Track])] {
        index.titleSections.map { (letter: $0.letter, tracks: items($0.positions, in: tracks)) }
    }

    /// Artists: alphabetical, a leading "The" ignored.
    var artistsByName: [Artist] { items(index.artistsByName, in: artists) }

    func albums(sortedBy sort: LibraryAlbumSort) -> [Album] { items(index.albumOrders[sort], in: albums) }

    func trackCount(inGenre genre: Genre) -> Int { index.genreTracks[genre.key]?.count ?? 0 }

    /// Whether any of the artist's songs has been played or is a favorite:
    /// until then `topTracks` is only the newest album's order, and the
    /// artist's page calls them Songs, not Top Songs.
    func hasPlaysOrFavorites(by artist: Artist) -> Bool {
        guard let positions = index.artistTracks[artist.key] else { return false }
        return positions.contains { i in
            tracks.indices.contains(i) && (tracks[i].playCount > 0 || favorites.contains(.track(tracks[i].id)))
        }
    }

    /// The server's name, for "Loading the music on …": as its account's
    /// row says it.
    var serverName: String? { credentials.map { ServerWords.name(of: $0) } }

    /// Nothing to list yet: the first load, an error before it, or an empty server.
    var isEmpty: Bool { tracks.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty }

    /// Filtering a long list: the same ranking as search, more of it.
    func matchingTracks(_ term: String, limit: Int = 500) -> [Track] {
        items(LibraryIndex.matches(index.trackNames, secondary: index.trackArtistNames, term: term, limit: limit),
              in: tracks)
    }

    /// Every match, for a filter as it is typed: found off the main actor,
    /// as a long library's names take a while to read. Nil when the library
    /// changed meanwhile: the places found were in the old one.
    func tracksMatching(_ term: String) async -> [Track]? {
        let names = index.trackNames, artists = index.trackArtistNames
        let generation = self.generation, loaded = lastLoaded
        let found = await Task.detached(priority: .userInitiated) {
            LibraryIndex.matches(names, secondary: artists, term: term, limit: .max)
        }.value
        guard generation == self.generation, loaded == lastLoaded else { return nil }
        return items(found, in: tracks)
    }

    func matchingAlbums(_ term: String, limit: Int = 500) -> [Album] {
        items(LibraryIndex.matches(index.albumNames, secondary: index.albumArtistNames, term: term, limit: limit),
              in: albums)
    }

    func matchingArtists(_ term: String, limit: Int = 500) -> [Artist] {
        items(LibraryIndex.matches(index.artistNames, term: term, limit: limit), in: artists)
    }

    func matchingPlaylists(_ term: String, limit: Int = 500) -> [Playlist] {
        let names = playlists.map { LibraryIndex.fold($0.name) }
        return items(LibraryIndex.matches(names, term: term, limit: limit), in: playlists)
    }

    /// A playlist's new picture (ShareAndCover.swift's setCover).
    func notePlaylistImage(_ id: ItemID, tag: String?) {
        updatePlaylist(id) { $0.imageTag = tag }
    }
}

// MARK: - Loading

private extension LibraryStore {
    func startLoad(generation: Int) {
        let task = Task { await self.load(generation: generation) }
        loadTask = task
    }

    func load(generation: Int) async {
        // However this ends, the next refresh starts a new load, unless a
        // sign-out or another sign-in has already replaced this one.
        defer {
            if generation == self.generation {
                loadTask = nil
                changedDuringLoad = []
            }
        }
        guard server != nil else { return }
        let members = self.members
        let started = Date()
        lastAsked = started
        state = .loading(progress: nil)
        // Every page of tracks moves the bar: they are most of the wait.
        // With several accounts on, no bar (their pages do not add up).
        var progress: (@Sendable (Int, Int) -> Void)?
        if members.count == 1 {
            progress = { done, total in
                guard total > 0 else { return }
                let fraction = min(1, Double(done) / Double(total))
                Task { @MainActor in self.noteProgress(fraction, generation: generation) }
            }
        }
        let onPage = progress
        // Each account on its own, all at once: one that fails keeps its
        // cache and the others still load. Not MergedServer.allTracks,
        // which leaves a failed one out without a word.
        let answers = await withTaskGroup(of: (Int, Result<AccountLibrary, Error>).self) { group in
            for (i, member) in members.enumerated() {
                let server = member.server
                group.addTask { (i, await Self.fetch(server, progress: onPage)) }
            }
            var answers = [Result<AccountLibrary, Error>](repeating: .failure(CancellationError()), count: members.count)
            for await (i, answer) in group { answers[i] = answer }
            return answers
        }
        guard generation == self.generation else { return }
        guard answers.contains(where: { if case .success = $0 { true } else { false } }) else {
            // The cached library stays on screen; the message says why it
            // may be out of date.
            if case .failure(let error)? = answers.first {
                state = .failed(Self.failureText(error, account: credentials))
            }
            return
        }

        // What each account had: with one on, the shown library (only
        // once loaded: an empty server's first answer equals the empty one
        // and is still its first load).
        let before = members.count > 1 && parts.count == members.count ? parts
            : members.count > 1 ? Array(repeating: AccountLibrary(), count: members.count)
            : [AccountLibrary(tracks: tracks, albums: albums, artists: artists, playlists: playlists,
                              genres: genres, savedAt: lastLoaded)]
        let ids = members.map(\.ids)
        let (after, combined) = await Task.detached(priority: .userInitiated) { () -> ([AccountLibrary], (LibraryMerge.Merged, LibraryIndex)?) in
            var parts = before
            var changed = false
            for (i, answer) in answers.enumerated() {
                guard case .success(var fresh) = answer else { continue }
                // An album the server splits by album-artist tags is one
                // album here, on every client (AlbumMerge); each account's
                // on its own (LibraryMerge's header).
                (fresh.albums, fresh.tracks) = AlbumMerge.merge(albums: fresh.albums, tracks: fresh.tracks)
                fresh.savedAt = Date()
                fresh = fresh.tagged(ids[i])
                // The server's genres only lend their ids and images to the
                // library's own split list (LibraryIndex): without them the
                // library still loads, with the ids the genres already had.
                if fresh.genres == nil { fresh.genres = parts[i].genres }
                // Nothing changed on the server, the usual return to the
                // window: told apart here, off the main actor, so no index,
                // snapshot, mixes or cache are made again for the same
                // library. A server genre's new image waits for a change.
                let old = parts[i]
                if old.savedAt != nil, fresh.tracks == old.tracks, fresh.albums == old.albums, fresh.artists == old.artists {
                    parts[i].playlists = fresh.playlists
                    continue
                }
                parts[i] = fresh.sharingWords()
                changed = true
            }
            return (parts, changed ? Self.combine(parts) : nil)
        }.value
        guard generation == self.generation else { return }

        // Playlists are joined, not merged: each lives on one server. One
        // that did not answer keeps the ones shown.
        var joined: [Playlist] = []
        for (i, answer) in answers.enumerated() {
            if case .success = answer { joined += after[i].playlists } else {
                joined += playlists.filter { members[i].ids.save($0.id) != nil }
            }
        }
        let sortedPlaylists = joined.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let changed = combined != nil || sortedPlaylists != playlists
        if case let (merged, index)? = combined {
            apply(merged, index: index, playlists: sortedPlaylists, parts: after)
            lastLoaded = Date()
        } else if changed {
            playlists = sortedPlaylists
        }
        // Hearts, stars and playlists the server took meanwhile: these
        // pages may be from before them.
        for change in changedDuringLoad { change() }
        lastChecked = Date()
        state = .loaded
        Stats.track(.libraryLoaded, ["tracks": Stats.trackCount(tracks.count), "from": "server", "seconds": Stats.duration(Date().timeIntervalSince(started))])
        if changed { saveCache() }
    }

    /// One account's whole library, from its own server.
    nonisolated static func fetch(_ server: any MusicServer,
                                  progress: (@Sendable (Int, Int) -> Void)?) async -> Result<AccountLibrary, Error> {
        do {
            // Each server pages as suits it (Jellyfin 2000 tracks a page,
            // three at once; Subsonic one search3 for every song): the
            // kit's servers, not this store, know how.
            async let tracks = server.allTracks(progress: progress)
            async let albums = server.allAlbums()
            async let artists = server.allArtists()
            async let playlists = server.playlists()
            async let genres = try? await server.genres()
            let (t, a, r, p, g) = try await (tracks, albums, artists, playlists, genres)
            return .success(AccountLibrary(tracks: t, albums: a, artists: r, playlists: p, genres: g))
        } catch {
            return .failure(error)
        }
    }

    /// The words under "Could not load your music": a server's error as
    /// the sign-in says it (SignInFailure), with what to do, never the
    /// kit's "error 502." alone or a decoder's details. A connection's are
    /// ConnectionProblem's sentences already.
    static func failureText(_ error: Error, account: ServerCredentials?) -> String {
        var name = String(localized: "The server")
        if let account { name = ServerWords.name(of: account) }
        let jellyfin = (error as? JellyfinError).map { MusicServerError($0) }
        switch jellyfin ?? error as? MusicServerError {
        case let .server(status, message)?:
            return SignInFailure(MusicServerError.server(status: status, message: message), step: .password).message
        case .unauthorized?:
            return String(localized: "\(name) no longer accepts this sign-in.")
        case .decoding?:
            return String(localized: "\(name) sent an answer Hemony couldn’t read. Try again, or check the server.")
        default:
            return error.localizedDescription
        }
    }

    func noteProgress(_ fraction: Double, generation: Int) {
        // A page's report can arrive after the load has ended: only while
        // loading does it move the bar.
        guard generation == self.generation, case .loading = state else { return }
        state = .loading(progress: fraction)
    }

    func apply(_ merged: LibraryMerge.Merged, index built: LibraryIndex, playlists: [Playlist], parts: [AccountLibrary]) {
        // Arrays and index in one go: the index's positions are into these.
        // The genres are the index's own (split, sorted): its genreByKey
        // points into that list.
        self.tracks = merged.library.tracks
        self.albums = merged.library.albums
        self.artists = merged.library.artists
        copies = merged.copies
        mergedInto = merged.mergedInto
        // With one account on, its part is the shown library: not kept twice.
        self.parts = members.count > 1 ? parts : []
        self.playlists = playlists.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        self.genres = built.genres
        index = built
        favorites = built.favorites
        snapshot = built.snapshot
    }

    func clearLibrary() {
        state = .empty
        biographies = [:]
        tracks = []
        albums = []
        artists = []
        playlists = []
        genres = []
        index = LibraryIndex()
        favorites = []
        snapshot = .empty
        lastLoaded = nil
        lastChecked = nil
        parts = []
        copies = [:]
        mergedInto = [:]
    }

    @discardableResult
    func saveCache() -> Task<Void, Never>? {
        guard let credentials else { return nil }
        guard !parts.isEmpty else {
            let url = Self.cacheURL(for: credentials)
            let library = CachedLibrary(savedAt: lastLoaded ?? Date(), tracks: tracks, albums: albums,
                                        artists: artists, playlists: playlists, genres: genres)
            // Queued now, in the order of the calls (`cacheWriter`); the task
            // only waits for it, for a quitting app.
            Self.cacheWriter.async { _ = try? LibraryCache.save(library, to: url) }
            return Task { await Self.cacheWritesDone() }
        }
        // Several on: each account's own part, its ids bare again, with its
        // own playlists. Never a part that was not read, from its cache or
        // its server: an empty one would write over a good cache.
        // ponytail: every account's file at each save; one flag a part if
        // the writes of large libraries show.
        for (i, member) in members.enumerated() where parts.indices.contains(i) && parts[i].savedAt != nil {
            let url = Self.cacheURL(for: member.server.credentials)
            let part = parts[i], ids = member.ids
            let own = playlists.filter { ids.save($0.id) != nil }
            Self.cacheWriter.async { _ = try? LibraryCache.save(part.cached(ids, playlists: own), to: url) }
        }
        return Task { await Self.cacheWritesDone() }
    }

    // MARK: Small changes

    /// A favourite's kind, for the usage counts: "track", "album" or "artist".
    static func favoriteKind(of item: ItemRef) -> String {
        switch item {
        case .track: "track"
        case .album: "album"
        case .artist: "artist"
        }
    }

    func mirrorFavorite(_ isFavorite: Bool, item: ItemRef) {
        if isFavorite { favorites.insert(item) } else { favorites.remove(item) }
        switch item {
        case .track(let id):
            if let i = index.trackPosition[id], tracks.indices.contains(i) { tracks[i].isFavorite = isFavorite }
        case .album(let id):
            if let i = index.albumPosition[id], albums.indices.contains(i) { albums[i].isFavorite = isFavorite }
        case .artist(let id):
            if let i = index.artistPosition[id], artists.indices.contains(i) { artists[i].isFavorite = isFavorite }
        }
        // Every copy in its account's own part, for its cache.
        for copy in partPositions(of: item) {
            switch item {
            case .track: parts[copy.part].tracks[copy.at].isFavorite = isFavorite
            case .album: parts[copy.part].albums[copy.at].isFavorite = isFavorite
            case .artist: parts[copy.part].artists[copy.at].isFavorite = isFavorite
            }
        }
    }

    /// A change the server took, mirrored now and, while a load is under
    /// way, again on what it brings (`changedDuringLoad`).
    func keep(_ change: @escaping () -> Void) {
        change()
        if loadTask != nil { changedDuringLoad.append(change) }
    }

    /// One edit of a playlist at a time, in the order asked: a Subsonic
    /// server's remove and move read the list and write places in it, so
    /// two at once wrote places the first had already changed (B swiped
    /// away, then D, took E). Each caller gets its own error; one that
    /// failed does not stop the next.
    func editing(_ playlistID: ItemID, _ edit: @escaping @MainActor () async throws -> Void) async throws {
        let before = playlistEdits[playlistID]
        let task = Task {
            _ = await before?.result
            try await edit()
        }
        playlistEdits[playlistID] = task
        defer { if playlistEdits[playlistID] == task { playlistEdits[playlistID] = nil } }
        try await task.value
    }

    /// A move, within an edit (`editing`) already.
    func moveNow(_ track: Track, in playlist: Playlist, to index: Int) async throws {
        guard let server else { throw MusicServerError.notSignedIn }
        guard let entryID = track.playlistEntryID else { throw MusicServerError.notFound }
        try await server.movePlaylistEntry(playlistID: playlist.id, entryID: entryID, to: index)
    }

    func mirrorRating(_ stars: Int?, item: ItemRef) {
        switch item {
        case .track(let id):
            if let i = index.trackPosition[id], tracks.indices.contains(i) { tracks[i].rating = stars }
        case .album(let id):
            if let i = index.albumPosition[id], albums.indices.contains(i) { albums[i].rating = stars }
        case .artist:
            break
        }
        for copy in partPositions(of: item) where hasRatings(copy.id) {
            switch item {
            case .track: parts[copy.part].tracks[copy.at].rating = stars
            case .album: parts[copy.part].albums[copy.at].rating = stars
            case .artist: break
            }
        }
    }

    // MARK: Several accounts

    /// The shown item an id went into, or the id itself.
    func shown(_ id: ItemID) -> ItemID { mergedInto[id] ?? id }

    /// By kind: an id shown as it is stays.
    func shown(_ item: ItemRef) -> ItemRef {
        let id = item.id
        let isShown = switch item {
        case .track: index.trackPosition[id] != nil
        case .album: index.albumPosition[id].map { albums.indices.contains($0) && albums[$0].id == id } ?? false
        case .artist: index.artistPosition[id] != nil
        }
        return isShown ? item : Self.ref(item, shown(id))
    }

    static func ref(_ item: ItemRef, _ id: ItemID) -> ItemRef {
        switch item {
        case .track: .track(id)
        case .album: .album(id)
        case .artist: .artist(id)
        }
    }

    /// Which member's id this is, by the member's own ids (`AccountIDs`):
    /// with one account on, always the one.
    func memberIndex(of id: ItemID) -> Int? {
        members.firstIndex { $0.ids.save(id) != nil }
    }

    /// Whether the id's account keeps ratings; with one account on, the
    /// server is asked as before.
    func hasRatings(_ id: ItemID) -> Bool {
        guard let merged = server as? MergedServer else { return true }
        return merged.capabilities(for: id).contains(.rating)
    }

    /// An item's copies, one per account that has it, to send a change to
    /// each. The item itself with one account on, or one no part holds.
    func copies(of item: ItemRef) -> [ItemRef] {
        let found = partPositions(of: item)
        return found.isEmpty ? [item] : found.map { Self.ref(item, $0.id) }
    }

    /// Where each copy of an item is in its account's part, by kind: a
    /// Subsonic song and album may share an id. A scan of each part, for a
    /// tap, not a list.
    func partPositions(of item: ItemRef) -> [(part: Int, at: Int, id: ItemID)] {
        guard !parts.isEmpty else { return [] }
        let ids = Set(copyIDs(of: item.id))
        var found: [(part: Int, at: Int, id: ItemID)] = []
        for (p, part) in parts.enumerated() {
            let hit: (at: Int, id: ItemID)? = switch item {
            case .track: part.tracks.firstIndex { ids.contains($0.id) }.map { ($0, part.tracks[$0].id) }
            case .album: part.albums.firstIndex { ids.contains($0.id) }.map { ($0, part.albums[$0].id) }
            case .artist: part.artists.firstIndex { ids.contains($0.id) }.map { ($0, part.artists[$0].id) }
            }
            if let hit { found.append((p, hit.at, hit.id)) }
        }
        return found
    }

    /// The songs as `account`'s server knows them: each by its own id, else
    /// by its copy there; one with neither is left out (section 5). All of
    /// them, as they are, with one account on.
    func songs(_ tracks: [Track], on account: Int?) -> [(id: ItemID, track: Track)] {
        guard members.count > 1, let account else { return tracks.map { ($0.id, $0) } }
        let ids = members[account].ids
        return tracks.compactMap { track in
            copyIDs(of: track.id).first { ids.save($0) != nil }.map { ($0, track) }
        }
    }

    /// One account's cache as memory keeps it: AlbumMerge on its own (a
    /// cache saved before AlbumMerge still holds the split albums), then
    /// tagged.
    nonisolated static func readCache(from url: URL, ids: AccountIDs) -> AccountLibrary? {
        guard var library = LibraryCache.load(from: url) else { return nil }
        (library.albums, library.tracks) = AlbumMerge.merge(albums: library.albums, tracks: library.tracks)
        return AccountLibrary(tracks: library.tracks, albums: library.albums, artists: library.artists,
                              playlists: library.playlists, genres: library.genres,
                              savedAt: library.savedAt).tagged(ids).sharingWords()
    }

    /// The accounts' libraries as one (LibraryMerge, in the members' order)
    /// with its index, made off the main actor. One library comes back as
    /// it is.
    nonisolated static func combine(_ parts: [AccountLibrary]) -> (LibraryMerge.Merged, LibraryIndex) {
        let merged = LibraryMerge.merge(parts.map {
            LibraryMerge.Library(tracks: $0.tracks, albums: $0.albums, artists: $0.artists)
        })
        let library = merged.library
        // Joined in the accounts' order: LibraryIndex makes one genre of
        // each name key ("Folk" once), the first server's id and image.
        let genres = parts.flatMap { $0.genres ?? [] }
        // The snapshot's own copy (the header).
        let index = LibraryIndex(tracks: library.tracks.map { $0 }, albums: library.albums,
                                 artists: library.artists, genres: genres)
        return (merged, index)
    }

    func updatePlaylist(_ id: ItemID, _ change: (inout Playlist) -> Void) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        var playlist = playlists[i]
        change(&playlist)
        if playlist != playlists[i] { playlists[i] = playlist }
    }

    /// A new snapshot from the tracks as they are now, `seconds` after
    /// this. A full load under way first: one that brings nothing new
    /// makes none of its own. Done, `snapshotTask` is nil again (notePlayed
    /// waits for that); one cancelled was replaced, or the account closed.
    func scheduleSnapshotRebuild(after seconds: Double) {
        snapshotTask?.cancel()
        let generation = self.generation
        snapshotTask = Task {
            defer { if !Task.isCancelled { self.snapshotTask = nil } }
            try? await Task.sleep(for: .seconds(seconds))
            await self.loadTask?.value
            guard !Task.isCancelled, generation == self.generation else { return }
            let current = self.tracks
            let loaded = self.lastLoaded
            let previous = self.snapshot
            // The snapshot's own copy (the header), made off the main actor.
            // Only play counts or hearts changed (the usual case, after a
            // song): the index is shared, and the radio keeps what it
            // worked out from it (RadioController.snapshotChanged).
            let rebuilt = await Task.detached(priority: .utility) { previous.withTracks(current.map { $0 }) }.value
            // Not over a library loaded meanwhile, which has its own.
            guard !Task.isCancelled, generation == self.generation, self.lastLoaded == loaded else { return }
            self.snapshot = rebuilt
            self.saveCache()
        }
    }

    // MARK: Positions to items

    func item<T>(_ position: Int?, in array: [T]) -> T? {
        guard let position, array.indices.contains(position) else { return nil }
        return array[position]
    }

    func items<T>(_ positions: [Int]?, in array: [T]) -> [T] {
        guard let positions else { return [] }
        return positions.compactMap { array.indices.contains($0) ? array[$0] : nil }
    }
}

/// One account's library while several are on, tagged as memory keeps it
/// (LibraryStore's `parts`), and one account's answer to a load. `genres`:
/// the server's own list, which LibraryIndex splits; nil when the server
/// did not give it. `playlists`: as read; the shown list is the one kept,
/// and each account's are taken from it at a save.
nonisolated struct AccountLibrary: Sendable {
    var tracks: [Track] = []
    var albums: [Album] = []
    var artists: [Artist] = []
    var playlists: [Playlist] = []
    var genres: [Genre]? = []
    /// Nil: never read, from its cache or its server, so never saved.
    var savedAt: Date?

    /// Tagged with its account; as it is with one account on.
    func tagged(_ ids: AccountIDs) -> AccountLibrary {
        guard ids.tag != nil else { return self }
        let map = ids.load
        // A cache's split genres the server has no item for ("genre:" and
        // a key): tagged, they would pass for the server's own.
        return AccountLibrary(
            tracks: tracks.map { $0.retagged(map) }, albums: albums.map { $0.retagged(map) },
            artists: artists.map { $0.retagged(map) }, playlists: playlists.map { $0.retagged(map) },
            genres: genres?.filter { !$0.id.hasPrefix(LibraryIndex.syntheticGenrePrefix) }.map { $0.retagged(map) },
            savedAt: savedAt)
    }

    /// Every word its songs repeat (an album's name, an artist, a genre,
    /// an id) held once (SharedWords). After `tagged`, which makes ids anew.
    func sharingWords() -> AccountLibrary {
        var shared = self
        SharedWords.share(tracks: &shared.tracks, albums: &shared.albums, artists: &shared.artists)
        return shared
    }

    /// As its cache keeps it: the server's own ids.
    func cached(_ ids: AccountIDs, playlists: [Playlist]) -> CachedLibrary {
        let bare = { (id: ItemID) in ids.save(id) ?? id }
        return CachedLibrary(savedAt: savedAt ?? Date(), tracks: tracks.map { $0.retagged(bare) },
                             albums: albums.map { $0.retagged(bare) }, artists: artists.map { $0.retagged(bare) },
                             playlists: playlists.map { $0.retagged(bare) }, genres: (genres ?? []).map { $0.retagged(bare) })
    }
}

/// Several accounts on: what the player and the downloads ask of the
/// copies (docs/MULTI-SERVER.md section 4).
extension LibraryStore {
    /// Every copy's id of an item, the shown one first; the item alone with
    /// one account on.
    func copyIDs(of id: ItemID) -> [ItemID] {
        let first = shown(id)
        return copies[first] ?? [first]
    }

    /// A song's copies as each account has it, in the accounts' order, for
    /// the player to choose the one that plays (PlayQueue.chooseCopy).
    /// Empty when it has one copy, or one account is on.
    func copyTracks(of id: ItemID) -> [Track] {
        guard copyIDs(of: id).count > 1 else { return [] }
        return partPositions(of: .track(id)).map { parts[$0.part].tracks[$0.at] }
    }
}
