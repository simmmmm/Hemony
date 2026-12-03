// The lyrics, in Now Playing's cover place: the server's (Jellyfin 10.9 and
// later, and Navidrome, read them from the files and from .lrc files beside
// them), and
// when it has none, LRCLIB's (LyricsFinder), with a line under them saying
// so. Synced lyrics follow the song as Music's do: the line being sung
// bright, the others dim, the view keeping it in sight, a tap on a line
// playing from there. Unsynced lyrics are the text, to read along.
//
// In the iPad's and the Mac's panel (`inPanel`) they read as Linux's
// (Linux/App/Panel.swift, the designer's spec §3): smaller and closer
// together, the other lines at 40 %,
// where they came from always under them, and a quiet line where there are
// none rather than a status page.

import JukeboxKit
import SwiftUI

struct LyricsView: View {
    @Environment(AppModel.self) private var app
    @Environment(AudioPlayer.self) private var player
    @Environment(AppSettings.self) private var settings

    private enum Content: Equatable {
        case loading
        case lyrics(Lyrics, fromLRCLIB: Bool)
        case instrumental
        case unavailable
        case failed(server: Bool)
    }

    /// The wide layout's panel, rather than Now Playing's cover place.
    private let inPanel: Bool

    @State private var content: Content = .loading

    init(inPanel: Bool = false) {
        self.inPanel = inPanel
    }

    var body: some View {
        Group {
            switch content {
            case .loading:
                if inPanel {
                    // Nothing for the moment it takes, as on Linux.
                    Color.clear
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            case let .lyrics(lyrics, fromLRCLIB):
                if lyrics.isSynced {
                    LyricsSyncedLines(lyrics: lyrics, credit: credit(fromLRCLIB: fromLRCLIB), inPanel: inPanel)
                } else {
                    LyricsPlainText(lines: lyrics.lines, credit: credit(fromLRCLIB: fromLRCLIB), inPanel: inPanel)
                }
            // None: nothing here, as the Lyrics button goes off and Now
            // Playing or Up Next takes its place again.
            case .instrumental, .unavailable:
                Color.clear
            // A lookup that failed: Linux's quiet line, not a status page.
            case let .failed(server):
                quiet(failedDescription(server: server))
            }
        }
        // Settings, where LRCLIB is turned on and off, cannot open over Now
        // Playing, so the song alone says when to ask again.
        .task(id: player.currentTrack?.id) {
            await load(player.currentTrack)
        }
        // Each time the panel opens (Stats); the songs' answers in `show`.
        .countsScreen("lyrics")
    }

    /// Under the lyrics: LRCLIB's, whose listeners wrote them; in the panel
    /// the server's too ("Lyrics from Jellyfin").
    private func credit(fromLRCLIB: Bool) -> String? {
        if fromLRCLIB { return "LRCLIB" }
        return inPanel ? app.serverKindName : nil
    }

    /// The line where there are no lyrics: quiet, at the top.
    private func quiet(_ text: Text) -> some View {
        text
            // Linux's lyrics-quiet, 15; the iPhone's own size there.
            .desktopFont(Tokens.Size.body15.size, phone: .subheadline, wide: inPanel)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(Theme.Space.xl)
    }

    private func failedDescription(server: Bool) -> Text {
        if server {
            return Text("The lyrics could not be loaded from the server.")
        }
        return Text("The lyrics could not be loaded from LRCLIB.")
    }

    private func load(_ track: Track?) async {
        guard let track, let server = app.server else {
            content = .unavailable
            return
        }
        let online = settings.findLyricsOnline
        let finder = LyricsFinder.shared
        if let known = finder.known(track, server: server, online: online) {
            show(known)
        } else {
            content = .loading
            let answer = await finder.lyrics(for: track, server: server, online: online)
            guard !Task.isCancelled else { return }
            show(answer)
        }
        // While the lyrics are open, the next song's too, so they are there
        // the moment it starts. While they are closed only the song playing
        // is asked, for its Lyrics button (LyricsFinder).
        guard !Task.isCancelled else { return }
        finder.prefetch(player.upNext.first?.track, server: server, online: online)
    }

    private func show(_ answer: LyricsAnswer) {
        // Where a song's lyrics came from, and whether timed (Stats).
        Stats.track(.lyricsShown, Stats.lyrics(answer))
        switch answer {
        case let .lyrics(lyrics, fromLRCLIB):
            content = .lyrics(lyrics, fromLRCLIB: fromLRCLIB)
        case .instrumental:
            content = .instrumental
        case .notFound:
            content = .unavailable
        case let .failed(server):
            content = .failed(server: server)
        }
    }
}

/// Under the lyrics: where they are from ("LRCLIB", "Jellyfin").
private struct LyricsCredit: View {
    let source: String
    let inPanel: Bool

    init(_ source: String, inPanel: Bool) {
        self.source = source
        self.inPanel = inPanel
    }

