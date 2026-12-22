// The wide layout's bar under the window, on the iPad and the Mac, as
// Linux's (Linux/App/PlayerBar.swift) and the designer's spec (§2) have it:
// 88 tall, three zones from DesktopMeasures. The song at the left, the
// transport and where it is in the song in the window's middle, the panel's
// buttons and the sound at the right. Redrawn on Linux because the
// proportions were off: the middle is the window's middle, whatever the
// song's title.
//
// The same as Linux's, zone for zone, with
// Apple's own where it looks and works the same: SF Symbols, the system's
// AirPlay picker and volume. A flat ground one
// step up from the page and a hairline on top; over Now Playing's room the
// room's ground and dark, no hairline: the bar is its transport there.

import JukeboxKit
import SwiftUI

struct PlayerBar: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(RadioController.self) private var radio
    @Environment(LibraryStore.self) private var library
    @Environment(Navigator.self) private var navigator
    @Environment(AppModel.self) private var app
    @Environment(AppSettings.self) private var settings
    @Environment(PanelState.self) private var panel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    /// The bar's width, which sets its zones.
    @State private var width: CGFloat = 1024
    /// The pointer over the song: its ground lit, as Linux's tile.
    @State private var isSongHovered = false
    /// The pointer over the artist's or the station's link.
    @State private var isLinkHovered = false

    init() {}

    var body: some View {
        let inRoom = navigator.isNowPlayingPresented
        // Three zones in a row: the middle one a share of the row in the
        // row's own middle, the two outer ones what is left, half each
        // (DesktopMeasures, the same numbers as Linux's ThreeZones).
        let zones = DesktopMeasures.zones(width: Int(width))
        HStack(spacing: 0) {
            songZone
                .padding(.leading, Theme.Space.l)
                .frame(width: CGFloat(max(0, zones.start)), alignment: .leading)
            VStack(spacing: Theme.Space.s) {
                transport
                PlayerBarPosition()
            }
            .frame(width: CGFloat(zones.middle))
            tools
                .padding(.trailing, Theme.Space.l)
                .frame(width: CGFloat(max(0, zones.end)), alignment: .trailing)
        }
        .frame(maxWidth: .infinity)
        // 88 at the reader's usual text size. The lines' heights are
        // floors, not caps, so a larger size grows the bar rather than
        // laying the title over the artist.
        .frame(minHeight: 88)
        // The glyphs at Linux's 16 icons, not the Mac's body of 13.
        .desktopFont(Tokens.Size.body15.size)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            width = newWidth
        }
        .background {
            // Down under the iPad's home indicator too.
            Self.groundFor(inRoom: inRoom).ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            if !inRoom {
                Hairline(inset: 0)
            }
        }
        // Over the room always dark, as Now Playing is.
        .environment(\.colorScheme, inRoom ? .dark : colorScheme)
        // Held at xxLarge, as the mini player is, so the bar never takes
        // half an iPad's window. Last, so the glyphs' size above is held too.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// The bar's and the panel's ground: one step up from the page
    /// (Theme.raised), or over Now Playing's room the room's (#121110, with
    /// the scheme dark), no ground of their own, as Linux's `in-room` has it.
    static func groundFor(inRoom: Bool) -> Color {
        inRoom ? Theme.ground : Theme.raised
    }

    // MARK: The song

    @ViewBuilder private var songZone: some View {
        if let track = player.currentTrack {
            HStack(spacing: Theme.Space.l) {
                // The cover opens Full Player: a button under the song, as
                // wide as it, lit 8 past the cover and the words as Linux's
                // tile is. The title (its album), the artists and the
                // station's line are links of their own over it, not
                // inside it (NameLinks).
                HStack(spacing: Theme.Space.m) {
                    ArtworkView(track.artwork, size: 56, cornerRadius: Theme.Radius.artwork, sleeve: TitleSleeve.Words(track: track))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    // Linux's bar-title, 15 medium, 20 tall; then 4, and the
                    // lines of 13, 16 tall, 4 apart: three on a station make
                    // 60, within the bar's 64 between its paddings, and the
                    // bar stays 88.
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        Marquee(isActive: isSongHovered, onTap: openFullPlayer) {
                            TitleLink(track: track)
                        }
                        // A new song, a new line: no slide in flight carries over.
                        .id(track.id)
                        .desktopFont(Tokens.Size.body15.size, weight: .medium)
                        .lineLimit(1)
                        .frame(minHeight: 20)
                        VStack(alignment: .leading, spacing: Theme.Space.xs) {
                            lines(track)
                        }
                        .desktopFont(Tokens.Size.fact13.size)
                        .lineLimit(1)
                    }
                    // One fixed width, as Linux's: the heart and the middle
                    // stay put from song to song; a longer line fades at the
                    // edge and slides under the pointer (Marquee).
                    .frame(width: 232, alignment: .leading)
                    .environment(\.nameLinkHover, $isLinkHovered)
                }
                .padding(Theme.Space.s)
                .background {
                    Button(action: openFullPlayer) {
                        // Concentric with the cover's 6, 8 past it: 14.
                        RoundedRectangle(cornerRadius: Tokens.Radius.tileHover)
                            // Dark over a link, as Linux's: that is its own target.
                            .fill(Color.primary.opacity(isSongHovered && !isLinkHovered ? 0.07 : 0))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    // "Full Player" for the screen the cover opens.
                    .help("Full Player")
                    // A hand over the song may open the room: its sleeve's
                    // cover and colour fetched now, as Linux draws its sleeve
                    // on hover.
                    .onHover { inside in
                        isSongHovered = inside
                        if inside { prefetchRoom(track) }
                    }
                    .accessibilityIdentifier("bar.song")
                    .accessibilityLabel(spokenTitle(track))
                    .accessibilityHint("Opens Full Player")
                }
                .padding(-Theme.Space.s)
                // Go to Album, Go to Artist, Start Radio, the heart: the
                // song's own menu, as a right-click on Linux's bar; on a
                // station its lessons first.
                .contextMenu {
                    TrackMenu(track: track, isPlaying: true)
                }

                // Not This on a station, then the heart, 4 apart.
                HStack(spacing: Theme.Space.xs) {
                    if player.context?.station != nil {
                        notThisButton(track)
                    }
                    heartButton(track)
                }
            }
        }
    }

    /// Under the title, 16 each: the artist; on a station, a line of its own
    /// with the station after its mark in the accent;
    /// the player's error while it keeps it, as the mini player shows it, or
    /// a song that does not play reads as a broken button.
    ///
    /// Each artist's name opens the artist, when the library knows
    /// them; else the name stays words of the song (ArtistWords). The
    /// station's name shows the panel on Now Playing, what the station
    /// plays next, and never closes it.
    @ViewBuilder private func lines(_ track: Track) -> some View {
        if let error = player.errorMessage {
            HStack(spacing: Theme.Space.xs) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(verbatim: error)
            }
            .foregroundStyle(.secondary)
            .frame(minHeight: 16)
            .allowsHitTesting(false)
        } else {
            if !track.artistLine.isEmpty {
                // "Lossless" after the name, outside its link (ArtistLine),
                // whole: the names fade before it.
                ArtistLine {
                    Marquee(isActive: isSongHovered, onTap: openFullPlayer) {
                        ArtistWords(track: track)
                    }
                    .id(track.id)
                    .frame(minHeight: 16)
                }
                .foregroundStyle(.secondary)
                .frame(minHeight: 16)
            }
            if let station = player.context?.station {
                Marquee(isActive: isSongHovered, onTap: openFullPlayer) {
                    BarLink(help: "Now Playing", isAnyHovered: $isLinkHovered) {
                        panel.show(.upNext)
                    } label: {
                        HStack(spacing: Theme.Space.xs) {
                            ArchMark(size: 12, style: .template)
                            Text(station.title)
                        }
                        .foregroundStyle(Theme.accent)
                    }
                    .accessibilityLabel(station.title)
                    .accessibilityHint("Shows Now Playing")
                }
                .id(track.id)
            }
        }
    }

    private func openFullPlayer() {
        navigator.isNowPlayingPresented = true
    }

    /// The room's cover at about its sleeve's size (0.62 of a window's
    /// height, some 560 points) and at the 120 pixels its colour is taken
    /// from (NowPlayingGround), into ImagePipeline's cache.
    private func prefetchRoom(_ track: Track) {
        guard let artwork = track.artwork, let server = app.server else { return }
        let pixels = ImagePipeline.bucket(Int(560 * displayScale))
        let sleeve = server.artworkURL(artwork, maxPixelSize: pixels)
        let tone = server.artworkURL(artwork, maxPixelSize: 120)
        Task {
            _ = await ImagePipeline.shared.image(for: sleeve, maxPixelSize: pixels)
            _ = await ImagePipeline.shared.averageColor(for: tone)
        }
    }

    private func spokenTitle(_ track: Track) -> String {
        if let station = player.context?.station {
            return "\(track.name), \(station.title)"
        }
        let lossless = player.playsLossless ? ", \(String(localized: "Lossless"))" : ""
        return track.artistLine.isEmpty ? track.name : "\(track.name), \(track.artistLine)\(lossless)"
    }

    /// Less like this: skips the song and keeps it, and songs like it, off
    /// the station. Tapped again, taken back.
    private func notThisButton(_ track: Track) -> some View {
        let disliked = radio.disliked.contains(track.id)
        return Button {
            radio.dislike(track)
        } label: {
            Image(systemName: disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                // Given, in the accent, as Linux's; else in full, as its.
                .foregroundStyle(disliked ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(HierarchicalShapeStyle.primary))
                .frame(width: 32, height: 32)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(ServerWords.notThis)
        .accessibilityLabel(ServerWords.notThis)
        .accessibilityHint("Skips this song and plays less like it")
        .accessibilityAddTraits(disliked ? .isSelected : [])
    }

    /// The heart, in the accent when given. Given on a station it teaches
    /// the station too, as Now Playing's does.
    private func heartButton(_ track: Track) -> some View {
        let favorite = library.isFavorite(.track(track.id))
        return Button {
            let turningOn = !library.isFavorite(.track(track.id))
            // like() toggles: a song already thumbed up would lose its thumb.
            if turningOn, let station = radio.station, player.context?.station?.id == station.id,
               !radio.liked.contains(track.id) {
                radio.like(track)
            }
            Task { await library.toggleFavorite(.track(track.id)) }
        } label: {
            Image(systemName: favorite ? "heart.fill" : "heart")
                .foregroundStyle(favorite ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(HierarchicalShapeStyle.primary))
                .frame(width: 32, height: 32)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(favorite ? "Undo Favorite" : "Favorite")
        .accessibilityLabel(favorite ? "Undo Favorite" : "Favorite")
    }

    // MARK: The transport

    /// Shuffle, previous, play, next, repeat: shuffle and repeat flank the
    /// transport, as every desktop player has them. Play in
    /// a faint circle, as Linux's, never the accent: the page's Play is the
    /// one filled button.
    private var transport: some View {
        let onStation = player.context?.isRadio == true
        return HStack(spacing: Theme.Space.l) {
            modeButton(symbol: "shuffle", isOn: player.isShuffled, label: String(localized: "Shuffle"),
                       onStation: onStation) {
                player.toggleShuffle()
            }
            transportButton("backward.end.fill", label: "Previous", size: 32) { player.previous() }
            transportButton(player.isPlaying ? "pause.fill" : "play.fill",
                            label: player.isPlaying ? "Pause" : "Play", size: 40, font: 17) {
                player.togglePlayPause()
            }
            .background(Color.primary.opacity(0.1), in: .circle)
            transportButton("forward.end.fill", label: "Next", size: 32) { player.next() }
            modeButton(symbol: player.repeatMode == .one ? "repeat.1" : "repeat", isOn: player.repeatMode != .off,
                       label: repeatLabel, onStation: onStation) {
                player.cycleRepeat()
            }
        }
        .disabled(!player.hasTrack)
    }

    private func transportButton(_ symbol: String, label: LocalizedStringKey, size: CGFloat, font: CGFloat = 15,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .desktopFont(font)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// Shuffle or repeat: quieter than the transport until on, then in the
    /// accent. A station chooses its own order, so there they rest, dimmed.
    private func modeButton(symbol: String, isOn: Bool, label: String, onStation: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .foregroundStyle(isOn && !onStation ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(HierarchicalShapeStyle.secondary))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 32, height: 32)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(onStation)
        .help(onStation ? "The station chooses the order" : label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var repeatLabel: String {
        switch player.repeatMode {
        case .off: String(localized: "Repeat")
        case .all: String(localized: "Repeat All")
        case .one: String(localized: "Repeat One")
        }
    }

    // MARK: The tools

    /// Lyrics and Up Next, which open the panel (PanelState), then AirPlay
    /// and the volume.
    private var tools: some View {
        HStack(spacing: Theme.Space.s) {
            // The one sign of Private Listening, so it is not forgotten.
            PrivateListeningSign()
            // Only where there are lyrics to be had (the server's, or
            // LRCLIB's when Settings allow it), as on the iPhone.
            if app.can(.lyrics) || settings.findLyricsOnline {
                panelButton(.lyrics, symbol: "quote.bubble", label: "Lyrics", id: "bar.lyrics")
                    // Off for a song with none, once that is known. The
                    // song playing is asked of the
                    // server here, so the button knows (LyricsFinder:
                    // LRCLIB only once the lyrics open).
                    .disabled(LyricsFinder.shared.hasNone(player.currentTrack, online: settings.findLyricsOnline))
                    .task(id: player.currentTrack?.id) {
                        guard let server = app.server else { return }
                        LyricsFinder.shared.prefetchFromServer(player.currentTrack, server: server)
                    }
            }
            // The panel is Now Playing, not Up Next.
            panelButton(.upNext, symbol: "list.bullet", label: "Now Playing", id: "bar.upNext")
            RoutePicker(followsAppearance: true)
                .frame(width: 32, height: 32)
                .padding(.leading, Theme.Space.l)
            HStack(spacing: Theme.Space.s) {
                Image(systemName: player.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .desktopFont(Tokens.Size.fact13.size)
                    .accessibilityHidden(true)
                VolumeControl(followsAppearance: true)
                    .controlSize(.mini)
                    .frame(width: 96, height: 32)
            }
        }
    }

    /// One of the panel's buttons: lit while the panel shows its content,
    /// as a pressed toggle on Linux (the glyph in the accent on a faint fill
    /// of it); pressed then, it closes the panel.
    private func panelButton(_ content: PanelState.Content, symbol: String, label: LocalizedStringKey,
                             id: String) -> some View {
        let isLit = panel.isShown && panel.content == content
        return Button {
            panel.toggle(content)
        } label: {
            Image(systemName: symbol)
                .foregroundStyle(isLit ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(HierarchicalShapeStyle.primary))
                .frame(width: 32, height: 32)
                .background(isLit ? Theme.accent.opacity(0.15) : Color.clear, in: .rect(cornerRadius: Theme.Space.s))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityIdentifier(id)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isLit ? .isSelected : [])
    }
}

/// Words in the bar's song that go somewhere (the artist, the station): a
/// plain button of one line of 16, underlined under the pointer as a link
/// is, as Linux's `bar-link`.
private struct BarLink<Label: View>: View {
    let help: LocalizedStringKey
    /// The bar's: the song's ground goes dark over a link.
    @Binding var isAnyHovered: Bool
    let action: () -> Void
    let label: Label
    @State private var isHovered = false

    init(help: LocalizedStringKey, isAnyHovered: Binding<Bool>, action: @escaping () -> Void,
         @ViewBuilder label: () -> Label) {
        self.help = help
        _isAnyHovered = isAnyHovered
        self.action = action
        self.label = label()
    }

    var body: some View {
        Button(action: action) {
            label
                .underline(isHovered)
                .frame(minHeight: 16)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { inside in
            isHovered = inside
            isAnyHovered = inside
        }
    }
}

/// A line of the bar's song too long for its column fades out over the
/// column's last 16 points; under the pointer it slides left at a
/// calm pace until its end shows, rests a second there and slides back,
/// again and again while the pointer stays. A line that fits never moves,
/// and under Reduce Motion nothing moves. Linux's is marquee.c, at the
/// same pace.
private struct Marquee<Content: View>: View {
    let isActive: Bool
    /// A click on its words that is not a link's: what the song's own
    /// button does, as the line, clipped, stands over it.
    let onTap: () -> Void
    let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The words' whole width, and the width the column leaves them.
    @State private var whole: CGFloat = 0
    @State private var shown: CGFloat = 0
    @State private var offset: CGFloat = 0
    @State private var isLeftCut = false
    @State private var isAtEnd = false

    private static var fade: CGFloat { 16 }
    private var overflow: CGFloat { max(0, whole - shown) }

    // Spelled out: the private state would make the memberwise one private.
    init(isActive: Bool, onTap: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.isActive = isActive
        self.onTap = onTap
        self.content = content()
    }

    var body: some View {
        let motion = MarqueeMotion(moves: isActive && !reduceMotion && overflow > 0, overflow: overflow)
        return content
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { whole = $0 }
            .offset(x: -offset)
            // As wide as its words, down to what the column leaves.
            .frame(minWidth: 0, idealWidth: whole, maxWidth: whole, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { shown = $0 }
            .clipped()
            .mask { edges }
            // Clipped for the pointer too: the hidden words are no target.
            .contentShape(.rect)
            .onTapGesture(perform: onTap)
            .task(id: motion) {
                await move(motion)
            }
    }

    /// Opaque where the words show, clear at an edge that cuts them.
    private var edges: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .overlay(Color.black.opacity(isLeftCut ? 0 : 1))
                .frame(width: Self.fade)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .overlay(Color.black.opacity(overflow > 0 && !isAtEnd ? 0 : 1))
                .frame(width: Self.fade)
        }
    }

    /// Half a second, then 30 points a second to the end, a second there,
    /// back at three times the pace, a second at the start; again while it
    /// moves. Stopped, back to the start in 0.3 s.
    private func move(_ motion: MarqueeMotion) async {
        guard motion.moves else {
            withAnimation(.easeInOut(duration: 0.3)) {
                offset = 0
                isLeftCut = false
                isAtEnd = false
            }
            return
        }
        let ahead = Double(motion.overflow) / 30
        let back = max(0.4, Double(motion.overflow) / 90)
        var rest = 0.5
        do {
            while true {
                try await Task.sleep(for: .seconds(rest))
                withAnimation(.linear(duration: ahead)) { offset = motion.overflow }
                withAnimation(.easeInOut(duration: 0.3)) { isLeftCut = true }
                try await Task.sleep(for: .seconds(ahead))
                withAnimation(.easeInOut(duration: 0.3)) { isAtEnd = true }
                try await Task.sleep(for: .seconds(1))
                withAnimation(.easeInOut(duration: back)) { offset = 0 }
                withAnimation(.easeInOut(duration: 0.3)) { isAtEnd = false }
                try await Task.sleep(for: .seconds(back))
                withAnimation(.easeInOut(duration: 0.3)) { isLeftCut = false }
                rest = 1
            }
        } catch {}
    }
}

/// What a bar line's motion depends on: the pointer coming or going, or a
/// new overflow, starts it over.
nonisolated private struct MarqueeMotion: Hashable {
    let moves: Bool
    let overflow: CGFloat
}

/// Where the song is: the time heard, a Slider, the song's length. Apart
/// from the bar, as the clock ticks twice a second and the rest of the bar
/// changes only with the song. A drag seeks once, when it lets go.
private struct PlayerBarPosition: View {
    @Environment(AudioPlayer.self) private var player
    /// Where the hand holds it, while it does.
    @State private var held: TimeInterval?
    @State private var isEditing = false

    var body: some View {
        let duration = player.duration
        let shown = held ?? min(player.elapsed, duration)
        HStack(spacing: Theme.Space.s) {
            Text(duration > 0 ? shown.clock : "--:--")
                .frame(width: 40, alignment: .trailing)
            // Linux's line, its knob only under the pointer.
            LineSlider(value: Binding(get: { shown }, set: { value in
                held = value
                // A step without a hand on it (the keys, VoiceOver) seeks at once.
                if !isEditing {
                    player.seek(to: value)
                    held = nil
                }
            }), range: 0...max(1, duration), onEditingChanged: { editing in
                isEditing = editing
                guard !editing else { return }
                if let held { player.seek(to: held) }
                held = nil
            })
            .disabled(duration <= 0)
            .accessibilityLabel("Position")
            .accessibilityValue(duration > 0 ? String(localized: "\(shown.clock) of \(duration.clock)") : "")
            Text(duration > 0 ? duration.clock : "--:--")
                .frame(width: 40, alignment: .leading)
        }
        .desktopFont(Tokens.Size.fact13.size)
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }
}
