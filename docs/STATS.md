# Usage counts (Stats)

Anonymous counts go to the self-hosted OpenPanel at `https://stats.numa.photo`, one POST to `/api/track` each. Code: `Hemony/App/Stats.swift`, every client. An empty `Stats.clientID` sends nothing.

## Rules

1. On by default; no cookie, no id, nothing stored. The server groups a visit by salted hash of address and user agent, and reads country and city. Open: check salt period and that addresses are not stored.
2. Off: Settings › Privacy › Share Anonymous Usage (`AppSettings.shareUsage`), Preferences › Privacy on Linux, or launch argument `-shareUsage NO`. `Stats.track` then returns early. Turning it off sends one last `setting_changed` `share_usage` `off`.
3. Closed list: `Stats.Name`. A new event goes there and here in the same change.
4. Properties are coarse, from fixed lists; numbers go in buckets. Never a title, artist, album, genre, playlist or mix name, search, server address or name, user name, id, lyrics, the Last.fm key or an error message.
5. Every event carries app version, system (user agent), language, device model, time, and `debug` in debug builds. Linux sends model "Linux" and user agent "X11; Linux x86_64".
6. Unsent events wait in memory, 200 at most, lost on quit. `Stats.track` runs on the main actor.
7. No crash reports. The widget counts nothing; what it starts counts with `from` `widget`.

## Sent

Only these (`Stats.sent`):

| Event | Property | Where |
|---|---|---|
| `app_open` | `server`: `jellyfin`, `emby`, `navidrome`, `plex`, `subsonic`, `none` | `AppModel.restore` |
| `sign_in_failed` | `reason`: HemonyKit's `SignInFailure` | OnboardingView, SignInPage (Linux) |
| `playback_error` | `reason`: `network`, `server`, `unsupported`, `other` | `AudioPlayer.itemFailed` |

## In the code, not sent

Values in `Stats.swift`. `screen` names a kind of place (a tab, a pushed page's kind, `now_playing`, `lyrics`, `queue`, `settings`, `carplay`), never its content. `search_used` fires once a search, when typing rests 1.5 s.

## The App Store

`Hemony/Resources/PrivacyInfo.xcprivacy` declares, not linked, no tracking, Analytics: Usage Data › Product Interaction, Location › Coarse Location, Diagnostics › Other Diagnostic Data, Diagnostics › Performance Data; UserDefaults reason CA92.1. App Store Connect lists the first two. Open: add the Diagnostics types at the next submission.
