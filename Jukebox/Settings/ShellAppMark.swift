// The app icon in Settings' About, shaped as on the Home Screen: the cut
// disc's regular cut flat on Cabinet, its four rings Bark, Copper, Amber
// and Glow, as AppIcon.appiconset draws it. Flat, with no halo and no lit
// room: light means on air (docs/design/tells.md, 1).
//
// And the welcome's picture, WelcomeSleeve: that mark on its sleeve, the
// record half out, as Now Playing draws them. It opens close on the sleeve,
// which fills the picture, with the mark's rings as cold glass. They come
// on from the outside in, as a jukebox's lights do when it is switched on:
// the outermost ring of both halves, then the two middle rings, then the
// core. Then the picture draws back to the whole sleeve and the record
// slides out. About 4 s, beside a form that can be typed in all the while.
// The record does not turn: the welcome plays nothing. Under Reduce Motion
// it simply stands there.

import SwiftUI

struct ShellAppMark: View {
    /// The tile's side.
    var side: CGFloat

    init(side: CGFloat) {
        self.side = side
    }

    var body: some View {
        // As the app icon: the mark from edge to edge, its flat sides on the
        // tile's left and right edges, so the slipped halves run off the top
        // and the bottom and the tile's shape crops them. At 44 the mark's
        // box is 54 points, so MarkCut.forSize gives the regular cut.
        AppMark(size: side * 32 / MarkCut.regular.side)
            // On Cabinet in either appearance: the dark ground's colours.
            .environment(\.colorScheme, .dark)
            .frame(width: side, height: side)
            .background(Theme.Arch.cabinet)
            // The Home Screen's own shape for an icon.
            .clipShape(.rect(cornerRadius: side * 0.2237, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: side * 0.2237, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            }
            .accessibilityHidden(true)
    }
}

// MARK: - The welcome's picture

/// The sleeve with its record half out, `width` across and two thirds as
/// tall, drawn in units of a 300th of that: the sleeve 180 square at (20,
/// 10), the record 172 across, its centre 8 beyond the sleeve's open edge as
/// on Now Playing.
struct WelcomeSleeve: View {
    var width: CGFloat
    /// Build the mark up and draw back when it first appears (the welcome;
    /// not Settings' Add Account, which is no first sight).
    var animatesIn = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The page's own appearance, for the mark's colours while it stands on
    /// the page without its sleeve.
    @Environment(\.colorScheme) private var pageScheme
    /// How far it has come: 1 the outermost ring on, 2 the two middle rings,
    /// 3 the core, 4 drawn back to the whole sleeve, 5 the record out.
    @State private var stage = 0

    init(width: CGFloat, animatesIn: Bool = true) {
        self.width = width
        self.animatesIn = animatesIn
    }

    /// Each step's wait after the one before it, and how it moves.
    private static let steps: [(wait: Double, animation: Animation)] = [
        (0.2, .easeOut(duration: 0.9)),
        (0.8, .easeOut(duration: 0.8)),
        (0.7, .easeOut(duration: 0.45)),
        (0.7, .easeInOut(duration: 1.1)),
        (0.8, .easeOut(duration: 1.0)),
    ]

    var body: some View {
        let unit = width / 300
        ZStack(alignment: .topLeading) {
            // Its label Copper, as Home's small record; its one word the
            // app's name, where an album's title is printed.
            VinylDisc(diameter: 172 * unit, bands: [],
                      label: RecordLabel(title: "Hemony", artist: "", disc: nil),
                      tone: AverageColor(rgb: Tokens.Arch.copper))
                .drawingGroup()
                // Behind the sleeve, wholly, until it slides out; not there
                // before, so it never shows through the sleeve coming on.
                .opacity(reached(5) ? 1 : 0)
                .offset(x: (reached(5) ? 122 : 24) * unit, y: 14 * unit)
            sleeve(side: 180 * unit)
                .offset(x: 20 * unit, y: 10 * unit)
        }
        .frame(width: width, height: 200 * unit, alignment: .topLeading)
        // Close: 2.4 times as large about the sleeve's centre, (110, 100) of
        // the 300 by 200 picture, so the mark stays in the middle, on the
        // page's own ground, with no box round it.
        .scaleEffect(reached(4) ? 1 : 2.4, anchor: UnitPoint(x: 110.0 / 300, y: 100.0 / 200))
        // Close, the mark runs past the picture: each half is 0.60 of the
        // sleeve's 180, 108 tall, and sits 1.15 / 26 of that off the middle,
        // so it reaches 58.8 above and below the centre, 141 at 2.4 times,
        // past both edges of a picture that has 100 either side. The rings
        // fade out at the top and the bottom rather than end on a line,
        // which would read as a box again.
        .mask {
            LinearGradient(stops: [.init(color: reached(4) ? .black : .clear, location: 0),
                                   .init(color: .black, location: reached(4) ? 0 : 0.3),
                                   .init(color: .black, location: reached(4) ? 1 : 0.7),
                                   .init(color: reached(4) ? .black : .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .accessibilityHidden(true)
        .task {
            guard animatesIn, !reduceMotion else { return }
            // From where it was, should the page have been away meanwhile.
            while stage < Self.steps.count {
                let step = Self.steps[stage]
                try? await Task.sleep(for: .seconds(step.wait))
                guard !Task.isCancelled else { return }
                withAnimation(step.animation) {
                    stage += 1
                }
            }
        }
    }

    /// At rest from the first frame (Add Account, or Reduce Motion): all of
    /// it there, so nothing flashes in.
    private func reached(_ step: Int) -> Bool {
        !animatesIn || reduceMotion || stage >= step
    }

    /// The sleeve: Cabinet card with the mark printed on it, its side 0.60
    /// of the sleeve's and centred, as on the app icon. The sleeve is 144
    /// points or more, so MarkCut.forSize gives the regular cut's four rings.
    private func sleeve(side: CGFloat) -> some View {
        AppMarkFace(size: side * 0.60 * 32 / MarkCut.regular.side, style: .flat,
                    levels: [level(1), level(2), level(2), level(3)])
            // On the sleeve the dark ground's colours, as on Cabinet in
            // either appearance; before it, on the page, the page's own.
            .environment(\.colorScheme, reached(4) ? .dark : pageScheme)
            .frame(width: side, height: side)
            // The sleeve comes only as the mark draws back: first the mark
            // alone on the page, then the sleeve round it, then the record,
            // not the whole intro inside a container.
            .background {
                RoundedRectangle(cornerRadius: Theme.Radius.artwork)
                    .fill(Theme.Arch.cabinet)
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Radius.artwork)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    }
                    .opacity(reached(4) ? 1 : 0)
            }
    }

    /// A ring's level once its stage is reached: on, else cold glass.
    private func level(_ step: Int) -> Double {
        reached(step) ? 1 : 0
    }
}
