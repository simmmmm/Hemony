# Offline

Code: `Hemony/Offline/` (shared with Linux), `HemonyKit/Sources/HemonyKit/Offline/`.
Tests: `dev/kit-test.sh --filter Offline`, `--filter Keep`.

## The manifest

`OfflineManifest` (`manifest.json`) lists each song once with its reasons:
`.album`, `.playlist`, `.mix` (chosen) or `.kept`. A song with no reason left
is deleted. An unreadable manifest is rebuilt from the files. Version 1:
raise it when the test "The format on disk" fails.

## The keep

`KeepPolicy.plan` returns songs to fetch, best first, and kept-only songs to
let go. Chosen songs do not count against the limit.

Score, this device (half-life 14 days): completed 1, partial 0.3, liked +0.5,
skipped -0.5, disliked -2. Server: favourite 1.5, plays
`0.6 × log2(1 + plays)`, fading over 90 days to no less than a quarter.
Threshold 0.05. Thumbs down within half a year (`TasteData.thumbsDownDays`)
or never heard: not kept.

Filling: best first while it fits, ties by id. A kept song stays unless one
scoring 1.5 times higher needs the room. Songs gone from the library are let
go, unless over a tenth vanished in one load.

### Half-life and margin

`KeepPolicySimulationTests` (2 000 songs, 30 plays a day, High, 1 GB).
Cells: downloads a day, next day's plays held.

| Half-life | margin 1.0 | 1.5 | 2.0 |
|---|---|---|---|
| 7 days | 5.4, 60.2% | 2.5, 60.0% | 1.5, 58.9% |
| 14 days | 3.7, 60.3% | 1.8, 59.3% | 1.2, 58.6% |
| 30 days | 2.8, 59.0% | 1.3, 58.2% | 0.9, 57.0% |

### On the test server

`RadioRealLibraryFixture`: 20 000 songs and 20 000 events plan in 0.054 s (debug).

## The download URL

Jellyfin: GET `/Audio/{id}/universal`, `TranscodingProtocol=http`, token as
`ApiKey` (`api_key` gets 401 on 12.4).

| Quality | `MaxStreamingBitrate` | `AudioBitRate` |
|---|---|---|
| Original | none | 256 000 |
| High | 281 600 | 256 000 |
| Normal | 140 800 | 128 000 |

Files over the cap or in a container the device cannot play become AAC in
fragmented m4a. The universal URL ignores the admin's download setting, so the
app checks `downloadsAllowed()`.

## In the app

Folder per account: `Application Support/Offline/<server id>-<user id>/`
(excluded from backup), Linux `$XDG_DATA_HOME/jukebox/offline/<account>/`.
An unreadable file is copied to `<name>.unreadable` first. Signing out
removes the account's folder.

Apple fetches in a background `URLSession` (`com.tijmen.Jukebox.downloads`);
Linux in-process, four at a time. Chosen songs go first. 400, 404, 410, 415: not asked again until chosen again.
403: permission asked again. Other failures retry after 1, 2, 4 minutes, up
to hourly. Redirects never go down to http.

Keep Songs I Play: on, 5 GB, High. The plan does not run offline, on mobile
data without permission, in Low Power or Low Data Mode, or when downloads are
off.

Offline means no network or no answer to `currentCapabilities()` (polled
every 30 s). The player and radio use only songs on the device; plays queue
in `reports.json`. Online, a lower-quality file streams instead.

## Mobile data

A network that costs data: cellular, hotspot, Low Data Mode (`NetworkCost`),
or Linux's `network-metered`. Rules in `DataCost`, tested in `DataCostTests`:

- Linux streams at Streaming on a Metered Connection's quality; Download on a
  Metered Connection is off by default.
- Download over Cellular is off by default.
- The library is not reread on return (`DataCost.libraryRefreshIsDue`).
- AVPlayer buffers one minute ahead.
- Covers load at the size shown.
- AcousticBrainz and Last.fm rounds wait for a free network.

## Not done

- Fragmented m4a playback from a file is unchecked on a device.
- Stopped downloads start over; no resume data.
