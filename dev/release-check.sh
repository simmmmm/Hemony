#!/usr/bin/env bash
# What must hold before a file goes on GitHub's release v<version>, asked by
# dev/linux-flatpak.sh and dev/linux-appimage.sh at `release`, before they
# build. Needs gh, signed in.
#
#   dev/release-check.sh <version> <file name>
set -euo pipefail
cd "$(dirname "$0")/.."
version=$1
file=$2
stop() { echo "$1" >&2; exit 1; }
# GNOME Software shows the newest release in the metainfo as the version.
metainfo=Linux/data/io.github.simmmmm.Jukebox.metainfo.xml
grep -qF "<release version=\"$version\"" "$metainfo" \
  || stop "$metainfo has no line for $version: add it first (docs/RELEASE.md, Linux)."
# The release's tag names a commit, and the file is built from the tree:
# the two are the same only when nothing is uncommitted or unpushed.
[[ -z $(git status --porcelain --untracked-files=no) ]] || stop "Uncommitted changes: commit first."
git fetch -q --tags origin
[[ -n $(git branch -r --contains HEAD) ]] || stop "HEAD is not on GitHub: push first."
# A version is released once: a second file under its name would replace
# the one people already have.
if gh release view "v$version" --json assets -q '.assets[].name' 2>/dev/null | grep -xF "$file" >/dev/null; then
  stop "v$version already has $file: raise MARKETING_VERSION in project.yml first."
fi
# Every file of a release from one commit: its tag's, or, while it is a
# draft and has no tag yet, the one it was made for (a commit or a branch).
commit=$(git rev-parse -q --verify "refs/tags/v$version^{commit}" || true)
if [[ -z $commit ]]; then
  target=$(gh release view "v$version" --json targetCommitish -q .targetCommitish 2>/dev/null || true)
  if [[ -n $target ]]; then
    commit=$(git rev-parse -q --verify "refs/remotes/origin/$target^{commit}" \
      || git rev-parse -q --verify "$target^{commit}") || stop "v$version is for $target, which is not here."
  fi
fi
[[ -z $commit || $commit == "$(git rev-parse HEAD)" ]] \
  || stop "v$version is ${commit:0:7}, not HEAD: check that out, or raise MARKETING_VERSION in project.yml."
