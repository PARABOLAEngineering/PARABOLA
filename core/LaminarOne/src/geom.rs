//! Shared integer-scaled circle geometry, exact astronomical root-finding,
//! and safe legacy ephemeris rise/set wrappers for PARABOLA & Laminar One.

use std::os::raw::c_char;

use serde::{Deserialize, Serialize};

use crate::bindings::{
    SE_BIT_DISC_CENTER, SE_BIT_HINDU_RISING, SE_BIT_NO_REFRACTION, SE_CALC_ITRANSIT,
    SE_CALC_MTRANSIT, SE_CALC_RISE, SE_CALC_SET, SE_EQU2HOR, SEFLG_EQUATORIAL, SEFLG_SWIEPH,
    SEFLG_TOPOCTR, int32, swe_azalt, swe_calc_ut, swe_rise_trans, swe_set_topo,
};
use crate::sidereal::ScopedSweStateGuard;

/// Canonical 40-bit integer circle modulus divisible by every classical astrological partition:
/// `2^10 * 3^6 * 5^6 * 7 * 11 = 898_128_000_000` (~1.443 micro-arcseconds/tick).
pub const CIRCLE_TICKS: u64 = 898_128_000_000;
pub const TICKS_PER_SIGN: u64 = CIRCLE_TICKS / 12; // 74_844_000_000
pub const TICKS_PER_DEGREE: u64 = CIRCLE_TICKS / 360; // 2_494_800_000
pub const TICKS_PER_ARCMIN: u64 = TICKS_PER_DEGREE / 60; // 41_580_000
pub const TICKS_PER_ARCSEC: u64 = TICKS_PER_ARCMIN / 60; // 693_000
pub const TICKS_PER_NAKSHATRA: u64 = CIRCLE_TICKS / 27; // 33_264_000_000
pub const TICKS_PER_PADA: u64 = CIRCLE_TICKS / 108; // 8_316_000_000
pub const TICKS_PER_TITHI: u64 = CIRCLE_TICKS / 30; // 29_937_600_000
pub const TICKS_PER_KARANA: u64 = CIRCLE_TICKS / 60; // 14_968_800_000
pub const TICKS_PER_KAKSHYA: u64 = TICKS_PER_SIGN / 8; // 9_355_500_000
pub const TICKS_PER_D150: u64 = TICKS_PER_SIGN / 150; // 498_960_000

const TICKS_PER_ARCSEC_F64: f64 = TICKS_PER_ARCSEC as f64;

/// Strictly wraps any finite angle in degrees into `[0.0, 360.0)` with `+0.0` normalization.
/// Never returns `360.0`, `-0.0`, or non-finite values.
#[inline]
pub fn mod_360(deg: f64) -> f64 {
    if !deg.is_finite() {
        return 0.0;
    }
    let r = deg.rem_euclid(360.0);
    if r >= 360.0 || r == 0.0 {
        0.0
    } else {
        r
    }
}

/// Shortest signed angular displacement from `a` to `b` in `(-180.0, 180.0]`.
#[inline]
pub fn signed_angle_diff_deg(a: f64, b: f64) -> f64 {
    let mut d = mod_360(b - a);
    if d > 180.0 {
        d -= 360.0;
    }
    if d == 0.0 { 0.0 } else { d }
}

/// Shortest unsigned angular separation between two ecliptic longitudes in `[0.0, 180.0]`.
#[inline]
pub fn shortest_separation_deg(a: f64, b: f64) -> f64 {
    signed_angle_diff_deg(a, b).abs()
}

/// Boundary proximity telemetry in exact arcseconds relative to a uniform partition cell.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BoundaryProximity {
    pub cell_index: u64,
    pub dist_lower_arcsec: f64,
    pub dist_upper_arcsec: f64,
    pub distance_to_boundary_arcsec: f64,
    /// `"lower"` when closer to cell start boundary, `"upper"` otherwise.
    pub nearest_side: &'static str,
}

