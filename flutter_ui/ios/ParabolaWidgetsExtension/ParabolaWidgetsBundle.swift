import SwiftUI
import UIKit
import WidgetKit

private let parabolaAppGroupId = "group.science.deptoftheunseen.parabola"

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

/// VoiceOver reads astrology glyphs as symbol names ("black sun with rays") or not at all,
/// so every widget string gets a spoken form: "☽ 18° Tau 42′" -> "Moon 18 degrees Taurus 42 minutes".
private let parabolaSpokenGlyphs: [(String, String)] = [
    ("☉", "Sun"), ("☽", "Moon"), ("☾", "Moon"), ("☿", "Mercury"), ("♀", "Venus"), ("♂", "Mars"),
    ("♃", "Jupiter"), ("♄", "Saturn"), ("♅", "Uranus"), ("♆", "Neptune"), ("♇", "Pluto"),
    ("⚷", "Chiron"), ("☊", "North Node"), ("☋", "South Node"), ("⊗", "Part of Fortune"),
    ("♈", "Aries"), ("♉", "Taurus"), ("♊", "Gemini"), ("♋", "Cancer"), ("♌", "Leo"), ("♍", "Virgo"),
    ("♎", "Libra"), ("♏", "Scorpio"), ("♐", "Sagittarius"), ("♑", "Capricorn"), ("♒", "Aquarius"), ("♓", "Pisces"),
    ("☌", "conjunct"), ("☍", "opposite"), ("□", "square"), ("△", "trine"), ("⚹", "sextile"), ("✶", "sextile"),
    ("°", " degrees "), ("′", " minutes "), ("″", " seconds "), ("·", ", "), ("→", " to "),
    ("🔒", "locked"), ("★", ""), ("ƒ", ""), ("λ", ""),
]

private let parabolaSpokenPatterns: [(String, String)] = [
    // Sign abbreviations only right after a degree, so ordinary words like "Can" are left alone.
    ("\\s{2,}", " "),
    ("(?<=degrees )Ari\\b", "Aries"), ("(?<=degrees )Tau\\b", "Taurus"), ("(?<=degrees )Gem\\b", "Gemini"),
    ("(?<=degrees )Can\\b", "Cancer"), ("(?<=degrees )Vir\\b", "Virgo"), ("(?<=degrees )Lib\\b", "Libra"),
    ("(?<=degrees )Sco\\b", "Scorpio"), ("(?<=degrees )Sag\\b", "Sagittarius"), ("(?<=degrees )Cap\\b", "Capricorn"),
    ("(?<=degrees )Aqu\\b", "Aquarius"), ("(?<=degrees )Pis\\b", "Pisces"),
    ("\\bRx\\b", "retrograde"), ("\\b(\\d+)h\\b", "$1 hours"), ("\\b(\\d+)m\\b", "$1 minutes"),
    ("^T(\\d+)$", "number $1"), ("^ACT$", "active now"), (" ,", ","),
]

func parabolaSpoken(_ text: String) -> String {
    var s = text
    for (glyph, word) in parabolaSpokenGlyphs {
        s = s.replacingOccurrences(of: glyph, with: " \(word) ")
    }
    s = s.trimmingCharacters(in: .whitespaces)
    for (pattern, word) in parabolaSpokenPatterns {
        s = s.replacingOccurrences(of: pattern, with: word, options: .regularExpression)
    }
    return s.trimmingCharacters(in: .whitespaces)
}

