// The Mac's mini player: a small window of the song and its transport that
// stays above the others while you work, as Music's MiniPlayer and Amperfy
// 2.1.1's (features.md). Opened from Window › Mini Player (⌥⌘M), no
// button anywhere else, so the window does not fill up with buttons.
// Linux's is the
// primary menu's Mini Player (Linux/App/Extras.swift), the same parts. The
// iPhone and the iPad have none: their mini player is the bar.

#if os(macOS)
import JukeboxKit
import SwiftUI

struct MacMiniPlayer: View {
    @Environment(AudioPlayer.self) private var player

    var body: some View {
        let track = player.currentTrack
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            HStack(spacing: Theme.Space.m) {
                ArtworkView(track?.artwork, size: 64, cornerRadius: Theme.Radius.artwork, sleeve: track.map(TitleSleeve.Words.init(track:)))
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(track?.name ?? String(localized: "Nothing playing"))
                        .desktopFont(Tokens.Size.body15.size, weight: .medium)
                        .lineLimit(1)
                    // "Lossless" after the artist, as in the bar (ArtistLine).
                    ArtistLine {
                        Text(track?.artistLine ?? "")
                            .lineLimit(1)
                    }
                    .desktopFont(Tokens.Size.fact13.size)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: Theme.Space.l) {
                Spacer()
                Button("Previous", systemImage: "backward.fill") { player.previous() }
                Button(player.isPlaying ? "Pause" : "Play",
                       systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.togglePlayPause() }
                    .font(.title2)
                Button("Next", systemImage: "forward.fill") { player.next() }
                Spacer()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .disabled(track == nil)
            MacMiniPlayerPosition()
        }
        .padding(Theme.Space.l)
        .frame(width: 360)
        .background(Theme.ground)
    }
}

/// Where the song is, from the player's `elapsed`: `position` asks the
/// engine and tells no view when it moves. A view of its own, as the clock
/// ticks twice a second and the rest changes only with the song.
private struct MacMiniPlayerPosition: View {
    @Environment(AudioPlayer.self) private var player

    var body: some View {
        let duration = player.duration
        let shown = min(max(0, player.elapsed), duration)
        ProgressView(value: duration > 0 ? shown / duration : 0)
            .accessibilityLabel("Position")
            .accessibilityValue(duration > 0 ? String(localized: "\(shown.clock) of \(duration.clock)") : "")
    }
}
#endif
