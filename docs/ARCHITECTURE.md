# Hemony: how it is built

A music app for your own server: Jellyfin, Emby, Navidrome and other
Subsonic servers, and Plex. iPhone, iPad and Mac share one SwiftUI target.
Linux runs the same Swift under GTK 4 and libadwaita (`docs/LINUX.md`).

## Layout

| Path | What | Built and tested |
|---|---|---|
| `HemonyKit/` | Swift package, Foundation only, Swift 6 strict. Server clients, the library index, the radio, the mixes, lyrics, castv2 and UPnP. | On Linux: `dev/kit-test.sh` against `dev/jellyfin-test-server.sh` |
| `Hemony/` | The app for iPhone, iPad and Mac. iOS 18, macOS 15, Swift 5 mode, MainActor default isolation. The Mac is a native destination, not Catalyst. `Components/Platform.swift` holds what the two spell differently. | CI on macOS (`ci/app.sh`); a Mac over SSH (`docs/RELEASE.md`) |
| `HemonyWidget/` | The widget extension for all three Apple platforms. | With the app |
| `HemonyUITests/` | The screenshot walk in the Simulator, against the fake Jellyfin. | `ci/screenshots.sh` |
| `HemonySnapshots/` | The Mac app's main screens as pictures, for development. | Mac runner |
| `Linux/` | The Linux client: `App/` (Swift on GTK 4, libadwaita, GStreamer), `CGlue/` (C that Swift cannot call directly, MPRIS, SSDP), `data/` (icon, desktop entry). | `dev/linux-build.sh` |
| `Package.swift` | The Linux client's package. Its `shared` list names the files of `Hemony/` that Linux also compiles (stores, not screens). | |
| `project.yml` | XcodeGen. One target and bundle ID for iPhone, iPad and Mac. No .xcodeproj in git. | |
| `ci/` | What `.github/workflows/ci.yml` runs: `app.sh` (builds), `kit.sh` (kit tests against real servers), `screenshots.sh`, `sign.sh`, `redact.sh`. | |
| `dev/` | Test servers and their made-up library, kit tests, the Linux build and screenshot walk, the fake Jellyfin and its demo library (`demo/`), `grid-check.sh`. | |
| `docs/` | `RADIO.md`, `BRAND.md`, `SERVERS.md` (each server, call by call), `LINUX.md`, `RELEASE.md`, `PRIVACY.md`, `MULTI-SERVER.md`, `design/tells.md` and `design/SYSTEM.md` (rules for every screen), and more. | |

## Build and test

| Task | Command |
|---|---|
| Kit tests on Linux | `dev/jellyfin-test-server.sh`, then `dev/kit-test.sh` |
| Other test servers | `dev/navidrome-test-server.sh` (port 4533), `dev/emby-test-server.sh` (port 8097), `dev/plex-test-server.sh` |
| Linux client | `dev/linux-build.sh`, then `.build-linux/debug/Hemony` |
| Linux build with checks | `dev/linux-errors.sh` (errors only, then `QueueCheck` and `AccountCheck`) |
| 4-point grid | `dev/grid-check.sh` |
| Apple app | CI (`ci/app.sh`) or a Mac over SSH (`docs/RELEASE.md`) |

- The workflow file is generic and calls `ci/*.sh`. Change the scripts, not
  the workflow: the session's token may not push workflow files.
- This machine has no Xcode. Read Swift for `Hemony/` twice before pushing.
- A file in `Package.swift`'s `shared` list compiles on Linux too. Build
  Linux after changing one. A file that gains `import SwiftUI` leaves the
  list, or loses the import.
- Every test server is pinned. The test Jellyfin has user `test`/`test`
  and 358 made-up tracks in MP3, FLAC and M4A.
- `LRCLIBLiveTests` and `DemoServerLiveTests` run only with `LRCLIB_LIVE=1`
  or `DEMO_LIVE=1`.

