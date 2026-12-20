# Privacy

Hemony plays the music on your own server. It has no account of ours, no
ads and no tracking. This page lists what leaves your device and where it
goes. 30 November 2026.

## Your server

Your library, what you play, your favourites and playlists, the server's
address and your user name go only to the server you signed in to
(Jellyfin, Emby, Plex, Navidrome or another Subsonic server). None of it
reaches the developer.

What signs you in (a token, a key, or your password for a server that
takes nothing else) is kept in the device's keychain. On Linux it is the
desktop's keyring, or a file only you can read if there is none.

Plain http:

- To a server on plain http outside your home network, data travels
  unencrypted. Hemony asks before signing in there and marks the account
  "Not secure" in Settings.
- A server at a home address gets nothing over plain http while this
  device is on another network.
- Hemony recognises home by its addresses, which many routers share
  (192.168.1.x). So on a network with your home's addresses, a Jellyfin,
  Emby or Plex server is first asked who it is, without your token. It gets
  the token only if it answers as your server. That id is public: it stops
  a stranger's device at the same address, not someone who knows the id.
- A Navidrome or other Subsonic server cannot say who it is without a
  sign-in, so the addresses alone decide. A network elsewhere with your
  addresses counts as home, and so does a home name such as nas.local that
  something on that network answers.
- A server that needs your password itself, not a token or key, gets it
  only after you agree.

## Play On (TVs and speakers)

A Chromecast, a Sonos or another TV or speaker fetches the music from your
server itself, so Hemony gives it an address that lets it in.

- On Jellyfin, Emby and Subsonic servers that address carries your
  account's token or key. A device may show what it plays to anyone on
  your network. Hemony does not ask first; an API key can be revoked on the
  server.
- Plex gets a token made for the cast, never your account's.
- A server that signs in only with your password gets no Play On to a
  device: the password stays on yours.
- A Sonos gets your queue as its own queue, replacing the room's Sonos
  queue, and keeps those addresses until Hemony stops it.

## Anonymous usage counts

Hemony counts starts and problems (a failed sign-in, a song that does not
play) so the developer can see what goes wrong. On by default. **To turn it
off: Settings › Privacy › Share Anonymous Usage.** Off, nothing is sent.

- **Where:** the developer's own server, `stats.numa.photo`, running
  OpenPanel (open source). No other company receives it.
- **Holds:** an event name and a coarse property (such as why, in one
  word), both from fixed lists; app version, system and version, language,
  device model and time.
- **Never:** a title, artist, album, playlist name, search, your server's
  address or name, your user name, or an id of you or your device.
- **No cookie**, and nothing stored on your device for the counts.
- **Your IP address** reaches the server, as with any request. The server
  reads a rough place (country, city) from it, and groups one visit's
  counts by a salted hash of address and system name. The salt changes,
  so the hash does not follow you over time.

The counts are not linked to you, so the developer cannot look up or
delete one person's counts.

## Lyrics

When a song starts, Hemony asks only your server for lyrics. When you open
lyrics your server lacks, Hemony asks LRCLIB (`lrclib.net`), a free lyrics
database, with the song's title, artist, album and length, and also for
the next song while lyrics stay open. A song you only listen to is never
sent to LRCLIB. **To turn it off: Settings › Find Lyrics Online.**

## Enhance Radio

The radio uses MetaBrainz's open data, with no key or account:

- ListenBrainz (`labs.api.listenbrainz.org`): finds songs and artists by
  artist name, song title and album, and which ones people play together.
- MusicBrainz (`musicbrainz.org`): an artist's genres, by MusicBrainz ID.
- AcousticBrainz (`acousticbrainz.org`): how each song sounds, once per
  song.

Hemony asks nothing of Last.fm. Lookups over your whole library wait, on
every client, for a network that costs no data (Wi-Fi, Ethernet, a
non-metered Linux connection). A station's own artists are asked at once.
Nothing else about you is sent, apart from your IP address.

You choose right after signing in (Better Radio: Turn On or Not Now).
Nothing is asked before you choose. **To change it: Settings › Radio ›
Enhance Radio** (Preferences › Radio on Linux). Off, Hemony makes no
request to Last.fm, ListenBrainz, MusicBrainz or AcousticBrainz. Earlier
answers stay on your device.

## Sharing

When you share a song, album or artist, Hemony asks Apple's iTunes Search
(`itunes.apple.com`) with the artist and title to add a public link. Only
then, and nothing else about you apart from your IP address. If nothing is
found, the share is text only.

## Plex

Plex sign-in goes through Plex's own page (`plex.tv`, in your browser).
Hemony then asks `plex.tv` for your servers and their addresses, with the
token Plex gave it, and talks to your server at those addresses. If your
server is reachable no other way, the music and the token pass through
Plex's relay. Plex's privacy policy covers what `plex.tv` keeps.

## This website

The site (`tijmen.me/hemony`) counts visits on `stats.numa.photo`: the page
and title, the referring site, the link's `utm_source` if any, the window
size (phone, tablet or desktop), and the site of a link you click. No
cookie, nothing stored in your browser. Your IP address gives a rough
place. The copy on GitHub Pages counts nothing.

## Questions

Hemony is made in the Netherlands. Source:
<https://github.com/simmmmm/Hemony>. For questions about this page or your
data, open an issue there.
