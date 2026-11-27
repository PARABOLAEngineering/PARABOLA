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
    SEFLG_BARYCTR, SEFLG_EQUATORIAL, SEFLG_HELCTR, SEFLG_J2000, SEFLG_NONUT, SEFLG_RADIANS,
    SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH, SEFLG_TOPOCTR, SEFLG_TRUEPOS, SEFLG_XYZ,
    SE_APP_TO_TRUE, SE_BIT_ASTRO_TWILIGHT, SE_BIT_CIVIL_TWILIGHT, SE_BIT_DISC_BOTTOM,
    SE_BIT_DISC_CENTER, SE_BIT_FIXED_DISC_SIZE, SE_BIT_GEOHOR, SE_BIT_HINDU_RISING,
    SE_BIT_NAUTIC_TWILIGHT, SE_BIT_NO_REFRACTION, SE_CALC_ITRANSIT, SE_CALC_MTRANSIT,
    SE_CALC_RISE, SE_ECL2HOR, SE_EQU2HOR, SE_MOON, SE_SUN, SE_TRUE_TO_APP,
};
use crate::cache::{current_state_snapshot, get_or_eval_frame};
use crate::frames::{sidereal_ecliptic_info, DEG2RAD, RAD2DEG};
use crate::time::{deltat_days, gast_hours, gmst_hours};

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
    }
    #[inline]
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

/// Ascendant formula evaluated cleanly across all `phi` (including `co_lat > pi/2` at southern latitudes).
///
/// No special case is needed near `|phi| = pi/2`: `tan` of any finite `f64` is finite (at most
/// ~1.6e16 in magnitude), and `atan2` then yields the correct one-sided limit (`pi` when
/// `tan(phi) -> +inf`, `0` when `tan(phi) -> -inf`). This matters for the auxiliary points evaluated at
/// `co_lat = pi/2 - phi`: for a tiny *negative* `phi` the argument lies just beyond the pole and the
/// limit is `0`, which a sign-of-`phi` shortcut would get wrong.
#[inline]
fn asc_raw_d(th: Dual, phi_rad: f64, eps: Dual) -> Dual {
    asc_from_tan_phi_d(th, phi_rad.tan(), eps)
}

/// Ascendant formula parameterised directly by `tan(phi)` (see [`asc_raw_d`]).
#[inline]
fn asc_from_tan_phi_d(th: Dual, tan_phi: f64, eps: Dual) -> Dual {
    let (st, ct) = th.sin_cos();
    let (se, ce) = eps.sin_cos();
    ct.atan2(-(st * ce + Dual::c(tan_phi) * se))
}

