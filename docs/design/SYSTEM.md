# Hemony's design system

iPhone follows Apple's HIG, Linux GNOME's; iPad and Mac copy Linux's window. Look: `docs/BRAND.md`, `tells.md`. A component changes on every client in the same round.

## Tokens

Source: `Hemony/Components/Tokens.swift`, read on every client. `dev/accent-check.sh` keeps `AccentColor` equal.

| Colour | Day | Night | For |
|---|---|---|---|
| `accent` | `#A84A17` | `#FFB54D` | Chosen, playing, filled button, words that act |
| `onAccent` | `#FFFFFF` | `#2A1505` | Words on the accent |
| `quietInk` | `#953F12` | `#FFB54D` | Quiet twin's word, on accent at 8 % |
| `ground` | `#F6F3EE` | `#121110` | Main screens |
| `raised` | `#ECE7DF` | `#1B1918` | Sidebar, panel, bar, Home's cards |
| `raisedLighter` | `#F1EDE6` | `#242120` | Home's music to go on with |
| `lifted` | `#FBF9F5` | `#242120` | Menus, popovers, dialogs |
| `notice` | `#F6E6D1` | `#2E2517` | Soft warning |
| facts | system secondary | text at 60 % | `.secondary`, Linux `.fact` |

Art only (`Tokens.Arch`, `Tokens.Art`): Cabinet, arch core, tubes, record and sleeve colours.

| Type | Wide (pt = px) | iPhone |
|---|---|---|
| `pageTitle` | 40 / 48 | `.largeTitle` serif |
| `heroTitle` | 32 / 40 | `.title` serif |
| `sectionTitle` | 24 / 32 | `.title2` serif |
| `panelHead` | 20 / 28 | `.title3` serif |
| `body15` | 15 / 20 | `.body` |
| `fact13` | 13 / 16 | `.footnote` |

- Space (`Tokens.Space`): 4, 8, 12, 16, 24, 32. iPhone margin 20, wide `DesktopMeasures`.
- Rows (`Tokens.Row`): iPhone 52, 60 two-line. Wide 48 numbered, 64 with cover, 72 with the radio's reason.
- Radius: 6 for artwork and the button pair; tile hover 14, Home's cards 18.
- Motion (`Tokens.Motion`): 0.15 to 0.5 s.

## Components

### Buttons

One filled button a screen: 36 tall, min 96 wide, 15 bold. Its twin beside it, same size, `quietInk` (Shuffle, New Picks, Stop). Then head squares, 36, gaps 8: version filter, download, heart, "…". `.buttonStyle(.action)`, `.quietAction`, `.quietSquare()` / `playButton`, `quietButton`, `button.square`.

### Rows

On the ground with hairlines; the playing song in the accent. Hover 7 %, picked 10 %. `TrackRow` / `trackList`.

### Version filter

Kinds from the title's end (`TrackVersion`). Play and Shuffle use the kinds on; download and Start Radio use all.

### Cards

`raised`, 18 corners, 12 padding, one level. Wide Home: side by side, 400 wide. `homeCard` / `.home-card`.

### Menus

Song menus, in order:

1. List actions (Move Up/Down, Remove; Don't Play X Here, Dislike on a station).
2. Play Next, Add to Queue.
3. Add to Playlist…, heart, Rating, Start Radio.
4. Go to Album, Go to Artist, Credits.
5. Copy Link, Share, Don't Count Plays.
6. What cannot be undone, alone, last.

Other menus keep this order; tiles start with Play. `TrackMenu` / `trackMenu`.

### Empty states

A whole window: status page, centred, one action. An empty page: one plain line at the margin, same words everywhere. `EmptyLine` / `emptyLine`.

### Player bar

Wide: 88 tall, Play 40, other buttons 32, song text in a 232 column. iPhone: block 58 tall, the cover's colour darkened until Glow is 4.5:1 on it, 44 pt turning record, 2 pt progress line.

### Welcome

Keeps Copper and Glow (`holdsBrand`). Better Radio asks once; nothing is sent before an answer.

## Settings

Same pages, rows, words and order everywhere; strings in `SettingsView.swift` and `Preferences.swift`.

- Section actions: one trailing row of push buttons on the Mac (`SettingsActions`), a row each on iPhone and iPad, buttons under the group on Linux.
- Account card, in order: server mark in a round 32 label, grey when off; name in the serif; kind, version, user, address; a switch. The last one on stays on. A server that does not answer flips the switch back with the reason.
- Sign Out asks first and names server and user. Other accounts sign out from their card's context menu.

## Where the HIGs differ

- Title Case for controls and menu items; sentence case elsewhere.
- Apple: "Play Last", "Favorite", "…"; GNOME: "Add to Queue", "Add to Favorites", "⋮".
- Menu icons on Apple only. Menu checks on GNOME only in submenus; elsewhere words (Count Plays Again).
- Wide window: Linux's layout on iPad and Mac; native only in the menu bar, toolbar search and traffic lights.

## Parity checklist

Before any screen ships, on every client:

- On every client, each in its own form?
- Colours from tokens, no hex outside `Tokens.swift` and art?
- One filled button beside its quiet twin?
- Menus in the song menu's order?
- Same empty-state words everywhere?
- Seen in `dev/linux-screens.sh` and CI's screenshots, day and night?
