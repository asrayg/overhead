import SwiftUI

/// The point `radius` away from `center` on a compass bearing (0 is up).
private func polar(_ center: CGPoint, _ radius: CGFloat, _ bearing: Double) -> CGPoint {
    let a: Double = (bearing - 90) * .pi / 180
    let dx: Double = Foundation.cos(a) * Double(radius), dy: Double = Foundation.sin(a) * Double(radius)
    return CGPoint(x: center.x + dx, y: center.y + dy)
}

struct TrailPoint: Equatable, Sendable {
    var coordinate: Coordinate
    var date: Date
}


/// Everything drawn above the base map. Used live by the app and wallpaper, and once per timeline entry by widgets.
struct SkyPainter {
    var projection: MapProjection
    var theme: Theme
    var units: UnitSystem
    var aircraft: [Aircraft]
    var featuredID: String?
    var route: FlightRoute?
    var trails: [String: [TrailPoint]] = [:]
    var airports: [Airport] = []
    var titles: [String: String] = [:]
    /// Position at a date, letting the app smooth corrections between fixes.
    var locate: (Aircraft, Date) -> Coordinate = { $0.position(at: $1) }
    var showsSweep = false
    var showsLabels = true
    var iconSize: CGFloat = 18
    /// The person watching. The range rings stay on them even when the map has been moved.
    var observer: Coordinate?
    var ringMetres: Double?
    var path: [TracePoint] = []
    var runways: [Runway] = []
    var colourByAltitude = false
    var maximumLabels = 60

    private var ringCenter: CGPoint { observer.map(projection.point) ?? projection.focus }
    private var ringRadius: CGFloat {
        guard let observer, let ringMetres else { return projection.radiusPoints }
        let edge = projection.point(observer.moved(bearing: 90, metres: ringMetres)), c = ringCenter
        return hypot(edge.x - c.x, edge.y - c.y)
    }

    func draw(_ ctx: inout GraphicsContext, at date: Date) {
        drawRunways(&ctx)
        drawRings(&ctx)
        if showsSweep { drawSweep(&ctx, date) }
        var occupied: [CGRect] = []
        let placed = aircraft.map { ($0, projection.point(locate($0, date))) }.filter { projection.contains($0.1, margin: 40) }
        for (_, p) in placed { occupied.append(CGRect(x: p.x - iconSize / 2, y: p.y - iconSize / 2, width: iconSize, height: iconSize)) }

        if let hero = placed.first(where: { $0.0.id == featuredID }), let route {
            drawRoute(&ctx, route, hero.0, hero.1, date)
        }
        drawPath(&ctx, placed.first { $0.0.id == featuredID }?.1)
        for (a, p) in placed where path.isEmpty || a.id != featuredID { drawTrail(&ctx, a, p, date) }
        // The featured label is placed first so it is never the one squeezed out.
        let order = placed.filter { $0.0.id == featuredID } + placed.filter { $0.0.id != featuredID }
        for (i, (a, p)) in order.enumerated() { drawAircraft(&ctx, a, p, date, &occupied, labelled: i < maximumLabels) }
        drawAirports(&ctx, &occupied)
        drawObserver(&ctx)
    }

