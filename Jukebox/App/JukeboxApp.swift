// Hemony: the music of a Jellyfin, Navidrome or other Subsonic server on
// the iPhone, the iPad and the Mac — artists, albums, songs and playlists,
// playlists it makes up itself, and a radio that plays on from anything and
// listens to what is skipped.

import JukeboxKit
import SwiftUI
#if os(macOS)
import AppKit
#endif

@main
struct JukeboxApp: App {
    /// For the downloads' news while the app is in the background or not
    /// running (Offline/OfflineDownloader.swift): UIKit's alone. A Mac app
    /// is not woken for them: its downloads go on while it runs.
    #if os(iOS)
    @UIApplicationDelegateAdaptor(JukeboxAppDelegate.self) private var appDelegate
    #else
    /// The Dock's menu, Play Your Station, and the writes at quit (DockMenu below).
    @NSApplicationDelegateAdaptor(DockMenu.self) private var dockMenu
    #endif
    @State private var app = AppModel.shared
    /// The wide window's panel, open or closed and on what: one for the app.
    @State private var panel = PanelState()

    init() {
        Keychain.moveToThisDeviceOnly()
        ImagePipeline.forgetAddressKeyedCache()
        // `app_open` (Stats) is counted by AppModel.restore, once a launch,
        // when the keychain has said which kind of server it is.
        // The bars' titles in the serif, before the first bar is made.
        Theme.styleNavigationBars()
        // The widget follows from the first moment, a launch in the
        // background for its own button too (App/WidgetDoors.swift).
        WidgetDoors.follow(AppModel.shared)
        #if os(macOS)
        // Nor a second as a tab (View › Show Tab Bar, its +): the one window.
        NSWindow.allowsAutomaticWindowTabbing = false
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .appEnvironment(app, panel: panel)
                .task { await app.restore() }
                // Siri's phrases follow the library (Intents/Voice.swift).
                .task(id: app.library.lastLoaded) { await Voice.libraryShown(app) }
                #if os(macOS)
                .task { await WalkWindow.apply() }
                #endif
        }
        .commands { JukeboxCommands(app: app) }
        #if os(macOS)
        // One window, as Music has: every window shares the one Navigator
        // and panel, so a second (File › New Window, ⌘N) only mirrored the
        // first, an album opened in one opening in both.
        .commands { CommandGroup(replacing: .newItem) {} }
        #endif
        #if os(macOS)
        // ⌘, opens Settings in a window of its own, as every Mac app's.
        Settings {
            SettingsView(asWindow: true)
                .appEnvironment(app, panel: panel)
        }
        // Window › Mini Player: small, above the other windows
        // (NowPlaying/MacMiniPlayer.swift).
        Window("Mini Player", id: "mini-player") {
            MacMiniPlayer()
                .appEnvironment(app, panel: panel)
        }
        .windowResizability(.contentSize)
        .windowLevel(.floating)
        .defaultPosition(.topTrailing)
        #endif
    }
}

#if os(macOS)
/// Play Your Station in the Dock's menu (a right-click on the icon), as
/// Linux has it in GNOME's launcher: the station a click from anywhere,
/// with no button added to the window. The Dock asks only while Hemony
/// runs; signed out there is nothing to play, so no item.
final class DockMenu: NSObject, NSApplicationDelegate {
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard AppModel.shared.phase == .signedIn else { return nil }
        let menu = NSMenu()
        let item = NSMenuItem(title: String(localized: "Play Your Station"), action: #selector(playYourStation),
                              keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return menu
    }

    @objc private func playYourStation() {
        Task {
            // The library may still be coming in just after a launch.
            guard let app = await Voice.ready() else { return }
            app.handoff.startYourStation(from: "dock")
        }
    }

