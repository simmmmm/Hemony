# Usage counts (Stats)

Hemony sends anonymous counts of starts and problems to a self-hosted
OpenPanel server, `https://stats.numa.photo`.

- `Hemony/App/Stats.swift` holds all of it. Each event is one line where it
  happens, sent as one POST to `/api/track`. No package.
- `Stats.clientID` and `Stats.clientSecret` come from the OpenPanel project
  and ship in the app. With an empty id nothing is sent.
- Only `app_open`, `sign_in_failed` and `playback_error` are sent
  (`Stats.sent`). The other events stay in the code and send nothing.
- Apple, Mac and Linux clients send the same events from the same file.

## Rules

1. **On by default, no cookie.** Hemony stores nothing on the device for
   the counts and sends no id. The server groups one visit's events by a
   salted hash of address and user agent; the salt changes. It reads
   country and city from the address. **Open**: check the salt period, and
   that the address is not stored, on the running server.
2. **Off switch**: Settings › Privacy › Share Anonymous Usage
   (`AppSettings.shareUsage`); Preferences › Privacy on Linux. When off,
   `Stats.track` returns before any request. Turning it off sends one last
   `setting_changed` `share_usage` `off`. Launch argument
   `-shareUsage NO` also turns it off.
3. **Closed list.** Events are `Stats.Name`. A new event goes there and in
   this file in the same change.
4. **Coarse properties from fixed lists only.** Never a title, artist,
   album, playlist or mix name, search, server address or name, user name,
   id, or error message. Numbers go in buckets.
5. **Every event also carries** app version and build, system and version
   (in the user agent), language, device model, time, and `debug` for
   debug builds. The Mac's model is `hw.model` ("Mac15,6"). Linux sends
   model "Linux" and user agent "X11; Linux x86_64", never the
   distribution, desktop or machine name.
6. **Unsent events** wait in memory, 200 at most, and are lost on quit.
7. **Main actor.** `Stats.track` runs there.

| Bucket | Values |
|---|---|
| Library songs | `<100`, `100-999`, `1k-9k`, `10k+` |
| Seconds | `<1`, `1-5`, `5-30`, `30+` |
| Search results | `0`, `1-9`, `10+` |
| Accounts | `1`, `2`, `3+` |
| Radio dial | `0-0.2`, `0.2-0.4`, `0.4-0.6`, `0.6-0.8`, `0.8-1` |

## Events sent

| Event | Properties | Where |
|---|---|---|
| `app_open` | `server`: `jellyfin`, `emby`, `navidrome`, `plex`, `subsonic` (any other Subsonic server), `none` (signed out) | `AppModel.restore`, once per launch |
| `sign_in_failed` | `reason` from HemonyKit's `SignInFailure`: `timed_out`, `host_not_found`, `cannot_connect`, `offline`, `untrusted_certificate`, `tls_failed`, `ats_blocked`, `unreachable`, `not_a_server`, `behind_login`, `wrong_password`, `needs_api_key`, `needs_https`, `not_allowed`, `quick_connect_off`, `code_expired`, `server_too_old`, `server_error`, `other` | OnboardingView, SignInPage (Linux) |
| `playback_error` | `reason`: `network`, `server`, `unsupported`, `other` | `AudioPlayer.itemFailed` |

## Events in the code, not sent

Values for each property are in `Stats.swift`.

| Event | Properties |
|---|---|
| `signed_in` | `server`, `method` (`password`, `quick_connect`, `api_key`, `plex_pin`) |
| `insecure_accepted`, `signed_out`, `account_switched` | none |
| `account_added` | `server`, `count` |
| `library_loaded` | `tracks`, `from` (`cache`, `server`), `seconds` |
| `screen` | `name`: a tab, a place in the wide window, a pushed page's kind, `now_playing`, `lyrics`, `queue`, `settings`, `carplay` |
| `play_started`, `offline_play_started` | `from` (including `siri`, `widget`), `shuffled` |
| `station_started` | `seed`, `from` (`page`, `tile_menu`, `hero`, `menu`, `autoplay`, `search`, `carplay`, `siri`, `widget`, `play_key`, `dock`, `launcher`; `picker` reserved) |
| `search_used` | `results`, once a search after typing rests 1.5 s |
| `station_page`, `radio_feedback`, `dial_changed`, `track_ended`, `lyrics_shown`, `mix_opened`, `mix_played`, `playlist_created`, `playlist_songs_added`, `favorite_set`, `rating_set`, `setting_changed`, `download_chosen` | see `Stats.swift` |
| `play_on` | `target` (`this_device`, `airplay`, `chromecast`, `upnp`, `jellyfin`, `subsonic_jukebox`) |
| `sleep_timer_set` | `value` |

`lastfm_key` is retired. The widget counts nothing; what it starts, the app
counts with `from` `widget`.

## Never in an event

- What is played, by whom or from where
- Titles, artists, albums, genres, playlist and mix names
- Searches
- Server addresses and names, user names
- The Last.fm key, lyrics, error messages

No crash reports.

## The App Store

`Hemony/Resources/PrivacyInfo.xcprivacy` declares four types, each not
linked, no tracking, purpose Analytics:

- Usage Data › Product Interaction: the counts
- Location › Coarse Location: the place read from the address
- Diagnostics › Other Diagnostic Data: `playback_error` and
  `sign_in_failed` reasons
- Diagnostics › Performance Data: `library_loaded`'s seconds

It also declares UserDefaults reason CA92.1. XcodeGen 2.40.1 and later
copies `.xcprivacy` from `Hemony/` into the bundle.

App Store Connect › App Privacy lists the first two. **Open**: add the two
Diagnostics types at the next submission.

Play On and Sign In with Plex change nothing here.