/// Exact integer-scaled ecliptic circle point in `[0, CIRCLE_TICKS)`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub struct CircleTicks(pub u64);

impl CircleTicks {
    /// Converts floating-point degrees into the nearest tie-to-even integer tick in `[0, CIRCLE_TICKS)`.
    #[inline]
    pub fn from_deg(deg: f64) -> Self {
        let m = mod_360(deg);
        let scaled = (m / 360.0) * (CIRCLE_TICKS as f64);
        let rounded = scaled.round_ties_even() as u64;
        Self(rounded % CIRCLE_TICKS)
    }

    #[inline]
    pub fn to_deg(self) -> f64 {
        (self.0 as f64) * 360.0 / (CIRCLE_TICKS as f64)
    }

    /// Divides the circle uniformly by `cell_width` and returns `(cell_index, offset_ticks)`.
    #[inline]
    pub fn partition_exact(self, cell_width: u64) -> (u64, u64) {
        debug_assert!(cell_width > 0);
        (self.0 / cell_width, self.0 % cell_width)
    }

    /// Computes lower/upper boundary distances in arcseconds within `cell_width`.
    #[inline]
    pub fn boundary_proximity(self, cell_width: u64) -> BoundaryProximity {
        let (cell_index, offset) = self.partition_exact(cell_width);
        let dist_lower_arcsec = (offset as f64) / TICKS_PER_ARCSEC_F64;
        let dist_upper_arcsec = (cell_width.saturating_sub(offset) as f64) / TICKS_PER_ARCSEC_F64;
        let (distance_to_boundary_arcsec, nearest_side) = if dist_lower_arcsec <= dist_upper_arcsec {
            (dist_lower_arcsec, "lower")
        } else {
            (dist_upper_arcsec, "upper")
        };
        BoundaryProximity {
            cell_index,
            dist_lower_arcsec,
            dist_upper_arcsec,
            distance_to_boundary_arcsec,
            nearest_side,
        }
    }
}

/// Canonical zodiacal angle coupling `[0.0, 360.0)` degrees with bit-identical `CircleTicks`.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AngleDeg {
    pub deg: f64,
    pub ticks: CircleTicks,
}

impl AngleDeg {
    #[inline]
    pub fn new(raw_deg: f64) -> Self {
        let ticks = CircleTicks::from_deg(raw_deg);
        let deg = if ticks.0 == 0 && mod_360(raw_deg) >= 359.999 {
            0.0
        } else {
            mod_360(raw_deg)
        };
        Self { deg, ticks }
    }

    #[inline]
    pub fn from_ticks(ticks: CircleTicks) -> Self {
        Self {
            deg: ticks.to_deg(),
            ticks,
        }
    }

    /// Sign index `0..11` guaranteed consistent with `dms()`.
    #[inline]
    pub fn sign_index(self) -> u8 {
        ((self.ticks.0 / TICKS_PER_SIGN) % 12) as u8
    }

    #[inline]
    pub fn deg_in_sign(self) -> f64 {
        ((self.ticks.0 % TICKS_PER_SIGN) as f64) / (TICKS_PER_DEGREE as f64)
    }

    /// Integer `(degrees, minutes, seconds)` within sign (`0..=29, 0..=59, 0..=59`),
    /// floor-truncated in integer `CircleTicks` so DMS never overflows `sign_index()`.
    #[inline]
    pub fn dms(self) -> (u8, u8, u8) {
        let in_sign_ticks = self.ticks.0 % TICKS_PER_SIGN;
        let deg = (in_sign_ticks / TICKS_PER_DEGREE) as u8;
        let rem_min = in_sign_ticks % TICKS_PER_DEGREE;
        let min = (rem_min / TICKS_PER_ARCMIN) as u8;
        let rem_sec = rem_min % TICKS_PER_ARCMIN;
        let sec = (rem_sec / TICKS_PER_ARCSEC) as u8;
        (deg, min, sec)
    }

