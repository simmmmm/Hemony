// Where the songs on the phone live, and the few files that say why each is
// there. One folder per account — server and user — in Application Support,
// excluded from backup (the music is on the server; an iCloud backup of
// gigabytes of it would only cost the listener their backup space):
//
//   Application Support/Offline/<server>-<user>/
//     manifest.json     every song on the phone, once, with its reasons (JukeboxKit's OfflineManifest)
//     collections.json  the albums, playlists and mixes chosen, with their songs in order
//     queue.json        the songs still to fetch, and those the server would not give
//     reports.json      plays heard offline, for the server once it answers
//     files/            the songs, "<track id>.<ext>" (the kit's OfflineFile.fileName,
//                       from the Content-Type the server sent)
//
// Another account's folder is never read: each account kept on the device
// (Accounts.swift) has its own, read only while it is the one signed in, so
// a switch back finds its songs where they were. Signing out of an account
// removes its folder (OfflineStore.signOut, OfflineStore.forget). Until the
// accounts were a list (17 November 2026), a folder not the signing-in
// account's was a leftover and went at sign-in; now it can be another
// saved account's, so nothing is swept.
// ponytail: a folder left by a sign-out the app was ended in the middle of
// stays until that account signs in and out again.
//
// Everything here runs off the main actor (the store's writer queue, a
// detached task at sign-in, the download session's queue): `nonisolated`,
// and the types are values that cross freely.

import Foundation
import JukeboxKit

/// What a chosen download is of: an album, a playlist or a mix, with what
/// its page needs to open again without the server.
nonisolated enum OfflineItem: Codable, Sendable, Hashable {
    case album(Album)
    case playlist(Playlist)
    /// A mix of one day (MixStore makes new ones every day, with new ids):
    /// kept as it was when it was downloaded.
    case mix(SavedMix)
}

/// A mix as it was downloaded: Mix itself is not Codable.
nonisolated struct SavedMix: Codable, Sendable, Hashable {
    var id: String
    var kind: MixKind
    var title: String
    var subtitle: String
    var artwork: [Artwork]
    var stationSeed: StationSeed

    init(_ mix: Mix) {
        id = mix.id
        kind = mix.kind
        title = mix.title
        subtitle = mix.subtitle
        artwork = mix.artwork
        stationSeed = mix.stationSeed
    }

    func mix(tracks: [Track]) -> Mix {
        Mix(id: id, kind: kind, title: title, subtitle: subtitle, tracks: tracks, artwork: artwork,
            stationSeed: stationSeed)
    }
}

/// An album, a playlist or a mix chosen for the phone, with its songs in
/// their order: the manifest knows which songs a reason holds, not in what
/// order, and offline a playlist's page cannot ask the server.
nonisolated struct OfflineCollection: Codable, Sendable, Hashable, Identifiable {
    var item: OfflineItem
    var tracks: [Track]
    var addedAt: Date

    init(item: OfflineItem, tracks: [Track], addedAt: Date = Date()) {
        self.item = item
        self.tracks = tracks
        self.addedAt = addedAt
    }

    init(album: Album, tracks: [Track]) {
        self.init(item: .album(album), tracks: tracks)
    }

    init(playlist: Playlist, tracks: [Track]) {
        self.init(item: .playlist(playlist), tracks: tracks)
    }

    init(mix: Mix) {
        self.init(item: .mix(SavedMix(mix)), tracks: mix.tracks)
    }

    var id: OfflineReason { reason }

    /// The manifest's reason for its songs.
    var reason: OfflineReason {
        switch item {
        case let .album(album): return .album(album.id)
        case let .playlist(playlist): return .playlist(playlist.id)
        case let .mix(mix): return .mix(mix.id)
        }
    }

    var title: String {
        switch item {
        case let .album(album): return album.name
        case let .playlist(playlist): return playlist.name
        case let .mix(mix): return mix.title
        }
    }

    /// Its kind in the usage counts (Stats, `download_chosen`): never which.
    var kind: String {
        switch item {
        case .album: return "album"
        case .playlist: return "playlist"
        case .mix: return "mix"
        }
    }

    var trackIDs: [ItemID] { tracks.map(\.id) }
}

