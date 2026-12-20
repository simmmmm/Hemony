# Privacy

What leaves your device and where it goes. No account, no ads, no tracking. 30 November 2026.

## Your server

- Your library, plays, favourites, playlists, server address and user name go only to your server.
- Sign-in (token, key, or password) stays in the keychain; on Linux the keyring, or a file only you can read.
- Plain http outside home is unencrypted; Hemony asks first and marks the account "Not secure".
- Away from home, a home-address server gets nothing over plain http.
- Home is recognised by address, which many routers share. Jellyfin, Emby and Plex get your token there only after answering with your server's public id. Navidrome and Subsonic: the address alone decides, home names such as nas.local too.
- A server that needs your password itself gets it only after you agree.

## Play On (TVs and speakers)

- Jellyfin, Emby and Subsonic: the device gets a music address carrying your token or key, and may show what it plays to anyone on your network. Hemony does not ask first; an API key can be revoked.
- Plex: a token made for the cast, never your account's.
- Password-only servers: no Play On to a device.
- Sonos: your queue replaces the room's queue, with those addresses, until Hemony stops it.

## Anonymous usage counts

On by default. Off (sends nothing): Settings › Privacy › Share Anonymous Usage.

- Where: `stats.numa.photo`, the project's own OpenPanel. No other company.
- Sent: starts and problems (a failed sign-in, a song that fails) as an event and a one-word property from fixed lists, plus app version, system, language, device model and time.
- Never: titles, artists, albums, playlists, searches, server address or name, user name, or an id of you or your device.
- No cookie, nothing stored on the device. Your IP address gives a rough place (country, city); a visit is grouped by a salted hash of address and system name, and the salt changes.
- Not linked to you, so one person's counts cannot be looked up or deleted.

## Lyrics

- Your server is asked first. Lyrics you open that your server lacks: LRCLIB (`lrclib.net`), by title, artist, album and length, also for the next song while lyrics stay open. Songs only listened to are never sent.
- Off: Settings › Find Lyrics Online.

## Enhance Radio

MetaBrainz open data, no account:

- ListenBrainz (`labs.api.listenbrainz.org`): similar songs and artists, by artist name, song title and album.
- MusicBrainz (`musicbrainz.org`): an artist's genres, by MusicBrainz ID.
- AcousticBrainz (`acousticbrainz.org`): how each song sounds, once per song.

Last.fm is not asked. Whole-library lookups wait for an unmetered network. Nothing else is sent apart from your IP address. You choose after signing in (Better Radio). Change: Settings › Radio › Enhance Radio (Preferences › Radio on Linux). Off, none of these are asked. Earlier answers stay on the device.

## Sharing

Sharing a song, album or artist asks Apple's iTunes Search (`itunes.apple.com`) for a public link, by artist and title and your IP address. No match: text only.

## Plex

Sign-in is Plex's own page (`plex.tv`), which then lists your servers. A server reachable no other way passes music and token through Plex's relay. Plex's privacy policy covers `plex.tv`.

## This website

Hemony's website counts visits on `stats.numa.photo`: page, referring site, `utm_source`, window size class and the site of a link you click. No cookie; your IP address gives a rough place. The GitHub Pages copy counts nothing.

## Questions

Made in the Netherlands. Source and questions: open an issue at <https://github.com/simmmmm/Hemony>.
