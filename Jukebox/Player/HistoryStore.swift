// This device's listening history (JukeboxKit's ListeningHistory) in
// Application Support, written a moment after each play so a crash loses at
// most the last two seconds' plays; going to the background or quitting
// writes at once (AccountStores.flush). The radio and the mixes read it;
// the player writes it.
//
// One file an account (AccountFiles.history): the radio's learning and
// Home's mixes are of that account's library, and another server's
// artists and ids would only mislead them.

import Foundation
import JukeboxKit
import Observation

@Observable
final class HistoryStore {
    private(set) var history = ListeningHistory()

    /// Each account's file and how memory keeps its ids; empty while none
    /// is signed in, and nothing is kept. Several with several accounts on:
    /// all read together, each event written back to its song's account
    /// (docs/MULTI-SERVER.md, "Identity").
    @ObservationIgnored private var files: [(url: URL, ids: AccountIDs)] = []
    /// One writer, in order: a slow write can never land after a newer one.
    private let writer = DispatchQueue(label: "Jukebox.history", qos: .utility)
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// One more at each open and close: a read that comes back after
    /// another has begun is not used.
    @ObservationIgnored private var generation = 0

    init() {}

    /// Signed in, or switched to: the account's history, read before the
    /// account opens further, so the first mixes and the first station
    /// already know what was heard. The file is at most 20 000 small events
    /// (ListeningHistory.limit), a few megabytes: decoded on the writer, not
    /// on the main actor, where it held the first frame at every sign-in.
    /// Plays recorded while it reads are kept after the file's. Whether this
    /// is still the account asked for: a close or another open meanwhile
    /// leaves this read unused.
    @discardableResult
    func open(_ file: URL) async -> Bool {
        await open([(file, AccountIDs(nil))])
    }

    /// Several accounts on: each one's file, its ids tagged in memory.
    @discardableResult
    func open(_ files: [(url: URL, ids: AccountIDs)]) async -> Bool {
        close()
        let opening = generation
        // A file there that could not be read (file protection, an I/O
        // error) is left as it is: this time the plays are not saved over
        // it, and the next opening reads it again. Read on the writer, after
        // close's own write: signing in again to the account open reads
        // the plays of its last seconds too.
        let reads = await withCheckedContinuation { (done: CheckedContinuation<[ListeningHistory?], Never>) in
            writer.async { done.resume(returning: files.map { ListeningHistory.read(from: $0.url) }) }
        }
        guard generation == opening else { return false }
        // An account whose file could not be read is not written over.
        let readable = zip(files, reads).filter { $0.1 != nil }
        guard !readable.isEmpty else { return true }
        var read: ListeningHistory
        if files.count == 1, let only = reads[0] {
            read = only
        } else {
            let events = readable.flatMap { file, history in
                (history?.events ?? []).map { event in
                    var event = event
                    event.trackID = file.ids.load(event.trackID)
                    return event
                }
            }.sorted { $0.date < $1.date }
            // Uncut: each account keeps its own 20 000 as its file is
            // written (saveNow), however many the others have.
            read = ListeningHistory(events: events, cap: .max)
        }
        let during = history.events
        for event in during { read.append(event) }
        self.files = readable.map(\.0)
        history = read
        if !during.isEmpty { scheduleSave() }
        return true
    }

    /// The account put away: what is not yet written goes to its own file
    /// first. The file stays, also at a sign-out: signing in again finds the
    /// radio's learning where it was.
    func close() {
        if saveTask != nil { saveNow() }
        generation += 1
        files = []
        history = ListeningHistory()
    }

    func record(_ event: PlayEvent) {
        history.append(event)
        scheduleSave()
    }

    /// A thumb taken back: the track's newest event goes, if it is that
    /// thumb. A thumbs down left in keeps the song off every station for
    /// half a year (TasteData.thumbsDownDays), whatever the button shows.
    /// By the track's song too: one given before the server's new ids.
    func removeLatest(_ outcome: PlayOutcome, of track: Track) {
        guard history.removeLatest(outcome, of: track) else { return }
        scheduleSave()
    }

    /// A play recorded early, replaced by the whole play
    /// (ListeningHistory.remove).
    func remove(_ event: PlayEvent) {
        guard history.remove(event) else { return }
        scheduleSave()
    }

    func clear() {
        saveTask?.cancel()
        saveTask = nil
        history = ListeningHistory(cap: files.contains { $0.ids.tag != nil } ? .max : ListeningHistory.limit)
        saveNow()
    }

    /// Two seconds after the last play, so a burst of skips is one write.
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// A save waiting, written now rather than two seconds on: the app goes
    /// to the background or quits (AccountStores.flush), and a burst of
    /// skips just before would otherwise never reach the file.
    func saveIfPending() {
        if saveTask != nil { saveNow() }
    }

    private func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        guard !files.isEmpty else { return }
        let snapshot = history
        let files = self.files
        writer.async {
            // Each account's own (all of it with one account on), cut to
            // its own newest 20 000 here.
            for file in files {
                try? ListeningHistory(events: file.ids.own(snapshot.events, id: \.trackID)).save(to: file.url)
            }
        }
    }

    /// Waits for the writes under way: a file moved or read after this is
    /// the one last written (the migration, AccountCheck).
    func flush() {
        writer.sync {}
    }
}
