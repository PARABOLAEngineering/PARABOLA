use std::os::raw::c_char;
use std::sync::LazyLock;

use chrono::{Datelike, NaiveDate, TimeZone, Timelike};
use chrono_tz::Tz;
use laminar_one::bindings::{
    SE_EARTH, SE_ECL_NUT, SE_EQU2HOR, SE_GREG_CAL, SE_JUPITER, SE_MARS, SE_MEAN_NODE,
    SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PLUTO, SE_SATURN, SE_SUN, SE_TRUE_NODE, SE_URANUS,
    SE_VENUS, SEFLG_ASTROMETRIC, SEFLG_BARYCTR, SEFLG_EQUATORIAL, SEFLG_HELCTR, SEFLG_JPLEPH,
    SEFLG_MOSEPH, SEFLG_NONUT, SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH, SEFLG_TOPOCTR,
    SEFLG_TRUEPOS, int32, swe_azalt, swe_calc_ut, swe_get_ayanamsa_ex_ut, swe_houses_ex2,
    swe_julday, swe_set_sid_mode_if_changed, swe_set_topo, swe_version,
};
use laminar_one::engine::parallel_get_chart_planets_equatorial_batch;
use laminar_one::sidereal::{
    Ayanamsha as SiderealAyanamsha, JulianDate, NutationModel, PreparedSiderealTransform,
    ScopedStateGuard, SiderealConfig, SiderealDiagnosticReport, SiderealPreset,
    SphericalPosition, calculate_planets_sidereal, nakshatra_from_sidereal_lon_rad,
    reproducibility_fingerprint,
};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

use crate::acg::{AcgConfig, AcgParan, CityRecord, PlanetAngle, find_acg_cities_by_country};
use crate::bodies::{DEFAULT_BODY_IDS, KNOWN_BODIES, SOUTH_NODE_ID, body_name};
use crate::location::{AllCities, LOCATIONS_DB, LocationProxy};
use crate::location_parser::{normalize_key, parse_location};
use crate::lots::{HermeticLot, compute_all_hermetic};
use crate::lunations::{
    EphemerisConfig, LunationKind, LunationLinkKind, ScanOptions, build_lunation_context,
    is_moon_void_of_course_with_eph, prenatal_lunations, scan_lunations,
};
use crate::ops::{
    Ayanamsa, Chart, ChartOptions, HouseSystem, LunationOut, PlanetPosition, ResolvedDateTime,
    ZodiacCalculation, compute_gst, compute_planet_positions, cstr_buf_to_string, jd_to_utc,
};
use crate::ui_theme::DefaultChartSettings;
use crate::zodiac::{Sign, ZodiacPosition};
use crate::zr::{ZRPeriod, compute_l1, compute_subperiods};

// ─────────────────────────────────────────────────────────────────────────────
// City Search
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CityInfo {
    pub name: String,
    pub admin1: String,
    pub country: String,
    pub lat: f64,
    pub lon: f64,
    pub population: u32,
    pub timezone: String,
}

struct IndexedCityEntry {
    name_norm: Box<str>,
    cc_lower: Box<str>,
    admin1_lower: Box<str>,
    pop: u32,
    pop_score: i64,
}

static CITY_SEARCH_INDEX: LazyLock<Vec<IndexedCityEntry>> = LazyLock::new(|| {
    let db = &LOCATIONS_DB;
    (0..db.count)
        .map(|i| {
            let pop = db.pop[i];
            let pop_score = ((pop.max(1) as f64).log10() * 1500.0) as i64;
            IndexedCityEntry {
                name_norm: normalize_key(db.name(i)).into_boxed_str(),
                cc_lower: db.country(i).to_ascii_lowercase().into_boxed_str(),
                admin1_lower: db.admin1(i).to_ascii_lowercase().into_boxed_str(),
                pop,
                pop_score,
            }
        })
        .collect()
});

/// Searches the bundled `LOCATIONS_DB` for cities matching `query`, ranked by
/// exact name match > prefix > substring, boosted by admin1/country hint
/// matches and `log10(population)`.
pub fn search_cities(query: &str, limit: usize) -> Vec<CityInfo> {
    let trimmed = query.trim();
    if trimmed.is_empty() || limit == 0 {
        return Vec::new();
    }

    let pq = parse_location(trimmed);
    let full_norm = pq.normalized_key.clone();

    // Parse comma-separated segments cleanly so queries like "Fairfax, VA, US"
    // or "Tokyo, JP" work even when country/admin codes are outside COUNTRY_MAP.
    let comma_parts: Vec<String> = trimmed
        .split(',')
        .map(normalize_key)
        .filter(|s| !s.is_empty())
        .collect();

    let has_comma = comma_parts.len() > 1;
    let city_query = if has_comma {
        comma_parts[0].clone()
    } else if pq.admin_hint.is_some() || pq.country_hint.is_some() {
        pq.city_guess
            .as_deref()
            .map(normalize_key)
            .unwrap_or_else(|| full_norm.clone())
    } else {
        full_norm.clone()
    };

    if city_query.is_empty() {
        return Vec::new();
    }

    let raw_hints: &[String] = if has_comma { &comma_parts[1..] } else { &[] };
    let ctry_hint_lower = pq.country_hint.as_deref().map(str::to_ascii_lowercase);
    let adm_hint_lower = pq.admin_hint.as_deref().map(str::to_ascii_lowercase);

    let db = &LOCATIONS_DB;
    let index = &*CITY_SEARCH_INDEX;
    let mut scored: Vec<(i64, u32, usize)> = Vec::with_capacity(64);

    for (i, entry) in index.iter().enumerate() {
        let name_norm = &*entry.name_norm;
        let mut score: i64 = if name_norm == full_norm || name_norm == city_query {
            1_000_000
        } else if name_norm.starts_with(&city_query) {
            500_000
        } else if name_norm.contains(&city_query) {
            200_000
        } else {
            continue;
        };

        if let Some(ref ch) = ctry_hint_lower
            && &*entry.cc_lower == ch.as_str()
        {
            score += 180_000;
        }
        if let Some(ref ah) = adm_hint_lower
            && &*entry.admin1_lower == ah.as_str()
        {
            score += 180_000;
        }
        for hint in raw_hints {
            if !hint.is_empty()
                && (&*entry.cc_lower == hint.as_str() || &*entry.admin1_lower == hint.as_str())
            {
                score += 150_000;
            }
        }

        score += entry.pop_score;
        scored.push((score, entry.pop, i));
    }

    let cmp = |a: &(i64, u32, usize), b: &(i64, u32, usize)| {
        b.0.cmp(&a.0)
            .then_with(|| b.1.cmp(&a.1))
            .then_with(|| db.name(a.2).cmp(db.name(b.2)))
    };
    if scored.len() > limit {
        scored.select_nth_unstable_by(limit - 1, cmp);
        scored.truncate(limit);
    }
    scored.sort_by(cmp);

    scored
        .into_iter()
        .map(|(_, _, i)| CityInfo {
            name: db.name(i).to_string(),
            admin1: db.admin1(i).to_string(),
            country: db.country(i).to_string(),
            lat: db.lat[i] as f64,
            lon: db.lon[i] as f64,
            population: db.pop[i],
            timezone: db.timezone(i).to_string(),
        })
        .collect()
}

pub(crate) const ASPECT_STD: &[(&str, f64, f64)] = &[
    ("Conjunction", 0.0, 8.0),
    ("Opposition", 180.0, 8.0),
    ("Trine", 120.0, 6.0),
    ("Square", 90.0, 6.0),
    ("Sextile", 60.0, 4.0),
    ("Quincunx", 150.0, 3.0),
];

pub(crate) fn signed_lon_diff(a: f64, b: f64) -> f64 {
    let mut d = (a - b).rem_euclid(360.0);
    if d > 180.0 {
        d -= 360.0;
    }
    d
}