/// A song still to fetch, with every reason it is wanted.
nonisolated struct OfflineWanted: Codable, Sendable, Hashable {
    var trackID: ItemID
    var reasons: Set<OfflineReason>
    var quality: DownloadQuality
    /// Its size before it is fetched (KeepPolicy.estimatedBytes): the
    /// progress of a file whose length the server does not send.
    var estimate: Int64

    /// Chosen by the listener, not only by the keep: fetched first, also in
    /// Low Power Mode.
    var isChosen: Bool { reasons.contains { $0.isChosen } }
}

/// A play heard while the server could not be told: where it counted
/// (`played`: Jellyfin's start report, a Subsonic server's scrobble; the
/// server's Last.fm scrobbles from these) and its stop, sent in order when
/// the server answers again.
nonisolated struct PendingPlay: Codable, Sendable, Hashable {
    var trackID: ItemID
    var playSessionID: String
    /// Where the start report was made; nil when it was sent at the time.
    var startPosition: TimeInterval?
    /// Nil while the song still plays, or when the app ended before it did.
    var stopPosition: TimeInterval?
    /// When it began to play (PlaybackReport.began): told later, a scrobble
    /// keeps its own time, not the hour it was sent. Nil in plays kept
    /// before it was.
    var began: Date?
}

/// queue.json, but for its songs still to fetch (`wanted`, read one by one).
private nonisolated struct OfflineQueueRest: Decodable {
    /// The songs the server would not give for good (no such file, one it
    /// cannot send). Until 30 November 2026 a song that
    /// failed six times on the way went there too, as "failed", and was
    /// never asked again: that list is not read, so those are asked once
    /// more, and a lasting one is back here at its answer.
    var refused: [ItemID]?
    /// What the server said last of "Allow media downloading" for this
    /// user; nil before it was asked (a queue.json of before it was kept).
    var downloadsAllowed: Bool?
}

/// The elements of the lists that this build could not read (a newer
/// build's kind of mix or reason), as their JSON: written back after the
/// ones it reads, so going back a version and forward again loses none
/// (JukeboxKit's StoredList, as the saved accounts do).
nonisolated struct OfflineUnread: Sendable {
    var collections: [Data] = []
    var wanted: [Data] = []
    var reports: [Data] = []
}

/// Everything one account keeps, as read at sign-in and written after a change.
nonisolated struct OfflineAccountState: Sendable {
    var manifest: OfflineManifest
    var collections: [OfflineCollection]
    var wanted: [OfflineWanted]
    var failed: [ItemID]
    var reports: [PendingPlay]
    var downloadsAllowed: Bool
    var unread = OfflineUnread()
}

// MARK: - Several accounts at once
// docs/MULTI-SERVER.md, step 3: "downloads ... per account; offline per
// account". Each account's folder keeps its server's own ids, as before; in
// memory they are tagged, and the open accounts' states are one. A song
// goes to its own account's files; an id inside it of another account (a
// bonus track of B's in A's album keeps A's album id as its reason) is
// written as memory has it, tagged, and read back so. With one account on,
// none of this runs: its state is read and written as it always was.

extension OfflineAccountState {
    /// An account's state as memory keeps it: its own ids through
    /// `ids.load`; an id that already carries one of the `open` accounts'
    /// tags is another account's, and stays as it is.
    func loaded(_ ids: AccountIDs, open: Set<AccountTag>) -> OfflineAccountState {
        guard ids.tag != nil else { return self }
        let map: (ItemID) -> ItemID = { id in
            AccountTag.split(id).map { open.contains($0.tag) } == true ? id : ids.load(id)
        }
        return mapped(song: map, map)
    }

    /// The part of the open accounts' joined state that is this account's
    /// (`owns`), with its own ids as its files keep them.
    func saved(_ ids: AccountIDs, owns: (ItemID) -> Bool) -> OfflineAccountState {
        guard ids.tag != nil else { return self }
        let map: (ItemID) -> ItemID = { ids.save($0) ?? $0 }
        return mapped(song: { owns($0) ? map($0) : nil }, map)
    }

