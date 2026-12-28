import Foundation

enum TrackingRadius: Int, Codable, CaseIterable, Identifiable, Sendable {
    case five = 5, ten = 10, twentyFive = 25, fifty = 50
    var id: Int { rawValue }
    var metres: Double { Double(rawValue) * Units.metresPerMile }
}

enum UnitSystem: String, Codable, CaseIterable, Identifiable, Sendable {
    case imperial, metric, aviation
    var id: String { rawValue }
    var title: String {
        switch self {
        case .imperial: return "Miles, mph, feet"
        case .metric: return "Kilometres, km/h, metres"
        case .aviation: return "Nautical miles, knots, feet"
        }
    }
}

enum ThemeID: String, Codable, CaseIterable, Identifiable, Sendable {
    case radar, departure, midnight
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum WallpaperLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case panorama, scope, minimal
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var summary: String {
        switch self {
        case .panorama: return "Edge-to-edge map with the featured flight at lower left"
        case .scope: return "Centred instrument with the flight beside it"
        case .minimal: return "Just the map, a clock and one quiet line"
        }
    }
}

enum SwitchInterval: Int, Codable, CaseIterable, Identifiable, Sendable {
    case fifteen = 15, thirty = 30, minute = 60, twoMinutes = 120, never = 0
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .fifteen: return "Every 15 seconds"
        case .thirty: return "Every 30 seconds"
        case .minute: return "Every minute"
        case .twoMinutes: return "Every 2 minutes"
        case .never: return "Always show the closest"
        }
    }
}

enum PowerSaving: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic, always, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "On battery"
        case .always: return "Always"
        case .off: return "Off"
        }
    }
}

struct SavedPlace: Codable, Hashable, Sendable {
    var name: String
    var coordinate: Coordinate
}

struct AppSettings: Codable, Equatable, Sendable {
    var onboarded = false
    /// Set when the user picks a place by hand; nil means "use Core Location".
    var manualPlace: SavedPlace?
    var radius = TrackingRadius.twentyFive
    var units = UnitSystem.imperial
    var theme = ThemeID.midnight
    var wallpaperEnabled = false
    var wallpaperLayout = WallpaperLayout.panorama
    var wallpaperOnAllDisplays = true
    var switchInterval = SwitchInterval.thirty
    var showInMenuBar = true
    var powerSaving = PowerSaving.automatic
    var demoMode = false
    var colourByAltitude = false
    var alertEmergencies = false
    var alertMilitary = false
    var alertRare = false
    var alertWatched = false
    /// Hex addresses, registrations, callsigns or type codes, uppercase.
    var watchlist: [String] = []

    init() {}

    /// Tolerates missing or unknown values so an update never wipes someone's preferences.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        let d = AppSettings()
        onboarded = read(.onboarded, d.onboarded)
        manualPlace = (try? c.decodeIfPresent(SavedPlace.self, forKey: .manualPlace)) ?? nil
        radius = read(.radius, d.radius)
        units = read(.units, d.units)
        theme = read(.theme, d.theme)
        wallpaperEnabled = read(.wallpaperEnabled, d.wallpaperEnabled)
        wallpaperLayout = read(.wallpaperLayout, d.wallpaperLayout)
        wallpaperOnAllDisplays = read(.wallpaperOnAllDisplays, d.wallpaperOnAllDisplays)
        switchInterval = read(.switchInterval, d.switchInterval)
        showInMenuBar = read(.showInMenuBar, d.showInMenuBar)
        powerSaving = read(.powerSaving, d.powerSaving)
        demoMode = read(.demoMode, d.demoMode)
        colourByAltitude = read(.colourByAltitude, d.colourByAltitude)
        alertEmergencies = read(.alertEmergencies, d.alertEmergencies)
        alertMilitary = read(.alertMilitary, d.alertMilitary)
        alertRare = read(.alertRare, d.alertRare)
        alertWatched = read(.alertWatched, d.alertWatched)
        watchlist = read(.watchlist, d.watchlist)
    }
}
