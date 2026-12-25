//! Exact astronomical time scales, calendar conversions, ΔT models, TT↔TDB, and ERA/GMST/GAST (Apache-2.0).
//!
//! - Calendar conversions: Richards 64-bit integer proleptic Gregorian & Julian algorithm.
//! - ΔT (`TT - UT1`): Observed USNO IERS EOP + TAI-UTC (`1973–2027`), USNO historic/predicted table (`1657–2033`),
//!   Morrison, Stephenson, Hohenkerk & Zawilski (2020 Addendum) spline (`-720..2019`) and the Horizons
//!   long-term parabola before `-720`, plus the Astronomical Almanac future cubic; the legacy
//!   Stephenson, Morrison & Hohenkerk (2016) table and Espenak-Meeus (2006) & classical models remain
//!   selectable for cross-checks.
//! - `TT <-> TDB`: Fairhead & Bretagnon (1990) analytical relativistic clock transformation.
//! - `ERA / GMST / GAST`: Capitaine, Wallace & Chapront (2003) / IAU 2006 with IERS 2010 Eq. of Equinoxes complementary terms.

#![allow(clippy::excessive_precision)]

use std::f64::consts::{PI, TAU};

use crate::bindings::{
    SEFLG_SWIEPH, SEMOD_DELTAT_ESPENAK_MEEUS_2006,
    SEMOD_DELTAT_MORRISON_STEPHENSON_2004, SEMOD_DELTAT_STEPHENSON_1997,
    SEMOD_DELTAT_STEPHENSON_ETC_2016, SEMOD_DELTAT_STEPHENSON_ETC_2020,
    SEMOD_DELTAT_STEPHENSON_MORRISON_1984,
    SEMOD_SIDT_IAU_1976, SEMOD_SIDT_IAU_2006, SEMOD_SIDT_LONGTERM,
    SE_GREG_CAL,
};
use crate::blob::{ensure_auto_mounted, mounted_blob};
use crate::nutation_tables::IERS2010_EE_COMP;
use crate::time_tables::{AA_DELTAT_YEARLY_1620, DELTAT_AA_ANNUAL, SMH2016_SPLINE, SMH2020_SPLINE};

pub const J2000: f64 = 2_451_545.0;
pub const MJD_EPOCH: f64 = 2_400_000.5;
pub const SEC_PER_DAY: f64 = 86_400.0;
pub const ASEC2RAD: f64 = PI / (180.0 * 3600.0);

/// Converts calendar `(year, month, day, hour)` to Julian Day (`gregflag`: `1` = Gregorian, `0` = Julian).
#[inline]
pub fn julday(year: i32, month: i32, day: i32, hour: f64, gregflag: i32) -> f64 {
    let mut y = year as i64;
    let mut m = month as i64;
    let d = day as i64;
    if m <= 2 {
        y -= 1;
        m += 12;
    }
    let jdn: i64 = if gregflag == SE_GREG_CAL as i32 {
        // Richards proleptic Gregorian JDN formula using Euclidean division for negative years
        let a = y.div_euclid(100);
        let b = 2 - a + a.div_euclid(4);
        ((36525 * (y + 4716)).div_euclid(100)) + ((306001 * (m + 1)).div_euclid(10000)) + d + b - 1524
    } else {
        ((36525 * (y + 4716)).div_euclid(100)) + ((306001 * (m + 1)).div_euclid(10000)) + d - 1524
    };
    (jdn as f64) - 0.5 + hour / 24.0
}

/// Converts Julian Day back to `(year, month, day, hour_ut)`.
#[inline]
pub fn revjul(jd: f64, gregflag: i32) -> (i32, i32, i32, f64) {
    let jdp = jd + 0.5;
    let z = jdp.floor() as i64;
    let f = jdp - (z as f64);
    let a = if gregflag == SE_GREG_CAL as i32 {
        let alpha = ((z as f64 - 1_867_216.25) / 36_524.25).floor() as i64;
        z + 1 + alpha - alpha.div_euclid(4)
    } else {
        z
    };
    let b = a + 1524;
    let c = ((b as f64 - 122.1) / 365.25).floor() as i64;
    let d = (365.25 * (c as f64)).floor() as i64;
    let e = ((b - d) as f64 / 30.6001).floor() as i64;

    let day = (b - d - (30.6001 * (e as f64)).floor() as i64) as i32;
    let month = (if e < 14 { e - 1 } else { e - 13 }) as i32;
    let year = (if month > 2 { c - 4716 } else { c - 4715 }) as i32;
    (year, month, day, f * 24.0)
}

#[inline]
pub fn jd_to_decimal_year(jd: f64) -> f64 {
    if !jd.is_finite() {
        return 2000.0;
    }
    let (y, _, _, _) = revjul(jd, SE_GREG_CAL as i32);
    let j0 = julday(y, 1, 1, 0.0, SE_GREG_CAL as i32);
    let j1 = julday(y + 1, 1, 1, 0.0, SE_GREG_CAL as i32);
    let len = (j1 - j0).max(365.0);
    (y as f64) + (jd - j0) / len
}

/// Fairhead & Bretagnon (1990) TDB - TT in days (max error < 10 microseconds).
#[inline]
pub fn tdb_minus_tt_days(jd_tt: f64) -> f64 {
    let t = (jd_tt - J2000) / 365_250.0; // Julian millennia from J2000
    let k = 1.656_674_564e-3 * (6283.075_849_991_4 * t + 6.240_054_195).sin()
        + 2.241_747_1e-5 * (5753.384_884_896_8 * t + 4.296_977_442).sin()
        + 1.383_979_2e-5 * (12566.151_699_982_8 * t + 6.196_904_410).sin()
        + 4.770_086e-6 * (529.690_965_094_6 * t + 0.444_401_603).sin()
        + 4.676_740e-6 * (6069.776_754_553_4 * t + 4.021_195_093).sin()
        + 2.256_707e-6 * (213.299_095_438_0 * t + 5.543_113_262).sin()
        + 1.694_205e-6 * (-3.523_118_349_0 * t + 5.025_132_748).sin()
        + 1.554_905e-6 * (77713.771_468_120_5 * t + 5.198_467_090).sin();
    k / SEC_PER_DAY
}

#[inline]
pub fn tt_to_tdb(jd_tt: f64) -> f64 {
    jd_tt + tdb_minus_tt_days(jd_tt)
}

#[inline]
pub fn tdb_to_tt(jd_tdb: f64) -> f64 {
    jd_tdb - tdb_minus_tt_days(jd_tdb)
}

/// Evaluates observed/predicted IERS `TAI - UTC` (seconds) from `tai-utc.dat` step records.
pub fn tai_minus_utc(jd_utc: f64) -> Option<f64> {
    if let Some(blob) = mounted_blob() {
        let steps = &blob.tai_utc;
        if !steps.is_empty() && jd_utc >= steps[0].jd {
            let idx = steps.partition_point(|s| s.jd <= jd_utc).saturating_sub(1);
            let st = steps[idx];
            let mjd = jd_utc - MJD_EPOCH;
            return Some(st.base_sec + (mjd - st.mjd0) * st.drift);
        }
    }
    tai_minus_utc_builtin(jd_utc)
}

/// Official UTC leap-second table from 1972 onward (TAI-UTC seconds). Swiss
/// Ephemeris 3 treats this table as complete, so UTC = TAI - 37 s after
/// 2017-01-01; `swe_deltat.txt` / Delta T handle the slowing Earth rotation.
const BUILTIN_TAI_UTC: &[(f64, f64)] = &[
    (2_441_317.5, 10.0), // 1972-01-01
    (2_441_499.5, 11.0), // 1972-07-01
    (2_441_683.5, 12.0), // 1973-01-01
    (2_442_048.5, 13.0), // 1974-01-01
    (2_442_413.5, 14.0), // 1975-01-01
    (2_442_778.5, 15.0), // 1976-01-01
    (2_443_144.5, 16.0), // 1977-01-01
    (2_443_509.5, 17.0), // 1978-01-01
    (2_443_874.5, 18.0), // 1979-01-01
    (2_444_239.5, 19.0), // 1980-01-01
    (2_444_786.5, 20.0), // 1981-07-01
    (2_445_151.5, 21.0), // 1982-07-01
    (2_445_516.5, 22.0), // 1983-07-01
    (2_446_247.5, 23.0), // 1985-07-01
    (2_447_161.5, 24.0), // 1988-01-01
    (2_447_892.5, 25.0), // 1990-01-01
    (2_448_257.5, 26.0), // 1991-01-01
    (2_448_804.5, 27.0), // 1992-07-01
    (2_449_169.5, 28.0), // 1993-07-01
    (2_449_534.5, 29.0), // 1994-07-01
    (2_450_083.5, 30.0), // 1996-01-01
    (2_450_630.5, 31.0), // 1997-07-01
    (2_451_179.5, 32.0), // 1999-01-01
    (2_453_736.5, 33.0), // 2006-01-01
    (2_454_832.5, 34.0), // 2009-01-01
    (2_456_109.5, 35.0), // 2012-07-01
    (2_457_204.5, 36.0), // 2015-07-01
    (2_457_754.5, 37.0), // 2017-01-01
];

fn tai_minus_utc_builtin(jd_utc: f64) -> Option<f64> {
    if jd_utc < BUILTIN_TAI_UTC[0].0 {
        return None;
    }
    let idx = BUILTIN_TAI_UTC
        .partition_point(|s| s.0 <= jd_utc)
        .saturating_sub(1);
    Some(BUILTIN_TAI_UTC[idx].1)
}

/// Returns the `(jd, tai_minus_utc)` steps from 1972 onward, preferring a
/// mounted blob's `tai-utc.dat` records and falling back to the built-in table.
fn modern_tai_steps() -> Vec<(f64, f64)> {
    if let Some(blob) = mounted_blob() {
        if !blob.tai_utc.is_empty() {
            let mut out: Vec<(f64, f64)> = blob
                .tai_utc
                .iter()
                .filter(|s| s.jd >= 2_441_317.5)
                .map(|s| (s.jd, s.base_sec))
                .collect();
            if !out.is_empty() {
                out.sort_by(|a, b| a.0.total_cmp(&b.0));
                return out;
            }
        }
    }
    BUILTIN_TAI_UTC.to_vec()
}

const JD_1972_01_01: f64 = 2_441_317.5;
const TT_MINUS_UTC_BASE: f64 = 32.184;

