# Offline: what is on the phone

Three parts: download an album, a playlist or a mix; keep songs played often
or lately, up to a size the listener picks; offline, play only what is on the
device, the radio too.

App: `Hemony/Offline/`, shared with Linux. Kit:
`HemonyKit/Sources/HemonyKit/Offline/`, Foundation only.

Tests: `dev/kit-test.sh --filter Offline`, `--filter Keep`.

## The manifest

`OfflineManifest`, JSON beside the files: each song once, with every
reason it is there: `.album(id)`, `.playlist(id)`, `.mix(id)` (chosen) or
`.kept` (the automatic keep). A song stays while it has a reason; removing a
download hands back the files left with none, and the app deletes them.

- `removeReason(_:from:)`: hands back songs with no reason left.
- `read`: empty with no file; nil when it does not read or has another
  `version`. Then `rebuilt` remakes it from the files; songs with no known
  reason are `isFound` and stay until Remove All.

`OfflineFile.fileName(trackID:contentType:)` gives the same name for the same
song and file kind. On disk, version 1. When the test "The format on disk"
stops reading it, raise the version.

```json
{"files":{"t1":{"bytes":3924627,"fileName":"t1.m4a","quality":"normal",
  "reasons":[{"album":{"_0":"al1"}},{"kept":{}}],"savedAt":815800000,"trackID":"t1"}},"version":1}
```

## The keep

`KeepPolicy.plan` returns songs to fetch, best first, and songs to let go
(only those the keep alone holds). Chosen songs do not count against the
limit.

### Score

This device's history, half-life 14 days: completed 1, partial 0.3, liked
0.5 plus its play, skipped −0.5, disliked −2.

The server's count, all devices: a favourite 1.5; plays
`0.6 × log2(1 + plays)`; fading over 90 days since the last play, never
below a quarter.

A song whose last thumbs is down within half a year is not kept
(`TasteData.thumbsDownDays`). Threshold: 0.05, one completed play two months
ago. A song never heard is never fetched.

### Filling the limit

- Best first, each song that still fits.
- Kept songs count real bytes, others `estimatedBytes`.
- Ties go by id, so library order does not matter.
- A kept song gone from the library is let go, unless over a tenth of kept
  songs vanished in one load.
- An empty library plans nothing.
- Margin 1.5: a kept song stays unless one scored 1.5 times higher needs its
  room.

### Sizes

`estimatedBytes` is length × rate plus 3 kbit/s for the m4a index (within
0.2% of measured transcodes). `.original` assumes 900 kbit/s; unknown length
is four minutes. 1 GB holds about 37 four-minute songs at Original, 128 at
High, 254 at Normal.

### Half-life and margin

`KeepPolicySimulationTests` model a listener (2 000 songs, 30 plays a day,
High, 1 GB). Cells: downloads a day, share of the next day's plays already
on the device.

| Half-life | margin 1.0 | 1.5 | 2.0 |
|---|---|---|---|
| 7 days | 5.4, 60.2% | 2.5, 60.0% | 1.5, 58.9% |
| 14 days | 3.7, 60.3% | 1.8, 59.3% | 1.2, 58.6% |
| 30 days | 2.8, 59.0% | 1.3, 58.2% | 0.9, 57.0% |

14 days at margin 1.5 halves the downloads of no margin for one point fewer
plays held. Nothing in the grid holds more with fewer downloads.

### On the test server

`RadioRealLibraryFixture` (358 short tracks): with an empty history the keep
takes the 12 songs the server has a play of. One plan for 20 000 songs and
20 000 history events takes 0.054 s in debug.

## The download URL

Jellyfin: `JellyfinClient.downloadURL(trackID:quality:)` is GET
`/Audio/{id}/universal` with `TranscodingProtocol=http`, token as `ApiKey`
(`api_key` gets 401 on 12.4).

| Quality | `MaxStreamingBitrate` | `AudioBitRate` | Result |
|---|---|---|---|
| Original | none | 256 000 | the file; AAC 256 for Ogg, Opus, WMA |
| High | 281 600 | 256 000 | the file up to 282 kbit/s, else AAC 256 |
| Normal | 140 800 | 128 000 | the file up to 141 kbit/s, else AAC 128 |

