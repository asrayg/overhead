import Foundation

/// A number and its unit, kept apart so the unit can be typeset smaller.
struct Measure: Equatable {
    var value: String
    var unit: String = ""
    static let unavailable = Measure(value: "—")
    var isAvailable: Bool { self != .unavailable }
    var joined: String { unit.isEmpty ? value : "\(value) \(unit)" }
}

struct FlightFormatter {
    var units: UnitSystem

    private static let grouped: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        f.locale = Locale(identifier: "en_US")
        return f
    }()

    private func number(_ v: Double) -> String {
        Self.grouped.string(from: NSNumber(value: v)) ?? String(Int(v))
    }

    func altitude(_ a: Aircraft) -> Measure {
        if a.onGround { return Measure(value: "GROUND") }
        guard let ft = a.altitudeFeet else { return .unavailable }
        return units == .imperial
            ? Measure(value: number(Double(ft)), unit: "ft")
            : Measure(value: number((Double(ft) * Units.metresPerFoot / 10).rounded() * 10), unit: "m")
    }

    func speed(_ a: Aircraft) -> Measure {
        guard let kt = a.groundSpeedKnots else { return .unavailable }
        let ms = kt * Units.metresPerSecondPerKnot
        return units == .imperial
            ? Measure(value: number(ms * 3600 / Units.metresPerMile), unit: "mph")
            : Measure(value: number(ms * 3.6), unit: "km/h")
    }

    func heading(_ a: Aircraft) -> Measure {
        guard let t = a.track else { return .unavailable }
        return Measure(value: String(format: "%03d°", Int(t.rounded()) % 360), unit: Coordinate.compass(t))
    }

    func verticalRate(_ a: Aircraft) -> Measure {
        guard let r = a.verticalRate, !a.onGround else { return .unavailable }
        if abs(r) < 200 { return Measure(value: "LEVEL") }
        let sign = r > 0 ? "+" : "−"
        return units == .imperial
            ? Measure(value: sign + number(Double(abs(r))), unit: "fpm")
            : Measure(value: sign + String(format: "%.1f", Double(abs(r)) * Units.metresPerFoot / 60), unit: "m/s")
    }

    func distance(_ metres: Double) -> Measure {
        let v = units == .imperial ? metres / Units.metresPerMile : metres / 1000
        return Measure(value: v < 100 ? String(format: "%.1f", v) : number(v), unit: units == .imperial ? "mi" : "km")
    }

    func radius(_ r: TrackingRadius) -> Measure {
        units == .imperial
            ? Measure(value: "\(r.rawValue)", unit: "mi")
            : Measure(value: number(r.metres / 1000), unit: "km")
    }
}