    var body: some View {
        Text("Lyrics from \(source)")
            .desktopFont(Tokens.Size.fact13.size, phone: .footnote, wide: inPanel)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Timed lines: the one being sung bright, the view keeping it a third of
/// the way down, a tap on a line playing from there.
private struct LyricsSyncedLines: View {
    let lyrics: Lyrics
    /// Where they are from, under the last line; nil for none.
    let credit: String?
    let inPanel: Bool

    @Environment(AudioPlayer.self) private var player

    init(lyrics: Lyrics, credit: String?, inPanel: Bool) {
        self.lyrics = lyrics
        self.credit = credit
        self.inPanel = inPanel
    }

    var body: some View {
        // The line sung (JukeboxKit's, as Linux's panel has it), read in a
        // body of its own: the time ticks twice a second, the line changes
        // a few times a minute, and only then are the lines built again.
        LyricsLinesAt(lyrics: lyrics, credit: credit, inPanel: inPanel,
                      current: lyrics.lineIndex(at: player.elapsed))
    }
}

/// The timed lyrics with the line sung (`current`) lit.
private struct LyricsLinesAt: View {
    let lyrics: Lyrics
    let credit: String?
    let inPanel: Bool
    let current: Int?

    @Environment(AudioPlayer.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(lyrics: Lyrics, credit: String?, inPanel: Bool, current: Int?) {
        self.lyrics = lyrics
        self.credit = credit
        self.inPanel = inPanel
        self.current = current
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // In the panel 20 between lines, as Linux's: closer than
                // Now Playing's 24.
                VStack(alignment: .leading, spacing: inPanel ? Theme.Space.l + Theme.Space.xs : Theme.Space.xl) {
                    ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                        lineButton(line, isCurrent: index == current)
                            .id(index)
                    }
                    if let credit {
                        LyricsCredit(credit, inPanel: inPanel)
                    }
                }
                .padding(.horizontal, Theme.Space.xl)
                // Room above the first line and below the last, so either
                // can come to the reading place; in the panel 24, as
                // Linux's, the first lines right under its head.
                .padding(.vertical, inPanel ? Theme.Space.xl : 120)
            }
            .scrollIndicators(.hidden)
            .onChange(of: current, initial: true) { _, line in
                guard let line else { return }
                if reduceMotion {
                    proxy.scrollTo(line, anchor: Self.readingPlace)
                } else {
                    withAnimation(.easeInOut(duration: Tokens.Motion.scene)) {
                        proxy.scrollTo(line, anchor: Self.readingPlace)
                    }
                }
            }
        }
        .mask {
            LyricsEdgeFade(isFlat: inPanel)
        }
    }

    /// A third of the way down: what is sung next stays in view under it.
    private static let readingPlace = UnitPoint(x: 0.5, y: 0.33)

    private func lineButton(_ line: Lyrics.Line, isCurrent: Bool) -> some View {
        Button {
            guard let start = line.start else { return }
            player.seek(to: start)
            if !player.isPlaying { player.resume() }
        } label: {
            // An empty line is an instrumental break; Music shows it as a beat.
            Text(line.text.isEmpty ? "♪" : line.text)
                // The panel's as Linux's (600, 18 on 24), the line sung in
                // full and the rest at 40 %.
                .desktopFont(Tokens.Size.brandName.size, weight: .semibold, phone: .title.bold(), wide: inPanel)
                .modifier(LinuxLyricLine(isOn: inPanel))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(lineStyle(isCurrent: isCurrent))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: Tokens.Motion.slow), value: isCurrent)
        .accessibilityHint("Plays from this line")
    }

    private func lineStyle(isCurrent: Bool) -> AnyShapeStyle {
        if isCurrent { return AnyShapeStyle(HierarchicalShapeStyle.primary) }
        return inPanel ? AnyShapeStyle(Color.primary.opacity(0.4)) : AnyShapeStyle(HierarchicalShapeStyle.tertiary)
    }
}

/// Untimed lyrics: the words, to read along.
private struct LyricsPlainText: View {
    let lines: [Lyrics.Line]
    /// Where they are from, under the words; nil for none.
    let credit: String?
    let inPanel: Bool

    init(lines: [Lyrics.Line], credit: String?, inPanel: Bool) {
        self.lines = lines
        self.credit = credit
        self.inPanel = inPanel
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                if inPanel {
                    // The panel's as its timed lines, each apart (Linux's).
                    VStack(alignment: .leading, spacing: Theme.Space.l + Theme.Space.xs) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line.text.isEmpty ? "♪" : line.text)
                                .desktopFont(Tokens.Size.brandName.size, weight: .semibold)
                                .modifier(LinuxLyricLine(isOn: true))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                } else {
                    Text(lines.map(\.text).joined(separator: "\n"))
                        .font(.title3.weight(.semibold))
                        .lineSpacing(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                if let credit {
                    LyricsCredit(credit, inPanel: inPanel)
                }
            }
            .padding(.horizontal, Theme.Space.xl)
            // In the panel 24 all round, as Linux's, and no fade.
            .padding(.top, inPanel ? Theme.Space.xl : Theme.Space.xxl)
            // Past the edge's fade, so the credit can be read at the end.
            .padding(.bottom, inPanel ? Theme.Space.xl : credit != nil ? Theme.Space.xxl * 2 : Theme.Space.xxl)
        }
        .scrollIndicators(.hidden)
        .mask {
            LyricsEdgeFade(isFlat: inPanel)
        }
    }
}

/// A lyric line in the panel 24 tall a line, as Linux's (18 on 24): the
/// system's 18 is 21.5, so the 2.5 left goes between its lines and around
/// them.
private struct LinuxLyricLine: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        content
            // grid-ok: what makes the system's line of 21.5 Linux's 24
            .lineSpacing(isOn ? 2.5 : 0)
            // grid-ok: the same, half above and half below
            .padding(.vertical, isOn ? 1.25 : 0)
    }
}

/// Lines fade out at the top and the bottom rather than being cut off. Not
/// in the panel (`isFlat`), which is cut off at its head as Linux's is.
private struct LyricsEdgeFade: View {
    var isFlat = false

    var body: some View {
        LinearGradient(stops: [
            .init(color: isFlat ? .black : .clear, location: 0),
            .init(color: .black, location: 0.08),
            .init(color: .black, location: 0.9),
            .init(color: isFlat ? .black : .clear, location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }
}
