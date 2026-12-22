// Signing in: the server's address, a user name and a password, on one
// page. JukeboxKit finds what is at the address (Jellyfin, Navidrome or
// another Subsonic server) and signs in to it; a server that takes an API
// key instead of a password is asked for that in the same field (a Plex
// server's token too), or given one with Use an API Key and the server's
// own help to make it, as on the Mac. Under Sign In, Sign In with Plex: plex.tv in the
// browser, for Plex's people, who seldom know their server's address.
// The same page adds an account to those kept (the primary menu's or
// Preferences' Add Account): over the signed-in window, with Cancel.
// Use Quick Connect under Sign In where the Jellyfin at the address has it
// on (the server is asked once the address is left or the typing pauses,
// and its mark shows at the address's end), as on the Mac.

import CAdw
import CGlue
import Foundation
import JukeboxKit

enum SignInPage {
    /// The address, the user name and Use Quick Connect: the screenshot
    /// walk's too (Shots).
    static var address: Widget!
    static var user: Widget!
    static var quickConnect: Widget!
    private static var password: Widget!
    private static var cancel: Widget!
    /// "No server yet?": for whoever came without a server, so not while
    /// an account is added.
    private static var isNewcomer = true
    /// The help's words, links in one label (`setHelp`).
    private static var help: Widget!

    /// Add Account: the address stays (often the same server, another
    /// user), the user name and the password are typed afresh, and Cancel
    /// goes back to the window.
    static func prepareForAnother() {
        gtk_editable_set_text(ptr(user), "")
        gtk_editable_set_text(ptr(password), "")
        showsCancel(true)
    }

    /// Only while an account is being added.
    static func showsCancel(_ shown: Bool) {
        cancel.isVisible = shown
        isNewcomer = !shown
        setHelp()
    }

    /// The help's words on one line, "No server yet? · Trouble signing in?
    /// · Copy Diagnostic Info", wrapping between them only (a phrase's own
    /// spaces do not break) where the window is narrow: one label of links,
    /// so the page fits a 900 high window. "No server yet?" for a newcomer;
    /// "Copied" for a moment after copying, as the Mac's.
    private static func setHelp(copied: Bool = false) {
        let links = (isNewcomer ? [("no-server", "No server yet?")] : [])
            + [("trouble", "Trouble signing in?"), ("copy", copied ? "Copied" : "Copy Diagnostic Info")]
        let markup = links.map { "<a href=\"\($0.0)\">\($0.1.replacingOccurrences(of: " ", with: "\u{00A0}"))</a>" }
        gtk_label_set_markup(ptr(help), markup.joined(separator: " · "))
    }

    /// A help link followed (`followLink`).
    fileprivate static func follow(_ link: String) {
        switch link {
        case "no-server": explainServers()
        case "trouble": Help.open(Support.signInHelp)
        case "copy":
            Help.copyDiagnostics()
            setHelp(copied: true)
            Task {
                try? await Task.sleep(for: .seconds(2))
                setHelp()
            }
        default: break
        }
    }

