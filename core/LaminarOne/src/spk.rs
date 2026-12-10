//! Unified Solar System Ephemeris evaluator (`de441_cheb.bin`, `sb441_c4_cheb.bin`,
//! `de440.bsp`, `ast300_cheb.bin`, `centaurs_cheb.bin`, and analytical `MOSEPH` fallback).
//!
//! All state vectors returned here are in the **ICRS / BCRS Equatorial J2000 frame**,
//! in **AU** (position) and **AU/day** (velocity), at coordinate time **TDB** (Julian Date).

#![allow(clippy::excessive_precision)]

use crate::bindings::{
    SEFLG_JPLEPH, SEFLG_MOSEPH, SEFLG_SWIEPH, SE_AST_OFFSET, SE_CERES, SE_CHIRON, SE_EARTH,
    SE_JUNO, SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PALLAS, SE_PHOLUS,
    SE_PLUTO, SE_SATURN, SE_SUN, SE_URANUS, SE_VENUS, SE_VESTA,
};
use crate::blob::{ensure_auto_mounted, mounted_blob, EpheBlob};
use crate::cache::{current_state_snapshot, get_or_eval_frame};
use crate::frames::{mat3_apply, mat3_mul, mat3_transpose, rot_x};

pub const DE441_MIN_JD: f64 = -3_026_605.5;
pub const DE441_MAX_JD: f64 = 7_929_133.5;
pub const MOSEPH_MIN_JD: f64 = 625_296.5; // ~ -3001 BCE
pub const MOSEPH_MAX_JD: f64 = 2_817_152.5; // ~ +3001 CE
pub const DEFAULT_EMRAT: f64 = 81.300_568_221_497_22;
const OBLIQ_J2000_RAD: f64 = (84381.406 / 3600.0) * std::f64::consts::PI / 180.0;

#[inline]
fn ssb_body_naif_for_swe(ipl: i32) -> Option<i32> {
    match ipl as u32 {
        SE_SUN => Some(10),
        SE_MERCURY => Some(1),
        SE_VENUS => Some(2),
        SE_MARS => Some(4),
        SE_JUPITER => Some(5),
        SE_SATURN => Some(6),
        SE_URANUS => Some(7),
        SE_NEPTUNE => Some(8),
        SE_PLUTO => Some(9),
        SE_CERES => Some(2_000_001),
        SE_PALLAS => Some(2_000_002),
        SE_JUNO => Some(2_000_003),
        SE_VESTA => Some(2_000_004),
        _ => None,
    }
}

/// Evaluates heliocentric ICRS Equatorial `(pos_au, vel_aud)` for `ast300_cheb.bin` MPC body.
/// (`ast300_cheb.bin` / `codes_300ast_20100725.bsp` stores coordinates centered on NAIF 10 Sun.)
#[inline]
fn blob_allows_moseph_fallback(blob: &EpheBlob, iflag: i32, jd_tdb: f64) -> bool {
    (iflag as u32 & SEFLG_JPLEPH) == 0
        && jd_tdb.is_finite()
        && (MOSEPH_MIN_JD..=MOSEPH_MAX_JD).contains(&jd_tdb)
        && blob
            .de441_cz
            .as_ref()
            .map(|c| c.allow_moseph_fallback())
            .unwrap_or(false)
}

pub(crate) fn eval_ast300_helio_icrs(
    mpc_number: u32,
    jd_tdb: f64,
) -> Result<([f64; 3], [f64; 3]), String> {
    ensure_auto_mounted(None);
    let blob = mounted_blob().ok_or_else(|| "Ephemeris blob not mounted".to_string())?;
    if let Some(ast_cz) = blob.ast300_cz.as_ref() {
        if ast_cz.find_mpc_index(mpc_number).is_some() {
            return ast_cz
                .eval_by_mpc_offset(blob.raw(), mpc_number, jd_tdb, 0.0)
                .ok_or_else(|| {
                    format!(
                        "Asteroid MPC {mpc_number} outside ast300_cz.bin time span at JD {jd_tdb:.2}"
                    )
                });
        }
        if blob.ast300.is_none() {
            return Err(format!("Asteroid MPC {mpc_number} not found in ast300_cz.bin"));
        }
    }
    let ast = blob
        .ast300
        .as_ref()
        .ok_or_else(|| "ast300_cheb.bin absent from ephemeris blob".to_string())?;
    if !ast.by_mpc.contains_key(&mpc_number) {
        return Err(format!("Asteroid MPC {mpc_number} not found in ast300_cheb.bin"));
    }
    ast.eval_ssb_icrs(blob.raw(), mpc_number, jd_tdb)
        .ok_or_else(|| {
            format!(
                "Asteroid MPC {mpc_number} outside ast300_cheb.bin time span at JD {jd_tdb:.2}"
            )
        })
}

