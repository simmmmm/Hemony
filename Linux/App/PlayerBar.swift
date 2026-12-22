// The player's bar under the window, in three zones as the desktop's music
// players have it (Spotify, Feishin): the song at the left, the transport
// and where it is in the song in the middle of the window, the volume and
// the panel's buttons at the right. Hidden until there is a song.
//
// It was redrawn because its proportions were off. So the middle is the
// window's middle, whatever the song's title, and the zones keep their
// shares from 760 to 2560 wide (ThreeZones).

import CAdw
import CGlue
import Foundation
import JukeboxKit

enum PlayerBar {
    /// What a narrow window changes (MainWindow's breakpoints): the volume
    /// becomes a button below 900, the times go below 600.
    private(set) static var times: [Widget] = []
    private(set) static var volume: Widget!
    private(set) static var volumeButton: Widget!
    /// The heart and Not This beside the song; below 900 only in its menu.
    private(set) static var songActions: Widget!
    /// The song's lines that slide under the pointer (marquee.c).
    private static var lines: [Widget] = []

    /// The pointer over the song or gone: its long lines slide to show
    /// their ends, and come back.
    static func slide(_ on: Bool) {
        for line in lines { jb_marquee_hover(line, on ? 1 : 0) }
    }

    // Measures from the designer's spec (docs/design/SYSTEM.md, the player bar):
    // 88 tall (12 + Play 40 + 8 + the position 16 + 12), cover 56, buttons
    // 32, Play 40, the times 40 wide.
    static func make() -> Widget {
        // The song, only as wide as its content: the cover and the words
        // open Now Playing.
        let art = Art(56)
        let title = label("", "bar-title")
        let artist = label("", "fact", "bar-fact")
        // On a station, a line of its own under the artist: the template
        // mark 12 and the name in the accent.
        // Title 20, 4, the artist 16; on a station 4 and its line 16: 60,
        // within the bar's 64 between its paddings, so the bar stays 88.
        // A line longer than the column fades at its edge and slides under
        // the pointer to show its end (marquee.c).
        let stationMark = gtk_image_new_from_icon_name(Glyphs.name("radio"))!.css("accent")
        gtk_image_set_pixel_size(ptr(stationMark), 12)
        let stationName = label("", "bar-fact", "accent")
        // As wide as their words, so the links laid over them (below) are too.
        let station = hbox(spacing: 4, [stationMark, stationName]).css("covered")
        let titleLine = jb_marquee_new(title, nil)!.align(horizontal: GTK_ALIGN_START)
        let artistOnly = jb_marquee_new(artist, nil)!
        let stationLine = jb_marquee_new(station, nil)!.align(horizontal: GTK_ALIGN_START)
        lines = [titleLine, artistOnly, stationLine]
        // "Lossless" after the artist, beside its words, not in them: the
        // link below lies over the name alone (losslessTag), and the name
        // fades before the label, which stays whole.
        let lossless = losslessTag("bar-fact", "fact")
        let artistLine = hbox(spacing: 4, [artistOnly, lossless]).align(horizontal: GTK_ALIGN_START)
        // 4 between every line, the station's too.
        let words = vbox(spacing: 4, [titleLine, vbox(spacing: 4, [artistLine, stationLine])]).align(vertical: GTK_ALIGN_CENTER)
        // The tile's own hover, 8 past the cover and the words on every
        // side (Style's button.tile): the bar had taken its padding away, so
        // the hover ended flush on the words.
        // The words one fixed width, 232 (the song 300 with its cover), so
        // the heart and the bar's middle stay put from song to song; a
        // longer line fades at the edge. The Mac's bar the same.
        let fixedWords = adw_clamp_new()!
        adw_clamp_set_maximum_size(ptr(fixedWords), 232)
        adw_clamp_set_tightening_threshold(ptr(fixedWords), 232)
        adw_clamp_set_child(ptr(fixedWords), words)
        gtk_widget_set_size_request(fixedWords, 232, -1)
        let song = tileButton(hbox(spacing: 12, [art.widget, fixedWords])) { NowPlayingPage.open() }
        // The screen it opens is Full Player, as the panel took the name
        // Now Playing.
        song.tooltip("Full Player").align(vertical: GTK_ALIGN_CENTER)
        // The pointer over the song, a click may follow: Now Playing's sleeve
        // drawn now, at the room's size as it is now (the window may have
        // changed since the song began; a sleeve takes 100 ms or more).
        let hover = gtk_event_controller_motion_new()!
        on(raw(hover), "enter") {
            NowPlayingPage.prepare()
            NowPlayingPage.showLand(ahead: true)
        }
        gtk_widget_add_controller(song, hover)
        // The artist's name opens the artist, as Go to Artist does: the song's first artist, when the library
        // knows them; else the name stays words of the song. On a station
        // its name shows the panel on Up Next, what the station plays next,
        // and never closes it. Each is a button of its own
        // laid over its words in the song, not one inside the other: the
        // song's button stays the cover.
        // Each artist its own link, and the title its album's, as
        // everywhere a name shows (NameLine). The cover still opens Full
        // Player. Each line's links slide and fade with its words, clipped
        // to the same column (over).
        let artistLinks = NameLine("fact", "bar-fact")
        let titleLink = NameLine("bar-title")
        let stationLinkMark = gtk_image_new_from_icon_name(Glyphs.name("radio"))!.css("accent")
        gtk_image_set_pixel_size(ptr(stationLinkMark), 12)
        let stationLinkName = label("", "bar-fact", "accent")
        let stationLink = link(hbox(spacing: 4, [stationLinkMark, stationLinkName]), "Now Playing") {
            app.panel.show(.upNext)
        }
        let titleOver = over(titleLine, titleLink.widget)
        let artistOver = over(artistOnly, artistLinks.widget)
        let stationOver = over(stationLine, stationLink)
        let songWithLinks = gtk_overlay_new()!.align(vertical: GTK_ALIGN_CENTER)
        gtk_overlay_set_child(ptr(songWithLinks), song)
        gtk_overlay_add_overlay(ptr(songWithLinks), titleOver)
        gtk_overlay_add_overlay(ptr(songWithLinks), artistOver)
        gtk_overlay_add_overlay(ptr(songWithLinks), stationOver)
        // The pointer anywhere over the song, its links too: its long lines
        // slide to show their ends, and come back when it leaves.
        let sliding = gtk_event_controller_motion_new()!
        on(raw(sliding), "enter") { slide(true) }
        on(raw(sliding), "leave") { slide(false) }
        gtk_widget_add_controller(songWithLinks, sliding)
        g_signal_connect_data(raw(songWithLinks), "get-child-position", unsafeBitCast(placeLink, to: GCallback.self), nil, nil, GConnectFlags(0))
        contextMenu(on: songWithLinks) { songMenu() }
        // Not This on a station, then the heart (32 each, 4 apart).
        let notThis = iconButton(Glyphs.name("not-this"), ServerWords.notThis, "flat") {
            if let track = app.player.currentTrack { app.radio.dislike(track) }
        }
        let heart = heartButton { app.player.currentTrack.map { .track($0.id) } }
        songActions = hbox(spacing: 4, [notThis, heart]).align(vertical: GTK_ALIGN_CENTER)
        // Its own width, down to its zone's: then the song's lines fade
        // sooner rather than push the middle aside.
        let songZone = hbox(spacing: 16, [songWithLinks, songActions]).align(horizontal: GTK_ALIGN_START, vertical: GTK_ALIGN_CENTER)
        songZone.margins(horizontal: 16)

        // The transport, over where it is in the song. Play keeps
        // libadwaita's own fill, never the accent: the page's Play is the
        // one filled button.
        let previous = iconButton("media-skip-backward-symbolic", "Previous", "flat") { app.player.previous() }
        let play = iconButton("media-playback-start-symbolic", "Play", "circular", "play") { app.player.togglePlayPause() }
        let next = iconButton("media-skip-forward-symbolic", "Next", "flat") { app.player.next() }
        // Shuffle and repeat flank the transport, as every desktop player
        // has them: lit in the accent while on. A station chooses its own
        // order, so there they rest, dimmed.
        let shuffle = gtk_toggle_button_new()!.css("flat", "mode").named("Shuffle")
        gtk_button_set_icon_name(ptr(shuffle), "media-playlist-shuffle-symbolic")
        var isSettingMode = false
        on(shuffle, "toggled") { if !isSettingMode { app.player.toggleShuffle() } }
        let again = iconButton("media-playlist-repeat-symbolic", "Repeat", "flat", "mode") { app.player.cycleRepeat() }
        let transport = hbox(spacing: 16, [shuffle, previous, play, next, again]).align(horizontal: GTK_ALIGN_CENTER)
        observe(transport) {
            let player = app.player
            let station = player.context?.isRadio == true
            shuffle.isSensitive = player.hasTrack && !station
            again.isSensitive = player.hasTrack && !station
            isSettingMode = true
            gtk_toggle_button_set_active(ptr(shuffle), player.isShuffled ? 1 : 0)
            isSettingMode = false
            if player.isShuffled { gtk_widget_add_css_class(shuffle, "accent") } else { gtk_widget_remove_css_class(shuffle, "accent") }
            setIcon(again, player.repeatMode == .one ? "media-playlist-repeat-song-symbolic" : "media-playlist-repeat-symbolic")
            if player.repeatMode == .off { gtk_widget_remove_css_class(again, "accent") } else { gtk_widget_add_css_class(again, "accent") }
            // The mode in the name Orca says, as the Mac's label has it;
            // on a station the reason only as the tooltip, its description.
            again.named(player.repeatMode == .off ? "Repeat" : player.repeatMode == .all ? "Repeat All" : "Repeat One")
            if station { again.tooltip("The station chooses the order") }
            shuffle.tooltip(station ? "The station chooses the order" : "Shuffle")
        }

        let elapsed = label("0:00", "fact", "times", "bar-fact").size(width: 40)
        let total = label("0:00", "fact", "times", "bar-fact").size(width: 40)
        gtk_label_set_xalign(ptr(elapsed), 1)
        times = [elapsed, total]
        let scale = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, 0, 1, 1)!
        gtk_scale_set_draw_value(ptr(scale), 0)
        scale.expand(horizontal: true).named("Position")
        // The listener's hand on the slider, as against the song moving it:
        // a drag seeks once it rests, not at every step of the way.
        var isSetting = false
        var seekTask: Task<Void, Never>?
        on(scale, "value-changed") {
            guard !isSetting else { return }
            let target = gtk_range_get_value(ptr(scale))
            setText(elapsed, target.clock)
            seekTask?.cancel()
            seekTask = Task {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                app.player.seek(to: target)
                seekTask = nil
            }
        }
        let position = hbox(spacing: 8, [elapsed, scale, total])
        let middle = vbox(spacing: 8, [transport, position]).align(vertical: GTK_ALIGN_CENTER)