    /// ⌘Q, or the Dock's Quit: what waits is written, the music saved as
    /// left off and its song finished (AccountStores.flush), then Hemony
    /// goes once the server has heard, two seconds at most. Without the
    /// wait the requests never left: the iPhone said "Playing on Mac" for
    /// two minutes, and its Continue Here began a minute past the pause.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let waits = AccountStores(app: AppModel.shared).flush(quitting: true)
        guard !waits.isEmpty else { return .terminateNow }
        // Whichever comes first; the first reply ends the app.
        Task {
            for wait in waits { await wait.value }
            sender.reply(toApplicationShouldTerminate: true)
        }
        Task {
            try? await Task.sleep(for: .seconds(2))
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

/// The window of the Mac's screenshot walk (JukeboxUITests/
/// MacScreenshotTests.swift). The App Store takes a Mac's picture at 1440 by
/// 900 exactly and the picture is the window, so the walk launches with
/// `-windowWidth 1440 -windowHeight 900 -darkWindow YES` in the argument
/// domain, as its other arguments. Here and not from the test: XCTest cannot
/// give a window a size, only drag its corner, which lands a point off. The
/// size is the frame's, title bar and all, at the screen's top left, clear of
/// what the system shows at its right. A screen too small for it gets a
/// smaller window, and the walk's log says how large each picture was.
/// Without the arguments this does nothing.
private enum WalkWindow {
    static func apply() async {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "darkWindow") {
            NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        }
        let width = CGFloat(defaults.integer(forKey: "windowWidth"))
        let height = CGFloat(defaults.integer(forKey: "windowHeight"))
        guard width > 0, height > 0 else { return }
        // After SwiftUI has placed the window itself: its own size, coming
        // later, would undo this one.
        try? await Task.sleep(for: .milliseconds(500))
        for window in NSApplication.shared.windows where window.styleMask.contains(.titled) {
            guard let screen = (window.screen ?? NSScreen.main)?.visibleFrame else { continue }
            window.setFrame(NSRect(x: screen.minX, y: screen.maxY - height, width: width, height: height),
                            display: true)
        }
    }
}
#endif

private extension View {
    /// The app's stores and its tint, for each of its windows: a scene does
    /// not inherit another's.
    func appEnvironment(_ app: AppModel, panel: PanelState) -> some View {
        // Every control's tint (toggles, sliders, links, the tab bar's
        // selection) in the accent, not the system's blue: Copper or Glow,
        // or the playing cover's (PlayingTint). Inside the stores, which it
        // reads.
        modifier(PlayingTint())
            .environment(app)
            .environment(app.navigator)
            .environment(app.settings)
            .environment(app.library)
            .environment(app.history)
            .environment(app.player)
            .environment(app.radio)
            .environment(app.mixes)
            .environment(app.offline)
            .environment(app.handoff)
            .environment(panel)
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isWide) private var isWide

    /// Better Radio is due: signed in, and
    /// Enhance Radio not yet chosen. Read in `body`, so the sheet comes and
    /// goes as it changes.
    private var asksAboutRadio: Bool {
        // Not on Navidrome's public demo: the choice is the whole app's, so
        // it is asked on the listener's own server, signed in to later (as Linux's).
        app.phase == .signedIn && !app.settings.radioChoiceMade
            && app.credentials?.serverURL.host != "demo.navidrome.org"
            && !app.navigator.isAddingAccount
    }

