//! Clean-Room LaminarOne vs Old Laminar/legacy engine & NASA JPL Horizons Parity + Benchmark Suite
//! Build: rustc -O --edition 2021 parity_bench.rs -ldl -o parity_bench

use std::collections::BTreeMap;
use std::ffi::{CStr, CString};
use std::fs;
use std::os::raw::{c_char, c_int, c_void};
use std::process::Command;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Instant;

const RTLD_NOW: c_int = 0x2;
const RTLD_LOCAL: c_int = 0x0;

const SEFLG_SWIEPH: c_int = 2;
const SEFLG_MOSEPH: c_int = 4;
const SEFLG_HELCTR: c_int = 8;
const SEFLG_TRUEPOS: c_int = 16;
const SEFLG_J2000: c_int = 32;
const SEFLG_NONUT: c_int = 64;
const SEFLG_SPEED: c_int = 256;
const SEFLG_NOGDEFL: c_int = 512;
const SEFLG_NOABERR: c_int = 1024;
const SEFLG_ASTROMETRIC: c_int = SEFLG_NOABERR | SEFLG_NOGDEFL;
const SEFLG_EQUATORIAL: c_int = 2048;
const SEFLG_XYZ: c_int = 4096;
const SEFLG_RADIANS: c_int = 8192;
const SEFLG_BARYCTR: c_int = 16384;
const SEFLG_TOPOCTR: c_int = 32768;
const SEFLG_SIDEREAL: c_int = 65536;
const SEFLG_ICRS: c_int = 131_072;

const SE_ECL2HOR: c_int = 0;
const SE_EQU2HOR: c_int = 1;
const SE_CALC_RISE: c_int = 1;
const SE_CALC_SET: c_int = 2;
const SE_CALC_MTRANSIT: c_int = 4;
const SE_CALC_ITRANSIT: c_int = 8;
const SE_NODBIT_MEAN: c_int = 1;
const SE_NODBIT_OSCU: c_int = 2;

const RAD2DEG: f64 = 180.0 / std::f64::consts::PI;
const DEG2RAD: f64 = std::f64::consts::PI / 180.0;

const NEW_SO: &str = "/home/lr1029/dev/parabola_ui_flutter/experimental_cleanroom_core/target/release/liblaminar_one.so";
const NEW_EPHE: &str = "/home/lr1029/dev/parabola_ui_flutter/experimental_cleanroom_core/core/LaminarOne/ephe";
// OLD = upstream Swiss Ephemeris, fetched and built unmodified by
// scripts/fetch_reference_swisseph.sh (gitignored; black-box swe_* ABI only).
const OLD_SO: &str = "/home/lr1029/dev/parabola_ui_flutter/experimental_cleanroom_core/parity_bench/reference/libswe_reference.so";
const OLD_EPHE: &str = "/home/lr1029/dev/parabola_ui_flutter/experimental_cleanroom_core/parity_bench/reference/swisseph/ephe";
const BENCH_DIR: &str = "/home/lr1029/dev/parabola_ui_flutter/experimental_cleanroom_core/parity_bench";
const CLI_BIN: &str = "/home/lr1029/dev/parabola_ui_flutter/experimental_cleanroom_core/target/release/parabola";

#[link(name = "dl")]
unsafe extern "C" {
    fn dlopen(filename: *const c_char, flags: c_int) -> *mut c_void;
    fn dlsym(handle: *mut c_void, symbol: *const c_char) -> *mut c_void;
    fn dlerror() -> *const c_char;
}

type FnSetPath = unsafe extern "C" fn(*const c_char);
type FnSetTopo = unsafe extern "C" fn(f64, f64, f64);
type FnSetSidMode = unsafe extern "C" fn(c_int, f64, f64);
type FnCalc = unsafe extern "C" fn(f64, c_int, c_int, *mut f64, *mut c_char) -> c_int;
type FnHousesEx2 = unsafe extern "C" fn(
    f64, c_int, f64, f64, c_int, *mut f64, *mut f64, *mut f64, *mut f64, *mut c_char,
) -> c_int;
type FnDeltatEx = unsafe extern "C" fn(f64, c_int, *mut c_char) -> f64;
type FnSidtime = unsafe extern "C" fn(f64) -> f64;
type FnPhenoUt = unsafe extern "C" fn(f64, c_int, c_int, *mut f64, *mut c_char) -> c_int;
type FnNodApsUt = unsafe extern "C" fn(
    f64, c_int, c_int, c_int, *mut f64, *mut f64, *mut f64, *mut f64, *mut c_char,
) -> c_int;
type FnFixstar2Ut = unsafe extern "C" fn(*mut c_char, f64, c_int, *mut f64, *mut c_char) -> c_int;
type FnEclipseWhen = unsafe extern "C" fn(f64, c_int, c_int, *mut f64, c_int, *mut c_char) -> c_int;
type FnRiseTrans = unsafe extern "C" fn(
    f64, c_int, *const c_char, c_int, c_int, *const f64, f64, f64, *mut f64, *mut c_char,
) -> c_int;
type FnAzalt = unsafe extern "C" fn(f64, c_int, *const f64, f64, f64, *const f64, *mut f64);
type FnGetAyanamsaExUt = unsafe extern "C" fn(f64, c_int, *mut f64, *mut c_char) -> c_int;
type FnAst300Count = unsafe extern "C" fn() -> u32;
type FnAst300Meta = unsafe extern "C" fn(
    u32, *mut u32, *mut u32, *mut f64, *mut f64, *mut u16, *mut u8, *mut c_char, usize,
) -> c_int;
type FnCacheClear = unsafe extern "C" fn();

struct EpheApi {
    label: &'static str,
    swe_set_ephe_path: FnSetPath,
    swe_set_topo: FnSetTopo,
    swe_set_sid_mode: FnSetSidMode,
    swe_calc: FnCalc,
    swe_calc_ut: FnCalc,
    swe_houses_ex2: FnHousesEx2,
    swe_deltat_ex: FnDeltatEx,
    swe_sidtime: FnSidtime,
    swe_pheno_ut: FnPhenoUt,
    swe_nod_aps_ut: FnNodApsUt,
    swe_fixstar2_ut: FnFixstar2Ut,
    swe_sol_eclipse_when_glob: FnEclipseWhen,
    swe_lun_eclipse_when: FnEclipseWhen,
    swe_rise_trans: FnRiseTrans,
    swe_azalt: FnAzalt,
    swe_get_ayanamsa_ex_ut: FnGetAyanamsaExUt,
    swi_ast300_count: FnAst300Count,
    swi_ast300_entry_meta: FnAst300Meta,
    swe_cache_clear: FnCacheClear,
}

unsafe fn load_sym<T: Copy>(handle: *mut c_void, name: &str) -> T {
    let cname = CString::new(name).unwrap();
    let ptr = unsafe { dlsym(handle, cname.as_ptr()) };
    if ptr.is_null() {
        let err = unsafe { dlerror() };
        let msg = if err.is_null() {
            "unknown error".to_string()
        } else {
            unsafe { CStr::from_ptr(err) }.to_string_lossy().into_owned()
        };
        panic!("dlsym({name}) failed: {msg}");
    }
    assert_eq!(std::mem::size_of::<T>(), std::mem::size_of::<*mut c_void>());
    unsafe { std::mem::transmute_copy::<*mut c_void, T>(&ptr) }
}

/// Like [`load_sym`] but tolerates a missing export (Laminar-only helpers).
unsafe fn load_sym_or<T: Copy>(handle: *mut c_void, name: &str, fallback: T) -> T {
    let cname = CString::new(name).unwrap();
    let ptr = unsafe { dlsym(handle, cname.as_ptr()) };
    if ptr.is_null() {
        return fallback;
    }
    assert_eq!(std::mem::size_of::<T>(), std::mem::size_of::<*mut c_void>());
    unsafe { std::mem::transmute_copy::<*mut c_void, T>(&ptr) }
}

unsafe extern "C" fn no_cache_clear() {}
unsafe extern "C" fn no_ast300_count() -> u32 {
    0
}
unsafe extern "C" fn no_ast300_meta(
    _: u32, _: *mut u32, _: *mut u32, _: *mut f64, _: *mut f64, _: *mut u16, _: *mut u8,
    _: *mut c_char, _: usize,
) -> c_int {
    -1
}

