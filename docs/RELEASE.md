# Releasing Hemony

Hemony is free: no purchases, no ads, no account of ours. **Open** marks
what is still to do.

## The listing

No em dashes in store texts.

| Field | Value |
|---|---|
| Name (30) | Hemony for Jellyfin & Plex. **Open**: no trademark search yet. |
| Subtitle (30) | Radio, mixes and offline music |
| Category, price | Music; free in all countries |
| Support URL | `https://github.com/simmmmm/Hemony` |
| Privacy Policy URL | `https://github.com/simmmmm/Hemony/blob/main/docs/PRIVACY.md` |
| Copyright | 2026 simmmmm |
| Age rating | Every answer None or No: 4+ |
| Content Rights | No third-party content |
| Digital Services Act | Not a trader |
| Release | Manually release this version |

**Keywords** (100):
`navidrome,emby,subsonic,opensubsonic,airsonic,gonic,self-hosted,homelab,nas,flac,server,carplay`.
The Mac's ends in `jellyfin` instead of `carplay`. General words (player,
radio, offline) bring people without a server, so they stay out.

**Promotional text** (170):

> Play your own music from Jellyfin, Plex, Emby, Navidrome or any Subsonic
> server - with a radio that learns what you skip, mixes from your
> listening, and music offline.

**Description** (4000):

> Hemony plays the music on your own server: Jellyfin, Plex, Emby,
> Navidrome, or any server that speaks the Subsonic API. Type its address
> once; Hemony finds out which server it is.
>
> THE RADIO
> Start a station from any song, album, artist or genre, or let Your Station
> play from everything you love. It chooses from your own library, listens
> to what you skip and what you play to the end, and a dial goes from
> Familiar to Adventurous. Thumbs down, and you hear less like it.
>
> MIXES
> Home has playlists Hemony makes for you from what you play: moods named
> after their songs ("Rock & Shoegaze", "1990s Jazz"), On Repeat,
> Rediscover, Deep Cuts, New Arrivals, Loved Tracks, and a mix for each
> genre and decade of your library.
>
> NOW PLAYING
> The album's sleeve with its record half out, on a page that is the record
> itself, its grooves moving gently while it plays. Its colour comes from the
> cover. Synced lyrics, from your server or from LRCLIB.
>
> OFFLINE
> Download an album, a playlist or a mix. Hemony also keeps what you play
> most, up to a size you choose, so your favourite music plays without a
> network, the radio too.
>
> AND
> Favourites and playlists that stay in sync with your server. AirPlay,
> the lock screen and Control Center, Up Next. iPhone and iPad.
>
> Hemony has no account and no ads. What you play is never sent to us:
> Hemony counts, anonymously, starts and problems and on what kind of
> device, and the server that receives the counts reads a rough location
> (country and city) from the connection. Share Anonymous Usage in Settings
> turns that off. Lyrics you open that your server does not have are looked
> up at LRCLIB by the song's title, artist, album and length; Find Lyrics
> Online in Settings turns that off too. The radio asks ListenBrainz which artists
> and songs sound alike, by artist names, song titles and albums, MusicBrainz
> for each artist's genres, and AcousticBrainz how each song sounds; Enhance
> Radio in Settings turns all of it off.

The Mac's description differs in two places. Now Playing: "The album's
sleeve with its record half out, and Up Next or the lyrics beside it.
Synced lyrics, from your server or from LRCLIB." End of AND: "AirPlay, Up
Next. iPhone, iPad and Mac." **Open**: the same ending on the iPhone's once
the Mac ships.

## Screenshots

- Sizes: iPhone 1206 × 2622 (required), iPad 13" 2752 × 2064, Mac
  1440 × 900. PNG without alpha, at most ten each.
- Pushes to main or a branch ending in "walk" take development pictures on
  the self-hosted Mac runner (`HemonySnapshots/` for the Mac). They go to
  the screenshots branch: `mac-snap/`, or `branches/<name>/` until the
  branch is deleted.
- The store set: push `store-walk` (`ci/app.sh`). GitHub's Mac walks the
  Mac window (`MacScreenshotTests.swift`), an iPhone 17 Pro and a 13-inch
  iPad against the made-up library. Then `dev/store-shots.sh` copies the
  set into `build/appstore/{iphone,ipad,mac}/` in listing order and checks
  sizes.
- No text over the pictures (tells.md). **Open**: iPhone Lyrics and
  Settings › Downloads are missing.

## App Privacy

Collected: **Usage Data › Product Interaction** and **Location › Coarse
Location**. Not linked to identity, no tracking, purpose Analytics
([STATS.md](STATS.md)). Nothing else is collected: server login and music
stay between the device and the listener's server, and the third-party
lookups never reach the developer.

`Hemony/Resources/PrivacyInfo.xcprivacy` also declares **Diagnostics ›
Other Diagnostic Data**. **Open**: add it to the published label, and
check the label covers the Last.fm username and MetaBrainz lookups.

Sign In with Plex uses `WebAuthenticationSession` with callback scheme
`hemony`: no Info.plist key, entitlement or registered URL scheme.

`ITSAppUsesNonExemptEncryption` is false in project.yml (system HTTPS
only).

## App Review

Review notes:

