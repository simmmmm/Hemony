# Code audit, December 2026

All the code was read for security, speed and correctness: the kit, the
app for the iPhone, the iPad and the Mac, the Linux client, and the scripts
that build them. Each problem found was then checked by a second reading
that tried to disprove it.

- 92 problems were reported. Two were disproved and three were reported
  twice, which leaves 87.
- 80 are fixed on this branch, one of them in part. Seven are open, for the
  reasons under "Left open".
- None was critical. Two were high: Add Account's sheet that never closed,
  and Better Radio's sheet that could not be answered at large text sizes.

Each fix is a commit of its own where that was possible, and its message
says what went wrong for the listener.

## What was fixed

### Security and privacy

- Play On stopped while songs were still going onto a Sonos: the rest, with
  the account's token in their addresses, stayed in the speaker's queue.
- A speaker, a cast device or a server could end the app with an impossible
  time or length, keep a core busy with a crafted description, or fill the
  memory with an endless answer.
- A speaker could lead the app's requests to another address, or to this
  computer.
- Covers still on their way at a sign-out were kept on the device.
- The App Store Connect key is dropped from CI runs that upload nothing.
- The privacy page contradicted itself about Last.fm.

### Speed and battery

- Songs, its filter, Add Songs, Up Next and Favorites did work for the whole
  library or queue at each letter, song or heart.
- Moods were compared song by song: for 50 000 tagged songs it now takes
  about 1.3 s (release build, on the test machine).
- Covers scrolled past are no longer fetched before the ones on screen, and
  covers in memory are limited by their size.
- A home server that is down no longer holds the threads the rest of the app
  runs on.
- A radio station from a long playlist sent all its ids to the server and
  back every few seconds.
- Linux: a paused Hemony no longer wakes three times a second. Playlists and
  mixes make only the rows on screen.
- A finished download no longer rewrites every list on the disk.

### Music that did not play as it should

- Gapless playback was lost with a server named over plain http.
- The silence that keeps an iPhone awake during Play On did not come back
  after a call.
- A song station played its first song again after each reconnect.
- A thumbs down also counted as a skip or a listen.
- The sleep timer's End of Album never came with Repeat One on, and the
  music went on after a call that outlasted the timer.
- A stream from a server gone silent was waited on without end.
- One failed page, or one odd item, no longer loses the whole library.

### Downloads

- A wrong password or a hiccup emptied the download queue for good.
- The kept songs left no space free on the device, and with two servers held
  the same music twice.
- A long queue could stop in the background until the app was opened.

### Screens and accessibility

- The two high ones above; the Mac's mini player, whose position stood
  still; VoiceOver for a song that cannot play and for On Your Hemony's
  bars; sidebar rows at large text sizes.
- Linux: a playlist of more than 200 songs showed blank rows after them;
  names with `&`, `<` or `_` showed wrongly; and a keyring prompt dismissed
  could lose the saved accounts.

### Found while fixing

- Linux froze for good when a song was skipped or failed just as GStreamer
  asked for the next one, and ended after a song it could not play. Before
  the fix the accounts check hung in 14 of 25 runs.
- Linux: adding songs to a new playlist could end the app.
- With several accounts on, a station's last play was kept under an id that
  no longer matched once one was turned off.

## Left open

| What | Why |
| --- | --- |
| Settings of the public repository and its build: approval for outside pull requests, where the upload key is kept, and the workflow's token | Only the maintainer can change them |
| An ordinary push cancels an upload that is running | Needs a change to the workflow file |
| A push of documents alone runs the Mac build | A trade-off: such a push could then not upload either |
| A 403 from ListenBrainz or MusicBrainz rests until the app is opened again | Written down as a decision in `RADIO.md` |
| The mini player's record turns in Low Power Mode | Written down as a decision in `design/SYSTEM.md` |
| The whole listening history is written after every song | No cost anyone notices, and a second file format would be a risk of its own |
| GStreamer 1.24.2 can stop responding inside its own code when a song that cannot be decoded is stopped | Once in 40 runs of the accounts check; the threads that wait on each other are GStreamer's own |
| `dev/grid-check.sh` lists 17 measures | Each is a choice for someone who looks at the screen |

## What was sound already

- A redirect never takes the credentials to another host, nor from https to
  http.
- Sessions are in the keychain or the keyring, and in a file only its owner
  can read where there is none.
- Files from a server cannot be written outside their folder, and saved
  files are replaced whole.
- The C code under the Linux client counts its references correctly.
- The build's tools are pinned.

## How it was checked

- Kit: 523 Swift Testing tests and 182 XCTests, against a real Jellyfin and
  a real Navidrome. Emby and Plex were not there, so their tests were
  skipped. One test needs the two servers under different host names; it
  failed with both on `localhost` and passes with names of their own.
- Linux: built, 116 of 116 queue checks, 73 of 73 accounts checks (45 runs
  in a row after the freeze was fixed), and Play On against a fake Sonos and
  a fake plain renderer.
- iPhone, iPad and Mac: CI compiled the app without an error or a new
  warning. Those screens were read, not looked at.
- CI's kit job had not run when this was written: its runner did not take
  it. The same tests ran in a container instead, as above.
- The changes together were reviewed again. That found five more faults, two
  of them made by the fixes, and all five are fixed. A last review of those
  fixes found one more, fixed too.

Still to try on a device:

- Better Radio's sheet on a small iPhone at the default and the largest text
  size.
- Adding a second account, from Settings and from the menu.
- Typing fast in Songs' filter; scrolling covers away and back.
- Play On to a Chromecast from a locked iPhone, with a call taken and ended.
- Pause and Next on a real Sonos while a long queue goes in.
- A long download queue with the iPhone locked.
- The widget after a cold start.
- The next upload to TestFlight, since `ci/app.sh` changed.