## Rules

- **One queue.** `PlayQueue` holds the queue and all its rules on every
  client, from shuffle to the sleep timer.
  Each `AudioPlayer` is that class plus an engine: AVQueuePlayer, or
  GStreamer in `Linux/App/AudioPlayer.swift`. `Linux/App/QueueCheck.swift`
  tests the rules (`dev/linux-errors.sh`, `ci/kit.sh`).
- **Native first.** SwiftUI's own views and SF Symbols. Use iOS 18 and
  macOS 15 APIs plainly.
  Anything from 26 goes behind `if #available(iOS 26, *)` or `macOS 26`,
  with the older system's form beside it. `glassEffect` only where Apple's
  own apps use glass. UIKit only where SwiftUI has nothing (MPVolumeView,
  AVRoutePickerView). The wide window is the one thing drawn by hand.
- **The Arch** (`Hemony/Components/Theme.swift`, `docs/BRAND.md`,
  `docs/design/tells.md`):
  - `Theme.accent` is the only accent (Copper #A84A17 by day, Glow #FFB54D
    by night), `Theme.onAccent` on it.
  - One filled button per screen (`.buttonStyle(.prominent)`). Other
    actions are accent words (`.secondary`) or plain SF Symbols.
  - Titles in New York (`Font.serif(_:)`, bars through
    `Theme.styleNavigationBars`).
  - `SectionHeader` for a page's sections, `ListHeading` in a list,
    `Eyebrow` only for one small label per screen.
  - `Hairline` between things, no cards. `Theme.ground` under main screens.
    One radius, `Theme.Radius.artwork` (6 pt).
  - `ArchMark` for the mark, `StationArtwork` for a station. The arch only
    means a station, and only the one on air is lit. Mixes, albums and
    playlists stay square.
  - `RelativeDay` writes dates ("Played Thursday").
- **4-point grid.** Every distance and size is a multiple of 4
  (`Theme.Space`: 4, 8, 12, 16, 24, 32), on Linux too. A line that must
  differ says `grid-ok` and why.
- **Each platform's own guidelines.** Apple's HIG on Apple platforms,
  GNOME's on Linux. Comments say why.
- **English UI.** Strings as literals (`Text("Albums")`).
- **Swift you cannot compile.** Use plain, well-known API. Unsure a
  modifier exists on iOS 18? Use an older one or gate it. Never mark
  `@MainActor` by hand in the app (it is the default). Mark `nonisolated`
  what must run elsewhere. `Sendable` values from HemonyKit cross freely.
- **Ask the server, not its name.** `app.can(.lyrics)`,
  `library.can(.playlistReorder)` (`ServerCapability`). A server without a
  capability gets no control for it. Words name the server by kind:
  `library.serverKind` ("your Navidrome server").

## State

`HemonyApp` puts these in the environment, read with
`@Environment(X.self)`: `AppModel`, `Navigator`, `AppSettings`,
`LibraryStore`, `HistoryStore`, `AudioPlayer`, `RadioController`,
`MixStore`, `OfflineStore`, `HandoffStore`, `PanelState`.

- `AppModel.server` is the signed-in `any MusicServer`, also
  `LibraryStore.server`. `AppModel.accounts` lists saved accounts.
- `AppModel.shared` is the one model. CarPlay and intents can launch the
  app without a window, so they call `restore()` too.
- Offline (`OfflineStore.isOffline`), only downloaded songs play. A row
  asks `player.refusesOffline(track)` first; `TrackRow` dims the rest.

Starting things from any screen:

| To start | Call |
|---|---|
| an album | `player.play(tracks, startingAt: i, context: QueueContext(.album(album.id), title: album.name))` |
| shuffle | the same with `shuffled: true` |
| a station | `radio.start(.artist(key: artist.key, name: artist.name, id: artist.id))`, `radio.start(.track(id))`, `radio.start(station)` |
| a station's page | `navigator.open(.station(station))` |
| any page | `navigator.open(.album(album))` |
| Now Playing | `navigator.isNowPlayingPresented = true` |

