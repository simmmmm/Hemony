// Google Cast's own protocol (castv2), the sender's side, for the clients
// that have no Cast SDK of Google's: Linux, and the Mac (Google's sender
// SDKs are Android, iOS and Chrome only). A Chromecast listens on TLS port
// 8009; every message is a 4-byte big-endian length and a protobuf
// CastMessage, whose payload is JSON on a namespace. Hemony needs six of
// the protobuf's fields and only string payloads, so they are encoded by
// hand here rather than with a protobuf library.
//
// No I/O: CastSession takes what came and says what to send. The platform
// owns the socket (Linux/App/Cast.swift: GIO's TLS), so this file is the
// same on every client and is tested on Linux (CastProtocolTests).
//
// The receiver is the Default Media Receiver (app id CC1AD845): Google's
// own, needing no registration, which plays an http(s) address of MP3, AAC
// or FLAC it fetches itself. It is given the song after the current one
// too, in its own queue (QUEUE_LOAD, QUEUE_INSERT, QUEUE_REMOVE), so it
// plays on by itself while the sender sleeps. Without it, playback stopped
// after one song until it was started again by hand.
// The queue's messages are from Google's media protocol as documented, not
// measured on a Chromecast.
//
// A sender asleep long enough loses its connection while the receiver plays
// on. It comes back on a fresh one (`rejoin`): CONNECT and GET_STATUS, no
// LAUNCH, which would start the receiver's app again; our session is the
// Default Media Receiver's, found by its app id, and what it plays is read
// from a media GET_STATUS. Also from the docs, not measured.

import Foundation

/// One castv2 envelope with a JSON (string) payload.
public struct CastMessage: Sendable, Hashable {
    public var source: String
    public var destination: String
    public var namespace: String
    public var payload: String

    public init(source: String, destination: String, namespace: String, payload: String) {
        self.source = source
        self.destination = destination
        self.namespace = namespace
        self.payload = payload
    }
}

public enum CastFrameError: Error, Sendable, Equatable {
    /// A frame longer than a receiver ever sends (64 KiB is Cast's own limit).
    case tooLong(Int)
    case malformed
}

public enum CastFrame {
    /// Cast's limit on a message: more is not a receiver talking.
    static let maximumLength = 64 * 1024

    /// 4-byte big-endian length, then the protobuf CastMessage:
    /// protocol_version (1, varint, CASTV2_1_0 = 0), source_id (2),
    /// destination_id (3), namespace (4), payload_type (5, STRING = 0),
    /// payload_utf8 (6).
    public static func encode(_ message: CastMessage) -> Data {
        var body = Data()
        body.append(contentsOf: [0x08, 0x00])
        appendString(2, message.source, to: &body)
        appendString(3, message.destination, to: &body)
        appendString(4, message.namespace, to: &body)
        body.append(contentsOf: [0x28, 0x00])
        appendString(6, message.payload, to: &body)
        let length = UInt32(body.count)
        var frame = Data([UInt8(length >> 24), UInt8(length >> 16 & 0xFF), UInt8(length >> 8 & 0xFF),
                          UInt8(length & 0xFF)])
        frame.append(body)
        return frame
    }

    /// Every whole frame off the front of `buffer`; a partial one is left
    /// there for the next bytes. Unknown fields are skipped, and a frame
    /// with a binary payload (field 7, used by device authentication) is
    /// dropped: Hemony sends and reads only JSON.
    public static func take(from buffer: inout Data) throws -> [CastMessage] {
        var messages: [CastMessage] = []
        while buffer.count >= 4 {
            let start = buffer.startIndex
            let length = Int(buffer[start]) << 24 | Int(buffer[start + 1]) << 16
                | Int(buffer[start + 2]) << 8 | Int(buffer[start + 3])
            guard length <= maximumLength else { throw CastFrameError.tooLong(length) }
            guard buffer.count >= 4 + length else { break }
            let body = Data(buffer[(start + 4)..<(start + 4 + length)])
            buffer = Data(buffer[(start + 4 + length)...])
            if let message = try decode(body) { messages.append(message) }
        }
        return messages
    }

