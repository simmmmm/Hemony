// The downloads themselves: one background URLSession, so a song goes on
// downloading while the app is in the background, suspended, or ended by the
// system — the system does the fetching, and wakes the app (through
// JukeboxAppDelegate) when there is news. Each task carries its song in its
// description (OfflineDownloadTag: account, song, quality), so the news makes
// sense after a relaunch, when nothing else of the app's memory is left.
//
// URLSession calls its delegate on the session's own queue, never the main
// actor: this class is `nonisolated` (the app's default is the main actor),
// moves a finished file into the account's folder there and then — the system
// deletes it when the call returns — and hands every event on to the store,
// which hops to the main actor itself. Events that arrive before the store
// is listening (a relaunch in the background) wait here for it.

import Foundation
import JukeboxKit
#if os(iOS)
import UIKit
#endif

nonisolated final class OfflineDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let identifier = "com.tijmen.Jukebox.downloads"
    /// One session for the app's life: a background session's identifier
    /// may belong to one session at a time.
    static let shared = OfflineDownloader()

    /// A progress event every quarter of a megabyte a song: some tens for a
    /// song, not one for every packet.
    private static let progressStep: Int64 = 262_144

    // Guarded by `lock`: the session's queue and the main actor both reach them.
    private let lock = NSLock()
    private var sink: (@Sendable (OfflineDownloadEvent) -> Void)?
    private var waiting: [OfflineDownloadEvent] = []
    private var reported: [Int: Int64] = [:]
    /// Songs whose address is being asked where it leads (`start`), before
    /// the session has a task for them.
    private var asking: [UUID: OfflineDownloadTag] = [:]

    // Set once, in init, before anything else can see it.
    private var session: URLSession!

    private override init() {
        super.init()
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        // Woken, or launched, when downloads finish while the app is not running.
        configuration.sessionSendsLaunchEvents = true
        // Chosen downloads go now; the keep's are asked for at low priority.
        configuration.isDiscretionary = false
        // Each request says whether it may use mobile data and Low Data
        // Mode (`start`); the session allows both so the request decides.
        configuration.allowsCellularAccess = true
        configuration.allowsExpensiveNetworkAccess = true
        configuration.allowsConstrainedNetworkAccess = true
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

    /// The song's address is asked first where it leads (`destination`),
    /// and the session is given where it leads.
    func start(_ tag: OfflineDownloadTag, from url: URL, overCellular: Bool, inLowDataMode: Bool,
               expectedBytes: Int64, isChosen: Bool) {
        let ask = UUID()
        lock.lock()
        asking[ask] = tag
        lock.unlock()
        #if os(iOS)
        Task { @MainActor in OfflineAskingTime.hold() }
        #endif
        Task.detached(priority: isChosen ? .userInitiated : .utility) { [self] in
            let destination = await Self.destination(of: url)
            begin(ask, tag, at: destination, overCellular: overCellular, inLowDataMode: inLowDataMode,
                  expectedBytes: expectedBytes, isChosen: isChosen)
        }
    }

    /// Songs whose address is still being asked: the app does that itself,
    /// so put to sleep now, those songs would wait until it is opened.
    var isAsking: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !asking.isEmpty
    }

    /// The task, once `start` knows where the song is; nil where it may
    /// not be fetched, a failure that passes (as Linux's refused redirect).
    private func begin(_ ask: UUID, _ tag: OfflineDownloadTag, at destination: URL?, overCellular: Bool,
                       inLowDataMode: Bool, expectedBytes: Int64, isChosen: Bool) {
        lock.lock()
        // Cancelled meanwhile (`cancel` said so).
        guard asking.removeValue(forKey: ask) != nil else {
            lock.unlock()
            return
        }
        guard let destination else {
            lock.unlock()
            emit(.failed(tag, permanent: false))
            return
        }
        var request = URLRequest(url: destination)
        // Settings › Downloads › Download over Cellular, off by default: a
        // task that may not use mobile data waits for Wi-Fi by itself.
        request.allowsCellularAccess = overCellular
        request.allowsExpensiveNetworkAccess = overCellular
        request.allowsConstrainedNetworkAccess = inLowDataMode
        let task = session.downloadTask(with: request)
        task.taskDescription = tag.text
        if expectedBytes > 0 { task.countOfBytesClientExpectsToReceive = expectedBytes }
        task.priority = isChosen ? URLSessionTask.highPriority : URLSessionTask.lowPriority
        // Under the lock: a cancel from here on finds the task.
        task.resume()
        lock.unlock()
    }

    /// Where the song's address leads, asked before the session has it: a
    /// background session follows a redirect without asking its delegate
    /// (RedirectGuard cannot be its), and the address carries the token.
    /// So a HEAD goes first through a session that keeps RedirectPolicy,
    /// as Linux's downloader keeps it for each redirect: never down to
    /// plain http, and plain http only on the server's network
    /// (PlainHTTPGuard) where it leads. Nil then. No answer at all (no
    /// network yet, a server that drops a HEAD) and the address goes as it
    /// is, cleared already (OfflineStore's `pump`), to wait in the session;
    /// a server that will not answer a HEAD (405) leads nowhere else. Not
    /// held to Wi-Fi: the download itself waits for it. Its own session,
    /// so two hundred of these never hold back the app's calls.
    /// ponytail: a server that redirects the GET and not the HEAD is
    /// caught only once the song is here (`didFinishDownloadingTo`).
    private static func destination(of url: URL) async -> URL? {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 30
        guard let answer = try? await asker.data(for: request, delegate: RedirectGuard.shared),
              let http = answer.1 as? HTTPURLResponse else { return url }
        guard !(300..<400).contains(http.statusCode) else { return nil }
        let destination = http.url ?? url
        return PlainHTTPGuard.mayFetch(destination) ? destination : nil
    }

    /// The HEADs' session: no cache (the address carries the token), the
    /// redirects by RedirectPolicy.
    private static let asker: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: configuration, delegate: RedirectGuard.shared, delegateQueue: nil)
    }()

    /// Cancels every download whose tag `matches`; each says so (`.cancelled`).
    func cancel(where matches: @escaping @Sendable (OfflineDownloadTag) -> Bool) {
        lock.lock()
        let stopped = asking.filter { matches($0.value) }
        for ask in stopped.keys { asking[ask] = nil }
        lock.unlock()
        for tag in stopped.values { emit(.cancelled(tag)) }
        session.getAllTasks { tasks in
            for task in tasks {
                guard let tag = OfflineDownloadTag(text: task.taskDescription), matches(tag) else { continue }
                task.cancel()
            }
        }
    }

    /// The downloads the session still has, also those it kept across a
    /// relaunch, and those still being asked where they lead.
    func running(_ done: @escaping @Sendable ([OfflineDownloadTag]) -> Void) {
        session.getAllTasks { [self] tasks in
            let live = tasks.filter { $0.state == .running || $0.state == .suspended }
            lock.lock()
            let asked = Array(asking.values)
            lock.unlock()
            done(live.compactMap { OfflineDownloadTag(text: $0.taskDescription) } + asked)
        }
    }

    // MARK: The session's news, on its queue

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        let id = downloadTask.taskIdentifier
        lock.lock()
        let last = reported[id] ?? 0
        let due = totalBytesWritten - last >= Self.progressStep
        if due { reported[id] = totalBytesWritten }
        lock.unlock()
        guard due, let tag = OfflineDownloadTag(text: downloadTask.taskDescription) else { return }
        emit(.progress(tag, written: totalBytesWritten, expected: totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        forget(downloadTask)
        guard let tag = OfflineDownloadTag(text: downloadTask.taskDescription) else { return }
        // Its address was asked first (`destination`); a song the session
        // was redirected to over plain http after all, from https, is not
        // kept, and not asked for again. Another host is, as on Linux
        // (RedirectPolicy): the address is the server's own redirect.
        guard !Self.downgraded(downloadTask.originalRequest?.url, downloadTask.response?.url) else {
            try? FileManager.default.removeItem(at: location)
            emit(.failed(tag, permanent: true))
            return
        }
        // An HTTP error arrives here too, as a file of the error's words;
        // the task then completes without an error.
        let response = downloadTask.response as? HTTPURLResponse
        let status = response?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            emit(status == 403 ? .refused(tag) : .failed(tag, permanent: [400, 404, 410, 415].contains(status)))
            return
        }
        let contentType = response?.value(forHTTPHeaderField: "Content-Type") ?? response?.mimeType
        // Words, not a song: every Subsonic error is HTTP 200 with JSON or
        // XML (Navidrome's refused download measured so, docs/SERVERS.md),
        // which would otherwise be kept as a song that never plays. Read
        // here, before the system takes the file, for whether it is about
        // this song or passes (DownloadWords).
        if let type = contentType?.lowercased(), type.contains("json") || type.contains("xml") || type.hasPrefix("text/") {
            switch DownloadWords.read(contentsOf: location) {
            case .gone: emit(.failed(tag, permanent: true))
            case .notAllowed: emit(.refused(tag))
            case .passing: emit(.failed(tag, permanent: false))
            }
            return
        }
        // Named by what the server sent, not by the quality asked for: the
        // file itself in any container the phone plays, or an m4a when
        // Jellyfin converted it; AVPlayer reads a local file by its extension.
        let fileName = OfflineFile.fileName(trackID: tag.trackID, contentType: contentType)
        let folder = OfflinePaths.files(tag.account)
        let destination = folder.appendingPathComponent(fileName, isDirectory: false)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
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

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        forget(task)
        // Without an error the file was handed over above.
        guard let error, let tag = OfflineDownloadTag(text: task.taskDescription) else { return }
        let failure = error as NSError
        if failure.domain == NSURLErrorDomain, failure.code == NSURLErrorCancelled {
            emit(.cancelled(tag))
        } else {
            emit(.failed(tag, permanent: false))
        }
    }

    /// Everything the system had for the app, while it was in the background,
    /// has been handed over: the system may be told (OfflineBackgroundEvents).
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in OfflineBackgroundEvents.finished() }
    }

    // MARK: Inside

    /// Asked over https, answered from anything else (RedirectPolicy's
    /// one refusal for an address without a body or credential headers).
    private static func downgraded(_ asked: URL?, _ answered: URL?) -> Bool {
        guard let asked, let answered else { return true }
        return asked.scheme?.lowercased() == "https" && answered.scheme?.lowercased() != "https"
    }

    private func emit(_ event: OfflineDownloadEvent) {
        lock.lock()
        let sink = self.sink
        if sink == nil { waiting.append(event) }
        lock.unlock()
        sink?(event)
    }

    private func forget(_ task: URLSessionTask) {
        lock.lock()
        reported[task.taskIdentifier] = nil
        lock.unlock()
    }
}

