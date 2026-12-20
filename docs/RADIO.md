# The radio: how it chooses

A station starts from a song, artist, album, genre, decade, playlist or mix,
the listener's taste, the new, or the loved. It plays until stopped, stays
near its seed, keeps its rules, and reacts at once to skips, thumbs and songs
heard to the end.

- Code: `HemonyKit/Sources/HemonyKit/Radio/`, `Library/LibrarySnapshot.swift`,
  `Sound/Sound.swift`. Foundation only.
- Tests: `HemonyKit/Tests/HemonyKitTests/Radio*.swift` and `LastFM*Tests.swift`.
  Run `dev/kit-test.sh --filter Radio`; measurements print on lines starting
  `RADIO-EVAL`, `RADIO-CRITIC`, `RADIO-QUEUE`, `RADIO-MIX`, `RADIO-NEAR`,
  `RADIO-LATE`.
- Ideas for more data: `radio-alternatives.md`.

## How a station picks the next song

One dial, adventurousness `a`, from 0 (near and known) to 1 (further out and
new). Default 0.35.

1. The seed becomes a profile: weighted artists, genres, an era, sometimes
   tracks, plus the seed artists' graph neighbours.
2. Each track gets a closeness, 0 to 1: its best channel (artist, genre,
   track, era) plus a quarter of the second. The best channel is the reason
   shown in Up Next.
3. Closeness becomes a score with taste, familiarity and freshness.
4. The session adjusts it: skips, thumbs, likes, variety, loudness, sound.
5. The rules filter what may play now.
6. One track is drawn at random from the best K = 8 + 52a, weighted by score.
7. When nothing passes, the station loosens step by step. It never stops.

## The parts

| Type | What it is |
|---|---|
| `LibrarySnapshot` | The library indexed by track: artists, genres, album, year, song, and reverse indexes. |
| `TasteProfile` | Affinity per track, artist and genre (−1 to 1), familiarity per track (0 to 1). |
| `SimilarityGraph` | Weighted artist edges and one-way track edges, from the library (`fromLibrary`) plus ListenBrainz. Codable, cached. |
| `Station` | A seed with a stable id (`artist-radiohead`), title and covers. |
| `RadioSession` | One station playing. A value type held by `RadioController`. |
| `SplitMix64` | Seeded random numbers: one seed gives the same station on every client. |

## The library as the radio reads it

- Joined tags are split. Artists on `;`, `|`, `feat.`, `ft.`, `featuring`;
  `&`, `and`, `/` stay inside ("AC/DC"). Genres on `;` and `|`.
- "Various Artists" is nobody. A name NameKey folds to nothing ("!!!") keeps
  its lower-case spelling as key.
- Use `snapshot.artistKeys(of:)`, `primaryArtistKey(of:)`, `genreKeys(of:)`.
  `Track.artistKeys` does not split and costs about 25 µs a name on Linux.
- An artist's genres and era come from records filed under them, not guest
  spots.
- One artist plus one title is one song, across albums, remasters, live and
  edits. A suffix is dropped only when it names the recording; movements and
  remixes stay apart. History stores song keys (`Index.track(of:)`).
- A joined genre seed ("Rock; Shoegaze") plays its parts weighted by
  `genreSpecificity` (`LibrarySnapshot.genreSeed`), named after the most
  specific part.

## Outside knowledge: ListenBrainz

Last.fm refuses reads without Last.fm Pro since 1 December 2026. The radio
asks ListenBrainz and MusicBrainz (`ListenBrainzClient`), no key needed.
`SimilarityService` asks a `SimilaritySource`; the Last.fm client stays for
scrobbles only.

| Question | Source |
|---|---|
| Artist ID | labs `acr-lookup` on one library song, 50 a call |
| Similar artists | labs `similar-artists` |
| Similar songs | `acr-lookup`, then labs `similar-recordings` |
| Genres | MusicBrainz `artist/{id}?inc=genres` |
| Top songs | the server's, where it has them |

