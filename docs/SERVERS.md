# Servers

Hemony plays from Jellyfin, Emby, Plex, Navidrome and other Subsonic API
servers (Gonic, Airsonic-Advanced, Ampache, LMS). The protocol is
`HemonyKit/Sources/HemonyKit/Server/MusicServer.swift`.

Test servers are pinned; a new version is a choice, measured again. Never
`:latest`.

| Server | Image | Script |
|---|---|---|
| Jellyfin 12.4.0 | `jellyfin/jellyfin:12.4.20261026-211555` | `dev/jellyfin-test-server.sh` |
| Navidrome 0.64.2 | `deluan/navidrome:0.64.2` | `dev/navidrome-test-server.sh` |
| Emby 4.10.2 | `emby/embyserver:4.10.2.0` | `dev/emby-test-server.sh` |
| Plex 1.43.5 | `plexinc/pms-docker:1.43.5.11079-b3b13e506` | `dev/plex-test-server.sh` |

All use one made-up library: 23 artists, 54 albums, 358 tracks. Navidrome's
online agents are off: tests must not need the internet.

## The layer

| Type | Role |
|---|---|
| `MusicServer` | A signed-in session: every call the app makes, in the kit's models. Held as `any MusicServer`. |
| `ServerSignIn` | Name and password. `APIKeySignIn`, `QuickConnectSignIn` refine it. |
| `MusicServers` | `candidateAddresses(for:)`, `detect(_:)`, `signIn(to:)`, `open(_:)`. |
| `DetectedServer` | What answered before sign-in. |
| `ServerCredentials`, `ServerSecret` | The keychain entry. Also reads the older Jellyfin-only `Credentials`. |
| `ServerKind` | `.jellyfin`, `.emby`, `.plex`, `.subsonic(flavour:)`. |
| `ServerCapability` | What a server can do beyond the library. |
| `ItemRef`, `MixSeed`, `PlaybackEvent` | Context Subsonic needs beyond an id. |
| `MusicServerError` | Errors the app tells apart. |

Code in `HemonyKit/Sources/HemonyKit/`: `Server/` (`JellyfinServer`,
`ServerAddress`, `PlayState`), `Jellyfin/`, `Subsonic/` (`SubsonicClient`,
`SubsonicRequests`, `SubsonicDTO`, `SubsonicSignIn`, `SubsonicJukebox`,
`MD5.swift`, as the kit has no `CryptoKit`), `Plex/`.

## Rules

- The app sorts, filters and searches in memory (`LibraryIndex`). The protocol
  has "all of it" calls (`allTracks`, `allAlbums`, `allArtists`, `playlists`,
  `genres`), single items, and server-only calls. No query types.
- `JellyfinServer` wraps `JellyfinClient` unchanged and maps `JellyfinError`
  to `MusicServerError`. Emby goes through the same client.
- Subsonic servers, Navidrome included, use only the Subsonic API.
- The server kind is detected, never asked.
- The app checks `ServerCapability`, never the flavour.
- A play counts by the app's rule on every server: `PlayOutcome` not
  `.skipped` (30 s, or half a short track).
- Subsonic conversions are always MP3.

## Detection

`MusicServers.candidateAddresses` normalizes like `JellyfinAddress`, and:
- cuts a last path segment `/app` (Navidrome) and `/admin…` (Gonic);
- uses plain http on 8096, 4533, 4747, 4040, 5082 and 32400;
- with no port and no `https://`, tries those ports on the same host after
  the typed address.

`MusicServers.detect` asks every candidate at once on a home network, 15 s
each. A public host is asked alone first. A redirect becomes the address.
All 401/403 means a proxy sign-in. On Linux the kit follows redirects itself:
corelibs Foundation crashes on two concurrent redirects.

Per candidate:
1. `GET /System/Info/Public`: a non-empty `Id` is Jellyfin or Emby.
2. `GET /rest/ping.view?v=1.16.1&c=Hemony&f=json`, no credentials: a
   `subsonic-response` with `status` and `version` is Subsonic, any status.
   XML only means API below 1.4.0, too old.
