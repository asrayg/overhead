import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var location: LocationService
    @State private var step = 0
    @State private var revealed = false
    private let theme = Theme.of(.midnight)

    var body: some View {
        ZStack {
            theme.background
            Contrails(theme: theme)
            Group {
                switch step {
                case 0: greeting
                case 1: place
                default: look
                }
            }
            .transition(.opacity)
            .padding(60)
        }
        .ignoresSafeArea()
        .onAppear { withAnimation(.easeOut(duration: 2).delay(0.6)) { revealed = true } }
    }

    /// The gift copy always greets Anvay. A copy from the App Store does so only on his Mac, since anyone might open it.
    private static var greeting: String {
        let fromStore = Bundle.main.appStoreReceiptURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        let isHis = NSFullUserName().localizedCaseInsensitiveContains("Anvay")
        return fromStore && !isHis ? "There's a whole world flying above you." : "Anvay, there's a whole world flying above you."
    }

    private var greeting: some View {
        VStack(spacing: 44) {
            Text(Self.greeting)
                .font(.system(size: 46, weight: .light)).foregroundColor(theme.text).multilineTextAlignment(.center)
                .lineSpacing(8).frame(maxWidth: 680)
            button("Look up") { advance() }
        }
        .opacity(revealed ? 1 : 0)
    }

    private var place: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("Where should Overhead look?", "Your location stays on this Mac. Flight services only ever see it rounded to about a kilometre.")
            if location.place != nil && settings.current.manualPlace == nil {
                chosen(location.place!.name)
            } else {
                switch location.state {
                case .locating: Text("Finding you…").font(.system(size: 14)).foregroundColor(theme.secondary)
                case .denied: Text("Location access is off, which is fine. Pick a place instead.").font(.system(size: 14)).foregroundColor(theme.secondary)
                case .unavailable: Text("Your Mac couldn't work out where it is. Pick a place instead.").font(.system(size: 14)).foregroundColor(theme.secondary)
                default: button("Use my location") { settings.current.manualPlace = nil; location.start() }
                }
            }
            PlaceSearch(theme: theme)
            if settings.current.manualPlace != nil || location.place != nil { button("Continue") { advance() } }
            Button("Explore with sample aircraft instead") { settings.current.demoMode = true; advance() }
                .buttonStyle(.plain).font(.system(size: 12)).foregroundColor(theme.secondary)
        }
        .frame(width: 460, alignment: .leading)
    }

    private var look: some View {
        VStack(alignment: .leading, spacing: 28) {
            heading("Make it yours", "You can change any of this later in Settings.")
            ThemePicker()
            Toggle("Turn my desktop into a live sky", isOn: $settings.current.wallpaperEnabled).toggleStyle(.switch)
                .font(.system(size: 14)).foregroundColor(theme.text).tint(theme.accent)
            button("Start watching") { settings.current.onboarded = true }
        }
        .frame(width: 560, alignment: .leading)
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 32, weight: .light)).foregroundColor(theme.text)
            Text(detail).font(.system(size: 14)).foregroundColor(theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chosen(_ name: String) -> some View {
        HStack(spacing: 8) { Circle().fill(theme.accent).frame(width: 6, height: 6); Text(name).foregroundColor(theme.text) }.font(.system(size: 15, weight: .medium))
    }

    private func button(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 14, weight: .medium)).foregroundColor(theme.text).padding(.horizontal, 22).padding(.vertical, 10)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.accent, lineWidth: 1)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).keyboardShortcut(.defaultAction)
    }

    private func advance() { withAnimation(.easeInOut(duration: 0.8)) { step += 1 } }
}

/// A few aircraft crossing very slowly, each drawing its own trail.
private struct Contrails: View {
    var theme: Theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let flights: [(y: Double, slope: Double, period: Double, phase: Double, size: Double)] = [
        (0.18, -0.10, 46, 0.12, 15), (0.80, -0.22, 62, 0.48, 11), (0.92, -0.06, 38, 0.80, 19), (0.10, 0.12, 74, 0.66, 9),
    ]
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { t in
            Canvas { ctx, size in
                for f in flights {
                    let k = (t.date.timeIntervalSinceReferenceDate / f.period + f.phase).truncatingRemainder(dividingBy: 1)
                    let x = -200 + (size.width + 600) * k, y = size.height * f.y + x * f.slope
                    let angle = atan(f.slope)
                    for i in 0..<30 {
                        let a = Double(i) * 11 + 14, b = a + 11
                        var p = Path()
                        p.move(to: CGPoint(x: x - cos(angle) * a, y: y - sin(angle) * a))
                        p.addLine(to: CGPoint(x: x - cos(angle) * b, y: y - sin(angle) * b))
                        ctx.stroke(p, with: .color(theme.text.opacity(0.28 * (1 - Double(i) / 30))), lineWidth: 1)
                    }
                    let glyph = AircraftGlyph.path(.jet).applying(CGAffineTransform(scaleX: f.size / 2, y: f.size / 2)
                        .concatenating(.init(rotationAngle: angle + .pi / 2)).concatenating(.init(translationX: x, y: y)))
                    ctx.fill(glyph, with: .color(theme.text.opacity(0.7)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct PlaceSearch: View {
    @EnvironmentObject private var settings: SettingsStore
    var theme: Theme
    @State private var query = ""
    @State private var note: String?
    @State private var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("City, address, airport code or coordinates", text: $query).textFieldStyle(.roundedBorder).onSubmit(search).disabled(busy)
            if let note { Text(note).font(.system(size: 12)).foregroundColor(theme.secondary) } else if let p = settings.current.manualPlace {
                Text("Watching the sky over \(p.name)").font(.system(size: 12)).foregroundColor(theme.secondary)
            }
        }
    }
    private func search() {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        busy = true; note = "Searching…"
        Task {
            defer { busy = false }
            do {
                settings.current.manualPlace = try await LocationService.search(query)
                note = nil; query = ""
            } catch LocationService.SearchError.offline {
                note = "Search needs an internet connection. An airport code like JFK works offline."
            } catch { note = "No place found for “\(query)”. Try a city or an airport code." }
        }
    }
}

struct ThemePicker: View {
    @EnvironmentObject private var settings: SettingsStore
    var body: some View {
        HStack(spacing: 14) {
            ForEach(ThemeID.allCases) { id in
                let t = Theme.of(id), on = settings.current.theme == id
                Button { settings.current.theme = id } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        ZStack {
                            t.background
                            if id == .departure {
                                HStack(spacing: 3) { ForEach(["B", "A", "1", "7"], id: \.self) { c in
                                    Text(c).font(t.readout(19, .semibold)).foregroundColor(t.text).frame(width: 20, height: 30)
                                        .background(RoundedRectangle(cornerRadius: 2).fill(Color(rgb: 0x262623)))
                                        .overlay(Rectangle().fill(t.background).frame(height: 1))
                                } }
                            } else {
                                ForEach([1.0, 0.6, 0.25], id: \.self) { Circle().stroke(t.line, lineWidth: 1).frame(width: 74 * $0) }
                                AircraftIcon(heading: 50, size: 18).foregroundColor(t.accent)
                            }
                        }
                        .frame(height: 92).clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? t.accent : t.line.opacity(0.5), lineWidth: on ? 2 : 1))
                        Text(id.title).font(.system(size: 13, weight: on ? .semibold : .regular)).foregroundColor(on ? .primary : .secondary)
                    }
                }
                .buttonStyle(.plain).accessibilityLabel("\(id.title) theme").accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
