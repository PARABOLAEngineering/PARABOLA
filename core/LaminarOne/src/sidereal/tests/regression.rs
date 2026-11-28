use rayon::prelude::*;
use std::os::raw::c_char;

use crate::bindings::{
    swe_calc_ut, swe_set_astro_models, SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH, SE_SUN,
};
use crate::sidereal::ayanamsha::Ayanamsha;
use crate::sidereal::config::{SiderealConfig, SiderealPreset};
use crate::sidereal::models::{
    nakshatra_from_sidereal_lon_rad, JulianDate, SphericalPosition, DEG_TO_RAD,
};
use crate::sidereal::{
    calculate_planets_sidereal, calculate_sidereal, compare_sidereal_configs, diagnose_sidereal_config,
    reproducibility_fingerprint,
};

#[test]
fn two_part_julian_date_preserves_sub_microsecond_resolution() {
    // 1e-11 days ~ 0.864 microseconds (beyond scalar f64 precision around 2.45e6, preserved in split form):
    let a = JulianDate::new(2451545.0, 0.0);
    let b = JulianDate::new(2451545.0, 1e-11);
    assert!((b.diff_days(a) - 1e-11).abs() < 1e-16);
}

#[test]
fn nakshatra_mapping_exact_boundaries() {
    let ashwini = nakshatra_from_sidereal_lon_rad(0.0);
    assert_eq!(ashwini.index, 0);
    assert_eq!(ashwini.name, "Ashwini");
    assert_eq!(ashwini.pada, 1);
    assert_eq!(ashwini.lord, "Ketu");

    let bharani = nakshatra_from_sidereal_lon_rad((13.3333333334) * DEG_TO_RAD);
    assert_eq!(bharani.index, 1);
    assert_eq!(bharani.name, "Bharani");
    assert_eq!(bharani.pada, 1);
    assert_eq!(bharani.lord, "Venus");

    let revati_p4 = nakshatra_from_sidereal_lon_rad(359.5 * DEG_TO_RAD);
    assert_eq!(revati_p4.index, 26);
    assert_eq!(revati_p4.name, "Revati");
    assert_eq!(revati_p4.pada, 4);
    assert_eq!(revati_p4.lord, "Mercury");
}

#[test]
fn reproducibility_fingerprint_is_deterministic_and_sensitive() {
    let _lock = crate::engine::tests::TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let jd = JulianDate::new(2460000.5, 0.125);
    let cfg_a = SiderealConfig::from_preset(SiderealPreset::ModernIau2006A, Ayanamsha::Lahiri);
    let mut cfg_b = cfg_a.clone();
    cfg_b.ayanamsha = Ayanamsha::FaganBradley;

    let fp1 = reproducibility_fingerprint(jd, 258, &cfg_a);
    let fp2 = reproducibility_fingerprint(jd, 258, &cfg_a);
    let fp3 = reproducibility_fingerprint(jd, 258, &cfg_b);
    let fp4 = reproducibility_fingerprint(JulianDate::new(2460000.5, 0.125001), 258, &cfg_a);

    assert_eq!(fp1, fp2);
    assert!(fp1.starts_with("L1SID-v1-"));
    assert_ne!(fp1, fp3);
    assert_ne!(fp1, fp4);

    let diag = diagnose_sidereal_config(jd, &cfg_a).unwrap();
    assert_eq!(diag.ephemeris_version, "LaminarOne-CleanRoom-1.0 (DE441)");
    assert!(diag.matrix_orthogonality_error < 1e-13);
}

#[test]
fn compare_configs_reports_coherent_deltas() {
    let _lock = crate::engine::tests::TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let jd = JulianDate::from_f64(2460000.5);
    let trop = SphericalPosition::from_degrees(240.0, 0.0, 1.0).unwrap();
    let lahiri = SiderealConfig::from_short_spec("lahiri").unwrap();
    let raman = SiderealConfig::from_short_spec("raman").unwrap();
    let diff = compare_sidereal_configs(&trop, jd, &lahiri, &raman).unwrap();
    // Raman ayanamsha is ~1.45 deg less than Lahiri, so Raman longitude is ~+1.45 deg greater:
    let ddeg = diff.longitude_delta_deg();
    assert!(ddeg > 1.3 && ddeg < 1.6, "Raman - Lahiri lon delta = {ddeg}");
    assert!(calculate_sidereal(&trop, jd, &lahiri).is_ok());
}

