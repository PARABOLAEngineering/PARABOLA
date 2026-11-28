//! Exact astronomical time scales, calendar conversions, ΔT models, TT↔TDB, and ERA/GMST/GAST (Apache-2.0).
//!
//! - Calendar conversions: Richards 64-bit integer proleptic Gregorian & Julian algorithm.
//! - ΔT (`TT - UT1`): Observed USNO IERS EOP + TAI-UTC (`1973–2027`), USNO historic/predicted table (`1657–2033`),
//!   Stephenson, Morrison & Hohenkerk (2016) and Morrison et al. (2021, "Addendum 2020") Table S15 cubic
//!   splines (`-720..2016` / `-720..2019`; the 2021 fit is the default), and
//!   long-term tidal parabolic wing (`-13000..+17000`), plus Espenak-Meeus (2006) & classical model overrides.
//! - `TT <-> TDB`: Fairhead & Bretagnon (1990) analytical relativistic clock transformation.
//! - `ERA / GMST / GAST`: Capitaine, Wallace & Chapront (2003) / IAU 2006 with IERS 2010 Eq. of Equinoxes complementary terms.

#![allow(clippy::excessive_precision)]

use std::f64::consts::{PI, TAU};

use crate::bindings::{
    SEFLG_JPLEPH, SEFLG_MOSEPH, SEFLG_SWIEPH, SEMOD_DELTAT_ESPENAK_MEEUS_2006,
    SEMOD_DELTAT_MORRISON_ETC_2021, SEMOD_DELTAT_STEPHENSON_ETC_2016,
    SEMOD_DELTAT_STEPHENSON_MORRISON_1984,
    SEMOD_DELTAT_MORRISON_STEPHENSON_2004, SEMOD_DELTAT_STEPHENSON_1997, SEMOD_PREC_VONDRAK_2011,
    SEMOD_SIDT_IAU_1976,
    SEMOD_SIDT_IAU_2006, SEMOD_SIDT_LONGTERM, SE_GREG_CAL,
};
use crate::blob::{ensure_auto_mounted, mounted_blob};
use crate::nutation_tables::IERS2010_EE_COMP;
use crate::time_tables::{AA_DELTAT_YEARLY_1620, SMH2016_SPLINE, SMH2020_SPLINE};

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

/// One Stephenson–Morrison–Hohenkerk ΔT fit: its Table S15 spline, the
/// long-term parabola `c + k·u²` (`u = (Y − 1825)/100`) used before −720, the
/// lunar tidal acceleration its tables assume, and the year where the
/// observed/predicted ΔT table takes over.
struct SmhFit {
    spline: &'static [[f64; 6]],
    lt_c: f64,
    lt_k: f64,
    table_ndot: f64,
    spline_until: f64,
    /// Years after `spline_until` over which the spline fades linearly into
    /// the observed table (0 = hard hand-over).
    handover_fade: f64,
}

/// Stephenson, Morrison & Hohenkerk (2016): 32.5 s/cy² parabola (their long-term
/// 1.78 ms/cy lod trend), constant chosen for continuity at −720.
const SMH2016_FIT: SmhFit = SmhFit {
    spline: &SMH2016_SPLINE,
    lt_c: -499.733_7208,
    lt_k: 32.5,
    table_ndot: -25.85,
    spline_until: 1952.0,
    handover_fade: 3.0,
};

/// Morrison et al. (2021) "Addendum 2020". The spline is the published Table
/// S15 (v. 2020). The parabola (≈1.717 ms/cy lod trend), the −25.82″/cy²
/// tidal reference and the 1959 hand-over to the observed table were
/// determined black-box against the reference (see
/// parity_bench/findings/2026-11-28-upstream-swisseph-2.10.04.md).
const SMH2020_FIT: SmhFit = SmhFit {
    spline: &SMH2020_SPLINE,
    lt_c: 65.663_1,
    lt_k: 31.350_721,
    table_ndot: -25.82,
    spline_until: 1959.25,
    handover_fade: 0.0,
};

/// Far-future long-term parabola (both fits), reached exactly at [`FUTURE_JOIN_YEAR`].
/// Takes a Gregorian-mean epoch year; the parabola itself is in Julian years.
#[inline]
fn longterm_future(year: f64) -> f64 {
    let year = 2000.0 + (year - 2000.0) * (365.2425 / 365.25);
    let u = (year - 1825.0) / 100.0;
    142.029_692_853 - 113.749_110_198 * u + 32.5 * u * u
}

