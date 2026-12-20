# Several servers, one library

Any number of accounts can be on at once. `MergedServer` is a `MusicServer` made of them; with one on, nothing is wrapped or tagged (`AccountIDs(nil)`).

## 1. What each server can do

The capability table is in [SERVERS.md](SERVERS.md#capabilities), kept per account (`ServerCredentials.capabilities`).

## 2. Features that differ per item

A capability is asked of the item's account: `library.can(.rating, for: id)`. Copies on two servers count if any copy's account can. Several items: done where possible, then one line ("Rated 12 of 15. Jellyfin keeps no ratings."). Nothing is greyed out in song lists.

## 3. Identity

In memory an id is `<tag>:<server id>`; the tag is 8 hex digits of FNV-1a over server and user id (`SavedAccounts.stableHash`). Disk and requests use bare ids, tagged on load. A Subsonic tag follows the address signed in at.

`LibraryMerge` joins artists by `NameKey.artist`; albums by `AlbumMerge.key`, year and half the songs; songs by album, disc, track, title key and length within 2 s. Play counts add up; favourite if any copy is.

## 4. Which copy plays

`LibraryMerge.pick`: downloaded, server answers, on this network, lossless at Original, then the account order in Settings. A failed stream marks its account silent (`OfflineStore.presumeSilent`). Plays go only to the copy's server (`Playing.reportID`).

## 5. Writes

Favourites and ratings go to every copy that can take them. A playlist lives on one server; songs without a copy there are left out and counted. `MergedServer` throws `unsupported` on mixed ids; the store splits first.

## 6. Radio, history, handoff, Play On

- Handoff: the first Jellyfin or Emby keeps the whole queue (`MergedServer.keeper`); with only Subsonic each keeps its own (`MergedServer.own`).
- Cast, Sonos, UPnP: each song from its copy's `castURL`.
- A Jellyfin client or Subsonic jukebox gets its server's copies (`PlayQueue.copyThere`); missing songs are named.
- Your Hemony adds each server's Playback Reporting (`YourYear.plays(reported:)`).

## 8. Screens

A switch per account; the last one on cannot go off; drag to order. Server names show only with two or more on, as words ("12 songs · on Navidrome").

## Step 1

`Server/AccountTag.swift`, `Retag.swift`, `MergedServer.swift`. Lists ask every member; a failing one is left out. `MergedServerTests` expects 716 songs from the two test servers.

## Step 2

`LibraryMerge.merge([Library])` takes each library already through `AlbumMerge`. Never run the joined list through `AlbumMerge`: it drops the second server's songs.

## Step 3

Downloads, history and caches stay per account with bare ids; offline is per account.

## Step 4

`SavedAccounts.on`, `AccountStores.reopen` (retags in place, the music plays on), `AppModel.setAccount(_:on:)`. Checks: Linux's `AccountCheck`, `ACCOUNTS=2 dev/linux-screens.sh`.
