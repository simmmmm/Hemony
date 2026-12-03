// The listener's choices, kept in UserDefaults: streaming quality on Wi-Fi
// and on the mobile network and whether it steps down on a slow one,
// loudness normalisation, crossfade, the Last.fm key, how
// adventurous the radio is, whether lyrics are looked up online, whether Now
// Playing's record spins, whether the music last played waits in the player
// at launch, whether the anonymous usage counts are sent, how songs are
// downloaded (Settings › Downloads), and which pages the sidebar and the tabs
// show (Settings › Pages). Observable, so a change shows at once.
// A change of a choice is itself counted (Stats, `setting_changed`): its
// name and its new value, which are Jukebox's own words, never the key.

import Foundation
import JukeboxKit
import Observation

@Observable
final class AppSettings {
    /// Also the player's volume and Don't Count Plays (PlayQueue).
    let defaults: UserDefaults

    var wifiQuality: StreamQuality {
        didSet {
            defaults.set(wifiQuality.rawValue, forKey: Keys.wifiQuality)
            if wifiQuality != oldValue { Stats.track(.settingChanged, ["name": "wifi_quality", "value": wifiQuality.rawValue]) }
        }
    }

    var cellularQuality: StreamQuality {
        didSet {
            defaults.set(cellularQuality.rawValue, forKey: Keys.cellularQuality)
            if cellularQuality != oldValue { Stats.track(.settingChanged, ["name": "cellular_quality", "value": cellularQuality.rawValue]) }
        }
    }

    /// Adjust to the Connection: the quality above is the target, and the
    /// next songs stream lower while the network is too slow for it
    /// (QualitySteps). A checkbox turns it off.
    var adjustsToConnection: Bool {
        didSet {
            defaults.set(adjustsToConnection, forKey: Keys.adjustsToConnection)
            if adjustsToConnection != oldValue {
                Stats.track(.settingChanged, ["name": "adjust_to_connection", "value": Stats.onOff(adjustsToConnection)])
            }
        }
    }

    /// Play every track at the loudness Jellyfin measured (10.9+), so a
    /// quiet old record and a loud new one sit side by side on the radio.
    var normalizeVolume: Bool {
        didSet {
            defaults.set(normalizeVolume, forKey: Keys.normalizeVolume)
            if normalizeVolume != oldValue { Stats.track(.settingChanged, ["name": "normalize", "value": Stats.onOff(normalizeVolume)]) }
        }
    }

    /// Enhance Radio: on, the radio asks Last.fm who sounds like whom and
    /// MusicBrainz and AcousticBrainz how each song sounds; off, it calls
    /// none of them, with no key, Jukebox's or the listener's, and plays
    /// from the library alone. One choice for both, Last.fm and the rest
    /// on or both off, named briefly during onboarding. On by default, and
    /// asked once after signing in (Better Radio). What they said before
    /// stays on disk.
    var enhanceRadio: Bool {
        didSet {
            defaults.set(enhanceRadio, forKey: Keys.enhanceRadio)
            // Set anywhere (Settings, Better Radio): the choice is made.
            radioChoiceMade = true
            if enhanceRadio != oldValue {
                Stats.track(.settingChanged, ["name": "enhance_radio", "value": Stats.onOff(enhanceRadio)])
            }
        }
    }

    /// The listener has said yes or no to Enhance Radio: in Better Radio,
    /// after signing in, or with the switch in Settings. Until then Better
    /// Radio is shown, once.
    var radioChoiceMade: Bool {
        didSet { defaults.set(radioChoiceMade, forKey: Keys.radioChoiceMade) }
    }