### How the app uses the server

`MusicServer` (`HemonyKit/Sources/HemonyKit/Server/MusicServer.swift`) is
one protocol for every server. `docs/SERVERS.md` maps each call to each API.

| Owner | Uses |
|---|---|
| `AppModel` | `MusicServers.open(credentials)` at launch and sign-in, then hands the server to every store. `currentCapabilities()` once per launch. |
| `OnboardingView` | One address field; `MusicServers.detect` tries every candidate. Password, `QuickConnectSignIn`, `APIKeySignIn`, Plex sign-in. |
| `LibraryStore` | `allTracks`, `allAlbums`, `allArtists`, `playlists`, `genres`, `setFavorite(_:item:)`, `setRating`, playlist calls. |
| `AudioPlayer` | `streamURL(for:quality:playSessionID:)`; reports `.nowPlaying`, `.played`, `.left`, `.progress`, `.stopped`. |
| `RadioController` | `instantMix(from: MixSeed)` where `.instantMix`; `topSongs` where `.topSongs`. |
| `LyricsFinder` | `lyrics(for: track)` where `.lyrics`. |
| `OfflineStore` | `downloadURL(for:quality:)`, `downloadsAllowed()`. |
| Artwork | `artworkURL(_:maxPixelSize:)`. |

## Views

`Navigator.swift`'s `routeDestinations()` and `HemonyApp.swift` name them.

On iPhone, `MainTabView` holds the tabs and `MiniBarFoot`
(`NowPlaying/MiniPlayer.swift`) the mini player; the system tab bar is
hidden. `SettingsView(asWindow: true)` is the Mac's Settings window.

### Now Playing

The sleeve (`NowPlaying/SleeveRecord.swift`) sits over
`NowPlayingGround` (`NowPlaying/NowPlayingGround.swift`).

Normally the album side turns as a record (`TurntableSide`, math in
`NowPlaying/TurntableMeasures.swift`, at most 30 fps, only while visible
and playing). With Reduce Motion, Low Power Mode or
`AppSettings.spinRecord` off, a still `CoverWall` replaces it.

### A station's page

`StationDetailView` shows what the station would play. It asks
`radio.preview(station, randomSeed:)` for 25 songs; Play is
`radio.start(station, preview: picks, from: i)`.

- The seed is `radio.pageSeed(for:)`, stable while the app runs. New
  Picks calls `radio.drawPageSeed(for:)`.
- `shownPages` keeps the shown list until the dial or the library
  changes.

## The wide window

iPad at regular width and the Mac (`\.isWide`) get Linux's window instead
of tabs: `App/WideShell.swift`, drawn by hand to match Linux's
`MainWindow.swift` one to one. Native wins only where the OS has its own
place: the Mac menu bar, the toolbar search field, the logo by the traffic
lights.

| Part | Size | Code |
|---|---|---|
| Places (sidebar) | 240 left; folds below 900 wide | `App/WideShell.swift` |
| Page | NavigationStack on `navigator.widePath`; one search field (⌘F) | |
| Panel (queue or lyrics) | 360 right; overlays below 1280 | `NowPlaying/PanelView.swift`, `PanelState` (shared) |
| Bar | 88 at the foot | `NowPlaying/PlayerBar.swift`, `DesktopMeasures` (shared) |
| Full Player | a room over places and page (`\.inRoom`) | `NowPlayingView` |

Wide pages are built from `Components/WidePage.swift` and
`Components/Tiles.swift`.

## Accounts

Any number of accounts, any number on at once as one library
(`docs/MULTI-SERVER.md`).

