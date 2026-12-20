# Support

Most listeners get stuck signing in, so help starts there.

## Where help is

- Help page: `docs/help.html`, <https://simmmmm.github.io/Hemony/help.html>. Port, http or https, reverse proxy path, away from home, Tailscale, local network permission, Last.fm, downloads.
- Trouble signing in? under the sign-in form on every client opens the help page at Signing in.
- Help & Feedback (Hemony Help, Report a Problem on GitHub issues, Copy Diagnostic Info): Settings › About on iPhone and iPad, the Help menu on Mac, Help (F1) in the primary menu on Linux.
- Copy Diagnostic Info, also on the sign-in page:

  ```
  Hemony 1.3 (163)
  Client: iPhone
  System: Version 18.1 (Build 22B83)
  Server: Jellyfin 10.11.0
  Enhance Radio: on
  ```

  Never the server's address or name, the user, a token, the device name or library content (`AccountCheck` enforces it).
- `Support.contact` in `Hemony/App/Support.swift` is empty. Set an address or URL and every client shows Contact Support.

## App Store

The Support URL is `https://github.com/simmmmm/Hemony`. The store shows no developer contact; Hemony is listed as not a trader under the Digital Services Act.

## Open

- A contact address: an alias (SimpleLogin or a project-domain mailbox) in `Support.contact`, or GitHub Issues only. An in-app form would add Contact Info to the privacy label.
- Whether the Support URL becomes the help page.
- Serving the help page from the site's own address, so its visit count sees it.
