# Several servers at once: one library

Any number of accounts can be on at once, shown as one library on every
client. What a server lacks is decided per item, not per app.

## How it works

1. Every id in memory carries its account: `3fa9c1d2:<the server's id>`.
   Files on disk and requests to a server use the server's own id.
2. `MergedServer` is a `MusicServer` made of the accounts that are on. It
   strips the tag and asks the right member. Stores hold `any MusicServer`,
   so most call sites do not change.
3. With one account on, nothing is wrapped or tagged (`AccountIDs(nil)`).
   Turning a second one on retags the queue, the station and the pages in
   place; the music plays on.
4. The same album on two servers becomes one album. Each song keeps its
   copies and plays from the best one that answers.
5. A capability is asked of the item's account: `library.can(.rating, for: id)`.

## 1. What each server can do

Per-server API details are in `docs/SERVERS.md`. Capabilities are kept per
account (`ServerCredentials.capabilities`). The differences that matter here:

- Ratings: Navidrome (API 1.6.0+) only.
- Top songs and share links: Navidrome only.
- Instant mix and similar artists: Jellyfin, Emby, Navidrome (1.11.0+).
- Loudness: Jellyfin 10.9+, Navidrome with OpenSubsonic `replayGain`.
- Handoff: Jellyfin and Emby keep a JSON state; Subsonic `savePlayQueue`
  keeps its own ids; Plex none.
- Remote sessions: Jellyfin and Emby.
- Plex playlists cannot hold a song twice.
- Ids collide across servers (Emby's "378", Plex's "150"), so ids need the
  account.
- No bitrate or MusicBrainz id is read into `Track`, so "best quality" and
  "same recording" work from names and containers.

## 2. Features that differ per item

| Capability | Asked of |
|---|---|
| `.rating`, `.share`, `.playlistReorder` | the item's account: `can(_:for:)` |
| `.lyrics` | the playing song's account |
| `.replayGain` | any account on |
| `.instantMix`, `.topSongs`, `.similarArtists` | the seed's account |
| `.remoteControl`, `.playbackReporting` | each account that has it |

| Case | What shows |
|---|---|
| One item, its account lacks it | hidden |
| Copies on two servers | offered if any copy's account has it |
| Several items, some lack it | done on those that can, then one line: "Rated 12 of 15. Jellyfin keeps no ratings." |
| An app-wide setting | on if any account has it |
| A list sorted by it | items without it sort last |

Nothing is greyed out in song lists.

## 3. Identity

The tag is 8 hex digits, FNV-1a of server id and user id
(`SavedAccounts.stableHash`), then a colon. Fixed length, so splitting never
guesses.

Tags match across devices for Jellyfin, Emby and Plex (`machineIdentifier`).
A Subsonic server's id is the address signed in at (`ServerAddress`), so two
addresses give two tags. A Plex account by pasted token is `token-` and its
MD5. A handoff naming another server's song works only where tags agree.

On disk everything stays per account with bare ids, tagged on load:
library cache (`library-<server>-<user>.json`), downloads,
`history-<account>.json`, Don't Count Plays marks, recent stations. A
station seeded by a name goes to every account on. A set of accounts gets
its own similarity cache folder. The accounts on are UserDefaults'
`accountsOn`; Keychain `credentials` holds one of them for older builds.
No migration, no cache version bump.

Merging (`LibraryMerge`):

| Level | Same when |
|---|---|
| Artist | same `NameKey.artist` |
| Album | `AlbumMerge.key` and year agree, and half the smaller one's songs match |
| Song | same album, disc, track number, title key, length within 2 s |

Merged play count is the sum; last played the latest; date added the
earliest; favourite if any copy; rating, lyrics, loudness, credits and moods
from the first copy that has them. Bonus tracks stay in the merged album;
other editions and singles stay apart.

Two users of one server: only one on at a time.

## 4. Which copy plays

`LibraryMerge.pick`, in order:

1. Downloaded on this device.
2. Its server answers (offline is per account).
3. The server is on this network (`ServerAddress.isHomeNetwork`).
4. At Original quality, lossless (flac, wav) over lossy; m4a counts as unknown.
5. The accounts' order in Settings.

`PlayQueue.chooseCopy` picks per queue place; the playing song keeps its
copy to the end. A failed stream marks its account silent at once
(`OfflineStore.presumeSilent`). A song only on a silent server is passed
over and dims (Apple only). Plays are reported only to the copy's server
(`Playing.reportID`). The queue, rows, history and downloads keep the shown
song.

## 5. Writes