        // The tools: the panel's two buttons (Panel.swift), then the level;
        // below 900 the level is a button with the slider in its popover.
        let lyrics = panelButton("media-view-subtitles-symbolic", "Lyrics", .lyrics)
        // The panel is Now Playing.
        let upNext = panelButton("view-list-ordered-symbolic", "Now Playing", .upNext)
        let (speaker, level) = (gtk_image_new_from_icon_name("audio-volume-high-symbolic")!, levelScale(width: 96))
        volume = hbox(spacing: 8, [speaker, level])
        gtk_widget_set_margin_start(volume, 8)
        let popover = gtk_popover_new()!
        gtk_popover_set_child(ptr(popover), levelScale(width: 160).margins(8))
        volumeButton = gtk_menu_button_new()!.css("flat").named("Volume")
        gtk_menu_button_set_popover(ptr(volumeButton), popover)
        volumeButton.isVisible = false
        gtk_widget_set_margin_start(volumeButton, 8)
        // Lyrics shows only where there are lyrics to be had (the server's,
        // or LRCLIB's when Preferences allow it), as on the iPhone.
        observe(lyrics) { lyrics.isVisible = lyricsToBeHad() }
        // Off for a song with none, once that is known (Panel.swift); the
        // song playing asked of the server here, so the button knows
        // (LyricsFinder: LRCLIB only once the lyrics open).
        observe(lyrics) { gtk_widget_set_sensitive(lyrics, songHasNoLyrics() ? 0 : 1) }
        var asked: ItemID?
        observe(lyrics) {
            guard lyricsToBeHad(), let server = app.server, let track = app.player.currentTrack,
                  track.id != asked else { return }
            asked = track.id
            LyricsFinder.shared.prefetchFromServer(track, server: server)
        }
        let tools = hbox(spacing: 8, [NotCountedUI.sign(), lyrics, upNext, playOnButton(), volume, volumeButton]).align(horizontal: GTK_ALIGN_END, vertical: GTK_ALIGN_CENTER)
        tools.margins(horizontal: 16)

