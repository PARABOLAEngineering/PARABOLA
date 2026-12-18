//! The small functions of the public `swe_*` API: angle and centisecond helpers, names, Terrestrial
//! Time variants, star magnitudes, equation of time, crossings and planetocentric positions.
//!
//! Clean-room (Apache-2.0): written from the published programmer's manual and checked by calling the
//! public functions of the reference library; nothing here comes from its source.

use std::f64::consts::{PI, TAU};
use std::os::raw::{c_char, c_int};

use crate::astrometry::{
    apply_aberration, apply_deflection, calc_internal, transform_icrs_to_requested, write_c_err,
    C_AUD, TWO_GM_SUN_OVER_C2,
};
use crate::bindings::*;
use crate::blob::{ensure_auto_mounted, mounted_blob, StarRow};
use crate::cache::current_state_snapshot;
use crate::spk::eval_body_ssb_icrs;
use crate::time::{deltat_days, gast_hours, julday, revjul, tt_to_tdb};

// ---------------------------------------------------------------------------------------
// Angles
// ---------------------------------------------------------------------------------------

/// `x` in `[0, period)`; values within 1e-13 of 0 become 0.
fn norm(x: f64, period: f64) -> f64 {
    let y = x % period;
    let y = if y.abs() < 1e-13 { 0.0 } else { y };
    if y < 0.0 { y + period } else { y }
}

fn half_range(x: f64, period: f64) -> f64 {
    let d = norm(x, period);
    if d >= period / 2.0 { d - period } else { d }
}

pub(crate) fn degnorm(x: f64) -> f64 {
    norm(x, 360.0)
}

/// Signed difference `a − b` in `[−180, 180)`.
pub(crate) fn difdeg2n(a: f64, b: f64) -> f64 {
    half_range(a - b, 360.0)
}

#[unsafe(no_mangle)]
pub extern "C" fn swe_degnorm(x: f64) -> f64 {
    degnorm(x)
}

#[unsafe(no_mangle)]
pub extern "C" fn swe_radnorm(x: f64) -> f64 {
    norm(x, TAU)
}

#[unsafe(no_mangle)]
pub extern "C" fn swe_difdegn(p1: f64, p2: f64) -> f64 {
    degnorm(p1 - p2)
}

#[unsafe(no_mangle)]
pub extern "C" fn swe_difdeg2n(p1: f64, p2: f64) -> f64 {
    difdeg2n(p1, p2)
}

#[unsafe(no_mangle)]
pub extern "C" fn swe_difrad2n(p1: f64, p2: f64) -> f64 {
    half_range(p1 - p2, TAU)
}

#[unsafe(no_mangle)]
pub extern "C" fn swe_deg_midp(x1: f64, x0: f64) -> f64 {
    degnorm(x0 + difdeg2n(x1, x0) / 2.0)
}

#[unsafe(no_mangle)]
pub extern "C" fn swe_rad_midp(x1: f64, x0: f64) -> f64 {
    norm(x0 + half_range(x1 - x0, TAU) / 2.0, TAU)
}