    static func make() -> Widget {
        let address = adw_entry_row_new()!
        Self.address = address
        adw_preferences_row_set_title(ptr(address), "Server Address")
        // The server found at the address as it is typed, at the row's end,
        // in its own colours as a card number's brand shows (ServerWords.logo),
        // fading in; named for Orca. The Mac's RecognisedMark.
        let logo = gtk_image_new()!
        gtk_image_set_pixel_size(ptr(logo), 22)
        let recognised = gtk_revealer_new()!
        gtk_revealer_set_transition_type(ptr(recognised), GTK_REVEALER_TRANSITION_TYPE_CROSSFADE)
        gtk_revealer_set_child(ptr(recognised), logo)
        adw_entry_row_add_suffix(ptr(address), recognised.align(vertical: GTK_ALIGN_CENTER))
        recognised.isVisible = false
        let user = adw_entry_row_new()!
        Self.user = user
        adw_preferences_row_set_title(ptr(user), "User Name")
        let password = adw_password_entry_row_new()!
        Self.password = password
        adw_preferences_row_set_title(ptr(password), "Password")
        let group = adw_preferences_group_new()!
        for row in [address, user, password] { adw_preferences_group_add(ptr(group), row) }

        let message = label("", lines: 0)
        message.isVisible = false
        var isBusy = false
        var signIn: Widget!
        // Declared before submit, which asks them: Enter in a row starts no
        // second sign-in while Plex or Quick Connect waits.
        var plexTask: Task<Void, Never>?
        var quickTask: Task<Void, Never>?
        // The way in to what answered at `askedAt` (asked once the address
        // is left, or by Sign In): what it offers besides a password shows
        // under Sign In, as on the Mac.
        var found: (any ServerSignIn)?
        var askedAt = ""
        var needsKey = false
        /// Where the server says to make a key (OpenSubsonic's `helpUrl`).
        var keyHelp: URL?
        var quick: Widget!
        var keyToggle: Widget!
        var keyHelpButton: Widget!

        func text(_ row: Widget) -> String {
            String(cString: gtk_editable_get_text(ptr(row))).trimmingCharacters(in: .whitespaces)
        }

        func say(_ text: String) {
            setText(message, text)
            message.isVisible = true
        }

        /// What the server at the address offers, as the Mac's wide form:
        /// Quick Connect, a key instead of the password and where to make
        /// one; the key's row without the user name.
        func showWays() {
            let isPlex = found?.server.kind == .plex
            // Plex's own word for its key (X-Plex-Token).
            adw_preferences_row_set_title(ptr(password), needsKey ? (isPlex ? "Token" : "API Key") : "Password")
            user.isVisible = !needsKey
            quick.isVisible = !needsKey && (found as? any QuickConnectSignIn) != nil
            keyToggle.isVisible = (found as? any APIKeySignIn) != nil
            gtk_button_set_label(ptr(keyToggle), needsKey ? "Use a Password Instead" : isPlex ? "Use a Token" : "Use an API Key")
            gtk_button_set_label(ptr(keyHelpButton), isPlex ? "How to Find a Token" : "How to Make a Key")
            keyHelpButton.isVisible = needsKey && (keyHelp != nil || isPlex)
            if let kind = found?.server.kind, let file = logoFile(ServerWords.logo(kind)) {
                gtk_image_set_from_file(ptr(logo), file)
                jb_accessible_label(logo, kind.displayName)
                recognised.isVisible = true
                gtk_revealer_set_reveal_child(ptr(recognised), 1)
            } else {
                // A crossfading revealer keeps its child's room when closed:
                // hidden, so the row's pencil lines up with the others'.
                gtk_revealer_set_reveal_child(ptr(recognised), 0)
                recognised.isVisible = false
            }
        }

        /// The key's row instead of the password's: chosen, or because the
        /// server takes no tokens made from a password (needsAPIKey). Another
        /// address, or the page shown again (after a sign-out, for Add
        /// Account), is the password's again, as the Mac's.
        func setKeyMode(_ on: Bool) {
            if on != needsKey {
                needsKey = on
                gtk_editable_set_text(ptr(password), "")
            }
            showWays()
        }

        // While signing in a spinner in Sign In, as the Mac's and the
        // iPhone's (OnboardingButtonLabel): a name that answers nowhere
        // waits up to 30 s. The words stay in the stack, so the button keeps
        // its width; text-button keeps libadwaita's look for words.
        let words = gtk_label_new("Sign In")!
        let spinner = gtk_spinner_new()!
        let face = gtk_stack_new()!
        gtk_stack_add_child(ptr(face), words)
        gtk_stack_add_child(ptr(face), spinner)
        func setBusy(_ busy: Bool) {
            isBusy = busy
            signIn.isSensitive = !busy
            keyToggle.isSensitive = !busy
            gtk_spinner_set_spinning(ptr(spinner), busy ? 1 : 0)
            gtk_stack_set_visible_child(ptr(face), busy ? spinner : words)
            jb_accessible_label(signIn, busy ? "Signing In" : "Sign In")
        }

        func submit() {
            guard !isBusy, plexTask == nil, quickTask == nil else { return }
            // The password as typed, spaces and all, as the Mac sends it;
            // only a key is trimmed (pasted with a space or a line break).
            let typed = text(address)
            let name = text(user)
            let secret = String(cString: gtk_editable_get_text(ptr(password)))
            let withKey = needsKey
            guard !typed.isEmpty else {
                say("Type your server's address, such as music.example.com.")
                return
            }
            setBusy(true)
            message.isVisible = false
            Task {
                defer { setBusy(false) }
                var step = SignInFailure.Step.address
                var kind: ServerKind?
                do {
                    // Found already as it was typed: not asked twice.
                    let server: DetectedServer
                    if askedAt == typed, let known = found?.server {
                        server = known
                    } else {
                        server = try await app.detectServer(at: typed)
                    }
                    step = withKey ? .apiKey : .password
                    kind = server.kind
                    guard await mayGoInsecure(to: server.url) else {
                        say(SignInFailure(MusicServerError.passwordNeedsHTTPS, step: step).message)
                        return
                    }
                    let way = app.signIn(to: server)
                    if text(address) == typed {
                        found = way
                        askedAt = typed
                        showWays()
                    }
                    let credentials: ServerCredentials
                    if withKey, let keySignIn = way as? any APIKeySignIn {
                        credentials = try await keySignIn.signIn(apiKey: secret.trimmingCharacters(in: .whitespacesAndNewlines))
                    } else {
                        credentials = try await Self.signInAsking(way, username: name, password: secret)
                    }
                    Stats.track(.signedIn, ["server": Stats.server(credentials.kind)])
                    gtk_editable_set_text(ptr(password), "")
                    await app.signIn(credentials)
                } catch {
                    Stats.track(.signInFailed, ["reason": Stats.signInFailure(error)])
                    if case let .needsAPIKey(help)? = error as? MusicServerError {
                        if let help { keyHelp = help }
                        setKeyMode(true)
                    }
                    // The Mac's and the iPhone's words (JukeboxKit's SignInFailure).
                    let first = MusicServers.candidateAddresses(for: typed).first
                    say(SignInFailure(error, step: step, address: first, typed: typed, server: kind).message)
                }
            }
        }

        signIn = button("", "suggested-action", "page-button") { submit() }.align(horizontal: GTK_ALIGN_CENTER)
        gtk_button_set_child(ptr(signIn), face)
        // After the child: GTK takes text-button off a button given a widget.
        signIn.css("text-button")
        jb_accessible_label(signIn, "Sign In")
        for row in [address, user, password] { on(raw(row), "entry-activated") { submit() } }

        // A key instead of the password where the server takes one, and
        // where to make it, as the Mac's: "Use an API Key" and back.
        keyToggle = button("Use an API Key", "flat", "accent", "word") {
            message.isVisible = false
            setKeyMode(!needsKey)
            gtk_widget_grab_focus(password)
        }.align(horizontal: GTK_ALIGN_CENTER)
        keyHelpButton = button("How to Make a Key", "flat", "accent", "word") {
            if let url = keyHelp ?? (found?.server.kind == .plex ? PlexSignIn.tokenHelp : nil) { openInBrowser(url) }
        }.align(horizontal: GTK_ALIGN_CENTER)
        keyToggle.isVisible = false
        keyHelpButton.isVisible = false

        // Sign In with Plex: plex.tv's page in the default browser, so the
        // password goes to Plex and never to Hemony, while the kit asks
        // plex.tv every 2 s whether it is done (PlexAccount; docs/SERVERS.md
        // "Plex"). Then the account's server: the one at the address typed,
        // the only one, or the one chosen. The same button again cancels.
        var plex: Widget!
        func plexDone() {
            plexTask = nil
            gtk_button_set_label(ptr(plex), "Sign In with Plex")
            signIn.isSensitive = true
        }
        func signInWithPlex() {
            if let running = plexTask {
                running.cancel()
                message.isVisible = false
                return plexDone()
            }
            guard !isBusy else { return }
            let typed = text(address)
            gtk_button_set_label(ptr(plex), "Cancel")
            signIn.isSensitive = false
            message.isVisible = false
            plexTask = Task {
                do {
                    let atAddress = typed.isEmpty ? nil : try? await app.detectServer(at: typed)
                    let typedServer = atAddress?.kind == .plex ? atAddress : nil
                    let account = PlexAccount(identity: app.identity)
                    let pin = try await account.start()
                    openInBrowser(pin.authURL)
                    say("Sign in to Plex in your browser. Hemony waits here.")
                    let token = try await account.token(for: pin)
                    var servers = try await account.servers(token: token)
                    if let typedServer { servers = servers.filter { $0.id == typedServer.id } }
                    guard !servers.isEmpty else {
                        say(typedServer.map { "This Plex account cannot play from \($0.name)." }
                            ?? "This Plex account has no server to play from yet.")
                        return plexDone()
                    }
                    guard let chosen = servers.count == 1 ? servers[0] : await choose(servers) else {
                        message.isVisible = false
                        return plexDone()
                    }
                    let credentials = try await account.signIn(to: chosen, accountToken: token,
                                                               preferring: typedServer?.url)
                    plexDone()
                    message.isVisible = false
                    Stats.track(.signedIn, ["server": Stats.server(credentials.kind), "method": "plex_pin"])
                    await app.signIn(credentials)
                } catch {
                    guard !Task.isCancelled else { return }
                    plexDone()
                    Stats.track(.signInFailed, ["reason": Stats.signInFailure(error)])
                    // The Mac's words (OnboardingView's PlexSignInButton): no
                    // name or password was typed, so not theirs on a 401.
                    switch error as? MusicServerError {
                    // plex.tv forgets a sign-in after 30 minutes.
                    case .notFound?: say("The sign-in at Plex took too long. Sign in with Plex again.")
                    case .unauthorized?: say("Plex did not accept this sign-in. Sign in with Plex again.")
                    default: say(error.localizedDescription)
                    }
                }
            }
        }
        plex = button("Sign In with Plex", "flat", "accent", "word") { signInWithPlex() }.align(horizontal: GTK_ALIGN_CENTER)

        // Quick Connect: a code typed into another signed-in Jellyfin app,
        // so no password is typed here. Offered only where the server said
        // it has it on (`/QuickConnect/Enabled`, asked by the kit's detect
        // as the address is left); the same button cancels the wait.
        let code = label("", "title-1", "numeric", selectable: true).align(horizontal: GTK_ALIGN_CENTER)
        code.isVisible = false
        func quickDone() {
            quickTask = nil
            code.isVisible = false
            gtk_button_set_label(ptr(quick), "Use Quick Connect")
            signIn.isSensitive = true
            plex.isSensitive = true
        }
        func useQuickConnect() {
            if let running = quickTask {
                running.cancel()
                message.isVisible = false
                return quickDone()
            }
            guard !isBusy, plexTask == nil, let way = found as? any QuickConnectSignIn else { return }
            gtk_button_set_label(ptr(quick), "Cancel")
            signIn.isSensitive = false
            plex.isSensitive = false
            say("Asking \(way.server.name) for a code…")
            quickTask = Task {
                // The session's token goes over the same plain http.
                guard await mayGoInsecure(to: way.server.url) else {
                    quickDone()
                    return say(SignInFailure(MusicServerError.passwordNeedsHTTPS, step: .quickConnect).message)
                }
                do {
                    var state = try await way.quickConnectStart()
                    try Task.checkCancellation()
                    setText(code, state.code)
                    // Read digit by digit, as it is typed.
                    jb_accessible_label(code, state.code.map(String.init).joined(separator: " "))
                    code.isVisible = true
                    say("Enter this code in another Jellyfin app: Settings › Quick Connect. Hemony waits here.")
                    // The server says nothing by itself: asked every 3 s,
                    // as on the iPhone, for the few minutes a code lives.
                    while !state.isAuthenticated {
                        try await Task.sleep(for: .seconds(3))
                        state = try await way.quickConnectState(secret: state.secret)
                    }
                    let credentials = try await way.signIn(quickConnectSecret: state.secret)
                    try Task.checkCancellation()
                    quickDone()
                    message.isVisible = false
                    Stats.track(.signedIn, ["server": Stats.server(credentials.kind), "method": "quick_connect"])
                    await app.signIn(credentials)
                } catch {
                    guard !Task.isCancelled else { return }
                    quickDone()
                    Stats.track(.signInFailed, ["reason": Stats.signInFailure(error, quickConnect: true)])
                    // The Mac's words.
                    say(SignInFailure(error, step: .quickConnect).message)
                }
            }
        }
        quick = button("Use Quick Connect", "flat", "accent", "word") { useQuickConnect() }.align(horizontal: GTK_ALIGN_CENTER)
        Self.quickConnect = quick
        quick.isVisible = false
        // The address left: asked now, quietly (Sign In says what went
        // wrong), so Quick Connect shows only for a server that has it.
        // Asked too once the typing pauses (0.6 s), so the server's mark
        // shows at the row's end as it is typed, the Mac's way. No name,
        // password or token goes with it, and no question about plain http
        // (only signing in asks that); nothing found says nothing.
        func recognise(_ typed: String) async {
            guard !typed.isEmpty, typed != askedAt,
                  !MusicServers.candidateAddresses(for: typed).isEmpty else { return }
            askedAt = typed
            let detected = try? await app.detectServer(at: typed)
            guard !Task.isCancelled, text(address) == typed else { return }
            found = detected.map { app.signIn(to: $0) }
            showWays()
        }
        let leaving = gtk_event_controller_focus_new()!
        on(leaving, "leave") { Task { await recognise(text(address)) } }
        gtk_widget_add_controller(address, ptr(leaving))
        // Another address: what the last one offered no longer holds, the
        // key's row with it; the pause before asking starts again.
        var pause: Task<Void, Never>?
        on(raw(address), "changed") {
            pause?.cancel()
            guard quickTask == nil, text(address) != askedAt else { return }
            askedAt = ""
            found = nil
            keyHelp = nil
            setKeyMode(false)
            let typed = text(address)
            guard ServerWords.looksLikeAddress(typed) else { return }
            pause = Task {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                await recognise(typed)
            }
        }

        // One centred column, as GNOME's own welcome and status pages
        // (AdwStatusPage) and the iPhone have it: the mark, the name, the
        // fact, the note and the buttons on one axis, the rows the
        // column's width. Centred is what the platform does here (tells.md
        // 8), and the same on every client.
        let title = label("Hemony", "serif", "page-title")
        let fact = label("Music from your Jellyfin, Emby, Plex, Navidrome or other Subsonic server.", "fact", lines: 0)
        // Under it, the same servers in their own marks.
        let marks = serverMarks()
        for line in [title, fact, message] {
            gtk_label_set_xalign(ptr(line), 0.5)
            gtk_label_set_justify(ptr(line), GTK_JUSTIFY_CENTER)
        }
        // Help where it is needed first, as people already need it at
        // sign-in. Quiet words under the buttons (Help.swift).
        let help = label("", "t13", "fact", "help-links", lines: 0)
        gtk_label_set_wrap_mode(ptr(help), PANGO_WRAP_WORD)
        gtk_label_set_xalign(ptr(help), 0.5)
        gtk_label_set_justify(ptr(help), GTK_JUSTIFY_CENTER)
        g_signal_connect_data(raw(help), "activate-link", unsafeBitCast(followLink, to: GCallback.self),
                              nil, nil, GConnectFlags(rawValue: 0))
        Self.help = help
        setHelp()
        let actions = vbox(spacing: 8, [signIn, quick, keyToggle, keyHelpButton, plex, help])
        let column = vbox(spacing: 24, [markTile(), title, fact] + (marks.map { [$0] } ?? []) + [group, code, message, actions]).margins(24)
        gtk_widget_set_valign(column, GTK_ALIGN_CENTER)
        let clamp = adw_clamp_new()!
        adw_clamp_set_maximum_size(ptr(clamp), 420)
        adw_clamp_set_child(ptr(clamp), column)
        let toolbar = adw_toolbar_view_new()!
        let header = adw_header_bar_new()!
        // Adding an account, over the window signed in: back to it.
        let cancel = button("Cancel") { MainWindow.cancelAddAccount() }
        cancel.isVisible = false
        Self.cancel = cancel
        adw_header_bar_pack_start(ptr(header), cancel)
        adw_toolbar_view_add_top_bar(ptr(toolbar), header)
        // Scrolls where the window is too low for the column (400×800 with
        // Quick Connect and the help's words): nothing is cut off.
        adw_toolbar_view_set_content(ptr(toolbar), scrolled(clamp))
        // Shown again, after a sign-out or for Add Account: the password's
        // row, whatever the last server asked for.
        on(raw(toolbar), "map") { setKeyMode(false) }
        return toolbar
    }

