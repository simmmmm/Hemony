# Hemony, as it looks

Every main screen of the app, walked in the iOS Simulator on GitHub's runner against a made-up
Jellyfin library (`dev/fake-jellyfin.swift`), by `ci/screenshots.sh` after each push. This branch
holds the latest round of main at its top, and the latest of each work branch in
`branches/<name>/`: each round replaces its own. The iPad's pictures are named as their twins
in Linux's walk (`Linux/App/Shots.swift`, 1440x900; upright, 760x900).

From `0418f7e` on `store-walk`, run 650, 2026-12-05 13:15 UTC.

## runner

macOS 26.7.2, 8 pictures.
[Every picture](runner/) · [the sheet at full size](runner-sheet.png)

- runner-dark: Passed

[![The runner's screens](runner-sheet.jpg)](runner-sheet.png)


## iPhone

iPhone 17 Pro, iOS 26.5, 39 pictures.
[Every picture](iphone/) · [the sheet at full size](iphone-sheet.png)

- iphone-dark: Passed
- iphone-light: Passed

[![The iPhone's screens](iphone-sheet.jpg)](iphone-sheet.png)

Steps that found nothing to tap:

```
iphone-dark: after 16-artist: back to Library: the page stayed, back once more
```

## iPad

iPad Pro 13-inch (M5), iOS 26.5, 26 pictures.
[Every picture](ipad/) · [the sheet at full size](ipad-sheet.png)

- ipad-dark: Passed

[![The iPad's screens](ipad-sheet.jpg)](ipad-sheet.png)


## Problems in this round

- the iphone simulator did not boot sound (try 1: )