fn eval_ast300_ssb_icrs(
    mpc_number: u32,
    jd_tdb: f64,
) -> Result<([f64; 3], [f64; 3], u32), String> {
    let (hp, hv) = match eval_ast300_helio_icrs(mpc_number, jd_tdb) {
        Ok(v) => v,
        // Not one of the 300 JPL-fitted asteroids: integrate its MPCORB orbit.
        Err(e300) => crate::mpcorb::helio_icrs(mpc_number, jd_tdb).map_err(|e| {
            if crate::mpcorb::catalog().is_some() { e } else { e300 }
        })?,
    };
    let (sun_p, sun_v, _) = eval_body_ssb_icrs(SE_SUN as i32, jd_tdb, SEFLG_SWIEPH as i32)?;
    Ok((
        [hp[0] + sun_p[0], hp[1] + sun_p[1], hp[2] + sun_p[2]],
        [hv[0] + sun_v[0], hv[1] + sun_v[1], hv[2] + sun_v[2]],
        SEFLG_SWIEPH,
    ))
}

pub(crate) fn eval_planet_in_blob(
    blob: &EpheBlob,
    ipl: i32,
    jd_tdb: f64,
) -> Option<([f64; 3], [f64; 3])> {
    let raw = blob.raw();

    if let Some(de_cz) = blob.de441_cz.as_ref() {
        if ipl as u32 == SE_EARTH {
            if let (Some((ep, ev)), Some((mp, mv))) = (
                de_cz.eval_offset(raw, 3, jd_tdb, 0.0),
                de_cz.eval_offset(raw, 301, jd_tdb, 0.0),
            ) {
                let inv_e = 1.0 / de_cz.emrat;
                return Some((
                    [ep[0] - mp[0] * inv_e, ep[1] - mp[1] * inv_e, ep[2] - mp[2] * inv_e],
                    [ev[0] - mv[0] * inv_e, ev[1] - mv[1] * inv_e, ev[2] - mv[2] * inv_e],
                ));
            }
        } else if ipl as u32 == SE_MOON {
            if let (Some((ep, ev)), Some((mp, mv))) = (
                de_cz.eval_offset(raw, 3, jd_tdb, 0.0),
                de_cz.eval_offset(raw, 301, jd_tdb, 0.0),
            ) {
                return Some((
                    [ep[0] + mp[0], ep[1] + mp[1], ep[2] + mp[2]],
                    [ev[0] + mv[0], ev[1] + mv[1], ev[2] + mv[2]],
                ));
            }
        } else if let Some(naif_id) = ssb_body_naif_for_swe(ipl) {
            if naif_id < 100 {
                if let Some(st) = de_cz.eval_offset(raw, naif_id, jd_tdb, 0.0) {
                    return Some(st);
                }
            }
        }
    }

    if let Some(de) = blob.de441.as_ref() {
        if ipl as u32 == SE_EARTH {
            if let (Some((ep, ev)), Some((mp, mv))) =
                (de.eval_raw(raw, 3, jd_tdb), de.eval_raw(raw, 301, jd_tdb))
            {
                let inv_e = 1.0 / de.emrat;
                return Some((
                    [ep[0] - mp[0] * inv_e, ep[1] - mp[1] * inv_e, ep[2] - mp[2] * inv_e],
                    [ev[0] - mv[0] * inv_e, ev[1] - mv[1] * inv_e, ev[2] - mv[2] * inv_e],
                ));
            }
        } else if ipl as u32 == SE_MOON {
            if let (Some((ep, ev)), Some((mp, mv))) =
                (de.eval_raw(raw, 3, jd_tdb), de.eval_raw(raw, 301, jd_tdb))
            {
                return Some((
                    [ep[0] + mp[0], ep[1] + mp[1], ep[2] + mp[2]],
                    [ev[0] + mv[0], ev[1] + mv[1], ev[2] + mv[2]],
                ));
            }
        } else if let Some(naif_id) = ssb_body_naif_for_swe(ipl) {
            if naif_id < 100 {
                if let Some(st) = de.eval_raw(raw, naif_id, jd_tdb) {
                    return Some(st);
                }
            }
        }
    }

    if let Some(spk) = blob.de440_spk.as_ref() {
        let emrat = blob
            .de441_cz
            .as_ref()
            .map(|d| d.emrat)
            .or_else(|| blob.de441.as_ref().map(|d| d.emrat))
            .unwrap_or(DEFAULT_EMRAT);
        if ipl as u32 == SE_EARTH {
            if let Some(st) = spk.eval_ssb(raw, 399, jd_tdb, emrat) {
                return Some(st);
            }
        } else if ipl as u32 == SE_MOON {
            if let Some(st) = spk.eval_ssb(raw, 301, jd_tdb, emrat) {
                return Some(st);
            }
        } else if let Some(naif_id) = ssb_body_naif_for_swe(ipl) {
            if naif_id < 100 {
                if let Some(st) = spk.eval_ssb(raw, naif_id, jd_tdb, emrat) {
                    return Some(st);
                }
            }
        }
    }

    if let Some(naif_id) = ssb_body_naif_for_swe(ipl) {
        if naif_id >= 2_000_001 && naif_id <= 2_000_004 {
            // `sb441_*` and `ast300_*` store heliocentric (center = Sun) ICRS coordinates.
            let helio = blob
                .sb441_cz
                .as_ref()
                .and_then(|sb| {
                    sb.find_body_index(naif_id)
                        .and_then(|bi| sb.eval_body_idx_offset(raw, bi, jd_tdb, 0.0))
                })
                .or_else(|| {
                    blob.ast300_cz
                        .as_ref()
                        .and_then(|ast| ast.eval_by_mpc_offset(raw, (naif_id - 2_000_000) as u32, jd_tdb, 0.0))
                })
                .or_else(|| blob.sb441.as_ref().and_then(|sb| sb.eval_raw(raw, naif_id, jd_tdb)))
                .or_else(|| {
                    blob.ast300
                        .as_ref()
                        .and_then(|ast| ast.eval_ssb_icrs(raw, (naif_id - 2_000_000) as u32, jd_tdb))
                });
            if let Some((hp, hv)) = helio {
                if let Some((sp, sv)) = eval_planet_in_blob(blob, SE_SUN as i32, jd_tdb) {
                    return Some((
                        [hp[0] + sp[0], hp[1] + sp[1], hp[2] + sp[2]],
                        [hv[0] + sv[0], hv[1] + sv[1], hv[2] + sv[2]],
                    ));
                }
            }
        }
    }

    if ipl as u32 == SE_CHIRON || ipl as u32 == SE_PHOLUS {
        if let Some(ctr) = blob.centaurs.as_ref() {
            if let Some(st) = ctr.eval_ssb_icrs(raw, ipl as u32, jd_tdb) {
                return Some(st);
            }
        }
    }

    None
}