        let bar = ThreeZones.make(songZone, middle, tools).css("player-bar")
        observe(bar) {
            let player = app.player
            let track = player.currentTrack
            bar.isVisible = track != nil
            art.show(track?.artwork, sleeve: track.map(TitleSleeve.Words.init(track:)))
            setText(title, track?.name ?? "")
            let line = track?.artistLine ?? ""
            setText(artist, line)
            lossless.isVisible = !line.isEmpty && player.playsLossless
            let artists = track.map(Lead.artists(of:)) ?? []
            artistLinks.show(line, artists)
            let album = track.map { Lead.album(of: $0, as: $0.name) } ?? []
            titleLink.show(track?.name ?? "", album)
            // Laid over the words, which are then not drawn; with nothing
            // to open, the words alone.
            for (links, words, opens) in [(artistOver, artist, !line.isEmpty && !artists.isEmpty),
                                          (titleOver, title, !album.isEmpty)] {
                links.isVisible = opens
                if opens { gtk_widget_add_css_class(words, "covered") } else { gtk_widget_remove_css_class(words, "covered") }
            }
            let onStation = player.context?.station
            stationLine.isVisible = onStation != nil
            stationOver.isVisible = onStation != nil
            setText(stationName, onStation?.title ?? "")
            setText(stationLinkName, onStation?.title ?? "")
            notThis.isVisible = onStation != nil
            let disliked = track.map { app.radio.disliked.contains($0.id) } ?? false
            if disliked { gtk_widget_add_css_class(notThis, "given") } else { gtk_widget_remove_css_class(notThis, "given") }
            setIcon(play, player.isPlaying ? "media-playback-pause-symbolic" : "media-playback-start-symbolic")
            play.named(player.isPlaying ? "Pause" : "Play")
        }
        observe(speaker) {
            let icon = app.player.volume == 0 ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"
            gtk_image_set_from_icon_name(ptr(speaker), icon)
            gtk_menu_button_set_icon_name(ptr(volumeButton), icon)
        }
        // The clock apart: it moves twice a second, the rest when a song does.
        observe(scale) {
            let player = app.player
            setText(total, player.duration.clock)
            guard seekTask == nil else { return }
            isSetting = true
            gtk_range_set_range(ptr(scale), 0, max(1, player.duration))
            gtk_range_set_value(ptr(scale), player.elapsed)
            isSetting = false
            setText(elapsed, player.elapsed.clock)
        }
        return bar
    }

    /// "· Lossless" after the playing song's artist, while the song is heard
    /// as its lossless file is (PlayQueue.playsLossless): a small label
    /// after the artist's name, a bullet between. The line's own size and ink (`classes`), the word in
    /// small caps (Style's `lossless`), never cut: the artist gives way
    /// first (in the bar it fades, marquee.c). Apple's is NowPlayingParts' ArtistLine. Hidden until it is so.
    static func losslessTag(_ classes: String...) -> Widget {
        let tag = gtk_label_new("· Lossless")!
        for name in classes + ["lossless"] { gtk_widget_add_css_class(tag, name) }
        // Heard as "Lossless", not "dot Lossless": after the artist, so
        // Orca reads "Artist, Lossless".
        jb_accessible_label(tag, "Lossless")
        tag.isVisible = false
        return tag
    }

    /// A button of words for the song's overlay (over).
    private static func link(_ content: Widget, _ name: String,
                             action: @escaping @MainActor () -> Void) -> Widget {
        let button = gtk_button_new()!.css("bar-link").tooltip(name)
        gtk_button_set_child(ptr(button), content)
        on(button, "clicked", action)
        return button
    }

    /// `links` laid over `line` in the song (placeLink), at its place and
    /// size: the same words, so they line up, and moved and faded with
    /// them (marquee.c). The words under them are not drawn while they
    /// show (Style's `covered`).
    private static func over(_ line: Widget, _ links: Widget) -> Widget {
        let follower = jb_marquee_new(links, line)!
        g_object_set_data(ptr(raw(follower)), "jukebox-over", raw(line))
        return follower
    }

    /// The song's overlay places each link where its words are, once the
    /// song's button is laid out (the overlay lays out its child first).
    private static let placeLink: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
                                                  UnsafeMutablePointer<GdkRectangle>?, UnsafeMutableRawPointer?) -> gboolean = { overlay, link, place, _ in
        guard let overlay, let link, let place,
              let words = g_object_get_data(ptr(link), "jukebox-over") else { return 0 }
        var bounds = graphene_rect_t()
        guard gtk_widget_compute_bounds(ptr(words), ptr(overlay), &bounds) != 0 else { return 0 }
        place.pointee = GdkRectangle(x: Int32(bounds.origin.x.rounded()), y: Int32(bounds.origin.y.rounded()),
                                     width: Int32(bounds.size.width.rounded()), height: Int32(bounds.size.height.rounded()))
        return 1
    }

    /// The song's menu, the bar's right-click and Full Player's ⋮: every
    /// song's menu (`trackMenu`), its first section the station's lessons
    /// while a station plays. The heart and Not This are in it at every
    /// width, though the bar has them as buttons when wide: the same menu
    /// as everywhere else.
    static func songMenu() -> [(String, () -> Void)] {
        guard let track = app.player.currentTrack else { return [] }
        var station: [(String, () -> Void)] = []
        if app.player.context?.isRadio == true {
            station = [(app.radio.liked.contains(track.id) ? "Liked" : "More Like This", { app.radio.like(track) }),
                       (app.radio.disliked.contains(track.id) ? "\(ServerWords.notThis) (Undo)" : ServerWords.notThis,
                        { app.radio.dislike(track) })]
        }
        return trackMenu([track], place: station)
    }

    /// The listener's level, 0 to 1, as the player keeps it.
    private static func levelScale(width: Int32) -> Widget {
        let level = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, 0, 1, 0.05)!.css("level")
        gtk_scale_set_draw_value(ptr(level), 0)
        level.size(width: width).named("Volume")
        var isSetting = false
        // Playing elsewhere, the device's own level (PlayOn.swift).
        on(level, "value-changed") {
            guard !isSetting else { return }
            let value = gtk_range_get_value(ptr(level))
            if app.player.playsOn != nil { app.player.setRemoteVolume(value) } else { app.player.volume = value }
        }
        observe(level) {
            let value = app.player.playsOn != nil ? app.player.remoteVolume ?? 1 : app.player.volume
            isSetting = true
            gtk_range_set_value(ptr(level), value)
            isSetting = false
        }
        return level
    }

    /// Where the music plays (PlayOn.swift): this computer, a Chromecast, the
    /// user's other Jellyfin clients, the server's jukebox. Where the Mac's
    /// bar has AirPlay, 1:1, and the only such control: no button more, to
    /// keep the buttons few. The list looks only while it is
    /// open; the glyph is in the accent while the music plays elsewhere.
    private static func playOnButton() -> Widget {
        // A menu as libadwaita draws one: the popover's `menu` style, whose
        // list rows are a menu's own (32 high, 12 in from the 6 around them,
        // rounded, lit on hover), so the heading and every row's text start
        // on one edge, 18 in, and the check sits at the row's end.
        let rows = gtk_list_box_new()!
        gtk_list_box_set_selection_mode(ptr(rows), GTK_SELECTION_NONE)
        // grid-ok: a menu's own 6, as the rows'.
        let heading = label("Play On", "heading").align(horizontal: GTK_ALIGN_START).margins(horizontal: 12, vertical: 6)
        let popover = gtk_popover_new()!.css("menu")
        // grid-ok: the menu's own 6 around.
        gtk_popover_set_child(ptr(popover), vbox([heading, rows]).margins(6))
        let button = gtk_menu_button_new()!.css("flat").named("Play On")
        gtk_menu_button_set_icon_name(ptr(button), Glyphs.name("play-on"))
        gtk_menu_button_set_popover(ptr(button), popover)
        on(raw(popover), "show") { app.player.playOn.look() }
        on(raw(popover), "closed") { app.player.playOn.stopLooking() }
        // Each row's device, by its place in the list.
        var shown: [PlayOnDevice?] = []
        // After the popover has closed: the choice remakes these rows, this
        // one among them.
        on(raw(rows), "row-activated", argument: { row in
            guard let row else { return }
            let index = Int(gtk_list_box_row_get_index(ptr(row)))
            guard shown.indices.contains(index) else { return }
            let device = shown[index]
            gtk_popover_popdown(ptr(popover))
            Task { app.player.playOn.choose(device) }
        })
        // The rows change in the open popover, which stays open: a menu made
        // again would close under the pointer (the sleep timer's).
        observe(rows) {
            gtk_list_box_remove_all(ptr(rows))
            let player = app.player
            var devices = player.playOn.devices
            if let elsewhere = player.playsOn, !devices.contains(elsewhere) { devices.insert(elsewhere, at: 0) }
            shown = [nil] + devices
            let choices: [(String, String?)] = [("This Computer", nil)] + devices.map { ($0.name, $0.shownDetail) }
            for (index, (name, detail)) in choices.enumerated() {
                let check = gtk_image_new_from_icon_name("object-select-symbolic")!
                gtk_widget_set_opacity(check, shown[index]?.id == player.playsOn?.id ? 1 : 0)
                var lines = [label(name).align(horizontal: GTK_ALIGN_START)]
                if let detail { lines.append(label(detail, "dim-label", "caption").align(horizontal: GTK_ALIGN_START)) }
                let row = gtk_list_box_row_new()!
                gtk_list_box_row_set_child(ptr(row), hbox(spacing: 12, [
                    vbox(lines).expand(horizontal: true).align(vertical: GTK_ALIGN_CENTER).margins(vertical: detail == nil ? 0 : 6),
                    check,
                ]))
                gtk_list_box_append(ptr(rows), row)
            }
            if player.playOn.devices.isEmpty {
                // Said as a row is, on the same edge, but no choice.
                let row = gtk_list_box_row_new()!
                gtk_list_box_row_set_activatable(ptr(row), 0)
                gtk_list_box_row_set_child(ptr(row), label("Looking for devices on this network", "dim-label").align(horizontal: GTK_ALIGN_START))
                gtk_list_box_append(ptr(rows), row)
            }
        }
        observe(button) {
            if app.player.playsOn != nil { gtk_widget_add_css_class(button, "accent") } else { gtk_widget_remove_css_class(button, "accent") }
        }
        return button
    }

    /// One of the panel's buttons: lit (pressed, the glyph in the accent)
    /// while the panel shows its content; pressed then, it closes the panel.
    private static func panelButton(_ icon: String, _ name: String, _ content: PanelState.Content) -> Widget {
        let toggle = gtk_toggle_button_new()!.css("flat").named(name)
        gtk_button_set_icon_name(ptr(toggle), icon)
        var isSetting = false
        on(toggle, "toggled") { if !isSetting { app.panel.toggle(content) } }
        observe(toggle) {
            let shown = app.panel.isShown && app.panel.content == content
            isSetting = true
            gtk_toggle_button_set_active(ptr(toggle), shown ? 1 : 0)
            isSetting = false
        }
        return toggle
    }
}

