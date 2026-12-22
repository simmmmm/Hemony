// Hemony's brand on GNOME (docs/BRAND.md, docs/design/tells.md): GNOME's
// own controls and libadwaita's own shapes, so it feels at home on GNOME,
// and Hemony's in the content: Copper by day and Glow by night as the
// one accent, flat grounds (Paper, Night), titles in a serif, one radius
// for artwork, the arch for a station and light only for the one on air
// (the drawings themselves are Drawings.swift's).
//
// Every distance and size is a multiple of 4, here and in the screens:
// 4, 8, 12, 16, 24, 32, as the iPhone's Theme.Space. dev/grid-check.sh says
// where one is not, on either platform. The one radius stays the brand's 6.

import CAdw
import Foundation
import JukeboxKit

enum Style {
    private static let provider = gtk_css_provider_new()!

    static func install() {
        gtk_style_context_add_provider_for_display(gdk_display_get_default(), ptr(provider), 600)
        Glyphs.install()
        let manager = adw_style_manager_get_default()!
        on(manager, "notify::dark") { load() }
        load()
    }

    /// A token's colour (Tokens.swift) for the appearance, as CSS: "#A84A17".
    private static func hex(_ pair: ColorPair, _ dark: Bool) -> String {
        "#" + String(format: "%06X", pair.hex(dark: dark))
    }

    /// A size of the type scale as CSS: "font-size: 30.0pt; line-height: 36.0pt;"
    /// for 40 and 48.
    private static func type(_ size: (size: CGFloat, line: CGFloat)) -> String {
        "font-size: \(pt(size.size)); line-height: \(pt(size.line));"
    }

    /// A size of text in points: GTK grows points with GNOME's Large Text
    /// (the text scaling raises gtk-xft-dpi), and leaves pixels as they
    /// are, as the Mac's DesktopFont grows with its own text size. At 96
    /// dpi a point is 4/3 of a pixel, so every size is still the designer's
    /// to the pixel (PlayerBar's "9pt" Lossless is the 12px of `.lossless`).
    private static func pt(_ pixels: CGFloat) -> String { "\(pixels * 0.75)pt" }

    /// A duration as CSS: "200ms".
    private static func ms(_ seconds: Double) -> String { "\(Int((seconds * 1000).rounded()))ms" }
    private static func px(_ points: CGFloat) -> String { "\(Int(points))px" }

    /// The accent of what plays, or Copper and Glow (AccentTokens): the CSS
    /// loaded again when it changes, so every part in the accent follows
    /// the song, everywhere.
    static var tokens: AccentTokens { holdsBrand ? .brand : playing }
    private static var playing = AccentTokens.brand {
        didSet { if playing != oldValue { load() } }
    }
    /// Copper and Glow while the welcome and the sign-in show, whatever
    /// plays: adding an account is the app's own door, not the song's
    /// (MainWindow sets it from the page shown).
    static var holdsBrand = false {
        didSet { if holdsBrand != oldValue { load() } }
    }
    /// The cover whose accent is asked for, so a slow one does not
    /// overwrite the next song's.
    private static var following: URL?

    /// The playing song's cover's accent as the app's, for as long as
    /// `owner` (the window) lives. The cover the bar shows, at a row's
    /// size, drawn into CoverAccent's 32 by 32 as the iPhone draws it.
    static func followPlaying(_ owner: Widget) {
        observe(owner) {
            let url = app.player.currentTrack?.artwork.flatMap { app.server?.artworkURL($0, maxPixelSize: coverPixels(48)) }
            guard url != following else { return }
            following = url
            guard let url else {
                playing = .brand
                return
            }
            Task {
                let found = await coverAccent(url)
                guard following == url else { return }
                playing = AccentTokens(cover: found)
            }
        }
    }

    /// CoverAccent of the cover at `url`, nil without one or a colour of its
    /// own.
    private static func coverAccent(_ url: URL) async -> AccentColor? {
        guard let texture = await ArtworkLoader.shared.texture(for: url) else { return nil }
        let side = CoverAccent.side
        return await Task.detached(priority: .utility) { () -> AccentColor? in
            guard let (small, _) = Draw.render(width: Double(side), height: Double(side), scale: 1, covers: [texture], { cr, covers in
                if let cover = covers.first { Draw.paint(cr, cover, x: 0, y: 0, side: Double(side)) }
            }) else { return nil }
            var pixels = [UInt8](repeating: 0, count: side * side * 4)
            pixels.withUnsafeMutableBufferPointer { gdk_texture_download(small.pointer, $0.baseAddress, gsize(side * 4)) }
            // cairo's and GDK's bytes are BGRA: CoverAccent's RGBA, red and
            // blue swapped (unswapped, an orange cover gave a blue).
            for i in stride(from: 0, to: pixels.count, by: 4) { pixels.swapAt(i, i + 2) }
            return CoverAccent.accent(rgba: pixels, width: side, height: side)
        }.value
    }

