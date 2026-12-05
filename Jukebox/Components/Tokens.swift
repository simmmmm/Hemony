// Hemony's tokens: every colour, distance, size and duration the clients
// share, as plain numbers, in one place. Foundation only, so the iPhone,
// the iPad and the Mac (Theme.swift), the widget (JukeboxWidget.swift) and
// Linux (Linux/App/Style.swift, Drawings.swift) all read these same values:
// a colour changes here and changes everywhere. docs/design/SYSTEM.md
// names each one and where it is used.
//
// Why one file: the clients kept drifting apart, and each held its own hex
// values: the quiet button's ink was changed in two places the same day.

import Foundation

/// A colour by day and by night, each an sRGB hex: 0xA84A17.
nonisolated struct ColorPair: Equatable, Sendable {
    let light: UInt32
    let dark: UInt32

    /// The one for the appearance.
    func hex(dark isDark: Bool) -> UInt32 { isDark ? dark : light }
}

nonisolated enum Tokens {
    // MARK: Colour

    /// The one accent, Copper by day and Glow by night: one hue in two
    /// exposures. What is chosen, playing or touched; the filled button.
    static let accent = ColorPair(light: Arch.copper, dark: Arch.glow)
    /// Words and glyphs on the accent: white on Copper (5.7:1), Ink on
    /// Glow (9.9:1).
    static let onAccent = ColorPair(light: 0xFFFFFF, dark: Arch.ink)
    /// The quiet button's word, on the accent at 12 %: a step darker than
    /// Copper by day (4.9:1 at the least), Glow by night (7.8 and up), so
    /// it reads well in both modes.
    static let quietInk = ColorPair(light: 0x953F12, dark: Arch.glow)
    /// The ground the main screens stand on, flat: Paper and Night.
    static let ground = ColorPair(light: Arch.paper, dark: Arch.night)
    /// One step up: the wide window's sidebar, panel and bar; Home's cards.
    static let raised = ColorPair(light: 0xECE7DF, dark: 0x1B1918)
    /// A step lighter than raised: Home's music to go on with.
    static let raisedLighter = ColorPair(light: 0xF1EDE6, dark: 0x242120)
    /// Menus, popovers and dialogs, lifted off the page: just lighter than
    /// the paper by day, raisedLighter by night, in Hemony's own colours
    /// rather than the system's.
    static let lifted = ColorPair(light: 0xFBF9F5, dark: 0x242120)
    /// A soft warning (the server out of reach), in the Arch's amber: the
    /// mark core's at 16 % on the paper, Glow at 12 % on the night.
    static let notice = ColorPair(light: 0xF6E6D1, dark: 0x2E2517)

    /// The Arch's own colours (docs/BRAND.md). The tubes' are for art only:
    /// the station on the air, the icon; never for text.
    enum Arch {
        static let copper: UInt32 = 0xA84A17
        static let glow: UInt32 = 0xFFB54D
        static let ink: UInt32 = 0x2A1505
        static let cabinet: UInt32 = 0x1E0A07
        static let paper: UInt32 = 0xF6F3EE
        static let night: UInt32 = 0x121110
        /// The flat mark's core: amber on light grounds, a warm white on dark.
        static let markCore = ColorPair(light: 0xF7A136, dark: 0xFFF1D6)
        static let outerTube: UInt32 = 0xF07E36
        static let innerTube: UInt32 = 0xFFB44C
    }

    /// The mark's colours (docs/BRAND.md), for the mark and the icon only.
    enum Mark {
        static let bark: UInt32 = 0x863B12
        static let amber: UInt32 = 0xD48032
        /// The core on a dark ground: the arch's warm white.
        static let warmWhite: UInt32 = Arch.markCore.dark
        /// A cut's rings, outermost first. On a dark ground (the icon, the
        /// sleeve, the night) Copper, Amber, Glow and a warm white core: Bark
        /// is lost against the dark, and four close browns ran together on
        /// the Home Screen. On a light ground Bark, Copper, Amber and Glow,
        /// where a warm white core would be lost against the paper. The
        /// heavy cut is Copper and Glow on both.
        static func rings(_ count: Int, onDark: Bool) -> [UInt32] {
            if count <= 2 { return [Arch.copper, Arch.glow] }
            return onDark ? [Arch.copper, amber, Arch.glow, warmWhite] : [bark, Arch.copper, amber, Arch.glow]
        }
    }

    // MARK: Space and shape

    /// The 4-point grid: everything fits on it.
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    /// A page's side margin on the iPhone, as Music and the system lists.
    static let margin: CGFloat = 20

    enum Radius {
        /// The one radius: artwork, and the one filled button and its twin.
        // grid-ok: a radius, the brand's 6 and concentric with it, not a distance.
        static let artwork: CGFloat = 6
        /// A tile's hover, 8 past its art: concentric, 6 + 8.
        // grid-ok: a radius, the brand's 6 and concentric with it, not a distance.
        static let tileHover: CGFloat = 14
        /// Home's cards, 12 in from their art: 6 + 12.
        // grid-ok: a radius, the brand's 6 and concentric with it, not a distance.
        static let card: CGFloat = 18
    }

    /// The filled button and its quiet twin: 36 tall, 96 wide at the least
    /// (smaller than before, which felt too large beside the rest).
    enum ActionButton {
        static let height: CGFloat = 36
        static let minWidth: CGFloat = 96
        /// The quiet twin's ground, and the squares' beside it: the accent
        /// at this opacity. 8 %, softer than the 12 it was.
        static let quietTint = 0.08
        /// The same ground while the window is not the one in use (GNOME's
        /// :backdrop, the Mac's window that is not key): nearly gone, the
        /// glyph or word in quietInk alone.
        static let awayTint = 0.03
        /// The quiet ground for the window: not active is :backdrop.
        static func tint(whenActive active: Bool) -> Double { active ? quietTint : awayTint }
    }

    /// A song's row: on the iPhone 52 for one line (an album's numbered
    /// rows: 44 for the finger and a little air) and 60 for two (the cover
    /// 48 with 6 above and under it); wide, for the pointer, 48 numbered
    /// and 64 with a cover, 72 with the radio's reason. The iPhone's rows
    /// stood 75 tall, the list's own insets around the "…", too much
    /// padding above and below each song.
    enum Row {
        static let oneLine: CGFloat = 52
        static let twoLines: CGFloat = 60
        static let wideNumbered: CGFloat = 48
        static let wideCovered: CGFloat = 64
        static let wideReason: CGFloat = 72
    }

    // MARK: Type

    /// The wide window's sizes, in points (pixels on Linux), each with its
    /// line height: the designer's spec, §7. The iPhone uses the text
    /// styles these stand for, so Dynamic Type works.
    enum Size {
        /// A page's own title, serif (.largeTitle on the iPhone).
        static let pageTitle: (size: CGFloat, line: CGFloat) = (40, 48)
        /// A hero's title, serif: a station's, an album's head.
        static let heroTitle: (size: CGFloat, line: CGFloat) = (32, 40)
        /// A section's heading, serif (.title2).
        static let sectionTitle: (size: CGFloat, line: CGFloat) = (24, 32)
        /// The panel's head and a list's heading, serif (.title3).
        static let panelHead: (size: CGFloat, line: CGFloat) = (20, 28)
        static let brandName: (size: CGFloat, line: CGFloat) = (18, 24)
        static let body17: (size: CGFloat, line: CGFloat) = (17, 24)
        /// Rows and buttons (.body / .subheadline).
        static let body15: (size: CGFloat, line: CGFloat) = (15, 20)
        /// Facts (.footnote).
        static let fact13: (size: CGFloat, line: CGFloat) = (13, 16)
    }

    // MARK: Motion

    /// How long things take, in seconds. Short and plain: no springs on the
    /// chrome.
    enum Motion {
        /// What appears under the pointer: a row's Remove, a press.
        static let quick = 0.15
        /// A fade or a hover: shelf arrows, the bar over the room.
        static let standard = 0.2
        /// A part of the window moving: the panel, the places, a sheet's
        /// step, the mini player's record.
        static let move = 0.25
        /// Lyrics' lines lighting up.
        static let slow = 0.3
        /// A shelf's page, a station's art turning to its room.
        static let glide = 0.35
        /// Now Playing's ground settling, the download ring.
        static let settle = 0.4
        /// A cover's colours taking over the room, lyrics scrolling.
        static let scene = 0.5
    }

    // MARK: Drawn art

    /// The record, the sleeve and the room as Now Playing draws them, the
    /// same on every client (SleeveRecord.swift, NowPlayingGround.swift,
    /// StationArtwork.swift; Linux's Drawings.swift). Art only.
    enum Art {
        /// The vinyl's black.
        static let vinyl: UInt32 = 0x100D0C
        /// The grooves' land.
        static let land: UInt32 = 0x070505
        /// The run-out groove.
        static let runOut: UInt32 = 0x0C0A09
        /// The spindle hole.
        static let hole: UInt32 = 0x0A0807
        /// A label without a cover's colour.
        static let blankLabel: UInt32 = 0x1A1411
        /// A sleeve's edge and the room before a cover's colour is known.
        static let sleeveEdge: UInt32 = 0x16110A
        /// A station's room until its colour is known.
        static let stationRoom: UInt32 = 0x220C07
        /// D2's land by night, and its grooves played.
        static let landGround: UInt32 = 0x131010
        static let landLit: UInt32 = 0x3F3127
        /// Night under the room's shade, at 17 % black: the wide window's
        /// sidebar while Full Player is up.
        static let roomShade: UInt32 = 0x0F0E0D
    }

    /// The welcome's group of fields: white by day, white at 8 % on Night
    /// by night.
    static let field = ColorPair(light: 0xFFFFFF, dark: 0x252423)
}