/// Three zones in a row: the middle one a share of the row, in the row's
/// own middle; the two outer ones what is left, half each. So the middle is
/// the window's middle and not the middle of the room the song's title
/// leaves. The widths are DesktopMeasures.zones (Jukebox/Components), the
/// iPad's and the Mac's bar's too. Narrower than the outer zones' least
/// allows (below 600, where the spec has the iPhone's mini player, not
/// built yet), the middle gives way, down to its own least; narrower than
/// that, two rows: the song and the tools over the transport, as wide as
/// the window, so a window with music playing goes down to 360, where one
/// row asked for
/// some 560.
nonisolated enum ThreeZones {
    /// Between the two rows.
    private static let gap: Int32 = 8

    @MainActor static func make(_ start: Widget, _ middle: Widget, _ end: Widget) -> Widget {
        // A box for its children; laid out by the functions below.
        let row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0)!
        gtk_widget_set_layout_manager(row, gtk_custom_layout_new(mode, measure, allocate))
        for zone in [start, middle, end] { gtk_box_append(ptr(row), zone) }
        return row
    }

    private static func zones(_ row: Widget) -> [Widget] {
        var found: [Widget] = []
        var child = gtk_widget_get_first_child(row)
        while let zone = child {
            found.append(zone)
            child = gtk_widget_get_next_sibling(zone)
        }
        return found
    }

    private static func size(_ zone: Widget, _ orientation: GtkOrientation) -> (least: Int32, natural: Int32) {
        var least: Int32 = 0, natural: Int32 = 0
        gtk_widget_measure(zone, orientation, -1, &least, &natural, nil, nil)
        return (least, natural)
    }

    /// Whether the three fit in one row `width` wide: the outer zones each
    /// as wide as the wider's least, the middle its least.
    private static func fitsOneRow(_ all: [Widget], _ width: Int32) -> Bool {
        let sizes = all.map { size($0, GTK_ORIENTATION_HORIZONTAL) }
        return width >= 2 * max(sizes[0].least, sizes[2].least) + sizes[1].least
    }

    private static let mode: GtkCustomRequestModeFunc = { _ in GTK_SIZE_REQUEST_HEIGHT_FOR_WIDTH }

    private static let measure: GtkCustomMeasureFunc = { row, orientation, forSize, least, natural, leastBaseline, naturalBaseline in
        leastBaseline?.pointee = -1
        naturalBaseline?.pointee = -1
        guard let row else { return }
        let all = zones(row)
        guard all.count == 3 else { return }
        let sizes = all.map { size($0, orientation) }
        if orientation == GTK_ORIENTATION_HORIZONTAL {
            // Two rows' least: the song and the tools side by side, or the
            // transport, whichever is wider.
            least?.pointee = max(sizes[0].least + sizes[2].least, sizes[1].least)
            natural?.pointee = 2 * max(sizes[0].natural, sizes[2].natural) + max(sizes[1].natural, Int32(DesktopMeasures.middleLeast))
        } else if forSize >= 0, !fitsOneRow(all, forSize) {
            least?.pointee = max(sizes[0].least, sizes[2].least) + gap + sizes[1].least
            natural?.pointee = max(sizes[0].natural, sizes[2].natural) + gap + sizes[1].natural
        } else {
            least?.pointee = sizes.map(\.least).max() ?? 0
            natural?.pointee = sizes.map(\.natural).max() ?? 0
        }
    }

    private static let allocate: GtkCustomAllocateFunc = { row, width, height, _ in
        guard let row else { return }
        let all = zones(row)
        guard all.count == 3 else { return }
        guard fitsOneRow(all, width) else {
            // The song all the tools leave it; the transport under them.
            let tools = size(all[2], GTK_ORIENTATION_HORIZONTAL)
            let song = size(all[0], GTK_ORIENTATION_HORIZONTAL)
            let end = max(tools.least, min(tools.natural, width - song.least))
            let top = max(size(all[0], GTK_ORIENTATION_VERTICAL).natural, size(all[2], GTK_ORIENTATION_VERTICAL).natural)
            place(all[0], x: 0, width: width - end, height: top)
            place(all[2], x: width - end, width: end, height: top)
            place(all[1], x: 0, y: top + gap, width: width, height: height - top - gap)
            return
        }
        let side = max(size(all[0], GTK_ORIENTATION_HORIZONTAL).least, size(all[2], GTK_ORIENTATION_HORIZONTAL).least)
        let widths = DesktopMeasures.zones(width: Int(width), sides: Int(side),
                                           middle: Int(size(all[1], GTK_ORIENTATION_HORIZONTAL).least))
        let start = Int32(widths.start), middle = Int32(widths.middle)
        place(all[0], x: 0, width: start, height: height)
        place(all[1], x: start, width: middle, height: height)
        place(all[2], x: start + middle, width: Int32(widths.end), height: height)
    }

    private static func place(_ zone: Widget, x: Int32, y: Int32 = 0, width: Int32, height: Int32) {
        var box = GtkAllocation(x: x, y: y, width: max(0, width), height: max(0, height))
        gtk_widget_size_allocate(zone, &box, -1)
    }
}

