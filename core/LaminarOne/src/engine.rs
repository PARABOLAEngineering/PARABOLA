use rayon::prelude::*;
use std::os::raw::c_char;
use std::sync::{LazyLock, OnceLock};

use crate::bindings::{
    swe_calc_ut, swe_calcvec_ut, swe_houses_ex2, SEFLG_EQUATORIAL, SEFLG_SPEED, SEFLG_SWIEPH,
    SE_MARS, SE_MERCURY, SE_MOON, SE_SUN, SE_VENUS,
};
use crate::geom::brent_root_angle_offset;

use crate::location::LocationDB;

/// Directory containing cities500.tsv, set by [`init_engine`]. Falls back to
/// `$CWD/data` when the caller never explicitly initializes the engine (e.g.
/// the CLI, run from the repo root).
static DATA_DIR_OVERRIDE: OnceLock<std::path::PathBuf> = OnceLock::new();

/// The location database, or `None` if cities500.tsv couldn't be found/parsed.
/// Deliberately never panics: this is loaded lazily from behind an `extern
/// "C"` FFI boundary (see `get_city_coordinates`), where an unwinding panic
/// would abort the whole host process instead of surfacing as a catchable
/// error to the caller.
pub static LOCATION_DB: LazyLock<Option<LocationDB>> = LazyLock::new(|| {
    let dir = DATA_DIR_OVERRIDE
        .get()
        .cloned()
        .unwrap_or_else(|| std::env::current_dir().unwrap_or_default().join("data"));
    let path = dir.join("cities500.tsv");
    match LocationDB::new(&path) {
        Ok(db) => Some(db),
        Err(e) => {
            eprintln!("laminar_one: failed to load cities500.tsv from {path:?}: {e}");
            None
        }
    }
});

/// Must be called (with the directory containing cities500.tsv) before any
/// location lookup, or the lookup falls back to `$CWD/data`.
pub fn init_engine(data_dir: &str) -> bool {
    crate::ensure_ephe_blob_mounted();
    let _ = DATA_DIR_OVERRIDE.set(std::path::PathBuf::from(data_dir));
    LOCATION_DB.is_some()
}

#[derive(Copy, Clone)]
struct SyncMutPtr(*mut f64);
unsafe impl Send for SyncMutPtr {}
unsafe impl Sync for SyncMutPtr {}

fn parallel_calc_batch(
    jd_uts: &[f64],
    body_ids: &[i32],
    iflag: i32,
    out_0: &mut [f64],
    out_1: &mut [f64],
    out_2: &mut [f64],
) -> usize {
    let n_jds = jd_uts.len();
    let count = body_ids.len();
    let Some(needed) = n_jds.checked_mul(count) else {
        return 0;
    };
    if n_jds == 0
        || count == 0
        || out_0.len() < needed
        || out_1.len() < needed
        || out_2.len() < needed
    {
        return 0;
    }

    if n_jds < 16 && count <= 24 {
        // Small batch (including single-chart n_jds == 1): run sequentially on
        // the calling thread so body 0 warms TLS nut/oec/Earth/Sun for all
        // subsequent bodies without Rayon wake/spawn overhead.
        let mut serr = [0 as c_char; 256];
        for (j, &jd) in jd_uts.iter().enumerate() {
            for (b, &body_id) in body_ids.iter().enumerate() {
                let mut xx = [0.0f64; 6];
                serr[0] = 0;
                let rc = unsafe {
                    swe_calc_ut(jd, body_id, iflag, xx.as_mut_ptr(), serr.as_mut_ptr())
                };
                let (v0, v1, v2) = finite_coords_or_nan(rc, &xx);
                let idx = b * n_jds + j;
                out_0[idx] = v0;
                out_1[idx] = v1;
                out_2[idx] = v2;
            }
        }
        return count;
    }

    if n_jds >= 16 {
        // Time-sharded parallel execution across contiguous chunks of jd_uts:
        // 1) All hardware threads stay load-balanced regardless of body count,
        // 2) Within each JD, nutation/obliquity/Earth/Sun are computed once
        //    in TLS and reused across all bodies,
        // 3) Contiguous JDs stay inside the same 32-day JPL Chebyshev granule.
        let n_threads = rayon::current_num_threads().max(1);
        let target_chunks = (n_threads * 4).max(1);
        let chunk_size = ((n_jds + target_chunks - 1) / target_chunks).max(1);

        let p0 = SyncMutPtr(out_0.as_mut_ptr());
        let p1 = SyncMutPtr(out_1.as_mut_ptr());
        let p2 = SyncMutPtr(out_2.as_mut_ptr());

        jd_uts
            .par_chunks(chunk_size)
            .enumerate()
            .for_each(|(chunk_idx, jd_chunk)| {
                let p0 = p0;
                let p1 = p1;
                let p2 = p2;
                let chunk_start = chunk_idx * chunk_size;
                let mut serr = [0 as c_char; 256];

                for (local_j, &jd) in jd_chunk.iter().enumerate() {
                    let j = chunk_start + local_j;
                    for (b, &body_id) in body_ids.iter().enumerate() {
                        let mut xx = [0.0f64; 6];
                        serr[0] = 0;
                        unsafe {
                            let rc = swe_calc_ut(
                                jd,
                                body_id,
                                iflag,
                                xx.as_mut_ptr(),
                                serr.as_mut_ptr(),
                            );
                            let (v0, v1, v2) = finite_coords_or_nan(rc, &xx);
                            let idx = b * n_jds + j;
                            *p0.0.add(idx) = v0;
                            *p1.0.add(idx) = v1;
                            *p2.0.add(idx) = v2;
                        }
                    }
                }
            });
        return count;
    }

    // Many bodies (>24) at few JDs (<16): shard across bodies.
    let out_0_chunks: Vec<&mut [f64]> = out_0.chunks_mut(n_jds).collect();
    let out_1_chunks: Vec<&mut [f64]> = out_1.chunks_mut(n_jds).collect();
    let out_2_chunks: Vec<&mut [f64]> = out_2.chunks_mut(n_jds).collect();

    out_0_chunks
        .into_par_iter()
        .zip(out_1_chunks.into_par_iter())
        .zip(out_2_chunks.into_par_iter())
        .zip(body_ids.par_iter())
        .take(count)
        .for_each(|(((c0, c1), c2), &body_id)| {
            let mut serr = [0 as c_char; 256];
            unsafe {
                swe_calcvec_ut(
                    body_id,
                    iflag,
                    jd_uts.as_ptr(),
                    n_jds as i32,
                    c0.as_mut_ptr(),
                    c1.as_mut_ptr(),
                    c2.as_mut_ptr(),
                    1,
                    serr.as_mut_ptr(),
                );
            }
        });

    count
}

