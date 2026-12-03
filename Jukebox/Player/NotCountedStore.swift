// What plays without counting (JukeboxKit's NotCounted): the songs, albums
// and playlists marked Don't Count Plays, one list an account in
// UserDefaults beside its recent stations, and Private Listening for the
// whole device (Christmas music, say), on, off, or until the next
// restart.
//
// The player owns it (`player.notCounted`), so every screen that has the
// player has it, and the queue asks it in one place (PlayQueue.counts).
// Foundation only: Linux compiles it too (Package.swift's `shared`).

import Foundation
import JukeboxKit
import Observation

@Observable
final class NotCountedStore {
    private(set) var marks = NotCounted()

    /// Kept only when On; Until Restart is gone at the next launch.
    var privateListening: PrivateListening = .off {
        didSet {
            if privateListening == .on {
                defaults.set(PrivateListening.on.rawValue, forKey: NotCountedStore.privateKey)
            } else {
                defaults.removeObject(forKey: NotCountedStore.privateKey)
            }
        }
    }

    var isPrivate: Bool { privateListening != .off }

    private static let privateKey = "privateListening"
    /// The settings' own (PlayQueue passes them): a check's suite, never
    /// the listener's, in the queue's check.
    @ObservationIgnored private let defaults: UserDefaults
    /// Each account's UserDefaults key and how memory keeps its ids; empty
    /// while none is signed in. Several with several accounts on: read
    /// together, each mark written back to its own account's key.
    @ObservationIgnored private var keys: [(key: String, ids: AccountIDs)] = []
    /// Marks a newer build kept, of a kind this one does not know (after a
    /// downgrade), by key: written back with the others as they were.
    @ObservationIgnored private var unknown: [String: [Data]] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        _privateListening = .restored(defaults.string(forKey: NotCountedStore.privateKey))
    }

    /// Signed in, or switched to (AccountStores.open): each account's marks,
    /// their ids tagged in memory while several are on.
    func open(_ keys: [(key: String, ids: AccountIDs)]) {
        self.keys = keys
        unknown = [:]
        var items: [NotCounted.Item] = []
        for (key, ids) in keys {
            guard let data = defaults.data(forKey: key) else { continue }
            if let read = NotCounted.decode(data) {
                items += read.marks.items.map { .init(kind: $0.kind, id: ids.load($0.id), name: $0.name, stableKey: $0.stableKey) }
                unknown[key] = read.unknown
                continue
            }
            // Not marks at all: put aside under <key>.unreadable, so the next
            // mark does not write over them. Until then their songs count again.
            defaults.set(data, forKey: key + ".unreadable")
            defaults.removeObject(forKey: key)
        }
        marks = NotCounted(items: items)
    }

    /// The account put away; its marks stay for a sign-in again, as its
    /// history does.
    func close() {
        keys = []
        unknown = [:]
        marks = NotCounted()
    }

    /// Every library load (from its cache or the server) from now on: the
    /// marks follow a song or album the server gave new ids
    /// (NotCounted.relink), and are kept so. Once, where the player gets
    /// its library (AppModel).
    func follow(_ library: LibraryStore) {
        withObservationTracking {
            _ = library.lastLoaded
        } onChange: { [weak self, weak library] in
            Task { @MainActor in
                guard let self, let library else { return }
                self.follow(library)
                if self.marks.relink(snapshot: library.snapshot, albums: library.albums) { self.save() }
            }
        }
    }

    func isMarked(_ kind: NotCounted.Kind, _ id: ItemID) -> Bool {
        marks.contains(kind, id)
    }

    func set(_ kind: NotCounted.Kind, id: ItemID, name: String, counted: Bool) {
        marks.set(.init(kind: kind, id: id, name: name), counted: counted)
        save()
    }

    private func save() {
        for (key, ids) in keys {
            let own = NotCounted(items: ids.own(marks.items, id: \.id))
            let unknown = self.unknown[key] ?? []
            if own.items.isEmpty, unknown.isEmpty {
                defaults.removeObject(forKey: key)
            } else if let data = own.encoded(keeping: unknown) {
                defaults.set(data, forKey: key)
            }
        }
    }

    func toggle(_ kind: NotCounted.Kind, id: ItemID, name: String) {
        set(kind, id: id, name: name, counted: isMarked(kind, id))
    }

    /// A marked album's or playlist's page says so, quietly, at the end of
    /// its facts: "7 songs, 27 min · Not counted".
    func fact(_ facts: String, _ kind: NotCounted.Kind, _ id: ItemID) -> String {
        guard isMarked(kind, id) else { return facts }
        let mark = String(localized: "Not counted")
        return facts.isEmpty ? mark : "\(facts) · \(mark)"
    }

    /// Whether a play of `track`, from the playlist `playlistID`, counts.
    func counts(_ track: Track, playlistID: ItemID?) -> Bool {
        !isPrivate && marks.counts(track, playlistID: playlistID)
    }
}
