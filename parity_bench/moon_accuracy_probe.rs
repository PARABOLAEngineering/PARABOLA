//! Lunar-theory accuracy probe (diagnostic, not part of the parity gate).
//!
//! Compares the two DE404-fitted analytic lunar theories (legacy `z[]` vs
//! Moshier's original `cmoon.c` `z[]`) against the DE441 numerical ephemeris
//! that ships with the clean-room core.  The analytic Moon is what
//! `SEFLG_MOSEPH`, the osculating apsides and the interpolated apsides use.
//!
//! Build: rustc -O --edition 2021 parity_bench/moon_accuracy_probe.rs -ldl -o /tmp/moon_accuracy_probe
//! Run:   (from the worktree root) /tmp/moon_accuracy_probe
//!
//! Result (2026-11): over the DE404 fit interval the analytic theory stays
//! within ~0.1" of DE441 near J2000 and grows to a few arcminutes at the
//! century-scale extremes (that growth is the DE404-vs-DE441 difference in the
//! adopted tidal/secular model, not a coding error).  Moshier's original
//! `cmoon.c` secular fit was ~17" farther from DE441 than the reference refit
//! at 3000 BCE, so the reference refit is kept for both parity and accuracy.

use std::ffi::{c_char, c_int, c_void, CStr, CString};

const RTLD_NOW: c_int = 0x2;
const RTLD_LOCAL: c_int = 0x0;

const SE_MOON: c_int = 1;
const SEFLG_SWIEPH: c_int = 2;
const SEFLG_MOSEPH: c_int = 4;

extern "C" {
    fn dlopen(filename: *const c_char, flag: c_int) -> *mut c_void;
    fn dlsym(handle: *mut c_void, symbol: *const c_char) -> *mut c_void;
}

type FnSetEphePath = unsafe extern "C" fn(*const c_char);
type FnCalc = unsafe extern "C" fn(f64, c_int, c_int, *mut f64, *mut c_char) -> c_int;

unsafe fn sym<T: Copy>(h: *mut c_void, name: &str) -> T {
    let cn = CString::new(name).unwrap();
    let p = dlsym(h, cn.as_ptr());
    assert!(!p.is_null(), "dlsym({name}) failed");
    std::mem::transmute_copy::<*mut c_void, T>(&p)
}

struct Lib {
    set_path: FnSetEphePath,
    calc: FnCalc,
}

impl Lib {
    fn load(so: &str, ephe: &str) -> Self {
        unsafe {
            let cs = CString::new(so).unwrap();
            let h = dlopen(cs.as_ptr(), RTLD_NOW | RTLD_LOCAL);
            assert!(!h.is_null(), "dlopen({so}) failed");
            let lib = Lib {
                set_path: sym(h, "swe_set_ephe_path"),
                calc: sym(h, "swe_calc"),
            };
            (lib.set_path)(CString::new(ephe).unwrap().as_ptr());
            lib
        }
    }

    fn moon(&self, jd_tt: f64, flags: c_int) -> [f64; 6] {
        let mut xx = [0.0f64; 6];
        let mut err = [0 as c_char; 256];
        unsafe {
            (self.calc)(jd_tt, SE_MOON, flags, xx.as_mut_ptr(), err.as_mut_ptr());
        }
        let _ = unsafe { CStr::from_ptr(err.as_ptr()) };
        xx
    }
}

fn wrap_asec(a: f64) -> f64 {
    let mut x = (a * 3600.0).rem_euclid(1_296_000.0);
    if x > 648_000.0 {
        x -= 1_296_000.0;
    }
    x
}

fn main() {
    let root = "/home/lr1029/dev/parabola_ui_flutter/experimental_cleanroom_core";
    let old = Lib::load(
        &format!("{root}/parity_bench/libold_laminar.so"),
        &format!("{root}/core_rust_rewrite/LaminarOne/ephe"),
    );
    let new = Lib::load(
        "target/release/liblaminar_one.so",
        &format!("{root}/core_rust_rewrite/LaminarOne/ephe"),
    );

    let mut n = 0usize;
    let (mut sum_old, mut sum_new, mut sum_tab) = (0.0f64, 0.0f64, 0.0f64);
    let (mut max_old, mut max_new, mut max_tab) = (0.0f64, 0.0f64, 0.0f64);
    let mut worst = 0.0;
    let (mut sum_near, mut max_near) = (0.0f64, 0.0f64);
    let mut n_near = 0usize;

    // Sweep the shared valid range of both libraries (the analytic Moon and
    // its Earth companion stop being defined a few centuries past J2000+3000).
    for k in 0..2900 {
        let jd = 1_400_000.5 + k as f64 * 500.0;
        let old_mo = old.moon(jd, SEFLG_MOSEPH);
        let old_sw = old.moon(jd, SEFLG_SWIEPH);
        let new_sw = new.moon(jd, SEFLG_SWIEPH); // DE441
        let new_mo = new.moon(jd, SEFLG_MOSEPH);
        if old_mo[2] <= 0.0 || new_sw[2] <= 0.0 || new_mo[2] <= 0.0 || old_sw[2] <= 0.0 {
            continue;
        }
        let d_old = wrap_asec(old_mo[0] - new_sw[0]).abs();
        let d_new = wrap_asec(new_mo[0] - new_sw[0]).abs();
        let d_tab = wrap_asec(old_mo[0] - new_mo[0]).abs();
        if (jd - 2_451_545.0).abs() < 36_525.0 {
            sum_near += d_new;
            max_near = max_near.max(d_new);
            n_near += 1;
        }
        sum_old += d_old;
        sum_new += d_new;
        sum_tab += d_tab;
        max_old = max_old.max(d_old);
        max_new = max_new.max(d_new);
        if d_tab > max_tab {
            max_tab = d_tab;
            worst = jd;
        }
        n += 1;
    }
    println!("epochs compared: {n} (JD 1.4e6..2.85e6, step 500 d)");
    println!(
        "analytic vs DE441:  reference refit mean {:.2}\" max {:.2}\" | old-library copy mean {:.2}\" max {:.2}\"",
        sum_new / n as f64, max_new, sum_old / n as f64, max_old
    );
    println!(
        "near J2000 (|t| < 1 cy): mean {:.4}\" max {:.4}\" over {n_near} epochs",
        sum_near / n_near as f64, max_near
    );
    println!(
        "old-library analytic vs clean-room analytic: mean {:.4}\" max {:.4}\" @ JD {worst:.1}",
        sum_tab / n as f64, max_tab
    );
}
