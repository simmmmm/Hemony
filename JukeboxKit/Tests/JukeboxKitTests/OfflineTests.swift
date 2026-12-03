// The offline manifest: every song on the phone once, with every reason it
// is there.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import JukeboxKit

@Suite("Offline: the manifest")
struct OfflineManifestTests {
    static let saved = Date(timeIntervalSinceReferenceDate: 815_800_000)

    static func file(_ id: ItemID, _ reasons: Set<OfflineReason>, bytes: Int64 = 1_000,
                     quality: DownloadQuality = .high, name: String? = nil) -> OfflineFile {
        OfflineFile(trackID: id, fileName: name ?? "\(id).m4a", bytes: bytes, savedAt: saved,
                    quality: quality, reasons: reasons)
    }

    @Test("Empty: this version, no files, no bytes")
    func empty() {
        let manifest = OfflineManifest()
        #expect(manifest.version == OfflineManifest.version)
        #expect(manifest.files.isEmpty)
        #expect(!manifest.has("a"))
        #expect(manifest.file("a") == nil)
        #expect(manifest.chosenBytes == 0)
        #expect(manifest.keptBytes == 0)
    }

    @Test("Add, has, file, and a reason added to a song there; none to a song not")
    func addAndReasons() {
        var manifest = OfflineManifest()
        manifest.add(Self.file("a", [.album("al1")]))
        #expect(manifest.has("a"))
        #expect(manifest.file("a")?.reasons == [.album("al1")])
        let added = manifest.addReason(.playlist("p1"), to: "a")
        #expect(added)
        #expect(manifest.file("a")?.reasons == [.album("al1"), .playlist("p1")])
        let addedToMissing = manifest.addReason(.kept, to: "missing")
        #expect(!addedToMissing)
        #expect(!manifest.has("missing"))
    }

    @Test("A song saved again: the newest file, the reasons of both")
    func addAgain() {
        var manifest = OfflineManifest()
        manifest.add(Self.file("a", [.album("al1")], bytes: 9_000, quality: .original, name: "a.flac"))
        manifest.add(Self.file("a", [.kept], bytes: 4_000, quality: .normal, name: "a.m4a"))
        let file = manifest.file("a")
        #expect(file?.reasons == [.album("al1"), .kept])
        #expect(file?.fileName == "a.m4a")
        #expect(file?.bytes == 4_000)
        #expect(file?.quality == .normal)
        #expect(manifest.files.count == 1)
    }

    @Test("Songs by reason, by id; chosen and kept bytes, a song both counted as chosen")
    func tracksAndBytes() {
        var manifest = OfflineManifest()
        manifest.add(Self.file("c", [.album("al1")], bytes: 100))
        manifest.add(Self.file("a", [.album("al1"), .kept], bytes: 200))
        manifest.add(Self.file("b", [.kept], bytes: 400))
        manifest.add(Self.file("d", [.mix("daily-2026-11-08")], bytes: 800))
        #expect(manifest.tracks(with: .album("al1")) == ["a", "c"])
        #expect(manifest.tracks(with: .kept) == ["a", "b"])
        #expect(manifest.tracks(with: .mix("daily-2026-11-08")) == ["d"])
        #expect(manifest.tracks(with: .playlist("none")).isEmpty)
        #expect(manifest.chosenBytes == 1_100)
        #expect(manifest.keptBytes == 400)
        #expect(manifest.file("a")?.isChosen == true)
        #expect(manifest.file("b")?.isChosen == false)
    }

    @Test("Removing an album's download: its songs lose the reason; only those left with none come back")
    func removeReason() {
        var manifest = OfflineManifest()
        manifest.add(Self.file("a", [.album("al1")]))
        manifest.add(Self.file("b", [.album("al1"), .playlist("p1")]))
        manifest.add(Self.file("c", [.album("al1"), .kept]))
        manifest.add(Self.file("d", [.album("al2")]))
        let orphans = manifest.removeReason(.album("al1"))
        #expect(orphans.map(\.trackID) == ["a"])
        #expect(!manifest.has("a"))
        #expect(manifest.file("b")?.reasons == [.playlist("p1")])
        #expect(manifest.file("c")?.reasons == [.kept])
        #expect(manifest.file("d")?.reasons == [.album("al2")])
        let again = manifest.removeReason(.album("al1"))
        #expect(again.isEmpty)
    }