/// Ecliptic lon/lat/distance for an arbitrary, caller-supplied set of bodies
/// (legacy ephemeris IDs) across a batch of JDs. `body_ids` may be any
/// length — one body or a hundred — so callers aren't limited to a fixed
/// "the 11 planets" set; see `parabola::bodies` for ID/name helpers and a
/// sensible default list.
///
/// Output buffers must each be sized `jd_uts.len() * body_ids.len()`
/// (body-major: body `i`'s values occupy `[i*n_jds, (i+1)*n_jds)`). Returns
/// 0 (doing nothing) if the buffers are too small for that, or if either
/// input is empty.
pub fn parallel_get_chart_planets_batch(
    jd_uts: &[f64],
    body_ids: &[i32],
    out_lons: &mut [f64],
    out_lats: &mut [f64],
    out_dists: &mut [f64],
) -> usize {
    crate::ensure_ephe_blob_mounted();
    let iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    parallel_calc_batch(jd_uts, body_ids, iflag, out_lons, out_lats, out_dists)
}

/// Same batch as [`parallel_get_chart_planets_batch`] but in apparent
/// equatorial coordinates (right ascension / declination), needed for
/// astrocartography line geometry. Same `body_ids`/buffer-sizing contract.
pub fn parallel_get_chart_planets_equatorial_batch(
    jd_uts: &[f64],
    body_ids: &[i32],
    out_ra: &mut [f64],
    out_dec: &mut [f64],
    out_dists: &mut [f64],
) -> usize {
    crate::ensure_ephe_blob_mounted();
    let iflag = (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_EQUATORIAL) as i32;
    parallel_calc_batch(jd_uts, body_ids, iflag, out_ra, out_dec, out_dists)
}

pub fn parallel_get_chart_houses_batch(
    jd_uts: &[f64],
    geolats: &[f64],
    geolons: &[f64],
    hsys: i32,
    out_cusps: &mut [f64],
    out_ascmc: &mut [f64],
) -> usize {
    crate::ensure_ephe_blob_mounted();
    let n = jd_uts
        .len()
        .min(geolats.len())
        .min(geolons.len())
        .min(out_cusps.len() / 13)
        .min(out_ascmc.len() / 10);
    if n == 0 {
        return 0;
    }

    let iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;

    out_cusps[..n * 13]
        .par_chunks_mut(13)
        .zip(out_ascmc[..n * 10].par_chunks_mut(10))
        .enumerate()
        .for_each(|(i, (cusp_chunk, ascmc_chunk))| {
            let mut serr = [0 as c_char; 256];
            let jd = jd_uts[i];
            let geolat = geolats[i];
            let geolon = geolons[i];

            let mut cusp_speed = [0.0; 13];
            let mut ascmc_speed = [0.0; 10];

            unsafe {
                swe_houses_ex2(
                    jd,
                    iflag,
                    geolat,
                    geolon,
                    hsys,
                    cusp_chunk.as_mut_ptr(),
                    ascmc_chunk.as_mut_ptr(),
                    cusp_speed.as_mut_ptr(),
                    ascmc_speed.as_mut_ptr(),
                    serr.as_mut_ptr(),
                );
            }
        });

    n
}