    static func decode(_ body: Data) throws -> CastMessage? {
        let bytes = [UInt8](body)
        var at = 0
        var strings: [Int: String] = [:]
        func varint() throws -> UInt64 {
            var value: UInt64 = 0
            var shift: UInt64 = 0
            while true {
                guard at < bytes.count, shift < 64 else { throw CastFrameError.malformed }
                let byte = bytes[at]
                at += 1
                value |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return value }
                shift += 7
            }
        }
        while at < bytes.count {
            let key = try varint()
            let field = Int(key >> 3)
            switch key & 7 {
            case 0:
                _ = try varint()
            case 2:
                // Compared with what is left, never added to `at`: a length
                // near UInt64's top would overflow.
                guard let count = Int(exactly: try varint()), count <= bytes.count - at else {
                    throw CastFrameError.malformed
                }
                if field != 7 {
                    guard let text = String(bytes: bytes[at..<(at + count)], encoding: .utf8) else {
                        throw CastFrameError.malformed
                    }
                    strings[field] = text
                }
                at += count
            case 1:
                guard bytes.count - at >= 8 else { throw CastFrameError.malformed }
                at += 8
            case 5:
                guard bytes.count - at >= 4 else { throw CastFrameError.malformed }
                at += 4
            default:
                throw CastFrameError.malformed
            }
        }
        guard let payload = strings[6] else { return nil }
        return CastMessage(source: strings[2] ?? "", destination: strings[3] ?? "",
                           namespace: strings[4] ?? "", payload: payload)
    }

    private static func appendString(_ field: UInt8, _ text: String, to data: inout Data) {
        data.append(field << 3 | 2)
        var count = UInt64(text.utf8.count)
        while count >= 0x80 {
            data.append(UInt8(count & 0x7F) | 0x80)
            count >>= 7
        }
        data.append(UInt8(count))
        data.append(contentsOf: Array(text.utf8))
    }
}

/// What to play: an address the receiver fetches itself, token included.
public struct CastMedia: Sendable, Hashable {
    public var url: URL
    public var contentType: String
    public var title: String
    public var artist: String?
    public var album: String?
    public var artworkURL: URL?
    public var duration: TimeInterval?

    public init(url: URL, contentType: String, title: String, artist: String? = nil, album: String? = nil,
                artworkURL: URL? = nil, duration: TimeInterval? = nil) {
        self.url = url
        self.contentType = contentType
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkURL = artworkURL
        self.duration = duration
    }
}

/// The receiver's MEDIA_STATUS, the part a player needs.
public struct CastMediaStatus: Sendable, Hashable {
    public enum State: String, Sendable {
        case idle = "IDLE"
        case playing = "PLAYING"
        case paused = "PAUSED"
        case buffering = "BUFFERING"
    }

    public var state: State
    /// With `idle`: FINISHED (it played to the end), CANCELLED,
    /// INTERRUPTED (another load), ERROR.
    public var idleReason: String?
    public var currentTime: TimeInterval
    public var mediaSessionID: Int?
    public var duration: TimeInterval?
    /// The address it plays (its media's contentId), also once it moved on
    /// to the queued song by itself.
    public var contentID: String?
    /// Its queue's current item, and the one it is loading next (between
    /// two songs: an IDLE then is no end).
    public var itemID: Int?
    public var loadingItemID: Int?
    /// When the receiver said it. A receiver tells its place only when
    /// something changes, so a sender counts the time on from here.
    public var heardAt = Date()

    /// Where it is at `now`: `currentTime` and the time since, while it
    /// plays; never past the song's end.
    public func position(at now: Date = Date()) -> TimeInterval {
        guard state == .playing else { return currentTime }
        let counted = currentTime + max(0, now.timeIntervalSince(heardAt))
        return duration.map { min(counted, $0) } ?? counted
    }
}

