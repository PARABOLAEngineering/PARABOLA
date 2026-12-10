import Foundation

// Shared by the ParabolaWatch app and ParabolaWatchWidgets (add this file to both targets).
// Pure Foundation: it also type-checks and self-tests on Linux against tests/fixtures/watch/.
// Protocol: `parabola-watch-v1`, defined in src/watch.rs and docs/WATCH_INTEGRATIONS.md.
// Unknown fields, rows and chart states are ignored, never fatal.

/// One labelled line: `text` is shown, `spoken` is what VoiceOver reads.
struct GlanceLine: Identifiable, Equatable {
    let id: String
    let label: String
    let text: String
    let spoken: String
}

struct WatchChartRef: Identifiable, Equatable {
    let caseId: String
    let chartId: String
    let label: String
    let openUri: String
    var id: String { caseId + "/" + chartId }

    init?(_ raw: Any?) {
        guard let o = raw as? [String: Any], let caseId = o["caseId"] as? String, !caseId.isEmpty else { return nil }
        self.caseId = caseId
        chartId = o["chartId"] as? String ?? ""
        label = o["label"] as? String ?? ""
        openUri = o["openUri"] as? String ?? ""
    }
}

/// The snapshot's header: which chart, which choices, how old.
struct WatchSnapshotInfo {
    let generatedAt: Date?
    /// `ok`, `no_chart` or `vault_locked`; anything else reads as `no_chart`.
    let chartState: String
    let chart: WatchChartRef?
    let charts: [WatchChartRef]
    let skyUri: String?

    init?(_ snapshot: [String: Any]?) {
        guard let s = snapshot, s["schemaVersion"] as? String == WatchProtocol.schema else { return nil }
        generatedAt = (s["generatedAtUtc"] as? String).flatMap(ISO8601DateFormatter().date(from:))
        let state = s["chartState"] as? String ?? ""
        chartState = ["ok", "vault_locked"].contains(state) ? state : "no_chart"
        // Never trust a chart in a locked or chart-less snapshot.
        chart = chartState == "ok" ? WatchChartRef(s["chart"]) : nil
        charts = chartState == "vault_locked" ? [] : ((s["charts"] as? [Any]) ?? []).compactMap(WatchChartRef.init)
        skyUri = (s["skyUri"] as? String).flatMap { $0.hasPrefix("parabola://") ? $0 : nil }
    }
}

/// Commands the watch sends (decoded on the phone by src/watch.rs).
enum WatchProtocol {
    static let schema = "parabola-watch-v1"