- Scores are scaled so the strongest is 1. Genre votes scale to 100.
- A miss or duet is cached as "not found" for 30 days.
- Rate: one request a second to labs, one every two seconds to MusicBrainz.
  A MusicBrainz 503 retries after 4, 8 and 16 s.
- Cache files: `lastfm-*.json`. Similar data expires after 30 days, tags
  after half a year. A 400 is a failure, never an empty answer.

### Last.fm's key

Hemony ships its own key, for scrobbles only. A key stored by an older version
is removed at launch. Never in git: Apple builds read
`~/.config/hemony-ci/lastfm-app-key` on the runner (`ci/app.sh`,
`docs/RELEASE.md`); Linux reads `LASTFM_APP_KEY` from `.env` or the
environment, and `dev/linux-build.sh` writes the gitignored
`Linux/App/AppKeys.swift`.

### Enhance Radio

`AppSettings.enhanceRadio` turns ListenBrainz and AcousticBrainz on or off
together. On by default, offered once after the first sign-in (Better Radio).
Off: no new lookups, cached answers still used, and the server's mix is
asked. `RadioController.enhanceRadioChanged` drops pending questions.

Failures show one line under the switch and on the station page
(`SimilarityService.trouble`, `SourceTrouble`):

- 401 or 403: "ListenBrainz isn’t taking Hemony’s questions; stations use
  your library for now". Retried at next launch.
- 429, no answer, or three errors in a row: "ListenBrainz isn’t answering;
  stations use your library for now". Retried after a minute, doubling to an
  hour (`retryAt`).

### Last.fm's tags

Now MusicBrainz genres. `SimilarityService.enrichTags` asks 150 artists a
round, most liked first, cached in `lastfm-tags.json`. `radioSnapshot(for:)`
adds each artist's five strongest genre tags (count ≥ 10, no "seen live",
countries, decades or own name) at 0.5 × count / 100; a file genre counts 1.
Only the radio uses them. Measured in `LastFMTagsTests`: artist stations in
cluster 0.847 with poor tags, 0.977 with tags at 0.5.

## Taste

Evidence `e` per track: favourite +2; play count `p` +0.8 · log₂(1 + p) with
a 90-day half-life, floor 35%; device events completed +1, partial +0.3,
skipped −0.8, liked +3, disliked −4, with a 21-day half-life. Uncounted plays
(`ARCHITECTURE.md`, "Not counted") leave nothing.

- Track affinity `tanh(e / 3)`.
- Familiarity `1 − e^(−n/3)`, a favourite at least 0.6. `n` is plays plus
  0.5 per partial or like, 0.25 per skip or thumbs down.
- Artists and genres sum their tracks (guests half, dislikes half), scaled
  by the listener's 90th percentile (75th for genres).
- A thumbs down keeps a song off every station for `thumbsDownDays` (183),
  except a song station started from it.
- A skip of a well-known song counts only near that hour ("not now").

## The clock

Only Your Station reads it (`TasteData`):

1. Event nearness `k = e^(2·(cos(2π·Δhour/24) − 1))`, × 0.3 on the other
   kind of day.
2. Per artist and genre, `L = ln((near + 0.05) / (rest + 0.05))`, capped at
   1, 0 below ln 1.6.
3. `λ = n / (n + 12)`, `n` sessions near now (45-minute gap splits).
4. Scores × `e^(λ·L)`. At `λ·L` ≥ 0.3 the reason is "Often on weekday
   mornings" (`PickReason.timeOfDay`).

`RadioClockTests`: Jazz on Tuesday 08:00 goes from 0.177 to 0.398 of picks.

### Scrobbles

Off (`AppSettings.offersLastFMUser` is false). With a username,
`SimilarityService.scrobbles` reads 90 days of `user.getRecentTracks` into
`lastfm-scrobbles.json` and feeds the clock only, at 0.5 of a device play.
Nothing is ever written to Last.fm.

## The similarity graph, from the library

Only artists sharing a genre get an edge.

| Evidence | Weight |
|---|---|
| genres | weighted Jaccard, genres weighted by `ln(1 + artists / artists with it)`; at most 0.6 |
| guests | 0.45 to 0.65 for one to three shared tracks; 40% of that without shared genre |
| era | up to 0.15 for the same median year, 0 at ten years |

