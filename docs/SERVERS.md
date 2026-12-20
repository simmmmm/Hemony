# Servers

Protocol: `HemonyKit/Sources/HemonyKit/Server/MusicServer.swift`. Clients:
`Jellyfin/` (Emby too), `Subsonic/`, `Plex/`.

Test servers are pinned, never `:latest`, and share one made-up library (358
tracks). Navidrome's online agents are off.

| Server | Image | Script |
|---|---|---|
| Jellyfin 12.4.0 | `jellyfin/jellyfin:12.4.20261026-211555` | `dev/jellyfin-test-server.sh` |
| Navidrome 0.64.2 | `deluan/navidrome:0.64.2` | `dev/navidrome-test-server.sh` |
| Emby 4.10.2 | `emby/embyserver:4.10.2.0` | `dev/emby-test-server.sh` |
| Plex 1.43.5 | `plexinc/pms-docker:1.43.5.11079-b3b13e506` | `dev/plex-test-server.sh` |

## What the app asks of a server

- "All of it" calls; the app sorts, filters and searches in memory (`LibraryIndex`).
- The server kind is detected, never asked. The app checks `ServerCapability`, never the flavour.
- Navidrome gets only the Subsonic API.
- A play counts by `PlayOutcome` on every server (not `.skipped`: 30 s, or half a short track).
- Subsonic conversions are MP3 (Navidrome's default, Ogg Opus, fails on Apple). Formats AVPlayer cannot play come as MP3 320, even at Original.
- Subsonic errors are HTTP 200, so `OfflineDownloader` rejects a 2xx body typed json, xml or `text/`.

## Which server is at an address

`MusicServers.candidateAddresses` cuts `/app` and `/admin…`; without port or `https://` it also tries plain http on 8096, 4533, 4747, 4040, 5082, 32400.
`MusicServers.detect` asks all candidates at once, 15 s each; a public host goes alone first. All 401/403 means a proxy sign-in. On Linux the kit follows redirects itself (corelibs crashes on two at once).

First proof wins, Jellyfin over Subsonic:
1. `GET /System/Info/Public` with an `Id`: Jellyfin or Emby.
2. `GET /rest/ping.view?v=1.16.1&c=Hemony&f=json`, no credentials: Subsonic. XML only means API below 1.4.0.
3. With `openSubsonic: true`: `getOpenSubsonicExtensions`.
4. `GET /identity`: Plex.

## Signing in

- Jellyfin: `/Users/AuthenticateByName` or Quick Connect.
- Subsonic: 16 hex digit salt, `t = md5(password + salt)`, one salt per session (`ImagePipeline` caches by URL), then `getUser` for `streamRole`.
- Error 41/42 or API below 1.13.0: with `apiKeyAuthentication`, `.needsAPIKey`; else `p=enc:` only after "This Server Gets Your Password", and away from home over http also "This Server Isn't Secure".
- Home is `LocalNetwork`. A token goes over plain http only after `PlainHTTPGuard.expect` ([PRIVACY.md](PRIVACY.md)).

## What the keychain keeps

`ServerCredentials`, readable after first unlock. `subsonicPassword` is the only password kept. A Subsonic account is keyed by address, `#`, and a hash of `getMusicFolders` (`SubsonicSignIn.identity`). Sign-out forgets Subsonic tokens; they cannot be revoked.

## Talking Subsonic

`GET {base}/rest/{endpoint}.view` with `u`/`t`/`s` (or `apiKey`, or `p`), `v` = lower of 1.16.1 and the server's, `c=Hemony`, `f=json`. Over 100 ids: one form POST with `formPost`, else 100 per request.

### Errors

| Code | `MusicServerError` |
|---|---|
| 0, 10, 20, 30, 43 | `.server` |
| 40, 44 | `.unauthorized` |
| 41, 42 | `.needsAPIKey` or the password |
| 50 / 70 | `.notAllowed` / `.notFound` |
| HTTP 404 | `.unsupported` |
| not JSON | `.decoding` |

## Playlist entries

Subsonic entry ids are `<songID>#<n>`, n counting that song's earlier places; Jellyfin 12.4 too for repeated songs. Changes add first, then remove highest first, so a lost request can duplicate a song, never drop one.

## Playback reports

| Event | Jellyfin | Subsonic `playbackReport` | without |
|---|---|---|---|
| `.nowPlaying` | | `reportPlayback` | `scrobble submission=false` |
| `.played` | `/Sessions/Playing` | `scrobble submission=true` | same |
| `.progress`, `.stopped` | `/Sessions/Playing/…` | `reportPlayback` | |
| `.left` | | `reportPlayback` stopped | |

`reportPlayback` sends `ignoreScrobble=true`, so each play counts once.

## Opus

Efficient is Opus 128 kbit/s over HLS fMP4 (`TranscodingContainer=mp4`), with `.opusStream`; elsewhere Low.

## Adjust to the Connection

`QualitySteps`, on networks that cost data: a mid-song wait or an 8 s start drops a step, three clean songs climb back. Resets on target, network or launch.

## Capabilities

| Capability | Jellyfin | Emby | Subsonic | Plex |
|---|---|---|---|---|
| `quickConnect` | probed | probed | | |
| `apiKeySignIn` | | | `apiKeyAuthentication` | |
| `instantMix`, `similarArtists` | yes | yes | API 1.11.0 | |
| `topSongs` | | | API 1.13.0 | |
| `lyrics` | 10.9 | | yes | yes |
| `syncedLyrics` | 10.9 | | `songLyrics` | yes |
| `playlistReorder` | yes | yes | API 1.8.0 | yes |
| `replayGain` | 10.9 | | OpenSubsonic | |
| `playbackTimeline` | yes | yes | `playbackReport` | yes |
| `lastPlayed` | yes | yes | OpenSubsonic | yes |
| `transcodeOffset` | | | `transcodeOffset` | |
| `opusStream` | 10.10 | | | |
| `rating` | | | API 1.6.0 | |
| `remoteControl` | probed | probed | | |
| `share` | | | probed | |
| `playbackReporting` | probed | probed | | |

`ServerProbe` asks at sign-in, switch and launch; 404, 403 or 501 is no, a network failure keeps the last value.
Ratings: none on Jellyfin; its `Rating` has no scale.

## Emby

`JellyfinClient` with `isEmby`. A missing playlist answers 500 (`.notFound`).

## Plex

PIN sign-in via `plex.tv/api/v2/pins`, polled every 2 s, or a pasted X-Plex-Token. `PlexReach` re-picks among the kept addresses. Capped streams are one progressive MP3. `dev/kit-test.sh` runs Plex tests in the server's network namespace.

## Play On

Subsonic `jukeboxControl` needs Navidrome's `Jukebox.Enabled`. Cast and UPnP fetch `castURL(for:)`; Plex casts get a delegation token. An account on `p=enc:` gets no Play On (`PlayOn.sendsPassword`).

## Testing

`ci/kit.sh` starts Jellyfin and Navidrome (test/test, network `hemony`), then `dev/kit-test.sh`. `ServerContractTests` checks both through `any MusicServer`.
