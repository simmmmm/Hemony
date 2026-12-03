// One album that the server lists twice, put back together.
//
// Jellyfin and Navidrome split an album by its album artist: when a few of
// its files say "Jack Johnson, Jack Johnson" and the rest "Jack Johnson",
// Recently Added shows "From Here To Now To You" twice (the same for
// "Stoned and Dethroned" and "Portraits"). The tags are the listener's to
// fix; this is a safety net, applied once where the library is loaded, so every client and
// every list (Albums, Recently Added, an artist's, search, the radio and
// the mixes) sees one album.
//
// The rule is careful on purpose: the same title (trimmed, any case), the
// same first album artist (the part before ", ", " & ", " feat" or ";", any
// case), and the same year where both parts have one. "Deluxe" and other
// editions have another title and stay apart; so do two artists' albums of
// one name, two years of one title, and a part without a year among more
// than two.

import Foundation

public enum AlbumMerge {
    /// The albums with each split album once, in the place of its first
    /// part, and the tracks with the other parts' album ids turned into the
    /// kept one's, so the album's page, play, shuffle, the queue, downloads
    /// and the album's radio all take every part. Nothing changes (and
    /// nothing is copied) when nothing is split.
    public static func merge(albums: [Album], tracks: [Track]) -> (albums: [Album], tracks: [Track]) {
        var groups: [String: [Int]] = [:]
        var order: [String] = []
        for (i, album) in albums.enumerated() {
            guard let key = key(album) else { continue }
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(i)
        }

        var replaced: [ItemID: ItemID] = [:]
        /// Each part's place in its album, in the server's order: the disc
        /// it becomes when the parts are an album's discs, unnumbered.
        var partRank: [ItemID: Int] = [:]
        var mergedAt: [Int: Album] = [:]
        var dropped = Set<Int>()
        for key in order {
            guard let positions = groups[key], positions.count > 1 else { continue }
            for cluster in byYear(positions, in: albums) where cluster.count > 1 {
                let parts = cluster.map { albums[$0] }
                let whole = combine(parts)
                mergedAt[cluster[0]] = whole
                for position in cluster.dropFirst() { dropped.insert(position) }
                for part in parts where part.id != whole.id { replaced[part.id] = whole.id }
                for (rank, part) in parts.enumerated() { partRank[part.id] = rank + 1 }
            }
        }
        guard !replaced.isEmpty else { return (albums, tracks) }
        let coverTag = Dictionary(mergedAt.values.map { ($0.id, $0.imageTag) }, uniquingKeysWith: { a, _ in a })

        var moved = tracks.map { track -> Track in
            guard let id = track.albumID, let kept = replaced[id] else { return track }
            var moved = track
            moved.albumID = kept
            // The cover's tag goes with the album id it is asked under.
            moved.albumImageTag = coverTag[kept] ?? nil
            return moved
        }
        // Parts that are an album's discs, each numbered from 1 and none
        // with a disc number, read 6, 7, 7, 8, 8 merged (Pulse).
        // There each part becomes a disc, in the server's order.
        // ponytail: which part is disc 1 is the server's order, not known;
        // a folder name ("CD2") would tell, if a server ever gives it.
        var numbersByAlbum: [ItemID: [Int: Set<ItemID>]] = [:]
        for (i, track) in tracks.enumerated() {
            guard let original = track.albumID, partRank[original] != nil,
                  let kept = moved[i].albumID, let number = track.trackNumber else { continue }
            numbersByAlbum[kept, default: [:]][number, default: []].insert(original)
        }
        let discsByPart = Set(numbersByAlbum.filter { _, numbers in
            numbers.values.contains { $0.count > 1 }
        }.keys)
        for (i, track) in tracks.enumerated() {
            guard let original = track.albumID, let rank = partRank[original],
                  let kept = moved[i].albumID, discsByPart.contains(kept),
                  track.discNumber == nil else { continue }
            moved[i].discNumber = rank
        }
        // A part is often the same songs again: a second copy of the album,
        // untagged or tagged otherwise, which merged showed every song twice,
        // the second time without its number, so the count seemed to stop
        // partway through some albums. In a
        // merged album a song is kept once: same title, folded, and the same
        // length within 5 s, from another part; the copy with a track number
        // wins. Two songs of one title on one part (two "Interlude"s) are
        // two songs.
        let mergedIDs = Set(mergedAt.values.map(\.id))
        var seen: [ItemID: [(name: String, duration: TimeInterval, part: ItemID?)]] = [:]
        var outTracks: [Track] = []
        outTracks.reserveCapacity(moved.count)
        let numberedFirst = moved.indices.sorted { a, b in
            (moved[a].trackNumber == nil ? 1 : 0, a) < (moved[b].trackNumber == nil ? 1 : 0, b)
        }
        var keep = Set<Int>()
        for i in numberedFirst {
            let track = moved[i]
            guard let id = track.albumID, mergedIDs.contains(id) else { keep.insert(i); continue }
            let name = fold(track.name)
            let part = tracks[i].albumID
            if seen[id, default: []].contains(where: { $0.part != part && $0.name == name && abs($0.duration - track.duration) <= 5 }) {
                continue
            }
            seen[id, default: []].append((name, track.duration, part))
            keep.insert(i)
        }
        for i in moved.indices where keep.contains(i) { outTracks.append(moved[i]) }

        var counted: [ItemID: (count: Int, duration: TimeInterval)] = [:]
        for track in outTracks {
            guard let id = track.albumID, mergedIDs.contains(id) else { continue }
            counted[id, default: (0, 0)].count += 1
            counted[id, default: (0, 0)].duration += track.duration
        }
        var outAlbums: [Album] = []
        outAlbums.reserveCapacity(albums.count - dropped.count)
        for (i, album) in albums.enumerated() where !dropped.contains(i) {
            guard var whole = mergedAt[i] else { outAlbums.append(album); continue }
            // Counted again after the copies went.
            if let own = counted[whole.id] {
                whole.trackCount = own.count
                whole.duration = own.duration
            }
            outAlbums.append(whole)
        }
        return (outAlbums, outTracks)
    }