/// Geocentric Moshier-lunar state (DE404 fit) in the ICRS-labelled equatorial
/// frame used by this module, mirroring `swi_moshmoon()` (`swemmoon.c`):
/// `ecldat_equ2000()` plus its special three-point speed formula.
fn moseph_moon_geo_state(jd_tdb: f64) -> ([f64; 3], [f64; 3]) {
    const MOON_SPEED_INTV: f64 = 0.00005;
    let snap = current_state_snapshot();
    let to_icrs = |jd: f64| -> [f64; 3] {
        let m = crate::moshier_moon::moon_geocentric(jd);
        let (sl, cl) = m[0].sin_cos();
        let (sb, cb) = m[1].sin_cos();
        let ecl = [m[2] * cb * cl, m[2] * cb * sl, m[2] * sb];
        let fd = get_or_eval_frame(jd, snap.prec_model, snap.nut_model, snap.bias_model);
        let m_ecl = mat3_mul(&rot_x(fd.eps_mean), &fd.pb);
        mat3_apply(&mat3_transpose(&m_ecl), ecl)
    };
    let p0 = to_icrs(jd_tdb);
    let p1 = to_icrs(jd_tdb + MOON_SPEED_INTV);
    let p2 = to_icrs(jd_tdb - MOON_SPEED_INTV);
    let mut vel = [0.0f64; 3];
    for i in 0..3 {
        let b = (p1[i] - p2[i]) / 2.0;
        let a = (p1[i] + p2[i]) / 2.0 - p0[i];
        vel[i] = (2.0 * a + b) / MOON_SPEED_INTV;
    }
    (p0, vel)
}

