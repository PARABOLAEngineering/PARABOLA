//! Swiss Ephemeris 3 state/API semantics that differ from 2.x.
//! These call the public C ABI re-exported from the crate, one sequential test
//! so the process-wide library state is deterministic.

use laminar_one::{
    swe_close, swe_deltat_ex, swe_get_astro_models, swe_get_tid_acc, swe_set_astro_models,
    swe_julday, swe_set_delta_t_userdef, swe_set_ephe_path, swe_set_jpl_file, swe_set_tid_acc,
    SEFLG_SWIEPH,
};
use std::ffi::CString;
use std::os::raw::{c_char, c_int};

#[test]
fn se3_userdef_tid_acc_astro_models_and_close_semantics() {
    let jd = 2_451_545.0_f64;
    let err = std::ptr::null_mut::<c_char>();
    let ephe = CString::new("").unwrap();
    let jpl = CString::new("de441.eph").unwrap();

    // Start from clean automatic settings (user-defined ΔT survives swe_close,
    // so clear it explicitly at the start and end of the test).
    unsafe {
        swe_set_delta_t_userdef(-1e-10);
        swe_set_tid_acc(999_999.0);
        swe_set_astro_models(std::ptr::null(), 0);
        swe_close();
    }
    let default_dt = unsafe { swe_deltat_ex(jd, SEFLG_SWIEPH as c_int, err) };
    assert!((default_dt - 0.000_738_760_589_493_34).abs() < 1e-15);

    // SE3: a non-sentinel user-defined ΔT is returned verbatim in days and is
    // used by the calculation pipeline, persists across path changes and
    // survives swe_close; only the automatic sentinel clears it.
    unsafe {
        swe_set_delta_t_userdef(42.0);
    }
    assert_eq!(unsafe { swe_deltat_ex(jd, SEFLG_SWIEPH as c_int, err) }, 42.0);
    unsafe {
        swe_set_ephe_path(ephe.as_ptr());
        swe_set_jpl_file(jpl.as_ptr());
        swe_close();
    }
    assert_eq!(unsafe { swe_deltat_ex(jd, SEFLG_SWIEPH as c_int, err) }, 42.0);
    unsafe {
        swe_set_delta_t_userdef(-1e-10);
    }
    assert!((unsafe { swe_deltat_ex(jd, SEFLG_SWIEPH as c_int, err) } - default_dt).abs() < 1e-15);

    // SE3: manual tidal acceleration persists across set_ephe_path /
    // set_jpl_file and swe_close restores the automatic DE441 value.
    unsafe {
        swe_set_tid_acc(-20.0);
    }
    assert_eq!(unsafe { swe_get_tid_acc() }, -20.0);
    unsafe {
        swe_set_ephe_path(ephe.as_ptr());
        swe_set_jpl_file(jpl.as_ptr());
    }
    assert_eq!(unsafe { swe_get_tid_acc() }, -20.0);
    unsafe {
        swe_close();
    }
    assert_eq!(unsafe { swe_get_tid_acc() }, -25.936);

    // SE3 swe_get_astro_models: non-NULL buffer is an input model spec that is
    // applied; NULL describes the active models; an empty input resets to the
    // default model set.
    let mut detail = [0 as c_char; 512];
    let model1 = CString::new("1,0,0,0,0,0,0,0").unwrap();
    let empty = CString::new("").unwrap();
    let jd_ancient = unsafe { swe_julday(-3000, 6, 15, 0.0, 1) };
    let ancient_default = unsafe { swe_deltat_ex(jd_ancient, SEFLG_SWIEPH as c_int, err) };
    unsafe {
        swe_get_astro_models(model1.as_ptr() as *mut c_char, detail.as_mut_ptr(), 0);
    }
    let dt_model1 = unsafe { swe_deltat_ex(jd_ancient, SEFLG_SWIEPH as c_int, err) };
    assert!((dt_model1 - ancient_default).abs() > 1e-4, "model 1 should change ΔT");
    let mut detail2 = [0 as c_char; 512];
    unsafe {
        swe_get_astro_models(std::ptr::null_mut(), detail2.as_mut_ptr(), 0);
        swe_get_astro_models(empty.as_ptr() as *mut c_char, std::ptr::null_mut(), 0);
    }
    let detail2_str = unsafe { std::ffi::CStr::from_ptr(detail2.as_ptr()) }
        .to_string_lossy()
        .into_owned();
    assert!(detail2_str.contains("Stephenson & Morrison 1984"));
    assert!(
        (unsafe { swe_deltat_ex(jd_ancient, SEFLG_SWIEPH as c_int, err) } - ancient_default).abs()
            < 1e-15
    );
    assert!((unsafe { swe_deltat_ex(jd, SEFLG_SWIEPH as c_int, err) } - default_dt).abs() < 1e-15);

    unsafe {
        swe_set_astro_models(std::ptr::null(), 0);
        swe_close();
    }
}
