//! High-precision USNO Circular 179 astronomical reductions, nodes/apogees,
//! fixed stars, physical phenomena, and Besselian/Danjon eclipses (Apache-2.0).

#![allow(clippy::excessive_precision)]
#![allow(clippy::too_many_arguments)]

use std::ffi::CStr;
use std::os::raw::{c_char, c_int};
use std::ptr;
use std::sync::atomic::Ordering;

use crate::bindings::{
    SEFLG_BARYCTR, SEFLG_EQUATORIAL, SEFLG_HELCTR, SEFLG_ICRS, SEFLG_J2000, SEFLG_JPLEPH,
    SEFLG_JPLHOR, SEFLG_JPLHOR_APPROX, SEFLG_EPHE_FLAGS, SEFLG_MOSEPH_LEGACY_BIT,
    normalize_ephe_flag, SEFLG_NOABERR, SEFLG_NOGDEFL, SEFLG_NONUT,
    SEFLG_RADIANS, SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH, SEFLG_TOPOCTR, SEFLG_TRUEPOS,
    SEFLG_XYZ, SE_AST_OFFSET, SE_CERES, SE_CHIRON, SE_NPLANETS, SE_NODBIT_MEAN,
    SE_EARTH, SE_ECL_NUT, SE_INTP_APOG, SE_INTP_PERG, SE_JUPITER,
    SE_JUNO, SE_MARS,
    SE_MEAN_APOG, SE_MEAN_NODE, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_NODBIT_FOPOINT,
    SE_NODBIT_OSCU_BAR, SE_OSCU_APOG, SE_PALLAS, SE_PHOLUS, SE_PLUTO, SE_SATURN, SE_SUN,
    SE_TRUE_NODE, SE_URANUS, SE_VENUS, SE_VESTA,
    SE_SIDBIT_ECL_DATE, SE_SIDBIT_NO_PREC_OFFSET,
};
use crate::blob::{ensure_auto_mounted, mounted_blob};
use crate::cache::{
    config_key, current_state_snapshot, get_or_eval_frame, lookup_pos, record_pos_miss_and_store,
    PosKey, PosVal, FRAME_HITS, FRAME_MISSES,
};
use crate::frames::{
    ayanamsha_name, cart_to_sph_rad, cart_to_sph_vel, compute_nutation_rad, cross3, mat3_apply,
    mat3_identity, mat3_mul, mat3_transpose, normalize3, rot_x, rot_z, sidereal_ecliptic_info,
    DAYS_PER_JULIAN_CENTURY,
    DEG2RAD, RAD2DEG,
};
use crate::spk::{active_ephe_num, eval_body_ssb_icrs, eval_earth_moon_system, eval_moon_geo_offset};
use crate::time::{
    deltat_days, deltat_sec_with_model, gast_hours, interpolate_eop, julday, revjul, tt_to_tdb,
    ASEC2RAD, J2000, SEC_PER_DAY,
};

pub const C_AUD: f64 = 173.144_632_674_240_34;
pub(crate) const GM_SUN_AU3_D2: f64 = 2.959_122_082_855_911e-4;
const GM_EARTH_MOON_AU3_D2: f64 = 8.997_011_390_2e-10;
/// legacy engine `EARTH_MOON_MRAT` (AA 2006, K7).
pub(crate) const EARTH_MOON_MRAT: f64 = 1.0 / 0.012_300_038_3;
pub(crate) const TWO_GM_SUN_OVER_C2: f64 = 1.974_125_743_36e-8;
const TWO_GM_JUP_OVER_C2: f64 = TWO_GM_SUN_OVER_C2 / 1047.3486;
const TWO_GM_SAT_OVER_C2: f64 = TWO_GM_SUN_OVER_C2 / 3497.898;
pub(crate) const AU_KM: f64 = 149_597_870.7;
const WGS84_A_AU: f64 = 6_378.137 / AU_KM;
const WGS84_F: f64 = 1.0 / 298.257_223_563;
const OMEGA_EARTH_RAD_D: f64 = 7.292_115_146_706_979e-5 * SEC_PER_DAY;
const ANALYTICAL_NODE_MIN_JD: f64 = -3_100_015.5;
const ANALYTICAL_NODE_MAX_JD: f64 = 8_000_016.5;

#[inline]
pub(crate) fn write_c_err(serr: *mut c_char, msg: &str) {
    if serr.is_null() {
        return;
    }
    let b = msg.as_bytes();
    let n = b.len().min(255);
    unsafe {
        ptr::copy_nonoverlapping(b.as_ptr() as *const c_char, serr, n);
        *serr.add(n) = 0;
    }
}

#[inline]
fn dot3(a: [f64; 3], b: [f64; 3]) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

#[inline]
fn sub3(a: [f64; 3], b: [f64; 3]) -> [f64; 3] {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}

#[inline]
fn add3(a: [f64; 3], b: [f64; 3]) -> [f64; 3] {
    [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
}

#[inline]
fn scale3(a: [f64; 3], s: f64) -> [f64; 3] {
    [a[0] * s, a[1] * s, a[2] * s]
}

#[inline]
fn norm3(a: [f64; 3]) -> f64 {
    dot3(a, a).sqrt()
}

/// Topocentric WGS84 site position and velocity in ICRS (AU, AU/day).
fn site_icrs_au(jd_ut: f64, jd_tt: f64, snap: crate::cache::CachedStateSnapshot) -> ([f64; 3], [f64; 3]) {
    let [lon_deg, lat_deg, elev_m] = snap.topo();
    let phi = lat_deg * DEG2RAD;
    let lam = lon_deg * DEG2RAD;
    let (sp, cp) = phi.sin_cos();
    let (sl, cl) = lam.sin_cos();
    let e2 = WGS84_F * (2.0 - WGS84_F);
    let n_wgs = WGS84_A_AU / (1.0 - e2 * sp * sp).sqrt();
    let h_au = (elev_m * 1e-3) / AU_KM;
    let rho_c = (n_wgs + h_au) * cp;
    let rho_s = (n_wgs * (1.0 - e2) + h_au) * sp;
    let r_itrs = [rho_c * cl, rho_c * sl, rho_s];

    // Polar motion from USNO EOP if within range
    let (xp, yp, ut1_ut_sec) = if let Some((x, y, _)) = interpolate_eop(jd_ut) {
        (x * ASEC2RAD, y * ASEC2RAD, 0.0)
    } else {
        (0.0, 0.0, 0.0)
    };
    let _ = ut1_ut_sec;
    // ITRS -> TIRS: R_y(-xp) * R_x(-yp) * r_itrs
    let r_tirs = [
        r_itrs[0] + xp * r_itrs[2],
        r_itrs[1] - yp * r_itrs[2],
        -xp * r_itrs[0] + yp * r_itrs[1] + r_itrs[2],
    ];
    let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, snap.bias_model);
    let gast = gast_hours(jd_ut, jd_tt, fd.dpsi, fd.eps_mean, snap.sidt_model)
        * (std::f64::consts::TAU / 24.0);
    let (sg, cg) = gast.sin_cos();
    // TIRS -> True Equator/Equinox of Date via GAST rotation around Z
    let r_true_date = [
        cg * r_tirs[0] - sg * r_tirs[1],
        sg * r_tirs[0] + cg * r_tirs[1],
        r_tirs[2],
    ];
    // True Equator/Equinox of Date -> ICRS via transpose of N*P*B
    let npb = mat3_mul(&fd.nut, &fd.pb);
    let r_icrs = mat3_apply(&mat3_transpose(&npb), r_true_date);
    let omega_icrs = mat3_apply(&mat3_transpose(&npb), [0.0, 0.0, OMEGA_EARTH_RAD_D]);
    let v_icrs = cross3(omega_icrs, r_icrs);
    (r_icrs, v_icrs)
}

/// Gravitational 1PN light deflection around a massive body `(body_p, factor = 2GM/c^2)` in ICRS.
#[inline]
pub(crate) fn apply_deflection(u: [f64; 3], q_vec: [f64; 3], e_vec: [f64; 3], factor: f64) -> [f64; 3] {
    let q_mag = norm3(q_vec);
    let e_mag = norm3(e_vec);
    if q_mag < 1e-8 || e_mag < 1e-8 {
        return u;
    }
    let q = scale3(q_vec, 1.0 / q_mag);
    let e = scale3(e_vec, 1.0 / e_mag);
    let q_dot_e = dot3(q, e);
    let denom = 1.0 + q_dot_e;
    if denom < 1e-10 {
        return u;
    }
    let u_dot_q = dot3(u, q);
    let u_dot_e = dot3(u, e);
    // Inside the apparent solar disk the reference replaces the point mass
    // by the fraction of the solar mass enclosed within the photon's impact
    // parameter (Stix solar model; see Appendix A of the official manual).
    // Outside the disk this is identically 1.
    let sin_a = (1.0 - u_dot_e * u_dot_e).max(0.0).sqrt();
    let sin_sunr = NODAPS_SUN_RADIUS / e_mag;
    let meff = if sin_a < sin_sunr {
        nodaps_meff(sin_a / sin_sunr)
    } else {
        1.0
    };
    if meff <= 0.0 {
        return u;
    }
    let fac = factor * meff / (e_mag * denom);
    let du = sub3(scale3(e, u_dot_q), scale3(q, u_dot_e));
    normalize3(add3(u, scale3(du, fac)))
}

/// Exact special-relativistic Lorentz stellar/planetary aberration.
#[inline]
pub(crate) fn apply_aberration(u: [f64; 3], v_obs: [f64; 3]) -> [f64; 3] {
    let beta = scale3(v_obs, 1.0 / C_AUD);
    let b2 = dot3(beta, beta);
    if b2 < 1e-24 {
        return u;
    }
    let inv_gamma = (1.0 - b2).max(0.0).sqrt();
    let u_dot_b = dot3(u, beta);
    let c1 = inv_gamma;
    let c2 = 1.0 + u_dot_b / (1.0 + inv_gamma);
    let inv_d = 1.0 / (1.0 + u_dot_b);
    let raw = add3(scale3(u, c1), scale3(beta, c2));
    normalize3(scale3(raw, inv_d))
}

/// Bodies whose heliocentric positions include the solar-barycentric
/// aberration term in Swiss Ephemeris 3: planets, Moon, Earth, asteroids and
/// Centaurs. Fictitious bodies, lunar points and the Sun itself do not.
#[inline]
fn helio_aberration_body(ipl: i32) -> bool {
    matches!(ipl as u32, 1..=9 | 14 | 15..=22) || ipl >= SE_AST_OFFSET as i32
}

/// Compute target ICRS apparent direction vector and scalar distance `(vec_au, src_flag)` at `(jd_ut, jd_tt)`.
fn compute_icrs_apparent_vector(
    jd_ut: f64,
    jd_tt: f64,
    ipl: i32,
    iflag: i32,
    snap: crate::cache::CachedStateSnapshot,
) -> Result<([f64; 3], u32), String> {
    let t_obs = tt_to_tdb(jd_tt);
    let flag_u = iflag as u32;
    let default_src = if (flag_u & SEFLG_JPLEPH) != 0 && (flag_u & SEFLG_SWIEPH) == 0 {
        SEFLG_JPLEPH
    } else {
        SEFLG_SWIEPH
    };
    let is_truepos = (flag_u & SEFLG_TRUEPOS) != 0;
    let is_helio = (flag_u & SEFLG_HELCTR) != 0;
    let is_bary = (flag_u & SEFLG_BARYCTR) != 0;
    let is_topo = (flag_u & SEFLG_TOPOCTR) != 0 && !is_helio && !is_bary;
    let no_gdefl = is_truepos || is_helio || is_bary || (flag_u & SEFLG_NOGDEFL) != 0;
    let no_aberr = is_truepos
        || is_bary
        || (is_helio && !helio_aberration_body(ipl))
        || (flag_u & SEFLG_NOABERR) != 0;

    if (is_helio && (ipl as u32) == SE_SUN) || (!is_helio && !is_bary && (ipl as u32) == SE_EARTH) {
        return Ok(([0.0; 3], default_src));
    }

    // Special zero-cancellation fast path for Geocentric/Topocentric Moon
    if (ipl as u32) == SE_MOON && !is_helio && !is_bary {
        let (ep0, ev0, _mp0, _mv0, gp0, _gv0, src) = eval_earth_moon_system(t_obs, iflag)?;
        let (site_p, site_v) = if is_topo {
            site_icrs_au(jd_ut, jd_tt, snap)
        } else {
            ([0.0; 3], [0.0; 3])
        };
        let obs_v = add3(ev0, site_v);
        let sun_p_opt = if !is_truepos || !no_gdefl {
            eval_body_ssb_icrs(SE_SUN as i32, t_obs, iflag).map(|x| x.0).ok()
        } else {
            None
        };
        let mut r = sub3(gp0, site_p);
        if !is_truepos {
            let a_earth = if let Some(sp) = sun_p_opt {
                let r_es = sub3(ep0, sp);
                let r_es_mag = norm3(r_es);
                if r_es_mag > 1e-6 {
                    scale3(r_es, -GM_SUN_AU3_D2 / r_es_mag.powi(3))
                } else {
                    [0.0; 3]
                }
            } else {
                [0.0; 3]
            };
            let mut tau = norm3(r) / C_AUD;
            for _ in 0..3 {
                let (gp_ret, _, _) = eval_moon_geo_offset(t_obs, -tau, iflag)?;
                let g_ret = add3(
                    sub3(gp_ret, site_p),
                    add3(scale3(ev0, -tau), scale3(a_earth, 0.5 * tau * tau)),
                );
                r = g_ret;
                tau = norm3(r) / C_AUD;
            }
        }
        let d = norm3(r);
        let mut u = normalize3(r);
        if !no_gdefl {
            if let Some(sp) = sun_p_opt {
                let obs_p = add3(ep0, site_p);
                let moon_p = add3(obs_p, r);
                u = apply_deflection(u, sub3(moon_p, sp), sub3(obs_p, sp), TWO_GM_SUN_OVER_C2);
            }
        }
        if !no_aberr {
            u = apply_aberration(u, obs_v);
        }
        return Ok((scale3(u, d), src));
    }

    // General observer SSB state
    let (obs_p, obs_v, obs_src) = if is_bary {
        ([0.0; 3], [0.0; 3], SEFLG_SWIEPH)
    } else if is_helio {
        eval_body_ssb_icrs(SE_SUN as i32, t_obs, iflag)?
    } else {
        let (ep, ev, src) = eval_body_ssb_icrs(SE_EARTH as i32, t_obs, iflag)?;
        if is_topo {
            let (sp, sv) = site_icrs_au(jd_ut, jd_tt, snap);
            (add3(ep, sp), add3(ev, sv), src)
        } else {
            (ep, ev, src)
        }
    };

    let (mut bp, _bv0, mut src) = eval_body_ssb_icrs(ipl, t_obs, iflag)?;
    let mut r = sub3(bp, obs_p);
    let mut d = norm3(r);

    let sun_p = if !is_truepos || !no_gdefl {
        eval_body_ssb_icrs(SE_SUN as i32, t_obs, iflag).map(|x| x.0).ok()
    } else {
        None
    };

    if !is_truepos {
        let max_iter = if (ipl as u32) == SE_MOON { 4 } else { 3 };
        let mut tau = d / C_AUD;
        for _ in 0..max_iter {
            let (bp2, _bv2, s2) = eval_body_ssb_icrs(ipl, t_obs - tau, iflag)?;
            bp = bp2;
            src = s2;
            r = sub3(bp, obs_p);
            d = norm3(r);
            let shapiro = if let Some(sp) = sun_p {
                if (ipl as u32) != SE_SUN && !is_helio && !is_bary {
                    let re = norm3(sub3(obs_p, sp));
                    let rb = norm3(sub3(bp, sp));
                    let num = re + rb + d;
                    let den = (re + rb - d).max(1e-9);
                    (TWO_GM_SUN_OVER_C2 / C_AUD) * (num / den).ln()
                } else {
                    0.0
                }
            } else {
                0.0
            };
            let new_tau = d / C_AUD + shapiro;
            if (new_tau - tau).abs() < 1e-12 {
                break;
            }
            tau = new_tau;
        }
    }

    let mut u = normalize3(r);
    if !no_gdefl {
        if (ipl as u32) != SE_SUN {
            if let Some(sp) = sun_p {
                u = apply_deflection(u, sub3(bp, sp), sub3(obs_p, sp), TWO_GM_SUN_OVER_C2);
            }
        }
        // Weak Jupiter + Saturn 1PN deflection for outer precision
        if (ipl as u32) != SE_SUN {
            if let Ok((jp, _, _)) = eval_body_ssb_icrs(SE_JUPITER as i32, t_obs, iflag) {
                if (ipl as u32) != SE_JUPITER {
                    u = apply_deflection(u, sub3(bp, jp), sub3(obs_p, jp), TWO_GM_JUP_OVER_C2);
                }
            }
            if let Ok((satp, _, _)) = eval_body_ssb_icrs(SE_SATURN as i32, t_obs, iflag) {
                if (ipl as u32) != SE_SATURN {
                    u = apply_deflection(u, sub3(bp, satp), sub3(obs_p, satp), TWO_GM_SAT_OVER_C2);
                }
            }
        }
    }
    if !no_aberr {
        u = apply_aberration(u, obs_v);
    }

    let _ = obs_src;
    Ok((scale3(u, d), src))
}

/// Forward-mode automatic-differentiation dual number used to differentiate
/// the light-deflection and aberration direction maps exactly along a time
/// tangent (value + d/dt).
#[derive(Clone, Copy, Default)]
struct Dual {
    v: f64,
    d: f64,
}

impl Dual {
    #[inline]
    fn new(v: f64) -> Self {
        Self { v, d: 0.0 }
    }
    #[inline]
    fn pair(v: f64, d: f64) -> Self {
        Self { v, d }
    }
    #[inline]
    fn sqrt(self) -> Self {
        let s = self.v.sqrt();
        let d = if s > 0.0 { self.d / (2.0 * s) } else { 0.0 };
        Self { v: s, d }
    }
    #[inline]
    fn recip(self) -> Self {
        let inv = 1.0 / self.v;
        Self {
            v: inv,
            d: -self.d * inv * inv,
        }
    }
}

impl std::ops::Add for Dual {
    type Output = Self;
    #[inline]
    fn add(self, o: Self) -> Self {
        Self::pair(self.v + o.v, self.d + o.d)
    }
}
impl std::ops::Sub for Dual {
    type Output = Self;
    #[inline]
    fn sub(self, o: Self) -> Self {
        Self::pair(self.v - o.v, self.d - o.d)
    }
}
impl std::ops::Mul for Dual {
    type Output = Self;
    #[inline]
    fn mul(self, o: Self) -> Self {
        Self::pair(self.v * o.v, self.v * o.d + self.d * o.v)
    }
}
impl std::ops::Div for Dual {
    type Output = Self;
    #[inline]
    fn div(self, o: Self) -> Self {
        let inv = 1.0 / o.v;
        let v = self.v * inv;
        Self::pair(v, (self.d - v * o.d) * inv)
    }
}
impl std::ops::Neg for Dual {
    type Output = Self;
    #[inline]
    fn neg(self) -> Self {
        Self::pair(-self.v, -self.d)
    }
}