    var body: some View {
        content
            // In front again: is the server there (or gone), and do the
            // downloads that waited go on.
            .onChange(of: scenePhase) { _, phase in
                // In the background: what waits to be written is written
                // now, as the system may suspend the app and later end it
                // without a word (AccountStores.flush). The music plays on.
                // The history's and the songs' writes are waited for on the
                // spot, so they are done before the app sleeps: no
                // background task to ask for. The library's cache only
                // keeps play counts the server has too.
                if phase == .background { _ = AccountStores(app: app).flush(quitting: false) }
                guard phase == .active else { return }
                app.offline.appBecameActive()
                // The Sonos played on while the app was away from it.
                app.player.rejoinSpeaker()
                // Siri's phrases name the speakers chosen since.
                JukeboxShortcuts.updateAppShortcutParameters()
                // The hour may have moved on: Your Station's fact for now.
                app.radio.refreshYourStationFact()
                // Music added on the server since, without a relaunch
                // (LibraryStore.refreshIfStale): the Mac has no pull to refresh.
                if !app.offline.isOffline { Task { await app.library.refreshIfStale(expensive: app.player.isNetworkExpensive) } }
                // What the computer was playing, there when the phone is
                // picked up, not a quarter of a minute later.
                Task { await app.handoff.refresh() }
                // The speaker's socket, which the system may have closed
                // while the app slept (RemoteControl).
                app.remote.wake()
            }
            #if os(macOS)
            // A Mac's window stays .active while another app is in front, so
            // coming back from the Finder with new music is AppKit's news.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                // The Play key comes here, not to Music (NowPlayingInfo.claim).
                app.player.claimNowPlaying()
                app.radio.refreshYourStationFact()
                if !app.offline.isOffline { Task { await app.library.refreshIfStale(expensive: app.player.isNetworkExpensive) } }
            }
            #endif
            // Which page `open` pushes on: the wide window's or the tab's.
            .onChange(of: isWide, initial: true) { _, wide in
                app.navigator.isWide = wide
            }
            // Signed out, as AppModel puts the tabs back on Home: the next
            // sign-in, perhaps to another server, starts on Home in the
            // wide window too, not on the last account's playlist.
            .onChange(of: app.phase) { _, phase in
                guard phase == .signedOut else { return }
                app.navigator.place = .home
                app.navigator.isSettingsPresented = false
                app.navigator.searchQuery = ""
                app.navigator.isConfirmingSignOut = false
            }
            // Add Account… from the ≡ menu or the Mac's Account menu, and
            // why an account checked there did not come on (AccountMenu.swift).
            .sheet(isPresented: Bindable(app.navigator).isAddingAccount) {
                OnboardingView(isAdding: true)
            }
            // Sign Out… from the Mac's Account menu, in Settings' words.
            .signOutConfirmation(isPresented: Bindable(app.navigator).isConfirmingSignOut, app: app)
            // Better Radio, once, right after the first sign-in (and after
            // the update, for whoever never chose): Enhance Radio on or off.
            .sheet(isPresented: .constant(asksAboutRadio)) {
                BetterRadioView()
            }
            // An account's check item in a menu that did not turn it on
            // (AccountMenuItems): its server refused, or is silent with no
            // songs on the device.
            .alert("Couldn’t Turn On the Account",
                   isPresented: Binding(get: { app.switchProblem != nil }, set: { if !$0 { app.switchProblem = nil } })) {
                Button("OK") {}
            } message: {
                Text(app.switchProblem ?? "")
            }
    }

    @ViewBuilder private var content: some View {
        switch app.phase {
        case .launching:
            // The launch screen's own ground (Cabinet, day and night), so
            // restoring the session shows no second ground between it and
            // the app.
            Color("LaunchBackground").ignoresSafeArea()
        case .signedOut:
            OnboardingView()
        case .signedIn:
            // The iPad at regular width and the Mac: Linux's window, the
            // places, the page, the panel and the bar. The iPhone, and an
            // iPad window made narrow: the tabs.
            #if os(iOS)
            if isWide {
                WideShell()
            } else {
                MainTabView()
            }
            #else
            WideShell()
            #endif
        }
    }
}

#if os(iOS)
/// The four tabs, Music's: Home, Radio, Library, Search. What plays sits
/// above them; tapped, Now Playing covers everything. The iPhone's, and an
/// iPad window's when it is narrow; the Mac's window is always wide.
///
/// The TabView keeps each tab's stack and where it was. Its bar is hidden:
/// at each tab's foot sit the mini player and Hemony's own tabs (MiniBarFoot,
/// NowPlaying/MiniPlayer.swift) in place of the glass bar with Home, Radio,
/// Library and Search. No system glass under the block either, or there
/// would be two of the same kind of thing. iOS 26's
/// bar is glass and cannot be made flat.
struct MainTabView: View {
    @Environment(Navigator.self) private var navigator
    @Environment(AppSettings.self) private var settings

    /// Settings › Pages: Radio off, its tab goes; every library kind off,
    /// the Library's. The tab shown stays until another is chosen: Settings
    /// is a sheet from Radio, and would go with it. One rule for the TabView
    /// and the row of tabs (TabRow).
    static func shows(_ tab: AppTab, settings: AppSettings, navigator: Navigator) -> Bool {
        switch tab {
        case .home, .search: true
        case .radio: settings.shows(.radio) || navigator.tab == .radio
        case .library: settings.showsLibrary || navigator.tab == .library
        }
    }

