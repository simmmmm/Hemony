# Hemony for Linux

A GTK 4 and libadwaita app that shares its Swift codebase with the Apple
apps. It follows GNOME's HIG and runs on any desktop (KDE, Xfce, Hyprland)
without GNOME components.

## Shared code

| | iPhone, iPad, Mac | Linux |
|---|---|---|
| Servers, library, radio, mixes, lyrics | `HemonyKit/` | same |
| Stores (`LibraryStore`, `RadioController`, `AppSettings` and others) | `Hemony/` | same files, listed in `Package.swift`'s `shared` |
| Screens | SwiftUI (`Hemony/`) | GTK 4, libadwaita (`Linux/App/`) |
| Sound | AVFoundation (`Hemony/Player/AudioPlayer.swift`) | GStreamer (`Linux/App/AudioPlayer.swift`) |
| Session secret | Keychain | keyring, or a user-only file |
| Downloads | Application Support (`docs/OFFLINE.md`) | `$XDG_DATA_HOME/jukebox/offline` |
| System controls | lock screen, remote commands | MPRIS (`Linux/CGlue/mpris.c`) |

Shared files import only Foundation, Observation and HemonyKit. Linux
compiles them as `project.yml` does (Swift 5 mode, main actor by default),
so build Linux after changing one. C is used only as glue (variadic
functions, macros, D-Bus).

## Build and run

    dev/linux-build.sh            # in Docker: no Swift needed on the machine
    .build-linux/debug/Hemony
    dev/linux-install.sh          # release build into ~/.local as `hemony`, with icon and desktop entry
    dev/linux-flatpak.sh          # Flatpak -> build/flatpak/
    dev/linux-appimage.sh         # AppImage -> build/appimage/

`HEMONY_AUDIO_SINK=fakesink` plays in time without sound.

The build image (`dev/linux/Dockerfile`) is Swift 6.2 on Ubuntu 24.04 with
GTK 4.14, libadwaita 1.5 and GStreamer. Those versions are the floor.
Swift's libraries are linked into the binary. At runtime it needs GTK 4,
libadwaita, GStreamer with good and bad plugins, libsecret, libsoup 3 and
libcurl.

`Linux/App/AppKeys.swift` is written by `dev/linux-build.sh` and is not in
git.

### Flatpak

`Linux/data/io.github.simmmmm.Jukebox.yml` packs the same release binary
into GNOME's runtime, for distributions below the floor. It is not rebuilt,
so a release ships the binary that was tested. `dev/linux-flatpak.sh
install` installs it; `release` attaches it to the GitHub release
(`docs/RELEASE.md`).

### AppImage

For systems without Flatpak. `dev/linux-appimage.sh` bundles the binary in
Docker with Ubuntu 24.04's GTK, libadwaita, GStreamer plugins, libsoup and
their data files.

- `Linux/data/AppRun` sets up the bundled copies; libraries find each
  other through an rpath, not `LD_LIBRARY_PATH`.
- X11, Wayland, libdrm and zlib come from the host when present, for Mesa.
- appimagetool 1.9.1 and runtime 20251108 are checked by sha256.
- `dev/linux-appimage.sh release` attaches it to the GitHub release.