impl EpheApi {
    fn load(label: &'static str, so_path: &str, ephe_path: &str) -> Self {
        let c_so = CString::new(so_path).unwrap();
        let handle = unsafe { dlopen(c_so.as_ptr(), RTLD_NOW | RTLD_LOCAL) };
        if handle.is_null() {
            let err = unsafe { dlerror() };
            let msg = if err.is_null() {
                "unknown error".to_string()
            } else {
                unsafe { CStr::from_ptr(err) }.to_string_lossy().into_owned()
            };
            panic!("dlopen({so_path}) failed: {msg}");
        }
        unsafe {
            let api = Self {
                label,
                swe_set_ephe_path: load_sym(handle, "swe_set_ephe_path"),
                swe_set_topo: load_sym(handle, "swe_set_topo"),
                swe_set_sid_mode: load_sym(handle, "swe_set_sid_mode"),
                swe_calc: load_sym(handle, "swe_calc"),
                swe_calc_ut: load_sym(handle, "swe_calc_ut"),
                swe_houses_ex2: load_sym(handle, "swe_houses_ex2"),
                swe_deltat_ex: load_sym(handle, "swe_deltat_ex"),
                swe_sidtime: load_sym(handle, "swe_sidtime"),
                swe_pheno_ut: load_sym(handle, "swe_pheno_ut"),
                swe_nod_aps_ut: load_sym(handle, "swe_nod_aps_ut"),
                swe_fixstar2_ut: load_sym(handle, "swe_fixstar2_ut"),
                swe_sol_eclipse_when_glob: load_sym(handle, "swe_sol_eclipse_when_glob"),
                swe_lun_eclipse_when: load_sym(handle, "swe_lun_eclipse_when"),
                swe_rise_trans: load_sym(handle, "swe_rise_trans"),
                swe_azalt: load_sym(handle, "swe_azalt"),
                swe_get_ayanamsa_ex_ut: load_sym(handle, "swe_get_ayanamsa_ex_ut"),
                swi_ast300_count: load_sym_or(handle, "swi_ast300_count", no_ast300_count as FnAst300Count),
                swi_ast300_entry_meta: load_sym_or(handle, "swi_ast300_entry_meta", no_ast300_meta as FnAst300Meta),
                swe_cache_clear: load_sym_or(handle, "swe_cache_clear", no_cache_clear as FnCacheClear),
            };
            let c_ephe = CString::new(ephe_path).unwrap();
            (api.swe_set_ephe_path)(c_ephe.as_ptr());
            api
        }
    }
}

unsafe impl Send for EpheApi {}
unsafe impl Sync for EpheApi {}

fn wrap_signed_deg(d: f64) -> f64 {
    let mut x = d.rem_euclid(360.0);
    if x > 180.0 {
        x -= 360.0;
    }
    x
}

/// Spherical angular separation in arcseconds (numerically exact for small angles).
fn sph_sep_arcsec(lon1_deg: f64, lat1_deg: f64, lon2_deg: f64, lat2_deg: f64) -> f64 {
    let dl = wrap_signed_deg(lon1_deg - lon2_deg) * DEG2RAD;
    let db = (lat1_deg - lat2_deg) * DEG2RAD;
    let b1 = lat1_deg * DEG2RAD;
    let b2 = lat2_deg * DEG2RAD;
    let s1 = (0.5 * db).sin();
    let s2 = (0.5 * dl).sin();
    let h = (s1 * s1 + b1.cos() * b2.cos() * s2 * s2).clamp(0.0, 1.0);
    2.0 * h.sqrt().asin() * RAD2DEG * 3600.0
}

#[derive(Clone, Debug, Default)]
struct Stats {
    count: usize,
    mean: f64,
    rms: f64,
    median: f64,
    p95: f64,
    p99: f64,
    max: f64,
    max_label: String,
}

fn summarize(samples: &[(f64, String)]) -> Stats {
    if samples.is_empty() {
        return Stats::default();
    }
    let mut vals: Vec<(f64, &str)> = samples
        .iter()
        .filter(|(v, _)| v.is_finite())
        .map(|(v, l)| (*v, l.as_str()))
        .collect();
    if vals.is_empty() {
        return Stats::default();
    }
    vals.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
    let n = vals.len();
    let sum: f64 = vals.iter().map(|x| x.0).sum();
    let sum2: f64 = vals.iter().map(|x| x.0 * x.0).sum();
    let pct = |p: f64| -> f64 {
        let idx = ((n as f64 - 1.0) * p).round() as usize;
        vals[idx.min(n - 1)].0
    };
    let max_item = vals.last().unwrap();
    Stats {
        count: n,
        mean: sum / n as f64,
        rms: (sum2 / n as f64).sqrt(),
        median: if n % 2 == 1 { vals[n / 2].0 } else { 0.5 * (vals[n / 2 - 1].0 + vals[n / 2].0) },
        p95: pct(0.95),
        p99: pct(0.99),
        max: max_item.0,
        max_label: max_item.1.to_string(),
    }
}

fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 4);
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c => out.push(c),
        }
    }
    out
}

fn stats_to_json(st: &Stats) -> String {
    format!(
        "{{\"count\":{},\"mean\":{:.6e},\"rms\":{:.6e},\"median\":{:.6e},\"p95\":{:.6e},\"p99\":{:.6e},\"max\":{:.6e},\"max_label\":\"{}\"}}",
        st.count, st.mean, st.rms, st.median, st.p95, st.p99, st.max, json_escape(&st.max_label)
    )
}

fn calc_pos(api: &EpheApi, jd: f64, is_ut: bool, ipl: c_int, iflag: c_int) -> Result<[f64; 6], String> {
    let mut xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let rc = unsafe {
        if is_ut {
            (api.swe_calc_ut)(jd, ipl, iflag, xx.as_mut_ptr(), serr.as_mut_ptr())
        } else {
            (api.swe_calc)(jd, ipl, iflag, xx.as_mut_ptr(), serr.as_mut_ptr())
        }
    };
    if rc < 0 {
        let msg = unsafe { CStr::from_ptr(serr.as_ptr()) }.to_string_lossy().into_owned();
        Err(format!("{} rc={rc}: {msg}", api.label))
    } else {
        Ok(xx)
    }
}

fn read_vm_hwm_kib() -> u64 {
    let Ok(s) = fs::read_to_string("/proc/self/status") else { return 0 };
    for line in s.lines() {
        if let Some(rest) = line.strip_prefix("VmHWM:") {
            let num: String = rest.chars().filter(|c| c.is_ascii_digit()).collect();
            return num.parse::<u64>().unwrap_or(0);
        }
    }
    0
}

#[derive(Clone)]
struct HorizonsRow {
    kind: String,
    time_type: String,
    body_id: c_int,
    name: String,
    jd: f64,
    site: String,
    lon: f64,
    lat: f64,
    alt_m: f64,
    ra_icrf: f64,
    dec_icrf: f64,
    ra_app: f64,
    dec_app: f64,
    dist_au: f64,
    obs_ec_lon: f64,
    obs_ec_lat: f64,
}

fn load_horizons_main() -> Vec<HorizonsRow> {
    let raw = fs::read_to_string(format!("{BENCH_DIR}/horizons_truth.tsv")).unwrap();
    let mut out = Vec::new();
    for line in raw.lines() {
        if line.trim().is_empty() {
            continue;
        }
        let c: Vec<&str> = line.split('\t').collect();
        out.push(HorizonsRow {
            kind: "GEO".into(),
            time_type: c[0].into(),
            body_id: c[1].parse().unwrap(),
            name: c[2].into(),
            jd: c[3].parse().unwrap(),
            site: "Geocenter".into(),
            lon: 0.0,
            lat: 0.0,
            alt_m: 0.0,
            ra_icrf: c[4].parse().unwrap(),
            dec_icrf: c[5].parse().unwrap(),
            ra_app: c[6].parse().unwrap(),
            dec_app: c[7].parse().unwrap(),
            dist_au: c[8].parse().unwrap(),
            obs_ec_lon: c[10].parse().unwrap(),
            obs_ec_lat: c[11].parse().unwrap(),
        });
    }
    out
}

fn load_horizons_edge() -> Vec<HorizonsRow> {
    let raw = fs::read_to_string(format!("{BENCH_DIR}/horizons_edge_truth.tsv")).unwrap();
    let mut out = Vec::new();
    for line in raw.lines() {
        if line.trim().is_empty() {
            continue;
        }
        let c: Vec<&str> = line.split('\t').collect();
        out.push(HorizonsRow {
            kind: c[0].into(),
            time_type: c[1].into(),
            body_id: c[2].parse().unwrap(),
            name: c[3].into(),
            jd: c[4].parse().unwrap(),
            site: c[5].into(),
            lon: c[6].parse().unwrap(),
            lat: c[7].parse().unwrap(),
            alt_m: c[8].parse().unwrap(),
            ra_icrf: c[9].parse().unwrap(),
            dec_icrf: c[10].parse().unwrap(),
            ra_app: c[11].parse().unwrap(),
            dec_app: c[12].parse().unwrap(),
            dist_au: c[13].parse().unwrap(),
            obs_ec_lon: c[15].parse().unwrap(),
            obs_ec_lat: c[16].parse().unwrap(),
        });
    }
    out
}

struct MatrixAResult {
    json: String,
    summary_line: String,
}