/// Evaluates Earth and Moon barycentric SSB states + zero-cancellation geocentric Moon vector:
/// `(earth_pos, earth_vel, moon_ssb_pos, moon_ssb_vel, moon_geo_pos, moon_geo_vel, src_flag)`.
pub(crate) fn eval_earth_moon_system(
    jd_tdb: f64,
    iflag: i32,
) -> Result<([f64; 3], [f64; 3], [f64; 3], [f64; 3], [f64; 3], [f64; 3], u32), String> {
    let want_moseph = (iflag as u32 & SEFLG_MOSEPH) != 0;
    let src_flag = if (iflag as u32 & SEFLG_JPLEPH) != 0 && (iflag as u32 & SEFLG_SWIEPH) == 0 {
        SEFLG_JPLEPH
    } else {
        SEFLG_SWIEPH
    };

    if !want_moseph {
        ensure_auto_mounted(None);
        if let Some(blob) = mounted_blob() {
            let raw = blob.raw();
            if let Some(de_cz) = blob.de441_cz.as_ref() {
                if let (Some((ep, ev)), Some((mp, mv))) = (
                    de_cz.eval_offset(raw, 3, jd_tdb, 0.0),
                    de_cz.eval_offset(raw, 301, jd_tdb, 0.0),
                ) {
                    let inv_e = 1.0 / de_cz.emrat;
                    let geo_scale = 1.0 + inv_e;
                    let earth_p = [ep[0] - mp[0] * inv_e, ep[1] - mp[1] * inv_e, ep[2] - mp[2] * inv_e];
                    let earth_v = [ev[0] - mv[0] * inv_e, ev[1] - mv[1] * inv_e, ev[2] - mv[2] * inv_e];
                    let moon_p = [ep[0] + mp[0], ep[1] + mp[1], ep[2] + mp[2]];
                    let moon_v = [ev[0] + mv[0], ev[1] + mv[1], ev[2] + mv[2]];
                    let geo_p = [mp[0] * geo_scale, mp[1] * geo_scale, mp[2] * geo_scale];
                    let geo_v = [mv[0] * geo_scale, mv[1] * geo_scale, mv[2] * geo_scale];
                    return Ok((earth_p, earth_v, moon_p, moon_v, geo_p, geo_v, src_flag));
                }
            }
            if let Some(de) = blob.de441.as_ref() {
                if let (Some((ep, ev)), Some((mp, mv))) =
                    (de.eval_raw(raw, 3, jd_tdb), de.eval_raw(raw, 301, jd_tdb))
                {
                    let inv_e = 1.0 / de.emrat;
                    let geo_scale = 1.0 + inv_e;
                    let earth_p = [ep[0] - mp[0] * inv_e, ep[1] - mp[1] * inv_e, ep[2] - mp[2] * inv_e];
                    let earth_v = [ev[0] - mv[0] * inv_e, ev[1] - mv[1] * inv_e, ev[2] - mv[2] * inv_e];
                    let moon_p = [ep[0] + mp[0], ep[1] + mp[1], ep[2] + mp[2]];
                    let moon_v = [ev[0] + mv[0], ev[1] + mv[1], ev[2] + mv[2]];
                    let geo_p = [mp[0] * geo_scale, mp[1] * geo_scale, mp[2] * geo_scale];
                    let geo_v = [mv[0] * geo_scale, mv[1] * geo_scale, mv[2] * geo_scale];
                    return Ok((earth_p, earth_v, moon_p, moon_v, geo_p, geo_v, src_flag));
                }
            }
            if let Some(spk) = blob.de440_spk.as_ref() {
                let emrat = DEFAULT_EMRAT;
                if let (Some((ep, ev)), Some((mp, mv))) =
                    (spk.eval_ssb(raw, 399, jd_tdb, emrat), spk.eval_ssb(raw, 301, jd_tdb, emrat))
                {
                    let geo_p = [mp[0] - ep[0], mp[1] - ep[1], mp[2] - ep[2]];
                    let geo_v = [mv[0] - ev[0], mv[1] - ev[1], mv[2] - ev[2]];
                    return Ok((ep, ev, mp, mv, geo_p, geo_v, src_flag));
                }
            }
            if !blob_allows_moseph_fallback(blob, iflag, jd_tdb) {
                return Err(format!("JD {jd_tdb:.2} is outside loaded DE441 ephemeris span"));
            }
        }
    }

    let (ep, ev) = eval_moseph_ssb_icrs(SE_EARTH as i32, jd_tdb)?;
    let (mp_geo, mv_geo) = moseph_moon_geo_state(jd_tdb);
    let mp = [ep[0] + mp_geo[0], ep[1] + mp_geo[1], ep[2] + mp_geo[2]];
    let mv = [ev[0] + mv_geo[0], ev[1] + mv_geo[1], ev[2] + mv_geo[2]];
    let geo_p = mp_geo;
    let geo_v = mv_geo;
    Ok((ep, ev, mp, mv, geo_p, geo_v, SEFLG_MOSEPH))
}