3. If `openSubsonic: true`: `getOpenSubsonicExtensions`, no credentials.
4. `GET /identity`: Plex.

The first candidate in order that proves itself wins, so the longest wait is
one 15 s timeout. If both Jellyfin and Subsonic answer, Jellyfin wins.

## Signing in

Jellyfin: `POST /Users/AuthenticateByName` or Quick Connect. Kept:
`ServerSecret.jellyfinToken`.

Subsonic:
1. Salt of 16 hex digits, `t = md5(password + salt)`. Ping with `u`, `t`, `s`.
2. ok: kept as `ServerSecret.subsonicToken(token:salt:)`. One salt per session,
   as `ImagePipeline` caches by URL. Then `getUser` once to check
   `streamRole`.
3. Error 40: `.unauthorized`.
4. Error 41 or 42 (no tokens), or API below 1.13.0:
   - with `apiKeyAuthentication`: `.needsAPIKey(helpURL:)`, then
     `signIn(apiKey:)` without `u` and `tokenInfo` for the name. Kept:
     `ServerSecret.subsonicAPIKey`.
   - otherwise `p=enc:<hex>` in every request, only after the person accepts
     "This Server Gets Your Password" (`.passwordItself`, per address). Plain
     http away from home also needs "This Server Isn't Secure", else
     `.passwordNeedsHTTPS`. Kept: `ServerSecret.subsonicPassword`, the only
     password the keychain holds.

Home (`LocalNetwork`) means a private address in a subnet the device is on
now; 100.64/10 only while Tailscale is up. A Jellyfin, Emby or Plex token goes
over plain http only after the server proves it is the account's
(`PlainHTTPGuard.expect`). See [PRIVACY.md](PRIVACY.md).

The keychain item (`ServerCredentials`, readable after first unlock) holds
kind, URL, id, name, versions, user, secret and last-seen capabilities.

A Subsonic account is keyed by address, `#`, and a hash of its
`getMusicFolders` (`SubsonicSignIn.identity`). Older address-only keys are
rekeyed at launch (`SavedAccounts.rekey`). Subsonic tokens cannot be revoked;
sign-out forgets them locally.

## Subsonic requests

