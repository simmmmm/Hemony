# Several servers at once: one library

A design; steps 1 to 6 are built. One account at a time is a limit with no
reason behind it. The catch is that different libraries have different
features, so what each server can do decides what is offered.

Today (`docs/ARCHITECTURE.md`, "Accounts"): several accounts kept, one
signed in. A switch stops the player and reopens every store. Each account
has its own library cache, downloads, history, recent stations and Last.fm
answers, named by server id and user id.

The aim: any number of accounts on, shown as one library on every client.
What a server lacks is decided per item, not per app.

## The idea in five lines

1. Every id in memory carries its account: `3fa9c1d2:<the server's id>`.
   Files on disk and everything sent to a server keep the server's own id.
2. `MergedServer` is a `MusicServer` made of the accounts that are on. It
   reads the tag, strips it and asks the right one. Every store already
   holds `any MusicServer`, so most call sites do not change.
3. With one account on, nothing is wrapped and nothing is tagged: today's
   path, untouched. Going from one to two tags every id in memory, so the
   queue, the station on air and the open pages are retagged in place
   (step 4); the music plays on.
4. The same album on two servers becomes one album; each song keeps its
   copies and plays from the best one that answers.
5. A capability is asked of the item's account: `library.can(.rating, for: id)`.

## 1. What each server can do

M: measured (`docs/SERVERS.md`). C: in the code, not measured. ?: unknown.
Capabilities are kept per account (`ServerCredentials.capabilities`) and
three are asked of the server itself, so the matrix is the usual answer, not
the rule. The rule is the account's own set.