    private static func load() {
        let dark = adw_style_manager_get_dark(adw_style_manager_get_default()) != 0
        let accent = hex(tokens.accent, dark)
        let onAccent = hex(tokens.onAccent, dark)
        let ground = hex(Tokens.ground, dark)
        // One step up, for the sidebar, the panel and the bar (the designer's
        // spec, §1).
        let raised = hex(Tokens.raised, dark)
        // The music to go on with, beside Your Station: a step lighter. By night
        // one step up from raised; by day halfway back to the paper, as a
        // step past it would no longer read as a card. Theme.raisedLighter.
        let lighter = hex(Tokens.raisedLighter, dark)
        // Menus and dialogs on Hemony's own ground, not libadwaita's grey,
        // lifted off the page:
        // by night one step above raised, by day just lighter than the paper.
        let lifted = hex(Tokens.lifted, dark)
        // The server out of reach: a soft warning in the Arch's amber, the
        // mark core's at 16% on the paper, Glow at 12% on the night.
        // Theme.notice.
        let notice = hex(Tokens.notice, dark)
        // libadwaita 1.5 reads its colours by name, 1.6 and later from
        // variables (which GTK before 4.16 cannot read, and says so).
        var css = """
        @define-color popover_bg_color \(lifted);
        @define-color dialog_bg_color \(lifted);
        @define-color accent_color \(accent);
        @define-color accent_bg_color \(accent);
        @define-color accent_fg_color \(onAccent);
        @define-color window_bg_color \(ground);
        @define-color view_bg_color \(ground);
        @define-color sidebar_bg_color \(raised);
        @define-color sidebar_backdrop_color \(raised);
        @define-color secondary_sidebar_bg_color \(raised);
        @define-color secondary_sidebar_backdrop_color \(raised);
        @define-color headerbar_bg_color \(raised);
        @define-color headerbar_backdrop_color \(raised);
        """
        if gtk_get_minor_version() >= 16 {
            css += """
            :root {
              --accent-color: \(accent); --accent-bg-color: \(accent); --accent-fg-color: \(onAccent);
              --window-bg-color: \(ground); --view-bg-color: \(ground);
              --sidebar-bg-color: \(raised); --sidebar-backdrop-color: \(raised);
              --secondary-sidebar-bg-color: \(raised); --secondary-sidebar-backdrop-color: \(raised);
              --headerbar-bg-color: \(raised); --headerbar-backdrop-color: \(raised);
              --popover-bg-color: \(lifted); --dialog-bg-color: \(lifted);
            }
            """
        }
        css += """
        /* Titles as on sleeves: the system's serif, regular weight (tells.md 3). */
        .serif { font-family: serif; font-weight: 400; }
        /* On Your Hemony's days or months: flat bars in the accent; the
           artist and the song it was most, their names in the serif. */
        .year-bar { background-color: @accent_bg_color; }
        .year-top-name { font-weight: 400; font-size: 1.35em; }
        /* Accounts' cards (Preferences.accountRow): the server's name in the
           serif, the server's own mark in a round label, grey but on the one
           signed in, as the Mac's AccountCard. */
        row.account-card label.title { font-family: serif; font-weight: 400; }
        .kind-mark { min-width: 32px; min-height: 32px; border-radius: 9999px;
                     background-color: alpha(currentColor, 0.08); filter: grayscale(1) opacity(0.65); }
        row.account-card.on .kind-mark { background-color: alpha(@accent_color, 0.12); filter: none; }
        /* The type scale (the designer's spec, §7): size / line, in points (Style.pt). */
        .page-title { \(type(Tokens.Size.pageTitle)) }
        .hero-title { \(type(Tokens.Size.heroTitle)) }
        .section-title { \(type(Tokens.Size.sectionTitle)) }
        .panel-head { \(type(Tokens.Size.panelHead)) }
        .brand-name { \(type(Tokens.Size.brandName)) }
        .t17 { \(type(Tokens.Size.body17)) }
        .t15 { \(type(Tokens.Size.body15)) }
        .t13, .bar-fact { \(type(Tokens.Size.fact13)) }
        .medium { font-weight: 500; }
        .fact { opacity: 0.6; }
        /* The servers' own marks on the sign-in page, grey as on the
           website (SignInPage.serverMarks). */
        .server-marks { filter: grayscale(1) opacity(0.65); }
        /* The help's words as links in one label, grey as the page's notes. */
        .help-links link { color: inherit; text-decoration-line: none; }
        .help-links link:hover, .help-links link:focus-visible { text-decoration-line: underline; }
        /* "Lossless" after the artist (PlayerBar.losslessTag): small caps,
           as a label set on a sleeve's back. */
        .lossless { font-variant-caps: all-small-caps; font-weight: 500; font-size: \(pt(12)); }
        .faint { opacity: 0.4; }
        .times { font-feature-settings: "tnum"; }
        /* One radius, for artwork (tells.md 6). */
        .artwork { border-radius: \(px(Tokens.Radius.artwork)); background-color: alpha(currentColor, 0.08); }
        .artwork-empty { opacity: 0.35; }
        /* An artist's, in a circle (Search's artists). */
        .artwork.round { border-radius: 9999px; }
        /* Rows on the ground, not cards (tells.md 6). */
        gridview, listview { background: none; }
        /* A tile's content sits on the page's grid; its hover reaches 8
           past it, so the button's padding is given back as margin. Its
           corners concentric with the art's: 6 and 8. */
        button.tile { padding: 8px; margin: -8px; border-radius: \(Int(Tokens.Radius.tileHover))px; background: none; box-shadow: none; font-weight: inherit; }
        button.tile:hover { background-color: alpha(currentColor, 0.07); }
        separator.unlit { opacity: 0; }
        /* Played lately's rows lit as a song's row: the row's own height,
           8 past its ends, corners of 8, clear of the rows over and under. */
        button.tile.lately { padding: 0 8px; margin: 0 -8px; border-radius: 8px; }
        overlay.shelf { margin: -8px 0 -8px -8px; }
        /* A shelf's ‹ and ›: 32 round on the raised ground, fading in
           under the pointer while there is more that way. */
        button.shelf-arrow {
          min-width: 32px; min-height: 32px; padding: 0; border-radius: 9999px;
          background-color: alpha(\(raised), 0.9); box-shadow: 0 1px 4px alpha(black, 0.24);
          opacity: 0; transition: opacity \(ms(Tokens.Motion.standard)) ease-out;
        }
        overlay.shelf:hover button.shelf-arrow.more { opacity: 1; }
        button.shelf-arrow:hover { background-color: \(raised); }
        /* A grid's cell is wider than its tile, so a hover on the cell
           stood beside the tile: the cell shows nothing, the tile its
           own size lights, 8 past its art on every side, inside the cell
           (which clips). The cell's 8 and the tile's 16 are the 24 between
           arts; LibraryPages.listPage gives the 8 back at the edges. */
        gridview > child { padding: 0 8px 8px 0; background: none; }
        gridview > child:hover, gridview > child:selected { background: none; }
        gridview > child > .grid-tile { padding: 8px; border-radius: \(Int(Tokens.Radius.tileHover))px; }
        gridview > child:hover > .grid-tile { background-color: alpha(currentColor, 0.07); }
        flowboxchild { padding: 0; }
        /* Downloaded's line with its arrow: words on the ground. */
        textview.hint, textview.hint > text { background: none; font-size: \(pt(15)); }
        /* Search's recent searches: plain rows of 40, their hover past the
           margin; Clear quiet beside their heading. */
        button.recent { min-height: 40px; padding: 0 8px; margin: 0 -8px; font-weight: inherit; }
        /* Songs' rows: 48 (64 with a cover), their hover past the margin. */
        /* min-width: an empty list's least stays 0 under its -16 of margin. */
        listview.rows { margin: 0 -8px; min-width: 16px; }
        listview.rows > row { padding: 0 8px; }
        /* The songs under a page's head (Parts.swift's pageList): the list the
           page's width, its rows on the page's margin, 40 or 24, less the 8
           of their hover; the head its first row, with margins of its own. */
        listview.rows.headed { margin: 0; padding-bottom: 40px; }
        listview.rows.headed > row { margin: 0 32px; }
        listview.rows.headed.narrow > row { margin: 0 16px; }
        listview.rows.headed > row.head { margin: 0; padding: 0; background: none; }
        .track-row { min-height: \(px(Tokens.Row.wideNumbered)); }
        /* Songs picked with Ctrl or Shift (TrackPicks): libadwaita's own
           selected row, not the accent, which means on air. */
        listview.rows > row.picked, listview.queue > row.picked { background-color: alpha(currentColor, 0.1); }
        .track-row.covered { min-height: \(px(Tokens.Row.wideCovered)); }
        /* A chooser's rows (Choosers.swift): 56 with their picture 40,
           their hover in the dialog's 8 of margin. */
        listview.picks { padding: 0 8px 16px; }
        listview.picks > row { padding: 8px; }
        /* A page's actions (Parts.swift): Play filled and the one beside it
           on a faint ground of the accent, the same size, 36 by 96 at least
           (they had felt too big); words for
           the rest. */
        /* GTK's min-width is the content's: the 96 less the padding. */
        button.page-button { min-height: \(px(Tokens.ActionButton.height)); min-width: \(px(Tokens.ActionButton.minWidth - 2 * Tokens.Space.l));
            padding: 0 \(px(Tokens.Space.l)); font-size: \(pt(15)); }
        /* The word a step darker than Copper by day, so it reads 4.9:1 on
           its tint over the raised ground (Theme.quietInk). */
        button.quiet { background-color: alpha(\(accent), \(Tokens.ActionButton.quietTint)); color: \(hex(tokens.quietInk, dark)); box-shadow: none; }
        /* The window not in use: the ground nearly gone, the word in quietInk
           alone (Tokens.ActionButton.awayTint); before :hover, so the
           pointer still lights it. */
        button.quiet:backdrop { background-color: alpha(\(accent), \(Tokens.ActionButton.awayTint)); }
        button.quiet:hover { background-color: alpha(\(accent), 0.18); }
        button.quiet:active { background-color: alpha(\(accent), 0.24); }
        /* A page head's squares after Play and Shuffle (the version filter,
           the download, the heart, the ⋮): 36 square, of Shuffle's kind;
           the filter filled as Play while a kind is off, the given heart in
           the accent (button.given, below). */
        button.square, menubutton.square > button { min-width: \(px(Tokens.ActionButton.height)); min-height: \(px(Tokens.ActionButton.height)); padding: 0; border-radius: \(px(Tokens.Radius.artwork)); box-shadow: none;
            background-color: alpha(\(accent), \(Tokens.ActionButton.quietTint)); color: \(hex(tokens.quietInk, dark)); }
        button.square:backdrop, menubutton.square > button:backdrop { background-color: alpha(\(accent), \(Tokens.ActionButton.awayTint)); }
        button.square:hover, menubutton.square > button:hover { background-color: alpha(\(accent), 0.18); }
        button.square:active, menubutton.square > button:active { background-color: alpha(\(accent), 0.24); }
        menubutton.square.on > button { background-color: \(accent); color: \(hex(tokens.onAccent, dark)); }
        /* Home's Your Station and the music to go on with, on a ground one
           step up, flat, its corners concentric with the art's 6 at 12 in. */
        .home-card { background-color: \(raised); border-radius: \(Int(Tokens.Radius.card))px; padding: 12px 36px 12px 12px; }
        .home-card.notice { background-color: \(notice); }
        .home-card.notice > image { color: \(accent); }
        /* The music to go on with, a step lighter than Your Station's. */
        .home-card.lighter { background-color: \(lighter); }
        button.word { min-height: 40px; padding: 0 8px; font-size: \(pt(15)); }
        /* Under a paragraph: the word on the text's edge, no room before it. */
        button.word.inline { padding: 0; margin-left: 0; }
        /* The sign-in's help: grey words in the note's 13, as the Mac's. */
        button.word.help { min-height: 32px; font-size: \(pt(13)); font-weight: 400; }
        button.plain { padding: 0; min-height: 0; background: none; box-shadow: none; font-weight: inherit; }
        .playing { color: @accent_color; }
        /* The sidebar of places (spec §4): rows of 40 inset 8, padding 12,
           the icon at 60 % until chosen; the playlists' rows 48. */
        .navigation-sidebar { padding: 8px 0; }
        .navigation-sidebar > row { min-height: 40px; padding: 0 12px; margin: 0 8px; }
        .navigation-sidebar > row.playlist { min-height: 48px; }
        .navigation-sidebar > row.gap { min-height: 16px; background: none; }
        .navigation-sidebar > row .place-icon { opacity: 0.6; }
        .navigation-sidebar > row:selected .place-icon { opacity: 1; }
        /* The player's bar (PlayerBar.swift), in the designer's measures
           (docs/design/SYSTEM.md, the player bar): 88 tall, buttons 32, Play
           40, the position's track 4 with its knob only under the pointer. */
        .player-bar { padding: 12px 0; }
        /* The song's artist and station, each a button over its words
           (PlayerBar.link): plain words, underlined under the pointer as a
           link is; the words under them not drawn. */
        .player-bar button.bar-link { padding: 0; min-width: 0; min-height: 0; background: none; box-shadow: none; font-weight: inherit; }
        .player-bar button.bar-link:hover label { text-decoration-line: underline; }
        .player-bar .covered { opacity: 0; }
        /* A name that leads somewhere (NameLine): its own words, no colour
           and no line of its own at rest; under the pointer or the keys an
           underline, as a link's. */
        .names button.name-link, .names button.name-link:hover, .names button.name-link:active {
          padding: 0; min-width: 0; min-height: 0; border-radius: 0; background: none; box-shadow: none; color: inherit; font-weight: inherit; }
        .names button.name-link:hover label, .names button.name-link:focus-visible label { text-decoration-line: underline; }
        .player-bar .bar-title { font-size: \(pt(15)); font-weight: 500; line-height: \(pt(20)); }
        /* Not the song's tile, a flat button too: it keeps the tile's 8
           round its cover and words (the hover ended flush on the words). */
        .player-bar button.flat:not(.tile), .player-bar menubutton > button { min-width: 32px; min-height: 32px; padding: 0; }
        .player-bar button.play { min-width: 40px; min-height: 40px; padding: 0; }
        .player-bar button.toggle:checked { color: @accent_color; }
        button.given { color: @accent_color; }
        button.square.given { color: \(accent); }
        /* grid-ok: the 4 track centred in its row of 16, and the 16 knob on it */
        .player-bar scale { padding: 6px 0; min-height: 0; }
        .player-bar scale > trough { min-height: 4px; }
        /* grid-ok: the same centring */
        .player-bar scale > trough > slider { min-width: 16px; min-height: 16px; margin: -6px; opacity: 0; }
        .player-bar scale:hover > trough > slider { opacity: 1; }
        scale.level > trough > highlight { background-color: alpha(@window_fg_color, 0.6); }
        /* The panel (Panel.swift, spec §3): its tabs, and the lyrics, 600
           18/24 with 8 between lines, set close together; the line
           sung in full, the rest at 40 %, a break a small quiet note. */
        button.panel-tab { font-size: \(pt(15)); font-weight: 600; }
        button.panel-tab:not(:checked) > label { opacity: 0.6; }
        .lyric { font-size: \(pt(18)); font-weight: 600; line-height: \(pt(24)); }
        .lyric.break { font-size: \(pt(13)); line-height: \(pt(16)); }
        /* Shuffle and repeat by the transport, Autoplay by Up Next:
           quieter than what is beside them until on, then in the accent. */
        button.mode:not(.accent) { opacity: 0.6; }
        button.mode:checked { background: none; }
        button.lyric { padding: 0; margin: 0; min-height: 0; background: none; box-shadow: none; }
        button.lyric.timed > label { opacity: 0.4; transition: opacity \(ms(Tokens.Motion.slow)) ease-out; }
        button.lyric.timed.break > label { opacity: 0.24; }
        button.lyric.timed.current > label { opacity: 1; }
        button.lyric.timed:hover > label { opacity: 0.7; }
        button.lyric.timed.current:hover > label { opacity: 1; }
        .lyrics-quiet { font-size: \(pt(15)); }
        listview.queue { padding: 12px 0 16px; }
        listview.queue > row { padding: 0 16px; }
        .queue-row { min-height: \(px(Tokens.Row.wideNumbered)); }
        /* Remove: there while the pointer is over the row, or the keys on it. */
        .queue-row .queue-remove { opacity: 0; transition: opacity \(ms(Tokens.Motion.quick)) ease-out; }
        .queue-row:hover .queue-remove, .queue-row .queue-remove:focus-visible { opacity: 1; }
        .queue-row.covered { min-height: \(px(Tokens.Row.wideCovered)); }
        .queue-row.station { min-height: \(px(Tokens.Row.wideReason)); }
        /* History: there, but quieter than what is to come (the iPhone's 50 %). */
        .queue-row.played { min-height: \(px(Tokens.Row.wideCovered)); opacity: 0.5; }
        /* The dial: the accent, its knob always shown (it is set, not read). */
        /* grid-ok: the 4 track centred in 16 */
        scale.dial { padding: 6px 0; }
        scale.dial > trough { min-height: 4px; }
        /* grid-ok: the same centring */
        scale.dial > trough > slider { min-width: 16px; min-height: 16px; margin: -6px; }
        /* Now Playing (spec §6): the bar and the docked panel lose their
           own ground over the room, fading as long as the room does
           (NowPlayingPage): at once, they jumped while all else faded. */
        window.in-room toolbarview > .bottom-bar { background: none; box-shadow: none; }
        window.room-docked .panel-split > .sidebar-pane { background: none; }
        toolbarview > .bottom-bar, .panel-split > .sidebar-pane {
          transition: background-color \(ms(Tokens.Motion.standard)) linear, box-shadow \(ms(Tokens.Motion.standard)) linear;
        }
        """
        gtk_css_provider_load_from_string(provider, css)
    }
}

