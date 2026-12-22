// Hemony for Linux starts here: one GTK application, one window.
//
// Swift's main actor runs on libdispatch's main queue, and GTK on GLib's
// main loop, both wanting the main thread. GLib's loop has it; the main
// queue tells of work through a file descriptor (as it tells Foundation's
// own run loop on Linux), which the loop watches: every `await` back to the
// main actor, every `Task { @MainActor … }`, runs from there, between two
// GTK events. Without it nothing asynchronous would ever come back.

import CAdw
import Foundation

@_silgen_name("_dispatch_get_main_queue_handle_4CF")
private func mainQueueHandle() -> Int32

@_silgen_name("_dispatch_main_queue_callback_4CF")
private func drainMainQueue(_ message: UnsafeMutableRawPointer?)

private func watchMainQueue() {
    let handle = mainQueueHandle()
    g_unix_fd_add(handle, G_IO_IN, { handle, _, _ in
        // An eventfd: read to quiet it, then run what waits.
        var count: UInt64 = 0
        _ = read(handle, &count, MemoryLayout<UInt64>.size)
        drainMainQueue(nil)
        return 1
    }, nil)
}

// dev/linux-errors.sh's checks of the queue's rules and of the accounts:
// no window, no settings.
if ProcessInfo.processInfo.environment["JUKEBOX_CHECK"] == "queue" { exit(QueueCheck.run()) }
if ProcessInfo.processInfo.environment["JUKEBOX_CHECK"] == "cast" { exit(CastCheck.run()) }
if ProcessInfo.processInfo.environment["JUKEBOX_CHECK"] == "remote" { exit(RemoteCheck.run()) }
watchMainQueue()
// After it: the accounts' check awaits the history's read, the UPnP check
// its speaker, on the main actor.
if ProcessInfo.processInfo.environment["JUKEBOX_CHECK"] == "accounts" { exit(AccountCheck.run()) }
if ProcessInfo.processInfo.environment["JUKEBOX_CHECK"] == "upnp" { exit(UPnPCheck.run()) }

// What Hemony keeps is its user's alone: the settings (plain-http
// addresses and accounts among them), the libraries, covers and lyrics,
// the songs kept. Its folders are made, or closed if an earlier build made
// them open, at each launch, so whatever is in them is the user's only.
// Not a umask: a browser or file manager opened from here would inherit it.
do {
    let files = FileManager.default
    let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)
    let caches = files.urls(for: .cachesDirectory, in: .userDomainMask)
    let kept = [DefaultsFile.url.deletingLastPathComponent()]
        + support.flatMap { [$0.appendingPathComponent("Jukebox"), $0.appendingPathComponent("jukebox")] }
        + caches.flatMap { [$0.appendingPathComponent("Jukebox"), $0.appendingPathComponent("Lyrics")] }
    for folder in kept {
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        chmod(folder.path, 0o700)
    }
    chmod(DefaultsFile.url.path, 0o600)
}
DefaultsFile.load()
let application = adw_application_new("io.github.simmmmm.Jukebox", G_APPLICATION_DEFAULT_FLAGS)!
on(raw(application), "activate") { MainWindow.present(in: application) }

// Play Your Station, the desktop entry's action (GNOME's right-click on the
// icon), works with Hemony closed or open: `jukebox --play-station` names
// the application's action. GApplication sends it to the Hemony already
// running, if there is one, and then shows that window (activate); else
// this one starts, shows its window and plays once the library is in.
let playStation = g_simple_action_new("play-station", nil)!
on(raw(playStation), "activate") { MainWindow.playYourStation() }
g_action_map_add_action(ptr(application), ptr(playStation))
if CommandLine.arguments.dropFirst().contains("--play-station") {
    g_application_register(ptr(application), nil, nil)
    g_action_group_activate_action(ptr(application), "play-station", nil)
}

// Every choice kept in UserDefaults (the Last.fm key, the volume, the
// panel, the device's id) was gone at the next start on Linux (14 November
// 2026): Foundation there
// writes nothing to disk by itself, posts no change notification, and its
// persistentDomain is empty (measured, swift 6.2). So Hemony keeps its own
// file, ~/.config/jukebox/settings.plist: read before anything asks for a
// setting, written every two seconds when it changed, and on the way out.
on(raw(application), "shutdown") {
    Leaving.flush()
    DefaultsFile.save()
}
// Logging out ends Hemony with SIGTERM, which GLib leaves alone: taken as
// a Quit, so the shutdown above writes what waits.
g_unix_signal_add(SIGTERM, { _ in
    g_application_quit(g_application_get_default())
    return 0
}, nil)
g_timeout_add_seconds(2, { _ in
    MainActor.assumeIsolated { DefaultsFile.save() }
    return 1
}, nil)
exit(g_application_run(ptr(application), 0, nil))

/// Quitting (the window closed with nothing playing, Ctrl+Q, MPRIS's Quit):
/// what waits is written, the music saved as left off and its song finished
/// (AccountStores.flush). Before, only the settings were: the history never
/// had the song, the server kept a session playing, and every other device
/// said "Playing on Linux" for two minutes. GLib's loop has stopped by now,
/// so it is turned by hand until the server has heard, two seconds at most:
/// without it no `await` comes back before exit().
private enum Leaving {
    static var done = false

    static func flush() {
        let waits = AccountStores(app: app).flush(quitting: true)
        guard !waits.isEmpty else { return }
        Task {
            for wait in waits { await wait.value }
            done = true
        }
        let deadline = Date().addingTimeInterval(2)
        while !done, Date() < deadline {
            if g_main_context_iteration(nil, 0) == 0 { usleep(10_000) }
        }
    }
}

enum DefaultsFile {
    static let url: URL = {
        let config = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].map { URL(fileURLWithPath: $0) }
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".config")
        return config.appendingPathComponent("jukebox/settings.plist")
    }()
    /// What the file holds, as values: a dictionary's order is its own, so
    /// the same settings can be other bytes the next time.
    private static var written: NSDictionary?
    /// A file that could not be read and could not be put aside either:
    /// this launch writes none over it.
    private static var keepsOff = false

    /// Every saved choice back into UserDefaults, before the app reads one.
    /// None is the first launch. One that does not read (edited by hand, a
    /// broken sync of ~/.config) is put aside as settings.plist.unreadable
    /// first: the next save would write this launch's few choices over
    /// every setting, account's stations and Don't Count Plays mark in it.
    static func load() {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard let data = try? Data(contentsOf: url),
              let saved = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
        else {
            let aside = url.appendingPathExtension("unreadable")
            try? FileManager.default.removeItem(at: aside)
            if (try? FileManager.default.moveItem(at: url, to: aside)) == nil { keepsOff = true }
            return
        }
        for (key, value) in saved { UserDefaults.standard.set(value, forKey: key) }
        written = NSDictionary(dictionary: saved)
    }

    /// What UserDefaults holds now, less the system's own keys.
    static func save() {
        guard !keepsOff else { return }
        let kept = UserDefaults.standard.dictionaryRepresentation().filter { key, value in
            !key.hasPrefix("Apple") && !key.hasPrefix("NS")
                && PropertyListSerialization.propertyList(value, isValidFor: .binary)
        }
        let now = NSDictionary(dictionary: kept)
        guard written?.isEqual(now) != true,
              let data = try? PropertyListSerialization.data(fromPropertyList: kept, format: .binary, options: 0) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? data.write(to: url, options: .atomic)) != nil {
            written = now
            chmod(url.path, 0o600)
        }
    }
}