    /// Songs under `song` (nil: not this account's, left out), every other
    /// id inside them under `map`. A collection keeps this account's songs
    /// of it; one with none of its songs stays only with its album's or
    /// playlist's account (an empty mix, with every account).
    private func mapped(song: (ItemID) -> ItemID?, _ map: (ItemID) -> ItemID) -> OfflineAccountState {
        var state = self
        state.manifest = manifest.retagged(song: song, reason: map)
        state.collections = collections.compactMap { collection in
            var mine = collection
            mine.tracks = collection.tracks.filter { song($0.id) != nil }.map { $0.retagged(map) }
            if mine.tracks.isEmpty {
                switch collection.reason {
                case let .album(id), let .playlist(id): guard collection.tracks.isEmpty, song(id) != nil else { return nil }
                case .mix, .kept: guard collection.tracks.isEmpty else { return nil }
                }
            }
            mine.item = collection.item.retagged(map)
            return mine
        }
        state.wanted = wanted.compactMap { item in
            guard let id = song(item.trackID) else { return nil }
            var mine = item
            mine.trackID = id
            mine.reasons = Set(item.reasons.map { $0.retagged(map) })
            return mine
        }
        state.failed = failed.compactMap(song)
        state.reports = reports.compactMap { play in
            guard let id = song(play.trackID) else { return nil }
            var mine = play
            mine.trackID = id
            return mine
        }
        return state
    }

    /// The open accounts' states as one, in their order: a collection two
    /// accounts hold (a mix of both, an album with another's bonus track)
    /// is one again, the second's songs after the first's.
    /// ponytail: a mix's songs of two accounts come back one account after
    /// the other, not in the mix's order; keep the order in each part if
    /// that is ever seen.
    static func joined(_ states: [OfflineAccountState]) -> OfflineAccountState {
        guard var all = states.first, states.count > 1 else {
            return states.first ?? OfflineAccountState(manifest: OfflineManifest(), collections: [], wanted: [],
                                                        failed: [], reports: [], downloadsAllowed: true)
        }
        for state in states.dropFirst() {
            all.manifest.join(state.manifest)
            for collection in state.collections {
                if let at = all.collections.firstIndex(where: { $0.reason == collection.reason }) {
                    all.collections[at].tracks += collection.tracks
                } else {
                    all.collections.append(collection)
                }
            }
            all.wanted += state.wanted
            all.failed += state.failed
            all.reports += state.reports
        }
        // Newest first, and what the listener chose before the keep's, as
        // one account's are.
        all.collections.sort { $0.addedAt > $1.addedAt }
        all.wanted = OfflineQueue.ordered(all.wanted, isChosen: \.isChosen)
        return all
    }
}

extension OfflineItem {
    /// Every id inside mapped; a mix's own id is the app's, and stays.
    func retagged(_ map: (ItemID) -> ItemID) -> OfflineItem {
        switch self {
        case let .album(album): return .album(album.retagged(map))
        case let .playlist(playlist): return .playlist(playlist.retagged(map))
        case let .mix(mix):
            var mapped = mix
            mapped.artwork = mix.artwork.map { $0.retagged(map) }
            mapped.stationSeed = mix.stationSeed.retagged(map)
            return .mix(mapped)
        }
    }
}

/// The account's folders, under `base`:Application Support/Offline on
/// Apple's systems (OfflineStore+Apple.swift), ~/.local/share/jukebox/offline
/// on Linux (Platform.swift). Nothing but account folders goes in `base`.
nonisolated enum OfflinePaths {
    /// The account's folder name: the server's id and the user's — Jellyfin's
    /// hex GUIDs, as before (a Jellyfin sign-in of the Jellyfin-only app
    /// keeps its songs), or a Subsonic server's URL and the user's name;
    /// anything but letters and digits is left out, so the name is always a
    /// plain folder name.
    /// A new account whose name another saved one has already gets its own
    /// (JukeboxKit's SavedAccounts, `ServerCredentials.folder`).
    static func account(for credentials: ServerCredentials) -> String {
        credentials.folder
    }

    static func folder(_ account: String) -> URL {
        base.appendingPathComponent(account, isDirectory: true)
    }

    static func files(_ account: String) -> URL {
        folder(account).appendingPathComponent("files", isDirectory: true)
    }

    static func manifest(_ account: String) -> URL {
        folder(account).appendingPathComponent("manifest.json", isDirectory: false)
    }

    static func collections(_ account: String) -> URL {
        folder(account).appendingPathComponent("collections.json", isDirectory: false)
    }

    static func queue(_ account: String) -> URL {
        folder(account).appendingPathComponent("queue.json", isDirectory: false)
    }

    static func reports(_ account: String) -> URL {
        folder(account).appendingPathComponent("reports.json", isDirectory: false)
    }

    /// Songs found again whose name does not say their id (`rebuilt`'s
    /// `unmapped`): kept, out of `files/`, until Remove All.
    static func unmapped(_ account: String) -> URL {
        folder(account).appendingPathComponent("unmapped", isDirectory: true)
    }
}