    /// Canonical 27-Nakshatra index (`0..=26`), 1-based Pada (`1..=4`), and intra-Nakshatra offset degrees.
    #[inline]
    pub fn nakshatra_pada(self) -> (u8, u8, f64) {
        let (nak_idx, rem) = self.ticks.partition_exact(TICKS_PER_NAKSHATRA);
        let pada = ((rem / TICKS_PER_PADA) + 1).clamp(1, 4) as u8;
        let offset_deg = (rem as f64) / (TICKS_PER_DEGREE as f64);
        ((nak_idx.min(26)) as u8, pada, offset_deg)
    }
}

/// Tropical solstice mirror: `mod_360(180.0 - lon)` (equi-declination pairs across `0° Cancer/Capricorn`).
#[inline]
pub fn antiscia_deg(lon_deg: f64) -> f64 {
    mod_360(180.0 - mod_360(lon_deg))
}

/// Tropical equinox mirror: `mod_360(360.0 - lon)` (equi-right-ascension-offset across `0° Aries/Libra`).
#[inline]
pub fn contra_antiscia_deg(lon_deg: f64) -> f64 {
    mod_360(360.0 - mod_360(lon_deg))
}

/// Parashara equal/unequal divisional sign + scaled intra-sign longitude for `D1..D60`, `D81`, `D108` (`D9OfD12`), `D150` (`Equal150`).
pub fn varga_longitude(lon_deg: f64, division: u16) -> AngleDeg {
    let a = AngleDeg::new(lon_deg);
    let s = a.sign_index() as usize;
    let in_sign_ticks = a.ticks.0 % TICKS_PER_SIGN;

    if division <= 1 {
        return a;
    }
    if division == 81 {
        return varga_longitude(varga_longitude(a.deg, 9).deg, 9);
    }
    if division == 108 {
        return varga_d108_d9_of_d12(a.deg);
    }

    if division == 30 {
        let d_in_sign = a.deg_in_sign();
        let is_odd = s.is_multiple_of(2);
        let zones: &[(f64, f64, usize)] = if is_odd {
            &[
                (0.0, 5.0, 0),   // Aries (Mars)
                (5.0, 10.0, 10), // Aquarius (Saturn)
                (10.0, 18.0, 8), // Sagittarius (Jupiter)
                (18.0, 25.0, 2), // Gemini (Mercury)
                (25.0, 30.0, 6), // Libra (Venus)
            ]
        } else {
            &[
                (0.0, 5.0, 1),   // Taurus (Venus)
                (5.0, 12.0, 5),  // Virgo (Mercury)
                (12.0, 20.0, 11), // Pisces (Jupiter)
                (20.0, 25.0, 9), // Capricorn (Saturn)
                (25.0, 30.0, 7), // Scorpio (Mars)
            ]
        };
        for &(lo, hi, target_sign) in zones {
            if d_in_sign < hi || (hi == 30.0 && d_in_sign <= 30.0) {
                let frac = ((d_in_sign - lo) / (hi - lo)).clamp(0.0, 0.999999999);
                return AngleDeg::new((target_sign as f64) * 30.0 + frac * 30.0);
            }
        }
        return a;
    }

    let n = division as u64;
    let cell = TICKS_PER_SIGN / n;
    let (part, rem) = if cell * n == TICKS_PER_SIGN {
        let p = (in_sign_ticks / cell).min(n - 1);
        let r = in_sign_ticks - p * cell;
        let scaled = ((r as u128) * (TICKS_PER_SIGN as u128) / (cell as u128)) as u64;
        (p as usize, scaled.min(TICKS_PER_SIGN - 1))
    } else {
        // General exact rational fallback via u128 when n doesn't divide TICKS_PER_SIGN (e.g. D7 = 7)
        let total = (in_sign_ticks as u128) * (n as u128);
        let p = ((total / (TICKS_PER_SIGN as u128)) as usize).min((n - 1) as usize);
        let rem_num = total % (TICKS_PER_SIGN as u128);
        let scaled = (rem_num % (TICKS_PER_SIGN as u128)) as u64;
        (p, scaled)
    };

    let odd = s.is_multiple_of(2);
    let mod3 = s % 3;
    let elem4 = s % 4;

    let target_sign = match division {
        2 => {
            if odd {
                if part == 0 { 4 } else { 3 }
            } else if part == 0 {
                3
            } else {
                4
            }
        }
        3 => (s + 4 * part) % 12,
        4 => (s + 3 * part) % 12,
        5 => {
            const ODD_5: [usize; 5] = [0, 10, 8, 2, 6];
            const EVEN_5: [usize; 5] = [1, 5, 11, 9, 7];
            if odd { ODD_5[part % 5] } else { EVEN_5[part % 5] }
        }
        6 => (if odd { 0 } else { 6 } + part) % 12,
        7 => (s + if odd { 0 } else { 6 } + part) % 12,
        8 => ([0, 8, 4][mod3] + part) % 12,
        9 => (9 * s + part) % 12,
        10 => (s + if odd { 0 } else { 8 } + part) % 12,
        12 => (s + part) % 12,
        16 => (4 * mod3 + part) % 12,
        20 => (8 * mod3 + part) % 12,
        24 => (if odd { 4 } else { 3 } + part) % 12,
        27 => (3 * elem4 + part) % 12,
        40 => (if odd { 0 } else { 6 } + part) % 12,
        45 => (4 * mod3 + part) % 12,
        60 => (s + part) % 12,
        150 => (6 * s + part) % 12,
        _ => ((s * (division as usize)) + part) % 12,
    };

    let out_ticks = CircleTicks(((target_sign as u64) * TICKS_PER_SIGN + rem) % CIRCLE_TICKS);
    AngleDeg::from_ticks(out_ticks)
}