fn eval_horizons_suite(api: &EpheApi, rows: &[HorizonsRow], is_topo: bool) -> (Stats, Stats, Stats, Stats, BTreeMap<String, Vec<(f64, String)>>, usize) {
    let mut app_eq = Vec::new();
    let mut icrf_eq = Vec::new();
    let mut app_ec = Vec::new();
    let mut dist_au = Vec::new();
    let mut by_body: BTreeMap<String, Vec<(f64, String)>> = BTreeMap::new();
    let mut errs = 0usize;

    let topo_bit = if is_topo { SEFLG_TOPOCTR } else { 0 };
    for r in rows {
        if is_topo {
            unsafe { (api.swe_set_topo)(r.lon, r.lat, r.alt_m) };
        }
        let is_ut = r.time_type == "UT";
        let tag = format!("{} {} JD={:.2} {} ({})", r.kind, r.time_type, r.jd, r.name, r.site);

        let f_icrf = SEFLG_SWIEPH | SEFLG_EQUATORIAL | SEFLG_ASTROMETRIC | SEFLG_J2000 | SEFLG_ICRS | topo_bit;
        if r.ra_icrf.is_finite() && r.dec_icrf.is_finite() {
            match calc_pos(api, r.jd, is_ut, r.body_id, f_icrf) {
                Ok(xx) => {
                    let sep = sph_sep_arcsec(xx[0], xx[1], r.ra_icrf, r.dec_icrf);
                    icrf_eq.push((sep, tag.clone()));
                }
                Err(_) => errs += 1,
            }
        }

        let f_app_eq = SEFLG_SWIEPH | SEFLG_EQUATORIAL | topo_bit;
        if r.ra_app.is_finite() && r.dec_app.is_finite() {
            match calc_pos(api, r.jd, is_ut, r.body_id, f_app_eq) {
                Ok(xx) => {
                    let sep = sph_sep_arcsec(xx[0], xx[1], r.ra_app, r.dec_app);
                    app_eq.push((sep, tag.clone()));
                }
                Err(_) => errs += 1,
            }
        }

        let f_ec = SEFLG_SWIEPH | topo_bit;
        match calc_pos(api, r.jd, is_ut, r.body_id, f_ec) {
            Ok(xx) => {
                let sep = sph_sep_arcsec(xx[0], xx[1], r.obs_ec_lon, r.obs_ec_lat);
                app_ec.push((sep, tag.clone()));
                by_body.entry(format!("{}:{}", r.body_id, r.name)).or_default().push((sep, tag.clone()));
                if r.dist_au.is_finite() {
                    dist_au.push(((xx[2] - r.dist_au).abs(), tag));
                }
            }
            Err(_) => errs += 1,
        }
    }
    (summarize(&icrf_eq), summarize(&app_eq), summarize(&app_ec), summarize(&dist_au), by_body, errs)
}

fn run_matrix_a(old: &EpheApi, new: &EpheApi) -> MatrixAResult {
    let main_rows = load_horizons_main();
    let tt_rows: Vec<HorizonsRow> = main_rows.iter().filter(|r| r.time_type == "TT").cloned().collect();
    let ut_rows: Vec<HorizonsRow> = main_rows.iter().filter(|r| r.time_type == "UT").cloned().collect();
    let edge_rows = load_horizons_edge();
    let geo_ext: Vec<HorizonsRow> = edge_rows.iter().filter(|r| r.kind == "GEO_EXT").cloned().collect();
    let topo_rows: Vec<HorizonsRow> = edge_rows.iter().filter(|r| r.kind == "TOPO").cloned().collect();

    let (n_tt_i, n_tt_a, n_tt_e, n_tt_d, n_tt_by, n_tt_err) = eval_horizons_suite(new, &tt_rows, false);
    let (o_tt_i, o_tt_a, o_tt_e, o_tt_d, o_tt_by, o_tt_err) = eval_horizons_suite(old, &tt_rows, false);

    let (n_ut_i, n_ut_a, n_ut_e, n_ut_d, _, n_ut_err) = eval_horizons_suite(new, &ut_rows, false);
    let (o_ut_i, o_ut_a, o_ut_e, o_ut_d, _, o_ut_err) = eval_horizons_suite(old, &ut_rows, false);

    let (n_ge_i, n_ge_a, n_ge_e, n_ge_d, _, n_ge_err) = eval_horizons_suite(new, &geo_ext, false);
    let (o_ge_i, o_ge_a, o_ge_e, o_ge_d, _, o_ge_err) = eval_horizons_suite(old, &geo_ext, false);

    let (n_tp_i, n_tp_a, n_tp_e, n_tp_d, _, n_tp_err) = eval_horizons_suite(new, &topo_rows, true);
    let (o_tp_i, o_tp_a, o_tp_e, o_tp_d, _, o_tp_err) = eval_horizons_suite(old, &topo_rows, true);

    let mut per_body_entries = Vec::new();
    for (k, n_vals) in &n_tt_by {
        let ns = summarize(n_vals);
        let os = summarize(o_tt_by.get(k).map(|v| v.as_slice()).unwrap_or(&[]));
        per_body_entries.push(format!(
            "\"{}\":{{\"new_ec\":{},\"old_ec\":{}}}",
            json_escape(k), stats_to_json(&ns), stats_to_json(&os)
        ));
    }

    let summary_line = format!(
        "[Matrix A] Horizons TT app_ec max: NEW={:.4}\" (RMS {:.4}\"), OLD={:.4}\" (RMS {:.4}\") | UT app_ec max: NEW={:.4}\", OLD={:.4}\" | Deep GEO_EXT TT app_ec max: NEW={:.4}\", OLD={:.4}\" | Topo app_ec max: NEW={:.4}\", OLD={:.4}\"",
        n_tt_e.max, n_tt_e.rms, o_tt_e.max, o_tt_e.rms,
        n_ut_e.max, o_ut_e.max,
        n_ge_e.max, o_ge_e.max,
        n_tp_e.max, o_tp_e.max
    );

    let json = format!(
        "{{\
        \"main_tt\":{{\"new\":{{\"errors\":{n_tt_err},\"icrf_arcsec\":{},\"app_eq_arcsec\":{},\"app_ec_arcsec\":{},\"dist_au\":{}}},\"old\":{{\"errors\":{o_tt_err},\"icrf_arcsec\":{},\"app_eq_arcsec\":{},\"app_ec_arcsec\":{},\"dist_au\":{}}},\"per_body_ec_arcsec\":{{{}}}}},\
        \"main_ut\":{{\"new\":{{\"errors\":{n_ut_err},\"icrf_arcsec\":{},\"app_eq_arcsec\":{},\"app_ec_arcsec\":{},\"dist_au\":{}}},\"old\":{{\"errors\":{o_ut_err},\"icrf_arcsec\":{},\"app_eq_arcsec\":{},\"app_ec_arcsec\":{},\"dist_au\":{}}}}},\
        \"edge_geo_ext_tt\":{{\"new\":{{\"errors\":{n_ge_err},\"icrf_arcsec\":{},\"app_eq_arcsec\":{},\"app_ec_arcsec\":{},\"dist_au\":{}}},\"old\":{{\"errors\":{o_ge_err},\"icrf_arcsec\":{},\"app_eq_arcsec\":{},\"app_ec_arcsec\":{},\"dist_au\":{}}}}},\
        \"edge_topocentric\":{{\"new\":{{\"errors\":{n_tp_err},\"icrf_arcsec\":{},\"app_eq_arcsec\":{},\"app_ec_arcsec\":{},\"dist_au\":{}}},\"old\":{{\"errors\":{o_tp_err},\"icrf_arcsec\":{},\"app_eq_arcsec\":{},\"app_ec_arcsec\":{},\"dist_au\":{}}}}}\
        }}",
        stats_to_json(&n_tt_i), stats_to_json(&n_tt_a), stats_to_json(&n_tt_e), stats_to_json(&n_tt_d),
        stats_to_json(&o_tt_i), stats_to_json(&o_tt_a), stats_to_json(&o_tt_e), stats_to_json(&o_tt_d),
        per_body_entries.join(","),
        stats_to_json(&n_ut_i), stats_to_json(&n_ut_a), stats_to_json(&n_ut_e), stats_to_json(&n_ut_d),
        stats_to_json(&o_ut_i), stats_to_json(&o_ut_a), stats_to_json(&o_ut_e), stats_to_json(&o_ut_d),
        stats_to_json(&n_ge_i), stats_to_json(&n_ge_a), stats_to_json(&n_ge_e), stats_to_json(&n_ge_d),
        stats_to_json(&o_ge_i), stats_to_json(&o_ge_a), stats_to_json(&o_ge_e), stats_to_json(&o_ge_d),
        stats_to_json(&n_tp_i), stats_to_json(&n_tp_a), stats_to_json(&n_tp_e), stats_to_json(&n_tp_d),
        stats_to_json(&o_tp_i), stats_to_json(&o_tp_a), stats_to_json(&o_tp_e), stats_to_json(&o_tp_d),
    );
    MatrixAResult { json, summary_line }
}

fn jds_for_years(years: &[f64]) -> Vec<f64> {
    years.iter().map(|y| 2451545.0 + (y - 2000.0) * 365.25).collect()
}

