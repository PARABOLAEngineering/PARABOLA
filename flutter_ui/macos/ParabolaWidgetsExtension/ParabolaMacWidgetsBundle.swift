import SwiftUI
import WidgetKit

private let parabolaAppGroupId = "group.science.deptoftheunseen.parabola"

struct ParabolaMacWidgetEntry: TimelineEntry {
    let date: Date
    let title: String
    let subtitle: String
    let headline: String
    let secondaryLine: String
    let statusBadge: String
    let deepLinkUri: String
    let rows: [(String, String)]
}

struct ParabolaMacTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> ParabolaMacWidgetEntry {
        ParabolaMacWidgetEntry(
            date: Date(),
            title: "PARABOLA Observatory",
            subtitle: "Vedic & Tropical Telemetry",
            headline: "Shukla Navami · Rohini P2",
            secondaryLine: "Rahu Kaal 15:18–16:44",
            statusBadge: "Live",
            deepLinkUri: "parabola://v1/widget/cosmic_dashboard",
            rows: [("Sun", "02° Sag 14′"), ("Moon", "18° Tau 42′"), ("Phase", "Waxing 64%")]
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (ParabolaMacWidgetEntry) -> Void) {
        completion(loadEntries().first ?? placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ParabolaMacWidgetEntry>) -> Void) {
        let entries = loadEntries()
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: entries.isEmpty ? [placeholder(in: context)] : entries, policy: .after(nextRefresh)))
    }

    private func loadEntries() -> [ParabolaMacWidgetEntry] {
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: parabolaAppGroupId) else {
            return []
        }
        let url = root.appendingPathComponent("Widgets").appendingPathComponent("widget_timeline.json")
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let widgets = json["widgets"] as? [[String: Any]],
              let firstWidget = widgets.first,
              let rawEntries = firstWidget["entries"] as? [[String: Any]] else {
            return []
        }
        let iso = ISO8601DateFormatter()
        return rawEntries.compactMap { item in
            let date = iso.date(from: (item["evaluatedUtc"] as? String) ?? "") ?? Date()
            let rawRows = (item["rows"] as? [[String: Any]]) ?? []
            let pairs = rawRows.prefix(4).map { r in
                ((r["label"] as? String) ?? "", (r["value"] as? String) ?? "")
            }
            return ParabolaMacWidgetEntry(
                date: date,
                title: (item["title"] as? String) ?? "PARABOLA",
                subtitle: (item["subtitle"] as? String) ?? "",
                headline: (item["headline"] as? String) ?? "",
                secondaryLine: (item["secondaryLine"] as? String) ?? "",
                statusBadge: (item["statusBadge"] as? String) ?? "Live",
                deepLinkUri: (item["deepLinkUri"] as? String) ?? "parabola://v1/widget/cosmic_dashboard",
                rows: pairs
            )
        }
    }
}

struct ParabolaMacWidgetView: View {
    @Environment(\.widgetFamily) var family
    var entry: ParabolaMacWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(entry.title).font(.caption).bold().foregroundStyle(Color(red: 0.95, green: 0.78, blue: 0.42))
                Spacer()
                Text(entry.statusBadge).font(.caption2).foregroundStyle(.green)
            }
            Text(entry.headline).font(.headline).lineLimit(2)
            Text(entry.secondaryLine).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            if family != .systemSmall {
                ForEach(Array(entry.rows.enumerated()), id: \.offset) { _, row in
                    HStack {
                        Text(row.0).font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        Text(row.1).font(.caption2).bold()
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .widgetURL(URL(string: entry.deepLinkUri))
    }
}

@main
struct ParabolaMacWidgetsBundle: WidgetBundle {
    var body: some Widget {
        StaticConfiguration(kind: "ParabolaMacAstroWidget", provider: ParabolaMacTimelineProvider()) { entry in
            ParabolaMacWidgetView(entry: entry)
        }
        .configurationDisplayName("PARABOLA Observatory")
        .description("Desktop Notification Center widgets for Vedic, Tropical & Custom metrics.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
