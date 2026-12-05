# Releasing Hemony on the App Store

Hemony is free: no in-app purchases, no ads, no account of ours.
Everything App Store Connect asks for, ready to paste; what is still open is marked **Open**.

## The listing

**Name** (30 characters at most, unique on the App Store), proposed: Hemony
for Jellyfin & Plex (26). **Open**: whether Apple accepts other products'
names in the name field is not verified, and no trademark register has been
searched for Hemony. The name was free on the App Store, Flathub and
GitHub when it was chosen. The listing still says "Jukebox - Music player",
which search shows to people without a server.

**Subtitle** (30), proposed: Radio, mixes and offline music (30). With the
servers in the name, the subtitle says what the app does with them. The
listing still says "For Jellyfin, Plex & Navidrome"; before 30 November
2026 "Your music server, on the air", which did not say a server of one's
own is needed: many opened the app and went no further.

No em dashes in the store's texts.

**Category**: Music. Secondary: none.

**Price**: Free. All countries.

**Promotional text** (170, can change without review):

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

(**Open**: "iPhone, iPad and Mac" once the Mac ships, below.)
>
> Hemony has no account and no ads. What you play is never sent to us:
> Hemony counts, anonymously, which features are used and on what kind of
> device, and the server that receives the counts reads a rough location
> (country and city) from the connection. Share Anonymous Usage in Settings
> turns that off. Lyrics you open that your server does not have are looked
> up at LRCLIB by the song's title, artist, album and length; Find Lyrics
> Online in Settings turns that off too. The radio asks ListenBrainz which artists
> and songs sound alike, by artist names, song titles and albums, MusicBrainz
> for each artist's genres, and AcousticBrainz how each song sounds; Enhance
> Radio in Settings turns all of it off.

**Keywords** (100, comma-separated, no spaces needed):
`navidrome,emby,subsonic,opensubsonic,airsonic,gonic,self-hosted,homelab,nas,flac,server,carplay`
(95), proposed. Servers and what goes with them. No word from the name or
the subtitle is repeated, and the general ones (player, radio, library,
offline) are left out: they draw searches from people without a server.
The listing still has
`jellyfin,navidrome,subsonic,music server,self-hosted,radio,flac,offline,library,player,nas,plex,emby`.

**Support URL**: `https://github.com/simmmmm/Jukebox`.

**Privacy Policy URL**:
`https://github.com/simmmmm/Jukebox/blob/main/docs/PRIVACY.md`
([PRIVACY.md](PRIVACY.md); it answers once that file is on main).

**Copyright**: 2026 simmmmm.

**The Mac's description** differs in two paragraphs: Now Playing is "The
album's sleeve with its record half out, and Up Next or the lyrics beside
it. Synced lyrics, from your server or from LRCLIB.", and the last line of
AND is "AirPlay, Up Next. iPhone, iPad and Mac."

## In App Store Connect (16 November 2026)

Filled in and saved for the iPhone's and the Mac's version 1.0: the texts
above, the screenshots, the review notes, "Manually release this version",
subtitle and category, the age rating (4+), App Privacy's answers, the
price (free) and all 175 countries.

Also set (16 November 2026): Content Rights
"No, it does not contain, show, or access third-party content"; the
Digital Services Act "not a trader"; App Privacy published.

Version 1.0, build 163, was submitted for review on 16 November 2026, the
iPhone's and then the Mac's. Release is manual: once approved, each waits
to be released by hand. The
Mac's build was not played on a Mac before it went.

## Screenshots

