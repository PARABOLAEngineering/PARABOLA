//! Exact astronomical time scales, calendar conversions, ΔT models, TT↔TDB, and ERA/GMST/GAST (Apache-2.0).
//!
//! - Calendar conversions: Richards 64-bit integer proleptic Gregorian & Julian algorithm.
//! - ΔT (`TT - UT1`): Observed USNO IERS EOP + TAI-UTC (`1973–2027`), USNO historic/predicted table (`1657–2033`),
//!   Stephenson, Morrison & Hohenkerk (2016) Royal Society Table S15 cubic spline (`-720..2016`), and
//!   long-term tidal parabolic wing (`-13000..+17000`), plus Espenak-Meeus (2006) & classical model overrides.
//! - `TT <-> TDB`: Fairhead & Bretagnon (1990) analytical relativistic clock transformation.
//! - `ERA / GMST / GAST`: Capitaine, Wallace & Chapront (2003) / IAU 2006 with IERS 2010 Eq. of Equinoxes complementary terms.

#![allow(clippy::excessive_precision)]

use std::f64::consts::{PI, TAU};

use crate::bindings::{
    SEFLG_MOSEPH, SEFLG_SWIEPH, SEMOD_DELTAT_BORKOWSKI, SEMOD_DELTAT_ESPENAK_MEEUS_2006,
    SEMOD_DELTAT_STEPHENSON_ETC_2016, SEMOD_DELTAT_STEPHENSON_MORRISON_1984,
    SEMOD_DELTAT_STEPHENSON_MORRISON_1997, SEMOD_PREC_VONDRAK_2011, SEMOD_SIDT_IAU_1976,
    SEMOD_SIDT_IAU_2006, SEMOD_SIDT_LONGTERM, SE_GREG_CAL,
};
use crate::blob::{ensure_auto_mounted, mounted_blob};
use crate::nutation_tables::IERS2010_EE_COMP;
use crate::time_tables::SMH2016_SPLINE;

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
    let blob = mounted_blob()?;
    let steps = &blob.tai_utc;
    if steps.is_empty() || jd_utc < steps[0].jd {
        return None;
    }
    let idx = steps.partition_point(|s| s.jd <= jd_utc).saturating_sub(1);
    let st = steps[idx];
    let mjd = jd_utc - MJD_EPOCH;
    Some(st.base_sec + (mjd - st.mjd0) * st.drift)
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
const DELTAT_ESPENAK: &str = "Espenak & Meeus (2006) polynomial";
const DELTAT_CLASSICAL: &str = "Classical ΔT polynomial";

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
    ensure_auto_mounted(None);
    let year = jd_to_decimal_year(jd_ut);

    match model_code as u32 {
        SEMOD_DELTAT_ESPENAK_MEEUS_2006
        | SEMOD_DELTAT_STEPHENSON_MORRISON_1984
        | SEMOD_DELTAT_STEPHENSON_MORRISON_1997
        | SEMOD_DELTAT_BORKOWSKI => {
            // In 1973-2026 observed EOP still applies when DE441 active unless MOSEPH requested
            if (ephe_flag as u32 & SEFLG_MOSEPH) == 0 && (1973.0..=2027.0).contains(&year) {
                if let (Some(tai_utc), Some((_, _, ut1_utc))) =
                    (tai_minus_utc(jd_ut), interpolate_eop(jd_ut))
                {
                    return DeltaTProvenance {
                        seconds: 32.184 + tai_utc - ut1_utc,
                        source: DELTAT_OBSERVED,
                        uncertainty_sec: 0.001,
                    };
                }
            }
            if model_code as u32 == SEMOD_DELTAT_STEPHENSON_MORRISON_1984
                || model_code as u32 == SEMOD_DELTAT_STEPHENSON_MORRISON_1997
            {
                let u = (year - 1825.0) / 100.0;
                if year < -500.0 || year > 2050.0 {
                    return DeltaTProvenance {
                        seconds: -440.0 + 31.0 * u * u,
                        source: DELTAT_CLASSICAL,
                        uncertainty_sec: analytic_deltat_uncertainty(year),
                    };
                }
            }
            DeltaTProvenance {
                seconds: eval_espenak_meeus_2006(year),
                source: DELTAT_ESPENAK,
                uncertainty_sec: analytic_deltat_uncertainty(year),
            }
        }
        0 | SEMOD_DELTAT_STEPHENSON_ETC_2016 | _ => {
            // Tier 1: Exact IERS EOP UT1-UTC + USNO TAI-UTC (1973-2027, sub-millisecond accuracy)
            if (1973.08..=2027.2).contains(&year) {
                if let (Some(tai_utc), Some((_, _, ut1_utc))) =
                    (tai_minus_utc(jd_ut), interpolate_eop(jd_ut))
                {
                    return DeltaTProvenance {
                        seconds: 32.184 + tai_utc - ut1_utc,
                        source: DELTAT_OBSERVED,
                        uncertainty_sec: 0.001,
                    };
                }
            }
            // Tier 2: USNO table (restricted to >= 1955.0 so SMH2016 spline + tidal adj owns < 1955.0)
            if (1955.0..=2033.75).contains(&year) {
                if let Some(dt_usno) = interpolate_usno_deltat(year) {
                    return DeltaTProvenance {
                        seconds: dt_usno,
                        source: DELTAT_USNO,
                        uncertainty_sec: 0.05,
                    };
                }
            }
            // Tier 3: SMH (2016) Royal Society Table S15 cubic spline + tidal acceleration adjustment
            let mut dt = eval_smh2016_spline(year);
            if year < 1955.0 {
                let ef = ephe_flag as u32;
                let ndot = if (ef & SEFLG_MOSEPH) != 0 {
                    -25.580
                } else if (ef & SEFLG_SWIEPH) != 0 {
                    -25.936
                } else {
                    -25.800
                };
                let b = year - 1955.0;
                dt += -0.000_091 * (ndot - (-25.85)) * b * b;
            }
            DeltaTProvenance {
                seconds: dt,
                source: DELTAT_SMH2016,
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
pub fn equation_of_equinoxes_complementary_rad(jd_tt: f64) -> f64 {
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
/// mean Earth longitude precessed via Vondrak (2011) to mean ecliptic of date.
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
    let eps_m = crate::frames::mean_obliquity_rad(jd_tt, SEMOD_PREC_VONDRAK_2011 as i32);
    let p_mat = crate::frames::precession_j2000_to_date_matrix(
        jd_tt,
        SEMOD_PREC_VONDRAK_2011 as i32,
    );
    let v_j2k_eq = crate::frames::mat3_apply(
        &crate::frames::rot_x(-eps0),
        [l_j2k_rad.cos(), l_j2k_rad.sin(), 0.0],
    );
    let v_eq_d = crate::frames::mat3_apply(&p_mat, v_j2k_eq);
    let v_ecl_d = crate::frames::mat3_apply(&crate::frames::rot_x(eps_m), v_eq_d);
    let l_date_deg = (v_ecl_d[1].atan2(v_ecl_d[0]) * (180.0 / PI)).rem_euclid(360.0);
    let ofs_h = if jd_ut1 <= 2_396_758.5 {
        0.000_378_172 / 15.0
    } else {
        0.001_385_646 / 15.0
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

    /// Regression (formal/ParabolaFormal/SiderealTime.lean): IAU 1982 and IAU 2006 GMST agree to a
    /// few milliseconds over 1900–2100 at every time of day. The former implementation drifted
    /// by `236.555 s × (UT/24h)` because it counted the daily excess twice.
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
        let modern = deltat_provenance(JD_2020, SEMOD_DELTAT_STEPHENSON_ETC_2016 as i32, 0);
        assert!(modern.seconds.is_finite());
        assert!(!modern.source.is_empty());
        assert!(modern.uncertainty_sec >= 0.0);
        assert!(
            matches!(
                modern.source,
                "IERS EOP (UT1-UTC) + TAI-UTC, observed"
                    | "USNO historic/predicted ΔT table"
                    | "Stephenson, Morrison & Hohenkerk (2016) Table S15 spline + tidal correction"
            ),
            "unexpected modern ΔT tier: {}",
            modern.source
        );
    }

    #[test]
    fn deep_time_deltat_is_analytic_and_admits_its_uncertainty() {
        for jd in [JD_BC500, JD_AD3000] {
            let p = deltat_provenance(jd, SEMOD_DELTAT_STEPHENSON_ETC_2016 as i32, 0);
            assert!(p.seconds.is_finite(), "jd {jd}");
            assert_eq!(
                p.source,
                "Stephenson, Morrison & Hohenkerk (2016) Table S15 spline + tidal correction",
                "jd {jd}"
            );
            assert!(
                p.uncertainty_sec > 0.5,
                "deep-time ΔT uncertainty should be visibly larger than the observed tier, got {} at jd {jd}",
                p.uncertainty_sec
            );
        }
    }

    #[test]
    fn legacy_models_still_report_their_own_source() {
        let espenak = deltat_provenance(
            JD_2020,
            SEMOD_DELTAT_ESPENAK_MEEUS_2006 as i32,
            0,
        );
        assert!(espenak.seconds.is_finite());
        assert!(
            espenak.source.contains("Espenak") || espenak.source.contains("observed"),
            "got {}",
            espenak.source
        );
    }
}
