import AppKit
import Combine
import SwiftUI

/// Whether a wallpaper window can currently be seen at all.
@MainActor
final class WallpaperVisibility: ObservableObject {
    @Published var isVisible = true
}

/// One click-through, borderless window per display, at the public desktop window level:
/// above the system wallpaper, below desktop icons and every app window.
@MainActor
final class WallpaperController {
    private struct Surface { var window: NSWindow; var visibility: WallpaperVisibility; var occlusion: AnyCancellable }

    private let settings: SettingsStore
    private let tracker: FlightTracker
    private let power: PowerMonitor
    private var surfaces: [Surface] = []
    private var bag: Set<AnyCancellable> = []

    init(settings: SettingsStore, tracker: FlightTracker, power: PowerMonitor) {
        self.settings = settings
        self.tracker = tracker
        self.power = power
    }

    func start() {
        settings.$current.map { [$0.wallpaperEnabled && $0.onboarded, $0.wallpaperOnAllDisplays] }.removeDuplicates()
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.rebuild() }.store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .milliseconds(400), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuild() }.store(in: &bag)
    }

    private func rebuild() {
        for s in surfaces { s.occlusion.cancel(); s.window.orderOut(nil) }
        surfaces = []
        guard settings.current.wallpaperEnabled, settings.current.onboarded else { return }
        let screens = settings.current.wallpaperOnAllDisplays ? NSScreen.screens : Array(NSScreen.screens.prefix(1))
        surfaces = screens.map(makeSurface)
    }

    private func makeSurface(_ screen: NSScreen) -> Surface {
        let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        w.hasShadow = false
        w.isOpaque = true
        w.backgroundColor = .black
        w.canHide = false
        w.isExcludedFromWindowsMenu = true
        w.animationBehavior = .none
        w.setAccessibilityElement(false)

        // Keep content clear of the menu bar and Dock on this particular display.
        let f = screen.frame, v = screen.visibleFrame
        let insets = EdgeInsets(top: f.maxY - v.maxY, leading: v.minX - f.minX, bottom: v.minY - f.minY, trailing: f.maxX - v.maxX)
        let visibility = WallpaperVisibility()
        let host = NSHostingView(rootView: WallpaperView(insets: insets).environmentObject(settings).environmentObject(tracker)
            .environmentObject(power).environmentObject(visibility))
        host.sizingOptions = []
        if #available(macOS 13.3, *) { host.safeAreaRegions = [] }
        w.contentView = host
        w.setFrame(screen.frame, display: true)
        w.orderFront(nil)

        let occlusion = NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification, object: w)
            .sink { [weak w] _ in visibility.isVisible = w?.occlusionState.contains(.visible) ?? false }
        return Surface(window: w, visibility: visibility, occlusion: occlusion)
    }
}
