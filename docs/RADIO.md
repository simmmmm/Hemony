# The radio: how it chooses

The radio is the app's most important feature. A station starts from anything: a song, an artist, an album, a
genre, a decade, a playlist or mix, the listener's own taste, the new, the
loved. It plays for as long as it is left on, stays near its seed without
being the same, keeps its rules, and listens: a skip, a thumbs up or down, or
a song heard to the end changes what comes next at once.

Code: `JukeboxKit/Sources/JukeboxKit/Radio/` and
`Library/LibrarySnapshot.swift`, Foundation only. Every number here is
printed by a test in `JukeboxKit/Tests/JukeboxKitTests/Radio*.swift`
(`dev/kit-test.sh --filter Radio`; lines starting `RADIO-EVAL`,
`RADIO-CRITIC` for "What it does when …", `RADIO-QUEUE` and `RADIO-MIX`).
What could make it choose better, from open data: `radio-alternatives.md`.

## How a station picks the next song

One dial runs through all of it: adventurousness, 0 (near and known) to 1
(further out and new), 0.35 by default.

1. **The seed becomes a profile**: weighted artists, genres, an era, and for
   some seeds tracks of their own. The seed artists' neighbours in the
   similarity graph join it; further out, their neighbours too.
2. **Every track gets a closeness** to that profile, 0 … 1: its best match
   (by artist, genre, track or era) plus a quarter of the second best. The
   best match is also the reason shown under it in Up Next.
3. **Closeness becomes a score**, with the listener's taste, how familiar
   the song is, and how long since it was heard.
4. **The session adjusts the score** for what it has learnt: skips, thumbs,
   likes, and artists heard lately.
5. **The rules decide what may play now**: no song again too soon, three
   tracks between two by one artist, never one album back to back, the seed
   artist at most one in five, nothing thumbed down.
6. **One track is drawn at random** from the best 8 to 60 left (more at a
   higher dial), in proportion to score.
7. **When nothing is left**, a song station below 0.7 tries its
   neighbourhood with separation loosened; then the station looks wider,
   then loosens the rules one at a time. It never stops on its own.
8. **Feedback counts at once**: the scores are worked out again before the
   next pick.

## The parts

| Type | What it is |
|---|---|
| `LibrarySnapshot` | The library at one moment, indexed by track number: each track's artists, genres, album, year and song; the tracks of each artist, genre, album, decade and song; how specific each genre is; which genres go together. Made once, read by everything. |
| `TasteProfile` | What the listener likes, −1 … 1, for every track, artist and genre, and how familiar each track is, 0 … 1. From Jellyfin's favourites and play counts and this device's history. |
| `SimilarityGraph` | Who sounds like whom: artists (and, from the outside source, tracks) with weighted edges. From the library alone (`fromLibrary`), merged with ListenBrainz's (Last.fm's before) while Enhance Radio is on. Codable, kept on disk. |
| `Station` | A seed with a stable id ("artist-radiohead"), a title ("Radiohead Radio") and up to four covers. |
| `RadioSession` | One station playing: hands out tracks a few at a time, takes feedback, takes tracks back to choose again. A value type; `RadioController` in the app holds one. |
| `SplitMix64` | The radio's own random numbers, so a seed gives the same station everywhere (and the mixes can use the date as a seed). |

## The library as the radio reads it

### Names

Jellyfin 12.4 gives a joined tag as one name. On the test server 92 of 358
tracks have an artist like "MC Polder; Lyric Engine", and 294 a genre like
"Hip-Hop; Nederhop". The snapshot splits them:
- artists on ";", "|" and "feat." / "ft." / "featuring"; "&", "and" and "/"
  stay inside a name ("Simon & Garfunkel" and "AC/DC" are one artist);
- genres on ";" and "|"; "/" stays inside ("Singer/Songwriter" is one genre).

A part gets the id that name has elsewhere in the library, usually as an
album artist. "Various Artists" is nobody: on a compilation the song is by
its performer. A name NameKey folds to nothing ("!!!", "†‡†", punctuation
only) keeps its own lower-case spelling as its key, so each is an artist
and its station opens with them. With the empty key such a band had no
artist at all, and "!!! Radio" opened with someone else's song.

After splitting, the test server has its true 23 artists and 23 genres.
`snapshot.artistKeys(of:)`, `primaryArtistKey(of:)` and `genreKeys(of:)`
give the split keys, precomputed. `Track.artistKeys` runs NameKey on every
call (about 25 µs a name on Linux) and does not split. `PlayEvent(track:…)`
stores the split keys, so the history of a song that has left the library
still finds its artists.

An artist's genres and era come from the records filed under them; a guest
spot is someone else's record. MC Polder guesting on a jazz trio's album does
not make him jazz. Measured: with guest spots counted, Jazz and Nederhop came
out as "related genres" on the test server, and Jazz Radio played four
Nederhop songs in twenty.

### Songs

Tracks filed under one artist with one title are one song: "Karma Police" on
OK Computer, on the best-of, "(Remastered 2011)", "[Live]" or " - Single
Version". A part in brackets or after " - " is left out only when it names
the recording (remaster, live, version, edit, demo, mono, acoustic, single,
deluxe, feat., …). "Symphony No. 5 - II. Andante" stays apart from "- I.
Allegro", and a remix is a song of its own. The key is plain Swift, as
NameKey.title costs 25 µs a call on Linux.

The radio and the mixes play a song once, whichever recording. Its
familiarity is that of its most played recording, its last play the latest
of them, and a thumbs down or a skip counts for all of them. Each play in
the history keeps its song's key, so when the server gives the songs new
ids, the plays and thumbs find their song by it (`Index.track(of:)`). The test
server's 358 tracks are 351 songs (its made-up titles repeat within an
artist seven times).

### A genre the server lists joined

Jellyfin's /MusicGenres lists a joined tag as one genre: 19 of the test
server's 23 are like "Rock; Shoegaze", where the snapshot has "Rock" and
"Shoegaze". A genre seed the snapshot does not know is split the same way
(";" and "|"), and the station is the parts the library has
(`LibrarySnapshot.genreSeed`):
- each part weighted by how specific it is (`genreSpecificity`), as a tag
  goes from the general to the particular: "Rock; Shoegaze" is rock 0.40
  and shoegaze 0.60 on the test server;
- the parts' artists, by those weights, lead to their neighbours, as on any
  genre station;
- it opens with one of the tag's own songs, which carry every part;
- it is named after the most specific part, "Shoegaze Radio" ("Rock;
  Shoegaze Radio" reads as a tag), with every
  part in the subtitle ("Shoegaze and Rock from your library"). The id stays
  the seed's ("genre-rockshoegaze").

With none of the parts in the library, it is Your Station under the seed's
name. With one genre, every weight is 1 and it is the station it always was.

### Outside knowledge: ListenBrainz

Since 1 December 2026 Last.fm refuses every read from a key whose owner
has no Last.fm Pro (HTTP 403, error 33), Hemony's included. Since 4
December 2026 the radio asks ListenBrainz instead (`ListenBrainzClient`),
which needs no key. `SimilarityService` asks a `SimilaritySource`; Last.fm's
client is one too and stays in the kit, but the app gives it only the
listener's scrobbles.

| Question | Last.fm | ListenBrainz |
|---|---|---|
| Who the artist is | the name; a page per spelling (artist.search) | a MusicBrainz ID, from one library song by them (labs `acr-lookup`, 50 a call) |
| Similar artists | artist.getSimilar | labs `similar-artists` |
| Similar songs | track.getSimilar | `acr-lookup` for the song's ID, then labs `similar-recordings` |
| An artist's genres | artist.getTopTags | MusicBrainz `artist/{id}?inc=genres` |
| An artist's top songs | artist.getTopTracks | none: `popularity/top-recordings-for-artist` wants a token (401); the server's top songs where it has them |
| The listener's plays | user.getRecentTracks | still Last.fm, by the name in Settings |

- ListenBrainz scores are counts of shared listening sessions (for Nils
  Frahm: Ólafur Arnalds 3334, Max Richter 2900). Each answer is scaled to
  its strongest, 1, as Last.fm's match. MusicBrainz's genres are votes
  (3, 3, 1), scaled to 100 and read as Last.fm's tags were.
- An artist is looked up by a song of theirs, so a name spelled without
  its accent still finds the right one. An artist the lookup names
  together with another (a duet), or not at all, is kept as "not found"
  for 30 days, as Last.fm's empty answers were.
- One request a second to the labs host, the sound lookup's
  (`SoundService`) included, and one every two seconds to
  MusicBrainz: its limit is per address, shared by the devices of a home.
  A "busy" from MusicBrainz is asked again after 4, 8 and 16 seconds
  before the radio rests.
- The answers go into the same files (`lastfm-*.json`), in the same shape.
  Last.fm's answers from before stay until they are 30 days old (tags:
  half a year).