const FUTURE_JOIN_YEAR: f64 = 2500.0;

/// ΔT between the end of the observed/predicted table `(y0, v0)` and
/// [`FUTURE_JOIN_YEAR`]. The curve is the cubic in `t = (Y_julian − 2000)/100`
/// the reference follows over 2034–2500 (black-box fit, residual < 0.04 s; it
/// meets the long-term parabola in value at 2500), plus a linear fade of the
/// offset at `y0` so it joins this engine's own table end without a step.
fn future_bridge(year: f64, y0: f64, v0: f64, _m0: f64) -> f64 {
    let y1 = FUTURE_JOIN_YEAR;
    if year >= y1 {
        return longterm_future(year);
    }
    let cubic = |y: f64| {
        let t = (y - 2000.0) * (365.2425 / 365.25) / 100.0;
        64.333_822_349 + t * (17.008_021_302 + t * (8.118_287_541 + t * 4.021_200_798))
    };
    let offset0 = v0 - cubic(y0);
    let fade = ((y1 - year) / (y1 - y0)).clamp(0.0, 1.0);
    cubic(year) + offset0 * fade
}

/// End point and end slope of the observed/predicted ΔT table.
fn usno_tail() -> Option<(f64, f64, f64)> {
    let blob = mounted_blob()?;
    let pts = &blob.deltat_usno;
    if pts.len() < 2 {
        return None;
    }
    let (x1, v1) = pts[pts.len() - 1];
    let (x0, v0) = pts[pts.len() - 2];
    Some((x1, v1, if x1 > x0 { (v1 - v0) / (x1 - x0) } else { 0.0 }))
}

/// Spline (or the long-term parabola before −720), without tidal correction.
fn eval_smh_spline(fit: &SmhFit, year: f64) -> f64 {
    let first = fit.spline[0][0];
    let last = fit.spline[fit.spline.len() - 1][1];
    if year < first {
        let u = (year - 1825.0) / 100.0;
        return fit.lt_c + fit.lt_k * u * u;
    }
    if year > last {
        // Only reached when the observed/predicted table is unavailable.
        let r = fit.spline[fit.spline.len() - 1];
        let v_end = r[2] + r[3] + r[4] + r[5];
        let slope = (r[3] + 2.0 * r[4] + 3.0 * r[5]) / (r[1] - r[0]);
        return future_bridge(year, last, v_end, slope);
    }
    let idx = fit
        .spline
        .partition_point(|r| r[1] <= year)
        .min(fit.spline.len() - 1);
    let r = fit.spline[idx];
    let t = (year - r[0]) / (r[1] - r[0]);
    r[2] + t * (r[3] + t * (r[4] + t * r[5]))
}

#[cfg(test)]
fn eval_smh2016_spline(year: f64) -> f64 {
    eval_smh_spline(&SMH2016_FIT, year)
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
    "Morrison, Stephenson, Hohenkerk & Zawilski (2021) Table S15 (2020) spline + tidal correction";
const DELTAT_EXTRAPOLATED: &str = "Extrapolation into the long-term parabola (beyond the USNO table)";
const DELTAT_ESPENAK: &str = "Espenak & Meeus (2006) polynomial";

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
    // ΔT models take a uniform epoch year (2000 + days/365.2425, the Gregorian
    // mean year) rather than calendar-year fractions; only the far-future
    // parabola is stated in Julian years (see `longterm_future`).
    let year = 2000.0 + (jd_ut - J2000) / 365.2425;

    match model_code as u32 {
        SEMOD_DELTAT_STEPHENSON_MORRISON_1984
        | SEMOD_DELTAT_STEPHENSON_1997
        | SEMOD_DELTAT_MORRISON_STEPHENSON_2004
        | SEMOD_DELTAT_ESPENAK_MEEUS_2006 => classic_deltat(model_code as u32, jd_ut, ephe_flag),
        SEMOD_DELTAT_STEPHENSON_ETC_2016 => smh_deltat(&SMH2016_FIT, DELTAT_SMH2016, jd_ut, year, ephe_flag),
        0 | SEMOD_DELTAT_MORRISON_ETC_2021 | _ => {
            smh_deltat(&SMH2020_FIT, DELTAT_SMH2020, jd_ut, year, ephe_flag)
        }
    }
}

