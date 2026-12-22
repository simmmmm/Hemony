// Now Playing: what plays, full screen and always dark. Sketch E's variant D:
// D2 normally, D1 for Reduce Motion and saving battery.
//
// In the cover's place, the album's sleeve as printed card with its black
// record half out of it, the label in the cover's colour turning a turn in
// 10 s (SleeveRecord.swift), the sleeve behind it. The record player
// before it stood as a loose object on the page. So the page's ground is the record's world
// (NowPlayingGround.swift): normally sketch D2, "the side as land" — the
// album's side as a record far larger than the screen, its grooves crossing
// the page as a horizon, one band per song, the playing song's band
// starting under the sleeve and lighter where it has played, moving on one
// band when the song changes; and when nothing may move (Reduce Motion, Low
// Power Mode, Settings' Spin the Record off), sketch D1, "the wall" — two
// flat fields of the cover's own colours (CoverWall), a wall above the
// sleeve's foot and a floor below it, and nothing turns. A light wall gets
// dark glyphs at the top and a dark status bar.
//
// Then, from the margin, the title in the serif across the whole width,
// scrolling by when it does not fit; under it the artist and the station in
// the accent after its mark, with "less like this" and the heart beside
// them, the same two whatever plays; the slim scrubber; the transport; the
// volume, always (a station's dial is in Up Next); and Lyrics, AirPlay and
// Up Next at the foot. Lyrics and the queue take the sleeve's place at a tap. A pull
// down anywhere on the page, or on the top over the lyrics and the queue,
// closes it.
//
// The controls stay white; the accent marks only what is the radio's or
// what is on: the progress, the heart given, the station's name, the
// dial. It is a colour of the cover that plays (CoverAccent: its second
// colour, apart from its main one), at Glow's weight, so only its hue changes; Glow for a cover with no colour
// of its own. Given as the tint, which every
// part here draws its accent with (.tint), so a part never picks Glow by
// itself. The rest of the app wears it too while the song plays
// (PlayingTint), made readable on its own grounds (AccentTokens).
//
// Gone with sketch D: the cover's colours blurred behind everything,
// "Playing From", the station as a spaced label in a capsule, round buttons.
// Gone with sketch E: the record player — its deck, plinth and arm.
//
// In a wide window (the iPad at regular width, the Mac) it is a room over
// the places and the page (`inRoom`; the designer's spec, §6), Linux's
// 1:1. The window's bar and the panel stay
// beside it and do its transport and its Up Next and Lyrics, so the room is
// the sleeve and its record on the album's land, turning as on the iPhone
// (NowPlayingGround), the title under them, Close and More. Dark by its own environment, not the
// window's: the bar and the panel keep the window's appearance.

import Combine
import JukeboxKit
import SwiftUI

/// What the big area shows: the sleeve and its record, or in their place
/// the lyrics or the queue, as Music swaps them.
enum NowPlayingPanel: Hashable {
    case cover
    case lyrics
    case queue
}

