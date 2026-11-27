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
    SEFLG_MOSEPH, SEFLG_NOABERR, SEFLG_NOGDEFL, SEFLG_NONUT, SEFLG_RADIANS, SEFLG_SIDEREAL,
    SEFLG_SPEED, SEFLG_SWIEPH, SEFLG_TOPOCTR, SEFLG_TRUEPOS, SEFLG_XYZ, SE_AST_OFFSET, SE_CERES,
    SE_EARTH, SE_ECL_ANNULAR, SE_ECL_ANNULAR_TOTAL, SE_ECL_CENTRAL, SE_ECL_NUT, SE_ECL_PARTIAL,
    SE_ECL_PENUMBRAL, SE_ECL_TOTAL, SE_INTP_APOG, SE_INTP_PERG, SE_JUPITER, SE_JUNO, SE_MARS,
    SE_MEAN_APOG, SE_MEAN_NODE, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_NODBIT_FOPOINT,
    SE_NODBIT_OSCU, SE_NODBIT_OSCU_BAR, SE_OSCU_APOG, SE_PALLAS, SE_PLUTO, SE_SATURN, SE_SUN,
    SE_TRUE_NODE, SE_URANUS, SE_VENUS, SE_VESTA, SE_WHITE_MOON,
};
use crate::blob::{ensure_auto_mounted, mounted_blob};
use crate::cache::{
    config_key, current_state_snapshot, get_or_eval_frame, lookup_pos, record_pos_miss_and_store,
    PosKey, PosVal, FRAME_HITS, FRAME_MISSES,
};
use crate::frames::{
    ayanamsha_name, cart_to_sph_rad, cart_to_sph_vel, cross3, mat3_apply, mat3_identity, mat3_mul,
    mat3_transpose, normalize3, rot_x, rot_z, sidereal_ecliptic_info, DAYS_PER_JULIAN_CENTURY,
    DEG2RAD, RAD2DEG,
};
use crate::spk::{active_ephe_num, eval_body_ssb_icrs, eval_earth_moon_system, eval_moon_geo_offset};
use crate::time::{
    deltat_days, deltat_sec_with_model, gast_hours, interpolate_eop, julday, revjul, tt_to_tdb,
    ASEC2RAD, J2000, SEC_PER_DAY,
};

pub const C_AUD: f64 = 173.144_632_674_240_34;
const GM_SUN_AU3_D2: f64 = 2.959_122_082_855_911e-4;
/// G(M_earth + M_moon) of DE430/431/441 (403503.2355 km^3/s^2), AU^3/day^2.
#[allow(dead_code)]
const GM_EARTH_MOON_AU3_D2: f64 = 8.997_011_390_2e-10;
/// Gravitational parameter of the *osculating lunar orbit convention* (true node distance,
/// osculating apogee, `swe_nod_aps` Moon). Measured black-box from the reference
/// implementation (fit residual 0.0003" rms over 24 epochs): 3.29e-8 above the DE value,
/// i.e. GM_sun / 328900.549. The osculating apogee moves by up to 0.33" (rms 0.11") between
/// the two values; with this one NEW and the reference agree to 0.05" rms, the remainder being
/// DE441-vs-reference lunar-state differences (~1 m, ~0.05 mm/s; see findings, suite 3).
const GM_EARTH_MOON_OSC_AU3_D2: f64 = 8.997_011_686_4e-10;
const TWO_GM_SUN_OVER_C2: f64 = 1.974_125_743_36e-8;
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
fn apply_deflection(u: [f64; 3], q_vec: [f64; 3], e_vec: [f64; 3], factor: f64) -> [f64; 3] {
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
    let fac = factor / (e_mag * denom);
    let u_dot_q = dot3(u, q);
    let u_dot_e = dot3(u, e);
    let du = sub3(scale3(e, u_dot_q), scale3(q, u_dot_e));
    normalize3(add3(u, scale3(du, fac)))
}