/// The system's completion handler for the downloads' background events,
/// kept until the store has written down what they brought.
enum OfflineBackgroundEvents {
    static var completion: (() -> Void)?
    /// The store that writes the news down; set when it is made.
    static weak var store: OfflineStore?

    /// The session has handed everything over: once it is saved, the system
    /// is told, so it can put the app back to sleep.
    static func finished() {
        guard completion != nil else { return }
        guard let store else { return tellSystem() }
        Task {
            // A launch for this news alone opens the account only now (the
            // app delegate's restore): until its folder is read the news
            // waits in the store, and saved before that it would be lost.
            // Then until the next songs are the session's: asleep while
            // their addresses are asked, none would come after these.
            // At most 20 of the system's 30 seconds for both.
            for _ in 0..<200 where !store.isReady || OfflineDownloader.shared.isAsking {
                try? await Task.sleep(for: .milliseconds(100))
            }
            store.saveNowThenTellSystem()
        }
    }

    static func tellSystem() {
        let done = completion
        completion = nil
        done?()
    }
}

#if os(iOS)
/// The system's leave to go on a moment in the background, held while song
/// addresses are being asked: a phone locked right after Download on a long
/// playlist else left the songs not yet asked where they were.
enum OfflineAskingTime {
    private static var task = UIBackgroundTaskIdentifier.invalid

