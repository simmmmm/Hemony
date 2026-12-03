#!/usr/bin/env bash
# Jukebox as Flathub builds it (Linux/data/flathub/io.github.simmmmm.Jukebox.yml):
# from source, with Flathub's Swift, before the manifest goes to Flathub.
# The checkout as it is, not the release's tag, so it can be tried first.
#
#   dev/flathub-build.sh            lint the manifest and build it
#   dev/flathub-build.sh install    and install it for this user
#
# Needs Flathub's org.flatpak.Builder; the first build fetches GNOME 50's
# Sdk and the Swift extension from Flathub (1.2 GB, 4 GB installed).
set -euo pipefail
cd "$(dirname "$0")/.."
id=io.github.simmmmm.Jukebox
manifest=Linux/data/flathub/$id.yml
step=${1:-build}
[[ $step == build || $step == install ]] || { echo "usage: $0 [install]" >&2; exit 2; }
flatpak info org.flatpak.Builder >/dev/null 2>&1 \
  || { echo "Needs org.flatpak.Builder: flatpak install flathub org.flatpak.Builder" >&2; exit 1; }
builder=(flatpak run org.flatpak.Builder)

# Flathub's own checks, on the manifest it will get. A git source without
# its commit is one of them until the release is tagged.
flatpak run --command=flatpak-builder-lint org.flatpak.Builder manifest "$manifest" || true
appstreamcli validate --no-net Linux/data/$id.metainfo.xml

# The release's git source swapped for this checkout, without what is
# built or kept here (the Linux builds, the pictures, agents' worktrees).
work=$PWD/.build-linux/flathub
mkdir -p "$work"
sed "/^      - type: git\$/,/^        tag:/c\\
      - type: dir\\
        path: $PWD\\
        skip: [.git, .build-linux, build, .claude, JukeboxKit/.build, dev/__pycache__]" \
  "$manifest" > "$work/$id.yml"

"${builder[@]}" --user --install-deps-from=flathub --force-clean --disable-rofiles-fuse \
  --state-dir="$work/state" --repo="$work/repo" \
  $([[ $step == install ]] && echo --install) \
  "$work/build" "$work/$id.yml"