fn deltat_days_for_utc(jd_ut: f64) -> f64 {
    let snap = crate::cache::current_state_snapshot();
    deltat_days(jd_ut, snap.deltat_model, SEFLG_SWIEPH as i32)
}

/// Pure UTC-to-JD conversion (TT, UT1) for `swe_utc_to_jd`.
pub fn utc_to_jd_vals(
    y: i32,
    month: i32,
    day: i32,
    hour: i32,
    minute: i32,
    sec: f64,
    gregflag: i32,
) -> Result<(f64, f64), String> {
    if !(1..=12).contains(&month) || !(1..=31).contains(&day) || !sec.is_finite() {
        return Err("invalid date in swe_utc_to_jd".to_string());
    }
    ensure_auto_mounted(None);
    let day_hours = hour as f64 + (minute as f64 + sec / 60.0) / 60.0;
    let jd_utc = julday(y, month, day, day_hours, gregflag);
    if !jd_utc.is_finite() {
        return Err("invalid date in swe_utc_to_jd".to_string());
    }
    // Before 1972 UTC was kept close to UT1; Swiss Ephemeris treats the civil
    // input as UT1 and returns TT = UT1 + Delta T.
    let day_start = julday(y, month, day, 0.0, gregflag);
    if day_start < JD_1972_01_01 {
        let dt = deltat_days_for_utc(jd_utc);
        return Ok((jd_utc + dt, jd_utc));
    }
    let tai = tai_minus_utc(day_start)
        .or_else(|| tai_minus_utc_builtin(day_start))
        .ok_or_else(|| "TAI-UTC unavailable in swe_utc_to_jd".to_string())?;
    let tt = jd_utc + (TT_MINUS_UTC_BASE + tai) / SEC_PER_DAY;
    // UT1 = TT - Delta T, iterated as recommended in the manual.
    let mut ut = tt;
    for _ in 0..3 {
        ut = tt - deltat_days_for_utc(ut);
    }
    Ok((tt, ut))
}

/// Pure TT-to-UTC conversion for `swe_jdet_to_utc`.
pub fn jdet_to_utc_vals(jd_tt: f64, gregflag: i32) -> (i32, i32, i32, i32, i32, f64) {
    ensure_auto_mounted(None);
    let steps = modern_tai_steps();
    // TT threshold for the 1972 start of the modern UTC scale.
    let first_tt = steps[0].0 + (TT_MINUS_UTC_BASE + steps[0].1) / SEC_PER_DAY;
    if jd_tt < first_tt {
        let mut ut = jd_tt;
        for _ in 0..3 {
            ut = jd_tt - deltat_days_for_utc(ut);
        }
        return revjul_utc_fields(ut, gregflag);
    }
    // Select the latest leap-second interval whose TT start is <= jd_tt.
    let mut idx = 0usize;
    for (i, &(jd_step, tai)) in steps.iter().enumerate() {
        let start_tt = jd_step + (TT_MINUS_UTC_BASE + tai) / SEC_PER_DAY;
        if start_tt <= jd_tt {
            idx = i;
        } else {
            break;
        }
    }
    let tai = steps[idx].1;
    let utc = jd_tt - (TT_MINUS_UTC_BASE + tai) / SEC_PER_DAY;
    if idx + 1 < steps.len() {
        let (next_jd, _) = steps[idx + 1];
        if utc >= next_jd - 1e-10 {
            // The instant lies in the inserted leap second 23:59:60.x.
            let leap_start_tt = next_jd + (TT_MINUS_UTC_BASE + tai) / SEC_PER_DAY;
            let frac = ((jd_tt - leap_start_tt) * SEC_PER_DAY).clamp(0.0, 0.999_999_9);
            let (mut y, m, d, _) = revjul(next_jd - 1.0, gregflag);
            y = y;
            return (y, m, d, 23, 59, 60.0 + frac);
        }
    }
    revjul_utc_fields(utc, gregflag)
}

fn revjul_utc_fields(jd: f64, gregflag: i32) -> (i32, i32, i32, i32, i32, f64) {
    let (y, m, d, hour_frac) = revjul(jd, gregflag);
    let mut h = hour_frac.floor() as i32;
    let rem = (hour_frac - h as f64) * 60.0;
    let mut min = rem.floor() as i32;
    let mut sec = (rem - min as f64) * 60.0;
    if sec < 0.0 {
        sec = 0.0;
    }
    if sec >= 60.0 {
        sec -= 60.0;
        min += 1;
    }
    if min >= 60 {
        min -= 60;
        h += 1;
    }
    (y, m, d, h, min, sec)
}

/// Pure UT1-to-UTC conversion for `swe_jdut1_to_utc`.
pub fn jdut1_to_utc_vals(jd_ut: f64, gregflag: i32) -> (i32, i32, i32, i32, i32, f64) {
    ensure_auto_mounted(None);
    let tt = jd_ut + deltat_days_for_utc(jd_ut);
    jdet_to_utc_vals(tt, gregflag)
}

/// Pure time-zone conversion for `swe_utc_time_zone`.
pub fn utc_time_zone_vals(
    y: i32,
    m: i32,
    d: i32,
    h: i32,
    min: i32,
    sec: f64,
    timezone: f64,
) -> (i32, i32, i32, i32, i32, f64) {
    let leap = (60.0..61.0).contains(&sec);
    let day_jd = julday(y, m, d, 0.0, SE_GREG_CAL as i32);
    if leap {
        // Keep the inserted-leap-second label (60.x s) and shift only h/m.
        let total_min = (h as f64) * 60.0 + min as f64 - timezone * 60.0;
        let mut day_shift = (total_min / 1440.0).floor();
        let mut rem = total_min - day_shift * 1440.0;
        if rem < 0.0 {
            rem += 1440.0;
            day_shift -= 1.0;
        }
        if (rem - 1440.0).abs() < 1e-8 {
            rem = 0.0;
            day_shift += 1.0;
        }
        let hh = (rem / 60.0).floor() as i32;
        let mut mm = (rem - hh as f64 * 60.0).round() as i32;
        let mut hh = hh;
        if mm >= 60 {
            mm -= 60;
            hh += 1;
        }
        let (yy, mo, dd, _) = revjul(day_jd + day_shift, SE_GREG_CAL as i32);
        return (yy, mo, dd, hh, mm, sec);
    }
    let total_sec = (h as f64) * 3600.0 + (min as f64) * 60.0 + sec - timezone * 3600.0;
    let mut day_shift = (total_sec / SEC_PER_DAY).floor();
    let mut rem = total_sec - day_shift * SEC_PER_DAY;
    if rem < 0.0 {
        rem += SEC_PER_DAY;
        day_shift -= 1.0;
    }
    if (SEC_PER_DAY - rem).abs() < 1e-8 {
        rem = 0.0;
        day_shift += 1.0;
    }
    let hh = (rem / 3600.0).floor() as i32;
    let rem2 = rem - hh as f64 * 3600.0;
    let mut mm = (rem2 / 60.0).floor() as i32;
    let mut ss = rem2 - mm as f64 * 60.0;
    let mut hh = hh;
    if (60.0 - ss).abs() < 1e-7 {
        ss = 0.0;
        mm += 1;
    }
    if mm >= 60 {
        mm -= 60;
        hh += 1;
    }
    if hh >= 24 {
        hh -= 24;
        day_shift += 1.0;
    }
    let (yy, mo, dd, _) = revjul(day_jd + day_shift, SE_GREG_CAL as i32);
    (yy, mo, dd, hh, mm, ss)
}