struct NowPlayingView: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(RadioController.self) private var radio
    @Environment(LibraryStore.self) private var library
    @Environment(Navigator.self) private var navigator
    @Environment(AppModel.self) private var app
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The room in a wide window (WideShell), not the iPhone's cover.
    @Environment(\.inRoom) private var inRoom

    @State private var panel: NowPlayingPanel = .cover
    /// Low Power Mode, kept up to date by the system's notification.
    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// The iPad sideways (the page's `wide`), for what is decided outside
    /// the page's layout: the status bar.
    @State private var isWide = false
    /// The accent shown, and the cover it is of: nil until the first is
    /// worked out. Kept until the next one is, so a song change eases from
    /// the last cover's colour to this one's rather than flashing Glow
    /// between them.
    @State private var shownAccent: (url: URL, color: AccentColor?)?
    /// D1's wall and floor shown, and the cover they are of; kept as the
    /// accent is, so they ease from one cover's to the next.
    @State private var shownWalls: (url: URL, walls: NowPlayingWalls?)?
    /// How far the view has been pulled down to close it.
    @State private var dragOffset: CGFloat = 0
    /// True while a pull is held. SwiftUI resets it when the system cancels
    /// the pull (a call, Siri), which never reaches onEnded.
    @GestureState private var isPulling = false
    /// Counted, so each tap plays the glyph's bounce once.
    @State private var previousTaps = 0
    @State private var nextTaps = 0

    @ScaledMetric(relativeTo: .title) private var skipGlyph: CGFloat = 30
    @ScaledMetric(relativeTo: .largeTitle) private var playGlyph: CGFloat = 44
    /// The room's title, 40 points as the desktop's titles (spec §7), and
    /// "Artist · Album" under it, 17; on the iPad they follow the reader's
    /// text size.
    @ScaledMetric(relativeTo: .largeTitle) private var roomTitleSize: CGFloat = 40
    @ScaledMetric(relativeTo: .body) private var roomBylineSize: CGFloat = 17

    var body: some View {
        GeometryReader { proxy in
            // An iPad held sideways: the sleeve on the left, the rest on
            // the right, as Music lays it out. The iPhone is portrait. The
            // room shows the whole record, as sideways, whatever its shape.
            let wide = inRoom || (proxy.size.width > proxy.size.height && proxy.size.width >= 700)
            VStack(spacing: 0) {
                if inRoom {
                    roomHeader
                    roomLayout
                } else {
                    header(wide: wide)
                    if wide {
                        wideLayout
                    } else {
                        tallLayout
                            .frame(maxWidth: 560)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transformPreference(NowPlayingAnchorsKey.self) { anchors in
                anchors.wide = wide
            }
            .onChange(of: wide, initial: true) { _, isNowWide in
                isWide = isNowWide
            }
        }
        // The ground, behind everything and to the screen's edges: D2's
        // land or D1's wall, and the sleeve with its record in the room the
        // page left it (NowPlayingGround). It is told where the sleeve's
        // room and the title are, as the page lays them out.
        .backgroundPreferenceValue(NowPlayingAnchorsKey.self) { anchors in
            GeometryReader { proxy in
                ground(anchors, in: proxy)
            }
            .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            ZStack {
                errorBanner
            }
            .animation(reduceMotion ? .easeInOut(duration: Tokens.Motion.standard) : .spring(response: 0.4, dampingFraction: 0.85),
                       value: player.errorMessage)
        }
        // A pull down closes it; over the lyrics and the queue only the top
        // does, so their own scrolling and reordering keep working. The room
        // is not pulled: its chevron and Escape close it.
        .contentShape(.rect)
        .gesture(dismissDrag, including: panel == .cover && !inRoom ? .all : .subviews)
        .offset(y: dragOffset)
        .accessibilityAction(.escape) {
            close()
        }
        #if os(macOS)
        // Escape where the keys are inside the room; its Close button's
        // shortcut answers it otherwise.
        .onExitCommand {
            close()
        }
        #endif
        // The cover's accent as the tint (see the top). Inside the dark
        // environment and before the sheet, which keeps the app's own.
        .tint(accentColor)
        .environment(\.colorScheme, .dark)
        // The cover's own presentation dark too, so the status bar, the
        // menus and the system's volume and AirPlay views are drawn for dark
        // even when the phone is in light mode. A presentation's preference:
        // the app under it keeps its own appearance. Over a light wall (D1)
        // light, so the status bar's time and battery are dark on it. Not
        // the room: it is no presentation, and the preference would turn the
        // whole window dark, the bar and the panel beside it too.
        .preferredColorScheme(inRoom ? nil : wallIsLight ? ColorScheme.light : ColorScheme.dark)
        // The system says when Low Power Mode changes, on a thread of its
        // own; the state is changed on the main one.
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: DispatchQueue.main)) { _ in
            isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onChange(of: player.errorMessage) { _, message in
            if let message {
                AccessibilityNotification.Announcement(message).post()
            }
        }
        // The accent, once per cover (ImagePipeline keeps it), and D1's
        // wall and floor with it (their floor keeps the accent readable),
        // eased in over half a second rather than switched: the song
        // changed, and the colours follow it. The first are set at once:
        // Now Playing opens in its colours.
        .task(id: accentURL) {
            guard let url = accentURL else {
                shownAccent = nil
                shownWalls = nil
                return
            }
            let found = await ImagePipeline.shared.accent(for: url)
            // Cancelled, the accent may be nil because it never came: walls
            // made with Glow then would be kept as this cover's.
            guard !Task.isCancelled else { return }
            let walls = await NowPlayingWallCache.shared.walls(for: url, accent: found)
            // A newer cover has its own task; these colours are not its.
            guard !Task.isCancelled, shownAccent?.url != url else { return }
            let first = shownAccent == nil
            withAnimation(first || reduceMotion ? nil : .easeInOut(duration: Tokens.Motion.scene)) {
                shownAccent = (url: url, color: found)
                shownWalls = (url: url, walls: walls)
            }
        }
        .onChange(of: isPulling) { _, pulling in
            // A cancelled pull would leave the view where the finger was.
            // Looked at after this update, when an onEnded that did run has
            // already closed the view or settled it.
            guard !pulling else { return }
            Task {
                guard dragOffset > 0, navigator.isNowPlayingPresented else { return }
                settle()
            }
        }
        // "Add to Playlist…" from the "…" menu, Up Next or History: the tab
        // view's sheet cannot show while this cover is over it, so the
        // sheet is presented from here (MainTabView holds its own back).
        .sheet(item: Binding(get: { navigator.addToPlaylist },
                             set: { navigator.addToPlaylist = $0 })) { request in
            AddToPlaylistSheet(tracks: request.tracks)
        }
        // Once each time it opens (Stats), not again when a sheet over it closes.
        .countsScreen("now_playing")
    }

    // MARK: Layouts

    private var tallLayout: some View {
        VStack(spacing: 0) {
            if panel == .cover {
                // Room enough under the sleeve for the playing song's band
                // to start between its foot and the title (LandGeometry's
                // 28 points above the title).
                sleeveRoom
                    .padding(.top, Theme.Space.xs)
                    .padding(.bottom, Theme.Space.xxl + Theme.Space.s)
                    .transition(.opacity)
                titleRow
                    .padding(.horizontal, Theme.Space.xl)
                    .transition(.opacity)
            } else {
                compactHeader
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.vertical, Theme.Space.m)
                    .transition(.opacity)
                panelContent
                    .frame(maxHeight: .infinity)
            }
            controls
        }
    }

    private var wideLayout: some View {
        HStack(spacing: Theme.Space.xxl * 1.5) {
            Group {
                switch panel {
                case .cover:
                    sleeveRoom
                case .lyrics:
                    LyricsView()
                case .queue:
                    QueueView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)

            VStack(spacing: 0) {
                Spacer(minLength: 0)
                titleRow
                    .padding(.horizontal, Theme.Space.xl)
                controls
                Spacer(minLength: 0)
            }
            .frame(width: 440)
        }
        .padding(.horizontal, Theme.Space.xxl)
        .padding(.vertical, Theme.Space.l)
    }

    /// The room (spec §6): the sleeve with its record half out, and under
    /// it, 32 below and from its left edge, the title and "Artist · Album";
    /// together in the middle of the room. Sized here, from the room's own
    /// size as it is laid out, so the ground draws them once at that size:
    /// on Linux they were drawn again as the room rose, which made the
    /// transition rough.
    /// The room's size, not the window's: with the panel open beside it the
    /// sleeve gives way.
    private var roomLayout: some View {
        GeometryReader { proxy in
            let side = Self.roomSleeveSide(in: proxy.size)
            let width = side * (1 + SleeveLayout.recordSide / 2) + SleeveLayout.recordBeyond
            VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                // Exactly the pair's size: SleeveLayout puts the sleeve at
                // its left edge, where the title starts.
                sleeveRoom
                    .frame(width: width, height: side)
                roomTitle
                    .frame(width: width, alignment: .leading)
                    // Where the title is, for the land: the pair's width,
                    // so the land does not shift with the title's length.
                    .anchorPreference(key: NowPlayingAnchorsKey.self, value: .bounds) { bounds in
                        NowPlayingAnchors(title: bounds)
                    }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    /// The sleeve's side in a room of `size`: 0.62 of its height (472 in
    /// Linux's window of 1440 by 900), or what its width leaves the sleeve
    /// and its record with 24 either side; on the 4 grid.
    private static func roomSleeveSide(in size: CGSize) -> CGFloat {
        let fits = (size.width - 2 * Theme.Space.xl - SleeveLayout.recordBeyond) / (1 + SleeveLayout.recordSide / 2)
        return max(0, (min(size.height * 0.62, fits) / 4).rounded(.down) * 4)
    }

    /// The room's top, as Linux's header bar: 48 high, Close at its start
    /// (Escape presses it too), More at its end. The page head's quiet
    /// squares, not bare glyphs, as icon buttons are everywhere else. No
    /// grabber: nothing here is pulled
    /// down.
    private var roomHeader: some View {
        HStack(spacing: 0) {
            Button {
                close()
            } label: {
                Image(systemName: "chevron.down")
                    .foregroundStyle(Theme.quietInk)
                    .quietSquare()
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("nowPlaying.close")

            Spacer(minLength: 0)

            if let track = currentTrack {
                HStack(spacing: Theme.Space.s) {
                    // The moon stays beside ⋮ on the iPad and the Mac.
                    SleepTimerMenu(player: player, font: Self.roomGlyph)
                    MoreMenu {
                        TrackMenu(track: track, isPlaying: true)
                    }
                    .accessibilityIdentifier("nowPlaying.more")
                }
            }
        }
        .padding(.horizontal, Theme.Space.s)
        .frame(height: 48)
    }

    /// The header's glyphs at the size of Linux's symbolic icons.
    private static var roomGlyph: Font {
        .system(size: 16, weight: .semibold)
    }

    /// As Linux's: the title in the serif, white, and "Artist · Album" under
    /// it at 60%, as wide as the sleeve and its record, two lines each at
    /// most (nothing in the room loops, spec §10, so a long title wraps
    /// rather than scroll by). The room counts one line of each, 48 and 24,
    /// and the rest hangs below, so a title that wraps does not lift the
    /// sleeve from one song to the next. "Lossless" ends the byline, as it
    /// ends the artist's line in the bar (ArtistLine).
    private var roomTitle: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let track = currentTrack {
                Text(track.name)
                    .font(.system(size: roomTitleSize, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                let byline = [track.artistLine, track.albumName ?? ""]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                if !byline.isEmpty {
                    // In the words, so it follows the last of two lines, as
                    // Linux's (PlayerBar.swift, NowPlayingPage).
                    // ponytail: past two lines the "…" takes it too; a byline
                    // that long is rare at the sleeve's width.
                    let tag = Text("Lossless").font(.system(size: roomBylineSize, weight: .medium).smallCaps())
                    Group {
                        if player.playsLossless {
                            Text("\(Text(verbatim: byline)) · \(tag)")
                                .accessibilityLabel("\(byline), \(String(localized: "Lossless"))")
                        } else {
                            Text(verbatim: byline)
                        }
                    }
                    .font(.system(size: roomBylineSize))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .lineLimit(2)
                }
            } else {
                Text("Not Playing")
                    .font(.system(size: roomTitleSize, weight: .regular, design: .serif))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(height: roomTitleSize * 1.2 + roomBylineSize * 24 / 17, alignment: .topLeading)
    }

    @ViewBuilder private var panelContent: some View {
        switch panel {
        case .cover:
            EmptyView()
        case .lyrics:
            LyricsView()
                .transition(.opacity)
        case .queue:
            QueueView()
                .transition(.opacity)
        }
    }

    /// The sleeve's room: empty on the page, which tells the ground where it
    /// is. The ground draws the sleeve and its record in it (SleeveLayout),
    /// behind the page, so they stand on the land or the wall as the page's
    /// own ground rather than on a card of their own.
    private var sleeveRoom: some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .anchorPreference(key: NowPlayingAnchorsKey.self, value: .bounds) { room in
                NowPlayingAnchors(sleeveRoom: room)
            }
            .accessibilityHidden(true)
    }

    /// The ground behind the page (NowPlayingGround), with where the page
    /// put the sleeve's room and the title, in the ground's own space.
    private func ground(_ anchors: NowPlayingAnchors, in proxy: GeometryProxy) -> some View {
        let side = albumSide
        let room: CGRect? = anchors.sleeveRoom.map { proxy[$0] }
        let titleFrame: CGRect? = anchors.title.map { proxy[$0] }
        return NowPlayingGround(size: proxy.size, sleeveRoom: room, title: titleFrame, wide: anchors.wide,
                                still: isStill, walls: walls, artwork: currentTrack?.artwork,
                                sleeve: currentTrack.map(TitleSleeve.Words.init(track:)),
                                side: side ?? .alone, label: recordLabel(disc: side?.disc),
                                isPlaying: player.isPlaying && !Self.showsLandStill)
    }

    /// Where the playing song lies on its album (TurntableSide): the songs
    /// of its disc, in disc and track order, from the library — the bands of
    /// the record and of the land. Nil when the song has no album, the
    /// library does not know the album, or the song is its disc's only one:
    /// then the song is alone on its side. Only the song is read here, not
    /// its clock: the land's played grooves read that themselves, so this
    /// view is not evaluated again twice a second.
    private var albumSide: TurntableSide? {
        guard let track = currentTrack, let albumID = track.albumID else { return nil }
        let songs = library.tracks(inAlbum: albumID).map {
            TurntableSong(id: $0.id, disc: $0.discNumber, length: $0.duration)
        }
        return TurntableSide.of(track.id, in: songs)
    }

    /// The words on the record's label: the album's title and its artist,
    /// and "Disc 2" when the album has discs. Nil, a plain label, when the
    /// song has neither album nor artist.
    private func recordLabel(disc: Int?) -> RecordLabel? {
        guard let track = currentTrack else { return nil }
        let title = track.albumName ?? ""
        let artist = track.albumArtist?.name ?? track.artistLine
        guard !title.isEmpty || !artist.isEmpty else { return nil }
        return RecordLabel(title: title, artist: artist, disc: disc)
    }

    // MARK: Top

    /// The grabber, Close and More. White, as every glyph here; Ink over a
    /// light wall (D1), as the status bar is then dark too.
    private func header(wide: Bool) -> some View {
        let ink = topInk(wide: wide)
        return VStack(spacing: Theme.Space.xs) {
            Capsule()
                .fill(ink.opacity(0.35))
                // grid-ok: the system's own grabber is 36 by 5.
                .frame(width: 36, height: 5)
                .accessibilityHidden(true)
            HStack(spacing: Theme.Space.m) {
                Button {
                    close()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(ink)
                        // At least 44, and as large as Larger Text makes the glyph.
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")

                Spacer(minLength: 0)

                if let track = currentTrack {
                    Menu {
                        TrackMenu(track: track, isPlaying: true)
                        SleepTimerItem(player: player)
                        Section { PrivateListeningMenu(store: player.notCounted) }
                    } label: {
                        MoreGlyph(player: player, font: .title3.weight(.semibold), ink: ink, side: 44)
                    }
                    .accessibilityLabel("More")
                    // The moon is the timer's one sign outside the menu:
                    // VoiceOver hears it too.
                    .accessibilityValue(player.sleepChoice != nil ? "Sleep Timer On" : "")
                }
            }
        }
        .padding(.top, Theme.Space.s)
        .padding(.horizontal, Theme.Space.m)
        .contentShape(.rect)
        .gesture(dismissDrag)
    }

    // MARK: The accent

    /// The cover, small, for its colour: the 120 pixels the record's label
    /// already takes its colour from (NowPlayingGround), so it is one
    /// download.
    private var accentURL: URL? {
        guard let artwork = currentTrack?.artwork, let server = app.server else { return nil }
        return server.artworkURL(artwork, maxPixelSize: 120)
    }

    /// The accent shown: the last worked out (shownAccent), or before any
    /// is, one ImagePipeline kept for this cover. Glow for a cover without
    /// a colour of its own, a song without a cover, and until the first is
    /// known.
    private var accentColor: Color {
        let color: AccentColor?
        if let shownAccent {
            color = shownAccent.color
        } else if let url = accentURL, case let .some(kept) = ImagePipeline.shared.cachedAccent(url) {
            color = kept
        } else {
            color = nil
        }
        guard let color else { return Theme.Arch.glow }
        return Color(red: color.red, green: color.green, blue: color.blue)
    }

    // MARK: Still or moving

    /// D1, the wall, where nothing moves: D1 for Reduce Motion and saving
    /// battery, D2 normally. Reduce Motion asks for less
    /// movement; Low Power Mode for less work; Settings' Spin the Record
    /// off (AppSettings.spinRecord) for a record that stands still.
    private var isStill: Bool {
        if Self.showsLandStill { return false }
        return reduceMotion || isLowPower || !settings.spinRecord
    }

    /// The screenshot walk's `-showLandStill YES` only: D2's land, standing
    /// still. The walk's simulator has Reduce Motion on (so XCTest never
    /// waits on an endless animation), which would show D1 in every picture.
    private static let showsLandStill = UserDefaults.standard.bool(forKey: "showLandStill")

    /// D1's wall and floor: the last worked out (shownWalls), or before any
    /// is, the ones kept for this cover. Nil — Cabinet, no wall — for a song
    /// without a cover, and until they are known.
    private var walls: NowPlayingWalls? {
        if let shownWalls {
            return shownWalls.walls
        }
        if let url = accentURL, case let .some(kept) = NowPlayingWallCache.shared.cached(url) {
            return kept
        }
        return nil
    }

    /// A light wall at the top of the screen: D1, the sleeve shown, upright
    /// (on the iPad sideways the status bar runs over the floor too, and
    /// the wall there is kept dark enough for white).
    private var wallIsLight: Bool {
        guard isStill, panel == .cover, currentTrack != nil, let walls else { return false }
        return walls.wall(wide: isWide).isLight
    }

    /// The top's glyphs: Ink over a light wall, else white.
    private func topInk(wide: Bool) -> Color {
        wallIsLight && !wide ? Theme.Arch.ink : Color.white
    }

    // MARK: The title

    /// From the margin, as a sleeve's back is set: the title in the serif,
    /// across the whole width, scrolling by now and then when it does not
    /// fit (NowPlayingMarquee); under it the artist, and where it plays
    /// from (the station in the accent after its mark, or the album, mix
    /// or playlist in grey), with the song's buttons beside them. A long
    /// title scrolls past now and then rather than being cut off.
    private var titleRow: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            title(.serif(.title))
            HStack(alignment: .top, spacing: Theme.Space.s) {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    artistLine(.title3)
                    source
                        .padding(.top, Theme.Space.s)
                    // Where it plays, when not here: one quiet line
                    // (PlayOn.swift), as Linux's Full Player has it.
                    if let device = player.playsOn {
                        Label("Playing on \(device.name)", systemImage: device.kind.symbol)
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    // Private Listening's sign, as quiet (NotCountedViews).
                    if player.notCounted.isPrivate {
                        Label("Private Listening", systemImage: "eye.slash")
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trackButtons
            }
        }
        // Where the title is, for the land: the playing song's band starts
        // just above it.
        .anchorPreference(key: NowPlayingAnchorsKey.self, value: .bounds) { bounds in
            NowPlayingAnchors(title: bounds)
        }
        .padding(.bottom, Theme.Space.xs)
    }

    /// Over the lyrics and the queue: the cover small, the title beside it.
    private var compactHeader: some View {
        HStack(spacing: Theme.Space.m) {
            Button {
                show(.cover)
            } label: {
                ArtworkView(currentTrack?.artwork, size: 60, sleeve: currentTrack.map(TitleSleeve.Words.init(track:)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show Record")

            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                title(.serif(.title3))
                artistLine(.subheadline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trackButtons
        }
        // The land's band starts above this title too, while it is the one.
        .anchorPreference(key: NowPlayingAnchorsKey.self, value: .bounds) { bounds in
            NowPlayingAnchors(title: bounds)
        }
    }

    @ViewBuilder private func title(_ font: Font) -> some View {
        if let track = currentTrack {
            // The title opens its album, as every song's does (NameLinks):
            // the words themselves, not the row the marquee fills, from an
            // unseen copy of them laid over its start.
            // On the iPhone's cover plain words, as its rows.
            if inRoom, let id = track.albumID, let album = library.album(id: id) {
                NowPlayingMarquee(text: track.name, font: font)
                    .accessibilityHidden(true)
                    .overlay(alignment: .leading) {
                        Button {
                            navigator.open(.album(album))
                        } label: {
                            Text(track.name)
                                .font(font)
                                .lineLimit(1)
                                .foregroundStyle(.clear)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        #if os(macOS)
                        .pointerStyle(.link)
                        #endif
                        .accessibilityHint(Text("Opens \(album.name)"))
                    }
            } else {
                NowPlayingMarquee(text: track.name, font: font)
            }
        } else {
            Text("Not Playing")
                .font(font)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    /// The artists' names, each going to the artist when the library knows
    /// them (NameLinks). Here without "Lossless": on this Now Playing it
    /// stands between the scrubber's times again (controls), where it was
    /// before.
    @ViewBuilder private func artistLine(_ font: Font) -> some View {
        if let track = currentTrack, !track.artistLine.isEmpty {
            Group {
                if inRoom { ArtistWords(track: track) } else { Text(verbatim: track.artistLine) }
            }
                .font(font)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    /// Where it plays from. A station: its mark and its name in the
    /// accent, which open Up Next, where its dial is. Anything else: its
    /// name in grey ("From Velvet Songs").
    @ViewBuilder private var source: some View {
        if let station = playingStation {
            Button {
                show(.queue)
            } label: {
                HStack(spacing: Theme.Space.s) {
                    ArchMark(size: 16, style: .template)
                    Text(station.title)
                        .lineLimit(1)
                }
                .foregroundStyle(.tint)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Station: \(station.title)")
            .accessibilityHint("Shows Up Next and the station's dial")
        } else if let contextTitle {
            Text("From \(contextTitle)")
                .font(.subheadline)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
    }

    /// The same two buttons whatever plays, in the same place: "less like
    /// this" and the heart. They were the station's thumbs while a station
    /// played and the heart otherwise, swapped in place as a station began,
    /// which jumped. The heart is the thumbs up too while a station
    /// plays (favoriteButton), so nothing of the thumbs is lost.
    @ViewBuilder private var trackButtons: some View {
        if let track = currentTrack {
            HStack(spacing: 0) {
                dislikeButton(track)
                favoriteButton(track)
            }
        }
    }

    /// Less like this: skips the song and keeps it, and songs like it, off
    /// the stations and the mixes (RadioController.dislike, which works
    /// with or without a station on the air). Tapped again, taken back.
    private func dislikeButton(_ track: Track) -> some View {
        let disliked = radio.disliked.contains(track.id)
        return Button {
            radio.dislike(track)
        } label: {
            Image(systemName: disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                .font(.title3)
                .foregroundStyle(disliked ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
                .symbolEffect(.bounce, value: disliked)
                // At least 44: with Larger Text the glyph outgrows a fixed
                // square and would run into the heart beside it.
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ServerWords.notThis)
        .accessibilityHint("Skips this song and plays less like it")
        .accessibilityAddTraits(disliked ? .isSelected : [])
    }

    /// The heart. Loving a song while a station plays also teaches it, as
    /// its thumbs up did (radioStation): a song loved on a station is the
    /// clearest "more like this" the listener gives.
    private func favoriteButton(_ track: Track) -> some View {
        let favorite = library.isFavorite(.track(track.id))
        return Button {
            let turningOn = !library.isFavorite(.track(track.id))
            // like() toggles: a song already thumbed up would lose its thumb.
            if turningOn, radioStation != nil, !radio.liked.contains(track.id) {
                radio.like(track)
            }
            Task { await library.toggleFavorite(.track(track.id)) }
        } label: {
            Image(systemName: favorite ? "heart.fill" : "heart")
                .font(.title3)
                .foregroundStyle(favorite ? AnyShapeStyle(.tint) : AnyShapeStyle(HierarchicalShapeStyle.secondary))
                .symbolEffect(.bounce, value: favorite)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(favorite ? "Undo Favorite" : "Favorite")
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 0) {
            NowPlayingScrubber()
                // "Lossless" between the two times, where Music says it, in
                // the times' own small type: a fact of the sound in the room
                // the times leave, so nothing moves when it comes or goes.
                // Beside the scrubber, not in it, so VoiceOver hears it
                // (PlayQueue.playsLossless). Back here from after the artist,
                // where it was before.
                .overlay(alignment: .bottom) {
                    if player.playsLossless {
                        Text("Lossless")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.top, Theme.Space.l)
            transport
                .padding(.vertical, Theme.Space.s)
            // The volume, whatever plays. A station's dial took its place as
            // the station began, swapping one slider for another at once,
            // which was poor UX. The dial is in Up Next now,
            // above the songs it chooses (QueueView), and the station's name
            // opens it.
            volume
            bottomRow
                .padding(.top, Theme.Space.xs)
        }
        .padding(.horizontal, Theme.Space.xl)
        .padding(.bottom, Theme.Space.s)
    }

    private var transport: some View {
        HStack(spacing: 0) {
            Button {
                previousTaps += 1
                player.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: skipSize))
                    .symbolEffect(.bounce, value: previousTaps)
            }
            .buttonStyle(NowPlayingTransportStyle(diameter: skipSize * 1.9))
            .accessibilityLabel("Previous")

            Spacer(minLength: 0)

            Button {
                player.togglePlayPause()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: playSize))
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(NowPlayingTransportStyle(diameter: playSize * 1.7))
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

            Spacer(minLength: 0)

            Button {
                nextTaps += 1
                player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: skipSize))
                    .symbolEffect(.bounce, value: nextTaps)
            }
            .buttonStyle(NowPlayingTransportStyle(diameter: skipSize * 1.9))
            .accessibilityLabel("Next")
        }
        .padding(.horizontal, Theme.Space.l)
        .disabled(currentTrack == nil)
    }

    private var volume: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: "speaker.fill")
                .accessibilityHidden(true)
            VolumeControl()
                .frame(height: 32)
            Image(systemName: "speaker.wave.3.fill")
                .accessibilityHidden(true)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var bottomRow: some View {
        HStack {
            if offersLyrics {
                panelToggle(.lyrics, symbol: "quote.bubble", onSymbol: "quote.bubble.fill", label: "Lyrics")
                    // Off for a song with none, once that is known.
                    .disabled(songHasNoLyrics)
            } else {
                // Its room kept, so AirPlay stays in the middle.
                Color.clear
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
            }
            Spacer()
            RoutePicker()
                .frame(width: 44, height: 44)
            Spacer()
            panelToggle(.queue, symbol: "list.bullet", onSymbol: "list.bullet", label: "Up Next")
        }
        .padding(.horizontal, Theme.Space.s)
        // The song playing asked of the server, so its button knows
        // (LyricsFinder: LRCLIB only once the lyrics open).
        .task(id: currentTrack?.id) {
            guard offersLyrics, let server = app.server else { return }
            LyricsFinder.shared.prefetchFromServer(currentTrack, server: server)
        }
        // The lyrics open on a song that turns out to have none: the
        // sleeve back.
        .onChange(of: songHasNoLyrics) {
            if songHasNoLyrics && panel == .lyrics { show(.cover) }
        }
    }

    private var songHasNoLyrics: Bool {
        LyricsFinder.shared.hasNone(currentTrack, online: settings.findLyricsOnline)
    }

    /// No Lyrics button where none could come: a server without lyrics of
    /// any kind (a Jellyfin before 10.9), with Find Lyrics Online off.
    private var offersLyrics: Bool {
        app.can(.lyrics) || settings.findLyricsOnline
    }

    /// Lyrics and Up Next take the record's place; a second tap gives it
    /// back. Plain glyphs: the one shown is white, the others grey.
    private func panelToggle(_ target: NowPlayingPanel, symbol: String, onSymbol: String,
                             label: LocalizedStringKey) -> some View {
        let isOn = panel == target
        return Button {
            show(isOn ? .cover : target)
        } label: {
            Image(systemName: isOn ? onSymbol : symbol)
                .font(.title3)
                .foregroundStyle(isOn ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(currentTrack == nil && !isOn)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// "Could not play …", for the five seconds the player keeps it.
    @ViewBuilder private var errorBanner: some View {
        if let message = player.errorMessage {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .desktopFont(Tokens.Size.fact13.size, weight: .semibold, phone: .footnote.weight(.semibold), wide: inRoom)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin)
                .padding(.vertical, Theme.Space.s)
                .background(Color.black.opacity(0.7))
                .padding(.top, 64)
                .transition(bannerTransition)
        }
    }

    private var bannerTransition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity)
    }

    // MARK: Closing

    private var dismissDrag: some Gesture {
        // Global: the view moves under the finger, so its own coordinates
        // would move with it.
        DragGesture(minimumDistance: 16, coordinateSpace: .global)
            .updating($isPulling) { _, pulling, _ in
                pulling = true
            }
            .onChanged { value in
                let down = value.translation.height
                if dragOffset == 0 {
                    // Down, and more down than sideways: a sideways swipe
                    // is not a close.
                    guard down > 0, down > abs(value.translation.width) else { return }
                }
                dragOffset = max(0, down)
            }
            .onEnded { value in
                if dragOffset > 0, value.translation.height > 140 || value.predictedEndTranslation.height > 480 {
                    close()
                } else {
                    settle()
                }
            }
    }

    private func close() {
        navigator.isNowPlayingPresented = false
    }

    /// Back up, for a pull that was not a close.
    private func settle() {
        withAnimation(reduceMotion ? .easeOut(duration: Tokens.Motion.standard) : .spring(response: 0.35, dampingFraction: 0.82)) {
            dragOffset = 0
        }
    }

    private func show(_ new: NowPlayingPanel) {
        withAnimation(reduceMotion ? .easeInOut(duration: Tokens.Motion.standard) : .spring(response: 0.45, dampingFraction: 0.86)) {
            panel = new
        }
    }

    // MARK: State

    private var currentTrack: Track? {
        player.currentTrack
    }

    private var playingStation: Station? {
        player.context?.station
    }

    /// The radio's station, while it is what plays: the radio has one and
    /// the queue is its. Not while a new station is still being tuned in
    /// over the old one's last song, nor when the radio has stopped and the
    /// queue still carries a station's name: the thumb would teach nothing,
    /// or the wrong station.
    private var radioStation: Station? {
        guard let station = radio.station, player.context?.station?.id == station.id else { return nil }
        return station
    }

    private var contextTitle: String? {
        guard let title = player.context?.title, !title.isEmpty else { return nil }
        return title
    }

    private var skipSize: CGFloat {
        min(skipGlyph, 44)
    }

    private var playSize: CGFloat {
        min(playGlyph, 64)
    }
}