- `Accounts` (`Hemony/App/Accounts.swift`, shared) on HemonyKit's
  `SavedAccounts`. The keychain holds `credentials` (the session signed in)
  and `accounts` (the list). Linux uses the keyring the same way. Which
  are on: UserDefaults `accountsOn` (`AccountTag`s, no secrets).
- `AccountFiles.adoptLegacy` migrates a single old session. A list that
  could not be read is never overwritten.
- Per account (`OfflinePaths.account`): session, library cache, downloads,
  history, recent stations, the radio's outside answers. Shared:
  `AppSettings`.
- `AppModel.setAccount` turns one on after `AccountStores.reach` (10 s at
  most). One on: its own server, bare ids. Several: a `MergedServer`, ids
  tagged in memory and bare on disk (`AccountIDs`).
  `AccountStores.reopen` swaps in place. The last account on cannot go off.
- Tests: `SavedAccountsTests`; Linux `AccountCheck`.

## Handoff

A device's play state lives on the user's own server as `PlayState`
(`HemonyKit/Sources/HemonyKit/Server/PlayState.swift`): queue, position,
device, station. `MusicServer.savePlayState` and `playState` store it: on
Jellyfin in DisplayPreferences for the client `Jukebox`, on Subsonic as
the play queue. `PlayStateTests` covers both.

- `HandoffStore` (`Hemony/Player/HandoffStore.swift`, shared) saves on
  every change and every 30 s while playing, and reads every 15 s. On
  quit and sign-out it saves as left off (`leaveOff`).
- On Jellyfin the source device stops when it next reads
  (`PlayState.takenAt`, `PlayState.deviceToStop`). Subsonic keeps no such
  record.
- One `PlayState` per user: two devices playing at once overwrite each
  other.

## Play On

The AirPlay glyph opens one list: this device, Chromecasts, Sonos rooms
(Linux: any UPnP renderer), other Jellyfin or Emby clients, a Subsonic
server's jukebox. It looks for devices only while open.

- `Hemony/Player/PlayOn.swift` (shared). The queue stays the truth. A
  `RemotePlayer` takes the current song and, up to `capacity`, the ones
  after. The queue polls once a second and follows.
- Chromecast: HemonyKit's `CastSession` speaks castv2 directly, no Google
  SDK. Linux over GIO TLS and Avahi (`Linux/App/Cast.swift`), Apple over
  Network and Bonjour (`Hemony/Player/CastNetwork.swift`).
- Sonos and UPnP: `HemonyKit/Sources/HemonyKit/Cast/UPnP.swift`,
  `Hemony/Player/UPnPPlay.swift` (shared). Apple finds Sonos by Bonjour
  (`Hemony/Player/SonosNetwork.swift`); Linux by Avahi and SSDP
  (`Linux/App/UPnP.swift`, `Linux/CGlue/ssdp.c`).
- `PlayOn.last` rejoins a UPnP speaker still playing at launch
  (`PlayQueue.rejoinSpeaker`). `PlayOn.kept` stores up to eight devices
  for `PlayOnIntent`. `PlayOnSheet` serves "Play On…" in menus.
- Hemony as a target: on Jellyfin and Emby (`.remoteControl`) every client
  keeps a websocket open (`Hemony/Player/RemoteControl.swift`, shared).
- While music plays elsewhere the iPhone plays silence
  (`Hemony/Player/SilentKeepAwake.swift`) to stay running.
- Handed URLs carry the account's token. Plex gets a cast token
  (`prepareCast`). A server that signs in with the password itself gets no
  Play On (`PlayOn.sendsPassword`). See `docs/PRIVACY.md`.
- Tests: `PlayOnTests`, `CastProtocolTests`, `UPnPTests`,
  `RemoteControlTests`; Linux `HEMONY_CHECK=cast`, `HEMONY_CHECK=upnp`
  (against `dev/fake-upnp-renderer.py`), `HEMONY_CHECK=remote`.

## Playback features

