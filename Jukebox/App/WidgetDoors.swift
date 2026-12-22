// The widget's side of the app: WidgetSnapshot written into the App
// Group's folder whenever what the widget shows changes (signed in or out,
// Your Station on the air or not, Home's first mixes), each mix's cover as a
// small JPEG beside it, and the widget's timeline reloaded. Nothing else:
// the widget has no screen in the app.
//
// Started in JukeboxApp.init, which runs on every launch, also one in the
// background for a widget's button, CarPlay or Siri: what they start lights
// the widget too.
//
// The iPhone's, the iPad's and the Mac's alike: the Mac's app writes the
// same snapshot into the same App Group (docs/ARCHITECTURE.md, The widget).

import JukeboxKit
import SwiftUI
#if os(iOS)
import UIKit
#endif
import WidgetKit

enum WidgetDoors {
    /// What was last written: a reload only when the widget would change,
    /// as WidgetKit gives an app a daily budget of them.
    private static var written: WidgetSnapshot?
    /// Writes one after another: a cover still loading is not overtaken.
    private static var writing: Task<Void, Never>?
    /// What the widget was last reloaded with: asking again for a cover
    /// that still does not come spends none of the budget. At a launch, what
    /// the last one left on disk: the widget shows that still.
    private static var reloaded: WidgetSnapshot? = WidgetSnapshot.read()

    /// Follows the stores, as CarPlay's lists do: `withObservationTracking`
    /// reads what the widget shows and is armed again on every change.
    static func follow(_ app: AppModel) {
        let now = withObservationTracking {
            snapshot(of: app)
        } onChange: {
            Task { @MainActor in follow(app) }
        }
        guard let now, now != written else { return }
        written = now
        let previous = writing
        writing = Task {
            await previous?.value
            // A cover that did not come (no network at the launch) is asked
            // for again at the next change, not only once the mixes change.
            if !(await write(now, app: app)), written == now { written = nil }
        }
    }

    /// Nil while launching: the keychain has not said yet.
    private static func snapshot(of app: AppModel) -> WidgetSnapshot? {
        switch app.phase {
        case .launching:
            return nil
        case .signedOut:
            return WidgetSnapshot(signedIn: false, account: "", onAir: false, mixes: [])
        case .signedIn:
            // Light means on air (tells.md, 1): while it plays, not while
            // it waits paused, when the widget's Play is wanted again.
            var onAir = false
            if case .personal? = app.radio.stationOnAir(player: app.player)?.seed {
                onAir = app.player.isPlaying
            }
            var mixes = app.mixes.mixes.prefix(3).map { WidgetSnapshot.Mix(id: $0.id, title: $0.title) }
            // The account too: a switch (AppModel.switchAccount) writes the
            // next account's mixes and covers even where their ids match.
            // Several on, the set's: its mixes are made of all of them.
            let set = (app.server as? MergedServer)?.members.map { $0.credentials.folder }.joined(separator: "+")
            let account = set ?? app.credentials?.folder ?? ""
            // Not made yet: the widget keeps the ones it has. A launch in
            // the background may end before they are.
            if app.mixes.builtAt == nil, let reloaded, reloaded.account == account { mixes = reloaded.mixes }
            return WidgetSnapshot(signedIn: true, account: account, onAir: onAir, mixes: mixes)
        }
    }

    /// False when a cover the server has could not be fetched.
    private static func write(_ snapshot: WidgetSnapshot, app: AppModel) async -> Bool {
        guard let folder = WidgetSnapshot.folder else { return true }
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        // Yesterday's covers, another account's after a switch, and every
        // one after the last account's sign-out, go.
        let wanted = Set(snapshot.mixes.map { snapshot.cover(of: $0) })
        for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? []
        where name.hasSuffix(".jpg") && !wanted.contains(name) {
            try? files.removeItem(at: folder.appendingPathComponent(name))
        }
        var complete = true
        var wroteCover = false
        for mix in snapshot.mixes {
            let file = folder.appendingPathComponent(snapshot.cover(of: mix))
            // A mix's id is its day's: its cover does not change that day.
            guard !files.fileExists(atPath: file.path) else { continue }
            // Kept from the last launch: its cover is known once the mixes are made.
            if app.mixes.builtAt == nil { complete = false }
            guard let artwork = app.mixes.mixes.first(where: { $0.id == mix.id })?.artwork.first,
                  // 120 pixels, the size a row's thumbnail fetches, so it is
                  // often in the cache; the widget draws it at 40 points.
                  let url = app.server?.artworkURL(artwork, maxPixelSize: 120) else { continue }
            guard let image = await ImagePipeline.shared.image(for: url),
                  let jpeg = image.jpegData(compressionQuality: 0.8) else {
                complete = false
                continue
            }
            try? jpeg.write(to: file, options: .atomic)
            wroteCover = true
        }
        guard wroteCover || snapshot != reloaded, let json = try? JSONEncoder().encode(snapshot) else { return complete }
        try? json.write(to: folder.appendingPathComponent(WidgetSnapshot.file), options: .atomic)
        WidgetCenter.shared.reloadAllTimelines()
        reloaded = snapshot
        return complete
    }
}
