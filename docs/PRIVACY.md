# Privacy

Jukebox - Music player plays the music on your own server. It has no account
of ours, no ads and no tracking. This page says what leaves your device, and
where it goes. 30 November 2026.

## Your music stays with your server

Your library, what you play, your favourites and playlists, the server's
address and your user name go only to the server you signed in to (Jellyfin,
Emby, Plex, Navidrome or another Subsonic server). What signs you in, a
token or a key (or your password, for a server that takes nothing else), is
kept in the device's keychain. On Linux that is the desktop's keyring, or,
on a desktop without one, a file only you can read. None of it reaches the
developer.

To a server on plain http outside your home network it travels
unencrypted: Jukebox asks before it signs in there, and the account says
"Not secure" in Settings. A server at a home address gets nothing over
plain http while this device is on another network. Jukebox knows home by
its addresses, and many routers hand out the same ones (192.168.1.x). So on
a network with your home's addresses, a Jellyfin, Emby or Plex server is
first asked who it is, without your token, and gets the token only if it
says it is your own server. That id is public: it keeps your token from a
stranger's device that happens to have your server's address, not from
someone who learned the id. A Navidrome or other Subsonic server cannot be
asked who it is without signing in, so there the addresses alone decide:
a network elsewhere with yours counts as home, and so does a home name such
as nas.local that something on that network answers. A server that needs
your password itself, rather than a token or a key, gets it only after you
say so.

## Playing on a TV or a speaker

With Play On, a Chromecast, a Sonos or another TV or speaker fetches the
music from your server itself, so Jukebox hands it an address that lets it
in. On Jellyfin, Emby and the Subsonic servers that address carries your
account's own access (its token or key), and a device may show what it
plays to anyone on your network. Jukebox does not ask first (an API key
can be taken back on the server). Plex gets a token made for the cast,
never your account's. A server that signs in with nothing but your
password gets no Play On to a device: the password stays on yours. A Sonos is given your queue in its own queue, so it keeps those addresses until Jukebox stops it, and that takes the place of the room's own Sonos queue.

## Anonymous usage counts

Jukebox counts which screens and features are used, so the developer can see
what is worth working on. It is on by default. **To turn it off: Settings ›
Privacy › Share Anonymous Usage.** Off, nothing is sent.

- **Where:** the developer's own server (`stats.numa.photo`), running
  OpenPanel, which is open source. No other company receives it.
- **What a count holds:** the name of an event from a fixed list ("a
  station was started"), a coarse property from a fixed list (the kind of
  screen, a size in buckets), the app's version, the system and its
  version, the language, the device model and the time.
- **What it never holds:** a title, an artist, an album, a playlist's name,
  what you searched for, your server's address or name, your user name, or
  an id of you or your device.
- **No cookie, and nothing stored on your device** for the counts.
- **Your IP address** reaches the server with each count, as it does with
  any request. The server reads a rough place from it (country, city) and
  ties the counts of one visit together with a salted hash of the address
  and the system's name. The salt changes, so the hash does not follow you
  over time.

The counts are not linked to you, so the developer cannot look up or delete
one person's counts: there is no way to tell whose they are.

## Lyrics

As a song starts, Jukebox asks only your own server for its lyrics, so the
Lyrics button knows whether there are any. When you open the lyrics and your
server has none, Jukebox asks LRCLIB (`lrclib.net`), a free lyrics database,
with the song's title, artist, album and length, and asks for the next song
too while the lyrics stay open. A song you only listen to is never sent to
LRCLIB. To turn LRCLIB off: Settings › Find Lyrics Online.

## Enhance Radio: ListenBrainz, MusicBrainz and AcousticBrainz

To find music that sounds alike, the radio uses MetaBrainz's open data, with
no key or account. ListenBrainz (`labs.api.listenbrainz.org`) finds songs
and artists in MusicBrainz by artist name, song title and album, and says
which artists and songs people play together. MusicBrainz
(`musicbrainz.org`) gives an artist's genres, asked by their MusicBrainz
ID. AcousticBrainz (`acousticbrainz.org`) gives how each song sounds
(acoustic or electronic, calm or driving), each song once. With your
Last.fm username in Settings, the radio also reads your scrobbles from
Last.fm (`ws.audioscrobbler.com`), using Jukebox's own key. Nothing is
written to Last.fm.

The lookups over your whole library (the rounds of similar artists and
genres, your scrobbles, and each song's sound) wait, on every client, for
a network that costs no data: Wi-Fi or Ethernet, on Linux one that is not
metered. A station's own artists are asked at once, a few requests. Nothing
else about you is sent with any of them, apart from your IP address, as
with any request.

You choose right after signing in (Better Radio): Turn On or Not Now, and
none of them is asked anything before you have chosen. **To
change it: Settings › Radio › Enhance Radio** (Preferences › Radio on
Linux). Off, Jukebox makes no request to Last.fm, ListenBrainz,
MusicBrainz or AcousticBrainz, and the radio chooses from your library and from what they
answered before, which stays on your device.

## Sharing

When you share a song, an album or an artist, Jukebox asks Apple's iTunes
Search (`itunes.apple.com`) with the artist's name and the title, to add a
public link to what you share. Only then, and nothing else about you,
apart from your IP address. If nothing is found, the share is the words
alone.

## Plex

Signing in to a Plex server goes through Plex's own sign-in (`plex.tv`, in
your browser): Jukebox then asks `plex.tv` for your account's servers and
their addresses, with the token Plex gave it. After that it talks to your
server, at the addresses Plex lists. When your server can be reached no
other way, that is Plex's relay: the music, and the token, then pass
through Plex's servers. Plex's own privacy policy covers what `plex.tv`
keeps.

## This website

The site (`tijmen.me/jukebox`) counts visits on the same server,
`stats.numa.photo`: the page and its title, the site you came from, the
`utm_source` of the link if it had one, the window's size (phone, tablet or
desktop) and the site of a link you click. No cookie, and nothing stored in
your browser. Your IP address gives a rough place, as with the app's
counts. The copy on GitHub Pages counts nothing.

## Questions

Jukebox is made in the Netherlands. Its source is public:
<https://github.com/simmmmm/Jukebox>. Questions about this page or your
data: open an issue there.
