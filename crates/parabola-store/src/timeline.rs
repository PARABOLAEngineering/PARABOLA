//! Reusable Deep-Time Interactive Timeline Scrubber Engine.
//!
//! Computes parallel DE441/legacy ephemeris timeline manifests (keyframes,
//! scale-appropriate chapter markers, and optional bi-wheel reference charts),
//! evaluates arbitrary instant frames (both General Sky houseless dials and
//! location-specific charts with houses/angles/lots), and provides automatic
//! timeline generators (Current Year, Lunation Window, Decade, Century,
//! Saturn Return Pass Window, and 84-Year Case Lifecycle).

use laminar_one::bindings::{
    SE_CHIRON, SE_GREG_CAL, SE_JUPITER, SE_MARS, SE_MEAN_NODE, SE_MERCURY, SE_MOON, SE_NEPTUNE,
    SE_PLUTO, SE_SATURN, SE_SUN, SE_TRUE_NODE, SE_URANUS, SE_VENUS, swe_julday,
};
use laminar_one::sidereal::SiderealConfig;
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

use crate::analysis::{
    AnalyzedAspect, AnalyzedLot, AnalyzedPlanet, compute_full_chart_analysis_with_sidereal,
    moon_phase_info,
};
use crate::bodies::{DEFAULT_BODY_IDS, body_name};
use crate::cases::{get_case, record_to_chart_input};
use crate::patterns::{
    DE441_SEARCH_MAX_JD, DE441_SEARCH_MIN_JD, build_preset_pattern_query, current_utc_jd,
    find_celestial_patterns, format_deep_time_jd, gregorian_year_to_jd,
};
use crate::serde_defaults::{default_hsys, default_true};
use crate::tropical::timing::{
    DIURNAL_FIRDARIA, NOCTURNAL_FIRDARIA, PROFECTION_HOUSES, compute_firdaria_for_year,
};
use crate::zodiac::{Sign, sign_name};
use crate::zr::{ZRPeriod, compute_l1, compute_subperiods};

const MIN_TIMELINE_KEYFRAMES: usize = 17;
const MAX_TIMELINE_KEYFRAMES: usize = 257;
const DEFAULT_TIMELINE_KEYFRAMES: usize = 129;

fn default_lat() -> f64 {
    51.4779
}

fn default_lon() -> f64 {
    -0.0015
}

