//! Heliocentric light-time gate against NASA/JPL Horizons.
//!
//! Horizons VECTORS with `CENTER=500@10` (Sun body center) and
//! `VEC_CORR=LT` returns the light-time corrected heliocentric ICRF/J2000
//! equatorial state of the target.  Swiss Ephemeris `SEFLG_HELCTR` without
//! `SEFLG_TRUEPOS` implements the same reduction (target at emission time,
//! Sun at observation time), so the comparison isolates the light-time
//! machinery rather than the geocentric frame stack.
//!
//! Recorded from the Horizons API on 2026-11-28 for 2016-01-01 TDB.  This is
//! an independent oracle: the legacy parity suites cannot catch a light-time
//! mistake that both engines share.
//!
//! Skipped (not failed) when no ephemeris blob is mounted, matching the
//! source-only checkout policy.

use std::ffi::CStr;
use std::os::raw::c_char;
use std::sync::Mutex;

use laminar_one::bindings::{
    swe_calc, SEFLG_EQUATORIAL, SEFLG_HELCTR, SEFLG_ICRS, SEFLG_J2000, SEFLG_SPEED, SEFLG_SWIEPH,
    SEFLG_XYZ,
};

static TEST_SERIAL_LOCK: Mutex<()> = Mutex::new(());

const JD_2016_01_01_TDB: f64 = 2_457_388.5;

/// `(ipl, Horizons X, Y, Z)` in AU, ICRF/J2000 equatorial, light-time corrected.
const HORIZONS_LT: &[(i32, f64, f64, f64)] = &[
    (
        2, // Mercury
        2.804546983214508E-01,
        1.557029756148369E-01,
        5.410032698497804E-02,
    ),
    (
        4, // Mars
        -1.648393184194694E+00,
        1.385902555187175E-01,
        1.080665702198021E-01,
    ),
];

fn angle_arcsec(a: &[f64; 3], b: &[f64; 3]) -> f64 {
    let na = (a[0] * a[0] + a[1] * a[1] + a[2] * a[2]).sqrt();
    let nb = (b[0] * b[0] + b[1] * b[1] + b[2] * b[2]).sqrt();
    let cos = ((a[0] * b[0] + a[1] * b[1] + a[2] * b[2]) / (na * nb)).clamp(-1.0, 1.0);
    cos.acos().to_degrees() * 3600.0
}

#[test]
fn heliocentric_light_time_matches_horizons() {
    let _guard = TEST_SERIAL_LOCK.lock().unwrap();
    laminar_one::ensure_ephe_blob_mounted();
    let info = laminar_one::get_ephemeris_blob_info();
    if !info.loaded {
        eprintln!("SKIP: no ephemeris blob mounted");
        return;
    }

    let flags = (SEFLG_SWIEPH
        | SEFLG_HELCTR
        | SEFLG_J2000
        | SEFLG_ICRS
        | SEFLG_EQUATORIAL
        | SEFLG_XYZ
        | SEFLG_SPEED) as i32;

    for &(ipl, hx, hy, hz) in HORIZONS_LT {
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        let rc = unsafe {
            swe_calc(
                JD_2016_01_01_TDB,
                ipl,
                flags,
                xx.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };
        if rc < 0 {
            let msg = unsafe { CStr::from_ptr(serr.as_ptr()) }
                .to_string_lossy()
                .into_owned();
            panic!("swe_calc failed for body {ipl}: {msg}");
        }
        let ours = [xx[0], xx[1], xx[2]];
        let truth = [hx, hy, hz];
        let dr = ((ours[0] - truth[0]).powi(2)
            + (ours[1] - truth[1]).powi(2)
            + (ours[2] - truth[2]).powi(2))
        .sqrt();
        let da = angle_arcsec(&ours, &truth);
        assert!(
            da < 0.1,
            "body {ipl}: light-time-corrected heliocentric direction is {da:.4}\" from Horizons"
        );
        assert!(
            dr < 1e-5,
            "body {ipl}: heliocentric light-time vector differs by {dr:.3e} AU from Horizons"
        );
    }
}
