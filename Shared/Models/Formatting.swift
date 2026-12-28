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
        // Transponders send pressure altitude, which reads below zero near sea level when the pressure is high.
        guard let ft = a.altitudeFeet.map({ max(0, $0) }) else { return .unavailable }
        return units != .metric
            ? Measure(value: number(Double(ft)), unit: "ft")
            : Measure(value: number((Double(ft) * Units.metresPerFoot / 10).rounded() * 10), unit: "m")
    }

    /// Heights and runway lengths, which arrive in feet.
    func height(_ feet: Int) -> Measure {
        units != .metric ? Measure(value: number(Double(feet)), unit: "ft") : Measure(value: number(Double(feet) * Units.metresPerFoot), unit: "m")
    }

    func temperature(_ celsius: Double) -> String {
        units == .imperial ? "\(Int((celsius * 9 / 5 + 32).rounded()))°F" : "\(Int(celsius.rounded()))°C"
    }

    func speed(_ a: Aircraft) -> Measure { a.groundSpeedKnots.map { speed(knots: $0) } ?? .unavailable }

    func speed(knots kt: Double) -> Measure {
        let ms = kt * Units.metresPerSecondPerKnot
        switch units {
        case .imperial: return Measure(value: number(ms * 3600 / Units.metresPerMile), unit: "mph")
        case .metric: return Measure(value: number(ms * 3.6), unit: "km/h")
        case .aviation: return Measure(value: number(kt), unit: "kt")
        }
    }

    func heading(_ a: Aircraft) -> Measure {
        guard let t = a.track else { return .unavailable }
        return Measure(value: String(format: "%03d°", Int(t.rounded()) % 360), unit: Coordinate.compass(t))
    }

    func verticalRate(_ a: Aircraft) -> Measure {
        guard let r = a.verticalRate, !a.onGround else { return .unavailable }
        if abs(r) < 200 { return Measure(value: "LEVEL") }
        let sign = r > 0 ? "+" : "−"
        return units != .metric
            ? Measure(value: sign + number(Double(abs(r))), unit: "fpm")
            : Measure(value: sign + String(format: "%.1f", Double(abs(r)) * Units.metresPerFoot / 60), unit: "m/s")
    }

    private var distanceUnit: (metres: Double, name: String) {
        switch units {
        case .imperial: return (Units.metresPerMile, "mi")
        case .metric: return (1000, "km")
        case .aviation: return (Units.metresPerNauticalMile, "nm")
        }
    }

    func distance(_ metres: Double) -> Measure {
        let v = metres / distanceUnit.metres
        return Measure(value: v < 100 ? String(format: "%.1f", v) : number(v), unit: distanceUnit.name)
    }

    func radius(_ r: TrackingRadius) -> Measure { Measure(value: number(r.metres / distanceUnit.metres), unit: distanceUnit.name) }
}
