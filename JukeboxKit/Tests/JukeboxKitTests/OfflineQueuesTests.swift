// The queues' rules offline (OfflineQueues.swift): a failed download's
// wait, the order of what is still to fetch, and the player's next song.

import Foundation
import Testing
@testable import JukeboxKit

@Suite("Offline: the queues")
struct OfflineQueuesTests {
    @Test("A failure on the way waits longer each time, up to an hour; what was chosen goes before the keep's plan")
    func downloads() {
        #expect((1...8).map { OfflineQueue.wait(afterFailures: $0) } == [60, 120, 240, 480, 960, 1920, 3600, 3600])
        #expect(OfflineQueue.wait(afterFailures: 40) == 3600)
        // (id, chosen): the keep's in its plan's order, unranked last.
        let items = [("k1", false), ("c1", true), ("k2", false), ("k3", false), ("c2", true)]
        let rank = ["k2": 0, "k1": 1]
        let order = OfflineQueue.ordered(items, isChosen: { $0.1 }, rank: { rank[$0.0] }).map { $0.0 }
        #expect(order == ["c1", "c2", "k2", "k1", "k3"])
    }

    @Test("Offline, the next song on the device, once round at most")
    func walk() {
        let here: Set<Int> = [1, 3]
        #expect(QueueWalk.next(after: 1, count: 5, wrapping: false) { here.contains($0) } == 3)
        #expect(QueueWalk.next(after: 3, count: 5, wrapping: false) { here.contains($0) } == nil)
        #expect(QueueWalk.next(after: 3, count: 5, wrapping: true) { here.contains($0) } == 1)
        #expect(QueueWalk.next(after: 0, count: 5, wrapping: true) { _ in false } == nil)
        #expect(QueueWalk.next(after: 4, count: 5, wrapping: true) { _ in true } == 0)
        #expect(QueueWalk.next(after: 0, count: 0, wrapping: true) { _ in true } == nil)
    }
}
