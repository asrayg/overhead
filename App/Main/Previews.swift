#if DEBUG
import SwiftUI

/// Every screen, running on sample aircraft.
@MainActor
private struct PreviewStage<Content: View>: View {
    @StateObject private var settings: SettingsStore
    @StateObject private var tracker: FlightTracker
    @StateObject private var location: LocationService
    @StateObject private var power: PowerMonitor
    @StateObject private var visibility = WallpaperVisibility()
    @StateObject private var explorer: Explorer
    @StateObject private var logbook = Logbook(url: nil)
    @StateObject private var alerts: AlertCenter
    private let content: Content

    init(_ theme: ThemeID, @ViewBuilder content: () -> Content) {
        let store = SettingsStore(defaults: UserDefaults(suiteName: "previews")!)
        store.current.onboarded = true
        store.current.demoMode = true
        store.current.manualPlace = DemoSky.fallbackPlace
        store.current.theme = theme
        let location = LocationService(), power = PowerMonitor()
        _settings = StateObject(wrappedValue: store)
        _location = StateObject(wrappedValue: location)
        _power = StateObject(wrappedValue: power)
        let tracker = FlightTracker(settings: store, location: location, power: power)
        _tracker = StateObject(wrappedValue: tracker)
        _explorer = StateObject(wrappedValue: Explorer(tracker: tracker))
        _alerts = StateObject(wrappedValue: AlertCenter(settings: store))
        self.content = content()
    }

    var body: some View {
        content.environmentObject(settings).environmentObject(tracker).environmentObject(location).environmentObject(power)
            .environmentObject(visibility).environmentObject(explorer).environmentObject(logbook).environmentObject(alerts).onAppear { tracker.start() }
    }
}

struct Screens_Previews: PreviewProvider {
    static var previews: some View {
        ForEach(ThemeID.allCases) { id in
            PreviewStage(id) { MainView().frame(width: 1180, height: 760) }.previewDisplayName("Main, \(id.title)")
            PreviewStage(id) { WallpaperView(insets: EdgeInsets()).frame(width: 1440, height: 900) }.previewDisplayName("Wallpaper, \(id.title)")
        }
        PreviewStage(.midnight) { MenuBarPanel() }.previewDisplayName("Menu bar")
        PreviewStage(.midnight) { OnboardingView().frame(width: 1180, height: 760) }.previewDisplayName("Welcome")
        PreviewStage(.midnight) { AboutView() }.previewDisplayName("About")
    }
}
#endif
