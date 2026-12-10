import Foundation

// Shared by the ParabolaWatch app and ParabolaWatchWidgets (add this file to both targets).
// On the watch, both targets share the App Group group.science.deptoftheunseen.parabola;
// the iPhone's container is separate, so the phone pushes the snapshot over WatchConnectivity.
enum WatchSnapshotStore {
    static let appGroup = "group.science.deptoftheunseen.parabola"

    private static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("Watch", isDirectory: true)
            .appendingPathComponent("watch_snapshot.json")
    }

    /// Saves a `parabola-watch-v1` snapshot; anything else is ignored.
    @discardableResult
    static func save(_ data: Data) -> Bool {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["schemaVersion"] as? String == "parabola-watch-v1",
              let url else { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            return false
        }
    }

    static func load() -> [String: Any]? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}