    @Test("The keep letting go of a few: only those, a chosen song stays, an unknown id passed over")
    func removeReasonFrom() {
        var manifest = OfflineManifest()
        manifest.add(Self.file("a", [.kept]))
        manifest.add(Self.file("b", [.kept, .playlist("p1")]))
        manifest.add(Self.file("c", [.kept]))
        let orphans = manifest.removeReason(.kept, from: ["a", "b", "nope"])
        #expect(orphans.map(\.trackID) == ["a"])
        #expect(manifest.file("b")?.reasons == [.playlist("p1")])
        #expect(manifest.file("c")?.reasons == [.kept])
        #expect(!manifest.has("nope"))
    }

    @Test("Forget: the songs whose files are gone")
    func forget() {
        var manifest = OfflineManifest()
        manifest.add(Self.file("a", [.kept]))
        manifest.add(Self.file("b", [.album("x")]))
        manifest.forget(["a", "nope"])
        #expect(!manifest.has("a"))
        #expect(manifest.has("b"))
    }

    @Test("Saved and loaded: every kind of reason, dates, qualities; the folder made")
    func roundTrip() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("offline-manifest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("deeper/manifest.json")
        var manifest = OfflineManifest()
        manifest.add(Self.file("a", [.album("al1"), .playlist("p1"), .mix("daily"), .kept], bytes: 7_765_392))
        manifest.add(Self.file("b", [.kept], bytes: 3_924_627, quality: .normal))
        manifest.add(Self.file("c", [.album("al1")], bytes: 15_369_415, quality: .original, name: "c.flac"))
        try manifest.save(to: url)
        let loaded = try #require(OfflineManifest.read(from: url))
        #expect(loaded.version == OfflineManifest.version)
        #expect(loaded.files == manifest.files)
        // Saved over: the old one replaced whole.
        var smaller = loaded
        smaller.forget(["a", "b"])
        try smaller.save(to: url)
        #expect(OfflineManifest.read(from: url)?.files.keys.sorted() == ["c"])
    }

    @Test("Read: no file is an empty manifest; one that does not read, or of another version, is nil")
    func readTellsApart() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("offline-manifest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(OfflineManifest.read(from: folder.appendingPathComponent("none.json"))?.files.isEmpty == true)

        let garbage = folder.appendingPathComponent("garbage.json")
        try Data("{\"version\": 1, \"files\": [".utf8).write(to: garbage)
        #expect(OfflineManifest.read(from: garbage) == nil)

        let other = folder.appendingPathComponent("v2.json")
        try Data(Self.onDisk.replacingOccurrences(of: "\"version\":1", with: "\"version\":2").utf8).write(to: other)
        #expect(OfflineManifest.read(from: other) == nil)

        let good = folder.appendingPathComponent("v1.json")
        try Data(Self.onDisk.utf8).write(to: good)
        #expect(OfflineManifest.read(from: good)?.files.keys.sorted() == ["t1"])
    }