/// D108 JHora / Parashari default: Navamsha (D9) of Dwadashamsha (D12).
#[inline]
pub fn varga_d108_d9_of_d12(lon_deg: f64) -> AngleDeg {
    let d12 = varga_longitude(lon_deg, 12);
    varga_longitude(d12.deg, 9)
}

/// Alternative non-commutative D108: Dwadashamsha (D12) of Navamsha (D9).
#[inline]
pub fn varga_d108_d12_of_d9(lon_deg: f64) -> AngleDeg {
    let d9 = varga_longitude(lon_deg, 9);
    varga_longitude(d9.deg, 12)
}

/// Relative-offset Brent–Dekker solver finding `u in [a_off, b_off]` such that `f(t_ref + u) == 0`.
/// Operating in `u` preserves sub-millisecond IEEE-754 mantissa resolution even at JD `-3_000_000` / `+7_900_000`.
pub fn brent_root_offset<F>(
    t_ref: f64,
    a_off: f64,
    b_off: f64,
    tol: f64,
    max_iter: usize,
    mut f: F,
) -> Option<f64>
where
    F: FnMut(f64) -> f64,
{
    let mut a = a_off;
    let mut b = b_off;
    let mut fa = f(t_ref + a);
    let mut fb = f(t_ref + b);
    if !fa.is_finite() || !fb.is_finite() || fa * fb > 0.0 {
        return None;
    }
    if fa.abs() == 0.0 {
        return Some(t_ref + a);
    }
    if fb.abs() == 0.0 {
        return Some(t_ref + b);
    }

    let mut c = a;
    let mut fc = fa;
    let mut d = b - a;
    let mut e = d;
    let eps = f64::EPSILON;

    for _ in 0..max_iter {
        if (fb > 0.0 && fc > 0.0) || (fb < 0.0 && fc < 0.0) {
            c = a;
            fc = fa;
            d = b - a;
            e = d;
        }
        if fc.abs() < fb.abs() {
            a = b;
            b = c;
            c = a;
            fa = fb;
            fb = fc;
            fc = fa;
        }
        let tol1 = 2.0 * eps * b.abs() + 0.5 * tol.max(1e-12);
        let xm = 0.5 * (c - b);
        if xm.abs() <= tol1 || fb == 0.0 {
            return Some(t_ref + b);
        }
        if e.abs() >= tol1 && fa.abs() > fb.abs() {
            let s = fb / fa;
            let (p, q) = if (a - c).abs() < eps {
                (2.0 * xm * s, 1.0 - s)
            } else {
                let q0 = fa / fc;
                let r = fb / fc;
                (
                    s * (2.0 * xm * q0 * (q0 - r) - (b - a) * (r - 1.0)),
                    (q0 - 1.0) * (r - 1.0) * (s - 1.0),
                )
            };
            let (p, q) = if p > 0.0 { (p, -q) } else { (-p, q) };
            if 2.0 * p < (3.0 * xm * q - (tol1 * q).abs()).min((e * q).abs()) {
                e = d;
                d = p / q;
            } else {
                d = xm;
                e = d;
            }
        } else {
            d = xm;
            e = d;
        }
        a = b;
        fa = fb;
        b += if d.abs() > tol1 { d } else { tol1.copysign(xm) };
        fb = f(t_ref + b);
        if !fb.is_finite() {
            return None;
        }
    }
    Some(t_ref + b)
}

