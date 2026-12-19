//! Sparse-data chart analysis (partial dates, unknown time, missing location)
//! with longitudinal uncertainty bounds, month-by-month annual ephemeris
//! breakdowns, and bi-wheel synastry/event chart comparison.

use std::os::raw::c_char;

use chrono::{Datelike, NaiveDate};
use laminar_one::bindings::{
    SEFLG_EQUATORIAL, SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH, SE_CHIRON,
    SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PLUTO, SE_SATURN,
    SE_SUN, SE_TRUE_NODE, SE_URANUS, SE_VENUS, swe_calc_ut, swe_get_ayanamsa_ex_ut,
    swe_houses_ex2, swe_set_sid_mode,
};
use laminar_one::engine::parallel_get_chart_planets_batch;
use laminar_one::sidereal::{
    JulianDate, PreparedSiderealTransform, ScopedStateGuard, SiderealConfig,
    SiderealDiagnosticReport, calculate_planets_sidereal,
};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

use crate::chart_calc::{
    ASPECT_STD, AnalyzedLot, AnalyzedMidpoint, ayanamsa_from_swe_code, ayanamsa_label,
    build_hermetic_lots, compute_analyzed_midpoints, compute_planet_equatorial,
    ephemeris_source_from_rc, house_for_longitude, local_ndt_to_utc_jd, nakshatra_fields,
    search_cities, sidereal_summary_fields, signed_lon_diff, traditional_dignity,
    transform_cusps_and_angles_with_prep, utc_ndt_to_jd,
};
use crate::chart_model::true_obliquity_deg;
use crate::bodies::{DEFAULT_BODY_IDS, body_name};
use crate::lunations::{EphemerisConfig, LunationKind, ScanOptions, scan_lunations};
use crate::ops::{
    PlanetPosition, ZodiacCalculation, compute_gst, jd_to_utc,
};
use crate::zodiac::{Sign, ZodiacPosition};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SparseChartQuery {
    pub year: i32,
    #[serde(default)]
    pub month: Option<u32>,
    #[serde(default)]
    pub day: Option<u32>,
    #[serde(default = "default_time_type")]
    pub time_type: String,
    #[serde(default)]
    pub time_str: Option<String>,
    #[serde(default)]
    pub location_name: Option<String>,
    #[serde(default)]
    pub lat: Option<f64>,
    #[serde(default)]
    pub lon: Option<f64>,
    #[serde(default)]
    pub timezone: Option<String>,
    #[serde(default = "default_hsys")]
    pub hsys: String,
    #[serde(default)]
    pub sidereal_ayanamsa: Option<i32>,
    #[serde(default)]
    pub body_ids: Vec<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sidereal_config: Option<SiderealConfig>,
    /// `"actual_sky"` names constellations and measures real angles; anything else is a zodiac of signs.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub zodiac_mode: Option<String>,
}

fn default_time_type() -> String {
    "EXACT".to_string()
}

