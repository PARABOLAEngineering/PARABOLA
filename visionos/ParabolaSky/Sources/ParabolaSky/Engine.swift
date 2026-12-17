import CParabola
import Foundation

struct SkyFrame: Decodable, Sendable {
    struct Body: Decodable, Sendable, Identifiable {
        let id: Int
        let name: String
        let eclLon, distAu, azimuthDeg, altitudeDeg, visualMag: Double
        let isRetrograde: Bool
        let signName: String
    }
    struct Star: Decodable, Sendable { let id: String; let raDeg, decDeg: Double }
    struct Line: Decodable, Sendable { let constellation, aId, bId: String }
    struct Point: Decodable, Sendable { let raDeg, decDeg: Double }
    struct Scenery: Decodable, Sendable { let silhouetteAltDeg: [Double] }

    let jdUt, lat, lon, lstDeg: Double
    let bodies: [Body]
    let stars: [Star]
    let constellations: [Line]
    let eclipticPoints: [Point]
    let horizonScenery: Scenery?
}

/// The Rust core, off the main thread.
actor Engine {
    static let shared = Engine()

    private var started = false

    private func start() {
        guard !started else { return }
        started = true
        if let blob = Bundle.main.path(forResource: "ephe_blob", ofType: "bin") {
            setenv("PARABOLA_EPHE_BLOB_PATH", blob, 1)
        }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        setenv("HOME", dir.path, 1)
        _ = init_astrology_engine(dir.path)
    }

    func frame(jd: Double, lat: Double, lon: Double) throws -> SkyFrame {
        start()
        let intent = #"{"GetPlanetariumFrame":{"jd_ut":\#(jd),"lat":\#(lat),"lon":\#(lon),"hsys":"W","body_ids":[]}}"#
        guard let raw = dispatch_intent_json(intent) else { throw CocoaError(.coderReadCorrupt) }
        defer { free_parabola_string(raw) }
        struct Reply: Decodable {
            struct Inner: Decodable { let frame: SkyFrame }
            let PlanetariumFrame: Inner
        }
        return try JSONDecoder().decode(Reply.self, from: Data(String(cString: raw).utf8)).PlanetariumFrame.frame
    }

    func place(named city: String) -> (lat: Double, lon: Double)? {
        start()
        var lat = 0.0, lon = 0.0
        return get_city_coordinates(city, &lat, &lon) > 0 ? (lat, lon) : nil
    }
}
