//! FFI defence: a panicking path inside `swe_calc` aborts the host process
//! ("panic in a function that cannot unwind"), which is unrecoverable for the
//! Flutter/CLI callers. The osculating lunar points used to unwrap the Moon
//! kernel without a fallback, so deep-time calls without a loaded numerical
//! Moon aborted. They must always return a clean error instead.

use std::ffi::CStr;
use std::os::raw::c_char;
use std::sync::Mutex;

use laminar_one::bindings::{
    SE_CHIRON, SE_INTP_APOG, SE_INTP_PERG, SE_NODBIT_OSCU, SE_OSCU_APOG, SE_SUN, SE_TRUE_NODE,
    SEFLG_HELCTR, SEFLG_SPEED, SEFLG_SWIEPH, swe_calc, swe_calc_ut, swe_nod_aps_ut,
};

static TEST_SERIAL_LOCK: Mutex<()> = Mutex::new(());

#[test]
fn deep_time_lunar_points_never_abort_the_process() {
    let _guard = TEST_SERIAL_LOCK
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());

    let flags = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    // -105190.75 is ~5000 BCE (outside the analytic MOSEPH ±3000 yr window);
    // 8_000_000 is past the DE441 end, so a blob cannot rescue it either.
    for jd in [-105_190.75_f64, 8_000_000.0_f64] {
        for body in [SE_TRUE_NODE, SE_OSCU_APOG, SE_INTP_APOG, SE_INTP_PERG] {
            let mut xx = [f64::NAN; 6];
            let mut serr = [0 as c_char; 256];
            let rc =
                unsafe { swe_calc(jd, body as i32, flags, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            if rc >= 0 {
                assert!(
                    xx.iter().all(|v| v.is_finite()),
                    "body {body} jd {jd}: rc {rc} but non-finite output {xx:?}"
                );
            } else {
                let msg = unsafe { CStr::from_ptr(serr.as_ptr()) }
                    .to_string_lossy()
                    .into_owned();
                assert!(
                    !msg.trim().is_empty(),
                    "body {body} jd {jd}: rc {rc} without an error message"
                );
            }
        }
    }
}

#[test]
fn null_output_buffer_returns_a_clean_error() {
    let _guard = TEST_SERIAL_LOCK
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());

    let mut serr = [0 as c_char; 256];
    let rc = unsafe {
        swe_calc(
            2451545.0,
            SE_SUN as i32,
            (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
            std::ptr::null_mut(),
            serr.as_mut_ptr(),
        )
    };
    assert_eq!(rc, -1, "null xx must be rejected, not dereferenced");
    let msg = unsafe { CStr::from_ptr(serr.as_ptr()) }
        .to_string_lossy()
        .into_owned();
    assert!(msg.contains("Null output buffer"), "got: {msg}");
}

#[test]
fn centaur_apsides_never_abort_the_process() {
    let _guard = TEST_SERIAL_LOCK
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());

    // Chiron (id 15) is evaluated with osculating elements, and its mass term
    // is the Sun's. The planetary-element table only covers Sun..Earth; an
    // unconditional index used to panic (and abort) for id 15.
    laminar_one::ensure_ephe_blob_mounted();
    let info = laminar_one::get_ephemeris_blob_info();
    if !info.loaded {
        eprintln!("ACCEPTED: centaur apsides skipped — no ephemeris blob mounted");
        return;
    }

    let flags = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    let mut xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let rc = unsafe {
        swe_calc_ut(
            2461213.0,
            SE_CHIRON as i32,
            flags,
            xx.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    if rc < 0 {
        eprintln!("ACCEPTED: centaur apsides skipped — geocentric Chiron unavailable");
        return;
    }

    let mut xnasc = [0.0f64; 6];
    let mut xndsc = [0.0f64; 6];
    let mut xperi = [0.0f64; 6];
    let mut xaphe = [0.0f64; 6];
    let rc_aps = unsafe {
        swe_nod_aps_ut(
            2461213.0,
            SE_CHIRON as i32,
            (SEFLG_SWIEPH | SEFLG_HELCTR) as i32,
            SE_NODBIT_OSCU as i32,
            xnasc.as_mut_ptr(),
            xndsc.as_mut_ptr(),
            xperi.as_mut_ptr(),
            xaphe.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    assert!(rc_aps >= 0, "swe_nod_aps_ut(Chiron) returned {rc_aps}");
    assert!(
        xnasc.iter().all(|v| v.is_finite())
            && xperi.iter().all(|v| v.is_finite())
            && xaphe.iter().all(|v| v.is_finite()),
        "non-finite centaur apsides: {xnasc:?} {xperi:?} {xaphe:?}"
    );
}

#[test]
fn ecl_nut_flag_contract_matches_reference_entry_points() {
    let _guard = TEST_SERIAL_LOCK
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());

    // SE_ECL_NUT does not touch an ephemeris, but the reference ABI reports
    // the flags differently per entry point: swe_calc echoes the caller's
    // flags (0 stays 0), swe_calc_ut returns the effective flags (SWIEPH).
    let mut xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let rc_tt = unsafe { swe_calc(2451545.0, -1, 0, xx.as_mut_ptr(), serr.as_mut_ptr()) };
    assert_eq!(rc_tt, 0, "swe_calc(SE_ECL_NUT, iflag=0) must echo 0");
    assert!((xx[0] - 23.439).abs() < 0.1, "true obliquity {}", xx[0]);

    let rc_ut = unsafe { swe_calc_ut(2451545.0, -1, 0, xx.as_mut_ptr(), serr.as_mut_ptr()) };
    assert_eq!(
        rc_ut, SEFLG_SWIEPH as i32,
        "swe_calc_ut(SE_ECL_NUT, iflag=0) must report the effective SWIEPH flag"
    );
}
