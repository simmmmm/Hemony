# Hemony's design system

The iPhone follows Apple's HIG, Linux GNOME's; the iPad and Mac copy Linux's window 1:1. Hemony's look sits on top (`docs/BRAND.md`, `tells.md`). A component changes on every client in the same round.

## Tokens

One source: `Hemony/Components/Tokens.swift`, read by `Theme.swift`, `HemonyWidget.swift`, `Style.swift` and `Drawings.swift`. `dev/accent-check.sh` keeps `AccentColor` equal to `Tokens.accent`.

### Colour

| Token | Day | Night | For |
|---|---|---|---|
| `accent` | Copper `#A84A17` | Glow `#FFB54D` | Chosen, playing or touched; the filled button; words that act |
| `onAccent` | `#FFFFFF` | Ink `#2A1505` | Words on the accent |
| `quietInk` | `#953F12` | `#FFB54D` | Quiet button's word, on the accent at 8 % (3 % in an inactive window) |
| `ground` | Paper `#F6F3EE` | Night `#121110` | Every main screen, flat |
| `raised` | `#ECE7DF` | `#1B1918` | Sidebar, panel, bar, Home's cards |
| `raisedLighter` | `#F1EDE6` | `#242120` | Home's music to go on with |
| `lifted` | `#FBF9F5` | `#242120` | Menus, popovers, dialogs |
| `notice` | `#F6E6D1` | `#2E2517` | Soft warning (server out of reach) |
| facts | system secondary | text at 60 % | Apple `.secondary`, Linux `.fact` |

Art only (`Tokens.Arch`): Cabinet `#1E0A07`, mark core `#F7A136` / `#FFF1D6`, lit tubes `#F07E36` and `#FFB44C`.

Preview: a playing song's cover sets the accent, at WCAG contrast (`AccentTokens.swift`).

### Type

Titles in the serif (New York on Apple, the system serif on Linux), the rest in the system sans, times in tabular figures.

| Token | Wide (pt = px) | iPhone | For |
|---|---|---|---|
| `pageTitle` | 40 / 48 | `.largeTitle` serif | Page title |
| `heroTitle` | 32 / 40 | `.title` serif | Album or station head |
| `sectionTitle` | 24 / 32 | `.title2` serif | Section heading |
| `panelHead` | 20 / 28 | `.title3` serif | Panel head, list heading |
| `body15` | 15 / 20 | `.body` | Rows, buttons |
| `fact13` | 13 / 16 | `.footnote` | Facts |

### Space, rows, radius, motion