    /// The servers Hemony plays from, in their own marks as the website
    /// shows them (docs/index.html), and grey as there (`.server-marks`,
    /// Style.swift), so a visitor knows "this is for my Jellyfin" at a
    /// glance. The Mac's ServerMarks.
    /// Nil, and no row, where the files are not found.
    private static func serverMarks() -> Widget? {
        guard serversFolder() != nil else { return nil }
        let marks = ["Jellyfin", "Emby", "Plex", "Navidrome", "Subsonic"]
        return hbox(spacing: 24, marks.compactMap { mark in
            guard let file = logoFile(mark) else { return nil }
            // The site's 28, Subsonic's wider mark within it.
            let image = gtk_image_new_from_file(file)!
            gtk_image_set_pixel_size(ptr(image), 28)
            jb_accessible_label(image, mark)
            return image
        }).align(horizontal: GTK_ALIGN_CENTER).css("server-marks")
    }

    /// The file of a server's mark by its name (ServerWords.logo): the
    /// website's, an SVG but for Subsonic's.
    static func logoFile(_ name: String) -> String? {
        serversFolder().map { "\($0)/\(name.lowercased()).\(name == "Subsonic" ? "png" : "svg")" }
    }

    /// Where the marks are (docs/brand/servers, the website's): installed
    /// in <data dir>/jukebox/servers (the Flatpak's /app/share, the
    /// AppImage's usr/share, dev/linux-install.sh's ~/.local/share), else
    /// the checkout's own above a debug build (the screenshot walk's).
    private static func serversFolder() -> String? {
        var folders = [String(cString: g_get_user_data_dir())]
        if var dirs = g_get_system_data_dirs() {
            while let dir = dirs.pointee {
                folders.append(String(cString: dir))
                dirs += 1
            }
        }
        folders = folders.map { $0 + "/jukebox/servers" }
        if let exe = try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe") {
            var up = URL(fileURLWithPath: exe)
            for _ in 0..<5 {
                up.deleteLastPathComponent()
                folders.append(up.path + "/docs/brand/servers")
            }
        }
        return folders.first { FileManager.default.fileExists(atPath: $0 + "/subsonic.png") }
    }

    /// "No server yet?": what a music server is, and where to get one, for
    /// the many who open Hemony and go no further than the sign-in. The
    /// Mac's words (NoServerView), in
    /// GNOME's alert; the links open in the browser.
    static func explainServers() {
        let dialog = adw_alert_dialog_new("No Server Yet?", nil)!
        adw_alert_dialog_set_body_use_markup(ptr(dialog), 1)
        adw_alert_dialog_set_body(ptr(dialog), "Hemony plays music from your own music server: a program that runs on your computer or NAS and holds your music files. <a href=\"https://jellyfin.org\">Jellyfin</a> and <a href=\"https://www.navidrome.org\">Navidrome</a> are free, and Plex and Emby work too.")
        adw_alert_dialog_add_response(ptr(dialog), "close", "Close")
        adw_alert_dialog_set_close_response(ptr(dialog), "close")
        adw_dialog_present(ptr(dialog), MainWindow.window)
    }

    /// The default browser, through GTK (the desktop portal in a Flatpak).
    private static func openInBrowser(_ url: URL) {
        let launcher = gtk_uri_launcher_new(url.absoluteString)
        gtk_uri_launcher_launch(launcher, ptr(MainWindow.window), nil, nil, nil)
        g_object_unref(UnsafeMutableRawPointer(launcher))
    }

    /// "This Server Isn't Secure", asked once per address before a password
    /// or a key goes over plain http away from home: GNOME's alert, Cancel
    /// the default, Sign In Anyway in the destructive red. The same words
    /// as the Mac's alert (JukeboxKit's InsecureServerWords); the answer
    /// kept by PlainHTTPConsent. Plain http servers are allowed, behind a
    /// clear warning.
    static func mayGoInsecure(to url: URL) async -> Bool {
        let consent = PlainHTTPConsent()
        // Off the main loop: whether the device is on the address's network
        // may wait on DNS or mDNS.
        guard await Task.detached(operation: { consent.mustAsk(url) }).value else { return true }
        let yes = await askInsecure()
        if yes {
            consent.accept(url)
            Stats.track(.insecureAccepted)
        } else {
            Stats.track(.signInFailed, ["reason": "needs_https"])
        }
        return yes
    }

    /// A sign-in with the password that asks "This Server Gets Your
    /// Password" (the Mac's words, JukeboxKit's PasswordItselfWords) when
    /// the server takes nothing else, over https too, and tries once more
    /// after Sign In Anyway. Cancel: `passwordItself`, said as a failure.
    static func signInAsking(_ way: any ServerSignIn, username: String, password: String) async throws -> ServerCredentials {
        do {
            return try await way.signIn(username: username, password: password)
        } catch MusicServerError.passwordItself {
            guard await askInsecure(title: PasswordItselfWords.title,
                                    body: PasswordItselfWords.message(for: way.server.url)) else {
                throw MusicServerError.passwordItself
            }
            PlainHTTPConsent().acceptPasswordItself(way.server.url)
            return try await way.signIn(username: username, password: password)
        }
    }

    /// The alert alone, for the screenshot walk too (Shots).
    static func askInsecure(title: String = InsecureServerWords.title,
                            body: String = InsecureServerWords.body) async -> Bool {
        await withCheckedContinuation { continuation in
            let dialog = adw_alert_dialog_new(title, body)!
            adw_alert_dialog_add_response(ptr(dialog), "cancel", InsecureServerWords.cancel)
            adw_alert_dialog_add_response(ptr(dialog), "anyway", InsecureServerWords.signInAnyway)
            adw_alert_dialog_set_response_appearance(ptr(dialog), "anyway", ADW_RESPONSE_DESTRUCTIVE)
            adw_alert_dialog_set_default_response(ptr(dialog), "cancel")
            adw_alert_dialog_set_close_response(ptr(dialog), "cancel")
            on(raw(dialog), "response", argument: { response in
                let id = response.map { String(cString: $0.assumingMemoryBound(to: CChar.self)) }
                continuation.resume(returning: id == "anyway")
            })
            adw_dialog_present(ptr(dialog), MainWindow.window)
        }
    }

    /// Which of the account's servers, when it has more than one: GNOME's
    /// alert, a response a server. Nil when closed.
    private static func choose(_ servers: [PlexAccount.Server]) async -> PlexAccount.Server? {
        await withCheckedContinuation { continuation in
            let dialog = adw_alert_dialog_new("Which Plex Server?", nil)!
            adw_alert_dialog_add_response(ptr(dialog), "cancel", "Cancel")
            for (i, server) in servers.enumerated() {
                adw_alert_dialog_add_response(ptr(dialog), "\(i)", menuLabel(server.name))
            }
            adw_alert_dialog_set_response_appearance(ptr(dialog), "0", ADW_RESPONSE_SUGGESTED)
            adw_alert_dialog_set_close_response(ptr(dialog), "cancel")
            on(raw(dialog), "response", argument: { response in
                let id = response.map { String(cString: $0.assumingMemoryBound(to: CChar.self)) }
                continuation.resume(returning: id.flatMap(Int.init).map { servers[$0] })
            })
            adw_dialog_present(ptr(dialog), MainWindow.window)
        }
    }

    /// The welcome's picture above Hemony's name, as the Mac's and the
    /// iPhone's (WelcomeSleeve): the mark on its sleeve with the record half
    /// out, 240 wide, never lit, as the welcome plays nothing. Built up as
    /// the Mac's is, a jukebox switched on: close on the mark, the outer
    /// ring on, then the two middle ones, then the innermost; drawn back to
    /// the whole sleeve, and the record slides out. Each time the welcome shows; at rest when an account is added,
    /// which is no first sight, and where GNOME asks for no animations
    /// (gtk-enable-animations off: an AdwAnimation ends at once).
    private static func markTile() -> Widget {
        // Drawn with room around it for the sleeve's and the record's
        // shadows, which the picture's own edge cut off square.
        let width = 240.0, height = 160.0, room = 32.0
        let area = gtk_drawing_area_new()!.size(width: Int32(width + 2 * room), height: Int32(height + 2 * room))
            .align(horizontal: GTK_ALIGN_CENTER)
        let build = WelcomeBuild(area: area, width: width, room: room)
        gtk_drawing_area_set_draw_func(ptr(area), { _, cr, _, _, data in
            guard let cr, let data else { return }
            MainActor.assumeIsolated { Unmanaged<WelcomeBuild>.fromOpaque(data).takeUnretainedValue().draw(cr) }
        }, Unmanaged.passRetained(build).toOpaque(), { data in
            guard let data else { return }
            Unmanaged<WelcomeBuild>.fromOpaque(data).release()
        })
        on(area, "map") { build.start(animated: !cancel.isVisible) }
        return area
    }
}