    @Test("Rebuilt from the folder: reasons where known, else found and held; ids back from their names, none guessed")
    func rebuiltFromFiles() throws {
        let saved = Self.saved
        let (rebuilt, unmapped) = OfflineManifest.rebuilt(
            fileNames: ["a.flac", "b.m4a", "x_y.mp3", "tag_9.m4a", ".c.m4a.part"],
            reasons: ["a": [.album("al1"), .playlist("p1")], "x/y": [.mix("daily")]],
            bytes: { $0 == "a.flac" ? 15_369_415 : 1_000 }, savedAt: saved)
        #expect(rebuilt.files.keys.sorted() == ["a", "b", "x/y"])
        #expect(unmapped == ["tag_9.m4a"])
        #expect(rebuilt.file("a") == OfflineFile(trackID: "a", fileName: "a.flac", bytes: 15_369_415, savedAt: saved,
                                                 quality: .normal, reasons: [.album("al1"), .playlist("p1")]))
        #expect(rebuilt.file("x/y")?.fileName == "x_y.mp3")
        #expect(!rebuilt.isFound("a"))

        // "b": no reason known. Neither the keep nor a removed download
        // lets it go; a reason makes it like any other, and it survives a save.
        var manifest = rebuilt
        #expect(manifest.file("b")?.reasons == [])
        #expect(manifest.isFound("b"))
        #expect(manifest.removeReason(.kept).isEmpty)
        #expect(manifest.removeReason(.kept, from: ["b"]).isEmpty)
        #expect(manifest.removeReason(.playlist("p9"), from: ["b"]).isEmpty)
        let plan = KeepPolicy.plan(tracks: [Track(id: "b", name: "B")], history: ListeningHistory(),
                                   manifest: manifest, limitBytes: 0, quality: .high, now: saved)
        #expect(!plan.remove.contains("b"))
        let again = try JSONDecoder().decode(OfflineManifest.self, from: JSONEncoder().encode(manifest))
        #expect(again.isFound("b"))
        manifest.addReason(.album("al2"), to: "b")
        #expect(!manifest.isFound("b"))
        #expect(manifest.removeReason(.album("al2")).map(\.trackID) == ["b"])
    }

    /// Version 1 as it is written: if this stops reading, the shape changed
    /// and the version must be bumped.
    static let onDisk = #"""
    {"files":{"t1":{"bytes":3924627,"fileName":"t1.m4a","quality":"normal","reasons":[{"album":{"_0":"al1"}},{"kept":{}}],"savedAt":815800000,"trackID":"t1"}},"version":1}
    """#

    @Test("Two accounts: tagged and joined in memory, back to each one's own ids; one account untouched")
    func retaggedAndJoined() {
        let a = AccountIDs(AccountTag(value: "0000000a")!)
        let b = AccountIDs(AccountTag(value: "0000000b")!)
        var onA = OfflineManifest()
        // A bonus track of B's in A's album: its reason keeps A's tag on B's disk.
        onA.add(Self.file("1", [.album("al"), .mix("m")]))
        var onB = OfflineManifest()
        onB.add(Self.file("1", [.album("0000000a:al"), .kept]))
        let open: Set<AccountTag> = [a.tag!, b.tag!]
        func load(_ ids: AccountIDs) -> (ItemID) -> ItemID {
            { id in AccountTag.split(id).map { open.contains($0.tag) } == true ? id : ids.load(id) }
        }
        var joined = onA.retagged(song: { a.load($0) }, reason: load(a))
        joined.join(onB.retagged(song: { b.load($0) }, reason: load(b)))
        #expect(joined.file("0000000a:1")?.reasons == [.album("0000000a:al"), .mix("m")])
        #expect(joined.file("0000000b:1")?.reasons == [.album("0000000a:al"), .kept])
        for (ids, disk) in [(a, onA), (b, onB)] {
            let back = joined.retagged(song: ids.save, reason: { ids.save($0) ?? $0 })
            #expect(back.files == disk.files)
        }
        let one = AccountIDs(nil)
        #expect(onA.retagged(song: one.save, reason: one.load).files == onA.files)
    }

    @Test("The format on disk, version 1")
    func format() throws {
        let manifest = try JSONDecoder().decode(OfflineManifest.self, from: Data(Self.onDisk.utf8))
        let file = try #require(manifest.file("t1"))
        #expect(file.reasons == [.album("al1"), .kept])
        #expect(file.quality == .normal)
        #expect(file.savedAt == Self.saved)
        #expect(manifest.keptBytes == 0)
        #expect(manifest.chosenBytes == 3_924_627)
    }
}
