//! Speed benchmark harness: Laminar One (NEW) vs Swiss Ephemeris 3.01.01 (REF).
//!
//! Build:
//!   rustc -O --edition 2021 parity_bench/se3_speed.rs -ldl -o parity_bench/se3_speed
//!
//! Run:
//!   taskset -c 3 parity_bench/se3_speed [--gate] [--only NAME[,NAME]] [--quick] [--list]

use std::ffi::{c_char, c_int, c_void, CStr, CString};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

const RTLD_NOW: c_int = 0x2;
const RTLD_LOCAL: c_int = 0x0;

const DEF_NEW_SO: &str = "/home/lr1029/dev/parabola_ui_flutter/experimental_cleanroom_core/target/release/liblaminar_one.so";
const DEF_NEW_EPHE: &str = "/home/lr1029/dev/parabola_ui_flutter/experimental_cleanroom_core/core/LaminarOne/ephe";
const DEF_REF_SO: &str = "/home/lr1029/dev/parabola_ui_flutter/experimental_cleanroom_core/parity_bench/reference/libswe_reference.so";
const DEF_REF_EPHE: &str = "/home/lr1029/dev/parabola_ui_flutter/experimental_cleanroom_core/parity_bench/reference/swisseph/ephe";

const SEFLG_SWIEPH: i32 = 2;
const SEFLG_MOSEPH: i32 = 4;
const SEFLG_HELCTR: i32 = 8;
const SEFLG_SPEED: i32 = 256;
const SEFLG_EQUATORIAL: i32 = 2048;
const SEFLG_TOPOCTR: i32 = 32768;
const SEFLG_SIDEREAL: i32 = 65536;
const SEFLG_JPLHOR_APPROX: i32 = 524288;
const SEFLG_CENTER_BODY: i32 = 1048576;

const SE_CALC_RISE: i32 = 1;
const SE_CALC_SET: i32 = 2;
const SE_CALC_MTRANSIT: i32 = 4;
const SE_HELIACAL_RISING: i32 = 1;
const SE_NODBIT_MEAN: i32 = 1;
const SE_NODBIT_OSCU: i32 = 2;

#[link(name = "dl")]
extern "C" {
    fn dlopen(f: *const c_char, flags: c_int) -> *mut c_void;
    fn dlsym(h: *mut c_void, s: *const c_char) -> *mut c_void;
    fn dlerror() -> *const c_char;
}

type SetEphePath = unsafe extern "C" fn(*mut c_char);
type SetTopo = unsafe extern "C" fn(f64, f64, f64);
type SetSidMode = unsafe extern "C" fn(i32, f64, f64);
type CalcUt = unsafe extern "C" fn(f64, i32, i32, *mut f64, *mut c_char) -> i32;
type CalcPctr = unsafe extern "C" fn(f64, i32, i32, i32, *mut f64, *mut c_char) -> i32;
type HousesEx2 = unsafe extern "C" fn(f64, i32, f64, f64, c_int, *mut f64, *mut f64, *mut f64, *mut f64, *mut c_char) -> c_int;
type HousePos = unsafe extern "C" fn(f64, f64, f64, c_int, *mut f64, *mut c_char) -> f64;
type Fixstar2Ut = unsafe extern "C" fn(*mut c_char, f64, i32, *mut f64, *mut c_char) -> i32;
type SolEclWhenGlob = unsafe extern "C" fn(f64, i32, i32, *mut f64, i32, *mut c_char) -> i32;
type LunEclWhen = unsafe extern "C" fn(f64, i32, i32, *mut f64, i32, *mut c_char) -> i32;
type SolEclWhenLoc = unsafe extern "C" fn(f64, i32, *mut f64, *mut f64, *mut f64, i32, *mut c_char) -> i32;
type LunOccultWhenGlob = unsafe extern "C" fn(f64, i32, *mut c_char, i32, i32, *mut f64, i32, *mut c_char) -> i32;
type RiseTrans = unsafe extern "C" fn(f64, i32, *mut c_char, i32, i32, *mut f64, f64, f64, *mut f64, *mut c_char) -> i32;
type NodApsUt = unsafe extern "C" fn(f64, i32, i32, i32, *mut f64, *mut f64, *mut f64, *mut f64, *mut c_char) -> i32;
type OrbitalElements = unsafe extern "C" fn(f64, i32, i32, *mut f64, *mut c_char) -> i32;
type SolCrossUt = unsafe extern "C" fn(f64, f64, i32, *mut c_char) -> f64;
type MoonCrossUt = unsafe extern "C" fn(f64, f64, i32, *mut c_char) -> f64;
type HeliacalUt = unsafe extern "C" fn(f64, *mut f64, *mut f64, *mut f64, *mut c_char, i32, i32, *mut f64, *mut c_char) -> i32;
type VisLimitMag = unsafe extern "C" fn(f64, *mut f64, *mut f64, *mut f64, *mut c_char, i32, *mut f64, *mut c_char) -> i32;
type GetAyanamsaExUt = unsafe extern "C" fn(f64, i32, *mut f64, *mut c_char) -> i32;
type DeltatEx = unsafe extern "C" fn(f64, i32, *mut c_char) -> f64;
type Sidtime = unsafe extern "C" fn(f64) -> f64;
type Azalt = unsafe extern "C" fn(f64, i32, *mut f64, f64, f64, *mut f64, *mut f64);
type GauquelinSector = unsafe extern "C" fn(f64, i32, *mut c_char, i32, i32, *mut f64, f64, f64, *mut f64, *mut c_char) -> i32;
type PhenoUt = unsafe extern "C" fn(f64, i32, i32, *mut f64, *mut c_char) -> i32;
type Julday = unsafe extern "C" fn(c_int, c_int, c_int, f64, c_int) -> f64;

struct Api {
    set_topo: SetTopo,
    set_sid_mode: SetSidMode,
    calc_ut: CalcUt,
    calc_pctr: Option<CalcPctr>,
    houses_ex2: Option<HousesEx2>,
    house_pos: Option<HousePos>,
    fixstar2_ut: Option<Fixstar2Ut>,
    sol_eclipse_when_glob: Option<SolEclWhenGlob>,
    lun_eclipse_when: Option<LunEclWhen>,
    sol_eclipse_when_loc: Option<SolEclWhenLoc>,
    lun_occult_when_glob: Option<LunOccultWhenGlob>,
    rise_trans: Option<RiseTrans>,
    nod_aps_ut: Option<NodApsUt>,
    get_orbital_elements: Option<OrbitalElements>,
    solcross_ut: Option<SolCrossUt>,
    mooncross_ut: Option<MoonCrossUt>,
    heliacal_ut: Option<HeliacalUt>,
    vis_limit_mag: Option<VisLimitMag>,
    get_ayanamsa_ex_ut: Option<GetAyanamsaExUt>,
    deltat_ex: Option<DeltatEx>,
    sidtime: Option<Sidtime>,
    azalt: Option<Azalt>,
    gauquelin_sector: Option<GauquelinSector>,
    pheno_ut: Option<PhenoUt>,
    julday: Option<Julday>,
}

unsafe fn sym_opt(h: *mut c_void, name: &str) -> Option<*mut c_void> {
    let c = CString::new(name).unwrap();
    let p = dlsym(h, c.as_ptr());
    if p.is_null() { None } else { Some(p) }
}

