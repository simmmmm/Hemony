# Jukebox

A music app for your own music server (Jellyfin, Navidrome and the other
Subsonic servers): iPhone, iPad and Mac in SwiftUI, Linux in GTK 4 and
libadwaita, one Swift codebase under both. `docs/ARCHITECTURE.md` is how
it is built and who owns what; read it first. `docs/RADIO.md` is how the
radio chooses, with measurements; `docs/LINUX.md` is the Linux client.

- `JukeboxKit/` is Foundation only and is tested on Linux: `dev/jellyfin-test-server.sh`
  starts a real Jellyfin with a made-up library in Docker, `dev/kit-test.sh`
  builds and tests the package against it.
- `Jukebox/` (the app for the iPhone, the iPad and the Mac) compiles on CI,
  GitHub's macOS (`ci/app.sh`), and on the owner's Mac: built over SSH,
  signed from a Terminal session there (`docs/RELEASE.md`). This machine
  has no Xcode, so read Swift twice before pushing it.
  The files named in `Package.swift`'s `shared` are Linux's too: those do
  compile here, so build Linux after changing one.
- `Linux/` is the Linux client, built and run here: `dev/linux-build.sh`
  (Docker, no Swift needed on the machine), then `.build-linux/debug/Jukebox`.
- The workflow file is generic and calls `ci/*.sh`: the session's token may not
  push workflow files, so change the scripts, not the workflow.
- A commit message with `[testflight]` anywhere in it, body included, uploads
  that build to TestFlight (and skips the plain build and the screenshots).
- Each platform at its best: Apple's HIG, SF Symbols and controls on the
  iPhone; GNOME's HIG and libadwaita's own widgets on Linux. On both,
  Jukebox's own character from `Theme.swift` (`Linux/App/Style.swift`) and
  `docs/BRAND.md`: Copper and Glow, the mark, a serif for titles as on
  sleeves, flat grounds, light for the station on air.
- A screen should feel made by someone with taste: `docs/design/tells.md`
  says what gives it that, with a checklist to walk before a screen ships.
- One app on every client: `docs/design/SYSTEM.md` (tokens, components, parity checklist).
- Guidance says what to aim for, not what to avoid.

## Writing

Everything in the repository is public: code comments, docs, the README,
commit messages, store texts.

- Plain and factual. Comments say why; docs say what and how.
- Never quote the owner, never name or describe them, never mention their
  devices, sites, accounts or private life. A decision is written as the
  decision ("Downloads go on with the window closed"), not as who said it.
- Run new prose through the humanizer skill before it lands: no AI tells,
  no filler, no em dashes.
- Commits: author and committer `simmmmm
  <38768749+simmmmm@users.noreply.github.com>` (set in the clone's git
  config), no co-author line.