The file is sent as is only in a container the device plays (MP3, AAC, ALAC,
FLAC, WAV, AIFF). Caps allow 10% for tags. Transcodes are fragmented m4a
(`-movflags empty_moov+delay_moov`), no Content-Length, `Accept-Ranges: none`.
Measured on 12.4 by `OfflineDownloadIntegrationTests`, plus a second server
(`HEMONY_TEST_CONTAINER`, port 8097): a 4-minute FLAC is 15 369 415 bytes at
Original, 7 765 392 at High, 3 924 627 at Normal.

The universal URL ignores the admin's download setting, so the app checks
`downloadsAllowed()` (`Policy.EnableContentDownloading`). Fallback if
fragmented m4a fails on a device: `TranscodingContainer=aac` (ADTS).

## In the app

### Where the songs are

One folder per account:

- Apple: `Application Support/Offline/<server id>-<user id>/` (`OfflineDisk.swift`), excluded from backup
- Linux: `$XDG_DATA_HOME/jukebox/offline/<account>/` (`~/.local/share/jukebox/offline`)

| File | Holds |
|---|---|
| `manifest.json` | the manifest |
| `collections.json` | chosen albums, playlists and mixes, in order |
| `queue.json` | songs to fetch, refused songs, the download permission |
| `reports.json` | plays heard offline |
| `files/` | the songs, extension from the Content-Type |

A file that does not read is copied to `<name>.unreadable` before a save;
a manifest that does not read deletes nothing. Signing out removes that
account's folder; other accounts keep theirs.

### Fetching

Apple: one background `URLSession` (`OfflineDownloader.swift`,
`com.tijmen.Jukebox.downloads`), running while the app is suspended or ended
(`HemonyAppDelegate`). Each task's description is its tag (account, song,
quality). A HEAD request checks redirects first: never down to plain http.

| Case | Behaviour |
|---|---|
| Order | chosen first, up to 200 at once; the keep's 24 at a time |
| Mobile data | only with Download over Cellular (off by default) |
| Refused (400, 404, 410, 415) | not asked again until chosen again |
| Forbidden (403) | the download permission is asked again |
| Failed in transit | retried after 1, 2, 4 minutes, doubling to hourly |
| Progress | from bytes written; transcodes use `KeepPolicy.estimatedBytes`, held under 99% |

When the admin turns downloads off (`MusicServer.downloadsAllowed`), nothing
is fetched and Settings › Downloads says so. What is on the device still
plays.

### Downloads you choose

The page bar shows `arrow.down.circle`, a progress ring, then
`checkmark.circle`, with Remove Download in its menu. Removed songs go to
the keep as `[.kept]` when it can run, else they are deleted. A downloaded
playlist follows the server; a mix stays as downloaded.

### The keep in the app

Settings › Downloads › Keep Songs I Play: on, 5 GB (1, 2, 5, 10 or 20).
Default quality: High.

The plan runs a minute after the last play and soon after sign-in, a
library load, a network or power change, or a settings change. It does not run offline, on mobile data without
permission, in Low Power Mode or Low Data Mode, or when downloads are not
allowed. Turning it off deletes what only it held; Remove All Downloads
turns it off.

### Offline

Offline is no network (`NWPathMonitor`), or a server that does not answer
`MusicServer.currentCapabilities()`, asked every 30 s while silent.

- Player: plays files on the device and passes over the rest. Online on a
  free network, a file below the stream quality streams instead
  (`PlayQueue.keptFile(for:)`, `DownloadQuality.isBelow`).
- Radio: chooses from songs on the device (`LibrarySnapshot(tracks:)`).
- Plays: queued in `reports.json`, sent in order when the server answers
  (`MusicServer.report`). Offline progress reports are dropped.

### On Linux

`OfflineStore.swift`, `OfflineDisk.swift` and `OfflineText.swift` are in
Package.swift's `shared`; platform parts are `OfflineStore+Apple.swift` and
`Linux/App/Platform.swift`. Linux fetches with a URLSession while Hemony
runs (`Linux/App/OfflineDownloader.swift`), four at a time; a metered
connection (`network-metered`) counts as mobile data; the power saver counts
as Low Power Mode. A song moves into `files/` only once whole.

### Counted

`download_chosen` (`kind`), `offline_play_started` (`from`),
`setting_changed` `keep_songs` (`docs/STATS.md`).

### Not done

- AVPlayer playing a fragmented m4a from a file is not checked on a device.
- Downloads stopped by Low Power Mode, a cellular change or the admin start
  over; no resume data is kept.
