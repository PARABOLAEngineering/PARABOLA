//! Exact Vedic Dasha engine (Vimshottari 120-year & Yogini 36-year) and Rashi Square chart utilities.
//!
//! All calculations strictly anchor on **sidereal ecliptic longitudes** (`SE_SIDM_LAHIRI` fallback
//! when invoked without an explicit sidereal configuration) and partition unclipped Mahadasha /
//! sub-period spans via exact rational numerators so birth-balance sub-periods match lazy expansion.

use std::os::raw::c_char;

use chrono::{Duration as ChronoDuration, NaiveDate};
use laminar_one::bindings::{
    SE_GREG_CAL, SE_MOON, SE_SIDM_LAHIRI, SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH, swe_calc_ut,
    swe_get_ayanamsa_ex_ut, swe_houses_ex2, swe_revjul,
};
use laminar_one::sidereal::{
    Ayanamsha as SiderealAyanamsha, JulianDate, PreparedSiderealTransform, ScopedSweStateGuard,
    SiderealConfig, SphericalPosition, calculate_planets_sidereal,
};
use serde::{Deserialize, Serialize};

use crate::analysis::FullChartAnalysis;

pub const DAYS_TROPICAL_YEAR: f64 = 365.242199;
pub const DAYS_JULIAN_YEAR: f64 = 365.25;
pub const DAYS_SIDEREAL_YEAR: f64 = 365.256363;
pub const DAYS_SAVANA_YEAR: f64 = 360.0;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DashaSystem {
    Vimshottari,
    Yogini,
    Ashtottari,
    DwisaptatiSama,
    ShattrimshatSama,
}

impl DashaSystem {
    pub fn parse_loose(raw: &str) -> Result<Self, String> {
        match raw.trim().to_ascii_lowercase().replace(['-', ' '], "_").as_str() {
            "" | "vimshottari" | "vimsottari" => Ok(Self::Vimshottari),
            "yogini" => Ok(Self::Yogini),
            "ashtottari" | "ashtothari" => Ok(Self::Ashtottari),
            "dwisaptati" | "dwisaptati_sama" | "dvisaptati" => Ok(Self::DwisaptatiSama),
            "shattrimshat" | "shattrimshat_sama" | "shat_trimshat" => Ok(Self::ShattrimshatSama),
            other => Err(format!(
                "Unsupported dasha system '{other}'. Expected vimshottari, yogini, ashtottari, dwisaptati_sama, or shattrimshat_sama."
            )),
        }
    }