`GET {base}/rest/{endpoint}.view` with `u` (or `apiKey`), `t`, `s` (or `p`),
`v` (lower of 1.16.1 and the server's), `c=Hemony`, `f=json`. Errors come as
HTTP 200 with `subsonic-response.error`.

Id lists: up to 100 per GET. More go in one form POST where the server lists
`formPost` (proxies reject request lines past 8 kB); otherwise 100 per
request.

| Code | `MusicServerError` |
|---|---|
| 0, 10, 20, 30, 43 | `.server` |
| 40, 44 | `.unauthorized` |
| 41, 42 | `.needsAPIKey` or the password |
| 50 | `.notAllowed` |
| 70 | `.notFound` |
| HTTP 404 | `.unsupported` |
| HTTP 401 / 403 | `.unauthorized` / `.notAllowed` |
| not JSON | `.decoding` |

## The map

| Member | Jellyfin | Subsonic |
|---|---|---|
| `allTracks` | `/Items` Audio, 2000 a page, 3 at once | `search3` empty query, `songCount=1000`, until nothing new; fallback `getAlbum` per album, 4 at once |
| `allAlbums` | `/Items` MusicAlbum, 1000 a page | `getAlbumList2?type=alphabeticalByName&size=500` until nothing new |
| `allArtists` | `/Artists/AlbumArtists` | `getArtists` |
| `playlists` | `/Items` Playlist | `getPlaylists` |
| `genres` | `/MusicGenres` | `getGenres` (name is the id) |
| `albumTracks` | `/Items?ParentId=` | `getAlbum` |
| `search` | `/Items`, `/Artists` | `search3`; playlists filtered by name |
| `setFavorite` | `/UserFavoriteItems/{id}` | `star` / `unstar` by `ItemRef` |
| `setRating` | unsupported | `setRating?id=&rating=` 1 to 5, 0 clears |
| `playlistTracks` | `/Playlists/{id}/Items` | `getPlaylist` |
| `createPlaylist` | `POST /Playlists` | `createPlaylist?name=&songId=…` |
| `addToPlaylist` | `POST /Playlists/{id}/Items` | `updatePlaylist?songIdToAdd=` |
| `removeFromPlaylist` | `DELETE /Playlists/{id}/Items` | `getPlaylist`, then `songIndexToRemove=` |
| `movePlaylistEntry` | `…/Items/{entry}/Move/{index}` | `getPlaylist`, then one `updatePlaylist` rewriting from the first touched place |
| `deletePlaylist` | `DELETE /Items/{id}` | `deletePlaylist` |
| `similarArtists` | `/Items/{id}/Similar` | `getArtistInfo2` |
| `instantMix` | `/Items/{seed}/InstantMix` | `getSimilarSongs` (song, album, playlist's first song), `getSimilarSongs2` (artist), `getRandomSongs?genre=` |
| `topSongs` | none | `getTopSongs` (by id with `topSongsByArtistId`) |
| `lyrics` | `/Audio/{id}/Lyrics` | `getLyricsBySongId` with `songLyrics`, else `getLyrics` |
| `streamURL` | `/Audio/{id}/universal` | `stream?id=`; Original `format=raw`, capped `maxBitRate=&format=mp3` |
| `downloadURL` | see [OFFLINE.md](OFFLINE.md) | Original `download?id=`; High/Normal `stream` MP3 256/128 |
| `downloadsAllowed` | `Policy.EnableContentDownloading` | `getUser` `downloadRole`, true if absent |
| `artworkURL` | `/Items/{id}/Images/Primary` | `getCoverArt?id=&size=` |
| `signOut` | `POST /Sessions/Logout` | none |

Where a server lacks a call, the app falls back: the radio's own picks and
graph, the listener's most played, "No lyrics for this song".

Notes:
- `updatePlaylist` applies removals first, by the old positions.
- Files AVPlayer cannot play (Ogg, Opus, WMA, APE, WavPack, DSD, by
  `Track.container`) come as MP3 at 320 even at Original.
- Navidrome converts capped streams to Ogg Opus unless `format=mp3` is sent.
- A converted stream has no Content-Length. `estimateContentLength` is not
  used: AVPlayer waits for the guessed length.
- Every Subsonic error is HTTP 200 JSON, so `OfflineDownloader` rejects a 2xx
  answer whose Content-Type contains json or xml or starts with `text/`.
- Only `streamRole` and `downloadRole` are read from `getUser`.

## Stream quality

Efficient (`StreamQuality.efficient`) is Opus at 128 kbit/s, offered with
`.opusStream` (Jellyfin 10.10+), via HLS with fMP4 segments
(`TranscodingContainer=mp4`). Elsewhere it plays as Low. Downloads stay AAC.

Adjust to the Connection (`QualitySteps`, on by default) applies only on
networks that cost data. A wait mid-song or a start of 8 s or more drops the
next songs one step (Original/High, Normal, Low; never Efficient). Three clean
songs climb a step back. Waits after a seek or resume, offline play and kept
files do not count. It resets when the target or network changes, and at
launch.

Now Playing shows "Lossless" when the file came unconverted at Original in
flac, wav, aiff, aif or alac (`Lossless`). An .m4a counts as not lossless.

## Playback reports

| Event | Jellyfin | Subsonic with `playbackReport` | without |
|---|---|---|---|
| `.nowPlaying` | nothing | `reportPlayback` starting, then playing | `scrobble submission=false` |
| `.played` | `POST /Sessions/Playing` | `scrobble submission=true&time=` | same |
| `.progress` (10 s, pause, seek) | `/Sessions/Playing/Progress` | `reportPlayback` playing/paused | nothing |
| `.stopped` | `/Sessions/Playing/Stopped` | `reportPlayback` stopped | nothing |
| `.left` (stopped before `.played`) | nothing | `reportPlayback` stopped | nothing |

Every `reportPlayback` sends `ignoreScrobble=true`, so the app's `scrobble`
counts each play exactly once. `.progress` and `.stopped` go only after
`.played`.

## Play state

`Server/PlayState.swift`:
- Jellyfin, Emby: `/DisplayPreferences/jukebox?userId=&client=Jukebox`,
  JSON under CustomPrefs `playState`.
- Subsonic: `savePlayQueue` with `c` = "Hemony (device)", and `getPlayQueue`.

## Play On

- Jellyfin and Emby clients (`Jellyfin/JellyfinSessions.swift`):
  `GET /Sessions?controllableByUserId=`. A session appears once its socket is
  open. Commands via `/Sessions/{id}/Playing`, `/Playing/{command}` and
  `/Sessions/{id}/Command` (`SetVolume`).
- Subsonic jukebox (`Subsonic/SubsonicJukebox.swift`): `jukeboxControl`,
  offered with `jukeboxRole` and a status answer. Navidrome needs
  `Jukebox.Enabled`.
- Cast devices and Sonos/UPnP renderers (`Player/UPnPPlay.swift`,
  `Cast/UPnP.swift`) fetch `castURL(for:)`: the file for mp3 and flac (plus
  aac on Subsonic), else MP3 at 320. Sonos is found on every client; other
  UPnP renderers on Linux.

The device sees the URL. Jellyfin and Emby send the session token, Subsonic
`u`/`t`/`s` or the API key, Plex a per-cast delegation token
(`GET /security/token?type=delegation`, `prepareCast`). A server signed in
with `p=enc:` gets no Play On (`PlayOn.sendsPassword`).

## Playlist entries

Subsonic has no entry ids, so `playlistTracks` makes `<songID>#<n>`: n counts
that song's earlier places from 0. A change re-reads the playlist and finds
the n-th place (or the last, or skips it if gone). `index` is where the entry
ends up, as on Jellyfin. A change that needs several requests adds first,
then removes highest position first, so a lost request can duplicate a song
but never drop one.

Jellyfin 12.4 gives a repeated song one entry id for all its places. For such
playlists `JellyfinServer` also uses `<id>#<n>`, and changes one place by
deleting the song and re-adding it with
`POST /Playlists/{id}/Items?ids=&position=`.

## Mapping to the models

`SubsonicDTO.swift`. OpenSubsonic fields win where present:
- `artists[]`, `albumArtists[0]`, `genres[].name`, else the single fields.
- `title` → `name`, `coverArt` → `imageTag`, `starred` → `isFavorite`,
  `created` → `dateAdded`, `played` → `lastPlayed`, `suffix` → `container`,
  `replayGain.trackGain` → `normalizationGain`.
- `duration` is whole seconds. `playCount` is absent when 0.
- Without `played`, the taste weighs play counts at 0.6.
- `isReadOnly` from `readonly`, else `owner` ≠ the user.
- `moods` and `bpm` (Navidrome) feed `MoodEdges`; empty values become nil.

## Capabilities

| Capability | Jellyfin | Subsonic |
|---|---|---|
| `quickConnect` | `/QuickConnect/Enabled` | never |
| `apiKeySignIn` | never | `apiKeyAuthentication` |
| `instantMix`, `similarArtists` | always | API 1.11.0+ |
| `topSongs` | never | API 1.13.0+ |
| `lyrics` | 10.9+ | always |
| `syncedLyrics` | 10.9+ | `songLyrics` |
| `playlistReorder` | always | API 1.8.0+ |
| `replayGain` | 10.9+ | OpenSubsonic |
| `playbackTimeline` | always | `playbackReport` |
| `lastPlayed` | always | OpenSubsonic |
| `transcodeOffset` | never | `transcodeOffset` |
| `opusStream` | 10.10+ | never |
| `rating` | never | API 1.6.0+ |
| `remoteControl` | probed | never |
| `share` | never | probed (`getShares`) |
| `playbackReporting` | probed (plugin) | never |

`currentCapabilities()` probes the last three (`ServerProbe`) at sign-in,
switch and launch. 404, 403 or 501 is a no; a network failure keeps the last
value. Tests: `ServerFeaturesTests`, Linux's `HEMONY_CHECK=remote`.

Playback Reporting reads `POST /user_usage_stats/submit_custom_query` with
named columns, filtered on the signed-in user's id. Ratings are off on
Jellyfin: its `Rating` has no scale and no client shows it.

## Emby

`JellyfinClient` with `isEmby`, `ServerKind.emby`. Differences handled:
- Detected by `/System/Ping` ("Emby Server") when `ProductName` is missing.
- Token in URLs is `api_key` (`tokenKey`); socket is
  `/embywebsocket?api_key=&deviceId=` (`sessionSocketPath`).
- Lists need `Fields=UserDataPlayCount,UserDataLastPlayedDate,ProductionYear`.
- `/Users/{id}` instead of `/Users/Me`; favourites at
  `/Users/{id}/FavoriteItems/{id}`.
- New playlists take ids in the query. A missing playlist is 500, read as
  `.notFound`. Mixes return one extra item, cut to `limit`.
- Covers use `maxWidth`/`maxHeight`.

`ServerCapability.emby` is Jellyfin's without `lyrics`, `syncedLyrics`,
`replayGain` and `opusStream`.

## Plex

Plex Media Server's HTTP API, `Accept: application/json`. Found by
`GET /identity`.

Sign-in:
- Plex PIN flow: `POST https://plex.tv/api/v2/pins` (`strong=true`), the
  browser opens `https://app.plex.tv/auth#?clientID=…&code=…`
  (`forwardUrl=hemony://plex` on Apple), the app polls
  `/api/v2/pins/{id}` every 2 s. Then `/api/v2/resources` lists servers; all
  addresses are tried at once, 5 s, first in order wins. Kept:
  `ServerSecret.plexToken` and every address (`ServerCredentials.addresses`,
  re-picked by `PlexReach`).
- Or an X-Plex-Token, as an API key (`PlexSignIn` is an `APIKeySignIn`).

| Member | Plex |
|---|---|
| library | `/library/sections/{id}/all?type=10/9/8`, 1000 a page |
| `playlists` | `/playlists?playlistType=audio` |
| items, `search` | `/library/metadata/{id}`, `/hubs/search` |
| `setFavorite` | `PUT /:/rate?rating=10`, `-1` clears |
| playlist changes | `/playlists/{id}/items` (POST, PUT, DELETE, `move?after=`) |
| `lyrics` | stream with `streamType` 4 |
| `streamURL` | `Part.key` with the token; capped: `/music/:/transcode/universal/start.mp3`, one progressive MP3 |
| `artworkURL` | `/photo/:/transcode` |
| reports | `/:/timeline`, `/:/scrobble` for `.played` |

Off on Plex: play state, mixes, similar artists, top songs, loudness,
ratings. Tests: `PlexSignInTests`, `PlexIntegrationTests`; `dev/kit-test.sh`
runs Plex tests in the server's network namespace.

## Classical music

Navidrome's `contributors`, `works`, `movements`, `groupings` and
`discTitles` fill `Track.credits`, `work`, `movement`, `grouping` and the act.
Jellyfin has only the composer, in People. People is slow on full pages, so
`JellyfinServer.allTracks` fetches it afterwards, 100 ids per request, only
for albums `Classical.classicalAlbumIDs` finds. Missing works come from titles
(`Classical/Works.swift`); `CatalogueNumber.normalize` handles catalogue
search.

## Testing

`dev/navidrome-test-server.sh` runs Navidrome on Docker network `hemony`
(`http://navidrome:4533` in tests, `http://localhost:4533` on the host),
creates user test/test and waits for the scan (fails after 4 minutes).
`--reset` wipes its database.

`ci/kit.sh` starts Jellyfin, then Navidrome, then runs `dev/kit-test.sh`,
which passes `NAVIDROME_URL`, `NAVIDROME_USER` and `NAVIDROME_PASSWORD`.

Suites: `SubsonicClientTests`, `SubsonicMappingTests`, `JellyfinServerTests`,
`ServerAddressTests`, `NavidromeIntegrationTests`, and `ServerContractTests`,
which runs the same checks through `any MusicServer` on both servers and
checks they give the same library.