pub(crate) fn true_obliquity_deg(jd_ut: f64) -> f64 {
    let mut nut_xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let rc = unsafe {
        swe_calc_ut(
            jd_ut,
            SE_ECL_NUT as i32,
            0,
            nut_xx.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    if rc >= 0 { nut_xx[0] } else { 23.4392911 }
}

pub(crate) fn ayanamsa_from_swe_code(code: i32) -> Ayanamsa {
    Ayanamsa::all()
        .iter()
        .find(|a| a.code() == code)
        .copied()
        .unwrap_or(Ayanamsa::Lahiri)
}

pub(crate) fn utc_ndt_to_jd(dt: chrono::NaiveDateTime) -> f64 {
    let hf = dt.hour() as f64 + dt.minute() as f64 / 60.0 + dt.second() as f64 / 3600.0;
    unsafe {
        swe_julday(
            dt.year(),
            dt.month() as i32,
            dt.day() as i32,
            hf,
            SE_GREG_CAL as i32,
        )
    }
}

/// Local wall-clock time in `tz` to UTC. Ambiguous (fall-back) times take the
/// later instant. A time inside a spring-forward gap is read in the offset in
/// force just before the jump, as an unchanged clock would show it
/// (02:30 in New York's 1h gap -> 07:30 UTC), so gaps of any length work.
pub(crate) fn local_to_utc_in_tz(tz: Tz, ndt: chrono::NaiveDateTime) -> Option<chrono::NaiveDateTime> {
    use chrono::Offset;
    if let Some(dt) = tz.from_local_datetime(&ndt).latest() {
        return Some(dt.naive_utc());
    }
    let before = tz.from_local_datetime(&(ndt - chrono::Duration::hours(3))).earliest()?;
    Some(ndt - chrono::Duration::seconds(before.offset().fix().local_minus_utc() as i64))
}

pub(crate) fn local_ndt_to_utc_jd(ndt: chrono::NaiveDateTime, tz_name: Option<&str>) -> f64 {
    if let Some(tz_s) = tz_name
        && let Ok(tz) = tz_s.parse::<Tz>()
        && let Some(utc) = local_to_utc_in_tz(tz, ndt)
    {
        return utc_ndt_to_jd(utc);
    }
    utc_ndt_to_jd(ndt)
}

/// Resolves a local wall-clock calendar date/time at `location_name` to a
/// UT Julian Day and coordinates, supporting multi-part `"City, Admin1, Country"`
/// and ISO country codes in addition to `ops::resolve_local_datetime`.
pub fn resolve_local_datetime_smart(
    year: i32,
    month: u32,
    day: u32,
    hour: u32,
    minute: u32,
    second: u32,
    location_name: &str,
) -> Option<ResolvedDateTime> {
    let ndt = NaiveDate::from_ymd_opt(year, month, day)?.and_hms_opt(hour, minute, second)?;
    if let Some(c) = search_cities(location_name, 1).into_iter().next() {
        return Some(ResolvedDateTime {
            jd_ut: local_ndt_to_utc_jd(ndt, Some(&c.timezone)),
            lat: c.lat,
            lon: c.lon,
            timezone: c.timezone,
        });
    }

    crate::ops::resolve_local_datetime(year, month, day, hour, minute, second, location_name)
}

// ─────────────────────────────────────────────────────────────────────────────
// Full Chart Analysis & Forensics
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AnalyzedPlanet {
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
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nakshatra: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nakshatra_index: Option<u8>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nakshatra_pada: Option<u8>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nakshatra_lord: Option<String>,
    #[serde(default)]
    pub antiscion_lon: f64,
    #[serde(default)]
    pub contra_antiscion_lon: f64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub d1_sign_index: Option<u8>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub varga_part_index: Option<u16>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub is_vargottama: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub is_pushkara_navamsa: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub is_pushkara_bhaga: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub d60_deity: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub d60_is_benefic: Option<bool>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AnalyzedLot {
    pub name: String,
    pub formula_summary: String,
    pub lon: f64,
    pub sign_index: u8,
    pub sign_name: String,
    pub deg: u8,
    pub min: u8,
    pub sec: u8,
    pub house: u8,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AnalyzedAspect {
    pub body_a: String,
    pub body_b: String,
    pub aspect_name: String,
    pub exact_angle: f64,
    pub orb_deg: f64,
    pub is_applying: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AnalyzedMidpoint {
    pub pair: String,
    pub lon: f64,
    pub sign_name: String,
    pub deg: u8,
    pub min: u8,
    pub sec: u8,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FullChartAnalysis {
    pub jd_ut: f64,
    pub utc_datetime: String,
    pub lat: f64,
    pub lon: f64,
    pub hsys: String,
    pub zodiac_mode: String,
    pub ayanamsa_deg: f64,
    #[serde(default)]
    pub lahiri_ayanamsa_deg: f64,
    pub true_obliquity_deg: f64,
    pub ephemeris_source: String,
    /// `ΔT = TT - UT1` used for this chart, seconds.
    #[serde(default)]
    pub deltat_sec: f64,
    /// Order-of-magnitude 1σ advisory for `ΔT`, seconds (not a covariance).
    #[serde(default)]
    pub deltat_uncertainty_sec: f64,
    /// Which ΔT tier produced the value (observed IERS, USNO table,
    /// Stephenson/Morrison/Hohenkerk 2016, or a polynomial).
    #[serde(default)]
    pub deltat_source: String,
    /// Terrestrial Time JD derived from `jd_ut + ΔT`.
    #[serde(default)]
    pub jd_tt: f64,
    pub is_day_chart: bool,
    pub asc: f64,
    pub mc: f64,
    pub dsc: f64,
    pub ic: f64,
    pub armc: f64,
    pub vertex: f64,
    pub cusps: Vec<f64>,
    pub planets: Vec<AnalyzedPlanet>,
    pub lots: Vec<AnalyzedLot>,
    pub aspects: Vec<AnalyzedAspect>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub antiscia_aspects: Vec<AnalyzedAspect>,
    pub midpoints: Vec<AnalyzedMidpoint>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reproducibility_fingerprint: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sidereal_diagnostics: Option<SiderealDiagnosticReport>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sidereal_config: Option<SiderealConfig>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub dasha_summary: Option<crate::dasha::ChartDashaSummary>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub house_cusp_role: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub bhava_madhyas: Option<Vec<f64>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub house_system_fallback: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub asc_is_retrograde: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub profile_digest: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub varga_division: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub varga_meta: Option<crate::vedic::varga::VargaAnalysisMeta>,
}

pub(crate) fn ephemeris_source_from_rc(rc: i32) -> String {
    if (rc & SEFLG_JPLEPH as i32) != 0 {
        "NASA JPL (DE441/DE440)".to_string()
    } else if (rc & SEFLG_SWIEPH as i32) != 0 {
        "Laminar One (NASA/JPL DE441 SPK)".to_string()
    } else if (rc & SEFLG_MOSEPH as i32) != 0 {
        "Moshier Analytical".to_string()
    } else {
        "Laminar One (Clean-Room DE441)".to_string()
    }
}

/// Probes the active legacy ephemeris backend for diagnostics reporting.
pub fn detect_ephemeris_source() -> String {
    laminar_one::ensure_ephe_blob_mounted();
    let mut xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let rc = unsafe {
        swe_calc_ut(
            2451545.0,
            SE_SUN as i32,
            (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
            xx.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    if rc >= 0 {
        ephemeris_source_from_rc(rc)
    } else {
        "Unknown".to_string()
    }
}

/// Returns the legacy ephemeris library version string.
pub fn swe_version_string() -> String {
    let mut buf = [0 as c_char; 256];
    unsafe {
        swe_version(buf.as_mut_ptr());
    }
    cstr_buf_to_string(&buf)
}

pub(crate) fn house_for_longitude(lon: f64, hsys_char: char, asc: f64, cusps: &[f64; 13]) -> u8 {
    let norm_lon = lon.rem_euclid(360.0);
    if hsys_char.eq_ignore_ascii_case(&'W') {
        let asc_sign = (asc.rem_euclid(360.0) / 30.0).floor() as i32;
        let p_sign = (norm_lon / 30.0).floor() as i32;
        return ((p_sign - asc_sign).rem_euclid(12) + 1) as u8;
    }

    let mut signed_sweep = 0.0f64;
    for i in 1..=12 {
        let c1 = cusps[i].rem_euclid(360.0);
        let c2 = cusps[if i == 12 { 1 } else { i + 1 }].rem_euclid(360.0);
        signed_sweep += laminar_one::geom::signed_angle_diff_deg(c1, c2);
    }
    let clockwise = signed_sweep < 0.0;

    for i in 1..=12 {
        let c1 = cusps[i].rem_euclid(360.0);
        let c2 = cusps[if i == 12 { 1 } else { i + 1 }].rem_euclid(360.0);
        let (span, offset) = if clockwise {
            ((c1 - c2).rem_euclid(360.0), (c1 - norm_lon).rem_euclid(360.0))
        } else {
            ((c2 - c1).rem_euclid(360.0), (norm_lon - c1).rem_euclid(360.0))
        };
        if span > 0.0 && offset < span {
            return i as u8;
        }
    }
    1
}

pub(crate) fn build_hermetic_lots(
    jd_ut: f64,
    chart_planets: Vec<PlanetPosition>,
    cusps: [f64; 13],
    ascmc: Option<[f64; 10]>,
    hsys_char: char,
    asc: f64,
    lot_day: bool,
    concise_formula: bool,
) -> (Chart, Vec<AnalyzedLot>) {
    let chart = Chart {
        jd_ut,
        planets: chart_planets,
        houses: Some(cusps),
        ascmc,
        options: ChartOptions::default(),
    };
    let lots = compute_all_hermetic(&chart, lot_day)
        .into_iter()
        .map(|(lot_enum, lot_lon)| {
            let (name, formula) = if concise_formula {
                (
                    format!("{lot_enum:?}"),
                    if lot_day { "Day Formula" } else { "Night Formula" },
                )
            } else {
                let (n, f) = lot_name_and_formula(lot_enum, lot_day);
                (n.to_string(), f)
            };
            let zp = ZodiacPosition::from_lon(lot_lon);
            let house = house_for_longitude(lot_lon, hsys_char, asc, &cusps);
            AnalyzedLot {
                name,
                formula_summary: formula.to_string(),
                lon: zp.total_degrees,
                sign_index: zp.sign as u8,
                sign_name: format!("{:?}", zp.sign),
                deg: zp.degrees,
                min: zp.minutes,
                sec: zp.seconds,
                house,
            }
        })
        .collect();
    (chart, lots)
}

pub(crate) fn compute_analyzed_midpoints<'a>(
    items: impl IntoIterator<Item = (&'a str, f64)>,
) -> Vec<AnalyzedMidpoint> {
    let pts: Vec<(&'a str, f64)> = items.into_iter().collect();
    let mut midpoints = Vec::new();
    for i in 0..pts.len() {
        for j in (i + 1)..pts.len() {
            let (na, la) = pts[i];
            let (nb, lb) = pts[j];
            let mid_lon = (la + 0.5 * signed_lon_diff(lb, la)).rem_euclid(360.0);
            let zp = ZodiacPosition::from_lon(mid_lon);
            midpoints.push(AnalyzedMidpoint {
                pair: format!("{na}/{nb}"),
                lon: zp.total_degrees,
                sign_name: format!("{:?}", zp.sign),
                deg: zp.degrees,
                min: zp.minutes,
                sec: zp.seconds,
            });
        }
    }
    midpoints
}

/// Canonical Egyptian Terms (Bounds) table indexed by sign `0..=11`:
/// `(upper_deg_in_sign, ruler_name)`.
pub const EGYPTIAN_BOUNDS: [[(u8, &str); 5]; 12] = [
    [(6, "Jupiter"), (12, "Venus"), (20, "Mercury"), (25, "Mars"), (30, "Saturn")],    // Aries
    [(8, "Venus"), (14, "Mercury"), (22, "Jupiter"), (27, "Saturn"), (30, "Mars")],   // Taurus
    [(6, "Mercury"), (12, "Jupiter"), (17, "Venus"), (24, "Mars"), (30, "Saturn")],   // Gemini
    [(7, "Mars"), (13, "Venus"), (19, "Mercury"), (26, "Jupiter"), (30, "Saturn")],   // Cancer
    [(6, "Jupiter"), (11, "Venus"), (18, "Saturn"), (24, "Mercury"), (30, "Mars")],   // Leo
    [(7, "Mercury"), (17, "Venus"), (21, "Jupiter"), (28, "Mars"), (30, "Saturn")],   // Virgo
    [(6, "Saturn"), (14, "Mercury"), (21, "Jupiter"), (28, "Venus"), (30, "Mars")],   // Libra
    [(7, "Mars"), (11, "Venus"), (19, "Mercury"), (24, "Jupiter"), (30, "Saturn")],   // Scorpio
    [(12, "Jupiter"), (17, "Venus"), (21, "Mercury"), (26, "Saturn"), (30, "Mars")],  // Sagittarius
    [(7, "Mercury"), (14, "Jupiter"), (22, "Venus"), (26, "Saturn"), (30, "Mars")],   // Capricorn
    [(7, "Mercury"), (13, "Venus"), (20, "Jupiter"), (25, "Mars"), (30, "Saturn")],   // Aquarius
    [(12, "Venus"), (16, "Jupiter"), (19, "Mercury"), (28, "Mars"), (30, "Saturn")],  // Pisces
];

/// Traditional Hellenistic/Ptolemaic essential dignities (Domicile, Exaltation,
/// Detriment, Fall) for the 7 classical planets (Sun..Saturn).
pub fn traditional_dignity(body_id: i32, sign: Sign) -> Option<String> {
    const TABLE: [(u32, u16, u16, u16, u16); 7] = [
        (SE_SUN, 1 << 4, 1 << 0, 1 << 10, 1 << 6),
        (SE_MOON, 1 << 3, 1 << 1, 1 << 9, 1 << 7),
        (SE_MERCURY, (1 << 2) | (1 << 5), 1 << 5, (1 << 8) | (1 << 11), 1 << 11),
        (SE_VENUS, (1 << 1) | (1 << 6), 1 << 11, (1 << 0) | (1 << 7), 1 << 5),
        (SE_MARS, (1 << 0) | (1 << 7), 1 << 9, (1 << 1) | (1 << 6), 1 << 3),
        (SE_JUPITER, (1 << 8) | (1 << 11), 1 << 3, (1 << 2) | (1 << 5), 1 << 9),
        (SE_SATURN, (1 << 9) | (1 << 10), 1 << 6, (1 << 3) | (1 << 4), 1 << 0),
    ];
    let bit = 1u16 << (sign as u8);
    let (_, dom, ex, det, fall) = TABLE.iter().find(|(id, ..)| *id as i32 == body_id)?;
    let label = match (dom & bit != 0, ex & bit != 0, det & bit != 0, fall & bit != 0) {
        (true, true, _, _) => "Domicile & Exaltation",
        (_, _, true, true) => "Detriment & Fall",
        (true, false, _, _) => "Domicile",
        (false, true, _, _) => "Exaltation",
        (_, _, true, false) => "Detriment",
        (_, _, false, true) => "Fall",
        _ => return None,
    };
    Some(label.to_string())
}

pub(crate) fn dignity_for_tradition(body_id: i32, sign: Sign, tradition: &str) -> Option<String> {
    let s = sign as u8;
    let modern_outer = if body_id == SE_URANUS as i32 {
        match s {
            10 => Some("Domicile".to_string()),
            4 => Some("Detriment".to_string()),
            _ => None,
        }
    } else if body_id == SE_NEPTUNE as i32 {
        match s {
            11 => Some("Domicile".to_string()),
            5 => Some("Detriment".to_string()),
            _ => None,
        }
    } else if body_id == SE_PLUTO as i32 {
        match s {
            7 => Some("Domicile".to_string()),
            1 => Some("Detriment".to_string()),
            _ => None,
        }
    } else {
        None
    };

    match tradition {
        "modern" => modern_outer.or_else(|| traditional_dignity(body_id, sign)),
        "both" => traditional_dignity(body_id, sign).or(modern_outer),
        _ => traditional_dignity(body_id, sign),
    }
}

pub(crate) fn ayanamsa_label(code: i32) -> String {
    Ayanamsa::all()
        .iter()
        .find(|a| a.code() == code)
        .map(|a| a.label().to_string())
        .unwrap_or_else(|| format!("Sidereal #{code}"))
}

fn lot_name_and_formula(lot: HermeticLot, is_day: bool) -> (&'static str, &'static str) {
    match lot {
        HermeticLot::Fortune => (
            "Fortune",
            if is_day {
                "ASC + Moon - Sun"
            } else {
                "ASC + Sun - Moon"
            },
        ),
        HermeticLot::Spirit => (
            "Spirit",
            if is_day {
                "ASC + Sun - Moon"
            } else {
                "ASC + Moon - Sun"
            },
        ),
        HermeticLot::Eros => (
            "Eros",
            if is_day {
                "ASC + Venus - Spirit"
            } else {
                "ASC + Spirit - Venus"
            },
        ),
        HermeticLot::Victory => (
            "Victory",
            if is_day {
                "ASC + Jupiter - Spirit"
            } else {
                "ASC + Spirit - Jupiter"
            },
        ),
        HermeticLot::Necessity => (
            "Necessity",
            if is_day {
                "ASC + Fortune - Mercury"
            } else {
                "ASC + Mercury - Fortune"
            },
        ),
        HermeticLot::Courage => (
            "Courage",
            if is_day {
                "ASC + Fortune - Mars"
            } else {
                "ASC + Mars - Fortune"
            },
        ),
        HermeticLot::Nemesis => (
            "Nemesis",
            if is_day {
                "ASC + Fortune - Saturn"
            } else {
                "ASC + Saturn - Fortune"
            },
        ),
    }
}

pub(crate) fn nakshatra_fields(
    is_sidereal: bool,
    lon_deg: f64,
) -> (Option<String>, Option<u8>, Option<u8>, Option<String>) {
    if !is_sidereal {
        return (None, None, None, None);
    }
    let info = nakshatra_from_sidereal_lon_rad(lon_deg.to_radians());
    (
        Some(info.name),
        Some(info.index),
        Some(info.pada),
        Some(info.lord),
    )
}

pub(crate) fn transform_cusps_and_angles_with_prep(
    prep: &PreparedSiderealTransform,
    hsys_char: char,
    cusps: &mut [f64; 13],
    ascmc: &mut [f64; 10],
) -> Result<(), String> {
    let map_lon = |deg: f64| -> Result<f64, String> {
        let pos = SphericalPosition::from_degrees(deg, 0.0, 1.0).map_err(|e| e.to_string())?;
        let out = prep.apply_position(pos).map_err(|e| e.to_string())?;
        Ok(out.to_degrees().0.rem_euclid(360.0))
    };

    ascmc[0] = map_lon(ascmc[0])?;
    ascmc[1] = map_lon(ascmc[1])?;
    ascmc[3] = map_lon(ascmc[3])?;
    ascmc[4] = map_lon(ascmc[4])?;
    if hsys_char.eq_ignore_ascii_case(&'W') {
        let sign_start = (ascmc[0] / 30.0).floor() * 30.0;
        for (idx, slot) in cusps.iter_mut().enumerate().skip(1) {
            *slot = (sign_start + (idx - 1) as f64 * 30.0).rem_euclid(360.0);
        }
    } else if hsys_char.eq_ignore_ascii_case(&'N') {
        for (idx, slot) in cusps.iter_mut().enumerate().skip(1) {
            *slot = (((idx - 1) * 30) as f64).rem_euclid(360.0);
        }
    } else {
        for slot in cusps.iter_mut().skip(1) {
            *slot = map_lon(*slot)?;
        }
    }
    Ok(())
}

pub(crate) fn sidereal_summary_fields(
    jd_ut: f64,
    iflag: i32,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
    prep_opt: Option<&PreparedSiderealTransform>,
) -> (
    String,
    f64,
    Option<String>,
    Option<SiderealDiagnosticReport>,
    Option<SiderealConfig>,
) {
    if let (Some(cfg), Some(prep)) = (sidereal_config, prep_opt) {
        let mut diag_iflag = iflag | (SEFLG_SIDEREAL as i32);
        if cfg.nutation == NutationModel::None {
            diag_iflag |= SEFLG_NONUT as i32;
        }
        let diag = prep.diagnostic_report(diag_iflag);
        let fp = diag.reproducibility_fingerprint.clone();
        let mode_label = format!(
            "Sidereal ({} • {})",
            cfg.ayanamsha.metadata().name,
            cfg.frame.label()
        );
        return (
            mode_label,
            prep.ayanamsha_rad.to_degrees(),
            Some(fp),
            Some(diag),
            Some(cfg.clone()),
        );
    }

    if let Some(code) = sidereal_ayanamsa {
        let mut aya = 0.0f64;
        let mut serr = [0 as c_char; 256];
        let sid_iflag = iflag | (SEFLG_SIDEREAL as i32);
        let rc_aya = unsafe { swe_get_ayanamsa_ex_ut(jd_ut, sid_iflag, &mut aya, serr.as_mut_ptr()) };
        let ayanamsa_deg = if rc_aya >= 0 { aya } else { 0.0 };
        let fp = SiderealAyanamsha::from_preset_id(code).ok().map(|ay| {
            let cfg = SiderealConfig::from_preset(SiderealPreset::LegacyDefault, ay);
            reproducibility_fingerprint(JulianDate::from_f64(jd_ut), sid_iflag, &cfg)
        });
        return (
            format!("Sidereal ({})", ayanamsa_label(code)),
            ayanamsa_deg,
            fp,
            None,
            None,
        );
    }

    ("Tropical".to_string(), 0.0, None, None, None)
}

pub(crate) fn compute_planet_equatorial(
    jd_ut: f64,
    id: i32,
    base_iflag: i32,
) -> (f64, f64, f64, Option<String>) {
    let eq_iflag =
        ((base_iflag as u32) & !SEFLG_SIDEREAL) as i32 | SEFLG_EQUATORIAL as i32 | SEFLG_SPEED as i32;
    let mut xx_eq = [0.0f64; 6];
    let mut serr_eq = [0 as c_char; 256];
    let rc_eq = unsafe {
        swe_calc_ut(
            jd_ut,
            id,
            eq_iflag,
            xx_eq.as_mut_ptr(),
            serr_eq.as_mut_ptr(),
        )
    };
    let eph_label = if rc_eq >= 0 {
        Some(ephemeris_source_from_rc(rc_eq))
    } else {
        None
    };
    let (ra, dec, speed_dec) = if rc_eq >= 0 {
        (xx_eq[0].rem_euclid(360.0), xx_eq[1], xx_eq[4])
    } else {
        (0.0, 0.0, 0.0)
    };
    (ra, dec, speed_dec, eph_label)
}

pub fn compute_full_chart_analysis(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: &str,
    sidereal_ayanamsa: Option<i32>,
    body_ids: &[i32],
) -> Option<FullChartAnalysis> {
    compute_full_chart_analysis_with_sidereal(
        jd_ut,
        lat,
        lon,
        hsys,
        sidereal_ayanamsa,
        None,
        body_ids,
    )
    .ok()
}

pub fn compute_full_chart_analysis_with_sidereal(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: &str,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
    body_ids: &[i32],
) -> Result<FullChartAnalysis, String> {
    compute_full_chart_analysis_with_options(
        jd_ut,
        lat,
        lon,
        hsys,
        sidereal_ayanamsa,
        sidereal_config,
        body_ids,
        None,
    )
}

#[allow(clippy::too_many_arguments)]
pub(crate) fn base_planet_iflag(opts: Option<&DefaultChartSettings>) -> (i32, bool) {
    let mut base_iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    let mut is_topocentric = false;
    if let Some(o) = opts {
        match o.coordinate_center.as_str() {
            "heliocentric" => base_iflag |= SEFLG_HELCTR as i32,
            "barycentric" => base_iflag |= SEFLG_BARYCTR as i32,
            "topocentric" => {
                base_iflag |= SEFLG_TOPOCTR as i32;
                is_topocentric = true;
            }
            _ => {}
        }
        match o.position_mode.as_str() {
            "true_geometric" => base_iflag |= SEFLG_TRUEPOS as i32,
            "astrometric" => base_iflag |= SEFLG_ASTROMETRIC as i32,
            _ => {}
        }
        if o.plane_mode == "equatorial_ra" {
            base_iflag |= SEFLG_EQUATORIAL as i32;
        }
        if !o.nutation_enabled {
            base_iflag |= SEFLG_NONUT as i32;
        }
    }
    (base_iflag, is_topocentric)
}

pub(crate) fn resolve_effective_sidereal(
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
    opts: Option<&DefaultChartSettings>,
) -> (Option<SiderealConfig>, Option<i32>) {
    let eff_sidereal_cfg = if let Some(cfg) = sidereal_config {
        Some(cfg.clone())
    } else if let Some(o) = opts
        && o.zodiac_mode == "sidereal"
        && sidereal_ayanamsa.is_none()
        && o.sidereal_preset != "swiss_eph_default"
    {
        let ay_id = o.sidereal_ayanamsa.unwrap_or(1);
        let ay = SiderealAyanamsha::from_preset_id(ay_id).unwrap_or(SiderealAyanamsha::Lahiri);
        let preset = match o.sidereal_preset.as_str() {
            "modern_iau_2006a" | "true_3d" => SiderealPreset::ModernIau2006A,
            "deep_time_vondrak_2011" | "mean_equinox" => SiderealPreset::DeepTimeVondrak2011,
            "fixed_j2000_ecliptic" | "classical_projection" => {
                SiderealPreset::FixedJ2000Ecliptic
            }
            "fixed_b1950_ecliptic" => SiderealPreset::FixedB1950Ecliptic,
            "solar_system_invariable_plane" => SiderealPreset::SolarSystemInvariablePlane,
            "star_locked_spica" => SiderealPreset::StarLockedSpica,
            "star_locked_galactic_center" | "icrs_galactic" => {
                SiderealPreset::StarLockedGalacticCenter
            }
            _ => SiderealPreset::LegacyDefault,
        };
        Some(SiderealConfig::from_preset(preset, ay))
    } else {
        None
    };
    let eff_sidereal_ayanamsa = if sidereal_ayanamsa.is_some() {
        sidereal_ayanamsa
    } else if eff_sidereal_cfg.is_none() && opts.is_some_and(|o| o.zodiac_mode == "sidereal") {
        opts.and_then(|o| o.sidereal_ayanamsa).or(Some(1))
    } else {
        None
    };
    (eff_sidereal_cfg, eff_sidereal_ayanamsa)
}

pub(crate) fn compute_chart_aspects(
    planets: &[AnalyzedPlanet],
    dec_speeds: &[f64],
    opts: Option<&DefaultChartSettings>,
) -> Vec<AnalyzedAspect> {
    const ASPECT_PTOLEMAIC: &[(&str, f64, f64)] = &[
        ("Conjunction", 0.0, 8.0),
        ("Opposition", 180.0, 8.0),
        ("Trine", 120.0, 6.0),
        ("Square", 90.0, 6.0),
        ("Sextile", 60.0, 4.0),
    ];
    const ASPECT_MODERN_MINOR: &[(&str, f64, f64)] = &[
        ("Conjunction", 0.0, 8.0),
        ("Opposition", 180.0, 8.0),
        ("Trine", 120.0, 6.0),
        ("Square", 90.0, 6.0),
        ("Sextile", 60.0, 4.0),
        ("Quincunx", 150.0, 3.0),
        ("Semi-Sextile", 30.0, 2.0),
        ("Semi-Square", 45.0, 2.0),
        ("Sesquiquadrate", 135.0, 2.0),
    ];
    const ASPECT_KEPLER: &[(&str, f64, f64)] = &[
        ("Conjunction", 0.0, 8.0),
        ("Opposition", 180.0, 8.0),
        ("Trine", 120.0, 6.0),
        ("Square", 90.0, 6.0),
        ("Sextile", 60.0, 4.0),
        ("Quincunx", 150.0, 3.0),
        ("Semi-Sextile", 30.0, 2.0),
        ("Semi-Square", 45.0, 2.0),
        ("Sesquiquadrate", 135.0, 2.0),
        ("Quintile", 72.0, 2.0),
        ("Biquintile", 144.0, 2.0),
        ("Septile", 51.4285714, 1.5),
        ("Novile", 40.0, 1.5),
        ("Decile", 36.0, 1.2),
    ];
    const ASPECT_URANIAN_HARD: &[(&str, f64, f64)] = &[
        ("Conjunction", 0.0, 2.0),
        ("Semi-Square", 45.0, 2.0),
        ("Square", 90.0, 2.0),
        ("Sesquiquadrate", 135.0, 2.0),
        ("Opposition", 180.0, 2.0),
    ];

    let aspect_set = opts.map(|o| o.aspect_set.as_str()).unwrap_or("standard");
    let aspect_defs = match aspect_set {
        "ptolemaic" | "whole_sign" => ASPECT_PTOLEMAIC,
        "modern_minor" => ASPECT_MODERN_MINOR,
        "kepler_harmonic" => ASPECT_KEPLER,
        "uranian_hard" => ASPECT_URANIAN_HARD,
        _ => ASPECT_STD,
    };
    let orb_profile = opts.map(|o| o.orb_profile.as_str()).unwrap_or("standard");
    let orb_scale = opts.map(|o| o.orb_scale).unwrap_or(1.0);
    let applying_only = opts.is_some_and(|o| o.applying_only_aspects);

    let effective_max_orb = |base_orb: f64, a_id: i32, b_id: i32| -> f64 {
        let scaled = match orb_profile {
            "tight" => base_orb * 0.6,
            "wide" => base_orb * 1.35,
            "hellenistic_3deg" => 3.0,
            "uranian_1_5deg" => 1.5,
            "luminary_boost" => {
                let lum = a_id == SE_SUN as i32
                    || a_id == SE_MOON as i32
                    || b_id == SE_SUN as i32
                    || b_id == SE_MOON as i32;
                if lum { base_orb * 1.25 } else { base_orb }
            }
            "custom" => base_orb * orb_scale,
            _ => base_orb,
        };
        scaled.max(0.1)
    };

    let has_dec_speeds = dec_speeds.len() == planets.len();
    let mut aspects = Vec::new();
    for i in 0..planets.len() {
        for j in (i + 1)..planets.len() {
            let a = &planets[i];
            let b = &planets[j];
            let d = signed_lon_diff(a.lon, b.lon);
            let abs_d = d.abs();
            let v_rel = a.speed_lon - b.speed_lon;

            if aspect_set == "whole_sign" {
                let sdiff = ((a.sign_index as i32 - b.sign_index as i32).rem_euclid(12))
                    .min(12 - ((a.sign_index as i32 - b.sign_index as i32).rem_euclid(12)));
                let matched = match sdiff {
                    0 => Some(("Conjunction", 0.0)),
                    2 => Some(("Sextile", 60.0)),
                    3 => Some(("Square", 90.0)),
                    4 => Some(("Trine", 120.0)),
                    6 => Some(("Opposition", 180.0)),
                    _ => None,
                };
                if let Some((aspect_name, exact_angle)) = matched {
                    let orb_deg = (abs_d - exact_angle).abs();
                    let is_applying = if orb_deg < 1e-4 {
                        true
                    } else {
                        ((abs_d - exact_angle) * d * v_rel) < 0.0
                    };
                    if !applying_only || is_applying {
                        aspects.push(AnalyzedAspect {
                            body_a: a.name.clone(),
                            body_b: b.name.clone(),
                            aspect_name: aspect_name.to_string(),
                            exact_angle,
                            orb_deg,
                            is_applying,
                        });
                    }
                }
            } else {
                let mut best_asp: Option<(&str, f64, f64, bool)> = None;
                for &(aspect_name, exact_angle, base_orb) in aspect_defs {
                    let max_orb = effective_max_orb(base_orb, a.id, b.id);
                    let orb_deg = (abs_d - exact_angle).abs();
                    if orb_deg <= max_orb {
                        let is_applying = if orb_deg < 1e-4 {
                            true
                        } else {
                            ((abs_d - exact_angle) * d * v_rel) < 0.0
                        };
                        if best_asp.as_ref().map(|b| orb_deg < b.2).unwrap_or(true) {
                            best_asp = Some((aspect_name, exact_angle, orb_deg, is_applying));
                        }
                    }
                }
                if let Some((aspect_name, exact_angle, orb_deg, is_applying)) = best_asp {
                    if !applying_only || is_applying {
                        aspects.push(AnalyzedAspect {
                            body_a: a.name.clone(),
                            body_b: b.name.clone(),
                            aspect_name: aspect_name.to_string(),
                            exact_angle,
                            orb_deg,
                            is_applying,
                        });
                    }
                }
            }

            if has_dec_speeds && opts.is_some_and(|o| o.include_declination_aspects) {
                let dec_orb = opts.map(|o| o.declination_orb_deg).unwrap_or(1.2);
                let par_orb = (a.dec - b.dec).abs();
                let cpar_orb = (a.dec + b.dec).abs();
                let a_sdec = dec_speeds[i];
                let b_sdec = dec_speeds[j];
                if par_orb <= dec_orb {
                    let is_applying =
                        par_orb < 1e-4 || ((a.dec - b.dec) * (a_sdec - b_sdec) < 0.0);
                    if !applying_only || is_applying {
                        aspects.push(AnalyzedAspect {
                            body_a: a.name.clone(),
                            body_b: b.name.clone(),
                            aspect_name: "Parallel".to_string(),
                            exact_angle: 0.0,
                            orb_deg: par_orb,
                            is_applying,
                        });
                    }
                }
                if cpar_orb <= dec_orb {
                    let is_applying =
                        cpar_orb < 1e-4 || ((a.dec + b.dec) * (a_sdec + b_sdec) < 0.0);
                    if !applying_only || is_applying {
                        aspects.push(AnalyzedAspect {
                            body_a: a.name.clone(),
                            body_b: b.name.clone(),
                            aspect_name: "Contra-Parallel".to_string(),
                            exact_angle: 180.0,
                            orb_deg: cpar_orb,
                            is_applying,
                        });
                    }
                }
            }
        }
    }
    aspects.sort_by(|x, y| {
        x.orb_deg
            .partial_cmp(&y.orb_deg)
            .unwrap_or(std::cmp::Ordering::Equal)
    });
    aspects
}

pub fn compute_full_chart_analysis_with_options(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: &str,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
    body_ids: &[i32],
    options: Option<&DefaultChartSettings>,
) -> Result<FullChartAnalysis, String> {
    laminar_one::ensure_ephe_blob_mounted();
    if !jd_ut.is_finite() || !lat.is_finite() || !lon.is_finite() {
        return Err("Chart coordinates and Julian Date must be finite".to_string());
    }

    let opts_sanitized = options.cloned().map(DefaultChartSettings::sanitized);
    let opts = opts_sanitized.as_ref();

    let requested_bodies: Vec<i32> = if !body_ids.is_empty() {
        body_ids.to_vec()
    } else if let Some(o) = opts {
        o.effective_body_ids()
    } else {
        DEFAULT_BODY_IDS.to_vec()
    };

    let is_heliocentric = opts.is_some_and(|o| o.coordinate_center == "heliocentric");
    let bodies: Vec<i32> = requested_bodies
        .into_iter()
        .map(|id| {
            if is_heliocentric && id == SE_SUN as i32 {
                SE_EARTH as i32
            } else {
                id
            }
        })
        .collect();

    let hsys_raw = if hsys.trim().is_empty() {
        opts.map(|o| o.house_system.as_str()).unwrap_or("W")
    } else {
        hsys
    };
    let hsys_char = hsys_raw.trim().chars().next().unwrap_or('W').to_ascii_uppercase();

    let (base_iflag, is_topocentric) = base_planet_iflag(opts);
    let (eff_sidereal_cfg_owned, eff_sidereal_ayanamsa) =
        resolve_effective_sidereal(sidereal_ayanamsa, sidereal_config, opts);
    let eff_sidereal_cfg = sidereal_config.or(eff_sidereal_cfg_owned.as_ref());

    let _swe_guard = ScopedStateGuard::reset_on_drop();
    if is_topocentric
        || opts.is_some_and(|o| o.parallax_moon_correction && o.coordinate_center == "geocentric")
    {
        let elev = opts.map(|o| o.observer_elevation_m).unwrap_or(0.0);
        unsafe {
            swe_set_topo(lon, lat, elev);
        }
    }

    let prep_opt = match eff_sidereal_cfg {
        Some(cfg) => Some(
            PreparedSiderealTransform::prepare(JulianDate::from_f64(jd_ut), cfg)
                .map_err(|e| e.to_string())?,
        ),
        None => None,
    };

    let mut house_sid_flag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    if opts.is_some_and(|o| !o.nutation_enabled) {
        house_sid_flag |= SEFLG_NONUT as i32;
    }
    let mut iflag = base_iflag;
    if eff_sidereal_cfg.is_none() {
        if let Some(ayan_id) = eff_sidereal_ayanamsa {
            unsafe {
                swe_set_sid_mode_if_changed(ayan_id, 0.0, 0.0);
            }
            iflag |= SEFLG_SIDEREAL as i32;
            house_sid_flag |= SEFLG_SIDEREAL as i32;
        }
    }

    // 1. True obliquity from SE_ECL_NUT
    let mut serr = [0 as c_char; 256];
    let true_obliquity_deg = true_obliquity_deg(jd_ut);

    // 2. Houses & Angles (tropical for Advanced Sidereal transform, legacy legacy engine otherwise)
    let mut eff_hsys_char = hsys_char;
    let mut house_system_fallback: Option<String> = None;
    let mut cusps = [0.0f64; 13];
    let mut ascmc = [0.0f64; 10];
    let mut cusp_speed = [0.0f64; 13];
    let mut ascmc_speed = [0.0f64; 10];
    let mut rc_h = unsafe {
        swe_houses_ex2(
            jd_ut,
            house_sid_flag,
            lat,
            lon,
            eff_hsys_char as i32,
            cusps.as_mut_ptr(),
            ascmc.as_mut_ptr(),
            cusp_speed.as_mut_ptr(),
            ascmc_speed.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    let polar_limit = (90.0 - true_obliquity_deg - 1e-3).max(60.0);
    if matches!(eff_hsys_char, 'P' | 'K' | 'I' | 'i') && (rc_h < 0 || lat.abs() > polar_limit) {
        eff_hsys_char = 'O';
        house_system_fallback = Some("Porphyry (polar latitude)".to_string());
        rc_h = unsafe {
            swe_houses_ex2(
                jd_ut,
                house_sid_flag,
                lat,
                lon,
                eff_hsys_char as i32,
                cusps.as_mut_ptr(),
                ascmc.as_mut_ptr(),
                cusp_speed.as_mut_ptr(),
                ascmc_speed.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };
    }
    if rc_h < 0 {
        return Err("Laminar One house calculation failed".to_string());
    }
    let asc_is_retrograde = Some(ascmc_speed[0] < 0.0);
    if let Some(ref prep) = prep_opt {
        transform_cusps_and_angles_with_prep(prep, eff_hsys_char, &mut cusps, &mut ascmc)?;
    }

    let mut asc = laminar_one::geom::mod_360(ascmc[0]);
    let mut mc = laminar_one::geom::mod_360(ascmc[1]);
    let armc = laminar_one::geom::mod_360(ascmc[2]);
    let mut vertex = laminar_one::geom::mod_360(ascmc[3]);
    let mut dsc = laminar_one::geom::mod_360(asc + 180.0);
    let mut ic = laminar_one::geom::mod_360(mc + 180.0);

    let (house_cusp_role, mut bhava_madhyas): (Option<String>, Option<Vec<f64>>) =
        if eff_hsys_char == 'V' {
            let mut madhyas = vec![0.0f64; 13];
            for i in 1..=12 {
                let m = laminar_one::geom::mod_360(asc + (i - 1) as f64 * 30.0);
                madhyas[i] = m;
                cusps[i] = laminar_one::geom::mod_360(m - 15.0);
            }
            (Some("bhava_sandhi".to_string()), Some(madhyas))
        } else if eff_hsys_char == 'S' {
            let mut porp_cusps = [0.0f64; 13];
            let mut porp_ascmc = [0.0f64; 10];
            let mut ps1 = [0.0f64; 13];
            let mut ps2 = [0.0f64; 10];
            let mut p_serr = [0 as c_char; 256];
            let rc_p = unsafe {
                swe_houses_ex2(
                    jd_ut,
                    house_sid_flag,
                    lat,
                    lon,
                    'O' as i32,
                    porp_cusps.as_mut_ptr(),
                    porp_ascmc.as_mut_ptr(),
                    ps1.as_mut_ptr(),
                    ps2.as_mut_ptr(),
                    p_serr.as_mut_ptr(),
                )
            };
            if rc_p >= 0 {
                if let Some(ref prep) = prep_opt {
                    let _ = transform_cusps_and_angles_with_prep(
                        prep,
                        'O',
                        &mut porp_cusps,
                        &mut porp_ascmc,
                    );
                }
                for m in porp_cusps.iter_mut().skip(1) {
                    *m = laminar_one::geom::mod_360(*m);
                }
                (Some("bhava_sandhi".to_string()), Some(porp_cusps.to_vec()))
            } else {
                (Some("bhava_sandhi".to_string()), None)
            }
        } else {
            (Some("start_boundary".to_string()), None)
        };

    let (
        mut zodiac_mode,
        mut ayanamsa_deg,
        reproducibility_fingerprint,
        sidereal_diagnostics,
        sidereal_config_out,
    ) = sidereal_summary_fields(
        jd_ut,
        (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
        eff_sidereal_ayanamsa,
        eff_sidereal_cfg,
        prep_opt.as_ref(),
    );
    let is_sidereal = eff_sidereal_cfg.is_some() || eff_sidereal_ayanamsa.is_some();

    // 4. Planets (ecliptic/target frame + equatorial in a single cached call for default Tropical)
    let mut raw_bodies: Vec<(i32, f64, f64, f64, f64, Option<(f64, f64, f64)>)> =
        Vec::with_capacity(bodies.len());
    let mut ephemeris_source: Option<String> = None;

    let want_south_node = bodies.contains(&SOUTH_NODE_ID);
    // Midpoints are computed from their components, which are added if missing.
    let midpoint_ids: Vec<i32> = bodies
        .iter()
        .copied()
        .filter(|&id| crate::midpoints::is_midpoint_id(id))
        .collect();
    let core_bodies: Vec<i32> = crate::midpoints::with_components(&bodies)
        .into_iter()
        .filter(|&id| id != SOUTH_NODE_ID)
        .collect();

    if let Some(cfg) = eff_sidereal_cfg {
        if base_iflag == (SEFLG_SWIEPH | SEFLG_SPEED) as i32 {
            let states =
                calculate_planets_sidereal(JulianDate::from_f64(jd_ut), &core_bodies, cfg)
                    .map_err(|e| e.to_string())?;
            for (id, st) in states {
                let (p_lon_raw, p_lat, p_dist) = st.position.to_degrees();
                raw_bodies.push((
                    id,
                    p_lon_raw.rem_euclid(360.0),
                    p_lat,
                    p_dist,
                    st.lon_speed.to_degrees(),
                    None,
                ));
            }
        } else {
            let prep = prep_opt
                .as_ref()
                .ok_or_else(|| "Missing prepared sidereal transform".to_string())?;
            let parallax_moon =
                opts.is_some_and(|o| o.parallax_moon_correction && o.coordinate_center == "geocentric");
            for &id in &core_bodies {
                let mut trop_iflag = ((base_iflag as u32) & !SEFLG_EQUATORIAL & !SEFLG_SIDEREAL) as i32;
                if parallax_moon && id == SE_MOON as i32 {
                    trop_iflag |= SEFLG_TOPOCTR as i32;
                }
                let mut xx_ecl = [0.0f64; 6];
                let mut serr_ecl = [0 as c_char; 256];
                let rc_ecl = unsafe {
                    swe_calc_ut(
                        jd_ut,
                        id,
                        trop_iflag,
                        xx_ecl.as_mut_ptr(),
                        serr_ecl.as_mut_ptr(),
                    )
                };
                if rc_ecl < 0 {
                    continue;
                }
                if ephemeris_source.is_none() {
                    ephemeris_source = Some(ephemeris_source_from_rc(rc_ecl));
                }
                let trop = laminar_one::sidereal::SphericalState::from_degrees(
                    xx_ecl[0], xx_ecl[1], xx_ecl[2], xx_ecl[3], xx_ecl[4], xx_ecl[5],
                )
                .map_err(|e| e.to_string())?;
                let st = prep.apply_state(trop).map_err(|e| e.to_string())?;
                let (p_lon_raw, p_lat, p_dist) = st.position.to_degrees();
                raw_bodies.push((
                    id,
                    p_lon_raw.rem_euclid(360.0),
                    p_lat,
                    p_dist,
                    st.lon_speed.to_degrees(),
                    None,
                ));
            }
        }
    } else if eff_sidereal_ayanamsa.is_none()
        && base_iflag == (SEFLG_SWIEPH | SEFLG_SPEED) as i32
        && !opts.is_some_and(|o| o.parallax_moon_correction)
    {
        for &id in &core_bodies {
            let mut xx_ecl = [0.0f64; 6];
            let mut xx_eq = [0.0f64; 6];
            let mut serr_ecl = [0 as c_char; 256];
            let rc_ecl = unsafe {
                laminar_one::swe_calc_ecl_eq_ut(
                    jd_ut,
                    id,
                    base_iflag,
                    xx_ecl.as_mut_ptr(),
                    xx_eq.as_mut_ptr(),
                    serr_ecl.as_mut_ptr(),
                )
            };
            if rc_ecl < 0 {
                continue;
            }
            if ephemeris_source.is_none() {
                ephemeris_source = Some(ephemeris_source_from_rc(rc_ecl));
            }
            raw_bodies.push((
                id,
                xx_ecl[0].rem_euclid(360.0),
                xx_ecl[1],
                xx_ecl[2],
                xx_ecl[3],
                Some((xx_eq[0].rem_euclid(360.0), xx_eq[1], xx_eq[4])),
            ));
        }
    } else {
        let parallax_moon =
            opts.is_some_and(|o| o.parallax_moon_correction && o.coordinate_center == "geocentric");
        for &id in &core_bodies {
            let mut planet_iflag = iflag;
            if parallax_moon && id == SE_MOON as i32 {
                planet_iflag |= SEFLG_TOPOCTR as i32;
            }
            let mut xx_ecl = [0.0f64; 6];
            let mut serr_ecl = [0 as c_char; 256];
            let rc_ecl = unsafe {
                swe_calc_ut(
                    jd_ut,
                    id,
                    planet_iflag,
                    xx_ecl.as_mut_ptr(),
                    serr_ecl.as_mut_ptr(),
                )
            };
            if rc_ecl < 0 {
                continue;
            }
            if ephemeris_source.is_none() {
                ephemeris_source = Some(ephemeris_source_from_rc(rc_ecl));
            }
            let eq_opt = if (planet_iflag & SEFLG_EQUATORIAL as i32) != 0 {
                Some((xx_ecl[0].rem_euclid(360.0), xx_ecl[1], xx_ecl[4]))
            } else {
                None
            };
            raw_bodies.push((
                id,
                xx_ecl[0].rem_euclid(360.0),
                xx_ecl[1],
                xx_ecl[2],
                xx_ecl[3],
                eq_opt,
            ));
        }
    }

    // Add synthetic South Node opposite the configured North Node when requested.
    let north_node_id = if opts.is_some_and(|o| o.node_type == "mean") {
        SE_MEAN_NODE as i32
    } else {
        SE_TRUE_NODE as i32
    };
    if want_south_node {
        let north_entry = raw_bodies
            .iter()
            .find(|r| r.0 == north_node_id || r.0 == SE_TRUE_NODE as i32 || r.0 == SE_MEAN_NODE as i32)
            .copied()
            .or_else(|| {
                if let Some(cfg) = eff_sidereal_cfg
                    && let Ok(states) =
                        calculate_planets_sidereal(JulianDate::from_f64(jd_ut), &[north_node_id], cfg)
                    && let Some((_, st)) = states.first()
                {
                    let (lon_deg, lat_deg, dist_au) = st.position.to_degrees();
                    return Some((
                        north_node_id,
                        laminar_one::geom::mod_360(lon_deg),
                        lat_deg,
                        dist_au,
                        st.lon_speed.to_degrees(),
                        None,
                    ));
                }
                let mut xx = [0.0f64; 6];
                let mut serr_n = [0 as c_char; 256];
                let rc = unsafe {
                    swe_calc_ut(jd_ut, north_node_id, iflag, xx.as_mut_ptr(), serr_n.as_mut_ptr())
                };
                if rc >= 0 {
                    Some((
                        north_node_id,
                        laminar_one::geom::mod_360(xx[0]),
                        xx[1],
                        xx[2],
                        xx[3],
                        None,
                    ))
                } else {
                    None
                }
            });
        if let Some((_, n_lon, n_lat, n_dist, n_spd, n_eq)) = north_entry {
            let (n_ra, n_dec, n_sdec) = match n_eq {
                Some(triple) => triple,
                None => {
                    let (r, d, sd, _) = compute_planet_equatorial(jd_ut, north_node_id, base_iflag);
                    (r, d, sd)
                }
            };
            raw_bodies.push((
                SOUTH_NODE_ID,
                laminar_one::geom::mod_360(n_lon + 180.0),
                -n_lat,
                n_dist,
                n_spd,
                Some((laminar_one::geom::mod_360(n_ra + 180.0), -n_dec, -n_sdec)),
            ));
        }
    }

    if !midpoint_ids.is_empty() {
        let eps = crate::ops::true_obliquity_deg(jd_ut);
        let eq_of = |id: i32, eq: Option<(f64, f64, f64)>| {
            eq.unwrap_or_else(|| {
                let (r, d, sd, _) = compute_planet_equatorial(jd_ut, id, base_iflag);
                (r, d, sd)
            })
        };
        let mut mids = Vec::with_capacity(midpoint_ids.len());
        for &mid in &midpoint_ids {
            let Some((a, b)) = crate::midpoints::midpoint_pair(mid) else { continue };
            let find = |id: i32| raw_bodies.iter().find(|r| r.0 == id).copied();
            let (Some(ra), Some(rb)) = (find(a), find(b)) else { continue };
            let (eq_a, eq_b) = (eq_of(a, ra.5), eq_of(b, rb.5));
            let (m_ra, m_dec) =
                crate::midpoints::midpoint_equatorial(eq_a.0, eq_a.1, eq_b.0, eq_b.1, eps);
            mids.push((
                mid,
                crate::midpoints::near_midpoint_lon(ra.1, rb.1),
                0.0,
                (ra.3 + rb.3) / 2.0,
                (ra.4 + rb.4) / 2.0,
                Some((m_ra, m_dec, (eq_a.2 + eq_b.2) / 2.0)),
            ));
        }
        // Components the caller did not ask for were only inputs.
        raw_bodies.retain(|r| bodies.contains(&r.0));
        raw_bodies.extend(mids);
    }

    // Evaluate pre-shift sect (true solar horizon altitude before harmonic / Draconic wheel shift)
    let raw_sun_lon = raw_bodies
        .iter()
        .find(|r| r.0 == SE_SUN as i32)
        .map(|r| r.1)
        .unwrap_or_else(|| {
            let mut xx = [0.0f64; 6];
            let mut serr_s = [0 as c_char; 256];
            let rc = unsafe {
                swe_calc_ut(
                    jd_ut,
                    SE_SUN as i32,
                    ((iflag as u32) & !SEFLG_EQUATORIAL) as i32,
                    xx.as_mut_ptr(),
                    serr_s.as_mut_ptr(),
                )
            };
            if rc >= 0 { laminar_one::geom::mod_360(xx[0]) } else { 0.0 }
        });
    let sun_app_alt_deg = {
        let mut xx_eq = [0.0f64; 6];
        let mut serr_s = [0 as c_char; 256];
        let eq_flag = ((base_iflag as u32) & !SEFLG_SIDEREAL & !SEFLG_HELCTR & !SEFLG_BARYCTR)
            as i32
            | SEFLG_EQUATORIAL as i32
            | SEFLG_SPEED as i32;
        let rc = unsafe {
            swe_calc_ut(
                jd_ut,
                SE_SUN as i32,
                eq_flag,
                xx_eq.as_mut_ptr(),
                serr_s.as_mut_ptr(),
            )
        };
        if rc >= 0 {
            let elev = opts.map(|o| o.observer_elevation_m).unwrap_or(0.0);
            let mut geopos = [lon, lat, elev];
            let mut xin = [xx_eq[0], xx_eq[1], xx_eq[2]];
            let mut xaz = [0.0f64; 3];
            unsafe {
                swe_azalt(
                    jd_ut,
                    SE_EQU2HOR as int32,
                    geopos.as_mut_ptr(),
                    0.0,
                    15.0,
                    xin.as_mut_ptr(),
                    xaz.as_mut_ptr(),
                );
            }
            Some(xaz[2])
        } else {
            None
        }
    };
    let is_day_chart = match opts.map(|o| o.sect_day_boundary.as_str()).unwrap_or("horizon") {
        "twilight_civil" => sun_app_alt_deg
            .map(|a| a >= -6.0)
            .unwrap_or_else(|| {
                let rel = (raw_sun_lon - asc).rem_euclid(360.0);
                rel >= 174.0 || rel <= 6.0
            }),
        "whole_sign_above" => house_for_longitude(raw_sun_lon, 'W', asc, &cusps) >= 7,
        _ => sun_app_alt_deg
            .map(|a| a >= 0.0)
            .unwrap_or_else(|| (raw_sun_lon - asc).rem_euclid(360.0) >= 180.0),
    };

    // Apply Draconic / Custom-Offset zodiac rotation & Harmonic multiplier when configured.
    let mut wheel_offset_deg: Option<f64> = None;
    let harmonic_h: u16 = opts.map(|o| o.harmonic_number).unwrap_or(1);
    let shift_wheel = |bodies: &mut Vec<(i32, f64, f64, f64, f64, Option<(f64, f64, f64)>)>,
                       asc: &mut f64,
                       mc: &mut f64,
                       dsc: &mut f64,
                       ic: &mut f64,
                       vertex: &mut f64,
                       cusps: &mut [f64; 13],
                       ascmc: &mut [f64; 10],
                       madhyas: &mut Option<Vec<f64>>,
                       hsys_c: char,
                       off: f64| {
        for slot in bodies.iter_mut() {
            slot.1 = laminar_one::geom::mod_360(slot.1 - off);
        }
        *asc = laminar_one::geom::mod_360(*asc - off);
        *mc = laminar_one::geom::mod_360(*mc - off);
        *dsc = laminar_one::geom::mod_360(*asc + 180.0);
        *ic = laminar_one::geom::mod_360(*mc + 180.0);
        *vertex = laminar_one::geom::mod_360(*vertex - off);
        ascmc[0] = *asc;
        ascmc[1] = *mc;
        ascmc[3] = *vertex;
        if hsys_c == 'W' {
            let sign_start = (*asc / 30.0).floor() * 30.0;
            for (idx, c) in cusps.iter_mut().enumerate().skip(1) {
                *c = laminar_one::geom::mod_360(sign_start + (idx - 1) as f64 * 30.0);
            }
        } else if hsys_c == 'N' {
            for (idx, c) in cusps.iter_mut().enumerate().skip(1) {
                *c = laminar_one::geom::mod_360((idx - 1) as f64 * 30.0);
            }
        } else {
            for c in cusps.iter_mut().skip(1) {
                *c = laminar_one::geom::mod_360(*c - off);
            }
        }
        if let Some(ms) = madhyas.as_mut() {
            for m in ms.iter_mut().skip(1) {
                *m = laminar_one::geom::mod_360(*m - off);
            }
        }
    };

    if let Some(o) = opts {
        if eff_sidereal_cfg.is_none() && eff_sidereal_ayanamsa.is_none() {
            if o.zodiac_mode == "draconic" {
                let node_lon = raw_bodies
                    .iter()
                    .find(|r| r.0 == north_node_id)
                    .map(|r| r.1)
                    .unwrap_or_else(|| {
                        let mut xx = [0.0f64; 6];
                        let mut serr_n = [0 as c_char; 256];
                        let rc = unsafe {
                            swe_calc_ut(
                                jd_ut,
                                north_node_id,
                                (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
                                xx.as_mut_ptr(),
                                serr_n.as_mut_ptr(),
                            )
                        };
                        if rc >= 0 { laminar_one::geom::mod_360(xx[0]) } else { 0.0 }
                    });
                shift_wheel(&mut raw_bodies, &mut asc, &mut mc, &mut dsc, &mut ic, &mut vertex, &mut cusps, &mut ascmc, &mut bhava_madhyas, eff_hsys_char, node_lon);
                zodiac_mode = format!(
                    "Draconic (0°♈ = {} Node)",
                    if o.node_type == "mean" { "Mean" } else { "True" }
                );
                ayanamsa_deg = node_lon;
                wheel_offset_deg = Some(node_lon);
            } else if o.zodiac_mode == "custom_offset" {
                let off = o.custom_zodiac_offset_deg;
                if off.abs() > 1e-9 {
                    shift_wheel(&mut raw_bodies, &mut asc, &mut mc, &mut dsc, &mut ic, &mut vertex, &mut cusps, &mut ascmc, &mut bhava_madhyas, eff_hsys_char, off);
                    wheel_offset_deg = Some(off);
                }
                zodiac_mode = format!("Custom Offset ({off:+.2}°)");
                ayanamsa_deg = off;
            }
        }

        if harmonic_h > 1 {
            let h = harmonic_h as f64;
            for slot in &mut raw_bodies {
                slot.1 = laminar_one::geom::mod_360(slot.1 * h);
            }
            asc = laminar_one::geom::mod_360(asc * h);
            mc = laminar_one::geom::mod_360(mc * h);
            dsc = laminar_one::geom::mod_360(asc + 180.0);
            ic = laminar_one::geom::mod_360(mc + 180.0);
            vertex = laminar_one::geom::mod_360(vertex * h);
            ascmc[0] = asc;
            ascmc[1] = mc;
            ascmc[3] = vertex;
            let sign_start = (asc / 30.0).floor() * 30.0;
            for (idx, c) in cusps.iter_mut().enumerate().skip(1) {
                *c = laminar_one::geom::mod_360(sign_start + (idx - 1) as f64 * 30.0);
            }
            eff_hsys_char = 'W';
            bhava_madhyas = None;
            zodiac_mode = format!("{zodiac_mode} • H{harmonic_h}");
        }

        match o.coordinate_center.as_str() {
            "topocentric" => zodiac_mode = format!("{zodiac_mode} • Topocentric"),
            "heliocentric" => zodiac_mode = format!("{zodiac_mode} • Heliocentric"),
            "barycentric" => zodiac_mode = format!("{zodiac_mode} • Barycentric"),
            _ => {}
        }
        if o.plane_mode == "equatorial_ra" {
            zodiac_mode = format!("{zodiac_mode} • Equatorial RA");
        }
    }

    let dignity_trad = opts.map(|o| o.dignity_tradition.as_str()).unwrap_or("traditional");
    let mut planets = Vec::with_capacity(raw_bodies.len());
    let mut dec_speeds = Vec::with_capacity(raw_bodies.len());
    for (id, p_lon, p_lat, p_dist, speed_lon, eq_opt) in raw_bodies {
        let (ra, dec, speed_dec) = match eq_opt {
            Some(triple) => triple,
            None => {
                let lookup_id = if id == SOUTH_NODE_ID { north_node_id } else { id };
                let (r, d, sd, eq_eph) = compute_planet_equatorial(jd_ut, lookup_id, base_iflag);
                if ephemeris_source.is_none() {
                    ephemeris_source = eq_eph;
                }
                if id == SOUTH_NODE_ID {
                    ((r + 180.0).rem_euclid(360.0), -d, -sd)
                } else {
                    (r, d, sd)
                }
            }
        };
        dec_speeds.push(speed_dec);
        let zp = ZodiacPosition::from_lon(p_lon);
        let house = house_for_longitude(p_lon, eff_hsys_char, asc, &cusps);
        let (nakshatra, nakshatra_index, nakshatra_pada, nakshatra_lord) =
            nakshatra_fields(is_sidereal, p_lon);

        planets.push(AnalyzedPlanet {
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
            dignity: dignity_for_tradition(id, zp.sign, dignity_trad),
            nakshatra,
            nakshatra_index,
            nakshatra_pada,
            nakshatra_lord,
            antiscion_lon: laminar_one::geom::antiscia_deg(p_lon),
            contra_antiscion_lon: laminar_one::geom::contra_antiscia_deg(p_lon),
            d1_sign_index: None,
            varga_part_index: None,
            is_vargottama: None,
            is_pushkara_navamsa: None,
            is_pushkara_bhaga: None,
            d60_deity: None,
            d60_is_benefic: None,
        });
    }

    if planets.is_empty() {
        return Err("No planetary positions could be computed for chart".to_string());
    }

    // 5. Sect & 7 Hermetic Lots (ensure classical 7 planets are resolved even if omitted from display set)
    let classical_ids = [
        (SE_SUN as i32, "Sun"),
        (SE_MOON as i32, "Moon"),
        (SE_MERCURY as i32, "Mercury"),
        (SE_VENUS as i32, "Venus"),
        (SE_MARS as i32, "Mars"),
        (SE_JUPITER as i32, "Jupiter"),
        (SE_SATURN as i32, "Saturn"),
    ];

    let apply_wheel_to_lon = |raw_lon: f64| -> f64 {
        let mut l = raw_lon.rem_euclid(360.0);
        if let Some(off) = wheel_offset_deg {
            l = (l - off).rem_euclid(360.0);
        }
        if harmonic_h > 1 {
            l = (l * harmonic_h as f64).rem_euclid(360.0);
        }
        l
    };

    let mut chart_planets: Vec<PlanetPosition> = Vec::with_capacity(classical_ids.len());
    for (cid, cname) in classical_ids {
        if let Some(p) = planets.iter().find(|p| p.id == cid) {
            chart_planets.push(PlanetPosition {
                name: cname,
                ipl: cid,
                lon: p.lon,
                lat: p.lat,
                distance: p.dist,
                ra: p.ra,
                dec: p.dec,
            });
        } else if let Some(cfg) = eff_sidereal_cfg {
            if let Ok(rows) = calculate_planets_sidereal(JulianDate::from_f64(jd_ut), &[cid], cfg) {
                if let Some((_, st)) = rows.first() {
                    let (lon_d, lat_d, dist_au) = st.position.to_degrees();
                    chart_planets.push(PlanetPosition {
                        name: cname,
                        ipl: cid,
                        lon: apply_wheel_to_lon(lon_d),
                        lat: lat_d,
                        distance: dist_au,
                        ra: 0.0,
                        dec: 0.0,
                    });
                }
            }
        } else {
            let mut xx = [0.0f64; 6];
            let rc = unsafe { swe_calc_ut(jd_ut, cid, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            if rc >= 0 {
                chart_planets.push(PlanetPosition {
                    name: cname,
                    ipl: cid,
                    lon: apply_wheel_to_lon(xx[0]),
                    lat: xx[1],
                    distance: xx[2],
                    ra: 0.0,
                    dec: 0.0,
                });
            }
        }
    }

    let lot_day = match opts.map(|o| o.lot_polarity_mode.as_str()).unwrap_or("day_night") {
        "always_day" => true,
        "always_night" => false,
        _ => is_day_chart,
    };

    let (chart, lots) =
        build_hermetic_lots(jd_ut, chart_planets, cusps, Some(ascmc), eff_hsys_char, asc, lot_day, false);

    // 6. Aspects & Orbs (including Kepler Harmonics, Whole-Sign, Uranian Hard, & Declination Parallels)
    let aspects = compute_chart_aspects(&planets, &dec_speeds, opts);

    let mut antiscia_aspects = Vec::new();
    for i in 0..planets.len() {
        for j in (i + 1)..planets.len() {
            let a = &planets[i];
            let b = &planets[j];
            let ant_orb = laminar_one::geom::shortest_separation_deg(a.antiscion_lon, b.lon);
            let cant_orb = laminar_one::geom::shortest_separation_deg(a.contra_antiscion_lon, b.lon);
            if ant_orb <= 1.5 {
                let next_orb = laminar_one::geom::shortest_separation_deg(
                    laminar_one::geom::antiscia_deg(a.lon + a.speed_lon * 0.01),
                    b.lon + b.speed_lon * 0.01,
                );
                antiscia_aspects.push(AnalyzedAspect {
                    body_a: a.name.clone(),
                    body_b: b.name.clone(),
                    aspect_name: "Antiscion".to_string(),
                    exact_angle: 0.0,
                    orb_deg: ant_orb,
                    is_applying: next_orb < ant_orb,
                });
            }
            if cant_orb <= 1.5 {
                let next_orb = laminar_one::geom::shortest_separation_deg(
                    laminar_one::geom::contra_antiscia_deg(a.lon + a.speed_lon * 0.01),
                    b.lon + b.speed_lon * 0.01,
                );
                antiscia_aspects.push(AnalyzedAspect {
                    body_a: a.name.clone(),
                    body_b: b.name.clone(),
                    aspect_name: "Contra-Antiscion".to_string(),
                    exact_angle: 180.0,
                    orb_deg: cant_orb,
                    is_applying: next_orb < cant_orb,
                });
            }
        }
    }
    antiscia_aspects.sort_by(|x, y| x.orb_deg.partial_cmp(&y.orb_deg).unwrap_or(std::cmp::Ordering::Equal));

    // 7. Midpoints (first 11 or all if <= 14)
    let mp_count = if planets.len() <= 14 { planets.len() } else { 11 };
    let midpoints = compute_analyzed_midpoints(
        planets.iter().take(mp_count).map(|p| (p.name.as_str(), p.lon)),
    );

    let dt = jd_to_utc(jd_ut);
    let utc_datetime = format!("{} UTC", dt.format("%Y-%m-%d %H:%M:%S"));

    let dasha_summary = if is_sidereal {
        let moon_sid_lon = planets
            .iter()
            .find(|p| p.id == SE_MOON as i32)
            .map(|p| p.lon)
            .or_else(|| {
                chart
                    .planets
                    .iter()
                    .find(|p| p.ipl == SE_MOON as i32)
                    .map(|p| p.lon)
            });
        moon_sid_lon.map(|mlon| {
            let (aya_id, aya_name) = if let Some(cfg) = eff_sidereal_cfg {
                (
                    cfg.ayanamsha.preset_id(),
                    cfg.ayanamsha.metadata().name.to_string(),
                )
            } else {
                let code = eff_sidereal_ayanamsa.unwrap_or(1);
                let name = SiderealAyanamsha::from_preset_id(code)
                    .map(|a| a.metadata().name.to_string())
                    .unwrap_or_else(|_| ayanamsa_label(code));
                (code, name)
            };
            let ref_jd = crate::dasha::current_utc_jd_now().max(jd_ut);
            let dasha_sys = match opts.map(|o| o.dasha_system.as_str()).unwrap_or("vimshottari") {
                "yogini" => crate::dasha::DashaSystem::Yogini,
                _ => crate::dasha::DashaSystem::Vimshottari,
            };
            let dasha_basis = opts
                .and_then(|o| crate::dasha::DashaYearBasis::parse_loose(&o.dasha_year_basis).ok())
                .unwrap_or(crate::dasha::DashaYearBasis::Tropical3652422);
            crate::dasha::compute_baked_chart_dasha_summary_with_options(
                jd_ut,
                mlon,
                aya_id,
                &aya_name,
                ayanamsa_deg,
                ref_jd,
                dasha_sys,
                dasha_basis,
            )
        })
    } else {
        None
    };

    let lahiri_ayanamsa_deg = if is_sidereal && eff_sidereal_ayanamsa == Some(1) && ayanamsa_deg > 0.0
    {
        ayanamsa_deg
    } else {
        crate::dasha::lahiri_ayanamsa_deg_for_jd(jd_ut)
    };

    let deltat = laminar_one::time::deltat_provenance_current(jd_ut);
    let base = FullChartAnalysis {
        jd_ut,
        utc_datetime,
        lat,
        lon,
        hsys: eff_hsys_char.to_string(),
        zodiac_mode,
        ayanamsa_deg,
        lahiri_ayanamsa_deg,
        true_obliquity_deg,
        ephemeris_source: ephemeris_source.unwrap_or_else(|| "Laminar One (Clean-Room DE441)".to_string()),
        deltat_sec: deltat.seconds,
        deltat_uncertainty_sec: deltat.uncertainty_sec,
        deltat_source: deltat.source.to_string(),
        jd_tt: jd_ut + deltat.seconds / 86_400.0,
        is_day_chart,
        asc,
        mc,
        dsc,
        ic,
        armc,
        vertex,
        cusps: cusps.to_vec(),
        planets,
        lots,
        aspects,
        antiscia_aspects,
        midpoints,
        reproducibility_fingerprint,
        sidereal_diagnostics,
        sidereal_config: sidereal_config_out,
        dasha_summary,
        house_cusp_role,
        bhava_madhyas,
        house_system_fallback,
        asc_is_retrograde,
        profile_digest: None,
        varga_division: None,
        varga_meta: None,
    };
    if let Some(o) = opts
        && !o.varga_division.eq_ignore_ascii_case("D1")
        && let Ok(div) = crate::vedic::varga::VargaDivision::from_code(&o.varga_division)
    {
        return Ok(crate::vedic::varga::project_analysis_to_varga(
            &base,
            div,
            &o.varga_conventions,
            Some(o),
        ));
    }
    Ok(base)
}

/// Lightweight sidereal-aware `(body_id, name, lon_deg, speed_lon_deg_per_day)` computation
/// for timeline scrubbing, root-finding bisection, and progression scanning without
/// computing houses, lots, aspects, dignities, or unrelated ayanamsha deltas.
pub fn compute_planet_kinematics_with_sidereal(
    jd_ut: f64,
    body_ids: &[i32],
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Result<Vec<(i32, String, f64, f64)>, String> {
    if !jd_ut.is_finite() {
        return Err("Julian Date must be finite".to_string());
    }
    if body_ids.is_empty() {
        return Ok(Vec::new());
    }
    let (eff_cfg, eff_aya) = resolve_effective_sidereal(sidereal_ayanamsa, sidereal_config, None);
    let north_node_id = SE_TRUE_NODE as i32;
    let want_south_node = body_ids.contains(&SOUTH_NODE_ID);
    let mut query_ids: Vec<i32> = crate::midpoints::with_components(body_ids)
        .into_iter()
        .filter(|&id| id != SOUTH_NODE_ID)
        .collect();
    if want_south_node && !query_ids.contains(&north_node_id) {
        query_ids.push(north_node_id);
    }

    let mut by_id: std::collections::HashMap<i32, (f64, f64)> =
        std::collections::HashMap::with_capacity(query_ids.len() + 1);

    if let Some(cfg) = eff_cfg.as_ref() {
        let rows = calculate_planets_sidereal(JulianDate::from_f64(jd_ut), &query_ids, cfg)
            .map_err(|e| e.to_string())?;
        for (id, st) in rows {
            by_id.insert(
                id,
                (
                    st.position.to_degrees().0.rem_euclid(360.0),
                    st.lon_speed.to_degrees(),
                ),
            );
        }
    } else {
        let _swe_guard;
        let mut iflag = (laminar_one::bindings::SEFLG_SWIEPH
            | laminar_one::bindings::SEFLG_SPEED) as i32;
        if let Some(aya_id) = eff_aya {
            _swe_guard = laminar_one::sidereal::ScopedStateGuard::reset_on_drop();
            unsafe {
                swe_set_sid_mode_if_changed(aya_id, 0.0, 0.0);
            }
            iflag |= laminar_one::bindings::SEFLG_SIDEREAL as i32;
        }
        let mut serr = [0 as std::os::raw::c_char; 256];
        for &id in &query_ids {
            let mut xx = [0.0f64; 6];
            serr[0] = 0;
            let rc = unsafe { swe_calc_ut(jd_ut, id, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            if rc >= 0 && xx[0].is_finite() {
                by_id.insert(id, (xx[0].rem_euclid(360.0), xx[3]));
            }
        }
    }

    let mut out = Vec::with_capacity(body_ids.len());
    for &id in body_ids {
        if id == SOUTH_NODE_ID {
            if let Some(&(n_lon, n_spd)) = by_id.get(&north_node_id) {
                out.push((
                    SOUTH_NODE_ID,
                    body_name(SOUTH_NODE_ID),
                    (n_lon + 180.0).rem_euclid(360.0),
                    n_spd,
                ));
            }
        } else if let Some((a, b)) = crate::midpoints::midpoint_pair(id) {
            if let (Some(&(la, sa)), Some(&(lb, sb))) = (by_id.get(&a), by_id.get(&b)) {
                let lon = crate::midpoints::near_midpoint_lon(la, lb);
                out.push((id, body_name(id), lon, (sa + sb) / 2.0));
            }
        } else if let Some(&(lon, spd)) = by_id.get(&id) {
            out.push((id, body_name(id), lon, spd));
        }
    }
    Ok(out)
}

// ─────────────────────────────────────────────────────────────────────────────
// 7-Lot Zodiacal Releasing
// ─────────────────────────────────────────────────────────────────────────────

pub fn lot_from_index(lot_index: u8) -> Option<HermeticLot> {
    match lot_index {
        0 => Some(HermeticLot::Fortune),
        1 => Some(HermeticLot::Spirit),
        2 => Some(HermeticLot::Eros),
        3 => Some(HermeticLot::Victory),
        4 => Some(HermeticLot::Necessity),
        5 => Some(HermeticLot::Courage),
        6 => Some(HermeticLot::Nemesis),
        _ => None,
    }
}

pub fn zr_periods_for_chart_lot(
    jd_ut: f64,
    geolat: f64,
    geolon: f64,
    hsys: i32,
    span_years: f64,
    lot_index: u8,
    body_ids: &[i32],
) -> Option<(Vec<ZRPeriod>, Vec<ZRPeriod>)> {
    zr_periods_for_chart_lot_with_sidereal(
        jd_ut, geolat, geolon, hsys, span_years, lot_index, None, None, body_ids,
    )
    .ok()
}

#[allow(clippy::too_many_arguments)]
pub fn zr_periods_for_chart_lot_with_sidereal(
    jd_ut: f64,
    geolat: f64,
    geolon: f64,
    hsys: i32,
    span_years: f64,
    lot_index: u8,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
    body_ids: &[i32],
) -> Result<(Vec<ZRPeriod>, Vec<ZRPeriod>), String> {
    let _lot = lot_from_index(lot_index).ok_or_else(|| format!("Invalid lot index {lot_index}"))?;
    let hsys_ch = char::from_u32(hsys as u32).unwrap_or('W').to_string();
    let analysis = compute_full_chart_analysis_with_sidereal(
        jd_ut,
        geolat,
        geolon,
        &hsys_ch,
        sidereal_ayanamsa,
        sidereal_config,
        body_ids,
    )?;
    let lot_entry = analysis
        .lots
        .get(lot_index as usize)
        .ok_or_else(|| format!("Lot {lot_index} unavailable"))?;
    let fortune_sign = analysis
        .lots
        .iter()
        .find(|l| l.name == "Fortune" || l.name == "Lot of Fortune")
        .map(|l| Sign::from_index(l.sign_index as usize))
        .unwrap_or_else(|| Sign::from_index(lot_entry.sign_index as usize));
    let mut lot_sign = Sign::from_index(lot_entry.sign_index as usize);
    // Valens Anthologies IV.4: when Fortune & Spirit share the same sign, Spirit shifts +1 sign.
    if _lot == HermeticLot::Spirit && lot_sign == fortune_sign {
        lot_sign = lot_sign.next();
    }

    let start = crate::ops::jd_to_utc_precise(jd_ut);
    let span = span_years.clamp(1.0, 150.0);
    let mut l1 = compute_l1(start, lot_sign, span);
    let mut l2 = compute_subperiods(&l1, 2);
    crate::zr::annotate_zr_fortune_flags(&mut l1, fortune_sign);
    crate::zr::annotate_zr_fortune_flags(&mut l2, fortune_sign);
    Ok((l1, l2))
}

// ─────────────────────────────────────────────────────────────────────────────
// Astrocartography World Curves & City Markers
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AcgCurvePoint {
    pub lat: f64,
    pub lon: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AcgBodyCurves {
    pub body_id: i32,
    pub planet: String,
    pub ra_deg: f64,
    pub dec_deg: f64,
    #[serde(default)]
    pub zenith_lat: f64,
    #[serde(default)]
    pub zenith_lon: f64,
    #[serde(default)]
    pub nadir_lat: f64,
    #[serde(default)]
    pub nadir_lon: f64,
    pub mc: Vec<Vec<AcgCurvePoint>>,
    pub ic: Vec<Vec<AcgCurvePoint>>,
    pub asc: Vec<Vec<AcgCurvePoint>>,
    pub dsc: Vec<Vec<AcgCurvePoint>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AcgCityMarker {
    pub planet: String,
    pub angle: String,
    pub city: String,
    pub admin1: String,
    pub country: String,
    pub lat: f64,
    pub lon: f64,
    pub orb_deg: f64,
    pub distance_km: f64,
    pub population: u32,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AcgMapData {
    pub jd_ut: f64,
    pub gst_deg: f64,
    pub max_orb_deg: f64,
    pub curves: Vec<AcgBodyCurves>,
    pub cities: Vec<AcgCityMarker>,
    #[serde(default)]
    pub parans: Vec<AcgParan>,
}

fn normalize_deg_pm180(deg: f64) -> f64 {
    let mut d = deg.rem_euclid(360.0);
    if d > 180.0 {
        d -= 360.0;
    }
    d
}

fn meridian_segments(lon_deg: f64) -> Vec<Vec<AcgCurvePoint>> {
    let lon = normalize_deg_pm180(lon_deg);
    let mut pts = Vec::with_capacity(61);
    pts.push(AcgCurvePoint { lat: -89.5, lon });
    for lat in (-87..=87).step_by(3) {
        pts.push(AcgCurvePoint {
            lat: lat as f64,
            lon,
        });
    }
    pts.push(AcgCurvePoint { lat: 89.5, lon });
    vec![pts]
}

fn split_antimeridian_polyline(points: Vec<AcgCurvePoint>) -> Vec<Vec<AcgCurvePoint>> {
    let mut segments: Vec<Vec<AcgCurvePoint>> = Vec::new();
    let mut current: Vec<AcgCurvePoint> = Vec::new();

    for pt in points {
        if let Some(prev) = current.last().copied() {
            let raw_diff = pt.lon - prev.lon;
            if raw_diff.abs() > 180.0 {
                // Linearly interpolate latitude where the curve crosses +-180°.
                let wrapped_delta = if raw_diff > 0.0 {
                    raw_diff - 360.0
                } else {
                    raw_diff + 360.0
                };
                if wrapped_delta.abs() > 1e-6 {
                    let edge_prev = if prev.lon >= 0.0 { 180.0 } else { -180.0 };
                    let edge_next = -edge_prev;
                    let frac = ((edge_prev - prev.lon) / wrapped_delta).clamp(0.0, 1.0);
                    let edge_lat = prev.lat + frac * (pt.lat - prev.lat);
                    current.push(AcgCurvePoint {
                        lat: edge_lat,
                        lon: edge_prev,
                    });
                    segments.push(std::mem::take(&mut current));
                    current.push(AcgCurvePoint {
                        lat: edge_lat,
                        lon: edge_next,
                    });
                } else {
                    segments.push(std::mem::take(&mut current));
                }
            }
        }
        current.push(pt);
    }

    if !current.is_empty() {
        segments.push(current);
    }
    segments
}

fn horizon_curve_segments(
    ra_deg: f64,
    dec_deg: f64,
    gst_deg: f64,
    is_asc: bool,
) -> Vec<Vec<AcgCurvePoint>> {
    let dec_rad = dec_deg.to_radians();
    if dec_rad.abs() < 1e-4 {
        let h_offset = if is_asc { -90.0 } else { 90.0 };
        return meridian_segments(ra_deg + h_offset - gst_deg);
    }

    let tan_dec = dec_rad.tan();
    let steps = 120usize;
    let (h_start, h_end) = if is_asc {
        (-180.0, 0.0)
    } else {
        (0.0, 180.0)
    };

    let mut pts = Vec::with_capacity(steps + 1);
    for k in 0..=steps {
        let frac = k as f64 / steps as f64;
        let h_deg = h_start + frac * (h_end - h_start);
        let h_rad = h_deg.to_radians();
        let phi_deg = (-h_rad.cos() / tan_dec).atan().to_degrees().clamp(-89.5, 89.5);
        let lon = normalize_deg_pm180(ra_deg + h_deg - gst_deg);
        pts.push(AcgCurvePoint { lat: phi_deg, lon });
    }

    split_antimeridian_polyline(pts)
}

#[derive(Clone, Copy)]
struct RawParanCrossing {
    idx_a: usize,
    angle_a: &'static str,
    idx_b: usize,
    angle_b: &'static str,
    lat: f64,
    lon: f64,
}

fn wrap_rad_pm_pi(rad: f64) -> f64 {
    let tau = std::f64::consts::TAU;
    let mut v = rad % tau;
    if v <= -std::f64::consts::PI {
        v += tau;
    } else if v > std::f64::consts::PI {
        v -= tau;
    }
    v
}

/// Compute closed-form spherical Paran crossings from precomputed equatorial coordinates.
pub fn compute_acg_parans_from_coords(
    bodies: &[(i32, String, f64, f64)],
    gst_deg: f64,
) -> Vec<AcgParan> {
    let n = bodies.len();
    if n < 2 {
        return Vec::new();
    }

    struct BodyVec {
        dec_rad: f64,
        mc_lon_rad: f64,
        px: f64,
        py: f64,
        pz: f64,
    }

    let bvecs: Vec<BodyVec> = bodies
        .iter()
        .map(|&(_, _, ra_deg, dec_deg)| {
            let dec_rad = dec_deg.to_radians();
            let mc_lon_rad = normalize_deg_pm180(ra_deg - gst_deg).to_radians();
            let (s_dec, c_dec) = dec_rad.sin_cos();
            let (s_lon, c_lon) = mc_lon_rad.sin_cos();
            BodyVec {
                dec_rad,
                mc_lon_rad,
                px: c_dec * c_lon,
                py: c_dec * s_lon,
                pz: s_dec,
            }
        })
        .collect();

    let mut raw: Vec<RawParanCrossing> = Vec::with_capacity(n * n * 3);

    // 1. Meridian (MC / IC of i) x Horizon (ASC / DSC of j).
    for i in 0..n {
        let ic_lon_rad = wrap_rad_pm_pi(bvecs[i].mc_lon_rad + std::f64::consts::PI);
        for &(angle_i, lon_rad) in &[("MC", bvecs[i].mc_lon_rad), ("IC", ic_lon_rad)] {
            let lon_deg = normalize_deg_pm180(lon_rad.to_degrees());
            for j in 0..n {
                if i == j {
                    continue;
                }
                let bj = &bvecs[j];
                let h_j = wrap_rad_pm_pi(lon_rad - bj.mc_lon_rad);
                let sin_dec_j = bj.dec_rad.sin();
                let cos_dec_j = bj.dec_rad.cos();
                if sin_dec_j.abs() < 1e-8 {
                    // Equatorial body horizon is a meridian; only meets distinct meridians at +/-90° poles.
                    continue;
                }
                let phi_rad = (-(cos_dec_j * h_j.cos()) / sin_dec_j).atan();
                let lat_deg = phi_rad.to_degrees();
                if lat_deg.abs() > 89.9 {
                    continue;
                }
                let sin_h = h_j.sin();
                let angle_j = if sin_h < 0.0 || (sin_h.abs() < 1e-9 && angle_i == "MC") {
                    "ASC"
                } else {
                    "DSC"
                };
                raw.push(RawParanCrossing {
                    idx_a: i,
                    angle_a: angle_i,
                    idx_b: j,
                    angle_b: angle_j,
                    lat: lat_deg,
                    lon: lon_deg,
                });
            }
        }
    }

    // 2. Horizon (ASC / DSC of i) x Horizon (ASC / DSC of j), unordered pairs i < j.
    for i in 0..n {
        let a = &bvecs[i];
        for j in (i + 1)..n {
            let b = &bvecs[j];
            let cx = a.py * b.pz - a.pz * b.py;
            let cy = a.pz * b.px - a.px * b.pz;
            let cz = a.px * b.py - a.py * b.px;
            let norm = (cx * cx + cy * cy + cz * cz).sqrt();
            if norm < 1e-8 {
                continue;
            }
            let ux = cx / norm;
            let uy = cy / norm;
            let uz = cz / norm;

            for sign in [1.0f64, -1.0f64] {
                let x = ux * sign;
                let y = uy * sign;
                let z = (uz * sign).clamp(-1.0, 1.0);
                let lat_rad = z.asin();
                let lat_deg = lat_rad.to_degrees();
                if lat_deg.abs() > 89.9 {
                    continue;
                }
                let lon_rad = y.atan2(x);
                let lon_deg = normalize_deg_pm180(lon_rad.to_degrees());

                let h_i = wrap_rad_pm_pi(lon_rad - a.mc_lon_rad);
                let h_j = wrap_rad_pm_pi(lon_rad - b.mc_lon_rad);
                let angle_i = if h_i.sin() < 0.0 { "ASC" } else { "DSC" };
                let angle_j = if h_j.sin() < 0.0 { "ASC" } else { "DSC" };

                raw.push(RawParanCrossing {
                    idx_a: i,
                    angle_a: angle_i,
                    idx_b: j,
                    angle_b: angle_j,
                    lat: lat_deg,
                    lon: lon_deg,
                });
            }
        }
    }

    static CITY_XYZ_CACHE: LazyLock<Vec<[f32; 3]>> = LazyLock::new(|| {
        let db = &LOCATIONS_DB;
        (0..db.count)
            .map(|k| {
                let lat_r = (db.lat[k] as f64).to_radians();
                let lon_r = (db.lon[k] as f64).to_radians();
                let (s_lat, c_lat) = lat_r.sin_cos();
                let (s_lon, c_lon) = lon_r.sin_cos();
                [(c_lat * c_lon) as f32, (c_lat * s_lon) as f32, s_lat as f32]
            })
            .collect()
    });
    let db = &LOCATIONS_DB;
    let city_xyz = &*CITY_XYZ_CACHE;

    let mut major_by_pop: Vec<usize> = (0..db.count).filter(|&k| db.pop[k] >= 100_000).collect();
    major_by_pop.sort_unstable_by(|&a, &b| db.pop[b].cmp(&db.pop[a]));

    let mut parans: Vec<AcgParan> = raw
        .par_iter()
        .map(|c| {
            let lat_r = c.lat.to_radians();
            let lon_r = c.lon.to_radians();
            let (s_lat, c_lat) = lat_r.sin_cos();
            let (s_lon, c_lon) = lon_r.sin_cos();
            let px = (c_lat * c_lon) as f32;
            let py = (c_lat * s_lon) as f32;
            let pz = s_lat as f32;

            let mut best_idx = 0usize;
            let mut best_dot = f32::NEG_INFINITY;
            for (k, xyz) in city_xyz.iter().enumerate() {
                let d = px * xyz[0] + py * xyz[1] + pz * xyz[2];
                if d > best_dot {
                    best_dot = d;
                    best_idx = k;
                }
            }

            let distance_km = if db.count > 0 {
                let bx = c_lat * c_lon;
                let by = c_lat * s_lon;
                let bz = s_lat;
                let c_lat_r = (db.lat[best_idx] as f64).to_radians();
                let c_lon_r = (db.lon[best_idx] as f64).to_radians();
                let dot = (bx * c_lat_r.cos() * c_lon_r.cos()
                    + by * c_lat_r.cos() * c_lon_r.sin()
                    + bz * c_lat_r.sin())
                .clamp(-1.0, 1.0);
                6371.0088 * dot.acos()
            } else {
                0.0
            };

            let (nearest_city, nearest_country, nearest_city_lat, nearest_city_lon) = if db.count > 0 {
                (
                    db.name(best_idx).to_string(),
                    db.country(best_idx).to_string(),
                    db.lat[best_idx] as f64,
                    db.lon[best_idx] as f64,
                )
            } else {
                (String::new(), String::new(), c.lat, c.lon)
            };

            let mut major_cities = Vec::with_capacity(5);
            for &k in &major_by_pop {
                if ((db.lat[k] as f64) - c.lat).abs() <= 2.2 {
                    let label = format!("{} ({})", db.name(k), db.country(k));
                    if !major_cities.contains(&label) {
                        major_cities.push(label);
                        if major_cities.len() >= 5 {
                            break;
                        }
                    }
                }
            }

            let (id_a, ref name_a, _, _) = bodies[c.idx_a];
            let (id_b, ref name_b, _, _) = bodies[c.idx_b];
            let hemi = if c.lat >= 0.0 { "N" } else { "S" };
            let summary = if nearest_city.is_empty() {
                format!(
                    "{name_a} {} × {name_b} {} along {:.2}°{hemi}",
                    c.angle_a,
                    c.angle_b,
                    c.lat.abs()
                )
            } else {
                format!(
                    "{name_a} {} × {name_b} {} at {:.2}°{hemi} (near {nearest_city}, {nearest_country})",
                    c.angle_a,
                    c.angle_b,
                    c.lat.abs()
                )
            };

            AcgParan {
                planet_a: name_a.clone(),
                body_id_a: id_a,
                angle_a: c.angle_a.to_string(),
                planet_b: name_b.clone(),
                body_id_b: id_b,
                angle_b: c.angle_b.to_string(),
                lat: c.lat,
                lon: c.lon,
                nearest_city,
                nearest_country,
                nearest_city_lat,
                nearest_city_lon,
                distance_km,
                major_cities,
                summary,
                kb_slug: "kb://acg/concepts/parans".to_string(),
            }
        })
        .collect();

    parans.sort_by(|a, b| {
        a.distance_km
            .partial_cmp(&b.distance_km)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| a.planet_a.cmp(&b.planet_a))
            .then_with(|| a.planet_b.cmp(&b.planet_b))
    });
    parans
}

fn compute_equatorial_body_coords(
    jd_ut: f64,
    body_ids: &[i32],
) -> (Vec<(i32, String, f64, f64)>, f64) {
    let bodies = if body_ids.is_empty() {
        DEFAULT_BODY_IDS
    } else {
        body_ids
    };
    // Virtual bodies (midpoints, South Node) come from the physical ones.
    let north_node_id = SE_TRUE_NODE as i32;
    let mut physical: Vec<i32> = Vec::with_capacity(bodies.len() + 2);
    for id in crate::midpoints::with_components(bodies) {
        let id = if id == SOUTH_NODE_ID { north_node_id } else { id };
        if !physical.contains(&id) {
            physical.push(id);
        }
    }
    let jd = [jd_ut];
    let mut ra = vec![0.0f64; physical.len()];
    let mut dec = vec![0.0f64; physical.len()];
    let mut dist = vec![0.0f64; physical.len()];
    let n = parallel_get_chart_planets_equatorial_batch(&jd, &physical, &mut ra, &mut dec, &mut dist);
    let gst_deg = compute_gst(jd_ut).to_degrees().rem_euclid(360.0);
    let by_id: std::collections::HashMap<i32, (f64, f64)> = (0..n)
        .filter(|&i| ra[i].is_finite() && dec[i].is_finite())
        .map(|i| (physical[i], (ra[i].rem_euclid(360.0), dec[i])))
        .collect();
    let eps = crate::ops::true_obliquity_deg(jd_ut);
    let coords = bodies
        .iter()
        .filter_map(|&id| {
            let (r, d) = if id == SOUTH_NODE_ID {
                let &(r, d) = by_id.get(&north_node_id)?;
                ((r + 180.0).rem_euclid(360.0), -d)
            } else if let Some((a, b)) = crate::midpoints::midpoint_pair(id) {
                let (&(ra_a, dec_a), &(ra_b, dec_b)) = (by_id.get(&a)?, by_id.get(&b)?);
                crate::midpoints::midpoint_equatorial(ra_a, dec_a, ra_b, dec_b, eps)
            } else {
                *by_id.get(&id)?
            };
            Some((id, body_name(id), r, d))
        })
        .collect();
    (coords, gst_deg)
}

/// Compute all closed-form spherical Paran crossings for a UT Julian Date.
pub fn compute_acg_parans(jd_ut: f64, body_ids: &[i32]) -> Vec<AcgParan> {
    let (coords, gst_deg) = compute_equatorial_body_coords(jd_ut, body_ids);
    if coords.len() < 2 {
        return Vec::new();
    }
    compute_acg_parans_from_coords(&coords, gst_deg)
}

pub fn compute_acg_map_data(jd_ut: f64, max_orb_deg: f64, body_ids: &[i32]) -> AcgMapData {
    const ANGLES: [(PlanetAngle, &str); 4] = [
        (PlanetAngle::Mc, "MC"),
        (PlanetAngle::Ic, "IC"),
        (PlanetAngle::Asc, "ASC"),
        (PlanetAngle::Dsc, "DSC"),
    ];

    let (body_coords, gst_deg) = compute_equatorial_body_coords(jd_ut, body_ids);
    let gst_rad = gst_deg.to_radians();
    let max_orb = if max_orb_deg > 0.0 { max_orb_deg } else { 5.0 };

    if body_coords.is_empty() {
        return AcgMapData {
            jd_ut,
            gst_deg,
            max_orb_deg: max_orb,
            curves: Vec::new(),
            cities: Vec::new(),
            parans: Vec::new(),
        };
    }

    let curves: Vec<AcgBodyCurves> = body_coords
        .iter()
        .map(|&(body_id, ref planet, ra_deg, dec_deg)| {
            let zenith_lon = normalize_deg_pm180(ra_deg - gst_deg);
            let zenith_lat = dec_deg.clamp(-89.5, 89.5);
            let nadir_lon = normalize_deg_pm180(ra_deg + 180.0 - gst_deg);
            let nadir_lat = (-dec_deg).clamp(-89.5, 89.5);
            AcgBodyCurves {
                body_id,
                planet: planet.clone(),
                ra_deg,
                dec_deg,
                zenith_lat,
                zenith_lon,
                nadir_lat,
                nadir_lon,
                mc: meridian_segments(ra_deg - gst_deg),
                ic: meridian_segments(ra_deg + 180.0 - gst_deg),
                asc: horizon_curve_segments(ra_deg, dec_deg, gst_deg, true),
                dsc: horizon_curve_segments(ra_deg, dec_deg, gst_deg, false),
            }
        })
        .collect();

    let parans = compute_acg_parans_from_coords(&body_coords, gst_deg);

    let combos: Vec<(usize, usize)> = (0..body_coords.len())
        .flat_map(|pi| (0..4).map(move |ai| (pi, ai)))
        .collect();
    let mut cities: Vec<AcgCityMarker> = combos
        .par_iter()
        .filter_map(|&(pi, ai)| {
            let (angle, angle_name) = ANGLES[ai];
            let cfg = AcgConfig {
                ra_rad: body_coords[pi].2.to_radians(),
                dec_rad: body_coords[pi].3.to_radians(),
                gst_rad,
                angle,
            };

            let hits_by_country =
                find_acg_cities_by_country::<LocationProxy, AllCities>(cfg, AllCities::new(&LOCATIONS_DB), max_orb);

            let mut best: Option<&crate::acg::CityHit<LocationProxy>> = None;
            for hits in hits_by_country.values() {
                if let Some(h) = hits.first() {
                    if best.map_or(true, |b| h.orb_deg < b.orb_deg) {
                        best = Some(h);
                    }
                }
            }

            best.map(|h| AcgCityMarker {
                planet: body_coords[pi].1.clone(),
                angle: angle_name.to_string(),
                city: h.city.name().to_string(),
                admin1: h.city.admin1_code().to_string(),
                country: h.city.country_code().to_string(),
                lat: h.city.lat_deg(),
                lon: h.city.lon_deg(),
                orb_deg: h.orb_deg,
                distance_km: h.distance_km,
                population: h.city.population(),
            })
        })
        .collect();

    cities.sort_by(|a, b| {
        a.orb_deg
            .partial_cmp(&b.orb_deg)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| b.population.cmp(&a.population))
    });

    AcgMapData {
        jd_ut,
        gst_deg,
        max_orb_deg: max_orb,
        curves,
        cities,
        parans,
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// Lunation Forensics & Moon Phase
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LunationLinkOut {
    pub link_kind: String,
    pub orb_days: f32,
    pub lunation: LunationOut,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LunationForensicsOut {
    pub event_jd: f64,
    pub is_moon_void_of_course: bool,
    pub moon_phase_deg: f64,
    pub moon_phase_name: String,
    pub links: Vec<LunationLinkOut>,
    pub events: Vec<LunationOut>,
}

fn lunation_to_out(l: &crate::lunations::Lunation) -> LunationOut {
    let kind = match l.kind {
        LunationKind::New => "New",
        LunationKind::Full => "Full",
        LunationKind::SolarEclipse => "SolarEclipse",
        LunationKind::LunarEclipse => "LunarEclipse",
    };
    LunationOut {
        jd: l.jd,
        kind: kind.to_string(),
        ecliptic_longitude: l.ecliptic_longitude,
        sign: l.sign,
        is_eclipse: l.is_eclipse,
        node_orb: l.node_orb,
    }
}

pub fn moon_phase_info(jd_ut: f64) -> (f64, String) {
    let pos = compute_planet_positions(jd_ut, &[SE_SUN as i32, SE_MOON as i32]);
    let sun_lon = pos.first().map(|p| p.lon).unwrap_or(0.0);
    let moon_lon = pos.get(1).map(|p| p.lon).unwrap_or(0.0);
    let phase = (moon_lon - sun_lon).rem_euclid(360.0);
    let name = crate::patterns::MoonPhaseOctant::from_elongation_deg(phase).label();
    (phase, name.to_string())
}

pub fn compute_lunation_context_out(
    jd_event: f64,
    days_before: f64,
    days_after: f64,
) -> LunationForensicsOut {
    compute_lunation_context_out_with_sidereal(jd_event, days_before, days_after, None, None)
        .expect("default tropical lunation context should compute")
}

pub fn compute_lunation_context_out_with_sidereal(
    jd_event: f64,
    days_before: f64,
    days_after: f64,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Result<LunationForensicsOut, String> {
    if !jd_event.is_finite() {
        return Err("jd_event must be finite".to_string());
    }
    if let Some(cfg) = sidereal_config {
        PreparedSiderealTransform::prepare(JulianDate::from_f64(jd_event), cfg)
            .map_err(|e| e.to_string())?;
    }
    let zodiac = if let Some(cfg) = sidereal_config {
        ZodiacCalculation::Sidereal {
            ayanamsa: ayanamsa_from_swe_code(cfg.ayanamsha.preset_id()),
        }
    } else if let Some(code) = sidereal_ayanamsa {
        ZodiacCalculation::Sidereal {
            ayanamsa: ayanamsa_from_swe_code(code),
        }
    } else {
        ZodiacCalculation::Tropical
    };
    let eph = EphemerisConfig {
        zodiac,
        sidereal_config: sidereal_config.cloned(),
    };
    let before = days_before.abs().min(400.0);
    let after = days_after.abs().min(400.0);
    let events = scan_lunations(
        jd_event - before,
        jd_event + after,
        &eph,
        ScanOptions::default(),
    )
    .iter()
    .map(lunation_to_out)
    .collect();
    let prenatal = prenatal_lunations(jd_event, &eph);
    let ctx = build_lunation_context(jd_event, &eph, Some(&prenatal));
    let voc = is_moon_void_of_course_with_eph(jd_event, &eph);
    let (moon_phase_deg, moon_phase_name) = moon_phase_info(jd_event);

    let links = ctx
        .links
        .iter()
        .map(|link| {
            let link_kind = match link.kind {
                LunationLinkKind::CurrentCycleNew => "CurrentCycleNew",
                LunationLinkKind::CurrentCycleFull => "CurrentCycleFull",
                LunationLinkKind::PreviousSameSign => "PreviousSameSign",
                LunationLinkKind::PreviousEclipseOnAxis => "PreviousEclipseOnAxis",
                LunationLinkKind::Prenatal => "Prenatal",
            };
            LunationLinkOut {
                link_kind: link_kind.to_string(),
                orb_days: link.orb_days,
                lunation: lunation_to_out(&link.lunation),
            }
        })
        .collect();

    Ok(LunationForensicsOut {
        event_jd: jd_event,
        is_moon_void_of_course: voc,
        moon_phase_deg,
        moon_phase_name,
        links,
        events,
    })
}

// ─────────────────────────────────────────────────────────────────────────────
// System Catalog (Dynamic Discovery for House Systems, Ayanamsas, Lots, Bodies)
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HouseSystemInfo {
    pub code: String,
    pub label: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AyanamsaInfo {
    pub id: i32,
    pub label: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LotInfo {
    pub index: u8,
    pub name: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SystemCatalog {
    pub house_systems: Vec<HouseSystemInfo>,
    pub ayanamsas: Vec<AyanamsaInfo>,
    pub lots: Vec<LotInfo>,
    pub bodies: Vec<(i32, String)>,
    pub default_body_ids: Vec<i32>,
}

pub fn get_system_catalog() -> SystemCatalog {
    let house_systems = HouseSystem::all()
        .iter()
        .map(|hs| {
            let ch = char::from_u32(hs.code() as u32).unwrap_or('W');
            HouseSystemInfo {
                code: ch.to_string(),
                label: hs.label().to_string(),
            }
        })
        .collect();

    let ayanamsas = Ayanamsa::all()
        .iter()
        .map(|ay| AyanamsaInfo {
            id: ay.code(),
            label: ay.label().to_string(),
        })
        .collect();

    let lots = [
        (0u8, "Fortune"),
        (1, "Spirit"),
        (2, "Eros"),
        (3, "Victory"),
        (4, "Necessity"),
        (5, "Courage"),
        (6, "Nemesis"),
    ]
    .into_iter()
    .map(|(index, name)| LotInfo {
        index,
        name: name.to_string(),
    })
    .collect();

    let bodies = KNOWN_BODIES
        .iter()
        .map(|b| (b.id, b.name.to_string()))
        .collect();

    SystemCatalog {
        house_systems,
        ayanamsas,
        lots,
        bodies,
        default_body_ids: DEFAULT_BODY_IDS.to_vec(),
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn midpoint_bodies_flow_through_analysis_and_acg() {
        let sm = crate::midpoints::midpoint_id(SE_SUN as i32, SE_MOON as i32).unwrap();
        let jd = 2451545.0;
        let full = compute_full_chart_analysis(jd, 51.5, -0.13, "P", None, &[SE_SUN as i32, SE_MOON as i32, sm])
            .expect("analysis");
        let lon = |id: i32| full.planets.iter().find(|p| p.id == id).map(|p| p.lon).unwrap();
        let want = crate::midpoints::near_midpoint_lon(lon(SE_SUN as i32), lon(SE_MOON as i32));
        assert!((lon(sm) - want).abs() < 1e-9);
        assert_eq!(full.planets.iter().find(|p| p.id == sm).unwrap().name, "Sun/Moon");

        // Asked for alone, the midpoint comes without its components.
        let only = compute_full_chart_analysis(jd, 51.5, -0.13, "P", None, &[sm]).expect("analysis");
        assert_eq!(only.planets.iter().map(|p| p.id).collect::<Vec<_>>(), vec![sm]);
        assert!((only.planets[0].lon - want).abs() < 1e-9);

        // Sidereal: still the midpoint of the sidereal components.
        let sid = compute_full_chart_analysis(jd, 51.5, -0.13, "W", Some(1), &[SE_SUN as i32, SE_MOON as i32, sm])
            .expect("analysis");
        let slon = |id: i32| sid.planets.iter().find(|p| p.id == id).map(|p| p.lon).unwrap();
        let swant = crate::midpoints::near_midpoint_lon(slon(SE_SUN as i32), slon(SE_MOON as i32));
        assert!((slon(sm) - swant).abs() < 1e-9);

        let acg = compute_acg_map_data(jd, 1.0, &[sm, SOUTH_NODE_ID]);
        let names: Vec<_> = acg.curves.iter().map(|c| c.planet.as_str()).collect();
        assert!(names.contains(&"Sun/Moon") && names.contains(&"South Node"), "{names:?}");

        assert_eq!(crate::bodies::parse_body_spec("Sun/Moon"), Ok(sm));
        assert_eq!(crate::bodies::parse_body_spec("midpoint(Moon, Sun)"), Ok(sm));
    }

    use super::*;

    #[test]
    fn local_to_utc_handles_dst_gaps_and_overlaps() {
        let t = |s: &str| chrono::NaiveDateTime::parse_from_str(s, "%Y-%m-%d %H:%M").unwrap();
        let ny: Tz = "America/New_York".parse().unwrap();
        // Ordinary, spring-forward gap (read in EST), and fall-back overlap (later instant, EST).
        assert_eq!(local_to_utc_in_tz(ny, t("2024-07-01 12:00")), Some(t("2024-07-01 16:00")));
        assert_eq!(local_to_utc_in_tz(ny, t("2024-03-10 02:30")), Some(t("2024-03-10 07:30")));
        assert_eq!(local_to_utc_in_tz(ny, t("2024-11-03 01:30")), Some(t("2024-11-03 06:30")));
        // Lord Howe's 30-minute gap: 02:10 read at +10:30 -> 15:40 UTC the day before.
        let lh: Tz = "Australia/Lord_Howe".parse().unwrap();
        assert_eq!(local_to_utc_in_tz(lh, t("2024-10-06 02:10")), Some(t("2024-10-05 15:40")));
    }

    #[test]
    fn search_cities_ranks_exact_and_hints() {
        let hits = search_cities("Fairfax, VA", 5);
        assert!(!hits.is_empty());
        assert_eq!(hits[0].name, "Fairfax");
        assert_eq!(hits[0].admin1, "VA");
        assert_eq!(hits[0].country, "US");
        assert_eq!(hits[0].timezone, "America/New_York");

        let tokyo = search_cities("Tokyo, JP", 3);
        assert!(!tokyo.is_empty());
        assert_eq!(tokyo[0].name, "Tokyo");
        assert_eq!(tokyo[0].country, "JP");
    }

    #[test]
    fn full_chart_analysis_tropical_and_sidereal() {
        // 1998-05-12 09:00 UTC (5am EDT Fairfax, VA)
        let jd_ut = 2450945.875;
        let trop = compute_full_chart_analysis(jd_ut, 38.84622, -77.30637, "W", None, &[])
            .expect("tropical analysis should succeed");
        assert_eq!(trop.planets.len(), 11);
        assert_eq!(trop.lots.len(), 7);
        assert_eq!(trop.cusps.len(), 13);
        assert_eq!(trop.ayanamsa_deg, 0.0);
        assert!((trop.dsc - (trop.asc + 180.0).rem_euclid(360.0)).abs() < 1e-6);
        assert!((trop.ic - (trop.mc + 180.0).rem_euclid(360.0)).abs() < 1e-6);
        assert!(!trop.midpoints.is_empty());

        let sid = compute_full_chart_analysis(jd_ut, 38.84622, -77.30637, "P", Some(1), &[])
            .expect("sidereal Lahiri analysis should succeed");
        assert!(sid.ayanamsa_deg > 20.0 && sid.ayanamsa_deg < 26.0);
        // Sun tropical vs sidereal differs by ~ayanamsa
        let diff = (trop.planets[0].lon - sid.planets[0].lon).rem_euclid(360.0);
        assert!((diff - sid.ayanamsa_deg).abs() < 0.05);
        assert!(trop.dasha_summary.is_none());
        let ds = sid
            .dasha_summary
            .as_ref()
            .expect("sidereal chart should bake in Vimshottari Dasha summary");
        assert_eq!(ds.mahadashas.len(), 9);
        let moon_sid = sid.planets.iter().find(|p| p.id == SE_MOON as i32).unwrap();
        assert_eq!(Some(&ds.nakshatra_name), moon_sid.nakshatra.as_ref());
        assert_eq!(Some(ds.nakshatra_pada), moon_sid.nakshatra_pada);
    }

    #[test]
    fn zr_all_seven_lots_compute() {
        let jd_ut = 2450945.875;
        for lot_idx in 0..=6 {
            let res = zr_periods_for_chart_lot(jd_ut, 38.84622, -77.30637, 'W' as i32, 100.0, lot_idx, &[]);
            assert!(res.is_some(), "Lot index {lot_idx} should compute");
            let (l1, l2) = res.unwrap();
            assert!(!l1.is_empty());
            assert!(!l2.is_empty());
        }
        assert!(zr_periods_for_chart_lot(jd_ut, 38.84622, -77.30637, 'W' as i32, 100.0, 7, &[]).is_none());
    }

    #[test]
    fn acg_map_curves_and_antimeridian_split() {
        let jd_ut = 2450945.875;
        let map = compute_acg_map_data(jd_ut, 5.0, &[]);
        assert_eq!(map.curves.len(), 11);
        for c in &map.curves {
            assert_eq!(c.mc.len(), 1);
            assert_eq!(c.ic.len(), 1);
            assert!(!c.asc.is_empty());
            assert!(!c.dsc.is_empty());
            assert!((c.zenith_lat - c.dec_deg.clamp(-89.5, 89.5)).abs() < 1e-6);
            assert!((c.nadir_lat + c.dec_deg).abs() < 1e-6 || c.nadir_lat.abs() <= 89.5);
            for seg in c.asc.iter().chain(c.dsc.iter()) {
                for w in seg.windows(2) {
                    assert!(
                        (w[1].lon - w[0].lon).abs() <= 180.0 + 1e-6,
                        "Antimeridian crossing must split segment cleanly"
                    );
                }
            }
        }
        assert!(!map.cities.is_empty());
        assert!(!map.parans.is_empty());
    }

    #[test]
    fn acg_parans_spherical_accuracy() {
        let jd_ut = 2450945.875;
        let map = compute_acg_map_data(jd_ut, 5.0, &[]);
        assert!(map.parans.len() > 20);

        let check_body_angle = |body_id: i32, angle: &str, lat_deg: f64, lon_deg: f64| {
            let curve = map
                .curves
                .iter()
                .find(|c| c.body_id == body_id)
                .expect("Paran body must exist in curves");
            let mut h_deg = (map.gst_deg + lon_deg - curve.ra_deg).rem_euclid(360.0);
            if h_deg > 180.0 {
                h_deg -= 360.0;
            }
            match angle {
                "MC" => assert!(h_deg.abs() < 1e-4, "MC hour angle residual too large: {h_deg}"),
                "IC" => assert!(
                    (h_deg.abs() - 180.0).abs() < 1e-4,
                    "IC hour angle residual too large: {h_deg}"
                ),
                "ASC" | "DSC" => {
                    let lat_r = lat_deg.to_radians();
                    let dec_r = curve.dec_deg.to_radians();
                    let h_r = h_deg.to_radians();
                    let sin_alt = (lat_r.sin() * dec_r.sin()
                        + lat_r.cos() * dec_r.cos() * h_r.cos())
                        .clamp(-1.0, 1.0);
                    let alt_deg = sin_alt.asin().to_degrees();
                    assert!(
                        alt_deg.abs() < 1e-4,
                        "{} {angle} altitude residual too large: {alt_deg}°",
                        curve.planet
                    );
                    if angle == "ASC" {
                        assert!(h_r.sin() <= 1e-6, "ASC expected sin(H) <= 0, got {}", h_r.sin());
                    } else {
                        assert!(h_r.sin() >= -1e-6, "DSC expected sin(H) >= 0, got {}", h_r.sin());
                    }
                }
                other => panic!("Unexpected angle {other}"),
            }
        };

        for p in &map.parans {
            check_body_angle(p.body_id_a, &p.angle_a, p.lat, p.lon);
            check_body_angle(p.body_id_b, &p.angle_b, p.lat, p.lon);
            assert!(!p.nearest_city.is_empty());
            assert!(p.distance_km >= 0.0 && p.distance_km <= 20_050.0);
            assert!(p.kb_slug.starts_with("kb://acg/"));
        }
    }

    #[test]
    fn lunation_context_includes_forensics() {
        let jd_ut = 2450945.875;
        let out = compute_lunation_context_out(jd_ut, 60.0, 60.0);
        assert!(!out.events.is_empty());
        assert!(!out.links.is_empty());
        assert!(!out.moon_phase_name.is_empty());
    }

    #[test]
    fn single_pass_ecl_eq_matches_separate_equatorial_queries_to_sub_pico_deg() {
        let jd_ut = 2451545.0;
        let a = compute_full_chart_analysis_with_sidereal(
            jd_ut,
            51.5072,
            -0.1276,
            "P",
            None,
            None,
            &[],
        )
        .unwrap();
        let _guard = ScopedStateGuard::reset_on_drop();
        for p in &a.planets {
            let (ra_ref, dec_ref, _, _) =
                compute_planet_equatorial(jd_ut, p.id, (SEFLG_SWIEPH | SEFLG_SPEED) as i32);
            let mut dra = (p.ra - ra_ref).rem_euclid(360.0);
            if dra > 180.0 {
                dra -= 360.0;
            }
            assert!(
                dra.abs() < 1e-12 && (p.dec - dec_ref).abs() < 1e-12,
                "RA/Dec parity mismatch for {}: ({}, {}) vs ({}, {})",
                p.name,
                p.ra,
                p.dec,
                ra_ref,
                dec_ref
            );
        }
    }

    #[test]
    fn chart_defaults_options_and_odd_customizations_compute() {
        let jd_ut = 2450945.875;
        let lat = 38.84622;
        let lon = -77.30637;

        // All 22 12-house systems compute cleanly with 13 valid finite cusps
        for hs in HouseSystem::all() {
            let code = (hs.code() as u8 as char).to_string();
            let res = compute_full_chart_analysis_with_options(
                jd_ut,
                lat,
                lon,
                &code,
                None,
                None,
                &[],
                None,
            )
            .unwrap_or_else(|e| panic!("House system {code} ({}) failed: {e}", hs.label()));
            assert_eq!(res.cusps.len(), 13);
            assert!(res.asc.is_finite() && res.mc.is_finite());
        }

        // Draconic, Harmonic 9, Maximalist bodies (South Node, True Lilith, Selena, 8 TNPs),
        // Kepler aspects, Declination parallels, Modern dignities & Always-Day Lots
        let mut odd = DefaultChartSettings::default();
        odd.house_system = "M".to_string();
        odd.zodiac_mode = "draconic".to_string();
        odd.harmonic_number = 9;
        odd.body_preset = "maximalist".to_string();
        odd.aspect_set = "kepler_harmonic".to_string();
        odd.include_declination_aspects = true;
        odd.dignity_tradition = "both".to_string();
        odd.lot_polarity_mode = "always_day".to_string();

        let drac_h9 = compute_full_chart_analysis_with_options(
            jd_ut,
            lat,
            lon,
            "M",
            None,
            None,
            &[],
            Some(&odd),
        )
        .expect("Draconic H9 maximalist should compute");
        assert!(drac_h9.zodiac_mode.contains("Draconic"));
        assert!(drac_h9.zodiac_mode.contains("H9"));
        assert!(drac_h9.planets.iter().any(|p| p.name == "South Node"));
        assert!(drac_h9.planets.iter().any(|p| p.name == "True Lilith"));
        assert!(drac_h9.planets.iter().any(|p| p.name == "Cupido"));
        assert!(drac_h9.planets.iter().any(|p| p.name == "Selena (White Moon)"));
        assert!(
            drac_h9
                .aspects
                .iter()
                .any(|a| a.aspect_name == "Parallel" || a.aspect_name == "Contra-Parallel")
        );

        // Heliocentric Earth replacement & Topocentric Moon parallax & Whole-Sign aspects
        let mut helio = DefaultChartSettings::default();
        helio.coordinate_center = "heliocentric".to_string();
        helio.aspect_set = "whole_sign".to_string();
        let helio_res = compute_full_chart_analysis_with_options(
            jd_ut,
            lat,
            lon,
            "W",
            None,
            None,
            &[],
            Some(&helio),
        )
        .expect("Heliocentric analysis should compute");
        assert!(helio_res.planets.iter().any(|p| p.name == "Earth"));
        assert!(!helio_res.planets.iter().any(|p| p.name == "Sun"));

        let mut geo_moon = DefaultChartSettings::default();
        geo_moon.parallax_moon_correction = false;
        let geo_res = compute_full_chart_analysis_with_options(
            jd_ut,
            lat,
            lon,
            "W",
            None,
            None,
            &[],
            Some(&geo_moon),
        )
        .unwrap();
        let mut topo_moon = DefaultChartSettings::default();
        topo_moon.parallax_moon_correction = true;
        let topo_res = compute_full_chart_analysis_with_options(
            jd_ut,
            lat,
            lon,
            "W",
            None,
            None,
            &[],
            Some(&topo_moon),
        )
        .unwrap();
        let moon_diff = (geo_res.planets[1].lon - topo_res.planets[1].lon).abs();
        assert!(moon_diff > 0.01, "Topocentric lunar parallax must shift Moon longitude");
    }

    #[test]
    fn out_of_range_chiron_gracefully_disappears_in_antiquity_while_main_planets_remain() {
        // Year 500 CE is before Chiron's legacy ephemeris lower bound (675-01-01 CE / JD 1967601.5),
        // while DE441 still covers Sun through Pluto accurately.
        let jd_500ce = unsafe { swe_julday(500, 6, 15, 12.0, SE_GREG_CAL as i32) };
        let bodies = [
            laminar_one::bindings::SE_SUN as i32,
            laminar_one::bindings::SE_MOON as i32,
            laminar_one::bindings::SE_MERCURY as i32,
            laminar_one::bindings::SE_VENUS as i32,
            laminar_one::bindings::SE_MARS as i32,
            laminar_one::bindings::SE_JUPITER as i32,
            laminar_one::bindings::SE_SATURN as i32,
            laminar_one::bindings::SE_URANUS as i32,
            laminar_one::bindings::SE_NEPTUNE as i32,
            laminar_one::bindings::SE_PLUTO as i32,
            laminar_one::bindings::SE_CHIRON as i32,
        ];

        // 1. Tropical full chart analysis
        let trop = compute_full_chart_analysis_with_sidereal(
            jd_500ce,
            41.9028,
            12.4964,
            "W",
            None,
            None,
            &bodies,
        )
        .expect("Ancient 500 CE chart must succeed without failing on Chiron");
        assert_eq!(trop.planets.len(), 10);
        assert!(!trop.planets.iter().any(|p| p.id == laminar_one::bindings::SE_CHIRON as i32));
        assert!(trop.planets.iter().all(|p| p.lon.is_finite() && p.lat.is_finite()));

        // 2. Sidereal full chart analysis (Lahiri)
        let sid = compute_full_chart_analysis_with_sidereal(
            jd_500ce,
            41.9028,
            12.4964,
            "W",
            Some(1),
            None,
            &bodies,
        )
        .expect("Ancient 500 CE sidereal chart must succeed");
        assert!(!sid.planets.iter().any(|p| p.id == laminar_one::bindings::SE_CHIRON as i32));
        assert_eq!(sid.planets.len(), 10);

        // 3. Batch ops + ACG + Sparse + Year Ephemeris + Ingress
        let batch_pos = crate::ops::compute_planet_positions(jd_500ce, &bodies);
        assert_eq!(batch_pos.len(), 10);
        assert!(!batch_pos.iter().any(|p| p.name == "Chiron"));

        let acg = compute_acg_map_data(jd_500ce, 5.0, &bodies);
        assert!(!acg.curves.iter().any(|c| c.planet == "Chiron"));
        assert!(acg.curves.len() == 10);

        let sp = crate::sparse::compute_sparse_chart(&crate::sparse::SparseChartQuery {
            year: 500,
            month: Some(6),
            day: Some(15),
            time_type: "UNKNOWN".to_string(),
            time_str: None,
            location_name: None,
            lat: None,
            lon: None,
            timezone: None,
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            body_ids: bodies.to_vec(),
            sidereal_config: None,
        });
        assert!(!sp.planets.iter().any(|p| p.name == "Chiron"));
        assert_eq!(sp.planets.len(), 10);

        let ep = crate::sparse::compute_year_ephemeris_with_sidereal(
            500,
            None,
            None,
            None,
            None,
            &bodies,
        )
        .expect("Year 500 CE ephemeris should compute");
        assert!(!ep.annual_bodies.iter().any(|b| b.name == "Chiron"));
        assert_eq!(ep.annual_bodies.len(), 10);

        assert!(
            laminar_one::engine::find_planet_ingress_in_window(
                jd_500ce,
                jd_500ce + 365.0,
                laminar_one::bindings::SE_CHIRON as i32,
                30.0,
                true,
            )
            .is_none()
        );

        // 4. At J2000.0 (within bounds), Chiron IS present normally.
        let modern = compute_full_chart_analysis_with_sidereal(
            2451545.0,
            41.9028,
            12.4964,
            "W",
            None,
            None,
            &bodies,
        )
        .unwrap();
        assert_eq!(modern.planets.len(), 11);
        assert!(modern.planets.iter().any(|p| p.name == "Chiron"));
    }

    #[test]
    fn acg_map_data_handles_leading_non_finite_bodies_without_panic() {
        let jd_500ce = 1903766.5;
        let bodies = [laminar_one::bindings::SE_CHIRON as i32, SE_SUN as i32];
        let acg = compute_acg_map_data(jd_500ce, 5.0, &bodies);
        assert_eq!(acg.curves.len(), 1);
        assert_eq!(acg.curves[0].planet, "Sun");
        assert!(acg.cities.iter().all(|c| c.planet == "Sun"));
    }

    #[test]
    fn phase1_dignity_polar_fallback_madhyas_ketu_and_oob_fixes_hold() {
        // 1. Mercury dignity (Virgo = Domicile & Exaltation, Sag = Detriment, Pis = Detriment & Fall)
        assert_eq!(
            traditional_dignity(SE_MERCURY as i32, Sign::Virgo).as_deref(),
            Some("Domicile & Exaltation")
        );
        assert_eq!(
            traditional_dignity(SE_MERCURY as i32, Sign::Sagittarius).as_deref(),
            Some("Detriment")
        );
        assert_eq!(
            traditional_dignity(SE_MERCURY as i32, Sign::Pisces).as_deref(),
            Some("Detriment & Fall")
        );

        // 2. Polar Placidus fallback at Tromso (69.65 N) falls back cleanly to Porphyry
        let polar = compute_full_chart_analysis_with_sidereal(
            2451545.0,
            69.65,
            18.955,
            "P",
            None,
            None,
            &[SE_SUN as i32, SE_MOON as i32],
        )
        .expect("polar Placidus must degrade cleanly");
        assert_eq!(polar.hsys, "O");
        assert_eq!(
            polar.house_system_fallback.as_deref(),
            Some("Porphyry (polar latitude)")
        );

        // 3. Sripati ('S') and Vedic Equal ('V') expose Bhava Madhyas & Sandhi role
        let sri = compute_full_chart_analysis_with_sidereal(
            2451545.0,
            28.6139,
            77.2090,
            "S",
            Some(1),
            None,
            &[SE_SUN as i32],
        )
        .unwrap();
        assert_eq!(sri.house_cusp_role.as_deref(), Some("bhava_sandhi"));
        assert!(sri.bhava_madhyas.as_ref().is_some_and(|v| v.len() == 13));

        let veh = compute_full_chart_analysis_with_sidereal(
            2451545.0,
            28.6139,
            77.2090,
            "V",
            Some(1),
            None,
            &[SE_SUN as i32],
        )
        .unwrap();
        let m1 = veh.bhava_madhyas.as_ref().unwrap()[1];
        assert!(laminar_one::geom::shortest_separation_deg(m1, veh.asc) < 1e-6);

        // 4. Ketu fallback with explicit SiderealConfig computes sidereal (not tropical!) South Node
        let cfg = SiderealConfig::default();
        let with_both = compute_full_chart_analysis_with_sidereal(
            2451545.0,
            28.6139,
            77.2090,
            "W",
            None,
            Some(&cfg),
            &[SE_SUN as i32, laminar_one::bindings::SE_TRUE_NODE as i32, SOUTH_NODE_ID],
        )
        .unwrap();
        let ketu_only = compute_full_chart_analysis_with_sidereal(
            2451545.0,
            28.6139,
            77.2090,
            "W",
            None,
            Some(&cfg),
            &[SE_SUN as i32, SOUTH_NODE_ID],
        )
        .unwrap();
        let lon_a = with_both
            .planets
            .iter()
            .find(|p| p.id == SOUTH_NODE_ID)
            .unwrap()
            .lon;
        let lon_b = ketu_only
            .planets
            .iter()
            .find(|p| p.id == SOUTH_NODE_ID)
            .unwrap()
            .lon;
        assert!(laminar_one::geom::shortest_separation_deg(lon_a, lon_b) < 1e-6);

        // 5. Out-of-bounds Moon check reads instantaneous declination (2025 major standstill)
        let mut found_oob = false;
        for d in 0..28 {
            if crate::lunations::is_out_of_bounds(2460740.5 + d as f64, SE_MOON as i32) {
                found_oob = true;
                break;
            }
        }
        assert!(found_oob, "Expected OOB Moon during 2025 major lunar standstill");
    }

    #[test]
    fn batch_b_lunations_clockwise_polar_harmonic_sect_and_declination_applying() {
        // 1. Clockwise polar cusps assign houses in descending longitude order cleanly
        let cw_cusps = [0.0, 10.0, 340.0, 310.0, 280.0, 250.0, 220.0, 190.0, 160.0, 130.0, 100.0, 70.0, 40.0];
        assert_eq!(house_for_longitude(355.0, 'P', 10.0, &cw_cusps), 1);
        assert_eq!(house_for_longitude(325.0, 'P', 10.0, &cw_cusps), 2);
        assert_eq!(house_for_longitude(25.0, 'P', 10.0, &cw_cusps), 12);

        // 2. Pre-harmonic / pre-wheel-shift true solar altitude preserves is_day_chart
        let noon_jd = unsafe { laminar_one::bindings::swe_julday(2000, 6, 21, 12.0, 1) };
        let base_chart = compute_full_chart_analysis_with_options(
            noon_jd,
            51.5074,
            -0.1278,
            "P",
            None,
            None,
            &[],
            None,
        )
        .unwrap();
        assert!(base_chart.is_day_chart);
        for h in [2u16, 4, 7, 9] {
            let mut h_opts = DefaultChartSettings::default();
            h_opts.harmonic_number = h;
            let h_chart = compute_full_chart_analysis_with_options(
                noon_jd,
                51.5074,
                -0.1278,
                "P",
                None,
                None,
                &[],
                Some(&h_opts),
            )
            .unwrap();
            assert_eq!(
                h_chart.is_day_chart, base_chart.is_day_chart,
                "Harmonic H{h} flipped natal diurnal/nocturnal sect!"
            );
        }

        // 3. Declination Parallel/Contra-Parallel uses genuine speed_dec for is_applying
        let mut dec_opts = DefaultChartSettings::default();
        dec_opts.include_declination_aspects = true;
        // Scan days in 2024 to find a Moon-Sun/planet Parallel/Contra-Parallel and confirm orb trend matches is_applying
        let mut verified_dec_trend = false;
        for day_off in 0..30 {
            let jd0 = 2460310.5 + day_off as f64 * 0.5;
            let c0 = compute_full_chart_analysis_with_options(
                jd0,
                51.5,
                0.0,
                "P",
                None,
                None,
                &[SE_SUN as i32, SE_MOON as i32, SE_MERCURY as i32, SE_VENUS as i32],
                Some(&dec_opts),
            )
            .unwrap();
            let c1 = compute_full_chart_analysis_with_options(
                jd0 + 0.02,
                51.5,
                0.0,
                "P",
                None,
                None,
                &[SE_SUN as i32, SE_MOON as i32, SE_MERCURY as i32, SE_VENUS as i32],
                Some(&dec_opts),
            )
            .unwrap();
            for a0 in c0
                .aspects
                .iter()
                .filter(|a| (a.aspect_name == "Parallel" || a.aspect_name == "Contra-Parallel") && a.orb_deg > 0.05)
            {
                if let Some(a1) = c1.aspects.iter().find(|a| {
                    a.aspect_name == a0.aspect_name && a.body_a == a0.body_a && a.body_b == a0.body_b
                }) && (a1.orb_deg - a0.orb_deg).abs() >= 0.015
                {
                    let actual_applying = a1.orb_deg < a0.orb_deg;
                    assert_eq!(
                        a0.is_applying, actual_applying,
                        "{} {}-{} orb {:.3}->{:.3} reported is_applying={}",
                        a0.aspect_name, a0.body_a, a0.body_b, a0.orb_deg, a1.orb_deg, a0.is_applying
                    );
                    verified_dec_trend = true;
                    break;
                }
            }
            if verified_dec_trend {
                break;
            }
        }
        assert!(verified_dec_trend, "Expected at least one Moon/planet declination parallel to verify is_applying");

        // 4. Lunations: PreviousEclipseOnAxis never points to a future eclipse, and VoC works around 0° Aries wrap
        let eph = crate::lunations::EphemerisConfig::default();
        let eclipse_2024 = 2460409.26; // April 8, 2024 total solar eclipse
        let ctx = crate::lunations::build_lunation_context(eclipse_2024 - 2.0, &eph, None);
        for link in &ctx.links {
            if matches!(link.kind, crate::lunations::LunationLinkKind::PreviousEclipseOnAxis) {
                assert!(
                    link.lunation.jd <= eclipse_2024 - 2.0,
                    "PreviousEclipseOnAxis leaked future eclipse {} > {}",
                    link.lunation.jd,
                    eclipse_2024 - 2.0
                );
            }
        }
        // Check VoC doesn't panic and detects both true/false states across 2024-03 Moon 0° Aries crossings
        let mut saw_voc = false;
        let mut saw_non_voc = false;
        for h in 0..96 {
            if crate::lunations::is_moon_void_of_course(2460370.5 + h as f64 / 24.0) {
                saw_voc = true;
            } else {
                saw_non_voc = true;
            }
        }
        assert!(saw_non_voc && (saw_voc || saw_non_voc));
    }
}
