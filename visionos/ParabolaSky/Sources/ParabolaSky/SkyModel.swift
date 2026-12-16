import Foundation
import Observation

enum Selection: Equatable {
    case body(Int)
    case constellation(String)
}

@MainActor @Observable
final class SkyModel {
    private(set) var jd = julianDay(.now)
    private(set) var lat = UserDefaults.standard.object(forKey: "lat") as? Double ?? 51.4779
    private(set) var lon = UserDefaults.standard.object(forKey: "lon") as? Double ?? 0
    private(set) var place = UserDefaults.standard.string(forKey: "place") ?? "Greenwich"
    private(set) var frame: SkyFrame?
    private(set) var failure: String?

    var playing = false { didSet { if playing { fling = 0 } } }
    var showConstellations = true
    var showZodiac = true
    var selection: Selection?
    var reduceMotion = false

    /// The moment "Return" goes back to: the chart a link opened, or now when nil.
    private var home: Double?
    private var fling = 0.0  // sky degrees per second, after a hand lets go
    private var loading = false

    /// Sidereal time for the moment on show, carried on from the last engine frame.
    var lst: Double {
        guard let frame else { return 0 }
        return frame.lstDeg + siderealDegPerDay * (jd - frame.jdUt)
    }

    // MARK: Time

    func show(_ newJd: Double) {
        // The core's ephemeris covers far more; these keep a wild gesture on the calendar.
        jd = min(max(newJd, 2_086_303), 2_816_787)
        refresh()
    }

    func step(days: Double) {
        fling = 0
        show(jd + days)
    }

    func goHome() {
        fling = 0
        playing = false
        show(home ?? julianDay(.now))
    }

    /// Called once per rendered frame.
    func tick(_ dt: Double) {
        if playing { show(jd + dt * 2 / siderealDegPerDay) }
        if fling != 0 {
            show(jd + dt * fling / siderealDegPerDay)
            fling *= exp(-1.8 * dt)
            if abs(fling) < 0.2 { fling = 0 }
        }
    }

    func fail() { failure = String(localized: "The sky could not be drawn.", bundle: .module) }

    // MARK: Hands

    func grab() {
        fling = 0
        playing = false
    }

    /// Turns the sky so the point first grabbed, at right ascension `ra`, sits under the hand.
    func turn(bringing ra: Double, to hand: Vec) {
        show(jd + wrap180(siderealTime(bringing: ra, to: hand, lat: lat) - lst) / siderealDegPerDay)
    }

    func letGo(speed: Double) {
        // Faster than this, a sky all around you is uncomfortable to watch.
        fling = reduceMotion ? 0 : min(max(speed, -35), 35)
    }

    /// Whole sidereal days only, so the stars hold still while the planets travel.
    func travel(from start: Double, turned degrees: Double) {
        show(start + (degrees / 6).rounded() * siderealDay)
    }

    // MARK: Place

    func move(to name: String, lat: Double, lon: Double) {
        (place, self.lat, self.lon) = (name, lat, lon)
        UserDefaults.standard.set(name, forKey: "place")
        UserDefaults.standard.set(lat, forKey: "lat")
        UserDefaults.standard.set(lon, forKey: "lon")
        refresh()
    }

    func findPlace(_ city: String) async -> Bool {
        guard let found = await Engine.shared.place(named: city) else { return false }
        move(to: city, lat: found.lat, lon: found.lon)
        return true
    }

    /// `parabola-sky://v1/sky?jd=…&lat=…&lon=…&place=…`, as the main app sends it.
    func open(_ url: URL) -> Bool {
        guard url.scheme == "parabola-sky",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return false }
        func number(_ key: String, _ range: ClosedRange<Double>) -> Double? {
            items.first { $0.name == key }?.value.flatMap(Double.init).flatMap { range.contains($0) ? $0 : nil }
        }
        guard let jd = number("jd", 2_086_303...2_816_787) else { return false }
        if let lat = number("lat", -90...90), let lon = number("lon", -180...180) {
            // Not saved: a chart's birthplace is not where this person lives.
            (place, self.lat, self.lon) = (items.first { $0.name == "place" }?.value ?? "", lat, lon)
        }
        home = jd
        goHome()
        return true
    }

    // MARK: Engine

    func refresh() {
        if loading { return }
        if let f = frame, abs(jd - f.jdUt) < 10.0 / 1440, f.lat == lat, f.lon == lon { return }
        loading = true
        let (jd, lat, lon) = (jd, lat, lon)
        Task {
            do {
                frame = try await Engine.shared.frame(jd: jd, lat: lat, lon: lon)
                failure = nil
            } catch {
                failure = String(localized: "The sky could not be calculated.", bundle: .module)
            }
            loading = false
            // Catch up if the moment moved on while this frame was being worked out.
            if failure == nil { refresh() }
        }
    }
}
