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
        store.current.demoMode = true
        store.current.manualPlace = DemoSky.fallbackPlace
        store.current.powerSaving = .off
        store.current.switchInterval = .never
        let location = LocationService(), power = PowerMonitor(), visibility = WallpaperVisibility()
        let tracker = FlightTracker(settings: store, location: location, power: power)
        power.ignoresConstraints = true
        tracker.start()
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        if let a = tracker.aircraft.first(where: { tracker.routes[$0.id] != nil }) { tracker.feature(a.id) }

        func shoot<V: View>(_ name: String, _ size: CGSize, _ view: V, settle: Double = 4) async {
            // A real off-screen window, because map tasks and timelines need a live view hierarchy.
            let w = NSWindow(contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: view.environmentObject(store).environmentObject(tracker).environmentObject(location)
                .environmentObject(power).environmentObject(visibility).frame(width: size.width, height: size.height))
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
        await shoot("about", CGSize(width: 400, height: 460), AboutView(), settle: 1)
        store.current.wallpaperLayout = .minimal
        await shoot("wallpaper-minimal", CGSize(width: 1440, height: 900), WallpaperView(insets: EdgeInsets(top: 25, leading: 0, bottom: 70, trailing: 0)))
    }
}
#endif
