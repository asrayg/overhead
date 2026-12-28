import MapKit

/// Maps coordinates to view points using MapKit's Mercator space, so overlays line up with MapKit imagery exactly.
struct MapProjection: Equatable {
    var center: Coordinate
    var size: CGSize
    /// Where `center` sits in the view; layouts shift it to clear a panel.
    var focus: CGPoint
    /// View points from the centre to the edge of the tracking radius.
    var radiusPoints: CGFloat
    var radiusMetres: Double

    init(center: Coordinate, radius: Double, size: CGSize, insets: NSEdgeInsets = .init(top: 0, left: 0, bottom: 0, right: 0), fill: CGFloat = 0.86) {
        self.center = center
        self.size = size
        let w = max(40, size.width - insets.left - insets.right), h = max(40, size.height - insets.top - insets.bottom)
        focus = CGPoint(x: insets.left + w / 2, y: insets.top + h / 2)
        radiusPoints = min(w, h) / 2 * fill
        radiusMetres = radius
    }

    /// View points per MapKit map point.
    private var scale: Double { Double(radiusPoints) / (radiusMetres * MKMapPointsPerMeterAtLatitude(center.latitude)) }

    func point(_ c: Coordinate) -> CGPoint {
        let p = MKMapPoint(c.clLocation), o = MKMapPoint(center.clLocation)
        var dx = p.x - o.x
        let world = MKMapSize.world.width
        if dx > world / 2 { dx -= world } else if dx < -world / 2 { dx += world }
        return CGPoint(x: focus.x + dx * scale, y: focus.y + (p.y - o.y) * scale)
    }

    func coordinate(at p: CGPoint) -> Coordinate {
        let o = MKMapPoint(center.clLocation)
        let c = MKMapPoint(x: o.x + Double(p.x - focus.x) / scale, y: o.y + Double(p.y - focus.y) / scale).coordinate
        let lon = (c.longitude + 540).truncatingRemainder(dividingBy: 360) - 180
        return Coordinate(latitude: min(84, max(-84, c.latitude)), longitude: lon)
    }

    /// Where an image covering `rect` belongs in this view; lets an old image track the map until a sharper one arrives.
    func frame(for rect: MKMapRect) -> CGRect {
        let o = MKMapPoint(center.clLocation)
        return CGRect(x: focus.x + (rect.minX - o.x) * scale, y: focus.y + (rect.minY - o.y) * scale,
                      width: rect.width * scale, height: rect.height * scale)
    }

    func moved(by d: CGSize) -> Coordinate { coordinate(at: CGPoint(x: focus.x - d.width, y: focus.y - d.height)) }

    /// The centre that keeps whatever is under `anchor` in place at a new scale.
    func center(zoomingTo radius: Double, around anchor: CGPoint) -> Coordinate {
        let held = coordinate(at: anchor)
        var next = self
        next.radiusMetres = radius
        let p = next.point(held)
        return next.coordinate(at: CGPoint(x: focus.x + p.x - anchor.x, y: focus.y + p.y - anchor.y))
    }

    var mapRect: MKMapRect {
        let o = MKMapPoint(center.clLocation)
        return MKMapRect(x: o.x - Double(focus.x) / scale, y: o.y - Double(focus.y) / scale,
                         width: Double(size.width) / scale, height: Double(size.height) / scale)
    }

    func contains(_ p: CGPoint, margin: CGFloat = 0) -> Bool {
        p.x >= -margin && p.y >= -margin && p.x <= size.width + margin && p.y <= size.height + margin
    }
}
