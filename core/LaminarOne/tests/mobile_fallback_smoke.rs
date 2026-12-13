use std::os::raw::c_char;

use laminar_one::bindings::{
    SE_MERCURY, SE_MOON, SE_SUN, SEFLG_JPLEPH, SEFLG_MOSEPH, SEFLG_SPEED, SEFLG_SWIEPH,
    swe_calc_ut,
};

#[test]
fn cz01_mobile_out_of_span_moseph_fallback_and_jpleph_strict_guard() {
    laminar_one::ensure_ephe_blob_mounted();
    let info = laminar_one::get_ephemeris_blob_info();
    assert!(info.loaded, "Expected ephemeris blob to mount");

    let mut xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];

    // J2000 (2000 CE): always covered by both mobile (1550..2650) and full (-13000..+17000) profiles.
    let rc_2000_sun = unsafe {
        swe_calc_ut(
            2451545.0,
            SE_SUN as i32,
            (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
            xx.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    assert!(
        rc_2000_sun >= 0 && (rc_2000_sun & (SEFLG_SWIEPH as i32)) != 0,
        "Year 2000 Sun should evaluate from CZ-01/DE-01, rc={rc_2000_sun}"
    );
    let rc_2000_moon = unsafe {
        swe_calc_ut(
            2451545.0,
            SE_MOON as i32,
            (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
            xx.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    assert!(
        rc_2000_moon >= 0 && (rc_2000_moon & (SEFLG_SWIEPH as i32)) != 0,
        "Year 2000 Moon should evaluate from CZ-01/DE-01, rc={rc_2000_moon}"
    );

    // Year 1000 CE (~JD 2086307.5): outside mobile (1550..2650), inside full (-13000..+17000).
    let jd_1000ce = 2086307.5;
    if info.allow_moseph_fallback {
        for ipl in [SE_SUN as i32, SE_MOON as i32, SE_MERCURY as i32] {
            let rc_fallback = unsafe {
                swe_calc_ut(
                    jd_1000ce,
                    ipl,
                    (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
                    xx.as_mut_ptr(),
                    serr.as_mut_ptr(),
                )
            };
            assert!(
                rc_fallback >= 0 && (rc_fallback & (SEFLG_MOSEPH as i32)) != 0,
                "Expected automatic SEFLG_MOSEPH fallback at 1000 CE for body {ipl}, rc={rc_fallback}"
            );

            // Strict SEFLG_JPLEPH must never silently fall back to Moshier.
            let rc_jpl_strict = unsafe {
                swe_calc_ut(
                    jd_1000ce,
                    ipl,
                    (SEFLG_JPLEPH | SEFLG_SPEED) as i32,
                    xx.as_mut_ptr(),
                    serr.as_mut_ptr(),
                )
            };
            assert!(
                rc_jpl_strict < 0,
                "Expected error (< 0) when SEFLG_JPLEPH requested outside mobile span for body {ipl}, rc={rc_jpl_strict}"
            );
        }
    } else {
        let rc_1000ce = unsafe {
            swe_calc_ut(
                jd_1000ce,
                SE_SUN as i32,
                (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
                xx.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };
        assert!(
            rc_1000ce >= 0 && (rc_1000ce & (SEFLG_SWIEPH as i32)) != 0,
            "Full profile must evaluate 1000 CE with SEFLG_SWIEPH, rc={rc_1000ce}"
        );
    }
}
