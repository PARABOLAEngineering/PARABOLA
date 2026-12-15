use laminar_one::sidereal::{
    Ayanamsha, JulianDate, PreparedSiderealTransform, ProjectionMethod, ReferenceFrame,
    SiderealConfig, SiderealPreset, SphericalState,
};
use laminar_one::{
    ast300_count, ast300_entry_meta, ast300_eval_helio, ast300_get_name, swe_calc,
    swe_calc_ecl_eq_ut, swe_calc_ut, swe_deltat_ex, swe_get_planet_name, swe_julday,
    swe_set_ephe_path, swe_set_sid_mode, swe_set_topo, SEFLG_EQUATORIAL, SEFLG_HELCTR,
    SEFLG_ICRS, SEFLG_J2000, SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH, SEFLG_TOPOCTR,
    SEFLG_TRUEPOS, SEFLG_XYZ, SE_AST_OFFSET, SE_CERES, SE_GREG_CAL, SE_SIDM_LAHIRI,
};
use std::ffi::{CStr, CString};
use std::os::raw::c_char;

fn ensure_init() {
    laminar_one::ensure_ephe_blob_mounted();
    let p = CString::new("").unwrap();
    unsafe { swe_set_ephe_path(p.as_ptr() as *mut c_char) };
}

fn cstr(buf: &[c_char]) -> String {
    unsafe { CStr::from_ptr(buf.as_ptr()) }
        .to_string_lossy()
        .into_owned()
}

#[test]
fn ast300_catalog_integrity_and_ceres_pallas_juno_vesta_cross_validation() {
    ensure_init();
    assert_eq!(ast300_count(), 300, "expected all 300 NAIF asteroids packed");
    assert_eq!(ast300_get_name(1).as_deref(), Some("Ceres"));
    assert_eq!(ast300_get_name(16).as_deref(), Some("Psyche"));
    assert_eq!(ast300_get_name(433).as_deref(), Some("Eros"));
    assert_eq!(ast300_get_name(1036).as_deref(), Some("Ganymed"));
    assert_eq!(ast300_get_name(1467).as_deref(), Some("Mashona"));

    let epochs_ymd = [
        (1850, 1, 1, 0.0),
        (1950, 1, 1, 0.0),
        (2000, 1, 1, 12.0),
        (2026, 6, 15, 0.0),
        (2150, 1, 1, 0.0),
    ];

    let iflag_helio_icrs = (SEFLG_SWIEPH
        | SEFLG_HELCTR
        | SEFLG_TRUEPOS
        | SEFLG_J2000
        | SEFLG_ICRS
        | SEFLG_EQUATORIAL
        | SEFLG_XYZ
        | SEFLG_SPEED) as i32;

    for (yr, mo, day, hr) in epochs_ymd {
        let jd_ut = unsafe { swe_julday(yr, mo, day, hr, SE_GREG_CAL as i32) };
        let mut serr = [0 as c_char; 256];
        let dt = unsafe { swe_deltat_ex(jd_ut, SEFLG_SWIEPH as i32, serr.as_mut_ptr()) };
        let jd_tt = jd_ut + dt;

        for mpc in 1..=4i32 {
            let body_id = SE_CERES as i32 + (mpc - 1);
            let mut xx_swe = [0.0f64; 6];
            let mut serr2 = [0 as c_char; 256];
            let rc = unsafe {
                swe_calc(
                    jd_tt,
                    body_id,
                    iflag_helio_icrs,
                    xx_swe.as_mut_ptr(),
                    serr2.as_mut_ptr(),
                )
            };
            assert!(
                rc >= 0,
                "swe_calc failed for MPC {mpc} at {yr}-{mo}-{day}: {}",
                cstr(&serr2)
            );
            let xx_ast = ast300_eval_helio(jd_tt, mpc, true).expect("ast300_eval_helio");
            let dx = xx_ast[0] - xx_swe[0];
            let dy = xx_ast[1] - xx_swe[1];
            let dz = xx_ast[2] - xx_swe[2];
            let r = (xx_swe[0] * xx_swe[0] + xx_swe[1] * xx_swe[1] + xx_swe[2] * xx_swe[2]).sqrt();
            let ang_arcsec = ((dx * dx + dy * dy + dz * dz).sqrt() / r) * 206_264.806;

            let dvx = xx_ast[3] - xx_swe[3];
            let dvy = xx_ast[4] - xx_swe[4];
            let dvz = xx_ast[5] - xx_swe[5];
            let vel_arcsec_day =
                ((dvx * dvx + dvy * dvy + dvz * dvz).sqrt() / r) * 206_264.806;
            eprintln!(
                "  MPC {mpc} @ {yr}-{mo:02}-{day:02}: ang={ang_arcsec:.5}\" vel={vel_arcsec_day:.5}\"/d ast=[{:.10},{:.10},{:.10}] swe=[{:.10},{:.10},{:.10}]",
                xx_ast[0], xx_ast[1], xx_ast[2], xx_swe[0], xx_swe[1], xx_swe[2]
            );

            // Compare NASA 2010 CODES/DE405 fit vs legacy engine DE441:
            // Compare closely; Pallas (i=34.8 deg) had post-2010 Dawn/radar orbit refinements up to ~0.7".
            let limit_pos = if (2000..=2030).contains(&yr) {
                0.75
            } else {
                2.0
            };
            assert!(
                ang_arcsec < limit_pos,
                "MPC {mpc} at {yr}-{mo}-{day}: helio angular diff {ang_arcsec:.4}\" >= {limit_pos}\""
            );
            assert!(
                vel_arcsec_day < 0.02,
                "MPC {mpc} at {yr}-{mo}-{day}: helio vel diff {vel_arcsec_day:.5}\"/d >= 0.02\"/d"
            );
        }
    }
}