- A dataset the labs host no longer serves answers 400: a failure, said as
  "ListenBrainz isn’t answering", never kept as an empty answer.
- The kit reads no MusicBrainz IDs from the server. Jellyfin's
  `ProviderIds` and OpenSubsonic's `musicBrainzId` would save the lookup.
- The measurements further down were made with Last.fm's answers.

### Last.fm's key

Hemony ships its own key (21 November 2026), and since 24 November 2026
only that one. There is no field for a key
of one's own; one kept from before is removed at launch
(`AppSettings.lastFMKey`). The key is never in git: the Apple builds read it
from `~/.config/jukebox-ci/lastfm-app-key` on the runner (docs/RELEASE.md),
Linux from `LASTFM_APP_KEY` in `.env` or the environment
(`dev/linux-build.sh` writes the gitignored `Linux/App/AppKeys.swift`). Since
ListenBrainz it serves the listener's scrobbles alone; a build without it
reads none.

Enhance Radio (Settings › Radio, Preferences › Radio on Linux;
`AppSettings.enhanceRadio`) is one choice for ListenBrainz and AcousticBrainz
together: both on or both off (24 November 2026). On by default, asked once right after the first sign-in
(Better Radio, Turn On or Not Now); off if either of the two switches before
it was turned off. Off, `enhancesRadio` is false: the service has no client,
so no new similar artists or songs, no tags, no scrobbles, no sound looked
up, and the server's mix where it has one. Switched off mid-session, the
questions still waiting are dropped (`RadioController.enhanceRadioChanged`).
What they answered before stays on disk and is still used.

When the source says nothing, the app says so, calmly and the same on every
client (23 November 2026), by the source's name (`SourceTrouble`):
`SimilarityService.trouble`, one line under the switch and on a station's
page, no pop-up.
- Refused (401 or 403; for Last.fm a refused key): "ListenBrainz isn’t
  taking Hemony’s questions; stations use your library for now". Not
  asked again until the app opens again.
- "Rate limit" (429, or MusicBrainz's 503) after three tries, no answer,
  or three of the source's own errors in a row: "ListenBrainz isn’t
  answering; stations use your library for now". Nothing is asked for a minute, then the app asks again
  (`retryAt`); each rest that ends without an answer is twice the last, up
  to an hour. The first answer ends it.
- A round cancelled (a newer one, the switch) is no trouble.

### Last.fm's tags

Since 4 December 2026 the tags are MusicBrainz's genres, asked the same way
("Outside knowledge"); the page choosing below is Last.fm's alone, and the
measurements were made with its tags.

Tags are the radio's weakest link (18 November 2026). With a key,
`SimilarityService.enrichTags` asks artist.getTopTags for 150 artists a
round, the most liked first, then the rest by their number of songs. The
answers are kept in `lastfm-tags.json` and asked again after half a year.

`radioSnapshot(for:)` gives the library with them
(`LibrarySnapshot(tracks:artistTags:)`):
- each artist's five strongest tags that name a genre (count 10 or more;
  not "seen live", "favorites", a country, a decade or their own name), on
  the songs filed under them, after the files' own genres;
- at 0.5 × the tag's count / 100 (so 0.5 at most); a genre of the files'
  own counts 1, and a tag the files already have adds nothing;
- the weight counts wherever genres are summed: the graph's genre
  shares, the seed's profile, a track's genre fit, its genre taste, the
  clock's genre lift, a genre station's own artists;
- a genre keeps the files' spelling ("Shoegaze"; a tag-only one is
  "Dream Pop"); a genre's own tracks, where its station opens, stay the
  files'.

**Which page.** Last.fm keeps a page per spelling, and autocorrect (and
artist.getCorrection) answers a name that has a page with itself. An
"Angele" filed without the accent is a page of 2 345 listeners tagged "Slayer"
and "Megadeth"; hers is "Angèle", 508 456 listeners, "pop", "indie pop",
"french pop". So the tags start with artist.search, and of the pages whose
name is the artist's but for accents, case and spacing (NameKey), the
three most listened to are asked. The one whose genre tags agree best
with the library wins: the files' genres of the artist's own songs, and
the tags of their neighbours in the graph. Where the library says
nothing, as for her (no genre, no neighbour), the page most listen to,
and the files' own spelling unless another has twice its listeners. Of
286 artists asked from a real library, 110 names have several pages; two move to another
spelling, "Angèle" and "Blue Öyster Cult" (2.0 million listeners against
470 000). The pages a little bigger were the same artist joined otherwise
or a stray bracket, and stay as filed. Every later question about the artist (similar artists, songs, top songs)
goes to that page. One call more per artist, every half year; an answer
from before (no page kept) is asked again once. Tested in
`LastFMTagsTests`: her case from Last.fm's answers, and a "Ghost" whose
smaller page agrees with the files' Jazz beating a far bigger "Ghöst".

The app reads it for the radio only. Genres, Home's mixes and offline keep
the files' genres. Without a key, or with no tags yet, it is the library
itself.

Measured (`LastFMTagsTests`): RadioFixtures' library with poor tags, a
third of the artists without a genre, the rest with only the broad one
("Rock", never "Shoegaze"). Last.fm's answers (a recorded fixture in its
documented shape) give the cluster and the sub-genres, with "seen live",
a country and a decade. Every sixth artist also has a wrong genre, every
fourth its own name, and every tenth is unknown to Last.fm.

| | artist stations, in cluster | same sub-genre | genre stations, in cluster | Jazz at Tuesday 08:00, with the clock |
|---|---|---|---|---|
| poor tags | 0.847 | 0.259 | 0.995 | 0.170 → 0.422 |
| + Last.fm at 0.25 | 0.970 | 0.276 | 0.999 | 0.178 → 0.412 |
| + Last.fm at 0.5 | 0.977 | 0.317 | 0.993 | 0.168 → 0.413 |
| + Last.fm at 1 | 0.956 | 0.323 | 0.953 | 0.180 → 0.428 |
| the files' full tags | 0.962 | 0.383 | 0.943 | 0.177 → 0.398 |
| full tags + Last.fm at 0.5 | 0.960 | 0.381 | 0.927 | 0.167 → 0.407 |

At 0.5 an artist station stays in its cluster as well as with full tags,
and gets about half the way to its sub-genre. At 1 the noise
counts as much as the files: genre stations fell to 0.953. On a library
already well tagged it changes little. Its ceiling is Last.fm's
listeners: a tag says what they call an artist, not what each song is.

The test server's 19 joined genres × 10 random seeds × 20 picks
(RadioRealServerTests):

| | opens in the tag | picks with the part named | with any part |
|---|---|---|---|
| before: the seed's key only (Your Station) | 7 of 190 | 0.00 | 0.14 |
| the most specific part alone | 160 of 190 | 0.37 | 0.73 |
| the parts, by specificity | 190 of 190 | 0.35 | 0.81 |

In the 14 whose most specific part is one artist's, that artist plays every
fourth song, as often as separation allows: "Rock; Shoegaze" is Velvet
Static at 0.25 and rock or shoegaze at 0.72 ("Shoegaze" alone 0.69). The
lowest, "Classical; Piano", is at 0.47, with two classical artists for every
four slots. The live server's /MusicGenres has the same 23 names, and a
station from each opens in its tag.

## Taste

Each track's evidence, `e`:
- a favourite: +2;
- a play count `p`: +0.8 · log₂(1 + p), fading with the last play (a
  90-day half-life, never below 35%: forty plays two years ago is still
  liking);
- each event in this device's history: completed +1, partial +0.3, skipped
  −0.8, liked +3, disliked −4, fading with a 21-day half-life (measured: a
  completion three weeks ago counts 0.51 of one today; the test allows
  0.45 … 0.55). A skip of a song the listener knows is "not now" (below).
- a play not counted (Don't Count Plays, Private Listening;
  ARCHITECTURE.md, "Not counted") leaves no event and no play count, so
  taste, the clock and the station's own listening never hear of it.

| | Formula |
|---|---|
| track affinity | `tanh(e / 3)` |
| familiarity | `1 − e^(−n/3)`; a favourite at least 0.6 |

