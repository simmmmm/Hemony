// A library is read in pages, and a dropped connection or a proxy's bad
// gateway on one of them threw away all the pages before it. A page after
// the first is therefore asked again, twice, a little later each time. The
// first is not: a server that is off should say so at once.

import Foundation

enum PageRetry {
    static let waits: [Duration] = [.seconds(1), .seconds(3)]

    static func run<T: Sendable>(waits: [Duration] = waits, _ page: () async throws -> T) async throws -> T {
        for wait in waits {
            do {
                return try await page()
            } catch where mayPass(error) {
                try await Task.sleep(for: wait)
            }
        }
        return try await page()
    }

    /// The connection or a gateway, not the server's own answer. Not a
    /// timeout either: a page is given two minutes, and three times that is
    /// too long to wait.
    static func mayPass(_ error: any Error) -> Bool {
        switch error {
        case let JellyfinError.transport(message), let MusicServerError.transport(message):
            ConnectionProblem(message: message) != .timedOut
        case let JellyfinError.server(status, _): (502...504).contains(status)
        default: false
        }
    }
}