- **Sizes**: iPhone 1206 × 2622 (the 17 Pro, the set App Store Connect
  requires; the Pro Max's 1320 × 2868 is an optional second set), iPad 13"
  2752 × 2064, Mac 1440 × 900. PNG without alpha, ten at most each.
- **While developing**: every push of main or of a branch ending in
  "walk" runs on the self-hosted Mac runner and gives pictures for development: the
  iPhone's and the iPad's walks in simulators, and the Mac's snapshots
  (`JukeboxSnapshots/`), the main screens drawn offscreen, dark and light,
  without the title bar and without touching the Mac's screen. On the
  screenshots branch in `mac-snap/`. A work branch's round is in
  `branches/<name>/`, gone at the next round once the branch is gone
  from origin; `store-walk`'s stays, the store's set comes from it. Kept
  forever, the folders grew the branch to 3 GB and its clone outlasted the
  push (22 November 2026).
- **The store's round**, only when asked for: a push of the
  branch `store-walk` (`ci/app.sh`), on GitHub's Mac, walks the Mac's own
  window (`MacScreenshotTests.swift`), an iPhone 17 Pro and the 13-inch
  iPad, against the made-up library, covers ours to use (20 November 2026).
- **The set**: `dev/store-shots.sh` picks it from that round into
  `build/appstore/{iphone,ipad,mac}/`, in the listing's order, and checks
  each size. Home with a station on the air first, then Now Playing, a
  station, an album, Up Next with the dial, Radio, the albums; the iPad
  and the Mac have Lyrics too.
- **Open**: the iPhone's Lyrics (the walk's song has none) and Settings ›
  Downloads are not in the set.
- **Text over the pictures**: none (tells.md).

## App Privacy (the questionnaire)

Published 16 November 2026.

- Do you or your third-party partners collect data from this app? **Yes.**
- Data types: **Usage Data → Product Interaction** and **Location → Coarse
  Location** (the server reads a country and a city from the address of
  each count). For both:
  - Linked to the user's identity? **No.** (No account, no device id, no
    address kept: docs/STATS.md.)
  - Used for tracking? **No.**
  - Purposes: **Analytics.**
- Everything else: **not collected.** The music, the server's address, the
  user name and the password go only to the listener's own server and stay
  in the keychain; lyrics are looked up at LRCLIB with title, artist, album
  and length. Enhance Radio asks ListenBrainz which artists and songs
  sound alike, by artist, title and album; MusicBrainz for an artist's
  genres, by their MusicBrainz ID; AcousticBrainz how each song sounds; and,
  with the listener's Last.fm username if they give one, Last.fm for their
  scrobbles, with Hemony's own key. None of it reaches the developer. The
  listener chooses after signing in (Turn On or Not Now), and Settings ›
  Radio › Enhance Radio turns all of it off. The label was set when this
  was Last.fm by names alone: whether it holds with the username and the
  MetaBrainz services is still open.
  Sign In with Plex (17 November 2026) asks plex.tv, the listener's own
  Plex account, for their servers; nothing of it reaches the developer, so
  the label is unchanged (docs/STATS.md, "The App Store").

`Jukebox/Resources/PrivacyInfo.xcprivacy` declares these and also
**Diagnostics › Other Diagnostic Data** (not linked, no tracking,
Analytics: the reasons `playback_error` and `sign_in_failed` carry). The
published label does not list that one yet.

Sign In with Plex uses Apple's web sign-in (`WebAuthenticationSession`,
ASWebAuthenticationSession under it): no Info.plist key, entitlement or
registered URL scheme. Its callback scheme, `jukebox`, is the session's own.

## Age rating

Every question **None / No**, except: **Unrestricted Web Access: No**;
**User-Generated Content: No**. The music is the listener's own, from their
own server; Hemony shows no content of its own. Result: 4+.

## Export compliance

`ITSAppUsesNonExemptEncryption` is false in project.yml: only the system's
HTTPS. No questions at upload.

## App Review

**Sign-in required**: yes. Review cannot use a private server,
so the notes point at Navidrome's public demo:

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

Check before submitting that demo.navidrome.org is up and the demo user can
play and download.

## The Mac

The Mac's Hemony is the same app: a native macOS destination of the same
target (project.yml), with the same bundle ID. So it ships through the same
App Store Connect record, one purchase for the iPhone, the iPad and the Mac
(universal purchase).

- The platform is there (Apps › Hemony › macOS App, 16 November 2026), and
  `mac_upload=true` in `ci/app.sh`: a [testflight] run uploads the Mac's
  build after the iPhone's.
- The Mac's version page needs its own screenshots: the store's round
  (Screenshots, above).

## CarPlay