/// The few glyphs Adwaita has not: the heart, Not This, the bars of the song
/// playing, Radio's arch and the playlists' list, from the designer's kit.js;
/// Genres' guitar, Recently Added's clock, Download and Downloaded,
/// Autoplay's ∞, after the Mac's SF Symbols.
/// Symbolic icons, so GTK colours them as text; filled shapes only, as GTK
/// 4.14 paints every path's fill in the text colour (a stroke would fill).
/// Written where the icon theme looks, once a launch.
enum Glyphs {
    private static let shapes: [String: String] = [
        "heart": #"<path d="M8 14S1.5 9.8 1.5 5.6A3.4 3.4 0 0 1 8 4a3.4 3.4 0 0 1 6.5 1.6C14.5 9.8 8 14 8 14z"/>"#,
        "heart-outline": #"<path fill-rule="evenodd" d="M8 14S1.5 9.8 1.5 5.6A3.4 3.4 0 0 1 8 4a3.4 3.4 0 0 1 6.5 1.6C14.5 9.8 8 14 8 14zM8 12.49S3.19 9.38 3.19 6.28A2.52 2.52 0 0 1 8 5.09a2.52 2.52 0 0 1 4.81 1.19C12.81 9.38 8 12.49 8 12.49z"/>"#,
        "not-this": #"<path d="M2 3h3v7.5H2zM6.5 3h5.2c.8 0 1.4.5 1.6 1.2l1.2 4.3c.2.8-.4 1.5-1.2 1.5H10l.6 2.6c.2.8-.4 1.4-1.1 1.4L6.5 10z"/>"#,
        "playing": #"<rect x="2" y="6" width="2.6" height="8" rx="1"/><rect x="6.7" y="2" width="2.6" height="12" rx="1"/><rect x="11.4" y="8.5" width="2.6" height="5.5" rx="1"/>"#,
        "playlists": #"<rect x="1.5" y="3" width="8" height="1.6" rx=".8"/><rect x="1.5" y="7.2" width="8" height="1.6" rx=".8"/><rect x="1.5" y="11.4" width="5" height="1.6" rx=".8"/><path d="M11.65 12.6V4.9l3.35-1.15v1.6l-1.85.62v6.63z"/><circle cx="10.9" cy="12.6" r="1.7"/>"#,
        // Genres, as the Mac's `guitars`: a guitar on its side, the hole
        // in its body, its neck to the top right.
        "genres": #"<path fill-rule="evenodd" d="M5.4 7.1a3.5 3.5 0 1 0 0 7a3.5 3.5 0 1 0 0-7zm0 2.6a.9.9 0 1 1 0 1.8a.9.9 0 1 1 0-1.8z"/><circle cx="8" cy="8" r="2.5"/><rect x="7.4" y=".6" width="1.2" height="7.4" rx=".4" transform="rotate(45 8 8)"/><rect x="7.1" y="0" width="1.8" height="2.4" rx=".5" transform="rotate(45 8 8)"/>"#,
        // Recently Added, as the Mac's `clock`.
        "clock": #"<path fill-rule="evenodd" d="M8 1a7 7 0 1 0 0 14A7 7 0 0 0 8 1zm0 1.4a5.6 5.6 0 1 1 0 11.2A5.6 5.6 0 0 1 8 2.4z"/><rect x="7.3" y="4" width="1.4" height="4.7" rx=".7"/><rect x="7.3" y="7.3" width="3.6" height="1.4" rx=".7"/>"#,
        // Download and Downloaded, as the Mac's `arrow.down.circle` and
        // `checkmark.circle`: the ring, an arrow down or a tick in it.
        "download": #"<path fill-rule="evenodd" d="M8 1a7 7 0 1 0 0 14A7 7 0 0 0 8 1zm0 1.4a5.6 5.6 0 1 1 0 11.2A5.6 5.6 0 0 1 8 2.4z"/><rect x="7.3" y="4" width="1.4" height="7.2" rx=".7"/><rect x="7.3" y="7" width="1.4" height="4.2" rx=".7" transform="rotate(45 8 10.5)"/><rect x="7.3" y="7" width="1.4" height="4.2" rx=".7" transform="rotate(-45 8 10.5)"/>"#,
        "downloaded": #"<path fill-rule="evenodd" d="M8 1a7 7 0 1 0 0 14A7 7 0 0 0 8 1zm0 1.4a5.6 5.6 0 1 1 0 11.2A5.6 5.6 0 0 1 8 2.4z"/><rect x="6.5" y="4.4" width="1.4" height="6.9" rx=".7" transform="rotate(41 7.2 10.6)"/><rect x="6.5" y="7.4" width="1.4" height="3.9" rx=".7" transform="rotate(-45 7.2 10.6)"/>"#,
        // Play On, as the Mac's AirPlay (`airplay.audio`) in the same
        // place: two arcs over a triangle.
        "play-on": #"<path d="M3.4 12.1A6.5 6.5 0 1 1 12.6 12.1L11.6 11.1A5.1 5.1 0 1 0 4.4 11.1Z"/><path d="M5.17 10.33A4 4 0 1 1 10.83 10.33L9.84 9.34A2.6 2.6 0 1 0 6.16 9.34Z"/><path d="M8 10L12 15H4Z"/>"#,
        // The version filter, as the Mac's `line.3.horizontal.decrease.circle`
        // and its `.fill` while a version is off: a ring, or a disc, with
        // three lines shorter each.
        "filter": #"<path fill-rule="evenodd" d="M8 1a7 7 0 1 0 0 14A7 7 0 0 0 8 1zm0 1.4a5.6 5.6 0 1 1 0 11.2A5.6 5.6 0 0 1 8 2.4z"/><rect x="4.5" y="5" width="7" height="1.4" rx=".7"/><rect x="5.6" y="7.3" width="4.8" height="1.4" rx=".7"/><rect x="6.8" y="9.6" width="2.4" height="1.4" rx=".7"/>"#,
        // The filter's three lines alone, for its square button (the
        // iPhone's `line.3.horizontal.decrease`).
        "filter-lines": #"<rect x="2.5" y="4" width="11" height="1.6" rx=".8"/><rect x="4.5" y="7.2" width="7" height="1.6" rx=".8"/><rect x="6.5" y="10.4" width="3" height="1.6" rx=".8"/>"#,
        "filter-on": #"<path fill-rule="evenodd" d="M8 1a7 7 0 1 0 0 14A7 7 0 0 0 8 1zM5.2 5h5.6a.7.7 0 0 1 0 1.4H5.2a.7.7 0 0 1 0-1.4zm1.1 2.3h3.4a.7.7 0 0 1 0 1.4H6.3a.7.7 0 0 1 0-1.4zm1.2 2.3h1a.7.7 0 0 1 0 1.4h-1a.7.7 0 0 1 0-1.4z"/>"#,
        // Autoplay, as the Mac's `infinity`: Bernoulli's lemniscate, its
        // band laid as quads along the curve, so it is fills alone.
        "autoplay": #"<path d="M13.85 8L13.74 8.56L15.13 9.12L15.35 8zM13.74 8.56L13.43 9.03L14.52 10.06L15.13 9.12zM13.43 9.03L12.97 9.37L13.67 10.7L14.52 10.06zM12.97 9.37L12.43 9.55L12.72 11.02L13.67 10.7zM12.43 9.55L11.86 9.58L11.78 11.07L12.72 11.02zM11.86 9.58L11.31 9.48L10.91 10.92L11.78 11.07zM11.31 9.48L10.78 9.28L10.15 10.64L10.91 10.92zM10.78 9.28L10.29 9L9.48 10.27L10.15 10.64zM10.29 9L9.82 8.67L8.9 9.85L9.48 10.27zM9.82 8.67L9.38 8.29L8.38 9.41L8.9 9.85zM9.38 8.29L8.96 7.89L7.91 8.97L8.38 9.41zM8.96 7.89L8.53 7.47L7.47 8.53L7.91 8.97zM8.53 7.47L8.09 7.03L7.04 8.11L7.47 8.53zM8.09 7.03L7.62 6.59L6.62 7.71L7.04 8.11zM7.62 6.59L7.1 6.15L6.18 7.33L6.62 7.71zM7.1 6.15L6.52 5.73L5.71 7L6.18 7.33zM6.52 5.73L5.85 5.36L5.22 6.72L5.71 7zM5.85 5.36L5.09 5.08L4.69 6.52L5.22 6.72zM5.09 5.08L4.22 4.93L4.14 6.42L4.69 6.52zM4.22 4.93L3.28 4.98L3.57 6.45L4.14 6.42zM3.28 4.98L2.33 5.3L3.03 6.63L3.57 6.45zM2.33 5.3L1.48 5.94L2.57 6.97L3.03 6.63zM1.48 5.94L0.87 6.88L2.26 7.44L2.57 6.97zM0.87 6.88L0.65 8L2.15 8L2.26 7.44zM0.65 8L0.87 9.12L2.26 8.56L2.15 8zM0.87 9.12L1.48 10.06L2.57 9.03L2.26 8.56zM1.48 10.06L2.33 10.7L3.03 9.37L2.57 9.03zM2.33 10.7L3.28 11.02L3.57 9.55L3.03 9.37zM3.28 11.02L4.22 11.07L4.14 9.58L3.57 9.55zM4.22 11.07L5.09 10.92L4.69 9.48L4.14 9.58zM5.09 10.92L5.85 10.64L5.22 9.28L4.69 9.48zM5.85 10.64L6.52 10.27L5.71 9L5.22 9.28zM6.52 10.27L7.1 9.85L6.18 8.67L5.71 9zM7.1 9.85L7.62 9.41L6.62 8.29L6.18 8.67zM7.62 9.41L8.09 8.97L7.04 7.89L6.62 8.29zM8.09 8.97L8.53 8.53L7.47 7.47L7.04 7.89zM8.53 8.53L8.96 8.11L7.91 7.03L7.47 7.47zM8.96 8.11L9.38 7.71L8.38 6.59L7.91 7.03zM9.38 7.71L9.82 7.33L8.9 6.15L8.38 6.59zM9.82 7.33L10.29 7L9.48 5.73L8.9 6.15zM10.29 7L10.78 6.72L10.15 5.36L9.48 5.73zM10.78 6.72L11.31 6.52L10.91 5.08L10.15 5.36zM11.31 6.52L11.86 6.42L11.78 4.93L10.91 5.08zM11.86 6.42L12.43 6.45L12.72 4.98L11.78 4.93zM12.43 6.45L12.97 6.63L13.67 5.3L12.72 4.98zM12.97 6.63L13.43 6.97L14.52 5.94L13.67 5.3zM13.43 6.97L13.74 7.44L15.13 6.88L14.52 5.94zM13.74 7.44L13.85 8L15.35 8L15.13 6.88z"/>"#,
        // The mark, heavy cut, as a template: its two tubes outlined, so
        // they are fills.
        "radio": #"<g transform="scale(.5)"><path d="M3 28.9V14.5A13 13 0 0 1 29 14.5V28.9A1.6 1.6 0 0 1 25.8 28.9V14.5A9.8 9.8 0 0 0 6.2 14.5V28.9A1.6 1.6 0 0 1 3 28.9Z"/><path d="M8.1 28.9V14.5A7.9 7.9 0 0 1 23.9 14.5V28.9A1.6 1.6 0 0 1 20.7 28.9V14.5A4.7 4.7 0 0 0 11.3 14.5V28.9A1.6 1.6 0 0 1 8.1 28.9Z"/><path d="M13.2 14.5A2.8 2.8 0 0 1 18.8 14.5V27.7A2.8 2.8 0 0 1 13.2 27.7Z"/></g>"#,
        // The Radio place (sidebar, Preferences), as the Apple clients'
        // RadioGlyph asset: two bands and a round core, its regular weight.
        // The mark above stays for a station's name.
        "radio-place": #"<g transform="scale(.5)"><path d="M3 28.6V14.5A13 13 0 0 1 29 14.5V28.6A1.4 1.4 0 0 1 26.2 28.6V14.5A10.2 10.2 0 0 0 5.8 14.5V28.6A1.4 1.4 0 0 1 3 28.6ZM7.7 28.6V14.5A8.3 8.3 0 0 1 24.3 14.5V28.6A1.4 1.4 0 0 1 21.5 28.6V14.5A5.5 5.5 0 0 0 10.5 14.5V28.6A1.4 1.4 0 0 1 7.7 28.6ZM12.76 26.26A3.24 3.24 0 0 1 19.24 26.26A3.24 3.24 0 0 1 12.76 26.26Z"/></g>"#,
    ]

    /// The icon's name for `shape`: "jukebox-heart-symbolic".
    static func name(_ shape: String) -> String { "jukebox-\(shape)-symbolic" }

    static func install() {
        let folder = String(cString: g_get_user_cache_dir()) + "/jukebox/glyphs"
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for (shape, body) in shapes {
            let svg = #"<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">"# + body + "</svg>"
            try? svg.write(toFile: "\(folder)/\(name(shape)).svg", atomically: true, encoding: .utf8)
        }
        gtk_icon_theme_add_search_path(gtk_icon_theme_get_for_display(gdk_display_get_default()), folder)
    }
}