    private func drawRings(_ ctx: inout GraphicsContext) {
        let c = ringCenter, r = ringRadius
        for (i, f) in [1.0, 2.0 / 3, 1.0 / 3].enumerated() {
            let rr = r * f
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                       with: .color(theme.line.opacity(i == 0 ? 0.75 : 0.32)), lineWidth: i == 0 ? 1 : 0.75)
        }
        guard r > 90, r < 6000 else { return }
        var minor = Path(), major = Path()
        for deg in stride(from: 0.0, to: 360, by: 5) {
            let isMajor = deg.truncatingRemainder(dividingBy: 30) == 0
            let from = polar(c, r, deg), to = polar(c, r + (isMajor ? 9 : 4), deg)
            if isMajor { major.move(to: from); major.addLine(to: to) } else { minor.move(to: from); minor.addLine(to: to) }
        }
        ctx.stroke(minor, with: .color(theme.line.opacity(0.5)), lineWidth: 0.75)
        ctx.stroke(major, with: .color(theme.line), lineWidth: 1)
        for (deg, name) in [(0.0, "N"), (90, "E"), (180, "S"), (270, "W")] {
            ctx.draw(Text(name).font(theme.readout(11, .semibold)).foregroundColor(theme.secondary), at: polar(c, r + 21, deg))
        }
        let metres = FlightFormatter(units: units)
        // Only the outer ring is labelled; it is the radius the user chose.
        let edge = polar(c, r, 225)
        ctx.draw(Text(metres.distance(ringMetres ?? projection.radiusMetres).joined.replacingOccurrences(of: ".0 ", with: " "))
            .font(theme.readout(10)).foregroundColor(theme.secondary), at: CGPoint(x: edge.x - 6, y: edge.y + 11), anchor: .trailing)
    }

    private static let sweepPeriod = 8.0

    private func drawSweep(_ ctx: inout GraphicsContext, _ date: Date) {
        let c = ringCenter, r = ringRadius
        let turn = (date.timeIntervalSinceReferenceDate / Self.sweepPeriod).truncatingRemainder(dividingBy: 1)
        let head = turn * 360 - 90
        var wedge = Path()
        wedge.move(to: c)
        wedge.addArc(center: c, radius: r, startAngle: .degrees(head - 70), endAngle: .degrees(head), clockwise: false)
        wedge.closeSubpath()
        // Phosphor decay behind the beam.
        let decay = Gradient(stops: [.init(color: theme.accent.opacity(0), location: 0), .init(color: theme.accent.opacity(0.20), location: 70.0 / 360),
                                     .init(color: .clear, location: 70.0 / 360 + 0.0001)])
        ctx.fill(wedge, with: .conicGradient(decay, center: c, angle: .degrees(head - 70)))
        var beam = Path()
        beam.move(to: c)
        beam.addLine(to: polar(c, r, head + 90))
        ctx.stroke(beam, with: .color(theme.accent.opacity(0.7)), lineWidth: 1)
    }

    /// Radar returns brighten as the beam passes and fade until the next turn.
    private func phosphor(_ p: CGPoint, _ date: Date) -> Double {
        guard showsSweep else { return 1 }
        let turn = (date.timeIntervalSinceReferenceDate / Self.sweepPeriod).truncatingRemainder(dividingBy: 1)
        let angle = (atan2(p.y - ringCenter.y, p.x - ringCenter.x).degrees + 90 + 360).truncatingRemainder(dividingBy: 360) / 360
        var behind = turn - angle
        if behind < 0 { behind += 1 }
        return 0.5 + 0.5 * pow(1 - behind, 1.6)
    }

    private func drawRoute(_ ctx: inout GraphicsContext, _ route: FlightRoute, _ a: Aircraft, _ here: CGPoint, _ date: Date) {
        let position = locate(a, date)
        let reach = projection.radiusMetres * Double(hypot(projection.size.width, projection.size.height) / projection.radiusPoints)
        func line(to airport: Airport) -> Path {
            let total = position.distance(to: airport.coordinate), length = min(total, reach), bearing = position.bearing(to: airport.coordinate)
            var p = Path()
            p.move(to: here)
            for i in 1...48 { p.addLine(to: projection.point(position.moved(bearing: bearing, metres: length * Double(i) / 48))) }
            return p
        }
        if path.isEmpty { ctx.stroke(line(to: route.origin), with: .color(theme.accent.opacity(0.28)), lineWidth: 1) }
        let phase = -date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4 * 14
        ctx.stroke(line(to: route.destination), with: .color(theme.accent.opacity(0.75)),
                   style: StrokeStyle(lineWidth: 1.25, lineCap: .round, dash: [5, 9], dashPhase: phase))
    }

    /// Where the selected flight has actually been.
    private func drawPath(_ ctx: inout GraphicsContext, _ here: CGPoint?) {
        guard path.count > 1 else { return }
        if colourByAltitude {
            for (a, b) in zip(path, path.dropFirst()) {
                var p = Path()
                p.move(to: projection.point(a.coordinate)); p.addLine(to: projection.point(b.coordinate))
                ctx.stroke(p, with: .color(theme.altitudeColour(b.altitudeFeet)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        } else {
            var p = Path()
            p.addLines(path.map { projection.point($0.coordinate) } + [here].compactMap { $0 })
            ctx.stroke(p, with: .color(theme.accent.opacity(0.75)), style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
        }
    }

    private func drawRunways(_ ctx: inout GraphicsContext) {
        for r in runways {
            guard let a = r.lowEnd, let b = r.highEnd else { continue }
            var p = Path()
            p.move(to: projection.point(a)); p.addLine(to: projection.point(b))
            ctx.stroke(p, with: .color(theme.text.opacity(0.6)), style: StrokeStyle(lineWidth: 3, lineCap: .butt))
        }
    }

    private func drawTrail(_ ctx: inout GraphicsContext, _ a: Aircraft, _ here: CGPoint, _ date: Date) {
        guard let fixes = trails[a.id], !fixes.isEmpty else { return }
        let hero = a.id == featuredID
        let points = fixes.suffix(24).map { projection.point($0.coordinate) } + [here]
        for i in 1..<points.count {
            var p = Path()
            p.move(to: points[i - 1])
            p.addLine(to: points[i])
            let strength = Double(i) / Double(points.count)
            ctx.stroke(p, with: .color((hero ? theme.accent : theme.text).opacity(strength * (hero ? 0.7 : 0.3))),
                       style: StrokeStyle(lineWidth: hero ? 1.75 : 1, lineCap: .round))
        }
    }

    private func drawAircraft(_ ctx: inout GraphicsContext, _ a: Aircraft, _ p: CGPoint, _ date: Date, _ occupied: inout [CGRect], labelled: Bool) {
        let hero = a.id == featuredID, glow = phosphor(p, date)
        let s = (hero ? iconSize * 1.3 : iconSize) / 2
        let shape: Path
        if let track = a.track {
            shape = AircraftGlyph.path(a.silhouette)
                .applying(CGAffineTransform(scaleX: s, y: s).concatenating(.init(rotationAngle: track.radians)).concatenating(.init(translationX: p.x, y: p.y)))
        } else {
            // Heading unknown: a neutral marker rather than a plane pointing the wrong way.
            shape = Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
        }
        let tint = a.isEmergency ? Theme.alarm : hero ? theme.accent : colourByAltitude ? theme.altitudeColour(a.altitudeFeet) : theme.text
        ctx.fill(shape, with: .color(tint.opacity(hero ? max(0.85, glow) : (colourByAltitude ? 1 : 0.82) * glow)))
        if hero {
            // Corner brackets, like a gunsight reticle or an ATC selection box.
            let b = s + 9, t: CGFloat = 6
            var q = Path()
            for (sx, sy) in [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)] {
                let corner = CGPoint(x: p.x + b * sx, y: p.y + b * sy)
                q.move(to: CGPoint(x: corner.x - t * sx, y: corner.y))
                q.addLine(to: corner)
                q.addLine(to: CGPoint(x: corner.x, y: corner.y - t * sy))
            }
            ctx.stroke(q, with: .color(theme.accent), lineWidth: 1.25)
        }
        guard showsLabels, labelled, let title = titles[a.id] else { return }
        let label = ctx.resolve(Text(title).font(theme.readout(hero ? 12 : 10, hero ? .semibold : .regular))
            .foregroundColor((hero ? theme.text : theme.secondary).opacity(hero ? 1 : 0.5 + 0.5 * glow)))
        place(&ctx, label, beside: p, gap: s + (hero ? 13 : 5), &occupied, force: hero)
    }

    private func drawAirports(_ ctx: inout GraphicsContext, _ occupied: inout [CGRect]) {
        for airport in airports.prefix(40) {
            let p = projection.point(airport.coordinate)
            guard projection.contains(p) else { continue }
            let mark = CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)
            if runways.isEmpty { ctx.stroke(Path(mark), with: .color(theme.secondary), lineWidth: 1) }
            guard showsLabels else { continue }
            let label = ctx.resolve(Text(airport.code).font(theme.readout(9, .medium)).foregroundColor(theme.secondary))
            place(&ctx, label, beside: p, gap: runways.isEmpty ? 7 : 24, &occupied, force: false)
        }
    }

    private func place(_ ctx: inout GraphicsContext, _ text: GraphicsContext.ResolvedText, beside p: CGPoint, gap: CGFloat, _ occupied: inout [CGRect], force: Bool) {
        let m = text.measure(in: CGSize(width: 200, height: 40))
        let options = [CGPoint(x: p.x + gap, y: p.y - m.height / 2), CGPoint(x: p.x - gap - m.width, y: p.y - m.height / 2),
                       CGPoint(x: p.x - m.width / 2, y: p.y + gap), CGPoint(x: p.x - m.width / 2, y: p.y - gap - m.height)]
        let rects = options.map { CGRect(origin: $0, size: m) }
        guard let r = rects.first(where: { r in !occupied.contains { $0.intersects(r) } }) ?? (force ? rects[0] : nil) else { return }
        ctx.draw(text, in: r)
        occupied.append(r.insetBy(dx: -3, dy: -1))
    }

    private func drawObserver(_ ctx: inout GraphicsContext) {
        let c = ringCenter
        var cross = Path()
        for (dx, dy) in [(1.0, 0.0), (-1, 0), (0, 1), (0, -1)] {
            cross.move(to: CGPoint(x: c.x + dx * 3, y: c.y + dy * 3))
            cross.addLine(to: CGPoint(x: c.x + dx * 8, y: c.y + dy * 8))
        }
        ctx.stroke(cross, with: .color(theme.text.opacity(0.8)), lineWidth: 1)
    }
}