    /// Jukebox's own Last.fm key, built in, so the radio knows who sounds
    /// like whom on every device without a key typed into each. Never in git: ci/app.sh puts it in the Info.plist from the
    /// runner's file, dev/linux-build.sh in Linux/App/AppKeys.swift from
    /// .env (docs/RADIO.md, Last.fm's key). Empty in a build without one.
    #if os(Linux)
    static let appLastFMKey = lastFMAppKey
    #else
    static let appLastFMKey = (Bundle.main.object(forInfoDictionaryKey: "LastFMAppKey") as? String ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    #endif

    /// The listener's Last.fm name, optional: with it the radio's clock
    /// reads their scrobbles from day one (docs/RADIO.md, "Scrobbles").
    /// Read only; empty: none. Never sent to Stats.
    /// The account's own, as its history is: two people on one server
    /// each have their own scrobbles, and Your Station is the one signed
    /// in's (Accounts.swift).
    var lastFMUser: String {
        didSet { defaults.set(lastFMUser, forKey: Keys.accountLastFMUser(account)) }
    }

    /// The account signed in, whose Last.fm name `lastFMUser` is: set when
    /// the radio opens an account, before it asks for the name. Nil
    /// signed out.
    var account: ServerCredentials? = nil {
        didSet { lastFMUser = Self.storedLastFMUser(in: defaults, of: account) }
    }

    /// The account's name; one kept for the device, from before each
    /// account had its own, goes to the first account signed in.
    private static func storedLastFMUser(in defaults: UserDefaults, of account: ServerCredentials?) -> String {
        let key = Keys.accountLastFMUser(account)
        if account != nil, defaults.object(forKey: key) == nil, let device = defaults.string(forKey: Keys.lastFMUser) {
            defaults.set(device, forKey: key)
            defaults.removeObject(forKey: Keys.lastFMUser)
        }
        return defaults.string(forKey: key) ?? ""
    }

    /// When an album, a playlist or a mix ends, play on with a station from
    /// its last track, as Music's Autoplay does.
    var autoplay: Bool {
        didSet {
            defaults.set(autoplay, forKey: Keys.autoplay)
            if autoplay != oldValue { Stats.track(.settingChanged, ["name": "autoplay", "value": Stats.onOff(autoplay)]) }
        }
    }

    /// Crossfade, in seconds, one of `crossfades`; 0 off, as it starts.
    /// To keep the number of controls down, it is one choice in Settings ›
    /// Playback and nothing in Now Playing. The queue
    /// fades (PlayQueue.crossfadeLevel), never within an album.
    var crossfade: Int {
        didSet {
            defaults.set(crossfade, forKey: Keys.crossfade)
            if crossfade != oldValue { Stats.track(.settingChanged, ["name": "crossfade", "value": crossfade == 0 ? "off" : "\(crossfade)"]) }
        }
    }

    /// Settings' lengths for Crossfade, in seconds; 0 is Off.
    static let crossfades = [0, 2, 4, 6, 8, 12]

    /// The radio's dial, 0 familiar … 1 adventurous.
    var adventurousness: Double {
        didSet { defaults.set(adventurousness, forKey: Keys.adventurousness) }
    }

    /// When the server has no lyrics for a song, look on LRCLIB. On unless
    /// the listener turns it off: most libraries have no lyrics of their
    /// own.
    var findLyricsOnline: Bool {
        didSet {
            defaults.set(findLyricsOnline, forKey: Keys.findLyricsOnline)
            if findLyricsOnline != oldValue { Stats.track(.settingChanged, ["name": "find_lyrics_online", "value": Stats.onOff(findLyricsOnline)]) }
        }
    }

    /// Now Playing moves: its record's label turns while music plays and
    /// the album's grooves under the page move on with each song (sketch
    /// D2, NowPlayingGround.swift). On unless the listener turns it off;
    /// off, the page is still (sketch D1, the wall), as it is anyway in Low
    /// Power Mode and under Reduce Motion: D1 for reduced motion and saving
    /// battery, D2 otherwise. The record turns like one on a turntable, and
    /// this switch is there in case the battery becomes a concern.
    var spinRecord: Bool {
        didSet {
            defaults.set(spinRecord, forKey: Keys.spinRecord)
            if spinRecord != oldValue { Stats.track(.settingChanged, ["name": "spin_record", "value": Stats.onOff(spinRecord)]) }
        }
    }

    /// At launch, the music last played (here, or left off on another
    /// device) waits in the player, paused, rather than in Home's notice
    /// (HandoffStore). On by default, with a switch in Settings.
    var resumeOnLaunch: Bool {
        didSet {
            defaults.set(resumeOnLaunch, forKey: Keys.resumeOnLaunch)
            if resumeOnLaunch != oldValue { Stats.track(.settingChanged, ["name": "resume_on_launch", "value": Stats.onOff(resumeOnLaunch)]) }
        }
    }

    /// Settings' Share Anonymous Usage (Stats, docs/STATS.md): on unless the
    /// listener turns it off. The app sets no cookie and keeps no id for them, so
    /// nothing is asked first; the switch is the way out.
    var shareUsage: Bool {
        didSet {
            // Turned off: counted once, before it is written, while counting
            // is still on (Stats.on reads the defaults); nothing after it.
            // Turned on is not counted.
            if oldValue, !shareUsage { Stats.track(.settingChanged, ["name": "share_usage", "value": "off"]) }
            defaults.set(shareUsage, forKey: Keys.shareUsage)
        }
    }

    /// Settings › Downloads › Keep Songs I Play: what is played often or
    /// lately stays on the phone, up to `keepLimitGB` (OfflineStore, through
    /// JukeboxKit's KeepPolicy). On, at 5 GB, unless turned off. Off, what
    /// it alone held goes.
    /// Read as `shareUsage` is, so a launch argument ("-keepSongs NO") turns
    /// it off too.
    var keepSongs: Bool {
        didSet {
            defaults.set(keepSongs, forKey: Keys.keepSongs)
            if keepSongs != oldValue { Stats.track(.settingChanged, ["name": "keep_songs", "value": Stats.onOff(keepSongs)]) }
        }
    }

    /// How much the keep may hold, in gigabytes: one of `keepLimits`.
    var keepLimitGB: Int {
        didSet { defaults.set(keepLimitGB, forKey: Keys.keepLimitGB) }
    }

    /// The quality songs are downloaded in, chosen ones and kept ones alike.
    /// High (AAC at 256 kbit/s) by default: a file the phone keeps is space
    /// it does not have, and an original can be ten times the size.
    var downloadQuality: DownloadQuality {
        didSet { defaults.set(downloadQuality.rawValue, forKey: Keys.downloadQuality) }
    }

    /// Downloads may use the mobile network (a hotspot, Low Data Mode too).
    /// Off by default: they wait for Wi-Fi.
    var downloadOverCellular: Bool {
        didSet { defaults.set(downloadOverCellular, forKey: Keys.downloadOverCellular) }
    }

    /// A page with a switch in Settings › Pages, in the sidebar's order, by
    /// the places' names in the usage counts. Home has none: it is always
    /// there, so with every page off the app is as minimal as it gets.
    /// A plain value, of no actor, as
    /// DesktopMeasures' are: SwiftUI's lists and Sets take it anywhere.
    nonisolated enum Page: String, CaseIterable, Sendable {
        case radio
        case albums, artists, songs, playlists, favorites, genres
        case recentlyAdded = "recently_added"
        case downloaded
        /// The playlists themselves, under the sidebar's kinds.
        case sidebarPlaylists = "sidebar_playlists"

        /// One of the library's kinds: the iPhone's Library tab has it.
        var isLibraryKind: Bool { self != .radio && self != .sidebarPlaylists }
    }

    /// The pages switched off. The ones off are kept rather than the ones
    /// on, so a page added later starts on. A page that is off leaves the
    /// sidebar and the tabs only: it stays reachable from Home and Search.
    var hiddenPages: Set<Page> {
        didSet {
            defaults.set(hiddenPages.map(\.rawValue).sorted(), forKey: Keys.hiddenPages)
            for page in hiddenPages.symmetricDifference(oldValue) {
                Stats.track(.settingChanged, ["name": "page_\(page.rawValue)", "value": Stats.onOff(!hiddenPages.contains(page))])
            }
        }
    }

    func shows(_ page: Page) -> Bool { !hiddenPages.contains(page) }

    func setShows(_ page: Page, _ shown: Bool) {
        if shown { hiddenPages.remove(page) } else { hiddenPages.insert(page) }
    }

    /// Any page but Home on: the wide window has its sidebar. Every one off,
    /// only Home is left and the sidebar goes.
    var showsAnyPage: Bool { Page.allCases.contains(where: shows) }

    /// Any of the library's kinds on: the iPhone has its Library tab.
    var showsLibrary: Bool { Page.allCases.contains { $0.isLibraryKind && shows($0) } }

    /// Settings' sizes for the keep, in gigabytes.
    static let keepLimits = [1, 2, 5, 10, 20]

    /// The keep's limit in bytes, as the system counts storage (a gigabyte
    /// is a thousand million bytes in Settings › General › iPhone Storage).
    var keepLimitBytes: Int64 { Int64(keepLimitGB) * 1_000_000_000 }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        wifiQuality = StreamQuality(rawValue: defaults.string(forKey: Keys.wifiQuality) ?? "") ?? .original
        cellularQuality = StreamQuality(rawValue: defaults.string(forKey: Keys.cellularQuality) ?? "") ?? .normal
        adjustsToConnection = defaults.object(forKey: Keys.adjustsToConnection) as? Bool ?? true
        normalizeVolume = defaults.object(forKey: Keys.normalizeVolume) as? Bool ?? true
        // From the two switches before (Enhance Radio with Last.fm, and with
        // AcousticBrainz): one turned off by the listener starts this one
        // off, and either touched counts as a choice made (a switch's
        // value is written only when it is changed).
        let old = [Keys.useLastFM, Keys.useAcousticBrainz].compactMap { defaults.object(forKey: $0) as? Bool }
        enhanceRadio = defaults.object(forKey: Keys.enhanceRadio) as? Bool ?? !old.contains(false)
        radioChoiceMade = defaults.bool(forKey: Keys.radioChoiceMade) || defaults.object(forKey: Keys.enhanceRadio) != nil || !old.isEmpty
        // A key of the listener's own, from before: no longer used, and not
        // left lying in the settings.
        defaults.removeObject(forKey: Keys.lastFMAPIKey)
        lastFMUser = defaults.string(forKey: Keys.lastFMUser) ?? ""
        autoplay = defaults.object(forKey: Keys.autoplay) as? Bool ?? true
        adventurousness = defaults.object(forKey: Keys.adventurousness) as? Double ?? 0.35
        let crossfade = defaults.integer(forKey: Keys.crossfade)
        self.crossfade = Self.crossfades.contains(crossfade) ? crossfade : 0
        findLyricsOnline = defaults.object(forKey: Keys.findLyricsOnline) as? Bool ?? true
        spinRecord = defaults.object(forKey: Keys.spinRecord) as? Bool ?? true
        resumeOnLaunch = defaults.object(forKey: Keys.resumeOnLaunch) as? Bool ?? true
        // As Stats.on reads it: a launch argument ("-shareUsage NO") is a
        // string, which `as? Bool` would not read.
        shareUsage = defaults.object(forKey: Keys.shareUsage) == nil || defaults.bool(forKey: Keys.shareUsage)
        keepSongs = defaults.object(forKey: Keys.keepSongs) == nil || defaults.bool(forKey: Keys.keepSongs)
        let limit = defaults.integer(forKey: Keys.keepLimitGB)
        keepLimitGB = Self.keepLimits.contains(limit) ? limit : 5
        downloadQuality = DownloadQuality(rawValue: defaults.string(forKey: Keys.downloadQuality) ?? "") ?? .high
        downloadOverCellular = defaults.object(forKey: Keys.downloadOverCellular) as? Bool ?? false
        hiddenPages = Set((defaults.stringArray(forKey: Keys.hiddenPages) ?? []).compactMap(Page.init(rawValue:)))
    }

