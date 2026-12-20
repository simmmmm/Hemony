# Architecture

## Layout

- `HemonyKit/`: Swift package, Foundation only, Swift 6 strict, tested on Linux.
- `Hemony/`: iPhone, iPad and Mac app. iOS 18, macOS 15, Swift 5 mode, MainActor by default. Mac is native, not Catalyst; `Components/Platform.swift` holds the differences.
- `HemonyWidget/`: Widget extension, all three Apple platforms.
- `HemonyUITests/`: Simulator screenshot walk against the fake Jellyfin.
- `Linux/`: `App/` (GTK 4, libadwaita, GStreamer), `CGlue/` (MPRIS, SSDP), `data/`. See `docs/LINUX.md`.
- `Package.swift`: Linux package. `shared` lists the `Hemony/` files Linux compiles too.
- `project.yml`: XcodeGen, one target and bundle ID for all Apple platforms. No .xcodeproj in git.
- `ci/`: Scripts the workflow calls: `app.sh`, `kit.sh`, `screenshots.sh`, `sign.sh`, `redact.sh`.
- `dev/`: Test servers, kit tests, Linux build, fake Jellyfin and `demo/`, `grid-check.sh`.

## Build and test

- Kit: `dev/jellyfin-test-server.sh`, then `dev/kit-test.sh`. Also `dev/navidrome-test-server.sh` (4533), `dev/emby-test-server.sh` (8097), `dev/plex-test-server.sh`.
- Linux: `dev/linux-build.sh`, then `.build-linux/debug/Hemony`. `dev/linux-errors.sh` adds `QueueCheck`, `AccountCheck`.
- Apple: CI (`ci/app.sh`) or a Mac over SSH (`docs/RELEASE.md`).
- Change `ci/*.sh`, not the workflow file: the session token cannot push workflows.
- No Xcode here. Read `Hemony/` Swift twice before pushing.
- A `shared` file compiles on Linux: build Linux after changing one. It cannot import SwiftUI.
- Test servers are pinned. Test Jellyfin: user `test`/`test`, 358 made-up tracks.
- `LRCLIBLiveTests`, `DemoServerLiveTests` need `LRCLIB_LIVE=1` or `DEMO_LIVE=1`.

## Rules

- `PlayQueue` holds the queue and all its rules on every client. Each `AudioPlayer` adds an engine (AVQueuePlayer, or GStreamer in `Linux/App/AudioPlayer.swift`). `Linux/App/QueueCheck.swift` tests the rules.
- SwiftUI views and SF Symbols first. iOS/macOS 26 APIs behind `if #available`, with the older form beside. `glassEffect` only where Apple's apps use glass. UIKit only for `MPVolumeView`, `AVRoutePickerView`.
- Style: `Theme.swift`, `docs/BRAND.md`, `docs/design/`. The arch (`StationArtwork`) means a station only.
- Every distance is a multiple of 4 (`Theme.Space`). An exception says `grid-ok` and why.
- Don't mark `@MainActor` in the app (default). Mark `nonisolated` what runs elsewhere.
- Ask capabilities, not server names: `app.can(.lyrics)`, `library.can(.playlistReorder)`. No capability, no control. Text names the kind: `library.serverKind`.

## State

`HemonyApp` injects `AppModel`, `Navigator`, `AppSettings`, `LibraryStore`, `HistoryStore`, `AudioPlayer`, `RadioController`, `MixStore`, `OfflineStore`, `HandoffStore`, `PanelState`.

- `AppModel.shared` is the one model; CarPlay and intents call `restore()` without a window.
- `AppModel.server` is `any MusicServer` (`HemonyKit/.../Server/MusicServer.swift`); `docs/SERVERS.md` maps each call per server.
- Offline, `player.refusesOffline(track)` gates a row; `TrackRow` dims.

## Views