/// Now Playing: a room over the places and the page (the designer's spec,
/// §6), opened from the bar's song and closed by its chevron or Escape. The bar and the panel stay as they were, open or not, and lose
/// their own ground over it: the bar is the transport, and what plays next
/// and the words are the panel's. Always dark, as on the iPhone; in Glow
/// (the one accent, not the cover's own).
enum NowPlayingPage {
    private static var stack: Widget!
    private static var header: Widget!
    private static var down: Widget!
    /// ⋮ at the header's end (the screenshot walk opens it too).
    private(set) static var more: Widget!
    private static var sleeve: SleeveArt!
    /// The sleeve's share of the room's height (472 at 1440 × 900).
    private static let sleeveShare = 0.62
    /// Opened, and waiting a moment for the sleeve to be drawn.
    private static var isWaiting = false

    /// The sleeve is drawn for the song, at the room's size (the
    /// screenshot walk's check on the transition).
    static var isSleeveDrawn: Bool { sleeve.isReady }

    static var isOpen: Bool {
        guard let stack, let name = gtk_stack_get_visible_child_name(ptr(stack)) else { return false }
        return String(cString: name) == "now-playing"
    }

    /// The room's stack: the library under, Now Playing over it. One fades
    /// into the other in 200 ms, both ways; the whole room sliding up over
    /// the window was abrupt. GtkStack leaves it out where the desktop asks
    /// for no animations.
    static func room(over library: Widget) -> Widget {
        stack = gtk_stack_new()!
        gtk_stack_set_transition_type(ptr(stack), GTK_STACK_TRANSITION_TYPE_CROSSFADE)
        gtk_stack_set_transition_duration(ptr(stack), 200)
        gtk_stack_add_named(ptr(stack), library, "library")
        gtk_stack_add_named(ptr(stack), make(), "now-playing")
        gtk_stack_set_visible_child_name(ptr(stack), "library")
        return stack
    }

