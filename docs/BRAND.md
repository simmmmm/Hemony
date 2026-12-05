# Hemony's brand: the cut disc and the Arch

The mark is a record cut through the middle, its halves turned back to
back. A station's sign is the cabinet's arch: two bands around a window,
and in the window the one thing that changes, the music.

## The name

Hemony is named after Pieter and François Hemony, the bell founders who
cast the first well-tuned carillon, for Zutphen in 1644. A carillon plays
its tunes by itself from a pinned drum, which makes it an early jukebox.

Until December 2026 the app was called Jukebox. On the App Store that name,
with "Music player" beside it, was found mostly by people looking for a
music player who have no server of their own: nearly all impressions came
from search, under 1% of them led to a download, and few who downloaded
signed in. The store's name line is to say which servers the app is for
(`docs/RELEASE.md`).

The identifiers kept the old name, so installed copies go on updating: the
bundle and Flatpak ids, the repository, the `Jukebox/` and `JukeboxKit/`
folders, and the name the app gives a server (`Client="Jukebox"`).

## Where it came from

Hemony first wore Numa's look, eclipse and all, with little branding of
its own. Of four directions, Arch, Tonearm, Selector and Dial
([comparison.png](brand/comparison.png)), the Arch was chosen. What was built is the judge's synthesis, "Arch, sharpened". It takes:

- from Arch: the mark, icon, colours, station art and motion
  ([board.png](brand/board.png) is the board, drawn before the cut disc
  became the mark;
  where the app differs, this file says so);
- from Tonearm: Copper as the light-mode accent, the heavy cut of the mark,
  and the station's name in the art only from 200 pt (later dropped);
- from Dial: the Familiar ⟷ Adventurous dial, its words in the accent,
  under the station on the air;
- from Selector: "lit means endless", every station glowing at once (later
  replaced).

## What it reaches for: sketch D

The same day the Arch still looked too much like Apple Music, with little
taste of its own. Sketch D answered: light means on air, every other arch
flat, the name out of the art, Numa's small grey spaced labels out of the
screens. It was taken as the base, to refine later, with the battery cost
to watch.