/// The help's links (SignInPage.setHelp) are Hemony's own: followed
/// here, and true so GTK opens nothing itself.
private let followLink: @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?,
                                        UnsafeMutableRawPointer?) -> gboolean = { _, uri, _ in
    guard let uri else { return 1 }
    let link = String(cString: uri)
    MainActor.assumeIsolated { SignInPage.follow(link) }
    return 1
}

/// The welcome's build-up with the Mac's WelcomeSleeve's stages and timing.
@MainActor
private final class WelcomeBuild {
    /// 1 the outer ring on, 2 the middle two, 3 the innermost, 4 drawn back to
    /// the whole sleeve, 5 the record out: each step's wait after the one
    /// before it began, how long it moves, and how (SwiftUI's easeOut and
    /// easeInOut, as libadwaita's cubic ones).
    static let steps: [(wait: Double, duration: Double, easing: AdwEasing)] = [
        (0.2, 0.9, ADW_EASE_OUT_CUBIC),
        (0.8, 0.8, ADW_EASE_OUT_CUBIC),
        (0.7, 0.45, ADW_EASE_OUT_CUBIC),
        (0.7, 1.1, ADW_EASE_IN_OUT_CUBIC),
        (0.8, 1.0, ADW_EASE_OUT_CUBIC),
    ]
    /// When each step begins, and when the last has ended (4.2 s).
    static let starts = steps.indices.map { i in steps[...i].reduce(0) { $0 + $1.wait } }
    static let end = starts.last! + steps.last!.duration

