// What is played but not counted (Library/NotCounted.swift): a marked song,
// a song of a marked album, a song played from a marked playlist; kept and
// read again as it was; Private Listening's "until restart" never kept.

import Foundation
import Testing
@testable import JukeboxKit

@Suite("Not counted")
struct NotCountedTests {
    let carol = Track(id: "carol", name: "Silent Night", albumID: "xmas")
    let other = Track(id: "other", name: "Night Bus", albumID: "bus")

    @Test("Nothing marked: every play counts")
    func empty() {
        let marks = NotCounted()
        #expect(marks.counts(carol, playlistID: nil))
        #expect(marks.counts(carol, playlistID: "december"))
    }

    @Test("A song, its album, or the playlist it plays from")
    func marked() {
        var marks = NotCounted()
        marks.set(.init(kind: .album, id: "xmas", name: "Christmas"), counted: false)
        #expect(!marks.counts(carol, playlistID: nil))
        #expect(marks.counts(other, playlistID: nil))

        marks = NotCounted()
        marks.set(.init(kind: .song, id: "other", name: "Night Bus"), counted: false)
        #expect(!marks.counts(other, playlistID: nil))
        #expect(marks.counts(carol, playlistID: nil))

        marks = NotCounted()
        marks.set(.init(kind: .playlist, id: "december", name: "December"), counted: false)
        #expect(!marks.counts(other, playlistID: "december"))
        #expect(marks.counts(other, playlistID: nil))
        #expect(marks.counts(other, playlistID: "summer"))
    }

    @Test("Counted again, newest first, one entry per item, a song and an album of one id apart")
    func editing() {
        var marks = NotCounted()
        marks.set(.init(kind: .song, id: "x", name: "A"), counted: false)
        marks.set(.init(kind: .album, id: "x", name: "B"), counted: false)
        marks.set(.init(kind: .song, id: "x", name: "A"), counted: false)
        #expect(marks.items.map(\.key) == ["song:x", "album:x"])
        marks.set(.init(kind: .song, id: "x", name: "A"), counted: true)
        #expect(marks.items.map(\.key) == ["album:x"])
        #expect(!marks.contains(.song, "x"))
        #expect(marks.contains(.album, "x"))
    }

    @Test("Kept and read again")
    func codable() throws {
        var marks = NotCounted()
        marks.set(.init(kind: .playlist, id: "p", name: "Kerst"), counted: false)
        let data = try JSONEncoder().encode(marks)
        #expect(try JSONDecoder().decode(NotCounted.self, from: data) == marks)
    }

    @Test("Marks follow their song and album when the server gives new ids, and an album's other part")
    func relink() {
        let singer = ArtistRef(id: nil, name: "Bing")
        let song = Track(id: "carol", name: "Silent Night", albumID: "xmas", artists: [singer], albumArtist: singer)
        var christmas = Album(id: "xmas", name: "Christmas", artists: [singer], year: 1942)
        christmas.mergedIDs = ["xmas-2"]
        var marks = NotCounted()
        marks.set(.init(kind: .song, id: "carol", name: "Silent Night"), counted: false)
        marks.set(.init(kind: .album, id: "xmas-2", name: "Christmas"), counted: false)
        // The first load learns the keys; the album mark goes to the part
        // whose id the album has now.
        let learnt = marks.relink(snapshot: LibrarySnapshot(tracks: [song]), albums: [christmas])
        #expect(learnt)
        #expect(marks.contains(.album, "xmas"))
        #expect(!marks.counts(song, playlistID: nil))

        // The library added again: every id new.
        let renewed = Track(id: "n-carol", name: "Silent Night", albumID: "n-xmas", artists: [singer], albumArtist: singer)
        let again = Album(id: "n-xmas", name: "Christmas", artists: [singer], year: 1942)
        #expect(marks.counts(renewed, playlistID: nil), "lost until the load")
        let followed = marks.relink(snapshot: LibrarySnapshot(tracks: [renewed]), albums: [again])
        #expect(followed)
        #expect(marks.items.map(\.key) == ["album:n-xmas", "song:n-carol"])
        #expect(!marks.counts(renewed, playlistID: nil))
        let still = marks.relink(snapshot: LibrarySnapshot(tracks: [renewed]), albums: [again])
        #expect(!still)
    }

    @Test("Private Listening: only On is kept")
    func privateListening() {
        #expect(PrivateListening.restored("on") == .on)
        #expect(PrivateListening.restored("untilRestart") == .off)
        #expect(PrivateListening.restored(nil) == .off)
    }

    @Test("A mark of a kind a newer build has: the others read, and it is written back as it was")
    func unknownKind() throws {
        var marks = NotCounted()
        marks.set(.init(kind: .album, id: "xmas", name: "Christmas"), counted: false)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(marks)) as? [String: Any])
        let newer: [String: Any] = ["kind": "artist", "id": "mariah", "name": "Mariah"]
        json["items"] = [newer as Any] + (json["items"] as? [Any] ?? [])
        let read = try #require(NotCounted.decode(JSONSerialization.data(withJSONObject: json)))
        #expect(read.marks == marks)
        var more = read.marks
        more.set(.init(kind: .song, id: "carol", name: "Silent Night"), counted: false)
        let written = try #require(more.encoded(keeping: read.unknown))
        let again = try #require(NotCounted.decode(written))
        #expect(again.marks == more)
        #expect(again.unknown.count == 1)
        let kept = try #require(again.unknown.first)
        #expect(try JSONSerialization.jsonObject(with: kept) as? [String: String] == ["kind": "artist", "id": "mariah", "name": "Mariah"])
    }
}