    static func hold() {
        guard task == .invalid, OfflineDownloader.shared.isAsking else { return }
        task = UIApplication.shared.beginBackgroundTask(withName: "Downloads") {
            // Called on the main thread, when the leave runs out.
            MainActor.assumeIsolated { release() }
        }
        Task {
            while OfflineDownloader.shared.isAsking, task != .invalid { try? await Task.sleep(for: .milliseconds(200)) }
            release()
        }
    }

    private static func release() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}

/// UIKit's delegate, for the one thing SwiftUI has no place for: the
/// downloads' news while the app was in the background or not running. A
/// Mac app is not woken for them; its session hands them over as it runs.
final class JukeboxAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == OfflineDownloader.identifier else {
            completionHandler()
            return
        }
        OfflineBackgroundEvents.completion = completionHandler
        // The session, made again for this launch when the app was not
        // running, is what takes the events (AppModel's store made it too).
        _ = OfflineDownloader.shared
        // Without a window nothing opens the account (RootView's restore):
        // opened here, the news is written into its folder and the next
        // songs start. Once a launch: restore's own guard.
        Task { await AppModel.shared.restore() }
    }

    /// Swiped away while the music played in the background: the song
    /// heard so far, and what waits, are written (AccountStores.flush). No
    /// time is given to wait for the server.
    func applicationWillTerminate(_ application: UIApplication) {
        _ = AccountStores(app: AppModel.shared).flush(quitting: true)
    }
}
#endif