    private static func command(_ cmd: String, _ fields: [String: String?] = [:]) -> String {
        var o: [String: Any] = ["v": 1, "cmd": cmd]
        for (k, v) in fields { if let v { o[k] = v } }
        let data = (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    static func refresh() -> String { command("refresh") }
    static func openSky() -> String { command("open") }
    static func openChart(caseId: String) -> String { command("open", ["caseId": caseId]) }
    /// An empty `caseId` returns to the default chart (yourself).
    static func follow(caseId: String, chartId: String?) -> String {
        command("follow", ["caseId": caseId, "chartId": chartId])
    }
}

enum SendResult { case sent, queued, unreachable }

/// A way to reach the iPhone app: WatchConnectivity in the app, a fake in tests.
protocol PhoneTransport {
    func send(_ commandJson: String, done: @escaping (SendResult) -> Void)
}

/// What every watch surface shows for one moment, localized.
struct WatchGlance {
    let date: Date
    /// "TAU 18°" for small complications.
    let moonShort: String
    /// Illuminated fraction 0...1, nil when unknown.
    let illumination: Double?
    /// Localized planet ruling the hour ("Venus"), nil when unknown.
    let hourLord: String?
    /// The hour's end as printed by the phone ("11:20"), nil when unknown.
    let hourEnd: String?
    let lines: [GlanceLine]
    let fromPhone: Bool
    /// Age or staleness of the phone data; nil without a snapshot.
    var status: String? = nil
    var info: WatchSnapshotInfo? = nil

    var spokenSummary: String { lines.map { "\($0.label): \($0.spoken)" }.joined(separator: ". ") }
    func line(_ id: String) -> GlanceLine? { lines.first { $0.id == id } }

    static func localized(_ key: String) -> String { NSLocalizedString(key, comment: "") }
    static func localized(_ key: String, _ args: CVarArg...) -> String {
        String(format: NSLocalizedString(key, comment: ""), arguments: args)
    }

    private static let signAbbr = ["ARI", "TAU", "GEM", "CAN", "LEO", "VIR", "LIB", "SCO", "SAG", "CAP", "AQU", "PIS"]
    private static let planetsEn = ["Sun", "Moon", "Mars", "Mercury", "Jupiter", "Venus", "Saturn"]
    // The core's names (lunar_phase_summary), New Moon first.
    private static let phasesEn = ["New Moon", "Waxing Crescent", "First Quarter", "Waxing Gibbous",
                                   "Full Moon", "Waning Gibbous", "Last Quarter", "Waning Crescent"]

    static func age(_ from: Date, now: Date) -> String {
        #if canImport(Darwin)
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f.localizedString(for: from, relativeTo: now)
        #else
        // Linux self-test only: Foundation there has no RelativeDateTimeFormatter.
        return "\(Int(now.timeIntervalSince(from) / 60)) min"
        #endif
    }

    /// Glances for the snapshot entry in force now and every later one (a WidgetKit timeline);
    /// one status glance when there is no usable snapshot.
    static func timeline(snapshot: [String: Any]?, now: Date = Date()) -> [WatchGlance] {
        guard let info = WatchSnapshotInfo(snapshot) else { return [empty(now)] }
        let iso = ISO8601DateFormatter()
        let entries: [(Date, [String: Any])] = ((snapshot?["entries"] as? [[String: Any]]) ?? [])
            .compactMap { e in
                guard let t = (e["t"] as? String).flatMap(iso.date(from:)),
                      let rows = e["rows"] as? [String: Any] else { return nil }
                return (t, rows)
            }
            .sorted { $0.0 < $1.0 }
        // An entry more than 90 minutes old with nothing after it is stale (the phone covers 24 h).
        guard let current = entries.lastIndex(where: { $0.0 <= now }),
              current < entries.count - 1 || now.timeIntervalSince(entries[current].0) < 90 * 60 else {
            var g = empty(now)
            g.info = info
            g.status = info.generatedAt.map { localized("phone_data_stale", age($0, now: now)) }
            return [g]
        }
        return entries[current...].enumerated().map { i, e in
            var g = build(rows: e.1, date: i == 0 ? now : e.0, info: info)
            g.status = info.generatedAt.map { localized("phone_data_age", age($0, now: now)) }
            return g
        }
    }

    static func empty(_ date: Date) -> WatchGlance {
        let text = localized("needs_phone")
        return WatchGlance(date: date, moonShort: "—", illumination: nil, hourLord: nil, hourEnd: nil,
                           lines: [GlanceLine(id: "status", label: "PARABOLA", text: text, spoken: text)],
                           fromPhone: false)
    }

    static func build(rows: [String: Any], date: Date, info: WatchSnapshotInfo? = nil) -> WatchGlance {
        func row(_ id: String) -> (String, String)? {
            guard let a = rows[id] as? [Any], let v = a.first as? String else { return nil }
            return (v, a.count > 1 ? (a[1] as? String ?? "") : "")
        }
        func list(_ key: String) -> [String] { localized(key).components(separatedBy: ",") }
        let signs = list("sign_names"), planets = list("planet_names")
        let planetsOf = list("planet_of"), phases = list("phase_names")
        var lines: [GlanceLine] = []
        var moonShort = "—"
        var illumination: Double?
        var hourLord: String?
        var hourEnd: String?
        func add(_ id: String, _ labelKey: String, _ text: String, label: String? = nil) {
            guard !text.isEmpty else { return }
            lines.append(GlanceLine(id: id, label: label ?? localized(labelKey), text: text,
                                    spoken: text.replacingOccurrences(of: " · ", with: ", ")))
        }

        // "18° TAU 42′" -> "Moon in Taurus, 18°"
        if case let (value, _)? = row("moon_pos"),
           let m = value.range(of: #"(\d{1,2})°\s*([A-Za-z]{3})"#, options: .regularExpression) {
            let parts = value[m].components(separatedBy: CharacterSet(charactersIn: "° ")).filter { !$0.isEmpty }
            if parts.count == 2, let deg = Int(parts[0]), let i = signAbbr.firstIndex(of: parts[1].uppercased()),
               let sign = signs[safe: i] {
                moonShort = "\(list("sign_abbr")[safe: i] ?? parts[1]) \(deg)°"
                lines.append(GlanceLine(id: "moon", label: localized("label_moon"),
                                        text: localized("moon_in", sign, deg),
                                        spoken: localized("moon_in_spoken", sign, deg)))
            }
        }
        // "Waxing Gibbous (64%)"
        if case let (value, _)? = row("moon_phase") {
            let name = value.components(separatedBy: " (").first ?? value
            let pct = value.range(of: #"\d+(?=%)"#, options: .regularExpression).flatMap { Int(value[$0]) }
            illumination = pct.map { Double($0) / 100 }
            let local = phasesEn.firstIndex(of: name).flatMap { phases[safe: $0] } ?? name
            add("phase", "label_phase", pct.map { localized("phase_line", local, $0) } ?? local)
        }
        // "Venus Hr · Sun Day", detail "Diurnal #3 · 42m left (10:15–11:20)"
        if case let (value, detail)? = row("planetary_hour") {
            let lord = planetsEn.firstIndex(of: value.components(separatedBy: " ").first ?? "")
            let day = planetsEn.firstIndex(of: value.components(separatedBy: "· ").last?.components(separatedBy: " ").first ?? "")
            if let lord, let day {
                hourLord = planets[safe: lord]
                hourEnd = detail.range(of: #"\d{1,2}:\d{2}(?=\))"#, options: .regularExpression).map { String(detail[$0]) }
                add("hour", "label_hour", [localized("hour_value", planetsOf[safe: lord] ?? ""),
                                           hourEnd.map { localized("hour_until", $0) },
                                           localized("day_ruler", planetsOf[safe: day] ?? "")]
                    .compactMap { $0 }.joined(separator: " · "))
            } else {
                add("hour", "label_hour", value) // "Set city" / "Circumpolar" from the core
            }
        }
        if case let (value, detail)? = row("next_lunation") {
            add("next_lunation", "label_lunation", plain([value, detail].filter { !$0.isEmpty }.joined(separator: " · ")))
        }
        // Personal line: the transit, or why there is none. Nothing private while locked.
        switch info?.chartState ?? "ok" {
        case "vault_locked":
            add("tightest_transit", "label_transit", localized("vault_locked"))
        case "no_chart":
            add("tightest_transit", "label_transit", localized("no_chart"))
        default:
            if case let (value, detail)? = row("tightest_transit") {
                add("tightest_transit", "label_transit",
                    plain([value, detail].filter { !$0.isEmpty }.joined(separator: " · ")),
                    label: info?.chart.map { localized("label_transit_for", $0.label) })
            }
        }
        if case let (value, detail)? = row("retrograde_list") {
            add("retro", "label_retro", value.hasPrefix("0") ? localized("retro_none") : plain(detail))
        }
        return WatchGlance(date: date, moonShort: moonShort, illumination: illumination, hourLord: hourLord,
                           hourEnd: hourEnd, lines: lines, fromPhone: true, info: info)
    }

    /// Core strings carry planet glyphs and emoji; drop them so VoiceOver never reads a symbol name.
    static func plain(_ s: String) -> String {
        let kept = s.unicodeScalars.filter { sc in
            sc == "°" || !(sc.properties.generalCategory == .otherSymbol || sc.properties.generalCategory == .modifierSymbol
                || sc.value == 0xFE0F)
        }
        return String(String.UnicodeScalarView(kept))
            .components(separatedBy: .whitespaces).filter { !$0.isEmpty }.joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ·"))
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