`n` is plays: the larger of Jellyfin's count and this device's completions
(the player reports each completion to Jellyfin, so not both), plus half a
play for each partial or like and a quarter for each skip or thumbs down.

Artists and genres add up their tracks' evidence: the artist a track is
filed under fully, a guest half, dislikes at half (one bad song is not a bad
artist). History of tracks no longer in the library still counts for their
artists and genres. The total is scaled by the listener's own 90th
percentile (75th for genres), so the artists they like most come out near 1
whether they have played a hundred songs or a hundred thousand.

Everything is clamped before use: negative play counts, dates in the future,
NaN seconds. Nothing comes out NaN; the test feeds it all of these.

A thumbs down also keeps the song off the radio. A song whose last thumbs
on this device was down, in the last half year (the mixes' rule;
`thumbsDownDays`, 183), is left out of every station except a song station
started from it. A later thumbs up lifts it. As evidence alone (affinity
−0.87, a score × 0.44) a thumbs down was not enough ("What it does when …").

**Not now.** A thumbs down is "never" (above). A skip of a well-known song
(familiarity 0.6 or a favourite, counted without its skips) is "not now":
it counts × the clock's nearness (below) of its hour to now's, so against
the song in that slot and hardly elsewhere, and its last-heard time rests it
(the freshness, back to 0.84 after three days). Measured: a favourite
skipped Tuesday 08:00 is at 0.883 that evening (0.884 unskipped; 0.812
before this change), in Your Station's pool and allowed; the next Tuesday
morning 0.813. Its artist 0.423 (0.423). A song never heard, skipped, counts
−0.8 everywhere as before. A skip inside a session works as it did.

`topArtists`/`topGenres` leave out the disliked and put the never-heard
last, biggest first, so a new listener still gets a list. `topTracks` and
`lastHeard` are there for the mixes.

## The clock

Your Station learns which music suits which time and shapes itself to it
(18 November 2026). Only Your Station reads it: Discovery is about
the new, not the hour, and every other station has a seed of its own.

In `TasteData`, for `now` (the device's calendar):
1. Each history event gets a nearness `k = e^(2·(cos(2π·Δhour/24) − 1))`
   (about ±3 hours, round over midnight), × 0.3 on the other kind of day
   (weekday, weekend), on top of the 21-day fade.
2. Per artist and genre: its share of what was heard (positive outcomes)
   near now, against its share at the other hours. `L = ln((near + 0.05) /
   (rest + 0.05))`, at most 1, and 0 below ln 1.6.
3. `λ = n / (n + 12)`, `n` the sessions near now (45 minutes apart starts a
   new one; each counts once, by its nearest event).
4. Your Station chooses and weighs its 30 artists, 12 genres and 300 songs
   by affinity × `e^(λ·L)`, and its scores × `e^(λ·L)` of the track (its
   artist's, or its genres' on average, the larger).

When `λ·L` of a pick is 0.3 or more, its reason is "Often on weekday
mornings" (`PickReason.timeOfDay(TimeSlot)`, in Home's hours: morning from
5, afternoon 12, evening 17, night 21). `TasteProfile.timeFact` (in the app
`RadioController.yourStationFact`) is "Weekday mornings: Jazz and Vocal
Jazz", for Your Station's card: with λ 0.4 or more, and a genre at λ·L 0.3
in a sixth of the slot's plays; else nil.

Measured (`RadioClockTests`): a made-up listener, eight weeks, 1 213
events, a session most workday mornings (7–10, seven in ten all Jazz) and
weekend nights (21–2, seven in ten all Electronic), and one or two at any
hour. Your Station, 20 seeds × 30 picks, against the same without the clock:

| | Time-blind | Clock | Target |
|---|---|---|---|
| Jazz, Tuesday 08:00 (λ 0.62) | 0.177 | 0.398 (× 2.25) | ≥ 2× |
| Electronic, Saturday 23:00 (λ 0.47) | 0.412 | 0.558 (× 1.36) | ≥ 2×, not met: 0.82 is more than the listener's own 0.72 then |
| Wednesday 15:00, any cluster | | at most 0.010 apart | ±0.03 |
| no pattern, 2 and 8 weeks, Tuesday and Saturday every 3 hours | | at most 0.027 apart | ±0.03 |
| "Often on …" | 0 | 239 and 183 of 600; 0 at 15:00 and without a pattern | |
| the fact | | both slots; none at 15:00 or without a pattern | |

The listener's own share, heard to the end: Jazz 0.76 on workdays 7–10,
Electronic 0.72 on weekend nights. The same with three other draws of the
listener (seeds 12–14, not in the test): Jazz × 2.11 … 2.48; Electronic
× 1.16 … 1.41, λ 0.38 … 0.42, so no "Often on" and no fact there; Wednesday
15:00 at most 0.018 apart; but without a pattern at most 0.037 … 0.047
apart, over the ±0.03: chance still lifts a genre now and then.

Jazz on Tuesday 08:00 by weeks of history: 0 weeks 0.090 → 0.090 (λ 0),
1 week 0.113 → 0.292 (λ 0.27), 2 weeks 0.127 → 0.315 (0.42), 4 weeks
0.153 → 0.353 (0.56), 8 weeks 0.177 → 0.398 (0.62). Most of the lift is
there after a week.

The genre of the last two weeks' 264 plays, from the six weeks before:
mean log-probability −1.464 time-blind, −1.414 with the clock (perplexity
4.32 → 4.11).

Its ceiling: tags, not sound; one device (the iPhone mixes walking and the
car); slots of a few hours; an artist with morning and night songs is one
artist. `TasteProfile` with 20 000 tracks and events: 26–31 ms (release).

### Scrobbles

Off since 4 December 2026 (`AppSettings.offersLastFMUser`): Last.fm answers
no read without Pro. A new device knows nothing of the hours. With a key and the listener's
Last.fm username (Settings, one optional field, kept once Last.fm shows
their plays: `LastFMClient.validateUser`), `SimilarityService.scrobbles` reads user.getRecentTracks:
- the last 90 days, at most 10 pages of 200 a round, asked again after 6
  hours for what is newer only. More than 10 pages: the oldest 10 come
  first, and the next round follows at once, so no hole is left;
- kept in `lastfm-scrobbles.json`, for that name alone (another name is
  asked anew);
- matched to the library by artist and title, as completed plays.

Nothing is ever written to Last.fm.

`TasteProfile(…, scrobbles:)` gives them to the clock alone: nearness,
shares and sessions, at 0.5 of one of this device's plays. Jellyfin's play
counts already say what is liked. Only scrobbles older than this device's
first event count, so a play this device also scrobbled (Navidrome does,
Jellyfin with a plugin) never counts twice. Without a name nothing changes;
the test checks it to the bit.

Measured (`LastFMScrobblesTests`): the clock's listener above, the last 7
days on this device. The 7 weeks before are a recorded user.getRecentTracks
fixture, with remastered titles, songs not in the library and the song
playing now. 891 of them match, 0.96 of those sent.

| | the device alone | + scrobbles at 0.25 | at 0.5 | at 1 | 8 weeks on the device |
|---|---|---|---|---|---|
| Jazz, Tuesday 08:00 (time-blind 0.117) | 0.243 (λ 0.25) | 0.295 (0.40) | 0.332 (0.50) | 0.350 (0.62) | 0.398 (0.62) |
| Electronic, Saturday 23:00 (time-blind 0.430) | 0.487 (0.26) | 0.507 (0.33) | 0.558 (0.38) | 0.583 (0.47) | 0.558 (0.47) |
| "Often on" (Jazz), the fact | 0, none | 59, none | 199, "Weekday mornings: Jazz and Vocal Jazz" | 210, the same | 239, the same |

Wednesday 15:00 moves at most 0.027 from time-blind, and a listener with no
pattern at most 0.027 (Tuesday and Saturday every 3 hours), with no "Often
on" and no fact. At 0.5 a week-old device is about two thirds of the way
to eight weeks of its own. At 1 it is nearer, but a phone in a pocket says
less of this listener here than this device does.

## The similarity graph, from the library

An edge is worked out between every two artists that share a genre (each
artist meets only its genre-mates, through an inverted index). Three kinds of
evidence:

