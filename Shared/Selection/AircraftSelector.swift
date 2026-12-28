import Foundation

/// Decides which aircraft matter and which one is in the spotlight. Pure, so it is easy to test.
enum AircraftSelector {
    static let rotationPool = 5
    static let maximumPositionAge: TimeInterval = 90

    /// Airborne aircraft inside the radius, closest first.
    static func ranked(_ all: [Aircraft], around origin: Coordinate, radius: Double, now: Date = Date()) -> [Aircraft] {
        all.filter { a in
            !a.onGround
                && a.category?.hasPrefix("C") != true          // surface vehicles and obstacles
                && now.timeIntervalSince(a.positionDate) < maximumPositionAge
        }
        .map { ($0, $0.distance(from: origin)) }
        .filter { $0.1 <= radius }
        .sorted { ($0.1, $0.0.id) < ($1.1, $1.0.id) }
        .map(\.0)
    }

    /// Keeps the current aircraft while it is still around; otherwise falls back to the closest.
    static func resolve(current: String?, in ranked: [Aircraft]) -> String? {
        if let current, ranked.contains(where: { $0.id == current }) { return current }
        return ranked.first?.id
    }

    /// The next aircraft in a rotation through the closest few, wrapping back to the closest.
    static func next(after current: String?, in ranked: [Aircraft]) -> String? {
        let pool = ranked.prefix(rotationPool)
        guard let i = pool.firstIndex(where: { $0.id == current }) else { return pool.first?.id }
        return pool[(i + 1) % pool.count].id
    }
}