fn compare_body_range(old: &EpheApi, new: &EpheApi, bodies: &[c_int], jds: &[f64], is_ut: bool, extra_flag: c_int) -> (Stats, Stats, Stats, Stats, usize) {
    let mut lon_d = Vec::new();
    let mut lat_d = Vec::new();
    let mut dist_d = Vec::new();
    let mut spd_d = Vec::new();
    let mut errs = 0usize;
    let flag = SEFLG_SWIEPH | SEFLG_SPEED | extra_flag;
    for &jd in jds {
        for &b in bodies {
            match (calc_pos(old, jd, is_ut, b, flag), calc_pos(new, jd, is_ut, b, flag)) {
                (Ok(xo), Ok(xn)) => {
                    let label = format!("body={b} jd={jd:.1}");
                    lon_d.push((wrap_signed_deg(xn[0] - xo[0]).abs() * 3600.0, label.clone()));
                    lat_d.push(((xn[1] - xo[1]).abs() * 3600.0, label.clone()));
                    dist_d.push(((xn[2] - xo[2]).abs(), label.clone()));
                    spd_d.push(((xn[3] - xo[3]).abs() * 3600.0, label));
                }
                _ => errs += 1,
            }
        }
    }
    (summarize(&lon_d), summarize(&lat_d), summarize(&dist_d), summarize(&spd_d), errs)
}

fn eval_moseph_window(old: &EpheApi, new: &EpheApi, years: &[f64]) -> String {
    let jds = jds_for_years(years);
    let mut n_vs_de = Vec::new();
    let mut o_vs_sw = Vec::new();
    let mut n_vs_o_mo = Vec::new();
    let mut moon_n_vs_de = Vec::new();
    let bodies: Vec<c_int> = (0..=9).collect();
    for &jd in &jds {
        for &b in &bodies {
            let lbl = format!("body={b} jd={jd:.1}");
            let n_mo = calc_pos(new, jd, false, b, SEFLG_MOSEPH | SEFLG_SPEED);
            let n_de = calc_pos(new, jd, false, b, SEFLG_SWIEPH | SEFLG_SPEED);
            let o_mo = calc_pos(old, jd, false, b, SEFLG_MOSEPH | SEFLG_SPEED);
            let o_sw = calc_pos(old, jd, false, b, SEFLG_SWIEPH | SEFLG_SPEED);
            if let (Ok(m), Ok(d)) = (&n_mo, &n_de) {
                let sep = sph_sep_arcsec(m[0], m[1], d[0], d[1]);
                n_vs_de.push((sep, lbl.clone()));
                if b == 1 {
                    moon_n_vs_de.push((sep, lbl.clone()));
                }
            }
            if let (Ok(m), Ok(s)) = (&o_mo, &o_sw) {
                o_vs_sw.push((sph_sep_arcsec(m[0], m[1], s[0], s[1]), lbl.clone()));
            }
            if let (Ok(nm), Ok(om)) = (&n_mo, &o_mo) {
                n_vs_o_mo.push((sph_sep_arcsec(nm[0], nm[1], om[0], om[1]), lbl));
            }
        }
    }
    format!(
        "{{\"new_moseph_vs_de441_arcsec\":{},\"new_moon_moseph_vs_de441_arcsec\":{},\"old_moseph_vs_swieph_arcsec\":{},\"new_vs_old_moseph_arcsec\":{}}}",
        stats_to_json(&summarize(&n_vs_de)),
        stats_to_json(&summarize(&moon_n_vs_de)),
        stats_to_json(&summarize(&o_vs_sw)),
        stats_to_json(&summarize(&n_vs_o_mo)),
    )
}

