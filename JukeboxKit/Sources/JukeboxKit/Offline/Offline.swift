// Music on the phone, for when there is no network, in three parts:
// downloading an album, a playlist or a mix; keeping what was played often
// or lately on its own, up to a size the listener picks; and, offline,
// playing only what is on the phone, the radio included.
//
// What is on the phone is one manifest: each song's file once, with every
// reason it is there. A song is kept while it has a reason: an album, a
// playlist or a mix chosen for download, or `.kept`, the automatic keep of
// what is played. Removing an album's download takes its reason away from
// its songs; a song another playlist also wants stays. The automatic keep
// has a limit of its own; what was chosen never counts against it and is
// never removed to make room.

import Foundation

/// Why a song is on the phone.
public enum OfflineReason: Hashable, Codable, Sendable {
    /// Its album was downloaded.
    case album(ItemID)
    /// A playlist with it was downloaded.
    case playlist(ItemID)
    /// A mix with it was downloaded (MixStore's mix id).
    case mix(String)
    /// The automatic keep: played often or lately (KeepPolicy).
    case kept

    /// Chosen by the listener, not by the keep.
    public var isChosen: Bool {
        if case .kept = self { return false }
        return true
    }
}

/// The quality songs are saved in. A file the phone keeps is a file it
/// stores: the original can be ten times the size of a good AAC.
public enum DownloadQuality: String, Codable, Sendable, Hashable, CaseIterable {
    /// The file as it is on the server.
    case original
    /// AAC at 256 kbit/s, or the file itself when it is no larger.
    case high
    /// AAC at 128 kbit/s, or the file itself when it is no larger.
    case normal
}

/// One song on the phone.
public struct OfflineFile: Hashable, Codable, Sendable {
    public var trackID: ItemID
    /// The file's name in the offline folder (the app owns the folder).
    public var fileName: String
    public var bytes: Int64
    public var savedAt: Date
    public var quality: DownloadQuality
    public var reasons: Set<OfflineReason>

    public init(trackID: ItemID, fileName: String, bytes: Int64, savedAt: Date,
                quality: DownloadQuality, reasons: Set<OfflineReason>) {
        self.trackID = trackID
        self.fileName = fileName
        self.bytes = bytes
        self.savedAt = savedAt
        self.quality = quality
        self.reasons = reasons
    }

    /// Kept because someone chose it, not only by the automatic keep.
    public var isChosen: Bool { reasons.contains { $0.isChosen } }
}

/// Everything on the phone, saved as JSON beside the files.
public struct OfflineManifest: Codable, Sendable {
    /// Bump when the shape changes: an old manifest then does not read
    /// (`read(from:)` is nil), and the app makes it again from its files.
    public static let version = 1

    public var version: Int
    public private(set) var files: [ItemID: OfflineFile]
    /// Songs found again in the folder when the manifest did not read
    /// (`rebuilt`), with no reason known: they have none, and stay until
    /// the listener acts (chooses them, or Remove All). Neither the keep
    /// nor a removed download lets go of them: that would delete what the
    /// listener may have chosen in a newer build. Nil when there are none,
    /// so a manifest without them is written as before; an older build
    /// reads past the key.
    private var found: Set<ItemID>?
    /// The real size of songs the keep let go of, and the quality they came
    /// in: a 24-bit FLAC is three times the keep's estimate at Original
    /// (`KeepPolicy.estimatedBytes`), so it was fetched on the estimate,
    /// let go for its real size, and fetched again, every run. The plan
    /// counts a song it fetches again by this. Nil when there are none.
    // ponytail: never cleared but by a download of the song again, some
    // 60 bytes a song let go; a cap if a library ever makes it matter.
    private var letGo: [ItemID: Size]?

    struct Size: Codable, Sendable {
        var bytes: Int64
        var quality: DownloadQuality
    }

    public init() {
        version = Self.version
        files = [:]
    }

    /// Found again in the folder, with no reason known (`rebuilt`).
    public func isFound(_ trackID: ItemID) -> Bool {
        found?.contains(trackID) == true
    }

    public func has(_ trackID: ItemID) -> Bool {
        files[trackID] != nil
    }

    public func file(_ trackID: ItemID) -> OfflineFile? {
        files[trackID]
    }

