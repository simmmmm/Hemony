// The two queues' rules offline, as values the tests can reach: the
// downloads' (when a song that failed is tried again, and in what order the
// songs still to fetch go; the app's OfflineStore keeps the files, the
// timers and the session) and the player's (which song is next when only
// the songs on the device can play; the app's PlayQueue).

import Foundation

/// The songs still to fetch: when one that failed on the way is tried
/// again, and in what order they go.
public enum OfflineQueue {
    /// The wait after the `failures`th failure in a row: a minute, then two,
    /// four, eight, sixteen, and so on up to an hour, never given up. Only
    /// a lasting answer (no such file, a file it cannot send, words that say
    /// so: DownloadWords) is not asked again: a server that gave 500 for half an
    /// hour after an update, or a phone that was full, gives the song once
    /// it is better, the keep's songs too.
    public static func wait(afterFailures failures: Int) -> TimeInterval {
        min(3600, 60 * pow(2, Double(max(0, failures - 1))))
    }

    /// The order of the songs still to fetch: what the listener chose
    /// first, as it was chosen; then the keep's, by its plan (`rank`, best
    /// first), those it does not rank after them as they were.
    public static func ordered<Item>(_ items: [Item], isChosen: (Item) -> Bool,
                                     rank: (Item) -> Int? = { _ in nil }) -> [Item] {
        let kept = items.filter { !isChosen($0) }
        return items.filter(isChosen) + kept.sorted { (rank($0) ?? Int.max) < (rank($1) ?? Int.max) }
    }
}

/// The player's next entry.
public enum QueueWalk {
    /// The entry after `index` that `canPlay` (online every one; offline
    /// those on the device), going round when `wrapping` (Repeat All): at
    /// most once round, so a queue with none on the device ends rather
    /// than turns for ever. Nil when there is none.
    public static func next(after index: Int, count: Int, wrapping: Bool, canPlay: (Int) -> Bool) -> Int? {
        var at = index
        for _ in 0..<max(0, count) {
            if at + 1 < count {
                at += 1
            } else if wrapping {
                at = 0
            } else {
                return nil
            }
            if canPlay(at) { return at }
        }
        return nil
    }
}
