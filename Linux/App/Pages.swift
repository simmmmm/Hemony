// The places and their pages. Each is made once from the stores and then
// follows them (`observe`); the choosing behind them — what Home's shelves
// hold, what a station would play — is the shared code's, the same as on
// the iPhone.

import CAdw
import CGlue
import Foundation
import JukeboxKit
import Observation

// MARK: - Home

/// Home, as sketch D has it: the part of the day in the serif, Your Station
/// with the one Play, the mixes made up today, then what was played lately,
/// most, what to explore and what is new.
enum HomePage {
    /// The designer's Home (spec §5): the part of the day, Your Station, the
    /// mixes, what was played lately in columns of rows, then shelves of
    /// tiles, each section 40 under the last.
    static func make() -> Widget {
        let column = vbox()
        // Your Station's fact is the hour's: worked out again as Home shows.
        app.radio.refreshYourStationFact()
        // The title, the notice and the cards: few, with many stores behind
        // them, so made again whenever one moves (the part of the day too).
        let top = vbox().css("group")
        append(top, to: column)
        observe(top) {
            clear(top)
            defer { measure(column) }
            guard !app.library.tracks.isEmpty else {
                append(libraryStatus(), to: top)
                return
            }
            append(pageTitle(RelativeDay.partOfDay()), to: top)
            if let notice = offlineNotice() { append(notice, to: top) }
            appendCards(to: top)
        }
        // Each section after them made again only when what it shows has
        // changed: every song played moves the history and the library's
        // play counts, and a shelf made anew lost where it was scrolled to.
        section(of: column) {
            let mixes = app.library.tracks.isEmpty ? [] : app.mixes.mixes
            let made = app.mixes.builtAt.map { "Made at \($0.formatted(date: .omitted, time: .shortened))" }
            return (mixes.map { "\($0.id)\($0.title)\($0.subtitle)\($0.artwork)" } + [made ?? ""], {
                guard !mixes.isEmpty else { return [] }
                return [sectionTitle("Mixes", fact: made), shelf(mixes.map(mixTile))]
            })
        }
        section(of: column) {
            let library = app.library
            let lately = HomeShelves.recentlyPlayedDated(events: app.history.history.events, tracks: library.tracks, albums: library.albums,
                                                         track: library.track(id:), album: library.album(id:),
                                                         snapshot: library.snapshot, limit: 12)
            let columns = PageMeasure.shared.columns
            return (lately.map { "\($0.album.id)\($0.album.name)\(String(describing: $0.album.artwork))\(RelativeDay.standalone($0.date))" }
                    + ["\(columns)"], {
                guard !lately.isEmpty else { return [] }
                return [sectionTitle("Played lately", below: 8), latelyRows(lately)]
            })
        }
        for (title, albums) in [("Most played", { HomeShelves.mostPlayed(tracks: app.library.tracks, album: app.library.album(id:)) }),
                                ("Explore", { HomeShelves.explore(albums: app.library.albums, day: HomeShelves.dayNumber(of: Date())) }),
                                ("Recently added", { Array(app.library.recentlyAddedAlbums.prefix(20)) })] as [(String, () -> [Album])] {
            section(of: column) {
                let shown = albums()
                return (shown.map { "\($0.id)\($0.name)\($0.artistLine)\(String(describing: $0.artwork))" }, {
                    guard !shown.isEmpty else { return [] }
                    return [sectionTitle(title), shelf(shown.map { albumTile($0) })]
                })
            }
        }
        // Made in the morning, opened in the evening: the day's own mixes.
        Task { await app.mixes.rebuildIfStale(library: app.library, history: app.history, settings: app.settings) }
        return pageColumn(column)
    }

    /// One of Home's sections in a box of its own: `content` reads the
    /// stores and gives what it would show as words, and the widgets for
    /// it; they are made again only when those words differ. Everything a
    /// section's widgets show belongs in its words.
    static func section(of column: Widget, _ content: @escaping () -> (shows: [String], make: () -> [Widget])) {
        let box = vbox().css("group")
        append(box, to: column)
        var shown: [String]?
        observe(box) {
            let (shows, make) = content()
            guard shows != shown else { return }
            shown = shows
            clear(box)
            for widget in make() { append(widget, to: box) }
            measure(column)
        }
    }

    /// Played lately: rows of 64 (cover 48, 16, the album over its artist,
    /// the day at the end) on hairlines, in the page's columns, 24 apart.
    private static func latelyRows(_ lately: [(album: Album, date: Date)]) -> Widget {
        let grid = gtk_grid_new()!
        gtk_grid_set_column_spacing(ptr(grid), 24)
        gtk_grid_set_column_homogeneous(ptr(grid), 1)
        let columns = PageMeasure.shared.columns
        // A lit row hides the hairlines over and under it, so its tile
        // stands clear: its own, and the one of the row above.
        let lines = lately.map { _ in hairline() }
        for (index, (album, date)) in lately.enumerated() {
            let art = Art(48)
            art.show(album.artwork, sleeve: TitleSleeve.Words(album: album))
            let words = vbox(spacing: 0, [label(album.name, "t15"), label(album.artistLine, "t13", "fact")])
            // The day at the row's end, as a listing's times stand.
            let day = label(RelativeDay.standalone(date), "t13", "fact", "times").align(vertical: GTK_ALIGN_CENTER)
            let row = hbox(spacing: 16, [art.widget, words.expand(horizontal: true).align(vertical: GTK_ALIGN_CENTER), day]).size(height: 64)
            keep(art, on: raw(row), as: "art")
            let button = tileButton(row) { Pages.open(album) }.align(horizontal: GTK_ALIGN_FILL).css("lately")
            contextMenu(on: button) { albumMenu(album) }
            let edges = [lines[index]] + (index >= columns ? [lines[index - columns]] : [])
            let pointer = gtk_event_controller_motion_new()!
            on(raw(pointer), "enter") { edges.forEach { gtk_widget_add_css_class($0, "unlit") } }
            on(raw(pointer), "leave") { edges.forEach { gtk_widget_remove_css_class($0, "unlit") } }
            gtk_widget_add_controller(button, pointer)
            gtk_grid_attach(ptr(grid), vbox([button, lines[index]]), Int32(index % columns), Int32(index / columns), 1, 1)
        }
        return grid
    }

    /// Before the library is in: that it is loading, or why it is not.
    static func libraryStatus() -> Widget {
        switch app.library.state {
        case let .failed(message):
            let page = emptyPage("Could not load your music", message)
            var refuses = false
            let again = button("Try Again", "suggested-action", "page-button") {
                if refuses { MainWindow.addAccount() } else { Task { await app.library.refresh() } }
            }
            adw_status_page_set_child(ptr(page), again.align(horizontal: GTK_ALIGN_CENTER))
            whenRefused(again) {
                refuses = true
                gtk_button_set_label(ptr(again), "Sign In Again")
            }
            return page
        case .loaded:
            // The same words and Check Again as the iPhone's and the Mac's.
            let page = emptyPage("No music yet",
                                 "Your \(app.library.serverKind) server has no music in its libraries yet. Add some there, then check again.")
            adw_status_page_set_child(ptr(page), wordButton("Check Again") {
                Task { await app.library.refresh() }
            }.align(horizontal: GTK_ALIGN_CENTER))
            return page
        case .empty, .loading:
            let name = app.library.serverName.map { "Loading the music on \($0)" } ?? "Loading your music"
            // The iPhone's and the Mac's words and their bar with its
            // percent once the store counts the pages (HomeLoadingView); a
            // spinner until then.
            let page = emptyPage(name, "The first time takes a moment. After that, Hemony opens at once.")
            if case let .loading(progress?) = app.library.state {
                let bar = gtk_progress_bar_new()!.size(width: 240)
                gtk_progress_bar_set_fraction(ptr(bar), progress)
                let percent = label("\(Int((progress * 100).rounded()))%", "t13", "fact", "times").align(horizontal: GTK_ALIGN_CENTER)
                adw_status_page_set_child(ptr(page), vbox(spacing: 8, [bar, percent]).align(horizontal: GTK_ALIGN_CENTER))
            } else {
                let spinner = gtk_spinner_new()!.size(width: 32, height: 32).align(horizontal: GTK_ALIGN_CENTER)
                gtk_spinner_start(ptr(spinner))
                adw_status_page_set_child(ptr(page), spinner)
            }
            return page
        }
    }

    /// Offline, or the library could not be read: why first — no network at
    /// all, or no server on it — then what still works, and Try Again (the
    /// iPhone's HomeOfflineNotice, in the handoff's form beside it).
    private static func offlineNotice() -> Widget? {
        let offline = app.offline
        let failed = if case .failed = app.library.state { true } else { false }
        guard failed || offline.isOffline else { return nil }
        let name = app.library.serverName ?? "your server"
        let why = offline.hasNetwork ? "Can’t reach \(name)." : "You’re offline."
        let still = offline.songCount > 0 ? "The songs on this \(Device.model) still play." : "Showing your library from last time."
        var refuses = false
        let again = wordButton("Try Again") {
            if refuses { return MainWindow.addAccount() }
            offline.checkServer()
            Task { await app.library.refresh() }
        }
        let text = label("\(why) \(still)", lines: 0)
        // On a soft amber ground of its own, shaped as Home's cards, the
        // glyph in the accent (Style.swift's home-card.notice;
        // Theme.notice on the iPhone).
        let glyph = gtk_image_new_from_icon_name(offline.hasNetwork ? "network-error-symbolic" : "network-offline-symbolic")!
            .align(vertical: GTK_ALIGN_START)
        gtk_widget_set_margin_top(glyph, 2)
        let words = vbox(spacing: 4, [text.margins(horizontal: 8), again])
        gtk_widget_set_hexpand(words, 1)
        if failed, offline.hasNetwork {
            whenRefused(again) {
                refuses = true
                setText(text, "\(name) no longer accepts this sign-in. \(still)")
                gtk_button_set_label(ptr(again), "Sign In Again")
            }
        }
        return hbox(spacing: 12, [glyph, words]).css("home-card", "notice")
    }