Its rules, said as what to reach for, are [design/tells.md](design/tells.md), the
reference for every screen: walk its checklist before a screen ships, and a
screen that differs says why. Hemony stays Numa's sibling in restraint
and care (Apple's controls, one filled button a screen); its shapes and
labels are its own.

## The rules

1. **The arch means a station:** a station's art, and the arch before a
   station's name in Now Playing and the mini player. Nothing else. The
   app's own mark is the cut disc (see The mark).
2. **Light means on air.** Only the station playing is lit: tubes in their
   oranges, one soft glow on its room (`StationArtwork`, by
   `RadioController.stationOnAir`). Every other arch is
   flat: Copper outside, Glow inside, flat core, with no blur or bloom.
   Buttons, cards and grounds are unlit. Home's mixes, which end, are square collages; albums and
   playlists square and uncropped.
3. **Flat grounds,** one colour with no vignette or gradient: Paper by
   day, Night by night (`Theme.ground`); under
   Now Playing the record's own; the system's where it draws a list
   (Settings, the library's long lists).
4. **Titles in a serif, as on sleeves:** New York at regular weight,
   `Font.serif(_:)` (`.system(style, design: .serif, weight: .regular)`, so
   it follows Dynamic Type). For page titles, section headings, and
   navigation-bar titles large and inline (`Theme.styleNavigationBars`, at
   launch: `UIFontDescriptor.withDesign(.serif)` scaled by
   `UIFontMetrics`). Home's large title names the part of the day
   ("Tonight", `RelativeDay.partOfDay`). All else SF Pro; times and counts
   in tabular figures (`.monospacedDigit()`).
5. **Sentence-case headings:** "Mixes", "Played lately", "Stations"
   (`SectionHeader`, `ListHeading`). One small label a screen at most, "On
   air" (`Eyebrow`, in the accent). Never tracked uppercase.
6. **Facts:** "Made at 06:00", "Played Thursday", "Not played yet", a mix's
   artists (`RelativeDay`). Each line says something new ("Endless music
   from everything you love" and "Plays on for as long as you listen"
   went). The radio's reasons show only in the queue. The dial shows its
   two ends, Familiar and Adventurous, and nothing else.
7. **On the ground:** content on the page, parted by hairlines and space
   (`Hairline`). One radius, 6 pt, for artwork (`Theme.Radius.artwork`);
   system controls keep their shapes. One filled button a screen: a plain
   accent rectangle, 6 pt corners, unlit, 36 tall. The action beside it in
   a page's row (Shuffle, New Picks, Stop, Continue) is its twin, the same
   size on the accent at 12% (`.quietAction`, Linux's `quiet`), so the
   buttons match on the artist page and elsewhere (18 November 2026). Start Radio is in the page's "…". Other actions are a
   word in the accent or a plain SF Symbol, never an icon-and-label pill.
   Home's Your Station and the music to go on with each stand on the
   raised ground (`Theme.raised`), flat, corners 18 at 12 in, a light frame
   (18 November 2026). On every wide page they share a row (scrolling where
   the page is narrower, 21 November 2026), each 400
   wide and as tall as the other, the music to go on with first, in Your
   Station's form (its cover with the record behind it), a step lighter
   (`Theme.raisedLighter`: `#242120` by night, `#F1EDE6` by day; 18 November
   2026). On the iPhone,
   one above the other.
8. **Editorial, left-aligned:** titles, rows and Now Playing's words at the
   margin; shelves run off the right edge so the next tile peeks in. Centre
   only where Apple does: the transport, a page's own header.
9. **One accent pair:** Copper by day, Glow by night, one hue in two
   exposures. Nothing else is orange; the tubes' oranges are for the
   station on the air and the app icon. While a song plays the whole app
   takes its cover's accent, Copper and Glow again when nothing plays: a
   preview since 24 November 2026, not yet decided (design/SYSTEM.md).
10. **The arch is the whole cabinet:** no bubble tubes, chrome, grilles or
    selector buttons, no Wurlitzer. The sleeve and record are drawn, not
    rendered.
11. **Native first:** Apple's tab bar on the iPhone, lists, sheets, the
    system Slider tinted with the accent, SF Symbols for every glyph but
    the mark. A wide window, the iPad's and the Mac's, is Linux's window,
    1:1 (`docs/ARCHITECTURE.md`).

## The 4-point grid

Every distance and size is on a 4-point grid, on both platforms: 4, 8, 12,
16, 24, 32 and multiples (`Theme.Space`). `dev/grid-check.sh` checks it.
The one radius, 6, is the brand's own and not a distance. What is drawn in
its own units (the mark, a station's art, the sleeve and record, Now
Playing's ground) and font sizes are outside the grid; a line marked
`grid-ok` says why (a hairline is a pixel; the system's grabber is 36 by 5).

## Colours

The values live in `Jukebox/Components/Tokens.swift`, one source for
every client (`docs/design/SYSTEM.md`); `Theme.swift` and Linux's
`Style.swift` read them. The asset catalog's `AccentColor` repeats the
accent pair. Contrast is WCAG 2's.

| Name | Hex | Use | Contrast |
|---|---|---|---|
| Copper | `#A84A17` | Light-mode accent: tint, selection, the filled button, text buttons; outer band of a flat arch | 5.74:1 on white, 5.15:1 on `#F2F2F7`; white on it 5.74:1 |
| Glow | `#FFB54D` | Dark-mode accent, and where Hemony is always dark (Now Playing, the art); inner band of a flat arch | 11.97:1 on black, 9.70:1 on `#1C1C1E`, 10.86:1 on Cabinet |
| Ink | `#2A1505` | Words and glyphs on Glow (`Theme.onAccent`, dark) | 9.91:1 on Glow |
| Paper | `#F6F3EE` | Main screens' ground by day | |
| Night | `#121110` | Main screens' ground by night | |
| Land | `#131010`, `#211A17`, `#3F3127` | D2's ground, grooves, grooves played | white on grooves played 12.50:1 |
| Cabinet | `#1E0A07` | Now Playing without a cover; the app icon; the welcome mark's tile; a station's room until its colour is known; the launch screen | white on it 19.06:1 |
| Bark | `#863B12` | The mark's outermost ring on a light ground: Copper at 80 %. The mark only | |
| Amber | `#D48032` | A ring of the mark: halfway between Copper and Glow. The mark and the icon only | |
| Arch core | `#F7A136` / `#FFF1D6` | The flat arch's core, day / night; decoration only (amber on white 2.08:1) | |
| Outer tube | `#F07E36` | On air only: outer tube and its glow | |
| Inner tube | `#FFB44C` | On air only: inner tube and its glow | |

Now Playing and a station's room are always dark, so the art reads the
same in either appearance. The icon's other oranges (tube feet, hot lines,
core light, room glow) are the icon's alone.

## Now Playing's accent: the cover's

The accent comes from the album cover, or a complementary colour where that
reads better (8 November 2026). On Now Playing, what is Glow elsewhere (progress, the station's name and
mark, a thumb or heart given, the dial, Up Next's toggles) takes a colour
of the cover: `JukeboxKit/…/Artwork/CoverAccent.swift`, steps in its
comment.

- **Its second colour,** 60° of hue or more from the main one (the orange
  sun on a purple sky, the teal corner of a pink haze): it stands out from
  the art and belongs to it. Tried against both: the main colour melts
  into the record; the true complement brings a colour the cover lacks
  (acid lime under a sunset, cyan under red stripes).
- One colour: that one. None (black and white, grey): Glow.
- The hue the eye picks out (a hue histogram, vivid parts weighed most),
  not the average, which turns red stripes on cream beige.
- At Glow's lightness, so it weighs on Cabinet what Glow does and only the
  hue changes. A little darker where a hue
  has no room (red), never under Oklab 0.70: 6.7:1 or more on Cabinet and
  on D2's land, 4.7:1 over the grooves played. D1's floor darkens until
  the accent is 4.5:1 or more on it.
- Eased over 0.5 s on a song change; at once when Now Playing opens.

Elsewhere Copper and Glow stay.

## The mark

A record cut through the middle, its halves turned back to back and
slipped past each other. Each half is a nest of four half discs, flat
side out. The two flat sides stand as an H's uprights, and the halves run
into each other by one band, so their outermost rings join into its bar.
It is built the way the sleeves are: flat shapes cut from flat shapes.
[mark.svg](brand/mark.svg), [mark-dark.svg](brand/mark-dark.svg),
[mark-template.svg](brand/mark-template.svg).

- **In its 32-unit box:** 26 from flat side to flat side, each half 26
  tall; the left half sits 1.15 above the middle line and the right half
  1.15 below. The halves overlap by 2.3 in the middle, so the ring radii
  are 14.15, 11.7, 9.2 and 6.4 and only the outermost rings meet. The two
  outer rings' corners are rounded by 0.32. Drawn ring by ring across both
  halves, so the joined rings are one shape.
- **Flat, on a dark ground** (the icon, the sleeve, the night): Copper,
  Amber, Glow and a warm white core, outermost first. Bark is lost against
  the dark, and four close browns ran together on the Home Screen.
- **Flat, on a light ground:** Bark, Copper, Amber and Glow, where a warm
  white core would be lost against the paper.
- **Template:** one colour, so the rings read as two half discs.
- **Heavy cut, 20 pt and below:** two rings, Copper and Glow on either
  ground, the inner one half the radius, joined the same way ([mark-small.svg](brand/mark-small.svg),
  [mark-small-template.svg](brand/mark-small-template.svg)).
- **Warm-up:** the welcome opens close on the mark on its sleeve; its
  rings come on from the outside in, the outermost, the two between, then
  the core. Then the picture draws back to the whole sleeve and the
  record slides out. About 4 s; the record stays still, as the welcome
  plays nothing. At once under Reduce Motion.

`MarkCut` in `Components/ArtMeasures.swift` is the geometry's one source
and `Tokens.Mark` the colours', for both platforms; the SVGs above have
the same numbers.

## The Arch, a station's sign

Two round-capped bands and a core, concentric about (16, 14) in a 32-unit
box: width 24, height 28, baseline 30, stroke 2.6, gaps 2.2.
[arch.svg](brand/arch.svg), [arch-dark.svg](brand/arch-dark.svg),
[arch-template.svg](brand/arch-template.svg). It was the app's mark until
5 December 2026 and stays where a station is meant.

- **Flat:** Copper outside, Glow inside, core amber by day, warm white by
  night. Never on air, so never lit.
- **Template:** all in the foreground colour; in the accent before a
  station's name (Now Playing, the mini player).
- **Heavy cut, 20 pt and below:** stroke 3.2, gaps 1.9, core 5.6 wide,
  width 26, so the parts stay three at 16 and 11 pt
  ([arch-small-template.svg](brand/arch-small-template.svg)).
- **Still while playing.** It once breathed; sketch D stilled it. Endless
  motion is a glow by other means, and beside the record it would run the
  screen at 60 fps where the record needs 30.

**Radio's glyph** is the arch broadcasting: two bands and a round core.
It marks the Radio place: the tab, the sidebar row and the Radio settings
page, on every client. Apple: the `RadioGlyph` asset, a template vector at
20 pt in the regular weight. Linux: the `radio-place` glyph in
`Linux/App/Style.swift`. The arch's template cut stays for a station's
name.

`ArchCut` in `Components/ArtMeasures.swift` is the arch's one source, for
both platforms; the SVGs above have the same numbers.

## The app icon

[icon.png](brand/icon.png). The mark flat on Cabinet from edge to edge:
its flat sides are the icon's left and right edges, and the slipped halves
run off the top and the bottom, where the icon's shape crops them. Its
colours are the dark ground's. No
halo, no lit room: light means on air. On the welcome's sleeve the mark
stays whole, at 0.60 of the sleeve.

- Three appearances, single-size: default, dark (ground `#0E0605`),
  tinted (a grey ramp on black for the system to tint). All opaque RGB, as
  App Store Connect wants.
- The Mac's sizes are the same picture in the Mac's inset rounded square;
  at 16 and 32 pixels they use the heavy cut.
- Linux's icon (`Linux/data/io.github.simmmmm.Jukebox.svg`) and the About
  tile in Settings (`ShellAppMark`) draw the same.
- The PNGs in `AppIcon.appiconset` are the icon's source.

## Station artwork

[stations.png](brand/stations.png), drawn with the app's numbers
(`StationArtCut` in `Components/ArtMeasures.swift`, shared with Linux).

- **Window:** the arch, filled with the music. One cover for a song's or
  album's station; four as two-by-two panes for an artist, genre, decade
  or playlist when there are four, else one.
- **Room:** the first cover's colour, flat: its hue, saturation held to
  0.5, brightness 0.14. `ImagePipeline` takes the average once per cover
  (8 × 8 pixels) and keeps it; until then, Cabinet.
- **Bands:** flat Copper outside, Glow inside; on air only, the tubes'
  oranges with one soft glow on the room.
- **Your Station, Discovery, Loved** have no one seed: the window holds the
  core, flat (warm white, paler, rosier), lit top to foot while on air.
- **Name:** real text under or beside the art, at the reader's text size.
  A station's page sets its title in the serif right under the art.
- **Under 60 pt** (rows, the mini player): heavier bands, one cover; four
  would be specks.

## Without a cover: the title sleeve

An album the server has no cover for is a printed, typographic sleeve,
the title large and the artist under it, always fitting, on every client
and at every size (19 November 2026):

- One of five prints by the album's id, flat and the same by day and by
  night: Glow on Cabinet, Paper on Land and on its grooves played, Copper
  on the raised paper, Ink on a card. Every ink 4.5:1 or more.
- The title in the serif, at the margin, inside 8% of the side: the
  largest of five steps (17% of the inner side down to 10.5%) at which it
  wraps on its words into four lines; else broken inside a word, then cut
  short. Never filling the sleeve (19 November 2026). The artist under it in the sans, one
  line, from 96 pt.
- Under 56 pt (rows, the bar): the title alone, or its first letter at half
  the inner side (always at 48 pt and less).
- Only once the server has said it has no cover: a cover on its way shows
  the quiet square, not a sleeve.

The rule: JukeboxKit's `Artwork/TitleSleeve.swift` (`TitleSleeveTests`).
Drawn by `TitleSleeveFace` (`ArtworkView.swift`) and Linux's
`Draw.titleSleeve`, each measuring with its own serif, so a line may break
a word earlier on one than the other.

## Now Playing: the sleeve and the side as land

The way here, from 8 November 2026. First a record turning with the album
art on it, in perspective, lit from above: sketch C rendered it; sketch D
drew it as a picture disc on a deck tipped back. Then the sleeve went behind
the deck and the arm on the song's place on its album. On TestFlight the
deck still read as a loose object on the page, not part of it.

Sketch E made the sleeve the thing itself and the ground the record's world.
Of its variants, D2 is the normal ground and D1 the one for Reduce Motion and
saving battery; F1 went too far.

The deck, plinth and arm went. Code: `NowPlaying/SleeveRecord.swift`
(sleeve, record), `NowPlaying/NowPlayingGround.swift` (ground, the one
timeline), `NowPlaying/TurntableMeasures.swift` (arithmetic, Foundation
only, built on Linux too), JukeboxKit's `Artwork/CoverWall.swift`
(D1's colours, `CoverWallTests`).

### The sleeve

- The cover as printed card, square, 6 pt radius.
- A thickness at its foot and a hair of its open edge, in its average
  colour with 45% black (a cream sleeve gets a light edge).
- Grain: fixed noise, white or black, up to 15%. Ring wear: white at 4%,
  softened.
- A little light on its top edge, its open edge a little in shade.
- Four soft shadows from above, each cast alone: black at full strength on
  the land; on a wall, the wall's dark (its hue, saturation 0.55,
  brightness 0.10), softer, as on coloured paper.
- Upright, at the margin, as large as leaves a third of its width for the
  record: 284 pt on an iPhone 17 Pro, 94 pt of record. iPad sideways: the
  whole record shows, both centred in their column (`SleeveLayout`). In
  the middle of the room, the page gives it.

### The record

- Black vinyl half out of the open edge, 0.955 of the sleeve, centre 8 pt
  beyond the edge.
- Grooves white at 4.5%, every third 7.5%.
- Bands for the songs of the playing song's disc, each as wide as it is
  long, smooth darker vinyl with a light edge between (`TurntableSide`).
  No album or a one-song disc: no bands.
- The run-out. The label in the cover's colour (average's hue, saturation
  0.45, brightness 0.3): album title in the serif above the hole, artist
  below, small, paper white; "Disc 2" when there are discs.
- Two faint sheen wedges on the grooves that hold still.
- The label turns once in 10 s, slowly on purpose, coasting to a stop in 0.8 s on pause.

### D2, the side as land

Normal Now Playing: the ground is the album's side, a record far larger
than the screen (`LandGeometry`).

| Screen | Grooves from centre | Centre | Groove every |
|---|---|---|---|
| iPhone 17 Pro | 1440 to 420 pt | below the screen, 300 from the left | 5.2 pt |
| iPad sideways | 1900 to 700 pt | 820 from the left | 5.6 pt |
| Others | scaled by diagonal | | |

- `#211A17` grooves on `#131010`, every fifth a little wider, crossing the
  page as gentle arcs: a horizon.
- One band per song, as wide as it is long; 26 pt of smooth land with a
  faint light edge between.
- The playing band starts 28 pt above the title, under the sleeve. Grooves
  played are `#3F3127`, a groove at a time.
- Song change: the land moves one band in 0.6 s, eased, so the new band
  starts where the old did. A new album's land fades in over 0.4 s; the
  old one stays where it was until it has.
- No album, or alone on its disc: one band, the whole side.
- The room in a wide window (the Mac, the iPad, Linux) has the same land
  under its sleeve, on Night, turning the same. When nothing may move it is
  flat Night, with no wall.

### D1, the wall

When nothing may move: Reduce Motion, Low Power Mode, or Settings ›
Playback › Spin the Record off. Two flat fields (`CoverWall`):

- **Wall,** top of screen to the sleeve's foot (iPad sideways: across the
  sleeve's side to the controls' column). The cover's colour that stands
  out from the sleeve (a dark cover's light, a light cover's ink), Oklab
  lightness 0.36 to 0.88, chroma at most 0.12.
- **Floor,** under title and controls: the cover's dark, darkened until the
  accent is 4.5:1 or more and white 7:1 or more.
- A light wall gets Ink at the top (grabber, Close, More) and a dark status
  bar; the presentation turns light, its words stay white. iPad sideways,
  where the status bar spans both, the wall darkens until white reads at
  4.5:1.
- Nothing turns, label included. Under lyrics and queue: all floor. No
  cover, or colours not yet known: Cabinet.
- Sketch E's covers, built (drawn): Quiet Rooms `#B7B38E` over `#2E2F1F`
  (`#C2BD97` over `#2F3020`); Night Machines `#A7614A` over `#372018`
  (`#A15841` over `#331B13`).

Left out of sketch E: a 5% wedge of light from the land's centre, a
full-screen gradient for a change the eye misses on a phone.

### The battery

What keeps the battery cost down:

- **Land:** one bitmap per album side and screen, drawn off the main
  thread, never per frame. At most 0.75 px a point and 2900 px a side:
  iPhone 17 Pro 2161 px, 18 MB; iPad at most 32 MB. Dropped in D1.
  Grooves are 1.5 pt, dark on dark: at 0.71 px a point shown at 3 they read
  as drawn at 3, a little softer. Radio plays a new album nearly every
  song; each is drawn once.
- **Grooves played:** the same bitmap in the lighter tone, clipped to a
  ring that changes only at the next groove: on Velvet Songs' fifth song
  (262 s, 24 grooves) once in 10.5 s. Only the small view reading the
  song's clock is evaluated, twice a second, mostly changing nothing.
- **One timeline:** at most 20 fps while only the label turns (1.8° a
  frame), 30 when the land turns too; only while the sleeve is on screen,
  music plays, the app is active and the page is D2. Otherwise paused, at
  no cost.
- **The land turns** with the label, a turn in 10 s, as a record not
  quite round (sketch H): the bitmap is shown 1.5% wider and 1.5% less
  tall, then turned about a pin 6 pt off its centre, on the same timeline,
  so its grooves sway. `RecordMotion` holds the numbers; each album takes
  a half to all of them (`RecordWarp`).
- **Record:** drawn once into one layer (`drawingGroup`); only rotation
  changes, with its values fixed before the timeline. Sleeve, grain,
  shadows, record shadow and sheen: drawn once.
- The mark by the station's name is still (see the mark).

Sleeve, record and ground are hidden from VoiceOver; every control around
them is Apple's.

## The launch screen

Cabinet by day and by night (`LaunchBackground`), the icon's own ground,
so the opening icon grows into its room. The step from Cabinet to Home
falls when the app arrives, when the screen changes anyway. While the
session restores, the app keeps the launch ground: one step, not two.

## On Linux

The same brand on GNOME, in GTK 4 and libadwaita's own controls
(`Linux/App/Style.swift`), and the same drawings, in cairo
(`Linux/App/Drawings.swift`, from `ArtMeasures.swift`):

- Copper by day, Glow by night, white and Ink on them, as libadwaita's
  accent; Paper and Night as the grounds.
- Titles in a serif, regular: New York, else Source Serif 4, Source Serif
  Pro, Noto Serif, DejaVu Serif. Times in tabular figures.
- One radius, 6 pt, for artwork; rows and tiles on the ground.
- A station's art as the iPhone draws it (`StationArt`): one cover or four
  panes, the room in the first cover's colour, the three cores, the small
  cut under 60 pt. Lit only on air, by `RadioController.stationOnAir`.
- Mixes, and playlists without an image, as collages of four.
- The mark on its tile on the sign-in page, still (no warm-up yet).
- Now Playing: the sleeve with its record half out, still. No land yet.

## Where it lives

| Piece | Code |
|---|---|
| Colours, grounds, type, radius, headings, buttons, hairlines | `Tokens.swift` (the values), `Theme.swift` (`Theme.Arch`, `Theme.accent`, `Theme.onAccent`, `Theme.ground`, `Font.serif`, `SectionHeader`, `ListHeading`, `Eyebrow`, `Hairline`, `.prominent`, `.secondary`), `Assets.xcassets/AccentColor` |
| Facts in words | `Components/RelativeDay.swift`; a station's kind, `StationText` in `Home/HomeParts.swift`; last played, `HomeShelves.stationDates` |
| The mark | `Components/AppMark.swift` (`AppMark`, `AppMarkFace`, its shape `MarkHalf`); its numbers, `MarkCut`, in `Components/ArtMeasures.swift`; its colours, `Tokens.Mark` |
| The arch | `Components/ArchMark.swift` (`ArchMark`, `ArchMarkFace`); its shapes `ArchLine`, `ArchCore`, `ArchWindow` in `Components/ArchShapes.swift`, the widget's too; its numbers, `ArchCut`, in `Components/ArtMeasures.swift` |
| Station artwork | `Components/StationArtwork.swift`; cover colour in `ArtworkView.swift` (`ImagePipeline.averageColor`) |
| Home: "Tonight", Your Station, Mixes, Played lately | `Home/HomeView.swift` (`HomeStationHero`, also on Radio while nothing plays) |
| Radio: on air, Stations, the dial | `Radio/RadioView.swift`; `Radio/RadioOnAirCard.swift` (`RadioOnAirCard`, `RadioThumbs`, `RadioDial`, also on a station's page and Now Playing) |
| Now Playing | `NowPlaying/SleeveRecord.swift`, `NowPlaying/NowPlayingGround.swift`, `NowPlaying/TurntableMeasures.swift`, `NowPlaying/NowPlayingView.swift`; JukeboxKit's `Artwork/CoverWall.swift` |
| Mini player's station (11 pt, template, Glow) | `NowPlaying/MiniPlayer.swift` |
| Welcome's sleeve and its mark coming on (`WelcomeSleeve`), About's mark | `Settings/ShellAppMark.swift`, `Settings/OnboardingView.swift`, `Settings/SettingsView.swift` |
| Mixes: square, artists under them | `Components/Tiles.swift` (`MixCard`) |
| Launch screen | `Assets.xcassets/LaunchBackground`, `RootView`'s launching phase |
| Icon | `Assets.xcassets/AppIcon.appiconset` |
| The brand's pictures | `docs/brand/`: the mark's and the arch's SVGs, the board and the four directions (both from before the cut disc), the stations |

## Next

- Refine sketch D on CI's screenshots and
  Linux's (`dev/linux-screens.sh`), by `design/tells.md`.
- Radio's glyph is a template image at one weight. A custom SF Symbol
  (a `.symbolset` that follows the text's weight) needs Apple's SF Symbols
  app.
- Icon Composer's layered `.icon` (Liquid Glass depth, iOS 26) needs Icon
  Composer on a Mac. The flat icons serve iOS 18-style appearances and
  what iOS 26 shows from them.
