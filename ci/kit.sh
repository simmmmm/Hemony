#!/usr/bin/env bash
# CI's kit job (.github/workflows/ci.yml, on GitHub's Linux): a real Jellyfin
# with the made-up library, a real Navidrome and a real Plex (unclaimed, with
# no way out) on the same library, then JukeboxKit's build and every test
# against them — the same scripts as on a
# developer's machine. Jellyfin first: its script makes the library.
# Then the Linux client's two checks that need no window.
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

# The queue's rules every client shares (Linux/App/QueueCheck.swift) and
# what keeps two accounts apart (AccountCheck.swift), as dev/linux-errors.sh
# runs them: no CI built Linux before, so a change to PlayQueue passed
# green. No window, but the binary needs the desktop's GTK 4, libadwaita
# and GStreamer's playbin3 (the queue's check opens the engine): the
# self-hosted Linux runner has them, GitHub's Ubuntu does not, and the build image has no
# GStreamer plugins. So only where libadwaita is; the accounts' with no
# session bus, so no keyring is asked. Read whole first: grep -q in a pipe
# under pipefail can fail a good one.
# The build is a cold one every run: checkout's clean takes .build-linux
# away, and its scratch path is dev/linux-build.sh's, not this script's to
# move (not yet timed on the self-hosted runner). Each check has five minutes: one
# that hangs in GStreamer or the main loop says so here, not at the job's
# thirty.
if [[ $(ldconfig -p 2> /dev/null) == *libadwaita-1.so.0* ]]; then
  dev/linux-build.sh
  JUKEBOX_CHECK=queue timeout 5m .build-linux/debug/Jukebox
  DBUS_SESSION_BUS_ADDRESS=disabled: JUKEBOX_CHECK=accounts timeout 5m .build-linux/debug/Jukebox
else
  echo "::warning::No libadwaita on this runner: the queue's and the accounts' checks did not run (dev/linux-errors.sh)."
fi