#[test]
fn ast300_swe_calc_ut_all_modes_retrograde_names_and_bounds() {
    ensure_init();
    let jd_2026 = unsafe { swe_julday(2026, 6, 15, 0.0, SE_GREG_CAL as i32) };

    // Spot-check planet names directly through swe_get_planet_name for asteroids >= 5
    for (mpc, expected_name) in [
        (5, "Astraea"),
        (10, "Hygiea"),
        (16, "Psyche"),
        (80, "Sappho"),
        (433, "Eros"),
        (1036, "Ganymed"),
        (1467, "Mashona"),
    ] {
        let mut nbuf = [0 as c_char; 80];
        unsafe { swe_get_planet_name(SE_AST_OFFSET as i32 + mpc, nbuf.as_mut_ptr()) };
        assert_eq!(cstr(&nbuf), expected_name);
    }

    // Evaluate ALL 300 entries through full swe_calc_ut (light-time, deflection, aberration, precession, nutation)
    let mut cfg_fixed = SiderealConfig::from_preset(
        SiderealPreset::LegacyDefault,
        Ayanamsha::TrueChitrapaksha,
    );
    cfg_fixed.frame = ReferenceFrame::J2000;
    cfg_fixed.projection = ProjectionMethod::ReferenceEpochProjection;
    let prep_fixed = PreparedSiderealTransform::prepare(JulianDate::from_f64(jd_2026), &cfg_fixed)
        .expect("PreparedSiderealTransform");

    let mut count_checked = 0u32;
    for idx in 0..ast300_count() {
        let meta = ast300_entry_meta(idx).expect("entry meta");
        let ipl = if meta.mpc_number <= 4 {
            SE_CERES as i32 + (meta.mpc_number as i32 - 1)
        } else {
            SE_AST_OFFSET as i32 + meta.mpc_number as i32
        };

        let mut xx_ecl = [0.0f64; 6];
        let mut xx_eq = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        let rc = unsafe {
            swe_calc_ecl_eq_ut(
                jd_2026,
                ipl,
                (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
                xx_ecl.as_mut_ptr(),
                xx_eq.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };
        assert!(
            rc >= 0,
            "swe_calc_ecl_eq_ut failed for #{} {}: {}",
            meta.mpc_number,
            meta.name,
            cstr(&serr)
        );
        assert!(xx_ecl.iter().all(|v| v.is_finite()));
        assert!(xx_eq.iter().all(|v| v.is_finite()));
        assert!((0.0..360.0).contains(&xx_ecl[0]));
        assert!(xx_ecl[2] > 0.1 && xx_ecl[2] < 10.0, "dist out of range: {}", xx_ecl[2]);

        // Ensure 3D sidereal transform composes cleanly on every asteroid
        let st = SphericalState::from_degrees(
            xx_ecl[0], xx_ecl[1], xx_ecl[2], xx_ecl[3], xx_ecl[4], xx_ecl[5],
        )
        .unwrap();
        let sid_fixed = prep_fixed.apply_state(st).unwrap();
        assert!(sid_fixed.position.longitude.is_finite());

        count_checked += 1;
    }
    assert_eq!(count_checked, 300);

    // Check legacy SEFLG_SIDEREAL, SEFLG_TOPOCTR, SEFLG_HELCTR on 433 Eros & 16 Psyche
    unsafe {
        swe_set_sid_mode(SE_SIDM_LAHIRI as i32, 0.0, 0.0);
        swe_set_topo(-74.0, 40.7, 10.0);
    }
    for mpc in [16i32, 433] {
        let ipl = SE_AST_OFFSET as i32 + mpc;
        for extra_flag in [0u32, SEFLG_SIDEREAL, SEFLG_TOPOCTR, SEFLG_HELCTR] {
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc = unsafe {
                swe_calc_ut(
                    jd_2026,
                    ipl,
                    (SEFLG_SWIEPH | SEFLG_SPEED | extra_flag) as i32,
                    xx.as_mut_ptr(),
                    serr.as_mut_ptr(),
                )
            };
            assert!(rc >= 0, "mode {extra_flag} failed for #{mpc}: {}", cstr(&serr));
            assert!(xx[0].is_finite() && xx[3].is_finite());
        }
    }

    // Eros synodic period is ~845 days (~2.31 yr); scan 900 days to observe both direct & retrograde.
    let mut saw_direct = false;
    let mut saw_retro = false;
    for day_off in 0..900 {
        let jd = jd_2026 + day_off as f64;
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        let rc = unsafe {
            swe_calc_ut(
                jd,
                SE_AST_OFFSET as i32 + 433,
                (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
                xx.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };
        assert!(rc >= 0);
        if xx[3] > 0.05 {
            saw_direct = true;
        }
        if xx[3] < -0.05 {
            saw_retro = true;
        }
    }
    assert!(saw_direct && saw_retro, "433 Eros should exhibit both direct and retrograde motion");

    // Check out-of-coverage epochs return clean error (no silent 0° Aries hallucination!)
    for (yr, mo, dy) in [(1790, 1, 1), (2205, 1, 1)] {
        let jd_oob = unsafe { swe_julday(yr, mo, dy, 12.0, SE_GREG_CAL as i32) };
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        let rc = unsafe {
            swe_calc_ut(
                jd_oob,
                SE_AST_OFFSET as i32 + 433,
                (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
                xx.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };
        if laminar_one::mpcorb::catalog().is_some() {
            // Outside the NAIF AST300 span the core falls back to the full
            // MPCORB analytical orbit catalog rather than failing or returning
            // a zeroed Aries placeholder.
            assert!(rc >= 0, "MPCORB fallback failed at {yr}: {}", cstr(&serr));
            let r_au = (xx[0] * xx[0] + xx[1] * xx[1] + xx[2] * xx[2]).sqrt();
            assert!(
                xx[0].is_finite() && xx[1].is_finite() && xx[2].is_finite() && r_au > 0.05,
                "MPCORB fallback at {yr} produced an invalid position: {xx:?}"
            );
            assert!(xx[3].is_finite() && xx[4].is_finite() && xx[5].is_finite());
        } else {
            assert!(rc < 0, "expected clean error outside NAIF 1799..2199 range at {yr}");
            let msg = cstr(&serr);
            assert!(!msg.is_empty(), "expected descriptive bounds error message at {yr}");
        }
    }
}

/// Swiss 2.10.04 fixed a segment-index bug at the upper time limit of an
/// asteroid file: at `tjd == tfend` the index ran one segment past the end
/// and evaluated garbage coefficients (10 Hygiea produced r = 38 AU instead
/// of 3.5 AU).  Our packed archive clamps the segment index, and this test
/// pins the behaviour at the exact upper limit plus its independence from
/// call history.
#[test]
fn asteroid_upper_time_limit_is_sane_and_history_independent() {
    ensure_init();
    if ast300_count() == 0 {
        eprintln!("SKIP: ast300 catalog not mounted");
        return;
    }
    let meta = ast300_entry_meta(0).expect("asteroid 0 metadata");
    let t_end_tt = meta.t_end_jd;
    let just_inside_tt = t_end_tt - 1e-4;

    // Prime the evaluator with a distant epoch so any stale-segment bug would
    // surface here.
    let _ = ast300_eval_helio(meta.t_start_jd + 1.0, meta.mpc_number as i32, false);

    let at_limit = ast300_eval_helio(t_end_tt, meta.mpc_number as i32, true)
        .expect("evaluation exactly at the asteroidal upper limit");
    let inside = ast300_eval_helio(just_inside_tt, meta.mpc_number as i32, true)
        .expect("evaluation just inside the upper limit");

    let r_limit = (at_limit[0].powi(2) + at_limit[1].powi(2) + at_limit[2].powi(2)).sqrt();
    assert!(
        r_limit.is_finite() && r_limit > 0.3 && r_limit < 80.0,
        "heliocentric radius at the upper limit must be physically sane, got {r_limit} AU"
    );
    let dr = ((at_limit[0] - inside[0]).powi(2)
        + (at_limit[1] - inside[1]).powi(2)
        + (at_limit[2] - inside[2]).powi(2))
    .sqrt();
    assert!(
        dr < 1e-3,
        "upper-limit segment discontinuity: {dr} AU between t_end and t_end-1e-4 d"
    );

    // Repeat after a fresh far-away call; the result must not depend on history.
    let _ = ast300_eval_helio(meta.t_start_jd, meta.mpc_number as i32, false);
    let repeated = ast300_eval_helio(t_end_tt, meta.mpc_number as i32, true)
        .expect("repeat evaluation at the upper limit");
    for i in 0..6 {
        assert!(
            (repeated[i] - at_limit[i]).abs() < 1e-12,
            "call history changed component {i}: {} vs {}",
            repeated[i],
            at_limit[i]
        );
    }
}