/// Rotates a direction (and, with `n = 6`, its speed) about the x axis by `eps_deg`.
fn cotrans(x: &[f64], eps_deg: f64) -> [f64; 6] {
    let (sl, cl) = x[0].to_radians().sin_cos();
    let (sb, cb) = x[1].to_radians().sin_cos();
    let (se, ce) = eps_deg.to_radians().sin_cos();
    let rot = |v: [f64; 3]| [v[0], v[1] * ce + v[2] * se, -v[1] * se + v[2] * ce];
    let p = rot([cb * cl, cb * sl, sb]);
    let rho = p[0].hypot(p[1]);
    let mut out = [degnorm(p[1].atan2(p[0]).to_degrees()), p[2].atan2(rho).to_degrees(), x[2], 0.0, 0.0, 0.0];
    if x.len() > 5 {
        let (dl, db) = (x[3], x[4]);
        let v = rot([-sb * cl * db - cb * sl * dl, -sb * sl * db + cb * cl * dl, cb * db]);
        if rho > 1e-15 {
            out[3] = (p[0] * v[1] - p[1] * v[0]) / (rho * rho);
            out[4] = (v[2] * rho * rho - p[2] * (p[0] * v[0] + p[1] * v[1])) / rho;
        }
        out[5] = x[5];
    }
    out
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_cotrans(xpo: *const f64, xpn: *mut f64, eps: f64) {
    if xpo.is_null() || xpn.is_null() {
        return;
    }
    let out = cotrans(unsafe { std::slice::from_raw_parts(xpo, 3) }, eps);
    unsafe { std::ptr::copy_nonoverlapping(out.as_ptr(), xpn, 3) };
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_cotrans_sp(xpo: *const f64, xpn: *mut f64, eps: f64) {
    if xpo.is_null() || xpn.is_null() {
        return;
    }
    let out = cotrans(unsafe { std::slice::from_raw_parts(xpo, 6) }, eps);
    unsafe { std::ptr::copy_nonoverlapping(out.as_ptr(), xpn, 6) };
}

// ---------------------------------------------------------------------------------------
// Centiseconds (1/100 arc second or second of time)
// ---------------------------------------------------------------------------------------

const CS_DEG: i32 = 360_000;
const CS_CIRCLE: i32 = 360 * CS_DEG;

#[unsafe(no_mangle)]
pub extern "C" fn swe_csnorm(p: c_int) -> c_int {
    p.rem_euclid(CS_CIRCLE)
}

#[unsafe(no_mangle)]
pub extern "C" fn swe_difcsn(p1: c_int, p2: c_int) -> c_int {
    (p1 as i64 - p2 as i64).rem_euclid(CS_CIRCLE as i64) as c_int
}

#[unsafe(no_mangle)]
pub extern "C" fn swe_difcs2n(p1: c_int, p2: c_int) -> c_int {
    let d = swe_difcsn(p1, p2);
    if d >= CS_CIRCLE / 2 { d - CS_CIRCLE } else { d }
}

/// Rounds to whole seconds, but never up into the next zodiac sign.
#[unsafe(no_mangle)]
pub extern "C" fn swe_csroundsec(x: c_int) -> c_int {
    let t = (x as i64 + 50) / 100 * 100;
    let sign = 30 * CS_DEG as i64;
    (if t > x as i64 && t % sign == 0 { t - 100 } else { t }) as c_int
}

#[unsafe(no_mangle)]
pub extern "C" fn swe_d2l(x: f64) -> c_int {
    x.round() as c_int // halves away from zero
}

/// Monday = 0 … Sunday = 6.
#[unsafe(no_mangle)]
pub extern "C" fn swe_day_of_week(jd: f64) -> c_int {
    (jd + 0.5).floor().rem_euclid(7.0) as c_int
}

/// Writes `s` and a final NUL; the caller provides the space the manual asks for.
unsafe fn put(dst: *mut c_char, s: &str) -> *mut c_char {
    if !dst.is_null() {
        unsafe {
            std::ptr::copy_nonoverlapping(s.as_ptr() as *const c_char, dst, s.len());
            *dst.add(s.len()) = 0;
        }
    }
    dst
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_cs2timestr(t: c_int, sep: c_int, suppress_zero: c_int, a: *mut c_char) -> *mut c_char {
    let s = (t as i64 + 50).div_euclid(100).rem_euclid(86_400);
    let c = sep as u8 as char;
    let mut out = format!("{:02}{c}{:02}", s / 3600, s / 60 % 60);
    if suppress_zero == 0 || s % 60 != 0 {
        out += &format!("{c}{:02}", s % 60);
    }
    unsafe { put(a, &out) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_cs2lonlatstr(t: c_int, pchar: c_char, mchar: c_char, s: *mut c_char) -> *mut c_char {
    let c = (if t < 0 { mchar } else { pchar }) as u8 as char;
    let sec = ((t as i64).abs() + 50) / 100;
    let mut out = format!("{}{c}{:02}", sec / 3600, sec / 60 % 60);
    if sec % 60 != 0 {
        out += &format!("'{:02}", sec % 60);
    }
    unsafe { put(s, &out) }
}

/// Degrees within the zodiac sign.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_cs2degstr(t: c_int, a: *mut c_char) -> *mut c_char {
    let s = (swe_csroundsec(t) as i64 / 100).rem_euclid(30 * 3600);
    unsafe { put(a, &format!("{:2}°{:02}'{:02}", s / 3600, s / 60 % 60, s % 60)) }
}

// ---------------------------------------------------------------------------------------
// Names and files
// ---------------------------------------------------------------------------------------

#[unsafe(no_mangle)]
pub extern "C" fn swe_house_name(hsys: c_int) -> *const c_char {
    let name = match hsys as u8 {
        b'i' => c"Sunshine/alt.",
        h => match h.to_ascii_uppercase() {
            b'A' | b'E' => c"equal",
            b'B' => c"Alcabitius",
            b'C' => c"Campanus",
            b'D' => c"equal (MC)",
            b'F' => c"Carter poli-equ.",
            b'G' => c"Gauquelin sectors",
            b'H' => c"horizon/azimut",
            b'I' => c"Sunshine",
            b'J' => c"Savard-A",
            b'K' => c"Koch",
            b'L' => c"Pullen SD",
            b'M' => c"Morinus",
            b'N' => c"equal/1=Aries",
            b'O' => c"Porphyry",
            b'Q' => c"Pullen SR",
            b'R' => c"Regiomontanus",
            b'S' => c"Sripati",
            b'T' => c"Polich/Page",
            b'U' => c"Krusinski-Pisa-Goelzer",
            b'V' => c"equal/Vehlow",
            b'W' => c"equal/ whole sign",
            b'X' => c"axial rotation system/Meridian houses",
            b'Y' => c"APC houses",
            _ => c"Placidus",
        },
    };
    name.as_ptr()
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_get_library_path(spath: *mut c_char) -> *mut c_char {
    #[cfg(unix)]
    let path = {
        let mut info: libc::Dl_info = unsafe { std::mem::zeroed() };
        let own = swe_get_library_path as *const libc::c_void;
        if unsafe { libc::dladdr(own, &mut info) } != 0 && !info.dli_fname.is_null() {
            unsafe { std::ffi::CStr::from_ptr(info.dli_fname) }.to_string_lossy().into_owned()
        } else {
            String::new()
        }
    };
    #[cfg(not(unix))]
    let path = std::env::current_exe().map(|p| p.to_string_lossy().into_owned()).unwrap_or_default();
    let end = path.char_indices().map(|(i, c)| i + c.len_utf8()).take_while(|&i| i < 255).last().unwrap_or(0);
    unsafe { put(spath, &path[..end]) }
}

/// Always NULL ("no data"): positions come from one JPL DE441 data set, not from `*.se1`/`*.se3` files.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_get_current_file_data(
    _ifno: c_int,
    _tfstart: *mut f64,
    _tfend: *mut f64,
    _denum: *mut c_int,
) -> *const c_char {
    std::ptr::null()
}

// ---------------------------------------------------------------------------------------
// Dates and solar time
// ---------------------------------------------------------------------------------------

/// Julian day of a date; returns -1 (with the day number still set) when the date is not legal.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_date_conversion(
    y: c_int,
    m: c_int,
    d: c_int,
    hour: f64,
    c: c_char,
    tjd: *mut f64,
) -> c_int {
    let greg = (c as u8 == b'g') as i32;
    let jd = julday(y, m, d, hour, greg);
    if !tjd.is_null() {
        unsafe { *tjd = jd };
    }
    let (ry, rm, rd, _) = revjul(jd, greg);
    if (ry, rm, rd) == (y, m, d) { 0 } else { -1 }
}

/// UT for a Terrestrial Time, with the ΔT model in force.
pub(crate) fn ut_from_tt(tt: f64, iflag: i32) -> f64 {
    let model = current_state_snapshot().deltat_model;
    let mut ut = tt;
    for _ in 0..4 {
        ut = tt - deltat_days(ut, model, iflag);
    }
    ut
}

#[unsafe(no_mangle)]
pub extern "C" fn swe_sidtime0(tjd_ut: f64, eps: f64, nut: f64) -> f64 {
    let snap = current_state_snapshot();
    let tt = tjd_ut + deltat_days(tjd_ut, snap.deltat_model, 0);
    gast_hours(tjd_ut, tt, nut.to_radians(), eps.to_radians(), snap.sidt_model)
}

/// Equation of time, apparent minus mean solar time, in days.
fn equation_of_time(tjd_ut: f64) -> Result<f64, String> {
    let (sun, _) = calc_internal(tjd_ut, true, SE_SUN as i32, (SEFLG_SWIEPH | SEFLG_EQUATORIAL) as i32)?;
    let hour_angle = unsafe { crate::astrometry::swe_sidtime(tjd_ut) } / 24.0 - sun[0] / 360.0;
    let e = hour_angle - (tjd_ut - tjd_ut.floor()); // JD fractions count from noon, like hour angles
    Ok(e - e.round())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_time_equ(tjd_ut: f64, e: *mut f64, serr: *mut c_char) -> c_int {
    unsafe { store(equation_of_time(tjd_ut), e, serr) }
}

unsafe fn store(r: Result<f64, String>, out: *mut f64, serr: *mut c_char) -> c_int {
    match r {
        Ok(v) if !out.is_null() => {
            unsafe { *out = v };
            0
        }
        Ok(_) => {
            write_c_err(serr, "Null output pointer");
            -1
        }
        Err(msg) => {
            write_c_err(serr, &msg);
            -1
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_lmt_to_lat(tjd_lmt: f64, geolon: f64, tjd_lat: *mut f64, serr: *mut c_char) -> c_int {
    unsafe { store(equation_of_time(tjd_lmt - geolon / 360.0).map(|e| tjd_lmt + e), tjd_lat, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_lat_to_lmt(tjd_lat: f64, geolon: f64, tjd_lmt: *mut f64, serr: *mut c_char) -> c_int {
    let solve = || {
        let mut lmt = tjd_lat;
        for _ in 0..4 {
            lmt = tjd_lat - equation_of_time(lmt - geolon / 360.0)?;
        }
        Ok(lmt)
    };
    unsafe { store(solve(), tjd_lmt, serr) }
}

// ---------------------------------------------------------------------------------------
// Terrestrial Time variants of existing functions, and ayanamsha wrappers
// ---------------------------------------------------------------------------------------

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_nod_aps(
    tjd_et: f64,
    ipl: c_int,
    iflag: c_int,
    method: c_int,
    xnasc: *mut f64,
    xndsc: *mut f64,
    xperi: *mut f64,
    xaphe: *mut f64,
    serr: *mut c_char,
) -> c_int {
    let ut = ut_from_tt(tjd_et, iflag);
    unsafe { crate::astrometry::swe_nod_aps_ut(ut, ipl, iflag, method, xnasc, xndsc, xperi, xaphe, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_pheno(
    tjd_et: f64,
    ipl: c_int,
    iflag: c_int,
    attr: *mut f64,
    serr: *mut c_char,
) -> c_int {
    unsafe { crate::astrometry::swe_pheno_ut(ut_from_tt(tjd_et, iflag), ipl, iflag, attr, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_get_ayanamsa_ex(tjd_et: f64, iflag: c_int, daya: *mut f64, serr: *mut c_char) -> c_int {
    unsafe { crate::astrometry::swe_get_ayanamsa_ex_ut(ut_from_tt(tjd_et, iflag), iflag, daya, serr) }
}

/// The old functions give the ayanamsha without nutation.
#[unsafe(no_mangle)]
pub extern "C" fn swe_get_ayanamsa_ut(tjd_ut: f64) -> f64 {
    let mut aya = 0.0;
    let flags = (SEFLG_SWIEPH | SEFLG_NONUT) as i32;
    unsafe { crate::astrometry::swe_get_ayanamsa_ex_ut(tjd_ut, flags, &mut aya, std::ptr::null_mut()) };
    aya
}

#[unsafe(no_mangle)]
pub extern "C" fn swe_get_ayanamsa(tjd_et: f64) -> f64 {
    swe_get_ayanamsa_ut(ut_from_tt(tjd_et, 0))
}

// ---------------------------------------------------------------------------------------
// Fixed stars
// ---------------------------------------------------------------------------------------

/// Star for the old functions: a name is a prefix; numbers and `,designation` work as in the new ones.
pub(crate) fn old_lookup(query: &str) -> Option<StarRow> {
    let blob = mounted_blob()?;
    let q = query.trim();
    let name = q.split(',').next().unwrap_or("").trim();
    if name.is_empty() || name.parse::<usize>().is_ok() {
        return blob.lookup_star(q).cloned();
    }
    blob.lookup_star(name).or_else(|| blob.lookup_star_prefix(name)).cloned()
}

unsafe fn star_arg(star: *const c_char) -> String {
    if star.is_null() {
        return String::new();
    }
    unsafe { std::ffi::CStr::from_ptr(star) }.to_string_lossy().into_owned()
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_fixstar_ut(
    star: *mut c_char,
    tjd_ut: f64,
    iflag: c_int,
    xx: *mut f64,
    serr: *mut c_char,
) -> c_int {
    ensure_auto_mounted(None);
    let query = unsafe { star_arg(star) };
    let Some(row) = old_lookup(&query) else {
        write_c_err(serr, &format!("star {query} not found"));
        return -1;
    };
    let mut buf = [0 as c_char; 96];
    unsafe { put(buf.as_mut_ptr(), &format!(",{}", row.key)) };
    let rc = unsafe { crate::astrometry::swe_fixstar2_ut(buf.as_mut_ptr(), tjd_ut, iflag, xx, serr) };
    if rc >= 0 {
        let full: String = format!("{},{}", row.name, row.key).chars().take(40).collect();
        unsafe { put(star, &full) };
    }
    rc
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_fixstar(
    star: *mut c_char,
    tjd_et: f64,
    iflag: c_int,
    xx: *mut f64,
    serr: *mut c_char,
) -> c_int {
    unsafe { swe_fixstar_ut(star, ut_from_tt(tjd_et, iflag), iflag, xx, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_fixstar2(
    star: *mut c_char,
    tjd_et: f64,
    iflag: c_int,
    xx: *mut f64,
    serr: *mut c_char,
) -> c_int {
    unsafe { crate::astrometry::swe_fixstar2_ut(star, ut_from_tt(tjd_et, iflag), iflag, xx, serr) }
}

unsafe fn star_mag(star: *mut c_char, mag: *mut f64, serr: *mut c_char, old: bool) -> c_int {
    ensure_auto_mounted(None);
    let query = unsafe { star_arg(star) };
    let row = if old { old_lookup(&query) } else { mounted_blob().and_then(|b| b.lookup_star(&query).cloned()) };
    let Some(row) = row else {
        write_c_err(serr, &format!("star {query} not found"));
        return -1;
    };
    if mag.is_null() {
        write_c_err(serr, "Null output pointer");
        return -1;
    }
    let full: String = format!("{},{}", row.name, row.key).chars().take(if old { 40 } else { 80 }).collect();
    unsafe {
        *mag = row.vmag;
        put(star, &full);
    }
    0
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_fixstar_mag(star: *mut c_char, mag: *mut f64, serr: *mut c_char) -> c_int {
    unsafe { star_mag(star, mag, serr, true) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_fixstar2_mag(star: *mut c_char, mag: *mut f64, serr: *mut c_char) -> c_int {
    unsafe { star_mag(star, mag, serr, false) }
}

// ---------------------------------------------------------------------------------------
// Crossings
// ---------------------------------------------------------------------------------------

/// Next time (previous with `dir < 0`) a body with steadily growing longitude reaches `target` degrees.
fn crossing(t0: f64, is_ut: bool, ipl: i32, iflag: i32, target: f64, dir: i32) -> Result<f64, String> {
    let flags = ((iflag as u32) & !(SEFLG_RADIANS | SEFLG_XYZ) | SEFLG_SPEED) as i32;
    let at = |t: f64| calc_internal(t, is_ut, ipl, flags).map(|(x, _)| (x[0], x[3]));
    let mut t = t0;
    let (mut lon, mut speed) = at(t)?;
    let mut rest = degnorm(target - lon);
    if dir < 0 {
        rest = if rest == 0.0 { 0.0 } else { rest - 360.0 };
    }
    // Walk in steps of at most 30 degrees, so that the whole way is counted even on eccentric orbits.
    // The Sun's speed varies by only ~3.4%, so it may stride 150 (under the 180 that difdeg2n can count).
    let max_step = if ipl == SE_SUN as i32 { 150.0 } else { 30.0 };
    for _ in 0..200 {
        if speed == 0.0 || !speed.is_finite() {
            break;
        }
        t += rest.clamp(-max_step, max_step) / speed;
        let (l, s) = at(t)?;
        rest -= difdeg2n(l, lon);
        (lon, speed) = (l, s);
        if difdeg2n(target, lon).abs() < 1e-9 && rest.abs() < 1.0 {
            return Ok(t);
        }
        if rest.abs() < 1.0 {
            rest = difdeg2n(target, lon);
        }
    }
    if rest.abs() < 1e-6 { Ok(t) } else { Err(format!("crossing of {target} degrees not found for body {ipl}")) }
}

unsafe fn cross_result(r: Result<f64, String>, t0: f64, serr: *mut c_char) -> f64 {
    r.unwrap_or_else(|msg| {
        write_c_err(serr, &msg);
        t0 - 1.0
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_solcross(x2cross: f64, tjd_et: f64, iflag: c_int, serr: *mut c_char) -> f64 {
    unsafe { cross_result(crossing(tjd_et, false, SE_SUN as i32, iflag, x2cross, 1), tjd_et, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_solcross_ut(x2cross: f64, tjd_ut: f64, iflag: c_int, serr: *mut c_char) -> f64 {
    unsafe { cross_result(crossing(tjd_ut, true, SE_SUN as i32, iflag, x2cross, 1), tjd_ut, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_mooncross(x2cross: f64, tjd_et: f64, iflag: c_int, serr: *mut c_char) -> f64 {
    unsafe { cross_result(crossing(tjd_et, false, SE_MOON as i32, iflag, x2cross, 1), tjd_et, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_mooncross_ut(x2cross: f64, tjd_ut: f64, iflag: c_int, serr: *mut c_char) -> f64 {
    unsafe { cross_result(crossing(tjd_ut, true, SE_MOON as i32, iflag, x2cross, 1), tjd_ut, serr) }
}

unsafe fn mooncross_node(
    t0: f64,
    is_ut: bool,
    iflag: i32,
    xlon: *mut f64,
    xlat: *mut f64,
    serr: *mut c_char,
) -> f64 {
    let flags = ((iflag as u32) & !(SEFLG_RADIANS | SEFLG_XYZ | SEFLG_EQUATORIAL) | SEFLG_SPEED) as i32;
    let find = || -> Result<(f64, [f64; 6]), String> {
        let at = |t: f64| calc_internal(t, is_ut, SE_MOON as i32, flags).map(|(x, _)| x);
        let (mut a, mut la) = (t0, at(t0)?[1]);
        for _ in 0..40 {
            let mut b = a + 1.0;
            let lb = at(b)?[1];
            if (la > 0.0) != (lb > 0.0) {
                let mut x = at(a)?;
                let mut t = a;
                for _ in 0..60 {
                    if (x[1] > 0.0) == (la > 0.0) { a = t } else { b = t }
                    if x[1].abs() < 1e-10 || b - a < 1e-10 {
                        break;
                    }
                    let newton = t - x[1] / x[4];
                    t = if newton > a && newton < b { newton } else { 0.5 * (a + b) };
                    x = at(t)?;
                }
                return Ok((t, x));
            }
            (a, la) = (b, lb);
        }
        Err("no crossing of the Moon over its node found".to_string())
    };
    match find() {
        Ok((t, x)) => {
            for (p, v) in [(xlon, x[0]), (xlat, x[1])] {
                if !p.is_null() {
                    unsafe { *p = v };
                }
            }
            t
        }
        Err(msg) => unsafe { cross_result(Err(msg), t0, serr) },
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_mooncross_node(
    tjd_et: f64,
    iflag: c_int,
    xlon: *mut f64,
    xlat: *mut f64,
    serr: *mut c_char,
) -> f64 {
    unsafe { mooncross_node(tjd_et, false, iflag, xlon, xlat, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_mooncross_node_ut(
    tjd_ut: f64,
    iflag: c_int,
    xlon: *mut f64,
    xlat: *mut f64,
    serr: *mut c_char,
) -> f64 {
    unsafe { mooncross_node(tjd_ut, true, iflag, xlon, xlat, serr) }
}

unsafe fn helio_cross(
    ipl: i32,
    x2cross: f64,
    t0: f64,
    is_ut: bool,
    iflag: i32,
    dir: i32,
    jx: *mut f64,
    serr: *mut c_char,
) -> c_int {
    let i = ipl as u32;
    if ipl < 0 || matches!(i, SE_SUN | SE_MOON | SE_MEAN_NODE..=SE_OSCU_APOG | SE_INTP_APOG | SE_INTP_PERG) {
        write_c_err(serr, &format!("heliocentric crossing is not possible for body {ipl}"));
        return -1;
    }
    unsafe { store(crossing(t0, is_ut, ipl, iflag | SEFLG_HELCTR as i32, x2cross, dir), jx, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_helio_cross(
    ipl: c_int,
    x2cross: f64,
    tjd_et: f64,
    iflag: c_int,
    dir: c_int,
    jx: *mut f64,
    serr: *mut c_char,
) -> c_int {
    unsafe { helio_cross(ipl, x2cross, tjd_et, false, iflag, dir, jx, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_helio_cross_ut(
    ipl: c_int,
    x2cross: f64,
    tjd_ut: f64,
    iflag: c_int,
    dir: c_int,
    jx: *mut f64,
    serr: *mut c_char,
) -> c_int {
    unsafe { helio_cross(ipl, x2cross, tjd_ut, true, iflag, dir, jx, serr) }
}

// ---------------------------------------------------------------------------------------
// Planetocentric positions
// ---------------------------------------------------------------------------------------

/// Position of `ipl` seen from the centre of `iplctr`, as a vector (AU) in the requested frame.
fn pctr_vector(tt: f64, ipl: i32, iplctr: i32, flags: u32) -> Result<[f64; 3], String> {
    let tdb = tt_to_tdb(tt);
    let sub = |a: [f64; 3], b: [f64; 3]| [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
    let len = |a: [f64; 3]| (a[0] * a[0] + a[1] * a[1] + a[2] * a[2]).sqrt();
    let (obs, obs_v, _) = eval_body_ssb_icrs(iplctr, tdb, flags as i32)?;
    let mut target = eval_body_ssb_icrs(ipl, tdb, flags as i32)?.0;
    if flags & SEFLG_TRUEPOS == 0 {
        for _ in 0..3 {
            let light = len(sub(target, obs)) / C_AUD;
            target = eval_body_ssb_icrs(ipl, tdb - light, flags as i32)?.0;
        }
    }
    let rel = sub(target, obs);
    let dist = len(rel);
    if dist == 0.0 {
        return Err("target and center body are the same".to_string());
    }
    let mut u = [rel[0] / dist, rel[1] / dist, rel[2] / dist];
    if flags & (SEFLG_TRUEPOS | SEFLG_NOGDEFL) == 0 && ipl != SE_SUN as i32 && iplctr != SE_SUN as i32 {
        let sun = eval_body_ssb_icrs(SE_SUN as i32, tdb, flags as i32)?.0;
        u = apply_deflection(u, sub(target, sun), sub(obs, sun), TWO_GM_SUN_OVER_C2);
    }
    if flags & (SEFLG_TRUEPOS | SEFLG_NOABERR) == 0 {
        u = apply_aberration(u, obs_v);
    }
    let v = transform_icrs_to_requested(u, tt, flags, current_state_snapshot());
    Ok([v[0] * dist, v[1] * dist, v[2] * dist])
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_calc_pctr(
    tjd: f64,
    ipl: c_int,
    iplctr: c_int,
    iflag: c_int,
    xxret: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if xxret.is_null() || !tjd.is_finite() {
        write_c_err(serr, "Invalid parameter in swe_calc_pctr");
        return -1;
    }
    if ipl == iplctr {
        write_c_err(serr, &format!("ipl and iplctr (= {ipl}) must not be identical"));
        return -1;
    }
    ensure_auto_mounted(None);
    let mut flags = (iflag as u32) & !(SEFLG_HELCTR | SEFLG_BARYCTR | SEFLG_TOPOCTR | SEFLG_EPHE_FLAGS) | SEFLG_SWIEPH;
    if flags & (SEFLG_J2000 | SEFLG_SIDEREAL) != 0 {
        flags |= SEFLG_NONUT;
    }
    if flags & SEFLG_TRUEPOS != 0 {
        flags |= SEFLG_NOGDEFL | SEFLG_NOABERR;
    }
    let solve = || -> Result<[f64; 6], String> {
        let p = pctr_vector(tjd, ipl, iplctr, flags)?;
        let h = 0.005;
        let mut v = [0.0; 3];
        if flags & SEFLG_SPEED != 0 {
            let (a, b) = (pctr_vector(tjd - h, ipl, iplctr, flags)?, pctr_vector(tjd + h, ipl, iplctr, flags)?);
            for k in 0..3 {
                v[k] = (b[k] - a[k]) / (2.0 * h);
            }
        }
        if flags & SEFLG_XYZ != 0 {
            return Ok([p[0], p[1], p[2], v[0], v[1], v[2]]);
        }
        let rho2 = p[0] * p[0] + p[1] * p[1];
        let (rho, r) = (rho2.sqrt(), (rho2 + p[2] * p[2]).sqrt());
        let pv = p[0] * v[0] + p[1] * v[1];
        let k = if flags & SEFLG_RADIANS != 0 { 1.0 } else { 180.0 / PI };
        Ok([
            norm(p[1].atan2(p[0]), TAU) * k,
            p[2].atan2(rho) * k,
            r,
            (p[0] * v[1] - p[1] * v[0]) / rho2 * k,
            (v[2] * rho2 - p[2] * pv) / (rho * r * r) * k,
            (pv + p[2] * v[2]) / r,
        ])
    };
    match solve() {
        Ok(x) => {
            unsafe { std::ptr::copy_nonoverlapping(x.as_ptr(), xxret, 6) };
            flags as c_int
        }
        Err(msg) => {
            write_c_err(serr, &msg);
            -1
        }
    }
}