    /// What a song the keep let go of really took, when it came at `quality`.
    public func bytesLetGo(_ trackID: ItemID, at quality: DownloadQuality) -> Int64? {
        letGo?[trackID].flatMap { $0.quality == quality ? $0.bytes : nil }
    }

    /// The songs that have this reason, by id: a dictionary has no order of
    /// its own, and the same manifest must give the same list (the app puts
    /// an album's songs in the album's order itself).
    public func tracks(with reason: OfflineReason) -> [ItemID] {
        files.values.filter { $0.reasons.contains(reason) }.map(\.trackID).sorted()
    }

    /// Bytes of the songs someone chose, and of those only the keep holds.
    /// A song both chosen and kept is chosen: it stays when the keep lets
    /// it go, so it is not the keep's room.
    public var chosenBytes: Int64 { files.values.filter(\.isChosen).reduce(0) { $0 + $1.bytes } }
    public var keptBytes: Int64 { files.values.filter { !$0.isChosen }.reduce(0) { $0 + $1.bytes } }

    /// A song saved, or a reason added to one already there. Saved again
    /// (another quality, or two downloads of one song that crossed), the
    /// newest save is the file: its name, size, date and quality, with the
    /// reasons of both. When the name changed, the older file is no longer
    /// the manifest's, so the app deletes it (`file(_:)` before `add` names
    /// it); a name made by `OfflineFile.fileName(trackID:contentType:)` is
    /// the same for the same song and kind of file, and is overwritten.
    public mutating func add(_ file: OfflineFile) {
        var file = file
        if let old = files[file.trackID] { file.reasons.formUnion(old.reasons) }
        files[file.trackID] = file
        if !file.reasons.isEmpty { unfind(file.trackID) }
        if letGo?.removeValue(forKey: file.trackID) != nil, letGo?.isEmpty == true { letGo = nil }
    }

    /// Adds a reason to a song already on the phone. False when it is not.
    @discardableResult
    public mutating func addReason(_ reason: OfflineReason, to trackID: ItemID) -> Bool {
        guard files[trackID] != nil else { return false }
        files[trackID]?.reasons.insert(reason)
        unfind(trackID)
        return true
    }

    /// A found song with a reason now is like any other.
    private mutating func unfind(_ trackID: ItemID) {
        guard found?.remove(trackID) != nil else { return }
        if found?.isEmpty == true { found = nil }
    }

    /// Takes a reason away from every song that has it; returns the files
    /// left with no reason at all, which the app deletes.
    public mutating func removeReason(_ reason: OfflineReason) -> [OfflineFile] {
        removeReason(reason, from: tracks(with: reason))
    }

    /// Takes one reason away from some songs (the keep letting go of a few);
    /// returns the files left with no reason, which the app deletes. A song
    /// asked about that had no reason left already is returned too, so it
    /// does not stay on the phone for nothing; one not here is passed over,
    /// and so is one found again (`isFound`).
    public mutating func removeReason(_ reason: OfflineReason, from trackIDs: [ItemID]) -> [OfflineFile] {
        var orphans: [OfflineFile] = []
        for id in trackIDs where !isFound(id) {
            guard var file = files[id] else { continue }
            file.reasons.remove(reason)
            if file.reasons.isEmpty {
                files[id] = nil
                orphans.append(file)
                if reason == .kept { letGo = (letGo ?? [:]).merging([id: Size(bytes: file.bytes, quality: file.quality)]) { $1 } }
            } else {
                files[id] = file
            }
        }
        return orphans
    }

    /// Forgets songs whose files are gone (the app checked the folder).
    public mutating func forget(_ trackIDs: [ItemID]) {
        for id in trackIDs {
            files[id] = nil
            unfind(id)
        }
    }

    /// The manifest at `url`: empty when there is no file (nothing was ever
    /// saved), nil when there is one that does not read or is of another
    /// version. The app must not take that as "nothing on the phone": an
    /// older build after a newer one would delete every download
    /// (OfflineDisk.load makes it again from the files, `rebuilt`).
    public static func read(from url: URL) -> OfflineManifest? {
        guard FileManager.default.fileExists(atPath: url.path) else { return OfflineManifest() }
        guard let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(OfflineManifest.self, from: data),
              manifest.version == Self.version else {
            return nil
        }
        return manifest
    }