fn run_matrix_b(old: &EpheApi, new: &EpheApi) -> (String, String) {
    // B.1 Bodies 0..=20 (TT & UT across modern, medium, deep)
    let bodies_all: Vec<c_int> = (0..=20).collect();
    let mut bodies_main: Vec<c_int> = (0..=11).collect();
    bodies_main.extend([15, 17, 18, 19, 20]); // supported in BOTH OLD & NEW (check 12..14 apogees/nodes too in bodies_all)
    let mod_yrs = vec![1900.0, 1950.0, 1975.0, 2000.0, 2024.3, 2026.5, 2050.0, 2100.0];
    let med_yrs = vec![1500.0, 1650.0, 1800.0, 2200.0, 2400.0, 2500.0];
    let deep_yrs = vec![-12000.0, -5000.0, -1000.0, 0.0, 5000.0, 12000.0, 16500.0];

    let b1_mod_tt = compare_body_range(old, new, &bodies_all, &jds_for_years(&mod_yrs), false, 0);
    let b1_mod_ut = compare_body_range(old, new, &bodies_all, &jds_for_years(&mod_yrs), true, 0);
    let b1_med_tt = compare_body_range(old, new, &bodies_all, &jds_for_years(&med_yrs), false, 0);
    let b1_deep_tt = compare_body_range(old, new, &bodies_main, &jds_for_years(&deep_yrs), false, 0);

    // Check individual failures/missing body IDs in 0..=20 at J2000 so nothing is hidden
    let mut b_support_notes = Vec::new();
    for b in 0..=20 {
        let ro = calc_pos(old, 2451545.0, false, b, SEFLG_SWIEPH | SEFLG_SPEED).is_ok();
        let rn = calc_pos(new, 2451545.0, false, b, SEFLG_SWIEPH | SEFLG_SPEED).is_ok();
        if ro != rn || !ro {
            b_support_notes.push(format!("{{\"id\":{b},\"old\":{ro},\"new\":{rn}}}"));
        }
    }

    // B.2 Flag / Coordinate modes on bodies 0..=11 across 4 epochs (TT)
    let mode_jds = jds_for_years(&[1900.0, 2000.0, 2026.5, 2050.0]);
    let flag_cases: &[(&str, c_int)] = &[
        ("EQUATORIAL", SEFLG_EQUATORIAL),
        ("HELCTR", SEFLG_HELCTR),
        ("BARYCTR", SEFLG_BARYCTR),
        ("TRUEPOS", SEFLG_TRUEPOS),
        ("NOABERR", SEFLG_NOABERR),
        ("NOGDEFL", SEFLG_NOGDEFL),
        ("J2000", SEFLG_J2000),
        ("ICRS", SEFLG_ICRS),
        ("NONUT", SEFLG_NONUT),
        ("XYZ", SEFLG_XYZ),
        ("RADIANS", SEFLG_RADIANS),
        ("TOPOCTR", SEFLG_TOPOCTR),
    ];
    let core10: Vec<c_int> = (0..=9).collect();
    unsafe {
        (old.swe_set_topo)(-77.30637, 38.84622, 100.0);
        (new.swe_set_topo)(-77.30637, 38.84622, 100.0);
    }
    let mut b2_entries = Vec::new();
    for &(name, flg) in flag_cases {
        let mut diffs = Vec::new();
        let mut errs = 0usize;
        for &jd in &mode_jds {
            for &b in &core10 {
                // Heliocentric Moon isn't physically defined differently; skip if Sun with HELCTR
                if b == 0 && (flg & SEFLG_HELCTR) != 0 {
                    continue;
                }
                match (
                    calc_pos(old, jd, false, b, SEFLG_SWIEPH | SEFLG_SPEED | flg),
                    calc_pos(new, jd, false, b, SEFLG_SWIEPH | SEFLG_SPEED | flg),
                ) {
                    (Ok(xo), Ok(xn)) => {
                        let metric = if (flg & SEFLG_XYZ) != 0 {
                            let dx = xn[0] - xo[0];
                            let dy = xn[1] - xo[1];
                            let dz = xn[2] - xo[2];
                            (dx * dx + dy * dy + dz * dz).sqrt() // AU
                        } else if (flg & SEFLG_RADIANS) != 0 {
                            sph_sep_arcsec(xn[0] * RAD2DEG, xn[1] * RAD2DEG, xo[0] * RAD2DEG, xo[1] * RAD2DEG)
                        } else {
                            sph_sep_arcsec(xn[0], xn[1], xo[0], xo[1])
                        };
                        diffs.push((metric, format!("{name} b={b} jd={jd:.1}")));
                    }
                    _ => errs += 1,
                }
            }
        }
        b2_entries.push(format!("\"{name}\":{{\"errors\":{errs},\"diff\":{}}}", stats_to_json(&summarize(&diffs))));
    }

    // B.3 All 47 Ayanamshas (0..=46)
    let ay_jds = jds_for_years(&[1500.0, 1900.0, 2000.0, 2026.5, 2100.0]);
    let mut ay_diffs = Vec::new();
    let mut ay_sid_diffs = Vec::new();
    let mut ay_errs = 0usize;
    let mut serr = [0 as c_char; 256];
    for mode in 0..=46 {
        unsafe {
            (old.swe_set_sid_mode)(mode, 0.0, 0.0);
            (new.swe_set_sid_mode)(mode, 0.0, 0.0);
        }
        for &jd in &ay_jds {
            let mut ao = 0.0f64;
            let mut an = 0.0f64;
            let ro = unsafe { (old.swe_get_ayanamsa_ex_ut)(jd, SEFLG_SWIEPH, &mut ao, serr.as_mut_ptr()) };
            let rn = unsafe { (new.swe_get_ayanamsa_ex_ut)(jd, SEFLG_SWIEPH, &mut an, serr.as_mut_ptr()) };
            if ro >= 0 && rn >= 0 {
                ay_diffs.push((wrap_signed_deg(an - ao).abs() * 3600.0, format!("sid_mode={mode} jd={jd:.1}")));
            } else {
                ay_errs += 1;
            }
            if let (Ok(xo), Ok(xn)) = (
                calc_pos(old, jd, true, 0, SEFLG_SWIEPH | SEFLG_SIDEREAL),
                calc_pos(new, jd, true, 0, SEFLG_SWIEPH | SEFLG_SIDEREAL),
            ) {
                ay_sid_diffs.push((wrap_signed_deg(xn[0] - xo[0]).abs() * 3600.0, format!("sun_sid={mode} jd={jd:.1}")));
            }
        }
    }

    // B.4 MOSEPH (5-zone C2 vs DE441 vs OLD)
    let b4_1900_2100 = eval_moseph_window(old, new, &[1900.0, 1937.0, 1968.5, 1995.0, 2000.0, 2026.3, 2063.0, 2100.0]);
    let b4_1500_2500 = eval_moseph_window(old, new, &[1500.0, 1620.0, 1775.0, 1880.0, 2120.0, 2280.0, 2499.0]);
    let b4_3000 = eval_moseph_window(old, new, &[-2990.0, -1500.0, -500.0, 500.0, 1400.0, 2600.0, 2990.0]);

    // B.5 AST300 all 300 asteroids across 5 epochs
    let ast_count = unsafe { (new.swi_ast300_count)() };
    let ast_jds = jds_for_years(&[1900.0, 1950.0, 2000.0, 2026.5, 2050.0]);
    let mut ast_diffs = Vec::new();
    let mut ast_errs = 0usize;
    let mut name_buf = [0 as c_char; 96];
    let mut mpc_ids = Vec::with_capacity(ast_count as usize);
    for idx in 0..ast_count {
        let mut mpc = 0u32;
        let mut naif = 0u32;
        let mut t0 = 0.0f64;
        let mut t1 = 0.0f64;
        let mut dseg = 0u16;
        let mut ocls = 0u8;
        let ok = unsafe {
            (new.swi_ast300_entry_meta)(idx, &mut mpc, &mut naif, &mut t0, &mut t1, &mut dseg, &mut ocls, name_buf.as_mut_ptr(), 96)
        };
        if ok != 0 {
            mpc_ids.push(mpc);
        }
    }
    for &mpc in &mpc_ids {
        let ipl = (10000 + mpc) as c_int;
        for &jd in &ast_jds {
            match (
                calc_pos(old, jd, false, ipl, SEFLG_SWIEPH | SEFLG_SPEED),
                calc_pos(new, jd, false, ipl, SEFLG_SWIEPH | SEFLG_SPEED),
            ) {
                (Ok(xo), Ok(xn)) => {
                    let sep = sph_sep_arcsec(xn[0], xn[1], xo[0], xo[1]);
                    ast_diffs.push((sep, format!("mpc={mpc} jd={jd:.1}")));
                }
                _ => ast_errs += 1,
            }
        }
    }

    // B.6 All 22+ House Systems at mid, eq, south, polar latitudes (cusps, ascmc, speeds)
    let house_chars = ['P', 'K', 'O', 'R', 'C', 'A', 'E', 'V', 'W', 'X', 'H', 'T', 'B', 'M', 'U', 'G', 'I', 'i', 'Y', 'N', 'S', 'D', 'L', 'Q', 'F'];
    let locs = [
        ("NYC", 40.7128, -74.0060),
        ("Equator", 0.0, 10.0),
        ("Sydney", -33.8688, 151.2093),
        ("TromsoPolar", 69.6492, 18.9553),
        ("SvalbardPolar", 78.2232, 15.6267),
        ("McMurdoPolar", -77.8419, 166.6863),
    ];
    let house_jds = [2451545.0, 2461120.115];
    let mut h_cusp_diffs = Vec::new();
    let mut h_ascmc_diffs = Vec::new();
    let mut h_spd_diffs = Vec::new();
    let mut h_unsupported = Vec::new();
    for &hc in &house_chars {
        for &(lname, lat, lon) in &locs {
            for &jd in &house_jds {
                let mut co = [0.0f64; 37];
                let mut ao = [0.0f64; 10];
                let mut cso = [0.0f64; 37];
                let mut aso = [0.0f64; 10];
                let mut cn = [0.0f64; 37];
                let mut an = [0.0f64; 10];
                let mut csn = [0.0f64; 37];
                let mut asn = [0.0f64; 10];
                let ro = unsafe {
                    (old.swe_houses_ex2)(jd, SEFLG_SPEED, lat, lon, hc as c_int, co.as_mut_ptr(), ao.as_mut_ptr(), cso.as_mut_ptr(), aso.as_mut_ptr(), serr.as_mut_ptr())
                };
                let rn = unsafe {
                    (new.swe_houses_ex2)(jd, SEFLG_SPEED, lat, lon, hc as c_int, cn.as_mut_ptr(), an.as_mut_ptr(), csn.as_mut_ptr(), asn.as_mut_ptr(), serr.as_mut_ptr())
                };
                if ro < 0 || rn < 0 {
                    h_unsupported.push(format!("{{\"hsys\":\"{hc}\",\"loc\":\"{lname}\",\"old_rc\":{ro},\"new_rc\":{rn}}}"));
                    continue;
                }
                let n_cusps = if hc == 'G' { 36 } else { 12 };
                for i in 1..=n_cusps {
                    h_cusp_diffs.push((wrap_signed_deg(cn[i] - co[i]).abs() * 3600.0, format!("hsys={hc} {lname} c{i}")));
                    h_spd_diffs.push(((csn[i] - cso[i]).abs() * 3600.0, format!("hsys={hc} {lname} cspd{i}")));
                }
                for i in 0..8 {
                    h_ascmc_diffs.push((wrap_signed_deg(an[i] - ao[i]).abs() * 3600.0, format!("hsys={hc} {lname} ascmc{i}")));
                }
            }
        }
    }

    // B.7 Auxiliary functions
    // ΔT (s) at modern & deep epochs
    let mut dt_mod = Vec::new();
    let mut dt_deep = Vec::new();
    for &jd in &jds_for_years(&[1900.0, 1950.0, 2000.0, 2024.0, 2026.0, 2050.0]) {
        let dto = unsafe { (old.swe_deltat_ex)(jd, SEFLG_SWIEPH, serr.as_mut_ptr()) } * 86400.0;
        let dtn = unsafe { (new.swe_deltat_ex)(jd, SEFLG_SWIEPH, serr.as_mut_ptr()) } * 86400.0;
        dt_mod.push(((dtn - dto).abs(), format!("jd={jd:.1}")));
    }
    for &jd in &jds_for_years(&[-10000.0, -3000.0, 0.0, 1500.0, 5000.0, 15000.0]) {
        let dto = unsafe { (old.swe_deltat_ex)(jd, SEFLG_SWIEPH, serr.as_mut_ptr()) } * 86400.0;
        let dtn = unsafe { (new.swe_deltat_ex)(jd, SEFLG_SWIEPH, serr.as_mut_ptr()) } * 86400.0;
        dt_deep.push(((dtn - dto).abs(), format!("jd={jd:.1}")));
    }

    // Sidereal time (ms)
    let mut sidt_ms = Vec::new();
    for &jd in &[2415020.5, 2451545.0, 2461041.5, 2469807.5] {
        let so = unsafe { (old.swe_sidtime)(jd) };
        let sn = unsafe { (new.swe_sidtime)(jd) };
        let mut dh = sn - so;
        if dh > 12.0 { dh -= 24.0; }
        if dh < -12.0 { dh += 24.0; }
        sidt_ms.push((dh.abs() * 3600_000.0, format!("jd={jd:.1}")));
    }

    // Phenomena (phase angle, illum, elong, diam_arcsec, mag, Moon hp_arcsec)
    let mut pheno_mag = Vec::new();
    let mut pheno_illum = Vec::new();
    let mut moon_hp_arcsec = Vec::new();
    for &jd in &[2451545.0, 2461041.5, 2461213.0] {
        for &b in &[0, 1, 2, 3, 4, 5, 6] {
            let mut ao = [0.0f64; 20];
            let mut an = [0.0f64; 20];
            let ro = unsafe { (old.swe_pheno_ut)(jd, b, SEFLG_SWIEPH, ao.as_mut_ptr(), serr.as_mut_ptr()) };
            let rn = unsafe { (new.swe_pheno_ut)(jd, b, SEFLG_SWIEPH, an.as_mut_ptr(), serr.as_mut_ptr()) };
            if ro >= 0 && rn >= 0 {
                pheno_illum.push(((an[1] - ao[1]).abs(), format!("b={b} jd={jd:.1}")));
                pheno_mag.push(((an[4] - ao[4]).abs(), format!("b={b} jd={jd:.1}")));
                if b == 1 {
                    moon_hp_arcsec.push(((an[5] - ao[5]).abs() * 3600.0, format!("moon_hp jd={jd:.1}")));
                }
            }
        }
    }

    // Nodes & Apsides (`swe_nod_aps_ut`)
    let mut nod_lon_arcsec = Vec::new();
    let mut peri_lon_arcsec = Vec::new();
    for &b in &[1, 2, 3, 4, 5, 6] {
        let method = if b == 1 { SE_NODBIT_OSCU } else { SE_NODBIT_MEAN };
        let flag = if b == 1 { SEFLG_SWIEPH } else { SEFLG_SWIEPH | SEFLG_HELCTR };
        let (mut no1, mut no2, mut no3, mut no4) = ([0.0f64; 6], [0.0f64; 6], [0.0f64; 6], [0.0f64; 6]);
        let (mut nn1, mut nn2, mut nn3, mut nn4) = ([0.0f64; 6], [0.0f64; 6], [0.0f64; 6], [0.0f64; 6]);
        let ro = unsafe { (old.swe_nod_aps_ut)(2461041.5, b, flag, method, no1.as_mut_ptr(), no2.as_mut_ptr(), no3.as_mut_ptr(), no4.as_mut_ptr(), serr.as_mut_ptr()) };
        let rn = unsafe { (new.swe_nod_aps_ut)(2461041.5, b, flag, method, nn1.as_mut_ptr(), nn2.as_mut_ptr(), nn3.as_mut_ptr(), nn4.as_mut_ptr(), serr.as_mut_ptr()) };
        if ro >= 0 && rn >= 0 {
            nod_lon_arcsec.push((wrap_signed_deg(nn1[0] - no1[0]).abs() * 3600.0, format!("b={b}")));
            peri_lon_arcsec.push((wrap_signed_deg(nn3[0] - no3[0]).abs() * 3600.0, format!("b={b}")));
        }
    }

    // Fixed stars (`swe_fixstar2_ut`)
    let stars = ["Aldebaran", "Regulus", "Spica", "Sirius", "Antares", "Polaris"];
    let mut star_diffs = Vec::new();
    let mut star_errs = 0usize;
    for &st in &stars {
        for &jd in &[2415020.5, 2451545.0, 2461041.5] {
            let mut bo = [0 as c_char; 96];
            let mut bn = [0 as c_char; 96];
            for (idx, b) in st.bytes().enumerate() {
                bo[idx] = b as c_char;
                bn[idx] = b as c_char;
            }
            let (mut xo, mut xn) = ([0.0f64; 6], [0.0f64; 6]);
            let ro = unsafe { (old.swe_fixstar2_ut)(bo.as_mut_ptr(), jd, SEFLG_SWIEPH, xo.as_mut_ptr(), serr.as_mut_ptr()) };
            let rn = unsafe { (new.swe_fixstar2_ut)(bn.as_mut_ptr(), jd, SEFLG_SWIEPH, xn.as_mut_ptr(), serr.as_mut_ptr()) };
            if ro >= 0 && rn >= 0 {
                star_diffs.push((sph_sep_arcsec(xn[0], xn[1], xo[0], xo[1]), format!("{st} jd={jd:.1}")));
            } else {
                star_errs += 1;
            }
        }
    }

    // Eclipses (`swe_sol_eclipse_when_glob` & `swe_lun_eclipse_when`) starting 2024-01-01
    let ecl_start = 2460310.5;
    let (mut to, mut tn) = ([0.0f64; 10], [0.0f64; 10]);
    let rso = unsafe { (old.swe_sol_eclipse_when_glob)(ecl_start, SEFLG_SWIEPH, 0, to.as_mut_ptr(), 0, serr.as_mut_ptr()) };
    let rsn = unsafe { (new.swe_sol_eclipse_when_glob)(ecl_start, SEFLG_SWIEPH, 0, tn.as_mut_ptr(), 0, serr.as_mut_ptr()) };
    let sol_ecl_sec = if rso >= 0 && rsn >= 0 { (tn[0] - to[0]).abs() * 86400.0 } else { f64::NAN };
    let rlo = unsafe { (old.swe_lun_eclipse_when)(ecl_start, SEFLG_SWIEPH, 0, to.as_mut_ptr(), 0, serr.as_mut_ptr()) };
    let rln = unsafe { (new.swe_lun_eclipse_when)(ecl_start, SEFLG_SWIEPH, 0, tn.as_mut_ptr(), 0, serr.as_mut_ptr()) };
    let lun_ecl_sec = if rlo >= 0 && rln >= 0 { (tn[0] - to[0]).abs() * 86400.0 } else { f64::NAN };

    // Rise/Trans & Azalt
    let gp = [-74.006, 40.7128, 10.0];
    let mut rise_secs = Vec::new();
    for rsmi in [SE_CALC_RISE, SE_CALC_SET, SE_CALC_MTRANSIT, SE_CALC_ITRANSIT] {
        for b in [0, 1] {
            let (mut ro_t, mut rn_t) = (0.0f64, 0.0f64);
            let ro = unsafe { (old.swe_rise_trans)(2461041.5, b, std::ptr::null(), SEFLG_SWIEPH, rsmi, gp.as_ptr(), 1013.25, 15.0, &mut ro_t, serr.as_mut_ptr()) };
            let rn = unsafe { (new.swe_rise_trans)(2461041.5, b, std::ptr::null(), SEFLG_SWIEPH, rsmi, gp.as_ptr(), 1013.25, 15.0, &mut rn_t, serr.as_mut_ptr()) };
            if ro >= 0 && rn >= 0 {
                rise_secs.push(((rn_t - ro_t).abs() * 86400.0, format!("b={b} rsmi={rsmi}")));
            }
        }
    }
    let mut azalt_arcsec = Vec::new();
    for &flg in &[SE_ECL2HOR, SE_EQU2HOR] {
        let xin = [280.36, -0.002, 1.0];
        let (mut ao, mut an) = ([0.0f64; 3], [0.0f64; 3]);
        unsafe {
            (old.swe_azalt)(2461041.5, flg, gp.as_ptr(), 1013.25, 15.0, xin.as_ptr(), ao.as_mut_ptr());
            (new.swe_azalt)(2461041.5, flg, gp.as_ptr(), 1013.25, 15.0, xin.as_ptr(), an.as_mut_ptr());
        }
        azalt_arcsec.push((wrap_signed_deg(an[0] - ao[0]).abs() * 3600.0, format!("az flg={flg}")));
        azalt_arcsec.push(((an[1] - ao[1]).abs() * 3600.0, format!("true_alt flg={flg}")));
    }

    // B.8 End-to-end parabola CLI smoke checks
    let mut cli_checks = Vec::new();
    let cli_cmds: &[(&str, &[&str])] = &[
        ("license", &["license"]),
        ("ephemeris_status", &["intent", "EphemerisStatus"]),
        ("natal_chart_analysis", &["intent", "ChartAnalysis(2451545.0, 40.7128, -74.006, W)"]),
        ("vedic_varga_all_d150", &["jyotish", "varga", "--jd", "2451545.0", "--lat", "28.6139", "--lon", "77.2090", "--divisions", "all", "--json"]),
        ("transits_wind", &["wind", "--jd", "2451545.0", "--delta", "30.0", "--as-transit-ring", "--json"]),
        ("asteroids_list", &["asteroids", "list", "--limit", "5", "--json"]),
    ];
    for &(cname, args) in cli_cmds {
        let t0 = Instant::now();
        let res = Command::new(CLI_BIN).args(args).output();
        let elapsed_ms = t0.elapsed().as_secs_f64() * 1000.0;
        match res {
            Ok(out) => {
                let ok = out.status.success();
                cli_checks.push(format!("{{\"name\":\"{cname}\",\"ok\":{ok},\"code\":{},\"ms\":{elapsed_ms:.2},\"stdout_bytes\":{}}}", out.status.code().unwrap_or(-1), out.stdout.len()));
            }
            Err(e) => {
                cli_checks.push(format!("{{\"name\":\"{cname}\",\"ok\":false,\"err\":\"{}\"}}", json_escape(&e.to_string())));
            }
        }
    }

    let summary_line = format!(
        "[Matrix B] Modern TT dlon max={:.4}\" | Modern UT dlon max={:.4}\" | Deep TT dlon max={:.4}\" | Ayanamsa(47) max={:.4}\" | AST300(300) sep max={:.4}\" | Houses(22) cusp max={:.4}\" | Stars sep max={:.4}\" | Ecl s={:.2}/{:.2}",
        b1_mod_tt.0.max, b1_mod_ut.0.max, b1_deep_tt.0.max,
        summarize(&ay_diffs).max, summarize(&ast_diffs).max,
        summarize(&h_cusp_diffs).max, summarize(&star_diffs).max,
        sol_ecl_sec, lun_ecl_sec
    );

    let json = format!(
        "{{\
        \"b1_bodies\":{{\
          \"modern_tt\":{{\"errors\":{},\"dlon_arcsec\":{},\"dlat_arcsec\":{},\"ddist_au\":{},\"dspd_arcsec_d\":{}}},\
          \"modern_ut\":{{\"errors\":{},\"dlon_arcsec\":{},\"dlat_arcsec\":{},\"ddist_au\":{},\"dspd_arcsec_d\":{}}},\
          \"medium_tt\":{{\"errors\":{},\"dlon_arcsec\":{},\"dlat_arcsec\":{},\"ddist_au\":{},\"dspd_arcsec_d\":{}}},\
          \"deep_tt\":{{\"errors\":{},\"dlon_arcsec\":{},\"dlat_arcsec\":{},\"ddist_au\":{},\"dspd_arcsec_d\":{}}},\
          \"support_notes\":[{}]\
        }},\
        \"b2_flags\":{{{}}},\
        \"b3_ayanamsas_47\":{{\"errors\":{ay_errs},\"ayan_arcsec\":{},\"sidereal_sun_arcsec\":{}}},\
        \"b4_moseph\":{{\"y1900_2100\":{b4_1900_2100},\"y1500_2500\":{b4_1500_2500},\"pm3000\":{b4_3000}}},\
        \"b5_ast300\":{{\"count\":{ast_count},\"errors\":{ast_errs},\"sep_arcsec\":{}}},\
        \"b6_houses_22\":{{\"cusps_arcsec\":{},\"ascmc_arcsec\":{},\"cusp_speed_arcsec_d\":{},\"unsupported\":[{}]}},\
        \"b7_auxiliary\":{{\
          \"deltat_modern_sec\":{},\
          \"deltat_deep_sec\":{},\
          \"sidtime_ms\":{},\
          \"pheno_illum_diff\":{},\
          \"pheno_mag_diff\":{},\
          \"moon_hp_arcsec\":{},\
          \"nod_lon_arcsec\":{},\
          \"peri_lon_arcsec\":{},\
          \"fixstar2_arcsec\":{{\"errors\":{star_errs},\"sep\":{}}},\
          \"sol_eclipse_diff_sec\":{sol_ecl_sec:.4},\
          \"lun_eclipse_diff_sec\":{lun_ecl_sec:.4},\
          \"rise_trans_diff_sec\":{},\
          \"azalt_arcsec\":{}\
        }},\
        \"b8_cli_smoke\":[{}]\
        }}",
        b1_mod_tt.4, stats_to_json(&b1_mod_tt.0), stats_to_json(&b1_mod_tt.1), stats_to_json(&b1_mod_tt.2), stats_to_json(&b1_mod_tt.3),
        b1_mod_ut.4, stats_to_json(&b1_mod_ut.0), stats_to_json(&b1_mod_ut.1), stats_to_json(&b1_mod_ut.2), stats_to_json(&b1_mod_ut.3),
        b1_med_tt.4, stats_to_json(&b1_med_tt.0), stats_to_json(&b1_med_tt.1), stats_to_json(&b1_med_tt.2), stats_to_json(&b1_med_tt.3),
        b1_deep_tt.4, stats_to_json(&b1_deep_tt.0), stats_to_json(&b1_deep_tt.1), stats_to_json(&b1_deep_tt.2), stats_to_json(&b1_deep_tt.3),
        b_support_notes.join(","),
        b2_entries.join(","),
        stats_to_json(&summarize(&ay_diffs)), stats_to_json(&summarize(&ay_sid_diffs)),
        stats_to_json(&summarize(&ast_diffs)),
        stats_to_json(&summarize(&h_cusp_diffs)), stats_to_json(&summarize(&h_ascmc_diffs)), stats_to_json(&summarize(&h_spd_diffs)),
        h_unsupported.join(","),
        stats_to_json(&summarize(&dt_mod)), stats_to_json(&summarize(&dt_deep)),
        stats_to_json(&summarize(&sidt_ms)),
        stats_to_json(&summarize(&pheno_illum)), stats_to_json(&summarize(&pheno_mag)), stats_to_json(&summarize(&moon_hp_arcsec)),
        stats_to_json(&summarize(&nod_lon_arcsec)), stats_to_json(&summarize(&peri_lon_arcsec)),
        stats_to_json(&summarize(&star_diffs)),
        stats_to_json(&summarize(&rise_secs)), stats_to_json(&summarize(&azalt_arcsec)),
        cli_checks.join(","),
    );
    (json, summary_line)
}