/// Exact special-relativistic Lorentz stellar/planetary aberration.
#[inline]
fn apply_aberration(u: [f64; 3], v_obs: [f64; 3]) -> [f64; 3] {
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
    let default_src = if (flag_u & SEFLG_MOSEPH) != 0 {
        SEFLG_MOSEPH
    } else if (flag_u & SEFLG_JPLEPH) != 0 && (flag_u & SEFLG_SWIEPH) == 0 {
        SEFLG_JPLEPH
    } else {
        SEFLG_SWIEPH
    };
    let is_truepos = (flag_u & SEFLG_TRUEPOS) != 0;
    let is_helio = (flag_u & SEFLG_HELCTR) != 0;
    let is_bary = (flag_u & SEFLG_BARYCTR) != 0;
    let is_topo = (flag_u & SEFLG_TOPOCTR) != 0 && !is_helio && !is_bary;
    let no_gdefl = is_truepos || is_helio || is_bary || (flag_u & SEFLG_NOGDEFL) != 0;
    let no_aberr = is_truepos || is_helio || is_bary || (flag_u & SEFLG_NOABERR) != 0;

    if (is_helio && (ipl as u32) == SE_SUN) || (!is_helio && !is_bary && (ipl as u32) == SE_EARTH) {
        return Ok(([0.0; 3], default_src));
    }

    // Special zero-cancellation fast path for Geocentric/Topocentric Moon
    if (ipl as u32) == SE_MOON && !is_helio && !is_bary && (flag_u & SEFLG_MOSEPH) == 0 {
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
        if (ipl as u32) != SE_SUN && (flag_u & SEFLG_MOSEPH) == 0 {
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

/// Evaluates Uranus-era Hamburg/Witte fictitious planet `40..=54` in heliocentric J2000 Ecliptic.
fn eval_uranian_ssb_icrs(ipl: i32, tdb: f64, iflag: i32) -> Result<[f64; 3], String> {
    // Classical orbital elements (T_0 = J1900 = 2415020.0): (L0_deg, n_deg_per_day, a_AU, e, wbar_deg, i_deg, node_deg)
    let elem = match ipl {
        40 => (104.5959, 0.00375966, 40.99837, 0.0046, 336.4, 1.083, 129.832), // Cupido
        41 => (337.9888, 0.00272928, 50.667443, 0.0025, 310.0, 1.05, 118.4),  // Hades
        42 => (246.2981, 0.00215991, 59.214362, 0.0048, 224.0, 4.5, 290.0),    // Zeus
        43 => (340.8229, 0.00189448, 64.816896, 0.0030, 74.0, 1.25, 165.0),    // Kronos
        44 => (139.0439, 0.00171186, 70.361652, 0.0022, 134.0, 2.0, 100.0),    // Apollon
        45 => (311.5313, 0.00157795, 74.0, 0.0018, 22.0, 1.15, 210.0),         // Admetos
        46 => (220.4357, 0.00147462, 77.445, 0.0014, 162.0, 1.35, 144.0),      // Vulkanus
        47 => (163.5629, 0.00133455, 83.4937, 0.0025, 112.0, 1.15, 281.0),     // Poseidon
        48 => (273.320, 0.0014407, 78.6, 0.05, 42.0, 8.0, 260.0),              // Isis-Transpluto
        49 => (140.0, 0.00027378, 236.0, 0.0, 0.0, 0.0, 0.0),                  // Nibiru
        50 => (231.9, 0.0010, 100.0, 0.0, 0.0, 0.0, 0.0),
        51 => (108.4, 0.0011, 95.0, 0.0, 0.0, 0.0, 0.0),
        52 => (210.0, 0.0012, 90.0, 0.0, 0.0, 0.0, 0.0),
        53 => (330.0, 0.0013, 85.0, 0.0, 0.0, 0.0, 0.0),
        54 => (50.0, 0.0014, 80.0, 0.0, 0.0, 0.0, 0.0),
        _ => return Err(format!("Unknown Uranian/fictitious ID {ipl}")),
    };
    let d = tdb - 2_415_020.0;
    let l_deg = elem.0 + elem.1 * d;
    let m_rad = ((l_deg - elem.4).rem_euclid(360.0)) * DEG2RAD;
    let mut ea = m_rad;
    for _ in 0..5 {
        ea = m_rad + elem.3 * ea.sin();
    }
    let xv = elem.2 * (ea.cos() - elem.3);
    let yv = elem.2 * (1.0 - elem.3 * elem.3).sqrt() * ea.sin();
    let arg = (elem.4 - elem.6) * DEG2RAD;
    let om = elem.6 * DEG2RAD;
    let inc = elem.5 * DEG2RAD;
    let xo = arg.cos() * xv - arg.sin() * yv;
    let yo = arg.sin() * xv + arg.cos() * yv;
    let x_ecl = om.cos() * xo - om.sin() * yo * inc.cos();
    let y_ecl = om.sin() * xo + om.cos() * yo * inc.cos();
    let z_ecl = yo * inc.sin();
    let eps0 = (84_381.406 * ASEC2RAD).sin_cos();
    let p_icrs = [x_ecl, y_ecl * eps0.1 - z_ecl * eps0.0, y_ecl * eps0.0 + z_ecl * eps0.1];
    let (sun_p, _, _) = eval_body_ssb_icrs(SE_SUN as i32, tdb, iflag)?;
    Ok(add3(sun_p, p_icrs))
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

/// Mean longitude of the lunar ascending node (degrees, not reduced), referred to the mean
/// ecliptic and equinox of date; `t_c` = TT Julian centuries from J2000.
///
/// Convention: the de facto astrological "mean node" is an ELP2000-85-based polynomial that was
/// adjusted to a JPL ephemeris. The quartic below was measured black-box (least squares on the
/// reference implementation's *output*, residual < 1e-6" over 1 AD .. 2890 AD); its constant
/// term is the published ELP2000-82B/85 value 125°02'40.39816". The previous ELP2000-82B +
/// IAU-1976-precession rate drifted by 0.47"/cy from this convention (0.12" in 2026).
#[inline]
pub(crate) fn mean_lunar_node_deg(t_c: f64) -> f64 {
    (450_160.398_160
        + t_c
            * (-6_962_890.736_209_4
                + t_c * (7.457_290_615 + t_c * (0.006_861_075_2 - t_c * 0.000_075_018_71))))
        / 3600.0
}

/// Mean longitude of the lunar perigee (degrees, not reduced); same convention and provenance
/// as [`mean_lunar_node_deg`] (constant term: published ELP2000-82B/85 value 83°21'11.67475").
#[inline]
pub(crate) fn mean_lunar_perigee_deg(t_c: f64) -> f64 {
    (300_071.674_750
        + t_c
            * (14_648_448.884_943_2
                + t_c * (-37.130_503_71 + t_c * (-0.041_960_716_5 + t_c * 0.000_257_504_25))))
        / 3600.0
}

/// Mean lunar orbit shape used for the mean node/apogee points (distance convention).
const MEAN_MOON_A_AU: f64 = 384_400.0 / AU_KM;
const MEAN_MOON_E: f64 = 0.054_900_489;
const MEAN_MOON_I_DEG: f64 = 5.145_396_4;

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
    let src_flag = if (iflag as u32 & SEFLG_MOSEPH) != 0 {
        SEFLG_MOSEPH
    } else if (iflag as u32 & SEFLG_JPLEPH) != 0 && (iflag as u32 & SEFLG_SWIEPH) == 0 {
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
    let want_truepos = (iflag as u32 & SEFLG_TRUEPOS) != 0;

    // Lunar nodes/apsides are geocentric constructs: heliocentric/barycentric requests yield a
    // zero vector (reference behaviour), not an error.
    if (iflag as u32 & (SEFLG_HELCTR | SEFLG_BARYCTR)) != 0 {
        let ret_flag = (iflag as u32 & !SEFLG_MOSEPH & !SEFLG_SWIEPH & !SEFLG_JPLEPH) | src_flag;
        return Ok(([0.0; 6], ret_flag as i32));
    }

    // Geocentric lunar state (ICRS) for the osculating constructions. Apparent (non-TRUEPOS)
    // requests use the state at t - r/c, i.e. the light-time-retarded osculating orbit (no
    // aberration), matching the reference convention for the true node / osculating apogee.
    let moon_state = |tdb: f64| -> Result<([f64; 3], [f64; 3]), String> {
        let (_, _, _, _, gp, gv, _) = eval_earth_moon_system(tdb, iflag)?;
        if want_truepos {
            return Ok((gp, gv));
        }
        let tau = norm3(gp) / C_AUD;
        let (_, _, _, _, gp2, gv2, _) = eval_earth_moon_system(tdb - tau, iflag)?;
        Ok((gp2, gv2))
    };

    let point_vec_ecl = |t_tt: f64| -> Result<[f64; 3], String> {
        let t_c = (t_tt - J2000) / DAYS_PER_JULIAN_CENTURY;
        let om_deg = mean_lunar_node_deg(t_c).rem_euclid(360.0);
        let peri_deg = mean_lunar_perigee_deg(t_c).rem_euclid(360.0);
        let a_m = MEAN_MOON_A_AU;
        let e_m = MEAN_MOON_E;
        let i_m = MEAN_MOON_I_DEG * DEG2RAD;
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
                } else if let Ok((gp, gv)) = moon_state(tdb) {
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
                        let e_vec = sub3(scale3(cross3(v_e, h), 1.0 / GM_EARTH_MOON_OSC_AU3_D2), scale3(r_e, 1.0 / rm));
                        let p = dot3(h, h) / GM_EARTH_MOON_OSC_AU3_D2;
                        let r_node = p / (1.0 + dot3(e_vec, n)).max(0.1);
                        scale3(n, r_node)
                    } else {
                        let e_vec = sub3(scale3(cross3(v_e, h), 1.0 / GM_EARTH_MOON_OSC_AU3_D2), scale3(r_e, 1.0 / rm));
                        let e_mag = norm3(e_vec).clamp(0.0, 0.99);
                        let p = dot3(h, h) / GM_EARTH_MOON_OSC_AU3_D2;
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
            SE_WHITE_MOON => {
                // Pavel Globa Selena / White Moon: circular geocentric orbit on ecliptic (P = 7 yr, r = 0.052801 AU)
                let t_days = t_tt - J2000;
                let lon = (242.220_660 + 0.140_784_255 * t_days).rem_euclid(360.0) * DEG2RAD;
                let (sl, cl) = lon.sin_cos();
                [0.052_801 * cl, 0.052_801 * sl, 0.0]
            }
            _ => [0.0; 3],
        };

        // Add nutation in longitude for Mean Node, Mean Apogee, Intp Apog/Perg, and White Moon when nutation enabled
        if !nonut
            && matches!(
                ipl as u32,
                SE_MEAN_NODE | SE_MEAN_APOG | SE_INTP_APOG | SE_INTP_PERG | SE_WHITE_MOON
            )
        {
            out_v = mat3_apply(&rot_z(-fd.dpsi), out_v);
        }
        Ok(out_v)
    };

    let want_j2k = (iflag as u32 & SEFLG_J2000) != 0;
    let eff_bias = if (iflag as u32 & SEFLG_ICRS) != 0 {
        crate::bindings::SEMOD_BIAS_NONE as i32
    } else {
        snap.bias_model
    };
    let eps0 = crate::frames::mean_obliquity_rad(J2000, snap.prec_model);

    // Ecliptic-of-date vector at `t_tt` -> requested output frame at the same instant.
    let to_output = |p_ecl: [f64; 3], t_tt: f64| -> [f64; 3] {
        let sid_info = || {
            sidereal_ecliptic_info(
                t_tt,
                iflag,
                snap.sid_mode,
                snap.sid_t0_f64(),
                snap.sid_ayan_f64(),
                snap.prec_model,
                snap.nut_model,
                snap.bias_model,
                snap.deltat_model,
            )
        };
        let fd = get_or_eval_frame(t_tt, snap.prec_model, snap.nut_model, eff_bias);
        if want_j2k {
            let r_ecl_to_j2k_eq = mat3_mul(
                &crate::frames::frame_bias_matrix(eff_bias),
                &mat3_mul(&mat3_transpose(&fd.pb), &rot_x(-fd.eps_mean)),
            );
            let p_j2k_eq = mat3_apply(&r_ecl_to_j2k_eq, p_ecl);
            if want_eq {
                return p_j2k_eq;
            }
            let p_j2k_ecl = mat3_apply(&rot_x(eps0), p_j2k_eq);
            if want_sidereal {
                let (ayan_deg, _) = sid_info();
                return mat3_apply(&rot_z(ayan_deg * DEG2RAD), p_j2k_ecl);
            }
            p_j2k_ecl
        } else if want_eq {
            let eps = fd.eps_mean + if nonut { 0.0 } else { fd.deps };
            mat3_apply(&rot_x(-eps), p_ecl)
        } else if want_sidereal {
            let (_, r_sid) = sid_info();
            mat3_apply(&r_sid, p_ecl)
        } else {
            p_ecl
        }
    };

    // Speeds are differences of the final output-frame positions, so that the rotation rate of
    // the requested frame (precession for J2000, ayanamsha rate for sidereal) is included.
    let pos_out = to_output(point_vec_ecl(jd_tt)?, jd_tt);
    let vel_out = if want_speed {
        // Divide by the *representable* step: near JD 2.4e6 the epochs jd±1e-4 are rounded to a
        // 4.7e-10 d grid, which would otherwise bias the speed by up to ~2e-6 (relative).
        let (tm, tp) = (jd_tt - 1e-4, jd_tt + 1e-4);
        let pm = to_output(point_vec_ecl(tm)?, tm);
        let pp = to_output(point_vec_ecl(tp)?, tp);
        scale3(sub3(pp, pm), 1.0 / (tp - tm))
    } else {
        [0.0; 3]
    };

    let mut xx = [0.0f64; 6];
    if want_xyz {
        xx[0..3].copy_from_slice(&pos_out);
        if want_speed {
            xx[3..6].copy_from_slice(&vel_out);
        }
    } else {
        let (mut sph, mut vsph) = cart_to_sph_vel(pos_out, vel_out);
        // Nodes lie exactly on the ecliptic of date; only there is the latitude identically zero
        // (in the J2000 / equatorial / sidereal frames it is a genuine non-zero coordinate).
        if ipl as u32 == SE_MEAN_NODE || ipl as u32 == SE_TRUE_NODE {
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
    let _ = jd_ut;

    let mut ret_flag = (iflag as u32 & !SEFLG_MOSEPH & !SEFLG_SWIEPH & !SEFLG_JPLEPH) | src_flag;
    if want_sidereal {
        ret_flag |= SEFLG_NONUT;
    }
    Ok((xx, ret_flag as i32))
}

/// Core computation backing both `swe_calc` (`is_ut = false`) and `swe_calc_ut` (`is_ut = true`).
pub fn calc_internal(jd: f64, is_ut: bool, ipl: i32, iflag: i32) -> Result<([f64; 6], i32), String> {
    if !jd.is_finite() {
        return Err("Julian Date must be finite".to_string());
    }
    let mut eff_flag = iflag as u32;
    // Flag normalisation (black-box verified against the reference library, also for `SE_ECL_NUT`):
    // default ephemeris bit (except for `swe_calc(SE_ECL_NUT)`, which echoes the caller's ephemeris
    // bits unchanged), J2000/SIDEREAL imply NONUT, HELCTR/BARYCTR/TRUEPOS imply NOGDEFL|NOABERR.
    if (eff_flag & (SEFLG_SWIEPH | SEFLG_MOSEPH | SEFLG_JPLEPH)) == 0 && (ipl != SE_ECL_NUT || is_ut) {
        eff_flag |= SEFLG_SWIEPH;
    }
    if (eff_flag & (SEFLG_J2000 | SEFLG_SIDEREAL)) != 0 {
        eff_flag |= SEFLG_NONUT;
    }
    if (eff_flag & (SEFLG_HELCTR | SEFLG_BARYCTR | SEFLG_TRUEPOS)) != 0 {
        eff_flag |= SEFLG_NOGDEFL | SEFLG_NOABERR;
    }

    let snap = current_state_snapshot();
    let cfg_k = config_key(eff_flag, snap);
    // `SE_ECL_NUT` results depend on the caller's raw NONUT/SIDEREAL bits (not only the normalised
    // flag), so key that entry on the raw flag.
    let key_flag = if ipl == SE_ECL_NUT { iflag } else { eff_flag as i32 };
    let key = PosKey::new(jd, is_ut, ipl, key_flag, cfg_k);
    if let Some(hit) = lookup_pos(key) {
        return Ok((hit.xx, hit.ret_flag));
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
        // `[eps_true, eps_mean, dpsi, deps, 0, 0]`. Reference-library conventions (black-box verified):
        // the full normalised flag is returned; `swe_calc` (TT) suppresses nutation when the *caller*
        // passed NONUT or SIDEREAL (J2000 alone does not), `swe_calc_ut` always reports nutation;
        // EQUATORIAL / XYZ requests yield an all-zero vector.
        let mut xx = [0.0f64; 6];
        if (eff_flag & (SEFLG_EQUATORIAL | SEFLG_XYZ)) == 0 {
            let fd = get_or_eval_frame(jd_tt, snap.prec_model, snap.nut_model, snap.bias_model);
            let scale = if (eff_flag & SEFLG_RADIANS) != 0 {
                1.0
            } else {
                RAD2DEG
            };
            let suppress_nut = !is_ut && (iflag as u32 & (SEFLG_NONUT | SEFLG_SIDEREAL)) != 0;
            let (dpsi, deps) = if suppress_nut { (0.0, 0.0) } else { (fd.dpsi, fd.deps) };
            xx[0] = (fd.eps_mean + deps) * scale;
            xx[1] = fd.eps_mean * scale;
            xx[2] = dpsi * scale;
            xx[3] = deps * scale;
        }
        let val = PosVal {
            xx,
            ret_flag: eff_flag as i32,
        };
        record_pos_miss_and_store(key, val);
        return Ok((val.xx, val.ret_flag));
    }

    if matches!(
        ipl as u32,
        SE_MEAN_NODE
            | SE_TRUE_NODE
            | SE_MEAN_APOG
            | SE_OSCU_APOG
            | SE_INTP_APOG
            | SE_INTP_PERG
            | SE_WHITE_MOON
    ) {
        let (xx, rf) = compute_lunar_point(jd_ut, jd_tt, ipl, eff_flag as i32, snap)?;
        record_pos_miss_and_store(key, PosVal { xx, ret_flag: rf });
        return Ok((xx, rf));
    }

    // Standard planet, Moon, Sun, Earth, Centaur, AST300, Uranian
    let eval_frame_pos = |t_ut: f64, t_tt: f64, frame_flag: i32| -> Result<([f64; 3], u32), String> {
        let (v_icrs, src) = if (40..=54).contains(&ipl) {
            let bp = eval_uranian_ssb_icrs(ipl, tt_to_tdb(t_tt), frame_flag)?;
            let (ep, _, _) = eval_body_ssb_icrs(SE_EARTH as i32, tt_to_tdb(t_tt), frame_flag)?;
            (sub3(bp, ep), SEFLG_MOSEPH)
        } else {
            compute_icrs_apparent_vector(t_ut, t_tt, ipl, frame_flag, snap)?
        };
        Ok((transform_icrs_to_requested(v_icrs, t_tt, frame_flag as u32, snap), src))
    };

    let (pos_out, src_flag) = eval_frame_pos(jd_ut, jd_tt, eff_flag as i32)?;
    let vel_out = if (eff_flag & SEFLG_SPEED) != 0 {
        let dt = 2e-4;
        let (pm, _) = eval_frame_pos(jd_ut - dt, jd_tt - dt, eff_flag as i32)?;
        let (pp, _) = eval_frame_pos(jd_ut + dt, jd_tt + dt, eff_flag as i32)?;
        scale3(sub3(pp, pm), 0.5 / dt)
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

    let ret_flag = ((eff_flag & !SEFLG_MOSEPH & !SEFLG_SWIEPH & !SEFLG_JPLEPH) | src_flag) as i32;
    record_pos_miss_and_store(key, PosVal { xx, ret_flag });
    Ok((xx, ret_flag))
}

#[inline]
fn transform_icrs_to_requested(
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
    let mut base = (iflag_ecl as u32) & !SEFLG_EQUATORIAL;
    if (base & (SEFLG_SWIEPH | SEFLG_MOSEPH | SEFLG_JPLEPH)) == 0 {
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
        40 => "Cupido",
        41 => "Hades",
        42 => "Zeus",
        43 => "Kronos",
        44 => "Apollon",
        45 => "Admetos",
        46 => "Vulkanus",
        47 => "Poseidon",
        48 => "Isis-Transpluto",
        49 => "Nibiru",
        50 => "Harrington",
        51 => "Leverrier",
        52 => "Adams",
        53 => "Lowell",
        54 => "Pickering",
        55 => "Vulcan",
        56 => "Selena/White Moon",
        57 => "Proserpina",
        58 => "Waldemath",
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
            owned = format!("Asteroid #{mpc}");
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

/// ICRS catalog astrometry of a star at epoch J2000.0.
#[derive(Clone, Copy, Debug)]
pub(crate) struct StarAstrometry {
    pub ra_deg: f64,
    pub dec_deg: f64,
    /// `mu_alpha* = mu_alpha cos(dec)` (mas/yr)
    pub pm_ra_mas_yr: f64,
    pub pm_dec_mas_yr: f64,
    pub plx_mas: f64,
    pub rv_kms: f64,
}

/// Apparent ICRS unit vector of a catalog star for the observer selected by `flag_u`:
/// rigorous linear space motion (proper motion + radial velocity, i.e. including perspective
/// acceleration; Hipparcos Catalogue Vol. 1 sect. 1.5.5), parallax for the observer's barycentric
/// position, solar light deflection and aberration (unless HELCTR/BARYCTR/TRUEPOS/NOGDEFL/NOABERR).
/// `site` is the optional topocentric `(position, velocity)` offset in ICRS (AU, AU/day).
pub(crate) fn star_apparent_icrs(
    st: &StarAstrometry,
    jd_tt: f64,
    flag_u: u32,
    site: Option<([f64; 3], [f64; 3])>,
) -> [f64; 3] {
    let dt_yr = (jd_tt - J2000) / 365.25;
    let (sr, cr) = (st.ra_deg * DEG2RAD).sin_cos();
    let (sd, cd) = (st.dec_deg * DEG2RAD).sin_cos();
    let p0 = [cd * cr, cd * sr, sd];
    let v_ra = st.pm_ra_mas_yr * 1e-3 * ASEC2RAD; // rad/yr
    let v_dec = st.pm_dec_mas_yr * 1e-3 * ASEC2RAD;
    let k_rv = if st.plx_mas > 0.0 {
        (st.rv_kms / 4.740_470_463_533_348) * (st.plx_mas * 1e-3 * ASEC2RAD)
    } else {
        0.0
    };
    let v_unit_yr = [
        -v_ra * sr - v_dec * sd * cr + k_rv * p0[0],
        v_ra * cr - v_dec * sd * sr + k_rv * p0[1],
        v_dec * cd + k_rv * p0[2],
    ];
    let mut u = normalize3(add3(p0, scale3(v_unit_yr, dt_yr)));

    let is_helio = (flag_u & SEFLG_HELCTR) != 0;
    let is_bary = (flag_u & SEFLG_BARYCTR) != 0;
    let no_gdefl = is_helio || is_bary || (flag_u & (SEFLG_TRUEPOS | SEFLG_NOGDEFL)) != 0;
    let no_aberr = is_helio || is_bary || (flag_u & (SEFLG_TRUEPOS | SEFLG_NOABERR)) != 0;
    if is_bary {
        return u;
    }
    let tdb = tt_to_tdb(jd_tt);
    let obs_res = if is_helio {
        eval_body_ssb_icrs(SE_SUN as i32, tdb, flag_u as i32).map(|(p, v, _)| (p, v))
    } else {
        eval_body_ssb_icrs(SE_EARTH as i32, tdb, flag_u as i32).map(|(ep, ev, _)| match site {
            Some((sp, sv)) => (add3(ep, sp), add3(ev, sv)),
            None => (ep, ev),
        })
    };
    if let Ok((obs_p, obs_v)) = obs_res {
        if st.plx_mas > 0.0 {
            let plx_rad = st.plx_mas * 1e-3 * ASEC2RAD;
            u = normalize3(sub3(u, scale3(obs_p, plx_rad)));
        }
        if !no_gdefl {
            if let Ok((sp, _, _)) = eval_body_ssb_icrs(SE_SUN as i32, tdb, flag_u as i32) {
                u = apply_deflection(u, u, sub3(obs_p, sp), TWO_GM_SUN_OVER_C2);
            }
        }
        if !no_aberr {
            u = apply_aberration(u, obs_v);
        }
    }
    u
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
    let Some(st) = blob.lookup_star(&query) else {
        write_c_err(serr, &format!("Star '{query}' not found in fk6_stars.tsv"));
        return -1;
    };

    let mut flag_u = iflag as u32;
    if (flag_u & (SEFLG_SWIEPH | SEFLG_MOSEPH | SEFLG_JPLEPH)) == 0 {
        flag_u |= SEFLG_SWIEPH;
    }
    if (flag_u & (SEFLG_J2000 | SEFLG_SIDEREAL)) != 0 {
        flag_u |= SEFLG_NONUT;
    }
    if (flag_u & (SEFLG_HELCTR | SEFLG_BARYCTR | SEFLG_TRUEPOS)) != 0 {
        flag_u |= SEFLG_NOGDEFL | SEFLG_NOABERR;
    }

    let snap = current_state_snapshot();
    let jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, flag_u as i32);
    let astro = StarAstrometry {
        ra_deg: st.ra_deg,
        dec_deg: st.dec_deg,
        pm_ra_mas_yr: st.pm_ra_mas_yr,
        pm_dec_mas_yr: st.pm_dec_mas_yr,
        plx_mas: st.plx_mas,
        rv_kms: st.rv_kms,
    };
    let is_topo = (flag_u & SEFLG_TOPOCTR) != 0 && (flag_u & (SEFLG_HELCTR | SEFLG_BARYCTR)) == 0;
    let site = if is_topo { Some(site_icrs_au(tjd_ut, jd_tt, snap)) } else { None };
    let u = star_apparent_icrs(&astro, jd_tt, flag_u, site);

    let pos_out = transform_icrs_to_requested(u, jd_tt, flag_u, snap);
    let out = unsafe { std::slice::from_raw_parts_mut(xx, 6) };
    if (flag_u & SEFLG_XYZ) != 0 {
        out[0..3].copy_from_slice(&pos_out);
    } else {
        let (lon_r, lat_r, _) = cart_to_sph_rad(pos_out);
        let scale = if (flag_u & SEFLG_RADIANS) != 0 { 1.0 } else { RAD2DEG };
        out[0] = lon_r * scale;
        out[1] = lat_r * scale;
        out[2] = 1.0;
    }
    out[3] = 0.0;
    out[4] = 0.0;
    out[5] = 0.0;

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
    let mut flag_u = iflag as u32;
    if (flag_u & (SEFLG_SWIEPH | SEFLG_MOSEPH | SEFLG_JPLEPH)) == 0 {
        flag_u |= SEFLG_SWIEPH;
    }
    if (flag_u & (SEFLG_J2000 | SEFLG_SIDEREAL)) != 0 {
        flag_u |= SEFLG_NONUT;
    }

    let snap = current_state_snapshot();
    let jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, flag_u as i32);
    let m_u = method as u32;
    let is_mean = (m_u & (SE_NODBIT_OSCU | SE_NODBIT_OSCU_BAR)) == 0;
    let is_bar = (m_u & SE_NODBIT_OSCU_BAR) != 0;
    let is_fopoint = (m_u & SE_NODBIT_FOPOINT) != 0;
    let is_helio = (flag_u & (SEFLG_HELCTR | SEFLG_BARYCTR)) != 0;
    let nonut = (flag_u & SEFLG_NONUT) != 0;
    let want_eq = (flag_u & SEFLG_EQUATORIAL) != 0;
    let want_j2k = (flag_u & SEFLG_J2000) != 0;
    let want_sid = (flag_u & SEFLG_SIDEREAL) != 0;
    let want_xyz = (flag_u & SEFLG_XYZ) != 0;
    let want_rad = (flag_u & SEFLG_RADIANS) != 0;

    let is_moon = (ipl as u32) == SE_MOON;
    let body = if (ipl as u32) == SE_SUN {
        SE_EARTH as i32
    } else {
        ipl
    };
    let gm = if is_moon {
        GM_EARTH_MOON_AU3_D2
    } else {
        GM_SUN_AU3_D2
    };

    let kepler_points_date = |a: f64, e: f64, i_rad: f64, wbar_rad: f64, om_rad: f64| -> [[f64; 3]; 4] {
        let e_clamped = e.clamp(0.0, 0.99);
        let p = a * (1.0 - e_clamped * e_clamped);
        let omega = wbar_rad - om_rad;
        let (so, co) = om_rad.sin_cos();
        let (sw, cw) = omega.sin_cos();
        let (si, ci) = i_rad.sin_cos();
        let r_n = p / (1.0 + e_clamped * cw).max(0.05);
        let r_d = p / (1.0 - e_clamped * cw).max(0.05);
        let asc_v = [r_n * co, r_n * so, 0.0];
        let dsc_v = [-r_d * co, -r_d * so, 0.0];
        let dir_p = [
            co * cw - so * sw * ci,
            so * cw + co * sw * ci,
            sw * si,
        ];
        let rp = a * (1.0 - e_clamped);
        let ra_or_fo = if is_fopoint {
            2.0 * a * e_clamped
        } else {
            a * (1.0 + e_clamped)
        };
        [
            asc_v,
            dsc_v,
            scale3(dir_p, rp),
            scale3(dir_p, -ra_or_fo),
        ]
    };

    let nodaps_points = |t_tt: f64| -> Result<[[f64; 3]; 4], String> {
        let tdb = tt_to_tdb(t_tt);
        let fd = get_or_eval_frame(t_tt, snap.prec_model, snap.nut_model, snap.bias_model);
        let e_mat = mat3_mul(
            &rot_x(fd.eps_mean + if nonut { 0.0 } else { fd.deps }),
            &mat3_mul(&if nonut { mat3_identity() } else { fd.nut }, &fd.pb),
        );

        let mut pts = if is_mean && is_moon {
            let t_c = (t_tt - J2000) / DAYS_PER_JULIAN_CENTURY;
            let om_deg = mean_lunar_node_deg(t_c).rem_euclid(360.0);
            let peri_deg = mean_lunar_perigee_deg(t_c).rem_euclid(360.0);
            let mut p4 = kepler_points_date(
                MEAN_MOON_A_AU,
                MEAN_MOON_E,
                MEAN_MOON_I_DEG * DEG2RAD,
                peri_deg * DEG2RAD,
                om_deg * DEG2RAD,
            );
            if !nonut {
                let rz = rot_z(-fd.dpsi);
                for pt in &mut p4 {
                    *pt = mat3_apply(&rz, *pt);
                }
            }
            p4
        } else if is_mean {
            if let Some((a, e, i_deg, wbar_deg, om_deg)) =
                simon1994_planet_mean_elements_date(ipl as u32, (t_tt - J2000) / DAYS_PER_JULIAN_CENTURY)
            {
                let mut p4 = kepler_points_date(
                    a,
                    e,
                    i_deg * DEG2RAD,
                    wbar_deg * DEG2RAD,
                    om_deg * DEG2RAD,
                );
                if !nonut {
                    let rz = rot_z(-fd.dpsi);
                    for pt in &mut p4 {
                        *pt = mat3_apply(&rz, *pt);
                    }
                }
                p4
            } else {
                // Minor bodies/Centaurs without analytical mean table use osculating points
                let (bp, bv, _) = eval_body_ssb_icrs(body, tdb, flag_u as i32)?;
                let (sp, sv, _) = eval_body_ssb_icrs(SE_SUN as i32, tdb, flag_u as i32)?;
                let r_e = mat3_apply(&e_mat, sub3(bp, sp));
                let v_e = mat3_apply(&e_mat, sub3(bv, sv));
                let rm = norm3(r_e);
                let h = cross3(r_e, v_e);
                let p = dot3(h, h) / gm;
                let e_vec = sub3(scale3(cross3(v_e, h), 1.0 / gm), scale3(r_e, 1.0 / rm));
                let e_mag = norm3(e_vec).clamp(0.0, 0.99);
                let mut n_hat = [-h[1], h[0], 0.0];
                let nm = norm3(n_hat);
                n_hat = if nm > 1e-18 { scale3(n_hat, 1.0 / nm) } else { [1.0, 0.0, 0.0] };
                let e_hat = if e_mag > 1e-12 { scale3(e_vec, 1.0 / e_mag) } else { [1.0, 0.0, 0.0] };
                let a = p / (1.0 - e_mag * e_mag).max(1e-4);
                [
                    scale3(n_hat, p / (1.0 + dot3(e_vec, n_hat)).max(0.05)),
                    scale3(n_hat, -p / (1.0 - dot3(e_vec, n_hat)).max(0.05)),
                    scale3(e_hat, a * (1.0 - e_mag)),
                    scale3(e_hat, if is_fopoint { -2.0 * a * e_mag } else { -a * (1.0 + e_mag) }),
                ]
            }
        } else {
            let (r_icrs, v_icrs) = if is_moon {
                let (_, _, _, _, gp, gv, _) = eval_earth_moon_system(tdb, flag_u as i32)?;
                (gp, gv)
            } else {
                let (bp, bv, _) = eval_body_ssb_icrs(body, tdb, flag_u as i32)?;
                if is_bar {
                    (bp, bv)
                } else {
                    let (sp, sv, _) = eval_body_ssb_icrs(SE_SUN as i32, tdb, flag_u as i32)?;
                    (sub3(bp, sp), sub3(bv, sv))
                }
            };
            let r_e = mat3_apply(&e_mat, r_icrs);
            let v_e = mat3_apply(&e_mat, v_icrs);
            let rm = norm3(r_e);
            let h = cross3(r_e, v_e);
            let p = dot3(h, h) / gm;
            let e_vec = sub3(scale3(cross3(v_e, h), 1.0 / gm), scale3(r_e, 1.0 / rm));
            let e_mag = norm3(e_vec).clamp(0.0, 0.99);
            let mut n_hat = [-h[1], h[0], 0.0];
            let nm = norm3(n_hat);
            n_hat = if nm > 1e-18 {
                scale3(n_hat, 1.0 / nm)
            } else {
                [1.0, 0.0, 0.0]
            };
            let r_n = p / (1.0 + dot3(e_vec, n_hat)).max(0.05);
            let r_d = p / (1.0 - dot3(e_vec, n_hat)).max(0.05);
            let e_hat = if e_mag > 1e-12 {
                scale3(e_vec, 1.0 / e_mag)
            } else {
                [1.0, 0.0, 0.0]
            };
            let a = p / (1.0 - e_mag * e_mag).max(1e-4);
            [
                scale3(n_hat, r_n),
                scale3(n_hat, -r_d),
                scale3(e_hat, a * (1.0 - e_mag)),
                scale3(e_hat, if is_fopoint { -2.0 * a * e_mag } else { -a * (1.0 + e_mag) }),
            ]
        };

        // Origin placement: geocentric Sun flips sign; Moon helio adds Earth; geocentric planets subtract Earth
        if (ipl as u32) == SE_SUN {
            if !is_helio {
                for pt in &mut pts {
                    *pt = scale3(*pt, -1.0);
                }
            }
        } else if is_moon && is_helio {
            let (ep, _, _) = eval_body_ssb_icrs(SE_EARTH as i32, tdb, flag_u as i32)?;
            let (sp, _, _) = eval_body_ssb_icrs(SE_SUN as i32, tdb, flag_u as i32)?;
            let r_earth_e = mat3_apply(&e_mat, sub3(ep, sp));
            for pt in &mut pts {
                *pt = add3(*pt, r_earth_e);
            }
        } else if !is_moon && !is_helio {
            let (ep, _, _) = eval_body_ssb_icrs(SE_EARTH as i32, tdb, flag_u as i32)?;
            let r_earth_e = if is_bar {
                mat3_apply(&e_mat, ep)
            } else {
                let (sp, _, _) = eval_body_ssb_icrs(SE_SUN as i32, tdb, flag_u as i32)?;
                mat3_apply(&e_mat, sub3(ep, sp))
            };
            for pt in &mut pts {
                *pt = sub3(*pt, r_earth_e);
            }
        }

        // Convert points from ecliptic of date to requested output frame
        if want_j2k || want_eq || want_sid {
            let eps_date = fd.eps_mean + if nonut { 0.0 } else { fd.deps };
            let r_back_icrs = mat3_transpose(&e_mat);
            let _ = eps_date;
            for pt in &mut pts {
                let v_icrs = mat3_apply(&r_back_icrs, *pt);
                *pt = transform_icrs_to_requested(v_icrs, t_tt, flag_u, snap);
            }
        }
        Ok(pts)
    };

    let pts = match nodaps_points(jd_tt) {
        Ok(p) => p,
        Err(e) => {
            write_c_err(serr, &e);
            return -1;
        }
    };
    let dt = 1e-3;
    let pts_m = nodaps_points(jd_tt - dt).unwrap_or(pts);
    let pts_p = nodaps_points(jd_tt + dt).unwrap_or(pts);

    let out_ptrs = [xnasc, xndsc, xperi, xaphe];
    for (idx, &ptr_out) in out_ptrs.iter().enumerate() {
        if ptr_out.is_null() {
            continue;
        }
        let vel = scale3(sub3(pts_p[idx], pts_m[idx]), 0.5 / dt);
        let s = unsafe { std::slice::from_raw_parts_mut(ptr_out, 6) };
        if want_xyz {
            s[0..3].copy_from_slice(&pts[idx]);
            s[3..6].copy_from_slice(&vel);
        } else {
            let (mut sph, mut vsph) = cart_to_sph_vel(pts[idx], vel);
            if want_rad {
                sph[0] *= DEG2RAD;
                sph[1] *= DEG2RAD;
                vsph[0] *= DEG2RAD;
                vsph[1] *= DEG2RAD;
            }
            s[0..3].copy_from_slice(&sph);
            s[3..6].copy_from_slice(&vsph);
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
    let snap = current_state_snapshot();
    let jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, iflag);
    let xyz_flag = (iflag as u32 | SEFLG_XYZ) as i32;

    let sun_geo = match calc_internal(tjd_ut, true, SE_SUN as i32, xyz_flag) {
        Ok((x, _)) => [x[0], x[1], x[2]],
        Err(e) => {
            write_c_err(serr, &e);
            return -1;
        }
    };
    let (body_geo, raw_ret) = match calc_internal(tjd_ut, true, ipl, xyz_flag) {
        Ok((x, rf)) => ([x[0], x[1], x[2]], rf),
        Err(e) => {
            write_c_err(serr, &e);
            return -1;
        }
    };
    let ret_flag = if (iflag as u32 & SEFLG_XYZ) == 0 {
        (raw_ret as u32 & !SEFLG_XYZ) as c_int
    } else {
        raw_ret
    };

    let delta = norm3(body_geo).max(1e-12);
    let r_sun = norm3(sun_geo).max(1e-12);
    let body_helio = sub3(body_geo, sun_geo);
    let r = norm3(body_helio).max(1e-12);

    // Phase angle i: angle at body between Sun and Earth (0 for Sun itself)
    let is_sun = (ipl as u32) == SE_SUN;
    let cos_i = ((r * r + delta * delta - r_sun * r_sun) / (2.0 * r * delta)).clamp(-1.0, 1.0);
    let phase_angle_deg = if is_sun { 0.0 } else { cos_i.acos() * RAD2DEG };
    let illum_frac = if is_sun { 0.0 } else { 0.5 * (1.0 + cos_i) };

    // Elongation: angle at Earth between Sun and body
    let cos_e = ((delta * delta + r_sun * r_sun - r * r) / (2.0 * delta * r_sun)).clamp(-1.0, 1.0);
    let elong_deg = if is_sun { 0.0 } else { cos_e.acos() * RAD2DEG };

    // Planetary radii (km): volumetric Saturn 58232 km, Sun 696000 km
    let r_km = match ipl as u32 {
        SE_SUN => 696_000.0,
        SE_MOON => 1_737.4,
        SE_MERCURY => 2_439.7,
        SE_VENUS => 6_051.8,
        SE_MARS => 3_396.2,
        SE_JUPITER => 71_492.0,
        SE_SATURN => 58_232.0,
        SE_URANUS => 25_559.0,
        SE_NEPTUNE => 24_764.0,
        SE_PLUTO => 1_188.3,
        SE_CERES => 469.7,
        SE_PALLAS => 256.0,
        SE_JUNO => 123.0,
        SE_VESTA => 262.7,
        _ => 100.0,
    };
    let diam_deg = 2.0 * (r_km / (delta * AU_KM)).min(1.0).asin() * RAD2DEG;

    // Mallama & Hilton (2018) V-magnitude formulas
    let dist_term = 5.0 * (r * delta).log10();
    let i_d = phase_angle_deg;
    let a_moon = 384_400.0 / AU_KM;
    let v_mag = match ipl as u32 {
        SE_SUN => -26.86 + 5.0 * delta.log10(),
        SE_MOON => {
            if i_d > 147.138_546_5 {
                4.356_05
                    - 7.5 * (180.0 - i_d).max(1e-4).log10()
                    + 5.0 * (r * delta / a_moon).log10()
            } else {
                -12.73
                    + 0.026 * i_d
                    + 4e-9 * i_d.powi(4)
                    + 5.0 * (r * delta / a_moon).log10()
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
            -4.384
                + dist_term
                - 1.044e-3 * i_d
                + 3.687e-4 * i_d.powi(2)
                - 2.814e-6 * i_d.powi(3)
                + 8.938e-9 * i_d.powi(4)
        }
        SE_MARS => -1.601 + dist_term + 0.022_67 * i_d - 0.000_130_2 * i_d.powi(2),
        SE_JUPITER => -9.395 + dist_term - 0.000_37 * i_d + 0.000_616 * i_d.powi(2),
        SE_SATURN => {
            // Saturn North Pole ICRS (WGCCRE): ra0 = 40.589 deg, dec0 = 83.537 deg
            let (sra, cra) = (40.589 * DEG2RAD).sin_cos();
            let (sdc, cdc) = (83.537 * DEG2RAD).sin_cos();
            let pole_icrs = [cdc * cra, cdc * sra, sdc];
            let pole_frame = transform_icrs_to_requested(pole_icrs, jd_tt, xyz_flag as u32, snap);
            let sin_be = -dot3(pole_frame, scale3(body_geo, 1.0 / delta));
            let sin_bs = -dot3(pole_frame, scale3(body_helio, 1.0 / r));
            let sin_b = if sin_be * sin_bs > 0.0 {
                (sin_be * sin_bs).sqrt().clamp(0.0, 1.0)
            } else {
                0.0
            };
            -8.914 + dist_term - 1.825 * sin_b + 0.026 * i_d
                - 0.378 * sin_b * (-2.25 * i_d * DEG2RAD).exp()
        }
        SE_URANUS => -7.110 + dist_term + 0.006_587 * i_d,
        SE_NEPTUNE => -7.00 + dist_term + 0.007_94 * i_d,
        SE_PLUTO => -1.00 + dist_term + 0.041 * i_d,
        SE_CERES => 3.34 + dist_term + 0.03 * i_d,
        _ => 10.0 + dist_term + 0.03 * i_d,
    };

    // Equatorial horizontal parallax pi_0 = arcsin(R_earth_eq / Delta) in degrees
    let horiz_parallax_deg = (6_378.137 / (delta * AU_KM)).min(1.0).asin() * RAD2DEG;

    let out = unsafe { std::slice::from_raw_parts_mut(attr, 20) };
    out.fill(0.0);
    out[0] = phase_angle_deg;
    out[1] = illum_frac;
    out[2] = elong_deg;
    out[3] = diam_deg;
    out[4] = v_mag;
    out[5] = horiz_parallax_deg;
    ret_flag
}

#[inline]
fn sun_moon_elong_signed(jd_ut: f64, iflag: i32) -> Result<(f64, f64, f64, f64, f64), String> {
    let mut serr = [0 as c_char; 256];
    let mut xs = [0.0; 6];
    let mut xm = [0.0; 6];
    let fl = (iflag as u32 & (SEFLG_SWIEPH | SEFLG_MOSEPH | SEFLG_JPLEPH)) as i32;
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
    l2_center: f64,
    l2_limb: f64,
    ra_diff_deg: f64,
}

fn eval_bessel_solar(jd_ut: f64, ifl: i32) -> Result<BesselSample, String> {
    let ephe = (ifl as u32 & (SEFLG_SWIEPH | SEFLG_MOSEPH | SEFLG_JPLEPH)) as i32;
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

/// Global solar eclipse finder `swe_sol_eclipse_when_glob`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_sol_eclipse_when_glob(
    tjd_start: f64,
    ifl: c_int,
    ifltype: c_int,
    tret: *mut f64,
    backward: c_int,
    serr: *mut c_char,
) -> c_int {
    if !tjd_start.is_finite() || tret.is_null() {
        write_c_err(serr, "Invalid argument in swe_sol_eclipse_when_glob");
        return -1;
    }
    let dir = if backward != 0 { -1.0 } else { 1.0 };
    // Safe inter-lunation stride (< shortest synodic month ~29.27d) so no New Moon is skipped.
    let step_safe = 25.0;
    let mut t = tjd_start;

    for _scan in 0..80 {
        let Ok((sl0, ml0, _, _, _)) = sun_moon_elong_signed(t, ifl) else {
            write_c_err(serr, "Ephemeris error searching solar eclipse");
            return -1;
        };
        let mut diff = (ml0 - sl0).rem_euclid(360.0);
        if diff > 180.0 {
            diff -= 360.0;
        }
        let step_to_new = if dir > 0.0 {
            if diff <= 0.0 { -diff } else { 360.0 - diff }
        } else {
            if diff >= 0.0 { -diff } else { -(360.0 + diff) }
        };
        let mut t_syz = t + step_to_new / 12.190_75;
        for _ in 0..7 {
            let Ok((s1, m1, _, _, _)) = sun_moon_elong_signed(t_syz, ifl) else { break };
            let mut d1 = (m1 - s1).rem_euclid(360.0);
            if d1 > 180.0 {
                d1 -= 360.0;
            }
            if d1.abs() < 1e-8 {
                break;
            }
            t_syz -= d1 / 12.190_75;
        }
        if (dir > 0.0 && t_syz < tjd_start - 0.35) || (dir < 0.0 && t_syz > tjd_start + 0.35) {
            t = t_syz + dir * step_safe;
            continue;
        }

        // Minimize fundamental-plane gamma(t) via golden section on [t_syz - 0.12, t_syz + 0.12]
        let mut a = t_syz - 0.12;
        let mut b = t_syz + 0.12;
        let gr = 0.5 * (5.0_f64.sqrt() - 1.0);
        let mut c = b - gr * (b - a);
        let mut d = a + gr * (b - a);
        let mut fc = eval_bessel_solar(c, ifl).map_or(f64::INFINITY, |s| s.gamma);
        let mut fd = eval_bessel_solar(d, ifl).map_or(f64::INFINITY, |s| s.gamma);
        for _ in 0..24 {
            if fc < fd {
                b = d;
                d = c;
                fd = fc;
                c = b - gr * (b - a);
                fc = eval_bessel_solar(c, ifl).map_or(f64::INFINITY, |s| s.gamma);
            } else {
                a = c;
                c = d;
                fc = fd;
                d = a + gr * (b - a);
                fd = eval_bessel_solar(d, ifl).map_or(f64::INFINITY, |s| s.gamma);
            }
        }
        let t_best = 0.5 * (a + b);
        if (dir > 0.0 && t_best < tjd_start - 1e-6) || (dir < 0.0 && t_best > tjd_start + 1e-6) {
            t = t_syz + dir * step_safe;
            continue;
        }
        let Ok(bs_best) = eval_bessel_solar(t_best, ifl) else {
            t = t_syz + dir * step_safe;
            continue;
        };
        let pen_crit = bs_best.l1_fp + bs_best.rho_limb / bs_best.cos_f1;
        if bs_best.gamma <= pen_crit {
            let is_central = bs_best.gamma <= bs_best.rho_limb;
            let flags = if is_central {
                if bs_best.l2_center < 0.0 && bs_best.l2_limb > 0.0 {
                    SE_ECL_CENTRAL | SE_ECL_ANNULAR_TOTAL
                } else if bs_best.l2_center < 0.0 {
                    SE_ECL_CENTRAL | SE_ECL_TOTAL
                } else {
                    SE_ECL_CENTRAL | SE_ECL_ANNULAR
                }
            } else {
                SE_ECL_PARTIAL | 2 // NONCENTRAL
            };
            if ifltype != 0 && (flags & (ifltype as u32)) == 0 {
                t = t_syz + dir * step_safe;
                continue;
            }
            // Exact RA conjunction time tret[1]
            let ra_fn = |tq: f64| -> f64 {
                eval_bessel_solar(tq, ifl).map_or(0.0, |s| s.ra_diff_deg)
            };
            let t_conj = bisect_root(t_best - 0.12, t_best + 0.12, ra_fn(t_best - 0.12), ra_fn(t_best + 0.12), &ra_fn);

            // Penumbral contacts tret[2], tret[3]
            let pen_fn = |tq: f64| -> f64 {
                eval_bessel_solar(tq, ifl).map_or(1.0, |s| s.gamma - (s.l1_fp + s.rho_limb / s.cos_f1))
            };
            let t_beg = bisect_root(t_best - 0.30, t_best, pen_fn(t_best - 0.30), pen_fn(t_best), &pen_fn);
            let t_end = bisect_root(t_best, t_best + 0.30, pen_fn(t_best), pen_fn(t_best + 0.30), &pen_fn);

            // Central contacts tret[4], tret[5]
            let (t_c_beg, t_c_end) = if is_central {
                let cen_fn = |tq: f64| -> f64 {
                    eval_bessel_solar(tq, ifl).map_or(1.0, |s| s.gamma - s.rho_limb)
                };
                let t0c = bisect_root(t_best - 0.20, t_best, cen_fn(t_best - 0.20), cen_fn(t_best), &cen_fn);
                let t1c = bisect_root(t_best, t_best + 0.20, cen_fn(t_best), cen_fn(t_best + 0.20), &cen_fn);
                (t0c, t1c)
            } else {
                (0.0, 0.0)
            };

            let out = unsafe { std::slice::from_raw_parts_mut(tret, 10) };
            out.fill(0.0);
            out[0] = t_best;
            out[1] = t_conj;
            out[2] = t_beg;
            out[3] = t_end;
            out[4] = t_c_beg;
            out[5] = t_c_end;
            return flags as i32;
        }
        t = t_syz + dir * step_safe;
    }
    write_c_err(serr, "No solar eclipse found in scan horizon");
    -1
}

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

/// Global lunar eclipse finder `swe_lun_eclipse_when`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_lun_eclipse_when(
    tjd_start: f64,
    ifl: c_int,
    ifltype: c_int,
    tret: *mut f64,
    backward: c_int,
    serr: *mut c_char,
) -> c_int {
    if !tjd_start.is_finite() || tret.is_null() {
        write_c_err(serr, "Invalid argument in swe_lun_eclipse_when");
        return -1;
    }
    let dir = if backward != 0 { -1.0 } else { 1.0 };
    let step_safe = 25.0;
    let mut t = tjd_start;

    for _scan in 0..80 {
        let Ok((sl0, ml0, _, _, _)) = sun_moon_elong_signed(t, ifl) else {
            write_c_err(serr, "Ephemeris error searching lunar eclipse");
            return -1;
        };
        let mut diff = (ml0 - sl0 - 180.0).rem_euclid(360.0);
        if diff > 180.0 {
            diff -= 360.0;
        }
        let step_to_full = if dir > 0.0 {
            if diff <= 0.0 { -diff } else { 360.0 - diff }
        } else {
            if diff >= 0.0 { -diff } else { -(360.0 + diff) }
        };
        let mut t_syz = t + step_to_full / 12.190_75;
        for _ in 0..7 {
            let Ok((s1, m1, _, _, _)) = sun_moon_elong_signed(t_syz, ifl) else { break };
            let mut d1 = (m1 - s1 - 180.0).rem_euclid(360.0);
            if d1 > 180.0 {
                d1 -= 360.0;
            }
            if d1.abs() < 1e-8 {
                break;
            }
            t_syz -= d1 / 12.190_75;
        }
        if (dir > 0.0 && t_syz < tjd_start - 0.35) || (dir < 0.0 && t_syz > tjd_start + 0.35) {
            t = t_syz + dir * step_safe;
            continue;
        }
        let (t_best, _lat_m, _dist_m, _dist_s, _min_sep_deg) = refine_greatest_eclipse_ut(t_syz, true, ifl);
        if (dir > 0.0 && t_best < tjd_start - 1e-6) || (dir < 0.0 && t_best > tjd_start + 1e-6) {
            t = t_syz + dir * step_safe;
            continue;
        }
        let Ok((sep, f_pen, f_umb, s_moon)) = lunar_eclipse_geom(t_best, ifl) else {
            t = t_syz + dir * step_safe;
            continue;
        };
        if sep <= f_pen + s_moon {
            let flags = if sep <= (f_umb - s_moon).max(0.0) && f_umb > s_moon {
                SE_ECL_TOTAL
            } else if sep <= f_umb + s_moon {
                SE_ECL_PARTIAL
            } else {
                SE_ECL_PENUMBRAL
            };
            if ifltype != 0 && (flags & (ifltype as u32)) == 0 {
                t = t_syz + dir * step_safe;
                continue;
            }
            let pen_fn = |tq: f64| -> f64 {
                lunar_eclipse_geom(tq, ifl).map_or(1.0, |(s, fp, _, sm)| s - (fp + sm))
            };
            let t_pen_beg = bisect_root(t_best - 0.25, t_best, pen_fn(t_best - 0.25), pen_fn(t_best), &pen_fn);
            let t_pen_end = bisect_root(t_best, t_best + 0.25, pen_fn(t_best), pen_fn(t_best + 0.25), &pen_fn);

            let (t_umb_beg, t_umb_end) = if sep <= f_umb + s_moon {
                let umb_fn = |tq: f64| -> f64 {
                    lunar_eclipse_geom(tq, ifl).map_or(1.0, |(s, _, fu, sm)| s - (fu + sm))
                };
                (
                    bisect_root(t_best - 0.20, t_best, umb_fn(t_best - 0.20), umb_fn(t_best), &umb_fn),
                    bisect_root(t_best, t_best + 0.20, umb_fn(t_best), umb_fn(t_best + 0.20), &umb_fn),
                )
            } else {
                (0.0, 0.0)
            };

            let (t_tot_beg, t_tot_end) = if flags == SE_ECL_TOTAL {
                let tot_fn = |tq: f64| -> f64 {
                    lunar_eclipse_geom(tq, ifl).map_or(1.0, |(s, _, fu, sm)| s - (fu - sm))
                };
                (
                    bisect_root(t_best - 0.12, t_best, tot_fn(t_best - 0.12), tot_fn(t_best), &tot_fn),
                    bisect_root(t_best, t_best + 0.12, tot_fn(t_best), tot_fn(t_best + 0.12), &tot_fn),
                )
            } else {
                (0.0, 0.0)
            };

            let out = unsafe { std::slice::from_raw_parts_mut(tret, 10) };
            out.fill(0.0);
            out[0] = t_best;
            out[2] = t_umb_beg;
            out[3] = t_umb_end;
            out[4] = t_tot_beg;
            out[5] = t_tot_end;
            out[6] = t_pen_beg;
            out[7] = t_pen_end;
            return flags as i32;
        }
        t = t_syz + dir * step_safe;
    }
    write_c_err(serr, "No lunar eclipse found in scan horizon");
    -1
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_deltat_ex(tjd: f64, ephe_flag: c_int, serr: *mut c_char) -> f64 {
    let _ = serr;
    let snap = current_state_snapshot();
    deltat_sec_with_model(tjd, snap.deltat_model, ephe_flag) / SEC_PER_DAY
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
    // Reference-library conventions (black-box verified): the value is the *true* ayanamsha
    // (mean + nutation in longitude) unless SEFLG_NONUT is passed; the return flag is the caller's
    // ephemeris bits (default SWIEPH) plus SEFLG_NONUT when requested, except for star/galactic
    // based modes, which never echo SEFLG_NONUT. All other bits are dropped.
    let ephe_bits = match (ephe_flag as u32) & (SEFLG_SWIEPH | SEFLG_MOSEPH | SEFLG_JPLEPH) {
        0 => SEFLG_SWIEPH,
        b => b,
    };
    let want_nonut = (ephe_flag as u32 & SEFLG_NONUT) != 0;
    let flag_u = ephe_bits | SEFLG_SIDEREAL | if want_nonut { SEFLG_NONUT } else { 0 };
    let snap = current_state_snapshot();
    let jd_tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, flag_u as i32);
    let _ = (&FRAME_HITS, &FRAME_MISSES);
    let (ay, _) = sidereal_ecliptic_info(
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
    unsafe { *daya = ay };
    let echo_nonut = want_nonut && !crate::frames::ayanamsha_is_star_based(snap.sid_mode);
    (ephe_bits | if echo_nonut { SEFLG_NONUT } else { 0 }) as c_int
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