// MARK: - Classic ΔT models (codes 1–4)
//
// Four pre-2016 models share one modern tier: the Astronomical Almanac table
// from 1620 (2-year steps, 1620–1656) continued by the USNO historic /
// observed / predicted table, observed IERS EOP for 1973–2027, and past the
// table a 100-year linear fade into the long-term parabola −20 + 31·u²
// (u = (Y − 1820)/100, Julian years). Before the table each model has its
// own published form. All apply the Stephenson & Morrison lunar tidal
// adjustment relative to −26″/cy² before 1955. Each tier's year convention
// (Julian years, Gregorian-mean years, or calendar years) and the transition
// details were established black-box against the reference; see
// parity_bench/findings/2026-11-28-upstream-swisseph-2.10.04.md.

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

const DELTAT_SM1984: &str = "Stephenson & Morrison (1984)";
const DELTAT_S1997: &str = "Stephenson (1997) table";
const DELTAT_MS2004: &str = "Morrison & Stephenson (2004) table";
const DELTAT_AA_TABLE: &str = "Astronomical Almanac / USNO historic ΔT table";

fn interp_nodes(nodes: &[(f64, f64)], x: f64) -> f64 {
    let i = nodes.partition_point(|n| n.0 <= x).clamp(1, nodes.len() - 1);
    let (x0, y0) = nodes[i - 1];
    let (x1, y1) = nodes[i];
    y0 + (x - x0) / (x1 - x0) * (y1 - y0)
}

/// Calendar decimal year: Julian calendar before 1582-10-15, Gregorian after.
fn calendar_decimal_year(jd: f64) -> f64 {
    const GREGORIAN_START_JD: f64 = 2_299_160.5;
    let cal = |y: i32| if julday(y, 1, 1, 0.0, 1) >= GREGORIAN_START_JD { 1 } else { 0 };
    let greg = if jd >= GREGORIAN_START_JD { 1 } else { 0 };
    let (y, _, _, _) = revjul(jd, greg);
    let j0 = julday(y, 1, 1, 0.0, cal(y));
    let j1 = julday(y + 1, 1, 1, 0.0, cal(y + 1));
    y as f64 + (jd - j0) / (j1 - j0).max(365.0)
}

/// Tidal adjustment of a classic table (referenced to −26″/cy²) to the ephemeris in use.
fn classic_tidal(year: f64, ephe_flag: i32) -> f64 {
    if year >= 1955.0 {
        return 0.0;
    }
    let b = year - 1955.0;
    -0.000_091 * (ephemeris_tidal_accel(ephe_flag) + 26.0) * b * b
}

/// Lunar tidal acceleration (″/cy²) implied by the selected ephemeris; no
/// ephemeris bit means the default (SWIEPH), as in `swe_calc`. The Moshier
/// value is the reference's, measured black-box (flag-to-flag ΔT difference).
fn ephemeris_tidal_accel(ephe_flag: i32) -> f64 {
    let ef = ephe_flag as u32;
    if (ef & SEFLG_MOSEPH) != 0 {
        -25.579_7
    } else if (ef & SEFLG_SWIEPH) != 0 || (ef & (SEFLG_JPLEPH | SEFLG_SWIEPH | SEFLG_MOSEPH)) == 0 {
        -25.936
    } else {
        -25.800
    }
}

/// Shared 1620+ table: Astronomical Almanac yearly values to 1955, then the
/// USNO observed/predicted table; `None` past its end.
fn classic_table(year: f64) -> Option<f64> {
    if year < 1955.0 {
        let x = (year - 1620.0).max(0.0);
        let i = (x.floor() as usize).min(AA_DELTAT_YEARLY_1620.len() - 2);
        let f = x - i as f64;
        return Some(AA_DELTAT_YEARLY_1620[i] + f * (AA_DELTAT_YEARLY_1620[i + 1] - AA_DELTAT_YEARLY_1620[i]));
    }
    interpolate_usno_deltat(year).filter(|_| year <= CLASSIC_TABLE_END)
}

/// The classic models leave the table at 2033.0 (the reference's table end).
const CLASSIC_TABLE_END: f64 = 2033.0;