fn bench_runs<F: FnMut()>(mut f: F, calls_per_run: usize) -> (f64, f64, f64) {
    // 1 warmup + 5 timed runs
    f();
    let mut times_ms = Vec::with_capacity(5);
    for _ in 0..5 {
        let t0 = Instant::now();
        f();
        times_ms.push(t0.elapsed().as_secs_f64() * 1000.0);
    }
    times_ms.sort_by(|a, b| a.partial_cmp(b).unwrap());
    let med_ms = times_ms[2];
    let p95_ms = times_ms[4];
    let throughput = (calls_per_run as f64) / (med_ms * 1e-3);
    (med_ms, p95_ms, throughput)
}

fn bench_mt(api: Arc<EpheApi>, use_mutex: bool, n_threads: usize, total_calls: usize) -> (f64, f64, f64) {
    let mtx = Arc::new(Mutex::new(()));
    bench_runs(|| {
        let per = total_calls / n_threads;
        let mut hs = Vec::with_capacity(n_threads);
        for tid in 0..n_threads {
            let api_c = Arc::clone(&api);
            let mtx_c = Arc::clone(&mtx);
            hs.push(thread::spawn(move || {
                let mut xx = [0.0f64; 6];
                let mut serr = [0 as c_char; 256];
                let mut acc = 0.0f64;
                for i in 0..per {
                    let jd = 2451545.0 + ((tid * per + i) % 10000) as f64 * 0.37;
                    let ipl = (i % 10) as c_int;
                    let _g = if use_mutex { Some(mtx_c.lock().unwrap()) } else { None };
                    unsafe { (api_c.swe_calc_ut)(jd, ipl, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                    acc += xx[0];
                }
                std::hint::black_box(acc);
            }));
        }
        for h in hs {
            h.join().unwrap();
        }
    }, (total_calls / n_threads) * n_threads)
}

fn run_matrix_c(old: Arc<EpheApi>, new: Arc<EpheApi>) -> (String, String) {
    unsafe {
        (old.swe_cache_clear)();
        (new.swe_cache_clear)();
    }
    // B1: 100,000 single-thread swe_calc_ut (SWIEPH|SPEED)
    let b1_runner = |api: &EpheApi| {
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        bench_runs(|| {
            let mut acc = 0.0f64;
            for e in 0..10_000 {
                let jd = 2451545.0 + (e as f64 - 5000.0) * 1.13;
                for ipl in 0..10 {
                    unsafe { (api.swe_calc_ut)(jd, ipl, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                    acc += xx[0];
                }
            }
            std::hint::black_box(acc);
        }, 100_000)
    };
    let b1_old = b1_runner(&old);
    let b1_new = b1_runner(&new);

    // Check raw multi-thread safety of OLD in isolated child process
    let exe = std::env::current_exe().unwrap();
    let probe_ok = Command::new(&exe).arg("--probe-old-mt").status().map(|s| s.success()).unwrap_or(false);
    let max_cores = thread::available_parallelism().map(|n| n.get()).unwrap_or(8);
    let mut thread_counts = vec![1usize, 2, 4, 8];
    if max_cores > 8 && !thread_counts.contains(&max_cores) {
        thread_counts.push(max_cores);
    }
    let mut b2_entries = Vec::new();
    for &tc in &thread_counts {
        let on = bench_mt(Arc::clone(&new), false, tc, 100_000);
        let oo = bench_mt(Arc::clone(&old), !probe_ok, tc, 100_000);
        b2_entries.push(format!(
            "{{\"threads\":{tc},\"old_serialized_mutex\":{},\"old_med_ms\":{:.3},\"old_p95_ms\":{:.3},\"old_calls_per_s\":{:.1},\"new_med_ms\":{:.3},\"new_p95_ms\":{:.3},\"new_calls_per_s\":{:.1},\"speedup\":{:.3}}}",
            !probe_ok, oo.0, oo.1, oo.2, on.0, on.1, on.2, on.2 / oo.2.max(1.0)
        ));
    }

    // B3: 10,000 MOSEPH swe_calc_ut (1,000 epochs x 10 planets)
    let b3_runner = |api: &EpheApi| {
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        bench_runs(|| {
            let mut acc = 0.0f64;
            for e in 0..1_000 {
                let jd = 2451545.0 + (e as f64 - 500.0) * 1.13;
                for ipl in 0..10 {
                    unsafe { (api.swe_calc_ut)(jd, ipl, SEFLG_MOSEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                    acc += xx[0];
                }
            }
            std::hint::black_box(acc);
        }, 10_000)
    };
    let b3_old = b3_runner(&old);
    let b3_new = b3_runner(&new);

    // B4: 100,000 swe_houses_ex2 (P, W, K cycling)
    let b4_runner = |api: &EpheApi| {
        let mut cusps = [0.0f64; 37];
        let mut ascmc = [0.0f64; 10];
        let mut cs = [0.0f64; 37];
        let mut as_s = [0.0f64; 10];
        let mut serr = [0 as c_char; 256];
        let hs = ['P' as c_int, 'W' as c_int, 'K' as c_int];
        bench_runs(|| {
            let mut acc = 0.0f64;
            for i in 0..100_000usize {
                let jd = 2451545.0 + (i % 10000) as f64 * 0.25;
                let h = hs[i % 3];
                unsafe { (api.swe_houses_ex2)(jd, SEFLG_SPEED, 40.7128, -74.006, h, cusps.as_mut_ptr(), ascmc.as_mut_ptr(), cs.as_mut_ptr(), as_s.as_mut_ptr(), serr.as_mut_ptr()) };
                acc += cusps[1];
            }
            std::hint::black_box(acc);
        }, 100_000)
    };
    let b4_old = b4_runner(&old);
    let b4_new = b4_runner(&new);

    // B5: AST300 batch (300 asteroids * 100 epochs = 30,000 calls)
    let ast_cnt = unsafe { (new.swi_ast300_count)() };
    let mut mpcs = Vec::with_capacity(ast_cnt as usize);
    let mut nbuf = [0 as c_char; 96];
    for idx in 0..ast_cnt {
        let (mut mpc, mut naif, mut t0, mut t1, mut ds, mut oc) = (0u32, 0u32, 0.0, 0.0, 0u16, 0u8);
        if unsafe { (new.swi_ast300_entry_meta)(idx, &mut mpc, &mut naif, &mut t0, &mut t1, &mut ds, &mut oc, nbuf.as_mut_ptr(), 96) } != 0 {
            mpcs.push((10000 + mpc) as c_int);
        }
    }
    let total_ast = mpcs.len() * 100;
    let b5_runner = |api: &EpheApi| {
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        bench_runs(|| {
            let mut acc = 0.0f64;
            for e in 0..100 {
                let jd = 2451545.0 + (e as f64 - 50.0) * 10.0;
                for &ipl in &mpcs {
                    unsafe { (api.swe_calc_ut)(jd, ipl, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                    acc += xx[0];
                }
            }
            std::hint::black_box(acc);
        }, total_ast)
    };
    let b5_old = b5_runner(&old);
    let b5_new = b5_runner(&new);

    // B6: Cold start + RSS in isolated subprocesses + binary/blob sizes
    let run_cold = |which: &str| -> (f64, u64) {
        let mut lats = Vec::new();
        let mut rss = 0u64;
        for _ in 0..3 {
            let out = Command::new(&exe).arg(format!("--cold-{which}")).output().unwrap();
            let s = String::from_utf8_lossy(&out.stdout);
            for tok in s.split_whitespace() {
                if let Some(v) = tok.strip_prefix("ms=") { lats.push(v.parse::<f64>().unwrap_or(0.0)); }
                if let Some(v) = tok.strip_prefix("rss_kib=") { rss = rss.max(v.parse::<u64>().unwrap_or(0)); }
            }
        }
        lats.sort_by(|a, b| a.partial_cmp(b).unwrap());
        (lats[1], rss)
    };
    let (cold_old_ms, rss_old_kib) = run_cold("old");
    let (cold_new_ms, rss_new_kib) = run_cold("new");

    let file_size = |p: &str| -> u64 { fs::metadata(p).map(|m| m.len()).unwrap_or(0) };
    let new_so_bytes = file_size(NEW_SO);
    let old_so_bytes = file_size(OLD_SO);
    let new_ephe_bytes = file_size(&format!("{NEW_EPHE}/ephe_blob.bin"));
    let old_ephe_bytes: u64 = fs::read_dir(OLD_EPHE)
        .map(|rd| rd.flatten().filter_map(|e| e.metadata().ok()).filter(|m| m.is_file()).map(|m| m.len()).sum())
        .unwrap_or(0);
    let cli_bytes = file_size(CLI_BIN);
    let libparabola_bytes = file_size("/home/lr1029/dev/parabola_ui_flutter/experimental_cleanroom_core/target/release/libparabola.so");
    let apheliond_bytes = file_size("/home/lr1029/dev/parabola_ui_flutter/experimental_cleanroom_core/target/release/apheliond");

    let fmt_b = |name: &str, oo: (f64, f64, f64), nn: (f64, f64, f64)| -> String {
        format!(
            "\"{name}\":{{\"old_med_ms\":{:.3},\"old_p95_ms\":{:.3},\"old_calls_per_s\":{:.1},\"new_med_ms\":{:.3},\"new_p95_ms\":{:.3},\"new_calls_per_s\":{:.1},\"speedup\":{:.3}}}",
            oo.0, oo.1, oo.2, nn.0, nn.1, nn.2, nn.2 / oo.2.max(1.0)
        )
    };

    let summary_line = format!(
        "[Matrix C] B1 ST SWIEPH: OLD={:.0}/s vs NEW={:.0}/s ({:.2}x) | B3 MOSEPH: OLD={:.0}/s vs NEW={:.0}/s ({:.2}x) | B4 Houses: OLD={:.0}/s vs NEW={:.0}/s ({:.2}x) | B5 AST300: OLD={:.0}/s vs NEW={:.0}/s ({:.2}x) | Cold: OLD={:.2}ms ({} KiB) vs NEW={:.2}ms ({} KiB)",
        b1_old.2, b1_new.2, b1_new.2 / b1_old.2.max(1.0),
        b3_old.2, b3_new.2, b3_new.2 / b3_old.2.max(1.0),
        b4_old.2, b4_new.2, b4_new.2 / b4_old.2.max(1.0),
        b5_old.2, b5_new.2, b5_new.2 / b5_old.2.max(1.0),
        cold_old_ms, rss_old_kib, cold_new_ms, rss_new_kib
    );

    let json = format!(
        "{{\
        {},\
        \"b2_mt_scaling\":{{\"max_cores\":{max_cores},\"old_raw_mt_safe\":{probe_ok},\"rows\":[{}]}},\
        {},\
        {},\
        {},\
        \"b6_footprint\":{{\
          \"cold_old_ms\":{cold_old_ms:.3},\"cold_new_ms\":{cold_new_ms:.3},\
          \"rss_old_kib\":{rss_old_kib},\"rss_new_kib\":{rss_new_kib},\
          \"old_so_bytes\":{old_so_bytes},\"new_so_bytes\":{new_so_bytes},\
          \"old_ephe_blob_bytes\":{old_ephe_bytes},\"new_ephe_blob_bytes\":{new_ephe_bytes},\
          \"parabola_cli_bytes\":{cli_bytes},\"libparabola_so_bytes\":{libparabola_bytes},\"apheliond_bytes\":{apheliond_bytes}\
        }}\
        }}",
        fmt_b("b1_single_thread_swieph", b1_old, b1_new),
        b2_entries.join(","),
        fmt_b("b3_moseph", b3_old, b3_new),
        fmt_b("b4_houses", b4_old, b4_new),
        fmt_b("b5_ast300", b5_old, b5_new),
    );
    (json, summary_line)
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.get(1).map(|s| s.as_str()) == Some("--probe-old-mt") {
        let old = Arc::new(EpheApi::load("OLD", OLD_SO, OLD_EPHE));
        let mut hs = Vec::new();
        for tid in 0..4 {
            let api = Arc::clone(&old);
            hs.push(thread::spawn(move || {
                let mut xx = [0.0f64; 6];
                let mut serr = [0 as c_char; 256];
                for k in 0..500 {
                    let rc = unsafe { (api.swe_calc_ut)(2451545.0 + tid as f64 * 10.0 + k as f64, (k % 10) as c_int, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                    assert!(rc >= 0 && xx[0].is_finite());
                }
            }));
        }
        for h in hs { h.join().unwrap(); }
        return;
    }
    if let Some(arg) = args.get(1).map(|s| s.as_str()) {
        if arg == "--cold-old" || arg == "--cold-new" {
            let t0 = Instant::now();
            let api = if arg == "--cold-old" {
                EpheApi::load("OLD", OLD_SO, OLD_EPHE)
            } else {
                EpheApi::load("NEW", NEW_SO, NEW_EPHE)
            };
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            for b in 0..10 {
                unsafe { (api.swe_calc_ut)(2451545.0, b, SEFLG_SWIEPH | SEFLG_SPEED, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            }
            let ms = t0.elapsed().as_secs_f64() * 1000.0;
            let rss = read_vm_hwm_kib();
            println!("ms={ms:.3} rss_kib={rss}");
            return;
        }
    }

    println!("Loading NEW ({NEW_SO}) and OLD ({OLD_SO}) with RTLD_NOW | RTLD_LOCAL...");
    let old = Arc::new(EpheApi::load("OLD", OLD_SO, OLD_EPHE));
    let new = Arc::new(EpheApi::load("NEW", NEW_SO, NEW_EPHE));

    let ma = run_matrix_a(&old, &new);
    println!("{}", ma.summary_line);

    let (mb_json, mb_sum) = run_matrix_b(&old, &new);
    println!("{mb_sum}");

    let (mc_json, mc_sum) = run_matrix_c(old, new);
    println!("{mc_sum}");

    let results_path = format!("{BENCH_DIR}/results.json");
    let full_json = format!(
        "{{\"matrix_a_horizons\":{},\"matrix_b_parity\":{mb_json},\"matrix_c_perf\":{mc_json}}}\n",
        ma.json
    );
    fs::write(&results_path, full_json).unwrap();
    println!("Wrote complete benchmark results to {results_path}");
}