The iPhone's app has a CarPlay scene (`Jukebox/CarPlay/CarPlayScene.swift`)
with `com.apple.developer.carplay-audio` (`Jukebox/Jukebox-iOS.entitlements`).
Apple granted it on 16 November 2026; the App ID `com.tijmen.Jukebox` has
CarPlay Audio on (Certificates, Identifiers & Profiles › Identifiers ›
Additional Capabilities), and cloud signing puts it in the store's profile.

- The export takes the entitlements from the archived app's signature, so
  `ci/app.sh` archives the iPhone's app signed ad hoc, as the Mac's
  (`adhoc_sign`, `ci/sign.sh`); an unsigned archive would upload without CarPlay.
- `carplay_signed` reads the signature: of every push's iPhone build, of the
  archive, and of an ipa exported first. Without the entitlement the job
  stops before the upload.
- Try it in a car or in Xcode's CarPlay simulator (I/O › External Displays ›
  CarPlay).

## Siri

`com.apple.developer.siri` is in `Jukebox/Jukebox-iOS.entitlements` since
17 November 2026, for SiriKit's media intent ("Play … in Hemony",
`Jukebox/Intents/SiriMedia.swift`). The App ID needs it too: Certificates,
Identifiers & Profiles › Identifiers › com.tijmen.Jukebox › Capabilities ›
SiriKit › Save. Cloud signing then puts it in the store's profile.
`carplay_signed` checks it beside CarPlay's, so an upload without it stops.
The Mac's app has no Siri entitlement: it has App Intents only.

## The widget

The iPhone's app embeds a widget extension, `com.tijmen.Jukebox.Widget`
(`JukeboxWidget/`, docs/ARCHITECTURE.md). The app writes what it shows
into the App Group `group.com.tijmen.Jukebox`, which both entitlements
name (`Jukebox/Jukebox-iOS.entitlements`,
`JukeboxWidget/JukeboxWidget.entitlements`). **Open**: before the first
upload with it, in Certificates, Identifiers & Profiles:

1. Identifiers › + › App Groups: `group.com.tijmen.Jukebox`, described
   "Hemony".
2. Identifiers › com.tijmen.Jukebox › Capabilities › App Groups on ›
   Configure › `group.com.tijmen.Jukebox` › Save (the profile is made again;
   CarPlay and SiriKit stay on).
3. Identifiers › + › App IDs › App: `com.tijmen.Jukebox.Widget`, described
   "Hemony Widget", with App Groups on and `group.com.tijmen.Jukebox`
   chosen.

Cloud signing then makes both store profiles. `widget_signed` in
`ci/app.sh` checks every push's build, the archive and the exported ipa:
the widget in `PlugIns/`, and the App Group in the app's signature and the
widget's. An upload without them stops.

The Mac embeds the same extension (`Contents/PlugIns/`), sandboxed, with
the same group (`Jukebox/Jukebox-macOS.entitlements`,
`JukeboxWidget/JukeboxWidget-macOS.entitlements`). An App ID and an App
Group serve every platform, so the three steps above are the Mac's too.
**Open**, before the first `[testflight]` upload with it:

1. Check that the three steps above are done. Without step 2 the Mac's
   store profile lacks the group, and without step 3 there is no App ID
   for the Mac's widget either.