fn default_keyframes() -> usize {
    DEFAULT_TIMELINE_KEYFRAMES
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimelineChapterMarker {
    pub id: String,
    #[serde(alias = "jd_ut")]
    pub jd_ut: f64,
    #[serde(default)]
    pub progress: f64,
    #[serde(default, alias = "display_utc")]
    pub display_utc: String,
    pub title: String,
    #[serde(default)]
    pub category: String, // "ingress" | "station" | "lunation" | "aspect" | "return" | "peak" | "zr" | "progression" | "solar_arc" | "profection" | "custom"
    #[serde(default)]
    pub glyph: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub lens_id: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimelineReferenceChart {
    pub id: String,
    pub label: String,
    #[serde(alias = "jd_ut")]
    pub jd_ut: f64,
    #[serde(default = "default_true", alias = "has_location")]
    pub has_location: bool,
    #[serde(default = "default_lat")]
    pub lat: f64,
    #[serde(default = "default_lon")]
    pub lon: f64,
    #[serde(default = "default_hsys")]
    pub hsys: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimelineReferenceRing {
    pub id: String,
    pub label: String,
    pub jd_ut: f64,
    pub has_houses: bool,
    pub asc: f64,
    pub mc: f64,
    pub cusps: Vec<f64>,
    pub planets: Vec<AnalyzedPlanet>,
    #[serde(default)]
    pub is_day_chart: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub fortune_lon: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub spirit_lon: Option<f64>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimelineSpec {
    #[serde(default)]
    pub title: Option<String>,
    #[serde(alias = "jd_start_ut")]
    pub jd_start_ut: f64,
    #[serde(alias = "jd_end_ut")]
    pub jd_end_ut: f64,
    #[serde(default = "default_true", alias = "has_location")]
    pub has_location: bool,
    #[serde(default = "default_lat")]
    pub lat: f64,
    #[serde(default = "default_lon")]
    pub lon: f64,
    #[serde(default, alias = "location_name")]
    pub location_name: Option<String>,
    #[serde(default = "default_hsys")]
    pub hsys: String,
    #[serde(default, alias = "sidereal_ayanamsa")]
    pub sidereal_ayanamsa: Option<i32>,
    #[serde(default, alias = "sidereal_config")]
    pub sidereal_config: Option<SiderealConfig>,
    #[serde(default, alias = "body_ids")]
    pub body_ids: Vec<i32>,
    #[serde(default, alias = "reference_jd_ut")]
    pub reference_jd_ut: Option<f64>,
    #[serde(default, alias = "reference_charts")]
    pub reference_charts: Vec<TimelineReferenceChart>,
    #[serde(default, alias = "activity_mode")]
    pub activity_mode: Option<String>,
    #[serde(default, alias = "activity_lenses")]
    pub activity_lenses: Vec<String>,
    #[serde(default = "default_keyframes", alias = "keyframe_count")]
    pub keyframe_count: usize,
    #[serde(default, alias = "custom_chapters")]
    pub custom_chapters: Vec<TimelineChapterMarker>,
}

impl Default for TimelineSpec {
    fn default() -> Self {
        let now = current_utc_jd();
        Self {
            title: Some("1-Year Sky Timeline".to_string()),
            jd_start_ut: now - 182.625,
            jd_end_ut: now + 182.625,
            has_location: true,
            lat: default_lat(),
            lon: default_lon(),
            location_name: Some("Greenwich, UK".to_string()),
            hsys: default_hsys(),
            sidereal_ayanamsa: None,
            sidereal_config: None,
            body_ids: Vec::new(),
            reference_jd_ut: None,
            reference_charts: Vec::new(),
            activity_mode: None,
            activity_lenses: Vec::new(),
            keyframe_count: DEFAULT_TIMELINE_KEYFRAMES,
            custom_chapters: Vec::new(),
        }
    }
}

impl TimelineSpec {
    pub fn normalized(mut self) -> Self {
        if !self.jd_start_ut.is_finite() {
            self.jd_start_ut = current_utc_jd();
        }
        if !self.jd_end_ut.is_finite() {
            self.jd_end_ut = self.jd_start_ut + 365.25;
        }
        self.jd_start_ut = self
            .jd_start_ut
            .clamp(DE441_SEARCH_MIN_JD, DE441_SEARCH_MAX_JD - 1.0);
        self.jd_end_ut = self
            .jd_end_ut
            .clamp(DE441_SEARCH_MIN_JD + 1.0 / 1440.0, DE441_SEARCH_MAX_JD);
        if self.jd_end_ut < self.jd_start_ut {
            std::mem::swap(&mut self.jd_start_ut, &mut self.jd_end_ut);
        }
        if (self.jd_end_ut - self.jd_start_ut) < (1.0 / 1440.0) {
            self.jd_end_ut = (self.jd_start_ut + 1.0).min(DE441_SEARCH_MAX_JD);
        }
        if !self.lat.is_finite() {
            self.lat = 0.0;
        }
        if !self.lon.is_finite() {
            self.lon = 0.0;
        }
        self.lat = self.lat.clamp(-89.9, 89.9);
        self.lon = self.lon.clamp(-180.0, 180.0);
        if self.hsys.trim().is_empty() {
            self.hsys = default_hsys();
        }
        if self.keyframe_count == 0 {
            self.keyframe_count = DEFAULT_TIMELINE_KEYFRAMES;
        }
        self.keyframe_count = self
            .keyframe_count
            .clamp(MIN_TIMELINE_KEYFRAMES, MAX_TIMELINE_KEYFRAMES);
        self
    }

    pub fn effective_bodies(&self) -> &[i32] {
        if self.body_ids.is_empty() {
            DEFAULT_BODY_IDS
        } else {
            &self.body_ids
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimelineKeyframe {
    pub index: usize,
    pub progress: f64,
    pub jd_ut: f64,
    pub display_utc: String,
    pub sun_sign: String,
    pub moon_sign: String,
    pub moon_phase_angle: f64,
    pub tight_aspect_score: f64,
    #[serde(default)]
    pub activity_score: f64,
    #[serde(default)]
    pub activity_normalized: f64,
    #[serde(default)]
    pub activity_label: Option<String>,
    #[serde(default)]
    pub is_activity_peak: bool,
    pub retrograde_count: u8,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimelineActivityTrack {
    pub id: String,
    pub label: String,
    pub short_label: String,
    pub symbol: String,
    pub tradition: String,
    pub color_hex: String,
    pub description: String,
    pub scores: Vec<f64>,
    pub labels: Vec<Option<String>>,
    pub peak_indices: Vec<usize>,
    pub chapters: Vec<TimelineChapterMarker>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub kb_slug: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimelineManifest {
    pub spec: TimelineSpec,
    pub span_days: f64,
    pub span_human_label: String,
    pub start_display_utc: String,
    pub end_display_utc: String,
    pub reference_planets: Vec<AnalyzedPlanet>,
    #[serde(default)]
    pub reference_rings: Vec<TimelineReferenceRing>,
    #[serde(default)]
    pub activity_mode: String,
    #[serde(default)]
    pub peak_activity_score: f64,
    #[serde(default)]
    pub ephemeris_min_jd: f64,
    #[serde(default)]
    pub ephemeris_max_jd: f64,
    pub keyframes: Vec<TimelineKeyframe>,
    pub chapters: Vec<TimelineChapterMarker>,
    #[serde(default)]
    pub activity_tracks: Vec<TimelineActivityTrack>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimelineFrame {
    pub jd_ut: f64,
    pub progress: f64,
    pub display_utc: String,
    pub zodiac_mode: String,
    pub ayanamsa_deg: f64,
    pub ephemeris_source: String,
    pub has_location: bool,
    pub has_houses: bool,
    pub location_name: String,
    pub lat: f64,
    pub lon: f64,
    pub hsys: String,
    pub is_day_chart: bool,
    pub asc: f64,
    pub mc: f64,
    pub dsc: f64,
    pub ic: f64,
    #[serde(default)]
    pub armc: f64,
    #[serde(default)]
    pub vertex: f64,
    pub cusps: Vec<f64>,
    pub planets: Vec<AnalyzedPlanet>,
    pub lots: Vec<AnalyzedLot>,
    pub aspects: Vec<AnalyzedAspect>,
    pub cross_aspects: Vec<AnalyzedAspect>,
    pub moon_phase_name: String,
    pub moon_phase_angle: f64,
    #[serde(default)]
    pub activity_score: f64,
    #[serde(default)]
    pub activity_label: Option<String>,
    #[serde(default)]
    pub active_chapter_title: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct AutoTimelineRequest {
    pub kind: String, // "current_year" | "lunation_window" | "decade" | "century" | "saturn_return" | "case_life_span" | "full_ephemeris"
    #[serde(default)]
    pub year: Option<i32>,
    #[serde(default, alias = "center_jd_ut")]
    pub center_jd_ut: Option<f64>,
    #[serde(default, alias = "case_id")]
    pub case_id: Option<String>,
    #[serde(default, alias = "chart_id")]
    pub chart_id: Option<String>,
    #[serde(default, alias = "has_location")]
    pub has_location: Option<bool>,
    #[serde(default)]
    pub lat: Option<f64>,
    #[serde(default)]
    pub lon: Option<f64>,
    #[serde(default, alias = "location_name")]
    pub location_name: Option<String>,
    #[serde(default)]
    pub hsys: Option<String>,
    #[serde(default, alias = "sidereal_ayanamsa")]
    pub sidereal_ayanamsa: Option<i32>,
    #[serde(default, alias = "sidereal_config")]
    pub sidereal_config: Option<SiderealConfig>,
    #[serde(default, alias = "span_years")]
    pub span_years: Option<f64>,
    #[serde(default, alias = "activity_lenses")]
    pub activity_lenses: Vec<String>,
}

/// Parses ISO dates (`2026-03-20`, `2026-03-20 14:30`, `-0043-03-15`), year-only
/// strings (`2026`), historical `BCE`/`BC`/`CE` dates (`500 BCE`, `44 BCE`),
/// `"now"`, `"J2000"`, or Julian Days (`2451545.0`, `jd:2451545`).
pub fn parse_flexible_timeline_date(raw: &str) -> Result<f64, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("Empty timeline date/epoch string".to_string());
    }
    let lower = trimmed.to_ascii_lowercase();
    if matches!(lower.as_str(), "now" | "today" | "current") {
        return Ok(current_utc_jd().clamp(DE441_SEARCH_MIN_JD, DE441_SEARCH_MAX_JD));
    }
    if lower == "j2000" || lower == "j2000.0" {
        return Ok(2451545.0);
    }
    if let Some(rest) = lower
        .strip_prefix("jd:")
        .or_else(|| lower.strip_prefix("jd "))
    {
        let jd: f64 = rest
            .trim()
            .parse()
            .map_err(|_| format!("Invalid Julian Day '{trimmed}'"))?;
        if !jd.is_finite() {
            return Err("Julian Day must be finite".to_string());
        }
        return Ok(jd.clamp(DE441_SEARCH_MIN_JD, DE441_SEARCH_MAX_JD));
    }

    // Check explicit numeric JD (either has decimal point and |val| >= 50000 or integer |val| >= 100000)
    if let Ok(val) = trimmed.parse::<f64>()
        && val.is_finite()
        && ((trimmed.contains('.') && val.abs() >= 10_000.0) || val.abs() >= 100_000.0)
    {
        return Ok(val.clamp(DE441_SEARCH_MIN_JD, DE441_SEARCH_MAX_JD));
    }

    // Handle "500 BCE", "44 BC", "1200 CE", "44-03-15 BCE"
    if lower.ends_with("bce")
        || lower.ends_with("bc")
        || lower.ends_with("ce")
        || lower.ends_with("ad")
    {
        let is_bce = lower.ends_with("bce") || lower.ends_with("bc");
        let core = trimmed
            .trim_end_matches(|c: char| c.is_ascii_alphabetic() || c.is_whitespace())
            .trim();
        let parts: Vec<&str> = core.split(['-', '/']).collect();
        let raw_yr: i32 = parts
            .first()
            .ok_or_else(|| format!("Invalid historical year '{trimmed}'"))?
            .trim()
            .parse()
            .map_err(|_| format!("Invalid historical year '{trimmed}'"))?;
        let astro_year = if is_bce { 1 - raw_yr } else { raw_yr };
        let month: i32 = parts
            .get(1)
            .and_then(|s| s.parse().ok())
            .unwrap_or(1)
            .clamp(1, 12);
        let day: i32 = parts
            .get(2)
            .and_then(|s| s.parse().ok())
            .unwrap_or(1)
            .clamp(1, 31);
        let jd = unsafe { swe_julday(astro_year, month, day, 0.0, SE_GREG_CAL as i32) };
        return Ok(jd.clamp(DE441_SEARCH_MIN_JD, DE441_SEARCH_MAX_JD));
    }

    // Split date & optional time on 'T' or whitespace
    let mut split_iter = trimmed.splitn(2, ['T', 't', ' ']);
    let date_part = split_iter.next().unwrap_or(trimmed).trim();
    let time_part = split_iter
        .next()
        .map(|t| t.trim().trim_end_matches(['Z', 'z']))
        .unwrap_or("");

    let (neg_year, clean_date) = if let Some(rest) = date_part.strip_prefix('-') {
        (true, rest)
    } else {
        (false, date_part)
    };
    let d_parts: Vec<&str> = clean_date.split('-').collect();
    if d_parts.is_empty() || d_parts.len() > 3 {
        return Err(format!(
            "Unrecognized timeline date '{trimmed}'. Use YYYY-MM-DD, YYYY, '500 BCE', 'now', or 'JD 2451545.0'."
        ));
    }
    let abs_year: i32 = d_parts[0]
        .parse()
        .map_err(|_| format!("Invalid year in date '{trimmed}'"))?;
    let year = if neg_year { -abs_year } else { abs_year };
    let month: i32 = if let Some(ms) = d_parts.get(1) {
        ms.parse::<i32>()
            .map_err(|_| format!("Invalid month in '{trimmed}'"))?
            .clamp(1, 12)
    } else {
        1
    };
    let day: i32 = if let Some(ds) = d_parts.get(2) {
        ds.parse::<i32>()
            .map_err(|_| format!("Invalid day in '{trimmed}'"))?
            .clamp(1, 31)
    } else {
        1
    };

    let mut h_frac = 0.0;
    if !time_part.is_empty() {
        let t_parts: Vec<&str> = time_part.split(':').collect();
        let hh: f64 = t_parts.first().and_then(|s| s.parse().ok()).unwrap_or(0.0);
        let mm: f64 = t_parts.get(1).and_then(|s| s.parse().ok()).unwrap_or(0.0);
        let ss: f64 = t_parts.get(2).and_then(|s| s.parse().ok()).unwrap_or(0.0);
        h_frac = (hh + mm / 60.0 + ss / 3600.0).clamp(0.0, 23.9999);
    }

    let jd = unsafe { swe_julday(year, month, day, h_frac, SE_GREG_CAL as i32) };
    Ok(jd.clamp(DE441_SEARCH_MIN_JD, DE441_SEARCH_MAX_JD))
}

pub fn format_span_human_label(span_days: f64) -> String {
    let d = span_days.abs();
    if d < 1.99 {
        format!("{:.0} hours", (d * 24.0).max(1.0))
    } else if d < 60.0 {
        format!("{:.0} days", d.round())
    } else if d < 365.0 {
        format!("{:.1} months", d / 30.4368)
    } else if d < 365.25 * 10.0 {
        format!("{:.1} years", d / 365.25)
    } else {
        format!("{:.0} years", (d / 365.25).round())
    }
}

fn phase_name_from_elong(phase_deg: f64) -> String {
    crate::patterns::MoonPhaseOctant::from_elongation_deg(phase_deg)
        .label()
        .to_string()
}

fn moon_phase_from_planets(jd_ut: f64, planets: &[AnalyzedPlanet]) -> (f64, String) {
    let sun = planets
        .iter()
        .find(|p| p.id == SE_SUN as i32 || p.name == "Sun");
    let moon = planets
        .iter()
        .find(|p| p.id == SE_MOON as i32 || p.name == "Moon");
    if let (Some(s), Some(m)) = (sun, moon) {
        let phase = (m.lon - s.lon).rem_euclid(360.0);
        return (phase, phase_name_from_elong(phase));
    }
    moon_phase_info(jd_ut)
}

#[inline]
fn eval_aspect_orb(lon_a: f64, lon_b: f64, exact: f64, max_orb: f64) -> Option<(f64, f64)> {
    let orb = (shortest_arc_deg(lon_a, lon_b) - exact).abs();
    if orb <= max_orb {
        let t = (1.0 - orb / max_orb).clamp(0.0, 1.0);
        Some((orb, t * t))
    } else {
        None
    }
}

const LIFECYCLE_MILESTONES: &[(&str, f64, &str)] = &[
    ("First Saturn Square (~7.4y)", 7.38, "♄□"),
    ("First Saturn Opposition (~14.7y)", 14.73, "♄☍"),
    ("First Saturn Return (~29.5y)", 29.46, "♄☌"),
    ("Uranus Opposition (~42y)", 42.0, "♅☍"),
    ("Chiron Return (~50y)", 50.0, "⚷☌"),
    ("Second Saturn Return (~58.9y)", 58.92, "♄☌"),
    ("Uranus Return (~84y)", 84.0, "♅☌"),
    ("Third Saturn Return (~88.4y)", 88.37, "♄☌"),
    ("Fourth Saturn Return (~117.8y)", 117.83, "♄☌"),
];

fn compute_cross_aspects_between(
    outer: &[AnalyzedPlanet],
    inner: &[AnalyzedPlanet],
    ring_suffix: Option<&str>,
) -> Vec<AnalyzedAspect> {
    const DEFS: &[(&str, f64, f64)] = &[
        ("Conjunction", 0.0, 5.0),
        ("Opposition", 180.0, 5.0),
        ("Trine", 120.0, 4.0),
        ("Square", 90.0, 4.0),
        ("Sextile", 60.0, 3.0),
        ("Quincunx", 150.0, 2.0),
    ];
    let mut out = Vec::new();
    for a in outer.iter() {
        for b in inner.iter() {
            for (name, exact, max_orb) in DEFS {
                if let Some((orb, _)) = eval_aspect_orb(a.lon, b.lon, *exact, *max_orb) {
                    let next_orb =
                        (shortest_arc_deg((a.lon + a.speed_lon * 0.01).rem_euclid(360.0), b.lon)
                            - *exact)
                            .abs();
                    let body_b = match ring_suffix {
                        Some(sfx) => format!("{} ({sfx})", b.name),
                        None => b.name.clone(),
                    };
                    out.push(AnalyzedAspect {
                        body_a: a.name.clone(),
                        body_b,
                        aspect_name: (*name).to_string(),
                        exact_angle: *exact,
                        orb_deg: (orb * 100.0).round() / 100.0,
                        is_applying: next_orb < orb,
                    });
                    break;
                }
            }
        }
    }
    out
}

fn compute_cross_aspects_for_rings(
    outer: &[AnalyzedPlanet],
    rings: &[TimelineReferenceRing],
) -> Vec<AnalyzedAspect> {
    let mut all = Vec::new();
    let multi = rings.len() >= 2;
    for ring in rings {
        let suffix = if multi {
            Some(ring.label.as_str())
        } else {
            None
        };
        all.extend(compute_cross_aspects_between(outer, &ring.planets, suffix));
    }
    all.sort_by(|x, y| {
        x.orb_deg
            .partial_cmp(&y.orb_deg)
            .unwrap_or(std::cmp::Ordering::Equal)
    });
    all
}

fn extract_ring_lot_lons(
    analysis: &crate::analysis::FullChartAnalysis,
    has_houses: bool,
) -> (Option<f64>, Option<f64>) {
    if !has_houses {
        return (None, None);
    }
    let find_lot = |needle: &str| {
        analysis
            .lots
            .iter()
            .find(|l| {
                l.name.eq_ignore_ascii_case(needle)
                    || l.name
                        .to_ascii_lowercase()
                        .contains(&needle.to_ascii_lowercase())
            })
            .map(|l| l.lon.rem_euclid(360.0))
    };
    let mut fortune = find_lot("Fortune");
    let mut spirit = find_lot("Spirit");
    if fortune.is_none() || spirit.is_none() {
        let sun = analysis
            .planets
            .iter()
            .find(|p| p.id == SE_SUN as i32 || p.name == "Sun");
        let moon = analysis
            .planets
            .iter()
            .find(|p| p.id == SE_MOON as i32 || p.name == "Moon");
        if let (Some(s), Some(m)) = (sun, moon) {
            let (f_lon, s_lon) = if analysis.is_day_chart {
                (
                    (analysis.asc + m.lon - s.lon).rem_euclid(360.0),
                    (analysis.asc + s.lon - m.lon).rem_euclid(360.0),
                )
            } else {
                (
                    (analysis.asc + s.lon - m.lon).rem_euclid(360.0),
                    (analysis.asc + m.lon - s.lon).rem_euclid(360.0),
                )
            };
            fortune = fortune.or(Some(f_lon));
            spirit = spirit.or(Some(s_lon));
        }
    }
    (fortune, spirit)
}

fn resolve_reference_rings(spec: &TimelineSpec, bodies: &[i32]) -> Vec<TimelineReferenceRing> {
    let evaluate_ref = |rc: &TimelineReferenceChart| -> Option<TimelineReferenceRing> {
        let jd = rc.jd_ut.clamp(DE441_SEARCH_MIN_JD, DE441_SEARCH_MAX_JD);
        let eff_lat = if rc.has_location {
            rc.lat.clamp(-89.9, 89.9)
        } else {
            0.0
        };
        let eff_lon = if rc.has_location {
            rc.lon.clamp(-180.0, 180.0)
        } else {
            0.0
        };
        let eff_hsys = if rc.has_location && !rc.hsys.trim().is_empty() {
            rc.hsys.as_str()
        } else {
            "W"
        };
        let analysis = compute_full_chart_analysis_with_sidereal(
            jd,
            eff_lat,
            eff_lon,
            eff_hsys,
            spec.sidereal_ayanamsa,
            spec.sidereal_config.as_ref(),
            bodies,
        )
        .or_else(|_| {
            compute_full_chart_analysis_with_sidereal(
                jd,
                eff_lat,
                eff_lon,
                "W",
                spec.sidereal_ayanamsa,
                spec.sidereal_config.as_ref(),
                bodies,
            )
        })
        .ok()?;

        let (fortune_lon, spirit_lon) = extract_ring_lot_lons(&analysis, rc.has_location);
        let mut planets = analysis.planets;
        if !rc.has_location {
            for p in &mut planets {
                p.house = 0;
            }
        }
        Some(TimelineReferenceRing {
            id: rc.id.clone(),
            label: rc.label.clone(),
            jd_ut: jd,
            has_houses: rc.has_location,
            asc: if rc.has_location { analysis.asc } else { 0.0 },
            mc: if rc.has_location { analysis.mc } else { 0.0 },
            cusps: if rc.has_location {
                analysis.cusps
            } else {
                Vec::new()
            },
            planets,
            is_day_chart: analysis.is_day_chart,
            fortune_lon,
            spirit_lon,
        })
    };

    if !spec.reference_charts.is_empty() {
        if spec.reference_charts.len() > 1 {
            return spec
                .reference_charts
                .par_iter()
                .filter_map(evaluate_ref)
                .collect();
        }
        return spec
            .reference_charts
            .iter()
            .filter_map(evaluate_ref)
            .collect();
    }

    if let Some(ref_jd) = spec.reference_jd_ut {
        let rc = TimelineReferenceChart {
            id: "primary".to_string(),
            label: "Base Chart".to_string(),
            jd_ut: ref_jd,
            has_location: spec.has_location,
            lat: spec.lat,
            lon: spec.lon,
            hsys: spec.hsys.clone(),
        };
        return evaluate_ref(&rc).into_iter().collect();
    }
    Vec::new()
}

fn transit_body_weight(body_id: i32, span_days: f64) -> f64 {
    if span_days <= 14.0 {
        match body_id {
            x if x == SE_MOON as i32 => 1.6,
            x if x == SE_SUN as i32 => 1.4,
            x if x == SE_MERCURY as i32 || x == SE_VENUS as i32 => 1.2,
            x if x == SE_MARS as i32 => 1.3,
            x if x == SE_JUPITER as i32 => 1.2,
            x if x == SE_SATURN as i32
                || x == SE_URANUS as i32
                || x == SE_NEPTUNE as i32
                || x == SE_PLUTO as i32 =>
            {
                1.1
            }
            _ => 1.0,
        }
    } else if span_days <= 450.0 {
        match body_id {
            x if x == SE_MOON as i32 => 0.35,
            x if x == SE_MERCURY as i32 || x == SE_VENUS as i32 => 0.9,
            x if x == SE_SUN as i32 => 1.3,
            x if x == SE_MARS as i32 => 1.6,
            x if x == SE_JUPITER as i32 => 1.8,
            x if x == SE_SATURN as i32 => 2.0,
            x if x == SE_URANUS as i32 || x == SE_NEPTUNE as i32 || x == SE_PLUTO as i32 => 1.9,
            _ => 1.4,
        }
    } else if span_days <= 60_000.0 {
        match body_id {
            x if x == SE_PLUTO as i32 => 3.0,
            x if x == SE_SATURN as i32 => 2.8,
            x if x == SE_NEPTUNE as i32 || x == SE_URANUS as i32 => 2.7,
            x if x == SE_CHIRON as i32 => 2.0,
            x if x == SE_JUPITER as i32 => 1.7,
            x if x == SE_MEAN_NODE as i32 || x == SE_TRUE_NODE as i32 => 1.6,
            x if x == SE_MARS as i32 => 0.35,
            _ => 0.0,
        }
    } else {
        match body_id {
            x if x == SE_PLUTO as i32 => 3.4,
            x if x == SE_NEPTUNE as i32 => 3.0,
            x if x == SE_URANUS as i32 => 2.9,
            x if x == SE_SATURN as i32 => 2.8,
            x if x == SE_JUPITER as i32 => 2.3,
            x if x == SE_CHIRON as i32 => 1.5,
            x if x == SE_MEAN_NODE as i32 || x == SE_TRUE_NODE as i32 => 0.8,
            _ => 0.0,
        }
    }
}

fn is_personal_natal_body(body_id: i32) -> bool {
    body_id == SE_SUN as i32
        || body_id == SE_MOON as i32
        || body_id == SE_MERCURY as i32
        || body_id == SE_VENUS as i32
        || body_id == SE_MARS as i32
}

fn is_personal_transit_pair(transiting_id: i32, natal_id: i32, aspect_name: &str) -> bool {
    let major_aspect = matches!(
        aspect_name,
        "Conjunction" | "Opposition" | "Square" | "Trine" | "Sextile"
    );
    if is_personal_natal_body(natal_id) && major_aspect {
        return true;
    }
    if transiting_id == natal_id {
        if transiting_id == SE_SATURN as i32 {
            return matches!(aspect_name, "Conjunction" | "Opposition" | "Square");
        }
        if transiting_id == SE_JUPITER as i32
            || transiting_id == SE_CHIRON as i32
            || transiting_id == SE_MEAN_NODE as i32
            || transiting_id == SE_TRUE_NODE as i32
            || transiting_id == SE_URANUS as i32
        {
            return matches!(aspect_name, "Conjunction" | "Opposition");
        }
    }
    false
}

fn personal_transit_body_weight(body_id: i32, span_days: f64) -> f64 {
    if span_days <= 14.0 {
        match body_id {
            x if x == SE_MOON as i32 => 1.6,
            x if x == SE_SUN as i32 => 1.5,
            x if x == SE_MERCURY as i32 || x == SE_VENUS as i32 => 1.35,
            x if x == SE_MARS as i32 => 1.4,
            x if x == SE_JUPITER as i32 => 1.2,
            x if x == SE_SATURN as i32 => 1.15,
            x if x == SE_URANUS as i32 || x == SE_NEPTUNE as i32 || x == SE_PLUTO as i32 => 1.0,
            _ => 0.9,
        }
    } else if span_days <= 450.0 {
        match body_id {
            x if x == SE_SATURN as i32 => 2.3,
            x if x == SE_JUPITER as i32 => 2.1,
            x if x == SE_URANUS as i32 || x == SE_NEPTUNE as i32 || x == SE_PLUTO as i32 => 1.8,
            x if x == SE_MARS as i32 => 1.7,
            x if x == SE_SUN as i32 => 1.45,
            x if x == SE_MEAN_NODE as i32 || x == SE_TRUE_NODE as i32 => 1.4,
            x if x == SE_VENUS as i32 => 1.25,
            x if x == SE_MERCURY as i32 => 1.0,
            x if x == SE_MOON as i32 => 0.35,
            _ => 1.2,
        }
    } else if span_days <= 7500.0 {
        match body_id {
            x if x == SE_SATURN as i32 => 2.8,
            x if x == SE_JUPITER as i32 => 2.4,
            x if x == SE_PLUTO as i32 => 2.3,
            x if x == SE_URANUS as i32 || x == SE_NEPTUNE as i32 => 2.2,
            x if x == SE_MEAN_NODE as i32 || x == SE_TRUE_NODE as i32 => 1.8,
            x if x == SE_CHIRON as i32 => 1.6,
            x if x == SE_MARS as i32 => 0.55,
            _ => 0.0,
        }
    } else {
        match body_id {
            x if x == SE_SATURN as i32 => 3.0,
            x if x == SE_PLUTO as i32 => 2.8,
            x if x == SE_URANUS as i32 || x == SE_NEPTUNE as i32 => 2.6,
            x if x == SE_JUPITER as i32 => 2.2,
            x if x == SE_CHIRON as i32 => 1.9,
            x if x == SE_MEAN_NODE as i32 || x == SE_TRUE_NODE as i32 => 1.5,
            _ => 0.0,
        }
    }
}

fn personal_base_target_weight(body_id: i32, is_same_planet: bool) -> f64 {
    if body_id == SE_SUN as i32 || body_id == SE_MOON as i32 {
        1.75
    } else if body_id == SE_MERCURY as i32
        || body_id == SE_VENUS as i32
        || body_id == SE_MARS as i32
    {
        1.45
    } else if body_id == SE_SATURN as i32 || body_id == SE_JUPITER as i32 {
        if is_same_planet { 1.20 } else { 0.40 }
    } else if body_id == SE_CHIRON as i32
        || body_id == SE_MEAN_NODE as i32
        || body_id == SE_TRUE_NODE as i32
    {
        if is_same_planet { 1.05 } else { 0.35 }
    } else if is_same_planet && body_id == SE_URANUS as i32 {
        1.00
    } else {
        0.15
    }
}

fn is_outer_synodic_body(body_id: i32) -> bool {
    body_id == SE_JUPITER as i32
        || body_id == SE_SATURN as i32
        || body_id == SE_URANUS as i32
        || body_id == SE_NEPTUNE as i32
        || body_id == SE_PLUTO as i32
}

fn effective_activity_mode(spec: &TimelineSpec, rings: &[TimelineReferenceRing]) -> String {
    match spec.activity_mode.as_deref().map(str::trim) {
        Some("transits") if !rings.is_empty() => "transits".to_string(),
        Some("mundane") => "mundane".to_string(),
        _ if !rings.is_empty() => "transits".to_string(),
        _ => "mundane".to_string(),
    }
}

struct BucketActivity {
    score: f64,
    label: Option<String>,
    chapter_title: Option<String>,
    glyph: String,
    is_return: bool,
}

fn score_bucket_activity(
    planets: &[AnalyzedPlanet],
    moon_phase_angle: f64,
    rings: &[TimelineReferenceRing],
    mode: &str,
    span_days: f64,
) -> BucketActivity {
    const ASPECT_WEIGHTS: &[(&str, &str, f64, f64, f64)] = &[
        ("Conjunction", "☌", 0.0, 5.5, 1.5),
        ("Opposition", "☍", 180.0, 5.5, 1.35),
        ("Square", "□", 90.0, 5.0, 1.2),
        ("Trine", "△", 120.0, 4.0, 0.8),
        ("Sextile", "⚹", 60.0, 3.5, 0.6),
        ("Quincunx", "⚻", 150.0, 2.5, 0.45),
    ];

    let mut total_score = 0.0_f64;
    let mut best_weight = -1.0_f64;
    let mut best_label: Option<String> = None;
    let mut best_chapter_title: Option<String> = None;
    let mut best_glyph = "✶".to_string();
    let mut best_is_return = false;

    if mode == "transits" && !rings.is_empty() {
        for p in planets {
            let tw = personal_transit_body_weight(p.id, span_days);
            if tw <= 0.0 {
                continue;
            }
            let mut per_ring_best: Vec<(
                &TimelineReferenceRing,
                f64,
                String,
                String,
                String,
                bool,
            )> = Vec::new();
            let mut planet_ring_sum = 0.0_f64;

            for ring in rings {
                let mut ring_max_w = 0.0_f64;
                let mut ring_best_lbl = String::new();
                let mut ring_best_title = String::new();
                let mut ring_best_glyph = planet_glyph_for_id(p.id).to_string();
                let mut ring_best_return = false;

                for base in &ring.planets {
                    for (asp_name, asp_glyph, exact, max_orb, asp_w) in ASPECT_WEIGHTS {
                        if let Some((orb, tight_sq)) =
                            eval_aspect_orb(p.lon, base.lon, *exact, *max_orb)
                        {
                            let is_same = p.id == base.id;
                            let personal_pair = is_personal_transit_pair(p.id, base.id, asp_name);
                            let return_mult = if is_same && *asp_name == "Conjunction" {
                                1.75
                            } else if is_same && *asp_name == "Opposition" {
                                1.45
                            } else {
                                1.0
                            };
                            let raw_val = tw
                                * personal_base_target_weight(base.id, is_same)
                                * *asp_w
                                * tight_sq
                                * return_mult;
                            let val = if personal_pair {
                                raw_val
                            } else {
                                raw_val * 0.15
                            };
                            planet_ring_sum += val;

                            if personal_pair && val > ring_max_w {
                                ring_max_w = val;
                                let p_glyph = planet_glyph_for_id(p.id);
                                let b_glyph = planet_glyph_for_id(base.id);
                                if is_same
                                    && (*asp_name == "Conjunction" || *asp_name == "Opposition")
                                {
                                    let kind = if *asp_name == "Conjunction" {
                                        "Return"
                                    } else {
                                        "Opposition"
                                    };
                                    ring_best_lbl = format!(
                                        "{p_glyph}{asp_glyph}{b_glyph} {} {kind} ({:.1}°)",
                                        p.name, orb
                                    );
                                    ring_best_title = format!("{} {kind}", p.name);
                                    ring_best_glyph = format!("{p_glyph}{asp_glyph}");
                                    ring_best_return = orb <= 2.2;
                                } else {
                                    ring_best_lbl = format!(
                                        "{p_glyph}{asp_glyph}{b_glyph} {} {asp_name} {} ({:.1}°)",
                                        p.name, base.name, orb
                                    );
                                    ring_best_title =
                                        format!("{} {asp_name} {}", p.name, base.name);
                                    ring_best_glyph = format!("{p_glyph}{asp_glyph}{b_glyph}");
                                    ring_best_return = false;
                                }
                            }
                            break;
                        }
                    }
                }

                // Include natal/base chart angles (ASC / MC) when location is known
                if ring.has_houses {
                    for (angle_name, angle_lon) in [("ASC", ring.asc), ("MC", ring.mc)] {
                        for (asp_name, asp_glyph, exact, max_orb, asp_w) in ASPECT_WEIGHTS {
                            if let Some((orb, tight_sq)) =
                                eval_aspect_orb(p.lon, angle_lon, *exact, *max_orb)
                            {
                                let major_angle = *asp_name != "Quincunx";
                                let raw_val = tw * 1.60 * *asp_w * tight_sq;
                                let val = if major_angle { raw_val } else { raw_val * 0.15 };
                                planet_ring_sum += val;
                                if major_angle && val > ring_max_w {
                                    ring_max_w = val;
                                    let p_glyph = planet_glyph_for_id(p.id);
                                    ring_best_lbl = format!(
                                        "{p_glyph}{asp_glyph} {} {asp_name} {angle_name} ({:.1}°)",
                                        p.name, orb
                                    );
                                    ring_best_title = format!("{} {asp_name} {angle_name}", p.name);
                                    ring_best_glyph = p_glyph.to_string();
                                    ring_best_return = false;
                                }
                                break;
                            }
                        }
                    }
                }

                if ring_max_w > 0.0 && !ring_best_title.is_empty() {
                    per_ring_best.push((
                        ring,
                        ring_max_w,
                        ring_best_lbl,
                        ring_best_title,
                        ring_best_glyph,
                        ring_best_return,
                    ));
                }
            }

            let multi_res_mult = if rings.len() >= 2 && per_ring_best.len() >= 2 {
                1.45
            } else {
                1.0
            };
            total_score += planet_ring_sum * multi_res_mult;

            if let Some((_, max_w, lbl, ctitle, glyph, is_ret)) = per_ring_best
                .iter()
                .max_by(|a, b| a.1.partial_cmp(&b.1).unwrap_or(std::cmp::Ordering::Equal))
            {
                let eff_w = *max_w * multi_res_mult;
                if eff_w > best_weight {
                    best_weight = eff_w;
                    if rings.len() >= 2 {
                        let ring_names: Vec<&str> = per_ring_best
                            .iter()
                            .take(2)
                            .map(|r| r.0.label.as_str())
                            .collect();
                        let ring_tag = ring_names.join(" + ");
                        best_label = Some(format!("{lbl} • {ring_tag}"));
                        best_chapter_title = Some(format!("{ctitle} • {ring_tag}"));
                    } else {
                        best_label = Some(lbl.clone());
                        best_chapter_title = Some(ctitle.clone());
                    }
                    best_glyph = glyph.clone();
                    best_is_return = *is_ret;
                }
            }
        }
    } else {
        // Mundane / Historical / Live Sky / Full Ephemeris mode
        for i in 0..planets.len() {
            let pa = &planets[i];
            let wa = transit_body_weight(pa.id, span_days);
            if wa <= 0.0 {
                continue;
            }
            for pb in planets.iter().skip(i + 1) {
                let wb = transit_body_weight(pb.id, span_days);
                if wb <= 0.0 {
                    continue;
                }
                for (asp_name, asp_glyph, exact, max_orb, asp_w) in ASPECT_WEIGHTS {
                    if let Some((orb, tight_sq)) = eval_aspect_orb(pa.lon, pb.lon, *exact, *max_orb)
                    {
                        let synodic_mult =
                            if is_outer_synodic_body(pa.id) && is_outer_synodic_body(pb.id) {
                                1.45
                            } else {
                                1.0
                            };
                        let val = (wa * wb).sqrt() * *asp_w * tight_sq * synodic_mult;
                        total_score += val;
                        if val > best_weight {
                            best_weight = val;
                            let ga = planet_glyph_for_id(pa.id);
                            let gb = planet_glyph_for_id(pb.id);
                            best_label = Some(format!(
                                "{ga}{asp_glyph}{gb} {} {asp_name} {} ({:.1}°)",
                                pa.name, pb.name, orb
                            ));
                            best_glyph = format!("{ga}{asp_glyph}{gb}");
                            best_is_return = false;
                        }
                        break;
                    }
                }
            }

            // Outer-planet cardinal-axis ingresses & slow stations
            if is_outer_synodic_body(pa.id) {
                let card_mod = pa.lon.rem_euclid(90.0);
                let dist_cardinal = card_mod.min(90.0 - card_mod);
                if dist_cardinal <= 1.5 {
                    let b = 0.8 * (1.0 - dist_cardinal / 1.5);
                    total_score += b;
                    if b > best_weight && best_label.is_none() {
                        best_weight = b;
                        best_label = Some(format!(
                            "{} {} Cardinal Axis ({})",
                            planet_glyph_for_id(pa.id),
                            pa.name,
                            pa.sign_name
                        ));
                    }
                }
                if pa.speed_lon.abs() < 0.008 {
                    total_score += 0.65;
                }
            }
        }
    }

    // Syzygy boost on shorter spans <= 450 days
    if span_days <= 450.0 {
        let ph = moon_phase_angle.rem_euclid(360.0);
        let dist_nm = ph.min(360.0 - ph);
        let dist_fm = (ph - 180.0).abs();
        let syz_orb = dist_nm.min(dist_fm);
        if syz_orb <= 10.0 {
            let boost = 0.9 * (1.0 - syz_orb / 10.0);
            total_score += boost;
            if boost > best_weight && best_label.is_none() {
                best_label = Some(if dist_nm <= dist_fm {
                    "🌑 New Moon Syzygy".to_string()
                } else {
                    "🌕 Full Moon Syzygy".to_string()
                });
            }
        }
    }

    BucketActivity {
        score: (total_score * 100.0).round() / 100.0,
        label: best_label,
        chapter_title: best_chapter_title,
        glyph: best_glyph,
        is_return: best_is_return,
    }
}

pub fn evaluate_timeline_frame(spec: &TimelineSpec, jd_ut: f64) -> Result<TimelineFrame, String> {
    let norm = spec.clone().normalized();
    let clamped_jd = jd_ut.clamp(DE441_SEARCH_MIN_JD, DE441_SEARCH_MAX_JD);
    let span = (norm.jd_end_ut - norm.jd_start_ut).max(1.0 / 1440.0);
    let progress = ((clamped_jd - norm.jd_start_ut) / span).clamp(0.0, 1.0);
    let bodies = norm.effective_bodies();

    let (eff_lat, eff_lon, eff_hsys) = if norm.has_location {
        (norm.lat, norm.lon, norm.hsys.as_str())
    } else {
        (0.0, 0.0, "W")
    };

    let analysis = match compute_full_chart_analysis_with_sidereal(
        clamped_jd,
        eff_lat,
        eff_lon,
        eff_hsys,
        norm.sidereal_ayanamsa,
        norm.sidereal_config.as_ref(),
        bodies,
    ) {
        Ok(a) => a,
        Err(_) if norm.has_location => compute_full_chart_analysis_with_sidereal(
            clamped_jd,
            eff_lat,
            eff_lon,
            "W",
            norm.sidereal_ayanamsa,
            norm.sidereal_config.as_ref(),
            bodies,
        )?,
        Err(e) => return Err(e),
    };

    let (moon_phase_angle, moon_phase_name) =
        moon_phase_from_planets(clamped_jd, &analysis.planets);
    let deep_stamp = format_deep_time_jd(clamped_jd);

    let reference_rings = resolve_reference_rings(&norm, bodies);
    let cross_aspects = compute_cross_aspects_for_rings(&analysis.planets, &reference_rings);
    let mode = effective_activity_mode(&norm, &reference_rings);
    let bucket = score_bucket_activity(
        &analysis.planets,
        moon_phase_angle,
        &reference_rings,
        &mode,
        span,
    );

    let mut planets = analysis.planets;
    let (armc, vertex) = if norm.has_location {
        (analysis.armc, analysis.vertex)
    } else {
        (0.0, 0.0)
    };
    let (has_houses, cusps, lots, asc, mc, dsc, ic, is_day_chart, location_name) =
        if norm.has_location {
            (
                true,
                analysis.cusps,
                analysis.lots,
                analysis.asc,
                analysis.mc,
                analysis.dsc,
                analysis.ic,
                analysis.is_day_chart,
                norm.location_name
                    .clone()
                    .unwrap_or_else(|| format!("{:.2}°, {:.2}°", norm.lat, norm.lon)),
            )
        } else {
            for p in &mut planets {
                p.house = 0;
            }
            (
                false,
                Vec::new(),
                Vec::new(),
                0.0,
                0.0,
                180.0,
                180.0,
                true,
                "Geocentric Sky (No Houses)".to_string(),
            )
        };

    Ok(TimelineFrame {
        jd_ut: clamped_jd,
        progress,
        display_utc: deep_stamp.display_utc,
        zodiac_mode: analysis.zodiac_mode,
        ayanamsa_deg: analysis.ayanamsa_deg,
        ephemeris_source: analysis.ephemeris_source,
        has_location: norm.has_location,
        has_houses,
        location_name,
        lat: norm.lat,
        lon: norm.lon,
        hsys: analysis.hsys,
        is_day_chart,
        asc,
        mc,
        dsc,
        ic,
        armc,
        vertex,
        cusps,
        planets,
        lots,
        aspects: analysis.aspects,
        cross_aspects,
        moon_phase_name,
        moon_phase_angle,
        activity_score: bucket.score,
        activity_label: bucket.label,
        active_chapter_title: None,
    })
}

fn planet_glyph_for_id(id: i32) -> &'static str {
    match id {
        x if x == SE_SUN as i32 => "☉",
        x if x == SE_MOON as i32 => "☽",
        x if x == SE_MERCURY as i32 => "☿",
        x if x == SE_VENUS as i32 => "♀",
        x if x == SE_MARS as i32 => "♂",
        x if x == SE_JUPITER as i32 => "♃",
        x if x == SE_SATURN as i32 => "♄",
        x if x == SE_URANUS as i32 => "♅",
        x if x == SE_NEPTUNE as i32 => "♆",
        x if x == SE_PLUTO as i32 => "♇",
        _ => "✶",
    }
}

fn sign_short_name(idx: u8) -> &'static str {
    sign_name(idx as usize)
}

fn bisect_crossing_jd<F>(mut lo: f64, mut hi: f64, f: F) -> f64
where
    F: Fn(f64) -> f64,
{
    let val_lo = f(lo);
    for _ in 0..12 {
        let mid = 0.5 * (lo + hi);
        let vm = f(mid);
        if (val_lo >= 0.0 && vm >= 0.0) || (val_lo < 0.0 && vm < 0.0) {
            lo = mid;
        } else {
            hi = mid;
        }
    }
    0.5 * (lo + hi)
}

fn build_chapters_from_samples(
    spec: &TimelineSpec,
    samples: &[(f64, Vec<AnalyzedPlanet>)],
    extra_peaks: Vec<TimelineChapterMarker>,
    activity_mode: &str,
) -> Vec<TimelineChapterMarker> {
    let span_days = (spec.jd_end_ut - spec.jd_start_ut).max(1.0 / 1440.0);
    let mut raw: Vec<TimelineChapterMarker> = spec.custom_chapters.clone();
    raw.extend(extra_peaks);

    if activity_mode != "transits" {
        append_mundane_chapters(spec, samples, &mut raw);
    }

    // Filter to [start, end], prioritize return/peak/custom markers, deduplicate close markers, cap at 64, and sort chronologically
    raw.retain(|c| c.jd_ut >= spec.jd_start_ut && c.jd_ut <= spec.jd_end_ut);

    let is_priority =
        |c: &TimelineChapterMarker| matches!(c.category.as_str(), "custom" | "return" | "peak");
    let mut priority: Vec<TimelineChapterMarker> =
        raw.iter().filter(|c| is_priority(c)).cloned().collect();
    let mut normal: Vec<TimelineChapterMarker> =
        raw.into_iter().filter(|c| !is_priority(c)).collect();

    priority.sort_by(|a, b| {
        let rank = |cat: &str| match cat {
            "custom" => 0,
            "return" => 1,
            _ => 2,
        };
        rank(&a.category).cmp(&rank(&b.category)).then_with(|| {
            a.jd_ut
                .partial_cmp(&b.jd_ut)
                .unwrap_or(std::cmp::Ordering::Equal)
        })
    });
    normal.sort_by(|a, b| {
        a.jd_ut
            .partial_cmp(&b.jd_ut)
            .unwrap_or(std::cmp::Ordering::Equal)
    });

    let min_gap = (span_days * 0.008).max(1.0 / 24.0);
    let mut deduped: Vec<TimelineChapterMarker> = Vec::new();
    for mut ch in priority {
        if ch.category == "peak"
            && deduped.iter().any(|existing| {
                (existing.category == "custom" || existing.category == "return")
                    && (ch.jd_ut - existing.jd_ut).abs() < min_gap
            })
        {
            continue;
        }
        ch.progress = ((ch.jd_ut - spec.jd_start_ut) / span_days).clamp(0.0, 1.0);
        ch.display_utc = format_deep_time_jd(ch.jd_ut).display_utc;
        deduped.push(ch);
        if deduped.len() >= 24 {
            break;
        }
    }
    for mut ch in normal {
        if deduped
            .iter()
            .any(|existing| (ch.jd_ut - existing.jd_ut).abs() < min_gap)
        {
            continue;
        }
        ch.progress = ((ch.jd_ut - spec.jd_start_ut) / span_days).clamp(0.0, 1.0);
        ch.display_utc = format_deep_time_jd(ch.jd_ut).display_utc;
        deduped.push(ch);
        if deduped.len() >= 64 {
            break;
        }
    }
    deduped.sort_by(|a, b| {
        a.jd_ut
            .partial_cmp(&b.jd_ut)
            .unwrap_or(std::cmp::Ordering::Equal)
    });
    deduped
}

fn planet_lon_speed_for_spec(jd: f64, bid: i32, spec: &TimelineSpec) -> Option<(f64, f64)> {
    crate::analysis::compute_planet_kinematics_with_sidereal(
        jd,
        &[bid],
        spec.sidereal_ayanamsa,
        spec.sidereal_config.as_ref(),
    )
    .ok()
    .and_then(|rows| rows.into_iter().next().map(|(_, _, lon, spd)| (lon, spd)))
}

fn lunar_phase_residual_deg(jd: f64, target_phase_deg: f64, spec: &TimelineSpec) -> Option<f64> {
    let rows = crate::analysis::compute_planet_kinematics_with_sidereal(
        jd,
        &[SE_SUN as i32, SE_MOON as i32],
        spec.sidereal_ayanamsa,
        spec.sidereal_config.as_ref(),
    )
    .ok()?;
    if rows.len() != 2 {
        return None;
    }
    let sun_lon = rows[0].2;
    let moon_lon = rows[1].2;
    let mut d = (moon_lon - sun_lon - target_phase_deg).rem_euclid(360.0);
    if d > 180.0 {
        d -= 360.0;
    }
    Some(d)
}

fn append_mundane_chapters(
    spec: &TimelineSpec,
    samples: &[(f64, Vec<AnalyzedPlanet>)],
    raw: &mut Vec<TimelineChapterMarker>,
) {
    let span_days = (spec.jd_end_ut - spec.jd_start_ut).max(1.0 / 1440.0);
    let tracked_ingress_bodies: Vec<i32> = if span_days <= 45.0 {
        vec![
            SE_SUN as i32,
            SE_MOON as i32,
            SE_MERCURY as i32,
            SE_VENUS as i32,
            SE_MARS as i32,
        ]
    } else if span_days <= 450.0 {
        vec![
            SE_SUN as i32,
            SE_MERCURY as i32,
            SE_VENUS as i32,
            SE_MARS as i32,
            SE_JUPITER as i32,
            SE_SATURN as i32,
        ]
    } else if span_days <= 7500.0 {
        vec![
            SE_MARS as i32,
            SE_JUPITER as i32,
            SE_SATURN as i32,
            SE_URANUS as i32,
            SE_NEPTUNE as i32,
            SE_PLUTO as i32,
        ]
    } else {
        vec![
            SE_SATURN as i32,
            SE_URANUS as i32,
            SE_NEPTUNE as i32,
            SE_PLUTO as i32,
        ]
    };

    for win in samples.windows(2) {
        let (jd_a, ref pa_list) = win[0];
        let (jd_b, ref pb_list) = win[1];

        // 1. Sign ingresses
        for &bid in &tracked_ingress_bodies {
            let Some(pa) = pa_list.iter().find(|p| p.id == bid) else {
                continue;
            };
            let Some(pb) = pb_list.iter().find(|p| p.id == bid) else {
                continue;
            };
            if pa.sign_index != pb.sign_index {
                let is_retro_back =
                    ((pa.sign_index as i32 - pb.sign_index as i32).rem_euclid(12)) == 1;
                let boundary_deg = if is_retro_back {
                    (pa.sign_index as f64) * 30.0
                } else {
                    (pb.sign_index as f64) * 30.0
                };
                let exact_jd = bisect_crossing_jd(jd_a, jd_b, |t| {
                    let lon = planet_lon_speed_for_spec(t, bid, spec)
                        .map(|r| r.0)
                        .unwrap_or(pa.lon);
                    let mut d = (lon - boundary_deg).rem_euclid(360.0);
                    if d > 180.0 {
                        d -= 360.0;
                    }
                    d
                });
                raw.push(TimelineChapterMarker {
                    id: format!("ing_{bid}_{}", exact_jd.round() as i64),
                    jd_ut: exact_jd,
                    progress: 0.0,
                    display_utc: String::new(),
                    title: format!(
                        "{} enters {}",
                        body_name(bid),
                        sign_short_name(pb.sign_index)
                    ),
                    category: "ingress".to_string(),
                    glyph: planet_glyph_for_id(bid).to_string(),
                    lens_id: None,
                });
            }
        }

        // 2. New/Full Moons on windows <= 120 days
        if span_days <= 120.0 {
            let (ph_a, _) = moon_phase_from_planets(jd_a, pa_list);
            let (ph_b, _) = moon_phase_from_planets(jd_b, pb_list);
            if ph_a > 300.0 && ph_b < 60.0 {
                let exact_jd = bisect_crossing_jd(jd_a, jd_b, |t| {
                    lunar_phase_residual_deg(t, 0.0, spec).unwrap_or(0.0)
                });
                raw.push(TimelineChapterMarker {
                    id: format!("nm_{}", exact_jd.round() as i64),
                    jd_ut: exact_jd,
                    progress: 0.0,
                    display_utc: String::new(),
                    title: "New Moon".to_string(),
                    category: "lunation".to_string(),
                    glyph: "🌑".to_string(),
                    lens_id: None,
                });
            } else if ph_a < 180.0 && ph_b >= 180.0 && (ph_b - ph_a) < 120.0 {
                let exact_jd = bisect_crossing_jd(jd_a, jd_b, |t| {
                    lunar_phase_residual_deg(t, 180.0, spec).unwrap_or(0.0)
                });
                raw.push(TimelineChapterMarker {
                    id: format!("fm_{}", exact_jd.round() as i64),
                    jd_ut: exact_jd,
                    progress: 0.0,
                    display_utc: String::new(),
                    title: "Full Moon".to_string(),
                    category: "lunation".to_string(),
                    glyph: "🌕".to_string(),
                    lens_id: None,
                });
            }
        }

        // 3. Stations retrograde / direct on medium windows
        if (14.0..=4500.0).contains(&span_days) {
            for &bid in &[
                SE_MERCURY as i32,
                SE_VENUS as i32,
                SE_MARS as i32,
                SE_JUPITER as i32,
                SE_SATURN as i32,
            ] {
                let Some(pa) = pa_list.iter().find(|p| p.id == bid) else {
                    continue;
                };
                let Some(pb) = pb_list.iter().find(|p| p.id == bid) else {
                    continue;
                };
                if pa.is_retrograde != pb.is_retrograde {
                    let exact_jd = bisect_crossing_jd(jd_a, jd_b, |t| {
                        planet_lon_speed_for_spec(t, bid, spec)
                            .map(|r| r.1)
                            .unwrap_or(0.0)
                    });
                    let dir_label = if pb.is_retrograde {
                        "Stations Rx"
                    } else {
                        "Stations Direct"
                    };
                    raw.push(TimelineChapterMarker {
                        id: format!("sta_{bid}_{}", exact_jd.round() as i64),
                        jd_ut: exact_jd,
                        progress: 0.0,
                        display_utc: String::new(),
                        title: format!("{} {dir_label}", body_name(bid)),
                        category: "station".to_string(),
                        glyph: planet_glyph_for_id(bid).to_string(),
                        lens_id: None,
                    });
                }
            }
        }

        // 4. Jupiter-Saturn Synodic Alignments on multi-year spans
        if span_days > 450.0
            && let (Some(ja), Some(sa), Some(jb), Some(sb)) = (
                pa_list.iter().find(|p| p.id == SE_JUPITER as i32),
                pa_list.iter().find(|p| p.id == SE_SATURN as i32),
                pb_list.iter().find(|p| p.id == SE_JUPITER as i32),
                pb_list.iter().find(|p| p.id == SE_SATURN as i32),
            )
        {
            let mut diff_a = (ja.lon - sa.lon).rem_euclid(360.0);
            if diff_a > 180.0 {
                diff_a -= 360.0;
            }
            let mut diff_b = (jb.lon - sb.lon).rem_euclid(360.0);
            if diff_b > 180.0 {
                diff_b -= 360.0;
            }
            if (diff_a < 0.0 && diff_b >= 0.0 && (diff_b - diff_a) < 60.0)
                || (diff_a > 0.0 && diff_b <= 0.0 && (diff_a - diff_b) < 60.0)
            {
                let exact_jd = bisect_crossing_jd(jd_a, jd_b, |t| {
                    if let Ok(ps) = crate::analysis::compute_planet_kinematics_with_sidereal(
                        t,
                        &[SE_JUPITER as i32, SE_SATURN as i32],
                        spec.sidereal_ayanamsa,
                        spec.sidereal_config.as_ref(),
                    ) && ps.len() == 2
                    {
                        let mut d = (ps[0].2 - ps[1].2).rem_euclid(360.0);
                        if d > 180.0 {
                            d -= 360.0;
                        }
                        d
                    } else {
                        0.0
                    }
                });
                raw.push(TimelineChapterMarker {
                    id: format!("js_conj_{}", exact_jd.round() as i64),
                    jd_ut: exact_jd,
                    progress: 0.0,
                    display_utc: String::new(),
                    title: "Great Conjunction (Jupiter ☌ Saturn)".to_string(),
                    category: "aspect".to_string(),
                    glyph: "♃☌♄".to_string(),
                    lens_id: None,
                });
            }
        }
    }
}

// ── MULTI-LENS PERSONAL TIMELINE ACTIVITY ENGINES ─────────────────────────────

fn shortest_arc_deg(a: f64, b: f64) -> f64 {
    let mut d = (a - b).abs() % 360.0;
    if d > 180.0 {
        d = 360.0 - d;
    }
    d
}

fn jd_to_naive_dt(jd_ut: f64) -> Option<chrono::NaiveDateTime> {
    let ts = format_deep_time_jd(jd_ut);
    chrono::NaiveDate::from_ymd_opt(ts.year, ts.month, ts.day)
        .and_then(|d| d.and_hms_opt(ts.hour, ts.minute, 0))
}

fn sign_short_abbrev(s: Sign) -> &'static str {
    s.abbr_title()
}

fn zr_angularity_tier(sign: Sign, fortune_sign: Sign) -> u8 {
    let dist = ((sign as i32) - (fortune_sign as i32)).rem_euclid(12);
    match dist {
        0 | 9 => 2,          // 1st or 10th from Fortune (highest angular stakes)
        3 | 6 => 1,          // 4th or 7th from Fortune (angular pivot)
        1 | 4 | 7 | 10 => 3, // Succedent
        _ => 4,              // Cadent
    }
}

fn normalize_activity_scores(raw_scores: &[f64]) -> Vec<f64> {
    let mut min_s = f64::INFINITY;
    let mut max_s = f64::NEG_INFINITY;
    for &s in raw_scores {
        min_s = min_s.min(s);
        max_s = max_s.max(s);
    }
    if !min_s.is_finite() {
        min_s = 0.0;
    }
    if !max_s.is_finite() {
        max_s = 0.0;
    }
    let range = max_s - min_s;
    raw_scores
        .iter()
        .map(|&s| {
            if range > 1e-6 {
                let n = ((s - min_s) / range)
                    .clamp(0.0, 1.0)
                    .powf(0.85)
                    .clamp(0.0, 1.0);
                (n * 1000.0).round() / 1000.0
            } else {
                0.0
            }
        })
        .collect()
}

fn pick_spaced_peaks<F>(
    norm_scores: &[f64],
    sort_keys: &[f64],
    progress_at: &[f64],
    min_norm: f64,
    min_gap: f64,
    dedupe_title_gap: Option<f64>,
    peak_cap: usize,
    mut title_at: F,
) -> Vec<(usize, String)>
where
    F: FnMut(usize) -> Option<String>,
{
    let mut candidates: Vec<(usize, f64)> = Vec::new();
    for i in 0..norm_scores.len() {
        let cur = norm_scores[i];
        if cur < min_norm {
            continue;
        }
        let prev_ok = i == 0 || cur >= norm_scores[i - 1];
        let next_ok = i + 1 == norm_scores.len() || cur >= norm_scores[i + 1];
        if prev_ok && next_ok {
            candidates.push((i, sort_keys[i]));
        }
    }
    candidates.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal));

    let mut chosen: Vec<(f64, String)> = Vec::new();
    let mut out: Vec<(usize, String)> = Vec::new();
    for (idx, _) in candidates {
        let p = progress_at[idx];
        if chosen.iter().any(|(cp, _)| (*cp - p).abs() < min_gap) {
            continue;
        }
        let Some(title) = title_at(idx) else {
            continue;
        };
        if let Some(tgap) = dedupe_title_gap
            && chosen
                .iter()
                .any(|(cp, ct)| ct == &title && (*cp - p).abs() < tgap)
        {
            continue;
        }
        chosen.push((p, title.clone()));
        out.push((idx, title));
        if out.len() >= peak_cap {
            break;
        }
    }
    out
}

fn normalize_and_extract_track_peaks(
    raw_scores: &[f64],
    labels: Vec<Option<String>>,
    sample_jds: &[f64],
    spec: &TimelineSpec,
    id: &str,
    label: &str,
    short_label: &str,
    symbol: &str,
    tradition: &str,
    color_hex: &str,
    description: &str,
    kb_slug: Option<&str>,
    category: &str,
    peak_threshold: f64,
    min_gap: f64,
    peak_cap: usize,
    explicit_chapters: Option<Vec<TimelineChapterMarker>>,
) -> TimelineActivityTrack {
    let span_days = (spec.jd_end_ut - spec.jd_start_ut).max(1.0 / 1440.0);
    let scores = normalize_activity_scores(raw_scores);
    let denom = scores.len().saturating_sub(1).max(1) as f64;
    let progress_at: Vec<f64> = (0..scores.len())
        .map(|i| (i as f64 / denom).clamp(0.0, 1.0))
        .collect();
    let picked = pick_spaced_peaks(
        &scores,
        &scores,
        &progress_at,
        peak_threshold,
        min_gap,
        Some(0.12),
        peak_cap,
        |idx| {
            Some(
                labels
                    .get(idx)
                    .and_then(|o| o.clone())
                    .unwrap_or_else(|| format!("{label} Peak")),
            )
        },
    );
    let mut peak_indices: Vec<usize> = picked.iter().map(|(i, _)| *i).collect();
    let derived_chapters: Vec<TimelineChapterMarker> = picked
        .into_iter()
        .map(|(idx, title)| {
            let jd = sample_jds[idx];
            TimelineChapterMarker {
                id: format!("{id}_pk_{idx}"),
                jd_ut: jd,
                progress: progress_at[idx],
                display_utc: format_deep_time_jd(jd).display_utc,
                title,
                category: category.to_string(),
                glyph: symbol.to_string(),
                lens_id: Some(id.to_string()),
            }
        })
        .collect();
    peak_indices.sort_unstable();

    let mut chapters = explicit_chapters.unwrap_or(derived_chapters);
    for ch in &mut chapters {
        ch.progress = ((ch.jd_ut - spec.jd_start_ut) / span_days).clamp(0.0, 1.0);
        if ch.display_utc.is_empty() {
            ch.display_utc = format_deep_time_jd(ch.jd_ut).display_utc;
        }
        if ch.lens_id.is_none() {
            ch.lens_id = Some(id.to_string());
        }
    }
    chapters.retain(|c| c.jd_ut >= spec.jd_start_ut && c.jd_ut <= spec.jd_end_ut);
    chapters.sort_by(|a, b| {
        a.jd_ut
            .partial_cmp(&b.jd_ut)
            .unwrap_or(std::cmp::Ordering::Equal)
    });
    chapters.truncate(peak_cap);

    TimelineActivityTrack {
        id: id.to_string(),
        label: label.to_string(),
        short_label: short_label.to_string(),
        symbol: symbol.to_string(),
        tradition: tradition.to_string(),
        color_hex: color_hex.to_string(),
        description: description.to_string(),
        scores,
        labels,
        peak_indices,
        chapters,
        kb_slug: kb_slug.map(str::to_string),
    }
}

fn find_zr_active<'a>(periods: &'a [ZRPeriod], jd: f64) -> Option<&'a ZRPeriod> {
    periods.iter().find(|p| jd >= p.start_jd && jd < p.end_jd)
}

fn build_zr_activity_track(
    id: &str,
    label: &str,
    short_label: &str,
    color_hex: &str,
    lot_lon: f64,
    fortune_lon: f64,
    primary: &TimelineReferenceRing,
    sample_jds: &[f64],
    spec: &TimelineSpec,
) -> TimelineActivityTrack {
    let start_sign = Sign::from_index((lot_lon.rem_euclid(360.0) / 30.0).floor() as usize);
    let fortune_sign = Sign::from_index((fortune_lon.rem_euclid(360.0) / 30.0).floor() as usize);
    let lot_tag = if id == "zr_spirit" {
        "Spirit"
    } else {
        "Fortune"
    };

    let mut raw_scores = vec![0.0_f64; sample_jds.len()];
    let mut labels: Vec<Option<String>> = vec![None; sample_jds.len()];
    let mut structural_chapters: Vec<(u8, TimelineChapterMarker)> = Vec::new();

    if let Some(birth_ndt) = jd_to_naive_dt(primary.jd_ut)
        && spec.jd_end_ut > primary.jd_ut
    {
        let span_yrs = ((spec.jd_end_ut - primary.jd_ut).max(360.0) / 360.0)
            .ceil()
            .clamp(1.0, 140.0);
        let l1 = compute_l1(birth_ndt, start_sign, span_yrs);
        let l2 = compute_subperiods(&l1, 2);
        let l2_overlap: Vec<ZRPeriod> = l2
            .iter()
            .filter(|p| {
                p.end_jd >= spec.jd_start_ut - 365.0 && p.start_jd <= spec.jd_end_ut + 365.0
            })
            .cloned()
            .collect();
        let l3 = compute_subperiods(&l2_overlap, 3);

        for (i, &jd) in sample_jds.iter().enumerate() {
            if jd < primary.jd_ut {
                continue;
            }
            let Some(p1) = find_zr_active(&l1, jd) else {
                continue;
            };
            let t1 = zr_angularity_tier(p1.sign, fortune_sign);
            let mut s = match t1 {
                2 => 3.8,
                1 => 3.1,
                3 => 1.0,
                _ => 0.25,
            };

            let p2 = find_zr_active(&l2, jd);
            let t2 = p2
                .map(|p| zr_angularity_tier(p.sign, fortune_sign))
                .unwrap_or(4);
            if let Some(p2) = p2 {
                s += match t2 {
                    2 => 3.2,
                    1 => 2.6,
                    3 => 0.8,
                    _ => 0.2,
                };
                if p2.is_lob {
                    s += 3.6;
                }
                if t1 <= 2 && t2 <= 2 {
                    s += 2.4; // Major double-angular peak
                }
            }

            let p3 = find_zr_active(&l3, jd);
            let t3 = p3
                .map(|p| zr_angularity_tier(p.sign, fortune_sign))
                .unwrap_or(4);
            if let Some(p3) = p3 {
                s += match t3 {
                    2 => 1.5,
                    1 => 1.2,
                    3 => 0.3,
                    _ => 0.1,
                };
                if p3.is_lob {
                    s += 1.6;
                }
                if t1 <= 2 && t2 <= 2 && t3 <= 2 {
                    s += 1.3;
                }
            }

            raw_scores[i] = s;
            let s1 = sign_short_abbrev(p1.sign);
            let s2 = p2.map(|p| sign_short_abbrev(p.sign)).unwrap_or("--");
            let lob_tag = if p2.is_some_and(|p| p.is_lob) {
                " LB"
            } else if t1 <= 2 && t2 <= 2 {
                " PEAK"
            } else {
                ""
            };
            labels[i] = Some(format!("℧ {short_label}{lob_tag} • {s1}/{s2}"));
        }

        // Promote structural L1/L2 Loosing-of-the-Bond & Angular peak entries inside window
        for (idx, p2) in l2.iter().enumerate() {
            if p2.start_jd < spec.jd_start_ut || p2.start_jd > spec.jd_end_ut {
                continue;
            }
            let p1_opt = p2.parent.and_then(|pi| l1.get(pi));
            let t1 = p1_opt
                .map(|p| zr_angularity_tier(p.sign, fortune_sign))
                .unwrap_or(4);
            let t2 = zr_angularity_tier(p2.sign, fortune_sign);
            if p2.is_lob || (t1 <= 2 && t2 <= 2) || t2 == 2 {
                let rank = if p2.is_lob {
                    0
                } else if t1 <= 2 && t2 <= 2 {
                    1
                } else {
                    2
                };
                let s1 = p1_opt.map(|p| format!("{:?}", p.sign)).unwrap_or_default();
                let s2 = format!("{:?}", p2.sign);
                let title = if p2.is_lob {
                    format!("ZR {lot_tag} LB -> {s2}")
                } else {
                    format!("ZR {lot_tag} {s1}/{s2}")
                };
                structural_chapters.push((
                    rank,
                    TimelineChapterMarker {
                        id: format!("{id}_l2_{idx}"),
                        jd_ut: p2.start_jd,
                        progress: 0.0,
                        display_utc: String::new(),
                        title,
                        category: "zr".to_string(),
                        glyph: "℧".to_string(),
                        lens_id: Some(id.to_string()),
                    },
                ));
            }
        }
        if structural_chapters.len() < 3 {
            for (idx, p3) in l3.iter().enumerate() {
                if p3.start_jd < spec.jd_start_ut || p3.start_jd > spec.jd_end_ut {
                    continue;
                }
                let t3 = zr_angularity_tier(p3.sign, fortune_sign);
                if p3.is_lob || t3 == 2 {
                    let s3 = format!("{:?}", p3.sign);
                    let title = if p3.is_lob {
                        format!("ZR {lot_tag} L3 LB -> {s3}")
                    } else {
                        format!("ZR {lot_tag} L3 {s3}")
                    };
                    structural_chapters.push((
                        if p3.is_lob { 2 } else { 3 },
                        TimelineChapterMarker {
                            id: format!("{id}_l3_{idx}"),
                            jd_ut: p3.start_jd,
                            progress: 0.0,
                            display_utc: String::new(),
                            title,
                            category: "zr".to_string(),
                            glyph: "℧".to_string(),
                            lens_id: Some(id.to_string()),
                        },
                    ));
                }
            }
        }
    }

    structural_chapters.sort_by(|a, b| {
        a.0.cmp(&b.0).then_with(|| {
            a.1.jd_ut
                .partial_cmp(&b.1.jd_ut)
                .unwrap_or(std::cmp::Ordering::Equal)
        })
    });
    let span_days = (spec.jd_end_ut - spec.jd_start_ut).max(1.0);
    let min_jd_gap = (span_days * 0.03).max(2.0);
    let mut picked: Vec<TimelineChapterMarker> = Vec::new();
    for (_, ch) in structural_chapters {
        if picked
            .iter()
            .any(|e| (e.jd_ut - ch.jd_ut).abs() < min_jd_gap)
        {
            continue;
        }
        picked.push(ch);
        if picked.len() >= 10 {
            break;
        }
    }

    normalize_and_extract_track_peaks(
        &raw_scores,
        labels,
        sample_jds,
        spec,
        id,
        label,
        short_label,
        "℧",
        "hellenistic",
        color_hex,
        &format!(
            "Hellenistic Zodiacal Releasing from Lot of {lot_tag}: highlights angular 1st/10th/4th/7th peak chapters relative to Fortune and Loosing-of-the-Bond shifts."
        ),
        Some("kb://traditions/zodiacal-releasing"),
        "zr",
        0.45,
        0.04,
        10,
        if picked.is_empty() {
            None
        } else {
            Some(picked)
        },
    )
}

fn build_progressions_and_solar_arc_tracks(
    want_prog: bool,
    want_sa: bool,
    primary: &TimelineReferenceRing,
    sample_jds: &[f64],
    spec: &TimelineSpec,
) -> (Option<TimelineActivityTrack>, Option<TimelineActivityTrack>) {
    const PROG_BODIES: [i32; 5] = [
        SE_SUN as i32,
        SE_MOON as i32,
        SE_MERCURY as i32,
        SE_VENUS as i32,
        SE_MARS as i32,
    ];
    let n = sample_jds.len();
    let step_years = ((spec.jd_end_ut - spec.jd_start_ut).max(1.0)
        / (n.saturating_sub(1).max(1) as f64))
        / 365.24219878;
    let birth_jd = primary.jd_ut;

    #[derive(Clone)]
    struct ProgKinematics {
        id: i32,
        name: String,
        lon: f64,
        speed_lon: f64,
    }

    let prog_positions: Vec<Option<Vec<ProgKinematics>>> = sample_jds
        .par_iter()
        .map(|&jd| {
            let yrs = (jd - birth_jd) / 365.24219878;
            if !(0.0..=130.0).contains(&yrs) {
                return None;
            }
            crate::analysis::compute_planet_kinematics_with_sidereal(
                birth_jd + yrs,
                &PROG_BODIES,
                spec.sidereal_ayanamsa,
                spec.sidereal_config.as_ref(),
            )
            .ok()
            .map(|rows| {
                rows.into_iter()
                    .map(|(id, name, lon, speed_lon)| ProgKinematics {
                        id,
                        name,
                        lon,
                        speed_lon,
                    })
                    .collect()
            })
        })
        .collect();

    let natal_sun_lon = primary
        .planets
        .iter()
        .find(|p| p.id == SE_SUN as i32)
        .map(|p| p.lon)
        .unwrap_or(0.0);

    let prog_track = if want_prog {
        let mut raw_scores = vec![0.0_f64; n];
        let mut labels: Vec<Option<String>> = vec![None; n];
        let moon_orb = (step_years * 13.2 * 0.65).clamp(5.0, 12.0);
        let fast_orb = (step_years * 1.2 * 0.70).clamp(1.5, 4.5);

        for i in 0..n {
            let Some(ref pos) = prog_positions[i] else {
                continue;
            };
            let sun = pos.iter().find(|p| p.id == SE_SUN as i32);
            let moon = pos.iter().find(|p| p.id == SE_MOON as i32);
            let mut score = 0.0_f64;
            let mut best_w = 0.0_f64;
            let mut best_lbl: Option<String> = None;

            if let (Some(s), Some(m)) = (sun, moon) {
                let d_phase = shortest_arc_deg(m.lon, s.lon);
                if d_phase <= moon_orb {
                    let t = (1.0 - d_phase / moon_orb).clamp(0.0, 1.0);
                    let val = 4.8 * t * t;
                    score += val;
                    if val > best_w {
                        best_w = val;
                        best_lbl = Some("☽☌☉ Progressed New Moon".to_string());
                    }
                } else if (180.0 - d_phase).abs() <= moon_orb {
                    let t = (1.0 - (180.0 - d_phase).abs() / moon_orb).clamp(0.0, 1.0);
                    let val = 4.0 * t * t;
                    score += val;
                    if val > best_w {
                        best_w = val;
                        best_lbl = Some("☽☍☉ Progressed Full Moon".to_string());
                    }
                }
            }

            // Secondary Progressed Mercury/Venus/Mars stations & sign ingresses
            for bp in pos {
                if bp.id == SE_MERCURY as i32 || bp.id == SE_VENUS as i32 || bp.id == SE_MARS as i32
                {
                    let rx_flip = i > 0
                        && prog_positions[i - 1]
                            .as_ref()
                            .and_then(|prev| prev.iter().find(|p| p.id == bp.id))
                            .is_some_and(|prev| (prev.speed_lon < 0.0) != (bp.speed_lon < 0.0));
                    if rx_flip || bp.speed_lon.abs() < 0.06 {
                        let val = 4.2;
                        score += val;
                        if val > best_w {
                            best_w = val;
                            let dir = if bp.speed_lon < 0.0 {
                                "Stations Rx"
                            } else {
                                "Stations Direct"
                            };
                            best_lbl = Some(format!(
                                "{} Prog. {} {dir}",
                                planet_glyph_for_id(bp.id),
                                bp.name
                            ));
                        }
                    }
                }
                let sign_change = i > 0
                    && prog_positions[i - 1]
                        .as_ref()
                        .and_then(|prev| prev.iter().find(|p| p.id == bp.id))
                        .is_some_and(|prev| (prev.lon / 30.0).floor() != (bp.lon / 30.0).floor());
                if sign_change && bp.id != SE_MOON as i32 {
                    let val = if bp.id == SE_SUN as i32 { 2.8 } else { 1.8 };
                    score += val;
                    if val > best_w {
                        best_w = val;
                        let s_idx = (bp.lon.rem_euclid(360.0) / 30.0).floor() as u8;
                        best_lbl = Some(format!(
                            "{}→ Prog. {} in {}",
                            planet_glyph_for_id(bp.id),
                            bp.name,
                            sign_short_name(s_idx)
                        ));
                    }
                }

                // Progressed -> Natal personal/angle hits
                let is_moon = bp.id == SE_MOON as i32;
                let max_orb = if is_moon { moon_orb } else { fast_orb };
                for natal in &primary.planets {
                    if !is_personal_natal_body(natal.id) && natal.id != SE_SATURN as i32 {
                        continue;
                    }
                    for (asp_name, asp_g, exact, asp_w) in [
                        ("Conjunction", "☌", 0.0, 1.5),
                        ("Opposition", "☍", 180.0, 1.35),
                        ("Square", "□", 90.0, 1.2),
                        ("Trine", "△", 120.0, 0.8),
                    ] {
                        if is_moon && asp_name == "Trine" {
                            continue;
                        }
                        if let Some((_, t_sq)) = eval_aspect_orb(bp.lon, natal.lon, exact, max_orb)
                        {
                            let val = (if is_moon { 1.6 } else { 2.6 }) * asp_w * t_sq;
                            score += val;
                            if val > best_w {
                                best_w = val;
                                best_lbl = Some(format!("P.{} {asp_g} {}", bp.name, natal.name));
                            }
                            break;
                        }
                    }
                }
                if primary.has_houses {
                    for (ang_name, ang_lon) in [("ASC", primary.asc), ("MC", primary.mc)] {
                        for (asp_g, exact, asp_w) in
                            [("☌", 0.0, 1.55), ("☍", 180.0, 1.3), ("□", 90.0, 1.2)]
                        {
                            if let Some((_, t_sq)) =
                                eval_aspect_orb(bp.lon, ang_lon, exact, max_orb)
                            {
                                let val = (if is_moon { 1.5 } else { 2.5 }) * asp_w * t_sq;
                                score += val;
                                if val > best_w {
                                    best_w = val;
                                    best_lbl = Some(format!("P.{} {asp_g} {ang_name}", bp.name));
                                }
                                break;
                            }
                        }
                    }
                }
            }
            raw_scores[i] = score;
            labels[i] = best_lbl;
        }

        Some(normalize_and_extract_track_peaks(
            &raw_scores,
            labels,
            sample_jds,
            spec,
            "progressions",
            "Secondary Progressions",
            "Progressions",
            "◐",
            "modern",
            "#F472B6",
            "Day-for-a-Year Secondary Progressions: Progressed New/Full Moons, Mercury/Venus/Mars stations, sign ingresses & natal aspects.",
            Some("kb://bodies/moon"),
            "progression",
            0.40,
            0.045,
            10,
            None,
        ))
    } else {
        None
    };

    let sa_track = if want_sa {
        let mut raw_scores = vec![0.0_f64; n];
        let mut labels: Vec<Option<String>> = vec![None; n];
        let sa_major_orb = (step_years * 0.72).clamp(1.2, 2.5);
        let sa_octile_orb = (step_years * 0.50).clamp(0.75, 1.5);

        for i in 0..n {
            let Some(ref pos) = prog_positions[i] else {
                continue;
            };
            let Some(p_sun) = pos.iter().find(|p| p.id == SE_SUN as i32) else {
                continue;
            };
            let arc = (p_sun.lon - natal_sun_lon).rem_euclid(360.0);
            if arc < 0.3 {
                continue;
            }
            let mut score = 0.0_f64;
            let mut best_w = 0.0_f64;
            let mut best_lbl: Option<String> = None;

            let include_sa_body = |id: i32| -> bool {
                is_personal_natal_body(id)
                    || id == SE_SATURN as i32
                    || id == SE_URANUS as i32
                    || id == SE_NEPTUNE as i32
                    || id == SE_PLUTO as i32
                    || id == SE_TRUE_NODE as i32
                    || id == crate::bodies::SOUTH_NODE_ID
            };
            let mut directed: Vec<(String, i32, f64)> = primary
                .planets
                .iter()
                .filter(|p| include_sa_body(p.id))
                .map(|p| (p.name.clone(), p.id, (p.lon + arc).rem_euclid(360.0)))
                .collect();
            if primary.has_houses {
                directed.push(("ASC".to_string(), -1, (primary.asc + arc).rem_euclid(360.0)));
                directed.push(("MC".to_string(), -2, (primary.mc + arc).rem_euclid(360.0)));
            }

            let mut targets: Vec<(String, i32, f64)> = primary
                .planets
                .iter()
                .filter(|p| include_sa_body(p.id))
                .map(|p| (p.name.clone(), p.id, p.lon))
                .collect();
            if primary.has_houses {
                targets.push(("ASC".to_string(), -1, primary.asc));
                targets.push(("MC".to_string(), -2, primary.mc));
            }

            for (da_name, da_id, da_lon) in &directed {
                for (tb_name, tb_id, tb_lon) in &targets {
                    let same = da_name == tb_name;
                    for (asp_g, exact, max_orb, asp_w) in [
                        ("☌", 0.0, sa_major_orb, 1.55),
                        ("☍", 180.0, sa_major_orb, 1.35),
                        ("□", 90.0, sa_major_orb, 1.25),
                        ("∠", 45.0, sa_octile_orb, 0.90),
                        ("⚼", 135.0, sa_octile_orb, 0.85),
                    ] {
                        if same && exact == 0.0 {
                            continue;
                        }
                        if let Some((_, t_sq)) = eval_aspect_orb(*da_lon, *tb_lon, exact, max_orb) {
                            let angle_mult = if *da_id < 0 || *tb_id < 0 { 1.45 } else { 1.0 };
                            let val = 2.6 * asp_w * angle_mult * t_sq;
                            score += val;
                            if val > best_w {
                                best_w = val;
                                best_lbl = Some(format!("SA {da_name} {asp_g} {tb_name}"));
                            }
                            break;
                        }
                    }
                }
            }
            raw_scores[i] = score;
            labels[i] = best_lbl;
        }

        Some(normalize_and_extract_track_peaks(
            &raw_scores,
            labels,
            sample_jds,
            spec,
            "solar_arc",
            "Solar Arc Directions",
            "Solar Arc",
            "⌖",
            "uranian",
            "#FBBF24",
            "Symbolic Solar Arc Directions (~1°/year): highlights hard 0°/45°/90°/135°/180° directed contacts onto natal planets & angles.",
            Some("kb://traditions/uranian-midpoints-90-dial"),
            "solar_arc",
            0.38,
            0.045,
            10,
            None,
        ))
    } else {
        None
    };

    (prog_track, sa_track)
}

fn build_profection_firdaria_track(
    primary: &TimelineReferenceRing,
    sample_jds: &[f64],
    spec: &TimelineSpec,
) -> TimelineActivityTrack {
    let span_days = (spec.jd_end_ut - spec.jd_start_ut).max(1.0);
    let birth_jd = primary.jd_ut;
    let asc_sign_idx = (primary.asc.rem_euclid(360.0) / 30.0).floor() as u32 % 12;
    let firdaria_sched = if primary.is_day_chart {
        &DIURNAL_FIRDARIA
    } else {
        &NOCTURNAL_FIRDARIA
    };

    let mut raw_scores = vec![0.0_f64; sample_jds.len()];
    let mut labels: Vec<Option<String>> = vec![None; sample_jds.len()];
    let mut chapters: Vec<TimelineChapterMarker> = Vec::new();
    let mut prev_major: Option<&str> = None;
    let mut prev_age: Option<u32> = None;

    for (i, &jd) in sample_jds.iter().enumerate() {
        let age_f = (jd - birth_jd) / 365.24219878;
        if age_f < 0.0 || age_f > 120.99 {
            continue;
        }
        let age = (age_f.floor() as u32).min(120);
        let house_idx = (age % 12) as usize;
        let prof = &PROFECTION_HOUSES[house_idx];
        let fird = compute_firdaria_for_year(age, firdaria_sched);

        let angular_prof = matches!(house_idx, 0 | 3 | 6 | 9);
        let mut s = if angular_prof { 2.2 } else { 0.8 };
        if primary.has_houses {
            let prof_sign = (asc_sign_idx + house_idx as u32) % 12;
            let occ_count = primary
                .planets
                .iter()
                .filter(|p| p.id <= SE_SATURN as i32 && (p.sign_index as u32 % 12) == prof_sign)
                .count();
            s += occ_count as f64 * 1.1;
        }
        if fird.is_major_start {
            s += 3.8;
        } else if span_days <= 25.0 * 365.25 && fird.has_sub_handoff {
            s += 1.6;
        }
        if age % 12 == 0 && age > 0 {
            s += 1.4; // 1st-House Profection new 12-year cycle
        }

        raw_scores[i] = s;
        labels[i] = Some(format!(
            "Age {age} • {}H Prof. • {}",
            prof.ordinal, fird.short_label
        ));

        let major_changed = prev_major.is_some_and(|m| m != fird.major);
        let angular_new_age = prev_age != Some(age) && (angular_prof || fird.is_major_start);
        if major_changed || (span_days <= 40.0 * 365.25 && angular_new_age) {
            let exact_yr_jd = birth_jd + (age as f64) * 365.24219878;
            let ch_jd = if major_changed {
                exact_yr_jd.clamp(spec.jd_start_ut, spec.jd_end_ut)
            } else {
                jd
            };
            let title = if major_changed || fird.is_major_start {
                format!("Age {age}: Firdaria -> {}", fird.major)
            } else {
                format!("Age {age}: {}H Profection", prof.ordinal)
            };
            if !chapters
                .iter()
                .any(|c| (c.jd_ut - ch_jd).abs() < (span_days * 0.04).max(30.0))
            {
                chapters.push(TimelineChapterMarker {
                    id: format!("prof_age_{age}_{i}"),
                    jd_ut: ch_jd,
                    progress: 0.0,
                    display_utc: String::new(),
                    title,
                    category: "profection".to_string(),
                    glyph: "⏳".to_string(),
                    lens_id: Some("profections".to_string()),
                });
            }
        }
        prev_major = Some(fird.major);
        prev_age = Some(age);
    }

    normalize_and_extract_track_peaks(
        &raw_scores,
        labels,
        sample_jds,
        spec,
        "profections",
        "Profections & Firdaria",
        "Prof/Firdaria",
        "⏳",
        "medieval",
        "#F59E0B",
        "Annual Profections (12-year house wheel) paired with Sect-specific 75-year Firdaria Major & Chaldean sub-lord transitions.",
        Some("kb://traditions/annual-profections"),
        "profection",
        0.40,
        0.04,
        10,
        if chapters.is_empty() {
            None
        } else {
            Some(chapters)
        },
    )
}

fn build_personal_activity_tracks(
    spec: &TimelineSpec,
    reference_rings: &[TimelineReferenceRing],
    sample_jds: &[f64],
    transits_scores: &[f64],
    transits_labels: &[Option<String>],
    transits_chapters: &[TimelineChapterMarker],
) -> Vec<TimelineActivityTrack> {
    let Some(primary) = reference_rings.first() else {
        return Vec::new();
    };
    let wants = |id: &str| -> bool {
        if spec.activity_lenses.is_empty() {
            return true;
        }
        spec.activity_lenses.iter().any(|l| {
            l.eq_ignore_ascii_case("all")
                || crate::ui_theme::normalize_timeline_lens_id(l).as_deref() == Some(id)
        })
    };

    let mut tracks = Vec::new();
    if wants("transits") {
        let chs: Vec<TimelineChapterMarker> = transits_chapters
            .iter()
            .filter(|c| matches!(c.category.as_str(), "peak" | "return" | "custom"))
            .cloned()
            .map(|mut c| {
                c.lens_id = Some("transits".to_string());
                c
            })
            .collect();
        tracks.push(normalize_and_extract_track_peaks(
            transits_scores,
            transits_labels.to_vec(),
            sample_jds,
            spec,
            "transits",
            "Personal Transits & Returns",
            "Transits",
            "🪐",
            "modern",
            "#38BDF8",
            "Transiting planets activating natal luminaries, personal planets, angles, and planetary returns.",
            Some("kb://transits/saturn-return"),
            "peak",
            0.36,
            0.04,
            12,
            Some(chs),
        ));
    }

    if primary.has_houses {
        if let (true, Some(spirit), Some(fortune)) =
            (wants("zr_spirit"), primary.spirit_lon, primary.fortune_lon)
        {
            tracks.push(build_zr_activity_track(
                "zr_spirit",
                "ZR Spirit (Hellenistic Peak)",
                "ZR Spirit",
                "#B57BFF",
                spirit,
                fortune,
                primary,
                sample_jds,
                spec,
            ));
        }
        if let (true, Some(fortune)) = (wants("zr_fortune"), primary.fortune_lon) {
            tracks.push(build_zr_activity_track(
                "zr_fortune",
                "ZR Fortune (Health & Circumstance)",
                "ZR Fortune",
                "#2DD4BF",
                fortune,
                fortune,
                primary,
                sample_jds,
                spec,
            ));
        }
    }

    let want_prog = wants("progressions");
    let want_sa = wants("solar_arc");
    if want_prog || want_sa {
        let (prog_t, sa_t) =
            build_progressions_and_solar_arc_tracks(want_prog, want_sa, primary, sample_jds, spec);
        if let Some(t) = prog_t {
            tracks.push(t);
        }
        if let Some(t) = sa_t {
            tracks.push(t);
        }
    }

    if wants("profections") {
        tracks.push(build_profection_firdaria_track(primary, sample_jds, spec));
    }

    tracks
}

pub fn build_timeline_manifest(spec: TimelineSpec) -> Result<TimelineManifest, String> {
    let spec = spec.normalized();
    let span_days = (spec.jd_end_ut - spec.jd_start_ut).max(1.0 / 1440.0);
    let count = spec.keyframe_count;
    let bodies = spec.effective_bodies().to_vec();
    let eff_lat = if spec.has_location { spec.lat } else { 0.0 };
    let eff_lon = if spec.has_location { spec.lon } else { 0.0 };
    let eff_hsys = if spec.has_location {
        spec.hsys.as_str()
    } else {
        "W"
    };

    let reference_rings = resolve_reference_rings(&spec, &bodies);
    let activity_mode = effective_activity_mode(&spec, &reference_rings);

    let sample_jds: Vec<f64> = (0..count)
        .map(|i| spec.jd_start_ut + span_days * (i as f64 / (count - 1).max(1) as f64))
        .collect();

    let results: Vec<Result<(f64, crate::analysis::FullChartAnalysis), String>> = sample_jds
        .par_iter()
        .map(|&jd| {
            let analysis = compute_full_chart_analysis_with_sidereal(
                jd,
                eff_lat,
                eff_lon,
                eff_hsys,
                spec.sidereal_ayanamsa,
                spec.sidereal_config.as_ref(),
                &bodies,
            )
            .or_else(|_| {
                compute_full_chart_analysis_with_sidereal(
                    jd,
                    eff_lat,
                    eff_lon,
                    "W",
                    spec.sidereal_ayanamsa,
                    spec.sidereal_config.as_ref(),
                    &bodies,
                )
            })?;
            Ok((jd, analysis))
        })
        .collect();

    struct PendingKeyframe {
        kf: TimelineKeyframe,
        chapter_title: Option<String>,
        glyph: String,
        is_return: bool,
    }

    let mut pending = Vec::with_capacity(count);
    let mut chapter_samples: Vec<(f64, Vec<AnalyzedPlanet>)> = Vec::with_capacity(count);
    let mut min_score = f64::INFINITY;
    let mut max_score = f64::NEG_INFINITY;

    for (idx, res) in results.into_iter().enumerate() {
        let (jd, analysis) = res?;
        let progress = (idx as f64 / (count - 1).max(1) as f64).clamp(0.0, 1.0);
        let sun_sign = analysis
            .planets
            .iter()
            .find(|p| p.id == SE_SUN as i32 || p.name == "Sun")
            .map(|p| p.sign_name.clone())
            .unwrap_or_default();
        let moon_sign = analysis
            .planets
            .iter()
            .find(|p| p.id == SE_MOON as i32 || p.name == "Moon")
            .map(|p| p.sign_name.clone())
            .unwrap_or_default();
        let (moon_phase_angle, _) = moon_phase_from_planets(jd, &analysis.planets);
        let bucket = score_bucket_activity(
            &analysis.planets,
            moon_phase_angle,
            &reference_rings,
            &activity_mode,
            span_days,
        );
        if bucket.score < min_score {
            min_score = bucket.score;
        }
        if bucket.score > max_score {
            max_score = bucket.score;
        }
        let retrograde_count = analysis
            .planets
            .iter()
            .filter(|p| p.is_retrograde)
            .count()
            .min(255) as u8;

        pending.push(PendingKeyframe {
            kf: TimelineKeyframe {
                index: idx,
                progress,
                jd_ut: jd,
                display_utc: format_deep_time_jd(jd).display_utc,
                sun_sign,
                moon_sign,
                moon_phase_angle,
                tight_aspect_score: 0.0,
                activity_score: bucket.score,
                activity_normalized: 0.0,
                activity_label: bucket.label,
                is_activity_peak: false,
                retrograde_count,
            },
            chapter_title: bucket.chapter_title,
            glyph: bucket.glyph,
            is_return: bucket.is_return,
        });
        chapter_samples.push((jd, analysis.planets));
    }

    let _ = (min_score, max_score);
    let raw_scores: Vec<f64> = pending.iter().map(|e| e.kf.activity_score).collect();
    let norm_scores = normalize_activity_scores(&raw_scores);
    for (entry, &norm) in pending.iter_mut().zip(norm_scores.iter()) {
        entry.kf.activity_normalized = norm;
        entry.kf.tight_aspect_score = norm;
    }

    // Identify well-spaced local activity maxima & promote into quick-jump transit buttons
    let is_transits_mode = activity_mode == "transits";
    let promote_transit_buttons = !is_transits_mode || span_days <= 210.0 * 365.25;
    let peak_norm_threshold = if is_transits_mode { 0.36 } else { 0.48 };
    let peak_min_gap = if is_transits_mode { 0.04 } else { 0.035 };
    let peak_cap = if is_transits_mode { 12 } else { 10 };
    let progress_at: Vec<f64> = pending.iter().map(|e| e.kf.progress).collect();

    let picked = pick_spaced_peaks(
        &norm_scores,
        &raw_scores,
        &progress_at,
        peak_norm_threshold,
        peak_min_gap,
        if is_transits_mode { Some(0.12) } else { None },
        peak_cap,
        |idx| {
            if is_transits_mode && pending[idx].kf.activity_label.is_none() {
                return None;
            }
            pending[idx]
                .chapter_title
                .clone()
                .or_else(|| pending[idx].kf.activity_label.clone())
        },
    );

    let mut extra_peaks: Vec<TimelineChapterMarker> = Vec::new();
    for (idx, title) in picked {
        pending[idx].kf.is_activity_peak = true;
        if promote_transit_buttons {
            extra_peaks.push(TimelineChapterMarker {
                id: format!("peak_{idx}"),
                jd_ut: pending[idx].kf.jd_ut,
                progress: pending[idx].kf.progress,
                display_utc: pending[idx].kf.display_utc.clone(),
                title,
                category: if pending[idx].is_return {
                    "return".to_string()
                } else {
                    "peak".to_string()
                },
                glyph: pending[idx].glyph.clone(),
                lens_id: None,
            });
        }
    }

    let keyframes: Vec<TimelineKeyframe> = pending.into_iter().map(|e| e.kf).collect();
    let chapters =
        build_chapters_from_samples(&spec, &chapter_samples, extra_peaks, &activity_mode);
    let activity_tracks = if activity_mode == "transits" && !reference_rings.is_empty() {
        let t_scores: Vec<f64> = keyframes.iter().map(|k| k.activity_score).collect();
        let t_labels: Vec<Option<String>> =
            keyframes.iter().map(|k| k.activity_label.clone()).collect();
        build_personal_activity_tracks(
            &spec,
            &reference_rings,
            &sample_jds,
            &t_scores,
            &t_labels,
            &chapters,
        )
    } else {
        Vec::new()
    };
    let reference_planets = reference_rings
        .first()
        .map(|r| r.planets.clone())
        .unwrap_or_default();

    Ok(TimelineManifest {
        start_display_utc: format_deep_time_jd(spec.jd_start_ut).display_utc,
        end_display_utc: format_deep_time_jd(spec.jd_end_ut).display_utc,
        span_days,
        span_human_label: format_span_human_label(span_days),
        spec,
        reference_planets,
        reference_rings,
        activity_mode,
        peak_activity_score: (max_score * 100.0).round() / 100.0,
        ephemeris_min_jd: DE441_SEARCH_MIN_JD,
        ephemeris_max_jd: DE441_SEARCH_MAX_JD,
        keyframes,
        chapters,
        activity_tracks,
    })
}

/// Automatically constructs reusable astrological timelines (Mundane Year,
/// Lunation Cycle, Decade, Century, Saturn Return Window, 120-Year Case Lifecycle,
/// or Full DE441 Ephemeris Span).
pub fn generate_auto_timeline(req: &AutoTimelineRequest) -> Result<TimelineManifest, String> {
    let kind_norm = req.kind.trim().to_ascii_lowercase().replace('-', "_");
    let now_jd = current_utc_jd();
    let now_stamp = format_deep_time_jd(now_jd);

    let mut case_jd: Option<f64> = req.center_jd_ut;
    let mut case_lat = req.lat.unwrap_or(51.4779);
    let mut case_lon = req.lon.unwrap_or(-0.0015);
    let mut case_has_loc = req.has_location.unwrap_or(true);
    let mut case_loc_name = req.location_name.clone();
    let mut case_hsys = req.hsys.clone().unwrap_or_else(default_hsys);
    let mut case_ayan = req.sidereal_ayanamsa;
    let mut case_sid_cfg = req.sidereal_config.clone();
    let mut case_label: Option<String> = None;

    if let Some(ref cid) = req.case_id
        && let Some(case) = get_case(cid)
    {
        let rec = req
            .chart_id
            .as_deref()
            .and_then(|chid| case.charts.iter().find(|c| c.id == chid))
            .or_else(|| case.charts.first());
        if let Some(ch) = rec {
            case_label = Some(format!("{} ({})", case.title, ch.label));
            if case_jd.is_none() {
                case_jd = Some(ch.jd_ut);
            }
            if req.has_location.is_none() {
                case_has_loc = ch.has_houses && ch.lat.is_some() && ch.lon.is_some();
            }
            if req.lat.is_none()
                && let Some(la) = ch.lat
            {
                case_lat = la;
            }
            if req.lon.is_none()
                && let Some(lo) = ch.lon
            {
                case_lon = lo;
            }
            if case_loc_name.is_none() {
                case_loc_name = ch.location_name.clone();
            }
            if req.hsys.is_none() {
                case_hsys = ch.hsys.clone();
            }
            if case_ayan.is_none() {
                case_ayan = ch.sidereal_ayanamsa;
            }
            if case_sid_cfg.is_none() {
                case_sid_cfg = ch.sidereal_config.clone();
            }
            let _ = record_to_chart_input;
        }
    }

    let base_jd = case_jd.unwrap_or(now_jd);
    let base_year = req
        .year
        .unwrap_or_else(|| format_deep_time_jd(base_jd).year);
    let mut auto_keyframes = DEFAULT_TIMELINE_KEYFRAMES;

    let (title, jd_start, jd_end, ref_jd, custom_chapters) = match kind_norm.as_str() {
        "current_year" | "year" => {
            let y = req.year.unwrap_or(now_stamp.year);
            (
                Some(format!("Year {y} Timeline")),
                gregorian_year_to_jd(y, 1, 1),
                gregorian_year_to_jd(y + 1, 1, 1),
                None,
                Vec::new(),
            )
        }
        "lunation_window" | "lunation" | "lunar_cycle" => (
            Some("30-Day Lunation Cycle".to_string()),
            base_jd - 15.0,
            base_jd + 15.0,
            None,
            Vec::new(),
        ),
        "decade" => {
            let y = req.year.unwrap_or(base_year);
            (
                Some(format!("{y}–{} Decade Timeline", y + 10)),
                gregorian_year_to_jd(y, 1, 1),
                gregorian_year_to_jd(y + 10, 1, 1),
                None,
                Vec::new(),
            )
        }
        "century" => {
            let y = req.year.unwrap_or(base_year);
            (
                Some(format!("{y}–{} Century Timeline", y + 100)),
                gregorian_year_to_jd(y, 1, 1),
                gregorian_year_to_jd(y + 100, 1, 1),
                None,
                Vec::new(),
            )
        }
        "saturn_return" | "uranus_opposition" | "chiron_return" | "nodal_return" => {
            let q = build_preset_pattern_query(
                &kind_norm,
                req.case_id.as_deref(),
                req.chart_id.as_deref(),
                Some(base_jd),
                case_ayan,
                case_sid_cfg.clone(),
            )?;
            let res = find_celestial_patterns(&q)?;
            let mut chapters = Vec::new();
            let (win_start, win_end) = if let Some(first) = res.matches.first() {
                for (i, pass) in first.exact_passes.iter().enumerate() {
                    chapters.push(TimelineChapterMarker {
                        id: format!("ret_pass_{i}"),
                        jd_ut: pass.jd_ut,
                        progress: 0.0,
                        display_utc: pass.date_utc.clone(),
                        title: format!("Exact Pass {}", i + 1),
                        category: "return".to_string(),
                        glyph: "♄".to_string(),
                        lens_id: None,
                    });
                }
                (first.start_jd - 60.0, first.end_jd + 60.0)
            } else {
                let fallback_center = base_jd + 29.457 * 365.25;
                (fallback_center - 400.0, fallback_center + 400.0)
            };
            (
                Some(format!(
                    "{} Timeline{}",
                    kind_norm.replace('_', " ").to_uppercase(),
                    case_label
                        .as_deref()
                        .map(|l| format!(" • {l}"))
                        .unwrap_or_default()
                )),
                win_start,
                win_end,
                Some(base_jd),
                chapters,
            )
        }
        "rolling_transit_window" | "rolling_transits" | "transit_horizon" => {
            let years = req.span_years.unwrap_or(10.0).clamp(0.5, 60.0);
            let half_days = (years * 365.25) * 0.5;
            let center = if let Some(explicit_center) = req.center_jd_ut {
                explicit_center
            } else if req.case_id.is_some() && (now_jd - base_jd).abs() <= 150.0 * 365.25 {
                now_jd
            } else {
                base_jd
            };
            let jd_start =
                (center - half_days).clamp(DE441_SEARCH_MIN_JD, DE441_SEARCH_MAX_JD - 30.0);
            let jd_end = (center + half_days).clamp(jd_start + 30.0, DE441_SEARCH_MAX_JD);
            auto_keyframes = 161;
            let mut chapters = Vec::new();
            if req.case_id.is_some() {
                for (i, (label, yrs, glyph)) in LIFECYCLE_MILESTONES.iter().enumerate() {
                    let jd = base_jd + yrs * 365.25;
                    if jd >= jd_start && jd <= jd_end {
                        chapters.push(TimelineChapterMarker {
                            id: format!("rolling_{i}"),
                            jd_ut: jd,
                            progress: 0.0,
                            display_utc: String::new(),
                            title: (*label).to_string(),
                            category: "return".to_string(),
                            glyph: (*glyph).to_string(),
                            lens_id: None,
                        });
                    }
                }
            }
            let half_yrs = years * 0.5;
            let half_label = if (half_yrs - half_yrs.round()).abs() < 1e-6 {
                format!("{:.0}", half_yrs.round())
            } else {
                format!("{half_yrs:.1}")
            };
            (
                Some(format!(
                    "Transit Horizon (±{half_label}Y){}",
                    case_label
                        .as_deref()
                        .map(|l| format!(" • {l}"))
                        .unwrap_or_default()
                )),
                jd_start,
                jd_end,
                if req.case_id.is_some() {
                    Some(base_jd)
                } else {
                    None
                },
                chapters,
            )
        }
        "case_life_span" | "lifespan" | "life_span" => {
            let years = req.span_years.unwrap_or(120.0).clamp(1.0, 200.0);
            auto_keyframes = 193;
            let mut chapters = Vec::new();
            for (i, (label, yrs, glyph)) in LIFECYCLE_MILESTONES.iter().enumerate() {
                if *yrs <= years {
                    chapters.push(TimelineChapterMarker {
                        id: format!("life_{i}"),
                        jd_ut: base_jd + yrs * 365.25,
                        progress: 0.0,
                        display_utc: String::new(),
                        title: (*label).to_string(),
                        category: "return".to_string(),
                        glyph: (*glyph).to_string(),
                        lens_id: None,
                    });
                }
            }
            (
                Some(format!(
                    "{:.0}-Year Orbital Cycle Map{}",
                    years,
                    case_label
                        .as_deref()
                        .map(|l| format!(" • {l}"))
                        .unwrap_or_default()
                )),
                base_jd,
                base_jd + years * 365.25,
                Some(base_jd),
                chapters,
            )
        }
        "full_ephemeris" | "all_time" | "ephemeris" => {
            auto_keyframes = 209;
            (
                Some("Full DE441 Ephemeris (~30,000 Years)".to_string()),
                DE441_SEARCH_MIN_JD,
                DE441_SEARCH_MAX_JD,
                None,
                Vec::new(),
            )
        }
        other => {
            return Err(format!(
                "Unknown auto timeline kind '{other}'. Expected current_year, lunation_window, decade, century, saturn_return, rolling_transit_window, case_life_span, or full_ephemeris."
            ));
        }
    };

    build_timeline_manifest(TimelineSpec {
        title,
        jd_start_ut: jd_start,
        jd_end_ut: jd_end,
        has_location: case_has_loc,
        lat: case_lat,
        lon: case_lon,
        location_name: case_loc_name,
        hsys: case_hsys,
        sidereal_ayanamsa: case_ayan,
        sidereal_config: case_sid_cfg,
        body_ids: Vec::new(),
        reference_jd_ut: ref_jd,
        reference_charts: Vec::new(),
        activity_mode: None,
        activity_lenses: req.activity_lenses.clone(),
        keyframe_count: auto_keyframes,
        custom_chapters,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn flexible_timeline_date_parser_handles_iso_bce_and_j2000() {
        let j2000 = parse_flexible_timeline_date("J2000").unwrap();
        assert!((j2000 - 2451545.0).abs() < 1e-6);

        let jd_pref = parse_flexible_timeline_date("JD 2451545.0").unwrap();
        assert!((jd_pref - 2451545.0).abs() < 1e-6);

        let iso = parse_flexible_timeline_date("2026-06-21 12:00").unwrap();
        assert!(iso > 2461000.0);

        let bce = parse_flexible_timeline_date("44 BCE").unwrap();
        let neg_iso = parse_flexible_timeline_date("-43-01-01").unwrap();
        assert!((bce - neg_iso).abs() < 1e-6);
    }

    #[test]
    fn houseless_general_planetary_timeline_spans_millennia_and_bce_cleanly() {
        let jd_start = parse_flexible_timeline_date("500 BCE").unwrap();
        let jd_end = parse_flexible_timeline_date("2500-01-01").unwrap();

        let manifest = build_timeline_manifest(TimelineSpec {
            title: Some("3000-Year Deep Sky".to_string()),
            jd_start_ut: jd_start,
            jd_end_ut: jd_end,
            has_location: false,
            ..Default::default()
        })
        .unwrap();

        assert_eq!(manifest.keyframes.len(), DEFAULT_TIMELINE_KEYFRAMES);
        assert!(!manifest.chapters.is_empty());
        assert!(manifest.start_display_utc.contains("BCE"));

        let mid_jd = 0.5 * (jd_start + jd_end);
        let frame = evaluate_timeline_frame(&manifest.spec, mid_jd).unwrap();
        assert!(!frame.has_houses);
        assert!(frame.cusps.is_empty());
        assert!(frame.lots.is_empty());
        assert!(!frame.planets.is_empty());
        assert!(frame.planets.iter().all(|p| p.house == 0));
    }

    #[test]
    fn located_chart_timeline_winds_houses_angles_and_lots() {
        let jd0 = 2451545.0; // J2000 12:00 UTC
        let spec = TimelineSpec {
            title: Some("London Diurnal Spin".to_string()),
            jd_start_ut: jd0,
            jd_end_ut: jd0 + 0.5, // +12 hours
            has_location: true,
            lat: 51.5074,
            lon: -0.1278,
            location_name: Some("London, UK".to_string()),
            ..Default::default()
        };
        let f_start = evaluate_timeline_frame(&spec, jd0).unwrap();
        let f_end = evaluate_timeline_frame(&spec, jd0 + 0.5).unwrap();

        assert!(f_start.has_houses);
        assert_eq!(f_start.cusps.len(), 13);
        assert!(!f_start.lots.is_empty());
        assert!((f_start.asc - f_end.asc).abs() > 30.0);
        assert!((f_start.mc - f_end.mc).abs() > 30.0);
    }

    #[test]
    fn auto_timeline_generators_produce_chapters_and_reference_overlays() {
        let year_m = generate_auto_timeline(&AutoTimelineRequest {
            kind: "current_year".to_string(),
            year: Some(2026),
            has_location: Some(false),
            ..Default::default()
        })
        .unwrap();
        assert!((year_m.span_days - 365.0).abs() <= 2.0);
        assert!(!year_m.chapters.is_empty());

        let sr_m = generate_auto_timeline(&AutoTimelineRequest {
            kind: "saturn_return".to_string(),
            center_jd_ut: Some(2451545.0),
            has_location: Some(true),
            lat: Some(51.4779),
            lon: Some(-0.0015),
            ..Default::default()
        })
        .unwrap();
        assert!(sr_m.spec.reference_jd_ut.is_some());
        assert!(!sr_m.reference_planets.is_empty());
        assert!(sr_m.chapters.iter().any(|c| c.category == "return"));

        let mid_frame = evaluate_timeline_frame(
            &sr_m.spec,
            0.5 * (sr_m.spec.jd_start_ut + sr_m.spec.jd_end_ut),
        )
        .unwrap();
        assert!(!mid_frame.planets.is_empty());
    }

    #[test]
    fn lifespan_120y_transits_waveform_and_saturn_return_peak() {
        let birth_jd = parse_flexible_timeline_date("1995-06-15 14:30").unwrap();
        let manifest = generate_auto_timeline(&AutoTimelineRequest {
            kind: "case_life_span".to_string(),
            center_jd_ut: Some(birth_jd),
            has_location: Some(true),
            lat: Some(40.7128),
            lon: Some(-74.0060),
            ..Default::default()
        })
        .unwrap();

        assert!((manifest.span_days - 120.0 * 365.25).abs() < 2.0);
        assert_eq!(manifest.activity_mode, "transits");
        assert_eq!(manifest.keyframes.len(), 193);

        let max_norm = manifest
            .keyframes
            .iter()
            .map(|k| k.activity_normalized)
            .fold(0.0_f64, f64::max);
        let min_norm = manifest
            .keyframes
            .iter()
            .map(|k| k.activity_normalized)
            .fold(1.0_f64, f64::min);
        assert!(
            max_norm > 0.8,
            "Expected strong activity peaks, got max {max_norm}"
        );
        assert!(
            min_norm < 0.4,
            "Expected clear valleys between peaks, got min {min_norm}"
        );

        let peaks: Vec<&TimelineKeyframe> = manifest
            .keyframes
            .iter()
            .filter(|k| k.is_activity_peak)
            .collect();
        assert!(peaks.len() >= 2, "Expected >= 2 promoted activity peaks");
        assert!(
            manifest
                .chapters
                .iter()
                .any(|c| c.category == "return" && c.title.contains("Saturn Return")),
            "Expected Saturn Return lifecycle milestone in 120y chapters"
        );
    }

    #[test]
    fn multi_chart_reference_timeline_labels_cross_aspects_and_scores_transits() {
        let jd_a = parse_flexible_timeline_date("1990-01-15 08:00").unwrap();
        let jd_b = parse_flexible_timeline_date("1992-07-20 18:30").unwrap();
        let start = parse_flexible_timeline_date("2025-01-01").unwrap();
        let end = parse_flexible_timeline_date("2027-01-01").unwrap();

        let spec = TimelineSpec {
            title: Some("Partner Comparison".to_string()),
            jd_start_ut: start,
            jd_end_ut: end,
            has_location: true,
            reference_charts: vec![
                TimelineReferenceChart {
                    id: "natal".to_string(),
                    label: "Natal".to_string(),
                    jd_ut: jd_a,
                    has_location: true,
                    lat: 51.5074,
                    lon: -0.1278,
                    hsys: "W".to_string(),
                },
                TimelineReferenceChart {
                    id: "partner".to_string(),
                    label: "Partner".to_string(),
                    jd_ut: jd_b,
                    has_location: true,
                    lat: 40.7128,
                    lon: -74.0060,
                    hsys: "W".to_string(),
                },
            ],
            ..Default::default()
        };

        let manifest = build_timeline_manifest(spec.clone()).unwrap();
        assert_eq!(manifest.reference_rings.len(), 2);
        assert_eq!(manifest.activity_mode, "transits");

        let mid_frame = evaluate_timeline_frame(&manifest.spec, 0.5 * (start + end)).unwrap();
        assert!(mid_frame.activity_score > 0.0);
        assert!(
            mid_frame
                .cross_aspects
                .iter()
                .any(|a| a.body_b.contains("(Natal)")),
            "Expected cross aspects tagged with (Natal)"
        );
        assert!(
            mid_frame
                .cross_aspects
                .iter()
                .any(|a| a.body_b.contains("(Partner)")),
            "Expected cross aspects tagged with (Partner)"
        );
    }

    #[test]
    fn full_ephemeris_timeline_spans_de441_with_mundane_spikes() {
        let manifest = generate_auto_timeline(&AutoTimelineRequest {
            kind: "full_ephemeris".to_string(),
            has_location: Some(false),
            ..Default::default()
        })
        .unwrap();

        assert!((manifest.spec.jd_start_ut - DE441_SEARCH_MIN_JD).abs() < 1e-6);
        assert!((manifest.spec.jd_end_ut - DE441_SEARCH_MAX_JD).abs() < 1e-6);
        assert_eq!(manifest.activity_mode, "mundane");
        assert_eq!(manifest.keyframes.len(), 209);
        assert!(manifest.peak_activity_score > 0.0);
        assert!(
            manifest.keyframes.iter().any(|k| k.is_activity_peak),
            "Expected mundane activity peaks across full ephemeris"
        );
    }

    #[test]
    fn rolling_transit_window_centers_ten_year_horizon() {
        let center_jd = 2461000.0;
        let manifest = generate_auto_timeline(&AutoTimelineRequest {
            kind: "rolling_transit_window".to_string(),
            center_jd_ut: Some(center_jd),
            has_location: Some(false),
            ..Default::default()
        })
        .unwrap();

        let expected_half = 5.0 * 365.25;
        assert!((manifest.spec.jd_start_ut - (center_jd - expected_half)).abs() < 1e-6);
        assert!((manifest.spec.jd_end_ut - (center_jd + expected_half)).abs() < 1e-6);
        assert!(manifest.spec.title.as_deref().unwrap_or("").contains("±5Y"));
        assert_eq!(manifest.keyframes.len(), 161);
    }

    #[test]
    fn personal_transits_exclude_mundane_ingresses_and_outer_to_outer_noise() {
        let birth_jd = parse_flexible_timeline_date("1995-06-15 14:30").unwrap();
        let center_jd = parse_flexible_timeline_date("2025-01-01 12:00").unwrap();
        let half = 5.0 * 365.25;

        let manifest = build_timeline_manifest(TimelineSpec {
            title: Some("Personal ±5Y Transit Horizon".to_string()),
            jd_start_ut: center_jd - half,
            jd_end_ut: center_jd + half,
            has_location: true,
            lat: 51.5074,
            lon: -0.1278,
            reference_jd_ut: Some(birth_jd),
            reference_charts: vec![TimelineReferenceChart {
                id: "natal".to_string(),
                label: "Alice".to_string(),
                jd_ut: birth_jd,
                has_location: true,
                lat: 51.5074,
                lon: -0.1278,
                hsys: "W".to_string(),
            }],
            activity_mode: Some("transits".to_string()),
            keyframe_count: 161,
            ..Default::default()
        })
        .unwrap();

        assert_eq!(manifest.activity_mode, "transits");
        assert!(
            !manifest.chapters.is_empty(),
            "Expected promoted personal transit jump markers on 10Y natal horizon"
        );
        for ch in &manifest.chapters {
            assert!(
                matches!(ch.category.as_str(), "peak" | "return" | "custom"),
                "Unexpected non-personal category '{}' in '{}'",
                ch.category,
                ch.title
            );
            assert!(!ch.title.contains("enters "));
            assert!(!ch.title.contains("Stations "));
            // Must never surface generational outer-to-other-outer cross aspects
            for (a, b) in [
                ("Uranus", "Neptune"),
                ("Uranus", "Pluto"),
                ("Neptune", "Uranus"),
                ("Neptune", "Pluto"),
                ("Pluto", "Uranus"),
                ("Pluto", "Neptune"),
            ] {
                assert!(
                    !(ch.title.contains(a) && ch.title.contains(b)),
                    "Unexpected generational outer-to-outer marker: {}",
                    ch.title
                );
            }
        }
    }

    #[test]
    fn compound_multi_chart_timeline_promotes_personal_transits() {
        let jd_a = parse_flexible_timeline_date("1990-01-15 08:00").unwrap();
        let jd_b = parse_flexible_timeline_date("1992-07-20 18:30").unwrap();
        let start = parse_flexible_timeline_date("2022-01-01").unwrap();
        let end = parse_flexible_timeline_date("2032-01-01").unwrap();

        let manifest = build_timeline_manifest(TimelineSpec {
            title: Some("Compound Case 10Y".to_string()),
            jd_start_ut: start,
            jd_end_ut: end,
            has_location: true,
            reference_charts: vec![
                TimelineReferenceChart {
                    id: "a".to_string(),
                    label: "Chart A".to_string(),
                    jd_ut: jd_a,
                    has_location: true,
                    lat: 51.5074,
                    lon: -0.1278,
                    hsys: "W".to_string(),
                },
                TimelineReferenceChart {
                    id: "b".to_string(),
                    label: "Chart B".to_string(),
                    jd_ut: jd_b,
                    has_location: true,
                    lat: 40.7128,
                    lon: -74.0060,
                    hsys: "W".to_string(),
                },
            ],
            activity_mode: Some("transits".to_string()),
            keyframe_count: 161,
            ..Default::default()
        })
        .unwrap();

        assert_eq!(manifest.activity_mode, "transits");
        assert!(
            !manifest.chapters.is_empty(),
            "Expected personal/compound transit buttons on multi-chart case"
        );
        for ch in &manifest.chapters {
            assert!(
                matches!(ch.category.as_str(), "peak" | "return" | "custom"),
                "Compound case emitted non-transit marker: {} ({})",
                ch.title,
                ch.category
            );
        }
    }

    #[test]
    fn personal_timelines_generate_all_six_peak_activity_lenses() {
        let birth_jd = parse_flexible_timeline_date("1995-06-15 14:30").unwrap();
        let life = generate_auto_timeline(&AutoTimelineRequest {
            kind: "case_life_span".to_string(),
            center_jd_ut: Some(birth_jd),
            has_location: Some(true),
            lat: Some(51.5074),
            lon: Some(-0.1278),
            ..Default::default()
        })
        .unwrap();

        assert_eq!(life.activity_tracks.len(), 6);
        for expected_id in [
            "transits",
            "zr_spirit",
            "zr_fortune",
            "progressions",
            "solar_arc",
            "profections",
        ] {
            let track = life
                .activity_tracks
                .iter()
                .find(|t| t.id == expected_id)
                .unwrap_or_else(|| panic!("Missing activity track {expected_id}"));
            assert_eq!(track.scores.len(), life.keyframes.len());
            assert_eq!(track.labels.len(), life.keyframes.len());
            assert!(
                track.scores.iter().all(|s| (0.0..=1.0).contains(s)),
                "Track {expected_id} scores out of [0, 1]"
            );
            assert!(
                !track.chapters.is_empty(),
                "Expected promoted peak chapters for {expected_id} across 120Y lifespan"
            );
            assert!(
                track
                    .chapters
                    .iter()
                    .all(|c| c.lens_id.as_deref() == Some(expected_id))
            );
        }

        // Mundane timeline without natal reference keeps personal tracks empty
        let sky = generate_auto_timeline(&AutoTimelineRequest {
            kind: "current_year".to_string(),
            year: Some(2026),
            has_location: Some(false),
            ..Default::default()
        })
        .unwrap();
        assert!(sky.activity_tracks.is_empty());
    }

    #[test]
    fn cross_aspect_distinguishes_applying_vs_separating() {
        let make_planet = |name: &str, lon: f64, speed_lon: f64| AnalyzedPlanet {
            id: 0,
            name: name.to_string(),
            lon,
            lat: 0.0,
            dist: 1.0,
            speed_lon,
            ra: lon,
            dec: 0.0,
            is_retrograde: speed_lon < 0.0,
            is_out_of_bounds: false,
            sign_index: 0,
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
            antiscion_lon: laminar_one::geom::antiscia_deg(lon),
            contra_antiscion_lon: laminar_one::geom::contra_antiscia_deg(lon),
            d1_sign_index: None,
            varga_part_index: None,
            is_vargottama: None,
            is_pushkara_navamsa: None,
            is_pushkara_bhaga: None,
            d60_deity: None,
            d60_is_benefic: None,
            constellation: None,
            house_in_mundo: None,
        };
        let natal = vec![make_planet("Sun", 10.0, 1.0)];
        let approaching = vec![make_planet("Mars", 8.5, 0.7)];
        let separating = vec![make_planet("Mars", 11.5, 0.7)];
        assert!(compute_cross_aspects_between(&approaching, &natal, None)[0].is_applying);
        assert!(!compute_cross_aspects_between(&separating, &natal, None)[0].is_applying);
    }

    #[test]
    fn retrograde_sign_ingress_and_sidereal_bisection_and_sa_outers() {
        // 1. Venus retrograded across 0° Aries -> Pisces on 2025-03-27 ~08:40 UTC.
        let jd_start = parse_flexible_timeline_date("2025-03-25 00:00").unwrap();
        let jd_end = parse_flexible_timeline_date("2025-03-30 00:00").unwrap();
        let ven_rx = build_timeline_manifest(TimelineSpec {
            title: Some("Venus Rx 0 Aries".to_string()),
            jd_start_ut: jd_start,
            jd_end_ut: jd_end,
            keyframe_count: 17,
            body_ids: vec![SE_VENUS as i32],
            ..Default::default()
        })
        .unwrap();
        let venus_ing = ven_rx
            .chapters
            .iter()
            .find(|c| {
                c.category == "ingress" && c.title.contains("Venus") && c.title.contains("Pis")
            })
            .expect("Expected Venus retrograde ingress into Pisces");
        let expected_rx_jd = unsafe { swe_julday(2025, 3, 27, 8.67, SE_GREG_CAL as i32) };
        assert!(
            (venus_ing.jd_ut - expected_rx_jd).abs() < 0.08,
            "Retrograde Venus ingress jd={} vs expected={}",
            venus_ing.jd_ut,
            expected_rx_jd
        );

        // 2. Sidereal (Lahiri) Sun enters Aries around 2025-04-13/14 UTC (~2025-04-13 21:51 UTC).
        let s_start = parse_flexible_timeline_date("2025-04-10 00:00").unwrap();
        let s_end = parse_flexible_timeline_date("2025-04-18 00:00").unwrap();
        let sid_sun = build_timeline_manifest(TimelineSpec {
            title: Some("Sidereal Aries Ingress".to_string()),
            jd_start_ut: s_start,
            jd_end_ut: s_end,
            keyframe_count: 17,
            sidereal_ayanamsa: Some(laminar_one::bindings::SE_SIDM_LAHIRI as i32),
            body_ids: vec![SE_SUN as i32],
            ..Default::default()
        })
        .unwrap();
        let sun_ing = sid_sun
            .chapters
            .iter()
            .find(|c| c.category == "ingress" && c.title.contains("Sun") && c.title.contains("Ari"))
            .expect("Expected Lahiri Sun ingress into Aries");
        let (sid_lon, _) = planet_lon_speed_for_spec(
            sun_ing.jd_ut,
            SE_SUN as i32,
            &TimelineSpec {
                sidereal_ayanamsa: Some(laminar_one::bindings::SE_SIDM_LAHIRI as i32),
                ..Default::default()
            },
        )
        .unwrap();
        let dist_zero = laminar_one::geom::shortest_separation_deg(sid_lon, 0.0);
        assert!(
            dist_zero < 0.15,
            "Sidereal ingress bisection landed at sid_lon={sid_lon}° (dist={dist_zero}°)"
        );

        // 3. Solar Arc track runs cleanly with outers & Nodes enabled on life span.
        let birth_jd = parse_flexible_timeline_date("1985-04-01 12:00").unwrap();
        let sa_life = build_timeline_manifest(TimelineSpec {
            title: Some("SA Outers".to_string()),
            jd_start_ut: birth_jd,
            jd_end_ut: birth_jd + 90.0 * 365.25,
            has_location: true,
            lat: 40.71,
            lon: -74.01,
            reference_jd_ut: Some(birth_jd),
            activity_mode: Some("transits".to_string()),
            activity_lenses: vec!["solar_arc".to_string()],
            keyframe_count: 91,
            ..Default::default()
        })
        .unwrap();
        assert_eq!(sa_life.activity_tracks.len(), 1);
        assert!(!sa_life.activity_tracks[0].chapters.is_empty());
    }
}