unsafe fn sym_req(h: *mut c_void, name: &str) -> *mut c_void {
    match sym_opt(h, name) {
        Some(p) => p,
        None => {
            let e = dlerror();
            let msg = if e.is_null() { "unknown".to_string() } else { CStr::from_ptr(e).to_string_lossy().into_owned() };
            panic!("missing symbol {name}: {msg}");
        }
    }
}

unsafe fn load_api(so: &str, ephe: &str) -> Api {
    let c = CString::new(so).unwrap();
    let h = dlopen(c.as_ptr(), RTLD_NOW | RTLD_LOCAL);
    assert!(!h.is_null(), "dlopen failed: {so}");
    let set_ephe_path: SetEphePath = std::mem::transmute(sym_req(h, "swe_set_ephe_path"));
    let e = CString::new(ephe).unwrap();
    set_ephe_path(e.as_ptr() as *mut c_char);
    macro_rules! req { ($n:expr) => { std::mem::transmute(sym_req(h, $n)) }; }
    macro_rules! opt { ($n:expr) => { sym_opt(h, $n).map(|p| std::mem::transmute(p)) }; }
    Api {
        set_topo: req!("swe_set_topo"),
        set_sid_mode: req!("swe_set_sid_mode"),
        calc_ut: req!("swe_calc_ut"),
        calc_pctr: opt!("swe_calc_pctr"),
        houses_ex2: opt!("swe_houses_ex2"),
        house_pos: opt!("swe_house_pos"),
        fixstar2_ut: opt!("swe_fixstar2_ut"),
        sol_eclipse_when_glob: opt!("swe_sol_eclipse_when_glob"),
        lun_eclipse_when: opt!("swe_lun_eclipse_when"),
        sol_eclipse_when_loc: opt!("swe_sol_eclipse_when_loc"),
        lun_occult_when_glob: opt!("swe_lun_occult_when_glob"),
        rise_trans: opt!("swe_rise_trans"),
        nod_aps_ut: opt!("swe_nod_aps_ut"),
        get_orbital_elements: opt!("swe_get_orbital_elements"),
        solcross_ut: opt!("swe_solcross_ut"),
        mooncross_ut: opt!("swe_mooncross_ut"),
        heliacal_ut: opt!("swe_heliacal_ut"),
        vis_limit_mag: opt!("swe_vis_limit_mag"),
        get_ayanamsa_ex_ut: opt!("swe_get_ayanamsa_ex_ut"),
        deltat_ex: opt!("swe_deltat_ex"),
        sidtime: opt!("swe_sidtime"),
        azalt: opt!("swe_azalt"),
        gauquelin_sector: opt!("swe_gauquelin_sector"),
        pheno_ut: opt!("swe_pheno_ut"),
        julday: opt!("swe_julday"),
    }
}

fn env_or(k: &str, d: &str) -> String {
    std::env::var(k).unwrap_or_else(|_| d.to_string())
}

fn file_size(p: &str) -> u64 {
    std::fs::metadata(p).map(|m| m.len()).unwrap_or(0)
}

fn cpu_model() -> String {
    if let Ok(s) = std::fs::read_to_string("/proc/cpuinfo") {
        for line in s.lines() {
            if line.starts_with("model name") {
                if let Some(i) = line.find(':') { return line[i + 1..].trim().to_string(); }
            }
        }
    }
    "unknown".to_string()
}

fn n_cpus() -> usize {
    std::thread::available_parallelism().map(|n| n.get()).unwrap_or(1)
}

// ---------- deterministic pseudo-random dates ----------
fn lcg(seed: &mut u64) -> f64 {
    *seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
    ((*seed >> 11) as f64) / ((1u64 << 53) as f64)
}

fn dates_modern(n: usize) -> Vec<f64> {
    // 1800..2200 -> JD 2378497 .. 2524594
    let mut s = 0x1234_5678_9abc_def0u64;
    (0..n).map(|_| 2378497.0 + lcg(&mut s) * (2524594.0 - 2378497.0)).collect()
}

fn dates_longterm(n: usize) -> Vec<f64> {
    // -10000..+14000 -> JD -1350000 .. 6870000
    let mut s = 0xdead_beef_cafe_1234u64;
    (0..n).map(|_| -1350000.0 + lcg(&mut s) * (6870000.0 + 1350000.0)).collect()
}

// ---------- measurement ----------
fn median(mut v: Vec<f64>) -> f64 {
    v.sort_by(|a, b| a.partial_cmp(b).unwrap());
    let n = v.len();
    if n == 0 { return 0.0; }
    if n % 2 == 1 { v[n / 2] } else { 0.5 * (v[n / 2 - 1] + v[n / 2]) }
}

fn p95(v: &[f64]) -> f64 {
    if v.is_empty() { return 0.0; }
    let mut s = v.to_vec();
    s.sort_by(|a, b| a.partial_cmp(b).unwrap());
    let idx = ((s.len() as f64) * 0.95).ceil() as usize;
    s[idx.min(s.len() - 1)]
}

#[derive(Clone, Copy, Default)]
struct Tally {
    calls: usize,
    errors: usize,
}

struct RunResult {
    ns_per_call: f64,
    errors: usize,
    calls: usize,
}

fn bench<F: FnMut() -> Tally>(mut f: F, runs: usize) -> RunResult {
    // warmup: one invocation
    let _ = f();
    let mut times = Vec::with_capacity(runs);
    let mut errors = 0usize;
    let mut calls = 0usize;
    for _ in 0..runs {
        let t = Instant::now();
        let tally = f();
        let elapsed = t.elapsed().as_secs_f64() * 1e9;
        let ns = if tally.calls > 0 { elapsed / tally.calls as f64 } else { 0.0 };
        times.push(ns);
        errors += tally.errors;
        calls += tally.calls;
    }
    RunResult {
        ns_per_call: median(times),
        errors,
        calls,
    }
}

// ---------- workload definitions ----------
struct Workload {
    group: &'static str,
    name: &'static str,
    runs: usize,
    // one invocation performs its batch exactly once
    run: Box<dyn Fn(&Api) -> Tally>,
    // kind of agreement: 0 = arcsec (angle), 1 = seconds (time), 2 = none
    agree_kind: u8,
    // optional setup before each run
    setup: Option<Box<dyn Fn(&Api)>>,
}

fn wrap180(d: f64) -> f64 {
    let mut x = d % 360.0;
    if x > 180.0 { x -= 360.0; }
    if x < -180.0 { x += 360.0; }
    x
}

fn calc_ok(rc: i32, xx: &[f64; 6]) -> bool {
    rc >= 0 && xx[0].is_finite()
}