Host requirements: glibc 2.38 and GCC 13's libstdc++ or newer (Ubuntu
24.04, Debian 13, Fedora 39+, Arch), fonts, graphics drivers and a sound
server (PulseAudio or PipeWire's Pulse; without one, playback is silent).

Hemony is MIT (`LICENSE`). Bundled Ubuntu noble packages:

- GPL-2.0-or-later: FFmpeg (libav, with x264, x265, libpostproc),
  shared-mime-info.
- LGPL: GTK, GLib, GStreamer and plugins, libsoup, libadwaita.
- LGPL-3.0 or CC-BY-SA-3.0: Adwaita icons.
- Apache-2.0 with Runtime Library Exception: Swift runtime and Foundation;
  ICU under the Unicode licence.

`usr/share/doc/hemony/` (see `--appimage-extract`) holds `LICENSE`,
`PACKAGES` (names, versions, source packages), each package's copyright
file under `copyright/` and the licence texts under `common-licenses/`.
Source: `apt-get source <source>=<version>` on noble, or
launchpad.net/ubuntu/+source/<source>. Swift's source is at
github.com/swiftlang.

## Internals

- `Linux/App/Gtk.swift`: GTK's C API from Swift; `observe(widget) { … }`
  re-runs on @Observable changes.
- `main.swift`: the main actor runs on GLib's loop.

## GNOME integration

- Primary menu (F10): Preferences, Keyboard Shortcuts, About, Mini Player.
- Context menus in sections, in the same order as the Mac's `TrackMenu`
  (`trackMenu`, `menuSections`). Rating submenu: `ratingItems`.
- Multiple accounts: `Hemony/App/Accounts.swift`, `docs/MULTI-SERVER.md`.
- Sign In with Plex and Quick Connect: `SignInPage.swift`.
- Play On (`docs/ARCHITECTURE.md`): the bar's glyph opens a popover of this
  computer, Chromecasts and Sonos or UPnP renderers (Avahi, SSDP,
  `UPnP.swift`) and other Jellyfin clients. The Flatpak gets
  `--system-talk-name=org.freedesktop.Avahi`.
  `HEMONY_CAST_DEVICE="Name@host:port"` adds a Chromecast by hand;
  `HEMONY_UPNP_DEVICE=<description URL on 127.0.0.1>` adds a renderer
  (`dev/fake-upnp-renderer.py`).
- Own playlists are edited in place: Move Up, Move Down, Remove from
  Playlist, drag to reorder (`LibraryStore.remove`, `move`). Only where the
  server can reorder, and only on the listener's own playlists.
- Multi-select with Ctrl and Shift in song lists and Up Next.
- Sleep timer and crossfade belong to `PlayQueue`. Set in a song's last
  seconds, End of Song stops after the next song (gapless has already
  queued it).

Keys: Space plays and pauses (Ctrl+Space in text fields), Ctrl+Right and
Ctrl+Left skip, Ctrl+F searches, Ctrl+? lists all shortcuts.

MPRIS (`org.mpris.MediaPlayer2.Hemony`) feeds GNOME's media controls with
the cover. Play with nothing loaded resumes where this or another device
left off, else plays Your Station. The launcher's menu has Play Your
Station (`hemony --play-station`, action `play-station`).

Closing the window while music plays or downloads run hides it; otherwise
the app quits. Ctrl+Q always quits. The Flatpak registers with the
background portal.

Look and grid: `docs/BRAND.md`, `docs/design/tells.md`.

## Other desktops

Media widgets and `playerctl` read MPRIS.

Sessions go to the keyring (GNOME Keyring, KWallet) as "credentials" and
"accounts". Without a working keyring they go to
`~/.local/share/Jukebox/credentials.json` and `accounts.json`, readable by
the user only. A keyring that does not answer is tried once per launch.
The Flatpak uses the Secret portal: libsecret keeps sessions in the app's
own keyring file.

Settings: `~/.config/jukebox/settings.plist`.

## Window layout

- Bar: 88 tall; centre 40% of the window, 304 to 640 (`ThreeZones` in
  `PlayerBar.swift`).
- Panel: 360 wide, queue or synced lyrics; beside the page from 1280 wide.
- Places: 240 wide; fold below 900 (F9). Preferences › Pages hides them
  (`AppSettings.hiddenPages`).
- Full Player covers places and page; bar and panel stay.

The iPad at regular width and the Mac draw the same window
(`Hemony/App/WideShell.swift`).

## Flathub

Flathub builds from source: `Linux/data/flathub/io.github.simmmmm.Jukebox.yml`.
GNOME 50 runtime, `org.freedesktop.Sdk.Extension.swift6` (Swift 6.3, 25.08
base), offline `swift build`. It installs the binary, desktop file, icon,
metainfo, server marks and licence. The public manifest builds with an
empty `AppKeys.swift`; the copy sent to Flathub carries the Last.fm key.

    dev/flathub-build.sh            # lint, then build the checkout as Flathub would
    dev/flathub-build.sh install    # and install it

The first run downloads 1.2 GB. To submit:

1. Tag the release (`v1.4`), push the tag, and put its commit under `tag:`
   in the manifest.
2. App ID `io.github.simmmmm.Jukebox`; Flathub checks it against the
   GitHub account.
3. Open a pull request to github.com/flathub/flathub, branch `new-pr`.

## CI

CI's kit job builds Linux only on a self-hosted runner with libadwaita
(`ci/kit.sh`); GitHub's Ubuntu runners lack it.

## Testing

- `dev/linux-screens.sh` walks the screens under Xvfb (`frames.txt`).
- `dev/linux-errors.sh` runs `AccountCheck` after every build.
- `HEMONY_CHECK=cast` (fake Chromecast) and `HEMONY_CHECK=upnp` (fake
  Sonos) check Play On.

Not yet tested: a real GNOME, KDE, Xfce or Hyprland session with sound;
Subsonic servers in the app; shared playlists; sound, keyring and media
controls in the Flatpak; a real Chromecast or Sonos; DLNA renderers;
offline playback on Linux.