/// `tan(90 deg - phi) = cot(phi)` for the auxiliary points evaluated at the co-latitude (Vertex,
/// Munkasey co-ascendant). Computing `cot` directly decides the side of the pole by the sign of `phi`
/// itself: `pi/2 - phi` rounds onto `pi/2` for `|phi| < ~1e-16 rad`, which would put every tiny
/// southern latitude on the northern branch. `phi == +-0` takes the `phi -> 0+` branch (the
/// reference behaviour for all systems except the horizontal one, which is evaluated at
/// `-HOR_EQUATOR_SOUTH_NUDGE_RAD` instead). The cap keeps the Dual derivative finite (`x^2` may
/// overflow to `inf`, giving the correct `0` derivative, but `x * dy` must not).
#[inline]
fn cot_colat(phi_rad: f64) -> f64 {
    const CAP: f64 = 1e200;
    if phi_rad == 0.0 {
        return CAP;
    }
    (phi_rad.cos() / phi_rad.sin()).clamp(-CAP, CAP)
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

fn compute_ascmc(th: Dual, phi: f64, eps: Dual) -> [Dual; 8] {
    let asc = asc_raw_d(th, phi, eps);
    let mc = ecl_from_ra_d(th, eps);
    let tan_co_lat = cot_colat(phi);
    let mut vertex = asc_from_tan_phi_d(th + Dual::c(PI), tan_co_lat, eps);
    if unwrap_rad_diff(vertex.v, mc.v) > 0.0 {
        vertex = vertex + Dual::c(PI);
    }
    let eq_asc = asc_raw_d(th, 0.0, eps);
    let co_asc1 = asc_raw_d(th, -phi, eps);
    let co_asc2 = asc_from_tan_phi_d(th, tan_co_lat, eps);
    let pol_asc = asc_raw_d(th + Dual::c(PI), phi, eps);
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
    for _ in 0..40 {
        let l_d = Dual::new(lam, 1.0);
        // Check diurnal circle feasibility
        let sin_dec = lam.sin() * eps.v.sin();
        let dec = sin_dec.clamp(-0.999999999999, 0.999999999999).asin();
        if (dec.tan() * tan_phi).abs() >= 1.0 - 1e-13 {
            return None;
        }
        let res = placidus_residual(l_d, th_c, eps_c, tan_phi, is_diurnal, frac);
        if res.v.abs() < 1e-14 {
            break;
        }
        let deriv = res.d;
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
    let df_dt = placidus_residual(Dual::c(lam), th, eps, tan_phi, is_diurnal, frac).d;
    let df_dlam = placidus_residual(Dual::new(lam, 1.0), Dual::c(th.v), Dual::c(eps.v), tan_phi, is_diurnal, frac).d;
    if df_dlam.abs() < 1e-12 {
        return None;
    }
    Some(Dual::new(lam.rem_euclid(TAU), -df_dt / df_dlam))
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

    let c11 = asc_raw_d(th - f60 - ad_mc * twothirds, phi, eps);
    let c12 = asc_raw_d(th - f30 - ad_mc * onethird, phi, eps);
    let c2 = asc_raw_d(th + f30 + ad_mc * onethird, phi, eps);
    let c3 = asc_raw_d(th + f60 + ad_mc * twothirds, phi, eps);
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

/// Latitude clamp (degrees) applied before any house construction; keeps `tan(phi)` and the
/// horizon frame well conditioned at the exact poles.
const HOUSE_LAT_CLAMP_DEG: f64 = 89.999_999;

/// The horizontal system resolves the exact equator as the southern-side limit (`phi -> 0-`):
/// both the cusp construction below (which picks the fictitious observer by the sign of `phi`)
/// and the co-ascendant evaluated at `co_lat = 90 - phi` are discontinuous at `phi = 0`, and the
/// de-facto standard output (black-box behaviour of the reference implementation, see
/// `parity_bench/findings/suite1_houses.md`) is the `phi -> 0-` branch. `1e-15 rad` (6e-14 deg) is
/// below any physical significance but large enough to put `pi/2 - phi` on the far side of the pole
/// in `f64`.
const HOR_EQUATOR_SOUTH_NUDGE_RAD: f64 = 1e-15;

/// Horizontal (azimuthal) houses: the house circles are the vertical circles through zenith and
/// nadir, 30 deg apart in azimuth, starting at the East point.
///
/// Geometric identity used here: these are exactly the Campanus house circles of a fictitious
/// observer `F` whose zenith is the equator-ward meridian point of our horizon (our S point for
/// `phi > 0`, our N point for `phi <= 0`). `F` has latitude `phi -/+ 90 deg` and the same ARMC:
/// `F`'s meridian is ours, `F`'s horizon is our prime vertical, `F`'s prime vertical is our horizon
/// and `F`'s north/south points are our zenith/nadir. For `|phi| < eps` the observer `F` lies inside
/// its own polar circle and inherits the same polar-circle Asc/MC convention as every other quadrant
/// system (Asc/MC taken 180 deg round when the raw Asc lies in the half-ecliptic preceding the MC);
/// the result is then re-anchored by 180 deg so that cusp 10 is always our MC.
fn solve_horizontal(th: Dual, phi: f64, eps: Dual, mc: Dual) -> [Dual; 12] {
    let lim = HOUSE_LAT_CLAMP_DEG * DEG2RAD;
    let ph_f = if phi > 0.0 { phi - FRAC_PI_2 } else { phi + FRAC_PI_2 }.clamp(-lim, lim);
    let asc_f_raw = asc_raw_d(th, ph_f, eps);
    let polar_f = ph_f.abs() >= (FRAC_PI_2 - eps.v.abs() - 1e-12);
    let flip = polar_f && (asc_f_raw.v - mc.v).rem_euclid(TAU) > PI;
    let (asc_f, mc_f) = if flip {
        (asc_f_raw + Dual::c(PI), mc + Dual::c(PI))
    } else {
        (asc_f_raw, mc)
    };
    let mut out = solve_campanus(th, ph_f, eps, asc_f, mc_f);
    if flip {
        for c in out.iter_mut() {
            *c = *c + Dual::c(PI);
        }
    }
    out
}

/// Krusinski-Pisa-Goelzer: the great circle through Asc and zenith is divided into 30 deg steps from
/// the Asc; each division point is projected onto the ecliptic along its hour circle.
///
/// Cusps 1/7 (u = 0, 180 deg: the Asc/Dsc themselves) and 10/4 (u = -270/-90 deg: zenith/nadir, whose
/// hour circle is the meridian, so their projections are MC/IC for every `|phi| < 90 deg`) are exact
/// by construction and are assigned directly. Evaluating them through the projection would only add
/// rounding: near the poles the zenith's equatorial x/y components are `O(cos phi)` while
/// `cos(-270 deg)` is not exactly zero in floating point. Division points `u` and `u - 180 deg` are
/// antipodal, so cusps `k` and `k + 6` differ by exactly 180 deg and only four projections are needed.
fn solve_krusinski(th: Dual, phi: f64, eps: Dual, asc: Dual, mc: Dual) -> [Dual; 12] {
    let (st, ct) = th.sin_cos();
    let (sp, cp) = phi.sin_cos();
    let z_hor = [Dual::c(cp) * ct, Dual::c(cp) * st, Dual::c(sp)];
    let (sa, ca) = asc.sin_cos();
    let (se, ce) = eps.sin_cos();
    let asc_eq = [ca, sa * ce, sa * se];

    let mut out = [Dual::c(0.0); 12];
    out[0] = asc;
    out[3] = mc + Dual::c(PI);
    out[6] = asc + Dual::c(PI);
    out[9] = mc;
    for k in [1usize, 2, 4, 5] {
        let (su, cu) = (-30.0 * (k as f64) * DEG2RAD).sin_cos();
        let p = [
            Dual::c(cu) * asc_eq[0] + Dual::c(su) * z_hor[0],
            Dual::c(cu) * asc_eq[1] + Dual::c(su) * z_hor[1],
            Dual::c(cu) * asc_eq[2] + Dual::c(su) * z_hor[2],
        ];
        let ra = p[1].atan2(p[0]);
        let lam = ecl_from_ra_d(ra, eps);
        out[k] = lam;
        out[k + 6] = lam + Dual::c(PI);
    }
    out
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

/// Sunshine houses (`'I'` Treindl clamped at polar night/day, `'i'` Makransky Porphyry fallback).
fn solve_sunshine(
    th: Dual,
    phi: f64,
    eps: Dual,
    asc: Dual,
    mc: Dual,
    dec_sun: Dual,
    is_strict_makransky: bool,
) -> Option<[Dual; 12]> {
    let (st, ct) = th.sin_cos();
    let (sp, cp) = phi.sin_cos();
    let n_hor = [Dual::c(-sp) * ct, Dual::c(-sp) * st, Dual::c(cp)];
    let x = -Dual::c(phi.tan()) * dec_sun.tan();
    if is_strict_makransky && x.v.abs() >= 1.0 - 1e-13 {
        return None;
    }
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
    let raw_char = char::from_u32(hsys as u32).unwrap_or('P');
    let h_char = if raw_char == 'i' {
        'i'
    } else {
        raw_char.to_ascii_uppercase()
    };

    let mut ph = geolat.clamp(-HOUSE_LAT_CLAMP_DEG, HOUSE_LAT_CLAMP_DEG) * DEG2RAD;
    if h_char == 'H' && ph == 0.0 {
        ph = -HOR_EQUATOR_SOUTH_NUDGE_RAD;
    }
    let th = Dual::new(armc_deg * DEG2RAD, armc_speed_deg_d * DEG2RAD);
    let eps = Dual::new(eps_deg * DEG2RAD, eps_speed_deg_d * DEG2RAD);

    let mut ascmc_d = compute_ascmc(th, ph, eps);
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
    let asc = if polar_flip { asc_raw + Dual::c(PI) } else { asc_raw };
    let mc = if polar_flip && matches!(h_char, 'R' | 'C' | 'T' | 'Y' | 'I') {
        mc_raw + Dual::c(PI)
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
                // Preserve 12 Porphyry cusps in slots 1..=12 on polar fallback; slots 13..=36 stay 0.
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
        'H' => c12 = solve_horizontal(th, ph, eps, mc_raw),
        'T' => {
            let tp = ph.tan();
            let c11 = asc_raw_d(th - Dual::c(60.0 * DEG2RAD), (tp / 3.0).atan(), eps);
            let c12v = asc_raw_d(th - Dual::c(30.0 * DEG2RAD), (tp * (2.0 / 3.0)).atan(), eps);
            let c2 = asc_raw_d(th + Dual::c(30.0 * DEG2RAD), (tp * (2.0 / 3.0)).atan(), eps);
            let c3 = asc_raw_d(th + Dual::c(60.0 * DEG2RAD), (tp / 3.0).atan(), eps);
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
            let ra_asc = ra_from_ecl_d(asc, eps);
            let d_semi = Dual::new(
                unwrap_rad_diff(ra_asc.v, th.v).rem_euclid(TAU),
                ra_asc.d - th.d,
            );
            let d_noc = Dual::c(PI) - d_semi;
            let third = Dual::c(1.0 / 3.0);
            let twothirds = Dual::c(2.0 / 3.0);
            let c11 = ecl_from_ra_d(th + d_semi * third, eps);
            let c12v = ecl_from_ra_d(th + d_semi * twothirds, eps);
            let c2 = ecl_from_ra_d(ra_asc + d_noc * third, eps);
            let c3 = ecl_from_ra_d(ra_asc + d_noc * twothirds, eps);
            c12 = [
                asc,
                c2,
                c3,
                mc + Dual::c(PI),
                c11 + Dual::c(PI),
                c12v + Dual::c(PI),
                asc + Dual::c(PI),
                c2 + Dual::c(PI),
                c3 + Dual::c(PI),
                mc,
                c11,
                c12v,
            ];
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
        'I' | 'i' => {
            if let Some(c) = solve_sunshine(th, ph, eps, asc, mc, dec_sun_dual, h_char == 'i') {
                c12 = c;
            } else {
                rc = -1;
                c12 = solve_porphyry(asc, mc);
            }
        }
        'U' => c12 = solve_krusinski(th, ph, eps, asc, mc),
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
                // Unused sectors on the 12-cusp fallback: plain zeros (no sidereal/unit transform).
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
    let eval_th_eps = |t_ut: f64| -> (f64, f64) {
        let jd_tt = t_ut + deltat_days(t_ut, snap.deltat_model, iflag);
        let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, snap.bias_model);
        let st_h = if want_nonut {
            gmst_hours(t_ut, jd_tt, snap.sidt_model)
        } else {
            gast_hours(t_ut, jd_tt, fd.dpsi, fd.eps_mean, snap.sidt_model)
        };
        let armc = (st_h * 15.0 + geolon).rem_euclid(360.0);
        let eps_true = if want_nonut {
            fd.eps_mean
        } else {
            fd.eps_mean + fd.deps
        };
        (armc, eps_true * RAD2DEG)
    };

    let (armc_deg, eps_deg) = eval_th_eps(tjd_ut);
    // Central difference over +-1 min. Divide by the step actually taken: near JD 2.4e6 the f64 ulp is
    // 4.7e-10 d, so `tjd_ut +- h` round and `(t + h) - (t - h)` differs from `2h` by up to ~1e-7
    // relative (exact by Sterbenz); dividing by the nominal `2h` biased the ARMC rate by ~2e-5 deg/day.
    let h = 1.0 / 1440.0;
    let (tp, tm) = (tjd_ut + h, tjd_ut - h);
    let step = tp - tm;
    let (armc_p, eps_p) = eval_th_eps(tp);
    let (armc_m, eps_m) = eval_th_eps(tm);
    let armc_speed = unwrap_deg_diff(armc_p, armc_m) / step;
    let eps_speed = (eps_p - eps_m) / step;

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
        let (tp, tm) = (tjd_ut + 0.05, tjd_ut - 0.05);
        let ayp = eval_ay(tp);
        let aym = eval_ay(tm);
        (ay0, unwrap_deg_diff(ayp, aym) / (tp - tm))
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
        // Sunshine houses report the Sun's declination used, in degrees regardless of
        // SEFLG_RADIANS (the slot swe_houses_armc_ex2 reads it from), with zero speed.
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
        360.985_647_366_29,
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
        // The caller-supplied Sun declination is an input for Sunshine houses: hand it back unchanged
        // (degrees) instead of clearing it.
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

#[inline]
fn refrac_true_to_app(in_alt: f64, atpress: f64, attemp: f64) -> f64 {
    if atpress <= 0.0 || in_alt >= 90.0 {
        return in_alt;
    }
    let h_min = refrac_app_to_true_unclamped(0.0, atpress, attemp);
    if in_alt < h_min {
        return in_alt;
    }
    let pt_factor = (atpress / 1010.0) * (283.0 / (273.0 + attemp));
    let r_deg = if in_alt > 15.0 {
        let z_rad = (90.0 - in_alt) * DEG2RAD;
        let tz = z_rad.tan();
        ((58.276 * tz - 0.0824 * tz * tz * tz) / 3600.0) * pt_factor
    } else {
        let arg = (in_alt + 10.3 / (in_alt + 5.11)) * DEG2RAD;
        (1.02 / arg.tan() / 60.0) * pt_factor
    };
    in_alt + r_deg
}

#[inline]
fn refrac_app_to_true_unclamped(in_alt: f64, atpress: f64, attemp: f64) -> f64 {
    if atpress <= 0.0 || in_alt <= -2.0 || in_alt >= 90.0 {
        return in_alt;
    }
    let pt_factor = (atpress / 1010.0) * (283.0 / (273.0 + attemp));
    let arg = (in_alt + 7.31 / (in_alt + 4.4)) * DEG2RAD;
    let r0 = 1.0 / arg.tan();
    let r_arcmin = r0 - 0.06 * (14.7 * r0 + 13.0).sin();
    in_alt - (r_arcmin / 60.0) * pt_factor
}

// --- Extended refraction model (`swe_refrac_extended`, `swe_azalt`, rise/set horizon) ------------
//
// Behaviour established black-box against the reference library and expressed with published
// formulas (see `parity_bench/findings/suite4_horizon.md`):
// * base refraction R0 (arcmin) for apparent altitude `a`: Sinclair's low-altitude law
//   `(34.46 + 4.23a + 0.004a²) / (1 + 0.505a + 0.0845a²)` below the altitude where it meets the
//   `0.97′·cot a` law, and the cotangent law above (continuous switch);
// * Bennett (1982, J. Navigation 35, 255) pressure/temperature scaling
//   `R = R0 · (P − 80)/930 / (1 + 8e-5 (R0 + 39)(T − 10))`, P in hPa, T in °C, applied literally;
// * dip of the sea horizon reduced by terrestrial refraction (Bomford 1980 coefficient).

/// Lapse-rate argument (K/m, `dT/dh` convention of `swe_refrac_extended`) that `swe_azalt` and
/// `swe_rise_trans*` use for the dip of the horizon.
const LAPSE_RATE_INTERNAL: f64 = 0.0065;

/// Apparent altitude (deg) at which Sinclair's law equals `0.97′·cot a` (root of the difference of
/// the two published curves); switching there keeps the extended refraction continuous.
const REFR_CROSSOVER_ALT_DEG: f64 = 17.904_104_645_139_736;

/// Terrestrial refraction coefficient scale of the dip model. Bomford (1980), as given by Patat
/// (2011, Astron. Nachr. 332, Eq. 2): `k = 0.504 P/T² (34.2 + dT/dz[K/km]) = 504 P/T² (0.0342 +
/// dT/dh[K/m])`. The reference behaviour is reproduced to 1e-12 by the normalised value 504/0.9996.
const DIP_REFR_COEF: f64 = 504.0 / 0.9996;

/// Base refraction R0 (arcmin) of the extended model for apparent altitude `a` (deg).
#[inline]
fn refr_ext_base_arcmin(a: f64) -> f64 {
    if a < REFR_CROSSOVER_ALT_DEG {
        (34.46 + a * (4.23 + 0.004 * a)) / (1.0 + a * (0.505 + 0.0845 * a))
    } else {
        0.97 / (a * DEG2RAD).tan()
    }
}

/// Extended-model refraction (deg) for apparent altitude `a` with Bennett's P/T scaling.
#[inline]
fn refr_ext_app_to_true_deg(a: f64, press: f64, temp: f64) -> f64 {
    let r0 = refr_ext_base_arcmin(a);
    r0 * ((press - 80.0) / 930.0) / (1.0 + 8.0e-5 * (r0 + 39.0) * (temp - 10.0)) / 60.0
}

/// Apparent altitude whose extended-model true altitude is `h`: fixed point of `a = h + R(a)`
/// (a contraction for physical pressures: |dR/da| < 0.5 above the dip of the horizon).
fn refr_ext_true_to_app_deg(h: f64, press: f64, temp: f64) -> f64 {
    let mut a = h + refr_ext_app_to_true_deg(h, press, temp);
    for _ in 0..100 {
        let next = h + refr_ext_app_to_true_deg(a, press, temp);
        let converged = (next - a).abs() <= 1e-12;
        a = next;
        if converged || !a.is_finite() {
            break;
        }
    }
    a
}

/// Dip of the ideal (sea) horizon in degrees (≤ 0) for an observer `geoalt` metres above sea level:
/// geometric dip `acos(R/(R+h))` reduced by terrestrial refraction, `dip = geo · sqrt(1 − k)`
/// (effective Earth radius `R/(1 − k)`), `k = DIP_REFR_COEF · P/T_K² · (0.0342 + lapse)`.
/// Observers at/below sea level and super-refraction (k ≥ 1) yield no dip (−0) rather than NaN.
fn dip_of_horizon_deg(geoalt: f64, press: f64, temp: f64, lapse: f64) -> f64 {
    if !(geoalt > 0.0) {
        return -0.0;
    }
    let tk = temp + 273.15;
    let k = DIP_REFR_COEF * press / (tk * tk) * (0.0342 + lapse);
    // Well-conditioned form of acos(R / (R + h)).
    let geo = (geoalt * (2.0 * EARTH_RADIUS_DIP_M + geoalt))
        .sqrt()
        .atan2(EARTH_RADIUS_DIP_M);
    -(geo * (1.0 - k).max(0.0).sqrt()) * RAD2DEG
}

/// Pressure estimate (hPa) used by `swe_azalt` / `swe_rise_trans*` when `atpress == 0`:
/// ISA troposphere `1013.25 · (1 − 0.0065 h / 288)^5.255`.
#[inline]
fn estimate_pressure_hpa(geoalt: f64) -> f64 {
    1013.25 * (1.0 - 0.0065 * geoalt / 288.0).max(0.0).powf(5.255)
}

/// Core of `swe_refrac_extended`: function value and `dret[0..4]`
/// (`[true alt, apparent alt, refraction, dip]`).
fn refrac_extended_core(
    in_alt: f64,
    geoalt: f64,
    press: f64,
    temp: f64,
    lapse: f64,
    true_to_app: bool,
) -> (f64, [f64; 4]) {
    // Altitudes beyond the zenith lie on the opposite vertical.
    let alt = if in_alt > 90.0 { 180.0 - in_alt } else { in_alt };
    let dip = dip_of_horizon_deg(geoalt, press, temp, lapse);
    if true_to_app {
        let app = refr_ext_true_to_app_deg(alt, press, temp);
        if app >= dip {
            (app, [alt, app, refr_ext_app_to_true_deg(app, press, temp), dip])
        } else {
            (alt, [alt, alt, 0.0, dip])
        }
    } else {
        let refr = refr_ext_app_to_true_deg(alt, press, temp);
        let tru = alt - refr;
        if alt > dip {
            (tru, [tru, alt, refr, dip])
        } else if alt == dip {
            // Exactly on the ideal horizon: the refracted value is returned while `dret` reports
            // "not above the horizon" (`dret[0] == dret[1]`), as the reference does.
            (tru, [alt, alt, 0.0, dip])
        } else {
            (alt, [alt, alt, 0.0, dip])
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_refrac(
    in_alt: f64,
    atpress: f64,
    attemp: f64,
    calc_flag: c_int,
) -> f64 {
    if atpress <= 0.0 {
        return in_alt;
    }
    if calc_flag == SE_TRUE_TO_APP as i32 {
        return refrac_true_to_app(in_alt, atpress, attemp);
    }
    if calc_flag == SE_APP_TO_TRUE as i32 {
        let h_hor = refrac_true_to_app(0.0, atpress, attemp);
        if in_alt < h_hor || in_alt >= 90.0 {
            return in_alt;
        }
        return refrac_app_to_true_unclamped(in_alt, atpress, attemp);
    }
    in_alt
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
    // Any flag other than SE_TRUE_TO_APP converts apparent -> true (reference behaviour).
    let (ret, out) = refrac_extended_core(
        in_alt,
        geoalt,
        atpress,
        attemp,
        lapse_rate,
        calc_flag == SE_TRUE_TO_APP as c_int,
    );
    if !dret.is_null() {
        unsafe { std::ptr::copy_nonoverlapping(out.as_ptr(), dret, 4) };
    }
    ret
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
    let armc_rad = ((gast * 15.0 + gp[0]).rem_euclid(360.0)) * DEG2RAD;
    let phi = gp[1] * DEG2RAD;

    let (ra, dec) = if calc_flag == SE_ECL2HOR as i32 {
        let lam = xi[0] * DEG2RAD;
        let bet = xi[1] * DEG2RAD;
        let (sl, cl) = lam.sin_cos();
        let (sb, cb) = bet.sin_cos();
        let (se, ce) = eps.sin_cos();
        let x_eq = cb * cl;
        let y_eq = cb * sl * ce - sb * se;
        let z_eq = cb * sl * se + sb * ce;
        (y_eq.atan2(x_eq), z_eq.clamp(-1.0, 1.0).asin())
    } else if calc_flag == SE_EQU2HOR as i32 {
        (xi[0] * DEG2RAD, xi[1] * DEG2RAD)
    } else {
        return;
    };

    let ha = armc_rad - ra;
    let (sh, ch) = ha.sin_cos();
    let (sd, cd) = dec.sin_cos();
    let (sp, cp) = phi.sin_cos();

    let alt_true = (sp * sd + cp * cd * ch).clamp(-1.0, 1.0).asin() * RAD2DEG;
    let az_south = (cd * sh).atan2(cd * ch * sp - sd * cp) * RAD2DEG;
    let az_deg = az_south.rem_euclid(360.0);
    // Apparent altitude via the extended model with the observer's height (dip test, lapse 0.0065);
    // `atpress == 0` means "estimate from geopos[2]", any other value is used as given.
    let press = if atpress == 0.0 { estimate_pressure_hpa(gp[2]) } else { atpress };
    let alt_app =
        refrac_extended_core(alt_true, gp[2], press, attemp, LAPSE_RATE_INTERNAL, true).0;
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
    // Documented interface: xin[2] = (azimuth, true altitude), xout[2]. Only two values are read
    // and written (writing xout[2] would overrun callers' two-element buffers).
    let gp = unsafe { std::slice::from_raw_parts(geopos, 3) };
    let xi = unsafe { std::slice::from_raw_parts(xin, 2) };
    let xo = unsafe { std::slice::from_raw_parts_mut(xout, 2) };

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
    } else {
        xo[0] = ra * RAD2DEG;
        xo[1] = dec * RAD2DEG;
    }
}

// ---------------------------------------------------------------------------
// Rise, Set, Upper & Lower Meridian Transit (`swe_rise_trans*`)
// ---------------------------------------------------------------------------
//
// Conventions (reference behaviour, established black-box and expressed with the published
// definitions; see `parity_bench/findings/suite4_horizon.md`):
// * event selection: SE_CALC_SET > SE_CALC_RISE > SE_CALC_ITRANSIT > SE_CALC_MTRANSIT; none = rise;
// * rising/setting = true altitude of the disc centre reaching `h_ref − sd` (upper limb, default),
//   `h_ref` (SE_BIT_DISC_CENTER) or `h_ref + sd` (SE_BIT_DISC_BOTTOM). `h_ref` is the extended-model
//   true altitude of the horizon height `horhgt` (0 for `swe_rise_trans`: no dip is applied); a
//   horizon height below the sea-horizon dip selects the dip horizon unless it is lower than the
//   dip's true altitude; with SE_BIT_NO_REFRACTION `h_ref = horhgt`;
// * twilight bits (centre at −6°/−12°/−18°, astronomical > nautical > civil) apply to the Sun and to
//   fixed stars only;
// * rsmi bit 128 (documented SE_BIT_GEOCTR_NO_ECL_LAT) uses the geocentric position with zero
//   ecliptic latitude (Hindu rising); otherwise positions are topocentric. Transits are topocentric;
// * the search window follows the documented culmination rule; no event inside it -> return −2.

/// `rsmi` bit 128 as documented: `SE_BIT_GEOCTR_NO_ECL_LAT` (geocentric position, ecliptic latitude
/// ignored; component of `SE_BIT_HINDU_RISING`). Exported from `bindings` as `SE_BIT_GEOHOR`.
const SE_BIT_GEOCTR_NO_ECL_LAT: u32 = SE_BIT_GEOHOR;
const _: () = assert!(
    SE_BIT_HINDU_RISING == SE_BIT_GEOCTR_NO_ECL_LAT | SE_BIT_DISC_CENTER | SE_BIT_NO_REFRACTION
);

/// Mean geocentric distance of the Moon (km) used with `SE_BIT_FIXED_DISC_SIZE`.
const MOON_MEAN_DIST_KM: f64 = 384_400.0;

/// Radius (AU) of the disc whose limb defines rising/setting (0 = point source): Sun 696 000 km,
/// Moon 1737.4 km, planets the IAU WGCCRE 2015 mean radii (Archinal et al. 2018), main-belt asteroids
/// as in `swe_pheno_ut`. (`swe_pheno_ut` lists equatorial radii for some planets; the reference
/// rise/set limb uses the mean radii, verified black-box to < 0.01 %.)
fn rise_set_radius_au(ipl: i32) -> f64 {
    use crate::bindings::{
        SE_CERES, SE_JUNO, SE_JUPITER, SE_MARS, SE_MERCURY, SE_NEPTUNE, SE_PALLAS, SE_PLUTO,
        SE_SATURN, SE_URANUS, SE_VENUS, SE_VESTA,
    };
    let km = match u32::try_from(ipl) {
        Ok(SE_SUN) => return R_SUN_AU,
        Ok(SE_MOON) => return R_MOON_AU,
        Ok(SE_MERCURY) => 2_439.4,
        Ok(SE_VENUS) => 6_051.8,
        Ok(SE_MARS) => 3_389.5,
        Ok(SE_JUPITER) => 69_911.0,
        Ok(SE_SATURN) => 58_232.0,
        Ok(SE_URANUS) => 25_362.0,
        Ok(SE_NEPTUNE) => 24_622.0,
        Ok(SE_PLUTO) => 1_188.3,
        Ok(SE_CERES) => 469.7,
        Ok(SE_PALLAS) => 256.0,
        Ok(SE_JUNO) => 123.0,
        Ok(SE_VESTA) => 262.7,
        _ => 0.0,
    };
    km / AU_KM
}

/// Apparent semidiameter (deg) of the rising/setting limb at distance `dist_au`.
/// `fixed` (`SE_BIT_FIXED_DISC_SIZE`): Sun at 1 AU and Moon at its mean distance; others unchanged.
fn rise_set_semidiam_deg(ipl: i32, dist_au: f64, fixed: bool) -> f64 {
    let r = rise_set_radius_au(ipl);
    if r <= 0.0 {
        return 0.0;
    }
    if ipl == SE_SUN as i32 {
        let d = if fixed { 1.0 } else { dist_au };
        return if d > 0.0 { (r / d).atan() * RAD2DEG } else { 0.0 };
    }
    let d = if fixed && ipl == SE_MOON as i32 { MOON_MEAN_DIST_KM / AU_KM } else { dist_au };
    if d > 0.0 { (r / d).min(1.0).asin() * RAD2DEG } else { 0.0 }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum RiseTransEvent {
    Rise,
    Set,
    UpperTransit,
    LowerTransit,
}

impl RiseTransEvent {
    /// Event selection precedence: SET > RISE > ITRANSIT > MTRANSIT; no event bit means rising.
    fn from_rsmi(bits: u32) -> Self {
        if bits & crate::bindings::SE_CALC_SET != 0 {
            Self::Set
        } else if bits & SE_CALC_RISE != 0 {
            Self::Rise
        } else if bits & SE_CALC_ITRANSIT != 0 {
            Self::LowerTransit
        } else if bits & SE_CALC_MTRANSIT != 0 {
            Self::UpperTransit
        } else {
            Self::Rise
        }
    }
}

/// Per-call constants of a rise/set/transit search.
struct HorizonQuery {
    ipl: i32,
    /// NUL-terminated copy of the fixed-star name (re-copied per call: `swe_fixstar2_ut` may rewrite it).
    star: Option<[c_char; 80]>,
    /// Ephemeris selection bits forwarded to `swe_calc_ut` / `swe_fixstar2_ut` (apparent, of date).
    eflag: i32,
    geopos: [f64; 3],
    serr: *mut c_char,
}

impl HorizonQuery {
    /// Position of the body at `t` (UT) in the local horizon system:
    /// `(true altitude of the disc centre [deg], distance [AU], local hour angle [deg])`.
    /// `geo_no_lat` selects the geocentric position with zero ecliptic latitude (rsmi bit 128);
    /// otherwise the topocentric position for the WGS84 observer is used.
    fn sample(&self, t: f64, geo_no_lat: bool) -> Result<(f64, f64, f64), i32> {
        let snap = current_state_snapshot();
        let jd_tt = t + deltat_days(t, snap.deltat_model, self.eflag);
        let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, snap.bias_model);
        let gast = gast_hours(t, jd_tt, fd.dpsi, fd.eps_mean, snap.sidt_model);
        let armc = (gast * 15.0 + self.geopos[0]).rem_euclid(360.0) * DEG2RAD;
        let phi = self.geopos[1] * DEG2RAD;

        let iflag = if geo_no_lat { self.eflag } else { self.eflag | SEFLG_EQUATORIAL as i32 };
        let mut xx = [0.0f64; 6];
        if let Some(name) = &self.star {
            let mut buf = *name;
            let rc =
                unsafe { swe_fixstar2_ut(buf.as_mut_ptr(), t, iflag, xx.as_mut_ptr(), self.serr) };
            if rc < 0 {
                return Err(rc);
            }
            xx[2] = 1.0e9;
        } else {
            let rc = unsafe { swe_calc_ut(t, self.ipl, iflag, xx.as_mut_ptr(), self.serr) };
            if rc < 0 {
                return Err(rc);
            }
        }

        let (ra, dec, dist) = if geo_no_lat {
            // Point (lambda, beta = 0) of the true ecliptic of date, rotated to the equator.
            let eps = fd.eps_mean + fd.deps;
            let (sl, cl) = (xx[0] * DEG2RAD).sin_cos();
            let (se, ce) = eps.sin_cos();
            ((sl * ce).atan2(cl), (sl * se).clamp(-1.0, 1.0).asin(), xx[2])
        } else {
            let mut ra = xx[0] * DEG2RAD;
            let mut dec = xx[1] * DEG2RAD;
            let mut dist = xx[2];
            if dist < 1.0e6 && dist > 1e-9 {
                // Topocentric parallax for the WGS84 observer (equatorial frame of date).
                let (sr, cr) = ra.sin_cos();
                let (sd, cd) = dec.sin_cos();
                let (sp, cp) = phi.sin_cos();
                let (sl, cl) = armc.sin_cos();
                let e2 = WGS84_F * (2.0 - WGS84_F);
                let a_au = (EARTH_RADIUS_WGS84_M * 1e-3) / AU_KM;
                let n_wgs = a_au / (1.0 - e2 * sp * sp).sqrt();
                let h_au = (self.geopos[2] * 1e-3) / AU_KM;
                let rho_c = (n_wgs + h_au) * cp;
                let rho_s = (n_wgs * (1.0 - e2) + h_au) * sp;
                let dx = dist * cd * cr - rho_c * cl;
                let dy = dist * cd * sr - rho_c * sl;
                let dz = dist * sd - rho_s;
                dist = (dx * dx + dy * dy + dz * dz).sqrt();
                ra = dy.atan2(dx);
                dec = (dz / dist).clamp(-1.0, 1.0).asin();
            }
            (ra, dec, dist)
        };

        let ha = armc - ra;
        let alt = (phi.sin() * dec.sin() + phi.cos() * dec.cos() * ha.cos())
            .clamp(-1.0, 1.0)
            .asin()
            * RAD2DEG;
        Ok((alt, dist, ha * RAD2DEG))
    }
}

/// Brent (1973) minimiser of `f` on `[a, b]` (golden section + successive parabolic interpolation).
fn brent_minimize<F>(mut a: f64, mut b: f64, tol: f64, f: &mut F) -> Result<(f64, f64), i32>
where
    F: FnMut(f64) -> Result<f64, i32>,
{
    const CGOLD: f64 = 0.381_966_011_250_105_1; // (3 - sqrt 5) / 2
    let mut x = a + CGOLD * (b - a);
    let (mut w, mut v) = (x, x);
    let mut fx = f(x)?;
    let (mut fw, mut fv) = (fx, fx);
    let (mut d, mut e) = (0.0f64, 0.0f64);
    for _ in 0..60 {
        let xm = 0.5 * (a + b);
        let tol1 = tol + 4.0 * f64::EPSILON * x.abs();
        let tol2 = 2.0 * tol1;
        if (x - xm).abs() <= tol2 - 0.5 * (b - a) {
            break;
        }
        let mut golden = true;
        if e.abs() > tol1 {
            let r = (x - w) * (fx - fv);
            let q0 = (x - v) * (fx - fw);
            let mut p = (x - v) * q0 - (x - w) * r;
            let mut q = 2.0 * (q0 - r);
            if q > 0.0 {
                p = -p;
            } else {
                q = -q;
            }
            if p.abs() < (0.5 * q * e).abs() && p > q * (a - x) && p < q * (b - x) {
                e = d;
                d = p / q;
                let u = x + d;
                if u - a < tol2 || b - u < tol2 {
                    d = if xm >= x { tol1 } else { -tol1 };
                }
                golden = false;
            }
        }
        if golden {
            e = if x >= xm { a - x } else { b - x };
            d = CGOLD * e;
        }
        let u = if d.abs() >= tol1 { x + d } else if d > 0.0 { x + tol1 } else { x - tol1 };
        let fu = f(u)?;
        if fu <= fx {
            if u >= x {
                a = x;
            } else {
                b = x;
            }
            v = w;
            fv = fw;
            w = x;
            fw = fx;
            x = u;
            fx = fu;
        } else {
            if u < x {
                a = u;
            } else {
                b = u;
            }
            if fu <= fw || w == x {
                v = w;
                fv = fw;
                w = u;
                fw = fu;
            } else if fu <= fv || v == x || v == w {
                v = u;
                fv = fu;
            }
        }
    }
    Ok((x, fx))
}

/// Brent–Dekker root of `f` on `[a, b]`, given `fa = f(a)` and `fb = f(b)` of opposite sign.
fn brent_zero<F>(
    mut a: f64,
    mut b: f64,
    mut fa: f64,
    mut fb: f64,
    tol: f64,
    f: &mut F,
) -> Result<f64, i32>
where
    F: FnMut(f64) -> Result<f64, i32>,
{
    if fa == 0.0 {
        return Ok(a);
    }
    if fb == 0.0 {
        return Ok(b);
    }
    let (mut c, mut fc) = (a, fa);
    let mut d = b - a;
    let mut e = d;
    for _ in 0..100 {
        if (fb > 0.0) == (fc > 0.0) {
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
        let tol1 = 2.0 * f64::EPSILON * b.abs() + 0.5 * tol;
        let xm = 0.5 * (c - b);
        if xm.abs() <= tol1 || fb == 0.0 {
            return Ok(b);
        }
        if e.abs() >= tol1 && fa.abs() > fb.abs() {
            let s = fb / fa;
            let (mut p, mut q) = if a == c {
                (2.0 * xm * s, 1.0 - s)
            } else {
                let q0 = fa / fc;
                let r = fb / fc;
                (
                    s * (2.0 * xm * q0 * (q0 - r) - (b - a) * (r - 1.0)),
                    (q0 - 1.0) * (r - 1.0) * (s - 1.0),
                )
            };
            if p > 0.0 {
                q = -q;
            } else {
                p = -p;
            }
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
        fb = f(b)?;
    }
    Ok(b)
}

/// Next rising (`rising`) or setting after `t0` of a body with `g(t) = altitude − target`.
///
/// Documented window: a rising is returned only if it occurs before the next upper culmination
/// (body below the horizon at `t0`) or between the next lower and the following upper culmination
/// (body above at `t0`); setting mirrors this with the culminations exchanged. Culminations are the
/// true altitude extrema (not the meridian transits). Without an event in the window the body is
/// circumpolar for this cycle: `Ok(None)` (return code −2).
fn search_rise_set<F>(t0: f64, rising: bool, mut g: F) -> Result<Option<f64>, i32>
where
    F: FnMut(f64) -> Result<f64, i32>,
{
    /// Sampling step (d): 12 samples per diurnal cycle; extrema between samples are refined.
    const STEP: f64 = 1.0 / 12.0;
    /// First sample (d): resolves the local slope at `t0`.
    const PROBE: f64 = 1.0e-3;
    /// Search span (d): a full lower + upper culmination cycle of the slowest (lunar) day.
    const MAX_SPAN: f64 = 2.5;
    const TOL_ROOT: f64 = 1.0e-9;
    const TOL_EXTREMUM: f64 = 1.0e-6;

    // h(τ) = ±g(t0 + τ): the wanted event is always an upward zero crossing of h, and the window
    // ends at the first maximum of h after h has been negative.
    let sgn = if rising { 1.0 } else { -1.0 };
    let mut h = |tau: f64| -> Result<f64, i32> { Ok(sgn * g(t0 + tau)?) };

    let h0 = h(0.0)?;
    let mut below = h0 < 0.0;
    let (mut ta, mut ha) = (f64::NAN, f64::NAN);
    let (mut tb, mut hb) = (0.0f64, h0);
    let mut tau = PROBE;
    loop {
        let hc = h(tau)?;
        if below {
            if hc >= 0.0 {
                return Ok(Some(t0 + brent_zero(tb, tau, hb, hc, TOL_ROOT, &mut h)?));
            }
            if hb > ha && hb >= hc {
                // Culmination (maximum of h) with every sample below: grazing check, then the window
                // closes. Here ha < hb < 0.
                let (tm, neg_hm) =
                    brent_minimize(ta, tau, TOL_EXTREMUM, &mut |x: f64| Ok(-h(x)?))?;
                let hm = -neg_hm;
                if hm > 0.0 {
                    return Ok(Some(t0 + brent_zero(ta, tm, ha, hm, TOL_ROOT, &mut h)?));
                }
                return Ok(None);
            }
        } else if hc < 0.0 {
            // The opposite event happened; the wanted crossing follows the coming minimum of h.
            below = true;
        } else if hb < ha && hb <= hc {
            // Minimum of h with every sample at/above zero: grazing check, else circumpolar.
            let (tm, hm) = brent_minimize(ta, tau, TOL_EXTREMUM, &mut h)?;
            if hm < 0.0 {
                return Ok(Some(t0 + brent_zero(tm, tau, hm, hc, TOL_ROOT, &mut h)?));
            }
            return Ok(None);
        }
        ta = tb;
        ha = hb;
        tb = tau;
        hb = hc;
        if tau >= MAX_SPAN {
            return Ok(None);
        }
        tau = if tau < STEP { STEP } else { tau + STEP };
    }
}

/// Next meridian transit after `t0`. `ha(t)` is the hour-angle residual wrapped to [−180°, 180°),
/// increasing by about `rate` °/day and vanishing at the event.
fn search_transit<F>(t0: f64, rate: f64, mut ha: F) -> Result<Option<f64>, i32>
where
    F: FnMut(f64) -> Result<f64, i32>,
{
    const TOL_ROOT: f64 = 1.0e-9;
    /// Half width (d) of the bracket around the rate-predicted transit.
    const HALF_BRACKET: f64 = 0.05;
    // Upward zero crossing that is not the ±180° wrap jump.
    let valid = |fa: f64, fb: f64| fa < 0.0 && fb >= 0.0 && fb - fa < 90.0;
    let mut h = |tau: f64| ha(t0 + tau);

    let f0 = h(0.0)?;
    let tp = (-f0).rem_euclid(360.0) / rate;
    let lo = (tp - HALF_BRACKET).max(0.0);
    let hi = tp + HALF_BRACKET;
    let flo = if lo == 0.0 { f0 } else { h(lo)? };
    let fhi = h(hi)?;
    if valid(flo, fhi) {
        return Ok(Some(t0 + brent_zero(lo, hi, flo, fhi, TOL_ROOT, &mut h)?));
    }
    // Fallback scan for bodies whose hour angle rate departs from the prediction.
    const STEP: f64 = 0.02;
    let (mut ta, mut fa) = (0.0f64, f0);
    while ta < 1.5 {
        let tb = ta + STEP;
        let fb = h(tb)?;
        if valid(fa, fb) {
            return Ok(Some(t0 + brent_zero(ta, tb, fa, fb, TOL_ROOT, &mut h)?));
        }
        ta = tb;
        fa = fb;
    }
    Ok(None)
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

    let bits = rsmi as u32;
    let event = RiseTransEvent::from_rsmi(bits);
    let star = if !starname.is_null() && unsafe { *starname != 0 } {
        let mut buf = [0 as c_char; 80];
        for (i, slot) in buf.iter_mut().take(79).enumerate() {
            let ch = unsafe { *starname.add(i) };
            if ch == 0 {
                break;
            }
            *slot = ch;
        }
        Some(buf)
    } else {
        None
    };
    let has_star = star.is_some();
    let eflag = ((epheflag as u32)
        & !(SEFLG_SIDEREAL
            | SEFLG_RADIANS
            | SEFLG_TRUEPOS
            | SEFLG_XYZ
            | SEFLG_TOPOCTR
            | SEFLG_HELCTR
            | SEFLG_BARYCTR
            | SEFLG_J2000
            | SEFLG_NONUT
            | SEFLG_EQUATORIAL
            | SEFLG_SPEED)) as i32;
    let query = HorizonQuery { ipl, star, eflag, geopos: gp, serr };

    let found = match event {
        RiseTransEvent::UpperTransit | RiseTransEvent::LowerTransit => {
            let offset = if event == RiseTransEvent::LowerTransit { 180.0 } else { 0.0 };
            // Mean hour-angle rate (°/day) used only to predict the bracket.
            let rate = if !has_star && ipl == SE_MOON as i32 { 347.8 } else { 360.0 };
            search_transit(tjd_ut, rate, |t| {
                let (_, _, ha) = query.sample(t, false)?;
                Ok(unwrap_deg_diff(ha, offset))
            })
        }
        RiseTransEvent::Rise | RiseTransEvent::Set => {
            let geo_no_lat = bits & SE_BIT_GEOCTR_NO_ECL_LAT != 0;
            let fixed_disc = bits & SE_BIT_FIXED_DISC_SIZE != 0;
            let twilight = if has_star || ipl == SE_SUN as i32 {
                if bits & SE_BIT_ASTRO_TWILIGHT != 0 {
                    Some(-18.0)
                } else if bits & SE_BIT_NAUTIC_TWILIGHT != 0 {
                    Some(-12.0)
                } else if bits & SE_BIT_CIVIL_TWILIGHT != 0 {
                    Some(-6.0)
                } else {
                    None
                }
            } else {
                None
            };
            // `h_ref`: true altitude of the reference point; `limb`: −1 upper limb, 0 centre, +1 bottom.
            let (h_ref, limb) = match twilight {
                Some(h) => (h, 0.0),
                None => {
                    let h_ref = if bits & SE_BIT_NO_REFRACTION != 0 {
                        horhgt
                    } else {
                        let press =
                            if atpress == 0.0 { estimate_pressure_hpa(gp[2]) } else { atpress };
                        let dip = dip_of_horizon_deg(gp[2], press, attemp, LAPSE_RATE_INTERNAL);
                        let true_alt = |a: f64| a - refr_ext_app_to_true_deg(a, press, attemp);
                        if horhgt >= dip { true_alt(horhgt) } else { horhgt.min(true_alt(dip)) }
                    };
                    let limb = if has_star || bits & SE_BIT_DISC_CENTER != 0 {
                        0.0
                    } else if bits & SE_BIT_DISC_BOTTOM != 0 {
                        1.0
                    } else {
                        -1.0
                    };
                    (h_ref, limb)
                }
            };
            search_rise_set(tjd_ut, event == RiseTransEvent::Rise, |t| {
                let (alt, dist, _) = query.sample(t, geo_no_lat)?;
                let sd = if limb != 0.0 { rise_set_semidiam_deg(ipl, dist, fixed_disc) } else { 0.0 };
                Ok(alt - (h_ref + limb * sd))
            })
        }
    };

    match found {
        Ok(Some(t)) => {
            unsafe { *tret = t };
            0
        }
        Ok(None) => {
            unsafe { *tret = 0.0 };
            write_c_err(serr, "rise or set not found: body circumpolar during the search window");
            -2
        }
        Err(rc) => {
            unsafe { *tret = 0.0 };
            rc
        }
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
