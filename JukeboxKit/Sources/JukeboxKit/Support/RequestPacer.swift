// The time between two requests to one host, whoever asks: the radio's
// graph and its sounds are looked up side by side, by a client each.

import Foundation

public actor RequestPacer {
    /// labs.api.listenbrainz.org's, for the whole app.
    public static let labs = RequestPacer()

    private var next: ContinuousClock.Instant?

    public init() {}

    /// Returns when it is the caller's turn; the one after waits `interval`
    /// more. The turn is taken before the wait, so two callers never share
    /// one.
    func wait(_ interval: Duration) async throws {
        let clock = ContinuousClock()
        let slot = max(clock.now, next ?? clock.now)
        next = slot.advanced(by: interval)
        if slot > clock.now { try await clock.sleep(until: slot, tolerance: nil) }
        try Task.checkCancellation()
    }
}