    let area: Widget, width: Double, room: Double
    /// Seconds since the welcome showed; at rest until it starts.
    var time = WelcomeBuild.end
    var animation: OpaquePointer?
    /// The record and the sleeve's card, drawn once for the screen's scale:
    /// the shadows' blur is too slow for every frame.
    var layers: (scale: Double, record: OpaquePointer, sleeve: OpaquePointer)?

    init(area: Widget, width: Double, room: Double) {
        self.area = area; self.width = width; self.room = room
    }

    func start(animated: Bool) {
        if animation == nil {
            // The time itself, linear: each step eases its own part of it.
            let target = adw_callback_animation_target_new({ value, data in
                guard let data else { return }
                MainActor.assumeIsolated {
                    let build = Unmanaged<WelcomeBuild>.fromOpaque(data).takeUnretainedValue()
                    build.time = value
                    gtk_widget_queue_draw(build.area)
                }
            }, Unmanaged.passUnretained(self).toOpaque(), nil)
            animation = OpaquePointer(adw_timed_animation_new(area, 0, Self.end, guint(Self.end * 1000), target))
            adw_timed_animation_set_easing(ptr(animation!), ADW_LINEAR)
        }
        guard animated else {
            adw_animation_skip(ptr(animation!))
            return
        }
        adw_animation_reset(ptr(animation!))
        adw_animation_play(ptr(animation!))
    }