    /// A manifest made again from the files in the folder, for when the one
    /// saved does not read. A file's song is its name without the
    /// extension, matched back to `reasons`' ids through
    /// `OfflineFile.fileName`, which writes other characters as `_`. A name
    /// without `_` is its id exactly; one with `_` that no known id gives
    /// is not guessed at (a merged server's `tag:id` is `tag_id`): it is in
    /// `unmapped`, for the app to keep aside. A song gets the reasons
    /// `reasons` knows (the albums, playlists and mixes chosen, the queue's);
    /// one with none known is found (`isFound`). Its quality is not known,
    /// so it is `.normal`, the lowest: it never claims more than the file
    /// may be (Lossless, `isBelow`), and online where data costs nothing the
    /// stream plays instead. Names starting with "." are not songs (a copy
    /// under way) and are in neither.
    public static func rebuilt(fileNames: [String], reasons: [ItemID: Set<OfflineReason>],
                               bytes: (String) -> Int64, savedAt: Date)
        -> (manifest: OfflineManifest, unmapped: [String]) {
        func stem(_ name: String) -> String {
            name.lastIndex(of: ".").map { String(name[..<$0]) } ?? name
        }
        var ids: [String: ItemID] = [:]
        for id in reasons.keys { ids[stem(OfflineFile.fileName(trackID: id, contentType: nil))] = id }
        var manifest = OfflineManifest()
        var unmapped: [String] = []
        for name in fileNames.sorted() where !name.hasPrefix(".") {
            let named = stem(name)
            guard let id = ids[named] ?? (named.contains("_") || named.isEmpty ? nil : named) else {
                unmapped.append(name)
                continue
            }
            let known = reasons[id] ?? []
            manifest.add(OfflineFile(trackID: id, fileName: name, bytes: bytes(name), savedAt: savedAt,
                                     quality: .normal, reasons: known))
            if known.isEmpty { manifest.found = (manifest.found ?? []).union([id]) }
        }
        return (manifest, unmapped)
    }

    /// Written atomically: a crash halfway leaves the old manifest, never
    /// half a new one (which would read as empty and lose every reason).
    /// Keys sorted, so the file reads song by song.
    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    /// Several accounts on at once (docs/MULTI-SERVER.md, step 3): each
    /// account's manifest keeps its server's own ids on disk, and memory
    /// keeps them tagged. The songs `song` gives an id, under that id (the
    /// others are another account's and left out); an album's or a
    /// playlist's id in their reasons through `reason`. Every song's file
    /// name stays: it is in its own account's folder.
    public func retagged(song: (ItemID) -> ItemID?, reason: (ItemID) -> ItemID) -> OfflineManifest {
        var mapped = OfflineManifest()
        mapped.version = version
        for var file in files.values {
            guard let id = song(file.trackID) else { continue }
            file.trackID = id
            file.reasons = Set(file.reasons.map { $0.retagged(reason) })
            mapped.files[id] = file
        }
        let kept = found.map { Set($0.compactMap(song)) }
        mapped.found = kept?.isEmpty == false ? kept : nil
        var sizes: [ItemID: Size] = [:]
        for (id, size) in letGo ?? [:] { if let to = song(id) { sizes[to] = size } }
        mapped.letGo = sizes.isEmpty ? nil : sizes
        return mapped
    }

    /// Another account's songs joined in: their ids are tagged with their
    /// own account, so no two are the same.
    public mutating func join(_ other: OfflineManifest) {
        files.merge(other.files) { $1 }
        if let more = other.found { found = (found ?? []).union(more) }
        if let more = other.letGo { letGo = (letGo ?? [:]).merging(more) { $1 } }
    }
}

extension OfflineReason {
    /// The reason with its album's or playlist's id mapped; a mix's id is
    /// the app's own, the same for every account.
    public func retagged(_ map: (ItemID) -> ItemID) -> OfflineReason {
        switch self {
        case let .album(id): return .album(map(id))
        case let .playlist(id): return .playlist(map(id))
        case .mix, .kept: return self
        }
    }
}

/// What the automatic keep should change: songs to fetch, best first, and
/// songs to let go of (only songs the keep alone holds).
public struct KeepPlan: Sendable, Equatable {
    public var download: [ItemID]
    public var remove: [ItemID]

