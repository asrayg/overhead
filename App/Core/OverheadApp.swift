import Combine
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    let settings = SettingsStore()
    let location = LocationService()
    let power = PowerMonitor()
    let tracker: FlightTracker
    let wallpaper: WallpaperController
    let explorer: Explorer
    let logbook = Logbook()
    let alerts: AlertCenter
    /// Bumped to ask whichever scene is alive to open the main window.
    @Published var openRequests = 0
    private var bag: Set<AnyCancellable> = []

    private init() {
        tracker = FlightTracker(settings: settings, location: location, power: power)
        wallpaper = WallpaperController(settings: settings, tracker: tracker, power: power)
        explorer = Explorer(tracker: tracker)
        alerts = AlertCenter(settings: settings)
    }

    func start() {
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--demo-tour"), i > 0 {
            settings.current.onboarded = true
            settings.current.demoMode = true
            settings.current.wallpaperEnabled = true
        }
        #endif
        tracker.start()
        alerts.start()
        alerts.open = { [weak self] hex in self?.show(hex) }
        tracker.$aircraft.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] sky in
            guard let self, !self.settings.current.demoMode, let home = self.tracker.center, !sky.isEmpty else { return }
            self.logbook.record(sky, from: home)
            self.alerts.consider(sky, from: home)
        }.store(in: &bag)
        wallpaper.start()
        // Core Location runs only while its answer is actually being used.
        settings.$current.map { $0.onboarded && $0.manualPlace == nil && !$0.demoMode }.removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [location, settings] wanted in
                if wanted { location.start() } else if settings.current.onboarded { location.stop() }
            }
            .store(in: &bag)
    }

    /// Opens the main window on one aircraft, from a notification or the menu bar.
    func show(_ hex: String?) {
        NSApp.setActivationPolicy(.regular)
        openRequests += 1
        NSApp.activate(ignoringOtherApps: true)
        guard let hex else { return }
        explorer.showsLogbook = false
        if let a = tracker.aircraft.first(where: { $0.id == hex }) { explorer.select(a) } else {
            Task { if let a = try? await explorer.details.find(.hex(hex)).first { explorer.select(a, bringIntoView: true) } }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if RenderHarness.runIfRequested() { return }
        #endif
        AppModel.shared.start()
        // Dock icon only while a window is open; otherwise Overhead lives in the menu bar and on the desktop.
        for name in [NSWindow.willCloseNotification, NSWindow.didBecomeKeyNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in Self.updateDockPresence() }   // next turn, once the window has really gone
            })
        }
    }

    private static func updateDockPresence() {
        let hasWindow = NSApp.windows.contains { ($0.isVisible || $0.isMiniaturized) && $0.styleMask.contains(.titled) && !($0 is NSPanel) }
        let policy: NSApplication.ActivationPolicy = hasWindow || !AppModel.shared.settings.current.showInMenuBar ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }

    func applicationWillTerminate(_ notification: Notification) { AppModel.shared.logbook.save() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

enum WindowID { static let main = "main", settings = "settings", about = "about" }

@main
struct OverheadApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared
    @StateObject private var settings = AppModel.shared.settings

    /// SwiftUI writes this binding back while updating the scene. Passing an unchanged value on to the store would
    /// publish again, update the scene again, and hang the app (seen on macOS 15).
    private var menuBarVisible: Binding<Bool> {
        Binding(get: { settings.current.showInMenuBar }, set: { if $0 != settings.current.showInMenuBar { settings.current.showInMenuBar = $0 } })
    }

    var body: some Scene {
        Window("Overhead", id: WindowID.main) {
            RootView().environmentObject(model.settings).environmentObject(model.tracker).environmentObject(model.location)
                .environmentObject(model.power).environmentObject(model.explorer).environmentObject(model.logbook).environmentObject(model.alerts)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 760)
        .commands { OverheadCommands() }

        Window("Overhead Settings", id: WindowID.settings) {
            SettingsView().environmentObject(model.logbook).environmentObject(model.alerts).environmentObject(model.settings).environmentObject(model.tracker).environmentObject(model.location)
        }
        .windowResizability(.contentSize)

        Window("About Overhead", id: WindowID.about) { AboutView().environmentObject(model.settings) }
            .windowStyle(.hiddenTitleBar)
            .windowResizability(.contentSize)

        MenuBarExtra(isInserted: menuBarVisible) {
            MenuBarPanel().environmentObject(model.settings).environmentObject(model.tracker).environmentObject(model.location)
                .environmentObject(model.power)
        } label: {
            MenuBarLabel(model: model, tracker: model.tracker, settings: model.settings)
        }
        .menuBarExtraStyle(.window)
    }
}

struct OverheadCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(replacing: .appInfo) { Button("About Overhead") { openWindow(id: WindowID.about) } }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { openWindow(id: WindowID.settings) }.keyboardShortcut(",")
        }
    }
}