/// Branch-cut-safe Brent solver for wrapped angular residuals `g(t) in (-180, 180]`:
/// rejects false `180°` jump discontinuities when `|g(a)| >= 90°` or `|g(b)| >= 90°`.
pub fn brent_root_angle_offset<F>(
    t_ref: f64,
    a_off: f64,
    b_off: f64,
    tol: f64,
    max_iter: usize,
    mut f: F,
) -> Option<f64>
where
    F: FnMut(f64) -> f64,
{
    let ga = f(t_ref + a_off);
    let gb = f(t_ref + b_off);
    if ga.abs() >= 90.0 || gb.abs() >= 90.0 || ga * gb > 0.0 {
        return None;
    }
    brent_root_offset(t_ref, a_off, b_off, tol, max_iter, f)
}

/// Explicit astronomical horizon convention for sunrise/sunset events.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum RiseSetConvention {
    #[default]
    UpperLimbApparent,
    DiscCenterApparent,
    DiscCenterGeometric,
    HinduRising,
}

impl RiseSetConvention {
    pub fn from_key(raw: &str) -> Self {
        match raw.trim().to_ascii_lowercase().as_str() {
            "disc_center_apparent" | "center_apparent" => Self::DiscCenterApparent,
            "hindu_rising" | "jhora" => Self::HinduRising,
            "disc_center_geometric" | "geometric" => Self::DiscCenterGeometric,
            _ => Self::UpperLimbApparent,
        }
    }

    pub fn rsmi_flags(self, is_rise: bool) -> int32 {
        let base = if is_rise { SE_CALC_RISE } else { SE_CALC_SET };
        let mod_bits = match self {
            Self::UpperLimbApparent => 0,
            Self::DiscCenterApparent => SE_BIT_DISC_CENTER,
            Self::DiscCenterGeometric => SE_BIT_DISC_CENTER | SE_BIT_NO_REFRACTION,
            Self::HinduRising => SE_BIT_HINDU_RISING,
        };
        (base | mod_bits) as int32
    }
}

/// Non-panicking outcome of a horizon rise/set query, including Arctic/Antarctic circumpolar regimes.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "status", rename_all = "camelCase")]
pub enum RiseTransOutcome {
    Event { jd_ut: f64 },
    CircumpolarAlwaysAbove { altitude_deg: f64 },
    CircumpolarAlwaysBelow { altitude_deg: f64 },
    Unavailable { reason: String },
}