    public init(download: [ItemID], remove: [ItemID]) {
        self.download = download
        self.remove = remove
    }
}

/// The automatic keep: which of the library's songs are worth having on the
/// phone, by how often and how lately they were heard (and liked), within a
/// limit in bytes. Measured, not guessed: docs/OFFLINE.md says how it ranks
/// and what a real history gives.
public enum KeepPolicy {
    /// What to fetch and what to let go of so the keep holds the best songs
    /// that fit in `limitBytes`. Songs someone chose are on the phone anyway:
    /// they are never in either list and do not count against the limit.
    /// `shown`: with several accounts on, each copy's id and the id its song
    /// is in `tracks` by (LibraryMerge.Merged.mergedInto): a file under
    /// either is the song's. `refused`: songs the server will not give,
    /// which take no room. `freeBytes`: what the disk has left (nil when it
    /// does not say); `comingBytes`: the chosen songs still to fetch, which
    /// go before the keep's.
    public static func plan(tracks: [Track], history: ListeningHistory, manifest: OfflineManifest,
                            limitBytes: Int64, quality: DownloadQuality, now: Date,
                            shown: [ItemID: ItemID] = [:], refused: Set<ItemID> = [],
                            freeBytes: Int64? = nil, comingBytes: Int64 = 0) -> KeepPlan {
        // How it ranks and fills, and why each number: Keep.swift.
        plan(tracks: tracks, history: history, manifest: manifest, limitBytes: limitBytes,
             quality: quality, now: now, tuning: .standard, shown: shown, refused: refused,
             freeBytes: freeBytes, comingBytes: comingBytes)
    }

    /// A song's size before it is fetched, for the limit and for Settings'
    /// "about … GB": its length at the quality's bitrate (the original's from
    /// a typical lossless or MP3 rate when the server does not say).
    ///
    /// Measured on 12.4 (downloadURL's files, a 4-minute stereo song): the
    /// AAC is its bitrate and 2.8 kbit/s more, the m4a's index of its
    /// frames (7 765 392 bytes at 256, 3 924 627 at 128, for 240.05 s); 3
    /// kbit/s is allowed, which is 0.1–0.2% over. At .high and .normal that is
    /// at most what comes: a file the server sends as it is is smaller.
    /// Jellyfin knows the original's bitrate, but Track does not carry it,
    /// so .original assumes 900 kbit/s: CD-quality FLAC or ALAC of pop and
    /// rock is 800–1000 kbit/s, and a library of MP3 and AAC is below it.
    /// Erring large is the side that does no harm: the keep then holds a
    /// little less than its limit until the real sizes are in (the plan
    /// counts a kept song by its file), where erring small would fetch songs
    /// it must let go of again. A song of no known length counts as four
    /// minutes, not as nothing.
    public static func estimatedBytes(of track: Track, quality: DownloadQuality) -> Int64 {
        let seconds = Plausible.songSeconds(track.duration).flatMap { $0 > 0 ? $0 : nil } ?? 240
        let bitsPerSecond: Double = switch quality {
        case .original: 900_000
        case .high, .normal: Double(quality.aacBitrate ?? 0) + 3_000
        }
        return Int64((seconds * bitsPerSecond / 8).rounded(.up))
    }
}

