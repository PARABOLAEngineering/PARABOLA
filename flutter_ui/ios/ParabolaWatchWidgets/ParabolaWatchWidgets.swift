import SwiftUI
import WidgetKit

// watchOS complications (WidgetKit accessory families, watchOS 9+). Add ParabolaWatchGlance.swift,
// ParabolaWatchStore.swift and the ParabolaWatch/*.lproj strings to this target too.

struct GlanceEntry: TimelineEntry {
    let date: Date
    let glance: WatchGlance
}

struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry {
        GlanceEntry(date: Date(), glance: WatchGlance.build(rows: [
            "moon_pos": ["18° TAU 42′", ""], "moon_phase": ["Waxing Gibbous (64%)", ""],
            "planetary_hour": ["Venus Hr · Sun Day", "Diurnal #3 · 42m left (10:15–11:20)"],
            "next_lunation": ["Full Moon (in 4.2d)", ""],
        ], date: Date()))
    }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        let glance = WatchGlance.timeline(snapshot: WatchSnapshotStore.load()).first
        completion(glance.map { GlanceEntry(date: $0.date, glance: $0) } ?? placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        // One entry per phone timeline tick (planetary hour boundaries included); reload when
        // they run out or, like the phone widgets, after 15 minutes without data.
        let glances = WatchGlance.timeline(snapshot: WatchSnapshotStore.load())
        let entries = glances.map { GlanceEntry(date: $0.date, glance: $0) }
        let policy: TimelineReloadPolicy = glances.first?.fromPhone == true
            ? .atEnd : .after(Date().addingTimeInterval(15 * 60))
        completion(Timeline(entries: entries, policy: policy))
    }
}

private let gold = Color(red: 0.95, green: 0.78, blue: 0.42)

private extension View {
    /// One VoiceOver element per complication, read in plain words.
    func spoken(_ text: String) -> some View {
        accessibilityElement(children: .ignore).accessibilityLabel(text)
    }

    // watchOS 10 requires a container background on every widget.
    @ViewBuilder
    func parabolaBackground() -> some View {
        if #available(watchOS 10.0, *) {
            containerBackground(for: .widget) { Color.clear }
        } else {
            self
        }
    }
}

struct MoonComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let glance: WatchGlance

    var body: some View {
        let moon = glance.line("moon")
        let phase = glance.line("phase")
        let spoken = [moon?.spoken, phase?.spoken].compactMap { $0 }.joined(separator: ". ")
        Group {
            switch family {
            case .accessoryCircular:
                Gauge(value: glance.illumination ?? 0) {
                    Text(WatchGlance.localized("label_moon"))
                } currentValueLabel: {
                    Text(glance.moonShort).minimumScaleFactor(0.5)
                }
                .gaugeStyle(.accessoryCircular)
            case .accessoryCorner:
                Text(glance.moonShort)
                    .widgetLabel { Gauge(value: glance.illumination ?? 0) { Text("") } }
            case .accessoryInline:
                Text([glance.moonShort, glance.illumination.map { "\(Int($0 * 100))%" }].compactMap { $0 }.joined(separator: " · "))
            default:
                VStack(alignment: .leading) {
                    Text(moon?.text ?? glance.moonShort).font(.headline).foregroundStyle(gold).widgetAccentable()
                    Text(phase?.text ?? "").font(.caption)
                }
            }
        }
        .spoken(spoken.isEmpty ? glance.spokenSummary : spoken)
        .parabolaBackground()
    }
}

struct HourComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let glance: WatchGlance

    var body: some View {
        let hour = glance.line("hour")
        let spoken = hour.map { "\($0.label): \($0.spoken)" } ?? glance.spokenSummary
        Group {
            switch family {
            case .accessoryCircular, .accessoryCorner:
                VStack(spacing: 0) {
                    Text(glance.hourLord ?? "—").font(.caption).bold().minimumScaleFactor(0.5).widgetAccentable()
                    if let end = glance.hourEnd { Text(end).font(.caption2) }
                }
            case .accessoryInline:
                Text(hour?.text ?? "—")
            default:
                VStack(alignment: .leading) {
                    Text(hour?.label ?? "PARABOLA").font(.caption).foregroundStyle(gold).widgetAccentable()
                    Text(hour?.text ?? glance.lines.first?.text ?? "").font(.body).lineLimit(2)
                }
            }
        }
        .spoken(spoken)
        .parabolaBackground()
    }
}

struct NextEventComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let glance: WatchGlance

    var body: some View {
        let shown = [glance.line("next_lunation"), glance.line("tightest_transit")].compactMap { $0 }
        let spoken = shown.map { "\($0.label): \($0.spoken)" }.joined(separator: ". ")
        Group {
            if family == .accessoryInline {
                Text(shown.first?.text ?? glance.lines.first?.text ?? "")
            } else {
                VStack(alignment: .leading) {
                    ForEach(shown) { line in
                        Text(line.text).font(.caption).lineLimit(2)
                    }
                    if shown.isEmpty { Text(glance.lines.first?.text ?? "").font(.caption) }
                }
            }
        }
        .spoken(spoken.isEmpty ? glance.spokenSummary : spoken)
        .parabolaBackground()
    }
}

struct ParabolaMoonComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ParabolaWatchMoon", provider: GlanceProvider()) { MoonComplicationView(glance: $0.glance) }
            .configurationDisplayName(WatchGlance.localized("widget_moon_name"))
            .description(WatchGlance.localized("widget_moon_desc"))
            .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
    }
}

struct ParabolaHourComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ParabolaWatchHour", provider: GlanceProvider()) { HourComplicationView(glance: $0.glance) }
            .configurationDisplayName(WatchGlance.localized("widget_hour_name"))
            .description(WatchGlance.localized("widget_hour_desc"))
            .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
    }
}

struct ParabolaNextEventComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ParabolaWatchNext", provider: GlanceProvider()) { NextEventComplicationView(glance: $0.glance) }
            .configurationDisplayName(WatchGlance.localized("widget_next_name"))
            .description(WatchGlance.localized("widget_next_desc"))
            .supportedFamilies([.accessoryInline, .accessoryRectangular])
    }
}

@main
struct ParabolaWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ParabolaMoonComplication()
        ParabolaHourComplication()
        ParabolaNextEventComplication()
    }
}
