import SwiftUI
import WatchConnectivity
import WidgetKit

/// PARABOLA for Apple Watch: the phone's sky snapshot as a VoiceOver-friendly list,
/// the WatchConnectivity link that keeps the complications fed, and the commands
/// the watch sends back (refresh, show on iPhone, follow a chart).
@main
struct ParabolaWatchApp: App {
    @StateObject private var link = WatchPhoneLink()

    var body: some Scene {
        WindowGroup {
            GlanceList(link: link)
        }
        // The iPhone's updateApplicationContext wakes the app in the background.
        .backgroundTask(.watchConnectivity) {
            await link.drainPending()
        }
    }
}

/// Receives the iPhone's `watchJson` context into the App Group and sends commands back.
final class WatchPhoneLink: NSObject, ObservableObject, WCSessionDelegate, PhoneTransport {
    @Published private(set) var glance = WatchPhoneLink.current()
    /// Result of the last command, spoken by VoiceOver when it changes.
    @Published var status: String?

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    static func current() -> WatchGlance {
        WatchGlance.timeline(snapshot: WatchSnapshotStore.load()).first ?? .empty(Date())
    }

    func reload() { glance = Self.current() }

    /// Lets a background wake finish delivering before the task completes.
    func drainPending() async {
        if WCSession.default.activationState != .activated { WCSession.default.activate() }
        for _ in 0..<20 where WCSession.default.hasContentPending {
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    // PhoneTransport: a live message when the iPhone is reachable, else a queued
    // transferUserInfo that iOS delivers later. Either way the iPhone app applies it
    // when it runs (iOS never lets a watch bring the iPhone app to the front).
    func send(_ commandJson: String, done: @escaping (SendResult) -> Void) {
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated else { return done(.unreachable) }
        let payload = ["cmd": commandJson]
        if session.isReachable {
            session.sendMessage(payload, replyHandler: { _ in done(.sent) }, errorHandler: { _ in
                session.transferUserInfo(payload)
                done(.queued)
            })
        } else {
            session.transferUserInfo(payload)
            done(.queued)
        }
    }

    func command(_ json: String) {
        send(json) { result in
            let key: String
            switch result {
            case .sent: key = "sent_to_phone"
            case .queued: key = "queued_for_phone"
            case .unreachable: key = "phone_unreachable"
            }
            DispatchQueue.main.async { self.status = WatchGlance.localized(key) }
        }
    }

    private func receive(_ context: [String: Any]) {
        guard let data = context["watchJson"] as? Data, WatchSnapshotStore.save(data) else { return }
        WidgetCenter.shared.reloadAllTimelines()
        DispatchQueue.main.async { self.reload() }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        if state == .activated { receive(session.receivedApplicationContext) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }
}

struct GlanceList: View {
    @ObservedObject var link: WatchPhoneLink
    @Environment(\.scenePhase) private var scenePhase

    private func t(_ key: String) -> String { WatchGlance.localized(key) }

    var body: some View {
        let glance = link.glance
        List {
            ForEach(glance.lines) { line in
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.label)
                        .font(.caption)
                        .foregroundStyle(Color(red: 0.95, green: 0.78, blue: 0.42))
                        .accessibilityAddTraits(.isHeader)
                    Text(line.text)
                        .font(.body)
                        .accessibilityLabel(line.spoken)
                }
            }
            if let age = glance.status {
                Text(age).font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Button(t("action_refresh")) { link.command(WatchProtocol.refresh()) }
                if glance.info?.skyUri != nil {
                    Button(t("action_open_sky")) { link.command(WatchProtocol.openSky()) }
                }
                if let chart = glance.info?.chart {
                    Button(WatchGlance.localized("action_open_chart", chart.label)) {
                        link.command(WatchProtocol.openChart(caseId: chart.caseId))
                    }
                }
                if let status = link.status {
                    // Announced when it changes, so the result of a tap is heard.
                    Text(status).font(.footnote).accessibilityAddTraits(.updatesFrequently)
                }
            }
            if let info = glance.info, !info.charts.isEmpty {
                Section(header: Text(t("action_follow_heading")).accessibilityAddTraits(.isHeader)) {
                    Button(t("action_follow_default")) { link.command(WatchProtocol.follow(caseId: "", chartId: nil)) }
                    ForEach(info.charts) { chart in
                        let followed = info.chart == chart
                        Button(followed ? WatchGlance.localized("follow_current", chart.label) : chart.label) {
                            link.command(WatchProtocol.follow(caseId: chart.caseId, chartId: chart.chartId))
                        }
                        .disabled(followed)
                    }
                }
            }
        }
        .navigationTitle("PARABOLA")
        .onChange(of: link.status) { _ in
            if let s = link.status, #available(watchOS 10.0, *) { AccessibilityNotification.Announcement(s).post() }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active { link.reload() }
        }
    }
}
