import Foundation

// World axes: +x east, +y up, -z north, so the sky lines up the way RealityKit sees it.
// Equatorial axes: x to RA 0h, y to RA 6h, z to the north celestial pole.

typealias Vec = SIMD3<Double>

let siderealDegPerDay = 360.98564736629
let siderealDay = 360.0 / siderealDegPerDay

private let rad = Double.pi / 180

func dot(_ a: Vec, _ b: Vec) -> Double { (a * b).sum() }

func equatorial(ra: Double, dec: Double) -> Vec {
    Vec(cos(dec * rad) * cos(ra * rad), cos(dec * rad) * sin(ra * rad), sin(dec * rad))
}

func horizon(az: Double, alt: Double) -> Vec {
    Vec(cos(alt * rad) * sin(az * rad), sin(alt * rad), -cos(alt * rad) * cos(az * rad))
}

/// Shortest signed way round from 0 to `d`, in degrees.
func wrap180(_ d: Double) -> Double { d - 360 * (d / 360).rounded() }

/// Where the equatorial axes point in the world for a local sidereal time and latitude.
struct SkyTurn {
    let x, y, z: Vec

    init(lst: Double, lat: Double) {
        let meridian = Vec(0, cos(lat * rad), sin(lat * rad))
        let east = Vec(1, 0, 0)
        x = cos(lst * rad) * meridian - sin(lst * rad) * east
        y = sin(lst * rad) * meridian + cos(lst * rad) * east
        z = Vec(0, sin(lat * rad), -cos(lat * rad))
    }

    func toWorld(_ v: Vec) -> Vec { v.x * x + v.y * y + v.z * z }
    func toSky(_ w: Vec) -> Vec { Vec(dot(w, x), dot(w, y), dot(w, z)) }
}

/// The sidereal time that brings right ascension `ra` under the world direction `hand`.
func siderealTime(bringing ra: Double, to hand: Vec, lat: Double) -> Double {
    let s = SkyTurn(lst: 0, lat: lat).toSky(hand)
    return ra - atan2(s.y, s.x) / rad
}

func rightAscension(_ v: Vec) -> Double { atan2(v.y, v.x) / rad }

/// IAU 1976 precession angles from J2000 to `jd`, in degrees: rotate by zeta, -theta, z.
func precessionAngles(jd: Double) -> (zeta: Double, theta: Double, z: Double) {
    let t = (jd - 2451545) / 36525
    return ((2306.2181 * t + 0.30188 * t * t) / 3600,
            (2004.3109 * t - 0.42665 * t * t) / 3600,
            (2306.2181 * t + 1.09468 * t * t) / 3600)
}

func julianDay(_ date: Date) -> Double { date.timeIntervalSince1970 / 86400 + 2440587.5 }
func date(julianDay jd: Double) -> Date { Date(timeIntervalSince1970: (jd - 2440587.5) * 86400) }