/// Evaluates zero-cancellation geocentric Moon `(pos_au, vel_aud, src_flag)` at `jd_tdb + dt_offset`,
/// preserving full mantissa resolution for small light-time offsets `dt_offset` near large Julian dates.
pub(crate) fn eval_moon_geo_offset(
    jd_tdb: f64,
    dt_offset: f64,
    iflag: i32,
) -> Result<([f64; 3], [f64; 3], u32), String> {
    let want_moseph = (iflag as u32 & SEFLG_MOSEPH) != 0;
    let src_flag = if (iflag as u32 & SEFLG_JPLEPH) != 0 && (iflag as u32 & SEFLG_SWIEPH) == 0 {
        SEFLG_JPLEPH
    } else {
        SEFLG_SWIEPH
    };

    if !want_moseph {
        ensure_auto_mounted(None);
        if let Some(blob) = mounted_blob() {
            let raw = blob.raw();
            if let Some(de_cz) = blob.de441_cz.as_ref() {
                if let Some((mp, mv)) = de_cz.eval_offset(raw, 301, jd_tdb, dt_offset) {
                    let geo_scale = 1.0 + 1.0 / de_cz.emrat;
                    return Ok((
                        [mp[0] * geo_scale, mp[1] * geo_scale, mp[2] * geo_scale],
                        [mv[0] * geo_scale, mv[1] * geo_scale, mv[2] * geo_scale],
                        src_flag,
                    ));
                }
            }
            if let Some(de) = blob.de441.as_ref() {
                if let Some((mp, mv)) = de.eval_raw_offset(raw, 301, jd_tdb, dt_offset) {
                    let geo_scale = 1.0 + 1.0 / de.emrat;
                    return Ok((
                        [mp[0] * geo_scale, mp[1] * geo_scale, mp[2] * geo_scale],
                        [mv[0] * geo_scale, mv[1] * geo_scale, mv[2] * geo_scale],
                        src_flag,
                    ));
                }
            }
            if let Some(spk) = blob.de440_spk.as_ref() {
                let t_eff = jd_tdb + dt_offset;
                let emrat = DEFAULT_EMRAT;
                if let (Some((ep, ev)), Some((mp, mv))) =
                    (spk.eval_ssb(raw, 399, t_eff, emrat), spk.eval_ssb(raw, 301, t_eff, emrat))
                {
                    return Ok((
                        [mp[0] - ep[0], mp[1] - ep[1], mp[2] - ep[2]],
                        [mv[0] - ev[0], mv[1] - ev[1], mv[2] - ev[2]],
                        src_flag,
                    ));
                }
            }
            let t_eff = jd_tdb + dt_offset;
            if !blob_allows_moseph_fallback(blob, iflag, t_eff) {
                return Err(format!("JD {t_eff:.2} is outside loaded DE441 ephemeris span"));
            }
        }
    }

    let t_eff = jd_tdb + dt_offset;
    let (geo_p, geo_v) = moseph_moon_geo_state(t_eff);
    Ok((geo_p, geo_v, SEFLG_MOSEPH))
}

