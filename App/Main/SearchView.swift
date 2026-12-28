import SwiftUI

/// Finds any aircraft in the world that receivers can currently hear, plus airports.
struct SearchView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var tracker: FlightTracker
    @EnvironmentObject private var explorer: Explorer
    @State private var text = ""
    @State private var results: [Aircraft] = []
    @State private var airports: [Airport] = []
    @State private var note: String?
    @State private var task: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        let theme = Theme.of(settings.current.theme), fmt = FlightFormatter(units: settings.current.units)
        VStack(alignment: .leading, spacing: 16) {
            TextField("Flight, registration, hex or airport", text: $text).textFieldStyle(.roundedBorder).focused($focused).onSubmit(search)
                .onChange(of: text) { q in airports = Self.airports(matching: q) }
            HStack(spacing: 18) {
                Button("Military aloft") { run([.military], "No military aircraft with a known position right now.") }
                Button("Emergencies") { run([.squawk("7700"), .squawk("7600"), .squawk("7500")], "No emergency squawks anywhere right now.", all: true) }
            }
            .buttonStyle(.plain).font(theme.label(13, .medium)).foregroundColor(theme.accent).disabled(tracker.isDemo)
            if let note { Text(note).font(theme.label(13)).foregroundColor(theme.secondary).fixedSize(horizontal: false, vertical: true) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(airports) { a in
                        row(a.code, a.name, a.city ?? "", theme) { explorer.select(a, bringIntoView: true) }
                    }
                    ForEach(results) { a in
                        row(tracker.title(a), a.modelName ?? "Type unavailable", fmt.altitude(a).joined, theme) { explorer.select(a, bringIntoView: true) }
                    }
                }
            }
        }
        .padding(EdgeInsets(top: 4, leading: 26, bottom: 24, trailing: 26))
        .onAppear { focused = true }
        .onDisappear { task?.cancel() }
    }

    private func row(_ title: String, _ detail: String, _ value: String, _ theme: Theme, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(theme.readout(13, .semibold)).foregroundColor(theme.text)
                    Text(detail).font(theme.label(12)).foregroundColor(theme.secondary)
                }
                Spacer()
                Text(value).font(theme.readout(12, .regular)).foregroundColor(theme.secondary)
            }
            .lineLimit(1).padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func search() {
        let q = text.uppercased().filter { !$0.isWhitespace }
        guard !q.isEmpty else { return }
        let local = tracker.aircraft.filter { a in
            [a.callsign, a.registration, a.typeCode, tracker.title(a).filter { !$0.isWhitespace }].contains { $0?.uppercased().hasPrefix(q) == true }
        }
        if !local.isEmpty { results = local; note = nil; return }
        if tracker.isDemo { results = []; note = "Worldwide search is off in demonstration mode."; return }
        let queries = DetailService.queries(for: text)
        guard !queries.isEmpty else { results = []; if airports.isEmpty { note = "Try a flight like BA178 or a registration like N590JB." }; return }
        run(queries, "Nothing called \(q) is being received right now. It may be parked, or over an area without receivers.")
    }

    /// Tries each lookup in turn; stops at the first with results unless asked for all.
    private func run(_ queries: [DetailService.Query], _ empty: String, all: Bool = false) {
        task?.cancel()
        results = []; note = "Searching…"
        task = Task {
            var found: [Aircraft] = []
            do {
                for q in queries {
                    found += try await explorer.details.find(q)
                    if Task.isCancelled { return }
                    if !found.isEmpty && !all { break }
                }
                results = found
                note = found.isEmpty ? (airports.isEmpty ? empty : nil) : nil
            } catch { if !Task.isCancelled { note = "Search can't be reached right now. Try again in a moment." } }
        }
    }

    static func airports(matching text: String) -> [Airport] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard q.count >= 3 else { return [] }
        let u = q.uppercased()
        let exact = ReferenceData.shared.airports.filter { $0.iata == u || $0.icao == u }
        if !exact.isEmpty { return exact }
        return Array(ReferenceData.shared.airports.filter { $0.kind != .small && ($0.city?.range(of: q, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil
            || $0.name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil) }.sorted { ($0.kind == .large ? 0 : 1, $0.name) < ($1.kind == .large ? 0 : 1, $1.name) }.prefix(6))
    }
}
