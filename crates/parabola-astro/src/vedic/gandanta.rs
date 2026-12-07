//! Gandanta — the "knot" junctions of the sidereal zodiac.
//!
//! Classical Jyotish treats three longitudes as junctions where a water sign
//! meets a fire sign: 0° Aries (Pisces–Aries, Revati–Ashwini), 0° Leo
//! (Cancer–Leo, Ashlesha–Magha) and 0° Sagittarius (Scorpio–Sagittarius,
//! Jyeshtha–Mula). Birth, travel or marriage in the junction zone is held to be
//! inauspicious, with `Abhukta Mula` at the Jyeshtha–Mula knot the most feared.
//!
//! The exact width is disputed across sources. BPHS describes the lagna
//! junction as the last and first *half ghatika* (≈3° each side); other texts
//! describe nakshatra gandanta by last/first *ghatikas* of the pada. We therefore
//! expose the orb as an argument, with one pada (3°20′) as the documented
//! default, and never claim a single authoritative width.

use serde::{Deserialize, Serialize};

/// One pada: 3°20′. The default junction radius used by [`compute_gandanta`].
pub const GANDANTA_DEFAULT_ORB_DEG: f64 = 3.0 + 20.0 / 60.0;

/// A narrower extreme zone at the Jyeshtha–Mula knot, the `Abhukta Mula`.
pub const ABHUKTA_MULA_ORB_DEG: f64 = 1.0;

/// The six `Ganda Moola` nakshatras (0-based indices): Revati, Ashwini,
/// Ashlesha, Magha, Jyeshtha, Mula.
pub const GANDA_MOOLA_NAKSHATRAS: [usize; 6] = [26, 0, 8, 9, 17, 18];

struct Junction {
    deg: f64,
    rashi: &'static str,
    nakshatra: &'static str,
}

const JUNCTIONS: [Junction; 3] = [
    Junction { deg: 0.0, rashi: "Pisces–Aries", nakshatra: "Revati–Ashwini" },
    Junction { deg: 120.0, rashi: "Cancer–Leo", nakshatra: "Ashlesha–Magha" },
    Junction { deg: 240.0, rashi: "Scorpio–Sagittarius", nakshatra: "Jyeshtha–Mula" },
];

/// Result of testing one sidereal longitude against the gandanta junctions.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GandantaInfo {
    /// True when the longitude lies within `orb_deg` of a junction.
    pub in_gandanta: bool,
    /// The junction the longitude is nearest to, in degrees (0, 120 or 240).
    pub junction_deg: f64,
    /// Sign junction name, e.g. `Pisces–Aries`.
    pub rashi_junction: String,
    /// Nakshatra junction name, e.g. `Revati–Ashwini`.
    pub nakshatra_junction: String,
    /// `water` on the last-sign side of the knot, `fire` on the first-sign side.
    pub side: String,
    /// Absolute distance to the junction in degrees.
    pub distance_deg: f64,
    /// The radius that produced this result.
    pub orb_deg: f64,
    /// The longitude sits in one of the six `Ganda Moola` nakshatras.
    pub ganda_moola: bool,
    /// The longitude sits in the narrow `Abhukta Mula` zone at Jyeshtha–Mula.
    pub abhukta_mula: bool,
}