/// Evaluates Solar System Barycentric ICRS `(pos_au, vel_aud, used_source_flag)`.
pub(crate) fn eval_body_ssb_icrs(
    ipl: i32,
    jd_tdb: f64,
    iflag: i32,
) -> Result<([f64; 3], [f64; 3], u32), String> {
    let req_src = if (iflag as u32 & SEFLG_MOSEPH) != 0 {
        SEFLG_MOSEPH
    } else if (iflag as u32 & SEFLG_JPLEPH) != 0 && (iflag as u32 & SEFLG_SWIEPH) == 0 {
        SEFLG_JPLEPH
    } else {
        SEFLG_SWIEPH
    };
    // legacy engine evaluates asteroid files regardless of SEFLG_MOSEPH; only the
    // returned flag follows the request.  Mirror that here.
    let is_file_asteroid = matches!(
        ipl as u32,
        SE_CHIRON | SE_PHOLUS | SE_CERES | SE_PALLAS | SE_JUNO | SE_VESTA
    );
    if ipl >= 0 && (ipl as u32) > SE_AST_OFFSET {
        let mpc = (ipl as u32) - SE_AST_OFFSET;
        let (p, v, _) = eval_ast300_ssb_icrs(mpc, jd_tdb)?;
        return Ok((p, v, req_src));
    }

    let want_moseph = req_src == SEFLG_MOSEPH;
    let src_flag = if req_src == SEFLG_MOSEPH && is_file_asteroid {
        SEFLG_MOSEPH
    } else {
        req_src
    };

    if !want_moseph || is_file_asteroid {
        ensure_auto_mounted(None);
        if let Some(blob) = mounted_blob() {
            if let Some((p, v)) = eval_planet_in_blob(blob, ipl, jd_tdb) {
                return Ok((p, v, src_flag));
            }
            if blob.de441_cz.is_some() || blob.de441.is_some() || blob.de440_spk.is_some() {
                if (ipl as u32) == SE_CHIRON || (ipl as u32) == SE_PHOLUS {
                    return Err(format!("Body {ipl} outside Centaur ephemeris span at JD {jd_tdb:.2}"));
                }
                let can_moseph = blob_allows_moseph_fallback(blob, iflag, jd_tdb)
                    && ((0..=9).contains(&ipl)
                        || (ipl as u32) == SE_EARTH
                        || (ipl as u32) == SE_MOON);
                if !can_moseph
                    && (ssb_body_naif_for_swe(ipl).is_some()
                        || (ipl as u32) == SE_EARTH
                        || (ipl as u32) == SE_MOON)
                {
                    return Err(format!(
                        "Body {ipl} outside loaded DE441 ephemeris span at JD {jd_tdb:.2}"
                    ));
                }
            }
        }
    }

    if (iflag as u32 & (SEFLG_SWIEPH | SEFLG_JPLEPH)) != 0
        && !want_moseph
        && mounted_blob().is_none()
        && !(0..=9).contains(&ipl)
        && (ipl as u32) != SE_EARTH
    {
        return Err(format!("Body {ipl} requires mounted ephemeris blob"));
    }

    if want_moseph && (ipl as u32) == SE_MOON {
        let (_, _, mp, mv, _, _, src) = eval_earth_moon_system(jd_tdb, iflag)?;
        return Ok((mp, mv, src));
    }

    let (p, v) = eval_moseph_ssb_icrs(ipl, jd_tdb)?;
    Ok((p, v, SEFLG_MOSEPH))
}

#[inline]
pub(crate) fn active_ephe_num(iflag: i32) -> i32 {
    if (iflag as u32 & SEFLG_MOSEPH) != 0 {
        return 0;
    }
    if let Some(b) = mounted_blob() {
        if b.de441_cz.is_some() || b.de441.is_some() {
            return 441;
        }
        if b.de440_spk.is_some() {
            return 440;
        }
    }
    441
}

/// Analytical pure-Rust ephemeris (Simon et al. 1994 secular Keplerian + dominant periodic terms
/// Clean-room NASA/JPL DE441-derived 5-zone C^2 analytical planetary and lunar series
/// (`crate::moseph`), evaluated for `SEFLG_MOSEPH`.
fn eval_moseph_ssb_icrs(ipl: i32, jd_tdb: f64) -> Result<([f64; 3], [f64; 3]), String> {
    if !jd_tdb.is_finite() || jd_tdb < MOSEPH_MIN_JD || jd_tdb > MOSEPH_MAX_JD {
        return Err(format!("JD {jd_tdb:.2} outside analytical MOSEPH limits [-3000..+3000]"));
    }
    let dt = 2e-3;
    let p0 = crate::moseph::eval_moseph_pos_icrs(ipl, jd_tdb)?;
    let pm = crate::moseph::eval_moseph_pos_icrs(ipl, jd_tdb - dt)?;
    let pp = crate::moseph::eval_moseph_pos_icrs(ipl, jd_tdb + dt)?;
    let vel = [
        (pp[0] - pm[0]) / (2.0 * dt),
        (pp[1] - pm[1]) / (2.0 * dt),
        (pp[2] - pm[2]) / (2.0 * dt),
    ];
    Ok((p0, vel))
}
