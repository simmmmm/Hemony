// The same music on two servers as one library (Server/LibraryMerge.swift,
// docs/MULTI-SERVER.md "Step 2"): the rule on small made-up libraries, its
// speed at 50 000 songs over two servers, and the Jellyfin and Navidrome of
// the test servers, which hold the same 358 songs.

import Foundation
import Testing
@testable import JukeboxKit

@Suite("Library merge across servers")
struct LibraryMergeTests {
    static let a = AccountTag(SavedAccountsTests.account("home", "listener"))
    static let b = AccountTag(SavedAccountsTests.account("shared", "listener"))
    static let c = AccountTag(SavedAccountsTests.account("third", "listener"))

    func day(_ n: Int) -> Date { Date(timeIntervalSince1970: Double(n) * 86_400) }

    /// An album of `songs` (title, track number, length) on one account.
    func library(_ tag: AccountTag, album: String = "Pulse", artist: String = "Mira Lux", year: Int? = 2020,
                 songs: [(String, Int, TimeInterval)], plays: Int = 0) -> LibraryMerge.Library {
        let artistID = tag.wrap("ar-\(artist)"), albumID = tag.wrap("al-\(album)-\(artist)")
        let ref = ArtistRef(id: artistID, name: artist)
        let tracks = songs.map { title, number, length in
            Track(id: tag.wrap("t-\(album)-\(number)"), name: title, albumID: albumID, albumName: album,
                  artists: [ref], albumArtist: ref, year: year, trackNumber: number, duration: length,
                  playCount: plays)
        }
        return LibraryMerge.Library(
            tracks: tracks,
            albums: [Album(id: albumID, name: album, artists: [ref], year: year, trackCount: songs.count)],
            artists: [Artist(id: artistID, name: artist)])
    }

    @Test("Which copy plays: on the device, then answering, then home, then lossless at Original, then the accounts' order")
    func pickCopy() {
        let home = URL(string: "http://192.168.1.10:8096")!, away = URL(string: "https://music.example.com")!
        var first = Track(id: Self.a.wrap("1"), name: "Pulse", container: "mp3")
        var second = Track(id: Self.b.wrap("1"), name: "Pulse", container: "flac")
        func pick(kept: ItemID? = nil, silent: ItemID? = nil, original: Bool = false) -> ItemID? {
            LibraryMerge.pick([first, second], original: original, kept: { $0.id == kept },
                              answers: { $0.id != silent }, address: { $0.id == first.id ? home : away })?.id
        }
        #expect(pick() == first.id, "at home, and first in order")
        #expect(pick(kept: second.id) == second.id, "on the device wins")
        #expect(pick(silent: first.id) == second.id, "a silent server passes")
        first.container = "flac"; second.container = "mp3"
        #expect(pick(original: true) == first.id)
        #expect(LibraryMerge.pick([], original: true, kept: { _ in false }, answers: { _ in true }, address: { _ in nil }) == nil)
        // Neither at home: lossless at Original, else the order.
        let both = [Track(id: "x", name: "P", container: "mp3"), Track(id: "y", name: "P", container: "flac")]
        #expect(LibraryMerge.pick(both, original: true, kept: { _ in false }, answers: { _ in true }, address: { _ in away })?.id == "y")
        #expect(LibraryMerge.pick(both, original: false, kept: { _ in false }, answers: { _ in true }, address: { _ in away })?.id == "x")
    }

    @Test("One album on two servers: one album, each song once with its copy, a bonus track kept, counts merged")
    func twoServers() throws {
        var one = library(Self.a, songs: [("Intro", 1, 60), ("Pulse", 2, 200), ("Coda", 3, 120)], plays: 2)
        var two = library(Self.b, songs: [("intro", 1, 61.5), ("Pulse (Remastered 2011)", 2, 199),
                                          ("Coda", 3, 120), ("Bonus", 4, 90)], plays: 3)
        one.tracks[1].dateAdded = day(10); two.tracks[1].dateAdded = day(5)
        one.tracks[1].lastPlayed = day(1); two.tracks[1].lastPlayed = day(7)
        two.tracks[1].isFavorite = true
        two.tracks[1].rating = 4
        two.albums[0].isFavorite = true
        let merged = LibraryMerge.merge([one, two])

        let library = merged.library
        #expect(library.albums.count == 1 && library.artists.count == 1)
        let album = library.albums[0]
        #expect(album.id == one.albums[0].id && album.mergedIDs == [two.albums[0].id])
        #expect(album.isFavorite && album.trackCount == 4 && album.duration == 60 + 200 + 120 + 90)
        #expect(library.tracks.map(\.id) == one.tracks.map(\.id) + [two.tracks[3].id])
        // Every song in the album shown, by the artist shown.
        #expect(library.tracks.allSatisfy { $0.albumID == album.id && $0.albumArtist?.id == one.artists[0].id })
        let pulse = library.tracks[1]
        #expect(pulse.playCount == 5 && pulse.dateAdded == day(5) && pulse.lastPlayed == day(7))
        #expect(pulse.isFavorite && pulse.rating == 4)
        // Three songs, the album and the artist.
        #expect(merged.copies[pulse.id] == [pulse.id, two.tracks[1].id] && merged.copies.count == 5)
        #expect(merged.mergedInto[two.tracks[1].id] == pulse.id && merged.mergedInto[two.tracks[3].id] == nil)
        #expect(merged.mergedInto[two.albums[0].id] == album.id && merged.mergedInto[two.artists[0].id] == one.artists[0].id)
    }

