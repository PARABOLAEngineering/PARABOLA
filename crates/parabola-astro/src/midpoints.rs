//! Midpoints as virtual bodies.
//!
//! A midpoint such as Sun/Moon gets a synthetic negative body ID, like the
//! South Node does, so anything that takes a list of body IDs (the wheel,
//! alerts, pattern watches, widgets, ACG) can take one specific midpoint
//! without showing all of them. Its longitude is the near (shorter-arc)
//! zodiacal midpoint, the convention of Ebertin and the Hamburg School; its
//! latitude is 0, since a midpoint is a point of the zodiac, not a sky object.

/// IDs `MIDPOINT_ID_BASE - (a * 1000 + b)` with component codes `0 <= a < b < 1000`
/// are midpoints. Ephemeris bodies 0..900 are their own code; virtual
/// points (South Node, angles, lots) take codes from 900 up.
pub const MIDPOINT_ID_BASE: i32 = -1_000_000;
const SPAN: i32 = 1000;
const VIRTUAL_CODES: &[(i32, i32)] = &[
    (crate::chart_model::SOUTH_NODE_ID, 950),
    (crate::chart_model::ASC_ID, 901),
    (crate::chart_model::MC_ID, 902),
    (crate::chart_model::DSC_ID, 903),
    (crate::chart_model::IC_ID, 904),
    (crate::chart_model::VERTEX_ID, 905),
    (crate::chart_model::ANTI_VERTEX_ID, 906),
    (crate::chart_model::EAST_POINT_ID, 907),
    (crate::chart_model::FORTUNE_ID, 911),
    (crate::chart_model::SPIRIT_ID, 912),
];

fn component_code(id: i32) -> Option<i32> {
    if (0..900).contains(&id) {
        return Some(id);
    }
    VIRTUAL_CODES.iter().find(|v| v.0 == id).map(|v| v.1)
}

fn component_id(code: i32) -> Option<i32> {
    if (0..900).contains(&code) {
        return Some(code);
    }
    VIRTUAL_CODES.iter().find(|v| v.1 == code).map(|v| v.0)
}

/// The ID of the a/b midpoint; None for a == b or points that cannot be components.
pub fn midpoint_id(a: i32, b: i32) -> Option<i32> {
    let (ca, cb) = (component_code(a)?, component_code(b)?);
    if ca == cb {
        return None;
    }
    Some(MIDPOINT_ID_BASE - (ca.min(cb) * SPAN + ca.max(cb)))
}

/// The two component IDs of a midpoint ID, in code order.
pub fn midpoint_pair(id: i32) -> Option<(i32, i32)> {
    let k = MIDPOINT_ID_BASE.checked_sub(id)?;
    if !(0..SPAN * SPAN).contains(&k) {
        return None;
    }
    let (a, b) = (k / SPAN, k % SPAN);
    if a >= b {
        return None;
    }
    Some((component_id(a)?, component_id(b)?))
}

pub fn is_midpoint_id(id: i32) -> bool {
    midpoint_pair(id).is_some()
}

/// The near midpoint of two longitudes, in [0, 360).
pub fn near_midpoint_lon(a: f64, b: f64) -> f64 {
    let mut diff = (b - a).rem_euclid(360.0);
    if diff > 180.0 {
        diff -= 360.0;
    }
    (a + diff / 2.0).rem_euclid(360.0)
}

/// RA/Dec (degrees) of the zodiacal midpoint of two bodies given their RA/Dec.
/// Works in any zodiac: the near midpoint of tropical longitudes is the
/// tropical image of the near midpoint of sidereal ones.
pub fn midpoint_equatorial(ra_a: f64, dec_a: f64, ra_b: f64, dec_b: f64, eps_deg: f64) -> (f64, f64) {
    let lon_a = equatorial_to_ecliptic_lon(ra_a, dec_a, eps_deg);
    let lon_b = equatorial_to_ecliptic_lon(ra_b, dec_b, eps_deg);
    ecliptic_to_equatorial(near_midpoint_lon(lon_a, lon_b), 0.0, eps_deg)
}

pub fn equatorial_to_ecliptic_lon(ra: f64, dec: f64, eps: f64) -> f64 {
    let (ra, dec, eps) = (ra.to_radians(), dec.to_radians(), eps.to_radians());
    let (x, y, z) = (dec.cos() * ra.cos(), dec.cos() * ra.sin(), dec.sin());
    let y_ecl = y * eps.cos() + z * eps.sin();
    y_ecl.atan2(x).to_degrees().rem_euclid(360.0)
}

pub fn ecliptic_to_equatorial(lon: f64, lat: f64, eps: f64) -> (f64, f64) {
    let (lon, lat, eps) = (lon.to_radians(), lat.to_radians(), eps.to_radians());
    let (x, y, z) = (lat.cos() * lon.cos(), lat.cos() * lon.sin(), lat.sin());
    let y_eq = y * eps.cos() - z * eps.sin();
    let z_eq = y * eps.sin() + z * eps.cos();
    (y_eq.atan2(x).to_degrees().rem_euclid(360.0), z_eq.asin().to_degrees())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ids_roundtrip_and_reject_bad_pairs() {
        let id = midpoint_id(1, 0).unwrap();
        assert_eq!(midpoint_id(0, 1), Some(id));
        assert_eq!(midpoint_pair(id), Some((0, 1)));
        assert!(is_midpoint_id(id));
        assert_eq!(midpoint_id(3, 3), None);
        assert_eq!(midpoint_id(-999, 0), None);
        assert!(!is_midpoint_id(crate::chart_model::SOUTH_NODE_ID));
        assert!(!is_midpoint_id(0));
        assert_eq!(midpoint_pair(midpoint_id(0, 898).unwrap()), Some((0, 898)));
        let asc_mc = midpoint_id(crate::chart_model::MC_ID, crate::chart_model::ASC_ID).unwrap();
        assert_eq!(midpoint_pair(asc_mc), Some((crate::chart_model::ASC_ID, crate::chart_model::MC_ID)));
    }

    #[test]
    fn near_midpoint_wraps_across_aries() {
        assert!((near_midpoint_lon(350.0, 10.0) - 0.0).abs() < 1e-9);
        assert!((near_midpoint_lon(10.0, 350.0) - 0.0).abs() < 1e-9);
        assert!((near_midpoint_lon(0.0, 90.0) - 45.0).abs() < 1e-9);
    }

    #[test]
    fn equatorial_midpoint_matches_ecliptic_midpoint() {
        let eps = 23.4392911;
        let (ra_a, dec_a) = ecliptic_to_equatorial(10.0, 0.0, eps);
        let (ra_b, dec_b) = ecliptic_to_equatorial(70.0, 0.0, eps);
        let (ra, dec) = midpoint_equatorial(ra_a, dec_a, ra_b, dec_b, eps);
        let (ra_x, dec_x) = ecliptic_to_equatorial(40.0, 0.0, eps);
        assert!((ra - ra_x).abs() < 1e-9 && (dec - dec_x).abs() < 1e-9);
    }
}
