# Linux

GTK 4 and libadwaita, sharing Swift with the Apple apps. Shared code is
`HemonyKit/` plus the `Hemony/` files in `Package.swift`'s `shared`: they
import only Foundation, Observation and HemonyKit, so build Linux after
changing one. Screens are in `Linux/App/`, sound is GStreamer
(`Linux/App/AudioPlayer.swift`), system controls are MPRIS
(`Linux/CGlue/mpris.c`).

## Build and run

    dev/linux-build.sh            # Docker, no Swift needed
    .build-linux/debug/Hemony
    dev/linux-install.sh          # release into ~/.local
    dev/linux-flatpak.sh          # -> build/flatpak/ (install, release)
    dev/linux-appimage.sh         # -> build/appimage/ (release)

`HEMONY_AUDIO_SINK=fakesink` plays without sound. `Linux/App/AppKeys.swift` is
written by the build and not in git.

Floor (`dev/linux/Dockerfile`): Swift 6.2, Ubuntu 24.04, GTK 4.14,
libadwaita 1.5. Runtime needs GTK 4, libadwaita, GStreamer good and bad
plugins, libsecret, libsoup 3, libcurl.

### Flatpak

`Linux/data/io.github.simmmmm.Jukebox.yml` packs the tested release binary
into GNOME's runtime.

### AppImage

Bundles Ubuntu 24.04's GTK, libadwaita, GStreamer, libsoup. `Linux/data/AppRun`
sets it up; libraries use an rpath. appimagetool 1.9.1 and runtime 20251108 are
checked by sha256. Needs glibc 2.38 and a sound server. Licences and source
packages are in `usr/share/doc/hemony/`.

## Flathub

Built from source: `Linux/data/flathub/io.github.simmmmm.Jukebox.yml`, GNOME 50,
`org.freedesktop.Sdk.Extension.swift6`. The public manifest has an empty
`AppKeys.swift`; the submitted copy carries the Last.fm key.

    dev/flathub-build.sh [install]

Submit: tag the release, put its commit under `tag:`, open a pull request to
github.com/flathub/flathub on `new-pr`.

## Desktop

- MPRIS `org.mpris.MediaPlayer2.Hemony`; Play with nothing loaded resumes, else
  plays Your Station (`hemony --play-station`).
- Sessions go to the keyring, else `~/.local/share/Jukebox/credentials.json`
  (user-only). Settings: `~/.config/jukebox/settings.plist`.
- Play On finds Chromecasts and UPnP renderers over Avahi and SSDP.
  `HEMONY_CAST_DEVICE="Name@host:port"` and `HEMONY_UPNP_DEVICE=<URL>` add one
  by hand (`dev/fake-upnp-renderer.py`).
- Closing the window while music plays or downloads run hides it; Ctrl+Q quits.
- Window sizes: `ThreeZones` in `PlayerBar.swift`, `Hemony/App/WideShell.swift`.

## CI and testing

CI builds Linux on a self-hosted runner with libadwaita (`ci/kit.sh`).
`dev/linux-screens.sh` walks the screens under Xvfb; `dev/linux-errors.sh` runs
`AccountCheck`; `HEMONY_CHECK=cast` and `HEMONY_CHECK=upnp` check Play On.