Combined as `1 − (1−a)(1−b)(1−c)`. Each artist keeps its 30 strongest edges;
edges under 0.03 drop. `addArtistEdge` and `merge` keep the heavier edge;
`addTrackEdge` is one way.

## Each step in detail

### Seeds

| Seed | Profile | First track |
|---|---|---|
| `.track` | its artists 0.88, similar songs' artists 0.6, year ±5 | the track |
| `.artist` | the artist 0.88, their genres and median year | a best-liked song |
| `.album`, `.collection` | artists by share, genres, era | a best-liked track from it |
| `.genre` | the genre, related genres, its artists' neighbours | a best-liked track of it |
| `.decade` | liked artists and genres in it | a best-liked track from it |
| `.personal`, `.discovery` | 30 artists, 12 genres, 300 tracks liked most | top 30, or unheard |
| `.favorites` | favourites as a 0.85 channel | a favourite |

Neighbours: edge × 0.95; a neighbour's neighbour × 0.8 × a. A seed not in
the library plays as Your Station.

### Closeness

| Channel | Value |
|---|---|
| artist | profile weight; a guest 0.7 of it |
| genre | coverage of the profile's genres, best track at 0.7 (0.9 on a genre station) |
| track | seed 1, similar tracks 0.35 to 0.95, `addCandidates` up to 0.9 × weight |
| era | decade station 1 inside; elsewhere × 0.65 to 1 |

At low `a` closeness is scaled by genre fit (no fit keeps 40% at 0, all at
1). Outside similar tracks skip that.

### Score

`base = closeness^γ × e^(taste) × familiarity × freshness`

| Term | Value |
|---|---|
| γ | 2.4 − 1.8a |
| taste | (1.2 − 0.7a) · track + (0.5 − 0.2a) · artist + 0.2 · genre |
| familiarity | e^(1.4 · (1 − 2a) · (familiarity − 0.35)); Discovery favours the unheard |
| freshness | 1 − 0.75 · 2^(−hours since heard / 48) |
| `addCandidates` | × (1 + weight) |
| server mix | × (1 + a · weight) |

### Session factors

