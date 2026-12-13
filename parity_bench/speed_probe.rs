//! Minimal single-thread speed probe for the FFI surface.
//!
//! Build:
//!   rustc -O --edition 2021 parity_bench/speed_probe.rs -ldl -o parity_bench/speed_probe
//!
//! Run:
//!   ./parity_bench/speed_probe <liblaminar_one.so> <ephe_dir> NEW
//!   ./parity_bench/speed_probe <libold_laminar.so>  <ephe_dir> OLD
//!
//! Times `swe_calc_ut` (SWIEPH + SPEED) and `swe_houses_ex2` for a fixed
//! single date (best case, warm frame cache) and for 40/20 rotating dates
//! (truer chart-to-chart workload).  No threads, no allocator noise; each
//! measurement warms the same path first.

use std::ffi::{c_char, c_int, c_void, CString};
use std::time::Instant;

const RTLD_NOW: c_int = 0x2;
const RTLD_LOCAL: c_int = 0x0;
const SEFLG_SWIEPH: i32 = 2;
const SEFLG_SPEED: i32 = 256;

#[link(name = "dl")]
unsafe extern "C" {
    fn dlopen(f: *const c_char, flags: c_int) -> *mut c_void;
    fn dlsym(h: *mut c_void, s: *const c_char) -> *mut c_void;
}

type CalcUt = unsafe extern "C" fn(f64, c_int, i32, *mut f64, *mut c_char) -> c_int;
type SetEphePath = unsafe extern "C" fn(*const c_char);
type Houses = unsafe extern "C" fn(
    f64,
    i32,
    f64,
    f64,
    c_int,
    *mut f64,
    *mut f64,
    *mut f64,
    *mut f64,
    *mut c_char,
) -> c_int;

struct Lib {
    calc: CalcUt,
    houses: Houses,
}

unsafe fn load(so: &str, ephe: &str) -> Lib {
    let c = CString::new(so).unwrap();
    let h = unsafe { dlopen(c.as_ptr(), RTLD_NOW | RTLD_LOCAL) };
    assert!(!h.is_null(), "dlopen failed: {so}");
    let sym = |n: &str| -> *mut c_void {
        let c = CString::new(n).unwrap();
        unsafe { dlsym(h, c.as_ptr()) }
    };
    let set_path: SetEphePath = unsafe { std::mem::transmute(sym("swe_set_ephe_path")) };
    let e = CString::new(ephe).unwrap();
    unsafe { set_path(e.as_ptr()) };
    Lib {
        calc: unsafe { std::mem::transmute(sym("swe_calc_ut")) },
        houses: unsafe { std::mem::transmute(sym("swe_houses_ex2")) },
    }
}

fn measure<F: FnMut()>(mut f: F, n: usize) -> f64 {
    for _ in 0..64 {
        f();
    }
    let t = Instant::now();
    for _ in 0..n {
        f();
    }
    t.elapsed().as_secs_f64() * 1e9 / n as f64
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    assert!(
        a.len() >= 4,
        "usage: speed_probe <lib.so> <ephe_dir> <label>"
    );
    let lib = unsafe { load(&a[1], &a[2]) };
    let label = &a[3];
    let mut serr = [0 as c_char; 256];
    let mut xs = [0.0_f64; 6];
    let mut cusps = [0.0_f64; 13];
    let mut ascmc = [0.0_f64; 10];
    let _flags = SEFLG_SWIEPH | SEFLG_SPEED;

    let date = 2461041.5_f64;
    let date_sets: Vec<f64> = (0..40).map(|i| 2461000.5 + i as f64 * 9.13).collect();
    println!("# {label}");
    for &b in &[0_i32, 1, 2, 4, 5, 6, 9] {
        let mut item = |jd: f64| unsafe {
            (lib.calc)(jd, 0, b, xs.as_mut_ptr(), serr.as_mut_ptr());
        };
        let fixed = measure(|| item(date), 20_000);
        let varying = measure(
            || {
                for &jd in &date_sets {
                    item(jd);
                }
            },
            500,
        ) / date_sets.len() as f64;
        println!("body={b:2} fixed {fixed:8.1} ns  varying {varying:8.1} ns");
    }

    let house_sets: Vec<f64> = (0..20).map(|i| 2461000.5 + i as f64 * 7.3).collect();
    for &hs in &['A', 'P', 'B', 'U', 'Y'] {
        let mut item = |jd: f64| unsafe {
            (lib.houses)(
                jd,
                0,
                28.6139,
                77.209,
                hs as c_int,
                cusps.as_mut_ptr(),
                ascmc.as_mut_ptr(),
                std::ptr::null_mut(),
                std::ptr::null_mut(),
                serr.as_mut_ptr(),
            );
        };
        let fixed = measure(|| item(date), 5_000);
        let varying = measure(
            || {
                for &jd in &house_sets {
                    item(jd);
                }
            },
            250,
        ) / house_sets.len() as f64;
        println!("houses-{hs} fixed {fixed:8.1} ns  varying {varying:8.1} ns");
    }
}
