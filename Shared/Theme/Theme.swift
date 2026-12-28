import SwiftUI

struct Theme: Equatable {
    var id: ThemeID
    var background: Color      // the room
    var panel: Color           // instrument faces
    var line: Color            // hairlines and map graphics
    var text: Color
    var secondary: Color
    var accent: Color
    /// Two-tone map ramp, dark to light, as sRGB components.
    var mapLow: SIMD3<Double>
    var mapHigh: SIMD3<Double>
    var design: Font.Design

    static func of(_ id: ThemeID) -> Theme {
        switch id {
        case .radar:
            return Theme(id: id, background: Color(rgb: 0x030A06), panel: Color(rgb: 0x06130C), line: Color(rgb: 0x2F8F5B),
                         text: Color(rgb: 0xC9F7DA), secondary: Color(rgb: 0x5FA87E), accent: Color(rgb: 0x4DFF9A),
                         mapLow: [0.010, 0.035, 0.022], mapHigh: [0.12, 0.42, 0.26], design: .monospaced)
        case .departure:
            return Theme(id: id, background: Color(rgb: 0x0B0B0A), panel: Color(rgb: 0x141413), line: Color(rgb: 0x6A6152),
                         text: Color(rgb: 0xF3EFE4), secondary: Color(rgb: 0x9A9384), accent: Color(rgb: 0xFFB52E),
                         mapLow: [0.040, 0.040, 0.037], mapHigh: [0.33, 0.30, 0.25], design: .default)
        case .midnight:
            return Theme(id: id, background: Color(rgb: 0x050912), panel: Color(rgb: 0x0A111F), line: Color(rgb: 0x3A5580),
                         text: Color(rgb: 0xEDF2FA), secondary: Color(rgb: 0x8494AE), accent: Color(rgb: 0x4CA6FF),
                         mapLow: [0.018, 0.034, 0.068], mapHigh: [0.20, 0.31, 0.47], design: .default)
        }
    }

    static let alarm = Color(rgb: 0xFF6B5E)
    static let caution = Color(rgb: 0xFFB52E)

    /// One hue, dark to light with height, so altitude reads as a scale rather than as categories.
    func altitudeColour(_ feet: Int?) -> Color {
        let k = min(1, max(0, Double(feet ?? 0) / 40_000))
        let hue: Double = id == .radar ? 0.40 : id == .departure ? 0.105 : 0.58
        return Color(hue: hue, saturation: 0.85 - 0.70 * k, brightness: 0.58 + 0.42 * k)
    }

    /// Names and headings.
    func label(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: design) }
    /// Every number is monospaced so readouts don't jitter.
    func readout(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: .monospaced) }
}

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }
}