`Navigator.routeDestinations()` lists them. iPhone: `MainTabView` and `MiniBarFoot`. Now Playing: `SleeveRecord` over `NowPlayingGround`; the record spins (`TurntableSide`, 30 fps max, only visible and playing) unless Reduce Motion, Low Power or `AppSettings.spinRecord` off, then `CoverWall`.

Station page: `radio.preview(station, randomSeed: radio.pageSeed(for:))`, 25 songs. New Picks: `radio.drawPageSeed(for:)`.

## The wide window

iPad regular width and Mac (`\.isWide`) use `App/WideShell.swift`, matching Linux's `MainWindow.swift`. Native only for the Mac menu bar, toolbar search and the logo by the traffic lights.

Sidebar 240 (folds below 900), panel 360 (`PanelState`, overlays below 1280), bar 88 (`DesktopMeasures`), Full Player over both (`\.inRoom`).

## Accounts

`docs/MULTI-SERVER.md`. `Accounts` (shared) on `SavedAccounts`. Keychain (keyring on Linux): `credentials`, `accounts`. UserDefaults `accountsOn`, no secrets. A list that could not be read is never overwritten. Per account (`OfflinePaths.account`): session, cache, downloads, history, stations. Several on: `MergedServer`, ids tagged in memory, bare on disk (`AccountIDs`). The last account on cannot go off.

## Handoff

`PlayState` on the user's server (Jellyfin DisplayPreferences for client `Jukebox`; Subsonic play queue). `HandoffStore` saves on change and every 30 s playing, reads every 15 s, saves as left off on quit. On Jellyfin the source stops on its next read (`deviceToStop`). One state per user: two devices playing overwrite each other.

## Play On

One list from the AirPlay glyph: this device, Chromecast, Sonos (Linux: any UPnP renderer), Jellyfin/Emby clients, Subsonic jukebox. Searches only while open.

- `Hemony/Player/PlayOn.swift` (shared). The queue stays the truth; a `RemotePlayer` takes up to `capacity` songs and is polled each second.
- Chromecast: `CastSession`, castv2 directly, no Google SDK.
- UPnP: `Cast/UPnP.swift`, `UPnPPlay.swift`. Discovery: Bonjour on Apple, Avahi and SSDP on Linux.
- As a target on Jellyfin/Emby: `RemoteControl.swift` websocket.
- iPhone plays silence to stay awake (`SilentKeepAwake.swift`).
- URLs carry the account token; Plex a cast token. Password-only servers get no Play On (`PlayOn.sendsPassword`). `docs/PRIVACY.md`.
- Linux checks: `HEMONY_CHECK=cast|upnp|remote`.

## Playback

- Scrobbling is the server's job.
- Not counted: `NotCounted` rule, checked once in `PlayQueue.counts`: no report, no history.
- Lyrics: server, then LRCLIB (length within 3 s). Hits cached 90 days, misses 3.
- Crossfade: one engine, no overlap, skipped between consecutive album tracks. No equalizer: AVPlayer can't tap HLS.
- Play key with nothing loaded starts a station on desktop only (`HandoffStore.playWithNothingLoaded`); iOS remote commands only resume.

## CarPlay and Siri

- CarPlay: `CarPlay/CarPlayScene.swift`, templates, same calls as the phone.
- Siri: `Intents/SiriMedia.swift` (`INPlayMediaIntent`), `MusicIntents.swift` (App Intents). Nothing donated.

## The widget

Buttons in `Intents/WidgetIntents.swift`, run by the app. `WidgetDoors.swift` writes `WidgetSnapshot` to App Group `group.com.tijmen.Jukebox`. The widget never calls the server. Entitlements and portal steps: `docs/RELEASE.md`.

## Servers

- Jellyfin: `Authorization: MediaBrowser Client="Hemony", ...`; times in ticks (10 000 000/s). Emby: same client, `isEmby`.
- Plex: `PlexServer`, `PlexSignIn`, `PlexReach`. No HLS, handoff, server mixes, similar artists, top songs, Normalize Volume or ratings.
- Usage counts: `App/Stats.swift`, events in `docs/STATS.md`.
