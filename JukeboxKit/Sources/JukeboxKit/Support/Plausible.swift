// Lengths and counts as a server sends them, kept to what a music library
// can hold. A Double beyond an Int's range ends the app when it is written
// as minutes, and so does a sum of counts near Int.max: a number no library
// has is read as not given, where the answers and the cache are read.

import Foundation

enum Plausible {
    /// A song's length: up to a week.
    static func songSeconds(_ seconds: Double?) -> Double? {
        seconds.flatMap { (0...604_800).contains($0) ? $0 : nil }
    }

    /// An album's or a playlist's length, which may be the whole library's.
    static func listSeconds(_ seconds: Double?) -> Double? {
        seconds.flatMap { (0...TimeInterval.longest).contains($0) ? $0 : nil }
    }

    static let mostItems = 10_000_000

    /// Plays, songs, albums, a year.
    static func count(_ count: Int?) -> Int? {
        count.flatMap { (0...mostItems).contains($0) ? $0 : nil }
    }
}

extension TimeInterval {
    /// 100 000 hours.
    static let longest: TimeInterval = 360_000_000

    /// Safe to make an Int of, in seconds or in microseconds: 0 when not a
    /// number or below 0. For what is written on a screen or in a request,
    /// as a track may come from a file kept before its length was checked.
    public var bounded: TimeInterval { isFinite ? min(max(0, self), Self.longest) : 0 }

    /// Itself when it can be a place in a song or a length as another device
    /// says it, else nil: up to eleven days, longer than any file.
    public var plausibleSeconds: TimeInterval? { (0...1_000_000).contains(self) ? self : nil }
}
