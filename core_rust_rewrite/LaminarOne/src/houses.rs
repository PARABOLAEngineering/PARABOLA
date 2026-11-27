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

/// Bennett (1982) Eq. (4) atmospheric refraction helper (in degrees) for `swe_refrac_extended`.
#[inline]
fn bennett_ext_app_to_true_deg(alt_app: f64, atpress: f64, attemp: f64) -> f64 {
    if alt_app <= -5.0 || alt_app >= 90.0 {
        return 0.0;
    }
    let r0 = if alt_app >= 18.0 {
        0.97 / (alt_app * DEG2RAD).tan()
    } else {
        let arg = (alt_app + 7.31 / (alt_app + 4.4)) * DEG2RAD;
        let r_base = 1.0 / arg.tan();
        let r_low = r_base - 0.06 * ((14.7 * r_base + 13.0) * DEG2RAD).sin();
        if alt_app > 15.0 {
            let w = (alt_app - 15.0) / 3.0;
            let r_hi = 0.97 / (alt_app * DEG2RAD).tan();
            r_low * (1.0 - w) + r_hi * w
        } else {
            r_low
        }
    };
    let pt_ben = ((atpress - 80.0) / 930.0) / (1.0 + 0.000_08 * (r0 + 39.0) * (attemp - 10.0));
    (r0 * pt_ben) / 60.0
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
    _lapse_rate: f64,
    calc_flag: c_int,
    dret: *mut f64,
) -> f64 {
    let dip = if geoalt > 0.0 {
        -(EARTH_RADIUS_DIP_M / (EARTH_RADIUS_DIP_M + geoalt))
            .clamp(-1.0, 1.0)
            .acos()
            * RAD2DEG
    } else {
        0.0
    };
    let h_min_true = dip - bennett_ext_app_to_true_deg(dip, atpress, attemp);
    let (alt_true, alt_app) = if calc_flag == SE_TRUE_TO_APP as i32 {
        if in_alt < h_min_true || in_alt >= 90.0 {
            (in_alt, in_alt)
        } else {
            let mut app = in_alt;
            for _ in 0..6 {
                app = in_alt + bennett_ext_app_to_true_deg(app, atpress, attemp);
            }
            (in_alt, app)
        }
    } else if in_alt <= dip || in_alt >= 90.0 {
        (in_alt, in_alt)
    } else {
        let refr_deg = bennett_ext_app_to_true_deg(in_alt, atpress, attemp);
        (in_alt - refr_deg, in_alt)
    };
    let refr = alt_app - alt_true;
    if !dret.is_null() {
        let out = unsafe { std::slice::from_raw_parts_mut(dret, 4) };
        out[0] = alt_true;
        out[1] = alt_app;
        out[2] = refr;
        out[3] = dip;
    }
    if calc_flag == SE_TRUE_TO_APP as i32 { alt_app } else { alt_true }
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
    let alt_app = if atpress > 0.0 {
        unsafe { swe_refrac(alt_true, atpress, attemp, SE_TRUE_TO_APP as i32) }
    } else {
        alt_true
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
        | SEFLG_EQUATORIAL;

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

    let sd_deg = if !has_star && ipl == SE_SUN as i32 && dist > 1e-6 {
        (R_SUN_AU / dist).atan() * RAD2DEG
    } else if !has_star && ipl == SE_MOON as i32 && dist > 1e-6 {
        (R_MOON_AU / dist).clamp(-1.0, 1.0).asin() * RAD2DEG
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
    let hor_dip = if !geo_hor && gp[2] > 0.0 && horhgt == 0.0 {
        -(EARTH_RADIUS_DIP_M / (EARTH_RADIUS_DIP_M + gp[2]))
            .clamp(-1.0, 1.0)
            .acos()
            * RAD2DEG
    } else {
        0.0
    };
    let hor_eff = horhgt + hor_dip;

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

        let target_alt = if (bits & SE_BIT_CIVIL_TWILIGHT) != 0 {
            -6.0
        } else if (bits & SE_BIT_NAUTIC_TWILIGHT) != 0 {
            -12.0
        } else if (bits & SE_BIT_ASTRO_TWILIGHT) != 0 {
            -18.0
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
                hor_eff - bennett_ext_app_to_true_deg(hor_eff, eff_press, attemp)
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