/// Safely computes the next rise or set time after `jd_start_ut` using legacy ephemeris `swe_rise_trans`,
/// falling back cleanly to `swe_azalt` altitude classification at polar latitudes (`|phi| > ~65.7°`).
pub fn compute_rise_set_ut(
    jd_start_ut: f64,
    ipl: i32,
    geolat: f64,
    geolon: f64,
    elev_m: f64,
    is_rise: bool,
    conv: RiseSetConvention,
) -> RiseTransOutcome {
    let _swe_guard = ScopedSweStateGuard::reset_on_drop();
    let mut geopos = [geolon, geolat, elev_m];
    let mut tret = 0.0f64;
    let mut serr = [0 as c_char; 256];
    let rc = unsafe {
        swe_rise_trans(
            jd_start_ut,
            ipl,
            std::ptr::null_mut(),
            SEFLG_SWIEPH as int32,
            conv.rsmi_flags(is_rise),
            geopos.as_mut_ptr(),
            0.0,
            15.0,
            &mut tret,
            serr.as_mut_ptr(),
        )
    };
    if rc >= 0 && tret.is_finite() {
        return RiseTransOutcome::Event { jd_ut: tret };
    }

    if rc == -2 {
        // Circumpolar regime in legacy engine: query topocentric equatorial position -> SE_EQU2HOR
        let mut xx = [0.0f64; 6];
        let mut serr_c = [0 as c_char; 256];
        let rc_pos = unsafe {
            swe_set_topo(geolon, geolat, elev_m);
            swe_calc_ut(
                jd_start_ut,
                ipl,
                (SEFLG_SWIEPH | SEFLG_EQUATORIAL | SEFLG_TOPOCTR) as int32,
                xx.as_mut_ptr(),
                serr_c.as_mut_ptr(),
            )
        };
        if rc_pos >= 0 {
            let mut xin = [xx[0], xx[1], xx[2]];
            let mut xaz = [0.0f64; 3];
            unsafe {
                swe_azalt(
                    jd_start_ut,
                    SE_EQU2HOR as int32,
                    geopos.as_mut_ptr(),
                    0.0,
                    15.0,
                    xin.as_mut_ptr(),
                    xaz.as_mut_ptr(),
                );
            }
            let alt = match conv {
                RiseSetConvention::DiscCenterGeometric | RiseSetConvention::HinduRising => xaz[1],
                RiseSetConvention::UpperLimbApparent | RiseSetConvention::DiscCenterApparent => xaz[2],
            };
            if alt >= 0.0 {
                return RiseTransOutcome::CircumpolarAlwaysAbove { altitude_deg: alt };
            }
            return RiseTransOutcome::CircumpolarAlwaysBelow { altitude_deg: alt };
        }
    }

    let msg = unsafe {
        std::ffi::CStr::from_ptr(serr.as_ptr())
            .to_string_lossy()
            .into_owned()
    };
    RiseTransOutcome::Unavailable { reason: msg }
}

