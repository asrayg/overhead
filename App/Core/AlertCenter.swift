import Foundation
import UserNotifications

enum AlertRules {
    enum Reason: Equatable { case emergency(String), watched, military, rare }

    /// Types most people wait years to see.
    static let rareTypes: Set<String> = [
        "A388", "B741", "B742", "B743", "B744", "B748", "BLCF", "B74S", "A124", "A3ST", "A337", "A342", "A343", "A345", "A346", "MD11", "DC10", "DC3", "DC6", "L101",
        "B703", "B720", "B52", "B1", "B2", "U2", "SR71", "F14", "F16", "F18S", "F18H", "F22", "F35", "A10", "C5M", "E3TF", "E3CF", "E4", "B29", "B17", "P51", "SPIT", "V22", "WB57",
    ]

    static func reason(for a: Aircraft, _ s: AppSettings) -> Reason? {
        if s.alertEmergencies, let what = a.emergencyDescription { return .emergency(what) }
        if s.alertWatched, isWatched(a, s.watchlist) { return .watched }
        if s.alertMilitary, a.isMilitary { return .military }
        if s.alertRare, let t = a.typeCode, rareTypes.contains(t) { return .rare }
        return nil
    }

    static func isWatched(_ a: Aircraft, _ list: [String]) -> Bool {
        let names = [a.id, a.registration, a.callsign, a.typeCode].compactMap { $0?.uppercased() }
        return list.contains { names.contains($0) }
    }
}

@MainActor
final class AlertCenter: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var isBlocked = false
    var open: ((String) -> Void)?
    private var told: [String: Date] = [:]
    private let settings: SettingsStore

    init(settings: SettingsStore) { self.settings = settings }

    func start() { UNUserNotificationCenter.current().delegate = self; refresh() }

    /// Asks only when someone first turns an alert on.
    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in Task { @MainActor in self.refresh() } }
    }

    func refresh() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let blocked = s.authorizationStatus == .denied
            Task { @MainActor in self.isBlocked = blocked }
        }
    }

    func consider(_ sky: [Aircraft], from observer: Coordinate, now: Date = Date()) {
        told = told.filter { now.timeIntervalSince($0.value) < 6 * 3600 }
        let fmt = FlightFormatter(units: settings.current.units)
        for a in sky where told[a.id] == nil && !a.id.hasPrefix("demo-") {
            guard let reason = AlertRules.reason(for: a, settings.current) else { continue }
            told[a.id] = now
            let c = UNMutableNotificationContent(), name = FlightIdentity(a).title
            switch reason {
            case .emergency(let what): c.title = "\(name): \(what)"
            case .watched: c.title = "\(name) is overhead"
            case .military: c.title = "Military aircraft nearby: \(name)"
            case .rare: c.title = "Rare visitor: \(a.modelName ?? name)"
            }
            let away = observer.bearing(to: a.coordinate)
            c.body = [a.modelName, "\(fmt.distance(a.distance(from: observer)).joined) \(Coordinate.compass(away))", fmt.altitude(a).isAvailable ? fmt.altitude(a).joined : nil]
                .compactMap { $0 }.joined(separator: ", ")
            c.sound = .default
            c.userInfo = ["hex": a.id]
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: a.id, content: c, trigger: nil))
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let hex = response.notification.request.content.userInfo["hex"] as? String else { return }
        await MainActor.run { self.open?(hex) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}
