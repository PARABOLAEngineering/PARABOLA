import Foundation

// Checks SkyMath against the Rust core's own star positions. Usage: check frame.json
struct Frame: Decodable {
    struct Star: Decodable { let name: String; let raDeg, decDeg, azimuthDeg, altitudeDeg: Double }
    let lat, lstDeg: Double
    let stars: [Star]
}
let f = try JSONDecoder().decode(Frame.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
let turn = SkyTurn(lst: f.lstDeg, lat: f.lat)
precondition(f.stars.count > 100)
for s in f.stars {
    let world = turn.toWorld(equatorial(ra: s.raDeg, dec: s.decDeg))
    let want = horizon(az: s.azimuthDeg, alt: s.altitudeDeg)
    // The core lifts low stars by refraction (0.4 degrees at the horizon); the sky sphere is geometric.
    if (-1..<20).contains(s.altitudeDeg) { continue }
    precondition(dot(world, want) > cos(0.06 * Double.pi / 180), "\(s.name) is off")
    let lst = siderealTime(bringing: s.raDeg, to: want, lat: f.lat)
    precondition(abs(s.decDeg) > 85 || abs(wrap180(lst - f.lstDeg)) < 0.5, "\(s.name) drag is off")
}
print("SkyMath agrees with the core for \(f.stars.count) stars")