    static func open() {
        guard !isOpen, !isWaiting else { return }
        Stats.track(.screen, ["name": "now_playing"])
        prepare()
        showLand(ahead: true)
        if sleeve.isReady { return appear() }
        // Not drawn yet (the window resized since, a song just begun): the
        // room waits for its sleeve rather than fade in without it. A third
        // of a second at most: a cover slow to come from the server is not
        // waited for.
        isWaiting = true
        Task {
            for _ in 0..<20 where isWaiting && !sleeve.isReady { try? await Task.sleep(for: .milliseconds(16)) }
            guard isWaiting else { return }
            isWaiting = false
            appear()
        }
    }

    static func close() {
        isWaiting = false
        guard isOpen else { return }
        gtk_stack_set_visible_child_name(ptr(stack), "library")
        ground()
        motion()
    }

    private static func appear() {
        gtk_stack_set_visible_child_name(ptr(stack), "now-playing")
        ground()
        motion()
        // The keys inside the room, so Escape closes it.
        gtk_widget_grab_focus(down)
    }

    // MARK: The record in motion

    /// The land under the room (drawing.c's JbLand), and what it shows.
    private static var land: Widget!
    private static var roomSize = CGSize.zero
    /// The room's resizes, counted: the land waits for the last.
    private static var resizes = 0
    /// The land drawn: for which side and room, and its geometry; then the
    /// side of the song playing on it, and the grooves played shown.
    private static var landKey: String?
    private static var landGeometry: LandGeometry?
    private static var landSide: TurntableSide?
    private static var playedKey: String?

    /// Nothing moves when the desktop asks for no animations or Spin the
    /// Record is off: the room is then flat Night, the label still, as the
    /// Mac's room is then.
    private static var still: Bool {
        guard let land else { return true }
        return adw_get_enable_animations(land) == 0 || !app.settings.spinRecord
    }

    /// The records turn while the room is open, the music plays and they
    /// may; a pause coasts them to rest.
    private static func motion() {
        guard land != nil else { return }
        if isOpen, app.player.isPlaying, !still {
            jb_turn_start()
        } else {
            jb_turn_stop(isOpen && !still ? 1 : 0)
        }
    }