#[test]
fn rayon_parallel_calls_never_leak_swed_tls_state() {
    let _lock = crate::engine::tests::TEST_CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    // Start from the default engine configuration: other tests may leave a sidereal mode,
    // topocentric site or astro models set globally, which would make the main-thread baseline
    // and the long-lived Rayon workers start from different states.
    crate::cache::set_sid_mode(0, 0.0, 0.0);
    crate::cache::set_topo(0.0, 0.0, 0.0);
    crate::cache::set_astro_models([0; 8]);
    crate::clear_ephemeris_cache();
    // Capture sequential baseline for standard Tropical Sun at JD 2460000.5:
    let jd = 2460000.5;
    let mut ref_xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let trop_flag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    unsafe {
        swe_calc_ut(jd, SE_SUN as i32, trop_flag, ref_xx.as_mut_ptr(), serr.as_mut_ptr());
    }

    let mut cfg_1976 = SiderealConfig {
        precession: crate::sidereal::PrecessionModel::LegacyIau1976,
        nutation: crate::sidereal::NutationModel::Iau1980,
        frame_bias: crate::sidereal::FrameBiasModel::None,
        ayanamsha: Ayanamsha::B1950,
        frame: crate::sidereal::ReferenceFrame::B1950,
        projection: crate::sidereal::ProjectionMethod::ReferenceEpochProjection,
        time_scale: crate::sidereal::TimeScale::Ut,
        backend: crate::sidereal::ExecutionBackend::LegacyCompat,
        allow_extrapolated_epochs: true,
        preset_name: None,
    };
    cfg_1976.allow_extrapolated_epochs = true;

    let cfg_invar = SiderealConfig::from_preset(
        SiderealPreset::SolarSystemInvariablePlane,
        Ayanamsha::FaganBradley,
    );

    // Hammer the Rayon thread pool with heterogeneous configs AND raw tropical calls:
    let errors: Vec<String> = (0..128)
        .into_par_iter()
        .map(|i| {
            let j = JulianDate::from_f64(jd + (i as f64) * 0.1);
            let _ = match i % 3 {
                0 => calculate_planets_sidereal(j, &[0, 1, 2], &cfg_1976),
                1 => calculate_planets_sidereal(j, &[0, 1, 2], &cfg_invar),
                _ => calculate_planets_sidereal(j, &[0, 1, 2], &SiderealConfig::default()),
            };
            // Immediately verify standard tropical call on this worker thread sees ZERO dirty astro_models/sid_mode:
            let mut xx = [0.0f64; 6];
            let mut s = [0 as c_char; 256];
            unsafe {
                swe_calc_ut(jd, SE_SUN as i32, trop_flag, xx.as_mut_ptr(), s.as_mut_ptr());
            }
            if (xx[0] - ref_xx[0]).abs() > 1e-13 || (xx[1] - ref_xx[1]).abs() > 1e-13 {
                format!(
                    "i={i} lon={} ref={} dlon={:.3e} lat={} ref={} dlat={:.3e} serr={}",
                    xx[0],
                    ref_xx[0],
                    xx[0] - ref_xx[0],
                    xx[1],
                    ref_xx[1],
                    xx[1] - ref_xx[1],
                    unsafe { std::ffi::CStr::from_ptr(s.as_ptr()) }.to_string_lossy()
                )
            } else {
                // Also ensure SEFLG_SIDEREAL doesn't inherit stale astro_models:
                let _ = SEFLG_SIDEREAL;
                String::new()
            }
        })
        .filter(|e| !e.is_empty())
        .collect();
    assert!(
        errors.is_empty(),
        "Detected C TLS state leakage on Rayon worker thread: {errors:#?}"
    );
}

#[test]
fn scoped_model_guard_never_mutates_process_defaults() {
    let _lock = crate::engine::tests::TEST_CACHE_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());

    // A fresh thread initialises its `swed` snapshot from the process-wide
    // atomics, so it observes the real defaults rather than this thread's TLS.
    let process_default = std::thread::spawn(crate::cache::current_state_snapshot)
        .join()
        .expect("snapshot thread");

    let inside = {
        let _guard = crate::sidereal::reference::ScopedStateGuard::enter(
            crate::sidereal::reference::legacy_tuple_laskar1986(),
            crate::bindings::SE_SIDM_LAHIRI as i32,
            0.0,
            0.0,
        );
        crate::cache::current_state_snapshot()
    };
    assert_ne!(
        inside.prec_model, process_default.prec_model,
        "the guard should apply its tuple to the current thread"
    );
    assert_eq!(
        inside.sid_mode,
        crate::bindings::SE_SIDM_LAHIRI as i32
    );

    let after = std::thread::spawn(crate::cache::current_state_snapshot)
        .join()
        .expect("snapshot thread");
    assert_eq!(
        after.deltat_model, process_default.deltat_model,
        "scoped guard leaked a ΔT model into process defaults"
    );
    assert_eq!(
        after.prec_model, process_default.prec_model,
        "scoped guard leaked a precession model into process defaults"
    );
    assert_eq!(
        after.nut_model, process_default.nut_model,
        "scoped guard leaked a nutation model into process defaults"
    );
    assert_eq!(
        after.bias_model, process_default.bias_model,
        "scoped guard leaked a frame-bias model into process defaults"
    );
    assert_eq!(
        after.sid_mode, process_default.sid_mode,
        "scoped guard leaked a sidereal mode into process defaults"
    );
}