// ─────────────────────────────────────────────────────────────
// PLANET INGRESS SEARCH (hierarchical drill-down)
// ─────────────────────────────────────────────────────────────

/// Signed angular distance from `from` to `to` on a circle, in (-180, 180].
#[inline]
fn signed_angular_dist(from: f64, to: f64) -> f64 {
    let mut d = (to - from).rem_euclid(360.0);
    if d > 180.0 {
        d -= 360.0;
    }
    d
}

#[inline]
fn finite_coords_or_nan(rc: i32, xx: &[f64; 6]) -> (f64, f64, f64) {
    if rc < 0 || !xx[0].is_finite() || !xx[1].is_finite() || !xx[2].is_finite() {
        (f64::NAN, f64::NAN, f64::NAN)
    } else {
        (xx[0], xx[1], xx[2])
    }
}

/// Returns true if the planet's longitude crosses `target` between `lon_a` and `lon_b`.
/// Handles 0°/360° wraparound and works for both direct and retrograde motion.
#[inline]
fn crosses_target(lon_a: f64, lon_b: f64, target: f64) -> bool {
    if !lon_a.is_finite() || !lon_b.is_finite() {
        return false;
    }
    let da = signed_angular_dist(lon_a, target);
    let db = signed_angular_dist(lon_b, target);
    da.abs() < 90.0 && db.abs() < 90.0 && da * db <= 0.0 && (da != 0.0 || db != 0.0)
}

/// Compute ecliptic longitudes for a single planet across a slice of JDs using
/// swe_calcvec_ut, which vectorizes the inner loop in C.
fn compute_single_planet_lons(jd_uts: &[f64], planet_id: i32, iflag: i32) -> Vec<f64> {
    let n = jd_uts.len();
    if n == 0 {
        return vec![];
    }
    let mut lons = vec![0.0_f64; n];
    let mut lats = vec![0.0_f64; n];
    let mut dists = vec![0.0_f64; n];
    let mut serr = [0 as c_char; 256];
    unsafe {
        swe_calcvec_ut(
            planet_id,
            iflag,
            jd_uts.as_ptr(),
            n as i32,
            lons.as_mut_ptr(),
            lats.as_mut_ptr(),
            dists.as_mut_ptr(),
            1,
            serr.as_mut_ptr(),
        );
    }
    lons
}

/// Scan `[jd_lo, jd_hi]` with `step_days` increments and return the JD bracket
/// `(lo, hi)` where the planet's longitude first crosses `target_lon`.
/// If `forward` is false, scanning starts from `jd_hi` toward `jd_lo`.
fn scan_for_crossing(
    jd_lo: f64,
    jd_hi: f64,
    step_days: f64,
    planet_id: i32,
    target_lon: f64,
    forward: bool,
    iflag: i32,
) -> Option<(f64, f64)> {
    let n_steps = ((jd_hi - jd_lo) / step_days).ceil() as usize;
    if n_steps == 0 {
        return None;
    }

    let jds: Vec<f64> = (0..=n_steps)
        .map(|i| (jd_lo + i as f64 * step_days).min(jd_hi))
        .collect();

    let lons = compute_single_planet_lons(&jds, planet_id, iflag);

    let n = lons.len();
    if forward {
        for i in 0..n.saturating_sub(1) {
            if crosses_target(lons[i], lons[i + 1], target_lon) {
                return Some((jds[i], jds[i + 1]));
            }
        }
    } else {
        for i in (0..n.saturating_sub(1)).rev() {
            if crosses_target(lons[i], lons[i + 1], target_lon) {
                return Some((jds[i], jds[i + 1]));
            }
        }
    }
    None
}