fn default_hsys() -> String {
    "W".to_string()
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SparsePlanetPos {
    pub id: i32,
    pub name: String,
    pub lon: f64,
    pub lat: f64,
    pub dist: f64,
    pub speed_lon: f64,
    pub ra: f64,
    pub dec: f64,
    pub is_retrograde: bool,
    pub is_out_of_bounds: bool,
    pub sign_index: u8,
    pub sign_name: String,
    pub deg: u8,
    pub min: u8,
    pub sec: u8,
    pub house: u8,
    pub dignity: Option<String>,
    pub uncertainty_span_deg: f64,
    pub arc_start_lon: f64,
    pub arc_end_lon: f64,
    pub crosses_sign_boundary: bool,
    pub possible_signs: Vec<String>,
    pub stations_in_window: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nakshatra: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nakshatra_index: Option<u8>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nakshatra_pada: Option<u8>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nakshatra_lord: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub constellation: Option<crate::constellations::ConstellationPlacement>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SparseAspect {
    pub body_a: String,
    pub body_b: String,
    pub aspect_name: String,
    pub exact_angle: f64,
    pub orb_deg: f64,
    pub is_applying: bool,
    pub certain: bool,
    pub active_fraction: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SparseChartAnalysis {
    pub date_precision: String,
    pub year: i32,
    pub month: Option<u32>,
    pub day: Option<u32>,
    pub date_display: String,
    pub time_type: String,
    pub has_location: bool,
    pub location_name: String,
    pub lat: Option<f64>,
    pub lon: Option<f64>,
    pub timezone: String,
    pub has_houses: bool,
    pub hsys: String,
    pub zodiac_mode: String,
    pub ayanamsa_deg: f64,
    pub true_obliquity_deg: f64,
    pub ephemeris_source: String,
    pub is_day_chart: Option<bool>,
    pub asc: Option<f64>,
    pub mc: Option<f64>,
    pub dsc: Option<f64>,
    pub ic: Option<f64>,
    pub armc: Option<f64>,
    pub vertex: Option<f64>,
    pub cusps: Vec<f64>,
    pub jd_ut: f64,
    pub jd_min: f64,
    pub jd_max: f64,
    pub window_hours: f64,
    pub uncertainty_note: String,
    pub planets: Vec<SparsePlanetPos>,
    pub lots: Vec<AnalyzedLot>,
    pub aspects: Vec<SparseAspect>,
    pub midpoints: Vec<AnalyzedMidpoint>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reproducibility_fingerprint: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sidereal_diagnostics: Option<SiderealDiagnosticReport>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sidereal_config: Option<SiderealConfig>,
    /// `"actual_sky"` when signs are replaced by constellations.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub framework: Option<String>,
}

fn sign_title(idx: usize) -> String {
    format!("{:?}", Sign::from_index(idx))
}

fn bisect_jd(
    mut lo: f64,
    mut hi: f64,
    iters: usize,
    mut go_right: impl FnMut(f64) -> Option<bool>,
) -> f64 {
    for _ in 0..iters {
        let mid = 0.5 * (lo + hi);
        match go_right(mid) {
            Some(true) => lo = mid,
            Some(false) => hi = mid,
            None => break,
        }
    }
    0.5 * (lo + hi)
}

fn sample_cfg_grid(
    jds: &[f64],
    bodies: &[i32],
    cfg: &SiderealConfig,
    lons: &mut [f64],
    mut lat_dist: Option<(&mut [f64], &mut [f64])>,
) -> Result<(), String> {
    let stride = jds.len();
    let day_rows: Vec<Result<Vec<(i32, laminar_one::sidereal::SphericalState)>, String>> = jds
        .par_iter()
        .map(|&jd| {
            calculate_planets_sidereal(JulianDate::from_f64(jd), bodies, cfg)
                .map_err(|e| e.to_string())
        })
        .collect();
    for (k, res) in day_rows.into_iter().enumerate() {
        for (id, st) in res? {
            if let Some(bi) = bodies.iter().position(|&b| b == id) {
                let (lo, la, di) = st.position.to_degrees();
                if lo.is_finite() {
                    let off = bi * stride + k;
                    lons[off] = lo.rem_euclid(360.0);
                    if let Some((ref mut lats, ref mut dists)) = lat_dist
                        && la.is_finite()
                        && di.is_finite()
                    {
                        lats[off] = la;
                        dists[off] = di;
                    }
                }
            }
        }
    }
    Ok(())
}

fn days_in_month(year: i32, month: u32) -> u32 {
    let (ny, nm) = if month >= 12 {
        (year + 1, 1)
    } else {
        (year, month + 1)
    };
    let d1 = NaiveDate::from_ymd_opt(year, month.clamp(1, 12), 1);
    let d2 = NaiveDate::from_ymd_opt(ny, nm, 1);
    match (d1, d2) {
        (Some(a), Some(b)) => (b - a).num_days().max(28) as u32,
        _ => 30,
    }
}

pub fn parse_hms_flexible(raw: Option<&str>) -> Option<(u32, u32, u32)> {
    let s = raw?.trim();
    if s.is_empty() {
        return None;
    }
    let lower = s.to_ascii_lowercase();
    if matches!(lower.as_str(), "unknown" | "sunrise" | "noon" | "none") {
        return None;
    }
    let is_pm = lower.ends_with("pm");
    let is_am = lower.ends_with("am");
    let stripped = lower
        .trim_end_matches("am")
        .trim_end_matches("pm")
        .trim();
    let parts: Vec<&str> = stripped.split(':').collect();
    if parts.len() < 2 || parts.len() > 3 {
        return None;
    }
    let mut h: u32 = parts[0].trim().parse().ok()?;
    let m: u32 = parts[1].trim().parse().ok()?;
    let sec: u32 = if parts.len() == 3 {
        parts[2].trim().parse().ok()?
    } else {
        0
    };
    if m >= 60 || sec >= 60 || h >= 24 {
        return None;
    }
    if is_pm && h < 12 {
        h += 12;
    } else if is_am && h == 12 {
        h = 0;
    }
    Some((h, m, sec))
}

fn sun_alt_deg(jd_ut: f64, lat_deg: f64, lon_deg: f64) -> f64 {
    let mut xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let eq_flag = (SEFLG_SWIEPH | SEFLG_EQUATORIAL) as i32;
    let rc = unsafe { swe_calc_ut(jd_ut, SE_SUN as i32, eq_flag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
    if rc < 0 {
        return 0.0;
    }
    let ra_rad = xx[0].to_radians();
    let dec_rad = xx[1].to_radians();
    let gst_rad = compute_gst(jd_ut);
    let lst_rad = gst_rad + lon_deg.to_radians();
    let h_rad = lst_rad - ra_rad;
    let lat_rad = lat_deg.to_radians();
    let sin_alt = (lat_rad.sin() * dec_rad.sin() + lat_rad.cos() * dec_rad.cos() * h_rad.cos())
        .clamp(-1.0, 1.0);
    sin_alt.asin().to_degrees()
}

fn compute_sunrise_jd(
    date: NaiveDate,
    lat: f64,
    lon: f64,
    tz_name: Option<&str>,
) -> f64 {
    let midnight = date.and_hms_opt(0, 0, 0).unwrap();
    let jd_start = local_ndt_to_utc_jd(midnight, tz_name);
    let target_alt = -0.8333f64;
    let mut prev_t = jd_start;
    let mut prev_a = sun_alt_deg(prev_t, lat, lon) - target_alt;

    for h in 1..=24 {
        let cur_t = jd_start + (h as f64) / 24.0;
        let cur_a = sun_alt_deg(cur_t, lat, lon) - target_alt;
        if prev_a < 0.0 && cur_a >= 0.0 {
            return bisect_jd(prev_t, cur_t, 24, |mid| {
                Some(sun_alt_deg(mid, lat, lon) - target_alt < 0.0)
            });
        }
        prev_t = cur_t;
        prev_a = cur_a;
    }

    // Polar fallback -> 06:00 local time.
    local_ndt_to_utc_jd(date.and_hms_opt(6, 0, 0).unwrap(), tz_name)
}

/// Computes a chart even from incomplete birth/event information:
/// - Full date + time + location -> exact house chart (`uncertainty_span = 0°`).
/// - Full date + clock time without location -> houseless chart with `±12h` timezone window.
/// - Full date + unknown time -> houseless chart with `24h` window (`~12–15°` Moon arc).
/// - Year+Month or Year-only -> houseless chart centered in month/year with full span uncertainty.
pub fn compute_sparse_chart(query: &SparseChartQuery) -> SparseChartAnalysis {
    compute_sparse_chart_checked(query).unwrap_or_else(|err| SparseChartAnalysis {
        framework: None,
        date_precision: "error".to_string(),
        year: query.year,
        month: query.month,
        day: query.day,
        date_display: format!("{:04}", query.year),
        time_type: query.time_type.clone(),
        has_location: false,
        location_name: query
            .location_name
            .clone()
            .unwrap_or_else(|| "Unknown Location".to_string()),
        lat: query.lat,
        lon: query.lon,
        timezone: query.timezone.clone().unwrap_or_default(),
        has_houses: false,
        hsys: query.hsys.clone(),
        zodiac_mode: "Error".to_string(),
        ayanamsa_deg: 0.0,
        true_obliquity_deg: 23.4392911,
        ephemeris_source: "Error".to_string(),
        is_day_chart: None,
        asc: None,
        mc: None,
        dsc: None,
        ic: None,
        armc: None,
        vertex: None,
        cusps: Vec::new(),
        jd_ut: 2451545.0,
        jd_min: 2451545.0,
        jd_max: 2451545.0,
        window_hours: 0.0,
        uncertainty_note: format!("Sidereal error: {err}"),
        planets: Vec::new(),
        lots: Vec::new(),
        aspects: Vec::new(),
        midpoints: Vec::new(),
        reproducibility_fingerprint: None,
        sidereal_diagnostics: None,
        sidereal_config: query.sidereal_config.clone(),
    })
}

pub fn compute_sparse_chart_checked(query: &SparseChartQuery) -> Result<SparseChartAnalysis, String> {
    let time_type_up = query.time_type.trim().to_ascii_uppercase();
    let time_type_norm = match time_type_up.as_str() {
        "EXACT" | "SUNRISE" | "NOON" | "UNKNOWN" => time_type_up.as_str(),
        _ => "EXACT",
    };

    // Resolve coordinates/timezone if location_name is provided without explicit lat/lon.
    let mut lat = query.lat.filter(|v| v.is_finite());
    let mut lon = query.lon.filter(|v| v.is_finite());
    let mut timezone = query
        .timezone
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let mut loc_name = query
        .location_name
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && *s != "Unknown Location")
        .unwrap_or("")
        .to_string();

    if (lat.is_none() || lon.is_none() || timezone.is_none()) && !loc_name.is_empty() {
        if let Some(city) = search_cities(&loc_name, 1).into_iter().next() {
            lat.get_or_insert(city.lat);
            lon.get_or_insert(city.lon);
            if timezone.is_none() && !city.timezone.is_empty() {
                timezone = Some(city.timezone);
            }
            if loc_name.is_empty() {
                loc_name = format!("{}, {}", city.name, city.country);
            }
        }
    }

    let has_location = lat.is_some() && lon.is_some();

    let (date_precision, date_display, jd_ut, jd_min, jd_max, has_houses, uncertainty_note) =
        match (query.month, query.day) {
            (Some(m), Some(d)) => {
                let m = m.clamp(1, 12);
                let max_d = days_in_month(query.year, m);
                let d = d.clamp(1, max_d);
                let date = NaiveDate::from_ymd_opt(query.year, m, d)
                    .unwrap_or_else(|| NaiveDate::from_ymd_opt(2000, 1, 1).unwrap());
                let date_disp = format!("{:04}-{:02}-{:02}", date.year(), date.month(), date.day());
                let hms = parse_hms_flexible(query.time_str.as_deref());

                match time_type_norm {
                    "UNKNOWN" => {
                        let start = date.and_hms_opt(0, 0, 0).unwrap();
                        let end = date.and_hms_opt(23, 59, 59).unwrap();
                        let tz_ref = timezone.as_deref();
                        let j0 = local_ndt_to_utc_jd(start, tz_ref);
                        let j1 = local_ndt_to_utc_jd(end, tz_ref);
                        let jmid = 0.5 * (j0 + j1);
                        let note = if has_location {
                            format!("Unknown time on {date_disp} ({loc_name}): 24h solar-day uncertainty, houseless chart.")
                        } else {
                            format!("Unknown time & location on {date_disp}: 24h UTC uncertainty, houseless chart.")
                        };
                        ("exact_date", date_disp, jmid, j0, j1, false, note)
                    }
                    "SUNRISE" => {
                        if let (Some(la), Some(lo)) = (lat, lon) {
                            let j = compute_sunrise_jd(date, la, lo, timezone.as_deref());
                            let note = format!(
                                "Sunrise chart on {date_disp} at {loc_name} (horizon Houses calculated at dawn)."
                            );
                            ("exact_date", date_disp, j, j, j, true, note)
                        } else {
                            let mid = date.and_hms_opt(6, 0, 0).unwrap();
                            let jmid = utc_ndt_to_jd(mid);
                            let note = format!(
                                "Sunrise time on {date_disp} without location: ±12h longitudinal uncertainty, houseless chart."
                            );
                            ("exact_date", date_disp, jmid, jmid - 0.5, jmid + 0.5, false, note)
                        }
                    }
                    "NOON" => {
                        let ndt = date.and_hms_opt(12, 0, 0).unwrap();
                        if has_location {
                            let j = local_ndt_to_utc_jd(ndt, timezone.as_deref());
                            let note = format!("Noon chart on {date_disp} at {loc_name}.");
                            ("exact_date", date_disp, j, j, j, true, note)
                        } else {
                            let jmid = utc_ndt_to_jd(ndt);
                            let note = format!(
                                "Noon on {date_disp} without location: ±12h timezone uncertainty, houseless chart."
                            );
                            ("exact_date", date_disp, jmid, jmid - 0.5, jmid + 0.5, false, note)
                        }
                    }
                    _ => {
                        // EXACT time
                        if let Some((hh, mm, ss)) = hms {
                            let ndt = date.and_hms_opt(hh, mm, ss).unwrap();
                            if has_location && timezone.is_some() {
                                let j = local_ndt_to_utc_jd(ndt, timezone.as_deref());
                                (
                                    "exact_date",
                                    date_disp,
                                    j,
                                    j,
                                    j,
                                    true,
                                    String::new(),
                                )
                            } else if has_location {
                                let j = utc_ndt_to_jd(ndt);
                                (
                                    "exact_date",
                                    date_disp,
                                    j,
                                    j,
                                    j,
                                    true,
                                    format!("Timezone inferred from UT at {loc_name}."),
                                )
                            } else {
                                let jmid = utc_ndt_to_jd(ndt);
                                let note = format!(
                                    "Clock time {hh:02}:{mm:02} on {date_disp} without location: ±12h civil timezone uncertainty, houseless chart."
                                );
                                ("exact_date", date_disp, jmid, jmid - 0.5, jmid + 0.5, false, note)
                            }
                        } else {
                            // Exact selected, but no parseable HH:MM -> treat safely as 24h unknown time.
                            let j0 = local_ndt_to_utc_jd(date.and_hms_opt(0, 0, 0).unwrap(), timezone.as_deref());
                            let j1 = local_ndt_to_utc_jd(date.and_hms_opt(23, 59, 59).unwrap(), timezone.as_deref());
                            let jmid = 0.5 * (j0 + j1);
                            let note = format!("No clock time entered for {date_disp}: 24h uncertainty, houseless chart.");
                            ("exact_date", date_disp, jmid, j0, j1, false, note)
                        }
                    }
                }
            }
            (Some(m), None) => {
                let m = m.clamp(1, 12);
                let max_d = days_in_month(query.year, m);
                let start = NaiveDate::from_ymd_opt(query.year, m, 1)
                    .unwrap_or_else(|| NaiveDate::from_ymd_opt(2000, 1, 1).unwrap())
                    .and_hms_opt(0, 0, 0)
                    .unwrap();
                let end = NaiveDate::from_ymd_opt(query.year, m, max_d)
                    .unwrap_or_else(|| NaiveDate::from_ymd_opt(2000, 1, 28).unwrap())
                    .and_hms_opt(23, 59, 59)
                    .unwrap();
                let j0 = utc_ndt_to_jd(start);
                let j1 = utc_ndt_to_jd(end);
                let disp = format!("{:04}-{:02}", query.year, m);
                let note = format!(
                    "Month-only precision ({disp}): houseless chart with full-month planetary movement arcs."
                );
                ("year_month", disp, 0.5 * (j0 + j1), j0, j1, false, note)
            }
            _ => {
                let start = NaiveDate::from_ymd_opt(query.year, 1, 1)
                    .unwrap_or_else(|| NaiveDate::from_ymd_opt(2000, 1, 1).unwrap())
                    .and_hms_opt(0, 0, 0)
                    .unwrap();
                let end = NaiveDate::from_ymd_opt(query.year, 12, 31)
                    .unwrap_or_else(|| NaiveDate::from_ymd_opt(2000, 12, 31).unwrap())
                    .and_hms_opt(23, 59, 59)
                    .unwrap();
                let j0 = utc_ndt_to_jd(start);
                let j1 = utc_ndt_to_jd(end);
                let disp = format!("{:04}", query.year);
                let note = format!(
                    "Year-only precision ({disp}): houseless chart centered on mid-year with full-year range."
                );
                ("year_only", disp, 0.5 * (j0 + j1), j0, j1, false, note)
            }
        };

    let window_hours = ((jd_max - jd_min) * 24.0).max(0.0);
    let bodies: &[i32] = if query.body_ids.is_empty() {
        DEFAULT_BODY_IDS
    } else {
        &query.body_ids
    };

    let base_iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    let _swe_guard = ScopedStateGuard::reset_on_drop();
    let prep_opt = match query.sidereal_config.as_ref() {
        Some(cfg) => Some(
            PreparedSiderealTransform::prepare(JulianDate::from_f64(jd_ut), cfg)
                .map_err(|e| e.to_string())?,
        ),
        None => None,
    };

    let mut iflag = base_iflag;
    if query.sidereal_config.is_none() {
        if let Some(ayan_id) = query.sidereal_ayanamsa {
            unsafe {
                swe_set_sid_mode(ayan_id, 0.0, 0.0);
            }
            iflag |= SEFLG_SIDEREAL as i32;
        }
    }

    let mut serr = [0 as c_char; 256];
    let true_obliquity_deg = true_obliquity_deg(jd_ut);

    let (zodiac_mode, ayanamsa_deg, reproducibility_fingerprint, sidereal_diagnostics, sidereal_config_out) =
        sidereal_summary_fields(
            jd_ut,
            base_iflag,
            query.sidereal_ayanamsa,
            query.sidereal_config.as_ref(),
            prep_opt.as_ref(),
        );
    let is_sidereal = query.sidereal_config.is_some() || query.sidereal_ayanamsa.is_some();
    let actual_sky = query.zodiac_mode.as_deref() == Some("actual_sky");
    let zodiac_mode = if actual_sky { "Actual sky".to_string() } else { zodiac_mode };

    // Sample window for uncertainty arcs.
    let span_days = (jd_max - jd_min).max(0.0);
    let sample_count = if span_days < 1e-6 {
        1usize
    } else if span_days <= 2.0 {
        13usize
    } else if span_days <= 40.0 {
        33usize
    } else {
        73usize
    };

    let sample_jds: Vec<f64> = if sample_count == 1 {
        vec![jd_ut]
    } else {
        (0..sample_count)
            .map(|i| jd_min + span_days * (i as f64) / ((sample_count - 1) as f64))
            .collect()
    };

    let mut s_lons = vec![f64::NAN; sample_count * bodies.len()];
    let mut s_lats = vec![f64::NAN; sample_count * bodies.len()];
    let mut s_dists = vec![f64::NAN; sample_count * bodies.len()];
    if let Some(ref cfg) = query.sidereal_config {
        if sample_count > 1 {
            sample_cfg_grid(&sample_jds, bodies, cfg, &mut s_lons, Some((&mut s_lats, &mut s_dists)))?;
        }
    } else {
        parallel_get_chart_planets_batch(&sample_jds, bodies, &mut s_lons, &mut s_lats, &mut s_dists);
        if query.sidereal_ayanamsa.is_some() && sample_count > 1 {
            for (k, &sjd) in sample_jds.iter().enumerate() {
                let mut aya_k = ayanamsa_deg;
                let rc_a = unsafe { swe_get_ayanamsa_ex_ut(sjd, iflag, &mut aya_k, serr.as_mut_ptr()) };
                let aya_use = if rc_a >= 0 { aya_k } else { ayanamsa_deg };
                for b_idx in 0..bodies.len() {
                    let off = b_idx * sample_count + k;
                    s_lons[off] = (s_lons[off] - aya_use).rem_euclid(360.0);
                }
            }
        }
    }

    // Houses if available
    let hsys_char = query.hsys.trim().chars().next().unwrap_or('W');
    // Whole-sign houses need 30° signs, as in the full analysis.
    let hsys_char = if actual_sky && matches!(hsys_char, 'W' | 'N') { 'O' } else { hsys_char };
    let mut cusps_arr = [0.0f64; 13];
    let mut asc_val: Option<f64> = None;
    let mut mc_val: Option<f64> = None;
    let mut dsc_val: Option<f64> = None;
    let mut ic_val: Option<f64> = None;
    let mut armc_val: Option<f64> = None;
    let mut vertex_val: Option<f64> = None;
    let mut final_has_houses = false;

    if has_houses {
        if let (Some(la), Some(lo)) = (lat, lon) {
            let mut ascmc = [0.0f64; 10];
            let mut cs = [0.0f64; 13];
            let mut a_s = [0.0f64; 10];
            let house_iflag = if query.sidereal_config.is_some() {
                base_iflag
            } else {
                iflag
            };
            let rc_h = unsafe {
                swe_houses_ex2(
                    jd_ut,
                    house_iflag,
                    la,
                    lo,
                    hsys_char as i32,
                    cusps_arr.as_mut_ptr(),
                    ascmc.as_mut_ptr(),
                    cs.as_mut_ptr(),
                    a_s.as_mut_ptr(),
                    serr.as_mut_ptr(),
                )
            };
            if rc_h >= 0 {
                if let Some(ref prep) = prep_opt {
                    transform_cusps_and_angles_with_prep(prep, hsys_char, &mut cusps_arr, &mut ascmc)?;
                }
                let asc = ascmc[0].rem_euclid(360.0);
                let mc = ascmc[1].rem_euclid(360.0);
                asc_val = Some(asc);
                mc_val = Some(mc);
                dsc_val = Some((asc + 180.0).rem_euclid(360.0));
                ic_val = Some((mc + 180.0).rem_euclid(360.0));
                armc_val = Some(ascmc[2].rem_euclid(360.0));
                vertex_val = Some(ascmc[3].rem_euclid(360.0));
                final_has_houses = true;
            }
        }
    }

    let mut ephemeris_source: Option<String> = None;
    let mut center_raw: Vec<(i32, f64, f64, f64, f64)> = Vec::with_capacity(bodies.len());
    if let Some(ref cfg) = query.sidereal_config {
        let states = calculate_planets_sidereal(JulianDate::from_f64(jd_ut), bodies, cfg)
            .map_err(|e| e.to_string())?;
        for (id, st) in states {
            let (lo, la, di) = st.position.to_degrees();
            center_raw.push((id, lo.rem_euclid(360.0), la, di, st.lon_speed.to_degrees()));
        }
    } else {
        for &id in bodies {
            let mut xx = [0.0f64; 6];
            let rc_ecl = unsafe { swe_calc_ut(jd_ut, id, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            if rc_ecl < 0 {
                continue;
            }
            if ephemeris_source.is_none() {
                ephemeris_source = Some(ephemeris_source_from_rc(rc_ecl));
            }
            center_raw.push((id, xx[0].rem_euclid(360.0), xx[1], xx[2], xx[3]));
        }
    }

    let mut planets = Vec::with_capacity(center_raw.len());
    for (b_idx, (id, p_lon, p_lat, p_dist, speed_lon)) in center_raw.into_iter().enumerate() {
        let (ra, dec, _speed_dec, eq_eph) = compute_planet_equatorial(jd_ut, id, iflag);
        if ephemeris_source.is_none() {
            ephemeris_source = eq_eph;
        }
        let zp = ZodiacPosition::from_lon(p_lon);
        let house = if final_has_houses {
            house_for_longitude(p_lon, hsys_char, asc_val.unwrap_or(0.0), &cusps_arr)
        } else {
            0
        };

        // Uncertainty analysis across samples
        let (uncertainty_span_deg, arc_start_lon, arc_end_lon, possible_signs, stations_in_window) =
            if sample_count == 1 {
                (0.0, p_lon, p_lon, vec![format!("{:?}", zp.sign)], false)
            } else {
                let orig_idx = bodies.iter().position(|&b| b == id).unwrap_or(b_idx);
                let base_offset = orig_idx * sample_count;
                let finite_samples: Vec<f64> = (0..sample_count)
                    .filter_map(|k| {
                        let v = s_lons[base_offset + k];
                        v.is_finite().then(|| v.rem_euclid(360.0))
                    })
                    .collect();
                if finite_samples.len() < 2 {
                    (0.0, p_lon, p_lon, vec![format!("{:?}", zp.sign)], false)
                } else {
                    let mut unwrapped = Vec::with_capacity(finite_samples.len());
                    let mut cur = finite_samples[0];
                    unwrapped.push(cur);
                    let mut prev_raw = cur;
                    let mut signs_seen = Vec::new();
                    let mut prev_sign = format!("{:?}", ZodiacPosition::from_lon(cur).sign);
                    signs_seen.push(prev_sign.clone());

                    let mut pos_step = 0i32;
                    let mut neg_step = 0i32;

                    for &raw in &finite_samples[1..] {
                        let mut d = (raw - prev_raw).rem_euclid(360.0);
                        if d > 180.0 {
                            d -= 360.0;
                        }
                        if d > 1e-4 {
                            pos_step += 1;
                        } else if d < -1e-4 {
                            neg_step += 1;
                        }
                        cur += d;
                        prev_raw = raw;
                        unwrapped.push(cur);

                        let s_name = format!("{:?}", ZodiacPosition::from_lon(raw).sign);
                        if s_name != prev_sign && !signs_seen.contains(&s_name) {
                            signs_seen.push(s_name.clone());
                        }
                        prev_sign = s_name;
                    }

                    let min_u = unwrapped.iter().copied().fold(f64::INFINITY, f64::min);
                    let max_u = unwrapped.iter().copied().fold(f64::NEG_INFINITY, f64::max);
                    let raw_span = (max_u - min_u).max(0.0);
                    if raw_span >= 359.5 {
                        let all_signs: Vec<String> = (0..12).map(sign_title).collect();
                        (360.0, 0.0, 360.0, all_signs, pos_step > 0 && neg_step > 0)
                    } else {
                        (
                            raw_span,
                            min_u.rem_euclid(360.0),
                            max_u.rem_euclid(360.0),
                            signs_seen,
                            pos_step > 0 && neg_step > 0,
                        )
                    }
                }
            };

        let crosses_sign_boundary = possible_signs.len() > 1;
        let (nakshatra, nakshatra_index, nakshatra_pada, nakshatra_lord) =
            nakshatra_fields(is_sidereal, p_lon);

        planets.push(SparsePlanetPos {
            id,
            name: body_name(id),
            lon: p_lon,
            lat: p_lat,
            dist: p_dist,
            speed_lon,
            ra,
            dec,
            is_retrograde: speed_lon < 0.0,
            is_out_of_bounds: dec.abs() > true_obliquity_deg,
            sign_index: zp.sign as u8,
            sign_name: format!("{:?}", zp.sign),
            deg: zp.degrees,
            min: zp.minutes,
            sec: zp.seconds,
            house,
            dignity: traditional_dignity(id, zp.sign).filter(|_| !actual_sky),
            uncertainty_span_deg,
            arc_start_lon,
            arc_end_lon,
            crosses_sign_boundary,
            possible_signs,
            stations_in_window,
            nakshatra,
            nakshatra_index,
            nakshatra_pada,
            nakshatra_lord,
            constellation: actual_sky.then(|| {
                crate::constellations::place_true_of_date(ra, dec, crate::constellations::jd_tt(jd_ut))
            }),
        });
    }

    // Lots only when houses & Angles are known.
    let (is_day_chart, lots) = if final_has_houses {
        let asc = asc_val.unwrap_or(0.0);
        let sun_lon = planets
            .iter()
            .find(|p| p.id == SE_SUN as i32)
            .map(|p| p.lon)
            .unwrap_or(0.0);
        let is_day = (sun_lon - asc).rem_euclid(360.0) >= 180.0;
        let classical_ids = [
            (SE_SUN as i32, "Sun"),
            (SE_MOON as i32, "Moon"),
            (SE_MERCURY as i32, "Mercury"),
            (SE_VENUS as i32, "Venus"),
            (SE_MARS as i32, "Mars"),
            (SE_JUPITER as i32, "Jupiter"),
            (SE_SATURN as i32, "Saturn"),
        ];
        let mut c_planets = Vec::new();
        for (cid, cname) in classical_ids {
            if let Some(p) = planets.iter().find(|p| p.id == cid) {
                c_planets.push(PlanetPosition {
                    name: cname,
                    ipl: cid,
                    lon: p.lon,
                    lat: p.lat,
                    distance: p.dist,
                    ra: p.ra,
                    dec: p.dec,
                });
            }
        }
        let (_, lots_out) = build_hermetic_lots(
            jd_ut,
            c_planets,
            cusps_arr,
            None,
            hsys_char,
            asc,
            is_day,
            true,
        );
        (Some(is_day), lots_out)
    } else {
        (None, Vec::new())
    };

    // Aspects with certainty fraction across samples.
    let body_idx_by_id: Vec<(i32, usize)> = planets
        .iter()
        .filter_map(|p| bodies.iter().position(|&b| b == p.id).map(|idx| (p.id, idx)))
        .collect();

    let mut aspects = Vec::new();
    for i in 0..planets.len() {
        for j in (i + 1)..planets.len() {
            let a = &planets[i];
            let b = &planets[j];
            let d = signed_lon_diff(a.lon, b.lon);
            // The actual sky measures the real angle, latitude included.
            let sky_sep = |p: (f64, f64), q: (f64, f64)| crate::constellations::sky_separation_deg(p, q);
            let abs_d = if actual_sky { sky_sep((a.lon, a.lat), (b.lon, b.lat)) } else { d.abs() };
            for &(aspect_name, exact_angle, max_orb) in ASPECT_STD {
                let orb_deg = (abs_d - exact_angle).abs();
                let mut hit_samples = 0usize;
                if sample_count == 1 {
                    if orb_deg <= max_orb {
                        hit_samples = 1;
                    }
                } else if let (Some((_, bi)), Some((_, bj))) = (
                    body_idx_by_id.get(i).copied(),
                    body_idx_by_id.get(j).copied(),
                ) {
                    for s in 0..sample_count {
                        let (x, y) = (bi * sample_count + s, bj * sample_count + s);
                        let ds = if actual_sky {
                            sky_sep((s_lons[x], s_lats[x]), (s_lons[y], s_lats[y]))
                        } else {
                            signed_lon_diff(s_lons[x], s_lons[y]).abs()
                        };
                        if (ds - exact_angle).abs() <= max_orb {
                            hit_samples += 1;
                        }
                    }
                }
                if orb_deg <= max_orb || hit_samples > 0 {
                    let frac = (hit_samples as f64) / (sample_count as f64);
                    let v_rel = a.speed_lon - b.speed_lon;
                    let is_applying = orb_deg < 1e-4 || ((abs_d - exact_angle) * d * v_rel) < 0.0;
                    aspects.push(SparseAspect {
                        body_a: a.name.clone(),
                        body_b: b.name.clone(),
                        aspect_name: aspect_name.to_string(),
                        exact_angle,
                        orb_deg,
                        is_applying,
                        certain: hit_samples == sample_count,
                        active_fraction: frac,
                    });
                    if orb_deg <= max_orb {
                        break;
                    }
                }
            }
        }
    }
    aspects.sort_by(|x, y| {
        y.certain
            .cmp(&x.certain)
            .then_with(|| {
                x.orb_deg
                    .partial_cmp(&y.orb_deg)
                    .unwrap_or(std::cmp::Ordering::Equal)
            })
    });

    // Midpoints
    let midpoints = compute_analyzed_midpoints(
        planets.iter().take(11).map(|p| (p.name.as_str(), p.lon)),
    );

    Ok(SparseChartAnalysis {
        date_precision: date_precision.to_string(),
        year: query.year,
        month: query.month,
        day: query.day,
        date_display,
        time_type: time_type_norm.to_string(),
        has_location,
        location_name: if loc_name.is_empty() {
            "Unknown Location".to_string()
        } else {
            loc_name
        },
        lat,
        lon,
        timezone: timezone.unwrap_or_default(),
        has_houses: final_has_houses,
        hsys: query.hsys.clone(),
        zodiac_mode,
        ayanamsa_deg,
        true_obliquity_deg,
        ephemeris_source: ephemeris_source.unwrap_or_else(|| "Laminar One (Clean-Room DE441)".to_string()),
        is_day_chart,
        asc: asc_val,
        mc: mc_val,
        dsc: dsc_val,
        ic: ic_val,
        armc: armc_val,
        vertex: vertex_val,
        cusps: if final_has_houses {
            cusps_arr.to_vec()
        } else {
            Vec::new()
        },
        jd_ut,
        jd_min,
        jd_max,
        window_hours,
        uncertainty_note,
        planets,
        lots,
        aspects,
        midpoints,
        reproducibility_fingerprint,
        sidereal_diagnostics,
        sidereal_config: sidereal_config_out,
        framework: actual_sky.then(|| "actual_sky".to_string()),
    })
}

// ─────────────────────────────────────────────────────────────────────────────
// Year Ephemeris Month-by-Month Breakdown
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SignResidency {
    pub sign_index: u8,
    pub sign_name: String,
    pub share_pct: f64,
    pub entry_utc: String,
    pub exit_utc: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RetrogradeWindow {
    pub start_utc: String,
    pub end_utc: String,
    pub start_sign: String,
    pub end_sign: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AnnualBodyStats {
    pub id: i32,
    pub name: String,
    pub min_lon: f64,
    pub max_lon: f64,
    pub sign_residencies: Vec<SignResidency>,
    pub retrograde_windows: Vec<RetrogradeWindow>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct YearEphemerisEvent {
    pub month: u32,
    pub utc_date: String,
    pub jd_ut: f64,
    pub category: String, // "ingress" | "station" | "lunation" | "aspect"
    pub title: String,
    pub detail: String,
    pub body: String,
    pub sign_name: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MonthEphemeris {
    pub month: u32,
    pub month_name: String,
    pub fast_body_signs: Vec<String>,
    pub events: Vec<YearEphemerisEvent>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct YearEphemerisBreakdown {
    pub year: i32,
    pub zodiac_mode: String,
    pub location_name: Option<String>,
    pub lat: Option<f64>,
    pub lon: Option<f64>,
    pub location_notes: Option<String>,
    pub annual_bodies: Vec<AnnualBodyStats>,
    pub months: Vec<MonthEphemeris>,
}

fn month_name_full(m: u32) -> &'static str {
    match m {
        1 => "January",
        2 => "February",
        3 => "March",
        4 => "April",
        5 => "May",
        6 => "June",
        7 => "July",
        8 => "August",
        9 => "September",
        10 => "October",
        11 => "November",
        12 => "December",
        _ => "Unknown",
    }
}

fn format_utc_short(jd: f64) -> String {
    jd_to_utc(jd).format("%Y-%m-%d %H:%M UTC").to_string()
}

fn format_lon_short(lon: f64) -> String {
    let zp = ZodiacPosition::from_lon(lon.rem_euclid(360.0));
    format!("{:02}°{:02}' {:?}", zp.degrees, zp.minutes, zp.sign)
}

fn eval_body_lon_speed_cfg(
    jd_ut: f64,
    body_id: i32,
    iflag: i32,
    sidereal_config: Option<&SiderealConfig>,
) -> Option<(f64, f64)> {
    if let Some(cfg) = sidereal_config {
        let rows = calculate_planets_sidereal(JulianDate::from_f64(jd_ut), &[body_id], cfg).ok()?;
        let (_, st) = rows.first()?;
        return Some((st.position.to_degrees().0.rem_euclid(360.0), st.lon_speed.to_degrees()));
    }
    let mut xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let rc = unsafe { swe_calc_ut(jd_ut, body_id, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
    if rc >= 0 {
        Some((xx[0].rem_euclid(360.0), xx[3]))
    } else {
        None
    }
}

fn bisect_ingress(
    lo_jd: f64,
    hi_jd: f64,
    body_id: i32,
    boundary_deg: f64,
    forward: bool,
    iflag: i32,
    sidereal_config: Option<&SiderealConfig>,
) -> f64 {
    bisect_jd(lo_jd, hi_jd, 22, |mid| {
        let (lon, _) = eval_body_lon_speed_cfg(mid, body_id, iflag, sidereal_config)?;
        let d = signed_lon_diff(lon, boundary_deg);
        let past = if forward { d >= 0.0 } else { d <= 0.0 };
        Some(!past)
    })
}

fn bisect_station(
    lo_jd: f64,
    hi_jd: f64,
    body_id: i32,
    iflag: i32,
    sidereal_config: Option<&SiderealConfig>,
) -> (f64, bool) {
    let sp0 = eval_body_lon_speed_cfg(lo_jd, body_id, iflag, sidereal_config)
        .map(|x| x.1)
        .unwrap_or(0.0);
    let turning_rx = sp0 > 0.0;
    let jd = bisect_jd(lo_jd, hi_jd, 22, |mid| {
        let sp = eval_body_lon_speed_cfg(mid, body_id, iflag, sidereal_config)
            .map(|x| x.1)
            .unwrap_or(0.0);
        Some(if turning_rx { sp > 0.0 } else { sp < 0.0 })
    });
    (jd, turning_rx)
}

pub fn compute_year_ephemeris(
    year: i32,
    lat: Option<f64>,
    lon: Option<f64>,
    sidereal_ayanamsa: Option<i32>,
    body_ids: &[i32],
) -> YearEphemerisBreakdown {
    compute_year_ephemeris_with_sidereal(year, lat, lon, sidereal_ayanamsa, None, body_ids)
        .expect("default year ephemeris should compute")
}

pub fn compute_year_ephemeris_with_sidereal(
    year: i32,
    lat: Option<f64>,
    lon: Option<f64>,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
    body_ids: &[i32],
) -> Result<YearEphemerisBreakdown, String> {
    let default_year_bodies = [
        SE_SUN as i32,
        SE_MOON as i32,
        SE_MERCURY as i32,
        SE_VENUS as i32,
        SE_MARS as i32,
        SE_JUPITER as i32,
        SE_SATURN as i32,
        SE_URANUS as i32,
        SE_NEPTUNE as i32,
        SE_PLUTO as i32,
        SE_TRUE_NODE as i32,
        SE_CHIRON as i32,
    ];
    let bodies: &[i32] = if body_ids.is_empty() {
        &default_year_bodies
    } else {
        body_ids
    };

    let _swe_guard = ScopedStateGuard::reset_on_drop();
    let mut iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    let zodiac_calc = if let Some(cfg) = sidereal_config {
        ZodiacCalculation::Sidereal {
            ayanamsa: ayanamsa_from_swe_code(cfg.ayanamsha.preset_id()),
        }
    } else if let Some(code) = sidereal_ayanamsa {
        unsafe {
            swe_set_sid_mode(code, 0.0, 0.0);
        }
        iflag |= SEFLG_SIDEREAL as i32;
        ZodiacCalculation::Sidereal {
            ayanamsa: ayanamsa_from_swe_code(code),
        }
    } else {
        ZodiacCalculation::Tropical
    };

    let start_date = NaiveDate::from_ymd_opt(year, 1, 1)
        .unwrap_or_else(|| NaiveDate::from_ymd_opt(2000, 1, 1).unwrap());
    let next_year_date = NaiveDate::from_ymd_opt(year + 1, 1, 1)
        .unwrap_or_else(|| NaiveDate::from_ymd_opt(2001, 1, 1).unwrap());
    let num_days = (next_year_date - start_date).num_days().max(365) as usize;
    let jd_start = utc_ndt_to_jd(start_date.and_hms_opt(0, 0, 0).unwrap());
    let jd_end = utc_ndt_to_jd(next_year_date.and_hms_opt(0, 0, 0).unwrap());

    if let Some(cfg) = sidereal_config {
        PreparedSiderealTransform::prepare(JulianDate::from_f64(jd_start), cfg)
            .map_err(|e| e.to_string())?;
        PreparedSiderealTransform::prepare(JulianDate::from_f64(jd_end), cfg)
            .map_err(|e| e.to_string())?;
    }

    let daily_jds: Vec<f64> = (0..=num_days).map(|d| jd_start + d as f64).collect();
    let stride = daily_jds.len();
    let mut lons = vec![f64::NAN; stride * bodies.len()];
    let mut lats = vec![f64::NAN; stride * bodies.len()];
    let mut dists = vec![f64::NAN; stride * bodies.len()];

    if let Some(cfg) = sidereal_config {
        sample_cfg_grid(&daily_jds, bodies, cfg, &mut lons, None)?;
    } else if sidereal_ayanamsa.is_none() {
        parallel_get_chart_planets_batch(&daily_jds, bodies, &mut lons, &mut lats, &mut dists);
    } else {
        for (bi, &id) in bodies.iter().enumerate() {
            for (d, &jd) in daily_jds.iter().enumerate() {
                if let Some((l, _)) = eval_body_lon_speed_cfg(jd, id, iflag, None) {
                    lons[bi * stride + d] = l;
                }
            }
        }
    }

    let mut all_events: Vec<YearEphemerisEvent> = Vec::new();
    let mut annual_bodies: Vec<AnnualBodyStats> = Vec::with_capacity(bodies.len());

    // Fast-body month map: month (1..=12) -> body_name -> ordered distinct signs
    let fast_ids = [
        SE_SUN as i32,
        SE_MERCURY as i32,
        SE_VENUS as i32,
        SE_MARS as i32,
    ];
    let mut month_fast_signs: Vec<Vec<(String, Vec<String>)>> = vec![Vec::new(); 13];

    for (bi, &id) in bodies.iter().enumerate() {
        let name = body_name(id);
        let row = &lons[bi * stride..(bi + 1) * stride];
        let finite_days = row[..num_days].iter().filter(|l| l.is_finite()).count();
        if finite_days == 0 {
            continue;
        }

        // Sign residencies & ingresses
        let mut sign_counts = [0usize; 12];
        let mut sign_entry: [Option<f64>; 12] = [None; 12];
        let mut sign_exit: [Option<f64>; 12] = [None; 12];
        let mut min_lon = f64::INFINITY;
        let mut max_lon = f64::NEG_INFINITY;

        for (d, &l) in row[..num_days].iter().enumerate() {
            if !l.is_finite() {
                continue;
            }
            let nl = l.rem_euclid(360.0);
            min_lon = min_lon.min(nl);
            max_lon = max_lon.max(nl);
            let s_idx = ((nl / 30.0).floor() as usize).min(11);
            sign_counts[s_idx] += 1;
            sign_entry[s_idx].get_or_insert(daily_jds[d]);
            sign_exit[s_idx] = Some(daily_jds[d + 1]);
        }

        // Fast body monthly summaries
        if fast_ids.contains(&id) {
            let mut per_month: [Vec<String>; 13] = Default::default();
            for d in 0..num_days {
                if !row[d].is_finite() {
                    continue;
                }
                let m = jd_to_utc(daily_jds[d]).month().clamp(1, 12) as usize;
                let s_idx = ((row[d].rem_euclid(360.0) / 30.0).floor() as usize).min(11);
                let s_short = &sign_title(s_idx)[..3];
                if per_month[m].last().map(String::as_str) != Some(s_short) {
                    per_month[m].push(s_short.to_string());
                }
            }
            for m in 1..=12 {
                if !per_month[m].is_empty() {
                    month_fast_signs[m].push((name.clone(), per_month[m].clone()));
                }
            }
        }

        // Ingress events (skip hyper-frequent Moon ingresses, track Sun & planets + True Node)
        if id != SE_MOON as i32 {
            for d in 0..num_days {
                if !row[d].is_finite() || !row[d + 1].is_finite() {
                    continue;
                }
                let l0 = row[d].rem_euclid(360.0);
                let l1 = row[d + 1].rem_euclid(360.0);
                let s0 = ((l0 / 30.0).floor() as usize).min(11);
                let s1 = ((l1 / 30.0).floor() as usize).min(11);
                if s0 != s1 {
                    let fwd = signed_lon_diff(l1, l0) >= 0.0;
                    let boundary_idx = if fwd { s1 } else { s0 };
                    let boundary_deg = (boundary_idx as f64) * 30.0;
                    let jd_ing = bisect_ingress(
                        daily_jds[d],
                        daily_jds[d + 1],
                        id,
                        boundary_deg,
                        fwd,
                        iflag,
                        sidereal_config,
                    );
                    if jd_ing >= jd_start && jd_ing < jd_end {
                        let sign_entered = sign_title(s1);
                        let dt = jd_to_utc(jd_ing);
                        let m = dt.month();
                        sign_entry[s1] = Some(sign_entry[s1].map_or(jd_ing, |prev| prev.min(jd_ing)));
                        sign_exit[s0] = Some(jd_ing);
                        all_events.push(YearEphemerisEvent {
                            month: m,
                            utc_date: format_utc_short(jd_ing),
                            jd_ut: jd_ing,
                            category: "ingress".to_string(),
                            title: format!(
                                "{name} {} {sign_entered}",
                                if fwd { "enters" } else { "retrogrades into" }
                            ),
                            detail: format!("Exact boundary {:.0}°", boundary_deg),
                            body: name.clone(),
                            sign_name: sign_entered,
                        });
                    }
                }
            }
        }

        // Retrograde stations & windows (Mercury..Pluto + Chiron)
        let mut rx_windows = Vec::new();
        let can_station =
            id != SE_SUN as i32 && id != SE_MOON as i32 && id != SE_TRUE_NODE as i32;

        if can_station {
            let mut active_rx_start: Option<(f64, String)> = None;
            if let Some((_, sp0)) = eval_body_lon_speed_cfg(jd_start, id, iflag, sidereal_config) {
                if sp0 < 0.0 && row[0].is_finite() {
                    let s0 = sign_title(((row[0].rem_euclid(360.0) / 30.0).floor() as usize).min(11));
                    active_rx_start = Some((jd_start, s0));
                }
            }

            let mut prev_dir_opt: Option<bool> =
                eval_body_lon_speed_cfg(jd_start, id, iflag, sidereal_config)
                    .map(|x| x.1 >= 0.0);
            for d in 1..=num_days {
                if !row[d].is_finite() {
                    continue;
                }
                if !row[d - 1].is_finite() {
                    prev_dir_opt = eval_body_lon_speed_cfg(daily_jds[d], id, iflag, sidereal_config)
                        .map(|x| x.1 >= 0.0);
                    continue;
                }
                let prev_dir = prev_dir_opt.unwrap_or(true);
                let jd_d = daily_jds[d];
                let d_prev = signed_lon_diff(row[d], row[d - 1]);
                let cur_dir = if d < num_days && row[d + 1].is_finite() {
                    let d_next = signed_lon_diff(row[d + 1], row[d]);
                    if (d_prev >= 0.0) != (d_next >= 0.0) {
                        eval_body_lon_speed_cfg(jd_d, id, iflag, sidereal_config)
                            .map(|x| x.1 >= 0.0)
                            .unwrap_or(d_next >= 0.0)
                    } else {
                        d_prev >= 0.0
                    }
                } else {
                    eval_body_lon_speed_cfg(jd_d, id, iflag, sidereal_config)
                        .map(|x| x.1 >= 0.0)
                        .unwrap_or(prev_dir)
                };

                if cur_dir != prev_dir {
                    let (jd_stat, turning_rx) =
                        bisect_station(daily_jds[d - 1], jd_d, id, iflag, sidereal_config);
                    if jd_stat >= jd_start && jd_stat < jd_end {
                        let lon_stat = eval_body_lon_speed_cfg(jd_stat, id, iflag, sidereal_config)
                            .map(|x| x.0)
                            .unwrap_or(row[d]);
                        let zp = ZodiacPosition::from_lon(lon_stat);
                        let s_name = format!("{:?}", zp.sign);
                        let m = jd_to_utc(jd_stat).month();
                        all_events.push(YearEphemerisEvent {
                            month: m,
                            utc_date: format_utc_short(jd_stat),
                            jd_ut: jd_stat,
                            category: "station".to_string(),
                            title: format!(
                                "{name} stations {}",
                                if turning_rx { "Retrograde" } else { "Direct" }
                            ),
                            detail: format!("At {}", format_lon_short(lon_stat)),
                            body: name.clone(),
                            sign_name: s_name.clone(),
                        });

                        if turning_rx {
                            active_rx_start = Some((jd_stat, s_name));
                        } else if let Some((st_jd, st_sign)) = active_rx_start.take() {
                            rx_windows.push(RetrogradeWindow {
                                start_utc: format_utc_short(st_jd),
                                end_utc: format_utc_short(jd_stat),
                                start_sign: st_sign,
                                end_sign: s_name,
                            });
                        }
                    }
                }
                prev_dir_opt = Some(cur_dir);
            }
            if let Some((st_jd, st_sign)) = active_rx_start.take() {
                if let Some(last_l) = row[..=num_days].iter().rev().find(|l| l.is_finite()).copied() {
                    let end_s = sign_title(
                        ((last_l.rem_euclid(360.0) / 30.0).floor() as usize).min(11),
                    );
                    rx_windows.push(RetrogradeWindow {
                        start_utc: format_utc_short(st_jd),
                        end_utc: format_utc_short(jd_end),
                        start_sign: st_sign,
                        end_sign: end_s,
                    });
                }
            }
        }

        let mut residencies = Vec::new();
        for s_idx in 0..12 {
            if sign_counts[s_idx] > 0 {
                let pct = (sign_counts[s_idx] as f64) * 100.0 / (finite_days as f64);
                residencies.push(SignResidency {
                    sign_index: s_idx as u8,
                    sign_name: sign_title(s_idx),
                    share_pct: (pct * 10.0).round() / 10.0,
                    entry_utc: sign_entry[s_idx].map(format_utc_short).unwrap_or_default(),
                    exit_utc: sign_exit[s_idx].map(format_utc_short).unwrap_or_default(),
                });
            }
        }

        annual_bodies.push(AnnualBodyStats {
            id,
            name,
            min_lon: if min_lon.is_finite() { min_lon } else { 0.0 },
            max_lon: if max_lon.is_finite() { max_lon } else { 0.0 },
            sign_residencies: residencies,
            retrograde_windows: rx_windows,
        });
    }

    // Lunations & Eclipses
    let luns = scan_lunations(
        jd_start - 1.0,
        jd_end + 1.0,
        &EphemerisConfig {
            zodiac: zodiac_calc,
            sidereal_config: sidereal_config.cloned(),
        },
        ScanOptions::default(),
    );
    let mut visible_eclipse_count = 0usize;
    let mut total_eclipse_count = 0usize;
    for lun in luns {
        if lun.jd < jd_start || lun.jd >= jd_end {
            continue;
        }
        let kind_label = match lun.kind {
            LunationKind::New => "New Moon",
            LunationKind::Full => "Full Moon",
            LunationKind::SolarEclipse => "Solar Eclipse",
            LunationKind::LunarEclipse => "Lunar Eclipse",
        };
        let sign_name = sign_title(lun.sign as usize);
        let mut detail = format!("At {}", format_lon_short(lun.ecliptic_longitude));
        if lun.is_eclipse {
            total_eclipse_count += 1;
            if let (Some(la), Some(lo)) = (lat, lon) {
                let alt = sun_alt_deg(lun.jd, la, lo);
                let above = match lun.kind {
                    LunationKind::SolarEclipse => alt > -1.0,
                    LunationKind::LunarEclipse => alt < 1.0, // opposite Sun is above horizon when Sun is below
                    _ => true,
                };
                if above {
                    visible_eclipse_count += 1;
                }
                detail.push_str(if above {
                    " • Above local horizon"
                } else {
                    " • Below local horizon"
                });
            }
        }
        let m = jd_to_utc(lun.jd).month();
        all_events.push(YearEphemerisEvent {
            month: m,
            utc_date: format_utc_short(lun.jd),
            jd_ut: lun.jd,
            category: "lunation".to_string(),
            title: format!("{kind_label} in {sign_name}"),
            detail,
            body: if matches!(lun.kind, LunationKind::SolarEclipse) {
                "Sun".to_string()
            } else {
                "Moon".to_string()
            },
            sign_name,
        });
    }

    // Major exact outer-planet aspects (Mars..Pluto, Chiron, True Node)
    let major_aspect_bodies = [
        SE_MARS as i32,
        SE_JUPITER as i32,
        SE_SATURN as i32,
        SE_URANUS as i32,
        SE_NEPTUNE as i32,
        SE_PLUTO as i32,
        SE_CHIRON as i32,
        SE_TRUE_NODE as i32,
    ];
    let major_targets = [
        ("Conjunction", 0.0f64),
        ("Sextile", 60.0),
        ("Square", 90.0),
        ("Trine", 120.0),
        ("Opposition", 180.0),
    ];
    let major_indices: Vec<(usize, i32, String)> = bodies
        .iter()
        .enumerate()
        .filter(|&(_, &id)| major_aspect_bodies.contains(&id))
        .map(|(bi, &id)| (bi, id, body_name(id)))
        .collect();

    for ii in 0..major_indices.len() {
        for jj in (ii + 1)..major_indices.len() {
            let (bi, id_a, ref name_a) = major_indices[ii];
            let (bj, id_b, ref name_b) = major_indices[jj];
            if id_a == SE_MARS as i32 && id_b == SE_TRUE_NODE as i32 {
                continue;
            }
            let row_a = &lons[bi * stride..(bi + 1) * stride];
            let row_b = &lons[bj * stride..(bj + 1) * stride];

            for d in 0..num_days {
                let sep0 = signed_lon_diff(row_a[d], row_b[d]);
                let sep1 = signed_lon_diff(row_a[d + 1], row_b[d + 1]);
                for &(asp_name, target_deg) in &major_targets {
                    let targets_signed = if target_deg == 0.0 || target_deg == 180.0 {
                        vec![target_deg]
                    } else {
                        vec![target_deg, -target_deg]
                    };
                    for &signed_t in &targets_signed {
                        let e0 = signed_lon_diff(sep0, signed_t);
                        let e1 = signed_lon_diff(sep1, signed_t);
                        if (e0 <= 0.0 && e1 > 0.0) || (e0 >= 0.0 && e1 < 0.0) {
                            if (e1 - e0).abs() > 20.0 {
                                continue;
                            }
                            let mut err_lo = e0;
                            let jd_hit = bisect_jd(daily_jds[d], daily_jds[d + 1], 20, |mid| {
                                let la = eval_body_lon_speed_cfg(mid, id_a, iflag, sidereal_config)
                                    .map(|x| x.0)
                                    .unwrap_or(0.0);
                                let lb = eval_body_lon_speed_cfg(mid, id_b, iflag, sidereal_config)
                                    .map(|x| x.0)
                                    .unwrap_or(0.0);
                                let em = signed_lon_diff(signed_lon_diff(la, lb), signed_t);
                                let keep_lo = (err_lo <= 0.0 && em <= 0.0) || (err_lo >= 0.0 && em >= 0.0);
                                if keep_lo {
                                    err_lo = em;
                                }
                                Some(keep_lo)
                            });
                            if jd_hit >= jd_start && jd_hit < jd_end {
                                let la = eval_body_lon_speed_cfg(jd_hit, id_a, iflag, sidereal_config)
                                    .map(|x| x.0)
                                    .unwrap_or(row_a[d]);
                                let lb = eval_body_lon_speed_cfg(jd_hit, id_b, iflag, sidereal_config)
                                    .map(|x| x.0)
                                    .unwrap_or(row_b[d]);
                                let m = jd_to_utc(jd_hit).month();
                                let zp_a = ZodiacPosition::from_lon(la);
                                all_events.push(YearEphemerisEvent {
                                    month: m,
                                    utc_date: format_utc_short(jd_hit),
                                    jd_ut: jd_hit,
                                    category: "aspect".to_string(),
                                    title: format!("{name_a} {asp_name} {name_b}"),
                                    detail: format!(
                                        "{} / {}",
                                        format_lon_short(la),
                                        format_lon_short(lb)
                                    ),
                                    body: name_a.clone(),
                                    sign_name: format!("{:?}", zp_a.sign),
                                });
                            }
                        }
                    }
                }
            }
        }
    }

    all_events.sort_by(|a, b| {
        a.jd_ut
            .partial_cmp(&b.jd_ut)
            .unwrap_or(std::cmp::Ordering::Equal)
    });

    let mut months = Vec::with_capacity(12);
    for m in 1..=12u32 {
        let evs: Vec<YearEphemerisEvent> = all_events
            .iter()
            .filter(|e| e.month == m)
            .cloned()
            .collect();
        let fast = month_fast_signs[m as usize]
            .iter()
            .map(|(b, signs)| format!("{b}: {}", signs.join(" → ")))
            .collect();
        months.push(MonthEphemeris {
            month: m,
            month_name: month_name_full(m).to_string(),
            fast_body_signs: fast,
            events: evs,
        });
    }

    let location_notes = if let (Some(la), Some(lo)) = (lat, lon) {
        let hemi = if la >= 0.0 { "Northern" } else { "Southern" };
        Some(format!(
            "Observer at {la:.2}°, {lo:.2}° ({hemi} Hemisphere): {visible_eclipse_count} of {total_eclipse_count} {year} eclipses occur above the local horizon."
        ))
    } else {
        None
    };

    let zodiac_mode = if let Some(cfg) = sidereal_config {
        format!(
            "Sidereal ({} • {})",
            cfg.ayanamsha.metadata().name,
            cfg.frame.label()
        )
    } else if let Some(code) = sidereal_ayanamsa {
        format!("Sidereal ({})", ayanamsa_label(code))
    } else {
        "Tropical".to_string()
    };

    Ok(YearEphemerisBreakdown {
        year,
        zodiac_mode,
        location_name: None,
        lat,
        lon,
        location_notes,
        annual_bodies,
        months,
    })
}

// ─────────────────────────────────────────────────────────────────────────────
// Two-Chart Synastry / Event Comparison
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CrossAspect {
    pub body_a: String,
    pub body_b: String,
    pub aspect_name: String,
    pub exact_angle: f64,
    pub orb_deg: f64,
    pub certain: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HouseOverlay {
    pub owner: String, // "A" (body from B in A's houses) or "B"
    pub body_name: String,
    pub house: u8,
    pub sign_name: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartComparison {
    pub chart_a: SparseChartAnalysis,
    pub chart_b: SparseChartAnalysis,
    pub cross_aspects: Vec<CrossAspect>,
    pub b_in_a_houses: Vec<HouseOverlay>,
    pub a_in_b_houses: Vec<HouseOverlay>,
}

pub fn compute_chart_comparison(
    query_a: &SparseChartQuery,
    query_b: &SparseChartQuery,
) -> ChartComparison {
    let chart_a = compute_sparse_chart(query_a);
    let chart_b = compute_sparse_chart(query_b);

    let mut cross_aspects = Vec::new();
    for pa in &chart_a.planets {
        for pb in &chart_b.planets {
            let abs_d = signed_lon_diff(pa.lon, pb.lon).abs();
            let max_unc_half = 0.5 * (pa.uncertainty_span_deg + pb.uncertainty_span_deg);
            for &(aspect_name, exact_angle, max_orb) in ASPECT_STD {
                let orb_deg = (abs_d - exact_angle).abs();
                if orb_deg <= max_orb {
                    let certain = (orb_deg + max_unc_half) <= max_orb;
                    cross_aspects.push(CrossAspect {
                        body_a: pa.name.clone(),
                        body_b: pb.name.clone(),
                        aspect_name: aspect_name.to_string(),
                        exact_angle,
                        orb_deg,
                        certain,
                    });
                    break;
                }
            }
        }
    }
    cross_aspects.sort_by(|x, y| {
        y.certain
            .cmp(&x.certain)
            .then_with(|| {
                x.orb_deg
                    .partial_cmp(&y.orb_deg)
                    .unwrap_or(std::cmp::Ordering::Equal)
            })
    });

    let compute_overlays = |host: &SparseChartAnalysis, guest: &SparseChartAnalysis, owner: &str| {
        if !host.has_houses || host.cusps.len() < 13 {
            return Vec::new();
        }
        let mut cusps_arr = [0.0f64; 13];
        cusps_arr.copy_from_slice(&host.cusps[..13]);
        let hsys_char = host.hsys.trim().chars().next().unwrap_or('W');
        let asc = host.asc.unwrap_or(cusps_arr[1]);
        guest
            .planets
            .iter()
            .map(|p| HouseOverlay {
                owner: owner.to_string(),
                body_name: p.name.clone(),
                house: house_for_longitude(p.lon, hsys_char, asc, &cusps_arr),
                sign_name: p.sign_name.clone(),
            })
            .collect()
    };

    let b_in_a_houses = compute_overlays(&chart_a, &chart_b, "A");
    let a_in_b_houses = compute_overlays(&chart_b, &chart_a, "B");

    ChartComparison {
        chart_a,
        chart_b,
        cross_aspects,
        b_in_a_houses,
        a_in_b_houses,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sparse_chart_unknown_time_is_houseless_with_moon_uncertainty() {
        let q = SparseChartQuery {
            zodiac_mode: None,
            year: 1998,
            month: Some(5),
            day: Some(12),
            time_type: "UNKNOWN".to_string(),
            time_str: None,
            location_name: Some("Fairfax, VA".to_string()),
            lat: Some(38.84622),
            lon: Some(-77.30637),
            timezone: Some("America/New_York".to_string()),
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            body_ids: vec![],
            sidereal_config: None,
        };
        let out = compute_sparse_chart(&q);
        assert!(!out.has_houses);
        assert!(out.cusps.is_empty());
        assert!(out.lots.is_empty());
        assert!((out.window_hours - 24.0).abs() < 0.1);
        let moon = out.planets.iter().find(|p| p.name == "Moon").unwrap();
        assert!(
            moon.uncertainty_span_deg > 10.5 && moon.uncertainty_span_deg < 16.5,
            "Expected 24h Moon arc 10.5..16.5°, got {}",
            moon.uncertainty_span_deg
        );
    }

    #[test]
    fn sparse_chart_exact_time_missing_location_is_houseless() {
        let q = SparseChartQuery {
            zodiac_mode: None,
            year: 1998,
            month: Some(5),
            day: Some(12),
            time_type: "EXACT".to_string(),
            time_str: Some("05:00".to_string()),
            location_name: None,
            lat: None,
            lon: None,
            timezone: None,
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            body_ids: vec![],
            sidereal_config: None,
        };
        let out = compute_sparse_chart(&q);
        assert!(!out.has_houses);
        assert!(!out.has_location);
        assert!((out.window_hours - 24.0).abs() < 0.01);
        let sun = out.planets.iter().find(|p| p.name == "Sun").unwrap();
        assert!(sun.uncertainty_span_deg > 0.8 && sun.uncertainty_span_deg < 1.2);
    }

    #[test]
    fn year_ephemeris_populates_12_months_and_annual_residencies() {
        let yr = compute_year_ephemeris(2024, Some(38.85), Some(-77.31), None, &[]);
        assert_eq!(yr.year, 2024);
        assert_eq!(yr.months.len(), 12);
        assert!(yr.location_notes.is_some());
        let saturn = yr
            .annual_bodies
            .iter()
            .find(|b| b.name == "Saturn")
            .expect("Saturn present");
        let sum_pct: f64 = saturn.sign_residencies.iter().map(|s| s.share_pct).sum();
        assert!((sum_pct - 100.0).abs() < 2.0, "Saturn residencies sum={sum_pct}");
        assert!(!saturn.retrograde_windows.is_empty());
        let total_events: usize = yr.months.iter().map(|m| m.events.len()).sum();
        assert!(total_events > 30, "Expected >30 annual events, got {total_events}");
    }
}