    /// The server there but taking this session no more (a device removed
    /// in Jellyfin's dashboard, a password changed), asked once a load has
    /// failed (AccountStores.reach): `then` turns Try Again, which would
    /// never help, into Sign In Again (Add Account; the same account takes
    /// its own place with its new token), as the Mac's and the iPhone's
    /// Home. Not when `control` has gone meanwhile.
    /// Asked once a failure: Home's notice is made again whenever a store
    /// it reads moves.
    private static func whenRefused(_ control: Widget, _ then: @escaping () -> Void) {
        guard let server = app.server, case let .failed(message) = app.library.state else { return }
        let failure = "\(server.credentials.folder) \(message)"
        if refusal?.failure != failure {
            refusal = (failure, Task { await AccountStores.reach(server) == .refuses })
        }
        guard let asked = refusal?.answer else { return }
        var isGone = false
        on(control, "destroy") { isGone = true }
        Task {
            guard await asked.value, !isGone else { return }
            then()
        }
    }

    private static var refusal: (failure: String, answer: Task<Bool, Never>)?

    /// Music on another device, or this one's from last time, and the one
    /// thing to do about it (HandoffStore): on Home, nowhere near the
    /// player's controls (it was a banner over the player's bar). In the
    /// form of Your Station's card beside it: the song's cover 120 with
    /// the record behind it, then the heading, the song in the serif, its
    /// artist, and Continue at the foot: Play's quiet twin, as Your
    /// Station's Play is the page's one filled button.
    private static func handoffCard(_ offer: HandoffStore.Offer, paired: Bool) -> Widget {
        let art = Art(120)
        art.show(offer.track.artwork, sleeve: TitleSleeve.Words(track: offer.track))
        let words = vbox()
        append(cardLine(offer.heading, ["t13", "fact"], paired: paired), to: words)
        append(cardLine(offer.track.name, ["serif", "section-title"], paired: paired), to: words)
        append(cardLine(offer.track.artistLine, ["t13", "fact"], paired: paired, above: 8), to: words)
        let goWord = offer.isOwn ? "Continue" : "Continue Here"
        let go = quietButton(goWord) { app.handoff.continueHere() }
        jb_accessible_label(go, "\(goWord), \(offer.track.name), \(offer.track.artistLine)")
        gtk_widget_set_margin_top(go, 12)
        append(go, to: words)
        // A step lighter than Your Station's ground: Style.swift's
        // home-card.lighter.
        let card = homeCard(cardRow(art.widget, words, paired: paired)).css("lighter")
        keep(art, on: raw(card), as: "art")
        return card
    }

    /// The music to go on with and Your Station: side by side at any
    /// width, the music to go on with first, each DesktopMeasures.homeCard
    /// wide and as tall as the other, 32 under the title. On the desktop
    /// they always stand side by side, Continue first; narrower than the
    /// pair, the row scrolls sideways,
    /// dragged as a shelf is, and runs on to the page's edge as one does.
    private static func appendCards(to column: Widget) {
        guard let offer = app.handoff.offer else {
            append(yourStation(paired: false), to: column)
            return
        }
        let goOn = handoffCard(offer, paired: true)
        let station = yourStation(paired: true)
        gtk_widget_set_margin_top(station, 0)
        for card in [goOn, station] { card.align(horizontal: GTK_ALIGN_FILL).size(width: Int32(DesktopMeasures.homeCard)) }
        let row = hbox(spacing: 24, [goOn, station]).align(horizontal: GTK_ALIGN_START)
        gtk_box_set_homogeneous(ptr(row), 1)
        let scroller = scrolled(row, horizontal: true).css("card-row")
        jb_drag_to_scroll(scroller)
        gtk_widget_set_margin_top(scroller, 32)
        append(scroller, to: column)
    }

    /// One line of a card's words, ending in "…". In the row its card is
    /// as wide as the row gives (`homeCard`), so the line takes the width
    /// it is given rather than widening the card.
    private static func cardLine(_ text: String, _ classes: [String], paired: Bool, above: Int32 = 0) -> Widget {
        let line = label(text)
        for name in classes { line.css(name) }
        if paired { gtk_label_set_max_width_chars(ptr(line), 1) }
        gtk_widget_set_margin_top(line, above)
        return line
    }

    /// A card's art with the record peeking from behind it, as Now
    /// Playing's from its sleeve, and its words 24
    /// beside it, in the middle of its height.
    private static func cardRow(_ art: Widget, _ words: Widget, paired: Bool) -> Widget {
        let withRecord = gtk_overlay_new()!
        gtk_overlay_set_child(ptr(withRecord), cardRecord(120))
        gtk_overlay_add_overlay(ptr(withRecord), art)
        return hbox(spacing: 24, [withRecord, words.align(vertical: GTK_ALIGN_CENTER).expand(horizontal: paired)])
    }

    /// A card of Home's (Style's home-card): on its own ground, its button
    /// at the foot of its words.
    private static func homeCard(_ content: Widget) -> Widget {
        let card = vbox([content]).css("home-card")
        return card.align(horizontal: GTK_ALIGN_START)
    }

    /// Your Station: its arch 120, 24, the name in the serif, one fact, the
    /// one Play; "On air" over the name while it plays.
    private static func yourStation(paired: Bool) -> Widget {
        let station = app.radio.station(for: .personal)
        let art = StationArt(120)
        art.show(station)
        let onAir = app.radio.station?.id == station.id
        let dates = HomeShelves.stationDates(events: app.history.history.events)
        // Off the air, what is played at this hour (RadioController.yourStationFact),
        // else when it last played.
        let fact = onAir ? RadioPage.started(station) ?? ""
            : app.radio.yourStationFact?.text ?? RelativeDay.lastPlayed(dates[station.id])
        let words = vbox()
        if onAir { append(label("On air", "t13", "accent"), to: words) }
        append(cardLine("Your Station", ["serif", "section-title"], paired: paired), to: words)
        append(cardLine(fact, ["t13", "fact"], paired: paired, above: 8), to: words)
        let playing = onAir && app.player.isPlaying
        // The page's one filled button: Play, or on the air Pause and Play.
        let play = playButton(playing ? "Pause" : "Play") {
            if app.radio.station?.id == station.id { app.player.togglePlayPause() } else { app.radio.start(station) }
        }
        jb_accessible_label(play, "\(playing ? "Pause" : "Play"), \(station.title)")
        gtk_widget_set_margin_top(play, 12)
        append(play, to: words)
        // The station's page on the secondary button, as a station's tile
        // has it.
        let card = homeCard(cardRow(art.widget, words, paired: paired))
        contextMenu(on: card) { stationMenu(station) }
        gtk_widget_set_margin_top(card, 32)
        keep(art, on: raw(card), as: "art")
        return card
    }

    /// The record behind a card's art (Draw.cardRecord), as wide as the art
    /// and the part of the record beside it.
    private static func cardRecord(_ side: Int32) -> Widget {
        let width = Int32((Double(side) * (1 + Draw.cardRecordPeek)).rounded())
        let image = gtk_picture_new()!.size(width: width, height: side)
        // Drawn the first time off the main thread: Home may have been made
        // anew, and this picture freed, by the time it is done.
        var isGone = false
        on(image, "destroy") { isGone = true }
        observe(image) {
            let scale = Screen.shared.scale
            Task {
                guard let texture = await drawn("card record \(side)", width: Double(width), height: Double(side), scale: scale, { cr, _ in
                    Draw.cardRecord(cr, side: Double(side))
                }), !isGone else { return }
                gtk_picture_set_paintable(ptr(image), texture.pointer)
            }
        }
        return image
    }

    private static func mixTile(_ mix: Mix) -> Widget {
        let tile = Tile()
        tile.show(collage: mix.artwork, mix.title, mix.subtitle)
        tile.download = .mix(mix.id)
        let button = tileButton(tile.widget) { Pages.open(mix) }
        // A mix's page's own, with Play and Shuffle first, as a tile has no
        // buttons (SYSTEM.md, Menus).
        contextMenu(on: button) {
            let context = QueueContext(.mix(mix.id), title: mix.title)
            return menuSections([("Play", { app.player.play(mix.tracks, context: context) }),
                                 ("Shuffle", { app.player.play(mix.tracks, context: context, shuffled: true) })],
                                [("Play Next", { app.player.playNext(mix.tracks) }),
                                 ("Add to Queue", { app.player.addToQueue(mix.tracks) })],
                                [("Add to Playlist…", { Playlists.add(mix.tracks) }),
                                 ("Start Radio", { app.radio.start(mix.stationSeed) })])
        }
        return button
    }
}

// MARK: - Radio

/// Radio: the station on the air, the stations made from the
/// listener's own taste and the ones played lately, then stations by
/// artist, genre and decade.
enum RadioPage {
    /// The designer's Radio (spec §5): the station on air, lit, then the
    /// stations and the ones by genre and decade in tiles, every arch flat
    /// but the one on air. The dial is in Up next.
    static func make() -> Widget {
        let stations = vbox().css("group")
        let column = vbox(spacing: 0, [pageTitle("Radio"), onAir(), stations])
        observe(stations) {
            clear(stations)
            defer { measure(column) }
            guard !app.library.tracks.isEmpty else {
                append(HomePage.libraryStatus(), to: stations)
                return
            }
            _ = PageMeasure.shared.tile
            let dates = HomeShelves.stationDates(events: app.history.history.events)
            let suggested = app.mixes.stations
            var listed = [StationSeed.personal, .discovery, .favorites].map { app.radio.station(for: $0) }
            for station in app.radio.recentStations + suggested.filter({ if case .artist = $0.seed { true } else { false } })
            where !listed.contains(where: { $0.id == station.id }) {
                listed.append(station)
            }
            // The one on air is the hero above.
            listed.removeAll { $0.id == app.radio.station?.id }
            append(sectionTitle("Stations"), to: stations)
            // Your Station (never on the air here) with the hour's fact, as on Home.
            let hourFact = app.radio.yourStationFact?.text
            append(shelf(listed.prefix(12).map {
                stationTile($0, fact: $0.seed == .personal ? hourFact ?? RelativeDay.played(dates[$0.id]) : RelativeDay.played(dates[$0.id]))
            }), to: stations)
            let kinds = suggested.filter {
                switch $0.seed {
                case .genre, .decade: true
                default: false
                }
            }
            if !kinds.isEmpty {
                append(sectionTitle("By genre and decade"), to: stations)
                append(shelf(kinds.map { stationTile($0, fact: $0.subtitle ?? "") }), to: stations)
            }
        }
        return pageColumn(column)
    }

    /// When the station on air started, as this window saw it.
    /// ponytail: kept in memory from the first time it is seen on air; one
    /// restored at launch has started at the launch.
    private static var startedAt: (id: String, date: Date)?