extension JellyfinClient {
    /// A song's file to save, at a quality: a plain file (never HLS), so a
    /// download task can fetch it in the background. The token is in the
    /// URL, as for streaming. Which endpoint, measured on 12.4: OFFLINE.md.
    ///
    /// GET /Audio/{id}/universal with TranscodingProtocol=http: Jellyfin
    /// sends the file itself when the phone plays its container and (at
    /// .high and .normal) it is no larger than the quality, and otherwise
    /// transcodes it to AAC in an m4a as one plain response. `.original` is
    /// the file as it is for every container AVPlayer plays; for one it
    /// cannot (Ogg, Opus, WMA …) it is AAC at 256, since a file the phone
    /// cannot play is no use on it. "No larger" allows 10% for the
    /// container: the test library's 128 kbit/s MP3 and M4A are 129.2 and
    /// 129.5 kbit/s with their tags, and asked for exactly 128 Jellyfin
    /// re-encoded the M4A into a larger file (99 224 bytes, from 97 105) —
    /// so the cap is 141 / 282 kbit/s and the AAC asked for 128 / 256.
    ///
    /// Measured on 12.4 (8 November 2026, curl, no header, this URL):
    /// - The test library (6–8 s mono tones): at every quality the MP3 (200
    ///   audio/mpeg), FLAC (audio/flac) and M4A (audio/mp4) came as
    ///   themselves, byte for byte the files /Items/{id}/Download gives,
    ///   with Content-Length and Accept-Ranges: bytes. With the cap at 70
    ///   kbit/s: 200 audio/mp4, AAC LC 64 kbit/s, an m4a ffprobe reads to the
    ///   end (8.05 s), Transfer-Encoding: chunked, Accept-Ranges: none.
    /// - A second server with four 4-minute stereo files (FLAC 512 kbit/s,
    ///   MP3 320, AAC 222, Ogg Vorbis 96):
    ///   .original: FLAC 15 369 415 bytes and MP3 9 602 787 as themselves
    ///     in 0.05–0.16 s, AAC 6 659 361 as itself, the Ogg as AAC 256
    ///     (7 765 165 bytes, 2.0 s);
    ///   .high: FLAC, MP3 and Ogg as AAC 256 kbit/s m4a (7.77 MB, 2.2–2.4 s),
    ///     the AAC as itself;
    ///   .normal: all four as AAC 128 kbit/s m4a (3.88–3.92 MB, 1.8–2.1 s).
    ///   Every transcode: AAC LC, stereo, 240.05 s to ffprobe; Jellyfin's
    ///   ffmpeg writes it with `-movflags empty_moov+delay_moov`: ftyp, moov,
    ///   one moof, mdat, mfra — a fragmented MP4, one fragment for the
    ///   whole song. AVFoundation reads movie fragments (AVAsset's
    ///   containsFragments); that AVPlayer plays this one from a file is
    ///   not checked on a phone here (docs/OFFLINE.md, "In the app").
    ///   Four transcodes at once and an HLS stream, one device: all four
    ///   whole. A transcode read slowly (8 s rather than 1.9): the same bytes.
    /// - A transcode has no Content-Length (progress has no total) and
    ///   cannot be resumed from the middle; the file itself can.
    /// - /Items/{id}/Download is the same file for the original, but 403
    ///   for a user whose admin turned downloads off, where this URL is 200:
    ///   `downloadsAllowed()` asks what the admin said.
    /// - /Audio/{id}/stream.m4a (and .aac, .mp4) always transcode, even a
    ///   file already small enough (the 222 kbit/s AAC asked for 256 came
    ///   re-encoded, 7 724 036 bytes for 6 659 361); /Audio/{id}/stream?static=true
    ///   never does. TranscodingContainer=aac gives ADTS instead (200 audio/aac,
    ///   7 681 532 bytes for the FLAC at .high) — the fallback, should a
    ///   phone not play the fragmented m4a.
    /// - Mono is capped at 128 kbit/s by Jellyfin (asked for 256, a mono
    ///   FLAC came as 128); AudioBitRate below that is kept (96 → 96).
    /// - No token: 401; `api_key` instead of ApiKey: 401.
    public func downloadURL(trackID: ItemID, quality: DownloadQuality) -> URL {
        var query = [
            URLQueryItem(name: "UserId", value: userID ?? ""),
            URLQueryItem(name: "DeviceId", value: identity.deviceID),
            URLQueryItem(name: "Container", value: Self.directContainers),
            URLQueryItem(name: "TranscodingContainer", value: "m4a"),
            URLQueryItem(name: "TranscodingProtocol", value: "http"),
            URLQueryItem(name: "AudioCodec", value: "aac"),
        ]
        if let bitrate = quality.aacBitrate {
            query.append(URLQueryItem(name: "MaxStreamingBitrate", value: String(bitrate + bitrate / 10)))
        }
        query.append(URLQueryItem(name: "AudioBitRate", value: String(quality.aacBitrate ?? 256_000)))
        if let accessToken, !accessToken.isEmpty {
            query.append(URLQueryItem(name: tokenKey, value: accessToken))
        }
        return url("/Audio/\(Self.segment(trackID))/universal", query)
    }
}
