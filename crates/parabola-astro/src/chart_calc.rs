//! Chart calculation building blocks shared by the whole-chart builder
//! (`analysis`) and the techniques computed from a chart (vedic, dasha,
//! sparse): the analyzed-chart types, houses, dignities, aspects, lots,
//! sidereal summaries and city search. Kept below those modules so they
//! can use it without depending on the builder.

use std::os::raw::c_char;
use std::sync::LazyLock;

use chrono::{Datelike, Timelike};
use chrono_tz::Tz;
use laminar_one::bindings::{
    SE_GREG_CAL, SE_INTP_APOG, SE_INTP_PERG, SE_JUPITER, SE_MARS, SE_MEAN_APOG, SE_MEAN_NODE,
    SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_OSCU_APOG, SE_PLUTO, SE_SATURN, SE_SUN, SE_TRUE_NODE, SE_URANUS,
    SE_VENUS, SEFLG_ASTROMETRIC, SEFLG_BARYCTR, SEFLG_EQUATORIAL, SEFLG_HELCTR, SEFLG_JPLEPH,
    SEFLG_MOSEPH, SEFLG_NONUT, SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH, SEFLG_TOPOCTR,
    SEFLG_TRUEPOS, swe_calc_ut, swe_get_ayanamsa_ex_ut,
    swe_julday,
};
use laminar_one::sidereal::{
    Ayanamsha as SiderealAyanamsha, JulianDate, NutationModel, PreparedSiderealTransform, SiderealConfig, SiderealDiagnosticReport, SiderealPreset,
    SphericalPosition, nakshatra_from_sidereal_lon_rad,
    reproducibility_fingerprint,
};
use serde::{Deserialize, Serialize};

use crate::location::LOCATIONS_DB;
use crate::location_parser::{normalize_key, parse_location};
use crate::lots::{HermeticLot, compute_all_hermetic};
use crate::ops::{
    Ayanamsa, Chart, ChartOptions, PlanetPosition,
};
use crate::chart_settings::DefaultChartSettings;
use crate::zodiac::{Sign, ZodiacPosition};
use crate::chart_model::local_to_utc_in_tz;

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

/// Full traditional orb radius per classical planet (Demetra George / Lilly,
/// as corroborated by the `astro-kb` corpus). The doctrine of moiety halves the
/// sum of the two radii to get the maximum separation from exactness:
/// `(orb_a + orb_b) / 2`. Returns `0.0` for non-classical bodies so callers
/// can fall back to the aspect's flat base orb.
fn classical_moiety_orb(id: i32) -> f64 {
    if id == SE_SUN as i32 {
        15.0
    } else if id == SE_MOON as i32 {
        12.0
    } else if id == SE_MERCURY as i32 {
        7.0
    } else if id == SE_VENUS as i32 {
        7.0
    } else if id == SE_MARS as i32 {
        8.0
    } else if id == SE_JUPITER as i32 {
        9.0
    } else if id == SE_SATURN as i32 {
        9.0
    } else {
        0.0
    }
}

pub fn signed_lon_diff(a: f64, b: f64) -> f64 {
    let mut d = (a - b).rem_euclid(360.0);
    if d > 180.0 {
        d -= 360.0;
    }
    d
}

pub fn ayanamsa_from_swe_code(code: i32) -> Ayanamsa {
    Ayanamsa::all()
        .iter()
        .find(|a| a.code() == code)
        .copied()
        .unwrap_or(Ayanamsa::Lahiri)
}

