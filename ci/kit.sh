#!/usr/bin/env bash
# CI's kit job (.github/workflows/ci.yml, on GitHub's Linux): a real Jellyfin
# with the made-up library, a real Navidrome and a real Plex (unclaimed, with
# no way out) on the same library, then JukeboxKit's build and every test
# against them — the same scripts as on a
# developer's machine. Jellyfin first: its script makes the library.
# Then the Linux client's build, and its two checks that need no window.
set -euo pipefail
cd "$(dirname "$0")/.."
# The write token actions/checkout leaves in .git/config, gone before the
# servers' images and the tests run beside the checkout (on the
# self-hosted Linux runner the folder outlives the job), as ci/app.sh does: nothing here
# pushes.
git config --local --unset-all http.https://github.com/.extraheader 2> /dev/null || true
dev/jellyfin-test-server.sh
dev/navidrome-test-server.sh
dev/plex-test-server.sh
# One test at a time: on GitHub's runner, three tests talking to the two
# real servers at once never finished — Linux's URLSession stopped answering
# all of them (run 51, 9 November 2026: they hung from the ninth minute until
# the job ran out its 30); one at a time, the whole suite took 2.5 minutes
# then. The radio's evaluations since (RadioClock, RadioQueue, RadioCritic,
# 18 to 20 November) and Plex's own run take minutes of their own, so a
# job stopped at ten may be a slow suite rather than a hang: the log's last
# test says which.
# A hang ends the job after ten minutes rather than thirty: a test that
# talks to a server has a minute (.timeLimit), and its name is in the log
# then, but a thread that is stuck keeps the tests from ending on their own
# (14 November 2026: Linux's URLSession deadlocked, HTTPTransport.swift).
# A server that died since its script skips no tests here: it fails the job.
REQUIRE_SERVERS="jellyfin navidrome plex" timeout 10m dev/kit-test.sh --no-parallel

# The Linux client compiled, on every runner: it takes only Docker, and with
# it the files of Jukebox/ that Linux shares (Package.swift). A cold build
# every run: checkout's clean takes .build-linux away, and its scratch path
# is dev/linux-build.sh's, not this script's to move. Stopped at twelve
# minutes, so a hang says so here and not at the job's thirty.
timeout 12m dev/linux-build.sh

# The queue's rules every client shares (Linux/App/QueueCheck.swift) and
# what keeps two accounts apart (AccountCheck.swift), as dev/linux-errors.sh
# runs them, each at most five minutes. No window, but the binary needs the
# desktop's GTK 4, libadwaita and GStreamer's playbin3 (the queue's check
# opens the engine). Where the runner has libadwaita the checks run on it,
# as a listener's machine would; GitHub's Ubuntu has none, so there they run
# in the build's image with GStreamer's plugins added. The accounts' with no
# session bus, so no keyring is asked. Read whole first: grep -q in a pipe
# under pipefail can fail a good one.
if [[ $(ldconfig -p 2> /dev/null) == *libadwaita-1.so.0* ]]; then
  check() { env "$@" timeout 5m .build-linux/debug/Jukebox; }
else
  # The tag dev/linux-build.sh gives its image.
  docker build -t jukebox-linux-check - << IMAGE
FROM jukebox-linux-build:$(cksum < dev/linux/Dockerfile | cut -d" " -f1)
RUN apt-get update && apt-get install -y --no-install-recommends \\
      gstreamer1.0-plugins-base gstreamer1.0-plugins-good && rm -rf /var/lib/apt/lists/*
IMAGE
  # No network, so the accounts' check leaves out its part against the test
  # servers: with Ubuntu 24.04's GStreamer 1.24 playbin3 can deadlock there,
  # as a song is replaced while it asks for the next.
  check() {
    docker run --rm --network none -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD:/src:ro" -w /src jukebox-linux-check \
      env "$@" timeout 5m .build-linux/debug/Jukebox
  }
fi
check JUKEBOX_CHECK=queue
check JUKEBOX_CHECK=accounts DBUS_SESSION_BUS_ADDRESS=disabled:
