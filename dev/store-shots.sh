#!/usr/bin/env bash
# The App Store's pictures, picked from a round of the screenshot walk
# (ci/screenshots.sh) on the `screenshots` branch into build/appstore/, in
# the order the listing shows them, checked against the sizes App Store
# Connect takes, and without the alpha channel it refuses.
#
#   dev/store-shots.sh [folder on the branch, default branches/store-walk]
#
# A platform the folder lacks comes from the branch's top (main's round); a
# picture missing from a platform the folder has is MISSING, never main's,
# so a set is one round's, one build's. Pictures are picked by name: the
# walk numbers only what it took, so a step that did not happen moves every
# number after it.
# The round to pick from is a push of the branch `store-walk` (ci/app.sh):
# the Mac's window, the iPhone 17 Pro, the 13-inch iPad.
# No words over the pictures (docs/RELEASE.md, docs/design/tells.md).
# Needs ImageMagick.
set -euo pipefail
cd "$(dirname "$0")/.."
from=${1:-branches/store-walk}
out=build/appstore
git fetch -q origin screenshots
rm -rf "$out"

# pick <platform> <sizes, a grep -E pattern> <picture, its name without the walk's number>...
pick() {
  local platform=$1 sizes=$2 n=0 name dir files file src size picture
  shift 2
  mkdir -p "$out/$platform"
  dir=$from/$platform
  files=$(git ls-tree --name-only "origin/screenshots:$dir" 2> /dev/null) \
    || { dir=$platform; files=$(git ls-tree --name-only "origin/screenshots:$dir" 2> /dev/null || true); }
  for name in "$@"; do
    n=$(( n + 1 ))
    # "25-home-playing.png" or "10b-now-playing.png"; not "light-04-home-playing.png".
    file=$(grep -xE "[0-9]+[a-z]?-$name\.png" <<< "$files" | head -1 || true)
    if [[ -z $file ]]; then
      echo "MISSING $dir/$name" >&2; bad=1; continue
    fi
    src=$dir/$file
    picture=$out/$platform/$(printf '%02d' $n)-$name.png
    git show "origin/screenshots:$src" | magick png:- -alpha off "$picture"
    size=$(magick identify -format '%wx%h' "$picture")
    if ! grep -qxE "$sizes" <<< "$size"; then
      echo "WRONG SIZE $src: $size, the store takes $sizes" >&2; bad=1
    fi
    echo "$platform $(printf '%02d' $n) $size  $src"
  done
}

bad=0
# Home with a station on the air first: the store shows the first three
# before anyone taps.
# The Pro's size is the one App Store Connect requires; a Pro Max round
# (SHOTS_IPHONE, ci/app.sh) gives the optional large set.
pick iphone '1206x2622|1179x2556|1320x2868|1290x2796|1260x2736' \
  home-playing now-playing station-on-air album queue radio-on-air albums
pick ipad '2752x2064|2732x2048' \
  home-playing now-playing radio-up-next album-up-next now-playing-lyrics albums station
pick mac '1280x800|1440x900|2560x1600|2880x1800' \
  home-playing albums album-up-next now-playing now-playing-lyrics radio-on-air station
exit $bad
