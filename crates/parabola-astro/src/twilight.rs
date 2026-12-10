//! Twilight charts — births or events when the Sun is near the horizon, where
//! the day/night *sect* is ambiguous.
//!
//! A chart cast within a few degrees of the horizon straddles two conventions:
//! modern astrology typically decides sect from the Sun's *geometric* altitude
//! (above or below the horizon), while many traditional texts speak of the Sun
//! being "above the earth". Because of atmospheric refraction and the solar
//! disc's angular size, the apparent (refracted, upper-limb) and geometric
//! altitudes disagree right at the horizon, and so do dawn/dusk boundary
//! conventions (civil, nautical, astronomical). This report exposes all of
//! those facts for one instant so a caller can decide, rather than silently
//! pick one.
//!
//! Rise/set and twilight instants come from the core's `swe_rise_trans` FFI;
//! altitudes from `swe_azalt` (as used elsewhere in this crate). The Hermetic
//! lots are computed under both sect assumptions so the caller can compare.

use std::os::raw::c_char;

use laminar_one::bindings::{
    SE_BIT_ASTRO_TWILIGHT, SE_BIT_CIVIL_TWILIGHT, SE_BIT_NAUTIC_TWILIGHT, SE_CALC_RISE,
    SE_CALC_SET, SE_EQU2HOR, SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_SATURN, SE_SUN, SE_VENUS,
    SEFLG_EQUATORIAL, SEFLG_SPEED, SEFLG_SWIEPH, swe_azalt, swe_calc_ut, swe_rise_trans,
};
use serde::{Deserialize, Serialize};

use crate::chart_model::{Chart, ChartOptions, HouseSystem, PlanetPosition};
use crate::lots::{HermeticLot, compute_all_hermetic};

/// Analysis of a single instant that falls near the horizon.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TwilightReport {
    /// Apparent (refracted) altitude of the Sun at `jd_ut`/`lat`/`lon`, in degrees.
    pub sun_altitude_deg: f64,
    /// `"day" | "civil" | "nautical" | "astronomical" | "night"` from the apparent altitude
    /// (`> -0.833` day; `> -6` civil; `> -12` nautical; `> -18` astronomical; else night).
    pub phase: String,
    /// True when the Sun's altitude is increasing (morning twilight) rather than falling.
    pub rising: bool,
    /// Sect from the *geometric* altitude: `"day"` if above the true horizon, else `"night"`.
    pub sect_by_altitude: String,
    /// True when the apparent altitude is within `[-6, +1]` degrees, i.e. traditions disagree.
    pub sect_ambiguous: bool,
    /// Signed minutes from the nearest sunrise/sunset event
    /// (negative = the instant is *before* that event).
    pub minutes_to_horizon: f64,
    /// The local day's sunrise around `jd_ut` (search ±1 day, nearest), if it occurs.
    pub sunrise_jd: Option<f64>,
    /// The local day's sunset around `jd_ut` (search ±1 day, nearest), if it occurs.
    pub sunset_jd: Option<f64>,
    /// Morning twilight crossings that occur: `("civil" | "nautical" | "astronomical", jd)`.
    pub dawn: Vec<(String, f64)>,
    /// Evening twilight crossings that occur: `("civil" | "nautical" | "astronomical", jd)`.
    pub dusk: Vec<(String, f64)>,
    /// Hermetic lot longitudes computed under a *day* chart.
    pub day_lots: Vec<(String, f64)>,
    /// Hermetic lot longitudes computed under a *night* chart.
    pub night_lots: Vec<(String, f64)>,
}

/// One Julian day in minutes (for converting small JD offsets to minutes).
const MINUTES_PER_DAY: f64 = 1440.0;

