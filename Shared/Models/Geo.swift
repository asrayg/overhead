import CoreLocation
import Foundation

/// A geographic position plus the spherical geometry the app needs.
struct Coordinate: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double

    static let earthRadius = 6_371_008.8

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(_ c: CLLocationCoordinate2D) { self.init(latitude: c.latitude, longitude: c.longitude) }

    var clLocation: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    var isValid: Bool {
        latitude.isFinite && longitude.isFinite && abs(latitude) <= 90 && abs(longitude) <= 180
    }

    /// Great-circle distance in metres.
    func distance(to other: Coordinate) -> Double {
        let p1 = latitude.radians, p2 = other.latitude.radians
        let dp = p2 - p1, dl = (other.longitude - longitude).radians
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * Self.earthRadius * asin(min(1, sqrt(a)))
    }

    /// Initial bearing in degrees, 0..<360.
    func bearing(to other: Coordinate) -> Double {
        let p1 = latitude.radians, p2 = other.latitude.radians
        let dl = (other.longitude - longitude).radians
        let y = sin(dl) * cos(p2)
        let x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
        return (atan2(y, x).degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    /// The point reached by travelling `metres` along `bearing`.
    func moved(bearing: Double, metres: Double) -> Coordinate {
        let d = metres / Self.earthRadius, b = bearing.radians, p1 = latitude.radians
        let p2 = asin(sin(p1) * cos(d) + cos(p1) * sin(d) * cos(b))
        let l2 = longitude.radians + atan2(sin(b) * sin(d) * cos(p1), cos(d) - sin(p1) * sin(p2))
        let lon = (l2.degrees + 540).truncatingRemainder(dividingBy: 360) - 180
        return Coordinate(latitude: p2.degrees, longitude: lon)
    }

    /// Smallest angle between two headings, 0...180.
    static func angularDifference(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 360)
        return d > 180 ? 360 - d : d
    }

    static let compassPoints = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
    static func compass(_ heading: Double) -> String {
        let i = Int((heading / 45).rounded()) % 8
        return compassPoints[(i + 8) % 8]
    }
}

extension Double {
    var radians: Double { self * .pi / 180 }
    var degrees: Double { self * 180 / .pi }
}

enum Units {
    static let metresPerMile = 1609.344
    static let metresPerNauticalMile = 1852.0
    static let metresPerFoot = 0.3048
    static let metresPerSecondPerKnot = 0.514444
}