fn classic_deltat(model: u32, jd_ut: f64, ephe_flag: i32) -> DeltaTProvenance {
    let y_jul = 2000.0 + (jd_ut - J2000) / 365.25;
    let y_greg = 2000.0 + (jd_ut - J2000) / 365.2425;
    let y_cal = calendar_decimal_year(jd_ut);
    let table_start = if model == SEMOD_DELTAT_ESPENAK_MEEUS_2006 { 1633.7 } else { 1620.0 };

    if y_greg >= table_start {
        if (1973.08..=2027.2).contains(&y_greg) {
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
        if let Some(v) = classic_table(y_greg) {
            return DeltaTProvenance {
                seconds: v + classic_tidal(y_greg, ephe_flag),
                source: DELTAT_AA_TABLE,
                uncertainty_sec: if y_greg < 1955.0 { 0.5 } else { 0.05 },
            };
        }
        // Past the table: fade the offset to −20 + 31·u² over 100 years.
        let parabola = |y: f64| {
            let u = (y - 1820.0) / 100.0;
            -20.0 + 31.0 * u * u
        };
        let y0 = CLASSIC_TABLE_END;
        let v0 = interpolate_usno_deltat(y0).unwrap_or(70.98);
        let y0_jul = 2000.0 + (y0 - 2000.0) * (365.2425 / 365.25);
        let fade = (1.0 - (y_jul - y0_jul) / 100.0).clamp(0.0, 1.0);
        return DeltaTProvenance {
            seconds: parabola(y_jul) - (parabola(y0_jul) - v0) * fade,
            source: DELTAT_EXTRAPOLATED,
            uncertainty_sec: analytic_deltat_uncertainty(y_greg),
        };
    }

    let (seconds, source) = match model {
        SEMOD_DELTAT_STEPHENSON_MORRISON_1984 => {
            let e = (y_jul - 1800.0) / 100.0;
            let v = if y_jul < 948.0 {
                147.327_5 + e * (122.319_46 + e * 35.058_240)
            } else {
                -4.540_4 + e * (5.799_27 + e * 23.638_222)
            };
            (v, DELTAT_SM1984)
        }
        SEMOD_DELTAT_STEPHENSON_1997 => {
            let w = (y_jul - 1735.0) / 100.0;
            let v = if y_jul < -600.0 {
                -20.0 + 35.0 * w * w
            } else if y_jul < -500.0 {
                -17_017.141_4 + w * (-795.456_64 + w * 32.107_945)
            } else if y_jul < 1600.0 {
                let x = (y_jul + 500.0) / 50.0;
                let i = (x.floor() as usize).min(STEPHENSON_1997_TABLE.len() - 2);
                let f = x - i as f64;
                STEPHENSON_1997_TABLE[i] + f * (STEPHENSON_1997_TABLE[i + 1] - STEPHENSON_1997_TABLE[i])
            } else {
                110.0 + (y_jul - 1600.0) / 20.0 * (AA_DELTAT_YEARLY_1620[0] - 110.0)
            };
            (v, DELTAT_S1997)
        }
        SEMOD_DELTAT_MORRISON_STEPHENSON_2004 => {
            let parabola = |y: f64| {
                let u = (y - 1820.0) / 100.0;
                -20.0 + 32.0 * u * u
            };
            let v = if y_greg < -1100.0 {
                parabola(y_greg)
            } else if y_cal < -1000.0 {
                // Black-box transition from the parabola onto the table (≤ 0.45 s).
                let s = ((y_greg + 1100.0) / 100.0).clamp(0.0, 1.0);
                parabola(y_greg) + (-0.064_60 + s * (-24.154_01 + s * -3.542_20))
            } else if y_cal < 1600.0 {
                interp_nodes(&MORRISON_STEPHENSON_2004_TABLE, y_cal)
            } else {
                120.0 + (y_cal - 1600.0) / 20.0 * (AA_DELTAT_YEARLY_1620[0] - 120.0)
            };
            (v, DELTAT_MS2004)
        }
        _ => (eval_espenak_meeus_2006(y_greg), DELTAT_ESPENAK),
    };
    // Stephenson & Morrison (1984) does not depend on the ephemeris in the
    // reference: its tidal term is fixed at the default (SWIEPH) value.
    let tidal_flag = if model == SEMOD_DELTAT_STEPHENSON_MORRISON_1984 {
        SEFLG_SWIEPH as i32
    } else {
        ephe_flag
    };
    DeltaTProvenance {
        seconds: seconds + classic_tidal(y_greg, tidal_flag),
        source,
        uncertainty_sec: analytic_deltat_uncertainty(y_greg),
    }
}

/// The SMH-family tiers: observed IERS EOP (1973–2027), then the USNO
/// observed/predicted table from the fit's hand-over year, the fit's spline
/// with the lunar tidal-acceleration adjustment before that, and past the
/// table a Hermite bridge into the long-term parabola.
fn smh_deltat(
    fit: &SmhFit,
    source: &'static str,
    jd_ut: f64,
    year: f64,
    ephe_flag: i32,
) -> DeltaTProvenance {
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
    // Tier 2: USNO observed/predicted table from the fit's hand-over year.
    if year >= fit.spline_until {
        if let Some(dt_usno) = interpolate_usno_deltat(year) {
            let w = if fit.handover_fade > 0.0 {
                ((year - fit.spline_until) / fit.handover_fade).min(1.0)
            } else {
                1.0
            };
            let seconds = if w < 1.0 {
                let spline = smh_spline_with_tidal(fit, year, ephe_flag);
                spline + w * (dt_usno - spline)
            } else {
                dt_usno
            };
            return DeltaTProvenance {
                seconds,
                source: DELTAT_USNO,
                uncertainty_sec: 0.05,
            };
        }
        if let Some((y0, v0, m0)) = usno_tail() {
            if year > y0 {
                return DeltaTProvenance {
                    seconds: future_bridge(year, y0, v0, m0),
                    source: DELTAT_EXTRAPOLATED,
                    uncertainty_sec: analytic_deltat_uncertainty(year),
                };
            }
        }
    }
    // Tier 3: Table S15 cubic spline (+ long-term parabola) + tidal acceleration adjustment
    DeltaTProvenance {
        seconds: smh_spline_with_tidal(fit, year, ephe_flag),
        source,
        uncertainty_sec: analytic_deltat_uncertainty(year),
    }
}

/// Spline value adjusted from the fit's reference lunar tidal acceleration to
/// the one of the ephemeris in use (Stephenson & Morrison convention).
fn smh_spline_with_tidal(fit: &SmhFit, year: f64, ephe_flag: i32) -> f64 {
    let mut dt = eval_smh_spline(fit, year);
    if year < 1955.0 {
        let b = year - 1955.0;
        dt += -0.000_091 * (ephemeris_tidal_accel(ephe_flag) - fit.table_ndot) * b * b;
    }
    dt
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
            // Before the spline: the fit's long-term parabola; after the
            // observed/predicted table: the extrapolation into it.
            let expected = if jd < J2000 { DELTAT_SMH2016 } else { DELTAT_EXTRAPOLATED };
            assert_eq!(p.source, expected, "jd {jd}");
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
        // In 2020 the classic models use the observed / tabulated ΔT, as the
        // reference does; their own polynomial only applies before the table.
        assert!(
            espenak.source == DELTAT_OBSERVED || espenak.source == DELTAT_AA_TABLE,
            "got {}",
            espenak.source
        );
        let early = deltat_provenance(julday(1500, 1, 1, 0.0, 0), SEMOD_DELTAT_ESPENAK_MEEUS_2006 as i32, 0);
        assert_eq!(early.source, DELTAT_ESPENAK);
    }

    /// Black-box anchors against upstream Swiss Ephemeris v2.10.04 (SWIEPH,
    /// 1 January, seconds); see parity_bench/findings. Model 6 is the default.
    #[test]
    fn deltat_models_match_reference_anchors() {
        let cases: [(i32, i32, f64); 12] = [
            (6, 1600, 110.46),
            (6, -500, 17003.06),
            (6, -3000, 73311.27),
            (5, 1600, 90.37),
            (5, 2300, 296.99),
            (1, 1600, 77.67),
            (2, 1600, 109.27),
            (3, 1600, 119.27),
            (4, 1600, 119.26),
            (1, 1700, 8.62),
            (4, -500, 17168.51),
            (2, 2100, 206.65),
        ];
        for (model, year, expect) in cases {
            let jd = 2_451_545.0 + (year as f64 - 2000.0) * 365.2425;
            let got = deltat_sec_with_model(jd, model, SEFLG_SWIEPH as i32);
            let tol = if year < -1000 { 2.0 } else { 0.6 };
            assert!((got - expect).abs() < tol, "model {model} year {year}: {got} vs {expect}");
        }
        let default = deltat_sec_with_model(2_451_545.0 - 400.0 * 365.2425, 0, SEFLG_SWIEPH as i32);
        let m6 = deltat_sec_with_model(2_451_545.0 - 400.0 * 365.2425, 6, SEFLG_SWIEPH as i32);
        assert_eq!(default, m6, "model 0 must be the 2021 default");
    }
}