- **Scrobbling** is the server's job, from the playback reports. The radio
  gets similarity from ListenBrainz and MusicBrainz (`docs/RADIO.md`).
- **Not counted.** HemonyKit's `NotCounted` holds the rule
  (`NotCountedTests`); `Hemony/Player/NotCountedStore.swift` (shared)
  exposes it as `player.notCounted`. Marks are per account
  (`notCounted.<account>`); Private Listening is per device. The one check
  is `PlayQueue.counts`: a play that does not count sends no report and
  writes no history.
- **Lyrics.** `LyricsFinder` asks the server, then LRCLIB (`/api/get`,
  then `/api/search`, never more than 3 s off in length). `LyricsCache`
  keeps hits 90 days, misses 3. `LyricsFinder.hasNone` hides the button.
- **Sleep timer** in `PlayQueue`: a deadline checked on the player's own
  ticks (`NowPlaying/SleepTimerMenu.swift`).
- **Crossfade.** `PlayQueue.crossfadeLevel` in `level(for:)`, one engine,
  no overlap. `PlayQueue.crossfades` skips consecutive album tracks. No
  equalizer: AVPlayer taps only progressive streams, not HLS.
- **Play with nothing loaded** (desktop Play key and Space):
  `HandoffStore.playWithNothingLoaded`. Not on iPhone and iPad remote
  commands (`Hemony/Player/RemoteCommands.swift`): Apple's HIG lets a
  headset resume, never start. The Linux desktop entry has
  `hemony --play-station`.

## CarPlay

`Hemony/CarPlay/CarPlayScene.swift`, Apple's templates. Tabs Home, Radio,
Library. Every tap uses the phone's calls (`player.play`,
`playMix`, `radio.start`). Lists follow stores through
`withObservationTracking`. The scene manifest in project.yml names only the car's role.
Entitlement: `docs/RELEASE.md`.

## Siri and Shortcuts

`Hemony/Intents/`.

- `SiriMedia.swift`: SiriKit `INPlayMediaIntent`, handled in the app
  through `HemonyAppDelegate`. `Voice.find` searches the library.
- `MusicIntents.swift`: App Intents. `MusicEntity` queries the library
  in memory.
- `Voice` calls the same methods as the screens and waits for
  `AppModel.shared` to restore. Nothing is donated or indexed.

## The widget

`HemonyWidget/`, one target for iPhone, iPad and Mac.

- Small, Medium, lock screen, and `YourStationControl` (`ControlWidget`).
- Buttons are `Hemony/Intents/WidgetIntents.swift`, compiled into both
  targets, performed by the app.
- `Hemony/App/WidgetDoors.swift` writes `Hemony/App/WidgetSnapshot.swift`
  into the App Group `group.com.tijmen.Jukebox`, then calls
  `WidgetCenter.reloadAllTimelines`. The widget never calls the server or
  holds credentials.
- Mac: `HemonyWidget/HemonyWidget-macOS.entitlements` and
  `Hemony/Hemony-macOS.entitlements` share the group. Buttons use
  `openAppWhenRun`.
- Portal steps: `docs/RELEASE.md`.

## Servers

- **Jellyfin.** Requests carry `Authorization: MediaBrowser
  Client="Hemony", Device="…", DeviceId="…", Version="…", Token="…"`. Times
  are ticks (10 000 000 per second).
- **Emby** uses `JellyfinClient` and `JellyfinServer` with `isEmby` where
  they differ.
- **Plex.** `HemonyKit/Sources/HemonyKit/Plex/`: `PlexServer` and
  `PlexSignIn` (plex.tv in the browser). The token is `ServerSecret.plexToken`; `PlexReach` picks
  whichever saved address answers. No HLS. Off on Plex: handoff, server
  mixes, similar artists, top songs, Normalize Volume, ratings.

## Usage counts

`Hemony/App/Stats.swift` sends anonymous counts, off in Settings ›
Privacy. Events: `docs/STATS.md`.
