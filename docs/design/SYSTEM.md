# Hemony's design system

One app on every client. The iPhone follows Apple's HIG, Linux GNOME's, and
the iPad and the Mac in a wide window copy Linux's window 1:1. Hemony's own
soul sits on top of all of them: the Arch, Copper and Glow, the serif, flat
grounds (`docs/BRAND.md`, `tells.md`). Where the two HIGs disagree, or say
something odd, this page decides.

Both HIGs count, but each has odd corners, and parity kept slipping
without one system to hold the clients together.

A new screen, or a change to one, starts here. A component changes on every
client in the same round.

## Tokens

One source: `Jukebox/Components/Tokens.swift` (Foundation only, in
`Package.swift`'s `shared` and the widget's sources). `Theme.swift`,
`JukeboxWidget.swift` and Linux's `Style.swift`, `Drawings.swift` read it.
A colour, a size or a duration changes there and nowhere else; both
clients read every group (the welcome's build-up keeps its own timing, as
art). The asset catalog's `AccentColor` is a copy Xcode reads before any
code runs: `dev/accent-check.sh` holds it equal to `Tokens.accent`, and
`ci/app.sh` runs it.

### Colour

| Token | Day | Night | For |
|---|---|---|---|
| `accent` | Copper `#A84A17` | Glow `#FFB54D` | What is chosen, playing or touched; the filled button; words that act |
| `onAccent` | `#FFFFFF` | Ink `#2A1505` | Words on the accent |
| `quietInk` | `#953F12` | `#FFB54D` | The quiet button's word, on the accent at 8 % (3 % in a window not in use) |
| `ground` | Paper `#F6F3EE` | Night `#121110` | Every main screen, flat |
| `raised` | `#ECE7DF` | `#1B1918` | Sidebar, panel, bar; Home's cards |
| `raisedLighter` | `#F1EDE6` | `#242120` | Home's music to go on with |
| `lifted` | `#FBF9F5` | `#242120` | Menus, popovers, dialogs |
| `notice` | `#F6E6D1` | `#2E2517` | A soft warning (server out of reach) |
| facts | the system's secondary | the text at 60 % | Facts: Apple's `.secondary`, Linux's `.fact` |

Art only, never text: Cabinet `#1E0A07`, the mark's core `#F7A136` /
`#FFF1D6`, the lit tubes `#F07E36` and `#FFB44C` (`Tokens.Arch`).

While a song plays, the whole app wears its cover's accent, made readable
on every ground (`AccentTokens.swift`, `Style.followPlaying` on Linux);
Copper and Glow while nothing plays. A preview since 24 November 2026, not
yet decided: it runs everywhere, as long as the colour meets WCAG contrast.

### Type

Titles in the serif at regular weight: New York on Apple
(`Font.serif(_:)`), the system's serif on Linux (`.serif`). Everything else
the system's sans. Times and counts in tabular figures.

| Token | Wide (pt = px) | iPhone | For |
|---|---|---|---|
| `pageTitle` | 40 / 48 | `.largeTitle` serif | A page's own title |
| `heroTitle` | 32 / 40 | `.title` serif | An album's, a station's head |
| `sectionTitle` | 24 / 32 | `.title2` serif | A section's heading |
| `panelHead` | 20 / 28 | `.title3` serif | The panel's head, a list's heading |
| `body15` | 15 / 20 | `.body` | Rows, buttons |
| `fact13` | 13 / 16 | `.footnote` | Facts |

### Space, radius, motion

- **Space**, the 4-point grid: 4, 8, 12, 16, 24, 32 (`Tokens.Space`). A
  page's margin is 20 on the iPhone, `DesktopMeasures` wide.
  `dev/grid-check.sh` walks both.
- **Rows** (`Tokens.Row`): a song's row on the iPhone 52 for one line (44
  for the finger, a little air) and 60 for two; wide, for the pointer, 48
  numbered, 64 with a cover, 72 with the radio's reason.