    /// Title and first album artist, folded; nil for an album without one
    /// of them, which is never merged.
    static func key(_ album: Album) -> String? {
        let title = fold(album.name)
        let artist = firstArtist(album.artistLine)
        guard !title.isEmpty, !artist.isEmpty else { return nil }
        return title + "\u{1F}" + artist
    }

    /// "jack johnson" from "Jack Johnson, Jack Johnson" and from "Jack
    /// Johnson feat. G. Love".
    static func firstArtist(_ line: String) -> String {
        var first = fold(line)
        for separator in [", ", " & ", " feat", ";"] {
            if let range = first.range(of: separator) { first = String(first[..<range.lowerBound]) }
        }
        return first.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func fold(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive], locale: nil)
    }

    /// Parts of one title and artist that may be one album: all of them when
    /// they name at most one year between them and every part has it, or
    /// when there are only two; else one group per year, and a part without
    /// a year stays alone, since it could be any of them. Four untagged
    /// albums named after their artist ("Peter Gabriel", one of them 1977)
    /// stay four.
    static func byYear(_ positions: [Int], in albums: [Album]) -> [[Int]] {
        let years = Set(positions.compactMap { albums[$0].year })
        let undated = positions.contains { albums[$0].year == nil }
        if years.count <= 1, !undated || positions.count == 2 { return [positions] }
        var byYear: [Int: [Int]] = [:]
        for position in positions {
            if let year = albums[position].year { byYear[year, default: []].append(position) }
        }
        return byYear.values.sorted { $0[0] < $1[0] }
    }

    /// The parts as one album. Its id, and so its favourite and its stars,
    /// is the primary part's: a part that is a favourite first (so the heart
    /// the listener set stays and can be taken off again), then one with a cover, then
    /// the one with the most tracks. Its artists are the cleanest part's,
    /// the shortest name ("Jack Johnson", not "Jack Johnson, Jack Johnson").
    /// Dates: added as the newest part, so Recently Added puts it where the
    /// latest files are; played as the last part played.
    static func combine(_ parts: [Album]) -> Album {
        let primary = parts.max { a, b in
            (a.isFavorite ? 1 : 0, a.imageTag == nil ? 0 : 1, a.trackCount ?? 0)
                < (b.isFavorite ? 1 : 0, b.imageTag == nil ? 0 : 1, b.trackCount ?? 0)
        } ?? parts[0]
        let cleanest = parts.min { $0.artistLine.count < $1.artistLine.count } ?? primary
        var whole = primary
        whole.artists = cleanest.artists
        whole.year = primary.year ?? parts.lazy.compactMap(\.year).first
        var genres: [String] = []
        for genre in parts.flatMap(\.genres) where !genres.contains(genre) { genres.append(genre) }
        whole.genres = genres
        let counts = parts.compactMap(\.trackCount)
        whole.trackCount = counts.isEmpty ? nil : counts.reduce(0, +)
        let durations = parts.compactMap(\.duration)
        whole.duration = durations.isEmpty ? nil : durations.reduce(0, +)
        whole.dateAdded = parts.compactMap(\.dateAdded).max()
        whole.playCount = parts.reduce(0) { $0 + $1.playCount }
        whole.lastPlayed = parts.compactMap(\.lastPlayed).max()
        // Every id the album had, also those merged on an earlier load.
        let ids = parts.flatMap { [$0.id] + ($0.mergedIDs ?? []) }.filter { $0 != whole.id }
        whole.mergedIDs = ids
        return whole
    }
}
