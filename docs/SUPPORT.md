# Support

How a listener who is stuck reaches help. Most get stuck signing in, so
help starts on the sign-in page. Whether to publish a contact address is
still open.

## Built

- **Help page**: `docs/help.html`,
  <https://simmmmm.github.io/Hemony/help.html>. Covers signing in (port,
  http or https, reverse proxy path, away from home, Tailscale, local
  network permission), Last.fm and downloads.
- **Trouble signing in?** under the sign-in form on every client opens the
  help page at Signing in.
- **Help & Feedback**: Hemony Help, Report a Problem (GitHub issues), Copy
  Diagnostic Info.
  - iPhone, iPad: Settings › About.
  - Mac: the Help menu.
  - Linux: Help (F1) in the primary menu. About Hemony has Website, Support
    Questions, Report an Issue and Troubleshooting.
- **Copy Diagnostic Info**, also on the sign-in page, copies:

  ```
  Hemony 1.3 (163)
  Client: iPhone
  System: Version 18.1 (Build 22B83)
  Server: Jellyfin 10.11.0
  Enhance Radio: on
  ```

  Never the server's address or name, the user, a token, the device name or
  anything from the library. `AccountCheck` enforces that.
- **`Support.contact`** in `Hemony/App/Support.swift` is empty. Set it to
  an address or URL and every client shows a Contact Support entry.

## Options

| | Personal address shown | User needs | Public | Spam | Cost |
|---|---|---|---|---|---|
| GitHub Issues | no | a GitHub account | yes | GitHub's filters | free |
| Support address | no, an alias | an email app | no | replace the alias | free to ~1 euro a month |
| In-app form | no | nothing | no | ours to handle | hours to build, plus a server |

**GitHub Issues** works today. Issue templates can ask for the diagnostic
info. Many listeners have no GitHub account, and anything pasted there is
public.

**Support address**: `hemony@` or `support@` on the project's domain,
forwarding to a private inbox, or an alias from SimpleLogin, Addy.io or
iCloud's Hide My Email. When spam finds it, make a new one and change the
constant. Replies keep the private address hidden only through
SimpleLogin, Addy.io or a mailbox on the project's domain; a plain forward
shows it.

**In-app form**: posts to an endpoint the project runs (beside OpenPanel,
Formspree, or GitHub's API through a server, since a token cannot ship in
the app). It needs a form on four clients, a server, and spam limits. A
reply needs the listener's email, so `PRIVACY.md` and the App Store
privacy answers would add Contact Info.

## App Store

A Support URL is required for the iPhone and Mac listings and must lead to
help. Today it is `https://github.com/simmmmm/Hemony` (`RELEASE.md`). The
help page is better once on main. App Review sees the developer's contact
details; the store never shows them. Only traders under the Digital
Services Act have an address and phone shown, and Hemony's developer is
listed as not a trader.

## Other players

Finamp, Feishin and Amperfy use GitHub Issues and Discussions, some with
Discord or Matrix. Symfonium (paid) has a forum and in-app feedback. None
of the open-source players shows an email address (checked 23 November
2026).

## Recommendation

1. **Help page first, GitHub Issues for bugs, an alias address for the
   rest.** Create `hemony@` on the project's domain or a SimpleLogin alias,
   put it in `Support.contact`, and point the App Store Support URL at the
   help page. Free, shows nothing personal, ten minutes.
2. **GitHub only**, as now. Leaves out listeners without a GitHub account,
   often the ones who cannot sign in.

Not now: the in-app form, unless email outgrows answering by hand.

## Open

- Option 1 or 2, and which address.
- Whether the App Store Support URL becomes the help page.
- Whether the site's own address should serve the help page. Today only
  the front page is served there, so the apps link to github.io and the
  site's visit count (OpenPanel project "Jukebox site") misses the page.