    /// The land for the song playing: drawn again for another album's side
    /// or another room size (off the main thread, the old one shown
    /// meanwhile); for the next song on the same side it moves on one band.
    /// A new land is drawn only with the room open or opening (`ahead`):
    /// the radio plays a new album nearly every song.
    static func showLand(ahead: Bool = false) {
        guard let land else { return }
        let size = roomSize
        guard !still, let track = app.player.currentTrack, size.width > 0, size.height > 0 else {
            land.isVisible = false
            return
        }
        land.isVisible = true
        let songs = track.albumID.map { album in
            app.library.tracks(inAlbum: album).map { TurntableSong(id: $0.id, disc: $0.discNumber, length: $0.duration) }
        } ?? []
        let side = TurntableSide.of(track.id, in: songs) ?? .alone
        let geometry = LandGeometry(screen: size, wide: true)
        let key = "\(side.bands) \(Int(size.width)) \(Int(size.height))"
        if key == landKey {
            landSide = side
            jb_land_set_radius(land, Double(geometry.radius(at: side.start)), 1)
            return showPlayed()
        }
        guard ahead || isOpen else { return }
        landKey = key
        let rings = geometry.rings(bands: side.bands)
        Task {
            // Not cached: a land is the size of the room's diagonal twice
            // over, and only the one playing is wanted.
            let drawn = await Task.detached(priority: .userInitiated) {
                Draw.render(width: Double(geometry.diameter), height: Double(geometry.diameter),
                            scale: Double(geometry.bitmapScale), covers: []) { cr, _ in
                    Draw.land(cr, geometry: geometry, rings: rings)
                }?.texture
            }.value
            guard landKey == key, let drawn else { return }
            let warp = RecordWarp(bands: side.bands)
            jb_land_set(land, drawn.pointer, Double(geometry.diameter), Double(geometry.centerX), Double(warp.pinOffset.x),
                        warp.ovalPercent, warp.phase, RecordMotion.landDegreesPerSecond)
            landGeometry = geometry
            landSide = side
            playedKey = nil
            jb_land_set_radius(land, Double(geometry.radius(at: side.start)), 0)
            showPlayed()
        }
    }

    /// The playing song's grooves played so far, a tone lighter, counted in
    /// whole grooves (LandGeometry.playedGrooves): most ticks change nothing.
    private static func showPlayed() {
        guard let land, let geometry = landGeometry, let side = landSide, let landKey else { return }
        let player = app.player
        let progress = player.duration > 0 ? min(1, max(0, player.elapsed / player.duration)) : 0
        let count = geometry.playedGrooves(from: side.start, to: side.end, progress: progress)
        let key = "\(landKey) \(side.start) \(count)"
        guard key != playedKey else { return }
        playedKey = key
        var rings: [Double] = []
        if let ring = geometry.playedRing(from: side.start, to: side.end, count: count) {
            for groove in geometry.rings(bands: side.bands) where groove.radius < ring.outer && groove.radius > ring.inner {
                switch groove.kind {
                case .groove: rings += [Double(groove.radius), 1.5]
                case .strong: rings += [Double(groove.radius), 1.9]
                default: break
                }
            }
        }
        jb_land_set_played(land, rings, Int32(rings.count / 2), Tokens.Art.landLit)
    }

    /// The sleeve's side in a room of `width` by `height`: 0.62 of its
    /// height, with the pair and 24 either side within its width, on the
    /// grid.
    private static func sleeveSide(width: Double, height: Double) -> Double {
        let fits = (width - 48 - Double(SleeveLayout.recordBeyond)) / (1 + Double(SleeveLayout.recordSide) / 2)
        return Double(Int(min(height * sleeveShare, fits)) / 4 * 4)
    }

    /// The sleeve drawn ahead, at the size the room will give it. The room
    /// is laid out only while it shows, so its size is the stack's, less
    /// its header.
    static func prepare() {
        var headerHeight: Int32 = 0
        gtk_widget_measure(header, GTK_ORIENTATION_VERTICAL, -1, nil, &headerHeight, nil, nil)
        let side = sleeveSide(width: Double(gtk_widget_get_width(stack)), height: Double(gtk_widget_get_height(stack) - headerHeight))
        if side >= 120 { sleeve.resize(side) }
        sleeve.show(app.player.currentTrack)
    }

    /// The room's ground: dark whatever the system's appearance while it is
    /// open, the bar's and the docked panel's own gone (Style's `in-room`).
    /// Lying over the page, the panel keeps its ground: the room shows
    /// under it otherwise.
    /// The sleep timer, a moon beside ⋮, as the iPhone's and the Mac's
    /// (Jukebox/NowPlaying/SleepTimerMenu.swift): before it the time left,
    /// or what it waits for ("End of Album"). The timer is the queue's.
    private static func sleepTimer() -> Widget {
        let left = label("", "t15", "times")
        let moon = gtk_image_new_from_icon_name("weather-clear-night-symbolic")!
        // A square, as Close and ⋮, filled while it runs, as the version
        // filter is while a kind is off; the words before it, outside it.
        let button = gtk_menu_button_new()!.css("square").named("Sleep Timer")
        gtk_menu_button_set_child(ptr(button), moon)
        // The words apart from the menu: they change every second, and the
        // menu, made again, would close under the pointer.
        observe(left) {
            let player = app.player
            if let seconds = player.sleepLeft {
                setText(left, seconds.clock)
            } else {
                setText(left, player.sleepChoice.map(player.sleepTitle) ?? "")
            }
            left.isVisible = player.sleepChoice != nil
        }
        observe(button) {
            let player = app.player
            var items: [(String, () -> Void)] = player.sleepChoices.map { choice in
                (player.sleepTitle(choice), { app.player.setSleepTimer(choice) })
            }
            // Off only while it runs; the words before the moon say which.
            if player.sleepChoice != nil { items.insert(("Off", { app.player.setSleepTimer(nil) }), at: 0) }
            gtk_menu_button_set_popover(ptr(button), popoverMenu(items))
            if player.sleepChoice != nil {
                gtk_widget_add_css_class(button, "on")
            } else {
                gtk_widget_remove_css_class(button, "on")
            }
        }
        return hbox(spacing: 8, [left, button])
    }

