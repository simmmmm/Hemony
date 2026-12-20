# Settings on every client

Settings (Apple) and Preferences (Linux) have the same pages, rows and words:

- Mac: a window with toolbar tabs, each pane a grouped `Form`, facts as `LabeledContent`. Section actions in one trailing row of system push buttons (`SettingsActions`, `systemButtons()`).
- iPad, iPhone: a sheet of pages, each a `Form`. The iPad uses Linux's rows (15 pt, the explanation under each); the iPhone puts some explanations in footers.
- Linux: `AdwPreferencesDialog`, a group's note as its description, buttons under the rows.

Code: `Hemony/Settings/SettingsView.swift`, `Linux/App/Preferences.swift`; defaults in `AppSettings`. Each row is on every client unless noted.

## Accounts

One card per kept account (`Hemony/Settings/AccountCard.swift`, `Preferences.accountRow`). Any number can be on, as one library; the last one on stays on (`docs/MULTI-SERVER.md`). A card shows, in order: the server's mark in a round label, grey when off; the server's name in the serif; kind, version and user; the address; a switch.

- Turning a card on checks its server first (`AppModel.setAccount`). If it does not answer, the switch flips back with the reason, under the card on Apple, as a toast on Linux.
- The signed-in card's footer is `ServerWords.playbackReportingNote` (Jellyfin and Emby).
- Then Add Account… and Sign Out…. Sign Out asks first; with other accounts kept the next one is signed in, otherwise the welcome shows.
- Another account signs out from its card's context menu, so an unreachable server can still be removed.
- Linux's primary menu, the iPad's ≡ and the Mac's Account menu also list the accounts, Add Account… and Sign Out… (`Commands.swift`).

## Playback

| Row | Default |
|---|---|
| Streaming Quality (Mac "Streaming", iPhone and iPad "Wi-Fi Streaming") | Original |
| Metered streaming (Mac "Streaming on a Hotspot", iPhone and iPad "Cellular Streaming", Linux "Streaming on a Metered Connection", `Platform.swift`) | Normal |
| Adjust to the Connection: streams lower after a stall, on metered networks only | on |
| Autoplay | on |
| Crossfade (never between songs that follow each other on an album) | Off |
| Continue Where You Left Off | on |
| Normalize Volume (off and dimmed when the server gives no loudness) | on |
| Find Lyrics Online (LRCLIB; the iPhone gives it its own "Lyrics" section) | on |
| Spin the Record (Apple only; Linux's record does not turn) | on |

Where the server makes Opus (`docs/SERVERS.md`), the pickers add "Efficient (Opus, 128 kbit/s)" between Normal and Low.

## Radio

| Row | Default |
|---|---|
| Adventurousness, Familiar to Adventurous | 0.35 |
| Enhance Radio (ListenBrainz, MusicBrainz, AcousticBrainz; same words as Better Radio in `SYSTEM.md`) | on |
| Last.fm Username (optional), while Enhance Radio is on | empty |

Builds without Hemony's key (GitHub's runners) hide the last two.

## Library

- Songs, Albums, Artists, Last Loaded.
- Refresh Library, with progress.
- Pages: Radio, Albums, Artists, Songs, Playlists, Favorites, Genres, Recently Added, Downloaded, Playlists in the Sidebar (not on the iPhone). All on by default; Home is always there.

## Downloads

| Row | Default |
|---|---|
| A notice when the server allows no downloads for this account | |
| Keep Songs I Play | on |
| Up To (while Keep Songs is on) | 5 GB |
| Download Quality | High |
| Download on a Hotspot / over Cellular (Linux "Download on a Metered Connection") | off |
| Downloaded, Kept, queue status (own section) | |
| Remove All Downloads, asked first (own section) | |

## Privacy

| Row | Default |
|---|---|
| Not Counted: Private Listening (Off, On, Until Hemony Restarts), then each marked item with Count Again | Off |
| History: Plays Remembered, Clear Listening History (asked first) | |
| Share Anonymous Usage (no titles, searches, addresses, cookies or device id) | on |

## About and help

About shows the mark, the name, one line on Hemony and the version (`Linux/App/Version.swift` matches `project.yml`). iPad and iPhone: a page in Settings. Mac: the app menu. Linux: the main menu.

Help & Feedback (`docs/SUPPORT.md`, `Support.swift`):

| Row | Mac | iPad, iPhone | Linux |
|---|---|---|---|
| Hemony Help | Help menu | About | Help (F1) |
| Report a Problem | Help menu | ✓ | "Report an Issue" in About |
| Contact Support, once `Support.contact` is set | ✓ | ✓ | About |
| Copy Diagnostic Info | Help menu | ✓ | About › Troubleshooting |

## Outside Settings

- Play On (AirPlay, Cast, UPnP): the picker in the bar and Now Playing.
- On Your Hemony: last row of Library on the iPhone; a sidebar place under Radio elsewhere, also in the ≡ menu, the Mac's Account menu and Linux's primary menu.