    var body: some View {
        @Bindable var navigator = navigator
        // Through `select`, which the tab bar calls with the tab shown too
        // when it is tapped again: Search's second tap is its field.
        TabView(selection: Binding(get: { navigator.tab }, set: { navigator.select($0) })) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                NavigationStack(path: navigator.path(for: .home)) {
                    HomeView().routeDestinations(each: HidesSystemTabBar())
                        .modifier(HidesSystemTabBar())
                }
                .modifier(MiniBarFoot())
                .modifier(HidesSystemTabBar())
            }
            if Self.shows(.radio, settings: settings, navigator: navigator) {
                Tab("Radio", image: "RadioGlyph", value: AppTab.radio) {
                    NavigationStack(path: navigator.path(for: .radio)) {
                        RadioView().routeDestinations(each: HidesSystemTabBar())
                            .modifier(HidesSystemTabBar())
                    }
                    .modifier(MiniBarFoot())
                    .modifier(HidesSystemTabBar())
                }
            }
            if Self.shows(.library, settings: settings, navigator: navigator) {
                Tab("Library", systemImage: "square.stack.fill", value: AppTab.library) {
                    NavigationStack(path: navigator.path(for: .library)) {
                        LibraryView().routeDestinations(each: HidesSystemTabBar())
                            .modifier(HidesSystemTabBar())
                    }
                    .modifier(MiniBarFoot())
                    .modifier(HidesSystemTabBar())
                }
            }
            // A tab like the others, its field at the top of the page, not
            // the search role's separate button, which is too fancy for a
            // plain tab.
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search) {
                NavigationStack(path: navigator.path(for: .search)) {
                    SearchView().routeDestinations(each: HidesSystemTabBar())
                        .modifier(HidesSystemTabBar())
                }
                .modifier(MiniBarFoot())
                .modifier(HidesSystemTabBar())
            }
        }
        // The sidebar in a wide iPad window; narrow, the tabs are TabRow.
        .tabViewStyle(.sidebarAdaptable)
        // No bottom accessory and no tab bar that shrinks on scroll, on iOS
        // 26 either: the song is on each tab's foot (MiniBarFoot). The
        // accessory is a glass capsule of its own, a second glass over the
        // block's, and a tab bar that shrank would leave the song hanging
        // over the room it left.
        .fullScreenCover(isPresented: $navigator.isNowPlayingPresented) {
            NowPlayingView()
        }
        // The usage counts (Stats, `screen`): the tab shown first, then each
        // one chosen, Now Playing's station name to Radio too. Here, with
        // the tabs, rather than in Navigator: signing out puts the tab back
        // on Home after the tabs have gone, and that is no visit to Home.
        .countsOnce { Stats.track(.screen, ["name": self.navigator.tab.statsName]) }
        .onChange(of: navigator.tab) { _, tab in
            Stats.track(.screen, ["name": tab.statsName])
        }
        // While Now Playing covers the tabs it presents this sheet itself
        // (a view already presenting cannot present another); here it
        // waits, so the two never both try.
        .sheet(item: Binding(get: { self.navigator.isNowPlayingPresented ? nil : self.navigator.addToPlaylist },
                             set: { self.navigator.addToPlaylist = $0 })) { request in
            AddToPlaylistSheet(tracks: request.tracks)
        }
        .sheet(item: Binding(get: { self.navigator.isNowPlayingPresented ? nil : self.navigator.playOn },
                             set: { self.navigator.playOn = $0 })) { request in
            PlayOnSheet(request: request)
        }
    }
}

/// The system's tab bar away, on every page of a tab: its visibility is a
/// page's own, so a page pushed without this would bring it back under
/// Hemony's (TabRow). And the room for Hemony's own foot (MiniBarFoot)
/// in the page's own safe area, so its List or ScrollView ends clear of it.
private struct HidesSystemTabBar: ViewModifier {
    @Environment(\.miniBarFootHeight) private var footHeight

    func body(content: Content) -> some View {
        content
            .toolbarVisibility(.hidden, for: .tabBar)
            .safeAreaPadding(.bottom, footHeight)
            // The scroll indicator ends at the block's top, not at the
            // fade's: the fade's reach is in the room above for the rows
            // alone, and the indicator that stopped short of the block
            // looked wrong. The
            // shelves' own indicators are hidden (Tiles.swift), so this
            // touches only the page's.
            .contentMargins(.bottom, -min(MiniPlayerTabFoot.reach, footHeight), for: .scrollIndicators)
    }
}
#endif
