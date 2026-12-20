# The radio: what else it could know

Options for better radio picks from open data. Constraints: the client does
the work, the server stays as it is, it runs on every client, and the kit
stays Foundation only. Built so far: AcousticBrainz sound profiles and
ListenBrainz similarity (`RADIO.md`, "How it sounds" and "Outside
knowledge"). "Unverified" means read in a search result, not tested.

## Open data

| Source | Key | Gives | Licence | Status |
|---|---|---|---|---|
| AcousticBrainz | none | per recording: acoustic, relaxed, danceable and more; frozen June 2022 | CC0 | built |
| ListenBrainz | none | similar artists and recordings from shared sessions; name to MusicBrainz ID | CC0 (unverified) | built |
| MusicBrainz | none | genres down to the recording, 2 227 genres | CC BY-NC-SA 3.0 | artist genres built |
| Discogs | none at 25 calls a minute | styles per album | dumps CC0 | not built |

Left out: GetSongBPM (tempo only), Spotify audio features (closed), Cyanite
(commercial), Music4All and MTG-Jamendo (research sets).

MusicBrainz IDs from the server would save the ListenBrainz lookup: Jellyfin
`ProviderIds`, OpenSubsonic `musicBrainzId`, Plex guids (all unverified).

## A genre and artist map

Place every artist and genre on a few axes (acoustic to electronic, calm to
driving, sparse to dense, dark to bright, quiet to loud), from the mean
AcousticBrainz values of their songs. The radio then gets a distance between
genres instead of a match or no match.

- On the client, from the library alone: no licence question, one to two
  days.
- As a shipped table (2 227 genres × 8 axes, 18 kB) cut from the dump: three
  to five days, and the CC BY-NC-SA question for a paid app.

## Models on the device

Not planned. An embedding per song (MusiCNN 3.2 MB, Discogs-EffNet 18 MB)
ranks "sounds like" best, but costs 1.5 to 6 hours per 20 000 songs on Linux,
needs Core ML or ONNX Runtime outside the kit, repeats on every client, and
Essentia's models are CC BY-NC-SA. A cheaper option: five features from the
kit's own FFT (centroid, flux, zero crossings, energy, range), no model.

## What a server already knows

Detect it and trust it:

- Navidrome: the `sonicSimilarity` extension, where a plugin provides it.
- Jellyfin: AudioMuse-AI's own route (its InstantMix falls back to genres).
- Plex: `/library/metadata/{id}/nearest`, with Plex Pass (unverified).

A `sonicMix` capability would let such a mix be a candidate again, weighted
by the server's score.

## The listener's own listening

Artist pairs heard together in sessions the listener chose, and skips
remembered per station. The radio's own picks must not
count, or it confirms itself.

## Next

The genre map from the library, the listener's listening as station memory,
and the `sonicMix` capability.

## Sources

- https://raw.githubusercontent.com/jellyfin/jellyfin/master/Emby.Server.Implementations/Library/MusicManager.cs
- https://acousticbrainz.org/download and https://acousticbrainz.readthedocs.io/api.html
- https://blog.metabrainz.org/2022/02/16/acousticbrainz-making-a-hard-decision-to-end-the-project/
- https://labs.api.listenbrainz.org/ and https://listenbrainz.readthedocs.io/en/latest/users/api/index.html
- https://musicbrainz.org/doc/MusicBrainz_API/Rate_Limiting and https://musicbrainz.org/doc/MusicBrainz_Database/Download
- https://www.discogs.com/developers
- https://essentia.upf.edu/models.html and https://essentia.upf.edu/licensing_information.html
- https://navidrome.org/docs/usage/integration/audiomuse/ and https://github.com/NeptuneHub/AudioMuse-AI
- https://raw.githubusercontent.com/pkkid/python-plexapi/master/plexapi/audio.py
