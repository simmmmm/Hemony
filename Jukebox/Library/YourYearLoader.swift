// On Your Hemony's plays (first Your Year), from the first source that is
// really there (JukeboxKit's YourYear): Jellyfin's or Emby's Playback
// Reporting where it answers this user (`ServerCapability.playbackReporting`),
// every device; otherwise this device's own history, and the page says so.
// Plex's history (viewedAt) is not used, and not tried: the test Plex is
// unclaimed and offline. One file for every client (Package.swift's
// `shared`), with the page's words; each draws the page its own way.

import Foundation
import JukeboxKit

enum YourYearLoader {
    /// The page's name, everywhere it is offered.
    static var title: String { String(localized: "On Your Hemony") }

    /// The page opens on the week, then month and year, in that order.
    static let firstPeriod = YourYear.Period.week

    static func name(_ period: YourYear.Period) -> String {
        switch period {
        case .week: String(localized: "This Week")
        case .month: String(localized: "This Month")
        case .year: String(localized: "This Year")
        }
    }

    /// The period holding `now`. Each is the calendar's own, as its name
    /// says: no year just over in January (the page has This Week and This
    /// Month for the first days).
    static func load(period: YourYear.Period, now: Date = Date(), server: (any MusicServer)?,
                     history: ListeningHistory, library: LibraryStore) async -> YourYear {
        let interval = period.interval(containing: now)
        if let server, server.accountIDs.count > 1 {
            return await loadSeveral(period: period, now: now, interval: interval, server: server,
                                     history: history, library: library)
        }
        if let jellyfin = server as? JellyfinServer, jellyfin.capabilities.contains(.playbackReporting),
           let plays = try? await jellyfin.client.playbackReportingPlays(in: interval) {
            return YourYear.make(period: period, now: now, source: .server,
                                 plays: plays.map { YearPlay(trackID: $0.itemID, date: $0.date, seconds: $0.seconds) },
                                 track: { library.track(id: $0) }, snapshot: library.snapshot)
        }
        // With the snapshot: a play whose id the server changed since is its
        // song's, by key, and a song gone still counts for its artist.
        return YourYear.make(period: period, now: now, source: .thisDevice, plays: YourYear.plays(from: history),
                             track: { library.track(id: $0) }, snapshot: library.snapshot)
    }

    /// Several accounts on (docs/MULTI-SERVER.md section 6): each one's
    /// Playback Reporting where it answers, added up, with this device's
    /// plays that none of those holds (YourYear.plays(reported:)).
    private static func loadSeveral(period: YourYear.Period, now: Date, interval: DateInterval,
                                    server: any MusicServer, history: ListeningHistory,
                                    library: LibraryStore) async -> YourYear {
        var reported: [YearPlay] = []
        var sources: [YourYear.AccountSource] = []
        for (member, ids) in server.accountIDs {
            var answered = false
            if let jellyfin = member as? JellyfinServer, jellyfin.capabilities.contains(.playbackReporting),
               let plays = try? await jellyfin.client.playbackReportingPlays(in: interval) {
                reported += plays.map { YearPlay(trackID: ids.load($0.itemID), date: $0.date, seconds: $0.seconds) }
                answered = true
            }
            sources.append(.init(name: ServerWords.name(of: member.credentials), source: answered ? .server : .thisDevice))
        }
        let plays = YourYear.plays(reported: reported, history: history) { library.copyIDs(of: $0) }
        var made = YourYear.make(period: period, now: now,
                                 source: sources.allSatisfy { $0.source == .server } ? .server : .thisDevice,
                                 plays: plays, track: { library.track(id: $0) }, snapshot: library.snapshot)
        made.sources = sources
        return made
    }

    /// The head, in the serif as on a sleeve: "23 Nov – 29 Nov",
    /// "November", "2026", in the device's language.
    static func heading(_ made: YourYear, calendar: Calendar = .current) -> String {
        func format(_ template: String, _ date: Date) -> String {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter.string(from: date)
        }
        let start = made.interval.start
        switch made.period {
        case .week:
            let last = calendar.date(byAdding: .day, value: 6, to: start) ?? start
            return "\(format("dMMM", start)) – \(format("dMMM", last))"
        case .month:
            return format("LLLL", start)
        case .year:
            return String(calendar.component(.year, from: start))
        }
    }

    /// Under the head: the minutes and the plays.
    static func facts(_ made: YourYear) -> String {
        let minutes = made.minutes == 1 ? String(localized: "1 minute") : String(localized: "\(made.minutes.formatted()) minutes")
        return "\(minutes) · \(plays(made.plays))"
    }

    static func source(_ made: YourYear) -> String {
        // "Jellyfin: every device. Navidrome: this device."
        if !made.sources.isEmpty {
            return made.sources.map { account in
                account.source == .server ? String(localized: "\(account.name): every device.")
                    : String(localized: "\(account.name): this device.")
            }.joined(separator: " ")
        }
        return switch made.source {
        case .server: String(localized: "Every device, from Playback Reporting on your server.")
        case .thisDevice: String(localized: "This device only. Playback Reporting on a Jellyfin or Emby server counts every device.")
        }
    }

    /// Under the spread's bars, one a bar: the weekdays' letters from the
    /// calendar's first, every seventh day of a month ("1", "8", "15", "22",
    /// "29"; a label under each of 31 bars would not fit a phone), the
    /// months' letters.
    static func spreadLabels(_ made: YourYear, calendar: Calendar = .current) -> [String] {
        switch made.period {
        case .week:
            let letters = calendar.veryShortStandaloneWeekdaySymbols
            guard letters.count == 7 else { return Array(repeating: "", count: made.spread.count) }
            return (0..<made.spread.count).map { letters[(calendar.firstWeekday - 1 + $0) % 7] }
        case .month:
            return (0..<made.spread.count).map { $0 % 7 == 0 ? String($0 + 1) : "" }
        case .year:
            let letters = calendar.veryShortStandaloneMonthSymbols
            return (0..<made.spread.count).map { letters.indices.contains($0) ? letters[$0] : "" }
        }
    }

    /// Each bar's day or month in full, for VoiceOver and Orca: "Monday",
    /// "8 November", "March".
    static func spreadNames(_ made: YourYear, calendar: Calendar = .current) -> [String] {
        let bars = 0..<made.spread.count
        switch made.period {
        case .week:
            let days = calendar.standaloneWeekdaySymbols
            guard days.count == 7 else { return bars.map { String($0 + 1) } }
            return bars.map { days[(calendar.firstWeekday - 1 + $0) % 7] }
        case .month:
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.setLocalizedDateFormatFromTemplate("dMMMM")
            return bars.map { day in
                calendar.date(byAdding: .day, value: day, to: made.interval.start).map { formatter.string(from: $0) } ?? String(day + 1)
            }
        case .year:
            let months = calendar.standaloneMonthSymbols
            return bars.map { months.indices.contains($0) ? months[$0] : String($0 + 1) }
        }
    }

    /// A bar's length in words: "1 minute", "12 minutes".
    static func minutes(_ count: Int) -> String {
        count == 1 ? String(localized: "1 minute") : String(localized: "\(count.formatted()) minutes")
    }

    /// The bars' name for VoiceOver and Orca.
    static func spreadName(_ made: YourYear) -> String {
        made.period == .year ? String(localized: "Minutes by month") : String(localized: "Minutes by day")
    }

    static func plays(_ entry: YourYear.Entry) -> String { plays(entry.plays) }

    /// "1 play", "12 plays".
    static func plays(_ count: Int) -> String {
        count == 1 ? String(localized: "1 play") : String(localized: "\(count.formatted()) plays")
    }
}
