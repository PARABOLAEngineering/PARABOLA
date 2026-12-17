//! Clean-room Astrological Houses, Horizon Transforms, Refraction, and Rise/Set/Transit (Apache-2.0).
//!
//! Covers all 24 astrological house systems (`P, K, O, R, C, A/E, V, W, X, H, T, B, M, D, N,
//! S, L, Q, F, Y, I, i, G, U`) with forward-mode `Dual` automatic differentiation for machine-
//! exact cusp and angle speeds (`deg/day`), plus `swe_azalt`, `swe_azalt_rev`, `swe_refrac`,
//! `swe_refrac_extended`, `swe_rise_trans`, and `swe_rise_trans_true_hor`.

#![allow(clippy::excessive_precision)]
#![allow(clippy::too_many_arguments)]

use std::f64::consts::{FRAC_PI_2, PI, TAU};
use std::ops::{Add, Div, Mul, Neg, Sub};
use std::os::raw::{c_char, c_int};

use crate::astrometry::{swe_calc_ut, swe_fixstar2_ut, write_c_err, AU_KM};
use crate::bindings::{
    SEFLG_BARYCTR, SEFLG_EQUATORIAL, SEFLG_HELCTR, SEFLG_J2000, SEFLG_JPLEPH,
    SEFLG_NONUT, SEFLG_RADIANS,
    SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH, SEFLG_TOPOCTR, SEFLG_TRUEPOS, SEFLG_XYZ,
    SE_APP_TO_TRUE, SE_BIT_ASTRO_TWILIGHT, SE_BIT_CIVIL_TWILIGHT, SE_BIT_DISC_BOTTOM,
    SE_BIT_DISC_CENTER, SE_BIT_FIXED_DISC_SIZE, SE_BIT_GEOHOR, SE_BIT_HINDU_RISING,
    SE_BIT_NAUTIC_TWILIGHT, SE_BIT_NO_REFRACTION, SE_CALC_ITRANSIT, SE_CALC_MTRANSIT,
    SE_CALC_RISE, SE_CALC_SET, SE_ECL2HOR, SE_EQU2HOR, SE_MOON, SE_SUN, SE_TRUE_NODE,
    SE_TRUE_TO_APP,
};
use crate::cache::{current_state_snapshot, get_or_eval_frame};
use crate::frames::{sidereal_ecliptic_info, DEG2RAD, RAD2DEG};
use crate::time::{deltat_days, gast_hours, gmst_hours};

// Mean rate of the apparent sidereal angle: one full turn plus the extra
// turn the Earth must make each day to keep up with the Sun's annual motion.
// `360 · (SOLAR_YEAR + 1) / SOLAR_YEAR` = 360.985647… °/day.
const ARMCS_DEG_PER_DAY: f64 = 360.0 * (365.24219893 + 1.0) / 365.24219893;

const EARTH_RADIUS_WGS84_M: f64 = 6_378_137.0;
const EARTH_RADIUS_DIP_M: f64 = 6_378_136.6;
const WGS84_F: f64 = 1.0 / 298.257_223_563;
const R_SUN_AU: f64 = 696_000.0 / AU_KM;
const R_MOON_AU: f64 = 1_737.4 / AU_KM;

// ---------------------------------------------------------------------------
// Forward-mode Dual arithmetic for exact cusp and angle speeds
// ---------------------------------------------------------------------------

#[derive(Copy, Clone, Debug, Default)]
struct Dual {
    v: f64,
    d: f64,
}

impl Dual {
    #[inline]
    fn c(v: f64) -> Self {
        Self { v, d: 0.0 }
    }    #[inline]
    fn new(v: f64, d: f64) -> Self {
        Self { v, d }
    }
    #[inline]
    fn sin_cos(self) -> (Self, Self) {
        let (s, c) = self.v.sin_cos();
        (Self::new(s, c * self.d), Self::new(c, -s * self.d))
    }
    #[inline]
    fn sin(self) -> Self {
        let (s, c) = self.v.sin_cos();
        Self::new(s, c * self.d)
    }
    #[inline]
    fn cos(self) -> Self {
        let (s, c) = self.v.sin_cos();
        Self::new(c, -s * self.d)
    }
    #[inline]
    fn tan(self) -> Self {
        let t = self.v.tan();
        Self::new(t, (1.0 + t * t) * self.d)
    }
    #[inline]
    fn asin(self) -> Self {
        let clamped = self.v.clamp(-1.0, 1.0);
        let denom = (1.0 - clamped * clamped).max(1e-30).sqrt();
        Self::new(clamped.asin(), self.d / denom)
    }
    #[inline]
    fn acos(self) -> Self {
        let clamped = self.v.clamp(-1.0, 1.0);
        let denom = (1.0 - clamped * clamped).max(1e-30).sqrt();
        Self::new(clamped.acos(), -self.d / denom)
    }
    #[inline]
    fn atan(self) -> Self {
        Self::new(self.v.atan(), self.d / (1.0 + self.v * self.v))
    }
    #[inline]
    fn atan2(self, x: Self) -> Self {
        let r2 = self.v * self.v + x.v * x.v;
        let d = if r2 > 1e-36 {
            (x.v * self.d - self.v * x.d) / r2
        } else {
            0.0
        };
        Self::new(self.v.atan2(x.v), d)
    }
    #[inline]
    fn sqrt(self) -> Self {
        let s = self.v.max(0.0).sqrt();
        let d = if s > 1e-30 { 0.5 * self.d / s } else { 0.0 };
        Self::new(s, d)
    }
    #[inline]
    fn abs(self) -> Self {
        if self.v < 0.0 { -self } else { self }
    }
    #[inline]
    fn to_norm_deg_pair(self) -> (f64, f64) {
        ((self.v * RAD2DEG).rem_euclid(360.0), self.d * RAD2DEG)
    }
}

impl Add for Dual {
    type Output = Self;
    #[inline]
    fn add(self, rhs: Self) -> Self {
        Self::new(self.v + rhs.v, self.d + rhs.d)
    }
}
impl Sub for Dual {
    type Output = Self;
    #[inline]
    fn sub(self, rhs: Self) -> Self {
        Self::new(self.v - rhs.v, self.d - rhs.d)
    }
}
impl Mul for Dual {
    type Output = Self;
    #[inline]
    fn mul(self, rhs: Self) -> Self {
        Self::new(self.v * rhs.v, self.v * rhs.d + self.d * rhs.v)
    }
}
impl Div for Dual {
    type Output = Self;
    #[inline]
    fn div(self, rhs: Self) -> Self {
        Self::new(
            self.v / rhs.v,
            (self.d * rhs.v - self.v * rhs.d) / (rhs.v * rhs.v),
        )
    }
}
impl Neg for Dual {
    type Output = Self;
    #[inline]
    fn neg(self) -> Self {
        Self::new(-self.v, -self.d)
    }
}

#[inline]
fn cross_d(a: [Dual; 3], b: [Dual; 3]) -> [Dual; 3] {
    [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ]
}

#[inline]
fn dot_f(a: [Dual; 3], b: [Dual; 3]) -> f64 {
    a[0].v * b[0].v + a[1].v * b[1].v + a[2].v * b[2].v
}

