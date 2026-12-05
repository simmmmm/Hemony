// Hemony's own mark, the cut disc (docs/BRAND.md): a record cut through the
// middle, its halves turned back to back. The app's sign in the sidebar's
// head, on the loading screen, on About's icon and on the welcome's sleeve.
// A station's sign stays the arch (ArchMark.swift).
//
// The geometry is MarkCut's (ArtMeasures.swift) and the colours
// Tokens.Mark's, which Linux reads too. Drawn with Path so it can template
// and fade: the rings come on one by one on the welcome's sleeve.

import SwiftUI

// MARK: - Geometry

/// One ring's half disc in the largest centred 32-unit square of the rect,
/// about its half's centre (`MarkCut.center(left:)`, the middle of the flat
/// side): the left half bulges right, the right half left. The outermost
/// `roundedRings` round the two corners where the curve meets the flat side.
nonisolated struct MarkHalf: Shape {
    enum Side {
        case left
        case right
    }

    var cut: MarkCut
    var ring: Int
    var side: Side

    init(cut: MarkCut, ring: Int, side: Side) {
        self.cut = cut
        self.ring = ring
        self.side = side
    }

    func path(in rect: CGRect) -> Path {
        let square = ArchSquare(rect, box: 32)
        let o = cut.center(left: side == .left)
        let r = cut.radius(ring)
        let c = ring < cut.roundedRings ? cut.corner : 0
        // Which way the half disc bulges from its flat side.
        let s: CGFloat = side == .left ? 1 : -1
        // The corner circle touches the flat side and the ring from inside:
        // its centre is c in from the side and r - c from the ring's centre
        // o. `dy` is how far above o it touches the flat side, `t` where it
        // touches the ring. With c 0 both are the ring's own end.
        let dy = ((r - c) * (r - c) - c * c).squareRoot()
        let k = r / (r - c)
        let t = CGPoint(x: o.x + s * c * k, y: o.y - dy * k)
        // Where the tangents meet: the flat side and the ring's tangent at
        // `t` for the corner; that tangent and the ring's tangent at its far
        // point (o.x + s r, o.y) for the curve. The tangent form of addArc
        // leaves no doubt about which way round an arc goes.
        let corner = CGPoint(x: o.x, y: o.y - r * (r - c) / dy)
        let curve = CGPoint(x: o.x + s * r, y: o.y - r * (r - 2 * c) / dy)
        let far = CGPoint(x: o.x + s * r, y: o.y)
        // The lower half mirrors the upper about o's height.
        func p(_ point: CGPoint, mirrored: Bool = false) -> CGPoint {
            square.point(point.x, mirrored ? 2 * o.y - point.y : point.y)
        }

        var path = Path()
        path.move(to: p(o))
        if c > 0 {
            path.addArc(tangent1End: p(corner), tangent2End: p(t), radius: c * square.unit)
        } else {
            path.addLine(to: p(t))
        }
        path.addArc(tangent1End: p(curve), tangent2End: p(far), radius: r * square.unit)
        path.addArc(tangent1End: p(curve, mirrored: true), tangent2End: p(t, mirrored: true), radius: r * square.unit)
        if c > 0 {
            path.addArc(tangent1End: p(corner, mirrored: true), tangent2End: p(o), radius: c * square.unit)
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - The mark

/// The app's mark at `size` points square: 20 and below in the heavy cut.
///
/// `.flat`: each ring in its own colour (Tokens.Mark.rings): by night and
/// on a dark ground Copper, Amber, Glow and a warm white core, by day Bark,
/// Copper, Amber and Glow; Copper and Glow in the heavy cut. `.template`:
/// every ring in the foreground style.
struct AppMark: View {
    enum Style {
        case flat
        case template
    }

    let size: CGFloat
    let style: Style

    init(size: CGFloat, style: Style = .flat) {
        self.size = size
        self.style = style
    }

    var body: some View {
        AppMarkFace(size: size, style: style)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The mark drawn once, each ring at its own level, outermost first: 1 on,
/// 0 cold glass. A ring with no level is on. What AppMark draws, and the
/// welcome's sleeve as its rings come on.
struct AppMarkFace: View {
    let size: CGFloat
    let style: AppMark.Style
    var levels: [Double] = []

    /// The ground's appearance: a view on Cabinet sets it dark for the mark.
    @Environment(\.colorScheme) private var scheme

    init(size: CGFloat, style: AppMark.Style, levels: [Double] = []) {
        self.size = size
        self.style = style
        self.levels = levels
    }

    var body: some View {
        let cut = MarkCut.forSize(size)
        let colours = Tokens.Mark.rings(cut.rings.count, onDark: scheme == .dark)
        ZStack {
            ForEach(cut.rings.indices, id: \.self) { ring in
                let fill = paint(colours[ring])
                ZStack {
                    MarkHalf(cut: cut, ring: ring, side: .left).fill(fill)
                    MarkHalf(cut: cut, ring: ring, side: .right).fill(fill)
                }
                .opacity(level(ring))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// Off, a ring is still there, as cold glass.
    private func level(_ ring: Int) -> Double {
        let value = levels.indices.contains(ring) ? levels[ring] : 1
        return 0.16 + 0.84 * value
    }

    private func paint(_ rgb: UInt32) -> AnyShapeStyle {
        style == .flat ? AnyShapeStyle(Color(rgb: rgb)) : AnyShapeStyle(ForegroundStyle())
    }
}
