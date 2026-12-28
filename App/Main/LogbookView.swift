import SwiftUI

struct LogbookView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var logbook: Logbook
    @EnvironmentObject private var explorer: Explorer
    @State private var mode = Mode.aircraft
    @State private var order = Order.recent
    @State private var filter = ""
    @State private var note: String?

    private enum Mode: String, CaseIterable { case aircraft = "Aircraft", types = "Types", airlines = "Airlines" }
    private enum Order: String, CaseIterable, Identifiable {
        case recent = "Most recent", visits = "Most visits", closest = "Closest pass", highest = "Highest", fastest = "Fastest", oldest = "Oldest aircraft"
        var id: String { rawValue }
    }

    var body: some View {
        let theme = Theme.of(settings.current.theme), fmt = FlightFormatter(units: settings.current.units)
        let all = Array(logbook.entries.values), types = logbook.tally(\.model), airlines = logbook.tally(\.airline)
        VStack(alignment: .leading, spacing: 0) {
            Text("Logbook").font(theme.label(30, .medium)).foregroundColor(theme.text)
            Text(all.isEmpty ? "Aircraft that pass within range are recorded here automatically." :
                "\(all.count) aircraft, \(types.count) types and \(airlines.count) airlines since \(all.map(\.firstSeen).min()!.formatted(date: .abbreviated, time: .omitted))")
                .font(theme.label(14)).foregroundColor(theme.secondary).padding(.top, 6)
            if !all.isEmpty {
                records(all, theme, fmt).padding(.top, 26)
                HStack(spacing: 24) {
                    Choice(options: Mode.allCases, selection: $mode, theme: theme) { $0.rawValue }.frame(width: 280)
                    Spacer()
                    TextField("Filter", text: $filter).textFieldStyle(.roundedBorder).frame(width: 150)
                    if mode == .aircraft { Picker("Sort", selection: $order) { ForEach(Order.allCases) { Text($0.rawValue).tag($0) } }.labelsHidden().frame(width: 150) }
                }
                .padding(.top, 28)
                if let note { Text(note).font(theme.label(12)).foregroundColor(theme.secondary).padding(.top, 10) }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        switch mode {
                        case .aircraft: ForEach(sorted(all).prefix(1000)) { entry($0, theme, fmt) }
                        case .types: ForEach(types.filter { matches($0.name) }) { tally($0, types[0].count, theme) }
                        case .airlines: ForEach(airlines.filter { matches($0.name) }) { tally($0, airlines[0].count, theme) }
                        }
                    }
                    .padding(.trailing, 14)
                }
                .padding(.top, 12)
            }
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: 50, leading: 44, bottom: 20, trailing: 30))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.background)
    }

    private func records(_ all: [LogEntry], _ theme: Theme, _ fmt: FlightFormatter) -> some View {
        HStack(alignment: .top, spacing: 34) {
            if let e = all.min(by: { $0.closestMetres < $1.closestMetres }) { record("Closest pass", fmt.distance(e.closestMetres).joined, e, theme) }
            if let e = all.max(by: { $0.highestFeet ?? 0 < $1.highestFeet ?? 0 }), let v = e.highestFeet { record("Highest", fmt.height(v).joined, e, theme) }
            if let e = all.max(by: { $0.fastestKnots ?? 0 < $1.fastestKnots ?? 0 }), let v = e.fastestKnots { record("Fastest", fmt.speed(knots: v).joined, e, theme) }
            if let e = all.filter({ $0.year != nil }).min(by: { $0.year! < $1.year! }) { record("Oldest", e.year!, e, theme) }
        }
    }

    private func record(_ name: String, _ value: String, _ e: LogEntry, _ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(theme.label(12)).foregroundColor(theme.secondary)
            Text(value).font(theme.readout(20)).foregroundColor(theme.text)
            Text(e.registration ?? e.title).font(theme.readout(12, .regular)).foregroundColor(theme.accent)
        }
        .lineLimit(1).accessibilityElement(children: .combine)
    }

    private func matches(_ s: String?) -> Bool { filter.isEmpty || s?.localizedCaseInsensitiveContains(filter) == true }

    private func sorted(_ all: [LogEntry]) -> [LogEntry] {
        let list = all.filter { matches($0.title) || matches($0.registration) || matches($0.model) || matches($0.airline) || matches($0.typeCode) }
        switch order {
        case .recent: return list.sorted { $0.lastSeen > $1.lastSeen }
        case .visits: return list.sorted { ($0.visits, $0.lastSeen) > ($1.visits, $1.lastSeen) }
        case .closest: return list.sorted { $0.closestMetres < $1.closestMetres }
        case .highest: return list.sorted { $0.highestFeet ?? 0 > $1.highestFeet ?? 0 }
        case .fastest: return list.sorted { $0.fastestKnots ?? 0 > $1.fastestKnots ?? 0 }
        case .oldest: return list.sorted { $0.year ?? "9999" < $1.year ?? "9999" }
        }
    }

    private func value(_ e: LogEntry, _ fmt: FlightFormatter) -> String {
        switch order {
        case .recent: return e.lastSeen.formatted(.relative(presentation: .named))
        case .visits: return "\(e.visits) \(e.visits == 1 ? "visit" : "visits")"
        case .closest: return fmt.distance(e.closestMetres).joined
        case .highest: return e.highestFeet.map { fmt.height($0).joined } ?? "—"
        case .fastest: return e.fastestKnots.map { fmt.speed(knots: $0).joined } ?? "—"
        case .oldest: return e.year ?? "—"
        }
    }

    private func entry(_ e: LogEntry, _ theme: Theme, _ fmt: FlightFormatter) -> some View {
        Button { open(e) } label: {
            HStack(spacing: 14) {
                Text(e.registration ?? e.id.uppercased()).font(theme.readout(13, .semibold)).foregroundColor(theme.text).frame(width: 86, alignment: .leading)
                Text(e.model ?? "Type unavailable").font(theme.label(13)).foregroundColor(theme.text).frame(maxWidth: .infinity, alignment: .leading)
                Text(e.airline ?? (e.military ? "Military" : "")).font(theme.label(13)).foregroundColor(theme.secondary).frame(maxWidth: .infinity, alignment: .leading)
                Text(value(e, fmt)).font(theme.readout(12, .regular)).foregroundColor(theme.accent).frame(width: 120, alignment: .trailing)
            }
            .lineLimit(1).padding(.vertical, 8).overlay(alignment: .bottom) { Rectangle().fill(theme.line.opacity(0.25)).frame(height: 1) }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func tally(_ t: Logbook.Tally, _ top: Int, _ theme: Theme) -> some View {
        HStack(spacing: 14) {
            Text(t.name).font(theme.label(13)).foregroundColor(theme.text).lineLimit(1).frame(width: 230, alignment: .leading)
            GeometryReader { g in RoundedRectangle(cornerRadius: 3).fill(theme.accent.opacity(0.75)).frame(width: max(3, g.size.width * CGFloat(t.count) / CGFloat(max(1, top)))) }.frame(height: 8)
            Text("\(t.count)").font(theme.readout(12)).foregroundColor(theme.text).frame(width: 44, alignment: .trailing)
        }
        .padding(.vertical, 7).accessibilityElement(children: .combine)
    }

    private func open(_ e: LogEntry) {
        note = "Looking for \(e.registration ?? e.title)…"
        Task {
            do {
                if let a = try await explorer.details.find(.hex(e.id)).first {
                    note = nil
                    explorer.showsLogbook = false
                    explorer.select(a, bringIntoView: true)
                } else { note = "\(e.registration ?? e.title) isn't flying within reach of a receiver right now." }
            } catch { note = "Can't look that up right now." }
        }
    }
}
