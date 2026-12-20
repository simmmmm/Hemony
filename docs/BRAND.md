# Hemony's brand

Hemony is named after Pieter and François Hemony, who cast the first
well-tuned carillon (Zutphen, 1644), an early jukebox that plays from a
pinned drum. The mark is a record cut through the middle. A station's sign
is the arch, the cabinet's window around the music.

The app was called Jukebox before. The bundle IDs, the Flatpak ID and the
data folders keep that name, so installs keep their data and store record.

Every screen follows [design/tells.md](design/tells.md); walk its
checklist before a screen ships. Earlier directions:
[comparison.png](brand/comparison.png), [board.png](brand/board.png).

## Rules

1. **The arch means a station:** in a station's art and before its name in
   Now Playing and the mini player. Nowhere else.
2. **Light means on air.** Only the playing station is lit
   (`StationArtwork`, by `RadioController.stationOnAir`). Every other arch,
   button, card and ground is flat.
3. **Flat grounds:** Paper by day, Night by night (`Theme.ground`). System
   lists keep the system's ground.
4. **Serif titles:** New York, regular, `Font.serif(_:)`, following Dynamic
   Type, for page titles, section headings and navigation bars
   (`Theme.styleNavigationBars`). Everything else is SF Pro; times and
   counts use `.monospacedDigit()`.
5. **Sentence-case headings** (`SectionHeader`, `ListHeading`). At most one
   small label a screen, "On air" (`Eyebrow`). No tracked uppercase.
6. **Facts, not slogans:** "Made at 06:00", "Played Thursday" (`RelativeDay`).
   The radio's reasons show only in the queue.
