import SwiftUI

/// Hand-drawn silhouettes in a unit square, nose up.
enum AircraftGlyph {
    static func path(_ kind: Aircraft.Silhouette) -> Path {
        switch kind {
        case .jet: return jet
        case .light: return light
        case .helicopter: return helicopter
        }
    }

    private static func mirrored(_ right: [(CGFloat, CGFloat)]) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: right[0].0, y: right[0].1))
        for q in right.dropFirst() { p.addLine(to: CGPoint(x: q.0, y: q.1)) }
        for q in right.reversed() { p.addLine(to: CGPoint(x: -q.0, y: q.1)) }
        p.closeSubpath()
        return p
    }

    private static let jet = mirrored([
        (0, -1), (0.055, -0.93), (0.095, -0.80), (0.105, -0.30), (0.30, -0.12), (0.30, -0.22), (0.39, -0.22), (0.39, -0.04),
        (0.96, 0.34), (0.96, 0.45), (0.105, 0.20), (0.075, 0.66), (0.36, 0.87), (0.36, 0.97), (0, 0.88),
    ])

    private static let light = mirrored([
        (0, -0.86), (0.07, -0.80), (0.10, -0.42), (0.95, -0.36), (0.95, -0.12), (0.10, -0.04), (0.05, 0.62),
        (0.34, 0.68), (0.34, 0.84), (0, 0.86),
    ])

    private static let helicopter: Path = {
        var p = Path(ellipseIn: CGRect(x: -0.2, y: -0.55, width: 0.4, height: 0.8))
        p.addRect(CGRect(x: -0.045, y: 0.2, width: 0.09, height: 0.72))
        p.addRect(CGRect(x: -0.2, y: 0.80, width: 0.4, height: 0.08))
        for angle in [45.0, 135.0] {
            let blade = Path(CGRect(x: -0.95, y: -0.035, width: 1.9, height: 0.07))
            p.addPath(blade.applying(CGAffineTransform(translationX: 0, y: -0.15).rotated(by: angle * .pi / 180)))
        }
        return p
    }()
}

struct AircraftIcon: View {
    var kind: Aircraft.Silhouette = .jet
    var heading: Double = 0
    var size: CGFloat = 16
    var body: some View {
        AircraftGlyph.path(kind)
            .applying(CGAffineTransform(rotationAngle: heading.radians).concatenating(.init(scaleX: size / 2, y: size / 2)))
            .offsetBy(dx: size / 2, dy: size / 2)
            .frame(width: size, height: size)
    }
}