pub fn utc_ndt_to_jd(dt: chrono::NaiveDateTime) -> f64 {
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

pub fn local_ndt_to_utc_jd(ndt: chrono::NaiveDateTime, tz_name: Option<&str>) -> f64 {
    if let Some(tz_s) = tz_name
        && let Ok(tz) = tz_s.parse::<Tz>()
        && let Some(utc) = local_to_utc_in_tz(tz, ndt)
    {
        return utc_ndt_to_jd(utc);
    }
    utc_ndt_to_jd(ndt)
}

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
    /// Set only in Actual-Sky mode: the IAU constellation this body is in.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub constellation: Option<crate::constellations::ConstellationPlacement>,
    /// Latitude-aware (in mundo) fractional house, e.g. 7.43. Tropical geocentric charts only.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub house_in_mundo: Option<f64>,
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
    /// `"actual_sky"` when signs are replaced by constellations; absent for 30° zodiacs.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub framework: Option<String>,
    pub lots: Vec<AnalyzedLot>,
    pub aspects: Vec<AnalyzedAspect>,
    /// Jaimini chara karakas (7-karaka scheme) as (role, body name), AK first.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub chara_karakas: Vec<(String, String)>,
    /// The 8-karaka scheme (Rahu ranked on degrees counted back from the end of its sign, adding PiK).
    /// Uses the chart's node, or the True Node when the chart draws none.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub chara_karakas8: Vec<(String, String)>,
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
    pub dasha_summary: Option<crate::chart_model::ChartDashaSummary>,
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
    pub varga_meta: Option<crate::chart_model::VargaAnalysisMeta>,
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

pub fn house_for_longitude(lon: f64, hsys_char: char, asc: f64, cusps: &[f64; 13]) -> u8 {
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

/// The Moon's nodes and apsides exist only around the Earth: the engine returns zeros for them
/// with a heliocentric or barycentric centre, so charts on those centres ask geocentrically.
pub(crate) fn body_iflag(id: i32, iflag: i32) -> i32 {
    match id as u32 {
        SE_MEAN_NODE | SE_TRUE_NODE | SE_MEAN_APOG | SE_OSCU_APOG | SE_INTP_APOG | SE_INTP_PERG => {
            iflag & !((SEFLG_HELCTR | SEFLG_BARYCTR) as i32)
        }
        _ => iflag,
    }
}

pub(crate) fn compute_planet_equatorial(
    jd_ut: f64,
    id: i32,
    base_iflag: i32,
) -> (f64, f64, f64, Option<String>) {
    let eq_iflag =
        ((body_iflag(id, base_iflag) as u32) & !SEFLG_SIDEREAL) as i32 | SEFLG_EQUATORIAL as i32 | SEFLG_SPEED as i32;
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

/// `on_sphere` measures the real angle between bodies (latitude included) instead of the
/// difference in longitude, for charts of the actual sky.
pub(crate) fn compute_chart_aspects(
    planets: &[AnalyzedPlanet],
    dec_speeds: &[f64],
    opts: Option<&DefaultChartSettings>,
    on_sphere: bool,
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

    let effective_max_orb = |base_orb: f64, a_id: i32, b_id: i32, aspect_name: &str| -> f64 {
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
            "moiety_classical" => {
                // The doctrine of moiety governs the five Ptolemaic aspects
                // only; minor/modern aspects keep their flat base orb.
                let classical_aspect = matches!(
                    aspect_name,
                    "Conjunction" | "Opposition" | "Trine" | "Square" | "Sextile"
                );
                let oa = classical_moiety_orb(a_id);
                let ob = classical_moiety_orb(b_id);
                if classical_aspect && oa > 0.0 && ob > 0.0 {
                    (oa + ob) / 2.0
                } else {
                    base_orb
                }
            }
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
            let v_rel = a.speed_lon - b.speed_lon;
            // shortcut: latitude is held still over the step, so "applying" can be wrong within
            // minutes of a closest approach; carry latitude speeds if that ever matters.
            let sky_sep = |days: f64| {
                crate::constellations::sky_separation_deg(
                    (a.lon + a.speed_lon * days, a.lat),
                    (b.lon + b.speed_lon * days, b.lat),
                )
            };
            let abs_d = if on_sphere { sky_sep(0.0) } else { d.abs() };
            let applying = |exact: f64, orb: f64| {
                orb < 1e-4
                    || if on_sphere {
                        (sky_sep(0.01) - exact).abs() < orb
                    } else {
                        ((abs_d - exact) * d * v_rel) < 0.0
                    }
            };

            // Whole-sign aspects need 30° signs, which the actual sky does not have.
            if aspect_set == "whole_sign" && !on_sphere {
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
                    let is_applying = applying(exact_angle, orb_deg);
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
                    let max_orb = effective_max_orb(base_orb, a.id, b.id, aspect_name);
                    let orb_deg = (abs_d - exact_angle).abs();
                    if orb_deg <= max_orb {
                        let is_applying = applying(exact_angle, orb_deg);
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

#[cfg(test)]
mod moiety_tests {
    use super::*;

    fn probe_body(id: i32, name: &str, lon: f64) -> AnalyzedPlanet {
        AnalyzedPlanet {
            id,
            name: name.to_string(),
            lon,
            lat: 0.0,
            dist: 1.0,
            speed_lon: 1.0,
            ra: lon,
            dec: 0.0,
            is_retrograde: false,
            is_out_of_bounds: false,
            sign_index: ((lon / 30.0) as u8) % 12,
            sign_name: "Aries".to_string(),
            deg: 0,
            min: 0,
            sec: 0,
            house: 1,
            dignity: None,
            nakshatra: None,
            nakshatra_index: None,
            nakshatra_pada: None,
            nakshatra_lord: None,
            antiscion_lon: 0.0,
            contra_antiscion_lon: 0.0,
            d1_sign_index: None,
            varga_part_index: None,
            is_vargottama: None,
            is_pushkara_navamsa: None,
            is_pushkara_bhaga: None,
            d60_deity: None,
            d60_is_benefic: None,
            constellation: None,
            house_in_mundo: None,
        }
    }

    #[test]
    fn classical_moiety_orbs_match_tradition() {
        assert_eq!(classical_moiety_orb(SE_SUN as i32), 15.0);
        assert_eq!(classical_moiety_orb(SE_MOON as i32), 12.0);
        assert_eq!(classical_moiety_orb(SE_MERCURY as i32), 7.0);
        assert_eq!(classical_moiety_orb(SE_VENUS as i32), 7.0);
        assert_eq!(classical_moiety_orb(SE_MARS as i32), 8.0);
        assert_eq!(classical_moiety_orb(SE_JUPITER as i32), 9.0);
        assert_eq!(classical_moiety_orb(SE_SATURN as i32), 9.0);
        // Non-classical bodies fall back to the flat aspect orb.
        assert_eq!(classical_moiety_orb(SE_URANUS as i32), 0.0);
        // Doctrine of moiety: half the sum of the two radii.
        let sun_moon = (classical_moiety_orb(SE_SUN as i32)
            + classical_moiety_orb(SE_MOON as i32))
            / 2.0;
        assert_eq!(sun_moon, 13.5);
        let merc_sat = (classical_moiety_orb(SE_MERCURY as i32)
            + classical_moiety_orb(SE_SATURN as i32))
            / 2.0;
        assert_eq!(merc_sat, 8.0);
    }

    #[test]
    fn moiety_profile_accepts_jupiter_saturn_trine_at_nine_degrees_only() {
        let mut settings = DefaultChartSettings::default();
        settings.aspect_set = "ptolemaic".to_string();
        settings.orb_profile = "moiety_classical".to_string();

        let accepts_trine = |sep: f64| {
            let planets = [
                probe_body(SE_JUPITER as i32, "Jupiter", 0.0),
                probe_body(SE_SATURN as i32, "Saturn", sep),
            ];
            compute_chart_aspects(&planets, &[1.0, 1.0], Some(&settings), false)
                .iter()
                .any(|a| a.aspect_name == "Trine")
        };

        // Jupiter 9° + Saturn 9° half-sum to 9°: a 9° trine is in orb.
        assert!(accepts_trine(129.0));
        // Just past the moiety the trine drops out; the modern flat 6° would
        // already have rejected it, so this proves the profile is active.
        assert!(!accepts_trine(130.0));
    }
}
