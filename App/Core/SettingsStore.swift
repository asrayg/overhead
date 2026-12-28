import Foundation
import ServiceManagement

@MainActor
final class SettingsStore: ObservableObject {
    @Published var current: AppSettings {
        didSet {
            guard current != oldValue, let d = try? JSONEncoder().encode(current) else { return }
            defaults.set(d, forKey: Self.key)
        }
    }
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var launchAtLoginNote: String?

    private static let key = "settings"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        current = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) } ?? AppSettings()
    }

    /// The system owns this state (it can be changed in System Settings), so it is read back rather than stored.
    func setLaunchAtLogin(_ on: Bool) {
        launchAtLoginNote = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            launchAtLoginNote = "macOS wouldn't change this. Move Overhead to Applications and try again."
        }
        refreshLaunchAtLogin()
    }

    func refreshLaunchAtLogin() {
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled
        if status == .requiresApproval { launchAtLoginNote = "Allow Overhead in System Settings, General, Login Items." }
    }
}