| Evidence | Weight |
|---|---|
| genres | a weighted Jaccard of their genre shares, each genre weighted by its specificity `ln(1 + artists / artists with the genre)`, times a confidence that grows with the specificity they share (full at a genre one artist in twenty has); at most 0.6, as tags are weaker evidence than Last.fm's listeners |
| guests | 0.45 for one track together, up to 0.65 for three or more, when they share some genre (genre similarity 0.25 or more); 40% of that when they share none: a friendship more than a likeness |
| era | up to 0.15 for the same median year (× twice the genre confidence, at most 1), nothing ten years apart; only between artists who share a genre |

They combine as independent evidence does, `1 − (1−a)(1−b)(1−c)`. Each
artist keeps its 30 strongest edges; an edge stays when either end keeps it,
so the graph is symmetric. Edges under 0.03 are dropped.

Measured: in a library where everyone is Rock, two artists who are both
"Rock; Shoegaze" get 0.61, two who are only "Rock" 0.20. On the test server,
where guests often cross genres, Velvet Static's neighbours without the 40%
rule were Iron Meadow 0.69, Kalimba Sound System 0.65 and Nightdrive 0.56
(house, synthwave), and Velvet Static Radio was 40% electronic. With it,
Kalimba Sound System 0.26 and Nightdrive 0.22 sit beside The Lanterns 0.24.

`addArtistEdge(a, b, weight:)` (for Last.fm) keeps the heavier of two edges
and counts `a`, the artist asked about, in `enrichedArtistCount`.
`addTrackEdge` is one way. `merge` keeps the heavier edge and unions the
enriched set. Decoding is lenient: a cache missing a part opens with that
part empty.

## Each step in detail

### 1. The seed becomes a profile

| Seed | Artists | Genres, era | First track |
|---|---|---|---|
| `.track` | its artists (0.88, a guest 0.75); the artists of Last.fm's similar songs, 0.6 of the song's weight, through its artist | its genres; its year ±5 | that track, always (even if just heard) |
| `.artist` | the artist (0.88) | their records' genres; their median year, spread from their years (≥ 4) | one of their best-liked, drawn from the top 3 and any within 85% of the best (up to 12) |
| `.album` | the album's artists by share | the album's genres and year | a best-liked track from it |
| `.genre` | none of its own; its artists (half their records or more) lead to their neighbours | the genre, and genres that go with it (0.1 + 0.5 · adventurousness of their link); a joined one ("Rock; Shoegaze") its parts by specificity | a best-liked track of the genre (of a joined one, with every part) |
| `.decade` | the listener's liked artists with songs in it | the listener's genres in that decade (taste-weighted) | a best-liked track from it |
| `.collection` | its artists by share | its genres and era; its own tracks get a channel of 0.6 | a best-liked track from it |
| `.personal` | the 30 artists liked most | the 12 genres liked most; the 300 liked tracks get a channel of their own | from the listener's top 30 |
| `.discovery` | as `.personal` | as `.personal` | near their taste, unheard |
| `.favorites` | the favourites' artists | the favourites' genres; every favourite a channel of 0.85 | a favourite |

Then the neighbours:
- a seed artist's neighbour: the seed artist's weight × the edge × 0.95;
- a neighbour's neighbour: × the second edge × 0.8 × adventurousness.

A neighbour remembers whom it came through, for "Sounds like …". A seed not
in the library (an artist since removed) plays as Your Station under its own
title: a station always starts.

### 2. Closeness

Every track, in one pass over plain arrays, gets the best of its channels
plus a quarter of the second best, at most 1:

| Channel | Value |
|---|---|
| artist | the profile's weight of its artist; a guest counts 0.7 of that |
| genre | how much of the profile's genre it covers, rarer genres counting more, a little less for genres of its own the profile lacks; scaled so the best-covering track is 0.7 (0.9 on a genre station) |
| track | the seed track 1, Last.fm's similar tracks 0.35 … 0.95, `addCandidates` up to 0.9 × weight, collection members 0.6, favourites on Loved 0.85 |
| era | on a decade station, 1 inside the decade, falling off outside with a spread of 1 + 4 · adventurousness years; elsewhere the year scales closeness by 0.65 … 1 (0.85 when unknown) |

Near the familiar end a track must also sound like the station: closeness is
scaled by its genre fit. A track with no fit keeps 40% at adventurousness 0,
61% at 0.35, and all of it at 1. Last.fm's and the graph's similar tracks
skip this and the era: they judge how a track sounds better than tags can.
The server's own mix does not, and is no channel at all ("The server's
mix"). Your Station's and Loved's own songs (there for being liked, not
for how they sound) skip it from 0.35 up, and below that keep the fit
scaled down to it: all of it at 0.

The winning channel is the reason under the track in Up Next:
- artist: "More by X" (the seed's own) or "Sounds like X" (the artist it
  came through). An artist link three quarters as strong as the genre fit
  wins the reason, as who it is like says more than "More Rock";