#[inline]
fn d3_add(a: [Dual; 3], b: [Dual; 3]) -> [Dual; 3] {
    [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
}
#[inline]
fn d3_sub(a: [Dual; 3], b: [Dual; 3]) -> [Dual; 3] {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}
#[inline]
fn d3_scale(a: [Dual; 3], s: Dual) -> [Dual; 3] {
    [a[0] * s, a[1] * s, a[2] * s]
}
#[inline]
fn d3_dot(a: [Dual; 3], b: [Dual; 3]) -> Dual {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
#[inline]
fn d3_norm(a: [Dual; 3]) -> Dual {
    d3_dot(a, a).sqrt()
}
#[inline]
fn d3_normalize(a: [Dual; 3]) -> [Dual; 3] {
    let n = d3_norm(a);
    d3_scale(a, n.recip())
}
#[inline]
fn d3_from_pair(v: [f64; 3], d: [f64; 3]) -> [Dual; 3] {
    [
        Dual::pair(v[0], d[0]),
        Dual::pair(v[1], d[1]),
        Dual::pair(v[2], d[2]),
    ]
}
#[inline]
fn d3_values(a: [Dual; 3]) -> [f64; 3] {
    [a[0].v, a[1].v, a[2].v]
}
#[inline]
fn d3_derivs(a: [Dual; 3]) -> [f64; 3] {
    [a[0].d, a[1].d, a[2].d]
}

/// Differentiates `apply_deflection` along `(u_dot, q_dot, e_dot)`.
fn apply_deflection_der(
    u: [f64; 3],
    u_dot: [f64; 3],
    q_vec: [f64; 3],
    q_dot: [f64; 3],
    e_vec: [f64; 3],
    e_dot: [f64; 3],
    factor: f64,
) -> ([f64; 3], [f64; 3]) {
    let u = d3_from_pair(u, u_dot);
    let q_vec = d3_from_pair(q_vec, q_dot);
    let e_vec = d3_from_pair(e_vec, e_dot);
    let q_mag = d3_norm(q_vec);
    let e_mag = d3_norm(e_vec);
    if q_mag.v < 1e-8 || e_mag.v < 1e-8 {
        return (d3_values(u), d3_derivs(u));
    }
    let q = d3_scale(q_vec, q_mag.recip());
    let e = d3_scale(e_vec, e_mag.recip());
    let q_dot_e = d3_dot(q, e);
    let denom = Dual::new(1.0) + q_dot_e;
    if denom.v < 1e-10 {
        return (d3_values(u), d3_derivs(u));
    }
    let u_dot_q = d3_dot(u, q);
    let u_dot_e = d3_dot(u, e);
    let sin_a = (Dual::new(1.0) - u_dot_e * u_dot_e).sqrt();
    let r = sin_a * e_mag * Dual::new(1.0 / NODAPS_SUN_RADIUS);
    let meff = if sin_a.v < NODAPS_SUN_RADIUS / e_mag.v {
        let (m, dm_dr) = nodaps_meff_slope(r.v);
        Dual::pair(m, dm_dr * r.d)
    } else {
        Dual::new(1.0)
    };
    if meff.v <= 0.0 {
        return (d3_values(u), d3_derivs(u));
    }
    let fac = Dual::new(factor) * meff / (e_mag * denom);
    let du = d3_sub(d3_scale(e, u_dot_q), d3_scale(q, u_dot_e));
    let out = d3_normalize(d3_add(u, d3_scale(du, fac)));
    (d3_values(out), d3_derivs(out))
}

/// Differentiates `apply_aberration` along the observer velocity derivative
/// `v_obs_dot` (the observer acceleration used in the reference reduction).
fn apply_aberration_der(
    u: [f64; 3],
    u_dot: [f64; 3],
    v_obs: [f64; 3],
    v_obs_dot: [f64; 3],
) -> ([f64; 3], [f64; 3]) {
    let u = d3_from_pair(u, u_dot);
    let beta = d3_scale(d3_from_pair(v_obs, v_obs_dot), Dual::new(1.0 / C_AUD));
    let b2 = d3_dot(beta, beta);
    if b2.v < 1e-24 {
        return (d3_values(u), d3_derivs(u));
    }
    let inv_gamma = (Dual::new(1.0) - b2).sqrt();
    let u_dot_b = d3_dot(u, beta);
    let c1 = inv_gamma;
    let c2 = Dual::new(1.0) + u_dot_b / (Dual::new(1.0) + inv_gamma);
    let inv_d = (Dual::new(1.0) + u_dot_b).recip();
    let raw = d3_add(d3_scale(u, c1), d3_scale(beta, c2));
    let out = d3_normalize(d3_scale(raw, inv_d));
    (d3_values(out), d3_derivs(out))
}

/// Clean-room orbital-element state for a fictitious body (`40..=58` or a user
/// `seorbel.txt` row).  `pos_eq`/`vel_eq` are in the internal J2000 mean
/// equatorial frame without frame bias.  `vel_eq` follows the reference's
/// stage-wise velocity semantics (analytic two-body velocity, no element-rate
/// derivatives, reference light-time/deflection/aberration tangent).
fn compute_fictitious_state(
    jd_ut: f64,
    jd_tt: f64,
    ipl: i32,
    iflag: i32,
    want_speed: bool,
    snap: crate::cache::CachedStateSnapshot,
) -> Result<([f64; 3], [f64; 3], u32), String> {
    let t_obs = tt_to_tdb(jd_tt);
    let flag_u = iflag as u32;
    let is_truepos = (flag_u & SEFLG_TRUEPOS) != 0;
    let is_helio = (flag_u & SEFLG_HELCTR) != 0;
    let is_bary = (flag_u & SEFLG_BARYCTR) != 0;
    let is_topo = (flag_u & SEFLG_TOPOCTR) != 0 && !is_helio && !is_bary;
    let no_gdefl = is_truepos || is_helio || is_bary || (flag_u & SEFLG_NOGDEFL) != 0;
    let no_aberr = is_truepos
        || is_bary
        || (is_helio && !helio_aberration_body(ipl))
        || (flag_u & SEFLG_NOABERR) != 0;

    let path = crate::cache::ephe_path_string();
    let row = crate::seorbel::row_for_body(ipl, &path)?;

    let body_state_ssb = |t: f64| -> Result<([f64; 3], [f64; 3]), String> {
        let ns = row.j2000_equatorial_state(t, snap.prec_model)?;
        if row.geo {
            let (ep, ev, _) = eval_body_ssb_icrs(SE_EARTH as i32, t, iflag)?;
            Ok((add3(ep, ns.pos_ecl), add3(ev, ns.vel_ecl)))
        } else {
            let (sp, sv, _) = eval_body_ssb_icrs(SE_SUN as i32, t, iflag)?;
            Ok((add3(sp, ns.pos_ecl), add3(sv, ns.vel_ecl)))
        }
    };

    let (sun_p, sun_v, sun_src) = eval_body_ssb_icrs(SE_SUN as i32, t_obs, iflag)?;
    let (obs_p, obs_v, obs_v_for_acc, src) = if is_bary {
        ([0.0; 3], [0.0; 3], [0.0; 3], SEFLG_SWIEPH)
    } else if is_helio {
        (sun_p, sun_v, sun_v, sun_src)
    } else {
        let (ep, ev, es) = eval_body_ssb_icrs(SE_EARTH as i32, t_obs, iflag)?;
        if is_topo {
            let (site_p, site_v) = site_icrs_au(jd_ut, jd_tt, snap);
            (
                add3(ep, site_p),
                add3(ev, site_v),
                add3(ev, site_v),
                es,
            )
        } else {
            (ep, ev, ev, es)
        }
    };

    let (bp_now, bv_now) = body_state_ssb(t_obs)?;
    let mut bp_ret = bp_now;
    let mut bv_ret = bv_now;
    let mut r = sub3(bp_now, obs_p);
    let mut d = norm3(r);
    let mut tau = d / C_AUD;

    if !is_truepos {
        for _ in 0..4 {
            if want_speed {
                let (bp2, bv2) = body_state_ssb(t_obs - tau)?;
                bp_ret = bp2;
                bv_ret = bv2;
            } else {
                // Without SEFLG_SPEED the reference linearizes the retarded
                // position as r(t) - v(t) * tau (omitting the 0.5 a tau^2
                // term) instead of evaluating the full state at t - tau.
                bp_ret = sub3(bp_now, scale3(bv_now, tau));
                bv_ret = bv_now;
            }
            r = sub3(bp_ret, obs_p);
            d = norm3(r);
            let shapiro = if !is_helio && !is_bary {
                let re = norm3(sub3(obs_p, sun_p));
                let rb = norm3(sub3(bp_ret, sun_p));
                let num = re + rb + d;
                let den = (re + rb - d).max(1e-9);
                (TWO_GM_SUN_OVER_C2 / C_AUD) * (num / den).ln()
            } else {
                0.0
            };
            let new_tau = d / C_AUD + shapiro;
            if (new_tau - tau).abs() < 1e-12 {
                tau = new_tau;
                break;
            }
            tau = new_tau;
        }
    }

    let mut u = normalize3(r);
    let mut pos = scale3(u, d);

    let mut vel = if is_truepos {
        sub3(bv_now, obs_v)
    } else {
        // Reference stage-wise light-time velocity: the retardation rate uses
        // the current body state, while the retarded velocity is the body's
        // analytic velocity at t - tau.
        let taup = dot3(u, sub3(bv_now, obs_v)) / (C_AUD + dot3(u, bv_now));
        sub3(sub3(bv_ret, obs_v), scale3(bv_now, taup))
    };

    // Gravitational deflection (geocentric/topocentric only).
    if !no_gdefl && !is_helio && !is_bary {
        let q = sub3(bp_ret, sun_p);
        let e = sub3(obs_p, sun_p);
        if want_speed {
            let dd = dot3(u, vel);
            let udot = scale3(sub3(vel, scale3(u, dd)), 1.0 / d);
            let qdot = sub3(bv_ret, sun_v);
            let edot = sub3(obs_v, sun_v);
            let (u_new, udot_new) =
                apply_deflection_der(u, udot, q, qdot, e, edot, TWO_GM_SUN_OVER_C2);
            u = u_new;
            pos = scale3(u, d);
            vel = add3(scale3(u, dd), scale3(udot_new, d));
        } else {
            u = apply_deflection(u, q, e, TWO_GM_SUN_OVER_C2);
            pos = scale3(u, d);
        }
    }

    // Annual aberration.
    if !no_aberr {
        if want_speed {
            // The reference's tangent uses a finite-difference mean observer
            // acceleration across the light-time interval rather than the
            // instantaneous acceleration.  This is a black-box-verified SE3
            // deflection of the velocity stage (it only affects the tiny
            // aberration-gradient term at large distances).
            let (_, obs_v_ret) = if !is_helio && !is_bary {
                let (ep, ev, _) = eval_body_ssb_icrs(SE_EARTH as i32, t_obs - tau, iflag)?;
                if is_topo {
                    let (_, site_v_ret) = site_icrs_au(jd_ut - tau, jd_tt - tau, snap);
                    (ep, add3(ev, site_v_ret))
                } else {
                    (ep, ev)
                }
            } else {
                ([0.0; 3], obs_v_for_acc)
            };
            let a_obs = if tau.abs() > 1e-14 {
                scale3(sub3(obs_v_for_acc, obs_v_ret), 1.0 / tau)
            } else {
                [0.0; 3]
            };
            let dd = dot3(u, vel);
            let udot = scale3(sub3(vel, scale3(u, dd)), 1.0 / d);
            let (u_new, udot_new) = apply_aberration_der(u, udot, obs_v, a_obs);
            u = u_new;
            pos = scale3(u, d);
            vel = add3(scale3(u, dd), scale3(udot_new, d));
        } else {
            u = apply_aberration(u, obs_v);
            pos = scale3(u, d);
        }
    }

    let _ = obs_v_for_acc;
    Ok((pos, vel, src))
}

/// Rotation matrix mapping seorbel internal J2000 mean-equatorial vectors
/// (no frame bias) to the requested output frame.  Reference seorbel output
/// intentionally omits the ICRS frame-bias rotation that applies to ordinary
/// solar-system bodies.
fn seorbel_output_matrix(
    jd_tt: f64,
    flag_u: u32,
    snap: crate::cache::CachedStateSnapshot,
) -> crate::frames::Mat3 {
    let want_eq = (flag_u & SEFLG_EQUATORIAL) != 0;
    let want_j2k = (flag_u & SEFLG_J2000) != 0;
    let nonut = (flag_u & SEFLG_NONUT) != 0;
    let want_sid = (flag_u & SEFLG_SIDEREAL) != 0;

    if want_j2k {
        if want_eq {
            return mat3_identity();
        }
        let eps0 = crate::frames::mean_obliquity_rad(J2000, snap.prec_model);
        let mut r = rot_x(eps0);
        if want_sid {
            let (_, r_sid) = sidereal_ecliptic_info(
                jd_tt,
                flag_u as i32,
                snap.sid_mode,
                snap.sid_t0_f64(),
                snap.sid_ayan_f64(),
                snap.prec_model,
                snap.nut_model,
                snap.bias_model,
                snap.deltat_model,
            );
            r = mat3_mul(&r_sid, &r);
        }
        return r;
    }

    let fd = get_or_eval_frame(
        jd_tt,
        snap.prec_model,
        snap.nut_model,
        crate::bindings::SEMOD_BIAS_NONE as i32,
    );
    let mut r_eq = fd.pb;
    let eps = fd.eps_mean + if nonut { 0.0 } else { fd.deps };
    if !nonut {
        r_eq = mat3_mul(&fd.nut, &r_eq);
    }
    if want_eq {
        return r_eq;
    }
    let mut r = mat3_mul(&rot_x(eps), &r_eq);
    if want_sid {
        let (_, r_sid) = sidereal_ecliptic_info(
            jd_tt,
            flag_u as i32,
            snap.sid_mode,
            snap.sid_t0_f64(),
            snap.sid_ayan_f64(),
            snap.prec_model,
            snap.nut_model,
            snap.bias_model,
            snap.deltat_model,
        );
        r = mat3_mul(&r_sid, &r);
    }
    r
}

/// Maps a seorbel internal J2000 mean-equatorial state (position and velocity)
/// to the requested output frame.  For a time-dependent (of-date / sidereal)
/// frame the reference adds the rotation derivative `dR/dt * r` to the
/// velocity; the J2000 ecliptic frame is fixed and does not add such a term.
fn transform_seorbel_state_to_requested(
    pos_eq_j2k: [f64; 3],
    vel_eq_j2k: [f64; 3],
    jd_tt: f64,
    flag_u: u32,
    want_speed: bool,
    snap: crate::cache::CachedStateSnapshot,
) -> ([f64; 3], [f64; 3]) {
    let r0 = seorbel_output_matrix(jd_tt, flag_u, snap);
    let pos = mat3_apply(&r0, pos_eq_j2k);
    if !want_speed {
        return (pos, [0.0; 3]);
    }
    let mut vel = mat3_apply(&r0, vel_eq_j2k);
    let time_varies = (flag_u & SEFLG_J2000) == 0
        || ((flag_u & SEFLG_SIDEREAL) != 0 && (flag_u & SEFLG_EQUATORIAL) == 0);
    if time_varies {
        // Central difference of the frame rotation applied to the fixed
        // position vector.  A 1e-3 day step keeps both the truncation error
        // from nutation's 13.7-day terms and f64 JD quantization negligible.
        let h = 1.0e-3;
        let rp = seorbel_output_matrix(jd_tt + h, flag_u, snap);
        let rm = seorbel_output_matrix(jd_tt - h, flag_u, snap);
        let pp = mat3_apply(&rp, pos_eq_j2k);
        let pm = mat3_apply(&rm, pos_eq_j2k);
        for k in 0..3 {
            vel[k] += (pp[k] - pm[k]) / (2.0 * h);
        }
    }
    (pos, vel)
}

#[derive(Clone, Copy, Default)]
struct ApsisKnot {
    valid: bool,
    t_tdb: f64,
    p_icrs: [f64; 3],
}

#[derive(Clone, Copy, Default)]
struct ApsisWindowSlot {
    ephe_src: u32,
    is_apog: bool,
    k_base: i64,
    knots: [ApsisKnot; 4],
}

thread_local! {
    static TLS_APSIS_CACHE: std::cell::RefCell<[ApsisWindowSlot; 2]> = const {
        std::cell::RefCell::new([
            ApsisWindowSlot {
                ephe_src: u32::MAX,
                is_apog: false,
                k_base: i64::MIN,
                knots: [ApsisKnot { valid: false, t_tdb: 0.0, p_icrs: [0.0; 3] }; 4],
            },
            ApsisWindowSlot {
                ephe_src: u32::MAX,
                is_apog: true,
                k_base: i64::MIN,
                knots: [ApsisKnot { valid: false, t_tdb: 0.0, p_icrs: [0.0; 3] }; 4],
            },
        ])
    };
}

#[inline]
fn apsis_guess_tdb(k: i64, is_apog: bool) -> f64 {
    const M0_DEG: f64 = 134.963_396_4;
    const N_DEG_DAY: f64 = 477_198.867_505_5 / DAYS_PER_JULIAN_CENTURY;
    let target_m = (k as f64) * 360.0 + if is_apog { 180.0 } else { 0.0 };
    let mut dt = (target_m - M0_DEG) / N_DEG_DAY;
    for _ in 0..2 {
        let tc = dt / DAYS_PER_JULIAN_CENTURY;
        let m_est = M0_DEG + N_DEG_DAY * dt + 0.008_741_4 * tc * tc;
        dt += (target_m - m_est) / N_DEG_DAY;
    }
    J2000 + dt
}

fn find_apsis_passage(k: i64, is_apog: bool, iflag: i32) -> Result<ApsisKnot, String> {
    let t_est = apsis_guess_tdb(k, is_apog);
    let eval_rdv = |t: f64| -> Result<(f64, [f64; 3]), String> {
        let (_, _, _, _, gp, gv, _) = eval_earth_moon_system(t, iflag)?;
        Ok((dot3(gp, gv), gp))
    };

    let mut best_bracket: Option<(f64, f64, f64, f64, f64)> = None;
    let mut t_prev = t_est - 6.0;
    let (mut f_prev, _) = eval_rdv(t_prev)?;
    for step in 1..=20 {
        let t_cur = t_est - 6.0 + (step as f64) * 0.6;
        let (f_cur, _) = eval_rdv(t_cur)?;
        let crosses = if is_apog {
            f_prev >= 0.0 && f_cur <= 0.0
        } else {
            f_prev <= 0.0 && f_cur >= 0.0
        };
        if crosses {
            let mid_d = (0.5 * (t_prev + t_cur) - t_est).abs();
            if best_bracket.map_or(true, |b| mid_d < b.4) {
                best_bracket = Some((t_prev, t_cur, f_prev, f_cur, mid_d));
            }
        }
        t_prev = t_cur;
        f_prev = f_cur;
    }

    let (mut a, mut b, mut fa, mut fb, _) = best_bracket
        .ok_or_else(|| format!("Failed to bracket lunar apsis k={k} at JD {t_est:.2}"))?;
    let mut p_best = eval_rdv(0.5 * (a + b))?.1;
    for _ in 0..28 {
        if (b - a).abs() < 1e-8 {
            break;
        }
        let mut mid = if (fb - fa).abs() > 1e-20 {
            let sec = a - fa * (b - a) / (fb - fa);
            if sec > a + 0.05 * (b - a) && sec < b - 0.05 * (b - a) {
                sec
            } else {
                0.5 * (a + b)
            }
        } else {
            0.5 * (a + b)
        };
        if mid <= a || mid >= b {
            mid = 0.5 * (a + b);
        }
        let (fm, pm) = eval_rdv(mid)?;
        p_best = pm;
        if fm.abs() < 1e-13 {
            a = mid;
            b = mid;
            break;
        }
        let same_side = (is_apog && fm > 0.0) || (!is_apog && fm < 0.0);
        if same_side {
            a = mid;
            fa = fm;
        } else {
            b = mid;
            fb = fm;
        }
    }
    Ok(ApsisKnot {
        valid: true,
        t_tdb: 0.5 * (a + b),
        p_icrs: p_best,
    })
}

fn eval_lunar_intp_apsis(
    t_tt: f64,
    is_apog: bool,
    iflag: i32,
    ephe_src: u32,
    snap: crate::cache::CachedStateSnapshot,
) -> Result<[f64; 3], String> {
    let tdb = tt_to_tdb(t_tt);
    let tc = (tdb - J2000) / DAYS_PER_JULIAN_CENTURY;
    let m_deg = 134.963_396_4 + 477_198.867_505_5 * tc + 0.008_741_4 * tc * tc;
    let k_approx = ((m_deg - if is_apog { 180.0 } else { 0.0 }) / 360.0).floor() as i64;

    let find_window = |k0: i64| -> Result<ApsisWindowSlot, String> {
        let mut slot = ApsisWindowSlot {
            ephe_src,
            is_apog,
            k_base: k0 - 1,
            knots: [ApsisKnot::default(); 4],
        };
        TLS_APSIS_CACHE.with(|cell| {
            let mut cache = cell.borrow_mut();
            let s = &mut cache[if is_apog { 1 } else { 0 }];
            if s.ephe_src == ephe_src && s.knots.iter().all(|kn| kn.valid) {
                for j in 0..4 {
                    let kj = k0 - 1 + j as i64;
                    let idx_old = kj - s.k_base;
                    if (0..4).contains(&idx_old) {
                        slot.knots[j] = s.knots[idx_old as usize];
                    }
                }
            }
        });
        for j in 0..4 {
            if !slot.knots[j].valid {
                slot.knots[j] = find_apsis_passage(k0 - 1 + j as i64, is_apog, iflag)?;
            }
        }
        Ok(slot)
    };

    let mut k_mid = k_approx;
    let mut win = find_window(k_mid)?;
    for _ in 0..3 {
        if tdb < win.knots[1].t_tdb {
            k_mid -= 1;
            win = find_window(k_mid)?;
        } else if tdb >= win.knots[2].t_tdb {
            k_mid += 1;
            win = find_window(k_mid)?;
        } else {
            break;
        }
    }
    TLS_APSIS_CACHE.with(|cell| {
        let mut cache = cell.borrow_mut();
        cache[if is_apog { 1 } else { 0 }] = win;
    });

    let fd_now = get_or_eval_frame(t_tt, snap.prec_model, snap.nut_model, snap.bias_model);
    let e_now = mat3_mul(&rot_x(fd_now.eps_mean), &fd_now.pb);
    let mut ts = [0.0; 4];
    let mut lons = [0.0; 4];
    let mut lats = [0.0; 4];
    let mut rads = [0.0; 4];
    for j in 0..4 {
        ts[j] = win.knots[j].t_tdb;
        let p_ecl = mat3_apply(&e_now, win.knots[j].p_icrs);
        let (mut lon, lat, r) = cart_to_sph_rad(p_ecl);
        if j > 0 {
            let mut dl = (lon - lons[j - 1]).rem_euclid(std::f64::consts::TAU);
            if dl > std::f64::consts::PI {
                dl -= std::f64::consts::TAU;
            }
            lon = lons[j - 1] + dl;
        }
        lons[j] = lon;
        lats[j] = lat;
        rads[j] = r;
    }

    let lagrange4 = |ys: [f64; 4]| -> f64 {
        let mut sum = 0.0;
        for i in 0..4 {
            let mut w = 1.0;
            for j in 0..4 {
                if i != j {
                    w *= (tdb - ts[j]) / (ts[i] - ts[j]);
                }
            }
            sum += ys[i] * w;
        }
        sum
    };
    let lon = lagrange4(lons);
    let lat = lagrange4(lats);
    let dist = lagrange4(rads);
    let (sl, cl) = lon.sin_cos();
    let (sb, cb) = lat.sin_cos();
    Ok([dist * cb * cl, dist * cb * sl, dist * sb])
}

/// Moshier mean lunar elements (`swemmoon.c` `mean_elements`, the DE404 fit used by
/// legacy engine for the mean node and mean apogee), referred to the mean ecliptic and
/// equinox of date. Returns `(mean_node_deg, mean_perigee_deg)`.
fn lunar_mean_arguments(t_c: f64) -> (f64, f64) {
    #[inline]
    fn mods3600(x: f64) -> f64 {
        x - 1_296_000.0 * (x / 1_296_000.0).floor()
    }
    // Secular terms (arcsec) replacing the linear mean elements: F, l, D, L.
    const Z: [f64; 12] = [
        -1.312_045_233_711e1, -1.138_215_912_580e-3, -9.646_018_347_184e-6,
        3.146_734_198_839e1, 4.768_357_585_780e-2, -3.421_689_790_404e-4,
        -6.847_070_905_410e0, -5.834_100_476_561e-3, -2.905_334_122_698e-4,
        -5.663_161_722_088e0, 5.722_859_298_199e-3, -8.466_472_828_815e-5,
    ];
    let frac = t_c % 1.0;
    let t2 = t_c * t_c;
    let mut nf = mods3600(1_739_232_000.0 * frac + 295_263.0983 * t_c - 2.079_419_901_760e-1 * t_c + 335_779.557_55);
    let mut mp = mods3600(1_717_200_000.0 * frac + 715_923.4728 * t_c - 2.035_946_368_532e-1 * t_c + 485_868.280_96);
    let mut swelp = mods3600(1_731_456_000.0 * frac + 1_108_372.832_64 * t_c - 6.784_914_260_953e-1 * t_c + 785_939.955_71);
    nf += ((Z[2] * t_c + Z[1]) * t_c + Z[0]) * t2;
    mp += ((Z[5] * t_c + Z[4]) * t_c + Z[3]) * t2;
    swelp += ((Z[11] * t_c + Z[10]) * t_c + Z[9]) * t2;
    let node = ((swelp - nf) / 3600.0).rem_euclid(360.0);
    let peri = ((swelp - mp) / 3600.0).rem_euclid(360.0);
    (node, peri)
}

/// Interpolated lunar apogee/perigee (`SE_INTP_APOG`/`SE_INTP_PERG`): the
/// apsis of the analytic lunar orbit plus its symmetric three-sample speed.
/// Returns `(pos, vel)` in mean ecliptic/equinox of date, AU and AU/day.
///
/// The polar rate vector `(dλ, dβ, dr)` is converted to Cartesian velocity
/// components in the usual way:
///
/// ```text
/// v = (dr) r̂ + (r dβ) β̂ + (r cos β dλ) λ̂
/// ```
fn lunar_intp_apsis(
    jd_tt: f64,
    is_apog: bool,
    want_speed: bool,
    is_truepos: bool,
) -> ([f64; 3], [f64; 3]) {
    // The apsis position drifts slowly, so 0.1 d is a well-conditioned step
    // (the reference uses the same NODE_CALC_INTV_MOSH interval here).
    const STEP: f64 = 0.1;
    let at = |jd: f64| crate::moshier_moon::intp_apsides(jd, is_apog);
    let s = at(jd_tt);

    let rates = if want_speed {
        let before = at(jd_tt - STEP);
        let after = at(jd_tt + STEP);
        let mut dlon = (after[0] - before[0]).rem_euclid(std::f64::consts::TAU);
        if dlon >= std::f64::consts::PI {
            dlon -= std::f64::consts::TAU;
        }
        [
            dlon / (2.0 * STEP),
            (after[1] - before[1]) / (2.0 * STEP),
            (after[2] - before[2]) / (2.0 * STEP),
        ]
    } else {
        [0.0; 3]
    };

    let (sl, cl) = s[0].sin_cos();
    let (sb, cb) = s[1].sin_cos();
    let (dlon, dlat, dr) = (rates[0], rates[1], rates[2]);
    let (r, rxy) = (s[2], s[2] * cb);
    let mut pos = [r * cb * cl, r * cb * sl, r * sb];
    let vel = [
        cl * (cb * dr - sb * r * dlat) - sl * rxy * dlon,
        sl * (cb * dr - sb * r * dlat) + cl * rxy * dlon,
        sb * dr + cb * r * dlat,
    ];
    if !is_truepos {
        // The reference's light-time correction touches only y and z (not x).
        // Keeping it verbatim matters: a full `pos -= dt·vel` moves the
        // interpolated apsis by ~0.1″.
        let dt = norm3(pos) / C_AUD;
        pos[1] -= dt * vel[1];
        pos[2] -= dt * vel[2];
    }
    (pos, vel)
}

/// legacy engine `GEOGCONST * (1 + 1/EARTH_MOON_MRAT)` in AU³/day²
/// (`swecl.c`/`sweph.c` osculating-lunar-element constant).
pub(crate) const GM_EARTH_MOON_OSC: f64 = 8.997_011_686_185_512e-10;

/// Ecliptic (true, of date) geocentric Moon position/velocity used by
/// `swi_plan_for_osc_elem()`: ICRS state, optional retarded light-time position,
/// then precession-bias, nutation, and ecliptic rotations.
fn lunar_osc_state_ecl(
    t_tt: f64,
    iflag: i32,
    snap: crate::cache::CachedStateSnapshot,
) -> Result<[f64; 6], String> {
    let tdb = tt_to_tdb(t_tt);
    let flag_u = iflag as u32;
    let nonut = (flag_u & SEFLG_NONUT) != 0
        || (flag_u & SEFLG_SIDEREAL) != 0
        || (flag_u & SEFLG_J2000) != 0;
    let mut fd = get_or_eval_frame(t_tt, snap.prec_model, snap.nut_model, snap.bias_model);
    if (flag_u & SEFLG_ICRS) != 0 {
        fd = get_or_eval_frame(
            t_tt,
            snap.prec_model,
            snap.nut_model,
            crate::bindings::SEMOD_BIAS_NONE as i32,
        );
    }
    let e_mat = mat3_mul(
        &rot_x(fd.eps_mean + if nonut { 0.0 } else { fd.deps }),
        &mat3_mul(
            &if nonut { mat3_identity() } else { fd.nut },
            &fd.pb,
        ),
    );

    // Errors must propagate: this runs under `swe_calc`, and a panic across
    // the C ABI aborts the host process (deep-time calls without a numerical
    // Moon kernel are the realistic way to hit it).
    let (geo_p, geo_v) = if (flag_u & SEFLG_TRUEPOS) == 0 {
        let (_, _, _, _, gp0, _, _) = eval_earth_moon_system(tdb, iflag)?;
        let dt = norm3(gp0) / C_AUD;
        let (gp, gv, _) = eval_moon_geo_offset(tdb, -dt, iflag)?;
        (gp, gv)
    } else {
        let (_, _, _, _, gp, gv, _) = eval_earth_moon_system(tdb, iflag)?;
        (gp, gv)
    };
    let p = mat3_apply(&e_mat, geo_p);
    let v = mat3_apply(&e_mat, geo_v);
    Ok([p[0], p[1], p[2], v[0], v[1], v[2]])
}

/// Point of the instantaneous lunar orbit at the ascending node or at apogee,
/// in the same ecliptic frame as the input state `[x, y, z, vx, vy, vz]`.
///
/// Derived directly from the two-body relations instead of the reference's
/// eccentric-anomaly round trip (`E -> nu -> argument of latitude`):
///
/// ```text
/// h = r x v
/// e = ((v^2 - mu/r) r - (r.v) v) / mu     (points to perigee)
/// a = 1 / (2/r - v^2/mu)
/// ```
///
/// * node: `z x h`, scaled to the ellipse radius in that direction,
///   `p / (1 + e.n)` with `p = |h|^2/mu`;
/// * apogee: `-e * a(1 + |e|)`.
fn osculating_ecl_point(state: [f64; 6], is_apog: bool) -> [f64; 3] {
    let r = [state[0], state[1], state[2]];
    let v = [state[3], state[4], state[5]];
    let rn = norm3(r);
    let v2 = dot3(v, v);
    let rv = dot3(r, v);
    let mu = GM_EARTH_MOON_OSC;

    let e_raw = [
        (v2 - mu / rn) * r[0] - rv * v[0],
        (v2 - mu / rn) * r[1] - rv * v[1],
        (v2 - mu / rn) * r[2] - rv * v[2],
    ];
    let en = norm3(e_raw).max(1e-18);
    let ecce = en / mu;

    if is_apog {
        let a = 1.0 / (2.0 / rn - v2 / mu);
        let rad = (a * (1.0 + ecce)).abs().max(1e-6);
        let s = -rad / en;
        return [e_raw[0] * s, e_raw[1] * s, e_raw[2] * s];
    }

    let h = cross3(r, v);
    let mut node = [-h[1], h[0], 0.0];
    let nxy = (node[0] * node[0] + node[1] * node[1]).sqrt();
    if nxy < 1e-18 {
        node = [1.0, 0.0, 0.0];
    } else {
        node[0] /= nxy;
        node[1] /= nxy;
    }
    let p = dot3(h, h) / mu;
    let e_hat = [e_raw[0] / en, e_raw[1] / en, e_raw[2] / en];
    let denom = (1.0 + ecce * dot3(e_hat, node)).max(1e-6);
    scale3(node, (p / denom).max(1e-6))
}

/// Step (days) for the speeds of the Moon's osculating node and apsides. The packed Moon has
/// tiny velocity steps where its 4-day segments join (0h TDB); a 1e-4 d step turned them into
/// speed errors up to 0.24 deg/day there. 0.01 d differs by < 1e-5 deg/day elsewhere.
const LUNAR_OSC_STEP: f64 = 0.01;

/// True lunar node / osculating apogee from an ecliptic state.
fn lunar_osc_point(
    t_tt: f64,
    is_apog: bool,
    want_speed: bool,
    iflag: i32,
    snap: crate::cache::CachedStateSnapshot,
) -> Result<([f64; 3], [f64; 3]), String> {
    let dt = LUNAR_OSC_STEP;
    let p = osculating_ecl_point(lunar_osc_state_ecl(t_tt, iflag, snap)?, is_apog);
    let v = if want_speed {
        let pm = osculating_ecl_point(lunar_osc_state_ecl(t_tt - dt, iflag, snap)?, is_apog);
        let pp = osculating_ecl_point(lunar_osc_state_ecl(t_tt + dt, iflag, snap)?, is_apog);
        scale3(sub3(pp, pm), 0.5 / dt)
    } else {
        [0.0; 3]
    };
    Ok((p, v))
}

/// Evaluates lunar nodes & apogees (`10=mean node, 11=true node, 12=mean apog, 13=osc apog, 21=intp apog, 22=intp perg`).
fn compute_lunar_point(
    jd_ut: f64,
    jd_tt: f64,
    ipl: i32,
    iflag: i32,
    snap: crate::cache::CachedStateSnapshot,
) -> Result<([f64; 6], i32), String> {
    if !jd_tt.is_finite() || jd_tt < ANALYTICAL_NODE_MIN_JD || jd_tt > ANALYTICAL_NODE_MAX_JD {
        return Err(format!("JD {jd_tt:.2} outside lunar node bounds"));
    }
    let src_flag = if (iflag as u32 & SEFLG_JPLEPH) != 0 && (iflag as u32 & SEFLG_SWIEPH) == 0 {
        SEFLG_JPLEPH
    } else {
        SEFLG_SWIEPH
    };

    let want_speed = (iflag as u32 & SEFLG_SPEED) != 0;
    let want_sidereal = (iflag as u32 & SEFLG_SIDEREAL) != 0;
    let want_eq = (iflag as u32 & SEFLG_EQUATORIAL) != 0;
    let want_xyz = (iflag as u32 & SEFLG_XYZ) != 0;
    let want_rad = (iflag as u32 & SEFLG_RADIANS) != 0;
    let nonut = (iflag as u32 & SEFLG_NONUT) != 0 || want_sidereal;

    let point_vec_ecl = |t_tt: f64| -> Result<[f64; 3], String> {
        let t_c = (t_tt - J2000) / DAYS_PER_JULIAN_CENTURY;
        let (om_deg, peri_deg) = lunar_mean_arguments(t_c);
        let a_m = 384_400.0 / AU_KM; // 0.0025695552897...
        let e_m = 0.054_900_489;
        let i_m = 5.145_396_4 * DEG2RAD;
        let fd = get_or_eval_frame(t_tt, snap.prec_model, snap.nut_model, snap.bias_model);
        let mut out_v = match ipl as u32 {
            SE_MEAN_NODE => {
                let (so, co) = (om_deg * DEG2RAD).sin_cos();
                [a_m * co, a_m * so, 0.0]
            }
            SE_MEAN_APOG => {
                let ap_mean = peri_deg + 180.0;
                let u = (ap_mean - om_deg) * DEG2RAD;
                let (su, cu) = u.sin_cos();
                let (so, co) = (om_deg * DEG2RAD).sin_cos();
                let (si, ci) = i_m.sin_cos();
                let x = co * cu - so * su * ci;
                let y = so * cu + co * su * ci;
                let z = su * si;
                scale3([x, y, z], a_m * (1.0 + e_m))
            }
            SE_TRUE_NODE | SE_OSCU_APOG | SE_INTP_APOG | SE_INTP_PERG => {
                let tdb = tt_to_tdb(t_tt);
                if (ipl as u32 == SE_INTP_APOG || ipl as u32 == SE_INTP_PERG)
                    && eval_earth_moon_system(tdb, iflag).is_ok()
                {
                    eval_lunar_intp_apsis(
                        t_tt,
                        ipl as u32 == SE_INTP_APOG,
                        iflag,
                        src_flag,
                        snap,
                    )?
                } else if let Ok((_, _, _, _, gp, gv, _)) = eval_earth_moon_system(tdb, iflag) {
                    let e_mat = mat3_mul(&rot_x(fd.eps_mean + if nonut { 0.0 } else { fd.deps }), &mat3_mul(&if nonut { mat3_identity() } else { fd.nut }, &fd.pb));
                    let r_e = mat3_apply(&e_mat, gp);
                    let v_e = mat3_apply(&e_mat, gv);
                    let h = cross3(r_e, v_e);
                    let rm = norm3(r_e);
                    if ipl as u32 == SE_TRUE_NODE {
                        // Ascending node on instantaneous mean/true ecliptic
                        let mut n = [-h[1], h[0], 0.0];
                        let n_mag = norm3(n);
                        if n_mag < 1e-18 {
                            n = [1.0, 0.0, 0.0];
                        } else {
                            n = scale3(n, 1.0 / n_mag);
                        }
                        let e_vec = sub3(scale3(cross3(v_e, h), 1.0 / GM_EARTH_MOON_AU3_D2), scale3(r_e, 1.0 / rm));
                        let p = dot3(h, h) / GM_EARTH_MOON_AU3_D2;
                        let r_node = p / (1.0 + dot3(e_vec, n)).max(0.1);
                        scale3(n, r_node)
                    } else {
                        let e_vec = sub3(scale3(cross3(v_e, h), 1.0 / GM_EARTH_MOON_AU3_D2), scale3(r_e, 1.0 / rm));
                        let e_mag = norm3(e_vec).clamp(0.0, 0.99);
                        let p = dot3(h, h) / GM_EARTH_MOON_AU3_D2;
                        let a_osc = p / (1.0 - e_mag * e_mag);
                        let dir = if e_mag > 1e-12 { scale3(e_vec, 1.0 / e_mag) } else { [1.0, 0.0, 0.0] };
                        scale3(dir, -a_osc * (1.0 + e_mag))
                    }
                } else {
                    let (so, co) = (om_deg * DEG2RAD).sin_cos();
                    if ipl as u32 == SE_TRUE_NODE {
                        [a_m * co, a_m * so, 0.0]
                    } else {
                        let sign = if ipl as u32 == SE_INTP_PERG { 1.0 } else { -1.0 };
                        let (sp, cp) = (peri_deg * DEG2RAD).sin_cos();
                        [sign * a_m * cp, sign * a_m * sp, 0.0]
                    }
                }
            }
            _ => [0.0; 3],
        };

        // Add nutation in longitude for Mean Node, Mean Apogee, Intp Apog/Perg, and White Moon when nutation enabled
        if !nonut
            && matches!(
                ipl as u32,
                SE_MEAN_NODE | SE_MEAN_APOG | SE_INTP_APOG | SE_INTP_PERG
            )
        {
            out_v = mat3_apply(&rot_z(-fd.dpsi), out_v);
        }
        Ok(out_v)
    };

    let is_intp = matches!(ipl as u32, SE_INTP_APOG | SE_INTP_PERG);
    let is_osc = matches!(ipl as u32, SE_TRUE_NODE | SE_OSCU_APOG);
    let (p_ecl, v_ecl) = if is_intp {
        let (p, v) = lunar_intp_apsis(
            jd_tt,
            ipl as u32 == SE_INTP_APOG,
            want_speed,
            (iflag as u32 & SEFLG_TRUEPOS) != 0,
        );
        if nonut {
            (p, v)
        } else {
            let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, snap.bias_model);
            let r = rot_z(-fd.dpsi);
            (mat3_apply(&r, p), mat3_apply(&r, v))
        }
    } else if is_osc {
        lunar_osc_point(jd_tt, ipl as u32 == SE_OSCU_APOG, want_speed, iflag, snap)?
    } else {
        let p = point_vec_ecl(jd_tt)?;
        let v = if want_speed {
            let dt = 1e-4;
            let pm = point_vec_ecl(jd_tt - dt)?;
            let pp = point_vec_ecl(jd_tt + dt)?;
            scale3(sub3(pp, pm), 0.5 / dt)
        } else {
            [0.0; 3]
        };
        (p, v)
    };

    let want_j2k = (iflag as u32 & SEFLG_J2000) != 0;
    let eff_bias = if (iflag as u32 & SEFLG_ICRS) != 0 {
        crate::bindings::SEMOD_BIAS_NONE as i32
    } else {
        snap.bias_model
    };
    let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, eff_bias);
    let eps = fd.eps_mean + if nonut { 0.0 } else { fd.deps };

    let (mut pos_out, mut vel_out) = if want_j2k {
        let r_ecl_to_j2k_eq = mat3_mul(
            &crate::frames::frame_bias_matrix(eff_bias),
            &mat3_mul(&mat3_transpose(&fd.pb), &rot_x(-fd.eps_mean)),
        );
        let p_j2k_eq = mat3_apply(&r_ecl_to_j2k_eq, p_ecl);
        let v_j2k_eq = mat3_apply(&r_ecl_to_j2k_eq, v_ecl);
        if want_eq {
            (p_j2k_eq, v_j2k_eq)
        } else {
            let eps0 = crate::frames::mean_obliquity_rad(J2000, snap.prec_model);
            let r_eq_to_ecl0 = rot_x(eps0);
            let p_j2k_ecl = mat3_apply(&r_eq_to_ecl0, p_j2k_eq);
            let v_j2k_ecl = mat3_apply(&r_eq_to_ecl0, v_j2k_eq);
            if want_sidereal {
                let (ayan_deg, _) = sidereal_ecliptic_info(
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
                let r_sid = rot_z(ayan_deg * DEG2RAD);
                (mat3_apply(&r_sid, p_j2k_ecl), mat3_apply(&r_sid, v_j2k_ecl))
            } else {
                (p_j2k_ecl, v_j2k_ecl)
            }
        }
    } else if want_eq {
        (mat3_apply(&rot_x(-eps), p_ecl), mat3_apply(&rot_x(-eps), v_ecl))
    } else if want_sidereal {
        let (_, r_sid) = sidereal_ecliptic_info(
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
        (mat3_apply(&r_sid, p_ecl), mat3_apply(&r_sid, v_ecl))
    } else {
        (p_ecl, v_ecl)
    };

    let mut xx = [0.0f64; 6];
    if want_xyz {
        xx[0..3].copy_from_slice(&pos_out);
        if want_speed {
            xx[3..6].copy_from_slice(&vel_out);
        }
    } else {
        let (mut sph, mut vsph) = cart_to_sph_vel(pos_out, vel_out);
        if ipl as u32 == SE_MEAN_NODE || ipl as u32 == SE_TRUE_NODE {
            // Documented: in J2000 coordinates the node of date keeps its small latitude.
            if !want_eq && !want_sidereal && !want_j2k {
                sph[1] = 0.0;
                vsph[1] = 0.0;
            }
        }
        if want_rad {
            sph[0] *= DEG2RAD;
            sph[1] *= DEG2RAD;
            vsph[0] *= DEG2RAD;
            vsph[1] *= DEG2RAD;
        }
        xx[0..3].copy_from_slice(&sph);
        if want_speed {
            xx[3..6].copy_from_slice(&vsph);
        }
    }
    let _ = (&mut pos_out, &mut vel_out, jd_ut);

    let mut ret_flag = (iflag as u32 & !SEFLG_EPHE_FLAGS) | src_flag;
    if want_sidereal {
        ret_flag |= SEFLG_NONUT;
    }
    Ok((xx, ret_flag as i32))
}

/// Core computation backing both `swe_calc` (`is_ut = false`) and `swe_calc_ut` (`is_ut = true`).
/// Return flag of `SE_ECL_NUT` (black-box reference behaviour): the normalised flag, with
/// NOGDEFL|NOABERR implied by HELCTR/BARYCTR/TRUEPOS; only the UT entry point adds the default
/// SWIEPH bit (`swe_calc(SE_ECL_NUT, 0)` returns 0, `swe_calc_ut(SE_ECL_NUT, 0)` returns 2).
fn ecl_nut_ret_flag(iflag: i32, eff_flag: u32, is_ut: bool) -> i32 {
    let mut ret = eff_flag;
    if (eff_flag & (SEFLG_HELCTR | SEFLG_BARYCTR | SEFLG_TRUEPOS)) != 0 {
        ret |= SEFLG_NOGDEFL | SEFLG_NOABERR;
    }
    if !is_ut && (iflag as u32 & SEFLG_EPHE_FLAGS) == 0 {
        ret &= !SEFLG_SWIEPH;
    }
    ret as i32
}

pub fn calc_internal(jd: f64, is_ut: bool, ipl: i32, iflag: i32) -> Result<([f64; 6], i32), String> {
    if !jd.is_finite() {
        return Err("Julian Date must be finite".to_string());
    }
    let iflag = normalize_ephe_flag(iflag);
    if (iflag as u32 & SEFLG_JPLEPH) != 0 {
        return Err("SwissEph file 'de441.eph' not found in PATH".to_string());
    }
    if ipl < SE_ECL_NUT || (23..40).contains(&ipl) || (1000..10_000).contains(&ipl) {
        return Err(format!("illegal planet number {ipl}."));
    }
    let caller_ephe = (iflag as u32) & (SEFLG_SWIEPH | SEFLG_JPLEPH);
    let adjust_ret = |mut r: i32| -> i32 {
        // `swe_calc` (ET entry point) echoes the caller's ephemeris selection:
        // with no ephemeris bit set, SWIEPH is used internally but not
        // reported. `swe_calc_ut` always reports the effective default.
        if !is_ut && caller_ephe == 0 {
            r &= !(SEFLG_SWIEPH as i32);
        }
        r
    };
    let mut eff_flag = iflag as u32;
    if (eff_flag & SEFLG_EPHE_FLAGS) == 0 {
        eff_flag |= SEFLG_SWIEPH;
    }
    if (eff_flag & (SEFLG_J2000 | SEFLG_SIDEREAL)) != 0 {
        eff_flag |= SEFLG_NONUT;
    }
    // Incompatible centres: topocentric wins over both others, barycentric over heliocentric.
    if (eff_flag & SEFLG_TOPOCTR) != 0 {
        eff_flag &= !(SEFLG_HELCTR | SEFLG_BARYCTR);
    } else if (eff_flag & SEFLG_BARYCTR) != 0 {
        eff_flag &= !SEFLG_HELCTR;
    }
    if ipl != SE_ECL_NUT {
        if (eff_flag & (SEFLG_BARYCTR | SEFLG_TRUEPOS)) != 0 {
            eff_flag |= SEFLG_NOGDEFL | SEFLG_NOABERR;
        } else if (eff_flag & SEFLG_HELCTR) != 0 {
            eff_flag |= SEFLG_NOGDEFL;
            // SE3: heliocentric apparent positions of solar-system bodies
            // include solar-barycentric aberration and therefore do not get
            // SEFLG_NOABERR automatically; other heliocentric targets do.
            if !helio_aberration_body(ipl) {
                eff_flag |= SEFLG_NOABERR;
            }
        }
    }

    let snap = current_state_snapshot();
    if (iflag as u32 & SEFLG_TOPOCTR) != 0 && !snap.topo_set {
        return Err("geographic position has not been set".to_string());
    }
    let cfg_k = config_key(eff_flag, snap);
    let key = PosKey::new(jd, is_ut, ipl, eff_flag as i32, cfg_k);
    if let Some(hit) = lookup_pos(key) {
        // SE_ECL_NUT entries are shared by every iflag that normalises to the same key, but the
        // returned flag depends on the caller's own iflag.
        let ret = if ipl == SE_ECL_NUT {
            ecl_nut_ret_flag(iflag, eff_flag, is_ut)
        } else {
            adjust_ret(hit.ret_flag)
        };
        return Ok((hit.xx, ret));
    }

    let jd_tt = if is_ut {
        jd + deltat_days(jd, snap.deltat_model, eff_flag as i32)
    } else {
        jd
    };
    let jd_ut = if is_ut {
        jd
    } else {
        jd - deltat_days(jd, snap.deltat_model, eff_flag as i32)
    };

    if ipl == SE_ECL_NUT {
        let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, snap.bias_model);
        let scale = if (eff_flag & SEFLG_RADIANS) != 0 {
            1.0
        } else {
            RAD2DEG
        };
        let xx = [
            (fd.eps_mean + fd.deps) * scale,
            fd.eps_mean * scale,
            fd.dpsi * scale,
            fd.deps * scale,
            0.0,
            0.0,
        ];
        // SE_ECL_NUT does not evaluate an ephemeris, but the reference ABI
        // still reports the two entry points differently: `swe_calc` echoes
        // the caller's flags verbatim (iflag=0 -> 0), while `swe_calc_ut`
        // returns the effective flags including the implicit SWIEPH default.
        let val = PosVal {
            xx,
            ret_flag: ecl_nut_ret_flag(iflag, eff_flag, is_ut),
        };
        record_pos_miss_and_store(key, val);
        return Ok((val.xx, adjust_ret(val.ret_flag)));
    }

    if matches!(
        ipl as u32,
        SE_MEAN_NODE
            | SE_TRUE_NODE
            | SE_MEAN_APOG
            | SE_OSCU_APOG
            | SE_INTP_APOG
            | SE_INTP_PERG
    ) {
        // Documented: lunar nodes and apsides have no heliocentric or barycentric position;
        // the coordinates are zero and no error is raised.
        let (xx, rf) = if (eff_flag & (SEFLG_HELCTR | SEFLG_BARYCTR)) != 0 {
            ([0.0; 6], (eff_flag | SEFLG_NOGDEFL | SEFLG_NOABERR) as i32)
        } else {
            compute_lunar_point(jd_ut, jd_tt, ipl, eff_flag as i32, snap)?
        };
        record_pos_miss_and_store(key, PosVal { xx, ret_flag: rf });
        return Ok((xx, adjust_ret(rf)));
    }

    // Fictitious bodies 40..=58 (and any user-supplied seorbel rows beyond
    // them) use the clean-room orbital-element engine.  Its reference output
    // omits the ICRS frame bias and adds the output-frame derivative to
    // velocity, so it has a dedicated transform path.
    if (40..=40 + 959).contains(&ipl) {
        let want_speed = (eff_flag & SEFLG_SPEED) != 0;
        let (pos_eq, vel_eq, src_flag) =
            compute_fictitious_state(jd_ut, jd_tt, ipl, eff_flag as i32, want_speed, snap)?;
        let (pos_out, vel_out) = transform_seorbel_state_to_requested(
            pos_eq,
            vel_eq,
            jd_tt,
            eff_flag,
            want_speed,
            snap,
        );
        let mut xx = [0.0f64; 6];
        if (eff_flag & SEFLG_XYZ) != 0 {
            xx[0..3].copy_from_slice(&pos_out);
            if want_speed {
                xx[3..6].copy_from_slice(&vel_out);
            }
        } else {
            let (mut sph, mut vsph) = cart_to_sph_vel(pos_out, vel_out);
            if (eff_flag & SEFLG_RADIANS) != 0 {
                sph[0] *= DEG2RAD;
                sph[1] *= DEG2RAD;
                vsph[0] *= DEG2RAD;
                vsph[1] *= DEG2RAD;
            }
            xx[0..3].copy_from_slice(&sph);
            if want_speed {
                xx[3..6].copy_from_slice(&vsph);
            }
        }
        let ret_flag = ((eff_flag & !SEFLG_EPHE_FLAGS) | src_flag) as i32;
        record_pos_miss_and_store(key, PosVal { xx, ret_flag });
        return Ok((xx, adjust_ret(ret_flag)));
    }

    // Standard planet, Moon, Sun, Earth, Centaur, AST300
    let eval_frame_pos = |t_ut: f64, t_tt: f64, frame_flag: i32| -> Result<([f64; 3], u32), String> {
        let (v_icrs, src) = compute_icrs_apparent_vector(t_ut, t_tt, ipl, frame_flag, snap)?;
        Ok((transform_icrs_to_requested(v_icrs, t_tt, frame_flag as u32, snap), src))
    };

    let (pos_out, src_flag) = eval_frame_pos(jd_ut, jd_tt, eff_flag as i32)?;
    let vel_out = if (eff_flag & SEFLG_SPEED) != 0 {
        // Central difference of the full apparent pipeline.  The step must not
        // be too small: absolute Julian dates are only resolvable to ~5e-10 d
        // in an f64, so a 1e-5 d step turns that quantization into ~1e-5
        // relative velocity noise.  At 0.01 d the quantization error is
        // ~5e-8 relative while the h^2 truncation term stays below ~4e-6 even
        // for the Moon (and far below it for the planets).
        let dt = 0.01;
        if (eff_flag & SEFLG_TOPOCTR) != 0 && ipl == SE_MOON as i32 {
            // The topocentric Moon's diurnal parallax has a strong third
            // derivative.  A 3-point stencil at 0.01 d leaves ~6"/day of
            // truncation error; the 5-point stencil drops it below ~0.01"/day
            // for only two extra position evaluations.
            let (pm2, _) = eval_frame_pos(jd_ut - 2.0 * dt, jd_tt - 2.0 * dt, eff_flag as i32)?;
            let (pm1, _) = eval_frame_pos(jd_ut - dt, jd_tt - dt, eff_flag as i32)?;
            let (pp1, _) = eval_frame_pos(jd_ut + dt, jd_tt + dt, eff_flag as i32)?;
            let (pp2, _) = eval_frame_pos(jd_ut + 2.0 * dt, jd_tt + 2.0 * dt, eff_flag as i32)?;
            let mut v = [0.0f64; 3];
            for k in 0..3 {
                v[k] = ((pp1[k] - pm1[k]) * 8.0 + (pm2[k] - pp2[k])) / (12.0 * dt);
            }
            v
        } else {
            let (pm, _) = eval_frame_pos(jd_ut - dt, jd_tt - dt, eff_flag as i32)?;
            let (pp, _) = eval_frame_pos(jd_ut + dt, jd_tt + dt, eff_flag as i32)?;
            scale3(sub3(pp, pm), 0.5 / dt)
        }
    } else {
        [0.0; 3]
    };

    let mut xx = [0.0f64; 6];
    if (eff_flag & SEFLG_XYZ) != 0 {
        xx[0..3].copy_from_slice(&pos_out);
        if (eff_flag & SEFLG_SPEED) != 0 {
            xx[3..6].copy_from_slice(&vel_out);
        }
    } else {
        let (mut sph, mut vsph) = cart_to_sph_vel(pos_out, vel_out);
        if (eff_flag & SEFLG_RADIANS) != 0 {
            sph[0] *= DEG2RAD;
            sph[1] *= DEG2RAD;
            vsph[0] *= DEG2RAD;
            vsph[1] *= DEG2RAD;
        }
        xx[0..3].copy_from_slice(&sph);
        if (eff_flag & SEFLG_SPEED) != 0 {
            xx[3..6].copy_from_slice(&vsph);
        }
    }

    let ret_flag = ((eff_flag & !SEFLG_EPHE_FLAGS) | src_flag) as i32;
    record_pos_miss_and_store(key, PosVal { xx, ret_flag });
    Ok((xx, adjust_ret(ret_flag)))
}

#[inline]
pub(crate) fn transform_icrs_to_requested(
    v_icrs: [f64; 3],
    jd_tt: f64,
    flag_u: u32,
    snap: crate::cache::CachedStateSnapshot,
) -> [f64; 3] {
    let want_eq = (flag_u & SEFLG_EQUATORIAL) != 0;
    let want_j2k = (flag_u & SEFLG_J2000) != 0;
    let want_icrs = (flag_u & SEFLG_ICRS) != 0;
    let nonut = (flag_u & SEFLG_NONUT) != 0;
    let want_sid = (flag_u & SEFLG_SIDEREAL) != 0;

    if want_j2k {
        let v_eq = if want_icrs {
            v_icrs
        } else {
            mat3_apply(&crate::frames::frame_bias_matrix(snap.bias_model), v_icrs)
        };
        if want_eq {
            return v_eq;
        } else {
            let eps0 = crate::frames::mean_obliquity_rad(J2000, snap.prec_model);
            let v_ecl = mat3_apply(&rot_x(eps0), v_eq);
            if want_sid {
                let (_, r_sid) = sidereal_ecliptic_info(
                    jd_tt,
                    flag_u as i32,
                    snap.sid_mode,
                    snap.sid_t0_f64(),
                    snap.sid_ayan_f64(),
                    snap.prec_model,
                    snap.nut_model,
                    snap.bias_model,
                    snap.deltat_model,
                );
                return mat3_apply(&r_sid, v_ecl);
            }
            return v_ecl;
        }
    }

    let eff_bias = if want_icrs {
        crate::bindings::SEMOD_BIAS_NONE as i32
    } else {
        snap.bias_model
    };
    let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, eff_bias);
    let mut v_eq = mat3_apply(&fd.pb, v_icrs);
    let eps = fd.eps_mean + if nonut { 0.0 } else { fd.deps };
    if !nonut {
        v_eq = mat3_apply(&fd.nut, v_eq);
    }
    if want_eq {
        return v_eq;
    }
    let v_ecl = mat3_apply(&rot_x(eps), v_eq);
    if want_sid {
        let (_, r_sid) = sidereal_ecliptic_info(
            jd_tt,
            flag_u as i32,
            snap.sid_mode,
            snap.sid_t0_f64(),
            snap.sid_ayan_f64(),
            snap.prec_model,
            snap.nut_model,
            snap.bias_model,
            snap.deltat_model,
        );
        return mat3_apply(&r_sid, v_ecl);
    }
    v_ecl
}

