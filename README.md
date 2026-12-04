# Jukebox

[![CI](https://github.com/simmmmm/Jukebox/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/simmmmm/Jukebox/actions/workflows/ci.yml)
[![App Store](https://img.shields.io/itunes/v/6832197407?label=App%20Store&logo=apple)](https://apps.apple.com/app/id6832197407)
[![Platforms](https://img.shields.io/badge/platforms-iOS%20%7C%20iPadOS%20%7C%20macOS%20%7C%20Linux-lightgrey)](#requirements)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

A music app for your own music server: Jellyfin, Emby, Plex, Navidrome and
other Subsonic servers. It runs on the iPhone, the iPad and the Mac
(SwiftUI) and on Linux (GTK 4 and libadwaita), from one Swift codebase.

You get your artists, albums, songs and playlists, mixes made from your
library on Home, and a radio that plays on from any song, artist, album,
genre or decade and learns from what you skip. Playback carries over
between devices, and you can keep several accounts side by side. On Apple
devices it also works with CarPlay, Siri and Shortcuts.

<p align="center">
  <a href="https://apps.apple.com/app/id6832197407"><img src="docs/badges/download-on-the-app-store.svg" height="44" alt="Download on the App Store"></a>
  <a href="https://apps.apple.com/app/id6832197407?platform=mac"><img src="docs/badges/download-on-the-mac-app-store.svg" height="44" alt="Download on the Mac App Store"></a>
  <a href="https://github.com/simmmmm/Jukebox/releases/latest"><img src="docs/badges/download-for-linux.svg" height="44" alt="Download for Linux: Flatpak and AppImage"></a>
</p>

<p align="center">
  <img src="docs/screenshots/linux-album.png" width="100%" alt="Jukebox on Linux, dark: an album open, the Now Playing panel with what plays next beside it, and the bar below with the song and its artist">
</p>
<p align="center">
  <img src="docs/screenshots/linux-radio.png" width="74%" alt="Jukebox on Linux: Radio, with Your Station on air under its arch and the other stations below">
  <img src="docs/screenshots/iphone-now-playing.jpg" width="21%" alt="Jukebox on the iPhone: Now Playing, the sleeve with its record half out, playing from Your Station">
</p>

## Requirements

- iPhone and iPad: iOS 18 or later.
- Mac: macOS 15 Sequoia or later.
- Linux: GTK 4, libadwaita, GStreamer, libsecret, libsoup 3 and libcurl.
  It is built for GNOME and also runs on KDE, Xfce and Hyprland.

## Install on Linux

The Flatpak and the AppImage are on the
[Releases](https://github.com/simmmmm/Jukebox/releases) page:

    flatpak install --user --reinstall Jukebox-*-x86_64.flatpak
    chmod +x Jukebox-*-x86_64.AppImage && ./Jukebox-*-x86_64.AppImage

To build from source and install into `~/.local` (needs Docker, not Swift):

    dev/linux-install.sh

## Build and test

- `dev/linux-build.sh` builds the Linux client in Docker; run it with
  `.build-linux/debug/Jukebox`.
- `dev/jellyfin-test-server.sh` starts a Jellyfin with a test library in
  Docker, and `dev/kit-test.sh` builds and tests `JukeboxKit` against it.
- The Apple app builds on GitHub's macOS runners through `ci/app.sh`. A
  commit message containing `[testflight]` uploads the build to TestFlight.

## Documentation

- [ARCHITECTURE.md](docs/ARCHITECTURE.md): how the code is organised.
- [LINUX.md](docs/LINUX.md): the Linux client.
- [RADIO.md](docs/RADIO.md): how the radio picks songs.
- [SERVERS.md](docs/SERVERS.md) and [MULTI-SERVER.md](docs/MULTI-SERVER.md): supported servers and multiple accounts.
- [OFFLINE.md](docs/OFFLINE.md): downloads.
- [RELEASE.md](docs/RELEASE.md): App Store, TestFlight and Linux releases.
- [PRIVACY.md](docs/PRIVACY.md): what leaves the device. With Enhance Radio
  on, the radio asks ListenBrainz, MusicBrainz and AcousticBrainz about
  artists and songs; Settings › Radio › Enhance Radio turns that off.

## Licence

MIT, see [LICENSE](LICENSE).
