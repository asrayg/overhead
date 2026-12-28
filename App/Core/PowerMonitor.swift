import AppKit
import Combine
import IOKit.ps

/// Knows when the Mac is asleep, locked, running hot or on battery.
@MainActor
final class PowerMonitor: ObservableObject {
    @Published private(set) var isAsleep = false
    @Published private(set) var onBattery = PowerMonitor.readOnBattery()
    @Published private(set) var systemConstrained = PowerMonitor.readConstrained()
    #if DEBUG
    /// Lets the render harness show full animation on a Mac that is saving power.
    var ignoresConstraints = false
    #endif
    private var bag: Set<AnyCancellable> = []
    private var reasons: Set<String> = []

    init() {
        let ws = NSWorkspace.shared.notificationCenter
        func watch(_ off: Notification.Name, _ on: Notification.Name, _ reason: String) {
            ws.publisher(for: off).sink { [weak self] _ in self?.set(reason, true) }.store(in: &bag)
            ws.publisher(for: on).sink { [weak self] _ in self?.set(reason, false) }.store(in: &bag)
        }
        watch(NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification, "sleep")
        watch(NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification, "screens")
        watch(NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification, "session")
        let nc = NotificationCenter.default
        nc.publisher(for: .NSProcessInfoPowerStateDidChange).merge(with: nc.publisher(for: ProcessInfo.thermalStateDidChangeNotification))
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refresh() }.store(in: &bag)
        Timer.publish(every: 30, tolerance: 10, on: .main, in: .common).autoconnect().sink { [weak self] _ in self?.refresh() }.store(in: &bag)
    }

    private func set(_ reason: String, _ active: Bool) {
        if active { reasons.insert(reason) } else { reasons.remove(reason) }
        if isAsleep != !reasons.isEmpty { isAsleep = !reasons.isEmpty }
        refresh()
    }

    private func refresh() {
        let b = Self.readOnBattery(), c = Self.readConstrained()
        if b != onBattery { onBattery = b }
        if c != systemConstrained { systemConstrained = c }
    }

    /// macOS Low Power Mode and thermal pressure are always respected; battery use follows the user's setting.
    func shouldSave(_ setting: PowerSaving) -> Bool {
        #if DEBUG
        if ignoresConstraints { return false }
        #endif
        if systemConstrained { return true }
        switch setting {
        case .always: return true
        case .automatic: return onBattery
        case .off: return false
        }
    }

    private static func readConstrained() -> Bool {
        let p = ProcessInfo.processInfo
        return p.isLowPowerModeEnabled || p.thermalState == .serious || p.thermalState == .critical
    }

    private static func readOnBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return type as String == kIOPSBatteryPowerValue
    }
}