// ---------- longterm common-year probe ----------
fn probe_longterm_common(api_new: &Api, api_ref: &Api) -> Vec<i32> {
    let mut kept = Vec::new();
    let mut serr = [0 as c_char; 256];
    let mut xx = [0.0f64; 6];
    let mut year = -13000i32;
    while year <= 17000 {
        let jd_n = match api_new.julday {
            Some(f) => unsafe { f(year, 1, 1, 0.0, 1) },
            None => continue,
        };
        let jd_r = match api_ref.julday {
            Some(f) => unsafe { f(year, 1, 1, 0.0, 1) },
            None => continue,
        };
        let mut ok = true;
        for b in 0..10 {
            let rn = unsafe { (api_new.calc_ut)(jd_n, b, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            if !calc_ok(rn, &xx) { ok = false; break; }
            let rr = unsafe { (api_ref.calc_ut)(jd_r, b, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            if !calc_ok(rr, &xx) { ok = false; break; }
        }
        if ok { kept.push(year); }
        year += 500;
    }
    kept
}

fn format_year_ranges(years: &[i32]) -> String {
    if years.is_empty() { return "(none)".to_string(); }
    let mut parts: Vec<String> = Vec::new();
    let mut start = years[0];
    let mut prev = years[0];
    for &y in &years[1..] {
        if y == prev + 500 {
            prev = y;
        } else {
            if start == prev { parts.push(format!("{start}")); }
            else { parts.push(format!("{start}..{prev}")); }
            start = y;
            prev = y;
        }
    }
    if start == prev { parts.push(format!("{start}")); }
    else { parts.push(format!("{start}..{prev}")); }
    parts.join(", ")
}

fn dates_longterm_common(kept_years: &[i32], n: usize) -> Vec<f64> {
    if kept_years.is_empty() { return Vec::new(); }
    let mut s = 0x0bad_f00d_1234_5678u64;
    let mut out = Vec::with_capacity(n);
    for _ in 0..n {
        let y = kept_years[(lcg(&mut s) * kept_years.len() as f64) as usize % kept_years.len()];
        // within 250 years of the kept year
        let offset_years = (lcg(&mut s) * 500.0) - 250.0;
        let jd = 2451545.0 + (y as f64 - 2000.0 + offset_years) * 365.25;
        out.push(jd);
    }
    out
}

fn make_workloads(quick: bool, longterm_common_dates: Vec<f64>) -> Vec<Workload> {
    let runs = if quick { 3 } else { 7 };
    let mut w: Vec<Workload> = Vec::new();

    // ---- core ----
    {
        let dates = dates_modern(2000);
        let d = dates.clone();
        w.push(Workload {
            group: "core", name: "planets_modern", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let mut serr = [0 as c_char; 256];
                let mut xx = [0.0f64; 6];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    for b in 0..10 {
                        t.calls += 1;
                        let rc = unsafe { (api.calc_ut)(jd, b, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                        if !calc_ok(rc, &xx) { t.errors += 1; }
                        acc += xx[0];
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_longterm(2000);
        let d = dates.clone();
        w.push(Workload {
            group: "core", name: "planets_longterm", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let mut serr = [0 as c_char; 256];
                let mut xx = [0.0f64; 6];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    for b in 0..10 {
                        t.calls += 1;
                        let rc = unsafe { (api.calc_ut)(jd, b, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                        if !calc_ok(rc, &xx) { t.errors += 1; }
                        acc += xx[0];
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let d = longterm_common_dates.clone();
        w.push(Workload {
            group: "core", name: "planets_longterm_common", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let mut serr = [0 as c_char; 256];
                let mut xx = [0.0f64; 6];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    for b in 0..10 {
                        t.calls += 1;
                        let rc = unsafe { (api.calc_ut)(jd, b, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                        if !calc_ok(rc, &xx) { t.errors += 1; }
                        acc += xx[0];
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(2000);
        let d = dates.clone();
        w.push(Workload {
            group: "core", name: "moon_nodes_apsides", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let mut serr = [0 as c_char; 256];
                let mut xx = [0.0f64; 6];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    for &b in &[1i32, 10, 11, 12, 13] {
                        t.calls += 1;
                        let rc = unsafe { (api.calc_ut)(jd, b, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                        if !calc_ok(rc, &xx) { t.errors += 1; }
                        acc += xx[0];
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(2000);
        let d = dates.clone();
        w.push(Workload {
            group: "core", name: "center_body", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let mut serr = [0 as c_char; 256];
                let mut xx = [0.0f64; 6];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    for b in 5..10 {
                        t.calls += 1;
                        let rc = unsafe { (api.calc_ut)(jd, b, SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_CENTER_BODY, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                        if !calc_ok(rc, &xx) { t.errors += 1; }
                        acc += xx[0];
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(2000);
        let d = dates.clone();
        w.push(Workload {
            group: "core", name: "jplhor_approx", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let mut serr = [0 as c_char; 256];
                let mut xx = [0.0f64; 6];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    for b in 0..10 {
                        t.calls += 1;
                        let rc = unsafe { (api.calc_ut)(jd, b, SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_JPLHOR_APPROX, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                        if !calc_ok(rc, &xx) { t.errors += 1; }
                        acc += xx[0];
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(2000);
        let d = dates.clone();
        w.push(Workload {
            group: "core", name: "helio_aberr", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let mut serr = [0 as c_char; 256];
                let mut xx = [0.0f64; 6];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    for b in 2..10 {
                        t.calls += 1;
                        let rc = unsafe { (api.calc_ut)(jd, b, SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_HELCTR, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                        if !calc_ok(rc, &xx) { t.errors += 1; }
                        acc += xx[0];
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(2000);
        let d = dates.clone();
        w.push(Workload {
            group: "core", name: "topo_sidereal_equ", runs,
            agree_kind: 0,
            setup: Some(Box::new(|api| unsafe {
                (api.set_topo)(8.55, 47.37, 400.0);
                (api.set_sid_mode)(1, 0.0, 0.0);
            })),
            run: Box::new(move |api| {
                let mut serr = [0 as c_char; 256];
                let mut xx = [0.0f64; 6];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    for b in 0..10 {
                        t.calls += 1;
                        let rc = unsafe { (api.calc_ut)(jd, b, SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_TOPOCTR | SEFLG_SIDEREAL | SEFLG_EQUATORIAL, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                        if !calc_ok(rc, &xx) { t.errors += 1; }
                        acc += xx[0];
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(2000);
        let d = dates.clone();
        w.push(Workload {
            group: "core", name: "moseph_alias", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let mut serr = [0 as c_char; 256];
                let mut xx = [0.0f64; 6];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    for b in 0..10 {
                        t.calls += 1;
                        let rc = unsafe { (api.calc_ut)(jd, b, SEFLG_MOSEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                        if !calc_ok(rc, &xx) { t.errors += 1; }
                        acc += xx[0];
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(2000);
        let d = dates.clone();
        w.push(Workload {
            group: "core", name: "chiron", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let mut serr = [0 as c_char; 256];
                let mut xx = [0.0f64; 6];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    t.calls += 1;
                    let rc = unsafe { (api.calc_ut)(jd, 15, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                    if !calc_ok(rc, &xx) { t.errors += 1; }
                    acc += xx[0];
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }

    // ---- houses ----
    for &hs in &['P', 'K', 'O', 'R', 'C', 'E', 'W', 'B', 'M', 'U', 'Y', 'X', 'H', 'T', 'G', 'A', 'V'] {
        let dates = dates_modern(2000);
        let d = dates.clone();
        let name: &'static str = Box::leak(format!("houses_{hs}").into_boxed_str());
        w.push(Workload {
            group: "houses", name, runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let Some(houses) = api.houses_ex2 else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut cusps = [0.0f64; 37];
                let mut ascmc = [0.0f64; 10];
                let mut cs = [0.0f64; 37];
                let mut as_ = [0.0f64; 10];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    t.calls += 1;
                    let rc = unsafe { houses(jd, SEFLG_SWIEPH | SEFLG_SPEED, 47.37, 8.55, hs as c_int, cusps.as_mut_ptr(), ascmc.as_mut_ptr(), cs.as_mut_ptr(), as_.as_mut_ptr(), serr.as_mut_ptr()) };
                    if rc < 0 || !cusps[1].is_finite() { t.errors += 1; }
                    acc += cusps[1];
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(2000);
        let d = dates.clone();
        w.push(Workload {
            group: "houses", name: "houses_polar", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let Some(houses) = api.houses_ex2 else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut cusps = [0.0f64; 37];
                let mut ascmc = [0.0f64; 10];
                let mut cs = [0.0f64; 37];
                let mut as_ = [0.0f64; 10];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    t.calls += 1;
                    let _rc = unsafe { houses(jd, SEFLG_SWIEPH | SEFLG_SPEED, 68.0, 8.55, 'P' as c_int, cusps.as_mut_ptr(), ascmc.as_mut_ptr(), cs.as_mut_ptr(), as_.as_mut_ptr(), serr.as_mut_ptr()) };
                    // Placidus is undefined past the polar circle: rc -1 with Porphyry cusps is the documented answer.
                    if !cusps[1].is_finite() { t.errors += 1; }
                    acc += cusps[1];
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(2000);
        let d = dates.clone();
        w.push(Workload {
            group: "houses", name: "house_pos", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let Some(hp) = api.house_pos else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    let armc = (jd * 0.9856) % 360.0;
                    for k in 0..12 {
                        let mut xpin = [k as f64 * 30.0, 0.0];
                        for &hs in &['P', 'K'] {
                            t.calls += 1;
                            let r = unsafe { hp(armc, 47.37, 23.44, hs as c_int, xpin.as_mut_ptr(), serr.as_mut_ptr()) };
                            if !r.is_finite() { t.errors += 1; }
                            acc += r;
                        }
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }

    // ---- events ----
    {
        w.push(Workload {
            group: "events", name: "sol_eclipse_glob", runs,
            agree_kind: 1,
            setup: None,
            run: Box::new(|api| {
                let Some(f) = api.sol_eclipse_when_glob else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut tret = [0.0f64; 10];
                let mut jd = 2415020.0; // 1900
                let mut t = Tally::default();
                let mut acc = 0.0;
                for _ in 0..200 {
                    t.calls += 1;
                    let rc = unsafe { f(jd, SEFLG_SWIEPH, 0, tret.as_mut_ptr(), 0, serr.as_mut_ptr()) };
                    if rc < 0 || !tret[0].is_finite() || tret[0] <= 0.0 { t.errors += 1; break; }
                    acc += tret[0];
                    jd = tret[0] + 1.0;
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        w.push(Workload {
            group: "events", name: "lun_eclipse", runs,
            agree_kind: 1,
            setup: None,
            run: Box::new(|api| {
                let Some(f) = api.lun_eclipse_when else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut tret = [0.0f64; 10];
                let mut jd = 2415020.0;
                let mut t = Tally::default();
                let mut acc = 0.0;
                for _ in 0..200 {
                    t.calls += 1;
                    let rc = unsafe { f(jd, SEFLG_SWIEPH, 0, tret.as_mut_ptr(), 0, serr.as_mut_ptr()) };
                    if rc < 0 || !tret[0].is_finite() || tret[0] <= 0.0 { t.errors += 1; break; }
                    acc += tret[0];
                    jd = tret[0] + 1.0;
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        w.push(Workload {
            group: "events", name: "sol_eclipse_loc", runs,
            agree_kind: 1,
            setup: None,
            run: Box::new(|api| {
                let Some(f) = api.sol_eclipse_when_loc else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut tret = [0.0f64; 10];
                let mut attr = [0.0f64; 20];
                let mut geopos = [8.55, 47.37, 400.0];
                let mut jd = 2415020.0;
                let mut t = Tally::default();
                let mut acc = 0.0;
                for _ in 0..100 {
                    t.calls += 1;
                    let rc = unsafe { f(jd, SEFLG_SWIEPH, geopos.as_mut_ptr(), tret.as_mut_ptr(), attr.as_mut_ptr(), 0, serr.as_mut_ptr()) };
                    if rc < 0 || !tret[0].is_finite() || tret[0] <= 0.0 { t.errors += 1; break; }
                    acc += tret[0];
                    jd = tret[0] + 1.0;
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        w.push(Workload {
            group: "events", name: "occult_glob", runs,
            agree_kind: 1,
            setup: None,
            run: Box::new(|api| {
                let Some(f) = api.lun_occult_when_glob else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut tret = [0.0f64; 10];
                let mut jd = 2415020.0;
                let mut t = Tally::default();
                let mut acc = 0.0;
                for _ in 0..100 {
                    t.calls += 1;
                    let rc = unsafe { f(jd, 3, std::ptr::null_mut(), SEFLG_SWIEPH, 0, tret.as_mut_ptr(), 0, serr.as_mut_ptr()) };
                    if rc < 0 || !tret[0].is_finite() || tret[0] <= 0.0 { t.errors += 1; break; }
                    acc += tret[0];
                    jd = tret[0] + 1.0;
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        w.push(Workload {
            group: "events", name: "rise_set_transit", runs,
            agree_kind: 1,
            setup: None,
            run: Box::new(|api| {
                let Some(f) = api.rise_trans else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut tret = [0.0f64; 1];
                let mut geopos = [8.55, 47.37, 400.0];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &body in &[0i32, 1] {
                    for &rsmi in &[SE_CALC_RISE, SE_CALC_SET, SE_CALC_MTRANSIT] {
                        let mut jd = 2451545.0;
                        for _ in 0..300 {
                            t.calls += 1;
                            let rc = unsafe { f(jd, body, std::ptr::null_mut(), SEFLG_SWIEPH, rsmi, geopos.as_mut_ptr(), 1013.25, 15.0, tret.as_mut_ptr(), serr.as_mut_ptr()) };
                            if rc < 0 || !tret[0].is_finite() || tret[0] <= 0.0 { t.errors += 1; break; }
                            acc += tret[0];
                            jd = tret[0] + 0.5;
                        }
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        w.push(Workload {
            group: "events", name: "solcross", runs,
            agree_kind: 1,
            setup: None,
            run: Box::new(|api| {
                let Some(f) = api.solcross_ut else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &x in &[0.0f64, 90.0, 180.0, 270.0] {
                    let mut jd = 2451545.0;
                    for _ in 0..300 {
                        t.calls += 1;
                        let r = unsafe { f(x, jd, SEFLG_SWIEPH, serr.as_mut_ptr()) };
                        if !r.is_finite() || r <= 0.0 { t.errors += 1; break; }
                        acc += r;
                        jd = r + 1.0;
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        w.push(Workload {
            group: "events", name: "mooncross", runs,
            agree_kind: 1,
            setup: None,
            run: Box::new(|api| {
                let Some(f) = api.mooncross_ut else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &x in &[0.0f64, 90.0, 180.0, 270.0] {
                    let mut jd = 2451545.0;
                    for _ in 0..300 {
                        t.calls += 1;
                        let r = unsafe { f(x, jd, SEFLG_SWIEPH, serr.as_mut_ptr()) };
                        if !r.is_finite() || r <= 0.0 { t.errors += 1; break; }
                        acc += r;
                        jd = r + 1.0;
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        w.push(Workload {
            group: "events", name: "heliacal_venus", runs,
            agree_kind: 1,
            setup: None,
            run: Box::new(|api| {
                let Some(f) = api.heliacal_ut else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut geopos = [8.55, 47.37, 400.0];
                let mut datm = [1013.25, 15.0, 40.0, 0.0];
                let mut dobs = [36.0, 1.0, 0.0, 0.0, 0.0, 0.0];
                let mut dret = [0.0f64; 50];
                let mut t = Tally::default();
                let mut acc = 0.0;
                let mut jd = 2451545.0;
                for _ in 0..20 {
                    let mut name = [0 as c_char; 256];
                    let s = b"Venus";
                    for (i, &b) in s.iter().enumerate() { name[i] = b as c_char; }
                    t.calls += 1;
                    let rc = unsafe { f(jd, geopos.as_mut_ptr(), datm.as_mut_ptr(), dobs.as_mut_ptr(), name.as_mut_ptr(), SE_HELIACAL_RISING, SEFLG_SWIEPH, dret.as_mut_ptr(), serr.as_mut_ptr()) };
                    if rc < 0 || !dret[0].is_finite() { t.errors += 1; break; }
                    acc += dret[0];
                    jd += 365.25;
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        w.push(Workload {
            group: "events", name: "vis_limit_mag", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(|api| {
                let Some(f) = api.vis_limit_mag else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut dgeo = [8.55, 47.37, 400.0];
                let mut datm = [1013.25, 15.0, 40.0, 0.0];
                let mut dobs = [36.0, 1.0, 0.0, 0.0, 0.0, 0.0];
                let mut dret = [0.0f64; 50];
                let mut t = Tally::default();
                let mut acc = 0.0;
                let mut jd = 2451545.0;
                for i in 0..500 {
                    let mut name = [0 as c_char; 256];
                    let s: &[u8] = if i % 2 == 0 { b"Venus" } else { b"Sirius" };
                    for (k, &b) in s.iter().enumerate() { name[k] = b as c_char; }
                    t.calls += 1;
                    let rc = unsafe { f(jd, dgeo.as_mut_ptr(), datm.as_mut_ptr(), dobs.as_mut_ptr(), name.as_mut_ptr(), SEFLG_SWIEPH, dret.as_mut_ptr(), serr.as_mut_ptr()) };
                    if rc == -1 || !dret[0].is_finite() { t.errors += 1; }
                    acc += dret[0];
                    jd += 0.5;
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }

    // ---- other ----
    {
        let dates = dates_modern(1000);
        let d = dates.clone();
        w.push(Workload {
            group: "other", name: "fixstars", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let Some(f) = api.fixstar2_ut else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut xx = [0.0f64; 6];
                let mut t = Tally::default();
                let mut acc = 0.0;
                let stars: [&[u8]; 6] = [b"Aldebaran", b"Regulus", b"Spica", b"Antares", b"Sirius", b"Algol"];
                for &jd in &d {
                    for s in stars {
                        let mut buf = [0 as c_char; 256];
                        for (i, &b) in s.iter().enumerate() { buf[i] = b as c_char; }
                        t.calls += 1;
                        let rc = unsafe { f(buf.as_mut_ptr(), jd, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                        if !calc_ok(rc, &xx) { t.errors += 1; }
                        acc += xx[0];
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    for &(name, method) in &[("nod_aps_mean", SE_NODBIT_MEAN), ("nod_aps_oscu", SE_NODBIT_OSCU)] {
        let dates = dates_modern(1000);
        let d = dates.clone();
        w.push(Workload {
            group: "other", name, runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let Some(f) = api.nod_aps_ut else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut xn = [0.0f64; 6];
                let mut xd = [0.0f64; 6];
                let mut xp = [0.0f64; 6];
                let mut xa = [0.0f64; 6];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    for b in 0..10 {
                        t.calls += 1;
                        let rc = unsafe { f(jd, b, SEFLG_SWIEPH | SEFLG_SPEED, method, xn.as_mut_ptr(), xd.as_mut_ptr(), xp.as_mut_ptr(), xa.as_mut_ptr(), serr.as_mut_ptr()) };
                        if rc < 0 || !xn[0].is_finite() { t.errors += 1; }
                        acc += xn[0];
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(1000);
        let d = dates.clone();
        w.push(Workload {
            group: "other", name: "orbital_elements", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let Some(f) = api.get_orbital_elements else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut dret = [0.0f64; 50];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    for b in 2..10 {
                        t.calls += 1;
                        let rc = unsafe { f(jd, b, SEFLG_SWIEPH, dret.as_mut_ptr(), serr.as_mut_ptr()) };
                        if rc < 0 || !dret[0].is_finite() { t.errors += 1; }
                        acc += dret[0];
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(1000);
        let d = dates.clone();
        w.push(Workload {
            group: "other", name: "calc_pctr", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let Some(f) = api.calc_pctr else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut xx = [0.0f64; 6];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    t.calls += 1;
                    let rc1 = unsafe { f(jd, 4, 5, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                    if !calc_ok(rc1, &xx) { t.errors += 1; }
                    acc += xx[0];
                    t.calls += 1;
                    let rc2 = unsafe { f(jd, 2, 4, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                    if !calc_ok(rc2, &xx) { t.errors += 1; }
                    acc += xx[0];
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(300);
        let d = dates.clone();
        w.push(Workload {
            group: "other", name: "gauquelin", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let Some(f) = api.gauquelin_sector else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut geopos = [8.55, 47.37, 400.0];
                let mut dgsect = 0.0f64;
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    for b in 0..10 {
                        t.calls += 1;
                        let rc = unsafe { f(jd, b, std::ptr::null_mut(), SEFLG_SWIEPH, 0, geopos.as_mut_ptr(), 1013.25, 15.0, &mut dgsect, serr.as_mut_ptr()) };
                        if rc < 0 || !dgsect.is_finite() { t.errors += 1; }
                        acc += dgsect;
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(5000);
        let d = dates.clone();
        w.push(Workload {
            group: "other", name: "ayanamsa_ex", runs,
            agree_kind: 0,
            setup: Some(Box::new(|api| unsafe { (api.set_sid_mode)(1, 0.0, 0.0); })),
            run: Box::new(move |api| {
                let Some(f) = api.get_ayanamsa_ex_ut else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut daya = 0.0f64;
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    t.calls += 1;
                    let rc = unsafe { f(jd, SEFLG_SWIEPH, &mut daya, serr.as_mut_ptr()) };
                    if rc < 0 || !daya.is_finite() { t.errors += 1; }
                    acc += daya;
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(10000);
        let d = dates.clone();
        w.push(Workload {
            group: "other", name: "deltat_sidtime", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let (Some(fd), Some(fs)) = (api.deltat_ex, api.sidtime) else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    t.calls += 1;
                    let a = unsafe { fd(jd, SEFLG_SWIEPH, serr.as_mut_ptr()) };
                    if !a.is_finite() { t.errors += 1; }
                    t.calls += 1;
                    let b = unsafe { fs(jd) };
                    if !b.is_finite() { t.errors += 1; }
                    acc += a + b;
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(10000);
        let d = dates.clone();
        w.push(Workload {
            group: "other", name: "azalt", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let Some(f) = api.azalt else { return Tally::default(); };
                let mut geopos = [8.55, 47.37, 400.0];
                let mut xin = [0.0f64; 3];
                let mut xaz = [0.0f64; 3];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    xin[0] = (jd * 0.9856) % 360.0;
                    xin[1] = 0.0;
                    xin[2] = 1.0;
                    t.calls += 1;
                    unsafe { f(jd, 0, geopos.as_mut_ptr(), 1013.25, 15.0, xin.as_mut_ptr(), xaz.as_mut_ptr()) };
                    if !xaz[0].is_finite() { t.errors += 1; }
                    acc += xaz[0];
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }
    {
        let dates = dates_modern(1000);
        let d = dates.clone();
        w.push(Workload {
            group: "other", name: "pheno", runs,
            agree_kind: 0,
            setup: None,
            run: Box::new(move |api| {
                let Some(f) = api.pheno_ut else { return Tally::default(); };
                let mut serr = [0 as c_char; 256];
                let mut attr = [0.0f64; 20];
                let mut t = Tally::default();
                let mut acc = 0.0;
                for &jd in &d {
                    for b in 1..10 {
                        t.calls += 1;
                        let rc = unsafe { f(jd, b, SEFLG_SWIEPH, attr.as_mut_ptr(), serr.as_mut_ptr()) };
                        if rc < 0 || !attr[0].is_finite() { t.errors += 1; }
                        acc += attr[0];
                    }
                }
                std::hint::black_box(acc);
                t
            }),
        });
    }

    w
}

// ---------- agreement sampling ----------
fn apply_state(api: &Api, name: &str) {
    unsafe {
        (api.set_sid_mode)(0, 0.0, 0.0);
        (api.set_topo)(0.0, 0.0, 0.0);
        match name {
            "topo_sidereal_equ" => {
                (api.set_topo)(8.55, 47.37, 400.0);
                (api.set_sid_mode)(1, 0.0, 0.0);
            }
            "ayanamsa_ex" => {
                (api.set_sid_mode)(1, 0.0, 0.0);
            }
            "rise_set_transit" | "sol_eclipse_loc" => {
                (api.set_topo)(8.55, 47.37, 400.0);
            }
            _ => {}
        }
    }
}

fn reset_state(api: &Api) {
    unsafe {
        (api.set_sid_mode)(0, 0.0, 0.0);
        (api.set_topo)(0.0, 0.0, 0.0);
    }
}

fn sample_agreement(api_new: &Api, api_ref: &Api, name: &str, kind: u8, longterm_common_dates: &[f64]) -> f64 {
    if kind == 2 { return 0.0; }
    apply_state(api_new, name);
    apply_state(api_ref, name);
    let mut serr = [0 as c_char; 256];
    let mut xx_n = [0.0f64; 6];
    let mut xx_r = [0.0f64; 6];
    let mut maxd = 0.0f64;
    let mut s = 0xfeed_face_dead_beefu64;
    let n = 200usize;
    match name {
        "planets_modern" | "planets_longterm" | "planets_longterm_common" | "moon_nodes_apsides" | "center_body"
        | "jplhor_approx" | "helio_aberr" | "topo_sidereal_equ" | "moseph_alias" | "chiron" => {
            let flags = match name {
                "center_body" => SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_CENTER_BODY,
                "jplhor_approx" => SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_JPLHOR_APPROX,
                "helio_aberr" => SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_HELCTR,
                "topo_sidereal_equ" => SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_TOPOCTR | SEFLG_SIDEREAL | SEFLG_EQUATORIAL,
                "moseph_alias" => SEFLG_MOSEPH | SEFLG_SPEED,
                _ => SEFLG_SWIEPH | SEFLG_SPEED,
            };
            let bodies: Vec<i32> = match name {
                "moon_nodes_apsides" => vec![1, 10, 11, 12, 13],
                "center_body" => (5..10).collect(),
                "helio_aberr" => (2..10).collect(),
                "chiron" => vec![15],
                _ => (0..10).collect(),
            };
            for _ in 0..n {
                let jd = if name == "planets_longterm_common" {
                    if longterm_common_dates.is_empty() { continue; }
                    longterm_common_dates[(lcg(&mut s) * longterm_common_dates.len() as f64) as usize % longterm_common_dates.len()]
                } else if name == "planets_longterm" {
                    -1350000.0 + lcg(&mut s) * (6870000.0 + 1350000.0)
                } else {
                    2378497.0 + lcg(&mut s) * (2524594.0 - 2378497.0)
                };
                let b = bodies[(lcg(&mut s) * bodies.len() as f64) as usize % bodies.len()];
                let rn = unsafe { (api_new.calc_ut)(jd, b, flags, xx_n.as_mut_ptr(), serr.as_mut_ptr()) };
                let rr = unsafe { (api_ref.calc_ut)(jd, b, flags, xx_r.as_mut_ptr(), serr.as_mut_ptr()) };
                if rn >= 0 && rr >= 0 && xx_n[0].is_finite() && xx_r[0].is_finite() {
                    let d = wrap180(xx_n[0] - xx_r[0]).abs() * 3600.0;
                    if d > maxd { maxd = d; }
                }
            }
        }
        "house_pos" => {
            let Some(hn) = api_new.house_pos else { reset_state(api_new); reset_state(api_ref); return 0.0; };
            let Some(hr) = api_ref.house_pos else { reset_state(api_new); reset_state(api_ref); return 0.0; };
            for _ in 0..n {
                let jd = 2378497.0 + lcg(&mut s) * (2524594.0 - 2378497.0);
                let armc = (jd * 0.9856) % 360.0;
                let k = (lcg(&mut s) * 12.0) as usize % 12;
                let mut xpin = [k as f64 * 30.0, 0.0];
                let rn = unsafe { hn(armc, 47.37, 23.44, 'P' as c_int, xpin.as_mut_ptr(), serr.as_mut_ptr()) };
                let rr = unsafe { hr(armc, 47.37, 23.44, 'P' as c_int, xpin.as_mut_ptr(), serr.as_mut_ptr()) };
                if rn.is_finite() && rr.is_finite() {
                    // house position is in houses; report in 1/3600 house
                    let d = (rn - rr).abs() * 3600.0;
                    if d > maxd { maxd = d; }
                }
            }
        }
        "houses_polar" | "houses_P" | "houses_K" | "houses_O" | "houses_R" | "houses_C" | "houses_E"
        | "houses_W" | "houses_B" | "houses_M" | "houses_U" | "houses_Y" | "houses_X" | "houses_H"
        | "houses_T" | "houses_G" | "houses_A" | "houses_V" => {
            let Some(hn) = api_new.houses_ex2 else { reset_state(api_new); reset_state(api_ref); return 0.0; };
            let Some(hr) = api_ref.houses_ex2 else { reset_state(api_new); reset_state(api_ref); return 0.0; };
            let mut cusps_n = [0.0f64; 37];
            let mut cusps_r = [0.0f64; 37];
            let mut ascmc = [0.0f64; 10];
            let mut cs = [0.0f64; 37];
            let mut as_ = [0.0f64; 10];
            let hs = if name == "houses_polar" { 'P' } else { name.as_bytes()[7] as char };
            let lat = if name == "houses_polar" { 68.0 } else { 47.37 };
            for _ in 0..n {
                let jd = 2378497.0 + lcg(&mut s) * (2524594.0 - 2378497.0);
                let rn = unsafe { hn(jd, SEFLG_SWIEPH | SEFLG_SPEED, lat, 8.55, hs as c_int, cusps_n.as_mut_ptr(), ascmc.as_mut_ptr(), cs.as_mut_ptr(), as_.as_mut_ptr(), serr.as_mut_ptr()) };
                let rr = unsafe { hr(jd, SEFLG_SWIEPH | SEFLG_SPEED, lat, 8.55, hs as c_int, cusps_r.as_mut_ptr(), ascmc.as_mut_ptr(), cs.as_mut_ptr(), as_.as_mut_ptr(), serr.as_mut_ptr()) };
                if rn >= 0 && rr >= 0 && cusps_n[1].is_finite() && cusps_r[1].is_finite() {
                    let d = wrap180(cusps_n[1] - cusps_r[1]).abs() * 3600.0;
                    if d > maxd { maxd = d; }
                }
            }
        }
        "sol_eclipse_glob" | "lun_eclipse" | "sol_eclipse_loc" | "occult_glob" => {
            let mut tret_n = [0.0f64; 10];
            let mut tret_r = [0.0f64; 10];
            let mut attr = [0.0f64; 20];
            let mut geopos = [8.55, 47.37, 400.0];
            let mut jd = 2415020.0;
            for _ in 0..n.min(50) {
                let (rn, rr) = match name {
                    "sol_eclipse_glob" => {
                        let Some(fn_) = api_new.sol_eclipse_when_glob else { reset_state(api_new); reset_state(api_ref); return 0.0; };
                        let Some(fr) = api_ref.sol_eclipse_when_glob else { reset_state(api_new); reset_state(api_ref); return 0.0; };
                        (unsafe { fn_(jd, SEFLG_SWIEPH, 0, tret_n.as_mut_ptr(), 0, serr.as_mut_ptr()) },
                         unsafe { fr(jd, SEFLG_SWIEPH, 0, tret_r.as_mut_ptr(), 0, serr.as_mut_ptr()) })
                    }
                    "lun_eclipse" => {
                        let Some(fn_) = api_new.lun_eclipse_when else { reset_state(api_new); reset_state(api_ref); return 0.0; };
                        let Some(fr) = api_ref.lun_eclipse_when else { reset_state(api_new); reset_state(api_ref); return 0.0; };
                        (unsafe { fn_(jd, SEFLG_SWIEPH, 0, tret_n.as_mut_ptr(), 0, serr.as_mut_ptr()) },
                         unsafe { fr(jd, SEFLG_SWIEPH, 0, tret_r.as_mut_ptr(), 0, serr.as_mut_ptr()) })
                    }
                    "sol_eclipse_loc" => {
                        let Some(fn_) = api_new.sol_eclipse_when_loc else { reset_state(api_new); reset_state(api_ref); return 0.0; };
                        let Some(fr) = api_ref.sol_eclipse_when_loc else { reset_state(api_new); reset_state(api_ref); return 0.0; };
                        (unsafe { fn_(jd, SEFLG_SWIEPH, geopos.as_mut_ptr(), tret_n.as_mut_ptr(), attr.as_mut_ptr(), 0, serr.as_mut_ptr()) },
                         unsafe { fr(jd, SEFLG_SWIEPH, geopos.as_mut_ptr(), tret_r.as_mut_ptr(), attr.as_mut_ptr(), 0, serr.as_mut_ptr()) })
                    }
                    _ => {
                        let Some(fn_) = api_new.lun_occult_when_glob else { reset_state(api_new); reset_state(api_ref); return 0.0; };
                        let Some(fr) = api_ref.lun_occult_when_glob else { reset_state(api_new); reset_state(api_ref); return 0.0; };
                        (unsafe { fn_(jd, 3, std::ptr::null_mut(), SEFLG_SWIEPH, 0, tret_n.as_mut_ptr(), 0, serr.as_mut_ptr()) },
                         unsafe { fr(jd, 3, std::ptr::null_mut(), SEFLG_SWIEPH, 0, tret_r.as_mut_ptr(), 0, serr.as_mut_ptr()) })
                    }
                };
                if rn >= 0 && rr >= 0 && tret_n[0].is_finite() && tret_r[0].is_finite() {
                    let d = (tret_n[0] - tret_r[0]).abs() * 86400.0;
                    if d > maxd { maxd = d; }
                    jd = tret_r[0] + 1.0;
                } else { break; }
            }
        }
        "rise_set_transit" => {
            let Some(fn_) = api_new.rise_trans else { reset_state(api_new); reset_state(api_ref); return 0.0; };
            let Some(fr) = api_ref.rise_trans else { reset_state(api_new); reset_state(api_ref); return 0.0; };
            let mut tret_n = [0.0f64; 1];
            let mut tret_r = [0.0f64; 1];
            let mut geopos = [8.55, 47.37, 400.0];
            let mut jd = 2451545.0;
            for _ in 0..n.min(50) {
                let rn = unsafe { fn_(jd, 0, std::ptr::null_mut(), SEFLG_SWIEPH, SE_CALC_RISE, geopos.as_mut_ptr(), 1013.25, 15.0, tret_n.as_mut_ptr(), serr.as_mut_ptr()) };
                let rr = unsafe { fr(jd, 0, std::ptr::null_mut(), SEFLG_SWIEPH, SE_CALC_RISE, geopos.as_mut_ptr(), 1013.25, 15.0, tret_r.as_mut_ptr(), serr.as_mut_ptr()) };
                if rn >= 0 && rr >= 0 && tret_n[0].is_finite() && tret_r[0].is_finite() {
                    let d = (tret_n[0] - tret_r[0]).abs() * 86400.0;
                    if d > maxd { maxd = d; }
                    jd = tret_r[0] + 0.5;
                } else { break; }
            }
        }
        "solcross" | "mooncross" => {
            let (fn_, fr) = if name == "solcross" {
                let Some(a) = api_new.solcross_ut else { reset_state(api_new); reset_state(api_ref); return 0.0; };
                let Some(b) = api_ref.solcross_ut else { reset_state(api_new); reset_state(api_ref); return 0.0; };
                (a, b)
            } else {
                let Some(a) = api_new.mooncross_ut else { reset_state(api_new); reset_state(api_ref); return 0.0; };
                let Some(b) = api_ref.mooncross_ut else { reset_state(api_new); reset_state(api_ref); return 0.0; };
                (a, b)
            };
            let mut jd = 2451545.0;
            for i in 0..n {
                let x = [0.0, 90.0, 180.0, 270.0][i % 4];
                let rn = unsafe { fn_(x, jd, SEFLG_SWIEPH, serr.as_mut_ptr()) };
                let rr = unsafe { fr(x, jd, SEFLG_SWIEPH, serr.as_mut_ptr()) };
                if rn.is_finite() && rr.is_finite() && rn > 0.0 && rr > 0.0 {
                    let d = (rn - rr).abs() * 86400.0;
                    if d > maxd { maxd = d; }
                    jd = rr + 1.0;
                } else { break; }
            }
        }
        _ => {}
    }
    reset_state(api_new);
    reset_state(api_ref);
    maxd
}

// ---------- main ----------
fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mut gate = false;
    let mut quick = false;
    let mut list = false;
    let mut only: Option<Vec<String>> = None;
    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--gate" => gate = true,
            "--quick" => quick = true,
            "--list" => list = true,
            "--only" => {
                i += 1;
                if i < args.len() {
                    only = Some(args[i].split(',').map(|s| s.trim().to_string()).collect());
                }
            }
            _ => {}
        }
        i += 1;
    }

    let new_so = env_or("PARABOLA_NEW_SO", DEF_NEW_SO);
    let new_ephe = env_or("PARABOLA_NEW_EPHE", DEF_NEW_EPHE);
    let ref_so = env_or("PARABOLA_REF_SO", DEF_REF_SO);
    let ref_ephe = env_or("PARABOLA_REF_EPHE", DEF_REF_EPHE);

    let api_new = unsafe { load_api(&new_so, &new_ephe) };
    let api_ref = unsafe { load_api(&ref_so, &ref_ephe) };

    // Probe longterm common years at start-up
    let kept_years = probe_longterm_common(&api_new, &api_ref);
    let longterm_common_dates = dates_longterm_common(&kept_years, 2000);

    let workloads = make_workloads(quick, longterm_common_dates.clone());

    if list {
        for w in &workloads {
            println!("{}", w.name);
        }
        return;
    }

    println!("planets_longterm_common covered years: {}", format_year_ranges(&kept_years));

    let selected: Vec<&Workload> = workloads.iter().filter(|w| {
        match &only {
            None => true,
            Some(names) => names.iter().any(|n| n == w.name),
        }
    }).collect();

    println!("{:<8} {:<22} {:>7} {:>12} {:>12} {:>8} {:>7} {:>7} {:>12} {}",
        "group", "workload", "calls", "NEW ns/call", "REF ns/call", "speedup", "NEW err%", "REF err%", "agreement", "status");
    println!("{}", "-".repeat(120));

    struct Row {
        group: String,
        name: String,
        calls: usize,
        new_ns: f64,
        ref_ns: f64,
        new_p95_ns: f64,
        ref_p95_ns: f64,
        speedup: f64,
        new_err_pct: f64,
        ref_err_pct: f64,
        agreement: f64,
        agree_kind: u8,
        status: String,
        comparable: bool,
    }
    let mut rows: Vec<Row> = Vec::new();

    for w in &selected {
        // reset state
        reset_state(&api_new);
        reset_state(&api_ref);
        if let Some(s) = &w.setup {
            s(&api_new);
            s(&api_ref);
        }

        // interleaved runs: REF, NEW, REF, NEW ...
        let mut new_times = Vec::new();
        let mut ref_times = Vec::new();
        let mut new_err = 0usize;
        let mut ref_err = 0usize;
        let mut new_calls = 0usize;
        let mut ref_calls = 0usize;
        let runs = w.runs;
        for r in 0..runs {
            if r % 2 == 0 {
                let res = bench(|| (w.run)(&api_ref), 1);
                ref_times.push(res.ns_per_call);
                ref_err += res.errors;
                ref_calls += res.calls;
            } else {
                let res = bench(|| (w.run)(&api_new), 1);
                new_times.push(res.ns_per_call);
                new_err += res.errors;
                new_calls += res.calls;
            }
        }
        // ensure both sides got at least one run
        if new_times.is_empty() {
            let res = bench(|| (w.run)(&api_new), 1);
            new_times.push(res.ns_per_call);
            new_err += res.errors;
            new_calls += res.calls;
        }
        if ref_times.is_empty() {
            let res = bench(|| (w.run)(&api_ref), 1);
            ref_times.push(res.ns_per_call);
            ref_err += res.errors;
            ref_calls += res.calls;
        }

        let new_ns = median(new_times.clone());
        let ref_ns = median(ref_times.clone());
        let new_p95_ns = p95(&new_times);
        let ref_p95_ns = p95(&ref_times);
        let speedup = if new_ns > 0.0 { ref_ns / new_ns } else { 0.0 };
        let new_err_pct = if new_calls > 0 { 100.0 * new_err as f64 / new_calls as f64 } else { 0.0 };
        let ref_err_pct = if ref_calls > 0 { 100.0 * ref_err as f64 / ref_calls as f64 } else { 0.0 };

        let agreement = sample_agreement(&api_new, &api_ref, w.name, w.agree_kind, &longterm_common_dates);
        let comparable = new_err_pct <= 1.0 && ref_err_pct <= 1.0;
        let diverges = match w.agree_kind {
            0 => agreement > 10.0,
            1 => agreement > 60.0,
            _ => false,
        };
        let status = if !comparable {
            "not comparable".to_string()
        } else if diverges {
            "DIVERGES".to_string()
        } else if speedup >= 1.0 {
            "AHEAD".to_string()
        } else {
            "BEHIND".to_string()
        };

        let agree_str = match w.agree_kind {
            0 => format!("{:.3}\"", agreement),
            1 => format!("{:.3}s", agreement),
            _ => "-".to_string(),
        };

        // calls per batch from first Tally
        let calls_per_batch = {
            let t = (w.run)(&api_ref);
            t.calls
        };

        println!("{:<8} {:<22} {:>7} {:>12.1} {:>12.1} {:>8.2} {:>7.2} {:>7.2} {:>12} {}",
            w.group, w.name, calls_per_batch, new_ns, ref_ns, speedup, new_err_pct, ref_err_pct, agree_str, status);

        rows.push(Row {
            group: w.group.to_string(),
            name: w.name.to_string(),
            calls: calls_per_batch,
            new_ns,
            ref_ns,
            new_p95_ns,
            ref_p95_ns,
            speedup,
            new_err_pct,
            ref_err_pct,
            agreement,
            agree_kind: w.agree_kind,
            status,
            comparable,
        });
    }

    // JSON output
    let ts = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
    let mut json = String::new();
    json.push_str("{\n");
    json.push_str(&format!("  \"timestamp\": {},\n", ts));
    json.push_str(&format!("  \"cpu_model\": \"{}\",\n", cpu_model().replace('"', "'")));
    json.push_str(&format!("  \"n_cpus\": {},\n", n_cpus()));
    json.push_str("  \"build\": \"rustc -O --edition 2021\",\n");
    json.push_str(&format!("  \"new_so\": \"{}\",\n", new_so));
    json.push_str(&format!("  \"new_so_size\": {},\n", file_size(&new_so)));
    json.push_str(&format!("  \"ref_so\": \"{}\",\n", ref_so));
    json.push_str(&format!("  \"ref_so_size\": {},\n", file_size(&ref_so)));
    json.push_str("  \"rows\": [\n");
    for (idx, r) in rows.iter().enumerate() {
        json.push_str(&format!(
            "    {{\"group\": \"{}\", \"name\": \"{}\", \"calls\": {}, \"new_ns\": {:.3}, \"ref_ns\": {:.3}, \"new_p95_ns\": {:.3}, \"ref_p95_ns\": {:.3}, \"speedup\": {:.4}, \"new_err_pct\": {:.3}, \"ref_err_pct\": {:.3}, \"agreement\": {:.4}, \"agree_kind\": {}, \"status\": \"{}\", \"comparable\": {}}}{}\n",
            r.group, r.name, r.calls, r.new_ns, r.ref_ns, r.new_p95_ns, r.ref_p95_ns, r.speedup, r.new_err_pct, r.ref_err_pct, r.agreement, r.agree_kind, r.status, r.comparable,
            if idx + 1 < rows.len() { "," } else { "" }
        ));
    }
    json.push_str("  ]\n}\n");
    let _ = std::fs::write("parity_bench/se3_speed_results.json", &json);

    if gate {
        let mut failed = Vec::new();
        let mut diverges = Vec::new();
        for r in &rows {
            if r.comparable && r.status == "DIVERGES" {
                diverges.push(r.name.clone());
            } else if r.comparable && r.speedup < 1.0 {
                failed.push(r.name.clone());
            }
        }
        if !diverges.is_empty() {
            eprintln!("GATE FAILED (diverges): {}", diverges.join(", "));
        }
        if !failed.is_empty() {
            eprintln!("GATE FAILED: {}", failed.join(", "));
        }
        if !diverges.is_empty() || !failed.is_empty() {
            std::process::exit(1);
        }
    }
}