    /// Follows the radio from the window's start, so the time is the start's.
    static func follow(_ owner: Widget) {
        observe(owner) {
            let id = app.radio.station?.id
            if id != startedAt?.id { startedAt = id.map { ($0, Date()) } }
        }
    }

    static func started(_ station: Station) -> String? {
        guard let startedAt, startedAt.id == station.id else { return nil }
        return "Started at \(startedAt.date.formatted(date: .omitted, time: .shortened))"
    }

    /// The station on air: its art 176, lit; "On air" (the screen's one
    /// small label, tells.md 4), its name in the serif 32/40, when it
    /// started, Pause and Stop. Made once and filled as the radio moves.
    private static func onAir() -> Widget {
        let art = StationArt(176)
        let name = label("", "serif", "hero-title")
        let since = label("", "t13", "fact")
        gtk_widget_set_margin_top(name, 4)
        gtk_widget_set_margin_top(since, 4)
        let pause = playButton("Pause") { app.player.togglePlayPause() }
        let stop = quietButton("Stop") {
            app.radio.stop()
            app.player.stop()
        }
        let buttons = hbox(spacing: 16, [pause, stop])
        gtk_widget_set_margin_top(buttons, 16)
        let words = vbox(spacing: 0, [label("On air", "t13", "accent"), name, since, buttons])
        let row = hbox(spacing: 24, [art.widget, words.align(vertical: GTK_ALIGN_CENTER)])
        gtk_widget_set_margin_top(row, 32)
        keep(art, on: raw(row), as: "art")
        observe(row) {
            let station = app.radio.station
            row.isVisible = station != nil
            guard let station else { return }
            art.show(station)
            setText(name, station.title)
            setText(since, started(station) ?? app.player.currentTrack.map { "\($0.name) · \($0.artistLine)" } ?? "")
            gtk_button_set_label(ptr(pause), app.player.isPlaying ? "Pause" : "Play")
        }
        return row
    }
}

// MARK: - Search

/// The search field at the end of every page's header bar, the Mac's
/// toolbar field in GNOME's form: one text for all of them, which the
/// Search page's results follow. A field always there rather than GNOME's
/// usual button and search bar under the header: search is one of the
/// app's main ways in, the HIG lets such a search stay in sight, and a bar
/// under the header would be a second bar; the field belongs in the
/// window's header bar.
///
/// The Search page is reached only through it: a click in a field (or
/// Ctrl+F, or typing on a page) shows the Search page with its own field
/// ready, the recent searches under it until something is typed.
@Observable
final class SearchField {
    static let shared = SearchField()
    /// What every page's field says.
    var text = ""
    /// The last ten searches, newest first: what was chosen from the
    /// results, or the text where nothing was (RecentSearch, shared).
    private(set) var recents: [RecentSearch] = []
    /// The Search page's own field, the one typed in.
    @ObservationIgnored var home: Widget?

    /// A page's field. `page`: typing there, outside a field, goes into it.
    static func entry(typingIn page: Widget) -> Widget {
        let entry = gtk_search_entry_new()!
        gtk_search_entry_set_placeholder_text(ptr(entry), "Search")
        // As wide as 24 characters where the header has room; it gives way
        // to the header's least in a narrow window.
        gtk_editable_set_width_chars(ptr(entry), 4)
        gtk_editable_set_max_width_chars(ptr(entry), 24)
        gtk_search_entry_set_key_capture_widget(ptr(entry), page)
        gtk_widget_set_valign(entry, GTK_ALIGN_CENTER)
        // Being told: setting the text empties it first, and an empty
        // field says so at once, which is not the listener's doing.
        var isTold = false
        observe(entry) {
            let text = shared.text
            guard String(cString: gtk_editable_get_text(ptr(entry))) != text else { return }
            isTold = true
            gtk_editable_set_text(ptr(entry), text)
            isTold = false
            gtk_editable_set_position(ptr(entry), -1)
        }
        /// What this field says, for every field and the Search page.
        func take() {
            let typed = String(cString: gtk_editable_get_text(ptr(entry)))
            guard typed != shared.text else { return }
            shared.text = typed
            if entry != shared.home && !typed.isEmpty { MainWindow.showSearch() }
        }
        // Only the field that shows is listened to: the others are being
        // told the text, not typed in.
        on(entry, "search-changed") { if gtk_widget_get_mapped(entry) != 0 && !isTold { take() } }
        // Enter keeps the search among the recent ones, with the text as it
        // is (the typing may not have rested yet); Escape clears it.
        on(entry, "activate") {
            take()
            shared.remember()
        }
        on(entry, "stop-search") { gtk_editable_set_text(ptr(entry), "") }
        // A click in another page's field is a click in the Search page's;
        // the field's own ✕ (its last part) still clears it where it is.
        let click = gtk_gesture_click_new()!
        gtk_event_controller_set_propagation_phase(ptr(click), GTK_PHASE_CAPTURE)
        on(raw(click), "pressed") {
            guard entry != shared.home else { return }
            var x = 0.0, y = 0.0
            gtk_gesture_get_point(ptr(click), gtk_gesture_single_get_current_sequence(ptr(click)), &x, &y)
            if let picked = gtk_widget_pick(entry, x, y, GTK_PICK_DEFAULT), picked == gtk_widget_get_last_child(entry) { return }
            gtk_gesture_set_state(ptr(click), GTK_EVENT_SEQUENCE_CLAIMED)
            // After the click: its page may be the one replaced.
            Task { MainWindow.showSearch() }
        }
        gtk_widget_add_controller(entry, ptr(click))
        return entry
    }

    /// The Search page's field, with the keys and the text's end.
    func focus() {
        guard let home else { return }
        gtk_widget_grab_focus(home)
        gtk_editable_set_position(ptr(home), -1)
    }

    // The recent searches as every client keeps them (RecentSearches): one
    // list per account, by its folder, in UserDefaults, which Linux keeps in
    // its settings file (DefaultsFile).
    func loadRecents() {
        let saved = RecentSearches.load(for: app.credentials)
        if saved != recents { recents = saved }
    }

    /// The text, on top: Enter, with nothing chosen.
    func remember() { remember(.text(text)) }

    /// What was chosen, on top: the artist, not the letters that found it
    /// ("Fleetwood Mac", not "fle").
    func remember(_ item: RecentSearch) {
        recents = RecentSearches.adding(item, to: recents)
        RecentSearches.save(recents, for: app.credentials)
    }

    /// One recent search taken away (its row's Remove), as the iPhone's.
    func forget(_ item: RecentSearch) {
        recents.removeAll { $0 == item }
        RecentSearches.save(recents, for: app.credentials)
    }

    func clearRecents() {
        recents = []
        RecentSearches.save([], for: app.credentials)
    }
}