    /// How far step `n` (1 to 5) has come, eased, 0 to 1.
    func reached(_ n: Int) -> Double {
        let step = Self.steps[n - 1]
        let linear = min(1, max(0, (time - Self.starts[n - 1]) / step.duration))
        return adw_easing_ease(step.easing, linear)
    }

    func draw(_ cr: OpaquePointer) {
        let scale = Screen.shared.scale
        if layers?.scale != scale {
            if let old = layers { cairo_surface_destroy(old.record); cairo_surface_destroy(old.sleeve) }
            layers = nil
            guard let record = Draw.welcomeLayer(scale: scale, width: width, room: room, record: true),
                  let sleeve = Draw.welcomeLayer(scale: scale, width: width, room: room, record: false) else { return }
            layers = (scale, record, sleeve)
        }
        guard let layers else { return }
        let u = width / 300, height = width * 2 / 3
        let drawBack = reached(4), out = reached(5)
        cairo_translate(cr, room, room)
        cairo_push_group(cr)
        // Close: 2.4 times as large about the sleeve's centre, (110, 100)
        // of the 300 by 200 picture, so the mark stays in the middle,
        // drawing back to the whole picture.
        let zoom = 2.4 + (1 - 2.4) * drawBack, anchor = (x: 110 * u, y: height / 2)
        cairo_translate(cr, anchor.x, anchor.y)
        cairo_scale(cr, zoom, zoom)
        cairo_translate(cr, -anchor.x, -anchor.y)
        // The record behind the sleeve, wholly, until it slides out (from
        // 24 to 122 of the 300 units).
        if out > 0 {
            cairo_set_source_surface(cr, layers.record, -room - (1 - out) * 98 * u, -room)
            cairo_paint_with_alpha(cr, out)
        }
        // The sleeve only as the mark draws back: first the mark alone on
        // the page, then the sleeve round it, then the record.
        if drawBack > 0 {
            cairo_set_source_surface(cr, layers.sleeve, -room, -room)
            cairo_paint_with_alpha(cr, drawBack)
        }
        // On the sleeve the dark ground's colours; before it, on the page,
        // the page's own.
        let dark = adw_style_manager_get_dark(adw_style_manager_get_default()) != 0
        Draw.welcomeMark(cr, width: width, outer: reached(1), inner: reached(2), core: reached(3),
                         onDark: dark || drawBack > 0.5)
        cairo_pop_group_to_source(cr)
        // Close, the mark runs past the picture's top and bottom: it fades
        // out at both rather than end on a line, which would read as a box.
        let fade = cairo_pattern_create_linear(0, 0, 0, height)!
        cairo_pattern_add_color_stop_rgba(fade, 0, 0, 0, 0, drawBack)
        cairo_pattern_add_color_stop_rgba(fade, 0.3 * (1 - drawBack), 0, 0, 0, 1)
        cairo_pattern_add_color_stop_rgba(fade, 0.7 + 0.3 * drawBack, 0, 0, 0, 1)
        cairo_pattern_add_color_stop_rgba(fade, 1, 0, 0, 0, drawBack)
        cairo_mask(cr, fade)
        cairo_pattern_destroy(fade)
    }
}
