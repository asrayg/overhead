#if DEBUG
import SwiftUI

/// `Overhead --render <folder>` draws widgets, wallpaper and windows to PNG with sample data, then quits.
/// Handy for reviewing a design change without clicking through the app.
@MainActor
enum RenderHarness {
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--render"), i + 1 < args.count else { return false }
        Task {
            await render(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
        return true
    }

    private static func render(to folder: URL) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = SettingsStore(defaults: UserDefaults(suiteName: "render-\(ProcessInfo.processInfo.processIdentifier)")!)
        store.current.onboarded = true
        // `--live` draws the real sky instead of the sample one.
        let live = CommandLine.arguments.contains("--live")
        store.current.demoMode = !live
        store.current.manualPlace = live ? SavedPlace(name: "New York", coordinate: DemoSky.fallbackPlace.coordinate) : DemoSky.fallbackPlace
        store.current.powerSaving = .off
        store.current.switchInterval = .never
        let location = LocationService(), power = PowerMonitor(), visibility = WallpaperVisibility()
        let tracker = FlightTracker(settings: store, location: location, power: power)
        power.ignoresConstraints = true
        let explorer = Explorer(tracker: tracker), logbook = Logbook(url: nil), alerts = AlertCenter(settings: store)
        tracker.start()
        try? await Task.sleep(nanoseconds: live ? 9_000_000_000 : 1_500_000_000)
        if let a = tracker.aircraft.first(where: { tracker.routes[$0.id] != nil }) { tracker.feature(a.id) }

        // `--only main,detail` draws just the screens whose names start that way.
        let only = CommandLine.arguments.firstIndex(of: "--only").flatMap { i in
            i + 1 < CommandLine.arguments.count ? CommandLine.arguments[i + 1].split(separator: ",").map(String.init) : nil
        }

        // `--store` draws full windows at the App Store's 1440 x 900 points.
        let store1440 = CommandLine.arguments.contains("--store")

        func shoot<V: View>(_ name: String, _ asked: CGSize, _ view: V, settle: Double = 4) async {
            let size = store1440 && asked.width == 1180 ? CGSize(width: 1440, height: 900) : asked
            if let only, !only.contains(where: { name.hasPrefix($0) }) { return }
            // A real off-screen window, because map tasks and timelines need a live view hierarchy.
            let w = NSWindow(contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: view.environmentObject(store).environmentObject(tracker).environmentObject(location)
                .environmentObject(power).environmentObject(visibility).environmentObject(explorer).environmentObject(logbook).environmentObject(alerts).frame(width: size.width, height: size.height))
            w.contentView = host
            w.orderFrontRegardless()
            try? await Task.sleep(nanoseconds: UInt64(settle * 1e9))
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
            }
            w.orderOut(nil)
        }

        await shoot("onboarding", CGSize(width: 1180, height: 760), OnboardingView())
        await shoot("settings", CGSize(width: 480, height: 680), SettingsView(), settle: 1)
        for (theme, layout) in zip(ThemeID.allCases, WallpaperLayout.allCases.reversed()) {
            store.current.theme = theme
            store.current.wallpaperLayout = layout == .minimal ? .panorama : layout
            await shoot("main-\(theme.rawValue)", CGSize(width: 1180, height: 760), MainView())
            await shoot("wallpaper-\(theme.rawValue)", CGSize(width: 1440, height: 900),
                        WallpaperView(insets: EdgeInsets(top: 25, leading: 0, bottom: 70, trailing: 0)))
            await shoot("menu-\(theme.rawValue)", CGSize(width: 340, height: 740), MenuBarPanel(), settle: 3)
            guard let center = tracker.center else { continue }
            let sky = SkySnapshot(date: Date(), center: center, placeName: "", radius: .twentyFive, units: .imperial, theme: theme, isDemo: true,
                                  source: "", aircraft: tracker.aircraft, featuredID: tracker.featuredID, routes: tracker.routes)
            let map = await BaseMapRenderer.shared.image(for: LargeFace.projection(sky), theme: .of(theme))
            let bg = Theme.of(theme).background
            await shoot("widget-small-\(theme.rawValue)", CGSize(width: 170, height: 170), SmallFace(sky: sky, now: Date()).padding(16).background(bg), settle: 0.3)
            await shoot("widget-medium-\(theme.rawValue)", CGSize(width: 364, height: 170), MediumFace(sky: sky, now: Date()).padding(16).background(bg), settle: 0.3)
            await shoot("widget-large-\(theme.rawValue)", CGSize(width: 364, height: 382), LargeFace(sky: sky, now: Date(), map: map).padding(16).background(bg), settle: 0.3)
        }
        if let a = tracker.aircraft.first(where: { tracker.routes[$0.id] != nil && ($0.verticalRate ?? 0) != 0 }) ?? tracker.aircraft.first {
            explorer.select(a)
            store.current.colourByAltitude = true
            await shoot("detail", CGSize(width: 1180, height: 1500), MainView(), settle: live ? 14 : 4)
            explorer.showWholeRoute()
            await shoot("detail-route", CGSize(width: 1180, height: 760), MainView())
            store.current.colourByAltitude = false
        }
        if let jfk = ReferenceData.shared.airports.first(where: { $0.icao == "KJFK" }) {
            explorer.select(jfk, bringIntoView: true)
            await shoot("airport", CGSize(width: 1180, height: 1100), MainView(), settle: 6)
        }
        // Rename the sample aircraft so the logbook, which ignores demonstration traffic, has something to draw.
        for (n, day) in [0.0, 2, 3, 9].enumerated() {
            logbook.record(tracker.aircraft.dropFirst(n).enumerated().map { i, a in var b = a; b.id = String(format: "abc%03d", i + n); b.year = "\(1994 + i * 4)"; return b },
                           from: DemoSky.fallbackPlace.coordinate, now: Date().addingTimeInterval(-86_400 * (9 - day)))
        }
        explorer.camera = nil
        explorer.close(); explorer.close()
        explorer.showsLogbook = true
        await shoot("logbook", CGSize(width: 1180, height: 760), MainView(), settle: 1)
        explorer.showsLogbook = false
        await shoot("about", CGSize(width: 400, height: 520), AboutView(), settle: 1)
        store.current.wallpaperLayout = .minimal
        await shoot("wallpaper-minimal", CGSize(width: 1440, height: 900), WallpaperView(insets: EdgeInsets(top: 25, leading: 0, bottom: 70, trailing: 0)))
    }
}
#endif