    pub fn id(self) -> &'static str {
        match self {
            Self::Vimshottari => "vimshottari",
            Self::Yogini => "yogini",
            Self::Ashtottari => "ashtottari",
            Self::DwisaptatiSama => "dwisaptati_sama",
            Self::ShattrimshatSama => "shattrimshat_sama",
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Vimshottari => "Vimshottari (120 yr)",
            Self::Yogini => "Yogini (36 yr)",
            Self::Ashtottari => "Ashtottari (108 yr)",
            Self::DwisaptatiSama => "Dwisaptati Sama (72 yr)",
            Self::ShattrimshatSama => "Shattrimshat Sama (36 yr)",
        }
    }

    pub fn cycle_total_years(self) -> u32 {
        match self {
            Self::Vimshottari => 120,
            Self::Yogini => 36,
            Self::Ashtottari => 108,
            Self::DwisaptatiSama => 72,
            Self::ShattrimshatSama => 36,
        }
    }

    pub fn lord_count(self) -> usize {
        match self {
            Self::Vimshottari => 9,
            _ => 8,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DashaYearBasis {
    #[serde(rename = "tropical_365_2422")]
    Tropical3652422,
    #[serde(rename = "julian_365_25")]
    Julian36525,
    #[serde(rename = "sidereal_365_2564")]
    Sidereal3652564,
    #[serde(rename = "savana_360")]
    Savana360,
}

impl DashaYearBasis {
    pub fn parse_loose(raw: &str) -> Result<Self, String> {
        match raw.trim().to_ascii_lowercase().replace(['-', '.'], "_").as_str() {
            "" | "tropical_365_2422" | "tropical" | "solar" | "365_2422" | "gregorian" => {
                Ok(Self::Tropical3652422)
            }
            "julian_365_25" | "julian" | "365_25" => Ok(Self::Julian36525),
            "sidereal_365_2564" | "sidereal" | "365_2564" => Ok(Self::Sidereal3652564),
            "savana_360" | "savana" | "360" | "lunar_360" => Ok(Self::Savana360),
            other => Err(format!(
                "Unsupported dasha year basis '{other}'. Expected tropical_365_2422, julian_365_25, sidereal_365_2564, or savana_360."
            )),
        }
    }

    pub fn id(self) -> &'static str {
        match self {
            Self::Tropical3652422 => "tropical_365_2422",
            Self::Julian36525 => "julian_365_25",
            Self::Sidereal3652564 => "sidereal_365_2564",
            Self::Savana360 => "savana_360",
        }
    }

    pub fn days_per_year(self) -> f64 {
        match self {
            Self::Tropical3652422 => DAYS_TROPICAL_YEAR,
            Self::Julian36525 => DAYS_JULIAN_YEAR,
            Self::Sidereal3652564 => DAYS_SIDEREAL_YEAR,
            Self::Savana360 => DAYS_SAVANA_YEAR,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DashaSeed {
    Moon,
    Lagna,
}

impl DashaSeed {
    pub fn parse_loose(raw: &str) -> Result<Self, String> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "" | "moon" | "chandra" | "janma" => Ok(Self::Moon),
            "lagna" | "asc" | "ascendant" => Ok(Self::Lagna),
            other => Err(format!(
                "Unsupported dasha seed '{other}'. Expected 'moon' or 'lagna'."
            )),
        }
    }

    pub fn id(self) -> &'static str {
        match self {
            Self::Moon => "moon",
            Self::Lagna => "lagna",
        }
    }
}

struct DashaLordMeta {
    lord: &'static str,
    sanskrit: &'static str,
    glyph: &'static str,
    yogini: Option<&'static str>,
    years: u8,
}

const VIMSHOTTARI_TABLE: [DashaLordMeta; 9] = [
    DashaLordMeta { lord: "Ketu", sanskrit: "Ketu", glyph: "☋", yogini: None, years: 7 },
    DashaLordMeta { lord: "Venus", sanskrit: "Shukra", glyph: "♀", yogini: None, years: 20 },
    DashaLordMeta { lord: "Sun", sanskrit: "Surya", glyph: "☉", yogini: None, years: 6 },
    DashaLordMeta { lord: "Moon", sanskrit: "Chandra", glyph: "☽", yogini: None, years: 10 },
    DashaLordMeta { lord: "Mars", sanskrit: "Mangala", glyph: "♂", yogini: None, years: 7 },
    DashaLordMeta { lord: "Rahu", sanskrit: "Rahu", glyph: "☊", yogini: None, years: 18 },
    DashaLordMeta { lord: "Jupiter", sanskrit: "Guru", glyph: "♃", yogini: None, years: 16 },
    DashaLordMeta { lord: "Saturn", sanskrit: "Shani", glyph: "♄", yogini: None, years: 19 },
    DashaLordMeta { lord: "Mercury", sanskrit: "Budha", glyph: "☿", yogini: None, years: 17 },
];

const YOGINI_TABLE: [DashaLordMeta; 8] = [
    DashaLordMeta { lord: "Moon", sanskrit: "Chandra", glyph: "☽", yogini: Some("Mangala"), years: 1 },
    DashaLordMeta { lord: "Sun", sanskrit: "Surya", glyph: "☉", yogini: Some("Pingala"), years: 2 },
    DashaLordMeta { lord: "Jupiter", sanskrit: "Guru", glyph: "♃", yogini: Some("Dhanya"), years: 3 },
    DashaLordMeta { lord: "Mars", sanskrit: "Mangala", glyph: "♂", yogini: Some("Bhramari"), years: 4 },
    DashaLordMeta { lord: "Mercury", sanskrit: "Budha", glyph: "☿", yogini: Some("Bhadrika"), years: 5 },
    DashaLordMeta { lord: "Saturn", sanskrit: "Shani", glyph: "♄", yogini: Some("Ulka"), years: 6 },
    DashaLordMeta { lord: "Venus", sanskrit: "Shukra", glyph: "♀", yogini: Some("Siddha"), years: 7 },
    DashaLordMeta { lord: "Rahu", sanskrit: "Rahu", glyph: "☊", yogini: Some("Sankata"), years: 8 },
];

const ASHTOTTARI_TABLE: [DashaLordMeta; 8] = [
    DashaLordMeta { lord: "Sun", sanskrit: "Surya", glyph: "☉", yogini: None, years: 6 },
    DashaLordMeta { lord: "Moon", sanskrit: "Chandra", glyph: "☽", yogini: None, years: 15 },
    DashaLordMeta { lord: "Mars", sanskrit: "Mangala", glyph: "♂", yogini: None, years: 8 },
    DashaLordMeta { lord: "Mercury", sanskrit: "Budha", glyph: "☿", yogini: None, years: 17 },
    DashaLordMeta { lord: "Saturn", sanskrit: "Shani", glyph: "♄", yogini: None, years: 10 },
    DashaLordMeta { lord: "Jupiter", sanskrit: "Guru", glyph: "♃", yogini: None, years: 19 },
    DashaLordMeta { lord: "Rahu", sanskrit: "Rahu", glyph: "☊", yogini: None, years: 12 },
    DashaLordMeta { lord: "Venus", sanskrit: "Shukra", glyph: "♀", yogini: None, years: 21 },
];

const DWISAPTATI_TABLE: [DashaLordMeta; 8] = [
    DashaLordMeta { lord: "Sun", sanskrit: "Surya", glyph: "☉", yogini: None, years: 9 },
    DashaLordMeta { lord: "Moon", sanskrit: "Chandra", glyph: "☽", yogini: None, years: 9 },
    DashaLordMeta { lord: "Mars", sanskrit: "Mangala", glyph: "♂", yogini: None, years: 9 },
    DashaLordMeta { lord: "Mercury", sanskrit: "Budha", glyph: "☿", yogini: None, years: 9 },
    DashaLordMeta { lord: "Jupiter", sanskrit: "Guru", glyph: "♃", yogini: None, years: 9 },
    DashaLordMeta { lord: "Venus", sanskrit: "Shukra", glyph: "♀", yogini: None, years: 9 },
    DashaLordMeta { lord: "Saturn", sanskrit: "Shani", glyph: "♄", yogini: None, years: 9 },
    DashaLordMeta { lord: "Rahu", sanskrit: "Rahu", glyph: "☊", yogini: None, years: 9 },
];

const SHATTRIMSHAT_TABLE: [DashaLordMeta; 8] = [
    DashaLordMeta { lord: "Moon", sanskrit: "Chandra", glyph: "☽", yogini: None, years: 1 },
    DashaLordMeta { lord: "Sun", sanskrit: "Surya", glyph: "☉", yogini: None, years: 2 },
    DashaLordMeta { lord: "Jupiter", sanskrit: "Guru", glyph: "♃", yogini: None, years: 3 },
    DashaLordMeta { lord: "Mars", sanskrit: "Mangala", glyph: "♂", yogini: None, years: 4 },
    DashaLordMeta { lord: "Mercury", sanskrit: "Budha", glyph: "☿", yogini: None, years: 5 },
    DashaLordMeta { lord: "Saturn", sanskrit: "Shani", glyph: "♄", yogini: None, years: 6 },
    DashaLordMeta { lord: "Venus", sanskrit: "Shukra", glyph: "♀", yogini: None, years: 7 },
    DashaLordMeta { lord: "Rahu", sanskrit: "Rahu", glyph: "☊", yogini: None, years: 8 },
];

fn lord_meta(system: DashaSystem, idx: usize) -> &'static DashaLordMeta {
    match system {
        DashaSystem::Vimshottari => &VIMSHOTTARI_TABLE[idx % 9],
        DashaSystem::Yogini => &YOGINI_TABLE[idx % 8],
        DashaSystem::Ashtottari => &ASHTOTTARI_TABLE[idx % 8],
        DashaSystem::DwisaptatiSama => &DWISAPTATI_TABLE[idx % 8],
        DashaSystem::ShattrimshatSama => &SHATTRIMSHAT_TABLE[idx % 8],
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DashaPeriod {
    pub level: u8,
    pub system: String,
    pub lord: String,
    pub lord_sanskrit: String,
    pub lord_glyph: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub yogini_name: Option<String>,
    pub path: String,
    pub lord_index: u8,
    pub start_jd: f64,
    pub unclipped_start_jd: f64,
    pub end_jd: f64,
    pub start_utc: String,
    pub end_utc: String,
    pub duration_days: f64,
    pub duration_years: f64,
    pub is_birth_balance: bool,
    pub is_active: bool,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub subperiods: Vec<DashaPeriod>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DashaShiftNotice {
    pub level: u8,
    pub level_label: String,
    pub lord: String,
    pub path: String,
    pub start_jd: f64,
    pub start_utc: String,
    pub days_until: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ActiveDashaStack {
    pub reference_jd_ut: f64,
    pub reference_utc: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub mahadasha: Option<DashaPeriod>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub antardasha: Option<DashaPeriod>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pratyantardasha: Option<DashaPeriod>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sookshmadasha: Option<DashaPeriod>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pranadasha: Option<DashaPeriod>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub next_antardasha_shift: Option<DashaShiftNotice>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub next_pratyantardasha_shift: Option<DashaShiftNotice>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub next_sookshmadasha_shift: Option<DashaShiftNotice>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub next_pranadasha_shift: Option<DashaShiftNotice>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub next_mahadasha_shift: Option<DashaShiftNotice>,
    pub summary_line: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DashaTimelineResult {
    pub system: String,
    pub system_label: String,
    pub year_basis: String,
    pub days_per_year: f64,
    pub seed: String,
    pub ayanamsa_id: i32,
    pub ayanamsa_name: String,
    pub ayanamsa_deg: f64,
    pub is_fallback_lahiri: bool,
    pub birth_jd_ut: f64,
    pub birth_utc: String,
    pub reference_jd_ut: f64,
    pub reference_utc: String,
    pub seed_sidereal_lon: f64,
    pub nakshatra_index: u8,
    pub nakshatra_name: String,
    pub nakshatra_pada: u8,
    pub nakshatra_lord: String,
    pub nakshatra_elapsed_deg: f64,
    pub nakshatra_elapsed_pct: f64,
    pub birth_balance_years: f64,
    pub birth_balance_days: f64,
    pub birth_balance_display: String,
    pub active: ActiveDashaStack,
    pub mahadashas: Vec<DashaPeriod>,
}

// ---------------------------------------------------------------------------
// Kalachakra Dasha (BPHS 46.72-115 — Savya I/II & Apasavya I/II)
// ---------------------------------------------------------------------------

pub const KALACHAKRA_SIGN_YEARS: [u8; 12] = [7, 16, 9, 21, 5, 9, 16, 7, 10, 4, 4, 10];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum KalachakraBalanceMode {
    #[default]
    BphsParamayusElapsed,
    FirstSignOnlyProrated,
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KalachakraConfig {
    #[serde(default)]
    pub balance_mode: KalachakraBalanceMode,
    #[serde(default)]
    pub year_basis: Option<DashaYearBasis>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KalachakraPeriod {
    pub sign: usize,
    pub sign_name: String,
    pub years: u8,
    pub gati_leap: Option<String>,
    pub start_jd: f64,
    pub end_jd: f64,
    pub start_utc: String,
    pub end_utc: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KalachakraResult {
    pub nakshatra_name: String,
    pub pada: u8,
    pub group: String,
    pub paramayus: u16,
    pub deha_sign: String,
    pub jeeva_sign: String,
    pub periods: Vec<KalachakraPeriod>,
}

// 16 rows: [SavyaI P1..P4, SavyaII P1..P4, ApasavyaI P1..P4, ApasavyaII P1..P4]
const KC_SEQUENCES: [[u8; 9]; 16] = [
    [0, 1, 2, 3, 4, 5, 6, 7, 8],     // Savya-I P1 (100y)
    [9, 10, 11, 7, 6, 5, 3, 4, 2],   // Savya-I P2 (85y)
    [1, 0, 11, 10, 9, 8, 0, 1, 2],   // Savya-I P3 (83y)
    [3, 4, 5, 6, 7, 8, 9, 10, 11],   // Savya-I P4 (86y)
    [7, 6, 5, 3, 4, 2, 1, 0, 11],    // Savya-II P1 (100y)
    [10, 9, 8, 0, 1, 2, 3, 4, 5],    // Savya-II P2 (85y)
    [6, 7, 8, 9, 10, 11, 7, 6, 5],   // Savya-II P3 (83y)
    [3, 4, 2, 1, 0, 11, 10, 9, 8],   // Savya-II P4 (86y)
    [8, 9, 10, 11, 0, 1, 2, 4, 3],   // Apasavya-I P1 (86y)
    [5, 6, 7, 11, 10, 9, 8, 7, 6],   // Apasavya-I P2 (83y)
    [5, 4, 3, 2, 1, 0, 8, 9, 10],    // Apasavya-I P3 (85y)
    [11, 0, 1, 2, 4, 3, 5, 6, 7],    // Apasavya-I P4 (100y)
    [11, 10, 9, 8, 7, 6, 5, 4, 3],   // Apasavya-II P1 (86y)
    [2, 1, 0, 8, 9, 10, 11, 0, 1],   // Apasavya-II P2 (83y)
    [2, 4, 3, 5, 6, 7, 11, 10, 9],   // Apasavya-II P3 (85y)
    [8, 7, 6, 5, 4, 3, 2, 1, 0],     // Apasavya-II P4 (100y)
];

const fn kc_nak_group(nak_idx: usize) -> usize {
    match nak_idx % 27 {
        0 | 2 | 6 | 8 | 12 | 14 | 18 | 20 | 24 | 26 => 0, // Savya-I
        1 | 7 | 13 | 19 | 25 => 1,                         // Savya-II
        3 | 5 | 9 | 11 | 15 | 17 | 21 | 23 => 2,           // Apasavya-I
        _ => 3,                                            // Apasavya-II
    }
}

fn kc_gati_tag(prev: Option<usize>, prev_prev: Option<usize>, cur: usize) -> Option<String> {
    let p = prev?;
    if matches!((p, cur), (5, 3) | (4, 2) | (2, 4) | (3, 5)) {
        return Some("Manduki".into());
    }
    if matches!((p, cur), (3, 4) | (4, 3)) && matches!(prev_prev, Some(5 | 2)) {
        return Some("Markati".into());
    }
    if matches!((p, cur), (11, 7) | (8, 0) | (7, 11) | (0, 8)) {
        return Some("Simhavalokana".into());
    }
    None
}

pub fn compute_kalachakra_dasha(
    birth_jd_ut: f64,
    moon_sidereal_lon: f64,
    cfg: &KalachakraConfig,
) -> KalachakraResult {
    let arc = compute_nakshatra_arc(moon_sidereal_lon);
    let grp = kc_nak_group(arc.index);
    let pada_idx = (arc.pada.saturating_sub(1) as usize).min(3);
    let row = grp * 4 + pada_idx;
    let seq = &KC_SEQUENCES[row];
    let paramayus: u16 = seq.iter().map(|&s| KALACHAKRA_SIGN_YEARS[s as usize] as u16).sum();
    let is_apasavya = grp >= 2;
    let (deha_s, jeeva_s) = if is_apasavya {
        (seq[8] as usize, seq[0] as usize)
    } else {
        (seq[0] as usize, seq[8] as usize)
    };
    let dpy = cfg.year_basis.unwrap_or(DashaYearBasis::Tropical3652422).days_per_year();
    let pada_frac_elapsed = ((arc.f_elapsed * 4.0) - pada_idx as f64).clamp(0.0, 1.0);
    let elapsed_days = match cfg.balance_mode {
        KalachakraBalanceMode::BphsParamayusElapsed => (paramayus as f64) * pada_frac_elapsed * dpy,
        KalachakraBalanceMode::FirstSignOnlyProrated => (KALACHAKRA_SIGN_YEARS[seq[0] as usize] as f64) * pada_frac_elapsed * dpy,
    };

    let mut unclipped_start = birth_jd_ut - elapsed_days;
    let mut periods = Vec::with_capacity(9);
    for k in 0..9 {
        let s = seq[k] as usize;
        let yrs = KALACHAKRA_SIGN_YEARS[s];
        let end_jd = unclipped_start + (yrs as f64) * dpy;
        if end_jd > birth_jd_ut + 1e-9 {
            let st = unclipped_start.max(birth_jd_ut);
            let prev = if k > 0 { Some(seq[k - 1] as usize) } else { None };
            let prev_prev = if k > 1 { Some(seq[k - 2] as usize) } else { None };
            periods.push(KalachakraPeriod {
                sign: s,
                sign_name: crate::zodiac::sign_name(s).to_string(),
                years: yrs,
                gati_leap: kc_gati_tag(prev, prev_prev, s),
                start_jd: st,
                end_jd,
                start_utc: jd_to_iso_utc(st),
                end_utc: jd_to_iso_utc(end_jd),
            });
        }
        unclipped_start = end_jd;
    }

    let grp_name = match grp {
        0 => "Savya-I",
        1 => "Savya-II",
        2 => "Apasavya-I",
        _ => "Apasavya-II",
    };

    KalachakraResult {
        nakshatra_name: arc.name,
        pada: arc.pada,
        group: grp_name.into(),
        paramayus,
        deha_sign: crate::zodiac::sign_name(deha_s).to_string(),
        jeeva_sign: crate::zodiac::sign_name(jeeva_s).to_string(),
        periods,
    }
}

/// Lightweight Vimshottari summary automatically embedded in sidereal `FullChartAnalysis`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartDashaSummary {
    pub system: String,
    pub system_label: String,
    pub year_basis: String,
    pub ayanamsa_id: i32,
    pub ayanamsa_name: String,
    pub ayanamsa_deg: f64,
    pub moon_sidereal_lon: f64,
    pub nakshatra_index: u8,
    pub nakshatra_name: String,
    pub nakshatra_pada: u8,
    pub nakshatra_lord: String,
    pub nakshatra_elapsed_pct: f64,
    pub birth_balance_years: f64,
    pub birth_balance_display: String,
    pub active: ActiveDashaStack,
    pub mahadashas: Vec<DashaPeriod>,
}

pub fn current_utc_jd_now() -> f64 {
    crate::ops::utc_now_jd()
}

pub fn jd_to_iso_utc(jd_ut: f64) -> String {
    if !jd_ut.is_finite() {
        return "0000-01-01T00:00:00Z".to_string();
    }
    let mut y: i32 = 2000;
    let mut m: i32 = 1;
    let mut d: i32 = 1;
    let mut h: f64 = 0.0;
    unsafe {
        swe_revjul(jd_ut, SE_GREG_CAL as i32, &mut y, &mut m, &mut d, &mut h);
    }
    let secs_in_day = (h * 3600.0).round() as i64;
    if let Some(base) = NaiveDate::from_ymd_opt(y, m as u32, d as u32)
        && let Some(ndt) = base.and_hms_opt(0, 0, 0)
    {
        let shifted = ndt + ChronoDuration::seconds(secs_in_day);
        return format!("{}Z", shifted.format("%Y-%m-%dT%H:%M:%S"));
    }
    let whole_h = h.floor().clamp(0.0, 23.0) as u32;
    let rem_m = ((h - whole_h as f64) * 60.0).clamp(0.0, 59.999999);
    let whole_m = rem_m.floor() as u32;
    let whole_s = ((rem_m - whole_m as f64) * 60.0).floor().clamp(0.0, 59.0) as u32;
    format!("{y:04}-{m:02}-{d:02}T{whole_h:02}:{whole_m:02}:{whole_s:02}Z")
}

pub fn format_years_ymd(years_exact: f64, days_per_year: f64) -> String {
    let clamped = if years_exact.is_finite() {
        years_exact.max(0.0)
    } else {
        0.0
    };
    let dpy = if days_per_year.is_finite() && days_per_year > 1.0 {
        days_per_year
    } else {
        DAYS_TROPICAL_YEAR
    };
    let mut y = clamped.floor() as i64;
    let months_exact = (clamped - y as f64).max(0.0) * 12.0;
    let mut m = months_exact.floor() as i64;
    let days_per_month = dpy / 12.0;
    let mut d = ((months_exact - m as f64) * days_per_month).round() as i64;
    let month_days_round = days_per_month.round() as i64;
    if d >= month_days_round {
        d -= month_days_round;
        m += 1;
    }
    if m >= 12 {
        m -= 12;
        y += 1;
    }
    format!("{y}y {m}m {d}d")
}

pub fn dasha_level_label(level: u8) -> &'static str {
    match level {
        1 => "Mahadasha",
        2 => "Antardasha",
        3 => "Pratyantardasha",
        4 => "Sookshmadasha",
        5 => "Pranadasha",
        _ => "Period",
    }
}

fn format_period_label(meta: &DashaLordMeta) -> String {
    match meta.yogini {
        Some(y) => format!("{y} ({})", meta.lord),
        None => meta.lord.to_string(),
    }
}

#[allow(clippy::too_many_arguments)]
fn make_dasha_period(
    system: DashaSystem,
    dpy: f64,
    birth_jd_ut: f64,
    ref_jd: f64,
    level: u8,
    max_level: u8,
    lord_index: usize,
    raw_start: f64,
    raw_end: f64,
    is_birth_balance: bool,
    parent_path: &str,
) -> DashaPeriod {
    let meta = lord_meta(system, lord_index);
    let start_jd = if is_birth_balance { birth_jd_ut } else { raw_start };
    let duration_days = (raw_end - start_jd).max(0.0);
    let path_part = format_period_label(meta);
    let path = if parent_path.is_empty() {
        path_part
    } else {
        format!("{parent_path} > {path_part}")
    };
    let subperiods = if level < max_level {
        expand_subperiods_recursive(
            system,
            dpy,
            birth_jd_ut,
            lord_index as u8,
            raw_start,
            raw_end,
            &path,
            level + 1,
            max_level,
            ref_jd,
        )
    } else {
        Vec::new()
    };
    DashaPeriod {
        level,
        system: system.id().to_string(),
        lord: meta.lord.to_string(),
        lord_sanskrit: meta.sanskrit.to_string(),
        lord_glyph: meta.glyph.to_string(),
        yogini_name: meta.yogini.map(str::to_string),
        path,
        lord_index: lord_index as u8,
        start_jd,
        unclipped_start_jd: raw_start,
        end_jd: raw_end,
        start_utc: jd_to_iso_utc(start_jd),
        end_utc: jd_to_iso_utc(raw_end),
        duration_days,
        duration_years: duration_days / dpy,
        is_birth_balance,
        is_active: ref_jd >= start_jd - 1e-9 && ref_jd < raw_end,
        subperiods,
    }
}

const NS_PER_DAY_U128: u128 = 86_400_000_000_000;

/// Partitions `[parent_unclipped_start_jd, parent_end_jd]` into exact `u128`-nanosecond
/// rational intervals so children sum identically to the parent with zero drift across L1..L5.
#[inline]
pub(crate) fn rational_partition_bounds(
    parent_unclipped_start_jd: f64,
    parent_end_jd: f64,
    weights: &[u32],
    total_weight: u32,
) -> Vec<(f64, f64)> {
    let parent_span = (parent_end_jd - parent_unclipped_start_jd).max(0.0);
    let span_ns = ((parent_span * (NS_PER_DAY_U128 as f64)).round() as u128).max(1);
    let tot = (total_weight as u128).max(1);
    let mut out = Vec::with_capacity(weights.len());
    let mut cum_w: u128 = 0;
    let mut prev_jd = parent_unclipped_start_jd;
    for (idx, &w) in weights.iter().enumerate() {
        cum_w += w as u128;
        let next_jd = if idx + 1 == weights.len() {
            parent_end_jd
        } else {
            let ns_off = (span_ns * cum_w) / tot;
            parent_unclipped_start_jd + (ns_off as f64) / (NS_PER_DAY_U128 as f64)
        };
        out.push((prev_jd, next_jd));
        prev_jd = next_jd;
    }
    out
}

fn expand_subperiods_recursive(
    system: DashaSystem,
    days_per_year: f64,
    birth_jd_ut: f64,
    parent_lord_index: u8,
    parent_unclipped_start_jd: f64,
    parent_end_jd: f64,
    parent_path: &str,
    child_level: u8,
    max_level: u8,
    reference_jd_ut: f64,
) -> Vec<DashaPeriod> {
    if child_level > 5 {
        return Vec::new();
    }
    let count = system.lord_count();
    let total_weight = system.cycle_total_years() as u32;
    let parent_span = parent_end_jd - parent_unclipped_start_jd;
    if !parent_span.is_finite() || parent_span <= 0.0 {
        return Vec::new();
    }

    let mut weights = Vec::with_capacity(count);
    let mut child_indices = Vec::with_capacity(count);
    for offset in 0..count {
        let child_idx = ((parent_lord_index as usize) + offset) % count;
        child_indices.push(child_idx);
        weights.push(lord_meta(system, child_idx).years as u32);
    }
    let bounds = rational_partition_bounds(
        parent_unclipped_start_jd,
        parent_end_jd,
        &weights,
        total_weight,
    );

    let mut out = Vec::with_capacity(count);
    for (offset, (raw_start, raw_end)) in bounds.into_iter().enumerate() {
        if raw_end <= birth_jd_ut + 1e-9 {
            continue;
        }
        out.push(make_dasha_period(
            system,
            days_per_year,
            birth_jd_ut,
            reference_jd_ut,
            child_level,
            max_level,
            child_indices[offset],
            raw_start,
            raw_end,
            raw_start < birth_jd_ut - 1e-9,
            parent_path,
        ));
    }

    out
}

pub fn compute_dasha_subperiods(
    system: DashaSystem,
    year_basis: DashaYearBasis,
    birth_jd_ut: f64,
    parent_lord_index: u8,
    parent_unclipped_start_jd: f64,
    parent_end_jd: f64,
    parent_path: &str,
    child_level: u8,
    reference_jd_ut: Option<f64>,
) -> Result<Vec<DashaPeriod>, String> {
    if !birth_jd_ut.is_finite()
        || !parent_unclipped_start_jd.is_finite()
        || !parent_end_jd.is_finite()
    {
        return Err("Julian Dates for subperiod expansion must be finite".to_string());
    }
    if !(2..=5).contains(&child_level) {
        return Err(format!(
            "child_level must be between 2 and 5 (got {child_level})"
        ));
    }
    if parent_end_jd <= parent_unclipped_start_jd {
        return Err("parent_end_jd must be strictly greater than parent_unclipped_start_jd".to_string());
    }
    let ref_jd = reference_jd_ut.unwrap_or_else(current_utc_jd_now);
    let safe_idx = (parent_lord_index as usize % system.lord_count()) as u8;
    Ok(expand_subperiods_recursive(
        system,
        year_basis.days_per_year(),
        birth_jd_ut,
        safe_idx,
        parent_unclipped_start_jd,
        parent_end_jd,
        parent_path,
        child_level,
        child_level,
        ref_jd,
    ))
}

#[derive(Debug, Clone)]
pub(crate) struct NakshatraArc {
    pub index: usize,
    pub name: String,
    pub pada: u8,
    pub lord: String,
    pub deg_in_nakshatra: f64,
    pub f_elapsed: f64,
    pub f_remaining: f64,
}

pub(crate) fn compute_nakshatra_arc(sidereal_lon_deg: f64) -> NakshatraArc {
    let lon_norm = sidereal_lon_deg.rem_euclid(360.0);
    // Exact 27-fold scaling (360° / 27 = 40° / 3): avoids repeating-decimal boundary jitter.
    let scaled = lon_norm * 3.0 / 40.0;
    let index = (scaled.floor() as usize).min(26);
    let f_elapsed = (scaled - index as f64).clamp(0.0, 1.0);
    let f_remaining = (1.0 - f_elapsed).clamp(0.0, 1.0);
    let pada = ((f_elapsed * 4.0).floor() as u8 + 1).clamp(1, 4);
    let lord = VIMSHOTTARI_TABLE[index % 9].lord.to_string();
    let span = 40.0 / 3.0;
    NakshatraArc {
        index,
        name: crate::knowledge_zodiac::NAKSHATRA_METAS[index].name.to_string(),
        pada,
        lord,
        deg_in_nakshatra: f_elapsed * span,
        f_elapsed,
        f_remaining,
    }
}

fn resolve_start_lord_index(system: DashaSystem, nak_index: usize) -> usize {
    match system {
        DashaSystem::Vimshottari => nak_index % 9,
        // BPHS Yogini Dasha: (Nak_1based + 3) mod 8 == (nak_0based + 3) mod 8 in 0-based table.
        DashaSystem::Yogini => (nak_index + 3) % 8,
        DashaSystem::Ashtottari => ashtottari_lord_index_28(nak_index as f64 * (40.0 / 3.0) + 0.1).0,
        DashaSystem::DwisaptatiSama => ((nak_index as isize - 18).rem_euclid(27) % 8) as usize,
        DashaSystem::ShattrimshatSama => ((nak_index as isize - 21).rem_euclid(27) % 8) as usize,
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AshtottariProfile {
    #[default]
    Abhijit28,
    Equal27NoAbhijit,
}

/// Maps sidereal Moon longitude (`0..360°`) to `(lord_idx_0..7, block_f_elapsed, block_f_remaining, in_abhijit)`
/// honoring `AshtottariProfile`.
pub fn ashtottari_lord_index_with_profile(
    sidereal_lon_deg: f64,
    profile: AshtottariProfile,
) -> (usize, f64, f64, bool) {
    let lon = sidereal_lon_deg.rem_euclid(360.0);
    // Blocks measured from Ardra 0° = 66°40' = 200/3°:
    // Weights [4, 3, 4, 3, 3(4 w/ Abhijit), 3, 4, 3] -> SPANS sum to 360° exact.
    let in_abhijit = (276.0 + 40.0 / 60.0 .. 280.0 + 53.0 / 60.0 + 20.0 / 3600.0).contains(&lon);
    let rel = (lon - (200.0 / 3.0)).rem_euclid(360.0);
    const SPANS: [f64; 8] = [
        160.0 / 3.0, 40.0, 160.0 / 3.0, 40.0, 40.0, 40.0, 160.0 / 3.0, 40.0,
    ];
    let mut acc = 0.0;
    for (idx, &sp) in SPANS.iter().enumerate() {
        if rel < acc + sp || idx == 7 {
            let f_el = if idx == 4 && profile == AshtottariProfile::Abhijit28 {
                // Saturn's 4 unequal stars in 28-nakshatra scheme each take an equal 1/4 (2.5y of 10y):
                // P.Ashadha (13°20'), U.Ashadha (10°00'), Abhijit (4°13'20"), Shravana (12°26'40") = 40°
                const SAT_STAR_BOUNDS: [f64; 5] = [
                    0.0,
                    40.0 / 3.0,
                    70.0 / 3.0,
                    248.0 / 9.0,
                    40.0,
                ];
                let u = (rel - acc).clamp(0.0, 40.0);
                let mut k = 3usize;
                for s in 0..4 {
                    if u < SAT_STAR_BOUNDS[s + 1] || s == 3 {
                        k = s;
                        break;
                    }
                }
                let local_frac = ((u - SAT_STAR_BOUNDS[k]) / (SAT_STAR_BOUNDS[k + 1] - SAT_STAR_BOUNDS[k])).clamp(0.0, 1.0);
                ((k as f64 + local_frac) / 4.0).clamp(0.0, 1.0)
            } else {
                ((rel - acc) / sp).clamp(0.0, 1.0)
            };
            return (idx, f_el, (1.0 - f_el).clamp(0.0, 1.0), in_abhijit);
        }
        acc += sp;
    }
    (0, 0.0, 1.0, in_abhijit)
}

/// Maps sidereal Moon longitude (`0..360°`) to `(lord_idx_0..7, block_f_elapsed, block_f_remaining, in_abhijit)` using the default `Abhijit28` scheme.
pub fn ashtottari_lord_index_28(sidereal_lon_deg: f64) -> (usize, f64, f64, bool) {
    ashtottari_lord_index_with_profile(sidereal_lon_deg, AshtottariProfile::Abhijit28)
}

#[allow(clippy::too_many_arguments)]
pub fn compute_dasha_from_sidereal_lon(
    birth_jd_ut: f64,
    seed_sidereal_lon: f64,
    system: DashaSystem,
    year_basis: DashaYearBasis,
    seed: DashaSeed,
    ayanamsa_id: i32,
    ayanamsa_name: &str,
    ayanamsa_deg: f64,
    is_fallback_lahiri: bool,
    max_level: u8,
    span_years: f64,
    reference_jd_ut: Option<f64>,
) -> DashaTimelineResult {
    compute_dasha_from_sidereal_lon_with_ashtottari_profile(
        birth_jd_ut,
        seed_sidereal_lon,
        system,
        year_basis,
        seed,
        ayanamsa_id,
        ayanamsa_name,
        ayanamsa_deg,
        is_fallback_lahiri,
        max_level,
        span_years,
        reference_jd_ut,
        AshtottariProfile::Abhijit28,
    )
}

#[allow(clippy::too_many_arguments)]
pub fn compute_dasha_from_sidereal_lon_with_ashtottari_profile(
    birth_jd_ut: f64,
    seed_sidereal_lon: f64,
    system: DashaSystem,
    year_basis: DashaYearBasis,
    seed: DashaSeed,
    ayanamsa_id: i32,
    ayanamsa_name: &str,
    ayanamsa_deg: f64,
    is_fallback_lahiri: bool,
    max_level: u8,
    span_years: f64,
    reference_jd_ut: Option<f64>,
    ashtottari_profile: AshtottariProfile,
) -> DashaTimelineResult {
    let ref_jd = reference_jd_ut.unwrap_or_else(current_utc_jd_now);
    let eff_max_level = max_level.clamp(1, 5);
    let dpy = year_basis.days_per_year();
    let arc = compute_nakshatra_arc(seed_sidereal_lon);
    let count = system.lord_count();
    let (start_idx, f_elapsed_eff, f_remaining_eff) = if system == DashaSystem::Ashtottari {
        let (li, fe, fr, _) = ashtottari_lord_index_with_profile(seed_sidereal_lon, ashtottari_profile);
        (li, fe, fr)
    } else {
        (resolve_start_lord_index(system, arc.index), arc.f_elapsed, arc.f_remaining)
    };
    let first_meta = lord_meta(system, start_idx);

    let first_total_years = first_meta.years as f64;
    let birth_balance_years = first_total_years * f_remaining_eff;
    let birth_balance_days = birth_balance_years * dpy;
    let first_elapsed_days = first_total_years * f_elapsed_eff * dpy;
    let first_unclipped_start = birth_jd_ut - first_elapsed_days;

    let min_cycle_count = match system {
        DashaSystem::Vimshottari => 9usize, // Always include one full 9-planet Vimshottari cycle
        DashaSystem::Yogini => 4 * 8,       // 4 cycles = 144 years
        _ => 8usize,                        // 1 full cycle of 8 lords
    };
    let target_end_jd = if matches!(system, DashaSystem::Vimshottari) && span_years <= 120.0 + 1e-6 {
        first_unclipped_start + 120.0 * dpy - 1e-6
    } else {
        birth_jd_ut + span_years.clamp(1.0, 300.0) * dpy
    };
    let mut mahadashas = Vec::with_capacity(min_cycle_count);
    let mut cursor_unclipped = first_unclipped_start;
    let mut step = 0usize;

    loop {
        if step >= min_cycle_count && cursor_unclipped >= target_end_jd && cursor_unclipped > ref_jd {
            break;
        }
        if step > 256 {
            break;
        }
        let lord_idx = (start_idx + step) % count;
        let meta = lord_meta(system, lord_idx);
        let raw_start = cursor_unclipped;
        let raw_end = raw_start + (meta.years as f64) * dpy;
        let is_birth_balance = step == 0 && raw_start < birth_jd_ut - 1e-9;
        mahadashas.push(make_dasha_period(
            system,
            dpy,
            birth_jd_ut,
            ref_jd,
            1,
            eff_max_level,
            lord_idx,
            raw_start,
            raw_end,
            is_birth_balance,
            "",
        ));

        cursor_unclipped = raw_end;
        step += 1;
    }

    let active = build_active_stack(system, dpy, birth_jd_ut, ref_jd, &mahadashas);

    DashaTimelineResult {
        system: system.id().to_string(),
        system_label: system.label().to_string(),
        year_basis: year_basis.id().to_string(),
        days_per_year: dpy,
        seed: seed.id().to_string(),
        ayanamsa_id,
        ayanamsa_name: ayanamsa_name.to_string(),
        ayanamsa_deg,
        is_fallback_lahiri,
        birth_jd_ut,
        birth_utc: jd_to_iso_utc(birth_jd_ut),
        reference_jd_ut: ref_jd,
        reference_utc: jd_to_iso_utc(ref_jd),
        seed_sidereal_lon: seed_sidereal_lon.rem_euclid(360.0),
        nakshatra_index: arc.index as u8,
        nakshatra_name: arc.name,
        nakshatra_pada: arc.pada,
        nakshatra_lord: arc.lord,
        nakshatra_elapsed_deg: arc.deg_in_nakshatra,
        nakshatra_elapsed_pct: arc.f_elapsed * 100.0,
        birth_balance_years,
        birth_balance_days,
        birth_balance_display: format_years_ymd(birth_balance_years, dpy),
        active,
        mahadashas,
    }
}

fn active_child_and_shift(
    system: DashaSystem,
    dpy: f64,
    birth_jd_ut: f64,
    ref_jd: f64,
    parent: &DashaPeriod,
    child_level: u8,
    level_label: &str,
    next_parent_shift: Option<&DashaShiftNotice>,
) -> (Option<DashaPeriod>, Option<DashaShiftNotice>) {
    let make_notice = |p: &DashaPeriod| DashaShiftNotice {
        level: child_level,
        level_label: level_label.to_string(),
        lord: format_period_label_from_period(p),
        path: p.path.clone(),
        start_jd: p.start_jd,
        start_utc: p.start_utc.clone(),
        days_until: (p.start_jd - ref_jd).max(0.0),
    };
    let children = if parent.subperiods.is_empty() {
        expand_subperiods_recursive(
            system,
            dpy,
            birth_jd_ut,
            parent.lord_index,
            parent.unclipped_start_jd,
            parent.end_jd,
            &parent.path,
            child_level,
            child_level,
            ref_jd,
        )
    } else {
        parent.subperiods.clone()
    };
    let Some(idx) = children
        .iter()
        .position(|c| ref_jd >= c.start_jd - 1e-9 && ref_jd < c.end_jd)
    else {
        return (None, None);
    };
    let mut copy = children[idx].clone();
    copy.subperiods.clear();
    let shift = if let Some(next_c) = children.get(idx + 1) {
        Some(make_notice(next_c))
    } else {
        next_parent_shift.map(|np| DashaShiftNotice {
            level: child_level,
            level_label: level_label.to_string(),
            lord: np.lord.clone(),
            path: np.path.clone(),
            start_jd: np.start_jd,
            start_utc: np.start_utc.clone(),
            days_until: np.days_until,
        })
    };
    (Some(copy), shift)
}

fn build_active_stack(
    system: DashaSystem,
    dpy: f64,
    birth_jd_ut: f64,
    ref_jd: f64,
    mahadashas: &[DashaPeriod],
) -> ActiveDashaStack {
    let md_idx = mahadashas
        .iter()
        .position(|p| ref_jd >= p.start_jd - 1e-9 && ref_jd < p.end_jd);
    let md_full = md_idx.map(|i| &mahadashas[i]);
    let md = md_full.map(|m| {
        let mut copy = m.clone();
        copy.subperiods.clear();
        copy
    });
    let next_mahadasha_shift = md_idx.and_then(|i| {
        mahadashas.get(i + 1).map(|next_md| DashaShiftNotice {
            level: 1,
            level_label: "Mahadasha".to_string(),
            lord: format_period_label_from_period(next_md),
            path: next_md.path.clone(),
            start_jd: next_md.start_jd,
            start_utc: next_md.start_utc.clone(),
            days_until: (next_md.start_jd - ref_jd).max(0.0),
        })
    });

    let (ad, next_antardasha_shift) = md_full
        .map(|m| {
            active_child_and_shift(
                system,
                dpy,
                birth_jd_ut,
                ref_jd,
                m,
                2,
                "Antardasha",
                next_mahadasha_shift.as_ref(),
            )
        })
        .unwrap_or((None, None));

    let ad_full = md_full.and_then(|m| {
        ad.as_ref().and_then(|a| {
            m.subperiods.iter().find(|c| c.path == a.path)
        })
    }).or(ad.as_ref());

    let (pd, next_pratyantardasha_shift) = ad_full
        .map(|a| {
            active_child_and_shift(
                system,
                dpy,
                birth_jd_ut,
                ref_jd,
                a,
                3,
                "Pratyantardasha",
                next_antardasha_shift.as_ref(),
            )
        })
        .unwrap_or((None, None));

    let (sd, next_sookshmadasha_shift) = pd
        .as_ref()
        .map(|p| {
            active_child_and_shift(
                system,
                dpy,
                birth_jd_ut,
                ref_jd,
                p,
                4,
                "Sookshmadasha",
                next_pratyantardasha_shift.as_ref(),
            )
        })
        .unwrap_or((None, None));

    let (prd, next_pranadasha_shift) = sd
        .as_ref()
        .map(|s| {
            active_child_and_shift(
                system,
                dpy,
                birth_jd_ut,
                ref_jd,
                s,
                5,
                "Pranadasha",
                next_sookshmadasha_shift.as_ref(),
            )
        })
        .unwrap_or((None, None));

    let summary_line = match (&md, &ad, &pd) {
        (Some(m), Some(a), Some(p)) => format!(
            "{} › {} › {}",
            format_period_label_from_period(m),
            format_period_label_from_period(a),
            format_period_label_from_period(p)
        ),
        (Some(m), Some(a), None) => format!(
            "{} › {}",
            format_period_label_from_period(m),
            format_period_label_from_period(a)
        ),
        (Some(m), None, None) => format_period_label_from_period(m),
        _ => "Outside span".to_string(),
    };

    ActiveDashaStack {
        reference_jd_ut: ref_jd,
        reference_utc: jd_to_iso_utc(ref_jd),
        mahadasha: md,
        antardasha: ad,
        pratyantardasha: pd,
        sookshmadasha: sd,
        pranadasha: prd,
        next_antardasha_shift,
        next_pratyantardasha_shift,
        next_sookshmadasha_shift,
        next_pranadasha_shift,
        next_mahadasha_shift,
        summary_line,
    }
}

fn format_period_label_from_period(p: &DashaPeriod) -> String {
    match &p.yogini_name {
        Some(y) => format!("{y} ({})", p.lord),
        None => p.lord.clone(),
    }
}

/// Builds the lightweight Dasha summary embedded into every sidereal chart analysis.
pub fn compute_baked_chart_dasha_summary(
    birth_jd_ut: f64,
    moon_sidereal_lon: f64,
    ayanamsa_id: i32,
    ayanamsa_name: &str,
    ayanamsa_deg: f64,
    reference_jd_ut: f64,
) -> ChartDashaSummary {
    compute_baked_chart_dasha_summary_with_options(
        birth_jd_ut,
        moon_sidereal_lon,
        ayanamsa_id,
        ayanamsa_name,
        ayanamsa_deg,
        reference_jd_ut,
        DashaSystem::Vimshottari,
        DashaYearBasis::Tropical3652422,
    )
}

/// Builds the embedded chart Dasha summary honoring configured Dasha system and year basis.
#[allow(clippy::too_many_arguments)]
pub fn compute_baked_chart_dasha_summary_with_options(
    birth_jd_ut: f64,
    moon_sidereal_lon: f64,
    ayanamsa_id: i32,
    ayanamsa_name: &str,
    ayanamsa_deg: f64,
    reference_jd_ut: f64,
    system: DashaSystem,
    year_basis: DashaYearBasis,
) -> ChartDashaSummary {
    let span = (system.cycle_total_years() as f64).max(36.0);
    let mut tl = compute_dasha_from_sidereal_lon(
        birth_jd_ut,
        moon_sidereal_lon,
        system,
        year_basis,
        DashaSeed::Moon,
        ayanamsa_id,
        ayanamsa_name,
        ayanamsa_deg,
        false,
        1,
        span,
        Some(reference_jd_ut),
    );
    let dpy = year_basis.days_per_year();
    for md in &mut tl.mahadashas {
        if md.is_active {
            md.subperiods = expand_subperiods_recursive(
                system,
                dpy,
                birth_jd_ut,
                md.lord_index,
                md.unclipped_start_jd,
                md.end_jd,
                &md.path,
                2,
                2,
                reference_jd_ut,
            );
        }
    }
    ChartDashaSummary {
        system: tl.system,
        system_label: tl.system_label,
        year_basis: tl.year_basis,
        ayanamsa_id: tl.ayanamsa_id,
        ayanamsa_name: tl.ayanamsa_name,
        ayanamsa_deg: tl.ayanamsa_deg,
        moon_sidereal_lon: tl.seed_sidereal_lon,
        nakshatra_index: tl.nakshatra_index,
        nakshatra_name: tl.nakshatra_name,
        nakshatra_pada: tl.nakshatra_pada,
        nakshatra_lord: tl.nakshatra_lord,
        nakshatra_elapsed_pct: tl.nakshatra_elapsed_pct,
        birth_balance_years: tl.birth_balance_years,
        birth_balance_display: tl.birth_balance_display,
        active: tl.active,
        mahadashas: tl.mahadashas,
    }
}

/// Returns the Lahiri Chitrapaksha ayanamsa in degrees at `jd_ut` in a
/// thread-safe manner without mutating global legacy ephemeris state or
/// flushing planetary ephemeris caches.
pub fn lahiri_ayanamsa_deg_for_jd(jd_ut: f64) -> f64 {
    if !jd_ut.is_finite() {
        return 23.853222;
    }
    const LAHIRI_T0_TT_JD: f64 = 2435553.5;
    const LAHIRI_AYAN_T0_DEG: f64 = 23.250182778 - 0.004658035;
    // Pure-Rust IAU 2006 P03 within ±500y of J2000 (zero FFI/swed interaction),
    // and Vondrák 2011 long-term precession for deep epochs (no sid_mode/model mutation).
    let prec = if (jd_ut - 2451545.0).abs() <= 500.0 * 365.25 {
        laminar_one::sidereal::PrecessionModel::Iau2006
    } else {
        laminar_one::sidereal::PrecessionModel::Vondrak2011
    };
    let t0 = laminar_one::sidereal::JulianDate::from_f64(LAHIRI_T0_TT_JD);
    let date_tt = laminar_one::sidereal::JulianDate::from_f64(jd_ut).ut_to_tt();
    let m_t0 = prec.matrix_ecliptic_j2000_to_date(t0);
    let m_date = prec.matrix_ecliptic_j2000_to_date(date_tt);
    // Sweph swi_get_ayanamsa_ex: precess vernal equinox of date (1,0,0) back to t0.
    let v = m_t0.mul_vec(m_date.transpose().mul_vec(laminar_one::sidereal::CartesianPosition {
        x: 1.0,
        y: 0.0,
        z: 0.0,
    }));
    (-v.y.atan2(v.x).to_degrees() + LAHIRI_AYAN_T0_DEG).rem_euclid(360.0)
}

/// Computes sidereal seed longitude (Moon or Lagna) and ayanamsa metadata from legacy ephemeris / Laminar One.
pub fn resolve_sidereal_seed_lon(
    jd_ut: f64,
    lat: Option<f64>,
    lon: Option<f64>,
    hsys: &str,
    seed: DashaSeed,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Result<(f64, i32, String, f64, bool), String> {
    if !jd_ut.is_finite() {
        return Err("Birth Julian Date must be finite".to_string());
    }
    let is_fallback_lahiri = sidereal_config.is_none() && sidereal_ayanamsa.is_none();
    let eff_aya_id = sidereal_ayanamsa.unwrap_or(SE_SIDM_LAHIRI as i32);

    let _swe_guard = ScopedSweStateGuard::reset_on_drop();

    let compute_lagna_lon = |iflag: i32, prep: Option<&PreparedSiderealTransform>| -> Result<f64, String> {
        let (la, lo) = match (lat, lon) {
            (Some(la), Some(lo)) if la.is_finite() && lo.is_finite() => (la, lo),
            _ => {
                return Err("Lagna-seeded Dashas require birth latitude and longitude".to_string());
            }
        };
        let hchar = hsys
            .trim()
            .chars()
            .next()
            .unwrap_or('W')
            .to_ascii_uppercase() as i32;
        let mut cusps = [0.0f64; 13];
        let mut ascmc = [0.0f64; 10];
        let mut cusp_spd = [0.0f64; 13];
        let mut ascmc_spd = [0.0f64; 10];
        let mut serr = [0 as c_char; 256];
        let rc = unsafe {
            swe_houses_ex2(
                jd_ut,
                iflag,
                la,
                lo,
                hchar,
                cusps.as_mut_ptr(),
                ascmc.as_mut_ptr(),
                cusp_spd.as_mut_ptr(),
                ascmc_spd.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };
        if rc < 0 {
            return Err(if prep.is_some() {
                "Failed to compute Ascendant for Lagna seed"
            } else {
                "Failed to compute sidereal Ascendant for Lagna seed"
            }
            .to_string());
        }
        if let Some(p) = prep {
            let pos = SphericalPosition::from_degrees(ascmc[0], 0.0, 1.0).map_err(|e| e.to_string())?;
            return Ok(p.apply_position(pos).map_err(|e| e.to_string())?.to_degrees().0.rem_euclid(360.0));
        }
        Ok(ascmc[0].rem_euclid(360.0))
    };

    if let Some(cfg) = sidereal_config {
        let prep = PreparedSiderealTransform::prepare(JulianDate::from_f64(jd_ut), cfg)
            .map_err(|e| e.to_string())?;
        let aya_id = cfg.ayanamsha.preset_id();
        let aya_name = cfg.ayanamsha.metadata().name.to_string();
        let aya_deg = prep.ayanamsha_rad.to_degrees();
        let seed_lon = match seed {
            DashaSeed::Moon => {
                let rows = calculate_planets_sidereal(
                    JulianDate::from_f64(jd_ut),
                    &[SE_MOON as i32],
                    cfg,
                )
                .map_err(|e| e.to_string())?;
                rows.first()
                    .map(|(_, st)| st.position.to_degrees().0.rem_euclid(360.0))
                    .ok_or_else(|| "Moon position unavailable".to_string())?
            }
            DashaSeed::Lagna => compute_lagna_lon((SEFLG_SWIEPH | SEFLG_SPEED) as i32, Some(&prep))?,
        };
        return Ok((seed_lon, aya_id, aya_name, aya_deg, false));
    }

    unsafe {
        laminar_one::bindings::swe_set_sid_mode_if_changed(eff_aya_id, 0.0, 0.0);
    }
    let sid_iflag = (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_SIDEREAL) as i32;
    let mut aya_deg = 0.0f64;
    let mut serr = [0 as c_char; 256];
    let _ = unsafe { swe_get_ayanamsa_ex_ut(jd_ut, sid_iflag, &mut aya_deg, serr.as_mut_ptr()) };
    let aya_name = SiderealAyanamsha::from_preset_id(eff_aya_id)
        .map(|a| a.metadata().name.to_string())
        .unwrap_or_else(|_| format!("Sidereal #{eff_aya_id}"));

    let seed_lon = match seed {
        DashaSeed::Moon => {
            let mut xx = [0.0f64; 6];
            let rc = unsafe {
                swe_calc_ut(
                    jd_ut,
                    SE_MOON as i32,
                    sid_iflag,
                    xx.as_mut_ptr(),
                    serr.as_mut_ptr(),
                )
            };
            if rc < 0 {
                return Err("Failed to compute sidereal Moon longitude".to_string());
            }
            xx[0].rem_euclid(360.0)
        }
        DashaSeed::Lagna => compute_lagna_lon(sid_iflag, None)?,
    };

    Ok((seed_lon, eff_aya_id, aya_name, aya_deg, is_fallback_lahiri))
}

#[allow(clippy::too_many_arguments)]
pub fn compute_chart_dasha_timeline(
    jd_ut: f64,
    lat: Option<f64>,
    lon: Option<f64>,
    hsys: &str,
    system: DashaSystem,
    year_basis: DashaYearBasis,
    seed: DashaSeed,
    max_level: u8,
    span_years: f64,
    reference_jd_ut: Option<f64>,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Result<DashaTimelineResult, String> {
    let (seed_lon, aya_id, aya_name, aya_deg, is_fallback_lahiri) = resolve_sidereal_seed_lon(
        jd_ut,
        lat,
        lon,
        hsys,
        seed,
        sidereal_ayanamsa,
        sidereal_config,
    )?;
    Ok(compute_dasha_from_sidereal_lon(
        jd_ut,
        seed_lon,
        system,
        year_basis,
        seed,
        aya_id,
        &aya_name,
        aya_deg,
        is_fallback_lahiri,
        max_level,
        span_years,
        reference_jd_ut,
    ))
}

/// Fast notification-scanner helper: returns all Dasha transitions (L1..=max_level) starting within `[start_jd, end_jd]`.
#[allow(clippy::too_many_arguments)]
pub fn collect_dasha_transitions_in_window(
    birth_jd_ut: f64,
    system: DashaSystem,
    year_basis: DashaYearBasis,
    max_level: u8,
    start_jd: f64,
    end_jd: f64,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Result<Vec<DashaPeriod>, String> {
    if !start_jd.is_finite() || !end_jd.is_finite() || end_jd < start_jd {
        return Ok(Vec::new());
    }
    let eff_level = max_level.clamp(1, 3);
    let dpy = year_basis.days_per_year();
    let span_needed = (((end_jd - birth_jd_ut) / dpy) + 15.0).clamp(120.0, 260.0);
    let tl = compute_chart_dasha_timeline(
        birth_jd_ut,
        None,
        None,
        "W",
        system,
        year_basis,
        DashaSeed::Moon,
        1,
        span_needed,
        Some(start_jd),
        sidereal_ayanamsa,
        sidereal_config,
    )?;

    fn collect_subperiod_transitions(
        system: DashaSystem,
        dpy: f64,
        birth_jd_ut: f64,
        start_jd: f64,
        end_jd: f64,
        parent: &DashaPeriod,
        next_level: u8,
        max_level: u8,
        out: &mut Vec<DashaPeriod>,
    ) {
        if next_level > max_level {
            return;
        }
        let subs = expand_subperiods_recursive(
            system,
            dpy,
            birth_jd_ut,
            parent.lord_index,
            parent.unclipped_start_jd,
            parent.end_jd,
            &parent.path,
            next_level,
            next_level,
            start_jd,
        );
        for sub in subs {
            if sub.end_jd < start_jd || sub.start_jd > end_jd {
                continue;
            }
            if sub.start_jd >= start_jd && sub.start_jd > birth_jd_ut + 1e-6 {
                out.push(sub.clone());
            }
            collect_subperiod_transitions(
                system,
                dpy,
                birth_jd_ut,
                start_jd,
                end_jd,
                &sub,
                next_level + 1,
                max_level,
                out,
            );
        }
    }

    let mut events = Vec::new();
    for md in &tl.mahadashas {
        if md.end_jd < start_jd || md.start_jd > end_jd {
            continue;
        }
        if md.start_jd >= start_jd && md.start_jd > birth_jd_ut + 1e-6 {
            events.push(md.clone());
        }
        collect_subperiod_transitions(
            system,
            dpy,
            birth_jd_ut,
            start_jd,
            end_jd,
            md,
            2,
            eff_level,
            &mut events,
        );
    }

    events.sort_by(|a, b| {
        a.start_jd
            .partial_cmp(&b.start_jd)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| a.level.cmp(&b.level))
    });
    Ok(events)
}

// ─────────────────────────────────────────────────────────────────────────────
// Vedic Square Chart Geometry & CLI Unicode Box-Drawing Renderer (North / South)
// ─────────────────────────────────────────────────────────────────────────────

const SIGN_ABBR: [&str; 12] = [
    "Ari", "Tau", "Gem", "Can", "Leo", "Vir", "Lib", "Sco", "Sag", "Cap", "Aqu", "Pis",
];

const NAK_SHORT_3: [&str; 27] = [
    "Asw", "Bha", "Kri", "Roh", "Mri", "Ard", "Pun", "Pus", "Ash",
    "Mag", "PPh", "UPh", "Has", "Chi", "Swa", "Vis", "Anu", "Jye",
    "Mul", "PAs", "UAs", "Shr", "Dha", "Sha", "PBh", "UBh", "Rev",
];

fn trunc_chars(s: &str, max_chars: usize) -> String {
    s.chars().take(max_chars).collect()
}

fn western_planet_glyph(name: &str) -> &'static str {
    match name.trim().to_ascii_lowercase().as_str() {
        "sun" => "☉",
        "moon" => "☽",
        "mercury" => "☿",
        "venus" => "♀",
        "mars" => "♂",
        "jupiter" => "♃",
        "saturn" => "♄",
        "uranus" => "♅",
        "neptune" => "♆",
        "pluto" => "♇",
        "north node" | "true node" | "mean node" | "rahu" => "☊",
        "south node" | "ketu" => "☋",
        "chiron" => "⚷",
        _ => "•",
    }
}

fn vedic_planet_short_with_style(
    name: &str,
    is_retrograde: bool,
    label_style: &str,
) -> String {
    let lower = name.trim().to_ascii_lowercase();
    let abbr: String = match lower.as_str() {
        "sun" => "Su".to_string(),
        "moon" => "Mo".to_string(),
        "mercury" => "Me".to_string(),
        "venus" => "Ve".to_string(),
        "mars" => "Ma".to_string(),
        "jupiter" => "Ju".to_string(),
        "saturn" => "Sa".to_string(),
        "uranus" => "Ur".to_string(),
        "neptune" => "Ne".to_string(),
        "pluto" => "Pl".to_string(),
        "north node" | "true node" | "mean node" | "rahu" => "Ra".to_string(),
        "south node" | "ketu" => "Ke".to_string(),
        "chiron" => "Ch".to_string(),
        _ => trunc_chars(name.trim(), 2),
    };
    let rx = if is_retrograde && abbr != "Ra" && abbr != "Ke" {
        "*"
    } else {
        ""
    };
    let style_lc = label_style.trim().to_ascii_lowercase();
    match style_lc.as_str() {
        "western_glyphs" | "western" | "glyphs" => {
            format!("{}{rx}", western_planet_glyph(name))
        }
        "both" => format!("{}{abbr}{rx}", western_planet_glyph(name)),
        _ => format!("{abbr}{rx}"),
    }
}

fn rashi_for_house_north(house_1_to_12: usize, asc_sign_0_to_11: usize) -> usize {
    ((asc_sign_0_to_11 + house_1_to_12 - 1) % 12) + 1
}

/// Renders an exact North Indian Diamond or South Indian 4x4 Fixed-Sign square chart in Unicode text.
pub fn render_vedic_square_chart_text(analysis: &FullChartAnalysis, style: &str) -> String {
    render_vedic_square_chart_text_with_options(analysis, style, "vedic_abbr", false)
}

#[derive(Debug, Clone)]
pub struct SquareChartBodyEntry {
    pub name: String,
    pub sign_index: usize,
    pub is_retrograde: bool,
    pub tag: Option<String>,
}

/// Generalized North Indian Diamond / South Indian 4x4 square Unicode chart renderer
/// supporting any D1..D150 varga placement set without duplicating chart layout code.
#[allow(clippy::too_many_arguments)]
pub fn render_varga_square_chart_text(
    title_north: &str,
    title_south: &str,
    center_title_north: &str,
    center_title_south: &str,
    center_status_south: &str,
    utc_datetime: &str,
    zodiac_mode: &str,
    asc_sign_idx: usize,
    anchor_label: &str,
    bodies: &[SquareChartBodyEntry],
    style: &str,
    label_style: &str,
    footer: Option<&str>,
) -> String {
    let asc = asc_sign_idx % 12;
    let mut sign_planets: [Vec<String>; 12] = Default::default();
    for b in bodies {
        let s = b.sign_index % 12;
        let lbl = vedic_planet_short_with_style(&b.name, b.is_retrograde, label_style);
        if let Some(tag) = &b.tag {
            sign_planets[s].push(format!("{lbl}({tag})"));
        } else {
            sign_planets[s].push(lbl);
        }
    }

    let is_north = !style.to_ascii_lowercase().contains("south");
    let mut out = String::new();
    let header = if is_north { title_north } else { title_south };
    out.push_str(&format!(
        "=== {header} ===\nUTC: {utc_datetime} | Zodiac: {zodiac_mode} | Anchor: {anchor_label}\n\n",
    ));

    if is_north {
        let mut h_lines = Vec::with_capacity(13);
        h_lines.push(String::new());
        for h in 1..=12 {
            let rashi_1_based = rashi_for_house_north(h, asc);
            let sign_0 = rashi_1_based - 1;
            let ps = if sign_planets[sign_0].is_empty() {
                "-".to_string()
            } else {
                sign_planets[sign_0].join(" ")
            };
            h_lines.push(format!("R{rashi_1_based:02}({}): {ps}", SIGN_ABBR[sign_0]));
        }
        let north_side_row = |left_off: usize, mid_top: &str, right_off: usize, mid_bot: &str| {
            let ls = (asc + left_off) % 12;
            let rs = (asc + right_off) % 12;
            format!(
                "│ H{:02} {:<8} │ {:<27} │ H{:02} {:<8} │\n│ {:<12} │ {:<27} │ {:<12} │\n",
                left_off + 1,
                SIGN_ABBR[ls],
                mid_top,
                right_off + 1,
                SIGN_ABBR[rs],
                trunc_chars(&sign_planets[ls].join(" "), 12),
                mid_bot,
                trunc_chars(&sign_planets[rs].join(" "), 12),
            )
        };
        out.push_str("┌─────────────────────────────┬─────────────────────────────┐\n");
        out.push_str(&format!(
            "│ H02 {:<23} │ H12 {:<23} │\n",
            trunc_chars(&h_lines[2], 23),
            trunc_chars(&h_lines[12], 23)
        ));
        out.push_str("├──────────────┬──────────────┴──────────────┬──────────────┤\n");
        out.push_str(&north_side_row(2, "      H01 (LAGNA)", 10, &trunc_chars(&h_lines[1], 27)));
        out.push_str("├──────────────┼─────────────────────────────┼──────────────┤\n");
        out.push_str(&north_side_row(3, center_title_north, 9, &format!(" {}", trunc_chars(anchor_label, 25))));
        out.push_str("├──────────────┼─────────────────────────────┼──────────────┤\n");
        out.push_str(&north_side_row(4, "      H07 (DESCENDANT)", 8, &trunc_chars(&h_lines[7], 27)));
        out.push_str("├──────────────┴──────────────┬──────────────┴──────────────┤\n");
        out.push_str(&format!(
            "│ H06 {:<23} │ H08 {:<23} │\n",
            trunc_chars(&h_lines[6], 23),
            trunc_chars(&h_lines[8], 23)
        ));
        out.push_str("└─────────────────────────────┴─────────────────────────────┘\n");
    } else {
        let cells: Vec<(String, String)> = (0..12)
            .map(|sign_idx| {
                let h = ((sign_idx + 12 - asc) % 12) + 1;
                let lag_mark = if sign_idx == asc { " [Lg]" } else { "" };
                let body = if sign_planets[sign_idx].is_empty() {
                    "-".to_string()
                } else {
                    sign_planets[sign_idx].join(" ")
                };
                (format!("{} H{h:02}{lag_mark}", SIGN_ABBR[sign_idx]), body)
            })
            .collect();
        let line = "┌──────────────┬──────────────┬──────────────┬──────────────┐\n";
        let mid_div = "├──────────────┼──────────────┴──────────────┼──────────────┤\n";
        let end = "└──────────────┴──────────────┴──────────────┴──────────────┘\n";
        let row_full = |a: usize, b: usize, c: usize, d: usize| {
            format!(
                "│ {:<12} │ {:<12} │ {:<12} │ {:<12} │\n│ {:<12} │ {:<12} │ {:<12} │ {:<12} │\n",
                trunc_chars(&cells[a].0, 12),
                trunc_chars(&cells[b].0, 12),
                trunc_chars(&cells[c].0, 12),
                trunc_chars(&cells[d].0, 12),
                trunc_chars(&cells[a].1, 12),
                trunc_chars(&cells[b].1, 12),
                trunc_chars(&cells[c].1, 12),
                trunc_chars(&cells[d].1, 12),
            )
        };
        let row_mid = |left: usize, top: &str, right: usize, bot: &str| {
            format!(
                "│ {:<12} │ {:<27} │ {:<12} │\n│ {:<12} │ {:<27} │ {:<12} │\n",
                trunc_chars(&cells[left].0, 12),
                top,
                trunc_chars(&cells[right].0, 12),
                trunc_chars(&cells[left].1, 12),
                bot,
                trunc_chars(&cells[right].1, 12),
            )
        };
        out.push_str(line);
        out.push_str(&row_full(11, 0, 1, 2)); // Pis, Ari, Tau, Gem
        out.push_str(mid_div);
        out.push_str(&row_mid(10, center_title_south, 3, &trunc_chars(anchor_label, 27)));
        out.push_str("├──────────────┤                             ├──────────────┤\n");
        out.push_str(&row_mid(9, &trunc_chars(center_status_south, 27), 4, ""));
        out.push_str(mid_div);
        out.push_str(&row_full(8, 7, 6, 5)); // Sag, Sco, Lib, Vir
        out.push_str(end);
    }

    if let Some(f) = footer {
        out.push_str(f);
    }
    out
}

/// Renders any computed `VargaChartReport` (`D1..D150`) via the shared square chart renderer.
pub fn render_varga_chart_report_text(
    report: &crate::vedic::varga::VargaChartReport,
    style: &str,
    label_style: &str,
    utc_datetime: &str,
    zodiac_mode: &str,
) -> String {
    let entries: Vec<SquareChartBodyEntry> = report
        .bodies
        .iter()
        .map(|b| SquareChartBodyEntry {
            name: b.name.clone(),
            sign_index: b.sign_index,
            is_retrograde: false,
            tag: None,
        })
        .collect();
    let d_num = report.varga.divisor();
    let title_n = format!("NORTH INDIAN DIAMOND ({} D-{d_num})", report.varga.sanskrit_name().to_ascii_uppercase());
    let title_s = format!("SOUTH INDIAN SQUARE ({} D-{d_num})", report.varga.sanskrit_name().to_ascii_uppercase());
    let center_n = format!(" Jyotish {} D-{d_num}", report.varga.sanskrit_name());
    let center_s = format!("{} (D-{d_num}) FIXED", report.varga.sanskrit_name().to_ascii_uppercase());
    let anchor = format!("Lg {}", SIGN_ABBR[report.asc_sign_index % 12]);
    render_varga_square_chart_text(
        &title_n,
        &title_s,
        &center_n,
        &center_s,
        "Varga Chart Placement",
        utc_datetime,
        zodiac_mode,
        report.asc_sign_index,
        &anchor,
        &entries,
        style,
        label_style,
        None,
    )
}

/// Renders an exact North Indian Diamond or South Indian 4x4 square chart in Unicode text
/// with configurable planet symbols (`vedic_abbr | western_glyphs | both`) and Nakshatra/Pada tags.
pub fn render_vedic_square_chart_text_with_options(
    analysis: &FullChartAnalysis,
    style: &str,
    label_style: &str,
    show_nakshatras: bool,
) -> String {
    let has_houses = analysis.cusps.len() > 1 && analysis.asc.is_finite();
    let moon_sign_idx = analysis
        .planets
        .iter()
        .find(|p| p.name.eq_ignore_ascii_case("Moon"))
        .map(|p| (p.sign_index as usize) % 12);
    let asc_sign_idx = if has_houses {
        ((analysis.asc.rem_euclid(360.0) / 30.0).floor() as usize).min(11)
    } else {
        moon_sign_idx.unwrap_or(0)
    };
    let anchor_label = if has_houses {
        format!("Lg {}", SIGN_ABBR[asc_sign_idx])
    } else if moon_sign_idx.is_some() {
        format!("Ch-Lg {}", SIGN_ABBR[asc_sign_idx])
    } else {
        "Mesha".to_string()
    };

    let lahiri_offset = if analysis.zodiac_mode.to_ascii_lowercase().contains("sidereal") {
        0.0
    } else {
        lahiri_ayanamsa_deg_for_jd(analysis.jd_ut)
    };

    let mut entries = Vec::with_capacity(analysis.planets.len());
    let mut nak_lines = Vec::new();
    for p in &analysis.planets {
        let lbl = vedic_planet_short_with_style(&p.name, p.is_retrograde, label_style);
        let tag = if show_nakshatras {
            let sid_lon = (p.lon - lahiri_offset).rem_euclid(360.0);
            let nak = compute_nakshatra_arc(sid_lon);
            nak_lines.push(format!("{lbl}: {} P{} ({})", nak.name, nak.pada, nak.lord));
            Some(format!("{}{}", NAK_SHORT_3[nak.index], nak.pada))
        } else {
            None
        };
        entries.push(SquareChartBodyEntry {
            name: p.name.clone(),
            sign_index: (p.sign_index as usize) % 12,
            is_retrograde: p.is_retrograde,
            tag,
        });
    }

    let center_dasha = analysis
        .dasha_summary
        .as_ref()
        .map(|ds| ds.active.summary_line.as_str())
        .unwrap_or("Sidereal Vimshottari Ready");

    let mut footer = String::new();
    if show_nakshatras && !nak_lines.is_empty() {
        footer.push_str("\nNakshatra & Pada Placements:\n  ");
        footer.push_str(&nak_lines.join(" | "));
        footer.push('\n');
    }
    if let Some(ds) = &analysis.dasha_summary {
        footer.push_str(&format!(
            "\nJanma Nakshatra: {} Pada {} (Lord: {}) • Balance: {}\nActive Vimshottari: {}\n",
            ds.nakshatra_name,
            ds.nakshatra_pada,
            ds.nakshatra_lord,
            ds.birth_balance_display,
            ds.active.summary_line
        ));
    }

    render_varga_square_chart_text(
        "NORTH INDIAN DIAMOND (RASHI D-1)",
        "SOUTH INDIAN FIXED-RASHI SQUARE (D-1)",
        " Jyotish Rashi D-1 Matrix",
        "RASHI (D-1) FIXED ZODIAC",
        center_dasha,
        &analysis.utc_datetime,
        &analysis.zodiac_mode,
        asc_sign_idx,
        &anchor_label,
        &entries,
        style,
        label_style,
        if footer.is_empty() { None } else { Some(&footer) },
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::analysis::compute_full_chart_analysis;

    #[test]
    fn vimshottari_nakshatra_boundaries_and_sum_are_exact() {
        let birth_jd = 2451545.0; // J2000
        // 0°00' Aries -> Ashwini Pada 1, Ketu 7y exact balance
        let a0 = compute_dasha_from_sidereal_lon(
            birth_jd,
            0.0,
            DashaSystem::Vimshottari,
            DashaYearBasis::Tropical3652422,
            DashaSeed::Moon,
            1,
            "Lahiri",
            23.85,
            false,
            2,
            120.0,
            Some(birth_jd),
        );
        assert_eq!(a0.nakshatra_index, 0);
        assert_eq!(a0.nakshatra_name, "Ashwini");
        assert_eq!(a0.nakshatra_pada, 1);
        assert_eq!(a0.nakshatra_lord, "Ketu");
        assert!((a0.birth_balance_years - 7.0).abs() < 1e-12);
        assert_eq!(a0.mahadashas.len(), 9);
        let sum_years: f64 = a0.mahadashas.iter().map(|m| m.duration_years).sum();
        assert!((sum_years - 120.0).abs() < 1e-10);

        // 13°20' Aries -> exact start of Bharani (Venus 20y)
        let b0 = compute_dasha_from_sidereal_lon(
            birth_jd,
            40.0 / 3.0,
            DashaSystem::Vimshottari,
            DashaYearBasis::Tropical3652422,
            DashaSeed::Moon,
            1,
            "Lahiri",
            23.85,
            false,
            2,
            120.0,
            Some(birth_jd),
        );
        assert_eq!(b0.nakshatra_index, 1);
        assert_eq!(b0.nakshatra_name, "Bharani");
        assert_eq!(b0.nakshatra_pada, 1);
        assert_eq!(b0.nakshatra_lord, "Venus");
        assert!((b0.birth_balance_years - 20.0).abs() < 1e-10);

        // 359.999° Pisces -> Revati Pada 4, Mercury
        let rev = compute_dasha_from_sidereal_lon(
            birth_jd,
            359.999,
            DashaSystem::Vimshottari,
            DashaYearBasis::Tropical3652422,
            DashaSeed::Moon,
            1,
            "Lahiri",
            23.85,
            false,
            1,
            120.0,
            Some(birth_jd),
        );
        assert_eq!(rev.nakshatra_index, 26);
        assert_eq!(rev.nakshatra_name, "Revati");
        assert_eq!(rev.nakshatra_pada, 4);
        assert_eq!(rev.nakshatra_lord, "Mercury");
    }

    #[test]
    fn midpoint_ashwini_uses_unclipped_virtual_start_and_lazy_subperiods_match() {
        let birth_jd = 2451545.0;
        // 6°40' Aries = midpoint of Ashwini (50% Ketu elapsed -> 3.5y remaining).
        // Within Ketu (7y), 50% (60/120) falls strictly inside Rahu AD [50/120 .. 68/120], leaving 56/120 * 7y in Ketu-Rahu.
        let eager = compute_dasha_from_sidereal_lon(
            birth_jd,
            20.0 / 3.0,
            DashaSystem::Vimshottari,
            DashaYearBasis::Tropical3652422,
            DashaSeed::Moon,
            1,
            "Lahiri",
            23.85,
            false,
            3,
            120.0,
            Some(birth_jd),
        );
        assert!((eager.birth_balance_years - 3.5).abs() < 1e-12);
        let birth_md = &eager.mahadashas[0];
        assert!(birth_md.is_birth_balance);
        assert_eq!(birth_md.lord, "Ketu");
        // Only Rahu, Jupiter, Saturn, Mercury ADs should remain in birth Ketu MD
        let ad_lords: Vec<&str> = birth_md.subperiods.iter().map(|s| s.lord.as_str()).collect();
        assert_eq!(ad_lords, vec!["Rahu", "Jupiter", "Saturn", "Mercury"]);
        let ad_sum_years: f64 = birth_md.subperiods.iter().map(|s| s.duration_years).sum();
        assert!((ad_sum_years - 3.5).abs() < 1e-12);
        assert!((birth_md.subperiods[0].duration_years - (56.0 / 120.0)).abs() < 1e-12);

        // Verify lazy L2 -> L3 matches eager L3 bit-for-bit on the birth-straddling Rahu AD
        let rahu_ad = &birth_md.subperiods[0];
        assert!(rahu_ad.is_birth_balance);
        let lazy_pds = compute_dasha_subperiods(
            DashaSystem::Vimshottari,
            DashaYearBasis::Tropical3652422,
            birth_jd,
            rahu_ad.lord_index,
            rahu_ad.unclipped_start_jd,
            rahu_ad.end_jd,
            &rahu_ad.path,
            3,
            Some(birth_jd),
        )
        .unwrap();
        assert_eq!(lazy_pds.len(), rahu_ad.subperiods.len());
        for (l, e) in lazy_pds.iter().zip(rahu_ad.subperiods.iter()) {
            assert_eq!(l.path, e.path);
            assert!((l.start_jd - e.start_jd).abs() < 1e-12);
            assert!((l.end_jd - e.end_jd).abs() < 1e-12);
        }
    }

    #[test]
    fn yogini_dasha_ardra_ashwini_and_all_year_bases_are_exact() {
        let birth_jd = 2451545.0;
        // Ardra (index 5): (5 + 3) % 8 = 0 -> Mangala (Moon, 1y)
        let ardra = compute_dasha_from_sidereal_lon(
            birth_jd,
            5.0 * (40.0 / 3.0) + 0.01,
            DashaSystem::Yogini,
            DashaYearBasis::Savana360,
            DashaSeed::Moon,
            1,
            "Lahiri",
            23.85,
            false,
            2,
            144.0,
            Some(birth_jd),
        );
        assert_eq!(ardra.nakshatra_name, "Ardra");
        assert_eq!(ardra.mahadashas[0].yogini_name.as_deref(), Some("Mangala"));
        assert_eq!(ardra.mahadashas[0].lord, "Moon");
        assert!((ardra.days_per_year - 360.0).abs() < 1e-12);

        // Ashwini (index 0): (0 + 3) % 8 = 3 -> Bhramari (Mars, 4y)
        let ashwini = compute_dasha_from_sidereal_lon(
            birth_jd,
            0.0,
            DashaSystem::Yogini,
            DashaYearBasis::Julian36525,
            DashaSeed::Moon,
            1,
            "Lahiri",
            23.85,
            false,
            1,
            144.0,
            Some(birth_jd),
        );
        assert_eq!(
            ashwini.mahadashas[0].yogini_name.as_deref(),
            Some("Bhramari")
        );
        assert_eq!(ashwini.mahadashas[0].lord, "Mars");
        assert!((ashwini.days_per_year - 365.25).abs() < 1e-12);

        // First 8 Yogini periods must sum strictly to 36 years
        let first_cycle_sum: f64 = ashwini.mahadashas[..8].iter().map(|m| m.duration_years).sum();
        assert!((first_cycle_sum - 36.0).abs() < 1e-10);
    }

    #[test]
    fn j2000_lahiri_chart_moon_and_unicode_squares_render() {
        let birth_jd = 2451545.0; // 2000-01-01 12:00 UTC
        let tl = compute_chart_dasha_timeline(
            birth_jd,
            Some(28.6139),
            Some(77.2090),
            "W",
            DashaSystem::Vimshottari,
            DashaYearBasis::Tropical3652422,
            DashaSeed::Moon,
            3,
            120.0,
            Some(birth_jd + 3652.5),
            None,
            None,
        )
        .expect("chart dasha timeline");
        assert!(tl.is_fallback_lahiri);
        // At J2000.0, Lahiri Moon is ~199.45° (~19°27' Libra) -> Swati (index 14, lord Rahu)
        assert_eq!(tl.nakshatra_name, "Swati");
        assert_eq!(tl.nakshatra_lord, "Rahu");
        assert_eq!(tl.mahadashas[0].lord, "Rahu");
        assert!(tl.active.mahadasha.is_some());
        assert!(tl.active.antardasha.is_some());
        assert!(tl.active.pratyantardasha.is_some());

        // Transition scanner finds L1/L2 shifts over a 10-year window
        let shifts = collect_dasha_transitions_in_window(
            birth_jd,
            DashaSystem::Vimshottari,
            DashaYearBasis::Tropical3652422,
            2,
            birth_jd + 100.0,
            birth_jd + 3652.5,
            Some(1),
            None,
        )
        .unwrap();
        assert!(!shifts.is_empty());

        let sid = compute_full_chart_analysis(birth_jd, 28.6139, 77.2090, "W", Some(1), &[])
            .expect("sidereal chart");
        let north = render_vedic_square_chart_text(&sid, "north");
        let south = render_vedic_square_chart_text(&sid, "south");
        assert!(north.contains("NORTH INDIAN DIAMOND"));
        assert!(south.contains("SOUTH INDIAN FIXED-RASHI SQUARE"));
        let north_both =
            render_vedic_square_chart_text_with_options(&sid, "north", "both", true);
        assert!(north_both.contains("☉Su("));
        assert!(north_both.contains("Nakshatra & Pada Placements:"));
    }

    #[test]
    fn pyjhora_reference_vectors_match_vimshottari_and_yogini() {
        // 1. India Independence: 1947-08-15 00:00 IST = 1947-08-14 18:30:00 UTC (JD 2432412.2708333335)
        let india_jd = 2432412.2708333335;
        let india = compute_chart_dasha_timeline(
            india_jd,
            Some(28.6139),
            Some(77.2090),
            "W",
            DashaSystem::Vimshottari,
            DashaYearBasis::Sidereal3652564,
            DashaSeed::Moon,
            2,
            120.0,
            Some(india_jd),
            Some(1),
            None,
        )
        .expect("India independence dasha");
        assert_eq!(india.nakshatra_name, "Pushya");
        assert_eq!(india.nakshatra_pada, 1);
        assert_eq!(india.nakshatra_lord, "Saturn");
        assert!((india.birth_balance_years - 18.0734).abs() < 0.01);
        assert_eq!(india.mahadashas[0].lord, "Saturn");
        assert_eq!(india.mahadashas[1].lord, "Mercury");
        assert!(india.mahadashas[1].start_utc.starts_with("1965-09-10"));
        assert_eq!(india.mahadashas[5].lord, "Moon");
        assert_eq!(india.mahadashas[6].lord, "Mars");
        assert!(india.mahadashas[6].start_utc.starts_with("2025-09-"));

        let india_yogini = compute_chart_dasha_timeline(
            india_jd,
            Some(28.6139),
            Some(77.2090),
            "W",
            DashaSystem::Yogini,
            DashaYearBasis::Sidereal3652564,
            DashaSeed::Moon,
            1,
            36.0,
            Some(india_jd),
            Some(1),
            None,
        )
        .expect("India independence yogini");
        assert_eq!(india_yogini.mahadashas[0].yogini_name.as_deref(), Some("Dhanya"));
        assert_eq!(india_yogini.mahadashas[0].lord, "Jupiter");

        // 2. Mahatma Gandhi: 1869-10-02 02:33:20 UTC (JD 2403972.6064814813) -> evaluated at 1947-08-15 00:00 UTC
        let gandhi_jd = 2403972.6064814813;
        let gandhi = compute_chart_dasha_timeline(
            gandhi_jd,
            Some(21.6417),
            Some(69.6293),
            "W",
            DashaSystem::Vimshottari,
            DashaYearBasis::Tropical3652422,
            DashaSeed::Moon,
            2,
            120.0,
            Some(2432412.5),
            Some(1),
            None,
        )
        .expect("Gandhi dasha");
        assert_eq!(gandhi.nakshatra_name, "Ashlesha");
        assert_eq!(gandhi.nakshatra_pada, 4);
        assert_eq!(gandhi.nakshatra_lord, "Mercury");
        assert!((gandhi.birth_balance_years - 2.6308).abs() < 0.01);
        assert_eq!(gandhi.active.mahadasha.as_ref().unwrap().lord, "Jupiter");
        assert_eq!(gandhi.active.antardasha.as_ref().unwrap().lord, "Ketu");

        let gandhi_yogini = compute_chart_dasha_timeline(
            gandhi_jd,
            Some(21.6417),
            Some(69.6293),
            "W",
            DashaSystem::Yogini,
            DashaYearBasis::Sidereal3652564,
            DashaSeed::Moon,
            1,
            36.0,
            Some(gandhi_jd),
            Some(1),
            None,
        )
        .expect("Gandhi yogini");
        assert_eq!(
            gandhi_yogini.mahadashas[0].yogini_name.as_deref(),
            Some("Bhramari")
        );
        assert_eq!(gandhi_yogini.mahadashas[0].lord, "Mars");

        // 3. J2000.0 Yogini & Vimshottari (PyJHora parity)
        let j2k_yogini = compute_chart_dasha_timeline(
            2451545.0,
            None,
            None,
            "W",
            DashaSystem::Yogini,
            DashaYearBasis::Sidereal3652564,
            DashaSeed::Moon,
            1,
            36.0,
            Some(2451545.0),
            Some(1),
            None,
        )
        .expect("J2000 yogini");
        assert_eq!(
            j2k_yogini.mahadashas[0].yogini_name.as_deref(),
            Some("Pingala")
        );
        assert_eq!(j2k_yogini.mahadashas[0].lord, "Sun");
    }

    #[test]
    fn t15_dasha_pd_shift_and_sum_invariants() {
        let j2k = 2451545.0;
        let tl = compute_chart_dasha_timeline(
            j2k,
            None,
            None,
            "W",
            DashaSystem::Vimshottari,
            DashaYearBasis::Tropical3652422,
            DashaSeed::Moon,
            1,
            120.0,
            Some(j2k + 30.0),
            Some(1),
            None,
        )
        .expect("vimshottari timeline");
        assert!(
            tl.active.next_pratyantardasha_shift.is_some(),
            "ActiveDashaStack must expose next_pratyantardasha_shift"
        );
        let next_pd = tl.active.next_pratyantardasha_shift.as_ref().unwrap();
        assert_eq!(next_pd.level, 3);
        assert!(next_pd.start_jd >= j2k + 30.0);

        // T15: Every child Antardasha & Pratyantardasha level partitions its clipped parent span with zero drift (< 1e-8 day)
        let first_md = &tl.mahadashas[0];
        let ads = compute_dasha_subperiods(
            DashaSystem::Vimshottari,
            DashaYearBasis::Tropical3652422,
            j2k,
            first_md.lord_index,
            first_md.unclipped_start_jd,
            first_md.end_jd,
            &first_md.path,
            2,
            None,
        )
        .expect("AD subperiods");
        let ad_sum: f64 = ads.iter().map(|a| a.end_jd - a.start_jd).sum();
        assert!((ad_sum - (first_md.end_jd - first_md.start_jd)).abs() < 1e-8);

        let last_ad = ads.last().unwrap();
        let pds = compute_dasha_subperiods(
            DashaSystem::Vimshottari,
            DashaYearBasis::Tropical3652422,
            j2k,
            last_ad.lord_index,
            last_ad.unclipped_start_jd,
            last_ad.end_jd,
            &last_ad.path,
            3,
            None,
        )
        .expect("PD subperiods");
        let pd_sum: f64 = pds.iter().map(|p| p.end_jd - p.start_jd).sum();
        assert!((pd_sum - (last_ad.end_jd - last_ad.start_jd)).abs() < 1e-8);

        // Lazy L4 Sookshmadasha & L5 Pranadasha must be populated on ActiveDashaStack and sum to parent with 0-tick drift
        assert!(tl.active.sookshmadasha.is_some(), "L4 Sookshmadasha missing");
        assert!(tl.active.pranadasha.is_some(), "L5 Pranadasha missing");
        let last_pd = pds.last().unwrap();
        let sds = compute_dasha_subperiods(
            DashaSystem::Vimshottari,
            DashaYearBasis::Tropical3652422,
            j2k,
            last_pd.lord_index,
            last_pd.unclipped_start_jd,
            last_pd.end_jd,
            &last_pd.path,
            4,
            None,
        )
        .expect("SD subperiods");
        let sd_sum: f64 = sds.iter().map(|s| s.end_jd - s.start_jd).sum();
        assert!((sd_sum - (last_pd.end_jd - last_pd.start_jd)).abs() < 1e-9);

        let last_sd = sds.last().unwrap();
        let prds = compute_dasha_subperiods(
            DashaSystem::Vimshottari,
            DashaYearBasis::Tropical3652422,
            j2k,
            last_sd.lord_index,
            last_sd.unclipped_start_jd,
            last_sd.end_jd,
            &last_sd.path,
            5,
            None,
        )
        .expect("PrD subperiods");
        assert_eq!(prds.len(), 9);
        let prd_sum: f64 = prds.iter().map(|p| p.end_jd - p.start_jd).sum();
        assert!((prd_sum - (last_sd.end_jd - last_sd.start_jd)).abs() < 1e-9);

        // Generalized Varga Square Renderer works cleanly on D9
        let varga_sample = crate::vedic::varga::VargaChartReport {
            varga: crate::vedic::varga::VargaDivision::D9,
            title: "Navamsha (D-9)".into(),
            english_name: "Dharma, Marriage & Inner Strength".into(),
            domain: "Spouse & Dharma".into(),
            asc_sign_index: 0,
            asc_sign_name: "Aries".into(),
            asc_deg_in_sign: 12.0,
            bodies: vec![],
        };
        let d9_north = render_varga_chart_report_text(&varga_sample, "north", "vedic_abbr", "2000-01-01", "sidereal");
        assert!(d9_north.contains("D-9"));
    }

    #[test]
    fn ashtottari_dwisaptati_shattrimshat_and_kalachakra_verify() {
        let j2k = 2451545.0;
        // Ashtottari in Abhijit zone (278°): Saturn block (10y)
        let ash = compute_dasha_from_sidereal_lon(
            j2k,
            278.0,
            DashaSystem::Ashtottari,
            DashaYearBasis::Tropical3652422,
            DashaSeed::Moon,
            1,
            "Lahiri",
            23.85,
            false,
            2,
            108.0,
            Some(j2k + 1.0),
        );
        assert_eq!(ash.mahadashas[0].lord, "Saturn");

        // Dwisaptati (Moola = index 18 -> 241°) -> Sun (9y)
        let dwi = compute_dasha_from_sidereal_lon(
            j2k,
            241.0,
            DashaSystem::DwisaptatiSama,
            DashaYearBasis::Tropical3652422,
            DashaSeed::Moon,
            1,
            "Lahiri",
            23.85,
            false,
            2,
            72.0,
            Some(j2k + 1.0),
        );
        assert_eq!(dwi.mahadashas[0].lord, "Sun");

        // Shattrimshat (Shravana = index 21 -> 281°) -> Moon (1y)
        let sha = compute_dasha_from_sidereal_lon(
            j2k,
            281.0,
            DashaSystem::ShattrimshatSama,
            DashaYearBasis::Tropical3652422,
            DashaSeed::Moon,
            1,
            "Lahiri",
            23.85,
            false,
            2,
            36.0,
            Some(j2k + 1.0),
        );
        assert_eq!(sha.mahadashas[0].lord, "Moon");

        // Kalachakra Ashwini Pada 1 -> Savya-I P1 (100y Paramayus, Deha=Aries, Jeeva=Sagittarius)
        let kc = compute_kalachakra_dasha(j2k, 0.5, &KalachakraConfig::default());
        assert_eq!(kc.group, "Savya-I");
        assert_eq!(kc.paramayus, 100);
        assert_eq!(kc.deha_sign, "Aries");
        assert_eq!(kc.jeeva_sign, "Sagittarius");
    }

    #[test]
    fn lahiri_ayanamsa_deg_matches_reference_without_cache_churn() {
        use laminar_one::bindings::{
            SE_SIDM_FAGAN_BRADLEY, SE_SIDM_LAHIRI, SEFLG_NONUT, SEFLG_SWIEPH,
            swe_get_ayanamsa_ex_ut, swe_set_sid_mode_if_changed,
        };
        let _guard = ScopedSweStateGuard::reset_on_drop();
        let epochs = [
            2378496.5, // ~1800
            2435553.5, // Lahiri ICRC epoch 1956
            2451545.0, // J2000.0
            2461041.5, // 2026
            2524593.5, // ~2200
        ];
        for jd in epochs {
            unsafe {
                swe_set_sid_mode_if_changed(SE_SIDM_FAGAN_BRADLEY as i32, 0.0, 0.0);
            }
            let got = lahiri_ayanamsa_deg_for_jd(jd);
            let mut expected = 0.0f64;
            let mut serr = [0 as c_char; 256];
            unsafe {
                swe_set_sid_mode_if_changed(SE_SIDM_LAHIRI as i32, 0.0, 0.0);
                swe_get_ayanamsa_ex_ut(
                    jd,
                    (SEFLG_SWIEPH | SEFLG_NONUT) as i32,
                    &mut expected,
                    serr.as_mut_ptr(),
                );
            }
            let diff = laminar_one::geom::shortest_separation_deg(got, expected);
            assert!(
                diff <= 0.002,
                "Lahiri mismatch at jd={jd}: got={got}, expected={expected}, diff={diff}"
            );
        }
    }

    #[test]
    fn ashtottari_abhijit28_equal_quarter_shares_vs_equal27() {
        // Saturn block [253°20', 293°20'): U.Ashadha starts at 266°40' -> 1/4 = 0.25 (2.5y),
        // Abhijit starts at 276°40' -> 2/4 = 0.50 (5.0y), Shravana starts at 280°53'20" -> 3/4 = 0.75 (7.5y)
        let u_start = 266.0 + 40.0 / 60.0 + 1e-6;
        let abh_start = 276.0 + 40.0 / 60.0 + 1e-6;
        let shr_start = 280.0 + 53.0 / 60.0 + 20.0 / 3600.0 + 1e-6;

        let (l1, f1, _, _) = ashtottari_lord_index_with_profile(u_start, AshtottariProfile::Abhijit28);
        let (l2, f2, _, in_abh) = ashtottari_lord_index_with_profile(abh_start, AshtottariProfile::Abhijit28);
        let (l3, f3, _, _) = ashtottari_lord_index_with_profile(shr_start, AshtottariProfile::Abhijit28);
        assert_eq!((l1, l2, l3), (4, 4, 4));
        assert!(in_abh);
        assert!((f1 - 0.25).abs() < 1e-4, "U.Ashadha start must be 0.25, got {f1}");
        assert!((f2 - 0.50).abs() < 1e-4, "Abhijit start must be 0.50, got {f2}");
        assert!((f3 - 0.75).abs() < 1e-4, "Shravana start must be 0.75, got {f3}");

        // Equal27NoAbhijit uses uniform 40° block (266°40' - 253°20' = 13.333 / 40 = 0.3333)
        let (_, f_eq, _, _) = ashtottari_lord_index_with_profile(u_start, AshtottariProfile::Equal27NoAbhijit);
        assert!((f_eq - (1.0 / 3.0)).abs() < 1e-4);
    }
}