/// Apparent (refracted) and geometric altitude of the Sun, in degrees.
fn sun_altitudes(jd_ut: f64, lat: f64, lon: f64) -> Result<(f64, f64), String> {
    let mut xx_eq = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let eq_flag = (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_EQUATORIAL) as i32;
    let rc = unsafe {
        swe_calc_ut(
            jd_ut,
            SE_SUN as i32,
            eq_flag,
            xx_eq.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    if rc < 0 {
        let msg = unsafe { std::ffi::CStr::from_ptr(serr.as_ptr()) }
            .to_string_lossy()
            .into_owned();
        return Err(format!("swe_calc_ut failed for the Sun: {msg}"));
    }

    // swe_azalt expects geopos = [longitude, latitude, elevation_m] and, for
    // SE_EQU2HOR, xin = [right ascension, declination, distance].
    let mut geopos = [lon, lat, 0.0];
    let mut xin = [xx_eq[0], xx_eq[1], xx_eq[2]];
    let mut xaz = [0.0f64; 3];
    unsafe {
        swe_azalt(
            jd_ut,
            SE_EQU2HOR as i32,
            geopos.as_mut_ptr(),
            0.0,
            15.0,
            xin.as_mut_ptr(),
            xaz.as_mut_ptr(),
        );
    }
    // xaz = [azimuth, geometric(true) altitude, apparent(refracted) altitude].
    Ok((xaz[2], xaz[1]))
}

/// Collects the Sun's rise (or set) crossings between `jd_ut - 1` and `jd_ut + 1`.
///
/// `extra_bits` selects the event type: `0` for the horizon (sunrise/sunset),
/// or one of the twilight bits; the bit is combined with `SE_CALC_RISE`/`SE_CALC_SET`.
fn collect_crossings(jd_ut: f64, lat: f64, lon: f64, rise: bool, extra_bits: u32) -> Vec<f64> {
    let start = jd_ut - 1.0;
    let end = jd_ut + 1.0;
    let base = if rise { SE_CALC_RISE } else { SE_CALC_SET };
    let rsmi = (base | extra_bits) as i32;
    let mut geopos = [lon, lat, 0.0];

    let mut out = Vec::new();
    let mut cursor = start;
    // A body crosses a given altitude at most ~once per day, so a handful of
    // forward searches safely covers the ±1 day window (and stops early on
    // polar days where the crossing never occurs).
    for _ in 0..4 {
        let mut tret = 0.0f64;
        let mut serr = [0 as c_char; 256];
        let rc = unsafe {
            swe_rise_trans(
                cursor,
                SE_SUN as i32,
                std::ptr::null(),
                SEFLG_SWIEPH as i32,
                rsmi,
                geopos.as_mut_ptr(),
                0.0,
                15.0,
                &mut tret,
                serr.as_mut_ptr(),
            )
        };
        if rc < 0 || !tret.is_finite() || tret <= cursor {
            break;
        }
        out.push(tret);
        if tret >= end {
            break;
        }
        cursor = tret + 1e-6;
    }
    out
}

/// Picks the candidate closest to `target`.
fn nearest(candidates: &[f64], target: f64) -> Option<f64> {
    candidates
        .iter()
        .copied()
        .min_by(|a, b| (a - target).abs().total_cmp(&(b - target).abs()))
}

/// Builds a tropical `Chart` for `jd_ut`/`lat`/`lon`, mirroring how
/// `ops::zr_periods_for_chart` obtains one (planets from the engine batch,
/// houses/ASC/MC from `compute_houses_at`). Returns `None` if either the
/// planets or houses can't be computed (e.g. pathological latitudes).
fn build_chart(jd_ut: f64, lat: f64, lon: f64) -> Option<Chart> {
    let body_ids = [
        SE_SUN as i32,
        SE_MOON as i32,
        SE_MERCURY as i32,
        SE_VENUS as i32,
        SE_MARS as i32,
        SE_JUPITER as i32,
        SE_SATURN as i32,
    ];
    let positions = crate::ops::compute_planet_positions(jd_ut, &body_ids);
    if positions.is_empty() {
        return None;
    }
    let houses = crate::ops::compute_houses_at(jd_ut, lat, lon, HouseSystem::Placidus.code())?;
    if houses.cusps.len() < 13 || houses.ascmc.len() < 10 {
        return None;
    }

    let planets: Vec<PlanetPosition> = positions
        .iter()
        .map(|p| PlanetPosition {
            name: crate::bodies::KNOWN_BODIES
                .iter()
                .find(|b| b.name == p.name.as_str())
                .map(|b| b.name)
                .unwrap_or("Unknown"),
            ipl: 0,
            lon: p.lon,
            lat: p.lat,
            distance: p.dist,
            ra: 0.0,
            dec: 0.0,
        })
        .collect();

    let mut cusps = [0.0f64; 13];
    cusps.copy_from_slice(&houses.cusps[..13]);
    let mut ascmc = [0.0f64; 10];
    ascmc.copy_from_slice(&houses.ascmc[..10]);

    Some(Chart {
        jd_ut,
        planets,
        houses: Some(cusps),
        ascmc: Some(ascmc),
        options: ChartOptions::default(),
    })
}

/// Converts `(HermeticLot, lon)` pairs into `(name, lon)` pairs.
fn lots_to_named(computed: Vec<(HermeticLot, f64)>) -> Vec<(String, f64)> {
    computed
        .into_iter()
        .map(|(lot, lon)| (format!("{lot:?}"), lon))
        .collect()
}

/// Analyses a twilight chart at `jd_ut` (UT) for a geographic position.
pub fn analyze_twilight(jd_ut: f64, lat: f64, lon: f64) -> Result<TwilightReport, String> {
    laminar_one::ensure_ephe_blob_mounted();

    if !jd_ut.is_finite() {
        return Err("jd_ut must be finite".to_string());
    }
    if !(-90.0..=90.0).contains(&lat) {
        return Err("latitude must be within [-90, 90]".to_string());
    }
    if !lon.is_finite() {
        return Err("longitude must be finite".to_string());
    }

    let (sun_altitude_deg, alt_geometric) = sun_altitudes(jd_ut, lat, lon)?;

    let phase = (if sun_altitude_deg > -0.833 {
        "day"
    } else if sun_altitude_deg > -6.0 {
        "civil"
    } else if sun_altitude_deg > -12.0 {
        "nautical"
    } else if sun_altitude_deg > -18.0 {
        "astronomical"
    } else {
        "night"
    })
    .to_string();

    // Rising vs falling: sample the altitude one minute ahead.
    let rising = match sun_altitudes(jd_ut + 1.0 / MINUTES_PER_DAY, lat, lon) {
        Ok((next_alt, _)) => next_alt > sun_altitude_deg,
        Err(_) => false,
    };

    let sect_by_altitude = (if alt_geometric > 0.0 { "day" } else { "night" }).to_string();
    let sect_ambiguous = (-6.0..=1.0).contains(&sun_altitude_deg);

    // Sunrise / sunset: nearest crossing within ±1 day.
    let sunrise_jd = nearest(&collect_crossings(jd_ut, lat, lon, true, 0), jd_ut);
    let sunset_jd = nearest(&collect_crossings(jd_ut, lat, lon, false, 0), jd_ut);

    let minutes_to_horizon = {
        let mut nearest_event: Option<f64> = None;
        for candidate in [sunrise_jd, sunset_jd].into_iter().flatten() {
            if nearest_event.is_none_or(|b| (candidate - jd_ut).abs() < (b - jd_ut).abs()) {
                nearest_event = Some(candidate);
            }
        }
        // Negative when the instant precedes the event ("negative = before it");
        // 0.0 when the Sun neither rises nor sets (polar day/night).
        nearest_event.map_or(0.0, |t| (jd_ut - t) * MINUTES_PER_DAY)
    };

    // Dawn / dusk twilight crossings, only those that actually occur.
    let mut dawn = Vec::new();
    let mut dusk = Vec::new();
    let twilight_levels = [
        ("civil", SE_BIT_CIVIL_TWILIGHT),
        ("nautical", SE_BIT_NAUTIC_TWILIGHT),
        ("astronomical", SE_BIT_ASTRO_TWILIGHT),
    ];
    for (name, bits) in twilight_levels {
        if let Some(t) = nearest(&collect_crossings(jd_ut, lat, lon, true, bits), jd_ut) {
            dawn.push((name.to_string(), t));
        }
        if let Some(t) = nearest(&collect_crossings(jd_ut, lat, lon, false, bits), jd_ut) {
            dusk.push((name.to_string(), t));
        }
    }

    // Hermetic lots under both sect assumptions.
    let (day_lots, night_lots) = match build_chart(jd_ut, lat, lon) {
        Some(chart) => (
            lots_to_named(compute_all_hermetic(&chart, true)),
            lots_to_named(compute_all_hermetic(&chart, false)),
        ),
        None => (Vec::new(), Vec::new()),
    };

    Ok(TwilightReport {
        sun_altitude_deg,
        phase,
        rising,
        sect_by_altitude,
        sect_ambiguous,
        minutes_to_horizon,
        sunrise_jd,
        sunset_jd,
        dawn,
        dusk,
        day_lots,
        night_lots,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    // 2024-06-21 00:00 UT is JD 2460482.5.
    const JD_2024_06_21: f64 = 2460482.5;

    fn jd_at_ut_hour(hour: f64) -> f64 {
        JD_2024_06_21 + hour / 24.0
    }

    const LONDON_LAT: f64 = 51.5074;
    const LONDON_LON: f64 = -0.1278;

    fn lot_lon(lots: &[(String, f64)], name: &str) -> Option<f64> {
        lots.iter().find(|(n, _)| n == name).map(|(_, l)| *l)
    }

    #[test]
    fn sunrise_instant_is_horizon_ambiguous() {
        laminar_one::ensure_ephe_blob_mounted();
        // 03:43 UT is London's sunrise on the summer solstice (within a few minutes).
        let jd = jd_at_ut_hour(3.0 + 43.0 / 60.0);
        let report = analyze_twilight(jd, LONDON_LAT, LONDON_LON).expect("twilight analysis");
        assert!(
            report.phase == "day" || report.phase == "civil",
            "phase at sunrise was {}",
            report.phase
        );
        assert!(report.sect_ambiguous, "sect should be ambiguous at sunrise");
        let sunrise = report.sunrise_jd.expect("sunrise should occur");
        let delta_minutes = (sunrise - jd).abs() * MINUTES_PER_DAY;
        assert!(
            delta_minutes <= 5.0,
            "sunrise was {delta_minutes:.2} min from 03:43 UT"
        );
    }

    #[test]
    fn midday_is_unambiguously_day() {
        laminar_one::ensure_ephe_blob_mounted();
        let report = analyze_twilight(jd_at_ut_hour(12.0), LONDON_LAT, LONDON_LON)
            .expect("twilight analysis");
        assert_eq!(report.phase, "day");
        assert!(!report.sect_ambiguous);
        assert_eq!(report.sect_by_altitude, "day");
    }

    #[test]
    fn midsummer_midnight_is_never_full_dark() {
        laminar_one::ensure_ephe_blob_mounted();
        let report = analyze_twilight(jd_at_ut_hour(0.0), LONDON_LAT, LONDON_LON)
            .expect("twilight analysis");
        assert!(
            report.phase == "nautical" || report.phase == "astronomical",
            "London midsummer midnight should be twilight, got {}",
            report.phase
        );
        assert_eq!(report.sect_by_altitude, "night");
    }

    #[test]
    fn both_sects_produce_lots_and_fortune_differs() {
        laminar_one::ensure_ephe_blob_mounted();
        let report = analyze_twilight(jd_at_ut_hour(12.0), LONDON_LAT, LONDON_LON)
            .expect("twilight analysis");
        assert!(!report.day_lots.is_empty(), "day lots should be present");
        assert!(!report.night_lots.is_empty(), "night lots should be present");
        let day_fortune = lot_lon(&report.day_lots, "Fortune").expect("day Lot of Fortune");
        let night_fortune = lot_lon(&report.night_lots, "Fortune").expect("night Lot of Fortune");
        let diff = (day_fortune - night_fortune).rem_euclid(360.0);
        assert!(
            diff > 1e-6 && (360.0 - diff) > 1e-6,
            "day and night Lot of Fortune should differ (day={day_fortune}, night={night_fortune})"
        );
    }
}
