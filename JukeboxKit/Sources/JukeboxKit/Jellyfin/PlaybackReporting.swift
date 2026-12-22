// Jellyfin's (and Emby's) Playback Reporting plugin: every play of every
// client, kept on the server, so On Your Hemony is the listener's year and not
// one device's. The app's settings and the website mention the plugin.
//
// Measured on Jellyfin 12.4 with the plugin 19.0.0.0 (18 November 2026):
// - its one table is PlaybackActivity (DateCreated, UserId, ItemId,
//   ItemType, ItemName, PlaybackMethod, ClientName, DeviceName,
//   PlayDuration in seconds); POST /user_usage_stats/submit_custom_query
//   runs a SELECT on it and answers {"colums": [...], "results": [[text]]};
// - a play of 15 s was kept (PlayDuration "15"), one of 2 s was not;
// - an administrator gets 200, a user who is not one 403, a server without
//   the plugin 404 (the same on Emby 4.10 without it);
// - `SELECT *` fails ("Error processing request.") on a row with no
//   PlaybackMethod: the columns are named.
//
// An administrator reads the whole household's plays, so every query is
// of the signed-in user's id only.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// One play the server kept.
public struct ServerPlay: Sendable, Hashable {
    public var date: Date
    public var itemID: ItemID
    public var seconds: TimeInterval

    public init(date: Date, itemID: ItemID, seconds: TimeInterval) {
        self.date = date
        self.itemID = itemID
        self.seconds = seconds
    }
}

struct PlaybackReportingQuery: Encodable, Sendable {
    var CustomQueryString: String
    var ReplaceUserId = false
}

struct PlaybackReportingAnswer: Decodable, Sendable {
    var colums: [String]?
    var results: [[String?]]?
}

extension JellyfinClient {
    /// The signed-in user's id as it may stand in the SQL: Jellyfin's are
    /// 32 hex digits, Emby's hex too; anything else is refused, never quoted.
    func reportingUser() throws -> String {
        let user = try requireUser()
        guard !user.isEmpty, user.allSatisfy({ $0.isHexDigit || $0 == "-" }) else {
            throw JellyfinError.decoding("a user id that is not hex")
        }
        return user
    }

    func reportingQuery(_ sql: String) async throws -> PlaybackReportingAnswer {
        let response = try await send("POST", "/user_usage_stats/submit_custom_query",
                                      json: PlaybackReportingQuery(CustomQueryString: sql), timeout: 20)
        return try decode(PlaybackReportingAnswer.self, from: response)
    }

    /// Whether the plugin answers this user: a count of their plays, the
    /// cheapest question that needs both the plugin and the right to ask.
    func playbackReportingAnswers() async throws {
        let user = try reportingUser()
        let answer = try await reportingQuery("SELECT COUNT(1) FROM PlaybackActivity WHERE UserId = '\(user)'")
        guard answer.results != nil else { throw JellyfinError.decoding("not Playback Reporting's answer") }
    }

    /// The user's plays of songs from `interval`'s start to its end, oldest
    /// first. Its bounds are written in the server's local time, as the
    /// dates are read (`reportingOffset`);
    /// YourYear.make places each play in the listener's own day.
    public func playbackReportingPlays(in interval: DateInterval) async throws -> [ServerPlay] {
        let user = try reportingUser()
        let offset = await reportingOffset()
        let sql = """
            SELECT DateCreated, ItemId, PlayDuration FROM PlaybackActivity \
            WHERE UserId = '\(user)' AND ItemType = 'Audio' \
            AND DateCreated >= '\(Self.reportingText(interval.start, offset: offset))' \
            AND DateCreated < '\(Self.reportingText(interval.end, offset: offset))' \
            ORDER BY DateCreated
            """
        let answer = try await reportingQuery(sql)
        return (answer.results ?? []).compactMap { row in
            guard row.count >= 3, let text = row[0], let id = row[1], !id.isEmpty,
                  let date = Self.reportingDate(text, offset: offset) else { return nil }
            return ServerPlay(date: date, itemID: id, seconds: Plausible.songSeconds(TimeInterval(row[2] ?? "")) ?? 0)
        }
    }

    /// How far the server's clock is ahead of UTC, asked of the plugin's
    /// own database: it writes the server's local time (`date:
    /// DateTime.Now` in its EventMonitorEntryPoint, read 30 November 2026),
    /// so on a server outside UTC every play was off by its offset, and one
    /// near midnight on the next or the last day. 0 when the answer does
    /// not come or does not read, as before.
    /// ponytail: today's offset for every play, so across a change of
    /// summer time a play is an hour off; the server's zone rules, if one
    /// near midnight on such a day matters.
    func reportingOffset() async -> TimeInterval {
        guard let answer = try? await reportingQuery("SELECT datetime('now', 'localtime'), datetime('now')"),
              let row = answer.results?.first, row.count >= 2,
              let local = row[0], let utc = row[1] else { return 0 }
        return Self.reportingOffset(local: local, utc: utc) ?? 0
    }

    /// The two clocks' difference, to the quarter hour every zone keeps.
    static func reportingOffset(local: String, utc: String) -> TimeInterval? {
        guard let local = reportingDate(local), let utc = reportingDate(utc) else { return nil }
        return (local.timeIntervalSince(utc) / 900).rounded() * 900
    }

    /// "2026-11-18 19:12:12.4449127", the server's time `offset` ahead of UTC.
    /// By JellyfinDate: a year is thousands of plays, and a DateFormatter
    /// made for each is slow. Nil without a time of day to the second,
    /// which JellyfinDate would take for the start of it.
    static func reportingDate(_ text: String, offset: TimeInterval = 0) -> Date? {
        guard text.utf8.count >= 19 else { return nil }
        return JellyfinDate.parse(String(text.prefix(19)))?.addingTimeInterval(-offset)
    }

    /// A moment as the server writes it, to the second: compared as text
    /// in the SQL, which orders as the dates do.
    static func reportingText(_ date: Date, offset: TimeInterval = 0) -> String {
        reportingFormatter().string(from: date.addingTimeInterval(offset))
    }

    private static func reportingFormatter() -> DateFormatter {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "UTC")
        parser.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return parser
    }
}
