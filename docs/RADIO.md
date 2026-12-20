# The radio

Code: `HemonyKit/Sources/HemonyKit/Radio/`, `Library/LibrarySnapshot.swift`, `Sound/Sound.swift`.
Tests: `dev/kit-test.sh --filter Radio`. Measurements print on lines starting `RADIO-` (`RADIO-EVAL`, `RADIO-MIX`, ...).

## How a station picks

One dial, adventurousness `a`, 0 (near, known) to 1 (far, new). Default 0.35.

1. The seed becomes a profile: weighted artists, genres, era, tracks, plus graph neighbours. A seed not in the library plays as Your Station.
2. Each track gets a closeness (0 to 1): its best channel (artist, genre, track, era) plus a quarter of the second. The best channel is the reason in Up Next.
3. Score: `closeness^γ × e^(taste) × familiarity × freshness`, γ = 2.4 − 1.8a.
4. The session adjusts it: skips, thumbs, likes, variety, loudness, sound.
5. The rules filter (see "Each pick").
6. One track is drawn from the best K = 8 + 52a, weighted by score, with `SplitMix64`: one seed gives the same station on every client.

## Each pick

- A song repeats only after `noRepeatHours` (12) of music.
- `artistSeparation` (3) tracks between two by one artist.
- Never two from one album back to back.
- On an artist, song or album station, the seed artist at most one in five.
- Never a song with a thumbs down (`thumbsDownDays`, 183).

When nothing passes, the rules loosen one at a time.

## The library

- Artists split on `;`, `|`, `feat.`, `ft.`, `featuring`; `&`, `and`, `/` stay ("AC/DC"). Genres split on `;` and `|`.
- Use `snapshot.artistKeys(of:)`, not `Track.artistKeys` (no split, 25 µs a name on Linux).
- One artist plus one title is one song across albums and remasters. History stores song keys.
- A joined genre seed ("Rock; Shoegaze") plays its parts weighted by `genreSpecificity`.

## The graph

`SimilarityGraph.fromLibrary`: an edge needs a shared genre. Evidence: genre overlap (at most 0.6), shared guest tracks (0.45 to 0.65), era (up to 0.15), combined as noisy-or. 30 edges per artist, none under 0.03. ListenBrainz edges merge in, heavier wins.

## Outside knowledge

ListenBrainz and MusicBrainz (`ListenBrainzClient`), no key. Last.fm refuses reads without Pro since 1 December 2026.

- Calls: labs `acr-lookup` (IDs, 50 a call), `similar-artists`, `similar-recordings`; MusicBrainz `artist/{id}?inc=genres`.
- Rate: 1/s to labs, 1 per 2 s to MusicBrainz; a 503 retries after 4, 8, 16 s.
- Cache `lastfm-*.json`: similar 30 days, tags half a year, misses 30 days. A 400 is a failure, never an empty answer.
- `AppSettings.enhanceRadio` switches ListenBrainz and AcousticBrainz together. Off: cached answers only, and the server's mix is asked.
- Failures: `SimilarityService.trouble`. 401/403 retry next launch; 429 or three errors after a minute, doubling to an hour.

### Last.fm's key

Scrobbles only. Never in git: Apple builds read `~/.config/hemony-ci/lastfm-app-key` on the runner (`ci/app.sh`); Linux reads `LASTFM_APP_KEY` from `.env`, and `dev/linux-build.sh` writes the gitignored `Linux/App/AppKeys.swift`.

### Last.fm's tags

Now MusicBrainz genres. `enrichTags` asks 150 artists a round. Each artist's five strongest genres (count ≥ 10) count 0.5 × count / 100; a file genre counts 1. Radio only. `LastFMTagsTests`: in cluster 0.847 without, 0.977 with.

## Taste

Evidence per track: favourite +2, plays 0.8 · log₂(1 + p) (90-day half-life), completed +1, partial +0.3, skipped −0.8, liked +3, disliked −4 (21-day half-life). Not-counted plays leave nothing. Affinity `tanh(e / 3)`; familiarity `1 − e^(−n/3)`.

A skip of a well-known song counts only near that hour ("not now", `knownSkip`).

## The clock

Your Station only. Artists and genres heard near this hour and kind of day get up to `e^(λ·L)`, λ = sessions / (sessions + 12). `RadioClockTests`: Jazz on Tuesday 08:00 goes from 0.177 to 0.398 of picks.

### Scrobbles

Off (`offersLastFMUser`). With a username, 90 days of `user.getRecentTracks` feed the clock at 0.5 of a device play. Nothing is written to Last.fm.

## The server's mix

Jellyfin's InstantMix is any song sharing a genre. It places nothing: it lifts songs the station already holds, × (1 + a · weight), weight 0.5, only with Enhance Radio off. `RadioServerMixTests`: off-genre picks 0.103 to 0.

## How it sounds

`SoundService` and `RadioEngine.soundFit`, AcousticBrainz by MusicBrainz ID: acoustic, relaxed, danceable. A song without data takes its artist's mean. Real library: 0.909 matched, 0.735 with data. `RadioSoundTests`: calm artists on a piano station 0.342 to 0.856.

AcousticBrainz data is CC0 and frozen since June 2022. MusicBrainz genre data is CC BY-NC-SA.

## Measured

`RadioFixtures.swift`: 1 819 tracks in 8 clusters. `RadioRealLibraryFixture.swift`: the 358 tracks of `dev/jellyfin-test-server.sh`, live when `JELLYFIN_URL` is set. `RadioCriticTests` covers awkward libraries.

In cluster at a = 0, 0.35, 1: 0.971, 0.962, 0.791. Unheard: 0.339, 0.440, 0.815.

### Speed

Release, 20 000 tracks, one 2.1 GHz core:

```
KIT_DIR=… dev/kit-test.sh -c release -Xswiftc -enable-testing --filter "RadioPerformance|RadioCriticTests.testFiftyThousand"
```

`LibrarySnapshot(tracks:)` 162 ms (bar 500), session and first `next(5)` 4.2 ms (300), `next(5)` 0.3 ms (50). Debug builds get 12 times the bar.

## Using it

- Mixes: a `.collection` session with a `SplitMix64.stableSeed`, then `next(40)`.
- `RadioController` holds 15 ahead, refills below 11. After a skip: `record`, `returnUnplayed`, `next`. Taking back a thumbs down writes `.liked`, or the song stays off half a year. Build snapshot and graph off the main actor.

## Limits and ideas

- Songs match by artist and title: a cover is another song.
- Next: a genre map from AcousticBrainz means; a server's own sonic mix (Navidrome `sonicSimilarity`, Plex `nearest`) as a `sonicMix` capability.
- The radio's own picks must never count as listening, or it confirms itself.
