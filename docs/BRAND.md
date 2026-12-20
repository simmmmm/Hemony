# Hemony's brand

Named after the Hemony brothers, who cast the first well-tuned carillon (Zutphen, 1644). The mark is a record cut through the middle; a station's sign is the arch.

Bundle IDs, the Flatpak ID and data folders keep the old name Jukebox, so installs keep their data.

Screen rules: [design/tells.md](design/tells.md). Tokens: [design/SYSTEM.md](design/SYSTEM.md). Earlier directions: [comparison.png](brand/comparison.png), [board.png](brand/board.png).

## Rules

- The arch means a station: its art, and before its name in Now Playing and the mini player.
- One accent pair: Copper by day, Glow by night. No other orange except the tubes on air and the icon.
- No jukebox props (tubes, chrome, grilles).
- Distances on a 4-point grid (`Theme.Space`, `dev/grid-check.sh`). `grid-ok` marks an exception.

## Colours

Values in `Hemony/Components/Tokens.swift`.

| Name | Hex | Use |
|---|---|---|
| Copper | `#A84A17` | Day accent, outer arch band (5.74:1 on white) |
| Glow | `#FFB54D` | Night accent, inner band (10.86:1 on Cabinet) |
| Ink | `#2A1505` | Text on Glow |
| Paper / Night | `#F6F3EE` / `#121110` | Grounds |
| Land | `#131010`, `#211A17`, `#3F3127` | Now Playing ground, grooves, grooves played |
| Cabinet | `#1E0A07` | No-cover Now Playing, icon, launch screen |
| Bark | `#863B12` | Mark's outer ring, light grounds |
| Amber | `#D48032` | Mark and icon |
| Arch core | `#F7A136` / `#FFF1D6` | Day / night |
| Tubes | `#F07E36`, `#FFB44C` | On air only |

Now Playing's accent comes from the cover (`CoverAccent.swift`) at Glow's lightness, never under Oklab 0.70.

## The mark

Four half discs nested twice, forming an H ([mark.svg](brand/mark.svg), [mark-dark.svg](brand/mark-dark.svg)). Geometry `MarkCut` (`ArtMeasures.swift`), colours `Tokens.Mark`. Outside in: Copper, Amber, Glow, warm white on dark; Bark, Copper, Amber, Glow on light.

## The arch

Two round-capped bands and a core ([arch.svg](brand/arch.svg)); heavier at 20 pt and below. Geometry `ArchCut`. Radio's glyph: `RadioGlyph`, Linux `radio-place`.

## Icon and stations

Icon: the mark flat on Cabinet, edge to edge, no glow (`AppIcon.appiconset`, `Linux/data/io.github.simmmmm.Jukebox.svg`). Station art (`StationArtCut`): one cover or four panes in the first cover's hue. A coverless album gets a title sleeve (`Artwork/TitleSleeve.swift`).

## Now Playing

A printed sleeve with the record half out; the label turns once in 10 s. Ground D2 is the album side as land; D1, two flat fields from the cover, replaces it under Reduce Motion, Low Power Mode or Spin the Record off. At most 20 fps (30 while the land turns), paused off screen.

## On Linux

GTK 4 and libadwaita (`Linux/App/Style.swift`), drawings in cairo (`Drawings.swift`). Serif fallbacks: Source Serif 4, Source Serif Pro, Noto Serif, DejaVu Serif. Missing: the warm-up and the land.