2. Identifiers › com.tijmen.Jukebox.Widget: if the portal asks for a
   platform, have it cover macOS as well as iOS (the app's App ID does).
3. Nothing else by hand: cloud signing makes the Mac's two Mac App Store
   profiles at export, as it does the iPhone's.

`widget_signed` checks the Mac's every push build, its archive and the pkg
signed for the store: the widget in `Contents/PlugIns/`, the App Group in
both signatures, and both sandboxed. A Mac upload without them stops
before it is sent.

## Play On

Chromecasts on the iPhone, the iPad and the Mac are spoken to by the app
itself (castv2 over Network's TLS, `Jukebox/Player/CastNetwork.swift`); no
Google Cast SDK (17 November 2026). So
nothing to fetch, no other licence, and App Privacy unchanged: Play On sends
nothing to anyone but the listener's own server and devices.

- Info.plist (project.yml): `NSBonjourServices` `_googlecast._tcp`;
  `NSLocalNetworkUsageDescription` names the speakers and TVs. The prompt
  comes when Play On's list first opens, not at launch. No entitlement.

## Builds

- **A push** builds the iPhone's app and the Mac's, both signed ad hoc
  (`adhoc_sign`, `ci/sign.sh`: CarPlay above, the widget's App Group). A
  red Mac build makes the run red (`mac_gates=true`).
- **On main** the screenshot walk runs after the
  builds. An upload, when asked (README, TestFlight), archives and uploads
  in their place.
- **On a work branch** only the two builds run: no screenshots unless the
  branch's name ends in "walk", and no upload, whatever the commit says.
  A branch whose name ends in "-testflight" is the exception: it uploads
  as main does when its commit says `[testflight]`, and its run has the
  App Store Connect key, so a branch build can be tested on a device
  (20 November 2026).
- **A push after a `[testflight]` push** to the same branch cancels the
  upload while it runs today: both are in one concurrency group, and the
  new run's `cancel-in-progress` is what counts. The run then says
  "cancelled", with nothing in TestFlight or the iPhone's build alone. So
  wait for the upload, or upload again (Actions › CI › Run workflow,
  "Upload to TestFlight"). A group of its own for upload runs ends this;
  it is a change to the workflow, for the maintainer to make.
- **A re-run** of the latest run's upload goes through: the build number
  is the run's number and its attempt (`312.1`, then `312.2`), so App Store
  Connect never sees one twice. A re-run of an older run after a newer one
  still fails for the Mac, whose build number must be higher than the last
  one uploaded; the iPhone's goes through.
- **A fast loop**: a Mac builds over SSH. The
  build is signed with that Mac's Apple Development certificate from a
  Terminal session on the Mac itself, because an SSH session cannot reach
  the keychain. Such a debug build has no provisioning profile, so it keeps
  the sign-in in the file-based keychain and stays signed in from one build
  to the next (`Jukebox/App/Keychain.swift`).
- **Last.fm's key**: Hemony's own (docs/RADIO.md) is read by `ci/app.sh`
  from `~/.config/jukebox-ci/lastfm-app-key` on the runner, never from git.
  A new runner gets it once: `mkdir -p ~/.config/jukebox-ci`, the key alone
  in that file, `chmod 600` it. The log then says its length in each build,
  and a runner with the file but an app without the key fails the run.
  GitHub's own runners have no file and build without one.
- **Secrets**: `ci/app.sh` hands the App Store Connect key to an upload
  only, and GitHub's token to the screenshots' push only. A GitHub
  Environment for main holds them for main's runs alone: the secrets in
  it, its branch rule "main", and the app job's `environment:` set to it.
  That is a change to the workflow and the repository's settings, for the
  maintainer to make.
- **XcodeGen** is the release's own zip, pinned by version and sha256,
  checked and unpacked afresh on every run.

## Before submitting

1. The release build from main on TestFlight, played through on a phone:
   sign in to Jellyfin and to the Navidrome demo, a station, a download,
   airplane mode. Once the Mac uploads, the same on the Mac.
2. `MARKETING_VERSION` in project.yml, one number for every platform (Linux
   checks it, `dev/linux-build.sh`); the build number is CI's run number and
   attempt.
3. In App Store Connect: the listing above, the screenshots, App Privacy,
   age rating, the review notes; "Manually release this version" so the
   day is chosen by hand.

## Linux

`dev/linux-flatpak.sh release` builds the Flatpak (`docs/LINUX.md`) from a
pushed commit and attaches it to GitHub's release `v<MARKETING_VERSION>`;
`dev/linux-appimage.sh release` does the same with the AppImage, the second
file, on Ubuntu's packages as they are that day (its image built afresh).
A new release starts as a draft, published by hand on a chosen day. A version is released once; the next file needs the next
number.

Each release adds its line to `Linux/data/io.github.simmmmm.Jukebox.metainfo.xml`,
newest first: `<release version="1.4" date="2026-11-25"/>`, the version of
`Linux/App/Version.swift`.