/// Computes the next upper (`SE_CALC_MTRANSIT`) or lower (`SE_CALC_ITRANSIT`) meridian
/// culmination after `jd_start_ut` via legacy ephemeris `swe_rise_trans`.
pub fn compute_meridian_transit_ut(
    jd_start_ut: f64,
    ipl: i32,
    geolat: f64,
    geolon: f64,
    elev_m: f64,
    upper: bool,
) -> RiseTransOutcome {
    let _swe_guard = ScopedSweStateGuard::reset_on_drop();
    let mut geopos = [geolon, geolat, elev_m];
    let mut tret = 0.0f64;
    let mut serr = [0 as c_char; 256];
    let rsmi = if upper { SE_CALC_MTRANSIT } else { SE_CALC_ITRANSIT } as int32;
    let rc = unsafe {
        swe_rise_trans(
            jd_start_ut,
            ipl,
            std::ptr::null_mut(),
            SEFLG_SWIEPH as int32,
            rsmi,
            geopos.as_mut_ptr(),
            1013.25,
            15.0,
            &mut tret,
            serr.as_mut_ptr(),
        )
    };
    if rc >= 0 && tret.is_finite() {
        RiseTransOutcome::Event { jd_ut: tret }
    } else {
        let msg = unsafe {
            std::ffi::CStr::from_ptr(serr.as_ptr())
                .to_string_lossy()
                .into_owned()
        };
        RiseTransOutcome::Unavailable { reason: msg }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bindings::SE_SUN;
    use crate::sidereal::models::nakshatra_from_sidereal_lon_rad;

    #[test]
    fn t1_mod_360_edge_vectors_never_overflow_or_emit_negative_zero() {
        for raw in [-0.0f64, -1e-17, 360.0] {
            let m = mod_360(raw);
            assert_eq!(m, 0.0);
            assert!(!m.is_sign_negative(), "negative zero for {raw}");
            assert_eq!(AngleDeg::new(raw).sign_index(), 0);
        }
        let edge = 359.99999999999994f64;
        assert!(mod_360(edge) < 360.0);
        let angle = AngleDeg::new(edge);
        assert_eq!(angle.ticks, CircleTicks(0));
        assert_eq!(angle.sign_index(), 0);
        assert_eq!(angle.dms(), (0, 0, 0));
    }

    #[test]
    fn t2_dms_and_sign_classification_are_consistent_at_boundaries() {
        let upper = AngleDeg::new(29.999999999999996);
        assert_eq!(upper.sign_index(), 1);
        assert_eq!(upper.dms(), (0, 0, 0));

        let lower = AngleDeg::new(29.9999);
        assert_eq!(lower.sign_index(), 0);
        assert_eq!(lower.dms(), (29, 59, 59));
    }

    #[test]
    fn t3_pushya_exact_boundary_at_93_deg_20_min() {
        let info = nakshatra_from_sidereal_lon_rad((280.0f64 / 3.0).to_radians());
        assert_eq!(info.index, 7, "280/3° must resolve to Pushya (7), got {}", info.name);
        assert_eq!(info.pada, 1);
        for k in 0..27 {
            let exact = ((k as f64) * 40.0 / 3.0).to_radians();
            let res = nakshatra_from_sidereal_lon_rad(exact);
            assert_eq!(res.index, k as u8, "Boundary mismatch at Nakshatra {k}");
            assert_eq!(res.pada, 1);
        }
    }

    #[test]
    fn t4_and_t5_varga_d150_and_parashara_unequal_d30() {
        let d150 = varga_longitude(0.6, 150);
        let (_, _, _) = d150.dms();
        let part = CircleTicks::from_deg(0.6).partition_exact(TICKS_PER_D150).0;
        assert_eq!(part, 3);
        assert_eq!(d150.sign_index(), 3); // 0*6 + 3 = Cancer

        // Odd D30 (Aries): 4.9 -> Ari (0), 5.1 -> Aqu (10), 10.1 -> Sag (8), 18.1 -> Gem (2), 25.1 -> Lib (6)
        assert_eq!(varga_longitude(4.9, 30).sign_index(), 0);
        assert_eq!(varga_longitude(5.1, 30).sign_index(), 10);
        assert_eq!(varga_longitude(10.1, 30).sign_index(), 8);
        assert_eq!(varga_longitude(18.1, 30).sign_index(), 2);
        assert_eq!(varga_longitude(25.1, 30).sign_index(), 6);
        // Even D30 (Taurus): 4.9 -> Tau (1), 5.1 -> Vir (5), 12.1 -> Pis (11), 20.1 -> Cap (9), 25.1 -> Sco (7)
        assert_eq!(varga_longitude(34.9, 30).sign_index(), 1);
        assert_eq!(varga_longitude(35.1, 30).sign_index(), 5);
        assert_eq!(varga_longitude(42.1, 30).sign_index(), 11);
        assert_eq!(varga_longitude(50.1, 30).sign_index(), 9);
        assert_eq!(varga_longitude(55.1, 30).sign_index(), 7);
    }

    #[test]
    fn t6_and_t7_d81_d108_noncommutativity_and_antiscia_involutions() {
        // D81 == D9(D9) across arbitrary test longitudes
        for lon in [4.0, 42.35, 137.8, 251.2, 359.5] {
            let d81 = varga_longitude(lon, 81);
            let nested = varga_longitude(varga_longitude(lon, 9).deg, 9);
            assert_eq!(d81.sign_index(), nested.sign_index());
        }
        // D108 non-commutativity at 4° Ari: D9(D12) vs D12(D9)
        let d9_of_d12 = varga_d108_d9_of_d12(4.0);
        let d12_of_d9 = varga_d108_d12_of_d9(4.0);
        assert_ne!(d9_of_d12.sign_index(), d12_of_d9.sign_index());

        // Antiscia & Contra-Antiscia seam wraps & involutions
        for lon in [0.0, 15.25, 90.0, 180.0, 270.0, 359.999] {
            let anti = antiscia_deg(lon);
            let double_anti = antiscia_deg(anti);
            assert!(shortest_separation_deg(lon, double_anti) < 1e-12);
            let contra = contra_antiscia_deg(lon);
            let double_contra = contra_antiscia_deg(contra);
            assert!(shortest_separation_deg(lon, double_contra) < 1e-12);
        }
        assert_eq!(antiscia_deg(0.0), 180.0);
        assert_eq!(contra_antiscia_deg(90.0), 270.0);
    }

    #[test]
    fn t9_and_t11_brent_solar_return_and_deep_time_precision() {
        let _lock = crate::engine::tests::TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        // T9: Find vernal equinox (Sun == 0° Aries) around March 20, 2026 using relative offset Brent
        let t_ref = 2461119.5; // 2026-03-20 00:00 UT
        let mut calls = 0usize;
        let root = brent_root_angle_offset(t_ref, 0.0, 2.0, 1e-9, 25, |jd| {
            calls += 1;
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            unsafe {
                swe_calc_ut(
                    jd,
                    SE_SUN as i32,
                    SEFLG_SWIEPH as int32,
                    xx.as_mut_ptr(),
                    serr.as_mut_ptr(),
                );
            }
            signed_angle_diff_deg(0.0, xx[0])
        })
        .expect("Equinox root should converge");
        assert!(calls <= 10, "Expected fast Brent convergence, got {calls} calls");
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        unsafe {
            swe_calc_ut(
                root,
                SE_SUN as i32,
                SEFLG_SWIEPH as int32,
                xx.as_mut_ptr(),
                serr.as_mut_ptr(),
            );
        }
        assert!(shortest_separation_deg(xx[0], 0.0) < 1e-8);

        // T11: Deep-time relative offset Brent precision near JD -3_000_000 and +7_900_000 (< 1e-8 day resolution)
        for deep_jd in [-3_000_000.0f64, 7_900_000.0f64] {
            let root_deep = brent_root_offset(deep_jd, -0.5, 0.5, 1e-10, 20, |jd| {
                (jd - deep_jd) - 0.123456789
            })
            .expect("Deep-time offset Brent must maintain sub-millisecond accuracy");
            assert!(((root_deep - deep_jd) - 0.123456789).abs() < 1e-9);
        }
    }

    #[test]
    fn t10_meridian_transit_and_polar_rise_set_guard() {
        let _lock = crate::engine::tests::TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        // Greenwich upper meridian transit ~12:00 UT near J2000 equinox
        let j2000 = 2451545.0; // 2000-01-01 12:00 UT
        match compute_meridian_transit_ut(j2000 - 0.5, SE_SUN as i32, 51.4779, 0.0, 0.0, true) {
            RiseTransOutcome::Event { jd_ut } => {
                assert!(jd_ut >= j2000 - 0.5 && jd_ut <= j2000 + 0.6);
            }
            other => panic!("Expected meridian transit event, got {other:?}"),
        }
        // Tromso 69.65N, 18.96E on Dec 21 polar night -> CircumpolarAlwaysBelow
        let dec21 = 2460665.5; // 2024-12-21 00:00 UT
        match compute_rise_set_ut(
            dec21,
            SE_SUN as i32,
            69.6492,
            18.9553,
            0.0,
            true,
            RiseSetConvention::UpperLimbApparent,
        ) {
            RiseTransOutcome::CircumpolarAlwaysBelow { altitude_deg } => {
                assert!(altitude_deg < 0.0);
            }
            other => panic!("Expected polar night CircumpolarAlwaysBelow at Tromso, got {other:?}"),
        }
    }
}