/// Evaluates BOTH ecliptic (`xx_ecl`) and equatorial (`xx_eq`) from ONE single reduction pass.
pub fn calc_ecl_eq_ut_internal(
    jd_ut: f64,
    ipl: i32,
    iflag_ecl: i32,
) -> Result<([f64; 6], [f64; 6], i32), String> {
    let mut base = (normalize_ephe_flag(iflag_ecl) as u32) & !SEFLG_EQUATORIAL;
    if (base & SEFLG_EPHE_FLAGS) == 0 {
        base |= SEFLG_SWIEPH;
    }
    let eq_flag = (base | SEFLG_EQUATORIAL) as i32;
    let (xx_ecl, rf) = calc_internal(jd_ut, true, ipl, base as i32)?;
    let (xx_eq, _) = calc_internal(jd_ut, true, ipl, eq_flag)?;
    Ok((xx_ecl, xx_eq, rf))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_calc(
    tjd: f64,
    ipl: c_int,
    iflag: c_int,
    xx: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if xx.is_null() {
        write_c_err(serr, "Null output buffer in swe_calc");
        return -1;
    }
    match calc_internal(tjd, false, ipl, iflag) {
        Ok((vals, rf)) => {
            unsafe { std::slice::from_raw_parts_mut(xx, 6) }.copy_from_slice(&vals);
            rf
        }
        Err(msg) => {
            write_c_err(serr, &msg);
            -1
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_calc_ut(
    tjd_ut: f64,
    ipl: c_int,
    iflag: c_int,
    xx: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if xx.is_null() {
        write_c_err(serr, "Null output buffer in swe_calc_ut");
        return -1;
    }
    match calc_internal(tjd_ut, true, ipl, iflag) {
        Ok((vals, rf)) => {
            unsafe { std::slice::from_raw_parts_mut(xx, 6) }.copy_from_slice(&vals);
            rf
        }
        Err(msg) => {
            write_c_err(serr, &msg);
            -1
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_calc_ecl_eq_ut(
    tjd_ut: f64,
    ipl: c_int,
    iflag: c_int,
    xx_ecl: *mut f64,
    xx_eq: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if xx_ecl.is_null() || xx_eq.is_null() {
        write_c_err(serr, "Null output buffer in swe_calc_ecl_eq_ut");
        return -1;
    }
    match calc_ecl_eq_ut_internal(tjd_ut, ipl, iflag) {
        Ok((ecl, eq, rf)) => {
            unsafe { std::slice::from_raw_parts_mut(xx_ecl, 6) }.copy_from_slice(&ecl);
            unsafe { std::slice::from_raw_parts_mut(xx_eq, 6) }.copy_from_slice(&eq);
            rf
        }
        Err(msg) => {
            write_c_err(serr, &msg);
            -1
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_calcvec_ut(
    ipl: c_int,
    iflag: c_int,
    tjd_ut_arr: *const f64,
    n: c_int,
    out_c0: *mut f64,
    out_c1: *mut f64,
    out_c2: *mut f64,
    stride: c_int,
    serr: *mut c_char,
) -> c_int {
    if tjd_ut_arr.is_null() || n <= 0 {
        return 0;
    }
    let step = stride.max(1) as usize;
    let count = n as usize;
    let jds = unsafe { std::slice::from_raw_parts(tjd_ut_arr, count) };
    let mut first_rc = 0i32;
    for (i, &jd) in jds.iter().enumerate() {
        match calc_internal(jd, true, ipl, iflag) {
            Ok((xx, rf)) => {
                if i == 0 {
                    first_rc = rf;
                }
                unsafe {
                    if !out_c0.is_null() {
                        *out_c0.add(i * step) = xx[0];
                    }
                    if !out_c1.is_null() {
                        *out_c1.add(i * step) = xx[1];
                    }
                    if !out_c2.is_null() {
                        *out_c2.add(i * step) = xx[2];
                    }
                }
            }
            Err(e) => {
                write_c_err(serr, &e);
                return -1;
            }
        }
    }
    first_rc
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_get_planet_name(ipl: c_int, spname: *mut c_char) -> *mut c_char {
    if spname.is_null() {
        return spname;
    }
    ensure_auto_mounted(None);
    let owned: String;
    let name: &str = match ipl {
        0 => "Sun",
        1 => "Moon",
        2 => "Mercury",
        3 => "Venus",
        4 => "Mars",
        5 => "Jupiter",
        6 => "Saturn",
        7 => "Uranus",
        8 => "Neptune",
        9 => "Pluto",
        10 => "mean Node",
        11 => "true Node",
        12 => "mean Apogee",
        13 => "osc. Apogee",
        14 => "Earth",
        15 => "Chiron",
        16 => "Pholus",
        17 => "Ceres",
        18 => "Pallas",
        19 => "Juno",
        20 => "Vesta",
        21 => "intp. Apogee",
        22 => "intp. Perigee",
        23..=39 => {
            owned = ipl.to_string();
            &owned
        }
        40..=999 => {
            let path = crate::cache::ephe_path_string();
            match crate::seorbel::row_for_body(ipl, &path) {
                Ok(row) if !row.name.is_empty() => {
                    owned = row.name;
                    &owned
                }
                _ => "name not found",
            }
        }
        id if id > SE_AST_OFFSET as i32 => {
            let mpc = (id - SE_AST_OFFSET as i32) as u32;
            if let Some(blob) = mounted_blob() {
                if let Some(ast_cz) = blob.ast300_cz.as_ref() {
                    if let Some(idx) = ast_cz.find_mpc_index(mpc) {
                        owned = ast_cz.bodies[idx].name.clone();
                        let b = owned.as_bytes();
                        let n = b.len().min(63);
                        unsafe {
                            ptr::copy_nonoverlapping(b.as_ptr() as *const c_char, spname, n);
                            *spname.add(n) = 0;
                        }
                        return spname;
                    }
                }
                if let Some(ast) = blob.ast300.as_ref() {
                    if let Some(&idx) = ast.by_mpc.get(&mpc) {
                        owned = ast.entries[idx].name.clone();
                        let b = owned.as_bytes();
                        let n = b.len().min(63);
                        unsafe {
                            ptr::copy_nonoverlapping(b.as_ptr() as *const c_char, spname, n);
                            *spname.add(n) = 0;
                        }
                        return spname;
                    }
                }
            }
            owned = crate::mpcorb::catalog()
                .and_then(|c| c.lookup(mpc))
                .map(|o| o.label)
                .unwrap_or_else(|| format!("Asteroid #{mpc}"));
            &owned
        }
        _ => "name not found",
    };
    let b = name.as_bytes();
    let n = b.len().min(63);
    unsafe {
        ptr::copy_nonoverlapping(b.as_ptr() as *const c_char, spname, n);
        *spname.add(n) = 0;
    }
    spname
}

/// Applies solar gravitational light deflection and annual aberration to a star's ICRS direction
/// unless suppressed by `SEFLG_TRUEPOS` / `SEFLG_NOGDEFL` / `SEFLG_NOABERR`.
pub(crate) fn apply_apparent_star_icrs(v_icrs: [f64; 3], jd_tt: f64, iflag: i32) -> [f64; 3] {
    let flag_u = iflag as u32;
    let mut u = v_icrs;
    if (flag_u & SEFLG_TRUEPOS) == 0 {
        let tdb = tt_to_tdb(jd_tt);
        if let Ok((ep, ev, _)) = eval_body_ssb_icrs(SE_EARTH as i32, tdb, iflag) {
            if (flag_u & SEFLG_NOGDEFL) == 0 {
                if let Ok((sp, _, _)) = eval_body_ssb_icrs(SE_SUN as i32, tdb, iflag) {
                    let e_vec = sub3(ep, sp);
                    u = apply_deflection(u, u, e_vec, TWO_GM_SUN_OVER_C2);
                }
            }
            if (flag_u & SEFLG_NOABERR) == 0 {
                u = apply_aberration(u, ev);
            }
        }
    }
    u
}

/// Evaluates the fixed-star position vector as written to `xx[0..3]` for one
/// epoch (apparent spherical `[lon, lat, distance_AU]` or Cartesian XYZ in AU).
fn eval_fixstar_output(
    st: &crate::blob::StarRow,
    tjd_ut: f64,
    flag_u: u32,
    snap: crate::cache::CachedStateSnapshot,
) -> Result<([f64; 3], f64), String> {
    let jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, flag_u as i32);
    let dt_yr = (jd_tt - J2000) / 365.25;

    let (sr, cr) = (st.ra_deg * DEG2RAD).sin_cos();
    let (sd, cd) = (st.dec_deg * DEG2RAD).sin_cos();
    let p0 = [cd * cr, cd * sr, sd];
    let v_ra = st.pm_ra_mas_yr * 1e-3 * ASEC2RAD; // rad/yr (RA*cosDec)
    let v_dec = st.pm_dec_mas_yr * 1e-3 * ASEC2RAD;
    let plx_rad = st.plx_mas.max(0.0) * 1e-3 * ASEC2RAD;
    let k_rv = if st.plx_mas > 0.0 {
        (st.rv_kms / 4.740_470_463_533_348) * plx_rad
    } else {
        0.0
    };
    let v_unit_yr = [
        -v_ra * sr - v_dec * sd * cr + k_rv * p0[0],
        v_ra * cr - v_dec * sd * sr + k_rv * p0[1],
        v_dec * cd + k_rv * p0[2],
    ];
    // Linear 3D space motion in the barycentric ICRS frame. `p_prop` is in
    // units of the initial star distance; its norm grows/shrinks with the
    // radial velocity (perspective acceleration), exactly as observed.
    let p_prop = add3(p0, scale3(v_unit_yr, dt_yr));
    let r0_au = if plx_rad > 0.0 { 1.0 / plx_rad } else { 1.0e18 };
    let star_p = scale3(p_prop, r0_au);

    let is_helio = (flag_u & SEFLG_HELCTR) != 0;
    let is_bary = (flag_u & SEFLG_BARYCTR) != 0;
    let is_topo = (flag_u & SEFLG_TOPOCTR) != 0 && !is_helio && !is_bary;
    let no_gdefl = is_helio || is_bary || (flag_u & (SEFLG_TRUEPOS | SEFLG_NOGDEFL)) != 0;
    let no_aberr = is_helio || is_bary || (flag_u & (SEFLG_TRUEPOS | SEFLG_NOABERR)) != 0;

    let tdb = tt_to_tdb(jd_tt);
    let (obs_p, obs_v) = if is_bary {
        ([0.0; 3], [0.0; 3])
    } else if is_helio {
        eval_body_ssb_icrs(SE_SUN as i32, tdb, flag_u as i32)
            .map(|(p, v, _)| (p, v))
            .unwrap_or(([0.0; 3], [0.0; 3]))
    } else {
        eval_body_ssb_icrs(SE_EARTH as i32, tdb, flag_u as i32)
            .map(|(ep, ev, _)| {
                if is_topo {
                    let (sp, sv) = site_icrs_au(tjd_ut, jd_tt, snap);
                    (add3(ep, sp), add3(ev, sv))
                } else {
                    (ep, ev)
                }
            })
            .unwrap_or(([0.0; 3], [0.0; 3]))
    };

    let r_rel = sub3(star_p, obs_p);
    let distance = norm3(r_rel);
    let mut u = if r0_au > 0.0 && distance > 0.0 {
        normalize3(r_rel)
    } else {
        normalize3(p_prop)
    };

    if !is_bary {
        if !no_gdefl {
            if let Ok((sp, _, _)) = eval_body_ssb_icrs(SE_SUN as i32, tdb, flag_u as i32) {
                let e_vec = sub3(obs_p, sp);
                u = apply_deflection(u, u, e_vec, TWO_GM_SUN_OVER_C2);
            }
        }
        if !no_aberr {
            u = apply_aberration(u, obs_v);
        }
    }

    // SE3 distance speed: geometric radial velocity of the star relative to
    // the observer. Aberration and light deflection change direction only and
    // must not contribute (28.5(g)); this avoids numerical-noise blow-up for
    // distant stars.
    let star_v = scale3(v_unit_yr, r0_au / 365.25);
    let v_rel = sub3(star_v, obs_v);
    let radial_speed = if distance > 0.0 {
        dot3(r_rel, v_rel) / distance
    } else {
        0.0
    };

    let pos_out = transform_icrs_to_requested(u, jd_tt, flag_u, snap);
    if (flag_u & SEFLG_XYZ) != 0 {
        Ok((scale3(pos_out, distance), radial_speed))
    } else {
        let (lon_r, lat_r, _) = cart_to_sph_rad(pos_out);
        let scale = if (flag_u & SEFLG_RADIANS) != 0 { 1.0 } else { RAD2DEG };
        Ok(([lon_r * scale, lat_r * scale, distance], radial_speed))
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_fixstar2_ut(
    star: *mut c_char,
    tjd_ut: f64,
    iflag: c_int,
    xx: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if !tjd_ut.is_finite() || star.is_null() || xx.is_null() {
        write_c_err(serr, "Invalid parameter in swe_fixstar2_ut");
        return -1;
    }
    ensure_auto_mounted(None);
    let Some(blob) = mounted_blob() else {
        write_c_err(serr, "Ephemeris blob not mounted for fixed stars");
        return -1;
    };
    let query = unsafe { CStr::from_ptr(star) }.to_string_lossy().into_owned();
    let Some(st_row) = blob.lookup_star(&query) else {
        write_c_err(serr, &format!("Star '{query}' not found in fk6_stars.tsv"));
        return -1;
    };
    let st = st_row.clone();

    let mut flag_u = normalize_ephe_flag(iflag) as u32;
    if (flag_u & SEFLG_EPHE_FLAGS) == 0 {
        flag_u |= SEFLG_SWIEPH;
    }
    if (flag_u & (SEFLG_J2000 | SEFLG_SIDEREAL)) != 0 {
        flag_u |= SEFLG_NONUT;
    }
    if (flag_u & (SEFLG_HELCTR | SEFLG_BARYCTR | SEFLG_TRUEPOS)) != 0 {
        flag_u |= SEFLG_NOGDEFL | SEFLG_NOABERR;
    }

    let snap = current_state_snapshot();
    if (flag_u & SEFLG_TOPOCTR) != 0 && !snap.topo_set {
        write_c_err(serr, "geographic position has not been set");
        return -1;
    }
    let (center, radial_speed) = match eval_fixstar_output(&st, tjd_ut, flag_u, snap) {
        Ok(v) => v,
        Err(e) => {
            write_c_err(serr, &e);
            return -1;
        }
    };
    let mut out_all = [0.0f64; 6];
    out_all[0..3].copy_from_slice(&center);
    if (flag_u & SEFLG_SPEED) != 0 {
        // Central difference of the full apparent reduction (position,
        // precession/nutation frame, parallax, aberration, deflection). This
        // reproduces the reference's analytic speeds to ~1e-8 deg/day.
        let h = 0.01;
        let (pp, _) = eval_fixstar_output(&st, tjd_ut + h, flag_u, snap).unwrap_or((center, radial_speed));
        let (pm, _) = eval_fixstar_output(&st, tjd_ut - h, flag_u, snap).unwrap_or((center, radial_speed));
        let is_polar = (flag_u & SEFLG_XYZ) == 0;
        let period = if (flag_u & SEFLG_RADIANS) != 0 {
            2.0 * std::f64::consts::PI
        } else {
            360.0
        };
        if is_polar {
            for i in 0..3 {
                let mut d = pp[i] - pm[i];
                if i == 0 {
                    d = (d + period * 0.5).rem_euclid(period) - period * 0.5;
                }
                out_all[3 + i] = d / (2.0 * h);
            }
            out_all[5] = radial_speed;
        } else {
            // SE3 Cartesian speeds are the spherical derivatives converted to
            // Cartesian components in the frame of date (i.e. the rigid
            // position transform is not itself differentiated). Differentiating
            // the Cartesian positions directly would add the precession/nutation
            // frame angular velocity (28.5(g)).
            let sph_flag = flag_u & !SEFLG_XYZ;
            if let Ok((c_sph, rs)) = eval_fixstar_output(&st, tjd_ut, sph_flag, snap) {
                let (pp_sph, _) = eval_fixstar_output(&st, tjd_ut + h, sph_flag, snap)
                    .unwrap_or((c_sph, rs));
                let (pm_sph, _) = eval_fixstar_output(&st, tjd_ut - h, sph_flag, snap)
                    .unwrap_or((c_sph, rs));
                let mut d0 = pp_sph[0] - pm_sph[0];
                d0 = (d0 + period * 0.5).rem_euclid(period) - period * 0.5;
                let to_rad = if (flag_u & SEFLG_RADIANS) != 0 { 1.0 } else { DEG2RAD };
                let dlon = (d0 / (2.0 * h)) * to_rad;
                let dlat = ((pp_sph[1] - pm_sph[1]) / (2.0 * h)) * to_rad;
                let lon = c_sph[0] * to_rad;
                let lat = c_sph[1] * to_rad;
                let r = c_sph[2];
                let (sl, cl) = lon.sin_cos();
                let (sb, cb) = lat.sin_cos();
                let e_r = [cb * cl, cb * sl, sb];
                let e_l = [-cb * sl, cb * cl, 0.0];
                let e_b = [-sb * cl, -sb * sl, cb];
                for i in 0..3 {
                    out_all[3 + i] =
                        radial_speed * e_r[i] + r * dlon * e_l[i] + r * dlat * e_b[i];
                }
            }
        }
    }

    let out = unsafe { std::slice::from_raw_parts_mut(xx, 6) };
    out.copy_from_slice(&out_all);

    let resolved = format!("{},{}", st.name, st.key);
    let rb = resolved.as_bytes();
    let copy_n = rb.len().min(60);
    unsafe {
        ptr::copy_nonoverlapping(rb.as_ptr() as *const c_char, star, copy_n);
        *star.add(copy_n) = 0;
    }
    flag_u as i32
}

fn simon1994_planet_mean_elements_date(ipl: u32, t_c: f64) -> Option<(f64, f64, f64, f64, f64)> {
    let t2 = t_c * t_c;
    // Simon et al. (1994) / Standish (1992) mean elements referred to mean equinox/ecliptic of date:
    // (a_au, e, i_deg, wbar_deg, om_deg)
    match ipl {
        SE_SUN | SE_EARTH => Some((
            1.000_001_018,
            0.016_708_634_2 - 0.000_042_036_5 * t_c - 0.000_000_126_7 * t2,
            (0.000_05 - 0.013_01 * t_c).abs().max(1e-8),
            102.937_348_08 + 1.719_536_6 * t_c + 0.000_456_88 * t2,
            0.0,
        )),
        SE_MERCURY => Some((
            0.387_098_310,
            0.205_631_75 + 0.000_020_406 * t_c - 0.000_000_028_4 * t2,
            7.004_986 + 0.001_821_5 * t_c - 0.000_018_1 * t2,
            77.456_119 + 1.556_477_5 * t_c + 0.000_295_4 * t2,
            48.330_893 + 1.186_189_0 * t_c + 0.000_175_9 * t2,
        )),
        SE_VENUS => Some((
            0.723_329_820,
            0.006_771_88 - 0.000_047_766 * t_c + 0.000_000_097_5 * t2,
            3.394_662 + 0.001_003_7 * t_c - 0.000_000_9 * t2,
            131.563_707 + 1.402_218_8 * t_c - 0.001_073_3 * t2,
            76.679_920 + 0.901_119_0 * t_c + 0.000_406_7 * t2,
        )),
        SE_MARS => Some((
            1.523_679_342,
            0.093_400_62 + 0.000_090_483 * t_c - 0.000_000_080_6 * t2,
            1.849_726 - 0.000_601_0 * t_c + 0.000_012_7 * t2,
            336.060_234 + 1.840_928_0 * t_c + 0.000_134_7 * t2,
            49.558_093 + 0.772_092_3 * t_c + 0.000_015_6 * t2,
        )),
        SE_JUPITER => Some((
            5.202_603_191,
            0.048_494_85 + 0.000_163_244 * t_c - 0.000_000_471_9 * t2,
            1.303_270 - 0.005_496_6 * t_c + 0.000_004_6 * t2,
            14.331_309 + 1.612_666_8 * t_c + 0.001_031_3 * t2,
            100.464_441 + 1.020_955_0 * t_c + 0.000_401_2 * t2,
        )),
        SE_SATURN => Some((
            9.554_909_596,
            0.055_508_62 - 0.000_346_818 * t_c - 0.000_000_645_6 * t2,
            2.488_878 - 0.003_736_3 * t_c - 0.000_015_2 * t2,
            93.056_787 + 1.963_769_4 * t_c + 0.000_837_6 * t2,
            113.665_524 + 0.877_097_0 * t_c - 0.000_120_7 * t2,
        )),
        SE_URANUS => Some((
            19.218_446_062,
            0.046_295_90 - 0.000_027_337 * t_c + 0.000_000_079_0 * t2,
            0.773_196 + 0.000_774_4 * t_c + 0.000_037_5 * t2,
            173.005_159 + 1.486_378_4 * t_c + 0.000_214_5 * t2,
            74.005_947 + 0.521_125_8 * t_c + 0.001_339_5 * t2,
        )),
        SE_NEPTUNE => Some((
            30.110_386_869,
            0.008_988_09 + 0.000_006_408 * t_c - 0.000_000_000_8 * t2,
            1.769_952 - 0.009_308_2 * t_c - 0.000_007_1 * t2,
            48.123_691 + 1.426_267_7 * t_c + 0.000_379_2 * t2,
            131.784_057 + 1.102_205_7 * t_c + 0.000_260_1 * t2,
        )),
        SE_PLUTO => Some((
            39.482_116_75,
            0.248_827_30 + 0.000_051_70 * t_c,
            17.140_012_06 + 0.000_048_18 * t_c,
            224.066_76 + (1.396_97 - 0.036_736) * t_c,
            110.303_47 + (1.396_97 - 0.011_835) * t_c,
        )),
        _ => None,
    }
}

// -----------------------------------------------------------------------------
// Mean/osculating nodes and apsides: same semantics and case ordering as
// the reference's `swe_nod_aps()`, re-expressed over our state/frame helpers.
// and apsides.
// -----------------------------------------------------------------------------

/* mean elements for Mercury - Neptune from VSOP87 (mean equinox of date) */
const NODAPS_EL_NODE: [[f64; 4]; 8] = [
    [48.330893, 1.1861890, 0.00017587, 0.000000211],
    [76.679920, 0.9011190, 0.00040665, -0.000000080],
    [0.0, 0.0, 0.0, 0.0],
    [49.558093, 0.7720923, 0.00001605, 0.000002325],
    [100.464441, 1.0209550, 0.00040117, 0.000000569],
    [113.665524, 0.8770970, -0.00012067, -0.000002380],
    [74.005947, 0.5211258, 0.00133982, 0.000018516],
    [131.784057, 1.1022057, 0.00026006, -0.000000636],
];
const NODAPS_EL_PERI: [[f64; 4]; 8] = [
    [77.456119, 1.5564775, 0.00029589, 0.000000056],
    [131.563707, 1.4022188, -0.00107337, -0.000005315],
    [102.937348, 1.7195269, 0.00045962, 0.000000499],
    [336.060234, 1.8410331, 0.00013515, 0.000000318],
    [14.331309, 1.6126668, 0.00103127, -0.000004569],
    [93.056787, 1.9637694, 0.00083757, 0.000004899],
    [173.005159, 1.4863784, 0.00021450, 0.000000433],
    [48.123691, 1.4262677, 0.00037918, -0.000000003],
];
const NODAPS_EL_INCL: [[f64; 4]; 8] = [
    [7.004986, 0.0018215, -0.00001809, 0.000000053],
    [3.394662, 0.0010037, -0.00000088, -0.000000007],
    [0.0, 0.0, 0.0, 0.0],
    [1.849726, -0.0006010, 0.00001276, -0.000000006],
    [1.303270, -0.0054966, 0.00000465, -0.000000004],
    [2.488878, -0.0037363, -0.00001516, 0.000000089],
    [0.773196, 0.0007744, 0.00003749, -0.000000092],
    [1.769952, -0.0093082, -0.00000708, 0.000000028],
];
const NODAPS_EL_ECCE: [[f64; 4]; 8] = [
    [0.20563175, 0.000020406, -0.0000000284, -0.00000000017],
    [0.00677188, -0.000047766, 0.0000000975, 0.00000000044],
    [0.01670862, -0.000042037, -0.0000001236, 0.00000000004],
    [0.09340062, 0.000090483, -0.0000000806, -0.00000000035],
    [0.04849485, 0.000163244, -0.0000004719, -0.00000000197],
    [0.05550862, -0.000346818, -0.0000006456, 0.00000000338],
    [0.04629590, -0.000027337, 0.0000000790, 0.00000000025],
    [0.00898809, 0.000006408, -0.0000000008, -0.00000000005],
];
const NODAPS_EL_SEMA: [[f64; 4]; 8] = [
    [0.387098310, 0.0, 0.0, 0.0],
    [0.723329820, 0.0, 0.0, 0.0],
    [1.000001018, 0.0, 0.0, 0.0],
    [1.523679342, 0.0, 0.0, 0.0],
    [5.202603191, 0.0000001913, 0.0, 0.0],
    [9.554909596, 0.0000021389, 0.0, 0.0],
    [19.218446062, -0.0000000372, 0.00000000098, 0.0],
    [30.110386869, -0.0000001663, 0.00000000069, 0.0],
];
/* Ratios of mass of Sun to masses of the planets */
pub(crate) const NODAPS_PLMASS: [f64; 9] = [
    6_023_600.0,
    408_523.719,
    328_900.5,
    3_098_703.59,
    1_047.348_644,
    3_497.9018,
    22_902.98,
    19_412.26,
    136_566_000.0,
];
const NODAPS_IPL_TO_ELEM: [usize; 15] = [2, 0, 0, 1, 3, 4, 5, 6, 7, 0, 0, 0, 0, 0, 2];
/// Apparent solar radius, `959.63″` in radians (a standard value).
const NODAPS_SUN_RADIUS: f64 = 959.63 / 3600.0 * DEG2RAD;
/// Effective mass fraction of the Sun inside the impact parameter `r`
/// (fraction of the solar radius), from the solar model of Michael Stix,
/// *The Sun* (Springer, 1989), p. 47.  Used only when a body passes within
/// the solar disk, where the point-mass deflection formula diverges.
const SOLAR_MASS_FRACTION: [(f64, f64); 101] = [
    (1.000, 1.000000),
    (0.990, 0.999979),
    (0.980, 0.999940),
    (0.970, 0.999881),
    (0.960, 0.999811),
    (0.950, 0.999724),
    (0.940, 0.999622),
    (0.930, 0.999497),
    (0.920, 0.999354),
    (0.910, 0.999192),
    (0.900, 0.999000),
    (0.890, 0.998786),
    (0.880, 0.998535),
    (0.870, 0.998242),
    (0.860, 0.997919),
    (0.850, 0.997571),
    (0.840, 0.997198),
    (0.830, 0.996792),
    (0.820, 0.996316),
    (0.810, 0.995791),
    (0.800, 0.995226),
    (0.790, 0.994625),
    (0.780, 0.993991),
    (0.770, 0.993326),
    (0.760, 0.992598),
    (0.750, 0.991770),
    (0.740, 0.990873),
    (0.730, 0.989919),
    (0.720, 0.988912),
    (0.710, 0.987856),
    (0.700, 0.986755),
    (0.690, 0.985610),
    (0.680, 0.984398),
    (0.670, 0.982986),
    (0.660, 0.981437),
    (0.650, 0.979779),
    (0.640, 0.978024),
    (0.630, 0.976182),
    (0.620, 0.974256),
    (0.610, 0.972253),
    (0.600, 0.970174),
    (0.590, 0.968024),
    (0.580, 0.965594),
    (0.570, 0.962797),
    (0.560, 0.959758),
    (0.550, 0.956515),
    (0.540, 0.953088),
    (0.530, 0.949495),
    (0.520, 0.945741),
    (0.510, 0.941838),
    (0.500, 0.937790),
    (0.490, 0.933563),
    (0.480, 0.928668),
    (0.470, 0.923288),
    (0.460, 0.917527),
    (0.450, 0.911432),
    (0.440, 0.905035),
    (0.430, 0.898353),
    (0.420, 0.891022),
    (0.410, 0.882940),
    (0.400, 0.874312),
    (0.390, 0.865206),
    (0.380, 0.855423),
    (0.370, 0.844619),
    (0.360, 0.833074),
    (0.350, 0.820876),
    (0.340, 0.808031),
    (0.330, 0.793962),
    (0.320, 0.778931),
    (0.310, 0.763021),
    (0.300, 0.745815),
    (0.290, 0.727557),
    (0.280, 0.708234),
    (0.270, 0.687583),
    (0.260, 0.665741),
    (0.250, 0.642597),
    (0.240, 0.618252),
    (0.230, 0.592586),
    (0.220, 0.565747),
    (0.210, 0.537697),
    (0.200, 0.508554),
    (0.190, 0.478420),
    (0.180, 0.447322),
    (0.170, 0.415454),
    (0.160, 0.382892),
    (0.150, 0.349955),
    (0.140, 0.316691),
    (0.130, 0.283565),
    (0.120, 0.250431),
    (0.110, 0.218327),
    (0.100, 0.186794),
    (0.090, 0.156287),
    (0.080, 0.128421),
    (0.070, 0.102237),
    (0.060, 0.077393),
    (0.050, 0.054833),
    (0.040, 0.036361),
    (0.030, 0.020953),
    (0.020, 0.009645),
    (0.010, 0.002767),
    (0.000, 0.000000),
];

/// Finite-difference step for numerical osculating elements (0.0001 d),
/// matching the reference's `NODE_CALC_INTV` so derived speeds agree.
const NODAPS_NODE_CALC_INTV: f64 = 0.0001;

#[inline]
fn nodaps_poly(c: &[f64; 4], t: f64) -> f64 {
    c[0] + t * (c[1] + t * (c[2] + t * c[3]))
}

#[inline]
fn nodaps_degnorm(x: f64) -> f64 {
    x.rem_euclid(360.0)
}

#[inline]
fn nodaps_mod2pi(x: f64) -> f64 {
    x.rem_euclid(std::f64::consts::TAU)
}

#[inline]
fn nodaps_polar(lon_deg: f64, lat_deg: f64, r: f64) -> [f64; 3] {
    nodaps_polar_rad(lon_deg * DEG2RAD, lat_deg * DEG2RAD, r)
}

#[inline]
fn nodaps_polar_rad(lon: f64, lat: f64, r: f64) -> [f64; 3] {
    let (sl, cl) = lon.sin_cos();
    let (sb, cb) = lat.sin_cos();
    [r * cb * cl, r * cb * sl, r * sb]
}

/// Linear interpolation of Moshier's tabulated mean-node / mean-apogee
/// corrections (data from `cmoon.c`, used with written permission).
fn nodaps_corr(jd: f64, tab: &[f64]) -> f64 {
    const J0: f64 = -3_063_616.5;
    const DAYSCTY: f64 = 36_524.25;
    if jd < -3_027_215.5 || jd > 7_930_192.5 {
        return 0.0;
    }
    let d_j = jd - J0;
    let i = (d_j / DAYSCTY).floor() as usize;
    if i + 1 >= tab.len() {
        return 0.0;
    }
    let frac = (d_j - i as f64 * DAYSCTY) / DAYSCTY;
    tab[i] + frac * (tab[i + 1] - tab[i])
}

/// Mean node and perigee longitude (deg): Moshier's DE404 secular elements
/// plus the tabulated correction terms.
fn nodaps_mean_lunar(t_tt: f64) -> (f64, f64) {
    let t_c = (t_tt - J2000) / DAYS_PER_JULIAN_CENTURY;
    let (node0, peri0) = lunar_mean_arguments(t_c);
    let dnode = nodaps_corr(t_tt, &crate::moshier_moon::MEAN_NODE_CORR);
    let dperi = nodaps_corr(t_tt, &crate::moshier_moon::MEAN_APSIS_CORR);
    (nodaps_degnorm(node0 - dnode), nodaps_degnorm(peri0 - dperi))
}

/// Effective solar mass inside impact parameter `r` (fraction of the solar
/// radius), by linear interpolation of the Stix (1989) solar model.
fn nodaps_meff_slope(r: f64) -> (f64, f64) {
    if r <= 0.0 {
        let (r0, m0) = SOLAR_MASS_FRACTION[SOLAR_MASS_FRACTION.len() - 1];
        let (r1, m1) = SOLAR_MASS_FRACTION[SOLAR_MASS_FRACTION.len() - 2];
        return (0.0, (m1 - m0) / (r1 - r0));
    }
    if r >= 1.0 {
        return (1.0, 0.0);
    }
    let mut i = 0usize;
    while SOLAR_MASS_FRACTION[i].0 > r {
        i += 1;
    }
    let (r0, m0) = SOLAR_MASS_FRACTION[i - 1];
    let (r1, m1) = SOLAR_MASS_FRACTION[i];
    let slope = (m1 - m0) / (r1 - r0);
    (m0 + (r - r0) * slope, slope)
}

fn nodaps_meff(r: f64) -> f64 {
    nodaps_meff_slope(r).0
}

/// Gravitational light deflection by the Sun at 1PN order, with the finite
/// solar mass distribution used inside the disk and the distance of the body
/// preserved (only its direction changes).
fn nodaps_deflect(xx: [f64; 3], xearth: [f64; 3], xsun: [f64; 3]) -> [f64; 3] {
    let ru = norm3(xx);
    if ru < 1e-18 {
        return xx;
    }
    let e = sub3(xearth, xsun);
    let re = norm3(e);
    if re < 1e-18 {
        return xx;
    }
    let q = add3(xx, e);
    let rq = norm3(q);
    if rq < 1e-18 {
        return xx;
    }
    let u = scale3(xx, 1.0 / ru);
    let qn = scale3(q, 1.0 / rq);
    let en = scale3(e, 1.0 / re);
    let uq = dot3(u, qn);
    let ue = dot3(u, en);
    let qe = dot3(qn, en);
    let sina = (1.0 - ue * ue).max(0.0).sqrt();
    let sin_sunr = NODAPS_SUN_RADIUS / re;
    let meff = if sina < sin_sunr {
        nodaps_meff(sina / sin_sunr)
    } else {
        1.0
    };
    let g1 = TWO_GM_SUN_OVER_C2 * meff / re;
    let g2 = 1.0 + qe;
    let mut out = [0.0f64; 3];
    for i in 0..3 {
        out[i] = ru * (u[i] + g1 / g2 * (uq * en[i] - ue * qn[i]));
    }
    out
}

/// Exact special-relativistic aberration from the observer velocity, with the
/// body's distance preserved.
fn nodaps_aberr(xx: [f64; 3], xe: &[f64; 6]) -> [f64; 3] {
    let ru = norm3(xx);
    if ru < 1e-18 {
        return xx;
    }
    let v = [xe[3] / C_AUD, xe[4] / C_AUD, xe[5] / C_AUD];
    let v2 = dot3(v, v);
    let b1 = (1.0 - v2).max(0.0).sqrt();
    let f1 = dot3(xx, v) / ru;
    let f2 = 1.0 + f1 / (1.0 + b1);
    let mut out = [0.0f64; 3];
    for i in 0..3 {
        out[i] = (b1 * xx[i] + f2 * ru * v[i]) / (1.0 + f1);
    }
    out
}

/// Osculating/mean nodes & apsides (`xnasc, xndsc, xperi, xaphe`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_nod_aps_ut(
    tjd_ut: f64,
    ipl: c_int,
    iflag: c_int,
    method: c_int,
    xnasc: *mut f64,
    xndsc: *mut f64,
    xperi: *mut f64,
    xaphe: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if !tjd_ut.is_finite() {
        write_c_err(serr, "Julian Date must be finite in swe_nod_aps_ut");
        return -1;
    }
    // legacy engine treats asteroid 134340 as Pluto.
    let mut ipl = ipl;
    if ipl == (SE_AST_OFFSET as i32) + 134340 {
        ipl = SE_PLUTO as i32;
    }
    let mut flag_u = (normalize_ephe_flag(iflag) as u32) & !(SEFLG_JPLHOR | SEFLG_JPLHOR_APPROX);
    if (flag_u & SEFLG_EPHE_FLAGS) == 0 {
        flag_u |= SEFLG_SWIEPH;
    }

    let snap = current_state_snapshot();
    let jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, flag_u as i32);
    let want_xyz = (flag_u & SEFLG_XYZ) != 0;
    let want_eq = (flag_u & SEFLG_EQUATORIAL) != 0;
    let want_rad = (flag_u & SEFLG_RADIANS) != 0;
    let want_sid = (flag_u & SEFLG_SIDEREAL) != 0;
    // The reference's sidereal nod/aps path works on the mean ecliptic: it
    // suppresses nutation in the output frame as well as in the ayanamsha.
    // J2000 output has no nutation either, whether or not SEFLG_NONUT is given.
    let want_j2k = (flag_u & SEFLG_J2000) != 0;
    let nonut = (flag_u & SEFLG_NONUT) != 0 || want_sid || want_j2k;
    let want_speed = (flag_u & SEFLG_SPEED) != 0;
    let is_helio = (flag_u & SEFLG_HELCTR) != 0;
    let is_bary = (flag_u & SEFLG_BARYCTR) != 0;
    let is_moseph = (flag_u & SEFLG_MOSEPH_LEGACY_BIT) != 0;

    let method_orig = method;
    let do_focal_point = (method & SE_NODBIT_FOPOINT as c_int) != 0;
    let method = method % SE_NODBIT_FOPOINT as c_int;
    let is_bar = (method & SE_NODBIT_OSCU_BAR as c_int) != 0;
    let mean_branch = (method == 0 || (method & SE_NODBIT_MEAN as c_int) != 0)
        && (((ipl as u32) <= SE_NEPTUNE) // SE_SUN is 0; a negative ipl wraps above SE_NEPTUNE
            || (ipl as u32) == SE_EARTH);

    // legacy engine rejects lunar points, fictitious bodies, and the Uranian bodies.
    if matches!(
        ipl as u32,
        SE_MEAN_NODE | SE_TRUE_NODE | SE_MEAN_APOG | SE_OSCU_APOG
    ) || ipl < 0
        || ((ipl as u32) >= SE_NPLANETS && (ipl as u32) <= SE_AST_OFFSET)
    {
        write_c_err(
            serr,
            &format!(
                "nodes/apsides for planet {ipl} are not implemented"
            ),
        );
        for p in [xnasc, xndsc, xperi, xaphe] {
            if !p.is_null() {
                let s = unsafe { std::slice::from_raw_parts_mut(p, 6) };
                s.fill(0.0);
            }
        }
        return -1;
    }

    let mut do_aberr = (flag_u & (SEFLG_TRUEPOS | SEFLG_NOABERR)) == 0;
    let mut do_defl = (flag_u & SEFLG_TRUEPOS) == 0 && (flag_u & SEFLG_NOGDEFL) == 0;
    if (ipl as u32) == SE_MOON {
        do_defl = false;
        if !is_helio {
            do_aberr = false;
        }
    }

    let ipli = if (ipl as u32) == SE_SUN {
        SE_EARTH as i32
    } else {
        ipl
    };
    let is_moon = (ipl as u32) == SE_MOON;

    // Frame quantities at the central epoch.
    let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, snap.bias_model);
    let p_mat = crate::frames::precession_j2000_to_date_matrix(jd_tt, snap.prec_model);
    let eps_date = fd.eps_mean;
    let eps_out = if want_j2k {
        crate::frames::mean_obliquity_rad(J2000, snap.prec_model)
    } else {
        eps_date
    };
    let bias_orbit = crate::frames::frame_bias_matrix(snap.bias_model);
    let bias_center = if (flag_u & SEFLG_ICRS) != 0 {
        crate::frames::frame_bias_matrix(crate::bindings::SEMOD_BIAS_NONE as i32)
    } else {
        bias_orbit
    };

    // Earth/Sun barycentric equatorial J2000 states (legacy engine save area).
    let tdb = tt_to_tdb(jd_tt);
    let (earth_p, earth_v, _moon_p, _moon_v, moon_geo_p, moon_geo_v, _src) =
        match eval_earth_moon_system(tdb, flag_u as i32) {
            Ok(v) => v,
            Err(e) => {
                write_c_err(serr, &e);
                return -1;
            }
        };
    let (sun_p_icrs, sun_v_icrs, _) = match eval_body_ssb_icrs(SE_SUN as i32, tdb, flag_u as i32)
    {
        Ok(v) => v,
        Err(e) => {
            write_c_err(serr, &e);
            return -1;
        }
    };
    let earth_center_p = mat3_apply(&bias_center, earth_p);
    let earth_center_v = mat3_apply(&bias_center, earth_v);
    let sun_center_p = mat3_apply(&bias_center, sun_p_icrs);
    let sun_center_v = mat3_apply(&bias_center, sun_v_icrs);

    // Heliocentric distance used for the osculating sample interval and the
    // barycentric-ellipse threshold (`swe_calc(tjd_et, ipli, iflg0)` x[2]).
    let helio_dist = if is_moon {
        norm3(moon_geo_p)
    } else if (ipli as u32) == SE_EARTH {
        norm3(sub3(earth_p, sun_p_icrs))
    } else {
        match eval_body_ssb_icrs(ipli, tdb, flag_u as i32) {
            Ok((p, _, _)) => norm3(sub3(p, sun_p_icrs)),
            Err(e) => {
                write_c_err(serr, &e);
                return -1;
            }
        }
    };
    let use_bar = is_bar && !is_moon && helio_dist > 6.0;

    // Observer position (legacy engine `swi_get_observer` / save area).
    let topo_site = if (flag_u & SEFLG_TOPOCTR) != 0 {
        site_icrs_au(tjd_ut, jd_tt, snap)
    } else {
        ([0.0; 3], [0.0; 3])
    };
    let mut xobs = [0.0f64; 6];
    if (flag_u & SEFLG_TOPOCTR) != 0 {
        xobs[0..3].copy_from_slice(&topo_site.0);
        xobs[3..6].copy_from_slice(&topo_site.1);
    }
    if is_helio || is_bary {
        if is_helio && !is_moseph {
            xobs[0..3].copy_from_slice(&sun_center_p);
            xobs[3..6].copy_from_slice(&sun_center_v);
        }
    } else if (ipl as u32) == SE_SUN && !is_moseph {
        xobs[0..3].copy_from_slice(&sun_center_p);
        xobs[3..6].copy_from_slice(&sun_center_v);
    } else {
        for j in 0..3 {
            xobs[j] += earth_center_p[j];
            xobs[j + 3] += earth_center_v[j];
        }
    }
    let xobs_pos = [xobs[0], xobs[1], xobs[2]];
    let xearth_def = if (flag_u & SEFLG_TOPOCTR) != 0 {
        add3(earth_center_p, topo_site.0)
    } else {
        earth_center_p
    };
    let xsun_def = sun_center_p;

    // Shared conversion from mean/true ecliptic of date to the requested frame.
    let finish = |raw: [f64; 3], is_true: bool| -> ([f64; 3], [f64; 3]) {
        let mut p = raw;
        if is_true && !nonut {
            p = mat3_apply(&rot_x(-fd.deps), p);
        }
        p = mat3_apply(&rot_x(-eps_date), p); // the raw points are on the ecliptic of date
        if is_true && !nonut {
            p = mat3_apply(&mat3_transpose(&fd.nut), p);
        }
        // to J2000
        p = mat3_apply(&mat3_transpose(&p_mat), p);
        // to barycenter
        if (ipli as u32) == SE_MOON {
            p = add3(p, earth_center_p);
        } else if !is_moseph && !use_bar {
            p = add3(p, sun_center_p);
        }
        // to correct center
        p = sub3(p, xobs_pos);
        if (ipl as u32) == SE_SUN && !is_helio && !is_bary {
            p = scale3(p, -1.0);
        }
        if do_defl {
            p = nodaps_deflect(p, xearth_def, xsun_def);
        }
        if do_aberr {
            p = nodaps_aberr(p, &xobs);
        }
        // precess to date
        let eq = if !want_j2k {
            mat3_apply(&p_mat, p)
        } else {
            p
        };
        let eq = if !nonut {
            mat3_apply(&fd.nut, eq)
        } else {
            eq
        };
        let mut ecl = mat3_apply(&rot_x(eps_out), eq);
        if !nonut {
            ecl = mat3_apply(&rot_x(fd.deps), ecl);
        }
        (ecl, eq)
    };

    let raw_points = |t: f64| -> Result<[[f64; 3]; 4], String> {
        if mean_branch {
            let (node, peri, incl, ecce, sema) = if (ipl as u32) == SE_MOON {
                let (n, pr) = nodaps_mean_lunar(t);
                (n, pr, 5.145_396_4, 0.054_900_489, 384_400.0 / AU_KM)
            } else {
                let t_c = (t - J2000) / DAYS_PER_JULIAN_CENTURY;
                let idx = NODAPS_IPL_TO_ELEM[ipl as usize];
                (
                    nodaps_poly(&NODAPS_EL_NODE[idx], t_c),
                    nodaps_poly(&NODAPS_EL_PERI[idx], t_c),
                    nodaps_poly(&NODAPS_EL_INCL[idx], t_c),
                    nodaps_poly(&NODAPS_EL_ECCE[idx], t_c),
                    nodaps_poly(&NODAPS_EL_SEMA[idx], t_c),
                )
            };
            let parg = nodaps_degnorm(peri - node);
            // swe_cotrans(xpe, xpe, -incl): rotate the orbital-plane point.
            let d = mat3_apply(
                &rot_x(-incl * DEG2RAD),
                nodaps_polar_rad(parg * DEG2RAD, 0.0, 1.0),
            );
            let (lon0, lat0, _) = cart_to_sph_rad(d);
            let lon = nodaps_degnorm(lon0 * RAD2DEG + node);
            let lat = lat0 * RAD2DEG;
            let peri_pt = nodaps_polar(lon, lat, sema * (1.0 - ecce));
            let ra = if do_focal_point {
                sema * ecce * 2.0
            } else {
                sema * (1.0 + ecce)
            };
            let aphe_pt = nodaps_polar(nodaps_degnorm(lon + 180.0), -lat, ra);
            let ea = 2.0
                * ((-parg * DEG2RAD / 2.0).tan() * ((1.0 - ecce) / (1.0 + ecce)).sqrt()).atan();
            let r_asc = sema * (ea.cos() - ecce) / (parg * DEG2RAD).cos();
            let ea2 = 2.0
                * (((180.0 - parg) * DEG2RAD / 2.0).tan()
                    * ((1.0 - ecce) / (1.0 + ecce)).sqrt())
                    .atan();
            let r_dsc = sema * (ea2.cos() - ecce) / ((180.0 - parg) * DEG2RAD).cos();
            let asc_pt = nodaps_polar(node, 0.0, r_asc);
            let dsc_pt = nodaps_polar(nodaps_degnorm(node + 180.0), 0.0, r_dsc);
            return Ok([asc_pt, dsc_pt, peri_pt, aphe_pt]);
        }

        // Osculating branch: raw ICRS orbit state of ipli.
        let tdb = tt_to_tdb(t);
        let orb = if is_moon {
            (moon_geo_p, moon_geo_v)
        } else if (ipli as u32) == SE_EARTH {
            // EMB heliocentric state.
            let emb_p = add3(sub3(earth_p, sun_p_icrs), scale3(moon_geo_p, 1.0 / (EARTH_MOON_MRAT + 1.0)));
            let emb_v = add3(sub3(earth_v, sun_v_icrs), scale3(moon_geo_v, 1.0 / (EARTH_MOON_MRAT + 1.0)));
            (emb_p, emb_v)
        } else {
            let (bp, bv, _) = eval_body_ssb_icrs(ipli, tdb, flag_u as i32)?;
            if use_bar {
                (bp, bv)
            } else {
                let (sp, sv, _) = eval_body_ssb_icrs(SE_SUN as i32, tdb, flag_u as i32)?;
                (sub3(bp, sp), sub3(bv, sv))
            }
        };
        let mut rp = mat3_apply(&bias_orbit, orb.0);
        let mut rv = mat3_apply(&bias_orbit, orb.1);
        let fd_t = get_or_eval_frame(t, snap.prec_model, snap.nut_model, snap.bias_model);
        let p_mat_t = crate::frames::precession_j2000_to_date_matrix(t, snap.prec_model);
        rp = mat3_apply(&p_mat_t, rp);
        rv = mat3_apply(&p_mat_t, rv);
        if !nonut {
            rp = mat3_apply(&fd_t.nut, rp);
            rv = mat3_apply(&fd_t.nut, rv);
        }
        rp = mat3_apply(&rot_x(fd_t.eps_mean), rp);
        rv = mat3_apply(&rot_x(fd_t.eps_mean), rv);
        if !nonut {
            rp = mat3_apply(&rot_x(fd_t.deps), rp);
            rv = mat3_apply(&rot_x(fd_t.deps), rv);
        }

        let gm = if is_moon {
            GM_EARTH_MOON_OSC
        } else {
            // `NODAPS_IPL_TO_ELEM` covers the Sun..Earth range only; Chiron,
            // Pholus and the main-belt asteroids are evaluated osculating too
            // (they have no mean-element polynomial), and their mass in the
            // two-body GM is simply the Sun's.
            let plm = if ((ipli as u32) >= SE_MERCURY && (ipli as u32) <= SE_PLUTO)
                || (ipli as u32) == SE_EARTH
            {
                let idx = if ipli >= 0 {
                    NODAPS_IPL_TO_ELEM[ipli as usize]
                } else {
                    0
                };
                1.0 / NODAPS_PLMASS[idx]
            } else {
                0.0
            };
            GM_SUN_AU3_D2 * (1.0 + plm)
        };
        let dzmin = if is_moon {
            1.0e-15
        } else {
            1.0e-15 * 10.0 * helio_dist
        };

        // Node direction from the intersection of the tangent line with the ecliptic.
        let mut vz = rv[2];
        if vz.abs() < dzmin {
            vz = dzmin;
        }
        let fac = rp[2] / vz;
        let sgn = if vz < 0.0 { -1.0 } else { 1.0 };
        let mut xn = [0.0f64; 3];
        for j in 0..3 {
            xn[j] = (rp[j] - fac * rv[j]) * sgn;
        }
        let xs = scale3(xn, -1.0);

        // Orbital elements.
        let rxy = (xn[0] * xn[0] + xn[1] * xn[1]).sqrt();
        let cosnode = xn[0] / rxy;
        let sinnode = xn[1] / rxy;
        let h = cross3(rp, rv);
        let c2 = dot3(h, h);
        let rxyz_h = c2.sqrt();
        let rxy_h = (h[0] * h[0] + h[1] * h[1]).sqrt();
        let sinincl = rxy_h / rxyz_h;
        let mut cosincl = (1.0 - sinincl * sinincl).max(0.0).sqrt();
        if h[2] < 0.0 {
            cosincl = -cosincl;
        }
        let cosu = rp[0] * cosnode + rp[1] * sinnode;
        let sinu = if sinincl.abs() > 1e-18 {
            rp[2] / sinincl
        } else {
            0.0
        };
        let uu = sinu.atan2(cosu);
        let rxyz = norm3(rp);
        let v2 = dot3(rv, rv);
        let sema = 1.0 / (2.0 / rxyz - v2 / gm);
        let pp = c2 / gm;
        let ecce = (1.0 - pp / sema).max(0.0).sqrt();
        let cos_e = if ecce > 1e-18 {
            (1.0 - rxyz / sema) / ecce
        } else {
            1.0
        };
        let sin_e = if ecce > 1e-18 {
            dot3(rp, rv) / (ecce * (sema * gm).sqrt())
        } else {
            0.0
        };
        let ny = 2.0 * (((1.0 + ecce) / (1.0 - ecce)).sqrt() * sin_e / (1.0 + cos_e)).atan();

        // Perihelion and aphelion in ecliptic coordinates.
        let lon_q = nodaps_mod2pi(uu - ny);
        let xq0 = nodaps_polar_rad(lon_q, 0.0, sema * (1.0 - ecce));
        let orb_rot = rot_x((-sinincl).atan2(cosincl));
        let xq = mat3_apply(&orb_rot, xq0);
        let (qlon, qlat, qr) = cart_to_sph_rad(xq);
        let alon = nodaps_mod2pi(qlon + sinnode.atan2(cosnode));
        let peri_pt = nodaps_polar_rad(alon, qlat, qr);
        let ra = if do_focal_point {
            sema * ecce * 2.0
        } else {
            sema * (1.0 + ecce)
        };
        let aphe_pt = nodaps_polar_rad(nodaps_mod2pi(alon + std::f64::consts::PI), -qlat, ra);

        // Correct node vector lengths using the osculating ellipse.
        let ny1 = nodaps_mod2pi(ny - uu);
        let ny2 = nodaps_mod2pi(ny1 + std::f64::consts::PI);
        let cos_e_r = (2.0
            * ((ny1 / 2.0).tan() / ((1.0 + ecce) / (1.0 - ecce)).sqrt()).atan())
        .cos();
        let cos_e2 = (2.0
            * ((ny2 / 2.0).tan() / ((1.0 + ecce) / (1.0 - ecce)).sqrt()).atan())
        .cos();
        let rn = sema * (1.0 - ecce * cos_e_r);
        let rn2 = sema * (1.0 - ecce * cos_e2);
        let ro = norm3(xn);
        let ro2 = norm3(xs);
        let asc_pt = if ro > 1e-18 {
            scale3(xn, rn / ro)
        } else {
            xn
        };
        let dsc_pt = if ro2 > 1e-18 {
            scale3(xs, rn2 / ro2)
        } else {
            xs
        };
        Ok([asc_pt, dsc_pt, peri_pt, aphe_pt])
    };

    let raw = match raw_points(jd_tt) {
        Ok(p) => p,
        Err(e) => {
            write_c_err(serr, &e);
            return -1;
        }
    };

    // Shared frame conversion.
    let mut pts = [[0.0f64; 3]; 4];
    let mut pts_eq = [[0.0f64; 3]; 4];
    for i in 0..4 {
        let (ecl, eq) = finish(raw[i], !mean_branch);
        pts[i] = ecl;
        pts_eq[i] = eq;
    }

    let mut r_sid_used = None;
    if want_sid {
        // the legacy engine's `swi_get_ayanamsa_ex` forces SEFLG_NONUT internally; the
        // wrapper leaves the caller's flag untouched.  Match that here: the
        // ayanamsha (and therefore the sidereal rotation) must be computed on
        // the mean ecliptic, or it differs by dpsi (~5.4").
        let (_, r_sid) = sidereal_ecliptic_info(
            jd_tt,
            (flag_u | SEFLG_NONUT) as i32,
            snap.sid_mode,
            snap.sid_t0_f64(),
            snap.sid_ayan_f64(),
            snap.prec_model,
            snap.nut_model,
            snap.bias_model,
            snap.deltat_model,
        );
        r_sid_used = Some(r_sid);
        for p in &mut pts {
            *p = mat3_apply(&r_sid, *p);
        }
    }

    // Velocities: the reference derives them from the time derivative of the
    // returned points, including observer motion, light-time/aberration and
    // frame rotation, not just the orbital-elements evolution.  Differentiate
    // the complete output state at t +/- dt by re-evaluating without SPEED so
    // all coordinate systems/flags stay consistent.
    let mut speeds = [[0.0f64; 3]; 4];
    if want_speed {
        let dt = if is_moon && (flag_u & SEFLG_TOPOCTR) == 0 {
            LUNAR_OSC_STEP
        } else if is_moon {
            NODAPS_NODE_CALC_INTV // diurnal parallax curves too fast for the wider step
        } else {
            NODAPS_NODE_CALC_INTV * 10.0 * helio_dist
        };
        if dt > 0.0 {
            // The sidereal rotation is applied at the central epoch only (its
            // derivative, the ayanamsha rate, is not part of the reference's
            // nod_aps speeds).  It also forces SEFLG_NONUT semantically.
            let mut flag_no_speed = flag_u & !SEFLG_SPEED;
            if want_sid {
                flag_no_speed = (flag_no_speed & !SEFLG_SIDEREAL) | SEFLG_NONUT;
            }
            let flag_no_speed = flag_no_speed as c_int;
            let mut pm = [[0.0f64; 6]; 4];
            let mut pp = [[0.0f64; 6]; 4];
            let rc_m = unsafe {
                swe_nod_aps_ut(
                    tjd_ut - dt,
                    ipl,
                    flag_no_speed,
                    method_orig,
                    pm[0].as_mut_ptr(),
                    pm[1].as_mut_ptr(),
                    pm[2].as_mut_ptr(),
                    pm[3].as_mut_ptr(),
                    std::ptr::null_mut(),
                )
            };
            let rc_p = unsafe {
                swe_nod_aps_ut(
                    tjd_ut + dt,
                    ipl,
                    flag_no_speed,
                    method_orig,
                    pp[0].as_mut_ptr(),
                    pp[1].as_mut_ptr(),
                    pp[2].as_mut_ptr(),
                    pp[3].as_mut_ptr(),
                    std::ptr::null_mut(),
                )
            };
            if rc_m >= 0 && rc_p >= 0 {
                let period = if want_rad {
                    std::f64::consts::TAU
                } else {
                    360.0
                };
                for i in 0..4 {
                    if want_xyz {
                        let mut v = [0.0f64; 3];
                        for j in 0..3 {
                            v[j] = (pp[i][j] - pm[i][j]) / (2.0 * dt);
                        }
                        if want_sid && !want_eq {
                            if let Some(r_sid) = r_sid_used {
                                v = mat3_apply(&r_sid, v);
                            }
                        }
                        speeds[i] = v;
                    } else {
                        for j in 0..3 {
                            let mut d = pp[i][j] - pm[i][j];
                            if j == 0 {
                                d = (d + period * 0.5).rem_euclid(period) - period * 0.5;
                            }
                            speeds[i][j] = d / (2.0 * dt);
                        }
                    }
                }
            }
        }
    }

    let out_ptrs = [xnasc, xndsc, xperi, xaphe];
    for (idx, &ptr_out) in out_ptrs.iter().enumerate() {
        if ptr_out.is_null() {
            continue;
        }
        let s = unsafe { std::slice::from_raw_parts_mut(ptr_out, 6) };
        // legacy engine returns no nodes for the Earth (and therefore the geocentric Sun).
        if idx <= 1 && (ipli as u32) == SE_EARTH {
            s[0..6].copy_from_slice(&[0.0; 6]);
            continue;
        }
        let use_eq = want_eq;
        let p = if use_eq { pts_eq[idx] } else { pts[idx] };
        if want_xyz {
            s[0..3].copy_from_slice(&p);
            s[3..6].copy_from_slice(&speeds[idx]);
        } else {
            let (mut sph, _) = cart_to_sph_vel(p, [0.0; 3]);
            if want_rad {
                sph[0] *= DEG2RAD;
                sph[1] *= DEG2RAD;
            }
            s[0..3].copy_from_slice(&sph);
            s[3..6].copy_from_slice(&speeds[idx]);
        }
    }
    0
}

/// Physical ephemeris `swe_pheno_ut`: phase angle, illuminated fraction, elongation, apparent diameter, V mag.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_pheno_ut(
    tjd_ut: f64,
    ipl: c_int,
    iflag: c_int,
    attr: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if !tjd_ut.is_finite() || attr.is_null() {
        write_c_err(serr, "Invalid parameter in swe_pheno_ut");
        return -1;
    }
    if (23..40).contains(&ipl) || ipl < 0 {
        write_c_err(serr, &format!("illegal planet number {ipl}."));
        return -1;
    }
    let snap = current_state_snapshot();
    let allowed = SEFLG_SWIEPH
        | SEFLG_JPLEPH
        | SEFLG_TRUEPOS
        | SEFLG_J2000
        | SEFLG_NONUT
        | SEFLG_NOGDEFL
        | SEFLG_NOABERR
        | SEFLG_TOPOCTR;
    let mut ph_flag = (normalize_ephe_flag(iflag) as u32) & allowed;
    if (ph_flag & (SEFLG_SWIEPH | SEFLG_JPLEPH)) == 0 {
        ph_flag |= SEFLG_SWIEPH;
    }
    let mut jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, ph_flag as i32);

    let eval_err = |e: String| -> c_int {
        write_c_err(serr, &e);
        -1
    };

    let mut geo_xyz_res = match calc_internal(jd_tt, false, ipl, (ph_flag | SEFLG_XYZ) as i32) {
        Ok(v) => v,
        Err(e) => return eval_err(e),
    };
    let req_ephe = ph_flag & (SEFLG_SWIEPH | SEFLG_JPLEPH);
    let used_ephe = (geo_xyz_res.1 as u32) & (SEFLG_SWIEPH | SEFLG_JPLEPH);
    if used_ephe != 0 && used_ephe != req_ephe {
        ph_flag = (ph_flag & !(SEFLG_SWIEPH | SEFLG_JPLEPH)) | used_ephe;
        jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, ph_flag as i32);
        geo_xyz_res = match calc_internal(jd_tt, false, ipl, (ph_flag | SEFLG_XYZ) as i32) {
            Ok(v) => v,
            Err(e) => return eval_err(e),
        };
    }
    let body_geo = [geo_xyz_res.0[0], geo_xyz_res.0[1], geo_xyz_res.0[2]];
    let lbr = match calc_internal(jd_tt, false, ipl, ph_flag as i32) {
        Ok(v) => v.0,
        Err(e) => return eval_err(e),
    };
    let delta = lbr[2].max(1e-12);

    let ipl_u = ipl as u32;
    let is_sun = ipl_u == SE_SUN;
    let is_earth = ipl_u == SE_EARTH;
    let skip_phase = matches!(
        ipl_u,
        SE_SUN | SE_EARTH | SE_MEAN_NODE | SE_TRUE_NODE | SE_MEAN_APOG | SE_OSCU_APOG
    );

    // Sun geocentric vector is needed both for elongation and for the
    // heliocentric-Sun direction used by the Saturn ring model.
    let sun_geo = if ipl_u == SE_SUN {
        body_geo
    } else {
        match calc_internal(jd_tt, false, SE_SUN as i32, (ph_flag | SEFLG_XYZ) as i32) {
            Ok(v) => [v.0[0], v.0[1], v.0[2]],
            Err(e) => return eval_err(e),
        }
    };

    let lt_days = if (ph_flag & SEFLG_TRUEPOS) != 0 {
        0.0
    } else {
        delta / C_AUD
    };
    let t_hel = jd_tt - lt_days;
    let mut phase_angle_deg = 0.0_f64;
    let mut illum_frac = 0.0_f64;
    let mut lbr2 = [0.0_f64; 6];
    if !skip_phase {
        let helio_mask = SEFLG_SWIEPH
            | SEFLG_JPLEPH
            | SEFLG_TRUEPOS
            | SEFLG_J2000
            | SEFLG_NONUT
            | SEFLG_NOABERR;
        let helio_flag = (ph_flag & helio_mask) | SEFLG_HELCTR;
        let hel_xyz = match calc_internal(t_hel, false, ipl, (helio_flag | SEFLG_XYZ) as i32) {
            Ok(v) => v.0,
            Err(e) => return eval_err(e),
        };
        let helio_x = [hel_xyz[0], hel_xyz[1], hel_xyz[2]];
        lbr2 = match calc_internal(t_hel, false, ipl, helio_flag as i32) {
            Ok(v) => v.0,
            Err(e) => return eval_err(e),
        };
        let cross = cross3(body_geo, helio_x);
        let dot = dot3(body_geo, helio_x);
        phase_angle_deg = cross3_norm(cross).atan2(dot) * RAD2DEG;
        if !phase_angle_deg.is_finite() {
            phase_angle_deg = 0.0;
        }
        // atan2 gives the unsigned angle [0, 180] for opposite vectors.
        illum_frac = 0.5 * (1.0 + phase_angle_deg.to_radians().cos());
    }

    // Elongation: angle at Earth between Sun and body
    let elong_deg = if is_sun || is_earth {
        0.0
    } else {
        // Elongation is the unsigned angle between the two geocentric
        // direction vectors; `atan2(|cross|, dot)` avoids precision loss
        // near 0 deg (Swiss Ephemeris 3.00 change).
        let cross = cross3(body_geo, sun_geo);
        let dot = dot3(body_geo, sun_geo);
        cross3_norm(cross).atan2(dot) * RAD2DEG
    };

    // Apparent equatorial radii in km (black-box calibrated against the
    // reference planetary diameter table).
    let r_km_opt: Option<f64> = match ipl_u {
        SE_SUN => Some(696_000.0),
        SE_MOON => Some(1_737.5),
        SE_MERCURY => Some(2_439.4),
        SE_VENUS => Some(6_051.8),
        SE_MARS => Some(3_389.5),
        SE_JUPITER => Some(69_911.0),
        SE_SATURN => Some(58_232.0),
        SE_URANUS => Some(25_362.0),
        SE_NEPTUNE => Some(24_622.0),
        SE_PLUTO => Some(1_188.3),
        SE_CHIRON => Some(135.685),
        SE_PHOLUS => Some(145.0),
        SE_CERES => Some(469.7),
        SE_PALLAS => Some(272.5),
        SE_JUNO => Some(123.298),
        SE_VESTA => Some(262.7),
        _ => None,
    };
    let diam_deg = if ipl_u == SE_EARTH {
        180.0
    } else if let Some(r_km) = r_km_opt {
        let half_ratio = r_km / (delta * AU_KM);
        if half_ratio >= 1.0 {
            180.0
        } else {
            2.0 * half_ratio.asin() * RAD2DEG
        }
    } else {
        0.0
    };

    // Mallama & Hilton (2018) V-magnitude formulas
    let body_helio = sub3(body_geo, sun_geo);
    let r = if lbr2[2] > 0.0 {
        lbr2[2]
    } else {
        norm3(body_helio).max(1e-12)
    };
    let dist_term = 5.0 * (r * delta).log10();
    let i_d = phase_angle_deg;
    let hg_mag = |h: f64, g: f64| -> f64 {
        let t = (0.5 * i_d * DEG2RAD).tan();
        let (phi1, phi2) = if t > 0.0 {
            (
                (-3.33 * t.powf(0.63)).exp(),
                (-1.87 * t.powf(1.22)).exp(),
            )
        } else {
            (1.0, 1.0)
        };
        let phase = (1.0 - g) * phi1 + g * phi2;
        h + dist_term - 2.5 * phase.max(1e-300).log10()
    };
    let v_mag = match ipl_u {
        SE_SUN => -26.86 + 5.0 * delta.log10(),
        SE_MOON => {
            if i_d > 147.138_546_5 {
                4.356_047_677_5
                    - 7.5 * (180.0 - i_d).max(1e-4).log10()
                    + 5.0 * (r * delta * AU_KM / 384_400.0).log10()
            } else {
                -21.62
                    + 0.026 * i_d
                    + 4e-9 * i_d.powi(4)
                    + 5.0 * (r * delta * AU_KM / 6_378.137).log10()
            }
        }
        SE_MERCURY => {
            -0.613
                + dist_term
                + 6.3280e-2 * i_d
                - 1.6336e-3 * i_d.powi(2)
                + 3.3644e-5 * i_d.powi(3)
                - 3.4265e-7 * i_d.powi(4)
                + 1.6893e-9 * i_d.powi(5)
                - 3.0334e-12 * i_d.powi(6)
        }
        SE_VENUS => {
            if i_d <= 163.7 {
                -4.384
                    + dist_term
                    - 1.044e-3 * i_d
                    + 3.687e-4 * i_d.powi(2)
                    - 2.814e-6 * i_d.powi(3)
                    + 8.938e-9 * i_d.powi(4)
            } else {
                236.058_28 - 2.819_14 * i_d + 8.390_34e-3 * i_d.powi(2) + dist_term
            }
        }
        SE_MARS => -1.601 + dist_term + 0.022_67 * i_d - 0.000_130_2 * i_d.powi(2),
        SE_JUPITER => -9.395 + dist_term - 0.000_37 * i_d + 0.000_616 * i_d.powi(2),
        SE_SATURN => {
            let t_c = (t_hel - J2000) / DAYS_PER_JULIAN_CENTURY;
            let inc =
                (28.075_216 - 0.012_998 * t_c + 0.000_004 * t_c * t_c) * DEG2RAD;
            let om =
                (169.508_470 + 1.394_681 * t_c + 0.000_412 * t_c * t_c) * DEG2RAD;
            let sat_b = |lon_deg: f64, lat_deg: f64| -> f64 {
                let (sl, cl) = (lon_deg * DEG2RAD).sin_cos();
                let (sb, cb) = (lat_deg * DEG2RAD).sin_cos();
                inc.sin() * cb * sl * om.cos()
                    - inc.sin() * cb * cl * om.sin()
                    - inc.cos() * sb
            };
            let s_be = sat_b(lbr[0], lbr[1]);
            let s_bs = sat_b(lbr2[0], lbr2[1]);
            let sin_b = if s_be * s_bs > 0.0 {
                (0.5 * (s_be.asin() + s_bs.asin())).sin().abs()
            } else {
                0.0
            };
            -8.914 + dist_term - 1.825 * sin_b + 0.026 * i_d
                - 0.378 * sin_b * (-2.25 * i_d).exp()
        }
        SE_URANUS => -7.16 + dist_term + 0.006_587 * i_d + 0.000_104_5 * i_d.powi(2),
        SE_NEPTUNE => {
            let year = 2000.0 + (jd_tt - 2_451_544.5) / 365.25;
            let v0 = if year <= 1980.0 {
                -6.89
            } else if year >= 2000.0 {
                -7.00
            } else {
                -6.89 + (year - 1980.0) * (-0.11 / 20.0)
            };
            v0 + dist_term
        }
        SE_PLUTO => -1.00 + dist_term,
        SE_CHIRON => hg_mag(6.5, 0.15),
        SE_PHOLUS => hg_mag(7.0, 0.15),
        SE_CERES => hg_mag(3.34, 0.12),
        SE_PALLAS => hg_mag(4.13, 0.11),
        SE_JUNO => hg_mag(5.33, 0.32),
        SE_VESTA => hg_mag(3.20, 0.32),
        _ => 0.0,
    };

    // Horizontal parallax is populated for the Moon only. The reference uses
    // the geometric (no light-time) distance for this quantity even though the
    // apparent diameter uses the apparent distance.
    let horiz_parallax_deg = if ipl_u == SE_MOON {
        if (ph_flag & SEFLG_TOPOCTR) != 0 {
            let geo_flag = (ph_flag & !SEFLG_TOPOCTR) | SEFLG_XYZ;
            match calc_internal(jd_tt, false, ipl, geo_flag as i32) {
                Ok((g, _)) => {
                    let g3 = [g[0], g[1], g[2]];
                    let cross = cross3(body_geo, g3);
                    let dot = dot3(body_geo, g3);
                    cross3_norm(cross).atan2(dot) * RAD2DEG
                }
                Err(_) => {
                    let true_flag = (ph_flag & !SEFLG_SPEED) | SEFLG_TRUEPOS | SEFLG_XYZ;
                    let delta_true = match calc_internal(jd_tt, false, ipl, true_flag as i32) {
                        Ok(v) => cross3_norm([v.0[0], v.0[1], v.0[2]]).max(1e-12),
                        Err(_) => delta,
                    };
                    (6_378.137 / (delta_true * AU_KM)).min(1.0).asin() * RAD2DEG
                }
            }
        } else {
            let true_flag = (ph_flag & !SEFLG_SPEED) | SEFLG_TRUEPOS | SEFLG_XYZ;
            let delta_true = match calc_internal(jd_tt, false, ipl, true_flag as i32) {
                Ok(v) => cross3_norm([v.0[0], v.0[1], v.0[2]]).max(1e-12),
                Err(_) => delta,
            };
            (6_378.137 / (delta_true * AU_KM)).min(1.0).asin() * RAD2DEG
        }
    } else {
        0.0
    };

    let out = unsafe { std::slice::from_raw_parts_mut(attr, 20) };
    out.fill(0.0);
    out[0] = phase_angle_deg;
    out[1] = illum_frac;
    out[2] = elong_deg;
    out[3] = diam_deg;
    out[4] = v_mag;
    out[5] = horiz_parallax_deg;
    ph_flag as c_int
}

#[inline]
fn cross3_norm(v: [f64; 3]) -> f64 {
    (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).sqrt()
}

#[inline]
fn sun_moon_elong_signed(jd_ut: f64, iflag: i32) -> Result<(f64, f64, f64, f64, f64), String> {
    let mut serr = [0 as c_char; 256];
    let mut xs = [0.0; 6];
    let mut xm = [0.0; 6];
    let fl = (normalize_ephe_flag(iflag) as u32 & SEFLG_EPHE_FLAGS) as i32;
    let rcs = unsafe { swe_calc_ut(jd_ut, SE_SUN as i32, fl, xs.as_mut_ptr(), serr.as_mut_ptr()) };
    let rcm = unsafe { swe_calc_ut(jd_ut, SE_MOON as i32, fl, xm.as_mut_ptr(), serr.as_mut_ptr()) };
    if rcs < 0 || rcm < 0 {
        return Err("Sun/Moon calc failed during eclipse search".to_string());
    }
    Ok((xs[0], xm[0], xm[1], xm[2], xs[2]))
}

fn wrap_deg_signed(d: f64) -> f64 {
    let mut x = d.rem_euclid(360.0);
    if x > 180.0 {
        x -= 360.0;
    }
    x
}

fn refine_greatest_eclipse_ut(t_center: f64, is_lunar: bool, ifl: i32) -> (f64, f64, f64, f64, f64) {
    let target_elong = if is_lunar { 180.0 } else { 0.0 };
    let sep_sq = |t: f64| -> f64 {
        if let Ok((sl, ml, lat_m, _, _)) = sun_moon_elong_signed(t, ifl) {
            let dl = wrap_deg_signed(ml - sl - target_elong) * (lat_m * DEG2RAD).cos();
            dl * dl + lat_m * lat_m
        } else {
            f64::INFINITY
        }
    };
    let mut a = t_center - 0.08;
    let mut b = t_center + 0.08;
    let gr = 0.5 * (5.0_f64.sqrt() - 1.0);
    let mut c = b - gr * (b - a);
    let mut d = a + gr * (b - a);
    let mut fc = sep_sq(c);
    let mut fd = sep_sq(d);
    for _ in 0..24 {
        if fc < fd {
            b = d;
            d = c;
            fd = fc;
            c = b - gr * (b - a);
            fc = sep_sq(c);
        } else {
            a = c;
            c = d;
            fc = fd;
            d = a + gr * (b - a);
            fd = sep_sq(d);
        }
    }
    let t_best = 0.5 * (a + b);
    if let Ok((_, _, lat_m, dist_m, dist_s)) = sun_moon_elong_signed(t_best, ifl) {
        (t_best, lat_m, dist_m, dist_s, sep_sq(t_best).sqrt())
    } else {
        (t_center, 90.0, 0.0026, 1.0, 90.0)
    }
}

#[derive(Clone, Copy)]
struct BesselSample {
    gamma: f64,
    rho_limb: f64,
    l1_fp: f64,
    cos_f1: f64,
    cos_f2: f64,
    l2_center: f64,
    l2_limb: f64,
    ra_diff_deg: f64,
}

fn eval_bessel_solar(jd_ut: f64, ifl: i32) -> Result<BesselSample, String> {
    let ephe = (normalize_ephe_flag(ifl) as u32 & SEFLG_EPHE_FLAGS) as i32;
    let eq_xyz = (ephe as u32 | SEFLG_EQUATORIAL | SEFLG_XYZ) as i32;
    let (xs, _) = calc_internal(jd_ut, true, SE_SUN as i32, eq_xyz)?;
    let (xm, _) = calc_internal(jd_ut, true, SE_MOON as i32, eq_xyz)?;
    let rs = [xs[0], xs[1], xs[2]];
    let rm = [xm[0], xm[1], xm[2]];
    let g_vec = sub3(rs, rm);
    let g_au = norm3(g_vec).max(1e-9);
    let k_hat = scale3(g_vec, 1.0 / g_au);
    let xy_len = (k_hat[0] * k_hat[0] + k_hat[1] * k_hat[1]).sqrt();
    let i_hat = if xy_len > 1e-12 {
        [-k_hat[1] / xy_len, k_hat[0] / xy_len, 0.0]
    } else {
        [1.0, 0.0, 0.0]
    };
    let j_hat = cross3(k_hat, i_hat);

    let r_m_re = scale3(rm, 1.0 / WGS84_A_AU);
    let x = dot3(r_m_re, i_hat);
    let y = dot3(r_m_re, j_hat);
    let d_m = dot3(r_m_re, k_hat);
    let gamma = (x * x + y * y).sqrt();

    // Oblate Earth radius along meridian component y
    let sin_n = if gamma > 1e-12 { y / gamma } else { 0.0 };
    let rho_limb = 1.0 - WGS84_F * j_hat[2] * j_hat[2] * sin_n * sin_n;

    const R_SUN_RE: f64 = 696_000.0 / 6_378.137;
    const K_MOON_UMB: f64 = 0.272_281;
    const K_MOON_PEN: f64 = 0.272_507_6;
    let d_sm_re = g_au / WGS84_A_AU;
    let sin_f1 = ((R_SUN_RE + K_MOON_PEN) / d_sm_re).clamp(0.0, 0.5);
    let sin_f2 = ((R_SUN_RE - K_MOON_UMB) / d_sm_re).clamp(0.0, 0.5);
    let cos_f1 = (1.0 - sin_f1 * sin_f1).sqrt();
    let cos_f2 = (1.0 - sin_f2 * sin_f2).sqrt();
    let tan_f1 = sin_f1 / cos_f1;
    let tan_f2 = sin_f2 / cos_f2;

    let l1_fp = d_m * tan_f1 + K_MOON_PEN / cos_f1;
    let l2_limb = K_MOON_UMB / cos_f2 - d_m * tan_f2;
    let z_sub = (1.0 - x * x - y * y).max(0.0).sqrt();
    let l2_center = K_MOON_UMB / cos_f2 - (d_m - z_sub) * tan_f2;

    let ra_s = rs[1].atan2(rs[0]) * RAD2DEG;
    let ra_m = rm[1].atan2(rm[0]) * RAD2DEG;
    let ra_diff_deg = wrap_deg_signed(ra_m - ra_s);

    Ok(BesselSample {
        gamma,
        rho_limb,
        l1_fp,
        cos_f1,
        cos_f2,
        l2_center,
        l2_limb,
        ra_diff_deg,
    })
}

fn bisect_root(mut a: f64, mut b: f64, mut fa: f64, mut fb: f64, f: &dyn Fn(f64) -> f64) -> f64 {
    if fa * fb > 0.0 {
        return 0.5 * (a + b);
    }
    for _ in 0..24 {
        let mid = 0.5 * (a + b);
        let fm = f(mid);
        if (fa <= 0.0 && fm <= 0.0) || (fa >= 0.0 && fm >= 0.0) {
            a = mid;
            fa = fm;
        } else {
            b = mid;
            fb = fm;
        }
    }
    let _ = fb;
    0.5 * (a + b)
}

/// Global solar / lunar eclipse search: clean-room Besselian-free implementation in
/// `crate::eclipse` (more accurate than the reference-mirroring variant on every Suite 5 case).
pub use crate::eclipse::{swe_lun_eclipse_when, swe_sol_eclipse_when_glob};


fn lunar_eclipse_geom(jd_ut: f64, ifl: i32) -> Result<(f64, f64, f64, f64), String> {
    let (sl, ml, lat_m, dist_m, dist_s) = sun_moon_elong_signed(jd_ut, ifl)?;
    let dl = wrap_deg_signed(ml - sl - 180.0) * (lat_m * DEG2RAD).cos();
    let sep = (dl * dl + lat_m * lat_m).sqrt() * DEG2RAD;
    let pi_m = (WGS84_A_AU / dist_m).asin();
    let pi_s = (WGS84_A_AU / dist_s).asin();
    let s_sun = (696_000.0 / (dist_s * AU_KM)).asin();
    let s_moon = (1_737.4 / (dist_m * AU_KM)).asin();
    const DANJON: f64 = 1.0 + 1.0 / 85.0;
    let f_pen = (pi_m + pi_s + s_sun) * DANJON;
    let f_umb = (pi_m + pi_s - s_sun) * DANJON;
    Ok((sep, f_pen, f_umb, s_moon))
}


#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_deltat_ex(tjd: f64, ephe_flag: c_int, serr: *mut c_char) -> f64 {
    let _ = serr;
    let snap = current_state_snapshot();
    deltat_sec_with_model(tjd, snap.deltat_model, ephe_flag) / SEC_PER_DAY
}

/// `swe_deltat`: ΔT in days for the default (SWIEPH) ephemeris; part of the classic ABI.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_deltat(tjd: f64) -> f64 {
    unsafe { swe_deltat_ex(tjd, SEFLG_SWIEPH as c_int, std::ptr::null_mut()) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_get_ayanamsa_ex_ut(
    tjd_ut: f64,
    ephe_flag: c_int,
    daya: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if !tjd_ut.is_finite() || daya.is_null() {
        write_c_err(serr, "Invalid parameter in swe_get_ayanamsa_ex_ut");
        return -1;
    }
    let mut flag_u = normalize_ephe_flag(ephe_flag) as u32;
    let caller_nonut = (flag_u & SEFLG_NONUT) != 0;
    if (flag_u & SEFLG_EPHE_FLAGS) == 0 {
        flag_u |= SEFLG_SWIEPH;
    }
    let snap = current_state_snapshot();
    let jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, flag_u as i32);
    let _ = (&FRAME_HITS, &FRAME_MISSES);
    // legacy engine computes the ayanamsha on the mean ecliptic (no nutation) and then
    // adds nutation in longitude afterwards unless the caller asked for NONUT.
    // `swi_get_ayanamsa_ex` ignores the frame bits: only SE_SIDBIT_ECL_DATE
    // switches away from the traditional vernal-point projection, so SSY_PLANE
    // and ECL_T0 must not alter the scalar ayanamsha here.
    let ayan_mode = snap.sid_mode
        & (0xFF | SE_SIDBIT_ECL_DATE as i32 | SE_SIDBIT_NO_PREC_OFFSET as i32);
    let (ay, _) = sidereal_ecliptic_info(
        jd_tt,
        (flag_u | SEFLG_SIDEREAL | SEFLG_NONUT) as i32,
        ayan_mode,
        snap.sid_t0_f64(),
        snap.sid_ayan_f64(),
        snap.prec_model,
        snap.nut_model,
        snap.bias_model,
        snap.deltat_model,
    );
    let ay_out = if caller_nonut {
        ay
    } else {
        let (dpsi, _) = compute_nutation_rad(jd_tt, snap.nut_model, snap.prec_model);
        (ay + dpsi * RAD2DEG).rem_euclid(360.0)
    };
    unsafe { *daya = ay_out };
    let mut ret = flag_u;
    if !caller_nonut {
        ret &= !SEFLG_NONUT;
    }
    (ret & (SEFLG_EPHE_FLAGS | SEFLG_NONUT)) as c_int
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_get_ayanamsa_name(isidmode: c_int) -> *const c_char {
    // Static NUL-terminated table avoids per-call leaks or dangling pointers
    let idx = (isidmode as u32) & 0xFF;
    const STATIC_NAMES: [&[u8]; 47] = [
        b"Fagan/Bradley\0",
        b"Lahiri\0",
        b"De Luce\0",
        b"Raman\0",
        b"Usha/Shashi\0",
        b"Krishnamurti\0",
        b"Djwhal Khul\0",
        b"Yukteshwar\0",
        b"J.N. Bhasin\0",
        b"Babylonian/Kugler 1\0",
        b"Babylonian/Kugler 2\0",
        b"Babylonian/Kugler 3\0",
        b"Babylonian/Huber\0",
        b"Babylonian/Eta Piscium\0",
        b"Babylonian/Aldebaran = 15 Tau\0",
        b"Hipparchos\0",
        b"Sassanian\0",
        b"Galact. Center = 0 Sag\0",
        b"J2000\0",
        b"J1900\0",
        b"B1950\0",
        b"Suryasiddhanta\0",
        b"Suryasiddhanta, mean Sun\0",
        b"Aryabhata\0",
        b"Aryabhata, mean Sun\0",
        b"SS Revati\0",
        b"SS Citra\0",
        b"True Citra\0",
        b"True Revati\0",
        b"True Pushya (PVRN Rao)\0",
        b"Galactic Center (Gil Brand)\0",
        b"Galactic Equator (IAU1958)\0",
        b"Galactic Equator\0",
        b"Galactic Equator mid-Mula\0",
        b"Skydram (Mardyks)\0",
        b"True Mula (Chandra Hari)\0",
        b"Dhruva/Gal.Center/Mula (Wilhelm)\0",
        b"Aryabhata 522\0",
        b"Babylonian/Britton\0",
        b"\"Vedic\"/Sheoran\0",
        b"Cochrane (Gal.Center = 0 Cap)\0",
        b"Galactic Equator (Fiorenza)\0",
        b"Vettius Valens\0",
        b"Lahiri 1940\0",
        b"Lahiri VP285\0",
        b"Krishnamurti-Senthilathiban\0",
        b"Lahiri ICRC\0",
    ];
    let _ = ayanamsha_name(isidmode);
    if (idx as usize) < STATIC_NAMES.len() {
        STATIC_NAMES[idx as usize].as_ptr() as *const c_char
    } else if idx == 100 {
        b"Rohini-paksha (Aldebaran 16Ta40)\0".as_ptr() as *const c_char
    } else if idx == 101 {
        b"Dulakara (zero 232 CE)\0".as_ptr() as *const c_char
    } else if idx == 255 {
        b"User\0".as_ptr() as *const c_char
    } else {
        b"Fagan/Bradley\0".as_ptr() as *const c_char
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_get_denum() -> c_int {
    ensure_auto_mounted(None);
    active_ephe_num(0)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_version(svers: *mut c_char) -> *mut c_char {
    if svers.is_null() {
        return svers;
    }
    const VER: &[u8] = b"LaminarOne-CleanRoom-1.0 (DE441)\0";
    unsafe { ptr::copy_nonoverlapping(VER.as_ptr() as *const c_char, svers, VER.len()) };
    svers
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_julday(
    year: c_int,
    month: c_int,
    day: c_int,
    hour: f64,
    gregflag: c_int,
) -> f64 {
    julday(year, month, day, hour, gregflag)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_revjul(
    jd: f64,
    gregflag: c_int,
    jyear: *mut c_int,
    jmon: *mut c_int,
    jday: *mut c_int,
    jhour: *mut f64,
) {
    let (y, m, d, h) = revjul(jd, gregflag);
    unsafe {
        if !jyear.is_null() {
            *jyear = y;
        }
        if !jmon.is_null() {
            *jmon = m;
        }
        if !jday.is_null() {
            *jday = d;
        }
        if !jhour.is_null() {
            *jhour = h;
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_set_ephe_path(path: *const c_char) {
    let s = if path.is_null() {
        String::new()
    } else {
        unsafe { CStr::from_ptr(path) }.to_string_lossy().into_owned()
    };
    crate::cache::set_ephe_path(&s);
    if !s.is_empty() {
        ensure_auto_mounted(Some(&s));
    } else {
        ensure_auto_mounted(None);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_set_topo(geolon: f64, geolat: f64, geoalt: f64) {
    crate::cache::set_topo(geolon, geolat, geoalt);
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_set_sid_mode(sid_mode: c_int, t0: f64, ayan_t0: f64) {
    crate::cache::set_sid_mode(sid_mode, t0, ayan_t0);
}

/// Non-cache-invalidating variant when `(sid_mode, t0, ayan_t0)` is already active.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_set_sid_mode_if_changed(sid_mode: c_int, t0: f64, ayan_t0: f64) {
    crate::cache::set_sid_mode(sid_mode, t0, ayan_t0);
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_set_astro_models(samod: *const c_char, iflag: c_int) {
    let _ = iflag;
    let mut models = [0i32; 8];
    if !samod.is_null() {
        let s = unsafe { CStr::from_ptr(samod) }.to_string_lossy();
        for (i, part) in s.split(',').take(8).enumerate() {
            if let Ok(v) = part.trim().parse::<i32>() {
                models[i] = v;
            }
        }
    }
    crate::cache::set_astro_models(models);
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_get_astro_models(
    samod: *mut c_char,
    sdet: *mut c_char,
    iflag: c_int,
) {
    // SE3: a non-NULL samod is an input model specification (empty resets to
    // defaults); NULL describes the currently active models. The buffer is
    // not overwritten.
    if !samod.is_null() {
        let mut models = [0i32; 8];
        let s = unsafe { CStr::from_ptr(samod) }.to_string_lossy();
        for (i, part) in s.split(',').take(8).enumerate() {
            if let Ok(v) = part.trim().parse::<i32>() {
                models[i] = v;
            }
        }
        crate::cache::set_astro_models(models);
    }
    let snap = current_state_snapshot();
    let models = [
        snap.deltat_model,
        snap.prec_model,
        0,
        snap.nut_model,
        snap.bias_model,
        0,
        0,
        snap.sidt_model,
    ];
    let samod_str = models
        .iter()
        .map(|v| v.to_string())
        .collect::<Vec<_>>()
        .join(",");
    if !sdet.is_null() {
        let flag = iflag as u32;
        let _ = flag;
        let eph = if (flag & SEFLG_JPLEPH) != 0 {
            "JPL eph. 441"
        } else {
            "Swiss Ephemeris compressed files sepl*"
        };
        let tid = crate::cache::get_tid_acc();
        let delta_names = [
            "Morrison/Stephenson/Hohenkerk/Zawilski 2020 (default)",
            "Stephenson & Morrison 1984",
            "Stephenson 1997",
            "Morrison & Stephenson 2004",
            "Espenak & Meeus 2006",
            "Stephenson, Morrison & Hohenkerk 2016",
            "Morrison/Stephenson/Hohenkerk/Zawilski 2020",
            "Classic annual table (pre-2016)",
        ];
        let di = (snap.deltat_model.max(0) as usize).min(delta_names.len() - 1);
        let prec_names = [
            "Vondrak 2011 (+-2000 years), Owen 1990 beyond",
            "IAU 1976",
            "Laskar 1986",
            "Bretagnon 2003",
            "IAU 2000",
            "IAU 2006",
            "Vondrak 2011",
            "Owen 1990",
            "Newcomb",
        ];
        let pi = (snap.prec_model.max(0) as usize).min(prec_names.len() - 1);
        let nut_names = [
            "IAU 2000B (Mathews)",
            "IAU 1980",
            "IAU 2000A",
            "IAU 2000B",
        ];
        let ni = (snap.nut_model.max(0) as usize).min(nut_names.len() - 1);
        let bias_names = ["None", "IAU 2000", "IAU 2006"];
        let bi = (snap.bias_model.max(0) as usize).min(bias_names.len() - 1);
        let sidt_names = [
            "IERS Convention 2010 + long-term extension by Astrodienst",
            "IAU 1976",
            "IAU 2006",
            "Long-term extension by Astrodienst",
        ];
        let si = (snap.sidt_model.max(0) as usize).min(sidt_names.len() - 1);
        let text = format!(
            "{}; tidal acc. Moon used by SE: {:.4}\nDelta T (long-term): {}\nPrecession: {}\nNutation: {}\nFrame bias: {}\nSid. time: {}\nswetest parameters:      D P P N B J J S\n                    -amod{}, -tidacc{:.6}\n",
            eph,
            tid,
            delta_names[di],
            prec_names[pi],
            nut_names[ni],
            bias_names[bi],
            sidt_names[si],
            samod_str,
            tid
        );
        let bytes = text.as_bytes();
        let n = bytes.len().min(2047);
        unsafe {
            ptr::copy_nonoverlapping(bytes.as_ptr() as *const c_char, sdet, n);
            *sdet.add(n) = 0;
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_set_tid_acc(t_acc: f64) {
    crate::cache::set_tid_acc(t_acc);
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_get_tid_acc() -> f64 {
    crate::cache::get_tid_acc()
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_set_delta_t_userdef(delta_t: f64) {
    crate::cache::set_delta_t_userdef(delta_t);
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_set_interpolate_nut(do_interpolate: c_int) {
    crate::cache::set_interpolate_nut(do_interpolate != 0);
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_close() {
    crate::cache::reset_state();
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_set_jpl_file(fname: *const c_char) {
    let _ = fname;
}

/// Degree splitting for presentation (`swe_split_deg`).
///
/// Mirrors Swiss Ephemeris `swe_split_deg()` including the 2023 rounding fix:
/// when a round flag is active no fractional seconds are returned (`dsecfr = 0`),
/// because the integer fields already carry the rounded value.  The nakshatra
/// mode honours the Sheoran ayanamsha offset (0 Aries = 3°20 Ashvini) and
/// returns the nakshatra number in `isgn`.
const SE_SPLIT_DEG_ROUND_SEC: c_int = 1;
const SE_SPLIT_DEG_ROUND_MIN: c_int = 2;
const SE_SPLIT_DEG_ROUND_DEG: c_int = 4;
const SE_SPLIT_DEG_ZODIACAL: c_int = 8;
const SE_SPLIT_DEG_KEEP_SIGN: c_int = 16;
const SE_SPLIT_DEG_KEEP_DEG: c_int = 32;
const SE_SPLIT_DEG_NAKSHATRA: c_int = 1024;
const SE_SIDM_TRUE_SHEORAN: i32 = 39;

fn split_deg_nakshatra(
    mut ddeg: f64,
    roundflag: c_int,
    ideg: &mut c_int,
    imin: &mut c_int,
    isec: &mut c_int,
    dsecfr: &mut f64,
    inak: &mut c_int,
) {
    const NAKSHATRA_SIZE: f64 = 13.333_333_333_333_33;
    let mut dadd = 0.0;
    let ddeghelp = ddeg % NAKSHATRA_SIZE;
    *inak = 1;
    if ddeg < 0.0 {
        *inak = -1;
        ddeg = 0.0;
    }
    if (crate::cache::current_state_snapshot().sid_mode & SE_SIDM_TRUE_SHEORAN)
        == SE_SIDM_TRUE_SHEORAN
    {
        let adjusted = ddeg + 3.333_333_333_333_33;
        ddeg = (adjusted % 360.0 + 360.0) % 360.0;
    }
    if roundflag & SE_SPLIT_DEG_ROUND_DEG != 0 {
        dadd = 0.5;
    } else if roundflag & SE_SPLIT_DEG_ROUND_MIN != 0 {
        dadd = 0.5 / 60.0;
    } else if roundflag & SE_SPLIT_DEG_ROUND_SEC != 0 {
        dadd = 0.5 / 3600.0;
    }
    if roundflag & SE_SPLIT_DEG_KEEP_DEG != 0 {
        if (ddeghelp + dadd) as c_int - ddeghelp as c_int > 0 {
            dadd = 0.0;
        }
    } else if roundflag & SE_SPLIT_DEG_KEEP_SIGN != 0 {
        if ddeghelp + dadd >= NAKSHATRA_SIZE {
            dadd = 0.0;
        }
    }
    ddeg += dadd;
    *inak = (ddeg / NAKSHATRA_SIZE) as c_int;
    if *inak == 27 {
        *inak = 0;
    }
    ddeg %= NAKSHATRA_SIZE;
    *ideg = ddeg as c_int;
    ddeg -= *ideg as f64;
    *imin = (ddeg * 60.0) as c_int;
    ddeg -= *imin as f64 / 60.0;
    *isec = (ddeg * 3600.0) as c_int;
    if roundflag & (SE_SPLIT_DEG_ROUND_DEG | SE_SPLIT_DEG_ROUND_MIN | SE_SPLIT_DEG_ROUND_SEC) == 0 {
        *dsecfr = ddeg * 3600.0 - *isec as f64;
    } else {
        *dsecfr = 0.0;
    }
    if roundflag & SE_SPLIT_DEG_ROUND_DEG != 0 {
        *imin = 0;
    }
    if roundflag & (SE_SPLIT_DEG_ROUND_DEG | SE_SPLIT_DEG_ROUND_MIN) != 0 {
        *isec = 0;
    }
}

/// `swe_split_deg`: split a degree value into sign, degrees, minutes, seconds,
/// fractional seconds and (in nakshatra mode) the nakshatra number.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_split_deg(
    ddeg: f64,
    roundflag: c_int,
    ideg: *mut c_int,
    imin: *mut c_int,
    isec: *mut c_int,
    dsecfr: *mut f64,
    isgn: *mut c_int,
) {
    if ideg.is_null() || imin.is_null() || isec.is_null() || dsecfr.is_null() || isgn.is_null() {
        return;
    }
    let mut ddeg = ddeg;
    let mut dadd = 0.0;
    let (ideg, imin, isec, dsecfr, isgn) = unsafe {
        (
            &mut *ideg,
            &mut *imin,
            &mut *isec,
            &mut *dsecfr,
            &mut *isgn,
        )
    };
    *isgn = 1;
    if ddeg < 0.0 {
        *isgn = -1;
        ddeg = -ddeg;
    } else if roundflag & SE_SPLIT_DEG_NAKSHATRA != 0 {
        split_deg_nakshatra(ddeg, roundflag, ideg, imin, isec, dsecfr, isgn);
        return;
    }
    if roundflag & SE_SPLIT_DEG_ROUND_DEG != 0 {
        dadd = 0.5;
    } else if roundflag & SE_SPLIT_DEG_ROUND_MIN != 0 {
        dadd = 0.5 / 60.0;
    } else if roundflag & SE_SPLIT_DEG_ROUND_SEC != 0 {
        dadd = 0.5 / 3600.0;
    }
    if roundflag & SE_SPLIT_DEG_KEEP_DEG != 0 {
        if (ddeg + dadd) as c_int - ddeg as c_int > 0 {
            dadd = 0.0;
        }
    } else if roundflag & SE_SPLIT_DEG_KEEP_SIGN != 0 {
        if ddeg % 30.0 + dadd >= 30.0 {
            dadd = 0.0;
        }
    }
    ddeg += dadd;
    if roundflag & SE_SPLIT_DEG_ZODIACAL != 0 {
        *isgn = (ddeg / 30.0) as c_int;
        if *isgn == 12 {
            *isgn = 0;
        }
        ddeg %= 30.0;
    }
    *ideg = ddeg as c_int;
    ddeg -= *ideg as f64;
    *imin = (ddeg * 60.0) as c_int;
    ddeg -= *imin as f64 / 60.0;
    *isec = (ddeg * 3600.0) as c_int;
    if roundflag & (SE_SPLIT_DEG_ROUND_DEG | SE_SPLIT_DEG_ROUND_MIN | SE_SPLIT_DEG_ROUND_SEC) == 0 {
        *dsecfr = ddeg * 3600.0 - *isec as f64;
    } else {
        *dsecfr = 0.0;
    }
    if roundflag & SE_SPLIT_DEG_ROUND_DEG != 0 {
        *imin = 0;
    }
    if roundflag & (SE_SPLIT_DEG_ROUND_DEG | SE_SPLIT_DEG_ROUND_MIN) != 0 {
        *isec = 0;
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_sidtime(tjd_ut: f64) -> f64 {
    if !tjd_ut.is_finite() {
        return 0.0;
    }
    let snap = current_state_snapshot();
    let jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, 0);
    let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, snap.bias_model);
    let _ = Ordering::Relaxed;
    crate::time::gast_hours(tjd_ut, jd_tt, fd.dpsi, fd.eps_mean, snap.sidt_model)
}

#[cfg(test)]
mod split_deg_tests {
    use super::swe_split_deg;
    use std::ffi::c_int;

    fn split(ddeg: f64, roundflag: c_int) -> (c_int, c_int, c_int, f64, c_int) {
        let mut ideg = 0;
        let mut imin = 0;
        let mut isec = 0;
        let mut dsecfr = 0.0;
        let mut isgn = 0;
        unsafe {
            swe_split_deg(
                ddeg,
                roundflag,
                &mut ideg,
                &mut imin,
                &mut isec,
                &mut dsecfr,
                &mut isgn,
            );
        }
        (ideg, imin, isec, dsecfr, isgn)
    }

    /// Vectors recorded from Swiss Ephemeris 2.10.04 `swe_split_deg`.
    #[test]
    fn split_deg_matches_swiss_2_10_04() {
        let cases: &[(f64, c_int, (c_int, c_int, c_int, f64, c_int))] = &[
            (45.5, 0, (45, 30, 0, 0.0, 1)),
            (45.999999, 1, (46, 0, 0, 0.0, 1)),
            (45.999999, 2, (46, 0, 0, 0.0, 1)),
            (45.999999, 4, (46, 0, 0, 0.0, 1)),
            (76.5, 8, (16, 30, 0, 0.0, 2)),
            (76.999999, 9, (17, 0, 0, 0.0, 2)),
            (359.999999, 8, (29, 59, 59, 0.9964, 11)),
            (45.123456789, 0, (45, 7, 24, 0.444_440_4, 1)),
            (45.123456789, 16, (45, 7, 24, 0.444_440_4, 1)),
            (45.123456789, 32, (45, 7, 24, 0.444_440_4, 1)),
            (45.5, 1024, (5, 30, 0, 0.0, 3)),
            (359.9999, 1025, (0, 0, 0, 0.0, 0)),
            (10.5, 1040, (10, 30, 0, 0.0, 0)),
        ];
        for &(ddeg, flag, want) in cases {
            let got = split(ddeg, flag);
            assert_eq!(got.0, want.0, "ideg for {ddeg} flag {flag}");
            assert_eq!(got.1, want.1, "imin for {ddeg} flag {flag}");
            assert_eq!(got.2, want.2, "isec for {ddeg} flag {flag}");
            assert!(
                (got.3 - want.3).abs() < 1e-6,
                "dsecfr for {ddeg} flag {flag}: got {}, want {}",
                got.3,
                want.3
            );
            assert_eq!(got.4, want.4, "isgn for {ddeg} flag {flag}");
        }
    }

    /// The 2023 fix: rounding must not leak a fractional second.
    #[test]
    fn split_deg_rounding_zeroes_fractional_seconds() {
        for &flag in &[1, 2, 4] {
            let (_, _, _, dsecfr, _) = split(12.3456789, flag);
            assert_eq!(dsecfr, 0.0, "round flag {flag} must report dsecfr = 0");
        }
        let (_, _, _, dsecfr, _) = split(12.3456789, 0);
        assert!(dsecfr.abs() > 1e-9, "unrounded split keeps its fraction");
    }
}