    @Test("Apart: another edition, another artist's album of one title, another year, too few songs alike, no songs")
    func apart() {
        let songs: [(String, Int, TimeInterval)] = [("One", 1, 100), ("Two", 2, 100), ("Three", 3, 100), ("Four", 4, 100)]
        let base = library(Self.a, songs: songs)
        func count(_ other: LibraryMerge.Library) -> Int { LibraryMerge.merge([base, other]).library.albums.count }
        #expect(count(library(Self.b, album: "Pulse (Deluxe)", songs: songs)) == 2)
        #expect(count(library(Self.b, artist: "Someone Else", songs: songs)) == 2)
        #expect(count(library(Self.b, year: 2021, songs: songs)) == 2)
        // One of four the same: under half.
        #expect(count(library(Self.b, songs: [("One", 1, 100), ("Deux", 2, 100), ("Trois", 3, 100), ("Quatre", 4, 100)])) == 2)
        // The same titles, but each 3 s longer: other recordings.
        #expect(count(library(Self.b, songs: songs.map { ($0.0, $0.1, $0.2 + 3) })) == 2)
        #expect(count(library(Self.b, songs: [])) == 2)
        // Two of four the same is half: one album, six songs.
        let half = LibraryMerge.merge([base, library(Self.b, songs: [("One", 1, 100), ("Two", 2, 100), ("Trois", 3, 100), ("Quatre", 4, 100)])])
        #expect(half.library.albums.count == 1 && half.library.tracks.count == 6)
        // A year on one side only agrees.
        #expect(count(library(Self.b, year: nil, songs: songs)) == 1)
    }

    @Test("One server: its library as it is; three: each song once, a copy from each")
    func oneAndThree() {
        let one = library(Self.a, songs: [("One", 1, 100), ("Two", 2, 100)])
        let alone = LibraryMerge.merge([one])
        #expect(alone.library.tracks == one.tracks && alone.library.albums == one.albums
                && alone.library.artists == one.artists && alone.copies.isEmpty && alone.mergedInto.isEmpty)