- **Radius**: 6 for artwork, and for the filled button and its twin on
  Apple (GNOME's own button corners on Linux, which are 6 too). What holds
  them is concentric: a tile's hover 14 (6 + 8), Home's cards 18 (6 + 12).
  The system's own controls keep the system's shapes.
- **Motion**: 0.15 s for what appears under the pointer, 0.2 s for fades
  and hovers, 0.25 s for a part of the window moving, 0.3 s for lyrics'
  lines, up to 0.5 s for a cover's colours taking the room (`Tokens.Motion`).
- **Drawn art**: the record, the sleeve and the room's own colours
  (`Tokens.Art`), never for chrome.

## Components

Each with its rule, its Apple form and its GNOME form.

### The filled button and its quiet twin
One filled button a screen: Play, Sign In, Try Again, one size everywhere,
compact. Beside it in a page's row, its twin: same size, on the accent at
8 %, `quietInk` (Shuffle, New Picks, Stop, Continue). 36 tall, 96 wide at
the least, 15 bold, 6 corners. Play and its twin always as a pair, Play
first, on every page that plays (an album's, an artist's, a playlist's, a
mix's).
- Apple: `.buttonStyle(.action)` / `.quietAction`, `PagePlayButtons`
  (`Components/Theme.swift`); `.prominent` is the same filled button.
- GNOME: `playButton` / `quietButton` (`Linux/App/Parts.swift`), CSS
  `button.page-button`, `button.quiet` (`Style.swift`); Sign In and Try
  Again `suggested-action page-button`.

### The head's squares
After Play and Shuffle on a wide page's head, squares of one kind: the
version filter, the download, the heart, the "…", in that order, each
there when the page has it. 36 square, 6 corners, on Shuffle's quiet
ground, the glyph in `quietInk` at the filter's weight; the filter filled
as Play while a kind is off, the given heart filled in the accent. Never a
thin glyph alone beside the filled buttons (24 November 2026). The download
left the Mac's bar to join Play, Shuffle, the heart and the "…". The iPhone keeps the
heart, the download and the "…" in its bar, the filter after Shuffle.
Every gap in the row 8, Play to Shuffle to the squares, on every client
(24 November 2026).
- Apple: `.quietSquare()` (`Components/Theme.swift`): `LibraryVersionMenu`,
  `OfflineDownloadButton(inHead:)`, `HeartButton`, `MoreMenu`.
- GNOME: CSS `button.square`, `menubutton.square` (`Style.swift`):
  `versionFilter`, `downloadControl(square:)`, `heartButton(square:)`,
  `moreButton(square:)`.

### Text buttons and plain symbols
Every other action is a word in the accent or a plain symbol. Never an
icon-and-label pill.
- Apple: `.buttonStyle(.secondary)`; SF Symbols, `.plain`.
- GNOME: `wordButton` (`flat accent word`), `iconButton` with `flat`;
  Adwaita's symbolic icons and `Glyphs` (`Style.swift`).

### Rows and lists
Content on the ground, parted by hairlines. A song's row is as tall as
`Tokens.Row` says and no taller: on the iPhone 52, 60 with a second line
(the list's own insets none: they stood rows of 75 round the "…", too
much padding, 21 November 2026); wide 48, 64 with a cover. The song playing
in the accent. Songs are picked with Ctrl and Shift wide, in Up Next too.
Under the pointer what opens or plays lights with the text's colour at 7 %,
never the accent: a row 8 past its ends, a tile (and Played lately's rows)
8 past it on every side at 14; picked rows 10 %
(24 November 2026).

An album's songs carry the file's own track number, on its disc, under
"Disc 1", "Disc 2" when the album has more than one; a version filter
keeps each song's number. A song without one shows none; only an album
where no song has a number counts 1, 2, 3 by place on each disc (22 November
2026; `AlbumNumbers`, JukeboxKit). Parts of one album the server split are
its discs (`AlbumMerge`). Up Next numbers by place in the queue.
- Apple: `TrackRow` (`Components/TrackRow.swift`), `Hairline`,
  `.pointerHover` (`Components/PointerHover.swift`); the iPhone
  adds a "…" on each row, as touch has no secondary click, and its lists
  put `.trackListRow()` on each song's row.
- GNOME: `TrackRow`, `trackList` (`Parts.swift`), `listview.rows`.

### The version filter
On an album's or a playlist's page, when they hold two or more versions:
the first of the head's squares, after Play and Shuffle on every client,
filled as Play while a version is off. It opens a list of each kind,
Original (if any) first, then the others by name, each a check turned on
or off on its own, the last one on staying on; then Show All. The list
stays open while kinds are turned, except on the Mac, whose menus close
on a choice. It was a row of segments until 22 November 2026. The version is read from
the title's end (`TrackVersion`, JukeboxKit): "(Unplugged)", "[Live]",
"(Remastered 2014)", " - Live at Wembley"; "(feat. X)" and "(Part 2)" are
none. The rows, the head's count and length, Play and Shuffle take the
songs of the kinds on, in the page's order; the "…", the download, Add
Songs and Start Radio the whole. With one kind on, the rows leave out the
marker every one would say. The page's own choice, not kept; all on when
opened. A playlist is not reordered while a kind is off; Remove still
works. The use: hide every unplugged or remastered version at once
(21 November 2026).
- Apple: `LibraryVersionMenu` (`Library/LibraryParts.swift`),
  `line.3.horizontal.decrease` on its square, a `Menu` of `Toggle`s; wide in the head's actions, on the iPhone right after
  Play and Shuffle (22 November 2026); `\.hidesVersion` for the rows (`TrackRow`).
- GNOME: `versionFilter` (`Parts.swift`), a square menu button with the
  `filter-lines` glyph (`Glyphs`), its popover a list as Play
  On's, the check at each row's end, so the plain menus keep no indent;
  `trackList`'s `name` and `canMove`.

### Cards and the raised ground
Your Station before it plays (Home, and Radio on the iPhone), the music to go
on with and the offline notice stand on a card: `raised`, flat, 18 corners
at 12 in, the music to go on with a step lighter (`raisedLighter`). No
cards in cards. Your Station's Play is the page's one filled button and
Continue its quiet twin; the cards themselves are not buttons.

Home's top, on every wide page (Mac, iPad, Linux): the music to go on with
first, Your Station second, side by side at any width, each 400 wide and as
tall as the other. Narrower than the pair, the row scrolls sideways from the
margin, as a shelf does; it never stacks (21 November
2026). The iPhone keeps them one above the other.
- Apple: `homeCard`, `HomeOfflineNotice`, `homeCardFrame`
  (`Home/HomeView.swift`).
- GNOME: `.home-card`, `.home-card.notice`, `appendCards`'s `card-row`
  (`Style.swift`, `Pages.swift`).

### Section headings
Sentence case, in the serif, a fact beside it ("Made at 06:00"), See All
when it goes somewhere. 40 above, 16 below wide.
- Apple: `SectionHeader`, `ListHeading` (`Theme.swift`).
- GNOME: `sectionTitle` (`Parts.swift`).

### The page title
Serif, left on the margin, at most one fact under it. Home's names the part
of the day ("This evening"). An album's, artist's, playlist's or mix's head:
the art, the title, the facts, the pair of buttons, the heart, the "…".
- Apple: the navigation bar's large title on the iPhone
  (`Theme.styleNavigationBars`); `PageTitle`, `PageHead`
  (`Components/WidePage.swift`) wide.
- GNOME: `pageTitle`, `heading` (`Parts.swift`, `Pages.swift`).

### Menus and context menus
Every song's menu in the same sections and order, on every client:

1. what its list does with it: Move Up, Move Down, Remove from Queue or
   Playlist; on a station Don't Play X Here, Dislike; on several picked
   Move to Top, Move to Bottom, Remove;
2. Play Next, Add to Queue;
3. Add to Playlist…, the heart, Rating, Start Radio;
4. Go to Album, Go to Artist, Credits;
5. Copy Link, Share, Don't Count Plays;
6. what cannot be undone (Delete Playlist), alone, last.

An album's, artist's, playlist's or mix's menu and "…" keep this order with
what applies (Play first on a tile, as it has no button; Play and Shuffle
on a mix's). A page's "…" leaves out what has a button beside it (the
heart wide). A station's tile: Play Station (Show Full Player on the air) ·
Go to Station. The song playing (the bar, Full Player): a song's menu with
the station's lessons as its list's section. A toggle in a menu (Don't
Count Plays) is a check on Apple and on GNOME plain words that say what
it does (Count Plays Again while marked); GNOME's checks and radio items
live only on a submenu's page (Rating). The primary menu: Private
Listening, Settings or Preferences, the accounts, Add Account…, Sign Out…,
and where the platform has them Mini Player,
Keyboard Shortcuts, About. Linux's menus sit on `lifted`; Apple's are the
system's own.
- Apple: `TrackMenu` (`Components/TrackRow.swift`), `Section`s; `.contextMenu`
  on the iPhone, a secondary click wide; `MoreMenu` (`WidePage.swift`).
- GNOME: `trackMenu`, `albumMenu`, `menuSections`, `popoverMenu`,
  `moreButton` (`Parts.swift`): GMenu sections.

### Sheets, drawers and popovers
- Apple: `.sheet` for a task (Add to Playlist, Settings), a `Menu` or
  `.popover` for a choice.
- GNOME: `AdwDialog` for a task (`Choosers.swift`), `GtkPopoverMenu` for a
  choice, the panel as a drawer under 1280 (`Panel.swift`). Toasts for a
  moment's news (`MainWindow.toast`).

### Settings and Preferences
The same pages, rows, order, words and footers on every client; the table
is `settings.md`. Facts as rows, a switch or a choice as the platform's
own control. A section's actions at its end: on the Mac in one row,
trailing, as the system's own push buttons, never the quiet twin; on the
iPhone and the iPad each a row; on Linux a button under the group.
- Apple: `Settings/SettingsView.swift` (`SettingsActions`, `systemButtons()`).
- GNOME: `Preferences.swift`.

### Account cards
Each account kept, in Settings › Accounts and Preferences › Accounts, is a
card with a switch: any number on, the last one on not going off. A card
holds, in this order:
- the server's own mark (`ServerWords.logo`), in a round 32 label: in its
  colours on those on, grey on the others;
- the server's name, in the serif;
- the kind, version and user, then the address, both in the secondary ink;
- the switch, trailing.

Add Account… comes after the cards and Sign Out… of the one signed in
under them. The Playback Reporting note sits with the card signed in.
- Apple: `AccountCard` (`Settings/AccountCard.swift`) in a row with a
  `Toggle`, a form section each.
- GNOME: `Preferences.accountRow`, an `AdwActionRow` in a boxed list with
  a `GtkCheckButton` in radio mode before it, CSS `row.account-card`,
  `.kind-mark` (`Style.swift`).

### Notices and empty states
A whole window's state (loading, couldn't load, no music): the platform's
status page, centred, sentence-case title, one action. A page with nothing
in it: one plain line at the margin, where its content would start, in the
same words on every client.
- Apple: `ContentUnavailableView` (`Home/HomeParts.swift`,
  `Library/LibraryParts.swift`); `EmptyLine` (`Theme.swift`).
- GNOME: `emptyPage` (status page) and `emptyLine` (`Parts.swift`).

### Lyrics
The Lyrics button (Now Playing's on the iPhone, the bar's wide) and the
panel's Lyrics tab (a segment on Apple) are there where lyrics can be had at all, and off,
dimmed, for a song known to have none or to be instrumental (21 November 2026). On while it is still
asked. Open on a song without, they give way to the sleeve or Up Next; no
"No lyrics" line.
- Apple: `NowPlayingView`'s bottom row, `PlayerBar`, `PanelView`;
  `LyricsFinder.hasNone`.
- GNOME: `PlayerBar.swift`, `Panel.swift` (`songHasNoLyrics`).

### Lossless
"Lossless" while the playing song is heard as its lossless file is
(`PlayQueue.playsLossless`), when streaming too (24 November 2026). After
the artist with a bullet between, as a very small label (TestFlight 535,
the same day): small caps, medium weight, one
small size; no pill, no colour, no icon. The artist gives way first (it ends in
"…", or fades in the player bar), the label never. VoiceOver and Orca read the line as "Artist, Lossless". On a
station the iPhone's mini player has the station in the artist's place, so
the label follows the station.

The iPhone's Now Playing has it between the scrubber's two times instead,
in the times' own type, and not after the artist there or over the lyrics
and the queue, where it stood before (the same day).
- Apple: `ArtistLine` and `LosslessTag` (`NowPlayingParts.swift`): the
  iPhone's mini player, the bar, the Mac's Mini Player; Full Player wide
  ends its "Artist · Album" with it (`roomTitle`). The iPhone's Now
  Playing: `controls`, over `NowPlayingScrubber`.
- GNOME: `PlayerBar.losslessTag` and Style's `lossless`: the bar and the
  Mini Player; Full Player ends its byline with it, in markup.

### The player bar and the mini player
Wide: the bar, 88 across the window's foot, three zones from
`DesktopMeasures`; Play 40, the rest 32. The song's words one column of
232: the title, then the artist and on a station its line, 4 apart. A line
too long fades out over the column's last 16. With the pointer over the
song it slides left at 30 a second until its end shows, rests a second and
slides back, its links moving with it. Lines that fit stay still, and nothing
moves under Reduce Motion or GNOME's animations off. The Mini Player
window on the Mac and Linux.

The iPhone: Spotify's structure, Hemony's soul (21 November 2026). A
block 58 tall, 8 in from the screen's edges, 8 pt corners, in the cover's
colour darkened until Glow on it is 4.5:1 (dark glass tinted with it on
iOS 26). On the left a 44 pt record, the cover as its label, turning while
it plays (still when paused and under Reduce Motion). The title in the
serif, white; under it the artist at 70%, or the arch and the station's
name in Glow. On the right the heart (filled in Glow), next and play or
pause, 44 each; next gives way first when the title would keep less than
120, and past Large type. A 2 pt Glow line on a faint track along the
block's foot. Swipe left for next, right for previous. No AirPlay: Now
Playing has it. Under it Hemony's own tabs on a fade and a blur from the
screen's foot; no system tab bar, so one glass, not two.
- Apple: `PlayerBar` (`NowPlaying/PlayerBar.swift`), `MiniPlayer`
  (`NowPlaying/MiniPlayer.swift`), `MacMiniPlayer.swift`.
- GNOME: `PlayerBar.swift`, `.player-bar`; the Mini Player in `Extras.swift`.

### Artwork and arch artwork
Square, 6 corners, uncropped: albums, playlists, mixes (a collage of four).
The arch means a station and nothing else; only the one on air is lit.
Without a cover, the title sleeve.
- Apple: `ArtworkView`, `StationArtwork`, `ArchMark` (`Components/`).
- GNOME: `Artwork.swift`, `StationArt`, `Draw.mark` (`Drawings.swift`).

### Search
One field at the header's end on every page wide (⌘F, Ctrl+F); a click
shows the Search page. The iPhone: the tab bar's own Search tab.
Recent searches keep what was chosen (an artist, album, song, playlist,
genre or station, with its name and cover), not the letters typed; a
search submitted without a choice keeps its text. A recent item opens
itself. Ten, newest first, per account, the same order on every client
(`RecentSearch`, `RecentSearches` in JukeboxKit): a search that ended in
a choice keeps Fleetwood Mac, not "fle" (1 December 2026).
- Apple: `SearchView` (`Search/SearchView.swift`), the toolbar's field.
- GNOME: `Nav.searchField`, `Pages.swift`.

### The welcome and sign-in pages
Centred, as a platform's welcome is: the mark on its sleeve with the record
half out, the name in the serif, one line of what it is, the servers' own
marks under it (the website's, grey as there, 28 high; the one place they
show, the account cards keep their letters), the fields in one group, Sign
In filled and compact, the other ways in (Sign In with Plex, Use Quick
Connect) as words in the accent under it, and "No server yet?" with the
help's grey words, which says in two sentences what a music server is.
"No server yet?" is not on Add Account. The marks are the website's (30 November 2026).
- Apple: `OnboardingView` (`Settings/OnboardingView.swift`), `WelcomeSleeve`
  (`ShellAppMark.swift`), built up as a jukebox switched on.
- GNOME: `SignInPage.swift` (`WelcomeBuild`), `Draw.welcomeLayer` and
  `Draw.welcomeMark` (`Drawings.swift`), built up with the Mac's stages and
  timing.

Then Better Radio, once, right after the first sign-in (and once after the
update for whoever never chose): on by default, named briefly as part of
the welcome (24 November 2026). The title "Better Radio"; "To find music
that sounds alike, Hemony sends the artist, song and album names in your
library to ListenBrainz, and asks MusicBrainz for genres and AcousticBrainz
how each song sounds. Nothing about your music server, your sign-in or this device is sent."
(Settings › Radio says
the same); nothing is asked of any of them before this is answered; Turn On, the prominent default,
and Not Now, which turns Enhance Radio off. Not dismissed without an answer;
changed later in Settings › Radio.
- Apple: `BetterRadioView` (`Settings/BetterRadioView.swift`), a sheet
  (half height on the iPhone, whole at the accessibility text sizes) with the
  arch and the serif title; the words scroll when they do not fit, the
  buttons stay in reach.
- GNOME: `BetterRadio.swift`, an alert dialog, Turn On suggested.

## Where names lead

An artist's name opens that artist; a song's title opens its album. On
every client, everywhere they are shown, the same everywhere (2
December 2026). Several artists: each name its own link.

| Where | The artist's name | The song's title |
|---|---|---|
| The side panel: Up Next, History, the station's head | opens the artist | opens the album |
| The player bar | opens the artist | opens the album |
| Now Playing, the Full Player | opens the artist | opens the album |
| The mini player | opens the artist | opens the album |
| On Your Hemony: Most played, Songs | opens the artist | opens the album |
| Every song list and row | opens the artist | opens the album |
| Search results | opens the artist | opens the album |
| The album page's head (the artist under the title) | opens the artist | |
| Playlist rows | opens the artist | opens the album |
| Widgets | not links | not links |

- Quiet: no blue and no underline at rest; on hover or focus an underline
  and the hand cursor. Reached by the keyboard; VoiceOver and Orca read a
  link or button ("Artist, Hania Rani").
- A tap on a row that plays still plays; only the name navigates. On the iPhone a song row and the mini player have no links: a row plays, the mini player opens Now Playing.
- One helper per platform.

## What the sidebar lights

The kind of page open, not where it was opened from (2 December 2026): an album
lights Albums, an artist Artists, a playlist that playlist in the sidebar
(else Playlists), a genre Genres, a station Radio, On Your Hemony its
own. Back still returns to where you came from.

## The rest of round Golf 2 (2 December 2026)

- **An artist's About**: last on the page, under Similar artists, on every layout,
  four lines with More, at most about 700 px wide, from the left. A
  Subsonic server's getArtistInfo2 biography stands in for the overview
  (its HTML and Last.fm's "Read more" link stripped), asked when the page
  opens (`LibraryStore.loadOverview(of:)`).
- **Downloads on tiles**: an album's, playlist's or mix's tile and Home's
  shelves show the same download mark as their pages, a ring while it
  comes (`OfflineStore.state(of:)`). Downloaded shows a ring on the kept
  song being fetched (`fetchProgress(of:)`).
- **One word for "less of this"**: "Not This" on every client
  (`ServerWords.notThis`), since it says what happens to this song.

## Where the HIGs differ

| Question | Hemony decides | Why |
|---|---|---|
| Heading case | Sentence case for every heading and empty state; Title Case for buttons, tabs and menu items | Headings are Hemony's voice (tells 4); controls are the platform's |
| A song's queue word | "Play Last" on Apple, "Add to Queue" on GNOME; same place in the menu | Each platform's own music app's word |
| The heart's word | "Favorite" / "Undo Favorite" on Apple, "Add to" / "Remove from Favorites" on GNOME | The same |
| More | "…" on Apple, "⋮" on GNOME | Each platform's glyph |
| A row's actions | "…" on each row on the iPhone; secondary click and Shift+F10 wide | Touch has no secondary click |
| Playing a song from a list | A double-click or Enter on the Mac and Linux, a click picks; a tap on the iPhone and the iPad | The desktop's own convention; a click never stops the song by mistake (24 November 2026) |
| Long rows of tiles | Linux shows Favorites' first 20 artists and albums and a genre's first 60 albums, then See All to a page of them all; Apple's scroll through every one | Apple's lazy stacks make only what shows; a GTK row or flow of tiles makes them all at once |
| Alignment | Left, on the margin; centred only where the platform centres (the transport, the iPhone's page head, a welcome) | Editorial (tells 8) |
| Accent | Copper and Glow, or the playing cover's (the preview, above); never the system's blue or GNOME's | One app |
| Grounds | Hemony's flat grounds, menus `lifted`; the system's where it draws a list (Settings, Preferences) | Flat grounds (tells 2) |
| Filled buttons | One a screen, plain; 6 corners on Apple, GNOME's own on Linux; never a pill or capsule | One radius (tells 6) |
| Menus' ground | Linux's on `lifted`; Apple's the system's | GNOME's grey popovers read as another app's; Apple's menus are glass, drawn by the system |
| Menu icons | SF Symbols in Apple's menus, the Mac's too from macOS 26 (`.menuIcons()`); none in GNOME's | Each platform's menus as its own apps draw them (24 November 2026) |
| The panel's Now Playing and Lyrics | The system's segmented control on Apple; GNOME's tabs on Linux | Each platform's own control for two views (24 November 2026) |
| Menu checks | A check on Apple; on GNOME only in a submenu (Rating), a toggle in the menu itself as words (Don't Count Plays, Count Plays Again) | GTK keeps a check's room before every item of a menu page that has one, which stood the whole menu in from GNOME's edge (21 November 2026) |
| Destructive items | Remove from a list first, in its list's section; what cannot be undone (Delete) last and alone; Apple's red role on both | GNOME's order, Apple's colour |
| Turning some of a few on and off (the version filter) | One glyph in the page's actions; Apple's menu of checks, GNOME's popover list with the check at the row's end | A filter is an action, not a row of its own on the page |
| Wide window | Linux's layout on the iPad and the Mac; native only where the OS has a place (menu bar, toolbar search, traffic lights) | The Linux app and the Apple app look the same, 1:1 |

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
- Has it been seen: the Linux walk (`dev/linux-screens.sh`) and CI's
  screenshots, by day and by night?

## Audit, 20 November 2026

Walked: Linux at 1440×900 dark and light and 400×800 light
(`dev/linux-screens.sh`) beside CI's screenshots of main 6b73549: the iPad's
walk against Linux's twins, the Mac's light snapshots against Linux light,
the iPhone against 400×800. The menus read in the code on both.

### Fixed

- Tokens: `Theme.swift`, `Style.swift`, `Drawings.swift`, `Downloads.swift`,
  `MainWindow.swift` and the widget held their own hex values; all read
  `Tokens.swift` now.
- Artist, playlist and mix "…" on Apple put Start Radio first; now in a
  song's order (`ArtistsView.swift`, `PlaylistsView.swift`,
  `MixDetailView.swift`).
- Linux's artist and mix ⋮ missed Play Next and Add to Queue
  (`Pages.swift`).
- Empty states in Title Case on Apple, and different words from Linux's;
  now sentence case, the same words ("Could not load your music", "No music
  yet") (`HomeParts.swift`, `LibraryParts.swift`, `FavoritesView.swift` and
  others).
- Linux's "No music yet" had no Check Again; the Mac's had (`Pages.swift`).
- Linux's Sign In with Plex and Use Quick Connect were grey flat buttons;
  now words in the accent, as the Mac's (`SignInPage.swift`).
- Linux's panel tab said "Now playing", the Mac's "Now Playing"; a control,
  so header capitals (`Panel.swift`).

### Fixed in the second round (20 November 2026)

- **One filled button**: `.prominent` is `.action`'s filled button, 36 and
  compact (`Theme.swift`); Linux's Sign In and Try Again are `page-button`
  (`SignInPage.swift`, `Pages.swift`).
- **One welcome**: Linux draws the sleeve with its record
  (`Draw.welcomeLayer` and `Draw.welcomeMark`, `SignInPage.swift`).
- **The artist page**: Play and Shuffle everywhere (`ArtistsView.swift`,
  `Pages.swift`).
- **Album menus**: one on every tile and row, Linux's items plus the heart,
  Play first (`LibraryAlbumMenu` for Home and Search too, `albumMenu`); the
  album page's "…" without Play, and without the heart where it stands
  beside it (`AlbumsView.swift`, `Pages.swift`).
- **Artist tiles and rows**: Start Radio · Share in two sections; Search's
  with Share (`ArtistsView.swift`, `SearchView.swift`).
- **Genre tiles**: Start Radio on Linux's too (`Pages.swift`).
- **Playlist rows**: Move Up and Move Down on Apple (`TrackRow.swift`,
  `PlaylistsView.swift`). Picked songs: no "N Songs" heading on Apple.
- **Mix and station tiles**: the same items on both (`HomeParts.swift`,
  `Pages.swift`, `Parts.swift` `stationMenu`); "Go to Station" on both.
- **Mix "…"**: Save as Playlist… on Linux too.
- **The bar's and Full Player's "…"**: a song's menu with the station's
  lessons first, on both (`TrackMenu`, Linux's `songMenu`).
- **Primary menu**: Sign Out… in the iPad's ≡ (`AccountMenu.swift`,
  `WideShell.swift`); Linux has Private Listening already.
- **Sign Out… on the Mac**: in the Account menu after Add Account…, as
  Linux's primary menu, asking over the main window in Settings' words
  (`Commands.swift`, `Navigator.isConfirmingSignOut`, RootView).
- **Several picked songs**: Move to Top, Move to Bottom and Remove from
  Playlist or Queue for all of them, first in their menu, on a playlist of
  one's own and in Up Next, on the Mac and Linux (`PickedPlace`,
  `TrackRow.swift`; `QueueView.swift`; Linux's `trackList`, `UpNextRow`).
  Up Next's songs to come are picked with ⌘/Ctrl and Shift now. The iPad
  picks none: its SwiftUI hears no keys held.
- **The iPhone's mini player**: its song menu is the bar's, the station's
  lessons first (`MiniPlayer.swift`).
- **Recent searches**: Remove on Linux too (`Pages.swift`).
- **In-page empty states**: one line at the margin on Apple too, Linux's
  words (`EmptyLine`; Favorites, Downloaded, Playlists, a playlist, Genres,
  Songs, On Your Hemony, Lyrics).
- **The iPhone's album page**: the artist plain. **Played lately**: the artist
  under the album, the day at the row's end, on every client
  (`HomeView.swift`, `Pages.swift`).
- **Tokens**: Apple's wide type sizes and durations, the drawn art's
  colours on both, the welcome's field ground (`Tokens.Size`,
  `Tokens.Motion`, `Tokens.Art`, `Tokens.field`).
- **AccentColor**: checked against `Tokens.accent` (`dev/accent-check.sh`).
- **The iPhone's sign-in**: the compact Sign In stood at the left under a
  centred welcome (walk of 3d172e5); its buttons and words are centred
  under the fields now, as the iPad's and Linux's (`OnboardingView.swift`).

### Fixed on Linux (23 November 2026)

- **Menus from Up Next**: a song's menu ran past the window's right edge;
  a context menu now opens leftward from the click where it has no room
  rightward (`showMenu`, `Parts.swift`).
- **The narrow album page**: under 720 the head's words stand under the
  cover, as the iPhone's, so a long title wraps and Play, Shuffle, the
  heart, the filter and ⋮ all show (`heading`, `Pages.swift`).
- **Search's genres**: under the recent searches, as the Mac's: "Genres"
  with See All, the names two across over hairlines, Start Radio on the
  secondary button (`SearchPage`, `Pages.swift`).
- **The welcome's build-up**: the outer band, the inner, the core, then
  the sleeve and the record, the Mac's stages and timing, at rest where
  GNOME asks for no animations and for Add Account (`SignInPage.swift`).

### Still open

- **Up Next in the wide panel**: Linux's has Autoplay and Clear by its
  head; the Mac's and the iPad's have neither yet (`Panel.swift`,
  `QueueView.swift`).
- **Copy in empty states**: Apple's say "your music" where they said "Your
  Library", as Linux's; open to change.