7. **Content on the ground,** parted by hairlines (`Hairline`). Artwork
   radius 6 pt (`Theme.Radius.artwork`). One filled accent button a screen,
   36 tall; its row neighbour is the same size on the accent at 12%
   (`.quietAction`, Linux's `quiet`). Other actions are an accent word or a
   plain SF Symbol. Raised cards use `Theme.raised` and
   `Theme.raisedLighter` (`#242120` night, `#F1EDE6` day).
8. **Left-aligned.** Shelves run off the right edge. Centre only the
   transport and a page's own header.
9. **One accent pair:** Copper by day, Glow by night. No other orange
   except the tubes on air and the icon.
10. **No jukebox props:** no tubes, chrome or grilles. Sleeve and record
    are drawn, not rendered.
11. **Native first:** Apple's tab bar, lists, sheets and SF Symbols. Wide
    windows (iPad, Mac) match Linux's 1:1 (`docs/ARCHITECTURE.md`).

## Grid

Distances and sizes are on a 4-point grid (`Theme.Space`), checked by
`dev/grid-check.sh`. Exempt: the 6 pt radius, font sizes, and drawings in
their own units. A line marked `grid-ok` says why.

## Colours

Values live in `Hemony/Components/Tokens.swift`; `Theme.swift`, Linux's
`Style.swift` and the `AccentColor` asset read them. Contrast is WCAG 2.

| Name | Hex | Use | Contrast |
|---|---|---|---|
| Copper | `#A84A17` | Light accent; outer band of a flat arch | 5.74:1 on white |
| Glow | `#FFB54D` | Dark accent and always-dark places; inner band | 10.86:1 on Cabinet |
| Ink | `#2A1505` | Text on Glow (`Theme.onAccent`) | 9.91:1 on Glow |
| Paper | `#F6F3EE` | Ground by day | |
| Night | `#121110` | Ground by night | |
| Land | `#131010`, `#211A17`, `#3F3127` | Now Playing's ground, grooves, grooves played | |
| Cabinet | `#1E0A07` | No-cover Now Playing, icon, launch screen, station room before its colour | white 19.06:1 |
| Bark | `#863B12` | Mark's outer ring on light grounds only | |
| Amber | `#D48032` | Mark and icon only | |
| Arch core | `#F7A136` / `#FFF1D6` | Flat arch core, day / night | |
| Outer tube | `#F07E36` | On air only | |
| Inner tube | `#FFB44C` | On air only | |

On Now Playing the accent comes from the cover
(`HemonyKit/…/Artwork/CoverAccent.swift`): its second colour (60° or more
of hue from the main one), else its only colour, else Glow. It is set at
Glow's lightness, never under Oklab 0.70, and eases over 0.5 s.

## The mark

Two nests of four half discs, flat sides out, forming an H whose bar is
the joined outer rings ([mark.svg](brand/mark.svg),
[mark-dark.svg](brand/mark-dark.svg),
[mark-template.svg](brand/mark-template.svg)).

- 32-unit box: 26 between flat sides, halves 26 tall, offset 1.15 above and
  below centre, overlap 2.3. Ring radii 14.15, 11.7, 9.2, 6.4; outer
  corners rounded 0.32.
- On dark: Copper, Amber, Glow, warm white (outside in).
- On light: Bark, Copper, Amber, Glow.
- Template: one colour. One cut at every size.
- Welcome warm-up: rings light from outside in, the record slides out.
  About 4 s; instant under Reduce Motion.

Geometry: `MarkCut` in `Components/ArtMeasures.swift`. Colours: `Tokens.Mark`.

## The arch

Two round-capped bands and a core, concentric about (16, 14) in a 32-unit
box: width 24, height 28, baseline 30, stroke 2.6, gaps 2.2
([arch.svg](brand/arch.svg), [arch-dark.svg](brand/arch-dark.svg),
[arch-template.svg](brand/arch-template.svg)).

- Flat: Copper outside, Glow inside, core amber by day, warm white by night.
- At 20 pt and below: stroke 3.2, gaps 1.9, core 5.6, width 26
  ([arch-small-template.svg](brand/arch-small-template.svg)).
- Still while playing.

Radio's glyph is the arch broadcasting: `RadioGlyph` on Apple,
`radio-place` in `Linux/App/Style.swift`. Geometry: `ArchCut` in
`Components/ArtMeasures.swift`.

## Icon and launch screen

[icon.png](brand/icon.png): the mark flat on Cabinet, edge to edge. No
glow. Default, dark (ground `#0E0605`) and tinted appearances, opaque RGB,
in `AppIcon.appiconset`. Linux's `Linux/data/io.github.simmmmm.Jukebox.svg`
and `ShellAppMark` match. The launch screen is Cabinet (`LaunchBackground`).

## Station artwork

[stations.png](brand/stations.png), from `StationArtCut`.

- Window: one cover, or four panes for an artist, genre, decade or playlist.
- Room: the first cover's hue, saturation 0.5, brightness 0.14
  (`ImagePipeline.averageColor`).
- Your Station, Discovery and Loved show the core instead.
- The name is real text beside the art.
- Under 60 pt: heavier bands, one cover.

## Title sleeve

An album without a cover gets a typographic sleeve: serif title, artist
under it from 96 pt, one of five flat prints by album id, every ink 4.5:1
or more. Rule: `Artwork/TitleSleeve.swift`. Drawn by `TitleSleeveFace` and
Linux's `Draw.titleSleeve`.

## Now Playing

The cover is a printed sleeve with a record half out; the label turns once
in 10 s. Ground D2 is the album side as land, one band per song. Ground D1,
two flat fields from the cover, replaces it under Reduce Motion, Low Power
Mode, or Settings › Playback › Spin the Record off. One timeline runs at
most 20 fps (30 when the land turns) and pauses off screen. Code:
`NowPlaying/SleeveRecord.swift`, `NowPlaying/NowPlayingGround.swift`,
`NowPlaying/TurntableMeasures.swift`, `Artwork/CoverWall.swift`.

## On Linux

GTK 4 and libadwaita (`Linux/App/Style.swift`), drawings in cairo
(`Linux/App/Drawings.swift`). Serif fallbacks: Source Serif 4, Source
Serif Pro, Noto Serif, DejaVu Serif. Not yet there: the warm-up and the
land.

## Open

- A custom SF Symbol for Radio's glyph needs the SF Symbols app.
- A layered `.icon` for iOS 26 needs Icon Composer.