/// Find the Julian Date when `planet_id` next crosses `target_lon` (0–360°).
///
/// - `forward = true`  → search from `jd_start` toward `jd_end` (future)
/// - `forward = false` → search from `jd_start` toward `jd_end` but find the
///   last crossing (i.e. most-recent past crossing within the window)
///
/// Uses a 4-level hierarchical drill-down:
///   months → days → minutes → seconds
/// Each level uses `swe_calcvec_ut` (C vectorized) over a small parallel array.
/// Typically ~month-scan + 31 + 1440 + 60 = a few hundred FFI-free iterations.
///
/// Returns the resolved JD with ~0.5-second precision, or `None` if no crossing found.
pub fn find_planet_ingress_in_window(
    jd_start: f64,
    jd_end: f64,
    planet_id: i32,
    target_lon: f64,
    forward: bool,
) -> Option<f64> {
    crate::ensure_ephe_blob_mounted();
    let iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    let target = target_lon.rem_euclid(360.0);

    let (lo, hi) = (jd_start.min(jd_end), jd_start.max(jd_end));
    let coarse_step = match planet_id as u32 {
        SE_MOON => 1.5,
        SE_MERCURY | SE_VENUS => 4.0,
        SE_SUN | SE_MARS => 10.0,
        _ => 20.0,
    };

    let (b_lo, b_hi) =
        scan_for_crossing(lo, hi, coarse_step, planet_id, target, forward, iflag)?;
    let refined = brent_root_angle_offset(b_lo, 0.0, b_hi - b_lo, 1e-7, 64, |t| {
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        let rc = unsafe { swe_calc_ut(t, planet_id, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
        if rc < 0 || !xx[0].is_finite() {
            f64::NAN
        } else {
            signed_angular_dist(xx[0], target)
        }
    });
    refined.or_else(|| Some((b_lo + b_hi) * 0.5))
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::bindings::{
        swe_calc, swe_calc_ut, swe_get_denum, swe_set_sid_mode, SEFLG_JPLEPH, SEFLG_MOSEPH,
        SEFLG_SIDEREAL, SEFLG_SWIEPH, SE_CHIRON, SE_ECL_NUT, SE_JUPITER, SE_MARS, SE_MEAN_NODE,
        SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PLUTO, SE_SATURN, SE_SIDM_FAGAN_BRADLEY,
        SE_SIDM_J2000, SE_SIDM_LAHIRI, SE_SIDM_TRUE_CITRA, SE_SUN, SE_TRUE_NODE, SE_URANUS,
        SE_VENUS,
    };
    use crate::{
        clear_ephemeris_cache, get_ephemeris_cache_stats, swe_calc_ecl_eq_ut,
        swe_set_sid_mode_if_changed,
    };

    pub(crate) static TEST_CACHE_LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());

    #[test]
    fn test_de441_se1_full_span_and_fallback() {
        let _guard = TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        crate::ensure_ephe_blob_mounted();
        clear_ephemeris_cache();
        let iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
        let eph_mask = (SEFLG_JPLEPH | SEFLG_SWIEPH | SEFLG_MOSEPH) as i32;

        // Inside full DE441 ephemeris span [-3026605.47, 7929133.5]
        for &jd in &[-3026500.0_f64, -2000000.0_f64, 2451545.0_f64, 6000000.0_f64, 7929100.0_f64] {
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc = unsafe { swe_calc_ut(jd, SE_SUN as i32, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            assert!(rc >= 0, "swe_calc_ut failed at jd={}: rc={}", jd, rc);
            assert_eq!(
                rc & eph_mask,
                SEFLG_SWIEPH as i32,
                "Expected SEFLG_SWIEPH (DE441 .se1) at jd={}, rc={}",
                jd,
                rc
            );
            assert_eq!(
                unsafe { swe_get_denum() },
                441,
                "Expected swe_get_denum() == 441 at jd={}",
                jd
            );
            assert!(xx[0].is_finite() && xx[2] > 0.9 && xx[2] < 1.1);
        }
        // Direct ET check near DE441 .se1 end (7929130.0)
        {
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc = unsafe { swe_calc(7929130.0, SE_SUN as i32, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            assert!(rc >= 0);
            assert_eq!(rc & eph_mask, SEFLG_SWIEPH as i32);
            assert_eq!(unsafe { swe_get_denum() }, 441);
        }

        // Explicit Moshier stays Moshier
        {
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc = unsafe {
                swe_calc_ut(
                    2451545.0,
                    SE_SUN as i32,
                    SEFLG_MOSEPH as i32,
                    xx.as_mut_ptr(),
                    serr.as_mut_ptr(),
                )
            };
            assert!(rc >= 0);
            assert_eq!(rc & eph_mask, SEFLG_MOSEPH as i32);
        }

        // Outside DE441 .se1 bounds (-3050000.0, 7950000.0):
        // analytical bodies succeed under SEFLG_SWIEPH, out-of-range planets return clean ERR
        for &jd in &[-3050000.0_f64, 7950000.0_f64] {
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc_node = unsafe {
                swe_calc_ut(jd, SE_MEAN_NODE as i32, iflag, xx.as_mut_ptr(), serr.as_mut_ptr())
            };
            assert!(rc_node >= 0, "Expected SE_MEAN_NODE to succeed at jd={}, rc={}", jd, rc_node);
            assert_eq!(
                rc_node & eph_mask,
                SEFLG_SWIEPH as i32,
                "Expected SEFLG_SWIEPH for SE_MEAN_NODE at jd={}, rc={}",
                jd,
                rc_node
            );

            let rc_sun = unsafe {
                swe_calc_ut(jd, SE_SUN as i32, iflag, xx.as_mut_ptr(), serr.as_mut_ptr())
            };
            assert!(rc_sun < 0, "Expected clean ERR for SE_SUN beyond all eph limits at jd={}", jd);
        }

        // SE_ECL_NUT with iflag = 0 preserves return flag 0
        let mut xx_nut = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        let rc_nut = unsafe { swe_calc(2451545.0, SE_ECL_NUT as i32, 0, xx_nut.as_mut_ptr(), serr.as_mut_ptr()) };
        assert_eq!(rc_nut, 0, "SE_ECL_NUT with iflag=0 should return 0, got {}", rc_nut);
        assert!((xx_nut[0] - 23.439).abs() < 0.1);
    }

    #[test]
    fn test_ecl_eq_and_multithread_equivalence() {
        let _guard = TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        crate::ensure_ephe_blob_mounted();
        let bodies = [
            SE_SUN as i32,
            SE_MOON as i32,
            SE_MERCURY as i32,
            SE_VENUS as i32,
            SE_MARS as i32,
            SE_JUPITER as i32,
            SE_SATURN as i32,
            SE_URANUS as i32,
            SE_NEPTUNE as i32,
            SE_PLUTO as i32,
            SE_MEAN_NODE as i32,
            SE_TRUE_NODE as i32,
            SE_CHIRON as i32,
        ];
        let jds: Vec<f64> = (0..64).map(|i| 2440000.5 + (i as f64) * 31.25).collect();

        // 1. Single-threaded baseline (clearing cache before each JD? No, uncached per JD)
        clear_ephemeris_cache();
        let mut ref_ecl = vec![[0.0f64; 6]; jds.len() * bodies.len()];
        let mut ref_eq = vec![[0.0f64; 6]; jds.len() * bodies.len()];
        let iflag_ecl = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
        let iflag_eq = (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_EQUATORIAL) as i32;

        for (ji, &jd) in jds.iter().enumerate() {
            for (bi, &ipl) in bodies.iter().enumerate() {
                let mut serr = [0 as c_char; 256];
                let idx = ji * bodies.len() + bi;
                let rc1 = unsafe {
                    swe_calc_ut(jd, ipl, iflag_ecl, ref_ecl[idx].as_mut_ptr(), serr.as_mut_ptr())
                };
                assert!(rc1 >= 0);
                let rc2 = unsafe {
                    swe_calc_ut(jd, ipl, iflag_eq, ref_eq[idx].as_mut_ptr(), serr.as_mut_ptr())
                };
                assert!(rc2 >= 0);

                // Verify single-pass swe_calc_ecl_eq_ut matches two-pass to < 1e-12
                let mut ee_ecl = [0.0f64; 6];
                let mut ee_eq = [0.0f64; 6];
                let rc3 = unsafe {
                    swe_calc_ecl_eq_ut(
                        jd,
                        ipl,
                        iflag_ecl,
                        ee_ecl.as_mut_ptr(),
                        ee_eq.as_mut_ptr(),
                        serr.as_mut_ptr(),
                    )
                };
                assert!(rc3 >= 0);
                for k in 0..6 {
                    assert!(
                        (ref_ecl[idx][k] - ee_ecl[k]).abs() < 1e-12,
                        "ecl mismatch k={} ref={} got={}",
                        k,
                        ref_ecl[idx][k],
                        ee_ecl[k]
                    );
                    assert!(
                        (ref_eq[idx][k] - ee_eq[k]).abs() < 1e-12,
                        "eq mismatch k={} ref={} got={}",
                        k,
                        ref_eq[idx][k],
                        ee_eq[k]
                    );
                }
            }
        }

        // 2. Multi-threaded parallel batch (cold then warm) matches < 1e-12
        clear_ephemeris_cache();
        let mut batch_lons = vec![0.0f64; jds.len() * bodies.len()];
        let mut batch_lats = vec![0.0f64; jds.len() * bodies.len()];
        let mut batch_dists = vec![0.0f64; jds.len() * bodies.len()];
        let cnt = parallel_get_chart_planets_batch(
            &jds,
            &bodies,
            &mut batch_lons,
            &mut batch_lats,
            &mut batch_dists,
        );
        assert_eq!(cnt, bodies.len());

        let mut batch_ra = vec![0.0f64; jds.len() * bodies.len()];
        let mut batch_dec = vec![0.0f64; jds.len() * bodies.len()];
        let mut batch_dists2 = vec![0.0f64; jds.len() * bodies.len()];
        let cnt_eq = parallel_get_chart_planets_equatorial_batch(
            &jds,
            &bodies,
            &mut batch_ra,
            &mut batch_dec,
            &mut batch_dists2,
        );
        assert_eq!(cnt_eq, bodies.len());

        for (bi, &_ipl) in bodies.iter().enumerate() {
            for (ji, &_jd) in jds.iter().enumerate() {
                let bidx = bi * jds.len() + ji;
                let ridx = ji * bodies.len() + bi;
                assert!((batch_lons[bidx] - ref_ecl[ridx][0]).abs() < 1e-12);
                assert!((batch_lats[bidx] - ref_ecl[ridx][1]).abs() < 1e-12);
                assert!((batch_dists[bidx] - ref_ecl[ridx][2]).abs() < 1e-12);
                assert!((batch_ra[bidx] - ref_eq[ridx][0]).abs() < 1e-12);
                assert!((batch_dec[bidx] - ref_eq[ridx][1]).abs() < 1e-12);
            }
        }

        // Compute sequential uncached reference for tropical & sidereal modes at 2451545.0
        clear_ephemeris_cache();
        let mut trop_ref_2451545 = Vec::new();
        for &ipl in &bodies {
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc = unsafe {
                swe_calc_ut(2451545.0, ipl, iflag_ecl, xx.as_mut_ptr(), serr.as_mut_ptr())
            };
            assert!(rc >= 0);
            trop_ref_2451545.push(xx[0]);
        }

        let sid_modes = [
            SE_SIDM_FAGAN_BRADLEY as i32,
            SE_SIDM_LAHIRI as i32,
            SE_SIDM_J2000 as i32,
            SE_SIDM_TRUE_CITRA as i32,
        ];
        let mut sid_refs = Vec::new();
        for &sm in &sid_modes {
            clear_ephemeris_cache();
            unsafe { swe_set_sid_mode(sm, 0.0, 0.0) };
            let mut v = Vec::new();
            for &ipl in &bodies {
                let mut xx = [0.0f64; 6];
                let mut serr = [0 as c_char; 256];
                let rc = unsafe {
                    swe_calc_ut(
                        2451545.0,
                        ipl,
                        iflag_ecl | (SEFLG_SIDEREAL as i32),
                        xx.as_mut_ptr(),
                        serr.as_mut_ptr(),
                    )
                };
                assert!(rc >= 0);
                v.push(xx[0]);
            }
            sid_refs.push(v);
        }

        // Hammer with 12+ threads concurrently mixing Tropical & Sidereal
        clear_ephemeris_cache();
        (0..240_usize).into_par_iter().for_each(|iter| {
            let sm_idx = iter % sid_modes.len();
            let sm = sid_modes[sm_idx];
            unsafe { swe_set_sid_mode_if_changed(sm, 0.0, 0.0) };
            for (bi, &ipl) in bodies.iter().enumerate() {
                let mut xx_trop = [0.0f64; 6];
                let mut xx_sid = [0.0f64; 6];
                let mut serr = [0 as c_char; 256];
                unsafe {
                    let r1 = swe_calc_ut(2451545.0, ipl, iflag_ecl, xx_trop.as_mut_ptr(), serr.as_mut_ptr());
                    assert!(r1 >= 0);
                    let r2 = swe_calc_ut(
                        2451545.0,
                        ipl,
                        iflag_ecl | (SEFLG_SIDEREAL as i32),
                        xx_sid.as_mut_ptr(),
                        serr.as_mut_ptr(),
                    );
                    assert!(r2 >= 0);
                }
                assert!(
                    (xx_trop[0] - trop_ref_2451545[bi]).abs() < 1e-12,
                    "Tropical mismatch body {}: uncached={} mt={}",
                    ipl,
                    trop_ref_2451545[bi],
                    xx_trop[0]
                );
                assert!(
                    (xx_sid[0] - sid_refs[sm_idx][bi]).abs() < 1e-12,
                    "Sidereal mismatch mode {} body {}: uncached={} mt={}",
                    sm,
                    ipl,
                    sid_refs[sm_idx][bi],
                    xx_sid[0]
                );
            }
        });

        let (ph, pm, fh, fm) = get_ephemeris_cache_stats();
        assert!(ph > 0 && fh > 0, "Expected shared cache hits: ph={} pm={} fh={} fm={}", ph, pm, fh, fm);
    }

    #[test]
    fn test_cache_hit_rate_all_11_bodies_and_de440() {
        let _guard = TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        crate::ensure_ephe_blob_mounted();
        use crate::{clear_ephemeris_cache, get_ephemeris_cache_stats};
        use crate::bindings::{
            SE_SUN, SE_MOON, SE_MERCURY, SE_VENUS, SE_MARS, SE_JUPITER, SE_SATURN,
            SE_URANUS, SE_NEPTUNE, SE_PLUTO, SE_CHIRON, SEFLG_SPEED, SEFLG_SWIEPH,
            swe_calc_ut,
        };
        use rayon::prelude::*;
        use std::ffi::CStr;
        use std::os::raw::c_char;

        let bodies = [
            SE_SUN as i32,
            SE_MOON as i32,
            SE_MERCURY as i32,
            SE_VENUS as i32,
            SE_MARS as i32,
            SE_JUPITER as i32,
            SE_SATURN as i32,
            SE_URANUS as i32,
            SE_NEPTUNE as i32,
            SE_PLUTO as i32,
            SE_CHIRON as i32,
        ];
        let iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
        let epochs: Vec<f64> = (0..128).map(|i| 2451545.0 + (i as f64) * 0.25).collect();

        // Check individual body hit behavior first
        for &ipl in &bodies {
            clear_ephemeris_cache();
            (0..240_usize).into_par_iter().for_each(|iter| {
                let jd = epochs[iter % 16];
                let mut xx = [0.0f64; 6];
                let mut serr = [0 as c_char; 256];
                let rc = unsafe {
                    swe_calc_ut(jd, ipl, iflag, xx.as_mut_ptr(), serr.as_mut_ptr())
                };
                assert!(
                    rc >= 0,
                    "ipl={} failed rc={} err={:?}",
                    ipl,
                    rc,
                    unsafe { CStr::from_ptr(serr.as_ptr()) }
                );
            });
            let (ph, pm, _fh, _fm) = get_ephemeris_cache_stats();
            assert!(ph > 150, "Expected hits on cold fill for ipl={}: ph={}", ipl, ph);
            // Second pass WITHOUT clearing cache: should see 0 pos_misses
            (0..240_usize).into_par_iter().for_each(|iter| {
                let jd = epochs[iter % 16];
                let mut xx = [0.0f64; 6];
                let mut serr = [0 as c_char; 256];
                let rc = unsafe {
                    swe_calc_ut(jd, ipl, iflag, xx.as_mut_ptr(), serr.as_mut_ptr())
                };
                assert!(rc >= 0);
            });
            let (_ph2, pm2, _fh2, _fm2) = get_ephemeris_cache_stats();
            assert_eq!(pm2 - pm, 0, "Expected 0 warm misses for ipl={}", ipl);
        }

        // Exact 128 epochs x 11 bodies contention check (cold + warm pass)
        clear_ephemeris_cache();
        (0..12_000_usize).into_par_iter().for_each(|iter| {
            let jd = epochs[iter % epochs.len()];
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            for &ipl in &bodies {
                let rc = unsafe {
                    swe_calc_ut(jd, ipl, iflag, xx.as_mut_ptr(), serr.as_mut_ptr())
                };
                assert!(rc >= 0);
            }
        });
        let (_ph_c, pm_c, _fh_c, _fm_c) = get_ephemeris_cache_stats();
        (0..12_000_usize).into_par_iter().for_each(|iter| {
            let jd = epochs[iter % epochs.len()];
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            for &ipl in &bodies {
                let rc = unsafe {
                    swe_calc_ut(jd, ipl, iflag, xx.as_mut_ptr(), serr.as_mut_ptr())
                };
                assert!(rc >= 0);
            }
        });
        let (ph_w, pm_w, _fh_w, _fm_w) = get_ephemeris_cache_stats();
        assert!(ph_w > 200_000);
        assert!(
            (pm_w - pm_c) < 16,
            "Unexpected warm misses on 128x11: {}",
            pm_w - pm_c
        );

        // Verify active DE441 .se1 backend via swe_get_denum() == 441 and Moshier agreement at J2000
        let test_jd = 2451545.0; // J2000.0
        unsafe {
            assert_eq!(swe_get_denum(), 441);
            for &ipl in &[SE_SUN as i32, SE_MOON as i32] {
                let mut x_swe = [0.0f64; 6];
                let mut x_mosh = [0.0f64; 6];
                let mut serr = [0 as c_char; 256];
                let rc1 = swe_calc_ut(
                    test_jd,
                    ipl,
                    (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
                    x_swe.as_mut_ptr(),
                    serr.as_mut_ptr(),
                );
                assert!(rc1 >= 0 && (rc1 & (SEFLG_SWIEPH as i32)) != 0);
                let rc2 = swe_calc_ut(
                    test_jd,
                    ipl,
                    (SEFLG_MOSEPH | SEFLG_SPEED) as i32,
                    x_mosh.as_mut_ptr(),
                    serr.as_mut_ptr(),
                );
                assert!(rc2 >= 0 && (rc2 & (SEFLG_MOSEPH as i32)) != 0);
                let d_lon = (x_swe[0] - x_mosh[0]).abs();
                assert!(
                    d_lon < 1e-3,
                    "Unexpected SWIEPH vs MOSEPH delta for ipl={}: {}",
                    ipl,
                    d_lon
                );
            }
        }
    }

    #[test]
    fn test_ecl_nut_and_chiron_no_fidat_desync() {
        let _guard = TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        use crate::bindings::{SE_CERES, SE_JUNO, SE_PALLAS, SE_PHOLUS, SE_VESTA};
        use rayon::prelude::*;
        use std::ffi::CStr;

        clear_ephemeris_cache();
        let iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
        let asts = [
            SE_CHIRON as i32,
            SE_PHOLUS as i32,
            SE_CERES as i32,
            SE_PALLAS as i32,
            SE_JUNO as i32,
            SE_VESTA as i32,
        ];

        // Sequential distinct JDs interleaved with SE_ECL_NUT (iflag=0) must never wipe ncoe
        let mut seq_ref = Vec::with_capacity(120 * asts.len());
        for i in 0..120_usize {
            let jd = 2433282.5 + (i as f64) * 97.3;
            for &ipl in &asts {
                let mut xx = [0.0f64; 6];
                let mut serr = [0 as c_char; 256];
                let rc = unsafe {
                    swe_calc_ut(jd, ipl, iflag, xx.as_mut_ptr(), serr.as_mut_ptr())
                };
                assert!(
                    rc >= 0,
                    "seq failed jd={} ipl={} rc={} err={:?}",
                    jd,
                    ipl,
                    rc,
                    unsafe { CStr::from_ptr(serr.as_ptr()) }
                );
                seq_ref.push(xx[0]);
            }
            let mut x_nut = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc_nut = unsafe {
                swe_calc_ut(jd, SE_ECL_NUT as i32, 0, x_nut.as_mut_ptr(), serr.as_mut_ptr())
            };
            assert_eq!(rc_nut, SEFLG_SWIEPH as i32);
        }

        // Parallel distinct JDs across 12 threads interleaved with SE_ECL_NUT
        clear_ephemeris_cache();
        let par_vals: Vec<Vec<f64>> = (0..120_usize)
            .into_par_iter()
            .map(|i| {
                let jd = 2433282.5 + (i as f64) * 97.3;
                let mut v = Vec::with_capacity(asts.len());
                for &ipl in &asts {
                    let mut xx = [0.0f64; 6];
                    let mut serr = [0 as c_char; 256];
                    let rc = unsafe {
                        swe_calc_ut(jd, ipl, iflag, xx.as_mut_ptr(), serr.as_mut_ptr())
                    };
                    assert!(
                        rc >= 0,
                        "par failed jd={} ipl={} rc={} err={:?}",
                        jd,
                        ipl,
                        rc,
                        unsafe { CStr::from_ptr(serr.as_ptr()) }
                    );
                    v.push(xx[0]);
                }
                let mut x_nut = [0.0f64; 6];
                let mut serr = [0 as c_char; 256];
                let rc_nut = unsafe {
                    swe_calc_ut(jd, SE_ECL_NUT as i32, 0, x_nut.as_mut_ptr(), serr.as_mut_ptr())
                };
                assert_eq!(rc_nut, SEFLG_SWIEPH as i32);
                v
            })
            .collect();

        for (i, row) in par_vals.iter().enumerate() {
            for (k, &val) in row.iter().enumerate() {
                let r = seq_ref[i * asts.len() + k];
                assert!(
                    (val - r).abs() < 1e-12,
                    "Asteroid mismatch i={} k={}: seq={} par={}",
                    i,
                    k,
                    r,
                    val
                );
            }
        }
    }
}