/// One sender's conversation with a receiver, without I/O: the platform
/// reads and writes the bytes, sending what each call returns, in order.
public struct CastSession: Sendable {
    public static let defaultMediaReceiver = "CC1AD845"
    static let connection = "urn:x-cast:com.google.cast.tp.connection"
    static let heartbeat = "urn:x-cast:com.google.cast.tp.heartbeat"
    static let receiver = "urn:x-cast:com.google.cast.receiver"
    static let mediaNamespace = "urn:x-cast:com.google.cast.media"

    public private(set) var media: CastMediaStatus?
    public private(set) var volume: Double?
    public private(set) var isClosed = false
    public private(set) var loadError: String?
    /// A LOAD went and the receiver has said nothing of it yet: `media`
    /// is nil meanwhile, rather than the song before's.
    public private(set) var isLoading = false
    /// When the last LOAD was asked for (`loadIsOverdue`).
    public private(set) var loadStartedAt: Date?
    /// How long a LOAD may go unanswered: a receiver that never answers
    /// (or a LAUNCH that never brings the app up) is a song that failed,
    /// not one buffering for ever.
    public static let loadPatience: TimeInterval = 30

    let senderID: String
    /// The Default Media Receiver's session, once RECEIVER_STATUS named it.
    var transportID: String?
    /// The Default Media Receiver's session id, for the receiver's STOP.
    var appSessionID: String?
    var requestID = 0
    /// A LOAD asked for before the receiver's app was up.
    var waitingLoad: [String: any Sendable]?
    /// The last LOAD's request: only an error answering it is a failed load.
    var loadRequestID: Int?
    /// The media session before the last LOAD: what it still says is of
    /// the song before.
    var staleMediaSessionID: Int?
    /// PLAY, PAUSE, SEEK or STOP asked for while a LOAD was unanswered,
    /// with no media session to send them to: sent once the LOAD is
    /// answered, or Next then Pause within a second left the TV playing.
    var waitingCommands: [[String: any Sendable]] = []
    /// The song after, asked for while a LOAD was unanswered: given once
    /// it is (an inner nil clears what follows).
    var waitingNext: CastMedia??
    /// The receiver's queue, its item ids in order, and each one's address
    /// where a status said it.
    var queueItemIDs: [Int] = []
    var itemContent: [Int: String] = [:]
    /// Back on a fresh connection: the app must be there already, and the
    /// media session is asked for.
    var rejoining = false
    /// The media GET_STATUS of a rejoin.
    var mediaQuery: Int?
    /// Back on a fresh connection, the receiver had no media: it played all
    /// it was given (or was stopped there). Until the next LOAD.
    public private(set) var playedOut = false

    /// The receiver's app is ours to talk to.
    public var isConnected: Bool { transportID != nil }

    public init(senderID: String = "sender-jukebox") {
        self.senderID = senderID
    }

    /// CONNECT to receiver-0, then LAUNCH the Default Media Receiver.
    public mutating func start() -> [CastMessage] {
        [message(to: "receiver-0", Self.connection, ["type": "CONNECT"]),
                request(to: "receiver-0", Self.receiver, ["type": "LAUNCH", "appId": Self.defaultMediaReceiver])]
    }

    /// Back on a fresh connection, all else kept (the queue's items, their
    /// addresses, the media): CONNECT to receiver-0 and ask its status; the
    /// Default Media Receiver's transport, if it still runs, is connected
    /// to and asked what it plays. Without it, `isClosed`.
    public mutating func rejoin() -> [CastMessage] {
        transportID = nil
        isClosed = false
        rejoining = true
        return [message(to: "receiver-0", Self.connection, ["type": "CONNECT"]),
                request(to: "receiver-0", Self.receiver, ["type": "GET_STATUS"])]
    }