struct ParabolaWidgetView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorSchemeContrast) private var contrast
    var entry: ParabolaWidgetTimelineEntry

    var body: some View {
        Group {
            if #available(iOSApplicationExtension 16.0, *) {
                accessoryOrHome
            } else {
                home
            }
        }
        .parabolaWidgetBackground(homeBackground)
        .widgetURL(URL(string: entry.deepLinkUri))
    }

    private var isDark: Bool { wallpaper != nil || colorScheme == .dark }
    private var highContrast: Bool { contrast == .increased }
    // Light-mode variants keep 4.5:1 on white; the dark ones are 9:1 or better on black.
    private var titleColor: Color {
        isDark ? Color(red: 0.95, green: 0.78, blue: 0.42) : Color(red: 0.55, green: 0.38, blue: 0.05)
    }
    private var badgeColor: Color { isDark ? .green : Color(red: 0, green: 0.45, blue: 0.15) }
    private var mutedStyle: Color { highContrast ? .primary : .secondary }

    // Accessory families are iOS 16+, so they may only be named behind this gate.
    @available(iOSApplicationExtension 16.0, *)
    @ViewBuilder
    private var accessoryOrHome: some View {
        switch family {
        case .accessoryInline:
            Text(entry.lockInlineText)
                .accessibilityLabel(parabolaSpoken(entry.lockInlineText))
        case .accessoryCircular:
            VStack(spacing: 1) {
                Text(entry.lockCircularLabel).font(.caption2).bold().widgetAccentable()
                Text(entry.lockCircularValue).font(.caption).bold()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "\(entry.lockCircularLabel.capitalized): \(parabolaSpoken(entry.lockCircularValue))"
            )
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).font(.caption2).bold().widgetAccentable()
                Text(entry.headline).font(.caption).lineLimit(1)
                Text(entry.secondaryLine).font(.caption2).lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                [entry.title, entry.headline, entry.secondaryLine]
                    .map(parabolaSpoken).filter { !$0.isEmpty }.joined(separator: ". ")
            )
        default:
            home
        }
    }

    private var home: some View {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(entry.title).font(.caption).bold().foregroundStyle(titleColor)
                    Spacer()
                    Text(entry.statusBadge).font(.caption2).foregroundStyle(badgeColor)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(parabolaSpoken(entry.title)), \(parabolaSpoken(entry.statusBadge))")
                .accessibilityAddTraits(.isHeader)
                Text(entry.headline).font(.headline).lineLimit(2)
                    .accessibilityLabel(parabolaSpoken(entry.headline))
                Text(entry.secondaryLine).font(.caption).foregroundStyle(mutedStyle).lineLimit(2)
                    .accessibilityLabel(parabolaSpoken(entry.secondaryLine))
                if family != .systemSmall {
                    ForEach(Array(entry.rows.enumerated()), id: \.offset) { _, row in
                        HStack {
                            Text(row.0).font(.caption2).foregroundStyle(mutedStyle)
                            Spacer()
                            Text(row.1).font(.caption2).bold()
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(parabolaSpoken(row.0)): \(parabolaSpoken(row.1))")
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .environment(\.colorScheme, wallpaper != nil ? .dark : colorScheme)
    }

    @Environment(\.colorScheme) private var colorScheme

    /// The wallpaper the app chose in Widget Studio, if any.
    private var wallpaper: UIImage? {
        guard let root = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: parabolaAppGroupId
        ) else { return nil }
        return UIImage(contentsOfFile: root.appendingPathComponent("Widgets/wallpaper.png").path)
    }

    // Lock Screen accessories draw no wallpaper; the system supplies their backdrop.
    @ViewBuilder
    private var homeBackground: some View {
        if family == .systemSmall || family == .systemMedium || family == .systemLarge {
            wallpaperBackground
        }
    }

    @ViewBuilder
    private var wallpaperBackground: some View {
        if let img = wallpaper {
            Image(uiImage: img)
                .resizable()
                .scaledToFill()
                .accessibilityHidden(true)
                .overlay(
                    LinearGradient(
                        // Increase Contrast darkens the scrim so text over a photo stays readable.
                        colors: highContrast
                            ? [.black.opacity(0.55), .black.opacity(0.85)]
                            : [.black.opacity(0.22), .black.opacity(0.62)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
    }
}

private extension View {
    // iOS 17 shows "Please adopt containerBackground API" instead of a widget that lacks one.
    @ViewBuilder
    func parabolaWidgetBackground<B: View>(_ background: B) -> some View {
        if #available(iOSApplicationExtension 17.0, *) {
            containerBackground(for: .widget) { background }
        } else {
            self.background(background)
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

// MARK: - Chart wheel

/// One pre-rendered frame from `Widgets/chart_wheel/index.json` (written by the app's
/// ChartWheelWidgetSync; the extension can't reach the vault or the Rust core itself).
struct ChartWheelEntry: TimelineEntry {
    let date: Date
    let summary: String
    let lightPath: String?
    let darkPath: String?
    let deepLink: String
}

struct ChartWheelProvider: TimelineProvider {
    func placeholder(in context: Context) -> ChartWheelEntry {
        ChartWheelEntry(date: Date(), summary: "", lightPath: nil, darkPath: nil, deepLink: "parabola://v1/wheel-widget")
    }

    func getSnapshot(in context: Context, completion: @escaping (ChartWheelEntry) -> Void) {
        let entries = loadEntries()
        completion(entries.last { $0.date <= Date() } ?? entries.first ?? placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ChartWheelEntry>) -> Void) {
        let now = Date()
        let all = loadEntries()
        // Keep the frame showing now and everything after it.
        let start = all.lastIndex { $0.date <= now } ?? 0
        let entries = all.isEmpty ? [placeholder(in: context)] : Array(all[start...])
        // After the last frame, ask again: the app may have written a newer timeline. Until
        // then the last frame stays up; its spoken summary says what time it shows.
        let reload = max(entries.last?.date ?? now, now.addingTimeInterval(15 * 60))
        completion(Timeline(entries: entries, policy: .after(reload)))
    }

    private func loadEntries() -> [ChartWheelEntry] {
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: parabolaAppGroupId) else {
            return []
        }
        let dir = root.appendingPathComponent("Widgets/chart_wheel", isDirectory: true)
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("index.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let frames = json["frames"] as? [[String: Any]] else {
            return []
        }
        let link = (json["deepLink"] as? String) ?? "parabola://v1/wheel-widget"
        return frames.compactMap { f in
            guard let t = (f["date"] as? NSNumber)?.doubleValue else { return nil }
            return ChartWheelEntry(
                date: Date(timeIntervalSince1970: t),
                summary: (f["summary"] as? String) ?? "",
                lightPath: (f["light"] as? String).map { dir.appendingPathComponent($0).path },
                darkPath: (f["dark"] as? String).map { dir.appendingPathComponent($0).path },
                deepLink: link
            )
        }
    }
}

struct ChartWheelWidgetView: View {
    @Environment(\.colorScheme) private var colorScheme
    var entry: ChartWheelEntry

    var body: some View {
        Group {
            if let img = image {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
            } else {
                Text("chart_wheel_placeholder")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .padding()
            }
        }
        // One element: VoiceOver reads the core's description of the wheel.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(image != nil ? Text(entry.summary) : Text("chart_wheel_placeholder"))
        .accessibilityAddTraits(.isImage)
        .parabolaWidgetBackground(Color.clear)
        .widgetURL(URL(string: entry.deepLink))
    }

    // Both themes are pre-rendered, so a Light/Dark switch needs no new timeline.
    private var image: UIImage? {
        let path = colorScheme == .dark ? (entry.darkPath ?? entry.lightPath) : (entry.lightPath ?? entry.darkPath)
        return path.flatMap { UIImage(contentsOfFile: $0) }
    }
}

struct ParabolaChartWheelWidget: Widget {
    // Must match chartWheelWidgetKind in Runner/ParabolaPlatformPlugin.swift.
    let kind: String = "ParabolaChartWheelWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ChartWheelProvider()) { entry in
            ChartWheelWidgetView(entry: entry)
        }
        .configurationDisplayName("chart_wheel_name")
        .description("chart_wheel_description")
        .supportedFamilies(Self.families)
    }

    // Large on iPhone and iPad, Extra Large on iPad (iOS 15+, the extension's minimum).
    static var families: [WidgetFamily] {
        if UIDevice.current.userInterfaceIdiom == .pad {
            return [.systemLarge, .systemExtraLarge]
        }
        return [.systemLarge]
    }
}

@main
struct ParabolaWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ParabolaAstroWidget()
        ParabolaChartWheelWidget()
    }
}