- Space (`Tokens.Space`): 4, 8, 12, 16, 24, 32. Margin 20 on the iPhone, `DesktopMeasures` wide. `dev/grid-check.sh` checks both.
- Rows (`Tokens.Row`): iPhone 52, 60 with two lines. Wide 48 numbered, 64 with a cover, 72 with the radio's reason.
- Radius: 6 for artwork and the filled button pair (GNOME's own, also 6, on Linux). Containers concentric: tile hover 14 (6 + 8), Home's cards 18 (6 + 12). System controls keep system shapes.
- Motion (`Tokens.Motion`): 0.15 s appear under pointer, 0.2 s fades and hovers, 0.25 s window parts moving, 0.3 s lyric lines, up to 0.5 s cover colours.
- Drawn art (`Tokens.Art`): record, sleeve, room colours. Art only.

## Components

Code names: Apple / GNOME (`Linux/App/Parts.swift` and `Style.swift`).

### Filled button and quiet twin

One filled button a screen (Play, Sign In, Try Again): 36 tall, at least 96 wide, 15 bold, 6 corners. Beside it the twin at the same size, accent at 8 %, `quietInk` (Shuffle, New Picks, Stop, Continue). Pages that play show Play, then Shuffle.

`.buttonStyle(.action)`, `.quietAction`, `PagePlayButtons`, `.prominent` (`Components/Theme.swift`) / `playButton`, `quietButton`, CSS `button.page-button`, `button.quiet`, `suggested-action page-button`.

### Head squares

After Play and Shuffle on a wide head, when present: version filter, download, heart, "…". 36 square, 6 corners, Shuffle's ground, glyph in `quietInk`. Filter filled while a kind is off; a given heart filled in the accent. Gaps 8. The iPhone keeps heart, download and "…" in its bar.

`.quietSquare()`, `LibraryVersionMenu`, `OfflineDownloadButton(inHead:)`, `HeartButton`, `MoreMenu` / `button.square`, `menubutton.square`, `versionFilter`, `downloadControl(square:)`, `heartButton(square:)`, `moreButton(square:)`.

### Other actions

Accent words or plain symbols. `.buttonStyle(.secondary)`, SF Symbols `.plain` / `wordButton` (`flat accent word`), `iconButton` with `flat`, `Glyphs`.

### Rows and lists

Rows on the ground with hairlines, exactly `Tokens.Row` tall. The playing song in the accent. Wide: pick with Ctrl and Shift. Hover: text colour at 7 %, 8 past a row's ends, 8 past a tile at 14 corners. Picked: 10 %. Track numbers are the file's, per disc (`AlbumNumbers`, `AlbumMerge`). The iPhone adds a "…" per row.

`TrackRow`, `Hairline`, `.pointerHover`, `.trackListRow()` / `TrackRow`, `trackList`, `listview.rows`.

### Version filter

First head square on an album or playlist with two or more versions. A list of kinds, Original first, each a check, the last on stays on; then Show All. Kinds come from the title's end (`TrackVersion`): "(Unplugged)", "[Live]"; "(feat. X)" is not one. Rows, count, Play and Shuffle use the kinds on; "…", download, Add Songs and Start Radio use all. Resets on open. No reordering while filtered.

`LibraryVersionMenu`, `line.3.horizontal.decrease`, `\.hidesVersion` / `versionFilter`, `filter-lines`, `trackList`'s `name` and `canMove`.

### Cards

Your Station before it plays, the music to go on with, and the offline notice: `raised`, flat, 18 corners, 12 padding; the music to go on with on `raisedLighter`. One level of card. Wide Home sets them side by side, 400 wide; the iPhone stacks them.

`homeCard`, `HomeOfflineNotice`, `homeCardFrame` / `.home-card`, `.home-card.notice`, `card-row`.

### Headings and titles

Sentence case, serif, left margin, at most one fact ("Made at 06:00"). Section headings: 40 above, 16 below wide.

`SectionHeader`, `ListHeading`, `PageTitle`, `PageHead` (`Components/WidePage.swift`) / `sectionTitle`, `pageTitle`, `heading`.

### Menus

Song menus, in order:

1. The list's actions: Move Up, Move Down, Remove from Queue or Playlist; on a station Don't Play X Here, Dislike; several picked: Move to Top, Move to Bottom, Remove.
2. Play Next, Add to Queue.
3. Add to Playlist…, the heart, Rating, Start Radio.
4. Go to Album, Go to Artist, Credits.
5. Copy Link, Share, Don't Count Plays.
6. What cannot be undone (Delete Playlist), alone, last.

Other menus keep this order; tiles start with Play. A page's "…" leaves out what has a button. Station tile: Play Station, Go to Station. Toggles: a check on Apple, words on GNOME (Count Plays Again). Primary menu: Private Listening, Settings or Preferences, accounts, Add Account…, Sign Out…, Mini Player, Keyboard Shortcuts, About.

`TrackMenu`, `MoreMenu` / `trackMenu`, `albumMenu`, `menuSections`, `popoverMenu`.

### Dialogs and popovers


`.sheet` for a task, `Menu` or `.popover` for a choice / `AdwDialog` (`Choosers.swift`), `GtkPopoverMenu`, the panel as a drawer under 1280 (`Panel.swift`), toasts (`MainWindow.toast`).

### Settings and accounts

Same pages, rows and words everywhere (`settings.md`). Actions at a section's end: one trailing row of push buttons on the Mac, a row each on iPhone and iPad, a button under the group on Linux. Account card, in order: server mark (`ServerWords.logo`) in a round 32 label, grey when off; name in the serif; kind, version, user and address in secondary ink; a switch. The last one on stays on.

`Settings/SettingsView.swift`, `SettingsActions`, `systemButtons()`, `AccountCard` / `Preferences.swift`, `Preferences.accountRow`, `row.account-card`, `.kind-mark`.

### Empty states

A whole window: the status page, centred, one action. An empty page: one plain line at the margin, same words everywhere.

`ContentUnavailableView`, `EmptyLine` / `emptyPage`, `emptyLine`.

### Lyrics

The Lyrics button and tab show where lyrics can be fetched, dimmed for songs known to have none. Without lyrics they give way to the sleeve or Up Next.

`LyricsFinder.hasNone` / `songHasNoLyrics`.

### Lossless

"Lossless" after the artist and a bullet while the lossless file plays (`PlayQueue.playsLossless`): small caps, plain. The artist truncates first.

`ArtistLine`, `LosslessTag` / `PlayerBar.losslessTag`.

### Player bar

Wide: 88 tall, three zones from `DesktopMeasures`, Play 40, other buttons 32. Song text in a 232 column, lines 4 apart; long lines fade over the last 16 and slide at 30 per second on hover, still under Reduce Motion.

iPhone: a block 58 tall, 8 in, 8 pt corners, in the cover's colour darkened until Glow on it is 4.5:1. A 44 pt turning record, the title in white serif, then heart, next and play at 44. A 2 pt Glow progress line. Swipe for next and previous.

`PlayerBar`, `MiniPlayer`, `MacMiniPlayer.swift` / `PlayerBar.swift`, `.player-bar`, `Extras.swift`.

### Artwork

Square, 6 corners, uncropped; mixes a collage of four. The arch means a station; only the one on air is lit. No cover: the title sleeve.

`ArtworkView`, `StationArtwork`, `ArchMark` / `Artwork.swift`, `StationArt`, `Draw.mark`.

### Search

One field (⌘F, Ctrl+F); the Search tab on the iPhone. Recent searches keep the item chosen, ten per account (`RecentSearches`).

`SearchView` / `Nav.searchField`.

### Welcome

Centred: the mark on its sleeve, the name in the serif, one line on Hemony, the servers' grey marks 28 high, the fields, Sign In filled, other ways in as accent words, "No server yet?" with two sentences of help. Then Better Radio once, Turn On as default, Not Now turning Enhance Radio off; nothing is sent before an answer.

`OnboardingView`, `WelcomeSleeve`, `BetterRadioView` / `SignInPage.swift`, `Draw.welcomeLayer`, `Draw.welcomeMark`, `BetterRadio.swift`.

## Names and the sidebar

- An artist's name opens the artist, a song's title its album, wherever they show except widgets and the iPhone's rows and mini player. Links show an underline and hand cursor on hover or focus. One helper per platform.
- The sidebar lights the kind of page open (an album lights Albums). Back returns to where you came from.
- An artist's About sits last, four lines with More, about 700 px wide (`LibraryStore.loadOverview(of:)`).
- Tiles show their download mark (`OfflineStore.state(of:)`).
- "Less of this" is "Not This" (`ServerWords.notThis`).

## Where the HIGs differ

- Sentence case for headings and empty states; Title Case for controls and menu items.
- Apple says "Play Last", "Favorite", "…"; GNOME says "Add to Queue", "Add to Favorites", "⋮".
- Playing from a list: double-click or Enter on desktop, a tap on iPhone and iPad.
- Left-aligned; centred only where the platform centres.
- Menu icons on Apple (`.menuIcons()`), none on GNOME. Menu checks on GNOME only in submenus.
- Panel views: segmented control on Apple, tabs on GNOME.
- Delete goes last and alone, in Apple's red role.
- Wide window: Linux's layout on iPad and Mac; native only in the menu bar, toolbar search and traffic lights.

## Parity checklist

Walk it before any screen ships, on every client.

- Does it exist on every client, each in its own form?
- Are the colours tokens, with no hex outside `Tokens.swift` and art?
- Is there one filled button, and is its neighbour the quiet twin?
- Are the other actions words in the accent or plain symbols?
- Are headings sentence case in the serif, with one small label at most?
- Is everything on the margin, centred only where the platform centres?
- Do its menus follow the song's sections and order?
- Is the only light the station on air?
- Does the empty state say the same words on every client?
- Has it been seen in the Linux walk (`dev/linux-screens.sh`) and CI's screenshots, by day and by night?

## Still open

- Up Next in the wide panel: Linux has Autoplay and Clear; the Mac and iPad do not yet (`Panel.swift`, `QueueView.swift`).
