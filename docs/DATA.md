# Mobile data

Streaming uses as little data as it can on a network that costs data: the
mobile network, a hotspot or Low Data Mode on Apple's systems
(`NetworkCost`), a metered connection on Linux (GLib's `network-metered`,
`Linux/App/Platform.swift`). The rules are HemonyKit's `DataCost`, tested
in `DataCostTests`.

## An hour on the mobile network

Fifteen four-minute songs, five skipped after 30 s, four returns to the
app, a library of 20 000 songs. Measured on Jellyfin 12.4 where noted.

| What | Before | After | Source |
|---|---|---|---|
| Audio, iPhone (Normal, 256 kbit/s) | 115 MB | 115 MB | computed |
| Audio, Linux metered | Original: ~400 MB FLAC, 144 MB MP3 320 | Normal: 115 MB | computed |
| Skipped and next songs | up to 34 MB | up to 10 MB: one minute ahead (`preferredForwardBufferDuration`) | code |
| Library reread on return (after 5 min) | up to 40 MB, ~10 MB a read (0.45 KB a song) | 0: only at launch and pull to refresh | measured |
| Handoff (read every 15 s, save every 30 s) | 0.8 MB | same | measured |
| Playback reports (every 10 s) | 0.2 MB | same | measured |
| Covers | at the size shown, cached with the server's tag | same | code |
| Lyrics | a few KB a song; LRCLIB only for lyrics you open, answers cached | same | `LyricsFinder` |
| AcousticBrainz lookups | only the iPhone waited for Wi-Fi | every client waits | code |
| Last.fm library rounds | any network | every client waits; a station's own artists at once (`RadioController.enrich`) | code |
| **Hour, iPhone** | **~190 MB** | **~130 MB** | |
| **Hour, Linux metered (FLAC)** | **~440 MB** | **~120 MB** | |

## Rules

- Linux streams at Streaming on a Metered Connection's quality, like the
  iPhone's Cellular Streaming. Download on a Metered Connection is off,
  like the Mac's Download on a Hotspot.
- Returning to the window never rereads the library on a costly network
  (`DataCost.libraryRefreshIsDue`).
- On the mobile network AVPlayer buffers one minute ahead. GStreamer
  already streams as it plays.

## Left as is

- **Quality.** Normal is the largest cost. Low (128 kbit/s) makes the hour
  about 70 MB. The listener chooses.
- **A cache of songs just played.** AVPlayer and GStreamer fetch the stream
  themselves. Keep Songs I Play already covers songs played often
  ([OFFLINE.md](OFFLINE.md)).
- **gzip over Brotli.** Jellyfin 12.4 answers with Brotli, 35% larger than
  its gzip (358 songs: 161 KB against 104 KB). Asking for gzip is one
  header, untested on an iPhone.