/// Test a sidereal longitude against the three gandanta junctions.
///
/// `orb_deg` is the radius on each side of the knot. Use
/// [`GANDANTA_DEFAULT_ORB_DEG`] for the one-pada default, or a smaller value
/// (e.g. 1° or 3°) to follow a specific source.
pub fn compute_gandanta(sidereal_lon_deg: f64, orb_deg: f64) -> GandantaInfo {
    let norm = sidereal_lon_deg.rem_euclid(360.0);
    let orb = orb_deg.abs();

    let mut nearest = &JUNCTIONS[0];
    let mut best = f64::INFINITY;
    for j in &JUNCTIONS {
        let d = signed_offset(norm, j.deg).abs();
        if d < best {
            best = d;
            nearest = j;
        }
    }

    let offset = signed_offset(norm, nearest.deg);
    let nak_idx = nakshatra_index(norm);
    let in_gandanta = best <= orb;
    GandantaInfo {
        in_gandanta,
        junction_deg: nearest.deg,
        rashi_junction: nearest.rashi.to_string(),
        nakshatra_junction: nearest.nakshatra.to_string(),
        side: if offset < 0.0 { "water" } else { "fire" }.to_string(),
        distance_deg: best,
        orb_deg: orb,
        ganda_moola: GANDA_MOOLA_NAKSHATRAS.contains(&nak_idx),
        abhukta_mula: in_gandanta
            && (nearest.deg - 240.0).abs() < f64::EPSILON
            && best <= ABHUKTA_MULA_ORB_DEG,
    }
}

/// Signed shortest offset from `junction` to `lon`, in degrees (-180, 180].
fn signed_offset(lon: f64, junction: f64) -> f64 {
    let mut d = (lon - junction).rem_euclid(360.0);
    if d > 180.0 {
        d -= 360.0;
    }
    d
}

fn nakshatra_index(lon: f64) -> usize {
    let span = 360.0 / 27.0;
    ((lon.rem_euclid(360.0) / span).floor() as usize).min(26)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn junctions_are_detected_on_both_sides() {
        let pisces = compute_gandanta(358.0, GANDANTA_DEFAULT_ORB_DEG);
        assert!(pisces.in_gandanta);
        assert_eq!(pisces.junction_deg, 0.0);
        assert_eq!(pisces.rashi_junction, "Pisces–Aries");
        assert_eq!(pisces.nakshatra_junction, "Revati–Ashwini");
        assert_eq!(pisces.side, "water");

        let aries = compute_gandanta(2.0, GANDANTA_DEFAULT_ORB_DEG);
        assert!(aries.in_gandanta);
        assert_eq!(aries.side, "fire");

        let leo = compute_gandanta(121.5, GANDANTA_DEFAULT_ORB_DEG);
        assert!(leo.in_gandanta);
        assert_eq!(leo.junction_deg, 120.0);

        let sag = compute_gandanta(241.0, GANDANTA_DEFAULT_ORB_DEG);
        assert!(sag.in_gandanta);
        assert_eq!(sag.junction_deg, 240.0);
    }

    #[test]
    fn ordinary_longitudes_are_not_gandanta() {
        assert!(!compute_gandanta(45.0, GANDANTA_DEFAULT_ORB_DEG).in_gandanta);
        assert!(!compute_gandanta(200.0, GANDANTA_DEFAULT_ORB_DEG).in_gandanta);
        // A point just outside a 3° orb is excluded; just inside the
        // one-pada default (3°20′) is included.
        assert!(!compute_gandanta(3.5, 3.0).in_gandanta);
        assert!(compute_gandanta(3.25, GANDANTA_DEFAULT_ORB_DEG).in_gandanta);
    }

    #[test]
    fn ganda_moola_and_abhukta_mula_flags() {
        let ashwini = compute_gandanta(5.0, GANDANTA_DEFAULT_ORB_DEG);
        assert!(ashwini.ganda_moola);

        let rohini = compute_gandanta(45.0, GANDANTA_DEFAULT_ORB_DEG);
        assert!(!rohini.ganda_moola);

        // Jyeshtha ends at 240°; the knot itself is the Abhukta Mula extreme.
        let abhukta = compute_gandanta(240.5, GANDANTA_DEFAULT_ORB_DEG);
        assert!(abhukta.in_gandanta && abhukta.abhukta_mula && abhukta.ganda_moola);

        // A wider point in the same junction is gandanta but not Abhukta Mula.
        let wide = compute_gandanta(242.5, GANDANTA_DEFAULT_ORB_DEG);
        assert!(wide.in_gandanta && !wide.abhukta_mula);
    }
}
