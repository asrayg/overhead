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

    var mapRect: MKMapRect {
        let o = MKMapPoint(center.clLocation)
        return MKMapRect(x: o.x - Double(focus.x) / scale, y: o.y - Double(focus.y) / scale,
                         width: Double(size.width) / scale, height: Double(size.height) / scale)
    }

    func contains(_ p: CGPoint, margin: CGFloat = 0) -> Bool {
        p.x >= -margin && p.y >= -margin && p.x <= size.width + margin && p.y <= size.height + margin
    }
}
