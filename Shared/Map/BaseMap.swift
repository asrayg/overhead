import CoreImage
import MapKit
import SwiftUI

/// Draws Apple's map once, recoloured to the theme. Everything that moves is layered on top.
actor BaseMapRenderer {
    static let shared = BaseMapRenderer()

    struct Request: Hashable {
        var latitude, longitude, radius: Double
        var width, height, focusX, focusY: Int
        var theme: ThemeID

        init(_ p: MapProjection, theme: ThemeID) {
            latitude = (p.center.latitude * 1000).rounded() / 1000
            longitude = (p.center.longitude * 1000).rounded() / 1000
            radius = p.radiusMetres
            width = Int(p.size.width); height = Int(p.size.height)
            focusX = Int(p.focus.x); focusY = Int(p.focus.y)
            self.theme = theme
        }
    }

    private var cache: [(key: Request, image: CGImage)] = []
    private let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: NSNull()])   // raw values, no colour matching

    func image(for p: MapProjection, theme: Theme) async -> CGImage? {
        let key = Request(p, theme: theme.id)
        if let hit = cache.first(where: { $0.key == key }) { return hit.image }
        guard p.size.width > 20, p.size.height > 20 else { return nil }

        let options = MKMapSnapshotter.Options()
        options.mapRect = p.mapRect
        options.size = p.size
        options.appearance = NSAppearance(named: .darkAqua)
        if #available(macOS 14.0, *) {
            let style = MKStandardMapConfiguration(emphasisStyle: .muted)
            style.pointOfInterestFilter = .excludingAll
            options.preferredConfiguration = style
        } else {
            options.mapType = .mutedStandard
            options.pointOfInterestFilter = .excludingAll
        }

        guard let snapshot = try? await MKMapSnapshotter(options: options).start(),
              let source = snapshot.image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let tinted = tint(source, theme) else { return nil }
        cache.append((key, tinted))
        if cache.count > 8 { cache.removeFirst() }
        return tinted
    }

    /// Levels of `R + G - 0.9B + 0.1` in Apple's dark map: water 0.03, parks 0.16, land 0.21, roads 0.30, lettering 0.6.
    /// The curve sets how far each one moves along the theme's ramp: roads glow, lettering stays back.
    private static let curve: [(level: Double, ramp: Double)] = [(0, 0), (0.05, 0.02), (0.16, 0.13), (0.22, 0.17), (0.30, 0.52), (0.45, 0.62), (1, 0.72)]

    private func tint(_ source: CGImage, _ theme: Theme) -> CGImage? {
        let samples = 128
        var table: [Float] = []
        for i in 0..<samples {
            let x = Double(i) / Double(samples - 1)
            let j = Self.curve.lastIndex { $0.level <= x }!, a = Self.curve[j], b = Self.curve[min(j + 1, Self.curve.count - 1)]
            let t = b.level > a.level ? a.ramp + (b.ramp - a.ramp) * (x - a.level) / (b.level - a.level) : a.ramp
            let c = theme.mapLow + (theme.mapHigh - theme.mapLow) * t
            table += [Float(c.x), Float(c.y), Float(c.z)]
        }
        let input = CIImage(cgImage: source, options: [.colorSpace: NSNull()])
        let mix = CIVector(x: 1, y: 1, z: -0.9, w: 0)
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let output = input
            .applyingFilter("CIColorMatrix", parameters: ["inputRVector": mix, "inputGVector": mix, "inputBVector": mix,
                                                          "inputBiasVector": CIVector(x: 0.1, y: 0.1, z: 0.1, w: 0)])
            .applyingFilter("CIColorClamp")
            .applyingFilter("CIColorCurves", parameters: ["inputCurvesData": table.withUnsafeBytes { Data($0) },
                                                          "inputCurvesDomain": CIVector(x: 0, y: 1), "inputColorSpace": srgb])
        return context.createCGImage(output, from: input.extent, format: .RGBA8, colorSpace: srgb)
    }
}

struct BaseMapView: View {
    var projection: MapProjection
    var theme: Theme
    @State private var image: CGImage?
    @State private var covers = MKMapRect.null

    var body: some View {
        ZStack {
            theme.background
            if let image {
                let f = projection.frame(for: covers)
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
                    .frame(width: max(1, f.width), height: max(1, f.height)).position(x: f.midX, y: f.midY)
            }
        }
        .frame(width: projection.size.width, height: projection.size.height).clipped()
        .task(id: BaseMapRenderer.Request(projection, theme: theme.id)) {
            // Resizing a window produces a burst of sizes; only render the one it settles on.
            if image != nil { try? await Task.sleep(nanoseconds: 250_000_000) }
            // Offline at first launch: keep trying quietly, the instruments work without it.
            while !Task.isCancelled {
                if let new = await BaseMapRenderer.shared.image(for: projection, theme: theme) {
                    if !Task.isCancelled { image = new; covers = projection.mapRect }
                    return
                }
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }
}
