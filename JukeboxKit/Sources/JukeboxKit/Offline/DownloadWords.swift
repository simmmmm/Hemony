// What a server says when it answers a download with words instead of a
// song: HTTP 200 with JSON, XML or a page. A Subsonic server's error comes
// so, whatever went wrong (docs/SERVERS.md, "Downloads, measured"), and
// only one of them is about the song: taken as "no such song" each time, a
// changed password or downloads turned off emptied the whole queue for good.

import Foundation

public enum DownloadWords: Sendable, Equatable {
    /// The song itself cannot come: not asked again.
    case gone
    /// This user may not download, as a 403 says.
    case notAllowed
    /// Anything else, a page of a login proxy or a hotspot too: it passes.
    case passing

    /// No page of words is this large: past it the file is something else
    /// sent as text, and asked again every hour it would be fetched whole
    /// each time.
    static let limit = 1_048_576

    /// The words in the file a download came as.
    public static func read(contentsOf file: URL) -> DownloadWords {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return .passing }
        defer { try? handle.close() }
        return read((try? handle.read(upToCount: limit + 1)) ?? Data())
    }

    static func read(_ data: Data) -> DownloadWords {
        guard data.count <= limit else { return .gone }
        switch code(in: data) {
        case 70: return .gone
        case 50: return .notAllowed
        default: return .passing
        }
    }

    /// The Subsonic error's code, in either form; nil for other words.
    private static func code(in data: Data) -> Int? {
        if let body = try? SubsonicConnection.decode(data) { return body.error?.code }
        guard SubsonicConnection.isXMLAnswer(data) else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        guard let found = text.range(of: #"<error\s[^>]*?code=["'][0-9]+"#, options: .regularExpression) else { return nil }
        return Int(String(text[found].reversed().prefix { $0.isNumber }.reversed()))
    }
}