    public mutating func receive(_ incoming: CastMessage) -> [CastMessage] {
        guard let data = incoming.payload.data(using: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = json["type"] as? String else { return [] }
        switch type {
        case "PING":
            return [message(to: incoming.source, Self.heartbeat, ["type": "PONG"])]
        case "CLOSE":
            // The receiver's app closed our virtual connection (another
            // sender cast, or the TV was switched to something else).
            if incoming.source == transportID || incoming.source == "receiver-0" { isClosed = true }
            return []
        case "RECEIVER_STATUS":
            return receiverStatus(json["status"] as? [String: Any] ?? [:])
        case "MEDIA_STATUS":
            return mediaStatus(json["status"] as? [[String: Any]] ?? [], answering: json["requestId"] as? Int)
        case "LOAD_FAILED", "LOAD_CANCELLED", "INVALID_REQUEST":
            // Only an answer to the last LOAD. A LOAD replaced by a newer one
            // is answered LOAD_CANCELLED (Google's docs: "a second load
            // request was received"), and a PAUSE or SEEK with the media
            // session before an INVALID_REQUEST: read as this load's failure,
            // either skipped the song just loaded. Derived from the docs, not
            // measured on a Chromecast.
            guard let id = json["requestId"] as? Int, id == loadRequestID else { return [] }
            loadError = (json["reason"] as? String) ?? type
            isLoading = false
            waitingCommands = []
            return []
        default:
            return []
        }
    }

    /// `media` from `position`, and `next` queued after it: the receiver
    /// goes on to that one by itself (QUEUE_LOAD).
    public mutating func load(_ media: CastMedia, next: CastMedia? = nil, at position: TimeInterval,
                              autoplay: Bool) -> [CastMessage] {
        let start = max(0, position)
        var body: [String: any Sendable] = ["type": "LOAD", "media": Self.info(media), "autoplay": autoplay,
                                            "currentTime": start]
        if let next {
            body = ["type": "QUEUE_LOAD", "startIndex": 0, "repeatMode": "REPEAT_OFF", "currentTime": start,
                    "items": [["media": Self.info(media), "autoplay": autoplay, "startTime": start],
                              ["media": Self.info(next), "autoplay": true]] as [[String: any Sendable]]]
        }
        queueItemIDs = []
        itemContent = [:]
        waitingNext = nil
        playedOut = false
        loadError = nil
        // The song before's status is not this one's: its FINISHED or ERROR,
        // read after the new LOAD, ended or failed the song just loaded.
        staleMediaSessionID = self.media?.mediaSessionID ?? staleMediaSessionID
        self.media = nil
        isLoading = true
        loadStartedAt = Date()
        waitingCommands = []
        guard let transportID else {
            waitingLoad = body
            loadRequestID = nil
            return []
        }
        let message = request(to: transportID, Self.mediaNamespace, body)
        loadRequestID = requestID
        return [message]
    }

    /// What follows the song playing becomes `media` (nil: nothing), in the
    /// receiver's queue: the items after the current one removed, `media`
    /// added at the end. Kept while a LOAD is unanswered.
    public mutating func setNext(_ media: CastMedia?) -> [CastMessage] {
        if isLoading {
            waitingNext = .some(media)
            return []
        }
        guard let transportID, let session = self.media?.mediaSessionID else { return [] }
        var out: [CastMessage] = []
        if let current = self.media?.itemID, let at = queueItemIDs.firstIndex(of: current),
           at + 1 < queueItemIDs.count {
            let after = Array(queueItemIDs[(at + 1)...])
            queueItemIDs.removeLast(after.count)
            out.append(request(to: transportID, Self.mediaNamespace,
                               ["type": "QUEUE_REMOVE", "mediaSessionId": session, "itemIds": after]))
        }
        if let media {
            out.append(request(to: transportID, Self.mediaNamespace,
                               ["type": "QUEUE_INSERT", "mediaSessionId": session,
                                "items": [["media": Self.info(media), "autoplay": true]] as [[String: any Sendable]]]))
        }
        return out
    }

    /// A LOAD unanswered for longer than `loadPatience`.
    public func loadIsOverdue(now: Date = Date()) -> Bool {
        guard isLoading, let loadStartedAt else { return false }
        return now.timeIntervalSince(loadStartedAt) > Self.loadPatience
    }

    public mutating func play() -> [CastMessage] { mediaCommand(["type": "PLAY"]) }
    public mutating func pause() -> [CastMessage] { mediaCommand(["type": "PAUSE"]) }
    /// The media's STOP, and the receiver's, which closes the app: a media
    /// STOP waits while a LOAD is unanswered, and goes nowhere without a
    /// media session, and the speaker played on.
    public mutating func stop() -> [CastMessage] {
        var out = mediaCommand(["type": "STOP"])
        if let appSessionID { out.append(request(to: "receiver-0", Self.receiver, ["type": "STOP", "sessionId": appSessionID])) }
        return out
    }

    public mutating func seek(to position: TimeInterval) -> [CastMessage] {
        mediaCommand(["type": "SEEK", "currentTime": max(0, position)])
    }

    /// The receiver's own volume, 0...1: the TV's or the speaker's.
    public mutating func setVolume(_ level: Double) -> [CastMessage] {
        [request(to: "receiver-0", Self.receiver,
                 ["type": "SET_VOLUME", "volume": ["level": min(1, max(0, level))]])]
    }

    /// Every 5 s: a receiver closes a connection that has been quiet for 10.
    public func ping() -> CastMessage {
        message(to: "receiver-0", Self.heartbeat, ["type": "PING"])
    }

    // MARK: Inside

    /// The MediaInformation of a LOAD or a queue item.
    private static func info(_ media: CastMedia) -> [String: any Sendable] {
        var metadata: [String: any Sendable] = ["metadataType": 3, "title": media.title]
        if let artist = media.artist { metadata["artist"] = artist }
        if let album = media.album { metadata["albumName"] = album }
        if let artwork = media.artworkURL { metadata["images"] = [["url": artwork.absoluteString]] }
        var item: [String: any Sendable] = ["contentId": media.url.absoluteString,
                                            "contentType": media.contentType,
                                            "streamType": "BUFFERED", "metadata": metadata]
        if let duration = media.duration, duration > 0 { item["duration"] = duration }
        return item
    }

    private mutating func receiverStatus(_ status: [String: Any]) -> [CastMessage] {
        if let level = (status["volume"] as? [String: Any])?["level"] as? Double { volume = level }
        let apps = status["applications"] as? [[String: Any]] ?? []
        let ours = apps.first { $0["appId"] as? String == Self.defaultMediaReceiver }
        guard let transport = ours?["transportId"] as? String else {
            // The app we launched is gone (the TV went to something else).
            if transportID != nil || rejoining { isClosed = true }
            return []
        }
        if let id = ours?["sessionId"] as? String { appSessionID = id }
        guard transport != transportID else { return [] }
        transportID = transport
        var out = [message(to: transport, Self.connection, ["type": "CONNECT"])]
        if rejoining {
            rejoining = false
            out.append(request(to: transport, Self.mediaNamespace, ["type": "GET_STATUS"]))
            mediaQuery = requestID
        }
        if let waiting = waitingLoad {
            waitingLoad = nil
            out.append(request(to: transport, Self.mediaNamespace, waiting))
            loadRequestID = requestID
        }
        return out
    }

    private mutating func mediaStatus(_ statuses: [[String: Any]], answering answer: Int?) -> [CastMessage] {
        // An empty list: no media session (after STOP, or before any LOAD).
        guard let status = statuses.first else {
            media = nil
            if answer != nil, answer == mediaQuery { playedOut = true }
            return []
        }
        let state = (status["playerState"] as? String).flatMap(CastMediaStatus.State.init) ?? .idle
        // While a LOAD is unanswered, the media session before's end (IDLE:
        // FINISHED, ERROR) is the song before's. Anything else is taken: a
        // receiver that keeps the session's id and names no request would
        // otherwise never be heard again.
        let answersLoad = answer != nil && answer == loadRequestID
        if isLoading, !answersLoad, state == .idle, let session = status["mediaSessionId"] as? Int,
           session == staleMediaSessionID { return [] }
        let wasLoading = isLoading
        isLoading = false
        // The queue, where the status says it (after a QUEUE_LOAD, an
        // INSERT or a REMOVE), each item's address where it is given.
        if let items = status["items"] as? [[String: Any]] {
            queueItemIDs = items.compactMap { $0["itemId"] as? Int }
            for item in items {
                if let id = item["itemId"] as? Int,
                   let content = (item["media"] as? [String: Any])?["contentId"] as? String { itemContent[id] = content }
            }
        }
        let info = status["media"] as? [String: Any]
        let itemID = status["currentItemId"] as? Int ?? media?.itemID
        // The media is in a status only when it changed: an item seen
        // before keeps its address.
        var content = info?["contentId"] as? String
        if content == nil, let itemID { content = itemContent[itemID] }
        if content == nil, itemID == media?.itemID { content = media?.contentID }
        if let itemID, let content { itemContent[itemID] = content }
        let sameItem = itemID == media?.itemID
        media = CastMediaStatus(state: state, idleReason: status["idleReason"] as? String,
                                currentTime: (status["currentTime"] as? Double)?.plausibleSeconds ?? (sameItem ? media?.currentTime : nil) ?? 0,
                                mediaSessionID: status["mediaSessionId"] as? Int ?? media?.mediaSessionID,
                                duration: (info?["duration"] as? Double)?.plausibleSeconds ?? (sameItem ? media?.duration : nil),
                                contentID: content, itemID: itemID,
                                loadingItemID: status["loadingItemId"] as? Int)
        guard wasLoading else { return [] }
        let waiting = waitingCommands
        waitingCommands = []
        var out = waiting.flatMap { mediaCommand($0) }
        if let next = waitingNext {
            waitingNext = nil
            out += setNext(next)
        }
        return out
    }

    /// A command to the media session; nothing before there is one, but
    /// kept while a LOAD is on its way (`waitingCommands`): the latest of
    /// PLAY and PAUSE, the latest SEEK; a STOP instead of all of them.
    private mutating func mediaCommand(_ body: [String: any Sendable]) -> [CastMessage] {
        if isLoading {
            let type = body["type"] as? String
            let kinds: Set<String> = type == "SEEK" ? ["SEEK"] : type == "STOP" ? ["PLAY", "PAUSE", "SEEK", "STOP"]
                : ["PLAY", "PAUSE", "STOP"]
            waitingCommands.removeAll { waiting in (waiting["type"] as? String).map { kinds.contains($0) } ?? false }
            waitingCommands.append(body)
            return []
        }
        guard let transportID, let session = media?.mediaSessionID else { return [] }
        var body = body
        body["mediaSessionId"] = session
        return [request(to: transportID, Self.mediaNamespace, body)]
    }

    private mutating func request(to destination: String, _ namespace: String,
                                  _ body: [String: any Sendable]) -> CastMessage {
        requestID += 1
        var body = body
        body["requestId"] = requestID
        return message(to: destination, namespace, body)
    }

    private func message(to destination: String, _ namespace: String, _ body: [String: any Sendable]) -> CastMessage {
        let data = (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data("{}".utf8)
        return CastMessage(source: senderID, destination: destination, namespace: namespace,
                           payload: String(decoding: data, as: UTF8.self))
    }
}