> Hemony is a player for the user's own music server (Jellyfin, Navidrome
> or another Subsonic server). To review it, please sign in to Navidrome's
> public demo server:
>
> Server: demo.navidrome.org
> User name: demo
> Password: demo
>
> Then: Home shows mixes made from the library; Radio starts a station; any
> album, the record in Now Playing, Lyrics, Up Next with the station's
> dial. Downloads (an album's ↓ button) work against the demo server too.
>
> NSAllowsArbitraryLoads: many people run their music server at home over
> plain http on their own network (for example 192.168.1.10:8096); Hemony
> asks for the local network for the same reason. Some people reach their
> own server from outside over plain http too: before signing in to such an
> address the app warns that the password and what is played would travel
> unencrypted, with Cancel as the default, and marks the account "Not
> secure" in Settings.

Check first that the demo user can play and download.

## The Mac

Same target and bundle ID as the iPhone app (project.yml), so one App Store
record. `mac_upload=true` in `ci/app.sh`: a `[testflight]` run uploads the
Mac build after the iPhone's.

## CarPlay

`Hemony/CarPlay/CarPlayScene.swift`, entitlement
`com.apple.developer.carplay-audio` in `Hemony/Hemony-iOS.entitlements`,
CarPlay Audio on for the App ID `com.tijmen.Jukebox`.

- Export reads entitlements from the archive's signature, so `ci/app.sh`
  signs the archive ad hoc (`adhoc_sign`, `ci/sign.sh`).
- `carplay_signed` checks the push build, the archive and the ipa, and
  stops the upload without the entitlement.
- Test in Xcode's CarPlay simulator: I/O › External Displays › CarPlay.

## Siri

`com.apple.developer.siri` in `Hemony/Hemony-iOS.entitlements`, for
`Hemony/Intents/SiriMedia.swift`. On the App ID: Identifiers ›
com.tijmen.Jukebox › Capabilities › SiriKit › Save. `carplay_signed`
checks it too. The Mac has App Intents only.

## The widget

`com.tijmen.Jukebox.Widget` (`HemonyWidget/`) shares the App Group
`group.com.tijmen.Jukebox` with the app. Entitlements:
`Hemony/Hemony-iOS.entitlements`, `Hemony/Hemony-macOS.entitlements`,
`HemonyWidget/HemonyWidget.entitlements`,
`HemonyWidget/HemonyWidget-macOS.entitlements`.

**Open**, before the first upload with it, in Certificates, Identifiers &
Profiles:

1. Identifiers › + › App Groups: `group.com.tijmen.Jukebox`, "Hemony".
2. Identifiers › com.tijmen.Jukebox › App Groups on › Configure ›
   `group.com.tijmen.Jukebox` › Save.
3. Identifiers › + › App IDs › App: `com.tijmen.Jukebox.Widget`, "Hemony
   Widget", App Groups on with the group.
4. For the Mac: if the widget's App ID asks for a platform, add macOS.

Cloud signing makes the profiles at export. `widget_signed` checks the
widget in `PlugIns/`, the group in both signatures and the Mac sandbox, and
stops the upload without them.

## Play On

Chromecast runs on the app's own castv2 code
(`Hemony/Player/CastNetwork.swift`), no Google SDK. Info.plist:
`NSBonjourServices` `_googlecast._tcp` and
`NSLocalNetworkUsageDescription`. No entitlement.

## Builds

- **Every push** builds the iPhone and Mac apps, signed ad hoc. A red Mac
  build fails the run (`mac_gates=true`).
- **Main** then runs the screenshot walk. A commit message with
  `[testflight]` anywhere in it uploads to TestFlight instead.
- **Work branches** build only. Names ending in "walk" add screenshots;
  names ending in "-testflight" upload like main.
- **A push after a `[testflight]` push** on the same branch cancels the
  upload. Wait, or rerun: Actions › CI › Run workflow, "Upload to
  TestFlight".
- **Build number** is the run number and attempt (`312.1`, `312.2`).
  Re-running an older run fails for the Mac.
- **Fast loop**: a Mac builds over SSH and signs from a Terminal session on
  that Mac, since SSH cannot reach the keychain. Debug builds keep the
  sign-in in a file-based keychain (`Hemony/App/Keychain.swift`).
- **Last.fm key**: `ci/app.sh` reads `~/.config/hemony-ci/lastfm-app-key`.
  New runner: `mkdir -p ~/.config/hemony-ci`, the key alone in the file,
  `chmod 600`. GitHub's runners build without it.
- **Secrets**: the App Store Connect key goes to uploads only, GitHub's
  token to the screenshot push only.
- **XcodeGen** is pinned by version and sha256.

## Before submitting

1. Play the main build from TestFlight on a phone: Jellyfin and the
   Navidrome demo, a station, a download, airplane mode. Then the Mac.
2. Set `MARKETING_VERSION` in project.yml, one for all platforms
   (`dev/linux-build.sh` checks it).
3. Check the listing, screenshots, App Privacy, age rating and review
   notes in App Store Connect.

## Linux

1. `dev/linux-flatpak.sh release` attaches the Flatpak ([LINUX.md](LINUX.md))
   to the GitHub release `v<MARKETING_VERSION>`.
2. `dev/linux-appimage.sh release` attaches the AppImage.
3. Publish the draft release by hand. Each version is released once.

Add each release to `Linux/data/io.github.simmmmm.Jukebox.metainfo.xml`,
newest first, with the version of `Linux/App/Version.swift`:
`<release version="1.4" date="2026-11-25"/>`.