    /// The build has Jukebox's key: without one (GitHub's runners) there is
    /// no Enhance Radio to offer, in Settings or after signing in, and the
    /// radio is the library's alone.
    /// The screenshot walks' builds have no key (ci/app.sh): their launch
    /// argument `-showBetterRadio YES` shows the switch and Better Radio
    /// all the same, for the pictures. Nothing is asked of Last.fm then
    /// (`enhancesRadio` still wants the key).
    static var canEnhanceRadio: Bool {
        !appLastFMKey.isEmpty || UserDefaults.standard.bool(forKey: "showBetterRadio")
    }

    /// Enhance Radio on, answered, and a key to do it with: Last.fm,
    /// ListenBrainz and AcousticBrainz are asked only then
    /// (RadioController). On by default, yet nothing leaves before Better
    /// Radio (or the switch in Settings) has been answered: the radio
    /// starts at sign-in, while Better Radio is still on screen.
    var enhancesRadio: Bool { enhanceRadio && radioChoiceMade && !Self.appLastFMKey.isEmpty }

    private enum Keys {
        static let wifiQuality = "wifiQuality"
        static let cellularQuality = "cellularQuality"
        static let adjustsToConnection = "adjustsToConnection"
        static let normalizeVolume = "normalizeVolume"
        static let useLastFM = "useLastFM"
        static let useAcousticBrainz = "useAcousticBrainz"
        static let enhanceRadio = "enhanceRadio"
        static let radioChoiceMade = "radioChoiceMade"
        static let lastFMAPIKey = "lastFMAPIKey"
        static let lastFMUser = "lastFMUser"
        /// lastFMUser.<account>, as recentStations.<account> (AccountFiles).
        static func accountLastFMUser(_ account: ServerCredentials?) -> String {
            account.map { "\(lastFMUser).\(OfflinePaths.account(for: $0))" } ?? lastFMUser
        }
        static let adventurousness = "adventurousness"
        static let autoplay = "autoplay"
        static let crossfade = "crossfade"
        static let findLyricsOnline = "findLyricsOnline"
        static let spinRecord = "spinRecord"
        static let resumeOnLaunch = "resumeOnLaunch"
        static let shareUsage = Stats.key
        static let keepSongs = "keepSongs"
        static let keepLimitGB = "keepLimitGB"
        static let downloadQuality = "downloadQuality"
        static let downloadOverCellular = "downloadOverCellular"
        static let hiddenPages = "hiddenPages"
    }
}
