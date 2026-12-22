// The downloads on Linux: the iPhone's OfflineDownloader
// (Jukebox/Offline/OfflineDownloader.swift) by the same name and calls, so
// the shared OfflineStore drives either. A plain URLSession while Hemony
// runs: a desktop has no system that fetches for an app that is closed.
// What was still to come when it quit waits in the store's queue and starts
// again at the next launch.
//
// The same checks as the iPhone's on what came: an HTTP error is no song
// (and 400, 404, 410 and 415 will not become one), nor are words (a
// Subsonic server's errors come as HTTP 200 with JSON or XML, and say which
// kind: DownloadWords), nor nothing.
// As on the iPhone a HEAD goes first and finds where the address leads.
// A song is moved into the account's folder only once it is whole: a file
// there is a finished download (OfflineDisk.load takes it as one).

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import JukeboxKit

nonisolated final class OfflineDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let shared = OfflineDownloader()

    /// A progress event every quarter of a megabyte a song, as the iPhone's.
    private static let progressStep: Int64 = 262_144
    /// Songs fetched at once, as the iPhone's session asks of a server.
    private static let connections = 4
    /// What a cancelled song must still have to come for its task to be
    /// stopped: some 30 ms on the fastest home network.
    private static let farFromEnd: Int64 = 4_194_304

    // Guarded by `lock`: the session's queue and the main actor both reach them.
    private let lock = NSLock()
    private var sink: (@Sendable (OfflineDownloadEvent) -> Void)?
    private var waiting: [OfflineDownloadEvent] = []
    /// A song asked for: waiting its turn, being asked where its address
    /// leads, then its task.
    private struct Download {
        let tag: OfflineDownloadTag
        let url: URL
        let isChosen: Bool
        var task: URLSessionDownloadTask?
    }
    /// The downloads under way or waiting their turn, by a number of their own.
    private var downloads: [Int: Download] = [:]
    private var lastID = 0
    /// Each task's download, by the task's identifier.
    private var downloadOf: [Int: Int] = [:]
    /// Tasks cancelled but left to end (`cancel`), by their identifier:
    /// each holds its connection until then.
    private var leaving: Set<Int> = []
    /// Waiting their turn: what the listener chose before what the keep
    /// would like, as the iPhone's session runs them by priority. Without
    /// it an album clicked waited behind the keep's two dozen.
    private var queued: [Int] = []
    private var active: Set<Int> = []
    private var reported: [Int: Int64] = [:]

    // Set once, in init, before anything else can see it.
    private var session: URLSession!

    private override init() {
        super.init()
        let configuration = URLSessionConfiguration.default
        configuration.httpMaximumConnectionsPerHost = 4
        let queue = OperationQueue()
        queue.name = "Jukebox.downloads"
        queue.maxConcurrentOperationCount = 1
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    }

    /// Where the events go from now on; any that came before are handed over first.
    func attach(_ sink: @escaping @Sendable (OfflineDownloadEvent) -> Void) {
        lock.lock()
        self.sink = sink
        let earlier = waiting
        waiting = []
        lock.unlock()
        for event in earlier { sink(event) }
    }

    /// The iPhone's call. A request here has no leave of the network's to
    /// ask, so the mobile-data and Low Data Mode leaves are not used: the
    /// store starts nothing on a metered connection without Download on a
    /// Metered Connection, and stops what is under way when it becomes one
    /// (OfflineStore's `pump` and `pathChanged`).
    func start(_ tag: OfflineDownloadTag, from url: URL, overCellular: Bool, inLowDataMode: Bool,
               expectedBytes: Int64, isChosen: Bool) {
        lock.lock()
        lastID += 1
        let id = lastID
        downloads[id] = Download(tag: tag, url: url, isChosen: isChosen)
        if isChosen, let at = queued.firstIndex(where: { downloads[$0]?.isChosen == false }) {
            queued.insert(id, at: at)
        } else {
            queued.append(id)
        }
        let next = nextTurns()
        lock.unlock()
        ask(next)
    }

    /// A download whose turn it is: where its address leads is asked
    /// first (`destination`), as the iPhone's, and its task fetches that.
    private func ask(_ turns: [(id: Int, url: URL)]) {
        for (id, url) in turns {
            Task.detached(priority: .utility) { [self] in
                begin(id, at: await Self.destination(of: url))
            }
        }
    }

    /// Where a song's address leads. A URLSession that follows redirects
    /// itself is the path that ends the app when two come at once
    /// (URLSessionTransport.followingRedirects), and four songs start
    /// together: so a HEAD goes by the transport, which follows each
    /// itself, by RedirectPolicy. Nil where the song may not be fetched, a
    /// failure that passes. No answer and the address goes as it is, but
    /// asked again whether it may (PlainHTTPGuard): it may have waited its
    /// turn since the store asked, on another network.
    /// ponytail: a server that redirects the GET and not the HEAD still
    /// has URLSession follow it (`willPerformHTTPRedirection`).
    private static func destination(of url: URL) async -> URL? {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 30
        let answer = try? await URLSessionTransport().send(request)
        if let answer, (300..<400).contains(answer.status) { return nil }
        let destination = answer?.url ?? url
        return PlainHTTPGuard.mayFetch(destination) ? destination : nil
    }

    private func begin(_ id: Int, at destination: URL?) {
        lock.lock()
        // Cancelled meanwhile (`cancel` said so).
        guard let tag = downloads[id]?.tag else {
            lock.unlock()
            return
        }
        guard let destination else {
            forget(id)
            let next = nextTurns()
            lock.unlock()
            ask(next)
            emit(.failed(tag, permanent: false))
            return
        }
        let task = session.downloadTask(with: URLRequest(url: destination))
        downloads[id]?.task = task
        downloadOf[task.taskIdentifier] = id
        task.resume()
        lock.unlock()
    }

    /// Cancels every download whose tag `matches`; each says so (`.cancelled`)
    /// at once, and whatever its task still says after is not heard. A task
    /// is not cancelled here: that races its end, which ends the app
    /// (URLSessionTransport.uncancelledData). `didWriteData` stops it while
    /// its end is clearly far; else it ends by itself.
    func cancel(where matches: @escaping @Sendable (OfflineDownloadTag) -> Bool) {
        lock.lock()
        let found = downloads.filter { matches($0.value.tag) }
        for (id, download) in found {
            if let task = download.task { leaving.insert(task.taskIdentifier) }
            forget(id)
        }
        let next = nextTurns()
        lock.unlock()
        ask(next)
        for download in found.values { emit(.cancelled(download.tag)) }
    }

    /// The downloads under way. At a launch none: nothing went on while
    /// Hemony was closed.
    func running(_ done: @escaping @Sendable ([OfflineDownloadTag]) -> Void) {
        lock.lock()
        let tags = downloads.values.map(\.tag)
        lock.unlock()
        done(tags)
    }

    // MARK: The session's news, on its queue

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        let id = downloadTask.taskIdentifier
        lock.lock()
        let tag = downloadOf[id].flatMap { downloads[$0]?.tag }
        let isLeaving = leaving.contains(id)
        let last = reported[id] ?? 0
        let due = tag != nil && totalBytesWritten - last >= Self.progressStep
        if due { reported[id] = totalBytesWritten }
        lock.unlock()
        // Cancelled, and its end not near: no more of it is fetched. A song
        // converted on the way has no length, and comes to its end.
        if isLeaving, totalBytesExpectedToWrite - totalBytesWritten > Self.farFromEnd { downloadTask.cancel() }
        guard due, let tag else { return }
        emit(.progress(tag, written: totalBytesWritten, expected: totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        // What is not kept goes: a song cancelled that came all the same
        // (`cancel`), an error's words. This URLSession leaves it there.
        defer { try? FileManager.default.removeItem(at: location) }
        guard let tag = take(downloadTask) else { return }
        let response = downloadTask.response as? HTTPURLResponse
        let status = response?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            emit(status == 403 ? .refused(tag) : .failed(tag, permanent: [400, 404, 410, 415].contains(status)))
            return
        }
        let contentType = response?.value(forHTTPHeaderField: "Content-Type") ?? response?.mimeType
        if let type = contentType?.lowercased(), type.contains("json") || type.contains("xml") || type.hasPrefix("text/") {
            switch DownloadWords.read(contentsOf: location) {
            case .gone: emit(.failed(tag, permanent: true))
            case .notAllowed: emit(.refused(tag))
            case .passing: emit(.failed(tag, permanent: false))
            }
            return
        }
        // Named by what the server sent, as on the iPhone: GStreamer reads
        // a file by what is in it, but the name says what it is to anyone.
        let fileName = OfflineFile.fileName(trackID: tag.trackID, contentType: contentType)
        let folder = OfflinePaths.files(tag.account)
        let destination = folder.appendingPathComponent(fileName, isDirectory: false)
        do {
            try place(location, at: destination, in: folder)
        } catch {
            emit(.failed(tag, permanent: false))
            return
        }
        let bytes = OfflineDisk.fileSize(destination)
        guard bytes > 0 else {
            try? FileManager.default.removeItem(at: destination)
            emit(.failed(tag, permanent: false))
            return
        }
        emit(.finished(tag, fileName: fileName, bytes: bytes))
    }

    /// A redirect the HEAD did not meet, as every other request's (RedirectPolicy): never down to
    /// plain http but on the server's network, nothing of the session's to
    /// another host.
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        let next = task.currentRequest.flatMap { RedirectPolicy.next(request, after: $0) }
        completionHandler(next?.url.map(PlainHTTPGuard.mayFetch) == true ? next : nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        // Handed over (or cancelled) already: nothing more to say.
        guard let tag = take(task, isOver: true) else { return }
        let failure = error as NSError?
        if failure?.domain == NSURLErrorDomain, failure?.code == NSURLErrorCancelled {
            emit(.cancelled(tag))
        } else {
            // An error, or done without a file: either way not a song.
            emit(.failed(tag, permanent: false))
        }
    }

    // MARK: Inside

    /// The download, whole, at `destination`. The session's file is in the
    /// system's temporary folder, often another file system than the
    /// user's data: then it is copied beside the destination under a name
    /// no song has, and renamed, so `destination` is never half a file.
    private func place(_ location: URL, at destination: URL, in folder: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        if files.fileExists(atPath: destination.path) { try files.removeItem(at: destination) }
        do {
            try files.moveItem(at: location, to: destination)
        } catch {
            let part = folder.appendingPathComponent("." + destination.lastPathComponent + ".part", isDirectory: false)
            try? files.removeItem(at: part)
            try files.copyItem(at: location, to: part)
            try files.moveItem(at: part, to: destination)
            try? files.removeItem(at: location)
        }
    }

    /// The task's song, forgotten, and the next one's turn: each task's
    /// news is told once.
    private func take(_ task: URLSessionTask, isOver: Bool = false) -> OfflineDownloadTag? {
        lock.lock()
        let id = downloadOf[task.taskIdentifier]
        let tag = id.flatMap { downloads[$0]?.tag }
        if let id { forget(id) }
        if isOver { leaving.remove(task.taskIdentifier) }
        let next = nextTurns()
        lock.unlock()
        ask(next)
        return tag
    }

    /// Under `lock`.
    private func forget(_ id: Int) {
        if let task = downloads[id]?.task?.taskIdentifier {
            downloadOf[task] = nil
            reported[task] = nil
        }
        downloads[id] = nil
        active.remove(id)
        queued.removeAll { $0 == id }
    }

    /// Under `lock`: the downloads whose turn it is now, to ask once it is let go.
    private func nextTurns() -> [(id: Int, url: URL)] {
        var next: [(id: Int, url: URL)] = []
        while active.count + leaving.count < Self.connections, !queued.isEmpty {
            let id = queued.removeFirst()
            guard let download = downloads[id] else { continue }
            active.insert(id)
            next.append((id, download.url))
        }
        return next
    }

    private func emit(_ event: OfflineDownloadEvent) {
        lock.lock()
        let sink = self.sink
        if sink == nil { waiting.append(event) }
        lock.unlock()
        sink?(event)
    }
}
