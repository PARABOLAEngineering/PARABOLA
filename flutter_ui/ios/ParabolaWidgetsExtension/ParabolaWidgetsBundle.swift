import SwiftUI
import UIKit
import WidgetKit

private let parabolaAppGroupId = "group.org.deptoftheunseen.PARABOLA"

struct ParabolaWidgetTimelineEntry: TimelineEntry {
    let date: Date
    let title: String
    let subtitle: String
    let headline: String
    let secondaryLine: String
    let lockInlineText: String
    let lockCircularLabel: String
    let lockCircularValue: String
    let statusBadge: String
    let deepLinkUri: String
    let rows: [(String, String)]
}

struct ParabolaTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> ParabolaWidgetTimelineEntry {
        ParabolaWidgetTimelineEntry(
            date: Date(),
            title: "PARABOLA Sky",
            subtitle: "Vedic & Tropical Observatory",
            headline: "Shukla Navami · Rohini P2",
            secondaryLine: "Rahu Kaal 15:18–16:44",
            lockInlineText: "Shukla Navami · Rohini",
            lockCircularLabel: "TITHI",
            lockCircularValue: "T9",
            statusBadge: "Live",
            deepLinkUri: "parabola://v1/widget/daily_panchanga",
            rows: [("Tithi", "Shukla Navami"), ("Nakshatra", "Rohini P2"), ("Phase", "Waxing 64%")]
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (ParabolaWidgetTimelineEntry) -> Void) {
        completion(loadEntries().first ?? placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ParabolaWidgetTimelineEntry>) -> Void) {
        let entries = loadEntries()
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: entries.isEmpty ? [placeholder(in: context)] : entries, policy: .after(nextRefresh)))
    }

    private func loadEntries() -> [ParabolaWidgetTimelineEntry] {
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
            let utcStr = (item["evaluatedUtc"] as? String) ?? ""
            let date = iso.date(from: utcStr) ?? Date()
            let rawRows = (item["rows"] as? [[String: Any]]) ?? []
            let pairs = rawRows.prefix(4).map { r in
                ((r["label"] as? String) ?? "", (r["value"] as? String) ?? "")
            }
            return ParabolaWidgetTimelineEntry(
                date: date,
                title: (item["title"] as? String) ?? "PARABOLA",
                subtitle: (item["subtitle"] as? String) ?? "",
                headline: (item["headline"] as? String) ?? "",
                secondaryLine: (item["secondaryLine"] as? String) ?? "",
                lockInlineText: (item["lockInlineText"] as? String) ?? "",
                lockCircularLabel: (item["lockCircularLabel"] as? String) ?? "SKY",
                lockCircularValue: (item["lockCircularValue"] as? String) ?? "Live",
                statusBadge: (item["statusBadge"] as? String) ?? "Live",
                deepLinkUri: (item["deepLinkUri"] as? String) ?? "parabola://v1/widget/daily_sky_pulse",
                rows: pairs
            )
        }
    }
}

struct ParabolaWidgetView: View {
    @Environment(\.widgetFamily) var family
    var entry: ParabolaWidgetTimelineEntry

    var body: some View {
        if #available(iOSApplicationExtension 16.0, *) {
            accessoryOrHome
        } else {
            home
        }
    }

    // Accessory families are iOS 16+, so they may only be named behind this gate.
    @available(iOSApplicationExtension 16.0, *)
    @ViewBuilder
    private var accessoryOrHome: some View {
        switch family {
        case .accessoryInline:
            Text(entry.lockInlineText)
        case .accessoryCircular:
            VStack(spacing: 1) {
                Text(entry.lockCircularLabel).font(.caption2).bold()
                Text(entry.lockCircularValue).font(.caption).bold()
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).font(.caption2).bold()
                Text(entry.headline).font(.caption).lineLimit(1)
                Text(entry.secondaryLine).font(.caption2).lineLimit(1)
            }
        default:
            home
        }
    }

    private var home: some View {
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
            .padding(12)
            .background(wallpaperBackground)
            .environment(\.colorScheme, wallpaper != nil ? .dark : colorScheme)
            .widgetURL(URL(string: entry.deepLinkUri))
    }

    @Environment(\.colorScheme) private var colorScheme

    /// The wallpaper the app chose in Widget Studio, if any.
    private var wallpaper: UIImage? {
        guard let root = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: parabolaAppGroupId
        ) else { return nil }
        return UIImage(contentsOfFile: root.appendingPathComponent("Widgets/wallpaper.png").path)
    }

    @ViewBuilder
    private var wallpaperBackground: some View {
        if let img = wallpaper {
            Image(uiImage: img)
                .resizable()
                .scaledToFill()
                .overlay(
                    LinearGradient(
                        colors: [.black.opacity(0.22), .black.opacity(0.62)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
    }
}

struct ParabolaAstroWidget: Widget {
    let kind: String = "ParabolaAstroWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ParabolaTimelineProvider()) { entry in
            ParabolaWidgetView(entry: entry)
        }
        .configurationDisplayName("PARABOLA Ephemeris")
        .description("Live Vedic Panchanga, Rahu Kaal, Tropical Sky, Time Lords & Custom Slots.")
        .supportedFamilies(Self.families)
    }

    // Home Screen sizes from iOS 14; Lock Screen accessory sizes only from iOS 16.
    static var families: [WidgetFamily] {
        let home: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
        if #available(iOSApplicationExtension 16.0, *) {
            return home + [.accessoryInline, .accessoryCircular, .accessoryRectangular]
        }
        return home
    }
}

@main
struct ParabolaWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ParabolaAstroWidget()
    }
}