fn write_time_err(serr: *mut std::os::raw::c_char, msg: &str) {
    if serr.is_null() {
        return;
    }
    let bytes = msg.as_bytes();
    let n = bytes.len().min(255);
    unsafe {
        std::ptr::copy_nonoverlapping(bytes.as_ptr() as *const std::os::raw::c_char, serr, n);
        *serr.add(n) = 0;
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_utc_to_jd(
    iyear: std::os::raw::c_int,
    imonth: std::os::raw::c_int,
    iday: std::os::raw::c_int,
    ihour: std::os::raw::c_int,
    imin: std::os::raw::c_int,
    dsec: f64,
    gregflag: std::os::raw::c_int,
    dret: *mut f64,
    serr: *mut std::os::raw::c_char,
) -> std::os::raw::c_int {
    if dret.is_null() {
        write_time_err(serr, "swe_utc_to_jd: dret is NULL");
        return -1;
    }
    match utc_to_jd_vals(
        iyear,
        imonth,
        iday,
        ihour,
        imin,
        dsec,
        gregflag,
    ) {
        Ok((tt, ut)) => {
            unsafe {
                *dret = tt;
                *dret.add(1) = ut;
            }
            0
        }
        Err(msg) => {
            write_time_err(serr, &msg);
            -1
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_jdet_to_utc(
    tjd_et: f64,
    gregflag: std::os::raw::c_int,
    iyear: *mut std::os::raw::c_int,
    imonth: *mut std::os::raw::c_int,
    iday: *mut std::os::raw::c_int,
    ihour: *mut std::os::raw::c_int,
    imin: *mut std::os::raw::c_int,
    dsec: *mut f64,
) {
    let (y, m, d, h, mi, s) = jdet_to_utc_vals(tjd_et, gregflag);
    unsafe {
        if !iyear.is_null() {
            *iyear = y;
        }
        if !imonth.is_null() {
            *imonth = m;
        }
        if !iday.is_null() {
            *iday = d;
        }
        if !ihour.is_null() {
            *ihour = h;
        }
        if !imin.is_null() {
            *imin = mi;
        }
        if !dsec.is_null() {
            *dsec = s;
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_jdut1_to_utc(
    tjd_ut: f64,
    gregflag: std::os::raw::c_int,
    iyear: *mut std::os::raw::c_int,
    imonth: *mut std::os::raw::c_int,
    iday: *mut std::os::raw::c_int,
    ihour: *mut std::os::raw::c_int,
    imin: *mut std::os::raw::c_int,
    dsec: *mut f64,
) {
    let (y, m, d, h, mi, s) = jdut1_to_utc_vals(tjd_ut, gregflag);
    unsafe {
        if !iyear.is_null() {
            *iyear = y;
        }
        if !imonth.is_null() {
            *imonth = m;
        }
        if !iday.is_null() {
            *iday = d;
        }
        if !ihour.is_null() {
            *ihour = h;
        }
        if !imin.is_null() {
            *imin = mi;
        }
        if !dsec.is_null() {
            *dsec = s;
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_utc_time_zone(
    iyear: std::os::raw::c_int,
    imonth: std::os::raw::c_int,
    iday: std::os::raw::c_int,
    ihour: std::os::raw::c_int,
    imin: std::os::raw::c_int,
    dsec: f64,
    d_timezone: f64,
    iyear_out: *mut std::os::raw::c_int,
    imonth_out: *mut std::os::raw::c_int,
    iday_out: *mut std::os::raw::c_int,
    ihour_out: *mut std::os::raw::c_int,
    imin_out: *mut std::os::raw::c_int,
    dsec_out: *mut f64,
) {
    let (y, m, d, h, mi, s) =
        utc_time_zone_vals(iyear, imonth, iday, ihour, imin, dsec, d_timezone);
    unsafe {
        if !iyear_out.is_null() {
            *iyear_out = y;
        }
        if !imonth_out.is_null() {
            *imonth_out = m;
        }
        if !iday_out.is_null() {
            *iday_out = d;
        }
        if !ihour_out.is_null() {
            *ihour_out = h;
        }
        if !imin_out.is_null() {
            *imin_out = mi;
        }
        if !dsec_out.is_null() {
            *dsec_out = s;
        }
    }
}

/// Interpolates `(x_arcsec, y_arcsec, ut1_minus_utc_sec)` from USNO `finals2000A.all`.
pub fn interpolate_eop(jd_utc: f64) -> Option<(f64, f64, f64)> {
    let blob = mounted_blob()?;
    let rows = &blob.eop;
    if rows.is_empty() {
        return None;
    }
    let mjd = jd_utc - MJD_EPOCH;
    if mjd < rows[0].mjd || mjd > rows[rows.len() - 1].mjd {
        return None;
    }
    let idx = rows.partition_point(|r| r.mjd <= mjd);
    if idx == 0 {
        let r = rows[0];
        return Some((r.x_arcsec, r.y_arcsec, r.ut1_utc_sec));
    }
    if idx >= rows.len() {
        let r = rows[rows.len() - 1];
        return Some((r.x_arcsec, r.y_arcsec, r.ut1_utc_sec));
    }
    let a = rows[idx - 1];
    let b = rows[idx];
    let span = b.mjd - a.mjd;
    let f = if span > 0.0 { (mjd - a.mjd) / span } else { 0.0 };
    Some((
        a.x_arcsec + f * (b.x_arcsec - a.x_arcsec),
        a.y_arcsec + f * (b.y_arcsec - a.y_arcsec),
        a.ut1_utc_sec + f * (b.ut1_utc_sec - a.ut1_utc_sec),
    ))
}

fn interpolate_usno_deltat(year: f64) -> Option<f64> {
    let blob = mounted_blob()?;
    let pts = &blob.deltat_usno;
    if pts.is_empty() || year < pts[0].0 || year > pts[pts.len() - 1].0 {
        return None;
    }
    let idx = pts.partition_point(|p| p.0 <= year);
    if idx == 0 {
        return Some(pts[0].1);
    }
    if idx >= pts.len() {
        return Some(pts[pts.len() - 1].1);
    }
    let (x0, y0) = pts[idx - 1];
    let (x1, y1) = pts[idx];
    let f = if x1 > x0 { (year - x0) / (x1 - x0) } else { 0.0 };
    Some(y0 + f * (y1 - y0))
}

/// Stephenson (1997) table, −500…1600 every 50 years (seconds).
const STEPHENSON_1997_TABLE: [f64; 43] = [
    16800.0, 16000.0, 15300.0, 14600.0, 14000.0, 13400.0, 12800.0, 12200.0, 11600.0, 11100.0,
    10600.0, 10100.0, 9600.0, 9100.0, 8600.0, 8200.0, 7700.0, 7200.0, 6700.0, 6200.0, 5700.0,
    5200.0, 4700.0, 4300.0, 3800.0, 3400.0, 3000.0, 2600.0, 2200.0, 1900.0, 1600.0, 1350.0,
    1100.0, 900.0, 750.0, 600.0, 470.0, 380.0, 300.0, 230.0, 180.0, 140.0, 110.0,
];

/// Morrison & Stephenson (2004) table: (year, ΔT s) nodes, −1000…1600.
const MORRISON_STEPHENSON_2004_TABLE: [(f64, f64); 26] = [
    (-1000.0, 25400.0), (-800.0, 22000.0), (-700.0, 21000.0), (-600.0, 19040.0), (-500.0, 17190.0),
    (-400.0, 15530.0), (-300.0, 14080.0), (-200.0, 12790.0), (-100.0, 11640.0), (0.0, 10580.0),
    (100.0, 9600.0), (200.0, 8640.0), (300.0, 7680.0), (400.0, 6700.0), (500.0, 5710.0),
    (600.0, 4740.0), (700.0, 3810.0), (800.0, 2960.0), (900.0, 2200.0), (1000.0, 1570.0),
    (1100.0, 1090.0), (1200.0, 740.0), (1300.0, 490.0), (1400.0, 320.0), (1500.0, 200.0),
    (1600.0, 120.0),
];

fn interp_nodes(nodes: &[(f64, f64)], x: f64) -> f64 {
    let i = nodes.partition_point(|n| n.0 <= x).clamp(1, nodes.len() - 1);
    let (x0, y0) = nodes[i - 1];
    let (x1, y1) = nodes[i];
    y0 + (x - x0) / (x1 - x0) * (y1 - y0)
}

/// Tidal adjustment of a classic table (referenced to −26″/cy²) to the ephemeris in use.
fn classic_tidal(year: f64, ephe_flag: i32) -> f64 {
    if year >= 1955.5 {
        return 0.0;
    }
    let b = year - 1955.5;
    -0.000_091_072 * (ephemeris_tidal_accel(ephe_flag) + 26.0) * b * b
}

/// Lunar tidal acceleration (″/cy²) implied by the selected ephemeris; no
/// ephemeris bit means the default (SWIEPH/DE441), as in `swe_calc`. Moshier
/// carries DE404's value, and JPLEPH falls back to DE441 unless a JPL DE431
/// file is open (which this engine does not load).
fn ephemeris_tidal_accel(_ephe_flag: i32) -> f64 {
    // SE3 removed the Moshier ephemeris; SEFLG_MOSEPH is an alias of
    // SEFLG_SWIEPH and there is only one automatic tidal acceleration.
    crate::cache::current_tid_acc()
}

fn classic_deltat(model: u32, jd_ut: f64, ephe_flag: i32) -> DeltaTProvenance {
    let y_jul = 2000.0 + (jd_ut - J2000) / 365.25;
    let y_greg = 2000.0 + (jd_ut - J2000) / 365.2425;
    // SE3 code 7: classic annual table from 1620, zero before the table.
    if model == 7 && y_greg < 1620.0 {
        return DeltaTProvenance {
            seconds: 0.0,
            source: DELTAT_AA_TABLE,
            uncertainty_sec: analytic_deltat_uncertainty(y_greg),
        };
    }
    let table_start = if model == SEMOD_DELTAT_ESPENAK_MEEUS_2006 { 1633.7 } else { 1620.0 };

    if y_greg >= table_start {
        // The reference routes every pre-2016 model through `deltat_aa()` for
        // the modern era: Bessel interpolation of the Astronomical Almanac /
        // IERS annual table, then each model family's own future wing.
        return DeltaTProvenance {
            seconds: eval_aa_table_deltat_for(jd_ut, ephemeris_tidal_accel(ephe_flag), true),
            source: DELTAT_AA_TABLE,
            uncertainty_sec: if y_greg < 1955.0 { 0.5 } else { 0.05 },
        };
    }

    let (seconds, source) = match model {
        SEMOD_DELTAT_STEPHENSON_MORRISON_1984 => {
            // Reference polynomial (Stephenson & Morrison 1984, stated domain
            // 948–1600, Borkowski before 948). It carries no tidal term in
            // Swiss Ephemeris, so it is ephemeris-independent.
            let b = 0.01 * (y_jul - 2000.0);
            let v = if y_jul >= 948.0 {
                (23.58 * b + 100.3) * b + 101.6
            } else {
                35.0 * (b + 3.75) * (b + 3.75) + 40.0
            };
            (v, DELTAT_SM1984)
        }
        SEMOD_DELTAT_STEPHENSON_1997 => {
            // Stephenson (1997) p. 508, −20 + 35·b² before −500 with a
            // 100-year blend onto `dt97`; the table then runs to 1600 and
            // blends linearly into the 1620 Astronomical Almanac value.
            let w = (y_jul - 1735.0) / 100.0;
            let v = if y_jul < -500.0 {
                let mut ans = -20.0 + 35.0 * w * w + classic_tidal(y_jul, ephe_flag);
                if y_jul >= -600.0 {
                    let b0 = 0.01 * (-500.0 - 1735.0);
                    let at_table = STEPHENSON_1997_TABLE[0]
                        + classic_tidal(-500.0, ephe_flag);
                    let at_formula = -20.0 + 35.0 * b0 * b0
                        + classic_tidal(y_jul, ephe_flag);
                    let dd = at_formula - at_table;
                    ans -= dd * 0.01 * (y_jul + 600.0);
                }
                ans
            } else if y_jul < 1600.0 {
                let x = (y_jul + 500.0) / 50.0;
                let i = (x.floor() as usize).min(STEPHENSON_1997_TABLE.len() - 2);
                let f = x - i as f64;
                STEPHENSON_1997_TABLE[i]
                    + f * (STEPHENSON_1997_TABLE[i + 1] - STEPHENSON_1997_TABLE[i])
                    + classic_tidal(y_jul, ephe_flag)
            } else {
                110.0
                    + (y_jul - 1600.0) / 20.0 * (AA_DELTAT_YEARLY_1620[0] - 110.0)
                    + classic_tidal(y_jul, ephe_flag)
            };
            (v, DELTAT_S1997)
        }
        SEMOD_DELTAT_MORRISON_STEPHENSON_2004 => {
            let parabola = |y: f64| {
                let u = (y - 1820.0) / 100.0;
                -20.0 + 32.0 * u * u
            };
            // Reference `deltat_stephenson_morrison_2004_1600()`: the
            // long-term parabola before −1000, blended over 100 years onto
            // the table's first node (25400 s at −1000). The table itself is
            // indexed with the reference's slightly shifted Julian years.
            let v = if y_greg < -1000.0 {
                let mut ans = parabola(y_greg) + classic_tidal(y_greg, ephe_flag);
                if y_greg >= -1100.0 {
                    let at_table = 25_400.0 + classic_tidal(-1000.0, ephe_flag);
                    let at_formula =
                        parabola(-1000.0) + classic_tidal(y_greg, ephe_flag);
                    let dd = at_formula - at_table;
                    ans -= dd * 0.01 * (y_greg + 1100.0);
                }
                ans
            } else if y_greg < 1600.0 {
                let yjul = 2000.0 + (jd_ut - 2_451_557.5) / 365.25;
                interp_nodes(&MORRISON_STEPHENSON_2004_TABLE, yjul)
                    + classic_tidal(y_greg, ephe_flag)
            } else {
                120.0
                    + (y_greg - 1600.0) / 20.0 * (AA_DELTAT_YEARLY_1620[0] - 120.0)
                    + classic_tidal(y_greg, ephe_flag)
            };
            (v, DELTAT_MS2004)
        }
        _ => (eval_espenak_meeus_2006(y_greg), DELTAT_ESPENAK),
    };
    // 1984 has no tidal term in the reference; 1997 is evaluated in Julian
    // years, 2004 and Espenak in Gregorian years.
    let seconds = match model {
        // 1984 has no tidal term; 1997/2004 are adjusted inside their
        // branches; only Espenak & Meeus is adjusted here.
        SEMOD_DELTAT_STEPHENSON_MORRISON_1984
        | SEMOD_DELTAT_STEPHENSON_1997
        | SEMOD_DELTAT_MORRISON_STEPHENSON_2004 => seconds,
        _ => seconds + classic_tidal(y_greg, ephe_flag),
    };
    DeltaTProvenance {
        seconds,
        source,
        uncertainty_sec: analytic_deltat_uncertainty(y_greg),
    }
}


#[inline]
fn eval_smh2016_spline(year: f64) -> f64 {
    if year < -720.0 {
        // SMH (2016) Royal Society Proc. A long-term tidal parabola continuous at Y = -720.0 (u = -25.45, DT = 20550.593 s)
        let u = (year - 1825.0) / 100.0;
        return -499.733_7208 + 32.5 * u * u;
    }
    if year >= 2016.0 {
        // SMH 2016 future extrapolation transitioning smoothly from observed 2016..2033 into 32.5*u^2 parabola
        let u = (year - 1825.0) / 100.0;
        let p_far = 142.029_692_853 - 113.749_110_198 * u + 32.5 * u * u;
        if year >= 2300.0 {
            return p_far;
        }
        // Smooth transition from Table S15 endpoint (2016, DT=68.041s) into future parabolic wing
        let t = (year - 2016.0) / (2300.0 - 2016.0);
        let dx = year - 2016.0;
        let p_near = 68.041 + 0.1227 * dx + 0.00295 * dx * dx;
        let w = t * t * (3.0 - 2.0 * t);
        return p_near * (1.0 - w) + p_far * w;
    }
    let idx = SMH2016_SPLINE
        .partition_point(|r| r[1] <= year)
        .min(SMH2016_SPLINE.len() - 1);
    let r = SMH2016_SPLINE[idx];
    let t = (year - r[0]) / (r[1] - r[0]);
    r[2] + t * (r[3] + t * (r[4] + t * r[5]))
}

/// Addendum 2020 + Horizons long-term parabola, evaluated in UT Julian days.
///
/// Reference implementation: `deltat_stephenson_etc_2020()` in Swiss Ephemeris
/// 2.10.04. The curve is based on a lunar tidal acceleration of `-25.82`
/// (DE430); [`deltat_tidal_acc`] translates it to the ephemeris value. Before
/// `-720` the Horizons formula
/// `65.62 + 31.351922682·T²`, `T` = Julian centuries since JD 2387627.5,
/// replaces the old `32.5·u²` wing. The two meet at `-720` within 0.001 s.
///
/// Upstream evaluates this curve only before 1 Jan 1962; later epochs use the
/// Astronomical Almanac table. The future branch is kept for direct callers.
fn eval_smh2020_deltat(jd_ut: f64, tid_acc: f64) -> f64 {
    let last = SMH2020_SPLINE[SMH2020_SPLINE.len() - 1][1];
    if jd_ut >= last {
        return eval_future_aa_deltat(2000.0 + (jd_ut - 2_451_544.5) / 365.25);
    }
    let dt = if jd_ut < SMH2020_SPLINE[0][0] {
        let t = (jd_ut - 2_387_627.5) / 36_525.0;
        65.62 + 31.351_922_682 * t * t
    } else {
        let rec = SMH2020_SPLINE
            .iter()
            .find(|r| jd_ut < r[1])
            .unwrap_or(&SMH2020_SPLINE[SMH2020_SPLINE.len() - 1]);
        let t = (jd_ut - rec[0]) / (rec[1] - rec[0]);
        rec[2] + t * (rec[3] + t * (rec[4] + t * rec[5]))
    };
    // `adjust_for_tidacc(..., SE_TIDAL_STEPHENSON_2020, TRUE)`.
    let y = 2000.0 + (jd_ut - J2000) / 365.25;
    dt + -0.000_091_072 * (tid_acc - (-25.82)) * (y - 1955.5).powi(2)
}

/// Tidal-acceleration adjustment for the Astronomical Almanac table.
/// Matches `adjust_for_tidacc(ans, Y, tid_acc, SE_TIDAL_26, FALSE)`: the
/// observational table already includes IERS data after 1955, so only
/// earlier epochs are rescaled.
fn adjust_aa_for_tidacc(ans: f64, y: f64, tid_acc: f64) -> f64 {
    if y < 1955.5 {
        ans + -0.000_091_072 * (tid_acc - (-26.0)) * (y - 1955.5).powi(2)
    } else {
        ans
    }
}

/// Bessel interpolation of the Astronomical Almanac annual `ΔT` table.
/// Bit-for-bit the interpolation in Swiss Ephemeris 2.10.04 `deltat_aa()`,
/// including its `Y` epoch convention (Julian years since JD 2451544.5).
fn eval_aa_table_deltat(jd_ut: f64, tid_acc: f64) -> f64 {
    eval_aa_table_deltat_for(jd_ut, tid_acc, false)
}

/// Optional override table read from `swe_deltat.txt` / `sedeltat.txt` (cached per ephe path).
#[derive(Clone, Debug)]
struct DeltatFileOverride {
    start_year: i32,
    values: Vec<f64>,
}

impl DeltatFileOverride {
    #[inline]
    fn end_year(&self) -> i32 {
        self.start_year + self.values.len() as i32 - 1
    }
    #[inline]
    fn get(&self, year: i32) -> Option<f64> {
        if year >= self.start_year && year <= self.end_year() {
            Some(self.values[(year - self.start_year) as usize])
        } else {
            None
        }
    }
}

fn parse_deltat_override(txt: &str) -> Option<DeltatFileOverride> {
    let mut rows: Vec<(i32, f64)> = Vec::new();
    for raw in txt.lines() {
        let line = raw.trim_end_matches('\r').trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let mut it = line.split_whitespace();
        let year_tok = it.next()?;
        let val_tok = it.next()?;
        let year_f = year_tok.parse::<f64>().ok()?;
        if !year_f.is_finite() {
            return None;
        }
        let year = year_f.round() as i32;
        if (year_f - year as f64).abs() > 1e-6 {
            return None;
        }
        let val = val_tok.parse::<f64>().ok()?;
        if !val.is_finite() {
            return None;
        }
        rows.push((year, val));
    }
    if rows.is_empty() {
        return None;
    }
    rows.sort_by_key(|r| r.0);
    let start = rows[0].0;
    // The reference only accepts an override table whose first year is within
    // the built-in annual table or the first year after it (2028 for SE3);
    // tables beginning further in the future are ignored entirely.
    let base_end = 1620 + DELTAT_AA_ANNUAL.len() as i32 - 1;
    if start > base_end + 1 {
        return None;
    }
    for (i, &(y, _)) in rows.iter().enumerate() {
        if y != start + i as i32 {
            return None;
        }
    }
    Some(DeltatFileOverride {
        start_year: start,
        values: rows.into_iter().map(|r| r.1).collect(),
    })
}

fn deltat_file_override() -> Option<DeltatFileOverride> {
    use std::sync::Mutex;
    // Keyed by the current ephemeris path so a `swe_deltat.txt` placed in a
    // path selected *after* an earlier Delta T evaluation is still discovered.
    static CACHE: Mutex<Option<(String, Option<DeltatFileOverride>)>> = Mutex::new(None);
    let path_str = crate::cache::ephe_path_string();
    if let Ok(guard) = CACHE.lock() {
        if let Some((key, val)) = guard.as_ref() {
            if *key == path_str {
                return val.clone();
            }
        }
    }
    let loaded = (|| {
        let mut dirs: Vec<std::path::PathBuf> = Vec::new();
        if path_str.trim().is_empty() {
            if let Ok(cwd) = std::env::current_dir() {
                dirs.push(cwd);
            }
        } else {
            for part in split_ephe_path(&path_str) {
                let t = part.trim();
                if !t.is_empty() {
                    dirs.push(std::path::PathBuf::from(t));
                }
            }
        }
        for dir in dirs {
            for name in ["swe_deltat.txt", "sedeltat.txt"] {
                let path = dir.join(name);
                if let Ok(txt) = std::fs::read_to_string(&path) {
                    if let Some(ov) = parse_deltat_override(&txt) {
                        return Some(ov);
                    }
                }
            }
        }
        None
    })();
    if let Ok(mut guard) = CACHE.lock() {
        *guard = Some((path_str, loaded.clone()));
    }
    loaded
}

/// Effective annual-table end year and value (built-in table or `swe_deltat.txt` override).
fn aa_table_bounds() -> (f64, f64) {
    let base_end = 1620 + DELTAT_AA_ANNUAL.len() as i32 - 1;
    let ov = deltat_file_override();
    let end = ov
        .as_ref()
        .map(|o| base_end.max(o.end_year()))
        .unwrap_or(base_end);
    let val = if let Some(o) = &ov {
        if let Some(v) = o.get(end) {
            v
        } else if end <= base_end {
            DELTAT_AA_ANNUAL[(end - 1620) as usize]
        } else {
            DELTAT_AA_ANNUAL[DELTAT_AA_ANNUAL.len() - 1]
        }
    } else {
        DELTAT_AA_ANNUAL[DELTAT_AA_ANNUAL.len() - 1]
    };
    (end as f64, val)
}

/// As [`eval_aa_table_deltat`], but with the pre-2016 models' future wing
/// (`-20 + 31·u²`, u = (Y − 1820)/100) instead of the 2016/2020 cubic.
fn eval_aa_table_deltat_for(jd_ut: f64, tid_acc: f64, classic_future: bool) -> f64 {
    const TAB_START: f64 = 1620.0;
    let y = 2000.0 + (jd_ut - 2_451_544.5) / 365.25;
    let ov = deltat_file_override();
    let base_end = 1620 + DELTAT_AA_ANNUAL.len() as i32 - 1;
    let tab_end_year = ov
        .as_ref()
        .map(|o| base_end.max(o.end_year()))
        .unwrap_or(base_end);
    let tab_end = tab_end_year as f64;
    let tab_end_value = aa_table_bounds().1;
    let node = |year: i32| -> f64 {
        if let Some(o) = &ov {
            if let Some(v) = o.get(year) {
                return v;
            }
        }
        if year >= 1620 && year <= base_end {
            DELTAT_AA_ANNUAL[(year - 1620) as usize]
        } else {
            0.0
        }
    };
    if y > tab_end {
        return if classic_future {
            eval_classic_future_aa_deltat_anchor(y, tab_end, tab_end_value)
        } else {
            eval_future_aa_deltat_anchor(y, tab_end, tab_end_value)
        };
    }
    let tabsiz = (tab_end_year - 1620 + 1) as usize;
    let iy = ((y.floor() - TAB_START) as isize).clamp(0, tabsiz as isize - 1) as usize;
    let year0 = 1620 + iy as i32;
    let mut ans = node(year0);
    let k = iy + 1;
    if k >= tabsiz {
        return adjust_aa_for_tidacc(ans, y, tid_acc);
    }
    let p = y - y.floor();
    ans += p * (node(year0 + 1) - ans);
    if iy == 0 || iy + 2 >= tabsiz {
        return adjust_aa_for_tidacc(ans, y, tid_acc);
    }
    // First differences over the six-point window iy-2 .. iy+3.
    let mut d = [0.0_f64; 5];
    let mut kk = iy as isize - 2;
    for slot in d.iter_mut() {
        if kk >= 0 && (kk as usize) + 1 < tabsiz {
            let yr = 1620 + kk as i32;
            *slot = node(yr + 1) - node(yr);
        }
        kk += 1;
    }
    for i in 0..4 {
        d[i] = d[i + 1] - d[i];
    }
    let b = 0.25 * p * (p - 1.0);
    ans += b * (d[1] + d[2]);
    if iy + 2 >= tabsiz {
        return adjust_aa_for_tidacc(ans, y, tid_acc);
    }
    for i in 0..3 {
        d[i] = d[i + 1] - d[i];
    }
    let b = 2.0 * b / 3.0;
    ans += (p - 0.5) * b * d[1];
    if iy < 2 || iy + 3 > tabsiz {
        return adjust_aa_for_tidacc(ans, y, tid_acc);
    }
    for i in 0..2 {
        d[i] = d[i + 1] - d[i];
    }
    let b = 0.125 * b * (p + 1.0) * (p - 2.0);
    ans += b * (d[0] + d[1]);
    adjust_aa_for_tidacc(ans, y, tid_acc)
}

/// `deltat_aa()` future wing, used by both ΔT models after the annual table ends.
/// Swiss Ephemeris 3 anchors the cubic at 2027.0 with the last tabulated value
/// (`69.3067 s` in the built-in table), blending linearly over 100 years; after
/// 2500 it becomes the `32.5·u² + 42.5` parabola.
fn eval_future_aa_deltat(year: f64) -> f64 {
    let (tab_end, tab_end_value) = aa_table_bounds();
    eval_future_aa_deltat_anchor(year, tab_end, tab_end_value)
}

fn eval_future_aa_deltat_anchor(year: f64, tab_end: f64, tab_end_value: f64) -> f64 {
    let b = year - 2000.0;
    let ans = if year < 2500.0 {
        b * b * b * 121.0 / 30_000_000.0 + b * b / 1250.0 + b * 521.0 / 3000.0 + 64.0
    } else {
        let b = 0.01 * (year - 2000.0);
        b * b * 32.5 + 42.5
    };
    if year <= tab_end + 100.0 {
        let b2 = tab_end - 2000.0;
        let ans2 = b2 * b2 * b2 * 121.0 / 30_000_000.0
            + b2 * b2 / 1250.0
            + b2 * 521.0 / 3000.0
            + 64.0;
        ans + (ans2 - tab_end_value) * (year - (tab_end + 100.0)) * 0.01
    } else {
        ans
    }
}

/// `deltat_aa()` future wing for the pre-2016 models: Stephenson's (1997)
/// `-20 + 31·u²` parabola, blended linearly onto the last tabulated value
/// over 100 years (SE3: table ends 2027.0 at 69.3067 s).
fn eval_classic_future_aa_deltat(year: f64) -> f64 {
    let (tab_end, tab_end_value) = aa_table_bounds();
    eval_classic_future_aa_deltat_anchor(year, tab_end, tab_end_value)
}

fn eval_classic_future_aa_deltat_anchor(year: f64, tab_end: f64, tab_end_value: f64) -> f64 {
    let b = 0.01 * (year - 1820.0);
    let ans = -20.0 + 31.0 * b * b;
    if year <= tab_end + 100.0 {
        let b2 = 0.01 * (tab_end - 1820.0);
        let ans2 = -20.0 + 31.0 * b2 * b2;
        ans + (ans2 - tab_end_value) * (year - (tab_end + 100.0)) * 0.01
    } else {
        ans
    }
}

/// Espenak & Meeus (2006) NASA Eclipse Web Site piecewise polynomial ΔT (seconds).
fn eval_espenak_meeus_2006(y: f64) -> f64 {
    if y < -500.0 {
        let u = (y - 1820.0) / 100.0;
        -20.0 + 32.0 * u * u
    } else if y < 500.0 {
        let u = y / 100.0;
        10583.6
            + u * (-1014.41
                + u * (33.78311 + u * (-5.952053 + u * (-0.1798452 + u * (0.022174192 + u * 0.0090316521)))))
    } else if y < 1600.0 {
        let u = (y - 1000.0) / 100.0;
        1574.2 + u * (-556.01 + u * (71.23472 + u * (0.319781 + u * (-0.8503463 + u * (-0.005050998 + u * 0.0083572073)))))
    } else if y < 1700.0 {
        let t = y - 1600.0;
        120.0 - 0.9808 * t - 0.01532 * t * t + t * t * t / 7129.0
    } else if y < 1800.0 {
        let t = y - 1700.0;
        8.83 + t * (0.1603 + t * (-0.0059285 + t * (0.00013336 - t / 1174000.0)))
    } else if y < 1860.0 {
        let t = y - 1800.0;
        13.72
            + t * (-0.332447
                + t * (0.0068612
                    + t * (0.0041116
                        + t * (-0.00037436 + t * (0.0000121272 + t * (-0.0000001699 + t * 0.000000000875))))))
    } else if y < 1900.0 {
        let t = y - 1860.0;
        7.62 + t * (0.5737 + t * (-0.251754 + t * (0.01680668 + t * (-0.0004473624 + t / 233174.0))))
    } else if y < 1920.0 {
        let t = y - 1900.0;
        -2.79 + t * (1.494119 + t * (-0.0598939 + t * (0.0061966 - t * 0.000197)))
    } else if y < 1941.0 {
        let t = y - 1920.0;
        21.20 + t * (0.84493 + t * (-0.076100 + t * 0.0020936))
    } else if y < 1961.0 {
        // 29.07 + 0.407 t - t^2/233 + t^3/2547
        let t = y - 1950.0;
        29.07 + t * (0.407 - t / 233.0 + t * t / 2547.0)
    } else if y < 1986.0 {
        // 45.45 + 1.067 t - t^2/260 - t^3/718
        let t = y - 1975.0;
        45.45 + t * (1.067 - t / 260.0 - t * t / 718.0)
    } else if y < 2005.0 {
        let t = y - 2000.0;
        63.86
            + t * (0.3345
                + t * (-0.060374
                    + t * (0.0017275 + t * (0.000651814 + t * 0.00002373599))))
    } else if y < 2050.0 {
        let t = y - 2000.0;
        62.92 + 0.32217 * t + 0.005589 * t * t
    } else if y <= 2150.0 {
        -20.0 + 32.0 * ((y - 1820.0) / 100.0).powi(2) - 0.5628 * (2150.0 - y)
    } else {
        let u = (y - 1820.0) / 100.0;
        -20.0 + 32.0 * u * u
    }
}

/// `ΔT` value plus which table/epoch tier produced it, so callers can show
/// the user why a deep-time chart carries a time-scale caveat.
#[derive(Clone, Copy, Debug)]
pub struct DeltaTProvenance {
    pub seconds: f64,
    /// Human-readable source of the value.
    pub source: &'static str,
    /// Order-of-magnitude 1σ advisory in seconds (not a formal covariance).
    pub uncertainty_sec: f64,
}

const DELTAT_OBSERVED: &str = "IERS EOP (UT1-UTC) + TAI-UTC, observed";
const DELTAT_USNO: &str = "USNO historic/predicted ΔT table";
const DELTAT_SMH2016: &str =
    "Stephenson, Morrison & Hohenkerk (2016) Table S15 spline + tidal correction";
const DELTAT_SMH2020: &str =
    "Morrison, Stephenson, Hohenkerk & Zawilski (2020 Addendum) spline + Horizons long-term parabola, tidal correction";
const DELTAT_AA_FUTURE: &str =
    "Astronomical Almanac K8-K9 cubic extrapolation (Swiss 3 future wing)";
const DELTAT_AA_TABLE: &str =
    "Astronomical Almanac K8-K9 + IERS annual ΔT table (1620-2027)";
const DELTAT_SM1984: &str = "Stephenson & Morrison (1984)";
const DELTAT_S1997: &str = "Stephenson (1997) table";
const DELTAT_MS2004: &str = "Morrison & Stephenson (2004) table";
const DELTAT_ESPENAK: &str = "Espenak & Meeus (2006) polynomial";
const DELTAT_CLASSICAL: &str = "Classical ΔT polynomial";
const DELTAT_USERDEF: &str = "user-defined ΔT";

/// Advisory uncertainty for the analytic (pre-IERS) tiers. 0.5 s across the
/// telescopic era, growing ~centuries^1.5 outside 1650–1955 (SMH2016 quotes
/// tens of seconds near -500 and hundreds at -3000; this is an order-of-magnitude
/// guide, deliberately simple).
fn analytic_deltat_uncertainty(year: f64) -> f64 {
    let d = if year < 1650.0 {
        (1650.0 - year) / 100.0
    } else if year > 1955.0 {
        (year - 1955.0) / 100.0
    } else {
        0.0
    };
    0.5 + 0.35 * d.powf(1.5)
}

/// Computes `ΔT = TT - UT1` in **seconds** using the configured model + observed IERS EOP/USNO tables.
pub fn deltat_sec_with_model(jd_ut: f64, model_code: i32, ephe_flag: i32) -> f64 {
    deltat_provenance(jd_ut, model_code, ephe_flag).seconds
}

/// [`deltat_provenance`] for the currently configured ΔT model tuple.
pub fn deltat_provenance_current(jd_ut: f64) -> DeltaTProvenance {
    let snap = crate::cache::current_state_snapshot();
    deltat_provenance(jd_ut, snap.deltat_model, SEFLG_SWIEPH as i32)
}

/// Same computation as [`deltat_sec_with_model`], plus the tier name and a
/// rough uncertainty (no silent model choice for deep-time users).
pub fn deltat_provenance(jd_ut: f64, model_code: i32, ephe_flag: i32) -> DeltaTProvenance {
    if let Some(fixed) = crate::cache::current_delta_t_userdef() {
        // The SE3 ABI stores and returns the user value verbatim (days) from
        // swe_deltat_ex(); provenance reports seconds.
        return DeltaTProvenance {
            seconds: fixed * SEC_PER_DAY,
            source: DELTAT_USERDEF,
            uncertainty_sec: 0.0,
        };
    }
    ensure_auto_mounted(None);
    let year = jd_to_decimal_year(jd_ut);

    match model_code as u32 {
        SEMOD_DELTAT_STEPHENSON_MORRISON_1984
        | SEMOD_DELTAT_STEPHENSON_1997
        | SEMOD_DELTAT_MORRISON_STEPHENSON_2004
        | SEMOD_DELTAT_ESPENAK_MEEUS_2006 => classic_deltat(model_code as u32, jd_ut, ephe_flag),
        // SE3 code 7 is a pre-2016 model: classic AA table from 1620 (0 before)
        // and the classic future wing.
        7 => classic_deltat(7, jd_ut, ephe_flag),
        SEMOD_DELTAT_STEPHENSON_ETC_2016 => {
            // Legacy 2016 model, kept opt-in for cross-checks against SE 2.10.03.
            const JD_1955: f64 = 2_435_108.5; // 1 Jan 1955
            if jd_ut < JD_1955 {
                let y_greg = 2000.0 + (jd_ut - J2000) / 365.2425;
                let mut dt = eval_smh2016_spline(y_greg);
                let b = y_greg - 1955.5;
                dt += -0.000_091_072 * (ephemeris_tidal_accel(ephe_flag) - (-25.85)) * b * b;
                if jd_ut >= JD_1955 - 1000.0 {
                    dt += (1.0 - (JD_1955 - jd_ut) / 1000.0) * 0.661_021_8;
                }
                return DeltaTProvenance {
                    seconds: dt,
                    source: DELTAT_SMH2016,
                    uncertainty_sec: analytic_deltat_uncertainty(year),
                };
            }
            let y = 2000.0 + (jd_ut - 2_451_544.5) / 365.25;
            let (tab_end, _) = aa_table_bounds();
            let (dt, source) = if y > tab_end {
                (eval_future_aa_deltat(y), DELTAT_AA_FUTURE)
            } else {
                (
                    eval_aa_table_deltat(jd_ut, ephemeris_tidal_accel(ephe_flag)),
                    DELTAT_AA_TABLE,
                )
            };
            DeltaTProvenance {
                seconds: dt,
                source,
                uncertainty_sec: analytic_deltat_uncertainty(year),
            }
        }
        0 | SEMOD_DELTAT_STEPHENSON_ETC_2020 | _ => {
            // Default/2020 model: Addendum 2020 spline and Horizons parabola
            // own everything before 1962; observed IERS/USNO data after that.
            const JD_1962: f64 = 2_437_665.5; // 1 Jan 1962
            if jd_ut < JD_1962 {
                let mut dt = eval_smh2020_deltat(jd_ut, ephemeris_tidal_accel(ephe_flag));
                // Linear 1000-day bridge to the observed series at 1962,
                // as in `calc_deltat()` (2020 model only).
                if jd_ut >= JD_1962 - 1000.0 {
                    dt += (1.0 - (JD_1962 - jd_ut) / 1000.0) * 0.379_071;
                }
                return DeltaTProvenance {
                    seconds: dt,
                    source: DELTAT_SMH2020,
                    uncertainty_sec: analytic_deltat_uncertainty(year),
                };
            }
            // SE3 default (and classic models): annual Astronomical Almanac
            // table with Bessel interpolation, then the future wing.
            let y = 2000.0 + (jd_ut - 2_451_544.5) / 365.25;
            let (tab_end, _) = aa_table_bounds();
            let (dt, source) = if y > tab_end {
                (eval_future_aa_deltat(y), DELTAT_AA_FUTURE)
            } else {
                (
                    eval_aa_table_deltat(jd_ut, ephemeris_tidal_accel(ephe_flag)),
                    DELTAT_AA_TABLE,
                )
            };
            DeltaTProvenance {
                seconds: dt,
                source,
                uncertainty_sec: analytic_deltat_uncertainty(year),
            }
        }
    }
}

#[inline]
pub fn deltat_days(jd_ut: f64, model_code: i32, ephe_flag: i32) -> f64 {
    deltat_sec_with_model(jd_ut, model_code, ephe_flag) / SEC_PER_DAY
}

/// Earth Rotation Angle `ERA(UT1)` (IAU 2000/2006 Resolution B3) in radians `[0, 2π)`.
/// Uses integer+fractional split arithmetic to preserve nanosecond phase precision over ±15,000 years.
#[inline]
pub fn earth_rotation_angle_rad(jd_ut1: f64) -> f64 {
    let d = jd_ut1 - J2000;
    let d_int = d.trunc();
    let d_frac = d - d_int;
    let turns = 0.779_057_273_264_0
        + d_frac
        + (0.002_737_811_911_354_48 * d_int).fract()
        + 0.002_737_811_911_354_48 * d_frac;
    (turns.rem_euclid(1.0)) * TAU
}

/// Equation of Origins polynomial part (IAU 2006 Capitaine et al. 2003, arcseconds) + IERS 2010
/// `s'` / EE complementary terms, returning GMST - ERA bias in radians for IAU 2006 sidereal time.
pub fn gmst_iau2006_rad(jd_ut1: f64, jd_tt: f64) -> f64 {
    let era = earth_rotation_angle_rad(jd_ut1);
    let t = (jd_tt - J2000) / 36_525.0;
    let poly_arcsec = 0.014_506
        + t * (4_612.156_534
            + t * (1.391_581_7 + t * (-0.000_000_44 + t * (-0.000_029_956 - t * 0.000_000_036_8))));
    (era + poly_arcsec * ASEC2RAD).rem_euclid(TAU)
}

/// IERS 2010 Table 5.2e complementary equation of the equinoxes terms `EE_CT` (radians).
///
/// The 33-term series costs about as much as the rest of a house calculation, and chart
/// work revisits the same few dates, so results are memoised per thread (16 sets x 2 ways,
/// keyed on the exact `jd_tt` bits; the value is unchanged).
pub fn equation_of_equinoxes_complementary_rad(jd_tt: f64) -> f64 {
    thread_local! {
        static EE_CACHE: std::cell::Cell<[(u64, f64); 32]> =
            const { std::cell::Cell::new([(u64::MAX, 0.0); 32]) };
    }
    let k = jd_tt.to_bits();
    let base = ((k.wrapping_mul(0x9E37_79B9_7F4A_7C15) >> 60) as usize) * 2;
    let mut c = EE_CACHE.get();
    for w in 0..2 {
        if c[base + w].0 == k {
            return c[base + w].1;
        }
    }
    let v = equation_of_equinoxes_complementary_uncached(jd_tt);
    c[base + 1] = c[base];
    c[base] = (k, v);
    EE_CACHE.set(c);
    v
}

fn equation_of_equinoxes_complementary_uncached(jd_tt: f64) -> f64 {
    let t = (jd_tt - J2000) / 36_525.0;
    let t2 = t * t;
    let t3 = t2 * t;
    let t4 = t3 * t;
    // Delaunay + planetary fundamental arguments (IERS 2010 Eq. 5.43 / Simon et al. 1994)
    let fargs: [f64; 14] = [
        (485_868.249_036 + 1_717_915_923.217_8 * t + 31.879_2 * t2 + 0.051_635 * t3 - 0.000_244_70 * t4)
            .rem_euclid(1_296_000.0)
            * ASEC2RAD,
        (1_287_104.793_05 + 129_596_581.048_1 * t - 0.553_2 * t2 + 0.000_136 * t3 - 0.000_011_49 * t4)
            .rem_euclid(1_296_000.0)
            * ASEC2RAD,
        (335_779.526_232 + 1_739_527_262.847_8 * t - 12.751_2 * t2 - 0.001_037 * t3 + 0.000_004_17 * t4)
            .rem_euclid(1_296_000.0)
            * ASEC2RAD,
        (1_072_260.703_69 + 1_602_961_601.209_0 * t - 6.370_6 * t2 + 0.006_593 * t3 - 0.000_031_69 * t4)
            .rem_euclid(1_296_000.0)
            * ASEC2RAD,
        (450_160.398_036 - 6_962_890.543_1 * t + 7.472_2 * t2 + 0.007_702 * t3 - 0.000_059_39 * t4)
            .rem_euclid(1_296_000.0)
            * ASEC2RAD,
        4.402_608_842 + 2_608.790_314_157_4 * t,
        3.176_146_697 + 1_021.328_554_621_1 * t,
        1.753_470_314 + 628.307_584_999_1 * t,
        6.203_480_913 + 334.061_242_670_0 * t,
        0.599_546_497 + 52.969_096_264_1 * t,
        0.874_016_757 + 21.329_910_496_0 * t,
        5.481_293_872 + 7.478_159_856_7 * t,
        5.311_886_287 + 3.813_303_563_8 * t,
        (0.024_381_750 + 0.000_005_386_91 * t) * t,
    ];
    let mut sum_uas = 0.0;
    for term in IERS2010_EE_COMP.iter().rev() {
        let mut arg = 0.0;
        for (i, &k) in term.n.iter().enumerate() {
            if k != 0 {
                arg += (k as f64) * fargs[i];
            }
        }
        let (s, c) = arg.sin_cos();
        sum_uas += (term.s0 + term.s1 * t) * s + (term.c0 + term.c1 * t) * c;
    }
    sum_uas * 1e-6 * ASEC2RAD
}

/// Classical IAU 1982 GMST (Aoki et al. 1982) in radians `[0, 2π)` (for `SEMOD_SIDT_IAU_1976`).
///
/// The cubic is GMST at **0h UT1**, with `T_u` counted to that midnight; the time of day is then
/// added at the sidereal rate `r = 1.002737909350795`. Evaluating the cubic at the current instant
/// *and* adding `r · UT` counts the daily excess `8640184.812866 / 36525 ≈ 236.555 s` twice (see
/// `formal/ParabolaFormal/SiderealTime.lean`).
#[inline]
pub fn gmst_iau1982_rad(jd_ut1: f64) -> f64 {
    let jd0 = (jd_ut1 - 0.5).floor() + 0.5;
    let ut_day = jd_ut1 - jd0;
    let tu = (jd0 - J2000) / 36_525.0;
    let gmst0_sec = 24_110.548_41 + 8_640_184.812_866 * tu + 0.093_104 * tu * tu - 6.2e-6 * tu * tu * tu;
    let sec = gmst0_sec + ut_day * SEC_PER_DAY * 1.002_737_909_350_795;
    (sec * (TAU / SEC_PER_DAY)).rem_euclid(TAU)
}

/// Long-term GMST (hours `[0, 24)`) outside `[1850, 2050]` using Simon et al. (1994) Table 5.8.1
/// mean Earth longitude precessed to the mean ecliptic of date with the default model (Vondrak
/// 2011 for the years 0..4000, Owen 1990 beyond), as 3.01.01 does (black-box).
pub fn gmst_longterm_hours(jd_ut1: f64, jd_tt: f64) -> f64 {
    let t_mil = (jd_tt - J2000) / 365_250.0;
    let l_j2k_deg = (100.466_456_83
        + 180.0
        - 20.495_52 / 3600.0
        + (1_295_977_422.834_29 * t_mil
            - 2.044_11 * t_mil * t_mil
            - 0.005_23 * t_mil * t_mil * t_mil)
            / 3600.0)
        .rem_euclid(360.0);
    let l_j2k_rad = l_j2k_deg * (PI / 180.0);
    let eps0 = 84_381.406 * ASEC2RAD;
    let eps_m = crate::frames::mean_obliquity_rad(jd_tt, 0);
    let p_mat = crate::frames::precession_j2000_to_date_matrix(jd_tt, 0);
    let v_j2k_eq = crate::frames::mat3_apply(
        &crate::frames::rot_x(-eps0),
        [l_j2k_rad.cos(), l_j2k_rad.sin(), 0.0],
    );
    let v_eq_d = crate::frames::mat3_apply(&p_mat, v_j2k_eq);
    let v_ecl_d = crate::frames::mat3_apply(&crate::frames::rot_x(eps_m), v_eq_d);
    let l_date_deg = (v_ecl_d[1].atan2(v_ecl_d[0]) * (180.0 / PI)).rem_euclid(360.0);
    // Offsets make the long-term model meet IAU 2006 exactly at 1850 and 2050 (no jump);
    // matches upstream Swiss Ephemeris after 2026-12-02 (black-box).
    let ofs_h = if jd_ut1 <= 2_396_758.5 {
        0.000_407_148 / 15.0
    } else {
        0.000_863_603 / 15.0
    };
    (l_date_deg / 15.0 + 12.0 + (jd_ut1 + 0.5).rem_euclid(1.0) * 24.0 - ofs_h).rem_euclid(24.0)
}

/// Greenwich Mean Sidereal Time (GMST) in **hours** `[0, 24)` (for `SEFLG_NONUT`).
pub fn gmst_hours(jd_ut1: f64, jd_tt: f64, sidt_model: i32) -> f64 {
    const JD_1850: f64 = 2_396_758.5;
    const JD_2050: f64 = 2_469_807.5;
    match sidt_model as u32 {
        SEMOD_SIDT_IAU_1976 => (gmst_iau1982_rad(jd_ut1).rem_euclid(TAU)) * (24.0 / TAU),
        SEMOD_SIDT_IAU_2006 => (gmst_iau2006_rad(jd_ut1, jd_tt).rem_euclid(TAU)) * (24.0 / TAU),
        0 | SEMOD_SIDT_LONGTERM | _ => {
            if jd_ut1 > JD_1850 && jd_ut1 < JD_2050 {
                (gmst_iau2006_rad(jd_ut1, jd_tt).rem_euclid(TAU)) * (24.0 / TAU)
            } else {
                gmst_longterm_hours(jd_ut1, jd_tt)
            }
        }
    }
}

/// Greenwich Apparent Sidereal Time (GAST) in **hours** `[0, 24)`.
pub fn gast_hours(
    jd_ut1: f64,
    jd_tt: f64,
    nut_lon_rad: f64,
    mean_obliq_rad: f64,
    sidt_model: i32,
) -> f64 {
    const JD_1850: f64 = 2_396_758.5;
    const JD_2050: f64 = 2_469_807.5;
    match sidt_model as u32 {
        SEMOD_SIDT_IAU_1976 => {
            let gast_rad = gmst_iau1982_rad(jd_ut1) + nut_lon_rad * mean_obliq_rad.cos();
            (gast_rad.rem_euclid(TAU)) * (24.0 / TAU)
        }
        SEMOD_SIDT_IAU_2006 => {
            let gast_rad = gmst_iau2006_rad(jd_ut1, jd_tt)
                + nut_lon_rad * mean_obliq_rad.cos()
                + equation_of_equinoxes_complementary_rad(jd_tt);
            (gast_rad.rem_euclid(TAU)) * (24.0 / TAU)
        }
        0 | SEMOD_SIDT_LONGTERM | _ => {
            if jd_ut1 > JD_1850 && jd_ut1 < JD_2050 {
                let gast_rad = gmst_iau2006_rad(jd_ut1, jd_tt)
                    + nut_lon_rad * mean_obliq_rad.cos()
                    + equation_of_equinoxes_complementary_rad(jd_tt);
                (gast_rad.rem_euclid(TAU)) * (24.0 / TAU)
            } else {
                let gmst_h = gmst_longterm_hours(jd_ut1, jd_tt);
                let nut_h = nut_lon_rad * mean_obliq_rad.cos() * (12.0 / PI);
                (gmst_h + nut_h).rem_euclid(24.0)
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Signed difference of two angles in seconds of sidereal time.
    fn dsec(a: f64, b: f64) -> f64 {
        ((a - b + PI).rem_euclid(TAU) - PI) * SEC_PER_DAY / TAU
    }

    /// The per-thread memo must return exactly the series value, also across set collisions.
    #[test]
    fn ee_complementary_memo_is_exact() {
        let dates: Vec<f64> = (0..200).map(|i| 2_300_000.5 + i as f64 * 913.37).collect();
        for _ in 0..2 {
            for &d in &dates {
                assert_eq!(
                    equation_of_equinoxes_complementary_rad(d).to_bits(),
                    equation_of_equinoxes_complementary_uncached(d).to_bits()
                );
            }
        }
    }

    /// Regression (formal/ParabolaFormal/SiderealTime.lean): IAU 1982 and IAU 2006 GMST agree to a
    /// few milliseconds over 1900–2100 at every time of day. An implementation that evaluates the
    /// 0h cubic at the current instant *and* adds the sidereal time of day drifts by
    /// `236.555 s × (UT/24h)`.
    #[test]
    fn gmst_iau1982_agrees_with_iau2006() {
        let mut jd = 2_415_020.0; // 1900
        while jd < 2_488_070.0 {
            for frac in [0.0, 0.123, 0.25, 0.5, 0.75, 0.999] {
                let t = jd + frac;
                let d = dsec(gmst_iau1982_rad(t), gmst_iau2006_rad(t, t));
                assert!(d.abs() < 0.05, "jd {t}: IAU1982 - IAU2006 = {d} s");
            }
            jd += 3_652.5 + 0.37;
        }
    }

    /// The default (long-term) model must not jump where it hands over to IAU 2006 at 1850/2050.
    #[test]
    fn gmst_longterm_continuous_at_1850_and_2050() {
        for jd_b in [2_396_758.5, 2_469_807.5] {
            let h = 1e-4;
            let tt = |j: f64| j + deltat_days(j, 0, 2);
            let a = gmst_hours(jd_b - h, tt(jd_b - h), 0);
            let b = gmst_hours(jd_b + h, tt(jd_b + h), 0);
            let expected = 2.0 * h * 24.0 * 1.002_737_909_350_795;
            let jump_s = ((b - a - expected + 12.0).rem_euclid(24.0) - 12.0) * 3600.0;
            assert!(jump_s.abs() < 0.001, "jd {jd_b}: jump {jump_s} s");
        }
    }

    /// GMST advances continuously through 0h UT (no jump when the 0h epoch changes).
    #[test]
    fn gmst_iau1982_continuous_at_midnight() {
        for jd0 in [2_451_544.5, 2_460_000.5, 2_430_000.5] {
            let before = gmst_iau1982_rad(jd0 - 1e-7);
            let after = gmst_iau1982_rad(jd0);
            let rate = TAU * 1.002_737_909_350_795; // rad per day
            let d = ((after - before - rate * 1e-7 + PI).rem_euclid(TAU) - PI).abs();
            assert!(d < 1e-9, "GMST jump at 0h of JD {jd0}: {d} rad");
        }
    }

    /// Regression (formal/ParabolaFormal/DeltaT.lean): the Espenak & Meeus (2006) pieces join
    /// within 0.3 s at every boundary; the former 1941–1961 and 1961–1986 pieces used the wrong
    /// powers of `t` and jumped by +6.3 s, −46.0 s and +23.2 s.
    #[test]
    fn espenak_meeus_2006_pieces_join() {
        for b in [
            -500.0, 500.0, 1600.0, 1700.0, 1800.0, 1860.0, 1900.0, 1920.0, 1941.0, 1961.0, 1986.0,
            2005.0, 2050.0, 2150.0,
        ] {
            let left = eval_espenak_meeus_2006(b - 1e-9);
            let right = eval_espenak_meeus_2006(b);
            assert!((left - right).abs() < 0.3, "ΔT jump at {b}: {left} vs {right}");
        }
        // Published anchor values (constant terms of the NASA pieces).
        assert!((eval_espenak_meeus_2006(1950.0) - 29.07).abs() < 1e-12);
        assert!((eval_espenak_meeus_2006(1975.0) - 45.45).abs() < 1e-12);
        assert!((eval_espenak_meeus_2006(2000.0) - 63.86).abs() < 1e-12);
    }

    const JD_2020: f64 = 2458849.5; // 2020-01-01 UT
    const JD_BC500: f64 = 1536400.0; // ≈ 500 BCE
    const JD_AD3000: f64 = 2816788.0; // ≈ 3000 CE

    #[test]
    fn deltat_provenance_reports_the_tier_that_was_used() {
        let modern = deltat_provenance(JD_2020, SEMOD_DELTAT_STEPHENSON_ETC_2020 as i32, 0);
        assert!(modern.seconds.is_finite());
        assert!(!modern.source.is_empty());
        assert!(modern.uncertainty_sec >= 0.0);
        assert!(
            matches!(
                modern.source,
                "IERS EOP (UT1-UTC) + TAI-UTC, observed"
                    | "USNO historic/predicted ΔT table"
                    | "Astronomical Almanac K8-K9 + IERS annual ΔT table (1620-2027)"
                    | "Morrison, Stephenson, Hohenkerk & Zawilski (2020 Addendum) spline + Horizons long-term parabola, tidal correction"
                    | "Astronomical Almanac K8-K9 cubic extrapolation (Swiss 3 future wing)"
            ),
            "unexpected modern ΔT tier: {}",
            modern.source
        );
    }

    #[test]
    fn deep_time_deltat_is_analytic_and_admits_its_uncertainty() {
        for (jd, source) in [
            (JD_BC500, DELTAT_SMH2020),
            (JD_AD3000, DELTAT_AA_FUTURE),
        ] {
            let p = deltat_provenance(jd, SEMOD_DELTAT_STEPHENSON_ETC_2020 as i32, 0);
            assert!(p.seconds.is_finite(), "jd {jd}");
            assert_eq!(p.source, source, "jd {jd}");
            assert!(
                p.uncertainty_sec > 0.5,
                "deep-time ΔT uncertainty should be visibly larger than the observed tier, got {} at jd {jd}",
                p.uncertainty_sec
            );
        }
    }

    #[test]
    fn addendum_2020_matches_the_horizons_long_term_parabola() {
        // 9999 BCE Jan 1 (astronomical year -9998). The Horizons formula uses
        // T in Julian centuries since JD 2387627.5; the tidal adjustment
        // translates the -25.82-based curve to DE441's -25.936.
        let jd = -1_930_634.5;
        let dt = eval_smh2020_deltat(jd, -25.936);
        assert!((dt - 439_804.66).abs() < 0.02, "got {dt} s");
    }

    #[test]
    fn addendum_2020_accounts_for_the_audited_deep_time_drift() {
        // The pre-2021 32.5·u² wing and the 2020 Horizons parabola differ by
        // 15,090.6 s at 9999 BCE — the ~2.3° lunar drift the 2025 audit found
        // between Swiss 2.10.03 and Horizons DE441.
        let jd = -1_930_634.5;
        let new = eval_smh2020_deltat(jd, -25.936);
        let year = 2000.0 + (jd - J2000) / 365.25;
        let u = (year - 1825.0) / 100.0;
        let mut old = -499.733_7208 + 32.5 * u * u;
        old += -0.000_091 * (-25.936 - (-25.85)) * (year - 1955.0).powi(2);
        let drift = old - new;
        assert!(
            (drift - 15_090.58).abs() < 2.0,
            "expected ~15,090.6 s of deep-time drift, got {drift} s"
        );
    }

    #[test]
    fn addendum_2020_is_continuous_at_the_minus_720_join() {
        let join = 1_458_077.5;
        let below = eval_smh2020_deltat(join - 1e-6, -25.936);
        let above = eval_smh2020_deltat(join, -25.936);
        assert!(
            (below - above).abs() < 0.01,
            "parabola/spline discontinuity: {below} vs {above}"
        );
    }

    #[test]
    fn addendum_2020_reproduces_the_swiss_2_10_04_vector_table() {
        // Recorded from Swiss Ephemeris 3.01.00 `swe_deltat_ex(jd, SEFLG_SWIEPH, NULL)`
        // after `swe_set_astro_models("6,9,9,4,3,0,0,4")` and
        // `swe_set_tid_acc(SE_TIDAL_DE441 = -25.936)`, i.e. the 2020 model
        // evaluated with the same ephemeris-consistent tidal acceleration our
        // DE441 build uses.  Pinning this table prevents a regression back to
        // the old `32.5*u^2` future wing (which returned -197.64 s at
        // 2019-01-01 and multi-hour errors later).
        let vectors: &[(i32, f64, f64)] = &[
            (-3000, 625_497.5, 73_297.556_929),
            (-500, 1_538_603.5, 16_996.279_893),
            (1600, 2_305_613.5, 109.744_223),
            (1620, 2_312_918.5, 80.084_176),
            (1700, 2_342_137.5, 14.680_697),
            (1800, 2_378_661.5, 18.461_557),
            (1884, 2_409_342.5, -4.324_303),
            (1900, 2_415_185.5, -1.409_553),
            (1950, 2_433_447.5, 29.105_977),
            (1961, 2_437_465.5, 33.776_676),
            (1962, 2_437_830.5, 34.203_265),
            (1972, 2_441_483.5, 42.743_325),
            (2000, 2_451_710.5, 63.956_959),
            (2020, 2_459_015.5, 69.374_090),
            (2026, 2_461_206.5, 69.199_073),
            (2033, 2_463_763.5, 70.814_152),
            (2500, 2_634_331.5, 856.442_118),
            (3000, 2_816_952.5, 3_295.312_381),
        ];
        ensure_auto_mounted(None);
        let blob_mounted = crate::blob::mounted_blob().is_some();
        for &(year, jd, want) in vectors {
            let got = deltat_sec_with_model(jd, SEMOD_DELTAT_STEPHENSON_ETC_2020 as i32, SEFLG_SWIEPH as i32);
            // With a mounted blob we deliberately prefer the higher-resolution
            // USNO monthly record from 1962 onward; its 2026 UT1-UTC
            // prediction differs from the Astronomical Almanac annual table
            // Swiss 2.10.04 falls back to by ~0.1 s.  Without a blob the
            // values must match tightly.
            let tol = if blob_mounted && year >= 1962 { 0.15 } else { 0.01 };
            assert!(
                (got - want).abs() < tol,
                "ΔT at year {year} (JD {jd}): got {got:.6} s, Swiss 2.10.04 gives {want:.6} s"
            );
        }
    }

    #[test]
    fn classic_deltat_models_match_swiss_2_10_04_anchors() {
        // Recorded from Swiss Ephemeris 2.10.04 `swe_deltat_ex()` for the
        // historical model codes, with the DE441 tidal acceleration.
        let anchors: &[(u32, f64, f64)] = &[
            (1, 1600.0, 77.673),
            (1, 1700.0, 8.620),
            (1, -500.0, 15_843.924),
            (1, -3000.0, 74_903.864),
            (2, 1600.0, 109.269),
            (2, 1700.0, 8.620),
            (2, -500.0, 16_764.037),
            (2, -3000.0, 78_304.257),
            (3, 1600.0, 119.265),
            (3, -500.0, 17_154.572),
            (3, -3000.0, 74_180.547),
            (4, 1600.0, 119.263),
            (4, -500.0, 17_168.513),
            (4, -3000.0, 74_180.547),
            (5, 1600.0, 90.368),
            (5, 1700.0, 15.094),
            (5, -500.0, 16_843.402),
            (5, -3000.0, 75_354.633),
            (5, 2300.0, 296.992),
            (6, 1600.0, 110.460),
            (6, 1700.0, 14.789),
            (6, -500.0, 17_003.064),
            (6, -3000.0, 73_311.271),
        ];
        ensure_auto_mounted(None);
        for &(model, year, want) in anchors {
            let jd = J2000 + (year - 2000.0) * 365.2425;
            let got =
                deltat_sec_with_model(jd, model as i32, SEFLG_SWIEPH as i32);
            assert!(
                (got - want).abs() < 0.05,
                "model {model} at year {year}: got {got:.3} s, reference {want:.3} s"
            );
        }
    }

    #[test]
    fn legacy_models_still_report_their_own_source() {
        let ancient = deltat_provenance(
            JD_BC500,
            SEMOD_DELTAT_ESPENAK_MEEUS_2006 as i32,
            0,
        );
        assert_eq!(ancient.source, DELTAT_ESPENAK);
        // After 1620 every historical model is routed through the same
        // Astronomical Almanac / IERS table, exactly as the reference.
        let modern = deltat_provenance(
            JD_2020,
            SEMOD_DELTAT_ESPENAK_MEEUS_2006 as i32,
            0,
        );
        assert!(
            matches!(
                modern.source,
                DELTAT_OBSERVED | DELTAT_AA_TABLE | DELTAT_AA_FUTURE
            ),
            "got {}",
            modern.source
        );
    }
}


/// Splits an ephemeris search path into directories: on `;` everywhere, and on `:` too except on
/// Windows, where it belongs to the drive letter (`C:\...`).
pub(crate) fn split_ephe_path(path: &str) -> impl Iterator<Item = &str> {
    path.split(move |c| c == ';' || (c == ':' && !cfg!(windows)))
}

#[cfg(test)]
mod ephe_path_tests {
    #[test]
    fn splits_like_the_platform() {
        let parts: Vec<&str> = super::split_ephe_path("C:\\eph;/opt/eph").collect();
        if cfg!(windows) {
            assert_eq!(parts, ["C:\\eph", "/opt/eph"]);
        } else {
            assert_eq!(parts, ["C", "\\eph", "/opt/eph"]);
        }
    }
}