#[inline]
fn dot_d(a: [Dual; 3], b: [Dual; 3]) -> Dual {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

#[inline]
fn normalize_d(v: [Dual; 3]) -> [Dual; 3] {
    let n = dot_d(v, v).sqrt();
    [v[0] / n, v[1] / n, v[2] / n]
}

#[inline]
fn ecl_from_ra_d(ra: Dual, eps: Dual) -> Dual {
    let (sr, cr) = ra.sin_cos();
    let ce = eps.cos();
    sr.atan2(cr * ce)
}

#[inline]
fn ra_from_ecl_d(lam: Dual, eps: Dual) -> Dual {
    let (sl, cl) = lam.sin_cos();
    let ce = eps.cos();
    (sl * ce).atan2(cl)
}

#[inline]
fn dec_from_ecl_d(lam: Dual, eps: Dual) -> Dual {
    (lam.sin() * eps.sin()).asin()
}

#[inline]
fn clamp_dual(x: Dual, lo: f64, hi: f64) -> Dual {
    if x.v < lo {
        Dual::c(lo)
    } else if x.v > hi {
        Dual::c(hi)
    } else {
        x
    }
}

#[inline]
fn difdeg2n_deg(a: f64, b: f64) -> f64 {
    let d = (a - b).rem_euclid(360.0);
    if d >= 180.0 {
        d - 360.0
    } else {
        d
    }
}

#[inline]
fn degnorm_d(x: Dual) -> Dual {
    let v = x.v.rem_euclid(360.0);
    Dual::new(v, x.d)
}

#[inline]
fn sind_d(x: Dual) -> Dual {
    (x * Dual::c(DEG2RAD)).sin()
}

#[inline]
fn cosd_d(x: Dual) -> Dual {
    (x * Dual::c(DEG2RAD)).cos()
}

#[inline]
fn tand_d(x: Dual) -> Dual {
    (x * Dual::c(DEG2RAD)).tan()
}

#[inline]
fn asind_d(x: Dual) -> Dual {
    x.asin() * Dual::c(RAD2DEG)
}

#[inline]
fn acosd_d(x: Dual) -> Dual {
    x.acos() * Dual::c(RAD2DEG)
}

#[inline]
fn atand_d(x: Dual) -> Dual {
    x.atan() * Dual::c(RAD2DEG)
}

/// Ecliptic longitude of the ascendant for a place of pole `f_deg` at the
/// sidereal hour angle `x1` (degrees).
///
/// This is the textbook solution of the horizon-altitude equation for the
/// ecliptic: the ecliptic meets the horizon where
///
/// ```text
/// tan λ = sin x1 / (cos x1 · cos ε − tan f · sin ε)
/// ```
///
/// with `x1 = local sidereal angle + 90°`.  We evaluate it with `atan2`, which
/// selects the correct quadrant directly, so no per-quadrant case analysis is
/// needed.  `sine`/`cose` are `sin ε`/`cos ε` carried as dual numbers so the
/// caller gets the exact time derivative (`ρ = −dλ/dt` of the horizon point).
///
/// The two exact-pole limits (f = ±90°) are the degenerate horizon of a
/// vertical pole, where the ascendant is fixed at 0°/180°; the trailing snap
/// keeps the quadrantal values exact (the reference convention prints 360°
/// as 0°).
fn ascendant_d(x1: Dual, f_deg: f64, sine: Dual, cose: Dual) -> Dual {
    if (90.0 - f_deg).abs() < 1e-10 {
        return Dual::c(180.0);
    }
    if (90.0 + f_deg).abs() < 1e-10 {
        return Dual::c(0.0);
    }
    let x1 = degnorm_d(x1);
    let denom = cose * cosd_d(x1) - Dual::c((f_deg * DEG2RAD).tan()) * sine;
    let angle = sind_d(x1).atan2(denom) * Dual::c(RAD2DEG);
    let mut ass = degnorm_d(angle);
    let snap = |a: Dual, target: f64, value: f64| -> Dual {
        if (a.v - target).abs() < 1e-10 {
            Dual::new(value, a.d)
        } else {
            a
        }
    };
    ass = snap(ass, 90.0, 90.0);
    ass = snap(ass, 180.0, 180.0);
    ass = snap(ass, 270.0, 270.0);
    // The reference prints 360° as 0°.  This is not cosmetic: at the poles the
    // Alcabitius semi-arc reads the ascendant's declination, whose tangent is
    // multiplied by tan(φ) ≈ 6·10¹¹, so leaving the value a hair under 360°
    // makes the semi-arc swing by ~17°.
    ass = snap(ass, 360.0, 0.0);
    ass
}

/// `asc_raw_d(th, phi_deg)` is the ascendant for sidereal angle `th`
/// (radians) and geographic latitude `phi_deg`.  The pole height stays in
/// degrees: `tan(f)` is evaluated on the degree value, matching the
/// reference convention and avoiding a needless radian round trip.
fn asc_raw_d(th: Dual, phi_deg: f64, eps: Dual) -> Dual {
    let sine = eps.sin();
    let cose = eps.cos();
    let x1 = th * Dual::c(RAD2DEG) + Dual::c(90.0);
    let r = ascendant_d(x1, phi_deg, sine, cose);
    r * Dual::c(DEG2RAD)
}

/// Ascendant at the co-latitude pole `90° − φ`, expressed directly through
/// `tan(90° − φ) = cot φ`.
///
/// Forming the pole as `90° − φ` in `f64` rounds onto exactly 90° for
/// `|φ| < 1e-14°`, which would put a tiny *southern* latitude on the northern
/// side of the pole (the two one-sided limits differ: 180° vs 0°). Taking the
/// cotangent from `φ` itself keeps the side correct, and `φ = 0` uses the
/// `φ → 0+` limit (`cot φ → +∞`), matching the reference convention for every
/// system except the horizontal one (which evaluates at a tiny negative
/// latitude instead).
#[inline]
fn asc_at_co_lat_d(th: Dual, phi_deg: f64, eps: Dual) -> Dual {
    const CAP: f64 = 1e200;
    let tan_co_lat = if phi_deg == 0.0 {
        CAP
    } else {
        let p = phi_deg * DEG2RAD;
        (p.cos() / p.sin()).clamp(-CAP, CAP)
    };
    let (st, ct) = th.sin_cos();
    let (se, ce) = eps.sin_cos();
    ct.atan2(-(st * ce + Dual::c(tan_co_lat) * se))
}

#[inline]
fn intersect_great_circle_ecl_d(n_plane: [Dual; 3], ref_vec: [Dual; 3], eps: Dual) -> Dual {
    let (se, ce) = eps.sin_cos();
    let n_ecl = [Dual::c(0.0), -se, ce];
    let mut v = cross_d(n_plane, n_ecl);
    if dot_f(v, ref_vec) < 0.0 {
        v = [-v[0], -v[1], -v[2]];
    }
    let y_ecl = v[1] * ce + v[2] * se;
    y_ecl.atan2(v[0])
}

#[inline]
fn unwrap_deg_diff(a: f64, b: f64) -> f64 {
    (a - b + 540.0).rem_euclid(360.0) - 180.0
}

#[inline]
fn unwrap_rad_diff(a: f64, b: f64) -> f64 {
    let d = (a - b).rem_euclid(TAU);
    if d > PI { d - TAU } else { d }
}

// ---------------------------------------------------------------------------
// Quad / House System Solvers
// ---------------------------------------------------------------------------

fn compute_ascmc(th: Dual, phi_deg: f64, eps: Dual) -> [Dual; 8] {
    let asc = asc_raw_d(th, phi_deg, eps);
    let mc = ecl_from_ra_d(th, eps);
    let mut vertex = asc_at_co_lat_d(th + Dual::c(PI), phi_deg, eps);
    if unwrap_rad_diff(vertex.v, mc.v) > 0.0 {
        vertex = vertex + Dual::c(PI);
    }
    let eq_asc = asc_raw_d(th, 0.0, eps);
    let co_asc1 = asc_raw_d(th, -phi_deg, eps);
    // The second co-ascendant is evaluated at the pole reflected through the
    // horizon's pole, i.e. at the co-latitude `90° − φ` (see `asc_at_co_lat_d`).
    let co_asc2 = asc_at_co_lat_d(th, phi_deg, eps);
    let pol_asc = asc_raw_d(th + Dual::c(PI), phi_deg, eps);
    [asc, mc, th, vertex, eq_asc, co_asc1, co_asc2, pol_asc]
}

fn solve_porphyry(asc: Dual, mc: Dual) -> [Dual; 12] {
    let ic = mc + Dual::c(PI);
    let q1_wrap = (ic.v - asc.v).rem_euclid(TAU);
    let q1 = Dual::new(q1_wrap, ic.d - asc.d);
    let dsc = asc + Dual::c(PI);
    let q4 = Dual::c(PI) - q1;

    let c1 = asc;
    let c2 = asc + q1 * Dual::c(1.0 / 3.0);
    let c3 = asc + q1 * Dual::c(2.0 / 3.0);
    let c4 = ic;
    let c5 = ic + q4 * Dual::c(1.0 / 3.0);
    let c6 = ic + q4 * Dual::c(2.0 / 3.0);
    let c7 = dsc;
    let c8 = dsc + q1 * Dual::c(1.0 / 3.0);
    let c9 = dsc + q1 * Dual::c(2.0 / 3.0);
    let c10 = mc;
    let c11 = mc + q4 * Dual::c(1.0 / 3.0);
    let c12 = mc + q4 * Dual::c(2.0 / 3.0);
    [c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12]
}

/// Placidus house residual for fixed ecliptic `lam` (`is_diurnal = true` for `th -> East horizon`,
/// `false` for `IC -> East horizon`; `frac in [0, 1]` measured from meridian toward horizon).
#[inline]
fn placidus_residual(lam: Dual, th: Dual, eps: Dual, tan_phi: f64, is_diurnal: bool, frac: f64) -> Dual {
    let ra = ra_from_ecl_d(lam, eps);
    let dec = dec_from_ecl_d(lam, eps);
    let ad = (dec.tan() * Dual::c(tan_phi)).asin();
    let target_ra = if is_diurnal {
        th + (Dual::c(FRAC_PI_2) + ad) * Dual::c(frac)
    } else {
        th + Dual::c(PI) - (Dual::c(FRAC_PI_2) - ad) * Dual::c(frac)
    };
    Dual::new(unwrap_rad_diff(ra.v, target_ra.v), ra.d - target_ra.d)
}

/// Solves a single Placidus cusp (`is_diurnal`: above horizon east vs below horizon east; `frac`: 0 = meridian, 1 = ASC)
/// with machine-precision Newton iteration and implicit Dual differentiation for the speed.
fn solve_placidus_cusp(
    th: Dual,
    phi: f64,
    eps: Dual,
    is_diurnal: bool,
    frac: f64,
    guess_lam: f64,
) -> Option<Dual> {
    let tan_phi = phi.tan();
    let eps_c = Dual::c(eps.v);
    let th_c = Dual::c(th.v);
    let mut lam = guess_lam;
    // `∂residual/∂λ`, captured on the iteration that meets the tolerance.
    let mut df_dlam_at_lam: Option<f64> = None;
    for _ in 0..40 {
        let l_d = Dual::new(lam, 1.0);
        // Check diurnal circle feasibility
        let sin_dec = lam.sin() * eps.v.sin();
        let dec = sin_dec.clamp(-0.999999999999, 0.999999999999).asin();
        if (dec.tan() * tan_phi).abs() >= 1.0 - 1e-13 {
            return None;
        }
        let res = placidus_residual(l_d, th_c, eps_c, tan_phi, is_diurnal, frac);
        let deriv = res.d;
        df_dlam_at_lam = Some(deriv);
        if res.v.abs() < 1e-14 {
            break;
        }
        if deriv.abs() < 1e-12 {
            return None;
        }
        let step = (res.v / deriv).clamp(-0.35, 0.35);
        lam -= step;
        if step.abs() < 1e-14 {
            break;
        }
    }
    // Check converged cleanly
    let dec = (lam.sin() * eps.v.sin()).clamp(-1.0, 1.0).asin();
    if (dec.tan() * tan_phi).abs() >= 1.0 - 1e-12 {
        return None;
    }
    // Implicit differentiation.  The residual is
    //   f = ra(λ) − (th + offset(λ)),
    // and the sidereal angle enters the target with coefficient exactly 1,
    // so ∂f/∂th = −1 and dλ/dth = 1/(∂f/∂λ).
    let df_dlam = match df_dlam_at_lam {
        Some(d) if d.abs() >= 1e-12 => d,
        _ => placidus_residual(
            Dual::new(lam, 1.0),
            Dual::c(th.v),
            Dual::c(eps.v),
            tan_phi,
            is_diurnal,
            frac,
        )
        .d,
    };
    if df_dlam.abs() < 1e-12 {
        return None;
    }
    Some(Dual::new(lam.rem_euclid(TAU), th.d / df_dlam))
}

fn solve_placidus_standard(th: Dual, phi: f64, eps: Dual, asc: Dual, mc: Dual) -> Option<[Dual; 12]> {
    let ic_v = mc.v + PI;
    let d_mc_asc = unwrap_rad_diff(asc.v, mc.v).rem_euclid(TAU);
    let d_asc_ic = unwrap_rad_diff(ic_v, asc.v).rem_euclid(TAU);

    let c11 = solve_placidus_cusp(th, phi, eps, true, 1.0 / 3.0, mc.v + d_mc_asc / 3.0)?;
    let c12 = solve_placidus_cusp(th, phi, eps, true, 2.0 / 3.0, mc.v + 2.0 * d_mc_asc / 3.0)?;
    let c2 = solve_placidus_cusp(th, phi, eps, false, 2.0 / 3.0, asc.v + d_asc_ic / 3.0)?;
    let c3 = solve_placidus_cusp(th, phi, eps, false, 1.0 / 3.0, asc.v + 2.0 * d_asc_ic / 3.0)?;

    Some([
        asc,
        c2,
        c3,
        mc + Dual::c(PI),
        c11 + Dual::c(PI),
        c12 + Dual::c(PI),
        asc + Dual::c(PI),
        c2 + Dual::c(PI),
        c3 + Dual::c(PI),
        mc,
        c11,
        c12,
    ])
}

/// Gauquelin 36-sector Placidus (`cusps[1..=36]`, clockwise from `1 = ASC`, `10 = MC`, `19 = DSC`, `28 = IC`).
fn solve_gauquelin_36(th: Dual, phi: f64, eps: Dual, asc: Dual, mc: Dual) -> Option<[Dual; 36]> {
    let ic_v = mc.v + PI;
    let d_mc_asc = unwrap_rad_diff(asc.v, mc.v).rem_euclid(TAU);
    let d_asc_ic = unwrap_rad_diff(ic_v, asc.v).rem_euclid(TAU);
    let mut out = [Dual::c(0.0); 36];

    // Sector 1 (ASC) -> 10 (MC): diurnal, frac = (10 - idx)/9 from MC toward ASC
    out[0] = asc;
    out[9] = mc;
    out[18] = asc + Dual::c(PI);
    out[27] = mc + Dual::c(PI);

    for k in 1..9 {
        let frac_east = (9 - k) as f64 / 9.0; // k=1 -> 8/9 (near ASC), k=8 -> 1/9 (near MC)
        let east_u = solve_placidus_cusp(
            th,
            phi,
            eps,
            true,
            frac_east,
            mc.v + frac_east * d_mc_asc,
        )?;
        out[k] = east_u;
        out[18 + k] = east_u + Dual::c(PI); // DSC -> IC below horizon west (20..27)

        let frac_below = k as f64 / 9.0; // IC->ASC clockwise = opposite of ASC->IC: k=1 -> 1/9 from MC->DSC (c11 = opp of c29!)
        // Specifically: sectors 11..18 (index 10..17) lie from MC (270/MC) to DSC above horizon,
        // which are directly opposite sectors 29..36 (index 28..35) from IC to ASC below horizon!
        let below_e = solve_placidus_cusp(
            th,
            phi,
            eps,
            false,
            frac_below,
            ic_v - frac_below * d_asc_ic,
        )?;
        out[9 + k] = below_e + Dual::c(PI); // MC -> DSC (sectors 11..18, indices 10..17)
        out[27 + k] = below_e; // IC -> ASC (sectors 29..36, indices 28..35)
    }
    Some(out)
}

fn solve_koch(th: Dual, phi: f64, eps: Dual, asc: Dual, mc: Dual) -> Option<[Dual; 12]> {
    let dec_mc = dec_from_ecl_d(mc, eps);
    let sin_ad = dec_mc.tan() * Dual::c(phi.tan());
    if sin_ad.v.abs() >= 1.0 - 1e-13 {
        return None;
    }
    let ad_mc = sin_ad.asin();
    let f60 = Dual::c(60.0 * DEG2RAD);
    let f30 = Dual::c(30.0 * DEG2RAD);
    let twothirds = Dual::c(2.0 / 3.0);
    let onethird = Dual::c(1.0 / 3.0);

    let c11 = asc_raw_d(th - f60 - ad_mc * twothirds, phi * RAD2DEG, eps);
    let c12 = asc_raw_d(th - f30 - ad_mc * onethird, phi * RAD2DEG, eps);
    let c2 = asc_raw_d(th + f30 + ad_mc * onethird, phi * RAD2DEG, eps);
    let c3 = asc_raw_d(th + f60 + ad_mc * twothirds, phi * RAD2DEG, eps);
    Some([
        asc,
        c2,
        c3,
        mc + Dual::c(PI),
        c11 + Dual::c(PI),
        c12 + Dual::c(PI),
        asc + Dual::c(PI),
        c2 + Dual::c(PI),
        c3 + Dual::c(PI),
        mc,
        c11,
        c12,
    ])
}

fn solve_regiomontanus(th: Dual, phi: f64, eps: Dual, asc: Dual, mc: Dual) -> [Dual; 12] {
    let (se, ce) = eps.sin_cos();
    let tphi = Dual::c(phi.tan());
    let cusps_h = [
        (30.0 * DEG2RAD, 10),  // cusp 11 (idx 10)
        (60.0 * DEG2RAD, 11),  // cusp 12 (idx 11)
        (120.0 * DEG2RAD, 1),  // cusp 2  (idx 1)
        (150.0 * DEG2RAD, 2),  // cusp 3  (idx 2)
    ];
    let mut out = [Dual::c(0.0); 12];
    out[0] = asc;
    out[3] = mc + Dual::c(PI);
    out[6] = asc + Dual::c(PI);
    out[9] = mc;
    for (h_deg_rad, idx) in cusps_h {
        let (sh, _ch) = h_deg_rad.sin_cos();
        let a = th + Dual::c(h_deg_rad);
        let (sa, ca) = a.sin_cos();
        let lam = sa.atan2(ca * ce - Dual::c(sh) * tphi * se);
        out[idx] = lam;
        out[(idx + 6) % 12] = lam + Dual::c(PI);
    }
    out
}

fn solve_campanus(th: Dual, phi: f64, eps: Dual, asc: Dual, mc: Dual) -> [Dual; 12] {
    let (st, ct) = th.sin_cos();
    let (sp, cp) = phi.sin_cos();
    let n_hor = [Dual::c(-sp) * ct, Dual::c(-sp) * st, Dual::c(cp)];
    let e_hor = [-st, ct, Dual::c(0.0)];
    let z_hor = [Dual::c(cp) * ct, Dual::c(cp) * st, Dual::c(sp)];

    let mut out = [Dual::c(0.0); 12];
    out[0] = asc;
    out[3] = mc + Dual::c(PI);
    out[6] = asc + Dual::c(PI);
    out[9] = mc;

    // Prime Vertical point at altitude angle `a` from East upward through Zenith:
    // P(a) = cos(a)*E_hor + sin(a)*Z_hor -> great circle through N_hor and P(a)
    let specs = [(30.0, 11), (60.0, 10), (120.0, 8), (150.0, 7)];
    for (a_deg, idx) in specs {
        let (sa, ca) = (a_deg * DEG2RAD).sin_cos();
        let pt = [
            Dual::c(ca) * e_hor[0] + Dual::c(sa) * z_hor[0],
            Dual::c(ca) * e_hor[1] + Dual::c(sa) * z_hor[1],
            Dual::c(ca) * e_hor[2] + Dual::c(sa) * z_hor[2],
        ];
        let n_plane = cross_d(n_hor, pt);
        let lam = intersect_great_circle_ecl_d(n_plane, pt, eps);
        out[idx] = lam;
        out[(idx + 6) % 12] = lam + Dual::c(PI);
    }
    out
}

/// Signed difference between two angles in radians, in `(-π, π]`.
#[inline]
fn difdeg2n_rad(a: f64, b: f64) -> f64 {
    let d = (a - b).rem_euclid(TAU);
    if d >= PI { d - TAU } else { d }
}

/// Horizon/azimuth houses (`H`).
///
/// The system divides the prime vertical into twelve equal arcs and projects
/// each division point onto the ecliptic along the great circle that runs
/// through the north and south points of the horizon.  Equivalently, each cusp
/// is the ecliptic intersection with the horizon of a *mirror* site:
///
/// * the northern point of the prime vertical sits at pole `f = 90° − φ`
///   (southern sites use `f = −90° − φ`);
/// * cusps 1, 2, 3 divide the 90°/60°/30° arcs, and 11, 12 are their western
///   counterparts, so the same intersection primitive is reused with shifted
///   pole heights `fh1 = asin(sin f / 2)` and `fh2 = asin(√3 sin f / 2)` and
///   sidereal offsets `xh1`, `xh2`.
///
/// All five base cusps therefore reduce to `ascendant_d`, our derived
/// closed-form horizon intersection; the ordering conventions (the 180° flips
/// that keep the cusps counter-clockwise and the western-hemisphere swap near
/// the polar circle) are the definition of the house sequence.  Cusp speeds
/// fall out of the dual-number derivative of the same primitive.
fn solve_horizontal(
    th: Dual,
    geolat_deg: f64,
    eps: Dual,
    asc_glob: Dual,
    mc_glob: Dual,
) -> ([Dual; 12], Dual, Dual) {
    // `fi` is the pole of the prime vertical, as legacy engine builds it.
    let mut fi_deg = if geolat_deg > 0.0 {
        90.0 - geolat_deg
    } else {
        -90.0 - geolat_deg
    };
    if (fi_deg.abs() - 90.0).abs() < 1e-10 {
        fi_deg = if fi_deg < 0.0 {
            -90.0 + 1e-10
        } else {
            90.0 - 1e-10
        };
    }
    let fi = fi_deg * DEG2RAD;
    let thc = th + Dual::c(PI);

    let fh1 = (fi.sin() / 2.0).asin();
    let fh2 = ((3.0f64).sqrt() / 2.0 * fi.sin()).asin();
    let cosfi = fi.cos();
    let (xh1, xh2) = if cosfi.abs() == 0.0 {
        let q = if fi > 0.0 { FRAC_PI_2 } else { 3.0 * FRAC_PI_2 };
        (q, q)
    } else {
        let r1 = (3.0f64).sqrt() / cosfi;
        let r2 = (1.0 / 3.0f64.sqrt()) / cosfi;
        (r1.atan(), r2.atan())
    };
    let mut c1 = asc_raw_d(thc, fi_deg, eps);
    let mut c2 = asc_raw_d(thc + Dual::c(xh2), fh2 * RAD2DEG, eps);
    let mut c3 = asc_raw_d(thc + Dual::c(xh1), fh1 * RAD2DEG, eps);
    let mut c11 = asc_raw_d(thc - Dual::c(xh1), fh1 * RAD2DEG, eps);
    let mut c12v = asc_raw_d(thc - Dual::c(xh2), fh2 * RAD2DEG, eps);

    let mut asc = asc_glob;
    let mut mc = mc_glob;
    let mut c10 = mc;
    let ekl_deg = (eps.v * RAD2DEG).abs();
    if fi_deg.abs() >= 90.0 - ekl_deg {
        if difdeg2n_rad(asc.v, mc.v) < 0.0 {
            asc = asc + Dual::c(PI);
            mc = mc + Dual::c(PI);
            c10 = mc;
            c1 = c1 + Dual::c(PI);
            c2 = c2 + Dual::c(PI);
            c3 = c3 + Dual::c(PI);
            c11 = c11 + Dual::c(PI);
            c12v = c12v + Dual::c(PI);
        }
    }
    c1 = c1 + Dual::c(PI);
    c2 = c2 + Dual::c(PI);
    c3 = c3 + Dual::c(PI);
    c11 = c11 + Dual::c(PI);
    c12v = c12v + Dual::c(PI);

    let c4 = c10 + Dual::c(PI);
    let c5 = c11 + Dual::c(PI);
    let c6 = c12v + Dual::c(PI);
    let c7 = c1 + Dual::c(PI);
    let c8 = c2 + Dual::c(PI);
    let c9 = c3 + Dual::c(PI);

    if difdeg2n_rad(asc.v, mc.v) < 0.0 {
        asc = asc + Dual::c(PI);
    }

    let mut cusps = [c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12v];
    // Keep cusp 1 (the Antivertex) in the eastern hemisphere.  Near the
    // equator the prime-vertical pole is degenerate and the raw intersection
    // collapses onto 0°/180°; the ARMC — not the sign of a tiny latitude —
    // decides which of the two is east.  Invert the whole cusp ring when the
    // raw cusp lies west of the meridian; the Ascendant/MC angles stay put.
    if unwrap_rad_diff(cusps[0].v, mc.v) < 0.0 {
        for cusp in &mut cusps {
            *cusp = *cusp + Dual::c(PI);
        }
    }
    (cusps, asc, mc)
}

/// Krusinski–Pisa–Goelzer cusps, derived from the great circle through the
/// ascendant and the zenith.
///
/// Definition: that circle is divided into 12 equal arcs starting at the
/// ascendant (cusp 1) and running so that the zenith falls on cusp 10. Each
/// division point is projected onto the ecliptic along its **meridian** (the
/// great circle through both celestial poles). Equivalently, for each division
/// point `p` take the plane normal `m = ẑ × p`, intersect it with the ecliptic
/// plane, and read the resulting longitude.
///
/// Everything is evaluated as unit vectors in the mean equator of date, so the
/// dual-number derivative gives the exact cusp speed with no degree/radian
/// round trips and no coordinate-ladder state.
fn solve_krusinski(
    th: Dual,
    phi_deg: f64,
    eps: Dual,
    asc: Dual,
    mc: Dual,
) -> ([Dual; 12], Dual) {
    // Keep the ascendant in the eastern hemisphere (polar convention).
    let mut ac = degnorm_d(asc * Dual::c(RAD2DEG));
    let mc_deg = degnorm_d(mc * Dual::c(RAD2DEG));
    if difdeg2n_deg(ac.v, mc_deg.v) < 0.0 {
        ac = degnorm_d(ac + Dual::c(180.0));
    }

    let (se, ce) = eps.sin_cos();
    let (sp, cp) = (phi_deg * DEG2RAD).sin_cos();
    let (st, ct) = th.sin_cos();
    let ac_rad = ac * Dual::c(DEG2RAD);
    let (sa, ca) = ac_rad.sin_cos();

    // Ascendant on the ecliptic, expressed in the equatorial frame.
    let a = [ca, sa * ce, sa * se];
    // Local zenith: declination equals the geographic latitude, RA equals RAMC.
    let z = [Dual::c(cp) * ct, Dual::c(cp) * st, Dual::c(sp)];
    // In-plane direction from the ascendant toward the zenith.
    let a_dot_z = dot_d(a, z);
    let u = normalize_d([
        z[0] - a[0] * a_dot_z,
        z[1] - a[1] * a_dot_z,
        z[2] - a[2] * a_dot_z,
    ]);
    // Ecliptic-plane normal in the equatorial frame.
    let n_ecl = [Dual::c(0.0), -se, ce];

    let mut out = [Dual::c(0.0); 12];
    for (k, slot) in out.iter_mut().enumerate() {
        // Cusp k+1 sits at angle −30k° from the ascendant on the house circle;
        // this makes cusp 10 (−270° ≡ +90°) the zenith.
        let alpha = -(k as f64) * 30.0 * DEG2RAD;
        let (salpha, calpha) = alpha.sin_cos();
        let p = [
            a[0] * Dual::c(calpha) + u[0] * Dual::c(salpha),
            a[1] * Dual::c(calpha) + u[1] * Dual::c(salpha),
            a[2] * Dual::c(calpha) + u[2] * Dual::c(salpha),
        ];
        // Meridian plane through p: normal `ẑ × p`.
        let m = [-p[1], p[0], Dual::c(0.0)];
        // Intersection direction of that meridian with the ecliptic.
        let d = cross_d(m, n_ecl);
        let lon_ecl = (d[1] * ce + d[2] * se).atan2(d[0]);
        *slot = degnorm_d(lon_ecl * Dual::c(RAD2DEG));
    }
    (out.map(|d| d * Dual::c(DEG2RAD)), ac * Dual::c(DEG2RAD))
}

fn solve_apc(th: Dual, phi: f64, eps: Dual, asc: Dual, mc: Dual) -> [Dual; 12] {
    let (st, ct) = th.sin_cos();
    let (sp, cp) = phi.sin_cos();
    let n_hor = [Dual::c(-sp) * ct, Dual::c(-sp) * st, Dual::c(cp)];
    let dec_asc = dec_from_ecl_d(asc, eps);
    let x = -Dual::c(phi.tan()) * dec_asc.tan();
    let dsa = if x.v >= 1.0 {
        Dual::c(0.0)
    } else if x.v <= -1.0 {
        Dual::c(PI)
    } else {
        x.acos()
    };
    let nsa = Dual::c(PI) - dsa;
    let third = Dual::c(1.0 / 3.0);
    let twothirds = Dual::c(2.0 / 3.0);

    // Offset from ARMC for cusps [10, 11, 12, 1, 2, 3, 4, 5, 6, 7, 8, 9]
    let offsets = [
        Dual::c(0.0),
        dsa * third,
        dsa * twothirds,
        dsa,
        dsa + nsa * third,
        dsa + nsa * twothirds,
        Dual::c(PI),
        Dual::c(PI) + nsa * third,
        Dual::c(PI) + nsa * twothirds,
        Dual::c(TAU) - dsa,
        Dual::c(TAU) - dsa * twothirds,
        Dual::c(TAU) - dsa * third,
    ];
    let target_indices = [9, 10, 11, 0, 1, 2, 3, 4, 5, 6, 7, 8];
    let (sd, cd) = dec_asc.sin_cos();
    let (se, ce) = eps.sin_cos();
    let quad_mid = |b0: f64, b1: f64| -> [Dual; 3] {
        let d01 = (b1 - b0).rem_euclid(TAU);
        let mid = b0 + if d01 <= PI { 0.5 * d01 } else { -0.5 * (TAU - d01) };
        let (sm, cm) = mid.sin_cos();
        [Dual::c(cm), Dual::c(sm * ce.v), Dual::c(sm * se.v)]
    };
    let ic_v = mc.v + PI;
    let dsc_v = asc.v + PI;
    let mut out = [Dual::c(0.0); 12];
    for (ho, idx) in offsets.into_iter().zip(target_indices) {
        if idx == 0 {
            out[0] = asc;
        } else if idx == 3 {
            out[3] = mc + Dual::c(PI);
        } else if idx == 6 {
            out[6] = asc + Dual::c(PI);
        } else if idx == 9 {
            out[9] = mc;
        } else {
            if matches!(idx, 10 | 11 | 7 | 8) && dsa.v < 1e-12 {
                out[idx] = mc;
                continue;
            }
            if matches!(idx, 1 | 2 | 4 | 5) && nsa.v < 1e-12 {
                out[idx] = mc + Dual::c(PI);
                continue;
            }
            let (b0, b1) = match idx {
                10 | 11 => (mc.v, asc.v),
                1 | 2 => (asc.v, ic_v),
                4 | 5 => (ic_v, dsc_v),
                _ => (dsc_v, mc.v),
            };
            let ra_p = th + ho;
            let (sr, cr) = ra_p.sin_cos();
            let pt = [cd * cr, cd * sr, sd];
            let n_plane = cross_d(n_hor, pt);
            let n_sq = n_plane[0].v * n_plane[0].v + n_plane[1].v * n_plane[1].v + n_plane[2].v * n_plane[2].v;
            if n_sq < 1e-24 {
                out[idx] = if matches!(idx, 10 | 11 | 4 | 5) { mc } else { asc };
            } else {
                out[idx] = intersect_great_circle_ecl_d(n_plane, quad_mid(b0, b1), eps);
            }
        }
    }
    out
}

/// Final Makransky projection: the ecliptic cusp as a function of `w`, the
/// house circle's position measured from the meridian.  `w`, `pole` and `ecl`
/// are in degrees; the returned cusp is in degrees.  This is the step the
/// Makransky solution shares for every cusp, so the derivative with respect to
/// `w` follows the same chain of `atand` calls.
fn makransky_cusp_from_w(w: Dual, pole: Dual, ecl: Dual, ih: usize, lat: f64) -> Dual {
    let sinecl = sind_d(ecl);
    let mut r = Dual::c(0.0);
    let mut cu;
    if w.v == 90.0 || w.v == 270.0 {
        // Which meridian side w names depends on the hemisphere.  Southern
        // charts have already had rah turned by 180, so the side this frame
        // calls w == 90 is the one a northern chart calls w == 270.
        let at90 = if w.v == 90.0 { lat >= 0.0 } else { lat < 0.0 };
        r = atand_d(sinecl * tand_d(pole));
        cu = if at90 {
            if ih <= 3 || ih >= 11 { Dual::c(90.0) + r } else { Dual::c(90.0) - r }
        } else if ih <= 3 || ih >= 11 {
            Dual::c(270.0) - r
        } else {
            Dual::c(270.0) + r
        };
    } else {
        let m = atand_d((tand_d(pole) / cosd_d(w)).abs());
        let z = if ih <= 3 || ih >= 11 {
            if w.v > 90.0 && w.v < 270.0 { m - ecl } else { m + ecl }
        } else if w.v > 90.0 && w.v < 270.0 {
            m + ecl
        } else {
            m - ecl
        };
        if z.v == 90.0 {
            cu = Dual::c(if w.v < 180.0 { 90.0 } else { 270.0 });
        } else {
            // r is between 0 and 90.
            r = atand_d((cosd_d(m) * tand_d(w) / cosd_d(z)).abs());
            cu = if w.v < 90.0 {
                r
            } else if w.v > 90.0 && w.v < 180.0 {
                Dual::c(180.0) - r
            } else if w.v >= 180.0 && w.v < 270.0 {
                Dual::c(180.0) + r
            } else {
                Dual::c(360.0) - r
            };
        }
        if z.v > 90.0 {
            // The value falls away from Cancer; quadrant and the side of
            // z = 90 only fix the sign in front of r.
            cu = if w.v < 90.0 {
                Dual::c(180.0) - r
            } else if w.v > 90.0 && w.v < 180.0 {
                r
            } else if w.v >= 180.0 && w.v < 270.0 {
                Dual::c(360.0) - r
            } else {
                Dual::c(180.0) + r
            };
        }
        if lat < 0.0 {
            cu = degnorm_d(cu + Dual::c(180.0));
        }
    }
    degnorm_d(cu)
}

/// Sunshine houses, Makransky solution (`'i'`).
///
/// Makransky divides the Sun's diurnal and nocturnal arcs into sixths and
/// carries house circles through the division points; each cusp is the
/// ecliptic intersection of a great circle whose pole height is set by the
/// Sun's declination.  The released reference holds the declination fixed for
/// the derivative, and so does this routine: `dec_sun.d` is zero by contract.
fn solve_makransky(th: Dual, phi_deg: f64, eps: Dual, asc: Dual, mc: Dual, dec_sun: Dual) -> Option<[Dual; 12]> {
    let lat = phi_deg;
    let ramc = th * Dual::c(RAD2DEG);
    let dec = dec_sun * Dual::c(RAD2DEG);
    let ecl = eps * Dual::c(RAD2DEG);
    let (sinlat, coslat) = (lat * DEG2RAD).sin_cos();
    let tanlat = sinlat / coslat;
    let tandec = tand_d(dec);
    let arg = tandec * Dual::c(tanlat);
    // Beyond the polar circle the Sun can stay above or below the horizon and
    // the arcs are undefined; the reference falls back to Porphyry there.
    if arg.v.abs() >= 1.0 {
        return None;
    }
    let ad = asind_d(arg);
    let nsa = Dual::c(90.0) - ad;
    let dsa = Dual::c(90.0) + ad;
    let third = Dual::c(1.0 / 3.0);
    let twothirds = Dual::c(2.0 / 3.0);
    let mut xh = [Dual::c(0.0); 13];
    xh[2] = nsa * third * Dual::c(-2.0);
    xh[3] = nsa * third * Dual::c(-1.0);
    xh[5] = nsa * third;
    xh[6] = nsa * twothirds;
    xh[8] = dsa * third * Dual::c(-2.0);
    xh[9] = dsa * third * Dual::c(-1.0);
    xh[11] = dsa * third;
    xh[12] = dsa * twothirds;

    let mut out = [Dual::c(0.0); 12];
    // Cusps 1 and 10 are the Ascendant and MC, and 4 and 7 their opposites.
    out[0] = asc;
    out[3] = mc + Dual::c(PI);
    out[6] = asc + Dual::c(PI);
    out[9] = mc;
    for ih in 1..=12usize {
        if (ih - 1) % 3 == 0 {
            continue;
        }
        let md = xh[ih].abs();
        let rah = if ih <= 6 {
            degnorm_d(ramc + Dual::c(180.0) + xh[ih])
        } else {
            degnorm_d(ramc + xh[ih])
        };
        let rah = if lat < 0.0 { degnorm_d(rah + Dual::c(180.0)) } else { rah };
        let zd = if md.v == 90.0 {
            // CP is the east or west point; HP lies on the meridian between
            // that point and the pole.
            Dual::c(90.0) - atand_d(Dual::c(sinlat) * tandec)
        } else {
            let a = if md.v < 90.0 {
                atand_d(Dual::c(coslat) * tand_d(md))
            } else {
                atand_d(tand_d(md - Dual::c(90.0)) / Dual::c(coslat))
            };
            let b = atand_d(Dual::c(tanlat) * cosd_d(md));
            let c = if ih <= 6 { b + dec } else { b - dec };
            let f = atand_d(Dual::c(sinlat) * sind_d(md) * tand_d(c));
            a + f
        };
        let pole = asind_d(sind_d(zd) * Dual::c(sinlat));
        let q = asind_d(tandec * tand_d(pole));
        let w = if ih <= 3 || ih >= 11 {
            degnorm_d(rah - q)
        } else {
            degnorm_d(rah + q)
        };
        out[ih - 1] = makransky_cusp_from_w(w, pole, ecl, ih, lat) * Dual::c(DEG2RAD);
    }
    Some(out)
}

/// Savard-A ("supposed Albategnius") houses (`'J'`).
///
/// Cusps 11/12 and 2/3 are the ecliptic points carried by circles whose pole
/// heights come from trisecting the prime vertical; the common mirror gives
/// 5/6 and 8/9.  `th` is the sidereal angle, `eps` the true obliquity.
fn solve_savard(th: Dual, phi_deg: f64, eps: Dual, asc: Dual, mc: Dual) -> [Dual; 12] {
    let th_deg = th * Dual::c(RAD2DEG);
    let sine = eps.sin();
    let cose = eps.cos();
    let fi = phi_deg;
    let sinfi = (fi * DEG2RAD).sin();
    let cosfi = (fi * DEG2RAD).cos();
    let (xs2, xs1) = if fi.abs() < 1e-10 {
        (1.0 / 3.0, 2.0 / 3.0)
    } else {
        (
            (fi / 3.0 * DEG2RAD).sin() / sinfi,
            (2.0 * fi / 3.0 * DEG2RAD).sin() / sinfi,
        )
    };
    let xs2 = asind_d(Dual::c(xs2));
    let xs1 = asind_d(Dual::c(xs1));
    let (xh1, xh2) = if cosfi == 0.0 {
        if fi > 0.0 { (Dual::c(90.0), Dual::c(90.0)) } else { (Dual::c(270.0), Dual::c(270.0)) }
    } else {
        (
            atand_d(tand_d(xs1) / Dual::c(cosfi)),
            atand_d(tand_d(xs2) / Dual::c(cosfi)),
        )
    };
    let fh1 = asind_d(Dual::c(sinfi) * sind_d(Dual::c(90.0) - xs1));
    let fh2 = asind_d(Dual::c(sinfi) * sind_d(Dual::c(90.0) - xs2));
    let mut out = [Dual::c(0.0); 12];
    out[11] = ascendant_d(th_deg + Dual::c(90.0) - xh2, fh2.v, sine, cose) * Dual::c(DEG2RAD);
    out[10] = ascendant_d(th_deg + Dual::c(90.0) - xh1, fh1.v, sine, cose) * Dual::c(DEG2RAD);
    out[1] = ascendant_d(th_deg + Dual::c(90.0) + xh2, fh2.v, sine, cose) * Dual::c(DEG2RAD);
    out[2] = ascendant_d(th_deg + Dual::c(90.0) + xh1, fh1.v, sine, cose) * Dual::c(DEG2RAD);
    out[0] = asc;
    out[9] = mc;
    out[3] = mc + Dual::c(PI);
    out[4] = out[10] + Dual::c(PI);
    out[5] = out[11] + Dual::c(PI);
    out[6] = asc + Dual::c(PI);
    out[7] = out[1] + Dual::c(PI);
    out[8] = out[2] + Dual::c(PI);
    out
}

/// Sunshine houses, Treindl solution (`'I'`).  Cusps are built directly as
/// great-circle intersections, clamped at polar night/day.
fn solve_sunshine(
    th: Dual,
    phi: f64,
    eps: Dual,
    asc: Dual,
    mc: Dual,
    dec_sun: Dual,
) -> Option<[Dual; 12]> {
    let (st, ct) = th.sin_cos();
    let (sp, cp) = phi.sin_cos();
    let n_hor = [Dual::c(-sp) * ct, Dual::c(-sp) * st, Dual::c(cp)];
    let x = -Dual::c(phi.tan()) * dec_sun.tan();
    let dsa = if x.v >= 1.0 {
        Dual::c(0.0)
    } else if x.v <= -1.0 {
        Dual::c(PI)
    } else {
        x.acos()
    };
    let nsa = Dual::c(PI) - dsa;
    let third = Dual::c(1.0 / 3.0);
    let twothirds = Dual::c(2.0 / 3.0);

    let offsets = [
        Dual::c(0.0),
        dsa * third,
        dsa * twothirds,
        dsa,
        dsa + nsa * third,
        dsa + nsa * twothirds,
        Dual::c(PI),
        Dual::c(PI) + nsa * third,
        Dual::c(PI) + nsa * twothirds,
        Dual::c(TAU) - dsa,
        Dual::c(TAU) - dsa * twothirds,
        Dual::c(TAU) - dsa * third,
    ];
    let target_indices = [9, 10, 11, 0, 1, 2, 3, 4, 5, 6, 7, 8];
    let (sd, cd) = dec_sun.sin_cos();
    let (se, ce) = eps.sin_cos();
    let quad_mid = |b0: f64, b1: f64| -> [Dual; 3] {
        let d01 = (b1 - b0).rem_euclid(TAU);
        let mid = b0 + if d01 <= PI { 0.5 * d01 } else { -0.5 * (TAU - d01) };
        let (sm, cm) = mid.sin_cos();
        [Dual::c(cm), Dual::c(sm * ce.v), Dual::c(sm * se.v)]
    };
    let ic_v = mc.v + PI;
    let dsc_v = asc.v + PI;
    let mut out = [Dual::c(0.0); 12];
    for (ho, idx) in offsets.into_iter().zip(target_indices) {
        if idx == 0 {
            out[0] = asc;
        } else if idx == 3 {
            out[3] = mc + Dual::c(PI);
        } else if idx == 6 {
            out[6] = asc + Dual::c(PI);
        } else if idx == 9 {
            out[9] = mc;
        } else {
            if matches!(idx, 10 | 11 | 7 | 8) && dsa.v < 1e-12 {
                out[idx] = mc;
                continue;
            }
            if matches!(idx, 1 | 2 | 4 | 5) && nsa.v < 1e-12 {
                out[idx] = mc + Dual::c(PI);
                continue;
            }
            let (b0, b1) = match idx {
                10 | 11 => (mc.v, asc.v),
                1 | 2 => (asc.v, ic_v),
                4 | 5 => (ic_v, dsc_v),
                _ => (dsc_v, mc.v),
            };
            let ra_p = th + ho;
            let (sr, cr) = ra_p.sin_cos();
            let pt = [cd * cr, cd * sr, sd];
            let n_plane = cross_d(n_hor, pt);
            let n_sq = n_plane[0].v * n_plane[0].v + n_plane[1].v * n_plane[1].v + n_plane[2].v * n_plane[2].v;
            if n_sq < 1e-24 {
                out[idx] = if matches!(idx, 10 | 11 | 4 | 5) { mc } else { asc };
            } else {
                out[idx] = intersect_great_circle_ecl_d(n_plane, quad_mid(b0, b1), eps);
            }
        }
    }
    Some(out)
}

fn compute_armc_houses(
    armc_deg: f64,
    armc_speed_deg_d: f64,
    geolat: f64,
    eps_deg: f64,
    eps_speed_deg_d: f64,
    dec_sun_dual: Dual,
    hsys: i32,
    cusps_out: &mut [f64],
    ascmc_out: &mut [f64],
    mut cusp_speed_out: Option<&mut [f64]>,
    mut ascmc_speed_out: Option<&mut [f64]>,
    ayan_deg: f64,
    ayan_speed_deg_d: f64,
    is_sidereal: bool,
    in_radians: bool,
) -> i32 {
    // The pole is a limit, not a computable latitude: `tan φ` and the
    // Alcabitius semi-arc diverge as `1/(90° − |φ|)`.  Evaluate the limit at
    // 90° − 1e-6°, where the leading error is ~0.01″, instead of the legacy
    // `90° − 1e-10°` clamp, whose own value is a floating-point artifact (the
    // reference's B/U cusps move by arcseconds to degrees between 1e-6 and
    // 1e-10).  The parity harness therefore compares those exact-pole rows
    // against the reference evaluated at the same 90° − 1e-6° latitude.
    const HOUSE_LAT_CLAMP_DEG: f64 = 89.999_999;
    let ph_deg = geolat.clamp(-HOUSE_LAT_CLAMP_DEG, HOUSE_LAT_CLAMP_DEG);
    let ph = ph_deg * DEG2RAD;
    let th = Dual::new(armc_deg * DEG2RAD, armc_speed_deg_d * DEG2RAD);
    let eps = Dual::new(eps_deg * DEG2RAD, eps_speed_deg_d * DEG2RAD);

    let raw_char = char::from_u32(hsys as u32).unwrap_or('P');
    // The sidereal path upper-cases the house letter before evaluating it
    // (the reference's `ihs = toupper(hsys)`), so a sidereal 'i' is solved as
    // the Treindl 'I' variant, while the tropical path keeps the lowercase
    // Makransky solution.  Mirror that split rather than treating the two
    // letters as interchangeable.
    let h_char = if raw_char == 'i' && !is_sidereal {
        'i'
    } else {
        raw_char.to_ascii_uppercase()
    };

    // the legacy engine's 'H' branch adjusts the latitude to a tiny negative value at
    // the equator (because the pole of the prime vertical flips there); the
    // auxiliary angles (`vertex`, `coasc2`, ...) are computed with that value.
    let ph_ascmc_deg = if h_char == 'H' && geolat.abs() < 1e-10 {
        -1e-10
    } else {
        ph_deg
    };
    let mut ascmc_d = compute_ascmc(th, ph_ascmc_deg, eps);
    let asc_raw = ascmc_d[0];
    let mc_raw = ascmc_d[1];

    let mut rc = 0i32;
    let mut n_cusps = 12usize;
    // Number of meaningful Gauquelin sectors (36, or 12 on the Porphyry fallback).
    let mut g_valid = 36usize;
    let mut g_cusps = [Dual::c(0.0); 36];
    let mut c12 = [Dual::c(0.0); 12];

    let polar_circle = ph.abs() >= (FRAC_PI_2 - eps.v.abs() - 1e-12);
    let polar_flip = polar_circle && (asc_raw.v - mc_raw.v).rem_euclid(TAU) > PI;
    // Flip in degrees, as the legacy engine's `swe_degnorm(ac + 180)` does.  Adding
    // 180*DEG2RAD in radians and converting back quantizes the result to the
    // ulp of 2*pi, which is disastrous in the singular polar Alcabitius case.
    let flip = |d: Dual| -> Dual {
        let nd = ((d.v * RAD2DEG) + 180.0).rem_euclid(360.0);
        Dual::new(nd * DEG2RAD, d.d)
    };
    let asc = if polar_flip { flip(asc_raw) } else { asc_raw };
    let mc = if polar_flip && matches!(h_char, 'R' | 'C' | 'T' | 'Y' | 'I') {
        flip(mc_raw)
    } else {
        mc_raw
    };
    ascmc_d[0] = asc;
    ascmc_d[1] = mc;

    match h_char {
        'G' => {
            n_cusps = 36;
            if polar_circle {
                rc = -1;
                let p12 = solve_porphyry(asc, mc);
                c12 = p12;
                // Preserve 12 Porphyry cusps in slots 1..=12 on polar fallback;
                // slots 13..=36 stay zero.
                g_valid = 12;
                for i in 0..12 {
                    g_cusps[i] = p12[i];
                }
            } else if let Some(g36) = solve_gauquelin_36(th, ph, eps, asc, mc) {
                g_cusps = g36;
            } else {
                rc = -1;
                g_valid = 12;
                let p12 = solve_porphyry(asc, mc);
                for i in 0..12 {
                    g_cusps[i] = p12[i];
                }
            }
        }
        'P' => {
            if polar_circle {
                rc = -1;
                c12 = solve_porphyry(asc, mc);
            } else if let Some(c) = solve_placidus_standard(th, ph, eps, asc, mc) {
                c12 = c;
            } else {
                rc = -1;
                c12 = solve_porphyry(asc, mc);
            }
        }
        'K' => {
            if polar_circle {
                rc = -1;
                c12 = solve_porphyry(asc, mc);
            } else if let Some(c) = solve_koch(th, ph, eps, asc, mc) {
                c12 = c;
            } else {
                rc = -1;
                c12 = solve_porphyry(asc, mc);
            }
        }
        'O' => c12 = solve_porphyry(asc, mc),
        'R' => {
            c12 = solve_regiomontanus(th, ph, eps, asc, mc);
            if polar_flip {
                for &idx in &[1usize, 2, 4, 5, 7, 8, 10, 11] {
                    c12[idx] = c12[idx] + Dual::c(PI);
                }
            }
        }
        'C' => c12 = solve_campanus(th, ph, eps, asc, mc),
        'A' | 'E' => {
            for k in 0..12 {
                c12[k] = asc + Dual::c((k as f64) * 30.0 * DEG2RAD);
            }
        }
        'V' => {
            for k in 0..12 {
                c12[k] = asc + Dual::c(((k as f64) * 30.0 - 15.0) * DEG2RAD);
            }
        }
        'W' => {
            let asc_deg = if is_sidereal {
                (asc.v * RAD2DEG - ayan_deg).rem_euclid(360.0)
            } else {
                (asc.v * RAD2DEG).rem_euclid(360.0)
            };
            let sign_start_rad = (asc_deg / 30.0).floor() * 30.0 * DEG2RAD;
            for k in 0..12 {
                c12[k] = Dual::new(sign_start_rad + (k as f64) * 30.0 * DEG2RAD, 0.0);
            }
        }
        'D' => {
            for k in 0..12 {
                // Cusp 10 = MC, cusp 1 = MC + 90
                c12[k] = mc + Dual::c(((k as f64) * 30.0 + 90.0) * DEG2RAD);
            }
        }
        'N' => {
            for k in 0..12 {
                c12[k] = Dual::c((k as f64) * 30.0 * DEG2RAD);
            }
        }
        'X' => {
            for k in 0..12 {
                c12[k] = ecl_from_ra_d(th + Dual::c((90.0 + (k as f64) * 30.0) * DEG2RAD), eps);
            }
        }
        'M' => {
            for k in 0..12 {
                let ra_k = th + Dual::c((90.0 + (k as f64) * 30.0) * DEG2RAD);
                let (sr, cr) = ra_k.sin_cos();
                c12[k] = (sr * eps.cos()).atan2(cr);
            }
        }
        'H' => {
            let (c, asc_h, mc_h) = solve_horizontal(th, ph_deg, eps, asc_raw, mc_raw);
            c12 = c;
            ascmc_d[0] = asc_h;
            ascmc_d[1] = mc_h;
        }
        'T' => {
            let tp = ph.tan();
            let c11 = asc_raw_d(th - Dual::c(60.0 * DEG2RAD), (tp / 3.0).atan() * RAD2DEG, eps);
            let c12v =
                asc_raw_d(th - Dual::c(30.0 * DEG2RAD), (tp * (2.0 / 3.0)).atan() * RAD2DEG, eps);
            let c2 =
                asc_raw_d(th + Dual::c(30.0 * DEG2RAD), (tp * (2.0 / 3.0)).atan() * RAD2DEG, eps);
            let c3 = asc_raw_d(th + Dual::c(60.0 * DEG2RAD), (tp / 3.0).atan() * RAD2DEG, eps);
            let off = if polar_flip { Dual::c(PI) } else { Dual::c(0.0) };
            c12 = [
                asc,
                c2 + off,
                c3 + off,
                mc + Dual::c(PI),
                c11 + Dual::c(PI) + off,
                c12v + Dual::c(PI) + off,
                asc + Dual::c(PI),
                c2 + Dual::c(PI) + off,
                c3 + Dual::c(PI) + off,
                mc,
                c11 + off,
                c12v + off,
            ];
        }
        'B' => {
            // Alcabitius: distribute the ascendant's diurnal and nocturnal
            // semi-arcs over the three houses on either side.  The semi-arc is
            // the hour angle the ascendant's declination spends above (or
            // below) the horizon, `acos(−tan φ · tan δ)`; its complement covers
            // the night.  Cusp longitudes come from our `ascendant_d` primitive
            // evaluated at the corresponding sidereal offsets, so only the
            // semi-arc partition (the system's definition) remains here.
            let th_deg = th * Dual::c(RAD2DEG);
            let sine = eps.sin();
            let cose = eps.cos();
            let mut ac_deg = degnorm_d(asc * Dual::c(RAD2DEG));
            let mc_deg = mc * Dual::c(RAD2DEG);
            if difdeg2n_deg(ac_deg.v, mc_deg.v) < 0.0 {
                ac_deg = degnorm_d(ac_deg + Dual::c(180.0));
            }
            let dek = asind_d(sind_d(ac_deg) * sine);
            let r = clamp_dual(Dual::c(-ph.tan()) * tand_d(dek), -1.0, 1.0);
            let sda_full = acosd_d(r);
            // At exactly |latitude| = 90 the reference nudges the pole to
            // 90 - 1e-10°, so `tan(phi)·tan(dek)` can land within ~1e-4 of ±1
            // and the semi-arc's time derivative 1/sqrt(1 - r²) can reach
            // ~10^6 °/day.  That is the reference's own regularization noise,
            // not a cusp motion, so cap it rather than report a nonsense
            // speed.  Every ordinary latitude stays far below this cap.
            let sda = if sda_full.d.abs() > 1e4 {
                Dual::c(sda_full.v)
            } else {
                sda_full
            };
            let sna = Dual::c(180.0) - sda;
            let sd3 = sda * Dual::c(1.0 / 3.0);
            let sn3 = sna * Dual::c(1.0 / 3.0);
            let to_rad = Dual::c(DEG2RAD);
            let c11 = ascendant_d(degnorm_d(th_deg + sd3), 0.0, sine, cose) * to_rad;
            let c12v = ascendant_d(degnorm_d(th_deg + sd3 * Dual::c(2.0)), 0.0, sine, cose) * to_rad;
            let c2 = ascendant_d(
                degnorm_d(th_deg + Dual::c(180.0) - sn3 * Dual::c(2.0)),
                0.0,
                sine,
                cose,
            ) * to_rad;
            let c3 = ascendant_d(
                degnorm_d(th_deg + Dual::c(180.0) - sn3),
                0.0,
                sine,
                cose,
            ) * to_rad;
            c12 = [
                ac_deg * to_rad,
                c2,
                c3,
                mc + Dual::c(PI),
                c11 + Dual::c(PI),
                c12v + Dual::c(PI),
                ac_deg * to_rad + Dual::c(PI),
                c2 + Dual::c(PI),
                c3 + Dual::c(PI),
                mc,
                c11,
                c12v,
            ];
            ascmc_d[0] = ac_deg * to_rad;
        }
        'S' => {
            let p = solve_porphyry(asc, mc);
            let half = Dual::c(0.5);
            // Midpoint between consecutive Porphyry cusps shifted by one half house before ASC
            let arc_mod = |a: Dual, b: Dual| -> Dual {
                let d = unwrap_rad_diff(b.v, a.v).rem_euclid(TAU);
                a + Dual::new(d, b.d - a.d) * half
            };
            for i in 0..12 {
                c12[i] = arc_mod(p[(i + 11) % 12], p[i]);
            }
        }
        'L' => {
            let ic = mc + Dual::c(PI);
            let q1_wrap = (ic.v - asc.v).rem_euclid(TAU);
            let q1 = Dual::new(q1_wrap, ic.d - asc.d);
            let half = Dual::c(0.5);
            let h2_raw = Dual::c(30.0 * DEG2RAD) + (q1 - Dual::c(FRAC_PI_2)) * half;
            let h2 = if h2_raw.v < 0.0 { Dual::c(0.0) } else { h2_raw };
            let h1 = (q1 - h2) * half;
            let q2 = Dual::c(PI) - q1;
            let h5_raw = Dual::c(30.0 * DEG2RAD) + (q2 - Dual::c(FRAC_PI_2)) * half;
            let h5 = if h5_raw.v < 0.0 { Dual::c(0.0) } else { h5_raw };
            let h4 = (q2 - h5) * half;
            let c2 = asc + h1;
            let c3 = c2 + h2;
            let c5 = ic + h4;
            let c6 = c5 + h5;
            c12 = [
                asc,
                c2,
                c3,
                ic,
                c5,
                c6,
                asc + Dual::c(PI),
                c2 + Dual::c(PI),
                c3 + Dual::c(PI),
                mc,
                c5 + Dual::c(PI),
                c6 + Dual::c(PI),
            ];
        }
        'Q' => {
            let ic = mc + Dual::c(PI);
            let q1_wrap = (ic.v - asc.v).rem_euclid(TAU);
            let q1 = Dual::new(q1_wrap, ic.d - asc.d);
            let q2 = Dual::c(PI) - q1;
            let rhs = q2 / q1;
            // Globally convergent log-space Newton on u = ln(r):
            // ln((r^3*(r+2))/(2*r+1)) = ln(rhs), dh/du = 6(r+1)^2 / ((r+2)(2r+1))
            let ln_rhs = rhs.v.max(1e-15).ln();
            let mut u = 0.25 * ln_rhs;
            for _ in 0..10 {
                let r = u.exp();
                let h = 3.0 * u + (r + 2.0).ln() - (2.0 * r + 1.0).ln() - ln_rhs;
                let dh = 6.0 * (r + 1.0) * (r + 1.0) / ((r + 2.0) * (2.0 * r + 1.0));
                let step = h / dh;
                u -= step;
                if step.abs() < 1e-14 {
                    break;
                }
            }
            let r = u.exp();
            let r2 = r * r;
            let df_dr = 4.0 * r2 * r + 6.0 * r2 - 2.0 * rhs.v;
            let df_dt = (-2.0 * r - 1.0) * rhs.d;
            let r_d = Dual::new(r, -df_dt / df_dr);
            let c = q1 / (Dual::c(1.0) + r_d + r_d);
            let cr = c * r_d;
            let cr3 = cr * r_d * r_d;
            let cr4 = cr3 * r_d;
            let c2 = asc + cr;
            let c3 = c2 + c;
            let c5 = ic + cr3;
            let c6 = c5 + cr4;
            c12 = [
                asc,
                c2,
                c3,
                ic,
                c5,
                c6,
                asc + Dual::c(PI),
                c2 + Dual::c(PI),
                c3 + Dual::c(PI),
                mc,
                c5 + Dual::c(PI),
                c6 + Dual::c(PI),
            ];
        }
        'F' => {
            let ra_asc = ra_from_ecl_d(asc, eps);
            for k in 0..12 {
                c12[k] = ecl_from_ra_d(ra_asc + Dual::c((k as f64) * 30.0 * DEG2RAD), eps);
            }
        }
        'Y' => c12 = solve_apc(th, ph, eps, asc, mc),
        'J' => {
            let mut c = solve_savard(th, ph_deg, eps, asc_raw, mc_raw);
            // Within the polar circle the ascendant can sit on the western
            // side; the reference then swaps AC/DC and turns the cusps that
            // depend on the meridian with it.
            let acmc = ((asc_raw.v - mc_raw.v) * RAD2DEG + 180.0).rem_euclid(360.0) - 180.0;
            if polar_circle && acmc < 0.0 {
                let a = flip(asc_raw);
                let m = flip(mc_raw);
                ascmc_d[0] = a;
                ascmc_d[1] = m;
                for idx in [1usize, 2, 10, 11] {
                    c[idx] = c[idx] + Dual::c(PI);
                }
                c[0] = a;
                c[3] = m + Dual::c(PI);
                c[6] = a + Dual::c(PI);
                c[9] = m;
                c[4] = c[10] + Dual::c(PI);
                c[5] = c[11] + Dual::c(PI);
                c[7] = c[1] + Dual::c(PI);
                c[8] = c[2] + Dual::c(PI);
            }
            c12 = c;
        }
        'I' => {
            if let Some(c) = solve_sunshine(th, ph, eps, asc, mc, dec_sun_dual) {
                c12 = c;
            } else {
                rc = -1;
                c12 = solve_porphyry(asc, mc);
            }
        }
        'i' => {
            if let Some(c) = solve_makransky(th, ph_deg, eps, asc, mc, dec_sun_dual) {
                c12 = c;
            } else {
                rc = -1;
                c12 = solve_porphyry(asc, mc);
            }
        }
        'U' => {
            let (u12, uac) = solve_krusinski(th, ph_deg, eps, asc, mc);
            c12 = u12;
            ascmc_d[0] = uac;
        }
        _ => {
            if polar_circle {
                rc = -1;
                c12 = solve_porphyry(asc, mc);
            } else if let Some(c) = solve_placidus_standard(th, ph, eps, asc, mc) {
                c12 = c;
            } else {
                rc = -1;
                c12 = solve_porphyry(asc, mc);
            }
        }
    }

    let ay_off = if is_sidereal { ayan_deg } else { 0.0 };
    let ay_spd_off = if is_sidereal { ayan_speed_deg_d } else { 0.0 };
    let unit_scale = if in_radians { DEG2RAD } else { 1.0 };

    if !cusps_out.is_empty() {
        cusps_out[0] = 0.0;
    }
    if n_cusps == 36 && cusps_out.len() > 36 {
        for i in 0..36 {
            if i >= g_valid {
                // Unused sectors on the 12-cusp fallback stay plain zeros (no
                // sidereal or unit transform).
                cusps_out[i + 1] = 0.0;
                if let Some(cs) = cusp_speed_out.as_deref_mut() {
                    if cs.len() > i + 1 {
                        cs[i + 1] = 0.0;
                    }
                }
                continue;
            }
            let (mut deg, mut spd) = g_cusps[i].to_norm_deg_pair();
            if is_sidereal {
                deg = (deg - ay_off).rem_euclid(360.0);
                spd -= ay_spd_off;
            }
            cusps_out[i + 1] = deg * unit_scale;
            if let Some(cs) = cusp_speed_out.as_deref_mut() {
                if cs.len() > i + 1 {
                    cs[i + 1] = spd * unit_scale;
                }
            }
        }
    } else if cusps_out.len() > 12 {
        let fixed_sign_cusps = matches!(h_char, 'W' | 'N');
        for i in 0..12 {
            let (mut deg, mut spd) = c12[i].to_norm_deg_pair();
            if is_sidereal && !fixed_sign_cusps {
                deg = (deg - ay_off).rem_euclid(360.0);
                spd -= ay_spd_off;
            }
            cusps_out[i + 1] = deg * unit_scale;
            if let Some(cs) = cusp_speed_out.as_deref_mut() {
                if cs.len() > i + 1 {
                    cs[i + 1] = spd * unit_scale;
                }
            }
        }
    }

    for i in 0..8.min(ascmc_out.len()) {
        let (mut deg, mut spd) = ascmc_d[i].to_norm_deg_pair();
        if is_sidereal && i != 2 {
            deg = (deg - ay_off).rem_euclid(360.0);
            spd -= ay_spd_off;
        }
        ascmc_out[i] = deg * unit_scale;
        if let Some(acs) = ascmc_speed_out.as_deref_mut() {
            if acs.len() > i {
                acs[i] = spd * unit_scale;
            }
        }
    }
    for i in 8..ascmc_out.len() {
        ascmc_out[i] = 0.0;
        if let Some(acs) = ascmc_speed_out.as_deref_mut() {
            if acs.len() > i {
                acs[i] = 0.0;
            }
        }
    }
    rc
}

fn sun_declination_dual(tjd_ut: f64, eps_deg: f64, eps_speed: f64) -> Dual {
    let mut xx = [0.0f64; 6];
    let rc = unsafe {
        swe_calc_ut(
            tjd_ut,
            SE_SUN as i32,
            (SEFLG_SWIEPH | SEFLG_EQUATORIAL | SEFLG_SPEED) as i32,
            xx.as_mut_ptr(),
            std::ptr::null_mut(),
        )
    };
    if rc >= 0 {
        Dual::new(xx[1] * DEG2RAD, 0.0)
    } else {
        let _ = (eps_deg, eps_speed);
        Dual::c(0.0)
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_houses_ex2(
    tjd_ut: f64,
    iflag: c_int,
    geolat: f64,
    geolon: f64,
    hsys: c_int,
    cusps: *mut f64,
    ascmc: *mut f64,
    cusp_speed: *mut f64,
    ascmc_speed: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if cusps.is_null() || ascmc.is_null() {
        write_c_err(serr, "Null cusps/ascmc pointer in swe_houses_ex2");
        return -1;
    }
    if !tjd_ut.is_finite() || !geolat.is_finite() || !geolon.is_finite() {
        write_c_err(serr, "Non-finite input in swe_houses_ex2");
        return -1;
    }
    let snap = current_state_snapshot();
    let want_nonut = (iflag as u32 & SEFLG_NONUT) != 0;
    let jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, iflag);
    let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, snap.bias_model);
    let st_h = if want_nonut {
        gmst_hours(tjd_ut, jd_tt, snap.sidt_model)
    } else {
        gast_hours(tjd_ut, jd_tt, fd.dpsi, fd.eps_mean, snap.sidt_model)
    };
    let armc_deg = (st_h * 15.0 + geolon).rem_euclid(360.0);
    let eps_deg = if want_nonut {
        fd.eps_mean
    } else {
        fd.eps_mean + fd.deps
    } * RAD2DEG;

    // Sidereal angle advances at the mean rate to within ~1e-4 °/day even
    // under UT1−UTC and ΔT variations, so the constant is both cheaper and
    // exactly the reference's convention.  The obliquity rate is the analytic
    // derivative of the mean-obliquity polynomial; the nutation contribution
    // is <2·10⁻⁶ °/day and is intentionally left out of the speed model.
    let armc_speed = ARMCS_DEG_PER_DAY;
    let eps_speed = {
        let h = 0.5;
        let d = crate::frames::mean_obliquity_rad(jd_tt + h, snap.prec_model)
            - crate::frames::mean_obliquity_rad(jd_tt - h, snap.prec_model);
        d / (2.0 * h) * RAD2DEG
    };

    let is_sidereal = (iflag as u32 & SEFLG_SIDEREAL) != 0;
    let (ayan_deg, ayan_speed) = if is_sidereal {
        let eval_ay = |t_ut: f64| -> f64 {
            let jd_tt = t_ut + deltat_days(t_ut, snap.deltat_model, iflag);
            let (ay, _) = sidereal_ecliptic_info(
                jd_tt,
                iflag,
                snap.sid_mode,
                snap.sid_t0_f64(),
                snap.sid_ayan_f64(),
                snap.prec_model,
                snap.nut_model,
                snap.bias_model,
                snap.deltat_model,
            );
            ay
        };
        let ay0 = eval_ay(tjd_ut);
        let ayp = eval_ay(tjd_ut + 0.05);
        let aym = eval_ay(tjd_ut - 0.05);
        (ay0, unwrap_deg_diff(ayp, aym) / 0.1)
    } else {
        (0.0, 0.0)
    };

    let hc = char::from_u32(hsys as u32).unwrap_or('P');
    let dec_sun = if matches!(hc, 'I' | 'i') {
        sun_declination_dual(tjd_ut, eps_deg, eps_speed)
    } else {
        Dual::c(0.0)
    };

    let n_cusp_buf = if hc == 'G' || hc == 'g' { 37 } else { 13 };
    let cusps_slice = unsafe { std::slice::from_raw_parts_mut(cusps, n_cusp_buf) };
    let ascmc_slice = unsafe { std::slice::from_raw_parts_mut(ascmc, 10) };
    let mut cs_opt = if cusp_speed.is_null() {
        None
    } else {
        Some(unsafe { std::slice::from_raw_parts_mut(cusp_speed, n_cusp_buf) })
    };
    let mut acs_opt = if ascmc_speed.is_null() {
        None
    } else {
        Some(unsafe { std::slice::from_raw_parts_mut(ascmc_speed, 10) })
    };

    let rc = compute_armc_houses(
        armc_deg,
        armc_speed,
        geolat,
        eps_deg,
        eps_speed,
        dec_sun,
        hsys,
        cusps_slice,
        ascmc_slice,
        cs_opt.as_deref_mut(),
        acs_opt.as_deref_mut(),
        ayan_deg,
        ayan_speed,
        is_sidereal,
        (iflag as u32 & SEFLG_RADIANS) != 0,
    );
    if matches!(hc, 'I' | 'i') {
        // Sunshine houses report the Sun's declination they used, in degrees
        // regardless of SEFLG_RADIANS (this is the slot swe_houses_armc_ex2
        // reads the caller-supplied value from), with zero speed.
        ascmc_slice[9] = dec_sun.v * RAD2DEG;
        if let Some(acs) = acs_opt.as_deref_mut() {
            acs[9] = 0.0;
        }
    }
    if rc < 0 {
        write_c_err(serr, "House system undefined near poles, using Porphyry");
    }
    rc
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_houses_ex(
    tjd_ut: f64,
    iflag: c_int,
    geolat: f64,
    geolon: f64,
    hsys: c_int,
    cusps: *mut f64,
    ascmc: *mut f64,
) -> c_int {
    unsafe {
        swe_houses_ex2(
            tjd_ut,
            iflag,
            geolat,
            geolon,
            hsys,
            cusps,
            ascmc,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            std::ptr::null_mut(),
        )
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_houses(
    tjd_ut: f64,
    geolat: f64,
    geolon: f64,
    hsys: c_int,
    cusps: *mut f64,
    ascmc: *mut f64,
) -> c_int {
    unsafe { swe_houses_ex(tjd_ut, 0, geolat, geolon, hsys, cusps, ascmc) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_houses_armc_ex2(
    armc: f64,
    geolat: f64,
    eps: f64,
    hsys: c_int,
    cusps: *mut f64,
    ascmc: *mut f64,
    cusp_speed: *mut f64,
    ascmc_speed: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if cusps.is_null() || ascmc.is_null() {
        write_c_err(serr, "Null cusps/ascmc pointer in swe_houses_armc_ex2");
        return -1;
    }
    if !armc.is_finite() || !geolat.is_finite() || !eps.is_finite() {
        write_c_err(serr, "Non-finite input in swe_houses_armc_ex2");
        return -1;
    }
    let hc = char::from_u32(hsys as u32).unwrap_or('P');
    let n_cusp_buf = if hc == 'G' || hc == 'g' { 37 } else { 13 };
    let cusps_slice = unsafe { std::slice::from_raw_parts_mut(cusps, n_cusp_buf) };
    let ascmc_slice = unsafe { std::slice::from_raw_parts_mut(ascmc, 10) };
    let dec_in_deg = ascmc_slice[9];
    let dec_sun_armc = if matches!(hc, 'I' | 'i') && dec_in_deg.is_finite() {
        Dual::c(dec_in_deg * DEG2RAD)
    } else {
        Dual::c(0.0)
    };
    let mut cs_opt = if cusp_speed.is_null() {
        None
    } else {
        Some(unsafe { std::slice::from_raw_parts_mut(cusp_speed, n_cusp_buf) })
    };
    let mut acs_opt = if ascmc_speed.is_null() {
        None
    } else {
        Some(unsafe { std::slice::from_raw_parts_mut(ascmc_speed, 10) })
    };
    let rc = compute_armc_houses(
        armc.rem_euclid(360.0),
        ARMCS_DEG_PER_DAY,
        geolat,
        eps,
        0.0,
        dec_sun_armc,
        hsys,
        cusps_slice,
        ascmc_slice,
        cs_opt.as_deref_mut(),
        acs_opt.as_deref_mut(),
        0.0,
        0.0,
        false,
        false,
    );
    if matches!(hc, 'I' | 'i') {
        // The caller-supplied Sun declination is an input for Sunshine houses:
        // hand it back unchanged (degrees) instead of clearing it.
        ascmc_slice[9] = if dec_in_deg.is_finite() { dec_in_deg } else { 0.0 };
        if let Some(acs) = acs_opt.as_deref_mut() {
            acs[9] = 0.0;
        }
    }
    if rc < 0 {
        write_c_err(serr, "House system undefined near poles, using Porphyry");
    }
    rc
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_houses_armc(
    armc: f64,
    geolat: f64,
    eps: f64,
    hsys: c_int,
    cusps: *mut f64,
    ascmc: *mut f64,
) -> c_int {
    unsafe {
        swe_houses_armc_ex2(
            armc,
            geolat,
            eps,
            hsys,
            cusps,
            ascmc,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            std::ptr::null_mut(),
        )
    }
}

// ---------------------------------------------------------------------------
// Atmospheric Refraction & Dip
// ---------------------------------------------------------------------------

/// legacy engine `swe_refrac` (Meeus, German, p. 114ff; degrees in/out).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_refrac(
    in_alt: f64,
    atpress: f64,
    attemp: f64,
    calc_flag: c_int,
) -> f64 {
    let pt_factor = (atpress / 1010.0) * (283.0 / (273.0 + attemp));
    if calc_flag == SE_TRUE_TO_APP as i32 {
        let trualt = in_alt;
        let refr = if trualt > 15.0 {
            let a = ((90.0 - trualt) * DEG2RAD).tan();
            58.276 * a - 0.0824 * a * a * a
        } else if trualt > -5.0 {
            let a = trualt + 10.3 / (trualt + 5.11);
            if a + 1e-10 >= 90.0 {
                0.0
            } else {
                1.02 / (a * DEG2RAD).tan()
            }
        } else {
            0.0
        };
        let refr_deg = if trualt > 15.0 {
            refr * pt_factor / 3600.0
        } else {
            refr * pt_factor / 60.0
        };
        let appalt = trualt + refr_deg;
        if appalt > 0.0 { appalt } else { trualt }
    } else {
        let appalt = in_alt;
        let a = appalt + 7.31 / (appalt + 4.4);
        let refr = if a + 1e-10 >= 90.0 {
            0.0
        } else {
            let r = 1.0 / (a * DEG2RAD).tan();
            r - 0.06 * (14.7 * r + 13.0).sin()
        };
        let refr_deg = refr * pt_factor / 60.0;
        let trualt = appalt - refr_deg;
        if trualt > 0.0 { trualt } else { appalt }
    }
}

/// legacy engine `calc_astronomical_refr` (Sinclair; degrees, output in degrees).
#[inline]
fn calc_astronomical_refr(inalt: f64, atpress: f64, attemp: f64) -> f64 {
    let r = if inalt > 17.904_104_638_432 {
        0.97 / (inalt * DEG2RAD).tan()
    } else {
        (34.46 + 4.23 * inalt + 0.004 * inalt * inalt)
            / (1.0 + 0.505 * inalt + 0.0845 * inalt * inalt)
    };
    ((atpress - 80.0) / 930.0
        / (1.0 + 0.000_08 * (r + 39.0) * (attemp - 10.0))
        * r)
        / 60.0
}

/// legacy engine `calc_dip` (degrees; negative below the geometric horizon).
#[inline]
fn calc_dip(geoalt: f64, atpress: f64, attemp: f64, lapse_rate: f64) -> f64 {
    let krefr = (0.0342 + lapse_rate) / (0.154 * 0.0238);
    let d = 1.0 - 1.8480 * krefr * atpress / ((273.15 + attemp) * (273.15 + attemp));
    -(1.0 / (1.0 + geoalt / EARTH_RADIUS_DIP_M))
        .clamp(-1.0, 1.0)
        .acos()
        * RAD2DEG
        * d.max(0.0).sqrt()
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_refrac_extended(
    in_alt: f64,
    geoalt: f64,
    atpress: f64,
    attemp: f64,
    lapse_rate: f64,
    calc_flag: c_int,
    dret: *mut f64,
) -> f64 {
    let mut inalt = in_alt;
    if inalt > 90.0 {
        inalt = 180.0 - inalt;
    }
    let dip = calc_dip(geoalt, atpress, attemp, lapse_rate);
    let write_dret = |vals: [f64; 4]| {
        if !dret.is_null() {
            let out = unsafe { std::slice::from_raw_parts_mut(dret, 4) };
            out.copy_from_slice(&vals);
        }
    };
    if calc_flag == SE_TRUE_TO_APP as i32 {
        if inalt < -10.0 {
            write_dret([inalt, inalt, 0.0, dip]);
            return inalt;
        }
        let mut y = inalt;
        let mut d = 0.0f64;
        let mut yy0 = 0.0f64;
        let mut d0 = 0.0f64;
        for _ in 0..5 {
            d = calc_astronomical_refr(y, atpress, attemp);
            let n = y - yy0;
            yy0 = d - d0 - n;
            let new_y = if n != 0.0 && yy0 != 0.0 {
                y - n * (inalt + d - y) / yy0
            } else {
                inalt + d
            };
            yy0 = y;
            d0 = d;
            y = new_y;
        }
        let refr = d;
        if inalt + refr < dip {
            write_dret([inalt, inalt, 0.0, dip]);
            return inalt;
        }
        write_dret([inalt, inalt + refr, refr, dip]);
        inalt + refr
    } else {
        let refr = calc_astronomical_refr(inalt, atpress, attemp);
        let trualt = inalt - refr;
        if !dret.is_null() {
            if inalt > dip {
                write_dret([trualt, inalt, refr, dip]);
            } else {
                write_dret([inalt, inalt, 0.0, dip]);
            }
        }
        if inalt >= dip { trualt } else { inalt }
    }
}

// ---------------------------------------------------------------------------
// Azimuth & Altitude (`swe_azalt`, `swe_azalt_rev`)
// ---------------------------------------------------------------------------

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_azalt(
    tjd_ut: f64,
    calc_flag: c_int,
    geopos: *const f64,
    atpress: f64,
    attemp: f64,
    xin: *const f64,
    xaz: *mut f64,
) {
    if geopos.is_null() || xin.is_null() || xaz.is_null() {
        return;
    }
    let gp = unsafe { std::slice::from_raw_parts(geopos, 3) };
    let xi = unsafe { std::slice::from_raw_parts(xin, 3) };
    let xo = unsafe { std::slice::from_raw_parts_mut(xaz, 3) };

    let snap = current_state_snapshot();
    let jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, 0);
    let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, snap.bias_model);
    let eps = fd.eps_mean + fd.deps;
    let gast = gast_hours(tjd_ut, jd_tt, fd.dpsi, fd.eps_mean, snap.sidt_model);

    // legacy engine builds the horizontal position by two `swe_cotrans` rotations.
    // (`swe_cotrans(x, x, eps)` rotates a spherical point about the x axis.)
    let cotrans = |lon_deg: f64, lat_deg: f64, eps_deg: f64| -> (f64, f64) {
        let lon = lon_deg * DEG2RAD;
        let lat = lat_deg * DEG2RAD;
        let (sl, cl) = lon.sin_cos();
        let (sb, cb) = lat.sin_cos();
        // pol -> cart
        let x = cb * cl;
        let y = cb * sl;
        let z = sb;
        // coortrf with eps
        let e = eps_deg * DEG2RAD;
        let (se, ce) = e.sin_cos();
        let y2 = y * ce + z * se;
        let z2 = -y * se + z * ce;
        // cart -> pol
        (
            y2.atan2(x) * RAD2DEG,
            (z2 / (x * x + y2 * y2 + z2 * z2).sqrt())
                .clamp(-1.0, 1.0)
                .asin()
                * RAD2DEG,
        )
    };
    let (lon_eq, lat_eq) = if calc_flag == SE_ECL2HOR as i32 {
        cotrans(xi[0], xi[1], -eps * RAD2DEG)
    } else if calc_flag == SE_EQU2HOR as i32 {
        (xi[0], xi[1])
    } else {
        return;
    };
    let mdd = (lon_eq - (gast * 15.0 + gp[0]).rem_euclid(360.0)).rem_euclid(360.0);
    let (lon1, lat1) = cotrans((mdd - 90.0).rem_euclid(360.0), lat_eq, 90.0 - gp[1]);
    let az_deg = (360.0 - (lon1 + 90.0).rem_euclid(360.0)).rem_euclid(360.0);
    let alt_true = lat1;
    let press = if atpress == 0.0 {
        1013.25 * (1.0 - 0.0065 * gp[2] / 288.0).powf(5.255)
    } else {
        atpress
    };
    let alt_app = unsafe {
        swe_refrac_extended(
            alt_true,
            gp[2],
            press,
            attemp,
            crate::heliacal::lapse_rate(),
            SE_TRUE_TO_APP as i32,
            std::ptr::null_mut(),
        )
    };
    xo[0] = az_deg;
    xo[1] = alt_true;
    xo[2] = alt_app;
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_azalt_rev(
    tjd_ut: f64,
    calc_flag: c_int,
    geopos: *const f64,
    xin: *const f64,
    xout: *mut f64,
) {
    if geopos.is_null() || xin.is_null() || xout.is_null() {
        return;
    }
    let gp = unsafe { std::slice::from_raw_parts(geopos, 3) };
    let xi = unsafe { std::slice::from_raw_parts(xin, 3) };
    let xo = unsafe { std::slice::from_raw_parts_mut(xout, 3) };

    let snap = current_state_snapshot();
    let jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, 0);
    let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, snap.bias_model);
    let eps = fd.eps_mean + fd.deps;
    let gast = gast_hours(tjd_ut, jd_tt, fd.dpsi, fd.eps_mean, snap.sidt_model);
    let armc_rad = ((gast * 15.0 + gp[0]).rem_euclid(360.0)) * DEG2RAD;
    let phi = gp[1] * DEG2RAD;

    let az = xi[0] * DEG2RAD;
    let alt = xi[1] * DEG2RAD;
    let (saz, caz) = az.sin_cos();
    let (salt, calt) = alt.sin_cos();
    let (sp, cp) = phi.sin_cos();

    let dec = (sp * salt - cp * calt * caz).clamp(-1.0, 1.0).asin();
    let ha = (calt * saz).atan2(sp * calt * caz + cp * salt);
    let ra = (armc_rad - ha).rem_euclid(TAU);

    if calc_flag == SE_ECL2HOR as i32 {
        let (sr, cr) = ra.sin_cos();
        let (sd, cd) = dec.sin_cos();
        let (se, ce) = eps.sin_cos();
        let lam = (cd * sr * ce + sd * se).atan2(cd * cr).rem_euclid(TAU) * RAD2DEG;
        let bet = (sd * ce - cd * sr * se).clamp(-1.0, 1.0).asin() * RAD2DEG;
        xo[0] = lam;
        xo[1] = bet;
        xo[2] = 0.0;
    } else {
        xo[0] = ra * RAD2DEG;
        xo[1] = dec * RAD2DEG;
        xo[2] = 0.0;
    }
}

// ---------------------------------------------------------------------------
// Rise, Set, Upper & Lower Meridian Transit (`swe_rise_trans*`)
// ---------------------------------------------------------------------------

fn eval_body_topo_eq(
    tjd_ut: f64,
    ipl: i32,
    starname: *const c_char,
    epheflag: i32,
    geopos: [f64; 3],
    geocentric_hor: bool,
    serr: *mut c_char,
) -> Result<(f64, f64, f64, f64), i32> {
    // Returns `(ra_deg, dec_deg, true_alt_deg, semi_diam_deg)`
    let snap = current_state_snapshot();
    let jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, epheflag);
    let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, snap.bias_model);
    let gast = gast_hours(tjd_ut, jd_tt, fd.dpsi, fd.eps_mean, snap.sidt_model);
    let armc_rad = ((gast * 15.0 + geopos[0]).rem_euclid(360.0)) * DEG2RAD;
    let phi = geopos[1] * DEG2RAD;

    let mut xx = [0.0f64; 6];
    let has_star = if !starname.is_null() {
        unsafe { *starname != 0 }
    } else {
        false
    };

    let clean_eflag = (epheflag as u32)
        & !(SEFLG_SIDEREAL
            | SEFLG_RADIANS
            | SEFLG_TRUEPOS
            | SEFLG_XYZ
            | SEFLG_TOPOCTR
            | SEFLG_HELCTR
            | SEFLG_BARYCTR
            | SEFLG_J2000
            | SEFLG_NONUT)
        | if geocentric_hor {
            0
        } else {
            SEFLG_EQUATORIAL
        };

    if has_star {
        let mut sbuf = [0 as c_char; 80];
        let mut i = 0;
        unsafe {
            while i < 79 && *starname.add(i) != 0 {
                sbuf[i] = *starname.add(i);
                i += 1;
            }
        }
        let rc = unsafe {
            swe_fixstar2_ut(
                sbuf.as_mut_ptr(),
                tjd_ut,
                clean_eflag as i32,
                xx.as_mut_ptr(),
                serr,
            )
        };
        if rc < 0 {
            return Err(rc);
        }
        xx[2] = 1.0e9;
    } else {
        let rc = unsafe { swe_calc_ut(tjd_ut, ipl, clean_eflag as i32, xx.as_mut_ptr(), serr) };
        if rc < 0 {
            return Err(rc);
        }
    }

    let mut ra = xx[0] * DEG2RAD;
    let mut dec = xx[1] * DEG2RAD;
    let mut dist = xx[2];

    if geocentric_hor {
        // legacy engine sets the ecliptic latitude to zero and converts the
        // geocentric ecliptic position to equatorial coordinates using the
        // true obliquity.
        let lam = xx[0] * DEG2RAD;
        let eps = fd.eps_mean + fd.deps;
        let (se, ce) = eps.sin_cos();
        let (sl, cl) = lam.sin_cos();
        let x_eq = cl;
        let y_eq = sl * ce;
        let z_eq = sl * se;
        ra = y_eq.atan2(x_eq);
        dec = z_eq.clamp(-1.0, 1.0).asin();
    }

    if !geocentric_hor && dist < 1.0e6 && dist > 1e-9 {
        let (sr, cr) = ra.sin_cos();
        let (sd, cd) = dec.sin_cos();
        let (sp, cp) = phi.sin_cos();
        let (sl, cl) = armc_rad.sin_cos();

        let e2 = WGS84_F * (2.0 - WGS84_F);
        let a_au = (EARTH_RADIUS_WGS84_M * 1e-3) / AU_KM;
        let n_wgs = a_au / (1.0 - e2 * sp * sp).sqrt();
        let h_au = (geopos[2] * 1e-3) / AU_KM;
        let rho_c = (n_wgs + h_au) * cp;
        let rho_s = (n_wgs * (1.0 - e2) + h_au) * sp;

        let dx = dist * cd * cr - rho_c * cl;
        let dy = dist * cd * sr - rho_c * sl;
        let dz = dist * sd - rho_s;
        dist = (dx * dx + dy * dy + dz * dz).sqrt();
        ra = dy.atan2(dx).rem_euclid(TAU);
        dec = (dz / dist).clamp(-1.0, 1.0).asin();
    }

    let ha = armc_rad - ra;
    let true_alt = (phi.sin() * dec.sin() + phi.cos() * dec.cos() * ha.cos())
        .clamp(-1.0, 1.0)
        .asin()
        * RAD2DEG;

    let sd_deg = if !has_star && ipl >= 0 && ipl < 10 && dist > 1e-6 {
        (PLA_DIAM_M[ipl as usize] / 2.0 / AU_M / dist)
            .clamp(-1.0, 1.0)
            .asin()
            * RAD2DEG
    } else {
        0.0
    };

    Ok((ra * RAD2DEG, dec * RAD2DEG, true_alt, sd_deg))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_rise_trans_true_hor(
    tjd_ut: f64,
    ipl: c_int,
    starname: *const c_char,
    epheflag: c_int,
    rsmi: c_int,
    geopos: *const f64,
    atpress: f64,
    attemp: f64,
    horhgt: f64,
    tret: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if geopos.is_null() || tret.is_null() {
        write_c_err(serr, "Null pointer in swe_rise_trans_true_hor");
        return -1;
    }
    let gp = unsafe {
        let s = std::slice::from_raw_parts(geopos, 3);
        [s[0], s[1], s[2]]
    };
    if !tjd_ut.is_finite()
        || !gp[0].is_finite()
        || !gp[1].is_finite()
        || !gp[2].is_finite()
        || !atpress.is_finite()
        || !attemp.is_finite()
        || !horhgt.is_finite()
    {
        write_c_err(serr, "Non-finite input in swe_rise_trans_true_hor");
        return -1;
    }
    let ev = (rsmi as u32) & 0x0f;
    let bits = (rsmi as u32) & !0x0fu32;
    let is_hindu = (bits & SE_BIT_HINDU_RISING) == SE_BIT_HINDU_RISING;
    let no_refrac = is_hindu || (bits & SE_BIT_NO_REFRACTION) != 0;
    let geo_hor = is_hindu || (bits & SE_BIT_GEOHOR) != 0;
    let disc_center = is_hindu || (bits & SE_BIT_DISC_CENTER) != 0;
    let eff_press = if atpress <= 0.0 {
        1013.25
            * (1.0 - 0.0065 * gp[2].clamp(-500.0, 40_000.0) / 288.15)
                .max(0.0)
                .powf(5.255)
    } else {
        atpress
    };
    // legacy engine only applies a dip when the caller passes the special
    // `horhgt == -100` sentinel.
    let hor_eff = if horhgt == -100.0 {
        0.0001 + calc_dip(gp[2], eff_press, attemp, crate::heliacal::lapse_rate())
    } else {
        horhgt
    };
    let is_sun = ipl == SE_SUN as i32;

    let eval_fn = |t: f64| -> Result<f64, i32> {
        let (ra_deg, _dec, true_alt, sd_dyn) =
            eval_body_topo_eq(t, ipl, starname, epheflag, gp, geo_hor, serr)?;
        let snap = current_state_snapshot();
        let jd_tt = t + deltat_days(t, snap.deltat_model, epheflag);
        let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, snap.bias_model);
        let gast = gast_hours(t, jd_tt, fd.dpsi, fd.eps_mean, snap.sidt_model);
        let armc_deg = (gast * 15.0 + gp[0]).rem_euclid(360.0);

        if ev == SE_CALC_MTRANSIT {
            return Ok(unwrap_deg_diff(armc_deg, ra_deg));
        }
        if ev == SE_CALC_ITRANSIT {
            return Ok(unwrap_deg_diff(armc_deg + 180.0, ra_deg));
        }

        let target_alt = if is_sun
            && (bits & (SE_BIT_CIVIL_TWILIGHT | SE_BIT_NAUTIC_TWILIGHT | SE_BIT_ASTRO_TWILIGHT))
                != 0
        {
            if (bits & SE_BIT_CIVIL_TWILIGHT) != 0 {
                -6.0
            } else if (bits & SE_BIT_NAUTIC_TWILIGHT) != 0 {
                -12.0
            } else {
                -18.0
            }
        } else {
            let sd = if disc_center {
                0.0
            } else {
                let rad = if (bits & SE_BIT_FIXED_DISC_SIZE) != 0 {
                    if ipl == SE_SUN as i32 {
                        16.0 / 60.0
                    } else if ipl == SE_MOON as i32 {
                        15.5 / 60.0
                    } else {
                        0.0
                    }
                } else {
                    sd_dyn
                };
                if (bits & SE_BIT_DISC_BOTTOM) != 0 { rad } else { -rad }
            };
            let h_true_limb = if no_refrac {
                hor_eff
            } else {
                hor_eff - calc_astronomical_refr(hor_eff, eff_press, attemp)
            };
            h_true_limb + sd
        };
        Ok(true_alt - target_alt)
    };

    let want_positive_cross = ev == SE_CALC_RISE || ev == SE_CALC_MTRANSIT || ev == SE_CALC_ITRANSIT;
    let dt_step: f64 = if ipl == SE_MOON as i32 { 0.015 } else { 0.03 };
    let max_days: f64 = if ipl == SE_MOON as i32 { 2.5 } else { 1.5 };

    let mut t0 = tjd_ut + 1e-6;
    let mut f0 = match eval_fn(t0) {
        Ok(v) => v,
        Err(rc) => {
            unsafe { *tret = 0.0 };
            return rc;
        }
    };

    let n_steps = (max_days / dt_step).ceil() as usize;
    let mut bracket: Option<(f64, f64, f64, f64)> = None;

    for _ in 0..n_steps {
        let t1 = t0 + dt_step;
        let f1 = match eval_fn(t1) {
            Ok(v) => v,
            Err(rc) => {
                unsafe { *tret = 0.0 };
                return rc;
            }
        };
        // Avoid false wrap crossing of ±180° for transits: check magnitude < 90°
        let valid_cross = if ev == SE_CALC_MTRANSIT || ev == SE_CALC_ITRANSIT {
            (f1 - f0).abs() < 90.0 && f0 < 0.0 && f1 >= 0.0
        } else if want_positive_cross {
            f0 <= 0.0 && f1 > 0.0
        } else {
            f0 >= 0.0 && f1 < 0.0
        };
        if valid_cross {
            bracket = Some((t0, t1, f0, f1));
            break;
        }
        t0 = t1;
        f0 = f1;
    }

    let Some((mut a, mut b, mut fa, mut fb)) = bracket else {
        unsafe { *tret = 0.0 };
        write_c_err(serr, "Rise/set/transit event not found (circumpolar)");
        return -2;
    };

    for _ in 0..56 {
        let denom = fb - fa;
        let m = if denom.abs() > 1e-18 {
            let s = a - fa * (b - a) / denom;
            if s > a && s < b { s } else { 0.5 * (a + b) }
        } else {
            0.5 * (a + b)
        };
        let fm = match eval_fn(m) {
            Ok(v) => v,
            Err(rc) => {
                unsafe { *tret = 0.0 };
                return rc;
            }
        };
        if fm.abs() < 1e-12 || (b - a) < 1e-10 {
            unsafe { *tret = m };
            return 0;
        }
        if (fa <= 0.0 && fm <= 0.0) || (fa >= 0.0 && fm >= 0.0) {
            a = m;
            fa = fm;
        } else {
            b = m;
            fb = fm;
        }
    }
    unsafe { *tret = 0.5 * (a + b) };
    0
}

/// Planetary disc diameters in metres (legacy engine `pla_diam`, `sweph.h`).
const PLA_DIAM_M: [f64; 10] = [
    1_392_000_000.0, // Sun
    3_475_000.0,     // Moon
    2_439_400.0 * 2.0,
    6_051_800.0 * 2.0,
    3_389_500.0 * 2.0,
    69_911_000.0 * 2.0,
    58_232_000.0 * 2.0,
    25_362_000.0 * 2.0,
    24_622_000.0 * 2.0,
    1_188_300.0 * 2.0,
];

const AU_M: f64 = 1.495_978_707_00e11;
const SE_BIT_FORCE_SLOW_METHOD: u32 = 32768;

#[inline]
fn sun_rad_plus_refr(ipl: i32, dd_in: f64, bits: u32, refr: f64) -> f64 {
    let mut dd = dd_in;
    if (bits & SE_BIT_FIXED_DISC_SIZE) != 0 {
        if ipl == SE_SUN as i32 {
            dd = 1.0;
        } else if ipl == SE_MOON as i32 {
            dd = 0.00257;
        }
    }
    let mut rdi = if (bits & SE_BIT_DISC_CENTER) == 0 && ipl >= 0 && ipl < 10 {
        (PLA_DIAM_M[ipl as usize] / 2.0 / AU_M / dd)
            .clamp(-1.0, 1.0)
            .asin()
            * RAD2DEG
    } else {
        0.0
    };
    if (bits & SE_BIT_DISC_BOTTOM) != 0 {
        rdi = -rdi;
    }
    if (bits & SE_BIT_NO_REFRACTION) == 0 {
        rdi += refr;
    }
    rdi
}

/// the legacy engine's fast rising/setting algorithm (`rise_set_fast`).
fn rise_set_fast(
    tjd_ut_in: f64,
    ipl: i32,
    epheflag: i32,
    rsmi: i32,
    dgeo: [f64; 3],
    atpress_in: f64,
    attemp: f64,
    serr: *mut c_char,
) -> Result<f64, i32> {
    // SE3: rise/set helpers use their own observer position and must not
    // overwrite the geographic position set by `swe_set_topo()`.
    struct TopoTlsGuard {
        saved: (bool, u64, u64, u64),
    }
    impl Drop for TopoTlsGuard {
        fn drop(&mut self) {
            let (set, lon, lat, elev) = self.saved;
            crate::cache::restore_topo_tls(set, lon, lat, elev);
        }
    }
    let _topo_guard = TopoTlsGuard {
        saved: crate::cache::save_topo_tls(),
    };
    let bits = (rsmi as u32) & !0x0f_u32;
    let iflag = (epheflag as u32) & (SEFLG_JPLEPH | SEFLG_SWIEPH);
    let geo_no_lat = (bits & SE_BIT_GEOHOR) != 0;
    let nloop = if ipl == SE_MOON as i32 { 4 } else { 2 };
    let facrise = if (rsmi as u32 & SE_CALC_SET) != 0 {
        -1.0
    } else {
        1.0
    };
    let mut tjd_ut = tjd_ut_in;
    let tjd_ut0 = tjd_ut_in;
    let mut is_second_run = false;

    'again: loop {
        let mut iflagtopo = iflag | SEFLG_EQUATORIAL;
        if !geo_no_lat {
            iflagtopo |= SEFLG_TOPOCTR;
            crate::cache::set_topo_tls(dgeo[0], dgeo[1], dgeo[2]);
        }
        let mut xx = [0.0f64; 6];
        if unsafe { swe_calc_ut(tjd_ut, ipl, iflagtopo as i32, xx.as_mut_ptr(), serr) } < 0 {
            return Err(-1);
        }
        let mut sda = -(dgeo[1] * DEG2RAD).tan() * (xx[1] * DEG2RAD).tan();
        sda = if sda >= 1.0 {
            10.0
        } else if sda <= -1.0 {
            180.0
        } else {
            sda.acos() * RAD2DEG
        };
        let snap = current_state_snapshot();
        let jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, epheflag);
        let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, snap.bias_model);
        let gast = gast_hours(tjd_ut, jd_tt, fd.dpsi, fd.eps_mean, snap.sidt_model);
        let armc = (gast * 15.0 + dgeo[0]).rem_euclid(360.0);
        let md = (xx[0] - armc).rem_euclid(360.0);
        let mdrise = (sda * facrise).rem_euclid(360.0);
        let mut dmd = (md - mdrise).rem_euclid(360.0);
        if dmd > 358.0 {
            dmd -= 360.0;
        }
        let mut tr = tjd_ut + dmd / 360.0;

        let mut atpress = atpress_in;
        if atpress == 0.0 {
            atpress = 1013.25 * (1.0 - 0.0065 * dgeo[2] / 288.0).powf(5.255);
        }
        let mut refr_out = [0.0f64; 4];
        unsafe {
            swe_refrac_extended(
                0.000_001,
                0.0,
                atpress,
                attemp,
                0.0065,
                SE_APP_TO_TRUE as i32,
                refr_out.as_mut_ptr(),
            );
        }
        let refr = refr_out[1] - refr_out[0];

        let tohor_flag = if geo_no_lat {
            SE_ECL2HOR as i32
        } else {
            SE_EQU2HOR as i32
        };
        let iflagtopo = if geo_no_lat {
            iflag
        } else {
            let f = iflag | SEFLG_EQUATORIAL | SEFLG_TOPOCTR;
            crate::cache::set_topo_tls(dgeo[0], dgeo[1], dgeo[2]);
            f
        };
        for _ in 0..nloop {
            let mut xx2 = [0.0f64; 6];
            if unsafe { swe_calc_ut(tr, ipl, iflagtopo as i32, xx2.as_mut_ptr(), serr) } < 0 {
                return Err(-1);
            }
            if geo_no_lat {
                xx2[1] = 0.0;
            }
            let rdi = sun_rad_plus_refr(ipl, xx2[2], bits, refr);
            let mut xaz = [0.0f64; 3];
            let mut xaz2 = [0.0f64; 3];
            unsafe {
                swe_azalt(
                    tr,
                    tohor_flag,
                    dgeo.as_ptr(),
                    atpress,
                    attemp,
                    xx2.as_ptr(),
                    xaz.as_mut_ptr(),
                );
                swe_azalt(
                    tr + 0.001,
                    tohor_flag,
                    dgeo.as_ptr(),
                    atpress,
                    attemp,
                    xx2.as_ptr(),
                    xaz2.as_mut_ptr(),
                );
            }
            let dd = xaz2[1] - xaz[1];
            let dalt = xaz[1] + rdi;
            let mut dt = dalt / dd / 1000.0;
            if dt > 0.1 {
                dt = 0.1;
            } else if dt < -0.1 {
                dt = -0.1;
            }
            tr -= dt;
        }
        if tr < tjd_ut0 && !is_second_run {
            tjd_ut += 0.5;
            is_second_run = true;
            continue 'again;
        }
        return Ok(tr);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_rise_trans(
    tjd_ut: f64,
    ipl: c_int,
    starname: *const c_char,
    epheflag: c_int,
    rsmi: c_int,
    geopos: *const f64,
    atpress: f64,
    attemp: f64,
    tret: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if geopos.is_null() || tret.is_null() {
        write_c_err(serr, "Null pointer in swe_rise_trans");
        return -1;
    }
    let do_fixstar = !starname.is_null() && unsafe { *starname } != 0;
    let bits = (rsmi as u32) & !0x0f_u32;
    let gp = unsafe {
        let s = std::slice::from_raw_parts(geopos, 3);
        [s[0], s[1], s[2]]
    };
    if !do_fixstar
        && ((rsmi as u32) & (SE_CALC_RISE | SE_CALC_SET)) != 0
        && (bits & SE_BIT_FORCE_SLOW_METHOD) == 0
        && (bits & (SE_BIT_CIVIL_TWILIGHT | SE_BIT_NAUTIC_TWILIGHT | SE_BIT_ASTRO_TWILIGHT)) == 0
        && ipl >= SE_SUN as i32
        && ipl <= SE_TRUE_NODE as i32
        && (gp[1].abs() <= 60.0 || (ipl == SE_SUN as i32 && gp[1].abs() <= 65.0))
    {
        match rise_set_fast(tjd_ut, ipl, epheflag, rsmi, gp, atpress, attemp, serr) {
            Ok(t) => {
                unsafe { *tret = t };
                return 0;
            }
            Err(rc) => {
                unsafe { *tret = 0.0 };
                return rc;
            }
        }
    }
    unsafe {
        swe_rise_trans_true_hor(
            tjd_ut,
            ipl,
            starname,
            epheflag,
            rsmi,
            geopos,
            atpress,
            attemp,
            0.0,
            tret,
            serr,
        )
    }
}

#[cfg(test)]
mod house_system_regression {
    use super::*;

    /// Swiss Ephemeris 2.10.04 `swe_houses_armc_ex2` at
    /// armc 158.15707243802598 deg, true obliquity 23.43767671605485 deg,
    /// geolat 47.4 deg, Sun declination -23.03242536797977 deg.
    /// Savard-A ('J') and the Sunshine solutions must reproduce these;
    /// the old clean-room core silently solved 'J' as Placidus and produced
    /// different Makransky cusps.
    fn reference_inputs() -> (f64, f64, f64) {
        (158.15707243802598, 23.43767671605485, -23.03242536797977)
    }

    fn solve(hsys: char) -> ([f64; 12], [f64; 12]) {
        let (armc, eps, dec) = reference_inputs();
        let mut cusps = [0.0f64; 13];
        let mut ascmc = [0.0f64; 10];
        let mut cusp_speed = [0.0f64; 13];
        let mut ascmc_speed = [0.0f64; 10];
        let rc = compute_armc_houses(
            armc,
            ARMCS_DEG_PER_DAY,
            47.4,
            eps,
            0.0,
            Dual::new(dec * DEG2RAD, 0.0),
            hsys as i32,
            &mut cusps,
            &mut ascmc,
            Some(&mut cusp_speed),
            Some(&mut ascmc_speed),
            0.0,
            0.0,
            false,
            false,
        );
        assert_eq!(rc, 0, "house system {hsys} must not error");
        let mut c = [0.0f64; 12];
        let mut s = [0.0f64; 12];
        c.copy_from_slice(&cusps[1..13]);
        s.copy_from_slice(&cusp_speed[1..13]);
        (c, s)
    }

    fn assert_close(actual: &[f64; 12], expected: &[f64; 12], tol: f64, what: &str) {
        for i in 0..12 {
            let d = (actual[i] - expected[i] + 180.0).rem_euclid(360.0) - 180.0;
            assert!(
                d.abs() <= tol,
                "{what}[{}]: got {:.10}, want {:.10}, diff {d:.2e}",
                i + 1,
                actual[i],
                expected[i]
            );
        }
    }

    #[test]
    fn savard_albategnius_matches_the_reference() {
        let (c, s) = solve('J');
        let cusp = [
            230.1794658192, 256.6128479781, 288.6489331316, 336.4001123283,
            10.2649106589, 29.0929578191, 50.1794658192, 76.6128479781,
            108.6489331316, 156.4001123283, 190.2649106589, 209.0929578191,
        ];
        let spd = [
            266.5479834253, 301.1203997720, 372.2816138379, 383.4711016288,
            311.0548401947, 276.7962767813, 266.5479834253, 301.1203997720,
            372.2816138379, 383.4711016288, 311.0548401947, 276.7962767813,
        ];
        assert_close(&c, &cusp, 1e-6, "J cusp");
        assert_close(&s, &spd, 1e-5, "J speed");
    }

    #[test]
    fn sunshine_makransky_matches_the_reference() {
        let (c, s) = solve('i');
        let cusp = [
            230.1794658192, 260.5514757917, 298.3556815697, 336.4001123283,
            4.6675456597, 26.5729792126, 50.1794658192, 69.4094420998,
            104.1183491358, 156.4001123283, 192.8230310348, 214.0088095436,
        ];
        let spd = [
            266.5479834253, 309.5340081598, 388.1695026151, 383.4711016288,
            323.8093406030, 280.2572509107, 266.5479834253, 287.3932280731,
            363.2039569037, 383.4711016288, 305.4750999606, 271.3162639811,
        ];
        assert_close(&c, &cusp, 1e-6, "i cusp");
        assert_close(&s, &spd, 1e-5, "i speed");
    }

    #[test]
    fn sidereal_lowercase_i_is_solved_as_treindl() {
        // The reference upper-cases the house letter on its sidereal path, so a
        // sidereal 'i' must equal a sidereal 'I', not the tropical Makransky
        // solution shifted by the ayanamsha.
        let (armc, eps, dec) = reference_inputs();
        let run = |hsys: i32| -> [f64; 13] {
            let mut cusps = [0.0f64; 13];
            let mut ascmc = [0.0f64; 10];
            let mut spd = [0.0f64; 13];
            let rc = compute_armc_houses(
                armc,
                ARMCS_DEG_PER_DAY,
                47.4,
                eps,
                0.0,
                Dual::new(dec * DEG2RAD, 0.0),
                hsys,
                &mut cusps,
                &mut ascmc,
                Some(&mut spd),
                None,
                23.72,
                0.0,
                true,
                false,
            );
            assert_eq!(rc, 0);
            cusps
        };
        let ci = run('i' as i32);
        let cI = run('I' as i32);
        for k in 1..=12 {
            assert!(
                (ci[k] - cI[k]).abs() < 1e-9,
                "sidereal 'i' cusp {k} must equal 'I': {:.9} vs {:.9}",
                ci[k],
                cI[k]
            );
        }
    }
}
