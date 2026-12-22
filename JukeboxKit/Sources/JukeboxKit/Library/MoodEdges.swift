// Moods and tempo as the radio's evidence, where the library is tagged with
// them (OpenSubsonic's `moods` and `bpm`; Navidrome passes MOOD and BPM).
// Songs that share a mood, at a near tempo, are near each other: a station
// that starts from a song goes on in its mood. Untagged songs get nothing,
// so a library without the tags plays as before.
//
// The seam: edges between tracks, as Last.fm's similar tracks are
// (SimilarityGraph.addTrackEdge), merged into the graph the radio already
// has (RadioController); nothing in Radio/ changes. Weaker than Last.fm's
// (at most `strongest`): a tag is one person's word for a song, Last.fm's
// is a crowd's listening.

import Foundation

public enum MoodEdges {
    /// The heaviest edge a mood can make.
    public static let strongest = 0.5
    /// Edges kept per song.
    public static let perTrack = 20

    /// Songs with the same moods and the same tempo: every other song is as
    /// near to one of them as to the next.
    private struct Alike {
        var set: Int
        var bpm: Int?
        /// Positions in the library, ascending.
        var songs: [Int]
    }

    /// One way from each tagged song to its nearest; of equally near ones,
    /// those first in the library.
    ///
    /// Weighed between groups of songs that are alike, not between songs:
    /// a mood tagged on thousands of songs would make millions of pairs. A
    /// group walks the sets of moods from the most shared on, and stops
    /// once no set further on can hold a nearer song.
    public static func graph(for tracks: [Track]) -> SimilarityGraph {
        var graph = SimilarityGraph()
        var numbers: [String: Int] = [:]
        var numberOfTag: [String: Int?] = [:]
        func number(_ tag: String) -> Int? {
            if let known = numberOfTag[tag] { return known }
            let key = NameKey.genre(tag)
            let number: Int? = key.isEmpty ? nil : numbers[key, default: numbers.count]
            if let number { numbers[key] = number }
            numberOfTag[tag] = .some(number)
            return number
        }
        var sets: [[Int]] = []
        var setNumber: [[Int]: Int] = [:]
        var groups: [Alike] = []
        var groupsOfSet: [[Int]] = []
        var groupNumber: [[Int]: Int] = [:]
        for (i, track) in tracks.enumerated() {
            guard let tags = track.moods else { continue }
            let moods = Set(tags.compactMap(number)).sorted()
            guard !moods.isEmpty else { continue }
            let s = setNumber[moods, default: sets.count]
            if s == sets.count {
                setNumber[moods] = s
                sets.append(moods)
                groupsOfSet.append([])
            }
            let bpm = track.bpm.flatMap { $0 > 0 ? $0 : nil }
            let g = groupNumber[[s, bpm ?? 0], default: groups.count]
            if g == groups.count {
                groupNumber[[s, bpm ?? 0]] = g
                groups.append(Alike(set: s, bpm: bpm, songs: []))
                groupsOfSet[s].append(g)
            }
            groups[g].songs.append(i)
        }
        var setsWithMood = [[Int]](repeating: [], count: numbers.count)
        for (s, moods) in sets.enumerated() { for mood in moods { setsWithMood[mood].append(s) } }

        // One more than is kept, as a song is in its own group's list.
        let wanted = perTrack + 1
        var shared = [Int](repeating: 0, count: sets.count)
        for (s, moods) in sets.enumerated() {
            // The sets that share a mood with this one (itself too), by how
            // much, the most first.
            var touched: [Int] = []
            for mood in moods {
                for other in setsWithMood[mood] {
                    if shared[other] == 0 { touched.append(other) }
                    shared[other] += 1
                }
            }
            var bySizes: [Int: [Int]] = [:]
            for other in touched {
                bySizes[shared[other] * (numbers.count + 1) + sets[other].count, default: []].append(other)
                shared[other] = 0
            }
            var levels: [Double: [Int]] = [:]
            for (sizes, others) in bySizes {
                let (inBoth, size) = sizes.quotientAndRemainder(dividingBy: numbers.count + 1)
                levels[Double(inBoth) / Double(moods.count + size - inBoth), default: []] += others
            }
            let nearest = levels.sorted { $0.key > $1.key }

            for g in groupsOfSet[s] {
                let bpm = groups[g].bpm
                let bestTempo = bpm == nil ? tempo(nil, nil) : 1
                var near: [(weight: Double, group: Int)] = []
                for (jaccard, others) in nearest {
                    let most = strongest * jaccard * bestTempo
                    if most <= 0.02 { break }
                    var nearer = 0
                    for one in near where one.weight > most { nearer += groups[one.group].songs.count }
                    if nearer >= wanted { break }
                    for other in others {
                        for h in groupsOfSet[other] {
                            let weight = strongest * jaccard * tempo(bpm, groups[h].bpm)
                            if weight > 0.02 { near.append((weight, h)) }
                        }
                    }
                }
                near.sort { $0.weight > $1.weight }
                var list: [(song: Int, weight: Double)] = []
                var at = 0
                while at < near.count, list.count < wanted {
                    let weight = near[at].weight
                    var songs: [Int] = []
                    while at < near.count, near[at].weight == weight {
                        songs += groups[near[at].group].songs.prefix(wanted)
                        at += 1
                    }
                    list += songs.sorted().prefix(wanted - list.count).map { ($0, weight) }
                }
                for i in groups[g].songs {
                    for one in list.lazy.filter({ $0.song != i }).prefix(perTrack) {
                        graph.addTrackEdge(from: tracks[i].id, to: tracks[one.song].id, weight: one.weight)
                    }
                }
            }
        }
        return graph
    }

    /// 1 for the same tempo, nothing 40 beats apart; 0.7 when either has
    /// none (a mood alone says less). Half or double time counts as near:
    /// 70 and 140 are the same pulse.
    static func tempo(_ a: Int?, _ b: Int?) -> Double {
        guard let a, let b, a > 0, b > 0 else { return 0.7 }
        let x = Double(a), y = Double(b)
        let apart = min(abs(x - y), abs(2 * x - y), abs(x - 2 * y))
        return max(0, 1 - apart / 40)
    }
}