| Action | Rule |
|---|---|
| Favourite | every copy; a silent server gets it when it answers |
| Rating | every copy whose account has ratings |
| New playlist, Add to Playlist | one server; other songs go in by their copy there, else left out and counted |
| Remove, reorder, delete, picture | the playlist's server |
| Sign out of one account | its files go; the others play on |

`MergedServer.createPlaylist` and `addToPlaylist` with two accounts' ids
throw `unsupported`; the store splits first.

## 6. Radio, history, handoff, Play On

- `LibrarySnapshot` is built from merged songs; taste reads all histories.
- Home's mixes change once when a second account comes on.
- On Your Hemony adds each server's Playback Reporting to this device's
  plays no server reported (`YourYear.plays(reported:)`).
- Handoff with a Jellyfin or Emby on: the whole queue on the first one
  (`MergedServer.keeper`). Only Subsonic: each keeps its own songs
  (`MergedServer.own`). Only Plex: none.
- Chromecast, Sonos, UPnP: each song from its copy's `castURL`
  (`chooseCopy(here: false)`), one at a time when servers mix.
- A Jellyfin client or Subsonic jukebox: `PlayOn.look` asks each account;
  the target gets its server's copies (`PlayQueue.copyThere`), up to 100;
  a song it lacks is passed over and named.
- `RemoteControl` opens a session per Jellyfin or Emby on.

## 7. Performance

- One cache file per account, loaded off the main actor; the merge reruns as
  each arrives. Refresh is per account.
- Merge of 50 000 songs on each of two servers: 1.5 s in debug (bar 6 s).
  Release (bar 500 ms) not measured:
  `dev/kit-test.sh -c release -Xswiftc -enable-testing --filter LibraryMerge`.
- Memory for several large libraries on iPhone is not measured.

## 8. Screens

Same round on every client (`docs/design/SYSTEM.md`).

- Settings › Accounts, Linux Preferences › Accounts: a switch per account
  (`AdwSwitchRow`); the last one on cannot go off; drag to order
  (`SavedAccounts.move`, `AppModel.moveAccount`).
- Account menu: check items. A new account comes on at once. After the
  update to several accounts, only the one signed in was on.
- A silent server shows "Not answering"; its songs dim.
- Server names show only with two or more on, as words: "12 songs · on
  Navidrome" in a playlist's facts, "On Jellyfin and Navidrome" last in a
  song's menu, bytes per account in Settings › Downloads.

## 9. Steps

### Step 1

`HemonyKit/Sources/HemonyKit/Server/`: `AccountTag.swift` (`tag.wrap(id)`,
`AccountTag.split(id)`), `Retag.swift` (`retagged(_:)` on every model; not
mapped: `playlistEntryID`, image tags, `fileKey`), `MergedServer.swift`.

- By an id: ask that member with the bare id, tag the answer.
- Lists (`allTracks`, `playlists`, `search`): every member, joined; a failing
  member is left out, all failing throws.
- An unknown id throws `notFound`; URLs and `report` go to the first member.
- `capabilities` is the union; `capabilities(for:)`, `member(for:)` per item.
- `kind`, `credentials`, `downloadsAllowed`, `signOut`: the first member;
  stores ask `members` instead.

`MergedServerTests` in `dev/kit-test.sh` run against the Jellyfin and
Navidrome test servers (358 songs each): 716 songs, 108 albums, unique ids.

### Step 2

`LibraryMerge.merge([Library])` takes each account's library, already
through `AlbumMerge`, in the accounts' order. Never run the joined list
through `AlbumMerge`: it drops the second server's songs as duplicates.
Returns `library`, `copies` (each song's copy ids, shown first) and
`mergedInto`. Genres across servers are not merged yet. Tests:
`LibraryMergeTests`, `LibraryMergeServerTests`.

### Steps 3 to 6

- Kit: `SavedAccounts.on`, `setOn`, `isOn`; `AccountIDs` (`load` tags, `save`
  gives the bare id or nil).
- `AccountStores.server(for:)` builds the server; `AccountStores.reopen`
  changes the set in place (`idMap`, `PlayQueue.retag`,
  `RadioController.resume`); `AppModel.setAccount(_:on:)`.
- Checked: `SavedAccountsTests`, `OfflineTests`,
  `MergedServerTests.playStateKeepers`, `YourYearTests.severalAccounts`,
  Linux's `AccountCheck` and `QueueCheck`, `ACCOUNTS=2 dev/linux-screens.sh`.
  No test server has a Subsonic jukebox; that path uses a stand-in.

### Not yet

- The server's name on two look-alike album tiles.
- Settings footers per server.
- "Only some songs" in the Add to Playlist picker.
- One `lastAsked` per account.
- Bitrate and MusicBrainz ids in the order of copies.
