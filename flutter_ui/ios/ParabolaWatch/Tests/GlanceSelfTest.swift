import Foundation
// Self-test for ParabolaWatchGlance.swift against tests/fixtures/watch/ (path in argv[1]).
// Not part of any Xcode target: run scripts/test_watch_protocol.sh (Linux or macOS).
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
func load(_ name: String) -> Any { try! JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent(name))) }
let snap = load("snapshot_v1.json") as! [String: Any]
let iso = ISO8601DateFormatter()
let tl = WatchGlance.timeline(snapshot: snap, now: iso.date(from: "2026-06-15T16:30:00Z")!)
precondition(tl.count == 2)
let g = tl[0]
precondition(g.moonShort.hasSuffix(" 18°"), g.moonShort)
precondition(g.illumination == 0.64)
precondition(g.hourEnd == "11:20")
precondition(g.line("retro")?.text == "Mercury · Saturn")
precondition(g.line("tightest_transit")?.text == "Mars square Sun · Orb 0.42° (Applying)")
precondition(g.line("tightest_transit")?.label.contains("Me") == true)
precondition(g.info?.charts.map(\.label) == ["Me", "Ana"])
precondition(g.status != nil)
// Stale: 3 h after the last entry; still knows its charts and age.
let stale = WatchGlance.timeline(snapshot: snap, now: iso.date(from: "2026-06-15T20:00:00Z")!)[0]
precondition(!stale.fromPhone && stale.info != nil && stale.status != nil)
precondition(WatchGlance.timeline(snapshot: nil)[0].fromPhone == false)
// Locked: no chart, no choices, no transit text.
var locked = snap; locked["chartState"] = "vault_locked"
let lg = WatchGlance.timeline(snapshot: locked, now: iso.date(from: "2026-06-15T16:30:00Z")!)[0]
precondition(lg.info?.chart == nil && lg.info?.charts.isEmpty == true)
precondition(!lg.spokenSummary.contains("Mars") && !lg.spokenSummary.contains("Ana"), lg.spokenSummary)
var future = snap; future["schemaVersion"] = "parabola-watch-v9"
precondition(WatchGlance.timeline(snapshot: future)[0].info == nil)
// Commands match the shared fixture (compared as objects).
let want = load("commands_v1.json") as! [[String: Any]]
let made = [WatchProtocol.refresh(), WatchProtocol.openSky(), WatchProtocol.openChart(caseId: "case_123"),
            WatchProtocol.follow(caseId: "case_123", chartId: "natal_1"), WatchProtocol.follow(caseId: "", chartId: nil)]
for (i, json) in made.enumerated() {
    let o = try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! NSDictionary
    precondition(o.isEqual(to: want[i]), "command \(i): \(json)")
}
// Fake transport: what the watch app would hand to WatchConnectivity.
final class FakePhone: PhoneTransport {
    var sent: [String] = []
    let result: SendResult
    init(_ r: SendResult) { result = r }
    func send(_ commandJson: String, done: @escaping (SendResult) -> Void) { sent.append(commandJson); done(result) }
}
let phone = FakePhone(.queued)
var got: SendResult?
let ana = g.info!.charts[1]
phone.send(WatchProtocol.follow(caseId: ana.caseId, chartId: ana.chartId)) { got = $0 }
precondition(got == .queued && phone.sent.first?.contains("case_456") == true)
print("ParabolaWatchGlance self-test OK")