| Factor | Value |
|---|---|
| skips | e^(−0.45 · artist pressure − 0.6 · Σ genre pressure²) |
| thumbs down | artist × 0.02, guest × 0.25 |
| variety | ÷ (1 + 0.5 · artist's tracks in the last 30) |
| likes | × (1 + 1.5 · similarity), halving every 15 tracks |
| loudness | free within 2 dB of the station's gain, then a bell of width 1.2 + 4a dB |
| sound | see "How it sounds" |

### Rules

- A song repeats only after `noRepeatHours` (12) of music.
- At least `artistSeparation` (3) tracks between two by one artist.
- Never two from one album back to back.
- Nothing heard in the last `noRepeatHours` (`recentlyPlayed`).
- On an artist, song or album station, the seed artist at most one in five.
- Never a song with a thumbs down.

When nothing passes: a song station below 0.7 retries its neighbourhood with
separation halved, then off; then the whole library, songs far off the
station's length held back; then the cap, separation, album rule and recent
rule loosen in turn; last, songs from this session return.

### Listening

`record(_:)` rescores before the next pick (2.2 ms on 20 000 tracks).

| Event | Effect |
|---|---|
| `.finished` | profile drifts toward it, at most 30% |
| skip | artist pressure 1, genre pressure by how much the genre set the track apart; fades 2% a track |
| thumbs up | as three completions; artist and neighbours lifted |
| thumbs down | song gone; artist × 0.02 (× 0.12 on that artist's own station) |
| `.removed` | a skip at 1.5, not written to history |
| `.removedArtist` | a skip and the artist × 0.02 on this station |

`ruledOut(queued ids)` returns queued songs the session now learnt against.
`returnUnplayed` restores the fade they cost.

## The server's mix

Jellyfin's InstantMix is any song sharing a genre with the seed, so from a
song with no genre it is the whole library. The rule: the server's mix
places nothing. It only lifts songs the station already holds near, × (1 +
a · weight), and is asked only with Enhance Radio off, at weight 0.5.
`RadioServerMixTests`: off-genre picks on a piano station went from 0.103 to
0.

## How it sounds

`SoundService` (`Sound/Sound.swift`) and `RadioEngine.soundFit` use
AcousticBrainz by MusicBrainz ID.

- Real library coverage: 0.909 of songs matched, 0.735 with data.
- Axes kept: acoustic, relaxed, danceable.
- A song without data takes its artist's mean; unknown entirely, it counts
  0.6.
- The station's sound is the median of its own artists' songs or its best
  100, halfway to the song before. Within 0.15 RMS all equal, then a bell
  0.08 wide at 0, 0.38 at 1.
- Lookups wait for a network that costs no data.

`RadioSoundTests`: without similarity data, calm artists on a piano station
rise from 0.342 to 0.856 of picks at 0.

## A song station's neighbourhood

- Artists of the seed's similar songs join through the seed artist at 0.6,
  also when they arrive late.
- When a station's artists get new data, `RadioSession.takeUp` adopts the
  new library and graph; what was learnt stays and the songs after the next
  are chosen again.

`RadioNeighbourhoodTests`: strangers 0.759 → 0 at 0. `RadioLateDataTests`:
late similar artists go from 0 to 0.419 of picks.

## Measured

`RadioFixtures.swift`: 60 artists, 8 clusters, 1 819 tracks.
`RadioRealLibraryFixture.swift`: the 358 tracks of
`dev/jellyfin-test-server.sh`, checked live when `JELLYFIN_URL` is set.

| a | in cluster | unheard | artists in 50 | rule violations |
|---|---|---|---|---|
| 0 | 0.971 | 0.339 | 7.8 | 0 |
| 0.35 | 0.962 | 0.440 | 8.6 | 0 |
| 1 | 0.791 | 0.815 | 15.0 | 0 |

A thumbs down on artist X cuts X's songs in the next 30 from 5.25 to 0.02.
`RadioCriticTests` covers tiny libraries, missing genres, duplicates, very
long sessions, runs of skips and name spellings.

### Speed

Release build, 20 000 tracks, one Xeon core at 2.1 GHz:

```
KIT_DIR=… dev/kit-test.sh -c release -Xswiftc -enable-testing --filter "RadioPerformance|RadioCriticTests.testFiftyThousand"
```

| | 1 914 artists | bar |
|---|---|---|
| `LibrarySnapshot(tracks:)` | 162 ms | 500 ms |
| `SimilarityGraph.fromLibrary` | 77 ms | |
| session + first `next(5)` | 4.2 ms | 300 ms |
| `next(5)` | 0.3 ms | 50 ms |

Debug builds are held to 12 times the bar. Nothing depends on Dictionary
order.

## Building on it

- Mixes (`MixGenerator`, `MixBuilders.swift`): a `.collection` session with
  `randomSeed: SplitMix64.stableSeed("daily-1-2026-11-08")`, then `next(40)`.
- `RadioController`:
  - hold 15 ahead (`RadioController.ahead`), refill below 11;
  - after a skip or thumbs: `record`, `returnUnplayed(queued ids)`, `next(n)`;
  - after `PlayQueue.removeUpcoming`: `record(.removed)`, `returnUnplayed`
    of it and of `ruledOut(queued)`, then `next`;
  - allow one id more than once per session;
  - taking back a thumbs down must write an event (`.liked`), or the song
    stays off for half a year;
  - pass `history.trackIDs(since: now − noRepeatHours, in: snapshot)` as
    `recentlyPlayed`;
  - similar tracks via `addCandidates` at about 0.8; late data via `takeUp`;
  - build snapshot and graph off the main actor.

## Limits

- The library alone knows tags, guests and years.
- AcousticBrainz stopped in 2022; a quarter of a real library has no data.
- Adventurousness is not stored per station.
- Repeats grow in very long sessions.
- Songs match by artist and title: a cover is another song.