- genre: "More Shoegaze" (the track's most telling genre);
- track: "Like “Song”", or the reason given to `addCandidates`;
- era: "From the 1990s".

Taste gives the reason only where taste is the point:
- Your Station: "Often on weekday mornings" when the clock lifted it,
  else "One of your favourites" (a heart, or affinity 0.6, about eight
  recent plays), "Not heard in a while" (from 0.2 on the dial, but always
  for one of its own songs);
- Discovery: "New to you";
- Loved: "One of your favourites";
- a favourite whose closeness comes from the genre, on any station, below
  0.5: "One of your favourites".

A like that lifted a track by its artist (or a close neighbour, 0.55 or
more) gives "Because you liked “Song”".

"From Jellyfin’s mix" is no pick's reason any more: the server's mix
places nothing ("The server's mix"). A queue kept from before may still
show it.

### 3. The score

`base = closeness^γ × e^(taste) × familiarity × freshness`

| Term | Value |
|---|---|
| γ, how sharply closeness counts | 2.4 − 1.8 · adventurousness (2.4 … 0.6) |
| taste | (1.2 − 0.7a) · track affinity + (0.5 − 0.2a) · artist affinity + 0.2 · genre affinity. Discovery: 0.8 · artist affinity + 0.4 · genre affinity, no track affinity |
| familiarity | e^(1.4 · (1 − 2a) · (familiarity − 0.35)): up to four times for a well-known song at 0, the other way round at 1. Discovery: e^(−(3 + 2a) · (familiarity − 0.35)), favourites × 0.15 |
| freshness | 1 − 0.75 · 2^(−hours since heard / 48): heard half a day ago 0.37, a week ago 0.93. Known songs (familiarity 0.6 up) not heard for 120 days × 1.2, from adventurousness 0.2 |
| an `addCandidates` track | × (1 + weight) |
| a song of the server's mix | × (1 + a · weight): nothing at Familiar |

(`a` is adventurousness.)

### 4. Each pick

What the session has learnt multiplies the base:

| | Factor |
|---|---|
| skips | e^(−0.45 · artist pressure − 0.6 · Σ genre pressure²) |
| thumbs down | the artist × 0.02, a guest × 0.25; does not fade |
| variety | ÷ (1 + 0.5 · the artist's tracks in the last 30). A just-liked artist is exempt; so is the seed artist on a track, artist or album station, as the cap holds it |
| likes | × (1 + 1.5 · similarity to the liked track), fading by half every 15 tracks |
| loudness | the server's gain (Jellyfin's LUFS scan, Subsonic's ReplayGain) against the station's, the median of its best 100, and the song before, half each. Free within 2 dB; past that e^(−½ (dB over / w)²), w = 1.2 + 4a for a louder song, twice that for a quieter one, the louder side ÷ (1 + 0.5 · loud pressure). 1 without a gain |
| flow (Your Station, Loved, Discovery, below 0.35) | 1 − w + w · min(1, 2 · genres in common with the song before, IDF-weighted), w = 0.75 · (1 − a / 0.35): a song with nothing in common keeps 25% at 0 |

Of the tracks the rules allow, the best K (8 + 52 · adventurousness: 8 …
60) are drawn from at random in proportion to their score, never the
argmax. A seed sounds different each time it starts with another random
seed, and the same for the same one. Tracks that score the same come in the
session's own order (from its random seed): when nothing is known of the
listener most of a library ties, and the library's order made every
station open the same way (see "What it does when …").

The rules:
- a song (any of its recordings) plays again in a session only after
  `noRepeatHours` of music (at least 3) have played since. It is then back
  at 0.4 × its freshness (0.15 after 12 hours, 0.25 after 48), so a song
  near the seed beats a new one far from it, and a new one near beats it;
- at least `artistSeparation` (3) tracks between two by one artist. A guest
  counts as that artist, so "A; B" keeps B away too;
- never two from one album back to back;
- nothing heard in the last `noRepeatHours` (the `recentlyPlayed` passed in,
  and the taste's last-heard times);
- on an artist, song or album station, the seed's own artist at most one in
  five, after the first;
- never a song thumbed down, in this session or before (see Taste).

When nothing passes, below 0.7 on the dial the neighbourhood is tried once
more on a song station, separation halved, then off ("A song station's
neighbourhood"). Then the station looks wider: the whole
library, the tracks outside its neighbourhood at a closeness of 0.03,
taste deciding, a song far longer or shorter than the station's held back.
Then the rules loosen one at a time:
1. the cap off (with four artists, separation alone makes it one in four);
2. separation halved;
3. separation off;
4. the album rule off;
5. recently heard allowed.

Only then do songs of this session come back before `noRepeatHours`, and
every rule is tried again from the top with them. Eligible: a song that more
than all but four of the library came after (or, if nothing then keeps the
rule of that level, half of it; at most 50), the longest unheard by far the
likeliest (by the fourth power of how far back). A skipped song comes back
only at the very last.

A library of one song repeats it. Only an empty library, or one where every
song has a thumbs down, gives fewer tracks than asked. A library of four
artists with two songs each, two heard an hour ago, plays in exactly this
order: the six others, then the two heard lately, then repeats.

### 5. Listening

`record(_:)` changes the session, and the scores are worked out again before
the next pick (2.2 ms on 20 000 tracks), so `returnUnplayed` + `next` right
after a skip already reflects it.

- **Heard to the end** (`.finished`, or `.skipped` late enough to count as
  completed): the profile moves toward it. Its genres and artist go into a
  drift of at most 30% of the profile, 0.3 · (1 − e^(−accepted/6)), so the
  seed always keeps 70%. Pressure on its genres and artist eases.
- **Skip** (left within 30 s, or half of a short track): its artist gets
  pressure 1 (a guest 0.4). Each of its genres gets pressure by how much it
  set the track apart from what the station plays now: one minus its share
  of the station's best 300. Skipping Shoegaze on Rock Radio says "less
  Shoegaze" and leaves Rock alone, since every song there is Rock. Pressure
  counts by its square: one skip of a sub-genre is worth about 0.8, three
  about 0.15. It fades 2% a track, half in 34 tracks (about two hours).
  Tracks reached through a skipped artist ("Sounds like X" just after X was
  skipped) get e^(−0.25 · X's pressure) of it, times √ of X's thumbs-down
  factor when X was thumbed down.
- **Thumbs up**: a stronger pull (as three completions). Its artist and its
  graph neighbours, and its genres at half that, are lifted in the next
  picks.
- **Thumbs down**: the song is gone, and stays gone (see Taste). Its artist
  is all but gone (× 0.02); its genres get 1.5 skips' pressure. On a song,
  artist or album station the artist it is named after gets only × 0.12,
  and the artists reached through them keep their weight: one of
  Radiohead's songs thumbed down on Radiohead Radio is about the song, and
  everyone near is reached through Radiohead (measured in "What it does
  when …").
- **Taken out** (`.removed`: the listener took it out of Up Next before
  it played): a skip at 1.5, so its artist, its genres and, louder than
  the station, the loud side. Not told to the history: what does not fit
  this station may fit another. `.removedArtist` ("Don't Play X Here"):
  a skip and the artist × 0.02, on this station only.
- `ruledOut(queued ids)`: of the songs queued, those the session has
  learnt against since they were chosen (taken out, thumbed down, or
  under half the standing they had), so the rest stay where they are.
- `returnUnplayed` gives back the fade the returned songs cost: each
  pressure is kept as set, and faded again by the songs still handed out.
- `addCandidates(ids, weight:, reason:)`: Last.fm's similar tracks, an
  artist's top songs. In the order given, the first a little more. With
  `.instantMix` it is the server's mix, which only lifts ("The server's
  mix").
- `settings` can change at any time: the next `next` builds the profile
  again for the new adventurousness.

## Measured

### The made-up library

`RadioFixtures.swift`: 60 artists in 8 genre clusters (Rock, Electronic,
Jazz, Hip-Hop, Classical, Folk, Pop, Metal), each with three sub-genres,
some artists with a second sub-genre or the next cluster's genre; 1 819
tracks on 2–4 albums each; a guest on 15% of tracks (80% from the same
cluster); eras per cluster. The made-up listener loves Rock and Electronic
and likes Jazz (about 55% of it heard), plays a little Folk and Pop and
hardly any Hip-Hop, Classical or Metal. They have favourites, play counts,
and 400 events of history over two months.

**Artist stations**: 16 seeds (two of every cluster) × 3 random seeds × 50
picks. "Coherent" counts a pick by an artist of the seed's cluster, or by or
with the seed artist or a graph neighbour. "In cluster" counts the cluster
of the artist the pick is filed under, for seeds the listener plays and
seeds they do not.

| adventurousness | coherent | in cluster (played / unplayed seeds) | unheard | favourites | distinct artists in 50 | seed artist's share | separation / repeat / album violations |
|---|---|---|---|---|---|---|---|
| 0 | 1.000 | 0.971 (0.990 / 0.939) | 0.339 | 0.075 | 7.8 | 0.184 | 0 / 0 / 0 |
| 0.35 (default) | 1.000 | 0.962 (0.979 / 0.933) | 0.440 | 0.068 | 8.6 | 0.184 | 0 / 0 / 0 |
| 0.7 | 1.000 | 0.937 (0.957 / 0.902) | 0.619 | 0.058 | 9.7 | 0.182 | 0 / 0 / 0 |
| 1 | 0.941 | 0.791 (0.793 / 0.787) | 0.815 | 0.020 | 15.0 | 0.168 | 0 / 0 / 0 |

At 0 the station stays near and known (97% in cluster, a third unheard). At
1 it goes further out (79% in cluster, through second-degree neighbours and
related genres) with twice the artists and 82% unheard. A cluster has 7–8
artists, so 8.6 distinct in 50 is most of the neighbourhood.

**Listening** (adventurousness 0.35 unless said):

| What | Without | After |
|---|---|---|
| Thumbs down on a song by artist X (6 picks in): X's songs in the next 30, average over 48 stations | 5.25 | 0.02 |
| Three skips of Shoegaze on Rock Radio: Shoegaze's share of the next 30, 12 runs | 0.369 | 0.128 |
| Thumbs up at 0.6: the liked artist's share of the next 15 (separation 3 holds any artist to 0.25 at most) | 0.154 | 0.185 |
| … the liked artist and its close neighbours (edge ≥ 0.5) | 0.448 | 0.500 |
| … picks that say "Because you liked" | 0 | 0.348 |

**Every kind of seed**, 200 picks each (about 13 hours): 200 tracks, no
repeat in the first 150 and none within 12 hours of music, no separation
violations. The first track and the reasons of the first 50:

| Seed | First | Reasons in 50 |
|---|---|---|
| track | the seed track | similar artist 19, genre 15, by artist 9, favourite 6, seed 1 |
| artist | by the artist, affinity 0.85 | similar artist 32, by artist 10, genre 6, favourite 2 |
| album | from the album | similar artist 25, by artist 20, genre 4, seed 1 |
| genre (Jazz) | Jazz, affinity 0.91 | genre 43, favourite 7 |
| decade (1990s) | from 1999 | era 50 |
| collection (12 favourites) | from the playlist | by artist 21, genre 12, similar artist 12, seed 3, favourite 2 |
| personal | affinity 0.94 | favourite 50 |
| discovery | familiarity 0.00 | discovery 49, by artist 1 |
| favorites | a favourite | favourite 47, by artist 2, genre 1 |

### Speed

20 000 tracks and 20 000 history events, on a Xeon at 2.1 GHz, 4 cores, one
used. Two libraries: 600 artists and 32 genres, and a harder one with 1 914
artists and 295 genres, as real libraries have. Also 50 000 tracks of 3 337
artists and 432 genres (RadioCriticTests).

Release build (`KIT_DIR=… dev/kit-test.sh -c release -Xswiftc -enable-testing --filter "RadioPerformance|RadioCriticTests.testFiftyThousand"`):

| | 600 artists | 1 914 artists | 50 000 tracks | bar |
|---|---|---|---|---|
| `LibrarySnapshot(tracks:)` | 102 ms | 162 ms | 343 ms | 500 ms (20 000) |
| `TasteProfile(...)` | 11 ms | 14 ms | 27 ms | |
| `SimilarityGraph.fromLibrary` | 11 ms | 77 ms | 187 ms | |
| graph as JSON: size, encode, decode | 634 kB, 14 ms, 14 ms | 2.4 MB, 64 ms, 55 ms | | |
| session built + first `next(5)`, median (max) | 3.2 ms (3.9) | 4.2 ms (5.2) | 9.1 ms (10.2) | 300 ms |
| `next(5)`, median (max) | 0.3 ms (0.7) | 0.3 ms (1.2) | 0.2 ms (0.6) | 50 ms |
| feedback + `returnUnplayed` + `next(5)`, median (max) | 1.8 ms (2.8) | 2.1 ms (3.9) | 4.0 ms (7.2) | |

Debug build (what `swift test` runs by default), 1 914 artists: snapshot
271 ms, graph 679 ms, session + first five 113 ms, `next(5)` 6.0 ms,
feedback + next 99 ms. 50 000 tracks: snapshot 652 ms, graph 2.7 s, session
+ first five 282 ms. The tests hold debug to 12 times the bar.

How it stays fast:
- The snapshot keys each distinct spelling once. The title index for `match`
  is built on the first `match`, behind a lock, as 20 000 NameKey titles
  take half a second on Linux.
- A session scores the whole library in one pass over arrays when its
  profile changes and keeps the pool sorted. A pick walks it best first and
  stops once nothing further down can reach the K-th best.

The same random seed gives the same station in every process: nothing
depends on a Dictionary's order. The test server's stations came out the
same in two separate runs.

### On the test server

`RadioRealLibraryFixture.swift`: the 358 tracks of
`dev/jellyfin-test-server.sh` as Jellyfin 12.4 gave them, joined tags and
all. `testFixtureMatchesTheLiveServer` checks the fixture against the live
server when `JELLYFIN_URL` is set: 358 of 358 the same. No listening
history, so taste plays no part.

The library is small: 23 artists, mostly three to a genre cluster, with
guests across clusters. Three tracks between two by one artist then leave
every fourth song to someone outside the cluster, and the radio picks that
one by the graph: a guest of the seed, or a neighbour of a neighbour.

**Velvet Static Radio**, adventurousness 0.35 (Velvet Static's neighbours:
Iron Meadow 0.59, Kalimba Sound System 0.26, The Lanterns 0.24, Nightdrive
0.22, Glass Animals Club 0.18), 20 picks: Velvet Static plays every
fifth song (the cap). Kalimba Sound System and
Nightdrive are there because they are on four of Velvet Static's records;
with Last.fm's edges, artists who sound alike would take their place.

**Signal Dream Radio** (a song by "MC Polder; Lyric Engine"): 12 of 20
hip-hop. The server has three hip-hop
artists, so with separation and the cap about two songs in five go to their
guests: Lyric Engine and Amsterdam Strings share four songs, MC Polder and
Saskia de Wit three.

**Jazz Radio**: 15 of 20 jazz, the most three jazz artists allow. About every
fourth song comes from the jazz artists' neighbours: "Sounds like Saskia de
Wit" for MC Polder and Concrete Poets (guests on her songs), "Sounds like
Miles Ahead Quartet" for Low Orbit and Hexagon Lights.

**Listening, on The Lanterns Radio at 0.7.** Of the first eight, the
listener gives Iron Meadow's "Electric Mirror" a thumbs down and skips
both pop songs. The queue after them is put back, and the next ten are
chosen again. No Iron Meadow song of their own (one as a guest, at √0.02 of its score),
and no pop: the slots where separation has blocked every rock artist in this
library go to folk and indie through Glass Animals Club.

### Up Next and loudness

`RadioQueueTests.swift` (lines `RADIO-QUEUE`). "Office": eight calm
artists played often (gain −4 … −7 dB) and a metalcore band played three
times (−11 dB), 12 songs of 108.

| | |
|---|---|
| Your Station on Office, the band's share of 40 (12 stations) | at 0: 0.025 before, 0 now (also without gains); at 0.35: 0.013 with gains, 0.046 without; at 1: 0.110 |
| calm song to loud at 0, 12 × 40 picks | 12 before, 0 |
| three Shoegaze skips on Rock Radio, the app's loop (48 runs), Shoegaze in the next 30 | 1 ahead 0.133, 4 ahead 0.135, 15 ahead 0.130. Before (no fade given back, the skip told before the queue went back): 4 ahead 0.157, 15 ahead 0.179 |
| the band tagged only "Rock", which one calm artist shares, no gains | 0.025 of 40 at 0, 0.048 at 0.35: the tags cannot tell it apart, only a gain can |
| the made-up library with gains by album (3 or 8 dB apart), artist stations at 0 and 0.35 | in cluster, distinct artists and separation as without gains (0.969, 7.9 and 0 at 0; 0.961, 8.6 and 0 at 0.35) |
| Your Station on Office at 0, distinct artists in 40 | 8.0 of the 8 calm |
| one Shoegaze song taken out of 15 ahead (24 runs) | Shoegaze 0.486 → 0.354 of the next 30 (half of Rock Radio is Shoegaze here); ruled out with it 35 of 157 Shoegaze songs queued, 0 of 179 others |
| a loud song taken out of Office's Your Station at 1 (24 runs), the band in the next 40 | 0.122 → 0.052 with gains, 0.133 → 0.070 without |
| Don't Play This Artist on Rock Radio | 0 of their songs in the next 40, 12 stations |

### The server's mix

Gorillaz, Cocteau Twins and Angèle turned up where they did not fit (20
November 2026): Moans Radio
(Hania Rani) at Familiar, with a Last.fm key. Every misfit in Up Next said
"From Jellyfin's mix"; every good line ("Sounds like Hania Rani") was
Last.fm's.

**The cause.** Jellyfin's InstantMix is the songs that share any genre with
the seed, in random order (`MusicManager.GetInstantMixFromGenreIds`). From a
song without a genre it is the whole library; "Moans" has none, as two
thirds of the songs in that library. The radio took each mix song as a candidate at up to
0.45, past the genre fit and the era, with its score raised by half: as
if Last.fm had named it.

**The rule.** The server's mix places nothing: no closeness of its own, no
reason of its own.
- A song the station itself holds near (by artist, by genre) is lifted,
  × (1 + a · weight): nothing at Familiar, half as much again at
  Adventurous with the app's weight. It keeps its own reason, and passes
  the genre fit, the era and loudness as any song does.
- With a Last.fm key the app does not ask for the mix: Last.fm's similar
  artists and songs lead. On the real library the mix then moved a station by
  nothing at Familiar and 0.017 at most (below).
- A refused key, or Last.fm out of reach, leaves a station with neither.

Loudness already held every pick, and did not help here: the piano
records run from −9 to +8 dB, and the three (medians −6 to −8) sat nearer
the seed's −5.8 than Nils Frahm (+3.4) does. Flow is for Your Station, Loved and Discovery, which
ask for no mix.

**Measured** (`RadioServerMixTests`, lines `RADIO-MIX`). Moans Radio on a
library in the real one's shape: five piano artists without a file genre,
Last.fm's tags and similar artists as its cache has them, the three
misfits, twelve more artists, its gains. 12 stations × 30 picks, the mix
at the app's weight:

| dial | the three, before → now | "From Jellyfin's mix" | the piano artists |
|---|---|---|---|
| 0 (Familiar) | 0.103 → 0 | 0.167 → 0 | 0.833 → 1.000 |
| 0.35 | 0.122 → 0 | 0.222 → 0 | 0.778 → 1.000 |
| 0.7 | 0.117 → 0 | 0.342 → 0 | 0.658 → 1.000 |
| 1 | 0.119 → 0 | 0.522 → 0 | 0.478 → 1.000 |

At weight 1 the three were 108 of 360 picks at Familiar, now 0; the same
when the mix arrives after the first fifteen were chosen.

The real library and Last.fm answers (the app's cache on Linux, 3 780
songs; not in the tests), Jellyfin's mix made up as its source has it, the
share by Hania Rani and her five Last.fm neighbours:

| dial | no mix | with the mix, before | now |
|---|---|---|---|
| 0 | 0.928 | 0.567 (the three 0.100, the mix 0.433 of picks) | 0.928 (0, 0) |
| 0.35 | 0.908 | 0.586 (0.078, 0.414) | 0.903 (0, 0) |
| 0.7 | 0.794 | 0.494 (0.072, 0.506) | 0.797 (0, 0) |
| 1 | 0.678 | 0.292 (0.081, 0.708) | 0.661 (0, 0) |

With a key the mix is no gain at any dial, so it is not asked for.

**Without a key** the same station knows nothing of her: no genre in the
files, no guests. Her own songs play every fifth, the rest is the library
by taste, the three among it. The mix no longer adds to that.

| Moans Radio at Familiar | with a key | without |
|---|---|---|
| the library in the real one's shape, the piano artists | 1.000 | 0.342 (0.267 before) |
| … the three | 0 | 0.233 (0.342 before) |
| the real library, the piano artists | 0.928 | 0.206 (0.214 before) |
| … the three | 0 | 0.072 (0.139 before) |

On a well-tagged library the key matters less: song stations on the
made-up library (16 seeds × 3 × 30 picks), in cluster at 0, 0.35, 0.7, 1:

| | no key | Last.fm-like edges |
|---|---|---|
| no mix | 0.953 0.942 0.926 0.793 | 0.974 0.961 0.933 0.783 |
| Jellyfin's mix, before | 0.879 0.884 0.874 0.825 | 0.872 0.886 0.874 0.804 |
| … now | 0.953 0.942 0.934 0.821 | 0.974 0.969 0.938 0.822 |
| a mix that knows, before | 0.990 0.982 0.965 0.864 | 0.988 0.976 0.960 0.847 |
| … now | 0.953 0.949 0.945 0.840 | 0.974 0.966 0.953 0.829 |

Before, one pick in ten came from Jellyfin's mix from outside the cluster
(0.081 … 0.117); now none. What it costs: a server whose mix does know
(Navidrome with Last.fm, a sonic analysis) was worth 0.04 at Familiar
without a key, and the kit cannot tell that mix from Jellyfin's. A server
that proves it could be trusted again (`radio-alternatives.md`).

Tried and left out: the mix's songs first when a station has run out of
its own and looks wider. With Jellyfin's mix and no key the three came a
little more often (0.233 → 0.256 on the library in the real one's shape, 0.078 →
0.114 at 0.7 on the real one) and six picks in ten said "From Jellyfin's mix";
a mix that knows raised the piano artists only from 0.342 to 0.397.

### How it sounds

Recommendation 1 of `radio-alternatives.md`, built after the coverage
check (23 November 2026). Code:
`Sound/Sound.swift` (`SoundService`), `RadioEngine.soundFit`.

**Coverage**, the real library (4 341 tracks, 4 091 songs by artist and title
with brackets left out; the app's own song key makes 3 780):
- MusicBrainz recording IDs from ListenBrainz's lookup (no key, fifty a
  call): 3 288 with the album, 432 more by artist and title alone; 3 720
  in all (0.909).
- With AcousticBrainz data: 3 007 songs (0.735); 2 026 of the 2 913
  without a genre in the files. 3 087 tracks have a profile.
- High-level values for 25 of 25 sampled, about 10 kB a recording: some
  30 MB once for that library, a minute a round of 500 songs.

**What it keeps.** Of its twelve classifiers, the three that set the piano
artists apart from the three misfits, by artist mean: acoustic (0.83 …
0.97 against 0.15 … 0.47), relaxed (0.89 … 1 against 0.41 … 0.94) and
danceable (0 … 0.15 against 0.45 … 0.76). Its "electronic" (0.27 … 0.67
against 0.42 … 0.73) and "aggressive" did not. A song without data takes
its artist's mean.

**The score**, beside loudness and shaped like it: the station's sound is
the median on each axis of its own artists' songs (a song, artist or
album station) or of its best 100, half-way to the song before; within
0.15 (root mean square over the three) all the same, past it a bell 0.08
wide at Familiar, 0.38 at Adventurous. A song whose sound is not known
by song or artist counts 0.6: without it, the unknown were favoured. Its
switch, Enhance Radio, with Last.fm's. On every client the lookups wait
for a network that costs no data (not the mobile network, a hotspot, Low
Data Mode or a metered connection).

**Measured** (`RadioSoundTests`, lines `RADIO-MIX`): Moans Radio on the
library in the real one's shape, its artists' means, ±0.2 a song, a quarter of the
songs without (they take the artist's), 12 × 30 picks:

| dial | without a key: the calm artists | the three | with Last.fm: the calm, the three |
|---|---|---|---|
| 0 | 0.342 → 0.856 | 0.233 → 0 | 1.000, 0 (unchanged) |
| 0.35 | 0.339 → 0.678 | 0.231 → 0.086 | 1.000, 0 |
| 0.7 | 0.333 → 0.533 | 0.181 → 0.133 | 1.000, 0 |
| 1 | 0.333 → 0.456 | 0.114 → 0.106 | 1.000, 0 |

The real library (the app's cache on Linux, not in the tests), Moans
Radio, the share of picks with a profile that are acoustic (0.5 or
more), and Hania Rani with her five Last.fm neighbours:

| dial | with a key: acoustic | her and her five | without: acoustic | her and her five | the three |
|---|---|---|---|---|---|
| 0 | 0.799 → 0.943 | 0.703 → 0.706 | 0.385 → 1.000 | 0.214 → 0.244 | 0.100 → 0.075 |
| 0.35 | 0.803 → 0.908 | 0.733 → 0.733 | 0.404 → 0.996 | 0.200 → 0.244 | 0.094 → 0.078 |
| 0.7 | 0.738 → 0.876 | 0.647 → 0.658 | 0.410 → 0.969 | 0.206 → 0.239 | 0.089 → 0.064 |
| 1 | 0.695 → 0.838 | 0.531 → 0.536 | 0.395 → 0.932 | 0.194 → 0.231 | 0.064 → 0.064 |

Without a key the station now sounds like her even where it does not
know her neighbours: other piano, not the library at random. About a
quarter to a third of its picks have no profile either way. Every
`RADIO-EVAL`, `RADIO-CRITIC` and `RADIO-QUEUE` line is unchanged: their
libraries have no profiles.

### A song station's neighbourhood

Bring Me The Horizon and Maruja turned up where they did not fit (24
November 2026): Bunker Radio
(Balthazar) at Familiar, on Linux with Last.fm. After two "Like “Bunker”"
songs, Up Next was Balthazar and strangers "From the 1990s", "From the
2010s": Oasis, Bring Me The Horizon, a ten-minute Maruja.

**The cause.** A station keeps the library and the graph it started with.
Balthazar has no genre in the files, and Last.fm's tags and similar
artists for it came after the start: similar artists are asked first for
the artists played most, and it had not been played. The station knew 12
songs, Balthazar's ten and the two Last.fm finds like "Bunker". With the
cap and separation most picks found none of them allowed and looked
wider, where taste alone ranks. Loudness could not help: Balthazar has no
gain, and The National (−10 … −12 dB) is as loud as Bring Me The Horizon
(−11.6 … −13). That Linux install had no AcousticBrainz data yet.

**The rule.**
- The artists of Last.fm's similar songs join a song station, through the
  seed's artist ("Sounds like Balthazar"), at 0.6 of the song's weight,
  also when the songs arrive after the start. Only the named songs say
  "Like “Bunker”".
- A song station below 0.7 tries its neighbourhood with separation halved,
  then off, before strangers; the cap (one in five) and the album rule
  hold. Other stations keep separation first (`RadioCriticTests`).
- A stranger far longer or shorter than the median of the station's best
  100 is held back: half an octave free, then a bell 0.25 octaves wide at
  Familiar, 1 at Adventurous.

**Measured** (`RadioNeighbourhoodTests`, lines `RADIO-NEAR`): the real library's shape,
the hits arriving after the seed song, 12 × 29 picks, before → now:

| dial | strangers | metalcore | ten-minute band |
|---|---|---|---|
| 0 | 0.759 → 0 | 24 → 0 | 12 → 0 |
| 0.35 | 0.759 → 0 | 28 → 0 | 13 → 0 |
| 0.7 | 0.759 → 0.365 | 31 → 23 | 20 → 0 |
| 1 | 0.647 → 0.359 | 28 → 21 | 20 → 8 |

The seed artist stays one in five (0.172). Over 59 picks the first
stranger comes at pick 56 or later, when the neighbourhood's 60 songs are
nearly all played; with separation only halved it was pick 35.

The real library as the station started (the app's cache, not in the
tests), 6 × 29 picks at 0: 133 strangers of 174 → 0 (Bring Me The Horizon
6 → 0, Maruja 8 → 0; at 0.35 the same), the rest The National and The War
On Drugs ("Sounds like Balthazar") and Balthazar.
With the tags and graph as they are now, no strangers before or after.
Every other `RADIO-*` line is unchanged.

Left: strangers are still ranked by taste: at 0.7 and up, once a
neighbourhood has played all its songs, and on a song station Last.fm
names no library song for.

### Last.fm's answers after the start

The fix for the first half of Bunker Radio's cause, a station keeping the
library and graph it started with (24 November 2026):
- A station that starts asks Last.fm first about its own artists (a
  song's, an artist, an album's, a playlist's, at most ten): their tags,
  then their similar artists. The song's similar songs are asked as
  before. Then the 150 artists played most, as before.
- When tags or similar artists of those artists arrive, the session takes
  up the newer library and graph (`RadioSession.takeUp`): what it handed
  out, heard and learnt stays, and the songs ahead after the next one are
  chosen again. The song playing, the history and the listener's own songs
  in Up Next stay. Nothing new for its artists, or another library: no
  change.

**Measured** (`RadioLateDataTests`, lines `RADIO-LATE`): Bunker Radio at
Familiar, the seed artist's tags and two similar artists arriving after
15 picks, 12 × 30 picks after them: those two artists 0 → 0.419 of
picks, strangers 0 either way; the five picks heard or next stay.

## What it does when …

`RadioCriticTests.swift` tries the radio the way a demanding listener would
try to break it. Each case is a test that measures; where the first
measurement showed a weakness, the table gives the number after the fix.
The library is RadioFixtures' unless said.

| When … | Before | After |
|---|---|---|
| the library has 12 songs of 4 artists (6 stations × 120 picks) | every song before a repeat; then every rule off at once: 352 separation violations, 126 album back to back, a song back after 7 | the same first round; then 0 and 0, a song back after 12 at the soonest |
| one artist, 3 albums of 10 (4 × 90) | 125 album back to back | 2 (the last new songs of the first round), 0 after; a song back after 27 |
| nothing is known of the listener (the test server) | The Lanterns Radio opened with 3 different songs in 20 random seeds, Jazz Radio with 3 | 10 and 13 |
| no track has a genre or a year (20 artists, 6 × 40) | 0.64 of picks from the library's first half | 0.47; the artist's own every fifth, 20 artists |
| every track is Rock, one year (20 artists, 6 × 60) | | 20 artists in 60, albums in no order (0.51), a skipped artist 1.17 → 0.83 of the next 20 |
| an artist station for an artist with one song | | it first, never again, then 100% their genre |
| the same song is on its album and a best-of (40 of 120 tracks, 6 × 60) | 46 songs played twice | 0 (and 7 → 0 twice in a mix) |
| a song was thumbed down yesterday (4 songs, their artist's station, 10 × 60) | played 7 times | 0 |
| the seed artist's song gets a thumbs down on their station (32 stations, next 30) | the artist 5.9 → 0.3, their close neighbours 0.65 → 0.45 | 5.9 → 3.3, 0.65 → 0.70 |
| the station plays 1 000 songs (3 artist stations, all heard to the end) | the seed's cluster by hundreds 0.98 0.89 0.49 0.09 0.00 0.00 0.00 0.00 0.00 0.00 | 0.98 0.88 0.79 0.68 0.60 0.59 0.64 0.65 0.71 0.66; songs again in each hundred 0.00 0.04 0.35 0.54 0.59 0.63 0.69 0.71 0.81 0.78, never within 12 hours; distinct artists in 50: 8.3 → 16.3; no artist above 0.20 of any 50 |
| 50 skips in a row (4 stations) | | no repeat, no skipped song back in the next 30, no score 0 (no underflow), 21 artists tried in the 50 |
| 50 thumbs down in a row (3 stations) | | none back in the next 40, no repeat, never fewer than asked |
| the dial goes 0 ↔ 1 every 5 picks (200) | | unheard 0.12 at 0, 0.74 at 1; no separation or album violation; no song within 12 hours |
| names: "Beyoncé", "Beyonce", "BEYONCÉ"; "Sigur Rós"/"Sigur Ros"; "AC/DC"; "The The"; "Simon & Garfunkel"/"and" | | one artist each; a station from the plain spelling finds the library's ("Beyoncé Radio") |
| a guest only ever in "A; B" or "A feat. B" | | their own station, opening with a song they are on, 20 of 20 in its genre |

## Building on it

- **Mixes** (`MixGenerator`). A `RadioSession` with a `.collection` seed
  (the tracks a mix is about) and `randomSeed: SplitMix64.stableSeed("daily-1-2026-11-08")`
  is a mood that is the same all day and new tomorrow, with the
  radio's rules for free. `next(40)` gives 40 tracks.
  - `TasteProfile.topArtists/topGenres/topTracks/lastHeard/familiarity`
    give what "On Repeat", "Rediscover" and "Deep Cuts" need.
  - `SimilarityGraph.weight(_:_:)` and `similarArtists` give the clusters
    for the moods (`MixBuilders.swift`: each named after its own songs,
    never one artist's).
  - `Station(seed:snapshot:)` names any station; `Station.id(for:)` gives
    its id without building it.
- **Last.fm** (`SimilarityService`):
  - `addArtistEdge(asked, similar, weight: match)` for each similar artist
    the library has (`snapshot.matchArtist`); the asked artist then counts
    in `enrichedArtistCount`;
  - `addTrackEdge(from:to:weight:)` for similar tracks (`snapshot.match`);
  - merge onto `SimilarityGraph.fromLibrary(snapshot)`. Last.fm's `match` is
    0 … 1 and library edges are rarely above 0.8, so Last.fm's strong links
    win;
  - `radioSnapshot(for:)` and `enrichTags` give the library with Last.fm's
    tags: the radio's sessions, taste and graph all from that one
    snapshot;
  - `scrobbles(for:)` gives the listener's plays for
    `TasteProfile(…, scrobbles:)`, kept apart from this device's history.
- **The app** (`RadioController`):
  - a station holds 15 ahead (`RadioController.ahead`), topped up below
    11: enough to see what comes and take one out first (20 November 2026);
  - after a skip or a thumbs: `returnUnplayed(queued ids)`, then `record`
    (so its fade starts from where the station then stands), then
    `next(n)`; the end of the song a thumbs down skips is not told beside
    the thumb;
  - after a song taken out of Up Next (`PlayQueue.removeUpcoming`):
    `record(.removed)`, `returnUnplayed` of it, `ruledOut(queued)` out and
    returned too, then `next` to 15 at the end: the rows the listener is
    looking at stay;
  - after a song heard to the end: `record(.finished)`, nothing to return;
  - a session may hand out a song again after `noRepeatHours` of music (and
    sooner in a library that has run out), so the queue must allow an id
    more than once in a session;
  - a thumbs down is kept by the history's `.disliked` event. Taking a
    thumb back must leave an event too (a `.liked` does it), or the song
    stays off the radio for half a year;
  - pass `history.trackIDs(since: now − noRepeatHours, in: snapshot)` as
    `recentlyPlayed`;
  - a session made for a station already playing (the network came back,
    taken over from another device, accounts turned on or off) is made with
    `joining`, so it does not open with its seed song again;
  - Last.fm's similar tracks at a weight of about 0.8 via `addCandidates`;
  - Last.fm's later tags and graph via `takeUp`, then `returnUnplayed`
    and `next`;
    the server's mix at 0.5 with `.instantMix`, and only without a Last.fm
    key;
  - a session and its first tracks take about 5 ms on 20 000 tracks, fine
    on the main actor; build the snapshot and the graph (100–220 ms
    together, release) off it.

## Limits

- The library alone knows only tags, guests and years. With few artists per
  genre, a station reaches its guests' genres early ("On the test server").
  Last.fm's edges are what make "sounds like" right.
- No audio analysis of our own: AcousticBrainz's values stop in 2022
  ("Moans", 2023, takes its artist's mean), and a quarter of the real library's songs
  have none. Without them, two songs of one artist are alike, whatever
  they sound like.
- Adventurousness is not remembered per station; that is the app's job.
- Repeats grow over a very long session: after 13 hours of an artist
  station on the made-up library a third of the songs were heard earlier,
  after three days four in five. The other choice was leaving the seed
  altogether.
- Songs are matched by artist and title: a cover by another artist is
  another song, and two different songs of one artist with one title
  ("Intro" on two albums) are one.
