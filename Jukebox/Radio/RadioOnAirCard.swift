// The station on the air, at the top of the Radio tab, as sketch D drew it:
// the screen's one small label, "On air";
// the station's art, the one lit thing on the page; its name in the serif;
// the song; the dial from Familiar to Adventurous; Pause and Stop as words;
// the thumbs as plain glyphs. On the ground, no card: "a card in a card,
// pill buttons with icon and label, a slogan under every station" were what
// sketch D took away. The dial is AppSettings.adventurousness itself, so it
// is where it was left for the next station too; moving it chooses the
// songs ahead again once it rests (RadioController.adventurousnessChanged),
// never the one playing.

import JukeboxKit
import SwiftUI

struct RadioOnAirCard: View {
    let station: Station
    let measures: HomeMeasures

    @Environment(RadioController.self) private var radio
    @Environment(AudioPlayer.self) private var player
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(station: Station, measures: HomeMeasures) {
        self.station = station
        self.measures = measures
    }

    var body: some View {
        if measures.isWide {
            wide
        } else {
            compact
        }
    }

    /// As Linux's (spec §5): the art 176, lit; beside it, in the middle of
    /// its height, "On air", the name in the serif at 32, the song, and 16
    /// under them Pause, the page's one filled button, and Stop the same
    /// size (PagePlayButtons). The dial is in Up next and the thumbs are
    /// the bar's: the music comes first.
    private var wide: some View {
        HStack(alignment: .center, spacing: Theme.Space.xl) {
            Button {
                navigator.isNowPlayingPresented = true
            } label: {
                StationArtwork(station: station, size: Self.wideArt)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(station.title))
            .accessibilityHint("Shows Full Player")

            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Eyebrow("On air")
                Text(station.title)
                    .desktopFont(Tokens.Size.heroTitle.size, design: .serif)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                // When it started, as Linux's; the song where that is not
                // known.
                Group {
                    if radio.isStarting {
                        Text("Choosing the first songs…")
                    } else if let started = StationClock.shared.started(station) {
                        Text(verbatim: started)
                    } else if let track = player.currentTrack {
                        Text(verbatim: [track.name, track.artistLine].filter { !$0.isEmpty }.joined(separator: " · "))
                    }
                }
                .desktopFont(Tokens.Size.fact13.size)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                HStack(spacing: Theme.Space.l) {
                    Button {
                        player.togglePlayPause()
                    } label: {
                        Text(player.isPlaying ? "Pause" : "Play")
                    }
                    .buttonStyle(.action)
                    .disabled(radio.isStarting)
                    Button {
                        // The station first, so the song that stops is not
                        // taken as a skip; then the music.
                        radio.stop()
                        player.stop()
                    } label: {
                        Text("Stop")
                    }
                    .buttonStyle(.quietAction)
                }
                .padding(.top, Theme.Space.m)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The station on air's art on a wide page (spec §8).
    private static let wideArt: CGFloat = 176

    private var compact: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Button {
                navigator.isNowPlayingPresented = true
            } label: {
                header
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(navigator.isWide ? Text("Shows Full Player") : Text("Shows Now Playing"))

            RadioDial()
                .padding(.top, Theme.Space.s)

            // The screen's one filled button and its twin, as on the wide
            // card and the station page (tells.md 6), the app's usual
            // buttons.
            HStack(spacing: Theme.Space.m) {
                Button {
                    player.togglePlayPause()
                } label: {
                    Text(player.isPlaying ? "Pause" : "Play")
                }
                .buttonStyle(.action)
                .disabled(radio.isStarting)
                Button {
                    // The station first, so the song that stops is not taken
                    // as a skip; then the music.
                    radio.stop()
                    player.stop()
                } label: {
                    Text("Stop")
                }
                .buttonStyle(.quietAction)
                Spacer(minLength: 0)
                if let track = player.currentTrack {
                    RadioThumbs(track: track)
                }
            }
        }
    }

    /// The art and the words beside it; above them at the largest sizes.
    private var header: some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.m))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Space.l))
        return layout {
            StationArtwork(station: station, size: 120)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Eyebrow("On air")
                Text(station.title)
                    .font(.serif(.title))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .padding(.bottom, Theme.Space.xs)
                trackLines
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var trackLines: some View {
        if radio.isStarting {
            Text("Choosing the first songs…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else if let track = player.currentTrack {
            Text(track.name)
                .foregroundStyle(.primary)
                .lineLimit(1)
            if !track.artistLine.isEmpty {
                Text(track.artistLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

/// When the station on the air began, for a wide page's "Started at
/// 11:46", as Linux's (RadioPage.started). WideShell follows the radio from
/// the window's start.
/// ponytail: kept in memory from the first time it is seen on air, as
/// Linux's; one restored at launch has started at the launch.
@Observable
final class StationClock {
    static let shared = StationClock()

    private var start: (id: String, date: Date)?

    func follow(_ id: String?) {
        if id != start?.id { start = id.map { ($0, Date()) } }
    }

    func started(_ station: Station) -> String? {
        guard let start, start.id == station.id else { return nil }
        return String(localized: "Started at \(start.date.formatted(date: .omitted, time: .shortened))")
    }
}

/// Thumbs down and up for the song on the air, as plain glyphs: a thumbs
/// down skips it and plays less like it, a thumbs up plays more like it
/// (RadioController). The one given is filled, the thumbs up in the accent.
struct RadioThumbs: View {
    let track: Track

    @Environment(RadioController.self) private var radio

    init(track: Track) {
        self.track = track
    }

    var body: some View {
        let liked = radio.liked.contains(track.id)
        let disliked = radio.disliked.contains(track.id)
        HStack(spacing: Theme.Space.s) {
            Button {
                radio.dislike(track)
            } label: {
                Image(systemName: disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                    .font(.title3)
                    .foregroundStyle(disliked ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
                    .symbolEffect(.bounce, value: disliked)
                    // At least 44, and as large as Larger Text makes the glyph.
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ServerWords.notThis)
            .accessibilityHint("Skips this song and plays less like it")
            .accessibilityAddTraits(disliked ? .isSelected : [])

            Button {
                radio.like(track)
            } label: {
                Image(systemName: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .font(.title3)
                    // The tint: the app's accent here, the cover's on Now Playing.
                    .foregroundStyle(liked ? AnyShapeStyle(.tint) : AnyShapeStyle(HierarchicalShapeStyle.secondary))
                    .symbolEffect(.bounce, value: liked)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Like")
            .accessibilityHint("Plays more like this song")
            .accessibilityAddTraits(liked ? .isSelected : [])
        }
    }
}

/// The radio's dial, wherever it is (the Radio tab, a station's page, Now
/// Playing): the system Slider in the tint, and under its two ends
/// "Familiar" and "Adventurous" — nothing else. Sketch D took away the
/// dial's ticks, numbers, phrases and caption: the ends say what it does.
/// A drag sends every step; the radio is told when it ends. Steps that come
/// without a drag (VoiceOver's swipes) are told as they come.
struct RadioDial: View {
    /// Told when a drag starts and ends: a station's page waits for the
    /// dial to rest before it chooses its list again.
    private let onDragging: (Bool) -> Void

    @Environment(RadioController.self) private var radio
    @Environment(AppSettings.self) private var settings
    @Environment(\.isWide) private var isWide
    @State private var isDragging = false

    init(onDragging: @escaping (Bool) -> Void = { _ in }) {
        self.onDragging = onDragging
    }

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: isWide ? Theme.Space.s : Theme.Space.xs) {
            Group {
                if isWide {
                    // Linux's dial in the panel: its line, the knob always.
                    LineSlider(value: $settings.adventurousness, range: 0...1, alwaysShowsKnob: true,
                               onEditingChanged: edited)
                } else {
                    Slider(value: $settings.adventurousness, in: 0...1, onEditingChanged: edited)
                }
            }
            // The tint around it: Copper or Glow on the Radio tab and a
            // station's page (the app's own), the cover's colour on Now
            // Playing.
            .accessibilityLabel("Adventurousness")
            .accessibilityValue(Self.spoken(settings.adventurousness))
            HStack {
                Text("Familiar")
                Spacer()
                Text("Adventurous")
            }
            .desktopFont(Tokens.Size.fact13.size, phone: .subheadline)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
        .onChange(of: settings.adventurousness) { _, _ in
            if !isDragging { radio.adventurousnessChanged() }
        }
    }

    private func edited(_ editing: Bool) {
        isDragging = editing
        onDragging(editing)
        if !editing {
            radio.adventurousnessChanged()
            Stats.track(.dialChanged, ["value": Stats.dial(settings.adventurousness)])
        }
    }

    /// Where it stands, for VoiceOver, which cannot see the thumb: as
    /// Settings' dial says it.
    static func spoken(_ value: Double) -> Text {
        if value < 0.25 { return Text("Familiar") }
        if value < 0.5 { return Text("Mostly familiar") }
        if value < 0.75 { return Text("Somewhat adventurous") }
        return Text("Adventurous")
    }
}