    private static func ground() {
        guard let window = MainWindow.window else { return }
        let open = isOpen
        adw_style_manager_set_color_scheme(adw_style_manager_get_default(), open ? ADW_COLOR_SCHEME_FORCE_DARK : ADW_COLOR_SCHEME_DEFAULT)
        for (name, on) in [("in-room", open), ("room-docked", open && !app.panel.isOverlaid)] {
            if on { gtk_widget_add_css_class(window, name) } else { gtk_widget_remove_css_class(window, name) }
        }
    }

    private static func make() -> Widget {
        // The sleeve with its record half out, still (Drawings.swift), at
        // 0.62 of the room's height.
        sleeve = SleeveArt(side: 300)
        let sleeve = sleeve!
        // The title opens its album and each artist theirs (NameLine), as
        // wide as the sleeve: `modest`, so the words never widen the column.
        let title = NameLine("serif", "page-title", lines: 2, modest: true)
        let artist = NameLine("t17", "fact", modest: true)
        // "Lossless" after the byline, in Style's `lossless` type.
        let lossless = PlayerBar.losslessTag("t17", "fact")
        gtk_widget_set_margin_start(lossless, 4)
        artist.tail = lossless
        // Where it plays, when not here: one quiet line (PlayOn.swift).
        let elsewhere = label("", "t15", "dim-label")
        gtk_widget_set_margin_top(elsewhere, 8)
        observe(elsewhere) {
            let device = app.player.playsOn
            setText(elsewhere, device.map { "Playing on \($0.name)" } ?? "")
            elsewhere.isVisible = device != nil
        }
        // As wide as the sleeve and its record, not wider: the words start
        // at the sleeve's left edge.
        gtk_label_set_max_width_chars(ptr(elsewhere), 1)
        gtk_widget_set_margin_top(title.widget, 32)
        let content = vbox([sleeve.widget, title.widget, artist.widget, elsewhere])
            .align(horizontal: GTK_ALIGN_CENTER, vertical: GTK_ALIGN_CENTER)

        // The room itself; its size sets the sleeve's and the land's.
        let room = gtk_drawing_area_new()!.expand(horizontal: true, vertical: true)
        on(raw(room), "resize") {
            let side = sleeveSide(width: Double(gtk_widget_get_width(room)), height: Double(gtk_widget_get_height(room)))
            roomSize = CGSize(width: Double(gtk_widget_get_width(room)), height: Double(gtk_widget_get_height(room)))
            // Told while the room is allocated: drawn after it. The land, a
            // large drawing, once the window has stopped changing size.
            resizes += 1
            let resize = resizes
            Task {
                if side >= 120, side != sleeve.side { sleeve.resize(side) }
                try? await Task.sleep(for: .milliseconds(200))
                if resize == resizes { showLand() }
            }
        }
        // The album's side as land under it all, its playing song's band
        // starting just above the title, as on the iPhone (LandGeometry).
        land = jb_land_new(title.widget, Double(LandGeometry.aboveTitle))
        let overlay = gtk_overlay_new()!
        gtk_overlay_set_child(ptr(overlay), room)
        gtk_overlay_add_overlay(ptr(overlay), land)
        gtk_overlay_add_overlay(ptr(overlay), content)
        // The desktop asking for no animations, at any time.
        on(raw(gtk_settings_get_default()!), "notify::gtk-enable-animations") {
            showLand()
            motion()
        }
        observe(land) {
            _ = app.player.currentTrack
            _ = app.settings.spinRecord
            showLand()
        }
        observe(room) {
            _ = app.player.isPlaying
            _ = app.settings.spinRecord
            motion()
        }
        // Twice a second; the grooves played change about once in nine.
        observe(overlay) {
            _ = app.player.elapsed
            showPlayed()
        }

        // The page head's squares, not bare glyphs, as the icon buttons are
        // everywhere else.
        down = iconButton("go-down-symbolic", "Close Full Player", "square") { close() }
        // ⋮: the song's menu, made as it opens (the song and the window's
        // width decide it), under the button.
        more = iconButton("view-more-symbolic", "More", "square") {
            showMenu(at: more, x: Double(gtk_widget_get_width(more)) / 2, y: Double(gtk_widget_get_height(more)),
                     PlayerBar.songMenu())
        }
        header = adw_header_bar_new()!
        adw_header_bar_set_show_title(ptr(header), 0)
        adw_header_bar_pack_start(ptr(header), down)
        adw_header_bar_pack_end(ptr(header), more)
        adw_header_bar_pack_end(ptr(header), sleepTimer())
        let page = adw_toolbar_view_new()!
        adw_toolbar_view_add_top_bar(ptr(page), header)
        adw_toolbar_view_set_content(ptr(page), overlay)
        let keys = gtk_shortcut_controller_new()!
        gtk_shortcut_controller_add_shortcut(ptr(keys), gtk_shortcut_new(gtk_shortcut_trigger_parse_string("Escape"),
                                                                     gtk_named_action_new("app.close-now-playing")))
        gtk_widget_add_controller(page, ptr(keys))

        observe(content) {
            let track = app.player.currentTrack
            // Each song's sleeve is drawn as it begins, open or not, so the
            // room comes up with it.
            prepare()
            if let track { title.show(title: track) } else { title.show("Nothing playing") }
            let byline = [track?.artistLine, track?.albumName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            // One line, each name its link; a byline longer than the sleeve
            // ends in "…" before "Lossless".
            if let track { artist.show(artistsOf: track, byline) } else { artist.show("") }
            lossless.isVisible = app.player.playsLossless && !byline.isEmpty
            // Nothing playing (the queue ended, or signed out): down again.
            if track == nil { close() }
        }
        // The panel docking or lying over while the room is open.
        observe(page) {
            _ = app.panel.isOverlaid
            ground()
        }
        return page
    }
}
