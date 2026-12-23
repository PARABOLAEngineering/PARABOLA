//! All-Time Celestial Aspect Pattern Search, Moon-Phase Separation, Similarity
//! Discovery & Lifecycle Return Push Alerts.
//!
//! Powered by Laminar One / legacy ephemeris DE441 (`[-3_026_600.0, +7_929_100.0]`
//! Julian Days, ~13,199 BCE to ~17,191 CE) using a Rayon-parallelized Lipschitz-safe
//! hierarchical sieve with sub-hour bisection, golden-section exactness refinement,
//! multi-pass retrograde tracking, and octant Moon-phase splitting.

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::os::raw::c_char;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Instant;

use chrono::Utc;
use laminar_one::bindings::{
    SE_CERES, SE_CHIRON, SE_GREG_CAL, SE_INTP_APOG, SE_JUNO, SE_JUPITER, SE_MARS, SE_MEAN_APOG,
    SE_MEAN_NODE, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_OSCU_APOG, SE_PALLAS, SE_PHOLUS, SE_PLUTO,
    SE_SATURN, SE_SUN, SE_TRUE_NODE, SE_URANUS, SE_VENUS, SE_VESTA, SEFLG_SIDEREAL, SEFLG_SPEED,
    SEFLG_SWIEPH, swe_calc_ut, swe_julday, swe_revjul,
};
use laminar_one::sidereal::{
    JulianDate, ScopedStateGuard, SiderealConfig, calculate_planets_sidereal,
};
use laminar_one::swe_set_sid_mode_if_changed;
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

pub use crate::chart_model::{AspectChannel, MoonPhaseOctant};

use crate::bodies::{DEFAULT_BODY_IDS, body_name};
use crate::cases::{get_case_in_dir, list_cases_in_dir, resolve_vault_cases_dir};
use crate::knowledge::{
    KnowledgeLink, knowledge_link_for_aspect, knowledge_link_for_moon_phase,
    knowledge_link_for_slug,
};
use crate::lots::normalize_deg;
use crate::zodiac::Sign;

/// Conservative full embedded DE441 ephemeris bounds (~13,199 BCE .. ~17,191 CE).
pub const DE441_SEARCH_MIN_JD: f64 = -3_026_600.0;
pub const DE441_SEARCH_MAX_JD: f64 = 7_929_100.0;

// ─────────────────────────────────────────────────────────────────────────────
// Deep-Time Date Helpers & Aspect Parsing
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DeepTimeStamp {
    pub year: i32,
    pub month: u32,
    pub day: u32,
    pub hour: u32,
    pub minute: u32,
    pub iso_utc: String,
    pub display_utc: String,
}

/// Formats any DE441 Julian Date across ~13,199 BCE..~17,191 CE safely by
/// rounding to nearest minute before `swe_revjul` (avoiding hour=24 rollover
/// and formatting Astronomical Year 0 as `1 BCE`).
pub fn format_deep_time_jd(jd_ut: f64) -> DeepTimeStamp {
    let rounded_jd = jd_ut + 0.5 / 1440.0;
    let mut y: i32 = 0;
    let mut m: i32 = 0;
    let mut d: i32 = 0;
    let mut h_dec: f64 = 0.0;
    unsafe {
        swe_revjul(
            rounded_jd,
            SE_GREG_CAL as i32,
            &mut y,
            &mut m,
            &mut d,
            &mut h_dec,
        );
    }
    let total_mins = (h_dec.max(0.0) * 60.0).floor() as u32;
    let hour = (total_mins / 60).min(23);
    let minute = total_mins % 60;
    let month = m.clamp(1, 12) as u32;
    let day = d.clamp(1, 31) as u32;

    let display_year = if y >= 1 {
        format!("{y:04}")
    } else {
        format!("{} BCE", 1 - y)
    };
    let display_utc = format!("{display_year}-{month:02}-{day:02} {hour:02}:{minute:02} UTC");
    let iso_utc = format!("{y:05}-{month:02}-{day:02}T{hour:02}:{minute:02}:00Z");

    DeepTimeStamp {
        year: y,
        month,
        day,
        hour,
        minute,
        iso_utc,
        display_utc,
    }
}

pub fn gregorian_year_to_jd(year: i32, month: u32, day: u32) -> f64 {
    unsafe {
        swe_julday(
            year,
            month.clamp(1, 12) as i32,
            day.clamp(1, 31) as i32,
            0.0,
            SE_GREG_CAL as i32,
        )
    }
}

pub fn current_utc_jd() -> f64 {
    crate::ops::utc_now_jd()
}

/// Resolves a planet/body name, `#MPC`, or integer ID string into a canonical legacy ephemeris ID.
pub fn parse_body_id_loose(raw: &str) -> Result<i32, String> {
    crate::bodies::parse_body_spec(raw)
}

/// Resolves aspect name or degree string (e.g. `"Conjunction"`, `"0"`, `"trine"`, `"72"`).
pub fn parse_aspect_angle_loose(raw: &str) -> Result<(f64, String), String> {
    let t = raw.trim();
    let lower = t.to_ascii_lowercase().replace(['_', '-', ' '], "");
    match lower.as_str() {
        "conjunction" | "conj" | "0" => Ok((0.0, "Conjunction".to_string())),
        "semisextile" | "30" => Ok((30.0, "Semisextile".to_string())),
        "semisquare" | "octile" | "45" => Ok((45.0, "Semisquare".to_string())),
        "sextile" | "60" => Ok((60.0, "Sextile".to_string())),
        "quintile" | "72" => Ok((72.0, "Quintile".to_string())),
        "square" | "sq" | "90" => Ok((90.0, "Square".to_string())),
        "trine" | "120" => Ok((120.0, "Trine".to_string())),
        "sesquiquadrate" | "sesquisquare" | "trioctile" | "135" => {
            Ok((135.0, "Sesquiquadrate".to_string()))
        }
        "biquintile" | "144" => Ok((144.0, "Biquintile".to_string())),
        "quincunx" | "inconjunct" | "150" => Ok((150.0, "Quincunx".to_string())),
        "opposition" | "opp" | "180" => Ok((180.0, "Opposition".to_string())),
        _ => {
            if let Ok(deg) = t.trim_end_matches('°').parse::<f64>() {
                if !deg.is_finite() {
                    return Err("Aspect angle must be finite".to_string());
                }
                let folded = normalize_deg(deg);
                let folded = if folded > 180.0 {
                    360.0 - folded
                } else {
                    folded
                };
                return Ok((folded, aspect_label_for_angle(folded)));
            }
            Err(format!("Unknown aspect '{raw}'"))
        }
    }
}

pub fn aspect_label_for_angle(angle_deg: f64) -> String {
    const NAMED: &[(f64, &str)] = &[
        (0.0, "Conjunction"),
        (30.0, "Semisextile"),
        (45.0, "Semisquare"),
        (60.0, "Sextile"),
        (72.0, "Quintile"),
        (90.0, "Square"),
        (120.0, "Trine"),
        (135.0, "Sesquiquadrate"),
        (144.0, "Biquintile"),
        (150.0, "Quincunx"),
        (180.0, "Opposition"),
    ];
    for &(a, name) in NAMED {
        if (angle_deg - a).abs() <= 0.1 {
            return (*name).to_string();
        }
    }
    format!("{angle_deg:.2}° Aspect")
}

// ─────────────────────────────────────────────────────────────────────────────
// Moon Phases (8 Octants) & Public Data Models
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum PatternMatchMode {
    #[default]
    All,
    Any,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize, Default)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum PatternScanDirection {
    Forward,
    Backward,
    #[default]
    NearestToCurrent,
    #[serde(rename_all = "camelCase")]
    NearestTo {
        #[serde(alias = "anchor_jd")]
        anchor_jd: f64,
    },
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum PatternTarget {
    #[serde(rename_all = "camelCase")]
    SkyBody {
        #[serde(alias = "body_b")]
        body_b: i32,
    },
    #[serde(rename_all = "camelCase")]
    FixedLongitude {
        #[serde(alias = "lon_deg")]
        lon_deg: f64,
        label: String,
        #[serde(
            default,
            alias = "natal_body_id",
            skip_serializing_if = "Option::is_none"
        )]
        natal_body_id: Option<i32>,
    },
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AspectClauseSpec {
    pub body_a: i32,
    pub target: PatternTarget,
    pub angle_deg: f64,
    #[serde(default = "default_orb_deg")]
    pub orb_deg: f64,
    #[serde(default)]
    pub applying_only: bool,
    #[serde(default)]
    pub channel: AspectChannel,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub body_a_sign: Option<u8>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub body_b_sign: Option<u8>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub body_a_retrograde: Option<bool>,
}

fn default_orb_deg() -> f64 {
    3.0
}

impl AspectClauseSpec {
    pub fn sky(body_a: i32, body_b: i32, angle_deg: f64, orb_deg: f64) -> Self {
        Self {
            body_a,
            target: PatternTarget::SkyBody { body_b },
            angle_deg,
            orb_deg,
            applying_only: false,
            channel: AspectChannel::Zodiacal,
            body_a_sign: None,
            body_b_sign: None,
            body_a_retrograde: None,
        }
    }