        let three = LibraryMerge.merge([one, library(Self.b, songs: [("One", 1, 100), ("Two", 2, 100)]),
                                        library(Self.c, songs: [("One", 1, 100), ("Three", 3, 100)])])
        #expect(three.library.tracks.count == 3 && three.library.albums.count == 1)
        #expect(three.copies[one.tracks[0].id]?.count == 3 && three.copies[one.tracks[1].id]?.count == 2)
        #expect(three.library.albums[0].mergedIDs?.count == 2 && three.library.albums[0].trackCount == 3)
    }

    @Test("An album's and an artist's copies: the shown id, then each account's in their order, AlbumMerge's parts too")
    func albumAndArtistCopies() {
        let one = library(Self.a, songs: [("One", 1, 100), ("Two", 2, 100)])
        var two = library(Self.b, songs: [("One", 1, 100), ("Two", 2, 100)])
        two.albums[0].mergedIDs = [Self.b.wrap("al-split")]
        let three = library(Self.c, songs: [("One", 1, 100), ("Two", 2, 100)])
        let merged = LibraryMerge.merge([one, two, three])
        #expect(merged.copies[one.albums[0].id]
                == [one.albums[0].id, two.albums[0].id, Self.b.wrap("al-split"), three.albums[0].id])
        #expect(merged.copies[one.artists[0].id] == [one.artists[0].id, two.artists[0].id, three.artists[0].id])
    }

    @Test("50 000 songs on each of two servers merge in under 500 ms (release; debug has slack)")
    func fiftyThousand() {
        var rng = SplitMix64(seed: 7)
        func make(_ tag: AccountTag, wobble: TimeInterval) -> LibraryMerge.Library {
            var library = LibraryMerge.Library()
            for n in 0..<5_000 {
                let artist = ArtistRef(id: tag.wrap("ar\(n % 1_200)"), name: "Artist \(n % 1_200)")
                let albumID = tag.wrap("al\(n)")
                library.albums.append(Album(id: albumID, name: "Album \(n)", artists: [artist], year: 1960 + n % 60))
                for k in 1...10 {
                    library.tracks.append(Track(id: tag.wrap("t\(n)-\(k)"), name: "Song \(k) of \(n)", albumID: albumID,
                                                artists: [artist], albumArtist: artist, trackNumber: k,
                                                duration: 150 + Double((n + k) % 200) + wobble))
                }
            }
            library.artists = (0..<1_200).map { Artist(id: tag.wrap("ar\($0)"), name: "Artist \($0)") }
            return library
        }
        let one = make(Self.a, wobble: 0)
        let two = make(Self.b, wobble: Double(rng.next() % 2))
        #expect(one.tracks.count == 50_000)
        let (merged, ms) = RadioPerformanceTests.time { LibraryMerge.merge([one, two]) }
        #if DEBUG
        let bar = 500.0 * RadioPerformanceTests.slack
        #else
        let bar = 500.0
        #endif
        print("LIBRARY-MERGE 50 000 songs on each of two servers: \(Int(ms)) ms (\(RadioPerformanceTests.build))")
        #expect(ms < bar)
        #expect(merged.library.tracks.count == 50_000 && merged.library.albums.count == 5_000
                && merged.library.artists.count == 1_200 && merged.copies.count == 50_000 + 5_000 + 1_200)
    }
}

@Suite("Library merge: Jellyfin and Navidrome as one library", .serialized, .timeLimit(.minutes(3)),
       .enabled(if: TestServers.both))
struct LibraryMergeServerTests {
    @Test("The same 358 songs on both: 358 shown, each Jellyfin's with its Navidrome copy, plays added up")
    func sameLibrary() async throws {
        let server = try await MergedTestServer.merged.value
        let (tracks, albums, _) = try await MergedTestServer.library.value
        let artists = try await server.allArtists()
        // Each account's own, put back together as LibraryStore does.
        let libraries = server.members.map { member -> LibraryMerge.Library in
            let tag = AccountTag(member.credentials)
            let own = { (id: ItemID) in tag.unwrap(id) != nil }
            let (a, t) = AlbumMerge.merge(albums: albums.filter { own($0.id) }, tracks: tracks.filter { own($0.id) })
            return LibraryMerge.Library(tracks: t, albums: a, artists: artists.filter { own($0.id) })
        }
        let (jellyfin, navidrome) = (libraries[0], libraries[1])
        let merged = LibraryMerge.merge(libraries)
        let library = merged.library

        #expect(library.tracks.count == jellyfin.tracks.count && library.albums.count == jellyfin.albums.count)
        #expect(library.artists.count == jellyfin.artists.count)
        #expect(library.tracks.map(\.id) == jellyfin.tracks.map(\.id))
        #expect(library.albums.map(\.id) == jellyfin.albums.map(\.id))
        let navidromeTag = AccountTag(server.members[1].credentials)
        let byID = Dictionary(uniqueKeysWithValues: (jellyfin.tracks + navidrome.tracks).map { ($0.id, $0) })
        var wrong: [String] = []
        for track in library.tracks {
            guard let copies = merged.copies[track.id], copies.count == 2, navidromeTag.unwrap(copies[1]) != nil,
                  let mine = byID[track.id], let twin = byID[copies[1]] else { wrong.append(track.name); continue }
            if MergedTestServer.key(mine) != MergedTestServer.key(twin) { wrong.append("key \(track.name)") }
            if track.playCount != mine.playCount + twin.playCount { wrong.append("plays \(track.name)") }
        }
        #expect(wrong.isEmpty, "\(wrong.prefix(5))")
        // Every song kept, and every album's songs counted once.
        #expect(Set(library.tracks.map(MergedTestServer.key)) == Set(navidrome.tracks.map(MergedTestServer.key)))
        #expect(library.albums.reduce(0) { $0 + ($1.trackCount ?? 0) } == library.tracks.count)
        #expect(library.albums.allSatisfy { ($0.mergedIDs ?? []).contains { navidromeTag.unwrap($0) != nil } })
        print("LIBRARY-MERGE the test servers: \(library.tracks.count) songs, \(library.albums.count) albums, \(library.artists.count) artists from \(jellyfin.tracks.count + navidrome.tracks.count) songs")
    }
}