/// Each account's collections as collections.json has them now, so a save
/// that changes none leaves that file: every finished song wrote the whole
/// list again, megabytes of it with thousands of songs chosen. Only read
/// and written on the store's writer queue.
nonisolated final class OfflineWritten: @unchecked Sendable {
    struct Lists: Equatable {
        var collections: [OfflineCollection]
        var unread: [Data]
    }

    var lists: [String: Lists] = [:]
}

/// The account's files. `prepareBase`, the folder made once a launch, is
/// each platform's (OfflineStore+Apple.swift, Linux's Platform.swift).
nonisolated enum OfflineDisk {
    /// The account's state at sign-in, checked against its folder: a file
    /// that is gone is forgotten (the contract's `forget`); a file the
    /// manifest does not know is a download whose news was lost (the app
    /// was ended as it finished) and is kept for the reasons it was wanted
    /// for, or removed when nothing wanted it. Other accounts' folders are
    /// not touched: they are other saved accounts'.
    /// A manifest that does not read (another version, a newer build's
    /// reason) deletes nothing: it is copied aside and made again from the
    /// files, so every song on the phone stays.
    static func load(_ account: String) -> OfflineAccountState {
        prepareBase()
        var unread = OfflineUnread()
        let readCollections = readList(OfflineCollection.self, from: OfflinePaths.collections(account))
        let collections = readCollections.items
        unread.collections = readCollections.unknown
        let readReports = readList(PendingPlay.self, from: OfflinePaths.reports(account))
        let reports = readReports.items
        unread.reports = readReports.unknown
        var wanted: [OfflineWanted] = []
        var rest = OfflineQueueRest()
        let queueURL = OfflinePaths.queue(account)
        if let object = readJSON(queueURL) {
            if let queue = object as? [String: Any],
               let data = try? JSONSerialization.data(withJSONObject: queue),
               let read = try? JSONDecoder().decode(OfflineQueueRest.self, from: data) {
                let readWanted = StoredList.decode(OfflineWanted.self, from: queue["wanted"] as? [Any] ?? [])
                wanted = readWanted.items
                unread.wanted = readWanted.unknown
                rest = read
            } else {
                keepAside(queueURL)
            }
        }

        let folder = OfflinePaths.files(account)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let manifestURL = OfflinePaths.manifest(account)
        var manifest: OfflineManifest
        var names = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        if let stored = OfflineManifest.read(from: manifestURL) {
            manifest = stored
        } else {
            // A copy: the file stays until the save below writes over it,
            // so a save that fails, or an app ended before it, finds it
            // again next time rather than no manifest (which would remove
            // every song).
            keepAside(manifestURL)
            var reasons: [ItemID: Set<OfflineReason>] = [:]
            for collection in collections {
                for id in collection.trackIDs { reasons[id, default: []].insert(collection.reason) }
            }
            for item in wanted { reasons[item.trackID, default: []].formUnion(item.reasons) }
            let found = OfflineManifest.rebuilt(fileNames: Array(names), reasons: reasons,
                                                bytes: { fileSize(folder.appendingPathComponent($0, isDirectory: false)) },
                                                savedAt: Date())
            manifest = found.manifest
            // A name that does not say its song is neither guessed at nor
            // deleted: moved out of files/, where it would go as unknown.
            if !found.unmapped.isEmpty {
                let aside = OfflinePaths.unmapped(account)
                try? FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
                for name in found.unmapped {
                    let to = aside.appendingPathComponent(name, isDirectory: false)
                    try? FileManager.default.removeItem(at: to)
                    if (try? FileManager.default.moveItem(at: folder.appendingPathComponent(name, isDirectory: false),
                                                          to: to)) != nil {
                        names.remove(name)
                    }
                }
            }
            try? manifest.save(to: manifestURL)
        }

        let missing = manifest.files.values.filter { !names.contains($0.fileName) }.map(\.trackID)
        if !missing.isEmpty { manifest.forget(missing) }

        let known = Set(manifest.files.values.map(\.fileName))
        // A wanted song by the name its file would have: the name keeps
        // only letters, digits, - and _ of the id (OfflineFile.fileName),
        // so a Subsonic id such as "al.12/tr.3" is found as "al_12_tr_3".
        func stem(_ name: String) -> String { (name as NSString).deletingPathExtension }
        var byStem: [String: ItemID] = [:]
        for item in wanted {
            let name = stem(OfflineFile.fileName(trackID: item.trackID, contentType: nil))
            if byStem[name] == nil { byStem[name] = item.trackID }
        }
        for name in names where !known.contains(name) {
            let url = folder.appendingPathComponent(name, isDirectory: false)
            if let trackID = byStem[stem(name)], !manifest.has(trackID),
               let at = wanted.firstIndex(where: { $0.trackID == trackID }) {
                let item = wanted.remove(at: at)
                manifest.add(OfflineFile(trackID: trackID, fileName: name, bytes: fileSize(url), savedAt: Date(),
                                         quality: item.quality, reasons: item.reasons))
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
        // Wanted, and on the phone after all: its reasons join the file's.
        for item in wanted where manifest.has(item.trackID) {
            for reason in item.reasons { manifest.addReason(reason, to: item.trackID) }
        }
        wanted.removeAll { manifest.has($0.trackID) }

        return OfflineAccountState(manifest: manifest, collections: collections, wanted: wanted,
                                   failed: rest.refused ?? [], reports: reports,
                                   downloadsAllowed: rest.downloadsAllowed ?? true, unread: unread)
    }

    static func save(_ state: OfflineAccountState, of account: String, written: OfflineWritten) {
        try? FileManager.default.createDirectory(at: OfflinePaths.folder(account), withIntermediateDirectories: true)
        try? state.manifest.save(to: OfflinePaths.manifest(account))
        let lists = OfflineWritten.Lists(collections: state.collections, unread: state.unread.collections)
        let url = OfflinePaths.collections(account)
        if written.lists[account] != lists || !FileManager.default.fileExists(atPath: url.path) {
            // A write that failed (a full disk) is tried at the next save.
            let isWritten = writeJSON(StoredList.elements(lists.collections, keeping: lists.unread), to: url)
            written.lists[account] = isWritten ? lists : nil
        }
        if let wanted = StoredList.elements(state.wanted, keeping: state.unread.wanted) {
            let queue: [String: Any] = ["wanted": wanted, "refused": state.failed,
                                        "downloadsAllowed": state.downloadsAllowed]
            writeJSON(queue, to: OfflinePaths.queue(account))
        }
        saveReports(state.reports, keeping: state.unread.reports, of: account)
    }

    /// The plays alone, as a flush sends them one by one.
    static func saveReports(_ reports: [PendingPlay], keeping unread: [Data], of account: String) {
        try? FileManager.default.createDirectory(at: OfflinePaths.folder(account), withIntermediateDirectories: true)
        writeJSON(StoredList.elements(reports, keeping: unread), to: OfflinePaths.reports(account))
    }

    static func removeFiles(_ names: [String], of account: String) {
        let folder = OfflinePaths.files(account)
        for name in names {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name, isDirectory: false))
        }
    }

    /// Remove All Downloads: the songs; the account's small files are
    /// written again, empty, by the store.
    static func removeAllFiles(of account: String) {
        try? FileManager.default.removeItem(at: OfflinePaths.files(account))
        try? FileManager.default.removeItem(at: OfflinePaths.unmapped(account))
    }

    /// Signing out: everything of the account.
    static func removeAccount(_ account: String) {
        try? FileManager.default.removeItem(at: OfflinePaths.folder(account))
    }

    /// Whether the account's folder holds more than songs (its lists, the
    /// manifest written at its first opening): not one a download that
    /// came after its sign-out made again for its song alone.
    static func isKept(_ account: String) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: OfflinePaths.folder(account).path)) ?? []
        return names.contains { $0 != "files" && !$0.hasPrefix(".") }
    }

    static func fileSize(_ url: URL) -> Int64 {
        // The size alone: not the file's dates, which the privacy manifest
        // would have to give a reason for.
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return Int64(size)
    }

    /// What the disk the songs are on has left, for the keep; nil when it
    /// does not say. Asked for that alone (PrivacyInfo.xcprivacy, E174.1).
    static func freeBytes() -> Int64? {
        let disk = try? FileManager.default.attributesOfFileSystem(forPath: OfflinePaths.base.path)
        return (disk?[.systemFreeSize] as? NSNumber)?.int64Value
    }

    /// An account's plays heard offline and not yet told to its server.
    static func reports(of account: String) -> [PendingPlay] {
        readList(PendingPlay.self, from: OfflinePaths.reports(account)).items
    }

    /// Whether an account has any song in its folder.
    static func hasSongs(_ account: String) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: OfflinePaths.files(account).path)) ?? []
        return names.contains { !$0.hasPrefix(".") }
    }

    @discardableResult
    private static func writeJSON(_ object: Any?, to url: URL) -> Bool {
        guard let object, let data = try? JSONSerialization.data(withJSONObject: object) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    /// The file's JSON; nil when there is no file. One that is not JSON is
    /// kept aside (`keepAside`) before the next save writes over it.
    private static func readJSON(_ url: URL) -> Any? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        if let data = try? Data(contentsOf: url), let object = try? JSONSerialization.jsonObject(with: data) {
            return object
        }
        keepAside(url)
        return nil
    }

    /// A list file, one element at a time (StoredList): those that read,
    /// and the others as their JSON. A file whose top is not a list does
    /// not read: kept aside, and read as empty.
    private static func readList<T: Decodable>(_ type: T.Type, from url: URL) -> (items: [T], unknown: [Data]) {
        guard let object = readJSON(url) else { return ([], []) }
        guard let elements = object as? [Any] else {
            keepAside(url)
            return ([], [])
        }
        return StoredList.decode(type, from: elements)
    }

    /// Copied to `<name>.unreadable` beside it, in place of one kept there
    /// before: what a newer build wrote, for it (or a person) to read
    /// again. A copy, so the file itself stays until a save writes over it.
    private static func keepAside(_ url: URL) {
        let aside = url.appendingPathExtension("unreadable")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.copyItem(at: url, to: aside)
    }
}

