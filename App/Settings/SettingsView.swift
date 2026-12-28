import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var tracker: FlightTracker
    @EnvironmentObject private var alerts: AlertCenter
    @EnvironmentObject private var logbook: Logbook
    @State private var watchText = ""
    @State private var confirmsErase = false

    var body: some View {
        Form {
            Section("Sky") {
                Picker("Location", selection: useMine) {
                    Text("Current location").tag(true)
                    Text("Chosen place").tag(false)
                }
                if settings.current.manualPlace != nil || !usingMine {
                    PlaceSearch(theme: .of(.midnight))
                } else if location.state == .denied {
                    LabeledContent("Location access is off for Overhead.") {
                        Button("Open System Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
                        }
                    }
                } else if location.state == .unavailable {
                    Text("Your Mac can't work out where it is. Turn on Wi-Fi or choose a place.").foregroundColor(.secondary)
                }
                Picker("Radius", selection: $settings.current.radius) {
                    ForEach(TrackingRadius.allCases) { Text(FlightFormatter(units: settings.current.units).radius($0).joined).tag($0) }
                }
                Picker("Switch aircraft", selection: $settings.current.switchInterval) { ForEach(SwitchInterval.allCases) { Text($0.title).tag($0) } }
                Picker("Units", selection: $settings.current.units) { ForEach(UnitSystem.allCases) { Text($0.title).tag($0) } }
            }
            Section("Look") { ThemePicker().padding(.vertical, 4) }
            Section("Alerts") {
                Toggle("Emergencies", isOn: alert(\.alertEmergencies))
                Toggle("Military aircraft", isOn: alert(\.alertMilitary))
                Toggle("Rare types, like the A380 or 747", isOn: alert(\.alertRare))
                Toggle("My watchlist", isOn: alert(\.alertWatched))
                TextField("Add a registration, callsign or type", text: $watchText).onSubmit {
                    let key = watchText.uppercased().filter { !$0.isWhitespace }
                    if !key.isEmpty && !settings.current.watchlist.contains(key) { settings.current.watchlist.append(key) }
                    watchText = ""
                }
                ForEach(settings.current.watchlist, id: \.self) { key in
                    LabeledContent(key) { Button("Remove") { settings.current.watchlist.removeAll { $0 == key } } }
                }
                if alerts.isBlocked { Text("Notifications are off for Overhead in System Settings.").font(.caption).foregroundColor(.secondary) }
            }
            Section("Live wallpaper") {
                Toggle("Show on desktop", isOn: $settings.current.wallpaperEnabled)
                Picker("Layout", selection: $settings.current.wallpaperLayout) { ForEach(WallpaperLayout.allCases) { Text($0.title).tag($0) } }
                Text(settings.current.wallpaperLayout.summary).font(.caption).foregroundColor(.secondary)
                Toggle("Use every display", isOn: $settings.current.wallpaperOnAllDisplays)
            }
            Section("This Mac") {
                Toggle("Show in menu bar", isOn: $settings.current.showInMenuBar)
                Toggle("Open at login", isOn: Binding(get: { settings.launchAtLogin }, set: { settings.setLaunchAtLogin($0) }))
                if let note = settings.launchAtLoginNote { Text(note).font(.caption).foregroundColor(.secondary) }
                Picker("Save power", selection: $settings.current.powerSaving) { ForEach(PowerSaving.allCases) { Text($0.title).tag($0) } }
                Text("Slows animation and updates. Always on in Low Power Mode.").font(.caption).foregroundColor(.secondary)
            }
            Section("Logbook") {
                LabeledContent("\(logbook.entries.count) aircraft recorded on this Mac") {
                    Button("Erase…") { confirmsErase = true }.disabled(logbook.entries.isEmpty)
                }
                .confirmationDialog("Erase the whole logbook?", isPresented: $confirmsErase) {
                    Button("Erase logbook", role: .destructive) { logbook.erase() }
                } message: { Text("Every recorded aircraft and visit will be deleted. This can't be undone.") }
            }
            Section {
                Toggle("Demonstration mode", isOn: $settings.current.demoMode)
                Text("Shows invented sample aircraft instead of the real sky.").font(.caption).foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 680)
        .preferredColorScheme(.dark)
        .onAppear { settings.refreshLaunchAtLogin(); alerts.refresh() }
    }

    private func alert(_ key: WritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(get: { settings.current[keyPath: key] }, set: { on in
            settings.current[keyPath: key] = on
            if on { alerts.requestPermission() }
        })
    }

    @State private var choosing = false
    private var usingMine: Bool { settings.current.manualPlace == nil && !choosing }
    private var useMine: Binding<Bool> {
        Binding(get: { usingMine }, set: { mine in
            choosing = !mine
            if mine { settings.current.manualPlace = nil; location.start() }
        })
    }
}

struct AboutView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var dedication = false
    var body: some View {
        let theme = Theme.of(settings.current.theme)
        VStack(spacing: 0) {
            Button { withAnimation(.easeInOut(duration: 1.2)) { dedication.toggle() } } label: {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 104, height: 104)
            }
            .buttonStyle(.plain).help("Look a little closer").accessibilityLabel("Show dedication")
            Text("Overhead").font(theme.label(24, .medium)).foregroundColor(theme.text).padding(.top, 14)
            ZStack {
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                    .font(theme.readout(11, .regular)).foregroundColor(theme.secondary).opacity(dedication ? 0 : 1)
                Text("For Anvay, from Asray.").font(theme.label(15)).foregroundColor(theme.accent).opacity(dedication ? 1 : 0)
            }
            .padding(.top, 8)
            Hairline(theme: theme).padding(.vertical, 22)
            VStack(alignment: .leading, spacing: 7) {
                if !Edition.isOpenData { credit("Live positions", "adsb.fi", "https://adsb.fi") }
                credit(Edition.isOpenData ? "Live positions, ODbL 1.0" : "Fallback positions, ODbL 1.0", "adsb.lol", "https://www.adsb.lol")
                credit("Routes and airlines, CC0", "VRS standing data", "https://github.com/vradarserver/standing-data")
                credit("Airport weather", "Aviation Weather Center", "https://aviationweather.gov")
                if !Edition.isOpenData { credit("Aircraft photos", "airport-data.com", "https://airport-data.com") }
                credit("Airports, public domain", "OurAirports", "https://ourairports.com/data/")
            }
            Text("Built from volunteer receivers. Not for navigation.").font(theme.label(11)).foregroundColor(theme.secondary).padding(.top, 18)
        }
        .padding(EdgeInsets(top: 44, leading: 34, bottom: 30, trailing: 34))
        .frame(width: 400)
        .background(theme.background)
        .preferredColorScheme(.dark)
    }
    private func credit(_ what: String, _ who: String, _ url: String) -> some View {
        let theme = Theme.of(settings.current.theme)
        return HStack {
            Text(what).foregroundColor(theme.secondary)
            Spacer()
            Link(who, destination: URL(string: url)!).foregroundColor(theme.text)
        }
        .font(theme.label(12))
    }
}