    pub fn fixed(
        body_a: i32,
        lon_deg: f64,
        label: impl Into<String>,
        natal_body_id: Option<i32>,
        angle_deg: f64,
        orb_deg: f64,
    ) -> Self {
        Self {
            body_a,
            target: PatternTarget::FixedLongitude {
                lon_deg,
                label: label.into(),
                natal_body_id,
            },
            angle_deg,
            orb_deg,
            applying_only: false,
            channel: AspectChannel::Zodiacal,
            body_a_sign: None,
            body_b_sign: None,
            body_a_retrograde: None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CelestialPatternQuery {
    #[serde(default)]
    pub label: Option<String>,
    #[serde(default)]
    pub clauses: Vec<AspectClauseSpec>,
    #[serde(default)]
    pub match_mode: PatternMatchMode,
    #[serde(default)]
    pub moon_phases: Vec<MoonPhaseOctant>,
    #[serde(default)]
    pub separate_by_moon_phase: bool,
    #[serde(default)]
    pub eclipse_only: bool,
    #[serde(default)]
    pub jd_start: Option<f64>,
    #[serde(default)]
    pub jd_end: Option<f64>,
    #[serde(default)]
    pub scan_direction: PatternScanDirection,
    #[serde(default = "default_max_results")]
    pub max_results: usize,
    #[serde(default)]
    pub sidereal_ayanamsa: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sidereal_config: Option<SiderealConfig>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub preset_kb_slug: Option<String>,
}

fn default_max_results() -> usize {
    64
}

impl Default for CelestialPatternQuery {
    fn default() -> Self {
        Self {
            label: None,
            clauses: Vec::new(),
            match_mode: PatternMatchMode::All,
            moon_phases: Vec::new(),
            separate_by_moon_phase: false,
            eclipse_only: false,
            jd_start: None,
            jd_end: None,
            scan_direction: PatternScanDirection::NearestToCurrent,
            max_results: default_max_results(),
            sidereal_ayanamsa: None,
            sidereal_config: None,
            preset_kb_slug: None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClauseMatchSnapshot {
    pub body_a: i32,
    pub body_a_name: String,
    pub target_label: String,
    pub aspect_name: String,
    pub target_angle_deg: f64,
    pub actual_separation_deg: f64,
    pub orb_error_deg: f64,
    pub is_applying: bool,
    pub body_a_lon: f64,
    pub target_lon: f64,
    pub body_a_sign_index: u8,
    pub body_a_sign_name: String,
    pub body_a_retrograde: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExactPassEvent {
    pub pass_number: usize,
    pub clause_index: usize,
    pub clause_summary: String,
    pub jd_ut: f64,
    pub date_utc: String,
    pub orb_error_deg: f64,
    pub body_a_retrograde: bool,
    pub moon_phase: MoonPhaseOctant,
    pub moon_phase_label: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PatternWindowMatch {
    pub match_index: usize,
    pub start_jd: f64,
    pub peak_jd: f64,
    pub end_jd: f64,
    pub start_date_utc: String,
    pub peak_date_utc: String,
    pub end_date_utc: String,
    pub peak_year: i32,
    pub duration_days: f64,
    pub peak_max_orb_deg: f64,
    pub peak_rms_orb_deg: f64,
    pub moon_phase: MoonPhaseOctant,
    pub moon_phase_index: u8,
    pub moon_phase_label: String,
    pub moon_phase_symbol: String,
    pub moon_elongation_deg: f64,
    pub moon_illumination_pct: f64,
    pub is_eclipse: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub eclipse_kind: Option<String>,
    pub exact_passes: Vec<ExactPassEvent>,
    pub clause_snapshots: Vec<ClauseMatchSnapshot>,
    pub knowledge_links: Vec<KnowledgeLink>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MoonPhaseMatchGroup {
    pub phase: MoonPhaseOctant,
    pub octant_index: u8,
    pub label: String,
    pub symbol: String,
    pub match_count: usize,
    pub knowledge_link: KnowledgeLink,
    pub matches: Vec<PatternWindowMatch>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CelestialPatternSearchResult {
    pub query: CelestialPatternQuery,
    pub scanned_start_jd: f64,
    pub scanned_end_jd: f64,
    pub scanned_start_utc: String,
    pub scanned_end_utc: String,
    pub full_de441_all_time: bool,
    pub truncated: bool,
    pub elapsed_ms: f64,
    pub coarse_evaluations: u64,
    pub total_matches: usize,
    pub matches: Vec<PatternWindowMatch>,
    pub moon_phase_groups: Vec<MoonPhaseMatchGroup>,
    pub phase_counts: Vec<usize>,
    pub knowledge_links: Vec<KnowledgeLink>,
}

// ─────────────────────────────────────────────────────────────────────────────
// Pattern Watch Rules & Push Notification Alerts
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PatternWatchRule {
    pub id: String,
    pub title: String,
    #[serde(default = "default_true")]
    pub enabled: bool,
    #[serde(default)]
    pub case_id: Option<String>,
    #[serde(default)]
    pub chart_id: Option<String>,
    #[serde(default = "default_lookahead_days")]
    pub lookahead_days: f64,
    pub query: CelestialPatternQuery,
    #[serde(default)]
    pub knowledge_slugs: Vec<String>,
    pub created_utc: String,
}

fn default_true() -> bool {
    true
}

fn default_lookahead_days() -> f64 {
    365.0
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PatternAlertNotification {
    pub id: String,
    pub source_kind: String, // "saturn_return" | "lifecycle_return" | "custom_watch"
    pub stage: String,       // "about_to_begin" | "exact_imminent" | "active_window"
    pub title: String,
    pub body: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub case_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub case_title: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub chart_id: Option<String>,
    pub window_start_jd: f64,
    pub peak_jd: f64,
    pub window_end_jd: f64,
    pub window_start_utc: String,
    pub peak_date_utc: String,
    pub window_end_utc: String,
    pub days_until_start: f64,
    pub days_until_peak: f64,
    pub moon_phase_label: String,
    pub moon_phase_symbol: String,
    pub exact_passes: Vec<ExactPassEvent>,
    pub knowledge_links: Vec<KnowledgeLink>,
    pub deep_link_uri: String,
    pub query: CelestialPatternQuery,
    /// Message arguments for custom watches (see `AstroAlertItem::args`); empty otherwise.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub args: BTreeMap<String, String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PatternAlertsEvaluation {
    pub checked_at_jd: f64,
    pub checked_at_utc: String,
    pub lookahead_days: f64,
    pub cases_scanned: usize,
    pub custom_watches_scanned: usize,
    pub alerts: Vec<PatternAlertNotification>,
}

// ─────────────────────────────────────────────────────────────────────────────
// Low-Level Ephemeris Sampling & Angular Geometry
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Clone, Copy, Debug)]
struct BodySample {
    lon: f64,
    lat: f64,
    speed_lon: f64,
}

#[derive(Clone, Copy)]
enum EvalCoordMode<'a> {
    Tropical,
    LegacySidereal(i32),
    CustomSidereal(&'a SiderealConfig),
}

fn body_max_speed_deg_per_day(id: i32) -> f64 {
    if id == SE_MOON as i32 {
        15.8
    } else if id == SE_MERCURY as i32 {
        2.35
    } else if id == SE_VENUS as i32 {
        1.35
    } else if id == SE_SUN as i32 {
        1.05
    } else if id == SE_MARS as i32 {
        0.85
    } else if id == SE_JUPITER as i32 {
        0.26
    } else if id == SE_TRUE_NODE as i32 {
        0.35
    } else if id == SE_MEAN_NODE as i32 {
        0.08
    } else if id == SE_SATURN as i32 {
        0.15
    } else if id == SE_CHIRON as i32 {
        0.20
    } else if id == SE_MEAN_APOG as i32 {
        0.16
    } else if id == SE_URANUS as i32 {
        0.08
    } else if id == SE_NEPTUNE as i32 {
        0.05
    } else if id == SE_PLUTO as i32 {
        0.06
    } else if id == SE_OSCU_APOG as i32 || id == SE_INTP_APOG as i32 {
        2.50
    } else if id == SE_CERES as i32
        || id == SE_PALLAS as i32
        || id == SE_JUNO as i32
        || id == SE_VESTA as i32
        || id == SE_PHOLUS as i32
    {
        if let Some(ast) = crate::asteroids::lookup_asteroid_by_body_id(id) {
            (ast.max_geo_speed_deg_day * 1.15).max(0.85)
        } else {
            0.95
        }
    } else if let Some(ast) = crate::asteroids::asteroid_info(id) {
        (ast.max_geo_speed_deg_day * 1.15).max(0.85)
    } else {
        1.25
    }
}

fn clause_max_relative_speed(clause: &AspectClauseSpec) -> f64 {
    let va = body_max_speed_deg_per_day(clause.body_a);
    let vb = match &clause.target {
        PatternTarget::SkyBody { body_b } => body_max_speed_deg_per_day(*body_b),
        PatternTarget::FixedLongitude { .. } => 0.0,
    };
    (va + vb).max(0.02)
}

#[inline]
fn signed_angular_dist(from: f64, to: f64) -> f64 {
    let mut d = (to - from).rem_euclid(360.0);
    if d > 180.0 {
        d -= 360.0;
    }
    d
}

fn sample_body(jd_ut: f64, body_id: i32, mode: EvalCoordMode<'_>) -> Result<BodySample, String> {
    // Virtual points derive from the ephemeris bodies they stand for.
    if crate::points::is_virtual(body_id) {
        let get = |id: i32| {
            sample_body(jd_ut, id, mode)
                .ok()
                .map(|b| crate::points::PointState {
                    lon: b.lon,
                    lat: b.lat,
                    dist: 0.0,
                    speed: b.speed_lon,
                    eq: None,
                })
        };
        let p = crate::points::derive(body_id, &get, None, 0.0).ok_or_else(|| {
            format!(
                "{} has no sky position on its own",
                crate::bodies::body_name(body_id)
            )
        })?;
        return Ok(BodySample {
            lon: p.lon,
            lat: p.lat,
            speed_lon: p.speed,
        });
    }
    match mode {
        EvalCoordMode::CustomSidereal(cfg) => {
            let states = calculate_planets_sidereal(JulianDate::from_f64(jd_ut), &[body_id], cfg)
                .map_err(|e| {
                format!("Sidereal pattern evaluation failed at jd={jd_ut}: {e}")
            })?;
            let (_, st) = states
                .first()
                .ok_or_else(|| format!("Missing state for body {body_id} at jd={jd_ut}"))?;
            let (lon_raw, lat_d, _) = st.position.to_degrees();
            Ok(BodySample {
                lon: normalize_deg(lon_raw),
                lat: lat_d,
                speed_lon: st.lon_speed.to_degrees(),
            })
        }
        EvalCoordMode::LegacySidereal(_) | EvalCoordMode::Tropical => {
            let mut iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
            if let EvalCoordMode::LegacySidereal(ayan_id) = mode {
                unsafe {
                    swe_set_sid_mode_if_changed(ayan_id, 0.0, 0.0);
                }
                iflag |= SEFLG_SIDEREAL as i32;
            }
            let mut xx = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            let rc =
                unsafe { swe_calc_ut(jd_ut, body_id, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            if rc < 0 {
                return Err(format!("Ephemeris error at jd={jd_ut} body={body_id}"));
            }
            Ok(BodySample {
                lon: normalize_deg(xx[0]),
                lat: xx[1],
                speed_lon: xx[3],
            })
        }
    }
}

fn moon_sun_state(
    jd_ut: f64,
    mode: EvalCoordMode<'_>,
) -> Result<(f64, MoonPhaseOctant, f64, f64), String> {
    let sun = sample_body(jd_ut, SE_SUN as i32, mode)?;
    let moon = sample_body(jd_ut, SE_MOON as i32, mode)?;
    let elong = normalize_deg(moon.lon - sun.lon);
    let octant = MoonPhaseOctant::from_elongation_deg(elong);
    let illum = 0.5 * (1.0 - elong.to_radians().cos()) * 100.0;
    Ok((elong, octant, illum, moon.lat))
}

#[inline]
fn eval_clause_raw(
    jd_ut: f64,
    clause: &AspectClauseSpec,
    mode: EvalCoordMode<'_>,
) -> Result<(f64, bool, BodySample, Option<BodySample>), String> {
    let sa = sample_body(jd_ut, clause.body_a, mode)?;
    let (raw_lon, raw_speed, sb_opt) = match &clause.target {
        PatternTarget::SkyBody { body_b } => {
            let sb = sample_body(jd_ut, *body_b, mode)?;
            (sb.lon, sb.speed_lon, Some(sb))
        }
        PatternTarget::FixedLongitude { lon_deg, .. } => (normalize_deg(*lon_deg), 0.0, None),
    };
    let (target_lon, target_speed) = match clause.channel {
        AspectChannel::Zodiacal => (raw_lon, raw_speed),
        AspectChannel::Antiscia => (laminar_one::geom::antiscia_deg(raw_lon), -raw_speed),
        AspectChannel::ContraAntiscia => {
            (laminar_one::geom::contra_antiscia_deg(raw_lon), -raw_speed)
        }
    };

    let signed_rel = signed_angular_dist(target_lon, sa.lon); // (-180, 180]
    let sep = signed_rel.abs();
    let err = (sep - clause.angle_deg).abs();
    let rel_speed = sa.speed_lon - target_speed;
    let d_sep_dt = if signed_rel >= 0.0 {
        rel_speed
    } else {
        -rel_speed
    };
    let is_applying = if err < 0.02 {
        true
    } else {
        (sep - clause.angle_deg) * d_sep_dt < 0.0
    };

    Ok((err, is_applying, sa, sb_opt))
}

#[inline]
fn clause_filters_pass(
    clause: &AspectClauseSpec,
    sa: BodySample,
    sb_opt: Option<BodySample>,
    is_applying: bool,
    err: f64,
) -> bool {
    if clause.applying_only && !is_applying && err >= 0.02 {
        return false;
    }
    if let Some(sign_req) = clause.body_a_sign {
        let s_idx = ((sa.lon / 30.0).floor() as u8) % 12;
        if s_idx != (sign_req % 12) {
            return false;
        }
    }
    if let Some(sign_b_req) = clause.body_b_sign {
        let target_lon = match (&clause.target, sb_opt) {
            (PatternTarget::SkyBody { .. }, Some(sb)) => sb.lon,
            (PatternTarget::FixedLongitude { lon_deg, .. }, _) => normalize_deg(*lon_deg),
            _ => 0.0,
        };
        let b_idx = ((target_lon / 30.0).floor() as u8) % 12;
        if b_idx != (sign_b_req % 12) {
            return false;
        }
    }
    if let Some(rx_req) = clause.body_a_retrograde {
        if (sa.speed_lon < 0.0) != rx_req {
            return false;
        }
    }
    true
}

/// Evaluates whether geometry + discrete filters hold at `jd_ut`, returning
/// `(matched, normalized_score)` where `normalized_score <= 1.0` means inside orb
/// (smaller is closer to exact).
fn evaluate_query_geometry_at(
    jd_ut: f64,
    query: &CelestialPatternQuery,
    mode: EvalCoordMode<'_>,
) -> Result<(bool, f64), String> {
    if query.clauses.is_empty() {
        return Ok((true, 0.0));
    }

    match query.match_mode {
        PatternMatchMode::All => {
            let mut max_ratio = 0.0f64;
            let mut sum_sq = 0.0f64;
            for c in &query.clauses {
                let (err, is_app, sa, sb_opt) = eval_clause_raw(jd_ut, c, mode)?;
                let ratio = err / c.orb_deg;
                max_ratio = max_ratio.max(ratio);
                sum_sq += ratio * ratio;
                if err > c.orb_deg || !clause_filters_pass(c, sa, sb_opt, is_app, err) {
                    return Ok((false, max_ratio.max(1.0001)));
                }
            }
            let rms = (sum_sq / query.clauses.len() as f64).sqrt();
            Ok((true, max_ratio * 0.7 + rms * 0.3))
        }
        PatternMatchMode::Any => {
            let mut best_ratio = f64::INFINITY;
            let mut any_ok = false;
            for c in &query.clauses {
                let (err, is_app, sa, sb_opt) = eval_clause_raw(jd_ut, c, mode)?;
                let ratio = err / c.orb_deg;
                if err <= c.orb_deg && clause_filters_pass(c, sa, sb_opt, is_app, err) {
                    any_ok = true;
                    best_ratio = best_ratio.min(ratio);
                } else if !any_ok {
                    best_ratio = best_ratio.min(ratio.max(1.0001));
                }
            }
            Ok((any_ok, best_ratio))
        }
    }
}

/// Pure continuous orb metric ignoring discrete flags (used for smooth boundary bisection).
fn continuous_orb_ratio(
    jd_ut: f64,
    query: &CelestialPatternQuery,
    mode: EvalCoordMode<'_>,
) -> Result<f64, String> {
    if query.clauses.is_empty() {
        return Ok(0.0);
    }
    match query.match_mode {
        PatternMatchMode::All => {
            let mut max_ratio = 0.0f64;
            for c in &query.clauses {
                let (err, _, _, _) = eval_clause_raw(jd_ut, c, mode)?;
                max_ratio = max_ratio.max(err / c.orb_deg);
            }
            Ok(max_ratio)
        }
        PatternMatchMode::Any => {
            let mut min_ratio = f64::INFINITY;
            for c in &query.clauses {
                let (err, _, _, _) = eval_clause_raw(jd_ut, c, mode)?;
                min_ratio = min_ratio.min(err / c.orb_deg);
            }
            Ok(min_ratio)
        }
    }
}

fn golden_section_minimize<F>(mut a: f64, mut b: f64, steps: usize, mut f: F) -> (f64, f64)
where
    F: FnMut(f64) -> f64,
{
    const PHI: f64 = 0.6180339887498949;
    let mut c = b - PHI * (b - a);
    let mut d = a + PHI * (b - a);
    let mut fc = f(c);
    let mut fd = f(d);
    for _ in 0..steps {
        if fc < fd {
            b = d;
            d = c;
            fd = fc;
            c = b - PHI * (b - a);
            fc = f(c);
        } else {
            a = c;
            c = d;
            fc = fd;
            d = a + PHI * (b - a);
            fd = f(d);
        }
    }
    let mid = 0.5 * (a + b);
    let fm = f(mid);
    if fc <= fd && fc <= fm {
        (c, fc)
    } else if fd <= fc && fd <= fm {
        (d, fd)
    } else {
        (mid, fm)
    }
}

fn bisect_boundary(
    mut t_in: f64,
    mut t_out: f64,
    query: &CelestialPatternQuery,
    mode: EvalCoordMode<'_>,
) -> f64 {
    for _ in 0..24 {
        let mid = 0.5 * (t_in + t_out);
        match evaluate_query_geometry_at(mid, query, mode) {
            Ok((true, _)) => t_in = mid,
            _ => t_out = mid,
        }
    }
    t_in
}

fn bisect_octant_transition(
    mut t_left: f64,
    mut t_right: f64,
    left_oct: MoonPhaseOctant,
    mode: EvalCoordMode<'_>,
) -> f64 {
    for _ in 0..20 {
        let mid = 0.5 * (t_left + t_right);
        match moon_sun_state(mid, mode) {
            Ok((_, oct, _, _)) if oct == left_oct => t_left = mid,
            _ => t_right = mid,
        }
    }
    0.5 * (t_left + t_right)
}

fn check_syzygy_eclipse(
    seg_start: f64,
    seg_end: f64,
    oct: MoonPhaseOctant,
    mode: EvalCoordMode<'_>,
) -> Result<(bool, Option<String>), String> {
    let target_elong = match oct {
        MoonPhaseOctant::NewMoon => 0.0,
        MoonPhaseOctant::FullMoon => 180.0,
        _ => return Ok((false, None)),
    };

    let n = ((seg_end - seg_start) / (1.0 / 12.0)).ceil().max(4.0) as usize;
    let dt = (seg_end - seg_start) / n as f64;
    let mut prev_t = seg_start;
    let (e0, _, _, _) = moon_sun_state(prev_t, mode)?;
    let mut prev_d = signed_angular_dist(target_elong, e0);

    for k in 1..=n {
        let t = (seg_start + k as f64 * dt).min(seg_end);
        let (ek, _, _, _) = moon_sun_state(t, mode)?;
        let dk = signed_angular_dist(target_elong, ek);
        if prev_d.abs() <= 25.0 && dk.abs() <= 25.0 && prev_d * dk <= 0.0 {
            let mut l = prev_t;
            let mut r = t;
            let mut dl = prev_d;
            for _ in 0..20 {
                let mid = 0.5 * (l + r);
                let (em, _, _, _) = moon_sun_state(mid, mode)?;
                let dm = signed_angular_dist(target_elong, em);
                if (dl <= 0.0 && dm <= 0.0) || (dl >= 0.0 && dm >= 0.0) {
                    l = mid;
                    dl = dm;
                } else {
                    r = mid;
                }
            }
            let syz_t = 0.5 * (l + r);
            let (_, _, _, moon_lat) = moon_sun_state(syz_t, mode)?;
            if moon_lat.abs() <= 1.58 {
                let kind = if oct == MoonPhaseOctant::NewMoon {
                    "SolarEclipse"
                } else {
                    "LunarEclipse"
                };
                return Ok((true, Some(kind.to_string())));
            }
        }
        prev_t = t;
        prev_d = dk;
    }

    Ok((false, None))
}

fn find_exact_passes_in_window(
    w_start: f64,
    w_end: f64,
    query: &CelestialPatternQuery,
    mode: EvalCoordMode<'_>,
) -> Result<Vec<ExactPassEvent>, String> {
    let mut out = Vec::new();
    let span = (w_end - w_start).max(1e-6);

    for (ci, clause) in query.clauses.iter().enumerate() {
        let v_max = clause_max_relative_speed(clause);
        let base_step = if clause.body_a == SE_MOON as i32
            || matches!(clause.target, PatternTarget::SkyBody { body_b } if body_b == SE_MOON as i32)
        {
            1.0 / 24.0
        } else {
            (0.4 / v_max).clamp(0.125, 1.0)
        };
        let steps = (span / base_step).ceil().max(6.0) as usize;
        let dt = span / steps as f64;
        let times: Vec<f64> = (0..=steps)
            .map(|i| (w_start + i as f64 * dt).min(w_end))
            .collect();
        let mut errs = Vec::with_capacity(times.len());
        for &t in &times {
            let (err, _, _, _) = eval_clause_raw(t, clause, mode)?;
            errs.push(err);
        }

        let clause_summary = match &clause.target {
            PatternTarget::SkyBody { body_b } => format!(
                "{} {} {}",
                body_name(clause.body_a),
                aspect_label_for_angle(clause.angle_deg),
                body_name(*body_b)
            ),
            PatternTarget::FixedLongitude { label, .. } => format!(
                "{} {} {}",
                body_name(clause.body_a),
                aspect_label_for_angle(clause.angle_deg),
                label
            ),
        };

        let mut pass_times: Vec<(f64, f64)> = Vec::new();
        for i in 0..errs.len() {
            let left_ok = i == 0 || errs[i] <= errs[i - 1];
            let right_ok = i + 1 == errs.len() || errs[i] <= errs[i + 1];
            if left_ok && right_ok && errs[i] <= (clause.orb_deg * 0.45).max(0.5) {
                let lo = times[i.saturating_sub(1)];
                let hi = times[(i + 1).min(times.len() - 1)];
                let (best_t, best_err) = if hi > lo + 1e-6 {
                    golden_section_minimize(lo, hi, 26, |t| {
                        eval_clause_raw(t, clause, mode)
                            .map(|r| r.0)
                            .unwrap_or(999.0)
                    })
                } else {
                    (times[i], errs[i])
                };
                if best_err <= 0.05 {
                    let duplicate = pass_times.iter().any(|(pt, _)| (pt - best_t).abs() < 0.15);
                    if !duplicate {
                        pass_times.push((best_t, best_err));
                    }
                }
            }
        }

        pass_times.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
        for (p_idx, (pt, perr)) in pass_times.into_iter().enumerate() {
            let sa = sample_body(pt, clause.body_a, mode)?;
            let (_, oct, _, _) = moon_sun_state(pt, mode)?;
            out.push(ExactPassEvent {
                pass_number: p_idx + 1,
                clause_index: ci,
                clause_summary: clause_summary.clone(),
                jd_ut: pt,
                date_utc: format_deep_time_jd(pt).display_utc,
                orb_error_deg: perr,
                body_a_retrograde: sa.speed_lon < 0.0,
                moon_phase: oct,
                moon_phase_label: oct.label().to_string(),
            });
        }
    }

    out.sort_by(|a, b| {
        a.jd_ut
            .partial_cmp(&b.jd_ut)
            .unwrap_or(std::cmp::Ordering::Equal)
    });
    Ok(out)
}

fn scan_chunk_windows(
    chunk_start: f64,
    chunk_end: f64,
    query: &CelestialPatternQuery,
    mode: EvalCoordMode<'_>,
) -> Result<(Vec<(f64, f64)>, u64), String> {
    let _guard = ScopedStateGuard::reset_on_drop();
    let mut eval_count = 0u64;

    if query.clauses.is_empty() {
        // Pure Moon-phase filter scan
        let step = 0.25;
        let n = ((chunk_end - chunk_start) / step).ceil().max(1.0) as usize;
        let mut active = Vec::new();
        let mut in_run = false;
        let mut run_start = chunk_start;
        for i in 0..=n {
            let t = (chunk_start + i as f64 * step).min(chunk_end);
            eval_count += 1;
            let (_, oct, _, _) = moon_sun_state(t, mode)?;
            let matches_phase = query.moon_phases.is_empty() || query.moon_phases.contains(&oct);
            if matches_phase && !in_run {
                run_start = t;
                in_run = true;
            } else if !matches_phase && in_run {
                active.push((run_start, (t - step).max(run_start)));
                in_run = false;
            }
        }
        if in_run {
            active.push((run_start, chunk_end));
        }
        return Ok((active, eval_count));
    }

    // Step 1: Identify coarse scan interval(s) using slowest clause in All mode,
    // or union of all clauses in Any mode.
    let slowest_idx = query
        .clauses
        .iter()
        .enumerate()
        .min_by(|(_, a), (_, b)| {
            clause_max_relative_speed(a)
                .partial_cmp(&clause_max_relative_speed(b))
                .unwrap_or(std::cmp::Ordering::Equal)
        })
        .map(|(idx, _)| idx)
        .unwrap_or(0);

    let slowest_clause = &query.clauses[slowest_idx];
    let has_moon_clause = query.clauses.iter().any(|c| {
        c.body_a == SE_MOON as i32
            || matches!(c.target, PatternTarget::SkyBody { body_b } if body_b == SE_MOON as i32)
    });

    let coarse_indices: Vec<usize> = match query.match_mode {
        PatternMatchMode::All => vec![slowest_idx],
        PatternMatchMode::Any => (0..query.clauses.len()).collect(),
    };

    let mut coarse_intervals: Vec<(f64, f64)> = Vec::new();
    for ci in coarse_indices {
        let c = &query.clauses[ci];
        let vmax = clause_max_relative_speed(c);
        let dt_coarse = if c.body_a == SE_MOON as i32
            || matches!(c.target, PatternTarget::SkyBody { body_b } if body_b == SE_MOON as i32)
        {
            0.25
        } else {
            ((c.orb_deg.max(1.5) * 1.5) / vmax).clamp(0.25, 30.0)
        };
        let threshold = c.orb_deg + vmax * dt_coarse * 0.6;
        let steps = ((chunk_end - chunk_start) / dt_coarse).ceil().max(1.0) as usize;
        let mut prev_t = chunk_start;
        eval_count += 1;
        let (mut prev_err, _, _, _) = eval_clause_raw(prev_t, c, mode)?;

        let mut active_lo: Option<f64> = if prev_err <= threshold {
            Some(prev_t)
        } else {
            None
        };

        for step_i in 1..=steps {
            let t = (chunk_start + step_i as f64 * dt_coarse).min(chunk_end);
            eval_count += 1;
            let (err, _, _, _) = eval_clause_raw(t, c, mode)?;
            let margin = err.min(prev_err);
            let bracket_hit = margin <= threshold;
            if bracket_hit {
                if active_lo.is_none() {
                    active_lo = Some(prev_t);
                }
            } else if let Some(lo) = active_lo.take() {
                coarse_intervals.push((lo, prev_t));
            }
            prev_t = t;
            prev_err = err;
        }
        if let Some(lo) = active_lo {
            coarse_intervals.push((lo, chunk_end));
        }
    }

    if coarse_intervals.is_empty() {
        return Ok((Vec::new(), eval_count));
    }

    // Merge overlapping coarse intervals
    coarse_intervals.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
    let mut merged_coarse: Vec<(f64, f64)> = Vec::with_capacity(coarse_intervals.len());
    for (s, e) in coarse_intervals {
        if let Some(last) = merged_coarse.last_mut() {
            if s <= last.1 + 0.5 {
                last.1 = last.1.max(e);
                continue;
            }
        }
        merged_coarse.push((s, e));
    }

    // Determine global max speed & fine grid step (Moon-phase splitting is performed
    // later only on matched windows, so slow planet searches never drop to hourly steps)
    let global_vmax = query
        .clauses
        .iter()
        .map(clause_max_relative_speed)
        .fold(0.05f64, f64::max);
    let min_orb = query
        .clauses
        .iter()
        .map(|c| c.orb_deg)
        .fold(3.0_f64, f64::min);
    let dt_fine: f64 = if has_moon_clause {
        (min_orb * 0.45 / global_vmax).clamp(0.04, 1.0 / 8.0)
    } else {
        (min_orb * 0.5 / global_vmax).clamp(0.25, 2.0)
    };
    let dt_sub: f64 = (dt_fine / 5.0_f64).max(1.0 / 48.0);
    let _ = slowest_clause;

    let mut active_windows: Vec<(f64, f64)> = Vec::new();
    for (iv_start, iv_end) in merged_coarse {
        let mut t = iv_start;
        let mut run_start: Option<f64> = None;
        let mut prev_t = t;
        let mut prev_ok = false;
        let mut prev_ratio = f64::INFINITY;

        loop {
            let t_clamped = t.min(iv_end);
            eval_count += 1;
            let (ok, ratio) = evaluate_query_geometry_at(t_clamped, query, mode)?;
            if !ok
                && !prev_ok
                && ratio < 1.35
                && prev_ratio < 1.35
                && t_clamped > prev_t + dt_sub * 1.5
            {
                let mut st = prev_t + dt_sub;
                while st < t_clamped {
                    eval_count += 1;
                    let (sok, _) = evaluate_query_geometry_at(st, query, mode)?;
                    if sok && run_start.is_none() {
                        let exact_s = if st > chunk_start + 1e-6 {
                            bisect_boundary(st, (st - dt_sub).max(chunk_start), query, mode)
                        } else {
                            st
                        };
                        run_start = Some(exact_s);
                    } else if !sok && run_start.is_some() {
                        let s0 = run_start.take().unwrap();
                        let exact_e = bisect_boundary((st - dt_sub).max(s0), st, query, mode);
                        active_windows.push((s0, exact_e.max(s0)));
                    }
                    st += dt_sub;
                }
            }

            if ok && run_start.is_none() {
                let exact_s = if t_clamped > iv_start + 1e-6 && !prev_ok {
                    bisect_boundary(t_clamped, prev_t, query, mode)
                } else {
                    t_clamped
                };
                run_start = Some(exact_s);
            } else if !ok && run_start.is_some() {
                let s0 = run_start.take().unwrap();
                let exact_e = bisect_boundary(prev_t.max(s0), t_clamped, query, mode);
                active_windows.push((s0, exact_e.max(s0)));
            }

            prev_t = t_clamped;
            prev_ok = ok;
            prev_ratio = ratio;
            if t_clamped >= iv_end {
                break;
            }
            t += dt_fine;
        }
        if let Some(s0) = run_start {
            active_windows.push((s0, iv_end));
        }
    }

    Ok((active_windows, eval_count))
}

fn collect_knowledge_links(
    preset_kb_slug: Option<&str>,
    clauses: &[AspectClauseSpec],
    phases: &[MoonPhaseOctant],
    extra_slugs: &[&str],
) -> Vec<KnowledgeLink> {
    let mut links = Vec::new();
    let mut seen = BTreeSet::new();
    let mut push = |link: KnowledgeLink| {
        if seen.insert(link.slug.clone()) {
            links.push(link);
        }
    };
    if let Some(pslug) = preset_kb_slug
        && let Some(l) = knowledge_link_for_slug(pslug)
    {
        push(l);
    }
    for c in clauses {
        push(knowledge_link_for_aspect(c.angle_deg));
    }
    for ph in phases {
        push(knowledge_link_for_moon_phase(ph.octant_index()));
    }
    for slug in extra_slugs {
        if let Some(l) = knowledge_link_for_slug(slug) {
            push(l);
        }
    }
    links
}

fn sort_windows_by_direction(
    windows: &mut [(f64, f64)],
    dir: &PatternScanDirection,
    anchor_jd: Option<f64>,
) {
    match dir {
        PatternScanDirection::Forward => {
            windows.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
        }
        PatternScanDirection::Backward => {
            windows.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap_or(std::cmp::Ordering::Equal));
        }
        PatternScanDirection::NearestToCurrent | PatternScanDirection::NearestTo { .. } => {
            let anc = anchor_jd.unwrap();
            windows.sort_by(|a, b| {
                let ma = 0.5 * (a.0 + a.1);
                let mb = 0.5 * (b.0 + b.1);
                (ma - anc)
                    .abs()
                    .partial_cmp(&(mb - anc).abs())
                    .unwrap_or(std::cmp::Ordering::Equal)
            });
        }
    }
}

fn finalize_window(
    match_index: usize,
    w_start: f64,
    w_end: f64,
    query: &CelestialPatternQuery,
    mode: EvalCoordMode<'_>,
) -> Result<PatternWindowMatch, String> {
    let eps = ((w_end - w_start) * 0.0005).min(1e-5);
    let search_lo = w_start + eps;
    let search_hi = (w_end - eps).max(search_lo);

    let peak_jd = if !query.clauses.is_empty() && search_hi > search_lo + 1e-6 {
        let sample_n = ((search_hi - search_lo) / 0.5).ceil().clamp(6.0, 240.0) as usize;
        let dt = (search_hi - search_lo) / sample_n as f64;
        let mut best_i = 0usize;
        let mut best_val = f64::INFINITY;
        let mut grid_vals = Vec::with_capacity(sample_n + 1);
        for i in 0..=sample_n {
            let t = (search_lo + i as f64 * dt).min(search_hi);
            let val = continuous_orb_ratio(t, query, mode).unwrap_or(999.0);
            if val < best_val {
                best_val = val;
                best_i = i;
            }
            grid_vals.push((t, val));
        }
        let g_lo = grid_vals[best_i.saturating_sub(1)].0;
        let g_hi = grid_vals[(best_i + 1).min(grid_vals.len() - 1)].0;
        if g_hi > g_lo + 1e-6 {
            golden_section_minimize(g_lo, g_hi, 24, |t| {
                continuous_orb_ratio(t, query, mode).unwrap_or(999.0)
            })
            .0
        } else {
            grid_vals[best_i].0
        }
    } else {
        0.5 * (w_start + w_end)
    };

    let (elong, oct, illum, _) = moon_sun_state(peak_jd, mode)?;
    let (is_eclipse, eclipse_kind) =
        if oct == MoonPhaseOctant::NewMoon || oct == MoonPhaseOctant::FullMoon {
            check_syzygy_eclipse(w_start, w_end, oct, mode)?
        } else {
            (false, None)
        };

    let mut max_orb = 0.0f64;
    let mut sum_sq = 0.0f64;
    let mut clause_snapshots = Vec::with_capacity(query.clauses.len());
    for c in &query.clauses {
        let (err, is_app, sa, sb_opt) = eval_clause_raw(peak_jd, c, mode)?;
        max_orb = max_orb.max(err);
        sum_sq += err * err;

        let target_label = match &c.target {
            PatternTarget::SkyBody { body_b } => body_name(*body_b),
            PatternTarget::FixedLongitude { label, .. } => label.clone(),
        };
        let target_lon = match (&c.target, sb_opt) {
            (PatternTarget::SkyBody { .. }, Some(sb)) => sb.lon,
            (PatternTarget::FixedLongitude { lon_deg, .. }, _) => normalize_deg(*lon_deg),
            _ => 0.0,
        };
        let eff_a_lon = match c.channel {
            AspectChannel::Zodiacal => sa.lon,
            AspectChannel::Antiscia => laminar_one::geom::antiscia_deg(sa.lon),
            AspectChannel::ContraAntiscia => laminar_one::geom::contra_antiscia_deg(sa.lon),
        };
        let actual_sep = signed_angular_dist(target_lon, eff_a_lon).abs();
        let sign_idx = ((sa.lon / 30.0).floor() as u8) % 12;
        clause_snapshots.push(ClauseMatchSnapshot {
            body_a: c.body_a,
            body_a_name: body_name(c.body_a),
            target_label,
            aspect_name: aspect_label_for_angle(c.angle_deg),
            target_angle_deg: c.angle_deg,
            actual_separation_deg: actual_sep,
            orb_error_deg: err,
            is_applying: is_app,
            body_a_lon: eff_a_lon,
            target_lon,
            body_a_sign_index: sign_idx,
            body_a_sign_name: format!("{:?}", Sign::from_index(sign_idx as usize)),
            body_a_retrograde: sa.speed_lon < 0.0,
        });
    }

    let rms_orb = if query.clauses.is_empty() {
        0.0
    } else {
        (sum_sq / query.clauses.len() as f64).sqrt()
    };

    let exact_passes = find_exact_passes_in_window(w_start, w_end, query, mode)?;

    // Knowledgebase links (deduplicated)
    let extra: &[&str] = if is_eclipse {
        &["kb://lunations/eclipses"]
    } else {
        &[]
    };
    let k_links = collect_knowledge_links(
        query.preset_kb_slug.as_deref(),
        &query.clauses,
        &[oct],
        extra,
    );

    Ok(PatternWindowMatch {
        match_index,
        start_jd: w_start,
        peak_jd,
        end_jd: w_end,
        start_date_utc: format_deep_time_jd(w_start).display_utc,
        peak_date_utc: format_deep_time_jd(peak_jd).display_utc,
        end_date_utc: format_deep_time_jd(w_end).display_utc,
        peak_year: format_deep_time_jd(peak_jd).year,
        duration_days: (w_end - w_start).max(0.0),
        peak_max_orb_deg: max_orb,
        peak_rms_orb_deg: rms_orb,
        moon_phase: oct,
        moon_phase_index: oct.octant_index(),
        moon_phase_label: oct.label().to_string(),
        moon_phase_symbol: oct.symbol().to_string(),
        moon_elongation_deg: elong,
        moon_illumination_pct: illum,
        is_eclipse,
        eclipse_kind,
        exact_passes,
        clause_snapshots,
        knowledge_links: k_links,
    })
}

fn split_window_by_moon_phase(
    w_start: f64,
    w_end: f64,
    mode: EvalCoordMode<'_>,
) -> Result<Vec<(f64, f64, MoonPhaseOctant)>, String> {
    if w_end - w_start < 1.0 / 48.0 {
        let (_, oct, _, _) = moon_sun_state(0.5 * (w_start + w_end), mode)?;
        return Ok(vec![(w_start, w_end, oct)]);
    }

    let step = 1.0 / 24.0;
    let steps = ((w_end - w_start) / step).ceil().max(1.0) as usize;
    let mut segs = Vec::new();
    let mut seg_start = w_start;
    let mut prev_t = w_start;
    let (_, mut prev_oct, _, _) = moon_sun_state(w_start, mode)?;

    for i in 1..=steps {
        let t = (w_start + i as f64 * step).min(w_end);
        let (_, oct, _, _) = moon_sun_state(t, mode)?;
        if oct != prev_oct {
            let split_t = bisect_octant_transition(prev_t, t, prev_oct, mode);
            segs.push((seg_start, split_t, prev_oct));
            seg_start = split_t;
            prev_oct = oct;
        }
        prev_t = t;
    }
    segs.push((seg_start, w_end, prev_oct));
    Ok(segs)
}

// ─────────────────────────────────────────────────────────────────────────────
// SPECIAL PUBLIC ENTRYPOINT: All-Time Celestial Pattern Finder
// ─────────────────────────────────────────────────────────────────────────────

/// PARABOLA's special unified pattern finder across arbitrary combinations of
/// planetary aspects, natal-relative degrees, and Moon phases across the full
/// ~30,390-year DE441 ephemeris.
pub fn find_celestial_patterns(
    query: &CelestialPatternQuery,
) -> Result<CelestialPatternSearchResult, String> {
    let t0 = Instant::now();

    if query.clauses.is_empty() && query.moon_phases.is_empty() {
        return Err("Provide at least one aspect clause or Moon phase filter".to_string());
    }
    for (idx, c) in query.clauses.iter().enumerate() {
        if !c.angle_deg.is_finite() || c.angle_deg < 0.0 || c.angle_deg > 180.0 {
            return Err(format!("Clause #{idx} angle_deg must be in 0..=180"));
        }
        if !c.orb_deg.is_finite() || c.orb_deg <= 0.0 || c.orb_deg > 30.0 {
            return Err(format!("Clause #{idx} orb_deg must be in (0, 30]"));
        }
        if let PatternTarget::SkyBody { body_b } = c.target {
            if body_b == c.body_a {
                return Err(format!(
                    "Clause #{idx}: body_a and body_b cannot be identical ({})",
                    body_name(c.body_a)
                ));
            }
        }
    }

    let jd_start = query
        .jd_start
        .unwrap_or(DE441_SEARCH_MIN_JD)
        .max(DE441_SEARCH_MIN_JD);
    let jd_end = query
        .jd_end
        .unwrap_or(DE441_SEARCH_MAX_JD)
        .min(DE441_SEARCH_MAX_JD);
    if jd_end <= jd_start {
        return Err("jd_end must be greater than jd_start".to_string());
    }
    let full_de441_all_time =
        jd_start <= DE441_SEARCH_MIN_JD + 100.0 && jd_end >= DE441_SEARCH_MAX_JD - 100.0;

    let max_results = query.max_results.clamp(1, 2000);

    // Pre-validate custom sidereal configuration across endpoints BEFORE scanning
    if let Some(ref cfg) = query.sidereal_config {
        laminar_one::sidereal::PreparedSiderealTransform::prepare(
            JulianDate::from_f64(jd_start),
            cfg,
        )
        .map_err(|e| format!("Sidereal config invalid at search start: {e}"))?;
        laminar_one::sidereal::PreparedSiderealTransform::prepare(
            JulianDate::from_f64(jd_end),
            cfg,
        )
        .map_err(|e| format!("Sidereal config invalid at search end: {e}"))?;
    }

    let coord_mode = if let Some(ref cfg) = query.sidereal_config {
        EvalCoordMode::CustomSidereal(cfg)
    } else if let Some(ayan_id) = query.sidereal_ayanamsa {
        EvalCoordMode::LegacySidereal(ayan_id)
    } else {
        EvalCoordMode::Tropical
    };

    // Determine macro chunk size & wave execution order
    let slowest_vmax = query
        .clauses
        .iter()
        .map(clause_max_relative_speed)
        .fold(15.8f64, f64::min);
    let has_moon_clause = query.clauses.iter().any(|c| {
        c.body_a == SE_MOON as i32
            || matches!(c.target, PatternTarget::SkyBody { body_b } if body_b == SE_MOON as i32)
    });
    let macro_days = if query.clauses.is_empty() || slowest_vmax >= 1.5 {
        365.25 * 5.0 // 5 years for Moon/Mercury-only patterns
    } else if max_results <= 64
        && !matches!(
            query.scan_direction,
            PatternScanDirection::Forward | PatternScanDirection::Backward
        )
    {
        365.25 * 25.0 // 25-year anchor chunks allow early stop on 1 small wave
    } else {
        365.25 * 100.0
    };

    let mut chunks: Vec<(f64, f64)> = Vec::new();
    let mut cur = jd_start;
    while cur < jd_end {
        let next = (cur + macro_days).min(jd_end);
        chunks.push((cur, next));
        cur = next;
    }

    // Order chunks according to ScanDirection so frequent patterns terminate immediately
    let now_jd = current_utc_jd();
    let anchor_jd = match query.scan_direction {
        PatternScanDirection::NearestTo { anchor_jd } => Some(anchor_jd.clamp(jd_start, jd_end)),
        PatternScanDirection::NearestToCurrent => Some(now_jd.clamp(jd_start, jd_end)),
        PatternScanDirection::Forward | PatternScanDirection::Backward => None,
    };

    match query.scan_direction {
        PatternScanDirection::Forward => {}
        PatternScanDirection::Backward => chunks.reverse(),
        PatternScanDirection::NearestToCurrent | PatternScanDirection::NearestTo { .. } => {
            let anc = anchor_jd.unwrap();
            chunks.sort_by(|a, b| {
                let da = (0.5 * (a.0 + a.1) - anc).abs();
                let db = (0.5 * (b.0 + b.1) - anc).abs();
                da.partial_cmp(&db).unwrap_or(std::cmp::Ordering::Equal)
            });
        }
    }

    let n_threads = rayon::current_num_threads().clamp(4, 16);
    let wave_size = n_threads;
    let total_evals = AtomicU64::new(0);
    let mut raw_windows: Vec<(f64, f64)> = Vec::new();
    let need_phase_split =
        query.separate_by_moon_phase || !query.moon_phases.is_empty() || query.eclipse_only;

    for wave in chunks.chunks(wave_size) {
        let wave_res: Result<Vec<Vec<(f64, f64)>>, String> = wave
            .par_iter()
            .map(|&(cs, ce)| {
                let (wins, evals) = scan_chunk_windows(cs, ce, query, coord_mode)?;
                total_evals.fetch_add(evals, Ordering::Relaxed);
                Ok(wins)
            })
            .collect();
        for wlist in wave_res? {
            raw_windows.extend(wlist);
        }

        // Early stop as soon as gathered windows safely cover max_results.
        let required_raw = if query.eclipse_only {
            max_results.saturating_mul(6) + 8
        } else if !query.moon_phases.is_empty() {
            let mult = (8 / query.moon_phases.len()).max(2);
            max_results.saturating_mul(mult) + 6
        } else if query.separate_by_moon_phase && !has_moon_clause && !query.clauses.is_empty() {
            // Each slow outer conjunction splits across multiple lunar octants
            (max_results / 3).max(4) + 2
        } else {
            max_results + 4
        };
        if raw_windows.len() >= required_raw {
            break;
        }
    }

    // Merge chunk-boundary contiguous windows chronologically
    raw_windows.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
    let mut merged: Vec<(f64, f64)> = Vec::with_capacity(raw_windows.len());
    for (s, e) in raw_windows {
        if let Some(last) = merged.last_mut() {
            if s <= last.1 + 1e-3 {
                last.1 = last.1.max(e);
                continue;
            }
        }
        merged.push((s, e));
    }

    // Order merged windows BEFORE optional hourly Moon-phase splitting so we break lazily
    sort_windows_by_direction(&mut merged, &query.scan_direction, anchor_jd);

    // Lazy Moon-phase splitting & filtering before final match construction
    let mut candidate_segments: Vec<(f64, f64)> = Vec::new();
    let mut early_truncated = false;
    for (ws, we) in merged {
        if need_phase_split {
            for (ss, se, oct) in split_window_by_moon_phase(ws, we, coord_mode)? {
                if query.eclipse_only
                    && oct != MoonPhaseOctant::NewMoon
                    && oct != MoonPhaseOctant::FullMoon
                {
                    continue;
                }
                if !query.moon_phases.is_empty() && !query.moon_phases.contains(&oct) {
                    continue;
                }
                if query.eclipse_only {
                    let (is_ecl, _) = check_syzygy_eclipse(ss, se, oct, coord_mode)?;
                    if !is_ecl {
                        continue;
                    }
                }
                candidate_segments.push((ss, se));
            }
            if candidate_segments.len() >= max_results + 12 {
                early_truncated = true;
                break;
            }
        } else {
            candidate_segments.push((ws, we));
            if candidate_segments.len() > max_results {
                early_truncated = true;
                break;
            }
        }
    }

    // Order candidates according to requested ScanDirection BEFORE slicing to max_results
    sort_windows_by_direction(&mut candidate_segments, &query.scan_direction, anchor_jd);

    let truncated = early_truncated || candidate_segments.len() > max_results;
    candidate_segments.truncate(max_results);

    // Finalize rich match records in parallel
    let finalized_res: Result<Vec<PatternWindowMatch>, String> = candidate_segments
        .par_iter()
        .enumerate()
        .map(|(i, &(s, e))| finalize_window(i, s, e, query, coord_mode))
        .collect();
    let mut matches = finalized_res?;

    // Re-index deterministically
    for (i, m) in matches.iter_mut().enumerate() {
        m.match_index = i;
    }

    // Build all 8 Moon-phase groups & phase histogram
    let mut phase_counts = vec![0usize; 8];
    let mut grouped_buckets: [Vec<PatternWindowMatch>; 8] = Default::default();
    for m in &matches {
        let idx = (m.moon_phase_index as usize) % 8;
        phase_counts[idx] += 1;
        grouped_buckets[idx].push(m.clone());
    }

    let moon_phase_groups: Vec<MoonPhaseMatchGroup> = if query.separate_by_moon_phase {
        MoonPhaseOctant::ALL
            .iter()
            .enumerate()
            .map(|(idx, &oct)| MoonPhaseMatchGroup {
                phase: oct,
                octant_index: idx as u8,
                label: oct.label().to_string(),
                symbol: oct.symbol().to_string(),
                match_count: grouped_buckets[idx].len(),
                knowledge_link: knowledge_link_for_moon_phase(idx as u8),
                matches: std::mem::take(&mut grouped_buckets[idx]),
            })
            .collect()
    } else {
        Vec::new()
    };

    // Query-level knowledgebase links
    let phases_for_links: Vec<MoonPhaseOctant> =
        if query.separate_by_moon_phase || !query.moon_phases.is_empty() {
            if query.moon_phases.is_empty() {
                vec![MoonPhaseOctant::NewMoon, MoonPhaseOctant::FullMoon]
            } else {
                query.moon_phases.clone()
            }
        } else {
            Vec::new()
        };
    let q_links = collect_knowledge_links(
        query.preset_kb_slug.as_deref(),
        &query.clauses,
        &phases_for_links,
        &[],
    );

    Ok(CelestialPatternSearchResult {
        query: query.clone(),
        scanned_start_jd: jd_start,
        scanned_end_jd: jd_end,
        scanned_start_utc: format_deep_time_jd(jd_start).display_utc,
        scanned_end_utc: format_deep_time_jd(jd_end).display_utc,
        full_de441_all_time,
        truncated,
        elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
        coarse_evaluations: total_evals.load(Ordering::Relaxed),
        total_matches: matches.len(),
        matches,
        moon_phase_groups,
        phase_counts,
        knowledge_links: q_links,
    })
}

// ─────────────────────────────────────────────────────────────────────────────
// Companion Helpers: Chart Pattern Extraction, Presets & Alert Evaluation
// ─────────────────────────────────────────────────────────────────────────────

const EXTRACT_ANGLES: &[f64] = &[0.0, 60.0, 90.0, 120.0, 180.0];

struct ResolvedBodyLon {
    ipl: i32,
    name: String,
    lon: f64,
}

fn sample_bodies_with_sidereal(
    jd_ut: f64,
    body_ids: &[i32],
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Result<Vec<ResolvedBodyLon>, String> {
    let _guard = ScopedStateGuard::reset_on_drop();
    let mode = if let Some(cfg) = sidereal_config {
        EvalCoordMode::CustomSidereal(cfg)
    } else if let Some(ayan) = sidereal_ayanamsa {
        EvalCoordMode::LegacySidereal(ayan)
    } else {
        EvalCoordMode::Tropical
    };
    let mut out = Vec::with_capacity(body_ids.len());
    for &id in body_ids {
        let s = sample_body(jd_ut, id, mode)?;
        out.push(ResolvedBodyLon {
            ipl: id,
            name: body_name(id),
            lon: s.lon,
        });
    }
    Ok(out)
}

/// Extracts an executable `CelestialPatternQuery` from a given chart/epoch (`jd_ut`)
/// so its aspect signature can be searched across all of time to identify similar epochs.
///
/// - `mode == "natal_transits"`: anchors aspects to the chart's own `FixedLongitude` positions
///   (finding planetary return/transit configurations).
/// - `mode == "mundane_sky"` (default): extracts the tightest sky-to-sky planetary aspects
///   forming at `jd_ut` so `find_celestial_patterns` can locate past/future historical rhymes.
pub fn extract_chart_pattern(
    jd_ut: f64,
    mode: &str,
    max_clauses: usize,
    orb_deg: f64,
    include_moon: bool,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<SiderealConfig>,
) -> Result<CelestialPatternQuery, String> {
    let max_c = max_clauses.clamp(1, 6);
    let orb = orb_deg.clamp(0.25, 12.0);
    let planets = sample_bodies_with_sidereal(
        jd_ut,
        DEFAULT_BODY_IDS,
        sidereal_ayanamsa,
        sidereal_config.as_ref(),
    )?;

    let filtered: Vec<_> = planets
        .into_iter()
        .filter(|p| include_moon || p.ipl != SE_MOON as i32)
        .collect();

    if mode.eq_ignore_ascii_case("natal_transits") {
        let clauses = filtered
            .into_iter()
            .take(max_c)
            .map(|p| {
                let lon_d = normalize_deg(p.lon);
                AspectClauseSpec::fixed(
                    p.ipl,
                    lon_d,
                    format!("Natal {} ({lon_d:.2}°)", p.name),
                    Some(p.ipl),
                    0.0,
                    orb,
                )
            })
            .collect();
        return Ok(CelestialPatternQuery {
            label: Some(format!(
                "Chart Transit Fingerprint @ {}",
                format_deep_time_jd(jd_ut).display_utc
            )),
            clauses,
            match_mode: PatternMatchMode::All,
            sidereal_ayanamsa,
            sidereal_config,
            preset_kb_slug: Some("kb://cycles/pattern-resonance".to_string()),
            ..Default::default()
        });
    }

    // Mundane sky-to-sky extraction: rank all tightest aspects (breaking ties toward slower outer planets)
    let mut ranked: Vec<(f64, usize, i32, i32, f64)> = Vec::new();
    for i in 0..filtered.len() {
        for j in (i + 1)..filtered.len() {
            let a = &filtered[i];
            let b = &filtered[j];
            let sep = signed_angular_dist(a.lon, b.lon).abs();
            for &ang in EXTRACT_ANGLES {
                let err = (sep - ang).abs();
                if err <= orb.max(3.5) {
                    // Weight outer planets higher cleanly so rare cycle locks aren't crowded out
                    let speed_bonus = 1.0
                        / (body_max_speed_deg_per_day(a.ipl) + body_max_speed_deg_per_day(b.ipl));
                    let score = err - speed_bonus * 0.05;
                    ranked.push((score, i + j, a.ipl, b.ipl, ang));
                }
            }
        }
    }
    ranked.sort_by(|x, y| x.0.partial_cmp(&y.0).unwrap_or(std::cmp::Ordering::Equal));

    let mut seen_pairs: BTreeSet<(i32, i32)> = BTreeSet::new();
    let mut clauses = Vec::new();
    for (_, _, a, b, ang) in ranked {
        let pair = if a < b { (a, b) } else { (b, a) };
        if seen_pairs.insert(pair) {
            clauses.push(AspectClauseSpec::sky(a, b, ang, orb));
            if clauses.len() >= max_c {
                break;
            }
        }
    }

    if clauses.is_empty() {
        // Fallback: tightest Conjunction/Aspect pair on slowest two available bodies
        let mut fallback_pairs = Vec::new();
        for i in 0..filtered.len() {
            for j in (i + 1)..filtered.len() {
                let a = &filtered[i];
                let b = &filtered[j];
                let sep = signed_angular_dist(a.lon, b.lon).abs();
                let mut best_ang = 0.0;
                let mut best_err = f64::INFINITY;
                for &ang in EXTRACT_ANGLES {
                    let e = (sep - ang).abs();
                    if e < best_err {
                        best_err = e;
                        best_ang = ang;
                    }
                }
                fallback_pairs.push((best_err, a.ipl, b.ipl, best_ang));
            }
        }
        fallback_pairs.sort_by(|x, y| x.0.partial_cmp(&y.0).unwrap_or(std::cmp::Ordering::Equal));
        if let Some((err, a, b, ang)) = fallback_pairs.first() {
            clauses.push(AspectClauseSpec::sky(
                *a,
                *b,
                *ang,
                err.max(orb).clamp(1.0, 10.0),
            ));
        }
    }

    Ok(CelestialPatternQuery {
        label: Some(format!(
            "Similar Sky Pattern @ {}",
            format_deep_time_jd(jd_ut).display_utc
        )),
        clauses,
        match_mode: PatternMatchMode::All,
        sidereal_ayanamsa,
        sidereal_config,
        preset_kb_slug: Some("kb://cycles/pattern-resonance".to_string()),
        ..Default::default()
    })
}

fn resolve_reference_jd_and_label(
    cases_root: &Path,
    case_id: Option<&str>,
    chart_id: Option<&str>,
    reference_jd_ut: Option<f64>,
) -> Result<(f64, String, Option<i32>, Option<SiderealConfig>), String> {
    if let Some(cid) = case_id {
        let case =
            get_case_in_dir(cases_root, cid).ok_or_else(|| format!("Case '{cid}' not found"))?;
        let chart = if let Some(chid) = chart_id {
            case.charts
                .iter()
                .find(|c| c.id == chid)
                .ok_or_else(|| format!("Chart '{chid}' not found in case '{cid}'"))?
        } else if let Some(ref pid) = case.primary_chart_id {
            case.charts
                .iter()
                .find(|c| c.id == *pid)
                .or_else(|| case.charts.first())
                .ok_or_else(|| format!("Case '{cid}' has no charts"))?
        } else {
            case.charts
                .first()
                .ok_or_else(|| format!("Case '{cid}' has no charts"))?
        };
        return Ok((
            chart.jd_ut,
            format!("{} • {}", case.title, chart.label),
            chart.sidereal_ayanamsa,
            chart.sidereal_config.clone(),
        ));
    }
    if let Some(jd) = reference_jd_ut {
        return Ok((jd, format_deep_time_jd(jd).display_utc, None, None));
    }
    Err("This chart-relative preset requires either case_id or reference_jd_ut".to_string())
}

/// Builds a named preset `CelestialPatternQuery` (mundane sky cycles OR natal lifecycle returns).
pub fn build_preset_pattern_query(
    preset_key: &str,
    case_id: Option<&str>,
    chart_id: Option<&str>,
    reference_jd_ut: Option<f64>,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<SiderealConfig>,
) -> Result<CelestialPatternQuery, String> {
    build_preset_pattern_query_in_dir(
        &resolve_vault_cases_dir(),
        preset_key,
        case_id,
        chart_id,
        reference_jd_ut,
        sidereal_ayanamsa,
        sidereal_config,
    )
}

pub(crate) fn build_preset_pattern_query_in_dir(
    cases_root: &Path,
    preset_key: &str,
    case_id: Option<&str>,
    chart_id: Option<&str>,
    reference_jd_ut: Option<f64>,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<SiderealConfig>,
) -> Result<CelestialPatternQuery, String> {
    let key = preset_key.trim().to_ascii_lowercase().replace('-', "_");
    let sky_preset = |label: &str, clauses: Vec<AspectClauseSpec>, kb: &str| {
        Ok(CelestialPatternQuery {
            label: Some(label.to_string()),
            clauses,
            sidereal_ayanamsa,
            sidereal_config: sidereal_config.clone(),
            preset_kb_slug: Some(kb.to_string()),
            ..Default::default()
        })
    };
    match key.as_str() {
        "great_conjunction" => sky_preset(
            "Great Conjunction (Jupiter ☌ Saturn)",
            vec![AspectClauseSpec::sky(
                SE_JUPITER as i32,
                SE_SATURN as i32,
                0.0,
                3.0,
            )],
            "kb://cycles/great-conjunction",
        ),
        "saturn_pluto_conjunction" => sky_preset(
            "Saturn–Pluto Conjunction (♄ ☌ ♇)",
            vec![AspectClauseSpec::sky(
                SE_SATURN as i32,
                SE_PLUTO as i32,
                0.0,
                3.0,
            )],
            "kb://cycles/saturn-pluto",
        ),
        "uranus_pluto_square" => sky_preset(
            "Uranus–Pluto Square (♅ □ ♇)",
            vec![AspectClauseSpec::sky(
                SE_URANUS as i32,
                SE_PLUTO as i32,
                90.0,
                3.0,
            )],
            "kb://cycles/uranus-pluto",
        ),
        "outer_triple_conjunction" => sky_preset(
            "Outer Planet Triple (♅ ☌ ♆ ☌ ♇)",
            vec![
                AspectClauseSpec::sky(SE_URANUS as i32, SE_NEPTUNE as i32, 0.0, 10.0),
                AspectClauseSpec::sky(SE_NEPTUNE as i32, SE_PLUTO as i32, 0.0, 10.0),
            ],
            "kb://cycles/outer-triple",
        ),
        "full_moon_t_square" => Ok(CelestialPatternQuery {
            label: Some("Full Moon Mars–Saturn Tension (♂ □ ♄ during 🌕)".to_string()),
            clauses: vec![AspectClauseSpec::sky(
                SE_MARS as i32,
                SE_SATURN as i32,
                90.0,
                4.0,
            )],
            moon_phases: vec![MoonPhaseOctant::FullMoon],
            separate_by_moon_phase: true,
            sidereal_ayanamsa,
            sidereal_config,
            preset_kb_slug: Some("kb://lunations/full-moon".to_string()),
            ..Default::default()
        }),
        k => {
            let Some(mon) = LIFECYCLE_MONITORS.iter().find(|m| m.preset_key == k) else {
                return Err(format!("Unknown preset pattern key '{k}'"));
            };
            let (ref_jd, ref_label, ch_ayan, ch_cfg) =
                resolve_reference_jd_and_label(cases_root, case_id, chart_id, reference_jd_ut)?;
            let eff_ayan = sidereal_ayanamsa.or(ch_ayan);
            let eff_cfg = sidereal_config.or(ch_cfg);
            let pls =
                sample_bodies_with_sidereal(ref_jd, &[mon.body_id], eff_ayan, eff_cfg.as_ref())?;
            let natal_pos = pls
                .first()
                .ok_or_else(|| format!("Could not resolve natal {}", body_name(mon.body_id)))?;
            let natal_lon = normalize_deg(natal_pos.lon);
            let mut clause = AspectClauseSpec::fixed(
                mon.body_id,
                natal_lon,
                format!("Natal {} ({natal_lon:.2}°)", natal_pos.name),
                Some(mon.body_id),
                mon.angle_deg,
                mon.orb_deg,
            );
            clause.applying_only = mon.applying_only;
            Ok(CelestialPatternQuery {
                label: Some(format!("{} • {ref_label}", mon.preset_title)),
                clauses: vec![clause],
                jd_start: Some(ref_jd + 90.0),
                jd_end: Some((ref_jd + 36525.0 * 1.2).min(DE441_SEARCH_MAX_JD)),
                scan_direction: PatternScanDirection::NearestToCurrent,
                max_results: 16,
                sidereal_ayanamsa: eff_ayan,
                sidereal_config: eff_cfg,
                preset_kb_slug: Some(mon.kb_slug.to_string()),
                ..Default::default()
            })
        }
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// Pattern Watch Persistence & Lifecycle Return Alert Evaluation
// ─────────────────────────────────────────────────────────────────────────────

static NEXT_WATCH_SEQ: AtomicU64 = AtomicU64::new(1);

fn watches_file_for_cases_dir(cases_root: &Path) -> PathBuf {
    cases_root
        .parent()
        .unwrap_or(cases_root)
        .join("pattern_watches.json")
}

pub fn list_pattern_watches() -> Vec<PatternWatchRule> {
    list_pattern_watches_in_dir(&resolve_vault_cases_dir())
}

pub(crate) fn list_pattern_watches_in_dir(cases_root: &Path) -> Vec<PatternWatchRule> {
    let path = watches_file_for_cases_dir(cases_root);
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
    let Ok(bytes) = crate::vault_crypto::read_vault_file_bytes(&vault_root, &path) else {
        return Vec::new();
    };
    let Ok(raw) = String::from_utf8(bytes) else {
        return Vec::new();
    };
    serde_json::from_str::<Vec<PatternWatchRule>>(&raw).unwrap_or_default()
}

pub fn save_pattern_watch(watch: PatternWatchRule) -> Result<Vec<PatternWatchRule>, String> {
    save_pattern_watch_in_dir(&resolve_vault_cases_dir(), watch)
}

fn write_pattern_watches_in_dir(
    cases_root: &Path,
    list: &[PatternWatchRule],
) -> Result<(), String> {
    let path = watches_file_for_cases_dir(cases_root);
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("Create vault dir: {e}"))?;
    }
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
    let json = serde_json::to_string_pretty(list).map_err(|e| e.to_string())?;
    crate::vault_crypto::write_vault_file_bytes(&vault_root, &path, json.as_bytes())
        .map_err(|e| format!("Write pattern watches: {e}"))
}

pub(crate) fn save_pattern_watch_in_dir(
    cases_root: &Path,
    mut watch: PatternWatchRule,
) -> Result<Vec<PatternWatchRule>, String> {
    if watch.title.trim().is_empty() {
        return Err("Pattern watch title cannot be empty".to_string());
    }
    if watch.id.trim().is_empty() {
        let seq = NEXT_WATCH_SEQ.fetch_add(1, Ordering::Relaxed);
        watch.id = format!("watch_{}_{}", std::process::id(), seq);
    }
    if watch.created_utc.trim().is_empty() {
        watch.created_utc = Utc::now().to_rfc3339();
    }

    let mut list = list_pattern_watches_in_dir(cases_root);
    if let Some(slot) = list.iter_mut().find(|w| w.id == watch.id) {
        *slot = watch;
    } else {
        list.push(watch);
    }
    write_pattern_watches_in_dir(cases_root, &list)?;
    Ok(list)
}

pub fn delete_pattern_watch(id: &str) -> Result<Vec<PatternWatchRule>, String> {
    delete_pattern_watch_in_dir(&resolve_vault_cases_dir(), id)
}

pub(crate) fn delete_pattern_watch_in_dir(
    cases_root: &Path,
    id: &str,
) -> Result<Vec<PatternWatchRule>, String> {
    let mut list = list_pattern_watches_in_dir(cases_root);
    list.retain(|w| w.id != id);
    write_pattern_watches_in_dir(cases_root, &list)?;
    Ok(list)
}

struct LifecycleMonitorDef {
    preset_key: &'static str,
    preset_title: &'static str,
    source_kind: &'static str,
    title_label: &'static str,
    body_id: i32,
    angle_deg: f64,
    orb_deg: f64,
    applying_only: bool,
    monitor_in_alerts: bool,
    kb_slug: &'static str,
}

const LIFECYCLE_MONITORS: &[LifecycleMonitorDef] = &[
    LifecycleMonitorDef {
        preset_key: "saturn_return",
        preset_title: "Saturn Return",
        source_kind: "saturn_return",
        title_label: "Saturn Return",
        body_id: SE_SATURN as i32,
        angle_deg: 0.0,
        orb_deg: 5.0,
        applying_only: false,
        monitor_in_alerts: true,
        kb_slug: "kb://transits/saturn-return",
    },
    LifecycleMonitorDef {
        preset_key: "saturn_return_approaching",
        preset_title: "Saturn Return Approaching (5° Applying)",
        source_kind: "saturn_return",
        title_label: "Saturn Return",
        body_id: SE_SATURN as i32,
        angle_deg: 0.0,
        orb_deg: 5.0,
        applying_only: true,
        monitor_in_alerts: false,
        kb_slug: "kb://transits/saturn-return",
    },
    LifecycleMonitorDef {
        preset_key: "saturn_opposition",
        preset_title: "Saturn Opposition",
        source_kind: "lifecycle_return",
        title_label: "Saturn Opposition",
        body_id: SE_SATURN as i32,
        angle_deg: 180.0,
        orb_deg: 3.5,
        applying_only: false,
        monitor_in_alerts: true,
        kb_slug: "kb://transits/saturn-opposition",
    },
    LifecycleMonitorDef {
        preset_key: "saturn_square",
        preset_title: "Saturn Square",
        source_kind: "lifecycle_return",
        title_label: "Saturn Square",
        body_id: SE_SATURN as i32,
        angle_deg: 90.0,
        orb_deg: 3.0,
        applying_only: false,
        monitor_in_alerts: true,
        kb_slug: "kb://transits/saturn-square",
    },
    LifecycleMonitorDef {
        preset_key: "jupiter_return",
        preset_title: "Jupiter Return",
        source_kind: "lifecycle_return",
        title_label: "Jupiter Return",
        body_id: SE_JUPITER as i32,
        angle_deg: 0.0,
        orb_deg: 4.0,
        applying_only: false,
        monitor_in_alerts: true,
        kb_slug: "kb://transits/jupiter-return",
    },
    LifecycleMonitorDef {
        preset_key: "uranus_opposition",
        preset_title: "Uranus Opposition",
        source_kind: "lifecycle_return",
        title_label: "Uranus Opposition",
        body_id: SE_URANUS as i32,
        angle_deg: 180.0,
        orb_deg: 3.0,
        applying_only: false,
        monitor_in_alerts: true,
        kb_slug: "kb://transits/uranus-opposition",
    },
    LifecycleMonitorDef {
        preset_key: "nodal_return",
        preset_title: "Nodal Return",
        source_kind: "lifecycle_return",
        title_label: "Nodal Return",
        body_id: SE_TRUE_NODE as i32,
        angle_deg: 0.0,
        orb_deg: 3.0,
        applying_only: false,
        monitor_in_alerts: true,
        kb_slug: "kb://transits/nodal-return",
    },
    LifecycleMonitorDef {
        preset_key: "nodal_reversal",
        preset_title: "Inverse Nodal Return",
        source_kind: "lifecycle_return",
        title_label: "Inverse Nodal Return",
        body_id: SE_TRUE_NODE as i32,
        angle_deg: 180.0,
        orb_deg: 3.0,
        applying_only: false,
        monitor_in_alerts: false,
        kb_slug: "kb://transits/nodal-reversal",
    },
    LifecycleMonitorDef {
        preset_key: "chiron_return",
        preset_title: "Chiron Return",
        source_kind: "lifecycle_return",
        title_label: "Chiron Return",
        body_id: SE_CHIRON as i32,
        angle_deg: 0.0,
        orb_deg: 3.0,
        applying_only: false,
        monitor_in_alerts: true,
        kb_slug: "kb://transits/chiron-return",
    },
];

fn classify_alert_stage(
    check_jd: f64,
    start_jd: f64,
    first_exact_jd: Option<f64>,
    peak_jd: f64,
) -> &'static str {
    let target_exact = first_exact_jd.unwrap_or(peak_jd);
    if start_jd > check_jd {
        "about_to_begin"
    } else if target_exact >= check_jd {
        if target_exact - check_jd <= 14.0 {
            "exact_imminent"
        } else {
            "about_to_begin"
        }
    } else {
        "active_window"
    }
}

pub fn evaluate_pattern_alerts(
    lookahead_days: f64,
    case_id: Option<&str>,
    include_natal_returns: bool,
    reference_jd_ut: Option<f64>,
) -> Result<PatternAlertsEvaluation, String> {
    evaluate_pattern_alerts_in_dir(
        &resolve_vault_cases_dir(),
        lookahead_days,
        case_id,
        include_natal_returns,
        reference_jd_ut,
    )
}

pub(crate) fn evaluate_pattern_alerts_in_dir(
    cases_root: &Path,
    lookahead_days: f64,
    case_id: Option<&str>,
    include_natal_returns: bool,
    reference_jd_ut: Option<f64>,
) -> Result<PatternAlertsEvaluation, String> {
    let check_jd = reference_jd_ut.unwrap_or_else(current_utc_jd);
    let horizon = lookahead_days.clamp(7.0, 3650.0);
    let mut alerts = Vec::new();
    let mut cases_scanned = 0usize;

    if include_natal_returns {
        let cases_to_scan = if let Some(cid) = case_id {
            get_case_in_dir(cases_root, cid)
                .into_iter()
                .collect::<Vec<_>>()
        } else {
            list_cases_in_dir(cases_root)
                .into_iter()
                .filter_map(|s| get_case_in_dir(cases_root, &s.id))
                .collect::<Vec<_>>()
        };

        let monitor_bodies: Vec<i32> = vec![
            SE_SATURN as i32,
            SE_JUPITER as i32,
            SE_URANUS as i32,
            SE_TRUE_NODE as i32,
            SE_CHIRON as i32,
        ];

        for c in cases_to_scan {
            cases_scanned += 1;
            let primary_chart = c
                .primary_chart_id
                .as_ref()
                .and_then(|pid| c.charts.iter().find(|ch| ch.id == *pid))
                .or_else(|| c.charts.first());
            let Some(ch) = primary_chart else {
                continue;
            };
            // Vault-wide, a linked chart is scanned once, in its home case.
            if case_id.is_none() && ch.linked_from_case_id.is_some() {
                continue;
            }
            // Only evaluate returns at least 120 days after birth/chart epoch
            if check_jd + horizon <= ch.jd_ut + 120.0 {
                continue;
            }
            let Ok(natal_pls) = sample_bodies_with_sidereal(
                ch.jd_ut,
                &monitor_bodies,
                ch.sidereal_ayanamsa,
                ch.sidereal_config.as_ref(),
            ) else {
                continue;
            };

            let scan_start = (check_jd - 120.0).max(ch.jd_ut + 90.0);
            let scan_end = (check_jd + horizon).min(DE441_SEARCH_MAX_JD);
            if scan_end <= scan_start {
                continue;
            }

            for mon in LIFECYCLE_MONITORS.iter().filter(|m| m.monitor_in_alerts) {
                let Some(np) = natal_pls.iter().find(|p| p.ipl == mon.body_id) else {
                    continue;
                };
                let natal_lon = normalize_deg(np.lon);
                let q = CelestialPatternQuery {
                    label: Some(format!("{} • {}", mon.title_label, c.title)),
                    clauses: vec![AspectClauseSpec::fixed(
                        mon.body_id,
                        natal_lon,
                        format!("Natal {} ({natal_lon:.2}°)", np.name),
                        Some(mon.body_id),
                        mon.angle_deg,
                        mon.orb_deg,
                    )],
                    jd_start: Some(scan_start),
                    jd_end: Some(scan_end),
                    scan_direction: PatternScanDirection::Forward,
                    max_results: 4,
                    sidereal_ayanamsa: ch.sidereal_ayanamsa,
                    sidereal_config: ch.sidereal_config.clone(),
                    preset_kb_slug: Some(mon.kb_slug.to_string()),
                    ..Default::default()
                };

                if let Ok(res) = find_celestial_patterns(&q) {
                    for w in res.matches {
                        // Skip windows already concluded or starting beyond horizon
                        if w.end_jd < check_jd || w.start_jd > check_jd + horizon {
                            continue;
                        }
                        let first_exact_after = w
                            .exact_passes
                            .iter()
                            .find(|p| p.jd_ut >= check_jd)
                            .map(|p| p.jd_ut)
                            .or_else(|| w.exact_passes.first().map(|p| p.jd_ut));
                        let stage = classify_alert_stage(
                            check_jd,
                            w.start_jd,
                            first_exact_after,
                            w.peak_jd,
                        );
                        let days_until_start = w.start_jd - check_jd;
                        let days_until_peak = (first_exact_after.unwrap_or(w.peak_jd)) - check_jd;
                        let kb_path = mon.kb_slug.strip_prefix("kb://").unwrap_or(mon.kb_slug);
                        let deep_link = format!(
                            "parabola://v1/knowledge/{}?caseId={}&jd={:.5}",
                            kb_path, c.id, w.peak_jd
                        );
                        let stage_headline = match stage {
                            "about_to_begin" if days_until_start > 0.0 => format!(
                                "{} for {} is about to begin (enters {:.1}° orb in {:.0} days)",
                                mon.title_label, c.title, mon.orb_deg, days_until_start
                            ),
                            "about_to_begin" => format!(
                                "{} for {} has entered {:.1}° approaching orb ({:.0} days to first exact)",
                                mon.title_label,
                                c.title,
                                mon.orb_deg,
                                days_until_peak.max(0.0)
                            ),
                            "exact_imminent" => format!(
                                "{} for {} hits exact pass in {:.0} days ({})",
                                mon.title_label,
                                c.title,
                                days_until_peak.max(0.0),
                                w.peak_date_utc
                            ),
                            _ => format!(
                                "{} for {} is currently active through {}",
                                mon.title_label, c.title, w.end_date_utc
                            ),
                        };
                        let kb_note = knowledge_link_for_slug(mon.kb_slug)
                            .map(|k| format!("Guide: {} ({})", k.title, k.slug))
                            .unwrap_or_default();

                        alerts.push(PatternAlertNotification {
                            id: format!(
                                "alert_{}_{}_{}",
                                c.id,
                                mon.source_kind,
                                (w.peak_jd * 100.0).round() as i64
                            ),
                            source_kind: mon.source_kind.to_string(),
                            stage: stage.to_string(),
                            title: format!("{} • {}", mon.title_label, c.title),
                            body: format!(
                                "{stage_headline} — {} {kb_note}",
                                crate::notifications::lifecycle_working_line(mon.kb_slug)
                            ),
                            case_id: Some(c.id.clone()),
                            case_title: Some(c.title.clone()),
                            chart_id: Some(ch.id.clone()),
                            window_start_jd: w.start_jd,
                            peak_jd: w.peak_jd,
                            window_end_jd: w.end_jd,
                            window_start_utc: w.start_date_utc,
                            peak_date_utc: w.peak_date_utc,
                            window_end_utc: w.end_date_utc,
                            days_until_start,
                            days_until_peak,
                            moon_phase_label: w.moon_phase_label,
                            moon_phase_symbol: w.moon_phase_symbol,
                            exact_passes: w.exact_passes,
                            knowledge_links: w.knowledge_links,
                            deep_link_uri: deep_link,
                            query: q.clone(),
                            args: BTreeMap::new(),
                        });
                    }
                }
            }
        }
    }

    // Custom saved pattern watch rules
    let watches = list_pattern_watches_in_dir(cases_root);
    let mut custom_watches_scanned = 0usize;
    for watch in watches {
        if !watch.enabled {
            continue;
        }
        if let Some(cid) = case_id {
            if watch.case_id.as_deref() != Some(cid) {
                continue;
            }
        }
        custom_watches_scanned += 1;
        let w_horizon = watch.lookahead_days.max(horizon).clamp(7.0, 3650.0);
        let mut q = watch.query.clone();
        q.jd_start = Some(check_jd - 2.0);
        q.jd_end = Some((check_jd + w_horizon).min(DE441_SEARCH_MAX_JD));
        q.scan_direction = PatternScanDirection::Forward;
        q.max_results = q.max_results.clamp(1, 8);

        if let Ok(res) = find_celestial_patterns(&q) {
            for w in res.matches {
                if w.end_jd < check_jd || w.start_jd > check_jd + w_horizon {
                    continue;
                }
                let stage = classify_alert_stage(
                    check_jd,
                    w.start_jd,
                    w.exact_passes.first().map(|p| p.jd_ut),
                    w.peak_jd,
                );
                let mut links = w.knowledge_links.clone();
                for s in &watch.knowledge_slugs {
                    if let Some(kl) = knowledge_link_for_slug(s) {
                        if !links.iter().any(|x| x.slug == kl.slug) {
                            links.insert(0, kl);
                        }
                    }
                }
                let deep_link = links
                    .first()
                    .map(|l| l.deep_link_uri.clone())
                    .unwrap_or_else(|| {
                        "parabola://v1/knowledge/cycles/pattern-resonance".to_string()
                    });

                let args = [
                    ("title", watch.title.clone()),
                    ("start", w.start_date_utc.clone()),
                    ("end", w.end_date_utc.clone()),
                    ("peak", w.peak_date_utc.clone()),
                    ("symbol", w.moon_phase_symbol.clone()),
                    ("phase", w.moon_phase_index.to_string()),
                ]
                .into_iter()
                .map(|(k, v)| (k.to_string(), v))
                .collect();
                alerts.push(PatternAlertNotification {
                    id: format!(
                        "watch_alert_{}_{}",
                        watch.id,
                        (w.peak_jd * 100.0).round() as i64
                    ),
                    source_kind: "custom_watch".to_string(),
                    stage: stage.to_string(),
                    title: format!("Pattern Watch: {}", watch.title),
                    body: format!(
                        "{} window {} – {} (peak {}, {} {})",
                        watch.title,
                        w.start_date_utc,
                        w.end_date_utc,
                        w.peak_date_utc,
                        w.moon_phase_symbol,
                        w.moon_phase_label
                    ),
                    case_id: watch.case_id.clone(),
                    case_title: None,
                    chart_id: watch.chart_id.clone(),
                    window_start_jd: w.start_jd,
                    peak_jd: w.peak_jd,
                    window_end_jd: w.end_jd,
                    window_start_utc: w.start_date_utc,
                    peak_date_utc: w.peak_date_utc,
                    window_end_utc: w.end_date_utc,
                    days_until_start: w.start_jd - check_jd,
                    days_until_peak: w.peak_jd - check_jd,
                    moon_phase_label: w.moon_phase_label,
                    moon_phase_symbol: w.moon_phase_symbol,
                    exact_passes: w.exact_passes,
                    knowledge_links: links,
                    deep_link_uri: deep_link,
                    query: q.clone(),
                    args,
                });
            }
        }
    }

    alerts.sort_by(|a, b| {
        a.days_until_start
            .partial_cmp(&b.days_until_start)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| {
                a.days_until_peak
                    .partial_cmp(&b.days_until_peak)
                    .unwrap_or(std::cmp::Ordering::Equal)
            })
    });

    Ok(PatternAlertsEvaluation {
        checked_at_jd: check_jd,
        checked_at_utc: format_deep_time_jd(check_jd).display_utc,
        lookahead_days: horizon,
        cases_scanned,
        custom_watches_scanned,
        alerts,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn find_celestial_patterns_scans_full_30390_year_de441_and_locates_great_conjunction() {
        // Great Conjunction 2020-12-21 18:20 UTC ~ JD 2459205.264
        let anchor_2020 = gregorian_year_to_jd(2020, 12, 1) + 20.76;
        let q = CelestialPatternQuery {
            label: Some("All-Time Great Conjunctions".to_string()),
            clauses: vec![AspectClauseSpec::sky(
                SE_JUPITER as i32,
                SE_SATURN as i32,
                0.0,
                1.5,
            )],
            jd_start: None, // full DE441: -13,199 BCE .. +17,191 CE
            jd_end: None,
            scan_direction: PatternScanDirection::NearestTo {
                anchor_jd: anchor_2020,
            },
            max_results: 24,
            ..Default::default()
        };

        let res = find_celestial_patterns(&q).expect("Full DE441 pattern search should succeed");
        assert!(res.full_de441_all_time);
        assert!(res.total_matches >= 10);
        let closest = res
            .matches
            .iter()
            .min_by(|a, b| {
                (a.peak_jd - anchor_2020)
                    .abs()
                    .partial_cmp(&(b.peak_jd - anchor_2020).abs())
                    .unwrap()
            })
            .expect("2020 Great Conjunction found");
        assert!(
            (closest.peak_jd - anchor_2020).abs() < 1.0,
            "Expected 2020-12-21 Great Conjunction near {anchor_2020}, got {} ({})",
            closest.peak_jd,
            closest.peak_date_utc
        );
        assert!(closest.peak_max_orb_deg < 0.2);

        // Also test deep-time Outer Triple Conjunction (Uranus ☌ Neptune ☌ Pluto) over full DE441
        let triple_q = CelestialPatternQuery {
            clauses: vec![
                AspectClauseSpec::sky(SE_URANUS as i32, SE_NEPTUNE as i32, 0.0, 10.0),
                AspectClauseSpec::sky(SE_NEPTUNE as i32, SE_PLUTO as i32, 0.0, 10.0),
            ],
            jd_start: None,
            jd_end: None,
            scan_direction: PatternScanDirection::Forward,
            max_results: 16,
            ..Default::default()
        };
        let triple = find_celestial_patterns(&triple_q).expect("Full DE441 triple search");
        assert!(triple.full_de441_all_time);
        assert!(
            !triple.matches.is_empty(),
            "Expected outer triple conjunctions in DE441"
        );
        assert!(
            triple.matches.iter().any(|m| m.peak_year < 0),
            "Expected BCE matches when scanning from 13,199 BCE forward"
        );
    }

    #[test]
    fn separate_by_moon_phase_splits_multi_month_window_cleanly_across_octants() {
        // Saturn-Pluto conjunction peak Jan 12, 2020: spans several weeks with 3 deg orb
        let q = CelestialPatternQuery {
            clauses: vec![AspectClauseSpec::sky(
                SE_SATURN as i32,
                SE_PLUTO as i32,
                0.0,
                3.0,
            )],
            separate_by_moon_phase: true,
            jd_start: Some(gregorian_year_to_jd(2019, 11, 1)),
            jd_end: Some(gregorian_year_to_jd(2020, 4, 1)),
            scan_direction: PatternScanDirection::Forward,
            max_results: 32,
            ..Default::default()
        };

        let res = find_celestial_patterns(&q).expect("Moon-phase split search");
        assert!(
            res.matches.len() >= 8,
            "Expected multi-week conjunction to split across multiple lunar octants, got {}",
            res.matches.len()
        );
        assert_eq!(res.moon_phase_groups.len(), 8);
        let nonzero_groups = res
            .moon_phase_groups
            .iter()
            .filter(|g| g.match_count > 0)
            .count();
        assert!(
            nonzero_groups >= 6,
            "Expected distinct lunar phases populated"
        );
        for grp in &res.moon_phase_groups {
            for m in &grp.matches {
                assert_eq!(m.moon_phase, grp.phase);
                assert!(
                    m.knowledge_links
                        .iter()
                        .any(|k| k.slug.starts_with("kb://lunations/"))
                );
            }
        }
    }

    #[test]
    fn extract_chart_pattern_rediscovers_source_epoch_and_historical_twins() {
        // Exact moment of 2020-12-21 Great Conjunction
        let jd_2020 = gregorian_year_to_jd(2020, 12, 21) + 18.0 / 24.0;
        let extracted = extract_chart_pattern(jd_2020, "mundane_sky", 2, 2.5, false, None, None)
            .expect("extract_chart_pattern");
        assert!(!extracted.clauses.is_empty());

        let mut search_q = extracted;
        search_q.jd_start = Some(gregorian_year_to_jd(1900, 1, 1));
        search_q.jd_end = Some(gregorian_year_to_jd(2100, 1, 1));
        search_q.scan_direction = PatternScanDirection::NearestTo { anchor_jd: jd_2020 };
        search_q.max_results = 16;

        let hits = find_celestial_patterns(&search_q).expect("Search extracted pattern");
        assert!(
            hits.matches
                .iter()
                .any(|m| (m.peak_jd - jd_2020).abs() <= 5.0),
            "Extracted pattern must rediscover source epoch"
        );
    }

    #[test]
    fn saturn_return_about_to_begin_push_alert_and_custom_watch_in_isolated_vault() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_pattern_alert_test_{}",
            std::process::id()
        ));
        let cases_root = tmp.join("cases");
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&cases_root).unwrap();

        // Build a synthetic natal Case in isolated dir manually (avoiding global env mutation)
        let jd_birth = gregorian_year_to_jd(1997, 7, 15);
        let sat = sample_bodies_with_sidereal(jd_birth, &[SE_SATURN as i32], None, None).unwrap();
        let natal_sat = normalize_deg(sat[0].lon);
        let probe_q = CelestialPatternQuery {
            clauses: vec![AspectClauseSpec::fixed(
                SE_SATURN as i32,
                natal_sat,
                "Natal Saturn",
                Some(SE_SATURN as i32),
                0.0,
                5.0,
            )],
            jd_start: Some(jd_birth + 25.0 * 365.24),
            jd_end: Some(jd_birth + 32.0 * 365.24),
            scan_direction: PatternScanDirection::Forward,
            max_results: 4,
            ..Default::default()
        };
        let probe_res = find_celestial_patterns(&probe_q).unwrap();
        let ret = probe_res
            .matches
            .first()
            .expect("First Saturn Return must exist");
        let simulated_now = ret.start_jd - 25.0; // 25 days before entering 5° orb!

        let case_dir = cases_root.join("Saturn Return Subject");
        let charts_dir = case_dir.join("charts");
        fs::create_dir_all(&charts_dir).unwrap();
        fs::write(
            case_dir.join("case.toml"),
            "id = \"Saturn Return Subject\"\ntitle = \"Saturn Return Subject\"\ncategory = \"person\"\nsummary = \"\"\ntags = []\nprimary_chart_id = \"natal\"\ncreated_utc = \"2026-01-01T00:00:00Z\"\nupdated_utc = \"2026-01-01T00:00:00Z\"\n",
        ).unwrap();
        let chart_rec = crate::cases::CaseChartRecord {
            zodiac_mode: None,
            id: "natal".to_string(),
            label: "Natal Chart".to_string(),
            role: "natal".to_string(),
            pronouns: None,
            date_precision: "exact_date".to_string(),
            year: 1997,
            month: Some(7),
            day: Some(15),
            date_display: "1997-07-15 00:00 UTC".to_string(),
            time_type: "EXACT".to_string(),
            time_str: Some("00:00".to_string()),
            location_known: false,
            location_name: None,
            timezone: None,
            lat: None,
            lon: None,
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            jd_ut: jd_birth,
            jd_min: jd_birth,
            jd_max: jd_birth,
            has_houses: false,
            created_utc: "2026-01-01T00:00:00Z".to_string(),
            legacy_source: None,
            sidereal_config: None,
            reproducibility_fingerprint: None,
            source_format: None,
            derived_from_chart_id: None,
            rodden_rating: None,
            subject_designation: "personal".to_string(),
            alerts_opt_in: None,
            contact_info: None,
            calculation_profile_id: None,
            received_settings: None,
            settings_source_label: None,
            prefer_user_defaults: false,
            varga_division: None,
            varga_conventions: None,
            is_encrypted: false,
            is_locked: false,
            photo: None,
            numerology: None,
            linked_from_case_id: None,
            linked_from_case_title: None,
        };
        fs::write(
            charts_dir.join("natal.toml"),
            toml::to_string_pretty(&chart_rec).unwrap(),
        )
        .unwrap();

        // Also save a custom PatternWatchRule for Full Moon watch
        let custom_watch = PatternWatchRule {
            id: "full_moon_watch".to_string(),
            title: "Next Full Moon".to_string(),
            enabled: true,
            case_id: None,
            chart_id: None,
            lookahead_days: 45.0,
            query: CelestialPatternQuery {
                clauses: vec![AspectClauseSpec::sky(
                    SE_MOON as i32,
                    SE_SUN as i32,
                    180.0,
                    2.0,
                )],
                ..Default::default()
            },
            knowledge_slugs: vec!["kb://lunations/full-moon".to_string()],
            created_utc: "2026-01-01T00:00:00Z".to_string(),
        };
        let saved = save_pattern_watch_in_dir(&cases_root, custom_watch).unwrap();
        assert_eq!(saved.len(), 1);

        let eval =
            evaluate_pattern_alerts_in_dir(&cases_root, 180.0, None, true, Some(simulated_now))
                .expect("Alert evaluation succeeds");

        let sat_alert = eval
            .alerts
            .iter()
            .find(|a| a.source_kind == "saturn_return")
            .expect("Expected Saturn Return alert");
        assert_eq!(sat_alert.stage, "about_to_begin");
        assert!((sat_alert.days_until_start - 25.0).abs() < 0.1);
        assert!(
            sat_alert
                .knowledge_links
                .iter()
                .any(|k| k.slug == "kb://transits/saturn-return")
        );
        assert!(
            sat_alert
                .deep_link_uri
                .starts_with("parabola://v1/knowledge/transits/saturn-return")
        );
        assert!(
            eval.alerts.iter().any(|a| a.source_kind == "custom_watch"),
            "Expected custom watch alert"
        );

        let after_del = delete_pattern_watch_in_dir(&cases_root, "full_moon_watch").unwrap();
        assert!(after_del.is_empty());

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn camel_and_snake_case_wire_roundtrip() {
        let query = CelestialPatternQuery {
            clauses: vec![
                AspectClauseSpec::sky(SE_SATURN as i32, SE_PLUTO as i32, 0.0, 3.0),
                AspectClauseSpec::fixed(
                    SE_SATURN as i32,
                    123.45,
                    "Natal Saturn",
                    Some(SE_SATURN as i32),
                    0.0,
                    5.0,
                ),
            ],
            scan_direction: PatternScanDirection::NearestTo {
                anchor_jd: 2459205.5,
            },
            ..Default::default()
        };

        let wire = serde_json::to_string(&query).unwrap();
        assert!(
            wire.contains("\"bodyB\":9"),
            "expected camelCase bodyB in {wire}"
        );
        assert!(
            wire.contains("\"lonDeg\":123.45"),
            "expected camelCase lonDeg in {wire}"
        );
        assert!(
            wire.contains("\"natalBodyId\":6"),
            "expected camelCase natalBodyId in {wire}"
        );
        assert!(
            wire.contains("\"anchorJd\":2459205.5"),
            "expected camelCase anchorJd in {wire}"
        );

        let from_camel: CelestialPatternQuery = serde_json::from_str(&wire).unwrap();
        assert_eq!(from_camel, query);

        let snake_wire = r#"{
            "clauses": [
                {"bodyA": 6, "target": {"kind": "skyBody", "body_b": 9}, "angleDeg": 0.0},
                {"bodyA": 6, "target": {"kind": "fixedLongitude", "lon_deg": 123.45, "label": "Natal Saturn", "natal_body_id": 6}, "angleDeg": 0.0, "orbDeg": 5.0}
            ],
            "scanDirection": {"kind": "nearestTo", "anchor_jd": 2459205.5}
        }"#;
        let from_snake: CelestialPatternQuery = serde_json::from_str(snake_wire).unwrap();
        assert_eq!(from_snake, query);

        // Antiscia channel test: Sun at 0° Ari (equinox ~2451624.0) antiscion = 180° Lib
        let mut ant_clause = AspectClauseSpec::fixed(0, 0.0, "0 Ari", Some(0), 0.0, 2.0);
        ant_clause.channel = AspectChannel::Antiscia;
        let (err, _, _, _) =
            eval_clause_raw(2451624.3, &ant_clause, EvalCoordMode::Tropical).unwrap();
        // At ~2451624.3 Sun is ~180° from 0° Ari antiscion (180° Lib) -> err near 180°; test contra-antiscion at 0° Ari = 0° err!
        assert!(err > 170.0);
        ant_clause.channel = AspectChannel::ContraAntiscia;
        let (err_ca, _, _, _) =
            eval_clause_raw(2451624.3, &ant_clause, EvalCoordMode::Tropical).unwrap();
        assert!(
            err_ca < 2.0,
            "Contra-antiscion at 0 Ari near Vernal Equinox should hit <2°, got {err_ca}"
        );
    }
}