// MARK: - The downloads' news
// What OfflineDownloader (a background URLSession on Apple's systems, a
// plain one on Linux) tells the store.

/// Which song a download is, for whom, at what quality.
nonisolated struct OfflineDownloadTag: Codable, Sendable, Hashable {
    var account: String
    var trackID: ItemID
    var quality: DownloadQuality

    init(account: String, trackID: ItemID, quality: DownloadQuality) {
        self.account = account
        self.trackID = trackID
        self.quality = quality
    }

    /// From a task's description; nil for a task that is not one of ours.
    init?(text: String?) {
        guard let text, let data = text.data(using: .utf8),
              let tag = try? JSONDecoder().decode(OfflineDownloadTag.self, from: data) else { return nil }
        self = tag
    }

    var text: String {
        guard let data = try? JSONEncoder().encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}

nonisolated enum OfflineDownloadEvent: Sendable {
    case progress(OfflineDownloadTag, written: Int64, expected: Int64)
    /// In the account's folder now, as `fileName`.
    case finished(OfflineDownloadTag, fileName: String, bytes: Int64)
    /// `permanent`: the server said it has no such file, or cannot give it in
    /// that form; asking again would not help.
    case failed(OfflineDownloadTag, permanent: Bool)
    /// 403, or a Subsonic error 50: passing, as a failure is, but the administrator may have turned
    /// downloads off (Jellyfin 12.4 measured so), which is asked again.
    case refused(OfflineDownloadTag)
    case cancelled(OfflineDownloadTag)
}