/// Search in the library in memory (LibraryStore.search), following the
/// header's field; the same page as the Mac's and the iPad's. Nothing
/// typed: the recent searches. Typed: artists, albums, playlists and
/// songs, each only when something matches.
enum SearchPage {
    static func make() -> Widget {
        let content = vbox().css("group")
        let column = vbox([pageTitle("Search"), content])
        // Counted once a search, when the typing first rests (docs/STATS.md);
        // a field emptied is the next search.
        var isCounted = false
        var counting: Task<Void, Never>?
        observe(content) {
            let term = SearchField.shared.text.trimmingCharacters(in: .whitespaces)
            clear(content)
            defer { measure(column) }
            counting?.cancel()
            guard !term.isEmpty else {
                isCounted = false
                recents(in: content)
                return
            }
            // Not the recents here: keeping one would make the results
            // again under the click that kept it.
            let found = app.library.search(term, limit: 20)
            let count = found.artists.count + found.albums.count + found.tracks.count + found.playlists.count
            if !isCounted {
                counting = Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    guard !Task.isCancelled else { return }
                    isCounted = true
                    Stats.track(.searchUsed, ["results": Stats.resultCount(count)])
                }
            }
            if found.isEmpty {
                // Nothing found because nothing is here yet: the library's
                // state, as the Mac's Search says it.
                append(app.library.tracks.isEmpty ? HomePage.libraryStatus() : emptyLine("Nothing found for “\(term)”."), to: content)
                return
            }
            // A result opened is kept among the recent ones: the result.
            func remembering(_ tile: Widget, _ item: RecentSearch) -> Widget {
                on(tile, "clicked") { SearchField.shared.remember(item) }
                return tile
            }
            if !found.artists.isEmpty {
                append(sectionTitle("Artists"), to: content)
                append(shelf(found.artists.map { remembering(LibraryPages.artistTile($0, round: true), RecentSearch(artist: $0)) }), to: content)
            }
            if !found.albums.isEmpty {
                append(sectionTitle("Albums"), to: content)
                append(shelf(found.albums.map { remembering(albumTile($0), RecentSearch(album: $0)) }), to: content)
            }
            if !found.playlists.isEmpty {
                append(sectionTitle("Playlists"), to: content)
                append(shelf(found.playlists.map { remembering(LibraryPages.playlistTile($0), RecentSearch(playlist: $0)) }), to: content)
            }
            if !found.tracks.isEmpty {
                append(sectionTitle("Songs", below: 8), to: content)
                // A song found plays and goes on as its station, as on the
                // Mac and the iPhone: search is how one asks for a song, and
                // the radio keeps the music going after it.
                let list = ItemList<Track, TrackRow>(
                    singleClick: false,
                    make: {
                        let row = TrackRow()
                        return (row.widget, row)
                    },
                    fill: { row, track, _ in
                        row.show(track, subtitle: [track.artistLine, track.albumName ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                    },
                    activate: { track, _, _ in
                        guard !app.player.refusesOffline(track) else { return }
                        SearchField.shared.remember(RecentSearch(song: track))
                        Stats.track(.stationStarted, ["seed": "track", "from": "search"])
                        app.radio.start(.track(track.id))
                    })
                list.widget.css("rows")
                list.set(Array(found.tracks.prefix(20)))
                append(list.widget, to: content)
            }
        }
        return pageColumn(column)
    }

    /// The recent searches, newest first, each a plain row that searches
    /// it again; Clear at their heading's end. Then the genres, as the
    /// Mac's Search has them. Neither yet: what to search.
    private static func recents(in content: Widget) {
        let recents = SearchField.shared.recents
        let genres = app.library.genres
        guard !recents.isEmpty || !genres.isEmpty else {
            append(emptyLine("Search your artists, albums, songs and playlists."), to: content)
            return
        }
        if !recents.isEmpty { recentRows(recents, in: content) }
        if !genres.isEmpty { genreNames(genres, in: content) }
    }

    /// The genres to browse, as the Mac's Search (SearchGenreTile): two
    /// across, each its name on the ground over a hairline, no tile and no
    /// colour of its own (tells 6); See All at the heading's end opens
    /// Genres, Start Radio on the secondary button. Search's genres were
    /// Apple's alone (SYSTEM.md's audit).
    private static func genreNames(_ genres: [Genre], in content: Widget) {
        append(sectionTitle("Genres", below: 8, seeAll: { MainWindow.select(.genres) }), to: content)
        let grid = gtk_grid_new()!
        gtk_grid_set_column_spacing(ptr(grid), 12)
        gtk_grid_set_column_homogeneous(ptr(grid), 1)
        // The first 24: a library with untidy tags has hundreds, each a
        // button made again whenever the field is emptied; See All has the
        // rest (the audit's #226).
        // The Mac's lazy grid makes only what shows, so it keeps them all.
        for (index, genre) in genres.prefix(24).enumerated() {
            let row = gtk_button_new()!.css("flat", "recent")
            gtk_button_set_child(ptr(row), label(genre.name, "t15", lines: 2))
            on(row, "clicked") { Pages.open(genre) }
            contextMenu(on: row) {
                [("Start Radio", {
                    Stats.track(.stationStarted, ["seed": "genre", "from": "search"])
                    app.radio.start(.genre(key: genre.key, name: genre.name))
                })]
            }
            let cell = vbox([row, hairline()])
            gtk_widget_set_size_request(row, -1, 44)
            gtk_grid_attach(ptr(grid), cell, Int32(index % 2), Int32(index / 2), 1, 1)
        }
        append(grid, to: content)
    }

    /// Each recent search a row: the item's cover and name over what it
    /// is, opening it at a click; a search typed, its text, searched again.
    private static func recentRows(_ recents: [RecentSearch], in content: Widget) {
        let heading = sectionTitle("Recent searches", below: 8)
        let clear = button("Clear", "flat", "plain", "t15", "fact") { SearchField.shared.clearRecents() }
        append(clear.expand(horizontal: true).align(horizontal: GTK_ALIGN_END, vertical: GTK_ALIGN_CENTER), to: heading)
        append(heading, to: content)
        for item in recents {
            let row = gtk_button_new()!.css("flat", "recent")
            let line = recentLine(item)
            var words = [label(item.name, "t15")]
            if !line.isEmpty { words.append(label(line, "t13", "fact")) }
            var parts = [vbox(words).align(vertical: GTK_ALIGN_CENTER)]
            if item.kind == .text {
                // The glass for typed text, as the Mac's and the iPhone's.
                parts.insert(gtk_image_new_from_icon_name("system-search-symbolic")!.css("fact"), at: 0)
            } else {
                let art = Art(40)
                if item.kind == .artist { art.widget.css("round") }
                art.show(item.artwork)
                keep(art, on: raw(row), as: "art")
                parts.insert(art.widget.margins(horizontal: 0, vertical: 4), at: 0)
            }
            gtk_button_set_child(ptr(row), hbox(spacing: 12, parts))
            on(row, "clicked") { open(item) }
            contextMenu(on: row) { [("Remove", { SearchField.shared.forget(item) })] }
            append(row, to: content)
        }
    }

    /// What a recent item is, under its name, as a result's tile says it.
    private static func recentLine(_ item: RecentSearch) -> String {
        let kind: String
        switch item.kind {
        case .text: return ""
        case .artist: kind = "Artist"
        case .album: kind = "Album"
        case .song: kind = "Song"
        case .playlist: kind = "Playlist"
        }
        return [kind, item.subtitle].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// A recent item opened as it was chosen, and come to the top: its
    /// page, a song's station; one the library no longer has searched for
    /// by its name.
    private static func open(_ item: RecentSearch) {
        let library = app.library
        let recents = SearchField.shared
        switch item.kind {
        case .artist: if let artist = library.artist(id: item.id) { recents.remember(item); return Pages.open(artist) }
        case .album: if let album = library.album(id: item.id) { recents.remember(item); return Pages.open(album) }
        case .song:
            if let track = library.track(id: item.id) {
                guard !app.player.refusesOffline(track) else { return }
                recents.remember(RecentSearch(song: track))
                Stats.track(.stationStarted, ["seed": "track", "from": "search"])
                return app.radio.start(.track(track.id))
            }
        case .playlist:
            if let playlist = library.playlists.first(where: { $0.id == item.id }) { recents.remember(item); return Pages.open(playlist) }
        case .text: break
        }
        SearchField.shared.text = item.name
        SearchField.shared.focus()
    }
}

// MARK: - The library

enum LibraryPages {
    /// Every album, as a grid of covers that makes only the ones on screen.
    static func albums() -> Widget {
        let grid = ItemList<Album, Tile>(
            grid: true,
            make: {
                let tile = Tile()
                return (tile.widget, tile)
            },
            fill: { tile, album, _ in
                tile.show(album.artwork, album.name, album.artistLine, sleeve: TitleSleeve.Words(album: album))
                tile.download = .album(album.id)
            },
            activate: { album, _, _ in Pages.open(album) })
        let sorts: [(String, LibraryAlbumSort)] = [("Title", .title), ("Artist", .artist), ("Year", .year), ("Recently Added", .recentlyAdded)]
        var sort = LibraryAlbumSort.artist
        let names = sorts.map { $0.0 }
        let choice = dropDown(names, selected: 1) { index in
            sort = sorts[index].1
            grid.set(app.library.albums(sortedBy: sort))
        }
        let top = hbox(spacing: 12, [pageTitle("Albums").expand(horizontal: true), choice.align(vertical: GTK_ALIGN_END)])
        observe(grid.widget) {
            let albums = app.library.albums(sortedBy: sort)
            if albums != grid.items { grid.set(albums) }
        }
        return listPage(top, grid.widget, grid: true)
    }

    static func artists() -> Widget {
        let grid = ItemList<Artist, Tile>(
            grid: true,
            make: {
                let tile = Tile()
                return (tile.widget, tile)
            },
            fill: { tile, artist, _ in
                tile.show(artist.artwork, artist.name, artist.albumCount.map { $0 == 1 ? "1 album" : "\($0) albums" } ?? "")
            },
            activate: { artist, _, _ in Pages.open(artist) })
        observe(grid.widget) {
            let artists = app.library.artistsByName
            if artists != grid.items { grid.set(artists) }
        }
        return listPage(pageTitle("Artists"), grid.widget, grid: true)
    }

    static func songs() -> Widget {
        let list = trackList([], context: { QueueContext(.songs, title: "Songs") })
        let fact = label("", "t13", "fact")
        observe(list.widget) {
            let songs = app.library.songsByTitle
            if songs.map(\.id) != list.items.map(\.id) { list.set(songs) }
            setText(fact, songs.count == 1 ? "1 song" : "\(songs.count) songs")
        }
        // The quiet Shuffle of an album's or a playlist's head, not a word:
        // playlists already set the pattern.
        let shuffle = quietButton("Shuffle") {
            app.player.play(app.library.songsByTitle, context: QueueContext(.songs, title: "Songs"), shuffled: true)
        }
        gtk_widget_set_margin_top(shuffle, 12)
        let top = vbox(spacing: 4, [pageTitle("Songs"), fact, shuffle])
        return listPage(top, list.widget, grid: false)
    }

    static func playlists() -> Widget {
        let tiles = vbox().css("group")
        let column = vbox([pageTitle("Playlists"), tiles])
        observe(tiles) {
            clear(tiles)
            defer { measure(column) }
            let playlists = app.library.playlists
            if playlists.isEmpty {
                append(emptyLine("Make one with New Playlist…, or add songs to one from any song’s menu."), to: tiles)
            } else {
                // Delete in an own one's menu, as on the Mac.
                let flow = flow(playlists.map { playlist in
                    let tile = playlistTile(playlist)
                    if !playlist.isReadOnly {
                        contextMenu(on: tile) { [("Delete Playlist", { Playlists.delete(playlist) })] }
                    }
                    return tile
                })
                gtk_widget_set_margin_top(flow, 24)
                append(flow, to: tiles)
            }
        }
        return pageColumn(column)
    }

    static func favorites() -> Widget {
        let empty = emptyLine("Mark a song, album or artist with ♡ and it appears here.")
        let column = vbox([pageTitle("Favorites"), empty])
        // Each part made again only when what it shows changes, as Home's:
        // every song played moves the library's play counts, and made anew
        // the shelves went back to their start and the picked songs were lost.
        HomePage.section(of: column) {
            let artists = app.library.favoriteArtists
            return (artists.map { "\($0.id)\($0.name)\(String(describing: $0.artwork))" }, {
                guard !artists.isEmpty else { return [] }
                let all = artists.count > shelfLimit ? { Nav.push("Favorite Artists", artistGrid("Favorite Artists") { app.library.favoriteArtists }) } : nil
                return [sectionTitle("Artists", seeAll: all), shelf(artists.prefix(shelfLimit).map { artistTile($0) })]
            })
        }
        HomePage.section(of: column) {
            let albums = app.library.favoriteAlbums
            return (albums.map { "\($0.id)\($0.name)\($0.artistLine)\(String(describing: $0.artwork))" }, {
                guard !albums.isEmpty else { return [] }
                let all = albums.count > shelfLimit ? { Nav.push("Favorite Albums", albumGrid("Favorite Albums") { app.library.favoriteAlbums }) } : nil
                return [sectionTitle("Albums", seeAll: all), shelf(albums.prefix(shelfLimit).map { albumTile($0) })]
            })
        }
        let songsTitle = sectionTitle("Songs")
        append(songsTitle, to: column)
        let list = trackList([], context: { QueueContext(.favorites, title: "Favorites") })
        var shown: [String] = []
        observe(list.widget) {
            let library = app.library
            let tracks = library.favoriteTracks
            songsTitle.isVisible = !tracks.isEmpty
            empty.isVisible = tracks.isEmpty && library.favoriteArtists.isEmpty && library.favoriteAlbums.isEmpty
            let words = tracks.map { "\($0.id)\($0.name)\($0.artistLine)\(String(describing: $0.artwork))\($0.duration)" }
            guard words != shown else { return }
            shown = words
            list.set(tracks)
        }
        return pageList(column, list)
    }

    /// The most tiles a shelf of the listener's own holds, as Home's Recently
    /// added: each is made at once, its cover with it. See All has the rest.
    private static let shelfLimit = 20

    /// Albums or artists as a page of their own, for See All: a grid that
    /// makes only the tiles on screen.
    static func albumGrid(_ title: String, _ albums: @escaping () -> [Album]) -> Widget {
        let grid = ItemList<Album, GridCell<Album>>(
            grid: true,
            make: { GridCell.make { albumMenu($0) } },
            fill: { cell, album, _ in
                cell.item = album
                cell.tile.show(album.artwork, album.name, album.artistLine, sleeve: TitleSleeve.Words(album: album))
                cell.tile.download = .album(album.id)
            },
            activate: { album, _, _ in Pages.open(album) })
        observe(grid.widget) {
            let albums = albums()
            if albums != grid.items { grid.set(albums) }
        }
        return listPage(pageTitle(title), grid.widget, grid: true)
    }

    private static func artistGrid(_ title: String, _ artists: @escaping () -> [Artist]) -> Widget {
        let grid = ItemList<Artist, GridCell<Artist>>(
            grid: true,
            make: { GridCell.make { artistMenu($0) } },
            fill: { cell, artist, _ in
                cell.item = artist
                cell.tile.show(artist.artwork, artist.name, "")
            },
            activate: { artist, _, _ in Pages.open(artist) })
        observe(grid.widget) {
            let artists = artists()
            if artists != grid.items { grid.set(artists) }
        }
        return listPage(pageTitle(title), grid.widget, grid: true)
    }

    /// A tile in such a grid, and what it shows now (a grid reuses its
    /// tiles), for its menu.
    private final class GridCell<Item> {
        let tile = Tile()
        var item: Item?

        static func make(_ menu: @escaping (Item) -> [(String, () -> Void)]) -> (Widget, GridCell) {
            let cell = GridCell()
            contextMenu(on: cell.tile.widget) { [weak cell] in cell?.item.map(menu) ?? [] }
            return (cell.tile.widget, cell)
        }
    }

    /// Every album, the newest first, as the Mac's Recently Added: the
    /// page's tiles, as Albums.
    static func recentlyAdded() -> Widget {
        let grid = ItemList<Album, Tile>(
            grid: true,
            make: {
                let tile = Tile()
                return (tile.widget, tile)
            },
            fill: { tile, album, _ in
                tile.show(album.artwork, album.name, album.artistLine, sleeve: TitleSleeve.Words(album: album))
                tile.download = .album(album.id)
            },
            activate: { album, _, _ in Pages.open(album) })
        let empty = emptyLine("")
        observe(grid.widget) {
            let albums = app.library.recentlyAddedAlbums
            if albums != grid.items { grid.set(albums) }
            setText(empty, "Albums added to your \(app.library.serverKind) server appear here.")
            empty.isVisible = albums.isEmpty && !app.library.tracks.isEmpty
        }
        return listPage(vbox([pageTitle("Recently Added"), empty]), grid.widget, grid: true)
    }

    /// Every genre in the library's tags, as the Mac's Genres (GenresView):
    /// tiles, each the covers of the genre's first four albums, the songs
    /// the library has in it under its name. A tag that joins several
    /// ("Rock; Shoegaze") is each of them, as the radio counts them.
    static func genres() -> Widget {
        let grid = ItemList<Genre, GenreCell>(
            grid: true,
            make: {
                let cell = GenreCell()
                // Start Radio on the secondary button, as the Mac's Genres
                // and the iPhone's Search have it.
                contextMenu(on: cell.tile.widget) { [weak cell] in
                    guard let genre = cell?.genre else { return [] }
                    return [("Start Radio", { app.radio.start(.genre(key: genre.key, name: genre.name)) })]
                }
                return (cell.tile.widget, cell)
            },
            fill: { cell, genre, _ in
                cell.genre = genre
                cell.tile.show(collage: genreCovers(genre), genre.name, LibraryText.songs(songCount(of: genre)))
            },
            activate: { genre, _, _ in Pages.open(genre) })
        let empty = emptyLine("The genres in your music’s tags appear here.")
        observe(grid.widget) {
            let genres = app.library.genres
            if genres != grid.items { grid.set(genres) }
            empty.isVisible = genres.isEmpty && !app.library.tracks.isEmpty
        }
        return listPage(vbox([pageTitle("Genres"), empty]), grid.widget, grid: true)
    }

    /// A genre's tile in the grid, and which genre it shows now (a grid
    /// reuses its tiles), for its menu.
    final class GenreCell {
        let tile = Tile(emptyIcon: Glyphs.name("genres"))
        var genre: Genre?
    }

    /// The covers of a genre's first four albums: its tile's and its page's
    /// art (the Mac's LibraryGenreArt).
    static func genreCovers(_ genre: Genre) -> [Artwork] {
        LibraryIndex.firstCovers(of: app.library.albums(inGenre: genre).lazy.compactMap(\.artwork))
    }

    /// The library's own songs in the genre, else the server's count.
    private static func songCount(of genre: Genre) -> Int {
        let own = app.library.trackCount(inGenre: genre)
        return own > 0 ? own : (genre.songCount ?? 0)
    }

    static func artistTile(_ artist: Artist, round: Bool = false) -> Widget {
        let tile = Tile(round: round)
        tile.show(artist.artwork, artist.name, "")
        let button = tileButton(tile.widget) { Pages.open(artist) }
        contextMenu(on: button) { artistMenu(artist) }
        return button
    }

    private static func artistMenu(_ artist: Artist) -> [(String, () -> Void)] {
        menuSections([("Start Radio", { app.radio.start(.artist(key: artist.key, name: artist.name, id: artist.id)) })],
                     publicShareItems(.artist(artist)))
    }

    static func playlistTile(_ playlist: Playlist) -> Widget {
        let tile = Tile(emptyIcon: Glyphs.name("playlists"))
        tile.show(playlist: playlist, playlist.trackCount.map { $0 == 1 ? "1 song" : "\($0) songs" } ?? "")
        tile.download = .playlist(playlist.id)
        return tileButton(tile.widget) { Pages.open(playlist) }
    }

    /// A long list under a heading: the heading stays, the list scrolls
    /// (it makes only the rows on screen, so it must be the scroller's own).
    /// A grid's tiles carry their 24 of gap at their end. The heading on the
    /// page's margin and no other: `margins(horizontal:)` set its top to 0
    /// as well, and Artists' title (pageTitle alone, not in a row) sat 24
    /// higher than every other page's.
    /// A grid's tiles light 8 past their art inside their cells (Style's
    /// `.grid-tile`), so the grid starts 8 sooner, left and top, and its
    /// cells' 16 past the art end in the margin at the right.
    /// Before the library is in, or when it could not be read, the status
    /// in the list's place, as the Mac's LibraryStatusView: not an empty
    /// grid under its title.
    private static func listPage(_ heading: Widget, _ list: Widget, grid: Bool) -> Widget {
        let scroller = scrolled(list).expand(vertical: true)
        gtk_widget_set_margin_top(scroller, grid ? 16 : 24)
        let status = vbox().expand(vertical: true)
        let stack = gtk_stack_new()!
        gtk_stack_add_child(ptr(stack), scroller)
        gtk_stack_add_child(ptr(stack), status)
        observe(status) {
            let waiting = app.library.tracks.isEmpty
            clear(status)
            if waiting { append(HomePage.libraryStatus(), to: status) }
            gtk_stack_set_visible_child(ptr(stack), waiting ? status : scroller)
        }
        let column = vbox([heading, stack])
        observe(column) {
            let margin = PageMeasure.shared.margin
            gtk_widget_set_margin_start(heading, margin)
            gtk_widget_set_margin_end(heading, margin)
            gtk_widget_set_margin_start(list, grid ? margin - 8 : margin)
            gtk_widget_set_margin_end(list, grid ? margin - 16 : margin)
        }
        return column
    }

    /// Tiles that wrap to the window's width.
    static func flow(_ tiles: [Widget]) -> Widget {
        let box = gtk_flow_box_new()!
        gtk_flow_box_set_column_spacing(ptr(box), 24)
        gtk_flow_box_set_row_spacing(ptr(box), 24)
        gtk_flow_box_set_selection_mode(ptr(box), GTK_SELECTION_NONE)
        gtk_flow_box_set_max_children_per_line(ptr(box), 12)
        gtk_flow_box_set_homogeneous(ptr(box), 0)
        gtk_widget_set_valign(box, GTK_ALIGN_START)
        for tile in tiles {
            gtk_flow_box_append(ptr(box), tile)
            // The tile is the button: its wrapper need not take the keys too.
            if let child = gtk_widget_get_parent(tile) { gtk_widget_set_focusable(child, 0) }
        }
        return box
    }

    private static func dropDown(_ names: [String], selected: Int, _ chosen: @escaping (Int) -> Void) -> Widget {
        var strings: [UnsafePointer<CChar>?] = names.map { UnsafePointer(strdup($0)) }
        strings.append(nil)
        let drop = gtk_drop_down_new_from_strings(strings)!
        for string in strings { free(UnsafeMutablePointer(mutating: string)) }
        gtk_drop_down_set_selected(ptr(drop), guint(selected))
        on(drop, "notify::selected") { chosen(Int(gtk_drop_down_get_selected(ptr(drop)))) }
        return drop.named("Sort albums by")
    }
}

// MARK: - One album, artist, playlist, mix or station

enum Pages {
    /// The top of such a page (spec §5, Album): the cover, 32, and at its
    /// foot the title in the serif 40/48, the artist 17/24, the facts, and
    /// 24 under them the one Play and the rest.
    /// `lead`: the line under the title (an album's artists, NameLine).
    private static func heading(art: Widget, title: String, lead: Widget? = nil, facts: Widget, actions: [Widget]) -> Widget {
        let words = vbox(spacing: 0, [label(title, "serif", "page-title", lines: 3)])
        if let lead {
            gtk_widget_set_margin_top(lead, 4)
            append(lead, to: words)
        }
        gtk_widget_set_margin_top(facts, 4)
        append(facts, to: words)
        // Every gap in the row the small one, 8, wide or narrow, as on the
        // Mac and the iPad.
        let buttons = hbox(spacing: 8, actions)
        gtk_widget_set_margin_top(buttons, 24)
        append(buttons, to: words)
        let top = hbox(spacing: 32, [art.align(horizontal: GTK_ALIGN_START), words.expand(horizontal: true).align(vertical: GTK_ALIGN_END)])
        gtk_widget_set_margin_top(top, 24)
        // A narrow page (under 720) has the words under the cover, as the
        // iPhone's head: beside it a long title was cut off, and Shuffle
        // with it, past the window's edge (SYSTEM.md's audit).
        observe(top) {
            let narrow = PageMeasure.shared.margin == 24
            gtk_orientable_set_orientation(ptr(top), narrow ? GTK_ORIENTATION_VERTICAL : GTK_ORIENTATION_HORIZONTAL)
            gtk_box_set_spacing(ptr(top), narrow ? 24 : 32)
        }
        return top
    }

    private static func facts(_ parts: [String?]) -> Widget {
        label(parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "), "t13", "fact", lines: 2)
    }

    /// A playlist's facts: Not counted when marked, and with several
    /// accounts on, the one server it lives on ("12 songs · on Navidrome",
    /// docs/MULTI-SERVER.md section 8), as the Mac's head says it.
    private static func playlistFacts(_ length: String, _ id: ItemID) -> String {
        let line = app.player.notCounted.fact(length, .playlist, id)
        guard let name = app.library.accountNames(of: id).first else { return line }
        return "\(line) · \(ServerWords.onServer(name))"
    }

        /// The cover follows the page: 224, 160 under 720.
    private static func cover() -> Art {
        let art = Art(PageMeasure.shared.cover)
        observe(art.widget) { art.resize(PageMeasure.shared.cover) }
        return art
    }

    /// The hairline 32 under the heading, 24 over the rows.
    private static func rule() -> Widget {
        let line = hairline()
        gtk_widget_set_margin_top(line, 32)
        gtk_widget_set_margin_bottom(line, 24)
        return line
    }

    static func open(_ album: Album) {
        let all = app.library.tracks(inAlbum: album.id)
        // The versions left on in the filter (versionFilter): Play, Shuffle,
        // the rows and the counts take their songs, in the album's order;
        // the download and the ⋮ the whole album.
        let kinds = TrackVersion.kinds(of: all)
        var off: Set<TrackVersion> = []
        var tracks = all
        // The file's own numbers, from the whole album, so a version's songs
        // keep theirs (AlbumNumbers).
        let numbers = AlbumNumbers.of(all)
        let context = QueueContext(.album(album.id), title: album.name)
        let art = cover()
        art.show(album.artwork, sleeve: TitleSleeve.Words(album: album))
        let artist = album.primaryArtist.flatMap { app.library.artist($0) }
        let menuButton = moreButton([], square: true)
        // The tile's menu, without the Play the page has; made again as the
        // album's rating changes, so its tick is the server's.
        observe(menuButton) {
            gtk_menu_button_set_popover(ptr(menuButton), popoverMenu(albumMenu(album, play: false, heart: false)))
        }
        // The first genre of a joined tag ("Folk; Acoustic" is Folk), as
        // Genres lists them and the Mac's head says it.
        let albumFacts = facts([])
        // The songs, under "Disc 1", "Disc 2" when the album has more than
        // one, as the Mac's page; made again when the versions change.
        let songs = vbox()
        func fillSongs() {
            clear(songs)
            var discs: [(number: Int, tracks: [Track])] = []
            for track in tracks {
                let number = track.discNumber ?? 1
                if let last = discs.indices.last, discs[last].number == number {
                    discs[last].tracks.append(track)
                } else {
                    discs.append((number, [track]))
                }
            }
            let one = TrackVersion.only(kinds, without: off) != nil
            let albumArtists = album.artists.map(\.name).joined(separator: "; ")
            for (index, disc) in discs.enumerated() {
                if discs.count > 1 {
                    let title = sectionTitle("Disc \(disc.number)", below: 8)
                    if index == 0 { gtk_widget_set_margin_top(title, 0) }
                    append(title, to: songs)
                }
                // On an album every song is the album artist's unless it says so.
                // The names, not artistLine: that joins them with ", ", so two
                // album artists would read as one name and both show as guests.
                let list = trackList(disc.tracks, numbers: { numbers[$0.id] }, queue: { tracks }, context: { context },
                                     subtitle: { UpNextList.guests($0, besides: albumArtists) },
                                     name: { one ? TrackVersion.read($0.name).title : nil })
                append(list.widget, to: songs)
            }
        }
        func baseFacts() -> String {
            [album.year.map(String.init), LibraryIndex.genreNames(album.genres).first,
             LibraryText.length(count: tracks.count, duration: tracks.reduce(0) { $0 + $1.duration })]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }
        var base = baseFacts()
        // "· Not counted" while the album is marked.
        observe(albumFacts) { setText(albumFacts, app.player.notCounted.fact(base, .album, album.id)) }
        // Each of its artists opens theirs, under the title.
        let lead = NameLine("t17")
        lead.show(album.artistLine, Lead.artists(album.artists))
        lead.widget.isVisible = !album.artistLine.isEmpty
        let top = heading(art: art.widget, title: album.name, lead: lead.widget,
                          facts: albumFacts,
                          actions: [
            playButton { app.player.play(tracks, context: context) },
            quietButton("Shuffle") { app.player.play(tracks, context: context, shuffled: true) },
            // Then squares of one kind: the filter, the download, the
            // heart, the ⋮, as the Mac's head.
            hbox(spacing: 8, (kinds.isEmpty ? [] : [versionFilter(kinds) { chosen in
                     off = chosen
                     tracks = TrackVersion.tracks(all, without: chosen)
                     fillSongs()
                     base = baseFacts()
                     setText(albumFacts, app.player.notCounted.fact(base, .album, album.id))
                 }])
                 + [downloadControl(.album(album.id), name: album.name, square: true) { OfflineCollection(album: album, tracks: all) },
                    heartButton(square: true) { .album(album.id) }, menuButton]),
        ])
        keep(art, on: raw(top), as: "art")
        fillSongs()
        let column = vbox([top, rule()])
        append(songs, to: column)
        if let artist {
            let others = app.library.albums(by: artist).filter { $0.id != album.id }
            if !others.isEmpty {
                append(sectionTitle("More by \(artist.name)"), to: column)
                append(shelf(others.map { albumTile($0, fact: $0.year.map(String.init) ?? "") }), to: column)
            }
        }
        Stats.track(.screen, ["name": "album"])
        Nav.push(album.name, pageColumn(column), shows: .album(album.id))
    }

    static func open(_ artist: Artist) {
        let seed = StationSeed.artist(key: artist.key, name: artist.name, id: artist.id)
        let all = app.library.tracks(by: artist)
        let context = QueueContext(.artist(artist.id), title: artist.name)
        let art = cover()
        art.show(artist.artwork)
        let albums = app.library.albums(by: artist)
        let top = heading(art: art.widget, title: artist.name,
                          facts: facts([albums.isEmpty ? nil : albums.count == 1 ? "1 album" : "\(albums.count) albums",
                                        LibraryText.songs(all.count)]),
                          actions: [
            // Play in order and Shuffle beside it, as an album's head has
            // them, on every client.
            playButton { app.player.play(all, context: context) },
            quietButton("Shuffle") { app.player.play(all, context: context, shuffled: true) },
            hbox(spacing: 8, [heartButton(square: true) { .artist(artist.id) },
                              moreButton(menuSections([("Play Next", { app.player.playNext(all) }),
                                                       ("Add to Queue", { app.player.addToQueue(all) })],
                                                      [("Start Radio", { app.radio.start(seed) })],
                                                      publicShareItems(.artist(artist))), square: true)]),
        ])
        keep(art, on: raw(top), as: "art")
        let column = vbox([top])
        let topSongs = app.library.topTracks(by: artist, limit: 5)
        if !topSongs.isEmpty {
            // Until something was played they are only the newest album's.
            append(sectionTitle(app.library.hasPlaysOrFavorites(by: artist) ? "Top songs" : "Songs", below: 8), to: column)
            append(trackList(topSongs, context: { context }, subtitle: { $0.albumName ?? "" }).widget, to: column)
        }
        if !albums.isEmpty {
            append(sectionTitle("Albums"), to: column)
            append(shelf(albums.map { albumTile($0, fact: $0.year.map(String.init) ?? "") }), to: column)
        }
        let guest = app.library.appearances(of: artist)
        if !guest.isEmpty {
            append(sectionTitle("Appears on"), to: column)
            append(shelf(guest.map { albumTile($0) }), to: column)
        }
        // Who sounds like them, as on the Mac and the iPhone (LibraryStore's
        // rule, shared): the radio's graph, made again as it learns; the
        // server's when the graph knows nobody, asked once the page is open.
        let similar = vbox().css("group")
        append(similar, to: column)
        var fromServer: [Artist] = []
        var isGone = false
        on(similar, "destroy") { isGone = true }
        func showSimilar() {
            guard !isGone else { return }
            clear(similar)
            defer { measure(column) }
            let found = app.library.similarArtists(to: artist, graph: app.radio.graph, fromServer: fromServer)
            guard !found.isEmpty else { return }
            append(sectionTitle("Similar artists"), to: similar)
            append(shelf(found.map { LibraryPages.artistTile($0) }), to: similar)
        }
        observe(similar) { showSimilar() }
        Task {
            fromServer = await app.library.serverSimilarArtists(to: artist)
            if !fromServer.isEmpty { showSimilar() }
        }
        append(about(artist), to: column)
        Stats.track(.screen, ["name": "artist"])
        Nav.push(artist.name, pageColumn(column), shows: .artist(artist.id))
    }

    /// What the server knows of the artist, last, under Similar artists,
    /// four lines until More, as on every client. At most 700 wide from
    /// the left. A Subsonic server's comes when the page opens
    /// (LibraryStore.loadOverview), so it fills in then.
    private static func about(_ artist: Artist) -> Widget {
        let words = label("", "t15", "fact", lines: 4, selectable: true)
        // A label that fills its room wraps at the room's width, whatever
        // its widest: in a clamp from the left, 700 at most.
        let clamp = adw_clamp_new()!.align(horizontal: GTK_ALIGN_START)
        adw_clamp_set_maximum_size(ptr(clamp), 700)
        adw_clamp_set_tightening_threshold(ptr(clamp), 700)
        adw_clamp_set_child(ptr(clamp), words)
        var whole = false
        var more: Widget!
        more = wordButton("More") {
            whole.toggle()
            gtk_label_set_lines(ptr(words), whole ? -1 : 4)
            gtk_label_set_ellipsize(ptr(words), whole ? PANGO_ELLIPSIZE_NONE : PANGO_ELLIPSIZE_END)
            gtk_button_set_label(ptr(more), whole ? "Less" : "More")
        }
        // Its word on the text's left edge, as the Mac's (WordButton inline).
        gtk_widget_add_css_class(more, "inline")
        let about = vbox(spacing: 8, [sectionTitle("About", below: 0), clamp, more])
        observe(about) {
            let overview = app.library.overview(of: artist) ?? ""
            setText(words, overview)
            about.isVisible = !overview.isEmpty
            // ponytail: a length, not the laid-out lines, says whether More
            // is needed; four lines of about 90 at 700 hold some 360.
            more.isVisible = overview.count > 360
        }
        Task { await app.library.loadOverview(of: artist) }
        return about
    }

    /// A playlist, pushed; or as a place of its own, chosen in the sidebar,
    /// with the sidebar's button at its start. The listener's own (not
    /// someone else's, shared on a Subsonic server) has Add Songs at the
    /// header's end and Delete Playlist in its ⋮, as on the Mac.
    static func open(_ playlist: Playlist, place start: [Widget]? = nil) {
        let context = QueueContext(.playlist(playlist.id), title: playlist.name)
        let own = !playlist.isReadOnly
        let art = cover()
        art.emptyIcon = Glyphs.name("playlists")
        art.show(playlist.artwork)
        let fact = facts([])
        // Edited in place, as on the Mac: a song's menu removes it, and
        // moves it where the server can reorder
        // (ServerCapability.playlistReorder), as does dragging it; on
        // several picked, all of them at once.
        // Set once the page's own functions are there, below.
        var removeSongs: ([Int]) -> Void = { _ in }
        var moveSong: (Int, Int) -> Void = { _, _ in }
        var movePicked: (TrackPicks, Bool) -> Void = { _, _ in }
        // Its songs, all; the list shows the versions left on in the filter
        // (versionFilter), and Play and Shuffle take those. The ⋮, Add Songs
        // and the download take all.
        var all: [Track] = []
        var off: Set<TrackVersion> = []
        var shownKinds: [TrackVersion] = []
        let list = trackList([], context: { context },
                             name: { TrackVersion.only(shownKinds, without: off) == nil ? nil : TrackVersion.read($0.name).title },
                             remove: own ? { removeSongs($0) } : nil,
                             move: own && app.library.can(.playlistReorder, for: playlist.id) ? { moveSong($0, $1) } : nil,
                             movePicked: own && app.library.can(.playlistReorder, for: playlist.id) ? { movePicked($0, $1) } : nil,
                             canMove: { off.isEmpty })
        // The server answers after the page may be gone (replaced, or
        // popped): AdwNavigationView frees it then, so nothing that comes
        // back late touches its widgets, as the artist's Similar artists.
        // The list's own functions are let go of with it: they hold the list,
        // and the list holds them (its rows' Remove and Move).
        var isGone = false
        on(list.widget, "destroy") {
            isGone = true
            removeSongs = { _ in }
            moveSong = { _, _ in }
            movePicked = { _, _ in }
        }
        // Gone from the server: back where the page was opened from, or a
        // place of its own, Home.
        let gone = {
            guard !isGone else { return }
            if start != nil { MainWindow.select(0) } else { adw_navigation_view_pop(ptr(Nav.view)) }
        }
        var more: [(String, () -> Void)] = [
            ("Play Next", { app.player.playNext(all) }),
            ("Add to Queue", { app.player.addToQueue(all) }),
        ]
        let radio: [(String, () -> Void)] = [
            ("Start Radio", {
                Stats.track(.stationStarted, ["seed": "collection", "from": "menu"])
                app.radio.start(.collection(id: playlist.id, name: playlist.name, trackIDs: all.map(\.id)))
            }),
        ]
        let delete: [(String, () -> Void)] = own ? [("Delete Playlist", { Playlists.delete(playlist, then: gone) })] : []
        let moreMenu = moreButton([], square: true)
        // Its own picture, where the server takes one (Extras.swift); the
        // menu made again as Don't Count Plays is ticked.
        var picture: [(String, () -> Void)] = []
        func makeMenu() {
            // Delete on its own, last, as GNOME keeps what cannot be undone.
            let items = menuSections(more, radio, picture + NotCountedUI.items(.playlist, playlist.id, playlist.name), delete)
            gtk_menu_button_set_popover(ptr(moreMenu), popoverMenu(items))
        }
        observe(moreMenu) { makeMenu() }
        PlaylistCover.offer(playlist) { items in
            guard !isGone else { return }
            picture = items
            makeMenu()
        }
        // The version filter, beside the ⋮, made again when the kinds change.
        let filter = hbox()
        // After the filter, as the Mac's head.
        let download = downloadControl(.playlist(playlist.id), name: playlist.name, square: true) {
            OfflineCollection(playlist: app.library.playlists.first { $0.id == playlist.id } ?? playlist, tracks: all)
        }
        // Nothing to play until its songs are in, and none in an empty one,
        // as the Mac's .disabled(tracks.isEmpty).
        let play = playButton { app.player.play(list.items, context: context) }
        let shuffle = quietButton("Shuffle") { app.player.play(list.items, context: context, shuffled: true) }
        for button in [play, shuffle] { button.isSensitive = false }
        let top = heading(art: art.widget, title: playlist.name, facts: fact, actions: [
            play,
            shuffle,
            hbox(spacing: 8, [filter, download, moreMenu]),
        ])
        // A new picture shows at once.
        observe(top) {
            let shown = app.library.playlists.first { $0.id == playlist.id }
            if let artwork = shown?.artwork, shown?.imageTag != playlist.imageTag { art.show(artwork) }
        }
        keep(art, on: raw(top), as: "art")
        // Empty, what to do about it, as the Mac's page says it.
        let empty = vbox()
        empty.isVisible = false
        let column = vbox([top, rule(), empty])
        // Add Songs waits for the songs it has, to tick them: a song added
        // twice stays twice on Jellyfin.
        var isLoaded = false
        // "· Not counted" while the playlist is marked.
        var lengthText = ""
        observe(fact) { setText(fact, playlistFacts(lengthText, playlist.id)) }
        func show(_ tracks: [Track]) {
            guard !isGone else { return }
            isLoaded = true
            all = tracks
            let kinds = TrackVersion.kinds(of: tracks)
            // Kinds no song has any more are forgotten; none left on is all.
            off = off.filter(kinds.contains)
            if kinds.allSatisfy(off.contains) { off = [] }
            if kinds != shownKinds {
                shownKinds = kinds
                clear(filter)
                if !kinds.isEmpty {
                    append(versionFilter(kinds, off: off) { chosen in
                        off = chosen
                        show(all)
                    }, to: filter)
                }
            }
            let shown = TrackVersion.tracks(tracks, without: off)
            list.set(shown)
            // Without an image of its own, the covers of its first
            // albums, as on the iPhone.
            if playlist.artwork == nil { art.show(collage: LibraryIndex.firstCovers(tracks)) }
            lengthText = LibraryText.length(count: shown.count, duration: shown.reduce(0) { $0 + $1.duration })
            setText(fact, playlistFacts(lengthText, playlist.id))
            empty.isVisible = tracks.isEmpty
            for button in [play, shuffle] { button.isSensitive = !shown.isEmpty }
        }
        // A playlist's songs are the server's to say: it changes elsewhere
        // too. Offline, or the server away, the songs it was downloaded
        // with, and a download follows the server: the library's rule, as
        // Siri and the car have it on the iPhone (LibraryStore.tracks(in:offline:)).
        func load() {
            Task {
                do {
                    show(try await app.library.tracks(in: playlist, offline: app.offline))
                } catch {
                    if !isGone { setText(fact, error.localizedDescription) }
                }
            }
        }
        // Gone or moved at once; read again from the server if it said no.
        // The focus stays where the song was, or goes with it: a key
        // pressed again acts on the next song, or moves it on.
        func refocus(_ list: ItemList<Track, TrackRow>, at: Int) {
            guard !list.items.isEmpty else { return }
            list.focus(min(at, list.items.count - 1))
        }
        // Several in one go: one answer from the server, one list shown.
        removeSongs = { [weak list] ats in
            guard let list else { return }
            // The rows' places among the songs shown, as the playlist's.
            let places = all.indices.filter { !off.contains(TrackVersion.read(all[$0].name).version) }
            let chosen = Set(ats.filter(places.indices.contains).map { places[$0] })
            guard let first = ats.min(), !chosen.isEmpty else { return }
            let gone = chosen.sorted().map { all[$0] }
            let tracks = all.indices.filter { !chosen.contains($0) }.map { all[$0] }
            show(tracks)
            refocus(list, at: first)
            // Jellyfin 12.4 removes every place of a song that is in the
            // playlist twice (its entry id is the song's own): then the
            // page shows what the server kept.
            let wasTwice = gone.contains { song in tracks.contains { $0.id == song.id } }
            Task {
                do {
                    try await app.library.remove(gone, from: playlist)
                    if wasTwice { load() }
                } catch {
                    MainWindow.toast(error.localizedDescription)
                    load()
                }
            }
        }
        moveSong = { [weak list] from, to in
            guard let list, off.isEmpty, list.items.indices.contains(from), list.items.indices.contains(to) else { return }
            var tracks = list.items
            let moved = tracks.remove(at: from)
            tracks.insert(moved, at: to)
            show(tracks)
            refocus(list, at: to)
            Task {
                do {
                    try await app.library.move(moved, in: playlist, to: to)
                } catch {
                    MainWindow.toast(error.localizedDescription)
                    load()
                }
            }
        }
        // Move to Top, Move to Bottom on several: shown at once, then the
        // server's moves one after the other (LibraryStore.move).
        movePicked = { [weak list] picks, toTop in
            guard let list, off.isEmpty else { return }
            let moving = picks.tracks(at: picks.rows.min() ?? 0, in: list.items)
            guard moving.count > 1 else { return }
            let count = list.items.count
            show(picks.moved(list.items, toTop: toTop))
            refocus(list, at: toTop ? 0 : count - 1)
            Task {
                do {
                    try await app.library.move(moving, in: playlist, toTop: toTop, count: count)
                } catch {
                    MainWindow.toast(error.localizedDescription)
                    load()
                }
            }
        }
        // Read again when Add Songs closes, with what it added.
        func addSongs() {
            guard isLoaded else { return }
            Playlists.addSongs(to: playlist, has: Set(all.map(\.id))) { load() }
        }
        let line = label(own ? "Add songs from your library, or choose Add to Playlist… in any song’s or album’s menu." : "No songs yet.",
                         "fact", lines: 0)
        append(line, to: empty)
        // Its word on the line's left edge, as the artist's More.
        if own { append(wordButton("Add Songs") { addSongs() }.css("inline"), to: empty) }
        load()
        Stats.track(.screen, ["name": "playlist"])
        var end: [Widget] = []
        if own { end.append(iconButton("list-add-symbolic", "Add Songs", "flat") { addSongs() }.align(vertical: GTK_ALIGN_CENTER)) }
        if let start {
            Nav.show(Nav.page(playlist.name, pageList(column, list), start: start, end: end, shows: .playlist(playlist.id)))
        } else {
            Nav.push(playlist.name, pageList(column, list), end: end, shows: .playlist(playlist.id))
        }
    }

    /// A genre's page, as the Mac's (GenreDetailView): its collage as the
    /// head's cover, how many songs and how long, Play, Shuffle and ⋮ with
    /// Start Radio; then its albums in tiles. Only the library is read: a
    /// genre the server has no item of that name for has an id of the
    /// app's own.
    static func open(_ genre: Genre) {
        let tracks = app.library.tracks(inGenre: genre)
        let albums = app.library.albums(inGenre: genre)
        let context = QueueContext(.genre(genre.name), title: genre.name)
        let art = cover()
        art.emptyIcon = Glyphs.name("genres")
        art.show(collage: LibraryPages.genreCovers(genre))
        let seed = StationSeed.genre(key: genre.key, name: genre.name)
        let actions = [
            playButton { app.player.play(tracks, context: context) },
            quietButton("Shuffle") { app.player.play(tracks, context: context, shuffled: true) },
            moreButton([("Start Radio", {
                Stats.track(.stationStarted, ["seed": Stats.seed(seed), "from": "menu"])
                app.radio.start(seed)
            })], square: true),
        ]
        for action in actions where tracks.isEmpty { gtk_widget_set_sensitive(action, 0) }
        let top = heading(art: art.widget, title: genre.name,
                          facts: facts([tracks.isEmpty ? "No songs in the library carry this genre."
                                                       : LibraryText.length(count: tracks.count, duration: tracks.reduce(0) { $0 + $1.duration })]),
                          actions: actions)
        keep(art, on: raw(top), as: "art")
        let column = vbox([top])
        if !albums.isEmpty {
            // The first 60: a broad genre has a thousand, each tile and its
            // cover made at once. See All has them all, making what shows.
            let title = "\(genre.name) Albums"
            let all = albums.count > 60 ? { Nav.push(title, LibraryPages.albumGrid(title) { app.library.albums(inGenre: genre) }) } : nil
            append(sectionTitle("Albums", seeAll: all), to: column)
            append(LibraryPages.flow(albums.prefix(60).map { albumTile($0) }), to: column)
        }
        Stats.track(.screen, ["name": "genre"])
        Nav.push(genre.name, pageColumn(column), shows: .genre(genre.id))
    }

    /// Each playlist's first covers, by its id and how many songs it has:
    /// asked of the server once for the sidebar, the tiles and the choosers
    /// alike, and again when songs come or go.
    /// ponytail: a playlist reordered with as many songs keeps its old
    /// covers until the app opens again; its page shows the new ones.
    private static var playlistCovers: [String: [Artwork]] = [:]

    /// A playlist's picture, one rule wherever it shows: its own (the
    /// server's, Jellyfin's or Navidrome's mosaic), else the covers of its
    /// first albums, as its page and the iPhone's have it. `shows`: whether
    /// `art` still shows this playlist when its songs come in (a reused
    /// row may show another by then).
    static func showCover(of playlist: Playlist, on art: Art, shows: @escaping () -> Bool = { true }) {
        art.show(playlist.artwork)
        guard playlist.artwork == nil else { return }
        let key = "\(playlist.id) \(playlist.trackCount ?? -1)"
        if let known = playlistCovers[key] { return art.show(collage: known) }
        // Held until its songs are in: its tile or row may be gone by then
        // (songs added to a new playlist make the tiles again).
        g_object_ref(raw(art.widget))
        Task {
            defer { g_object_unref(raw(art.widget)) }
            guard let tracks = try? await app.library.tracks(in: playlist) else { return }
            let covers = LibraryIndex.firstCovers(tracks)
            playlistCovers[key] = covers
            if shows() { art.show(collage: covers) }
        }
    }

    static func open(_ mix: Mix) {
        let context = QueueContext(.mix(mix.id), title: mix.title)
        let art = cover()
        art.show(collage: mix.artwork)
        let top = heading(art: art.widget, title: mix.title, lead: mix.subtitle.isEmpty ? nil : label(mix.subtitle, "t17"),
                          facts: facts([LibraryText.length(count: mix.tracks.count, duration: mix.duration)]), actions: [
            playButton {
                Stats.track(.mixPlayed)
                app.player.play(mix.tracks, context: context)
            },
            quietButton("Shuffle") { app.player.play(mix.tracks, context: context, shuffled: true) },
            // Then its squares, the download and the ⋮, as the Mac's head;
            // the ⋮ in a song's order (SYSTEM.md, Menus).
            hbox(spacing: 8, [
                downloadControl(.mix(mix.id), name: mix.title, square: true) { OfflineCollection(mix: mix) },
                moreButton(menuSections([("Play Next", { app.player.playNext(mix.tracks) }),
                                         ("Add to Queue", { app.player.addToQueue(mix.tracks) })],
                                        [("Save as Playlist…", {
                                            saveAsPlaylist(mix.tracks, named: mix.title, what: "mix", changes: "has changed")
                                         }),
                                         ("Add to Playlist…", { Playlists.add(mix.tracks) }),
                                         ("Start Radio", { app.radio.start(mix.stationSeed) })]), square: true),
            ]),
        ])
        keep(art, on: raw(top), as: "art")
        let list = trackList(mix.tracks, context: { context })
        Stats.track(.mixOpened)
        Nav.push(mix.title, pageList(vbox([top, rule()]), list), shows: .mix(mix.id))
    }

    /// A station's page: what it would play, before it plays. Play plays
    /// the list shown (RadioController keeps the session that chose it);
    /// New Picks draws another.
    static func open(_ station: Station) {
        let art = StationArt(224)
        art.show(station)
        var picks: [RadioPick] = []
        let list = ItemList<RadioPick, TrackRow>(
            singleClick: false,
            make: {
                let row = TrackRow()
                return (row.widget, row)
            },
            fill: { row, pick, _ in row.show(pick.track) },
            activate: { _, index, items in app.radio.start(station, preview: items, from: index) })
        list.widget.css("rows")
        let fact = facts([station.subtitle, "Choosing songs…"])
        // The choice comes back after the page may be gone, as the
        // playlist's songs do.
        var isGone = false
        on(list.widget, "destroy") { isGone = true }
        func choose(_ seed: UInt64) {
            Task {
                let chosen = await app.radio.preview(station, randomSeed: seed)
                guard !isGone else { return }
                // The same list given back: the rows stay, where they were
                // scrolled to, rather than drawn again.
                if chosen.map(\.id) != picks.map(\.id) { list.set(chosen) }
                picks = chosen
                // Why it knows less than it might, as the Mac's head says it
                // (RadioController.sourceTrouble).
                setText(fact, [station.subtitle, chosen.isEmpty ? "Nothing in your library for this station yet." : "Starts with these, then plays on.",
                               app.radio.sourceTrouble?.text]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
            }
        }
        let top = heading(art: art.widget, title: station.title, facts: fact, actions: [
            playButton { app.radio.start(station, preview: picks) },
            quietButton("New Picks") { choose(app.radio.drawPageSeed(for: station)) },
        ])
        keep(art, on: raw(top), as: "art")
        let column = vbox([top, rule(), list.widget])
        // The library or the graph moved: asked again, by the same draw. The
        // radio gives back the list shown unless the songs to choose from
        // changed (RadioController.shownPages): it stays as it is while
        // songs from it play, until New Picks.
        observe(column) {
            _ = app.radio.previewInputs
            _ = app.radio.sourceTrouble
            choose(app.radio.pageSeed(for: station))
        }
        Stats.track(.stationPage, ["seed": Stats.seed(station.seed)])
        // Its ⋮ at the header's end, where the Mac's bar has it: the songs
        // shown kept as a playlist, after the station has moved on.
        let more = moreButton([("Save as Playlist…", {
                                   saveAsPlaylist(songs(of: station, picks: picks),
                                                  named: "\(station.title), \(Date().formatted(date: .abbreviated, time: .omitted))",
                                                  what: "station", changes: "has moved on")
                               }),
                               ("Add to Playlist…", { Playlists.add(songs(of: station, picks: picks)) })])
        Nav.push(station.title, pageColumn(column), end: [more], shows: .station(station.id))
    }

    /// The songs on a station's page: the list, or on the air the song
    /// playing and what is queued. Each once, and none with a thumbs down.
    private static func songs(of station: Station, picks: [RadioPick]) -> [Track] {
        let onAir = app.radio.stationOnAir(player: app.player)?.id == station.id
        let tracks = onAir ? ([app.player.current].compactMap { $0 } + app.player.upNext).map(\.track) : picks.map(\.track)
        var seen: Set<ItemID> = []
        return tracks.filter { !app.radio.disliked.contains($0.id) && seen.insert($0.id).inserted }
    }

    /// Save as Playlist…: a station's "Radiohead Radio, Nov 15, 2026", the
    /// station as it was that day, or a mix's own name, a name to change if
    /// the listener likes; then where it is, as GNOME tells such news.
    private static func saveAsPlaylist(_ songs: [Track], named suggested: String, what: String, changes: String) {
        guard !songs.isEmpty else { return }
        askName("Save as Playlist",
                "A playlist with these \(songs.count) songs, on your \(app.library.serverKind) server, to keep after the \(what) \(changes).",
                placeholder: "Playlist Name", text: suggested, action: "Save") { typed in
            Task {
                do {
                    let saved = try await app.library.createPlaylist(named: typed.isEmpty ? suggested : typed, with: songs)
                    Stats.track(.playlistCreated, ["from": what])
                    MainWindow.toast("“\(saved.name)” is in your playlists now.", button: "Show Playlist") { open(saved) }
                    Playlists.sayLeftOut(songs.count - (saved.trackCount ?? 0), from: saved)
                } catch {
                    MainWindow.toast(error.localizedDescription)
                }
            }
        }
    }
}