| Feature | Jellyfin 12.4 | Emby 4.10 | Navidrome 0.64.2 / Subsonic | Plex 1.43.5 |
|---|---|---|---|---|
| Browse: songs, albums, artists | yes M | yes M | yes M (albums walked where a server will not search for nothing) | yes M |
| Search | yes M | yes C | `search3` M; playlists matched in the kit | `/hubs/search` C |
| Genres | as tagged, joined ("Folk; Indie") M; the snapshot splits them | split M | split, the id is the name M | the albums' only, songs carry none C |
| Multi-disc | disc numbers M | C | disc numbers and disc titles M | `parentIndex` C |
| Favourites (song, album, artist) | yes M | yes, another route M | `star` by kind M | a rating of 10 M (song; album and artist ?) |
| Ratings, 1 to 5 | no: its rating has no scale and no client shows it M | no C | API 1.6.0+, songs and albums M | no: its rating is the favourite C |
| Playlists: read | yes M | yes M | yes M | yes, smart ones read-only M |
| Playlists: create, add, remove | yes M | yes, ids in the query M | yes, 100 a request or a form POST M | yes M |
| Playlists: reorder | yes M | yes C | API 1.8.0+ M | yes M |
| A song twice in a playlist | yes M | yes M | yes M | no M |
| A playlist's picture | administrators only M | C | no | no |
| Lyrics from the server | 10.9+, synced M | none M | always; synced with `songLyrics` M | an .lrc beside the file, or Plex Pass C |
| Loudness (Normalize Volume) | 10.9+ M | none M | OpenSubsonic `replayGain` M | none C |
| Instant mix | yes: any shared genre, shuffled M | yes; a playlist's is empty M | API 1.11.0+; by genre without agents M | off (Plex Pass, not tried) ? |
| Similar artists | yes M | yes C | API 1.11.0+; `{}` without agents M | off ? |
| An artist's top songs | no | no | API 1.13.0+; `{}` without agents M | off ? |
| Play counted | the start report M | the same M | `scrobble` M | `/:/scrobble` M |
| Now playing, progress | yes M | yes M | with `playbackReport`, else `scrobble` only M | `/:/timeline` M |
| Last played date | yes M | with `Fields` M | OpenSubsonic `played` M | `lastViewedAt` C |
| Scrobbles to Last.fm (the server's job) | its plugin | ? | its own link | ? |
| On Your Hemony from the server | Playback Reporting plugin, asked M | the same route; only its 404 measured ? | no | history not used, not tried ? |
| Quick Connect | when enabled M | no (404) M | no | no; Sign In with Plex, untested end to end |
| API key or token sign-in | no | no | when listed C | a token C |
| Capped streaming | AAC over HLS M | the same M | MP3, `maxBitRate` and `format` M | one progressive MP3; FLAC and AAC not measured ? |
| Downloads | Original, High, Normal; the user's policy asked M | the same M | `download`, or MP3 256 / 128; `downloadRole` M | the file, or MP3; always allowed C |
| Handoff (play state kept on the server) | all of it, as JSON M | the same M | `savePlayQueue`: its own song ids and the place M | none |
| Remote sessions (control and be controlled) | asked M | asked M | no; its jukebox where the user has the role, not measured on ? | no (Plex Companion not built) |
| Chromecast, Sonos, UPnP | yes M | yes C | yes M | Chromecast; UPnP on Linux C |
| Artwork at a size | `fillWidth`, exact M | `maxWidth` M | `getCoverArt?size=` M | `/photo/:/transcode` M |
| Share link | no | no | asked (`getShares`) M | no |
| Classical: credits, work, movement | composer only M | ? | all M | ? |
| Moods and tempo | no | no | yes M | not used ? |
| MusicBrainz ids | not read | not read | not read | not read |
| Bitrate and codec per song | not read | not read | not read | not read |
| Container per song | yes C | C | `suffix` M | yes C |
| Id shape | GUID | "378" | any string | "150" |

Three things follow:
- Ids collide across servers (Emby's "378", Plex's "150"), so ids need the
  account.
- `Track` has no bitrate and no MusicBrainz id on any server. Each API is
  believed to offer both (Jellyfin's `ProviderIds` and `MediaSources`,
  Subsonic's `musicBrainzId` and `bitRate`, Plex's `Guid` and `Media`):
  unverified. Until they are read, "best quality" and "same recording" work
  from names and containers.
- Navidrome has the most (ratings, top songs, share, moods, classical
  credits); Plex the least (no mixes, no loudness, no handoff).

## 2. Features that differ per item

The check moves from the app to the item. Small surface: 13 `can(` calls
and a handful of `capabilities.contains`.

| Today | Becomes | Used by |
|---|---|---|
| `library.can(.rating)` | `library.can(.rating, for: item.id)` | Rating in a song's and an album's menu |
| `library.can(.share)` | `can(.share, for:)` | Copy Share Link |
| `library.can(.playlistReorder)` | `can(.playlistReorder, for: playlist.id)` | move handles |
| `app.can(.lyrics)` | the playing song's account, or Find Lyrics Online | the Lyrics button (off when a song has none, as today) |
| `app.can(.replayGain)` | any account on has it | Normalize Volume; a song without gain plays as it is, as an untagged one does today |
| `.instantMix`, `.topSongs`, `.similarArtists` | the seed's account | the radio, an artist's page |
| `.remoteControl`, `.playbackReporting` | each account that has it | Play On, On Your Hemony |

The rule, as it is now ("What a server lacks is not offered"):

| Case | What shows |
|---|---|
| One item, its account lacks the action | hidden |
| One item with copies on two servers | offered if any copy's account has it; done on those |
| Several items picked, some lack it | offered; done on those that can; one line after, "Rated 12 of 15. Jellyfin keeps no ratings." |
| A setting for the whole app | on if any account has it, with the footer naming who lacks it |
| A list sorted or filtered by it (by rating) | items without it sort last, unmarked |

Nothing is greyed out in a list of songs. A greyed star on every Jellyfin
row would be noise; hidden says the same.

## 3. Identity

**Ids.** The tag is 8 hex digits, FNV-1a of server id and user id
(`SavedAccounts.stableHash`, already there), then a colon. Fixed length, so
splitting never guesses, whatever a Subsonic id contains.

The same on every device for Jellyfin, Emby and Plex (the server's own id,
Plex's `machineIdentifier`). Not for a Subsonic server: its id is the address
signed in at (`ServerAddress`), so a phone on the public address and a PC on
the home one get two tags. A Plex account by pasted token is `token-` and
its MD5, the same wherever that token is used. A handoff that names
another server's song (section 6) works only where the tags agree.

| Where an id is kept | Kept per account today | With several on |
|---|---|---|
| Library cache (`library-<server>-<user>.json`) | yes | unchanged, bare ids; tagged on load |
| Downloads: manifest, files, queue, held reports | yes, a folder each | unchanged, bare |
| History (`history-<account>.json`) | yes | unchanged, bare; an event goes to its song's account, all are read together |
| Not counted marks | yes | unchanged, bare |
| Recent stations | yes | a station seeded by an id goes to that account's list; one seeded by a name (artist, genre, decade, Your Station) to every account on; read as one list, newest first |
| Last.fm answers and the graph | yes, a cache folder | artists and tags are by name already; song answers for a set of accounts get that set's own folder (a cache, asked again) |
| Play state on the server | the server | section 6 |
| Mix ids (kind, key, day) | no ids of the server | unchanged |
| Widget snapshot (`account` names the covers) | one account | the set's name |
| Keychain: `credentials` and `accounts` | | unchanged; the accounts on are UserDefaults' `accountsOn`, their tags (no secret). `credentials` is one of them, for older builds |

No migration and no cache version bump: nothing on disk changes shape.

**The same music on two servers.** `AlbumMerge` already puts one album back
together from parts, by title, first album artist and year. Across servers
the parts overlap, so one more step:

| Level | Same when | Then |
|---|---|---|
| Artist | same name key (`NameKey.artist`), as the index does today | one artist; the others in the merge's `mergedInto` |
| Album | `AlbumMerge.key` and the year agree, and at least half of the smaller one's songs match | one album; `mergedIDs` |
| Song | same album (above), disc, track number, title key, length within 2 s | one song with its copies; the first account's is shown |
| Song only on one side (a bonus track) | | stays in the merged album |
| Other editions ("Deluxe"), same title by another artist | | apart, as today |

The song rule is the one `ServerContractTests` already proves on Jellyfin
against Navidrome: 358 songs matched by album artist, album, disc, track
and title, lengths within a second. Singles outside an album are not
matched in the first round.

| Merged value | Rule |
|---|---|
| Play count | the sum over copies (each server counts only what it streamed) |
| Last played, date added | the latest; the earliest |
| Favourite | any copy |
| Rating | the first copy that has one |
| Loudness, lyrics, credits, moods | the first copy that has them |

**Two users of one server** share every id, and each has their own
favourites and plays. Decided: only one of them on at a time (section 10,
answer 5).

## 4. Which copy plays

`Track` has no bitrate, so quality cannot lead yet. In order:

1. On this device (downloaded), from any account.
2. Its server answers. Offline becomes per account
   (`OfflineStore.isOffline` is one flag today).
3. The server is on this network (a private or `.local` address; Plex's
   `addresses` say local, remote, relay).
4. At Original quality, a lossless container (flac, wav) over a lossy
   one. An m4a counts as unknown: no server says whether it is ALAC.
5. The accounts' order in Settings.

Later, once bitrate is read: it goes between 3 and 4.

| When | What happens |
|---|---|
| A server stops answering mid-queue | the next song resolves again; a copy elsewhere plays, else the song is skipped and dimmed as offline songs are today |
| A song only on a silent server | dimmed (`refusesOffline`), per song |
| Everything silent | today's offline: only downloads play |
| The play is told to | the server it was streamed from, only. No play is ever told twice. |
| Heard offline | held in that account's `reports.json`, as now |

## 5. Writes

No server can hold another server's ids. So:

| Action | Rule |
|---|---|
| Favourite | every copy, at once; a silent server gets it when it answers (held like a play) |
| Rating | every copy whose account has ratings |
| New playlist | made on the server its songs are on. Songs of several: on one server, the others in by their copy there, else left out (section 10, answer 2) |
| Add to Playlist | the playlist's server. A song from elsewhere goes in by its copy there; with no copy there, it is left out and the sheet says how many |
| The picker in Add to Playlist | playlists that can take every picked song first; the rest under "Only some songs" |
| Remove, reorder, delete, picture | the playlist's server, as today |
| Don't Count Plays | this device, per account, as today |
| Sign out of one account | its files go as today; the others play on |

`MergedServer.createPlaylist` with ids of two accounts throws; the store
splits first.

## 6. The radio, mixes, history, handoff

Most of it is server-neutral already: the snapshot, the graph and Last.fm
work by artist and title keys.

| Part | Across servers |
|---|---|
| `LibrarySnapshot` | built from the merged, de-duplicated songs. Before de-duplication an artist on two servers would weigh double. |
| Similarity graph | by artist key: no change |
| Taste and the clock | from all histories read together, copies mapped to their one song |
| The server's mix | asked of the seed's account, when it has `.instantMix` and there is no Last.fm key. It only lifts songs the station already holds near, so a mix from one server cannot crowd out the other |
| Top songs | the first account on that has `.topSongs` and the artist |
| Home's mixes | from the merged library and history. A mix's draw uses a hash of the song's id, so mixes of the day change once when a second account comes on |
| On Your Hemony | each account's Playback Reporting where it answers (every device), added up, with this device's plays that none of those holds. The source line names each: "Jellyfin: every device. Navidrome: this device." |
| Scrobbling | each server scrobbles what it streamed: once |
| Downloads | one limit for the device; each song from its winning copy; a server that forbids downloads is passed over for a copy that allows them |
| The automatic keep | on the merged history; a song kept from any server is that song, held once |

Handoff and Play On take a queue, and a queue can now be mixed:

| | A queue of one server | A mixed queue |
|---|---|---|
| Handoff, Jellyfin or Emby on | as today | kept whole on the first Jellyfin or Emby: its state is JSON and holds tagged ids. Its own songs stay bare, so an older build still reads those. A Subsonic song in it is found only by a device signed in at the same address (section 3) |
| Handoff, only Subsonic on | as today | each server keeps its own songs of the queue; the others fall out |
| Handoff, only Plex | none, as today | none |
| Play On: Chromecast, Sonos, UPnP | as today | works: one song at a time, each from its own server's `castURL` |
| Play On: a Jellyfin or Emby client, a Subsonic jukebox | up to 100 songs | each target listed on its own server; it gets that server's copy of each song, up to 100 in a row. A song its server lacks is passed over and named ("“Song” isn’t on Navidrome.") |
| Being controlled | one session, as today | a session on each Jellyfin and Emby that is on; commands carry that server's ids |
| CarPlay, Siri, the widget | read the stores | nothing of their own: they follow |

## 7. Performance and caching

Measured today (`docs/RADIO.md`, "Speed", release build): the snapshot takes
102 to 162 ms for 20 000 songs and 343 ms for 50 000; the graph 187 ms for
50 000. N libraries cost what their sum costs.

| Question | Answer |
|---|---|
| On disk | one cache file per account, as now. Turning an account off drops it from memory, not from disk |
| Launch | every cache read at once, off the main actor; the first that is in shows; the merge runs again as each arrives |
| Refresh | per account, each with its own `lastAsked`; a slow server holds nobody up |
| The merge | one pass by key over albums and songs; 50 000 songs on each of two servers, measured below (step 2) |
| Tagging ids on load | one string per id. Not measured |
| Memory | N libraries of `Track`. Not measured; the 50 000 case is the one to watch on an iPhone |
| Artwork | a URL of the owning server; the image cache is by URL, so nothing changes. A merged album shows the winning copy's cover |
| Search | in memory over the merged index, as now |

## 8. The screens

On every client in the same round (`docs/design/SYSTEM.md`, parity
checklist), each in its own form.

| | Today | With several on |
|---|---|---|
| Settings › Accounts (iPhone, iPad, Mac) | rows, the one signed in checked, a tap switches | a switch on each row; the last one on cannot go off. Drag to order (the order is rule 5 of section 4) |
| Linux, Preferences › Accounts | `AdwActionRow`s, one checked | `AdwSwitchRow`s, the same rule |
| Account menu (Mac menu bar, iPad's and Linux's menu) | an inline picker, one chosen | check items, several checked |
| Add Account | the sign-in sheet | the same; the new account comes on, merged |
| Welcome | one server | unchanged: the first sign-in is one server. No "add more" on the welcome |
| Turning one on or off | a switch stops the music | the music plays on unless the playing song is only on the account going off |
| A silent server | the switch is refused | its row says "Not answering"; its songs dim; the rest plays |

Where a server's name shows. Only with two or more on, and as a fact in
words, not a coloured badge:

| Place | What |
|---|---|
| A playlist's facts | "12 songs · on Navidrome": a playlist lives on one server |
| A song's and an album's menu | a last quiet line, "On Jellyfin and Navidrome" |
| Two albums that did not merge but look alike | the server's name in the tile's second line |
| Downloaded, Settings › Downloads | bytes per account |
| Settings' footers | "AAC from Jellyfin, MP3 from Navidrome"; "Navidrome doesn't allow downloads for this account" |
| On Your Hemony | the source line (section 6) |
| Rows in lists | nothing |

Per client:

| Client | What changes |
|---|---|
| Linux | Preferences › Accounts, the primary menu, the facts lines; `AccountCheck` gains a two-account run |
| Mac, iPad | Settings, the Account menu, the facts lines; 1:1 with Linux |
| iPhone | Settings, the facts lines |
| CarPlay | nothing to build; lists come from the stores. Check: an account turned off pops to the root, as a switch does |
| Siri and Shortcuts | `Voice.find` searches the merged index; nothing to build |
| Widget | `WidgetSnapshot.account` becomes the set's name, so covers of another set never show |

## 9. The plan

Each step ships alone. S is days, M a week or so, L more.

| # | Ships | Seen by the listener | Risk | Effort |
|---|---|---|---|---|
| 1 | The kit: tagged ids and `MergedServer`, tested on two real servers | nothing | low: no app code calls it | S |
| 2 | The kit: the cross-server merge (albums, songs, copies, merged counts), with the 50 000 test | nothing | medium: a wrong merge hides music, so the rule is strict and tested on the two test servers' same library | M |
| 3 | The stores take a set of accounts: `LibraryStore` loads each cache and merges; history, downloads, recent stations and not-counted read and write per account; offline per account; the per-item `can` | nothing with one on. Behind a hidden setting, two on | high: every store. One account on stays on today's path | L |
| 4 | The switches, on every client, with the facts lines and the playlist rules; the queue, the station and the pages retagged when a second account comes on | several servers, one library | medium | M |
| 5 | Which copy plays, and falling back when a server goes silent | a song plays from the other server | medium | M |
| 6 | On Your Hemony added up; handoff and Play On with a mixed queue; the widget | the edges | low | M |
| 7 | Later: bitrate and MusicBrainz ids read, quality in the order of copies | better picks | low | M |

**Step 1 in detail.** All in `JukeboxKit/Sources/JukeboxKit/Server/`, owner
"Kit: servers".

- `AccountTag.swift`: `AccountTag(credentials)`, 8 hex digits;
  `tag.wrap(id)`, `AccountTag.split(id) -> (tag, bare)?`.
- `Retag.swift`: `Track.retagged(_:)`, and the same for `Album`, `Artist`,
  `Playlist`, `Genre`, `SearchResults`, `PlaybackReport`, `PlayState`,
  `Station`. Every id inside is mapped: a song's album and artists, its
  credits, an album's `mergedIDs`. Not mapped: `playlistEntryID`, image
  tags, `fileKey` (they go back to the same server with the item).
- `MergedServer.swift`: `MergedServer(members: [any MusicServer])`,
  a `MusicServer`.

| Call | What `MergedServer` does |
|---|---|
| By an id (`track`, `album`, `albumTracks`, `setFavorite`, `setRating`, `lyrics`, `streamURL`, `castURL`, `downloadURL`, `artworkURL`, `report`, `shareURL`, every playlist change, `instantMix`, `similarArtists`, `topSongs`) | split, ask that member with the bare id, tag the answer |
| Everything (`allTracks`, `allAlbums`, `allArtists`, `playlists`, `genres`, `search`) | every member at once, tagged, joined. A member that fails is left out; all failing throws |
| `createPlaylist` | the member of its songs; two members: throws `unsupported` |
| `capabilities` | the union. New: `capabilities(for: ItemID)` and `member(for: ItemID)` |
| `kind`, `credentials`, `savePlayState`, `playState`, `downloadsAllowed`, `currentCapabilities`, `signOut` | the first member's. These are the calls that do not fit; steps 3 and 6 stop using them on a merged server (they ask `members`) |

The casts that need `members` later:
- `as? JellyfinServer`: `YourYearLoader`, `PlayOn` (two), `RemoteControl`
  (two), `AppModel.refreshServer`, Linux's `RemoteCheck`;
- `as? SubsonicClient`: `PlayOn` (two);
- `as? any PlaylistCovers`: `ShareAndCover` (two).

Tests, `MergedServerTests`, in `dev/kit-test.sh` against the Jellyfin and
Navidrome test servers, which hold the same 358 songs:
- 716 songs, 108 albums, every id tagged, no two alike;
- every song asked back by its id is the same song, from its own server;
- a stream, a cover and a download URL point at the right host and carry
  the bare id;
- a favourite set through the merged server shows on that server only;
- a playlist made of one server's songs lands there; of two, it throws;
- with Navidrome stopped, the Jellyfin half still loads;
- a round trip of `retagged` over every model gives the model back;
- one member: every answer equals the plain server's with the tag added.

Done when the kit's tests pass and nothing in `Jukebox/` or `Linux/`
changed.

Built (branch `multi-server-1`). What the table left open, as decided there:

| Case | What `MergedServer` does |
|---|---|
| `artist`, `playlistTracks` | by the id, as the rest |
| An id of no member | the calls that throw: `notFound`; the URLs and `report`: the first member, as it is |
| `addToPlaylist` with another account's songs | throws `unsupported`, as `createPlaylist` |
| `createPlaylist` with no songs | the first member |
| A genre mix without an id; top songs by name alone | the first member with `.instantMix`; each with `.topSongs` in order, the first that has songs |
| `shareURL` | the item's account; another account's songs are left out of it |
| `savePlayState`, `playState` | the first member's, its own ids bare, others' tagged (section 6) |
| A collection station's own id | not tagged: it is a playlist's or a mix's, and the two cannot be told apart |

**Step 2, built.** `Server/LibraryMerge.swift`, owner "Kit: servers".
`LibraryMerge.merge([Library])` takes each account's songs, albums and
artists, tagged and each already through `AlbumMerge` on its own, in the
accounts' order. Never the joined list through `AlbumMerge`: it joins on
title and year alone and drops the second server's songs as duplicates.

What comes back:
- `library`: each song, album and artist once. The first account's is
  shown, with its id and its cover. A bonus track moves into the shown
  album. Every artist id inside points at the shown artist.
- `copies`: a song on two or more servers, every copy's id, the shown one
  first, in the accounts' order.
- `mergedInto`: every id that went into another (song, album, artist) and
  the id it went into.
- One library in: returned as it is.

The rule, as section 3 with what it left open:

| Case | What happens |
|---|---|
| Years | agree when equal, or when one has none: the song test guards |
| Disc, track number missing | disc 1, track 0, as the contract tests read them |
| An album without songs | never merged |
| Two items of one account | never one; at most one copy per account |
| A merged album's songs and length | counted again, each song once |
| An artist's album and song counts | the larger of the copies'; they overlap |
| An album's genres, an artist's | joined |
| Work, movement, bpm | the first copy that has them, as credits and moods |

`copies` and an artist's merged ids live in the result, not on `Track`
and `Artist`: the cache is per account and bare (section 3), and they
exist only in the merged library. Step 3 keeps them beside the library.

Speed: 50 000 songs on each of two servers (5 000 albums each, all
overlapping), one merge: 1.5 s in a debug build, run beside the other
tests (the test's debug bar is 6 s). The release number, against the bar of
500 ms, is not measured yet:
`dev/kit-test.sh -c release -Xswiftc -enable-testing --filter LibraryMerge`.

Tests: `LibraryMergeTests` (the rule, what stays apart, one and three
accounts, the 50 000) and `LibraryMergeServerTests` (the 358 songs of the
Jellyfin and the Navidrome test servers: 358 shown, each Jellyfin's with its
Navidrome copy, plays added up, every album merged).

What step 3 needs from it:
- `LibraryStore` runs `AlbumMerge` per account (it does today, lines 107
  and 574), then `LibraryMerge` over the set, again as each cache arrives.
- `LibrarySnapshot(tracks:)` takes `library.tracks`: no change there.
- History, downloads, recent stations and not-counted map an id through
  `mergedInto`; the per-item `can` asks every copy's account.
- Genres are not merged yet: two servers list "Folk" twice. By
  `NameKey.genre`, in step 3.
- `LibraryIndex` reads `Album.mergedIDs`, which now holds the other
  server's albums too. An artist has no `mergedIDs`: `mergedInto` serves.

**Steps 3 and 4, built.** One account on is today's path: its own server,
nothing wrapped, every map the identity (`AccountIDs(nil)`).

- Kit: `SavedAccounts.on`, `setOn`, `isOn` (the rules of section 10:
  only the active one on after the update, a new one on at once, the last
  one stays on, one user a server); `AccountIDs` (`load` tags, `save` gives
  the account's bare id or nil) and `server.accountIDs`.
- `Accounts` keeps the tags in UserDefaults' `accountsOn`.
  `AccountStores.server(for:)` makes the plain server or the
  `MergedServer`; `AppModel.setAccount(_:on:)` on both platforms.
- Turning one on or off is in place (`AccountStores.reopen`): `idMap` takes
  every id from the old set's form to the new one's; the queue
  (`PlayQueue.retag`, places and play kept), the station on air
  (`RadioController.resume`) and the context retagged; history, Don't
  Count Plays marks, recent stations, downloads and the library written to
  each account's files and read again. The pages go Home.
- Per account, on disk bare: history (one file each, read as one), marks,
  recent stations (a station by name to every account), downloads
  (manifest, queue, held plays to the song's account, offline and the
  download permission per account), the library cache (each account's own
  part kept beside the merged view, loaded and refreshed per member). A
  set of accounts has its own Last.fm answers folder.
- `library.can(_:for:)`, `accountNames(of:)`, the left-out count `add(_:to:)` returns; playlists
  made and added to on one server by copies (section 5).
- Screens: a switch on each account (Settings › Accounts, Preferences ›
  Accounts as `AdwSwitchRow`s), check items in the Account menus, "On
  Jellyfin and Navidrome" last in a song's and an album's menu, "· on
  Navidrome" in a playlist's facts, "2 songs aren't on Navidrome, so they
  were left out."
- Checked: `SavedAccountsTests`, `OfflineTests`; Linux's `AccountCheck`
  with Jellyfin and Navidrome on together (no tagged id in any file or
  default after it) and `QueueCheck` (a retag while playing);
  `ACCOUNTS=2 dev/linux-screens.sh`.

Since built: the accounts are dragged into order (Settings › Accounts,
Preferences › Accounts; `SavedAccounts.move`, `AppModel.moveAccount`,
which reopens in place); an account on whose server is silent says "Not
answering" under its card; Settings › Downloads has a "By Account" row
with each account's bytes.

Not yet: the server's name on two look-alike tiles; the footers per
server; section 5's "Only some songs" in the picker; one `lastAsked` per
account.

**Step 5, built.** `LibraryMerge.pick` ranks a song's copies by section 4;
`PlayQueue.chooseCopy` asks it at each song's address and keeps the choice
for that place in the queue. What section 4 left open:

| Case | What happens |
|---|---|
| "On this network" | the address's shape (`ServerAddress.isHomeNetwork`): a lookup could wait, and this is asked as a song loads |
| "At Original quality" | the stream's quality now is Original |
| The queue, the rows, the history | keep the song shown; only the stream and the reports name the copy (`Playing.reportID`), so the play is told to the server it came from |
| The song playing | keeps its copy to its end; the next one is chosen again |
| A stream fails on the network | its account counts as silent at once (`OfflineStore.presumeSilent`), so the next song does not try it too, until the server check hears it |
| Which songs can play, which rows dim | any copy will do (`OfflineStore.canPlay`); a song only on a silent server is passed over in the queue and dims (Apple; Linux's rows do not dim offline) |
| Downloads | not changed: a download is still of the song shown |

**Step 6, built.** Play On to a Chromecast or a Sonos (UPnP) gets each
song's chosen copy from its own server's `castURL`, a TV being unable to
play this device's files (`chooseCopy(here: false)`). A queue window of one
server's songs goes as before; one of two servers goes one song at a time.
A server on this computer's loopback, or one that sends the password
itself, keeps Play On here when it is any account on.

What section 6 left open, as built:

| Case | What happens |
|---|---|
| A Jellyfin client or a Subsonic jukebox | `PlayOn.look` asks each account's finder; the device keeps its account's `AccountIDs` and is sent that server's own ids. The queue plays that server's copy (`PlayQueue.copyThere`, kept as the entry's copy, so a jukebox's plays are reported there) |
| A song the target's server lacks | passed over, as offline passes over a song not on the device, and said. The window stops before it; chosen while it plays, the target starts at the next song it has. |
| Being controlled | `RemoteControl` opens one session per Jellyfin or Emby that is on. Ids in are `ids.load`; what it says it plays is that server's copy, and nothing when it has none |
| Handoff, a Jellyfin or Emby on | kept whole on the first one in the order, wherever it is (`MergedServer.keeper`) |
| Handoff, only Subsonic | each keeps its own songs (`MergedServer.own`); when the current song is another server's, its next own song, from the start. Read back: the newest of their states |
| On Your Hemony | the history keeps the song shown, which may have streamed from another server's copy. So a play here counts unless a server reported one of its copies while it played (`YourYear.plays(reported:)`) |
| The widget | its snapshot's `account` is the set's folders joined, so a mix's cover is the set's |

Checked in `AccountCheck` with Jellyfin and Navidrome on: the jukebox gets
Navidrome's copy by its own id and passes over a song Navidrome lacks; a
mixed queue's state comes back whole and Jellyfin keeps its own song bare;
Jellyfin lists this device and its Play plays here; On Your Hemony names
both. Kit: `MergedServerTests.playStateKeepers`,
`YourYearTests.severalAccounts`. No test server has a Subsonic jukebox on,
so that player is checked with a stand-in only.

## 10. Decided

Decided on 30 November 2026; each proposal stands:

| # | Question | Decided |
|---|---|---|
| 1 | The same album on two servers | one album (step 2 builds it) |
| 2 | A playlist with songs of several servers | it lives on one server; a song from elsewhere goes in by its copy there, else not. No playlist kept only on this device |
| 3 | Someone with several accounts already, after the update | only the current one stays on; the listener turns on the rest. A newly added account comes on at once |
| 4 | Which copy plays | downloaded, then answering, then this network, then lossless, then the listener's order in Settings (section 4). Not always the highest bitrate |
| 5 | Two users of one server on at once | no: hearts and plays are one person's. Only one of them on at a time |
