//! Investigative multi-item Case Vault for PARABOLA.
//!
//! A Case (`PARABOLA_VAULT/cases/<id>/`) unifies multiple related charts
//! (natal, partner, event, transit, year-only), Markdown notes, saved
//! Zodiacal Releasing investigations, and attached media files, while
//! seamlessly reading legacy single-file/v2 `.toml` charts already in the vault.

use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};

use chrono::{Datelike, NaiveDate, Utc};
use laminar_one::bindings::{SE_GREG_CAL, swe_julday};
use laminar_one::sidereal::{SiderealConfig, SiderealPresetEntry};
use serde::{Deserialize, Serialize};
use toml::Value as TomlValue;

use crate::analysis::search_cities;
use crate::sparse::{SparseChartQuery, compute_sparse_chart, compute_sparse_chart_checked};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CaseChartRecord {
    pub id: String,
    pub label: String,
    pub role: String, // "natal" | "partner" | "event" | "transit" | "horary" | "year_profile"
    #[serde(default)]
    pub pronouns: Option<String>,
    pub date_precision: String, // "exact_date" | "year_month" | "year_only"
    pub year: i32,
    #[serde(default)]
    pub month: Option<u32>,
    #[serde(default)]
    pub day: Option<u32>,
    pub date_display: String,
    pub time_type: String, // "EXACT" | "SUNRISE" | "NOON" | "UNKNOWN"
    #[serde(default)]
    pub time_str: Option<String>,
    pub location_known: bool,
    #[serde(default)]
    pub location_name: Option<String>,
    #[serde(default)]
    pub timezone: Option<String>,
    #[serde(default)]
    pub lat: Option<f64>,
    #[serde(default)]
    pub lon: Option<f64>,
    #[serde(default = "default_hsys")]
    pub hsys: String,
    #[serde(default)]
    pub sidereal_ayanamsa: Option<i32>,
    /// The chart's own zodiac when it was chosen over the default: `"tropical"` or
    /// `"actual_sky"`. A sidereal chart has `sidereal_ayanamsa` instead.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub zodiac_mode: Option<String>,
    pub jd_ut: f64,
    pub jd_min: f64,
    pub jd_max: f64,
    pub has_houses: bool,
    pub created_utc: String,
    #[serde(default)]
    pub legacy_source: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sidereal_config: Option<SiderealConfig>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reproducibility_fingerprint: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub source_format: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub derived_from_chart_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub rodden_rating: Option<String>,
    #[serde(default = "default_subject_designation")]
    pub subject_designation: String, // "self" | "personal" | "client" | "event"
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub alerts_opt_in: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub contact_info: Option<crate::contacts::ChartContactInfo>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub calculation_profile_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub received_settings: Option<crate::ui_theme::DefaultChartSettings>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub settings_source_label: Option<String>,
    #[serde(default)]
    pub prefer_user_defaults: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub varga_division: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub varga_conventions: Option<crate::vedic::varga::VargaConventions>,
    #[serde(default)]
    pub is_encrypted: bool,
    #[serde(default)]
    pub is_locked: bool,
    /// Profile photo: an image in this case's media, with its spoken description.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub photo: Option<ChartPhoto>,
    /// Numerology lens (adjacent system, opt-in): numbers stored with the chart.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub numerology: Option<crate::numerology::NumerologyProfile>,
    /// Set only on charts a case shows through a [`ChartLink`]: the home case that
    /// stores the chart (and its photo). Never written to disk.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub linked_from_case_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub linked_from_case_title: Option<String>,
}

/// A chart attached to a case without being copied: it stays in its home case
/// (`case_id`), and edits made from any case change that one file.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartLink {
    pub case_id: String,
    pub chart_id: String,
}

/// A chart's profile photo. `media_id` names a `CaseMediaItem` of the same case,
/// so photos are backed up, synced and encrypted like the rest of the case media.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartPhoto {
    pub media_id: String,
    /// What a screen reader says for the photo; empty means "Photo of <label>".
    #[serde(default)]
    pub alt_text: String,
}

pub use crate::fsutil::resolve_vault_cases_dir;
pub(crate) use crate::fsutil::write_atomic;
use crate::serde_defaults::default_hsys;

fn default_subject_designation() -> String {
    "personal".to_string()
}

pub fn normalize_subject_designation(raw: Option<&str>, role: &str) -> String {
    match raw
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_ascii_lowercase)
        .as_deref()
    {
        Some("self") | Some("me") | Some("investigator") => "self".to_string(),
        Some("client") => "client".to_string(),
        Some("event") => "event".to_string(),
        Some("personal") => "personal".to_string(),
        _ => {
            if matches!(
                role.trim().to_ascii_lowercase().as_str(),
                "event" | "transit" | "horary"
            ) {
                "event".to_string()
            } else {
                "personal".to_string()
            }
        }
    }
}

pub(crate) fn vault_root_from_case_dir(case_dir: &Path) -> PathBuf {
    let cases_root = case_dir.parent().unwrap_or(case_dir);
    crate::vault_crypto::vault_root_from_cases_dir(cases_root)
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CaseChartInput {
    #[serde(default)]
    pub id: Option<String>,
    pub label: String,
    #[serde(default = "default_role")]
    pub role: String,
    #[serde(default)]
    pub pronouns: Option<String>,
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
    pub timezone: Option<String>,
    #[serde(default)]
    pub lat: Option<f64>,
    #[serde(default)]
    pub lon: Option<f64>,
    #[serde(default = "default_hsys")]
    pub hsys: String,
    #[serde(default)]
    pub sidereal_ayanamsa: Option<i32>,
    /// The chart's own zodiac when it was chosen over the default: `"tropical"` or
    /// `"actual_sky"`. A sidereal chart has `sidereal_ayanamsa` instead.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub zodiac_mode: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sidereal_config: Option<SiderealConfig>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub jd_ut_override: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub utc_offset_hours: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub source_format: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub derived_from_chart_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub rodden_rating: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub subject_designation: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub alerts_opt_in: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub contact_info: Option<crate::contacts::ChartContactInfo>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub calculation_profile_id: Option<String>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        with = "sparse_chart_settings_opt"
    )]
    pub received_settings: Option<crate::ui_theme::DefaultChartSettings>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub settings_source_label: Option<String>,
    #[serde(default, skip_serializing_if = "skip_none_or_false")]
    pub prefer_user_defaults: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub varga_division: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub varga_conventions: Option<crate::vedic::varga::VargaConventions>,
}

fn skip_none_or_false(v: &Option<bool>) -> bool {
    !matches!(v, Some(true))
}

mod sparse_chart_settings_opt {
    use crate::ui_theme::DefaultChartSettings;
    use serde::{Deserialize, Deserializer, Serialize, Serializer};
    use serde_json::Value as JsonValue;

    pub fn serialize<S>(
        value: &Option<DefaultChartSettings>,
        serializer: S,
    ) -> Result<S::Ok, S::Error>
    where
        S: Serializer,
    {
        match value {
            None => serializer.serialize_none(),
            Some(cfg) => {
                let def_val = serde_json::to_value(DefaultChartSettings::default())
                    .map_err(serde::ser::Error::custom)?;
                let cur_val = serde_json::to_value(cfg).map_err(serde::ser::Error::custom)?;
                let mut diff = serde_json::Map::new();
                if let (JsonValue::Object(def_map), JsonValue::Object(cur_map)) = (def_val, cur_val)
                {
                    for (k, v) in cur_map {
                        if def_map.get(&k) != Some(&v) {
                            diff.insert(k, v);
                        }
                    }
                }
                JsonValue::Object(diff).serialize(serializer)
            }
        }
    }

    pub fn deserialize<'de, D>(deserializer: D) -> Result<Option<DefaultChartSettings>, D::Error>
    where
        D: Deserializer<'de>,
    {
        Option::<DefaultChartSettings>::deserialize(deserializer)
    }
}

impl Default for CaseChartInput {
    fn default() -> Self {
        Self {
            zodiac_mode: None,
            id: None,
            label: "Untitled Chart".to_string(),
            role: default_role(),
            pronouns: None,
            year: 2000,
            month: Some(1),
            day: Some(1),
            time_type: default_time_type(),
            time_str: None,
            location_name: None,
            timezone: None,
            lat: None,
            lon: None,
            hsys: default_hsys(),
            sidereal_ayanamsa: None,
            sidereal_config: None,
            jd_ut_override: None,
            utc_offset_hours: None,
            source_format: None,
            derived_from_chart_id: None,
            rodden_rating: None,
            subject_designation: None,
            alerts_opt_in: None,
            contact_info: None,
            calculation_profile_id: None,
            received_settings: None,
            settings_source_label: None,
            prefer_user_defaults: None,
            varga_division: None,
            varga_conventions: None,
        }
    }
}

fn default_role() -> String {
    "natal".to_string()
}

fn default_time_type() -> String {
    "EXACT".to_string()
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CaseNote {
    pub id: String,
    pub title: String,
    pub content: String,
    #[serde(default)]
    pub linked_chart_id: Option<String>,
    #[serde(default)]
    pub pinned: bool,
    pub created_utc: String,
    pub updated_utc: String,
    #[serde(default)]
    pub is_encrypted: bool,
    #[serde(default)]
    pub is_locked: bool,
}

/// How two charts in a case are related; `Parent` means `from` is a parent of `to`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FamilyLinkKind {
    Parent,
    Partner,
    Sibling,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FamilyLink {
    pub from_chart_id: String,
    pub to_chart_id: String,
    pub kind: FamilyLinkKind,
}

/// A spreadsheet stored in the case (`sheets/<id>.toml`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CaseSheet {
    pub id: String,
    pub title: String,
    #[serde(default)]
    pub columns: Vec<String>,
    #[serde(default)]
    pub rows: Vec<Vec<String>>,
    pub created_utc: String,
    pub updated_utc: String,
    #[serde(default)]
    pub is_encrypted: bool,
    #[serde(default)]
    pub is_locked: bool,
    /// Where the rows come from when the sheet is connected to an outside feed.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub source: Option<SheetSource>,
}

/// A feed a sheet refreshes from. The app fetches it; the core only stores it.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SheetSource {
    pub url: String,
    /// "csv" | "rss" | "json"
    pub format: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_fetched_utc: Option<String>,
}

impl SheetSource {
    fn validate(&self) -> Result<(), String> {
        let u = self.url.trim();
        if !(u.starts_with("https://") || u.starts_with("http://")) || u.len() > 2048 || u.contains(char::is_whitespace) {
            return Err("A sheet's source must be an http(s) address".into());
        }
        if !["csv", "rss", "json"].contains(&self.format.as_str()) {
            return Err(format!("Unknown source format '{}': use csv, rss or json", self.format));
        }
        Ok(())
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SavedZrPage {
    pub id: String,
    pub title: String,
    pub chart_id: String,
    pub lot_index: u8,
    pub lot_name: String,
    pub span_years: f64,
    #[serde(default)]
    pub expanded_keys: Vec<String>,
    #[serde(default)]
    pub notes: String,
    pub created_utc: String,
    #[serde(default)]
    pub is_encrypted: bool,
    #[serde(default)]
    pub is_locked: bool,
}

pub const CALCULATION_FILE_EXTENSION: &str = "pcalc.json";

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SavedCalculationRecord {
    #[serde(default = "default_pcalc_format")]
    pub format: String,
    pub id: String,
    pub title: String,
    pub script_source: String,
    #[serde(default = "default_pscript_version")]
    pub language_version: String,
    pub created_utc: String,
    pub updated_utc: String,
    #[serde(default)]
    pub duration_ms: u64,
    #[serde(default)]
    pub steps_evaluated: usize,
    #[serde(default)]
    pub hit_count: usize,
    #[serde(default)]
    pub summary: String,
    #[serde(default)]
    pub config: crate::script_model::ScriptConfig,
    #[serde(default)]
    pub charts: Vec<crate::script_model::ScriptChartSummary>,
    #[serde(default)]
    pub sections: Vec<crate::script_model::ScriptOutputSection>,
    #[serde(default)]
    pub warnings: Vec<String>,
    #[serde(default)]
    pub notes: String,
    #[serde(default)]
    pub is_encrypted: bool,
    #[serde(default)]
    pub is_locked: bool,
}

fn default_pcalc_format() -> String {
    crate::script_model::SCRIPT_RESULT_FORMAT.to_string()
}

fn default_pscript_version() -> String {
    crate::script_model::SCRIPT_LANGUAGE_VERSION.to_string()
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CaseMediaItem {
    pub id: String,
    pub filename: String,
    pub rel_path: String,
    #[serde(default)]
    pub abs_path: String,
    pub media_kind: String, // "image" | "document" | "other"
    #[serde(default)]
    pub caption: String,
    pub size_bytes: u64,
    pub added_utc: String,
    #[serde(default)]
    pub is_encrypted: bool,
    #[serde(default)]
    pub is_locked: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CaseSummary {
    pub id: String,
    pub title: String,
    pub category: String,
    pub summary: String,
    pub tags: Vec<String>,
    pub chart_count: usize,
    pub note_count: usize,
    pub zr_count: usize,
    #[serde(default)]
    pub calculation_count: usize,
    pub media_count: usize,
    pub primary_date: String,
    pub primary_location: String,
    pub primary_chart: Option<CaseChartRecord>,
    pub updated_utc: String,
    #[serde(default)]
    pub is_encrypted: bool,
    #[serde(default)]
    pub is_locked: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct InvestigationCase {
    pub id: String,
    pub title: String,
    pub category: String,
    pub summary: String,
    pub tags: Vec<String>,
    #[serde(default)]
    pub subject_pronouns: Option<String>,
    #[serde(default)]
    pub primary_chart_id: Option<String>,
    pub charts: Vec<CaseChartRecord>,
    pub notes: Vec<CaseNote>,
    pub zr_pages: Vec<SavedZrPage>,
    #[serde(default)]
    pub calculations: Vec<SavedCalculationRecord>,
    pub media: Vec<CaseMediaItem>,
    #[serde(default)]
    pub sheets: Vec<CaseSheet>,
    #[serde(default)]
    pub family_links: Vec<FamilyLink>,
    /// Charts from other cases shown here (resolved ones only; see [`ChartLink`]).
    #[serde(default)]
    pub linked_charts: Vec<ChartLink>,
    pub created_utc: String,
    pub updated_utc: String,
    #[serde(default)]
    pub is_encrypted: bool,
    #[serde(default)]
    pub is_locked: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TrashEntry {
    pub trash_id: String,
    pub kind: String, // "case" | "chart" | "chart_revision" | "note" | "zr_page" | "media"
    pub case_id: String,
    pub case_title: String,
    pub item_id: String,
    pub item_label: String,
    pub deleted_utc: String,
    pub reason: String, // "deleted" | "overwritten"
    pub original_rel_path: String,
    #[serde(default)]
    pub extra_rel_paths: Vec<String>,
    pub size_bytes: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TrashRestoreResult {
    pub entry: TrashEntry,
    pub restored_case_id: String,
    pub restored_item_id: String,
    pub restored_path: String,
    pub renamed_due_to_conflict: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct CaseMetaFile {
    id: String,
    title: String,
    category: String,
    #[serde(default)]
    summary: String,
    #[serde(default)]
    tags: Vec<String>,
    #[serde(default)]
    subject_pronouns: Option<String>,
    #[serde(default)]
    primary_chart_id: Option<String>,
    created_utc: String,
    updated_utc: String,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    family_links: Vec<FamilyLink>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    linked_charts: Vec<ChartLink>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
struct MediaManifestFile {
    #[serde(default)]
    items: Vec<CaseMediaItem>,
    /// Highest media number ever issued, so a deleted item's id is never reused
    /// (a chart photo pointing at it must not start showing a different image).
    #[serde(default)]
    last_media_num: usize,
}

pub(crate) fn trash_dir_for_cases_dir(cases_dir: &Path) -> PathBuf {
    cases_dir
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .map(Path::to_path_buf)
        .unwrap_or_else(|| cases_dir.to_path_buf())
        .join("trash")
}

pub(crate) fn is_safe_segment(seg: &str) -> bool {
    !seg.is_empty()
        && !seg.contains('/')
        && !seg.contains('\\')
        && !seg.contains("..")
        && seg != "."
}

pub(crate) fn slugify_filename(raw: &str, fallback: &str) -> String {
    let mut out = String::new();
    let mut prev_us = false;
    for ch in raw.trim().chars() {
        if ch.is_ascii_alphanumeric() {
            out.push(ch.to_ascii_lowercase());
            prev_us = false;
        } else if !prev_us && !out.is_empty() {
            out.push('_');
            prev_us = true;
        }
    }
    let clean = out.trim_matches('_').to_string();
    if clean.is_empty() {
        fallback.to_string()
    } else {
        clean
    }
}

fn unique_folder_name(parent: &Path, desired: &str) -> String {
    let base = desired
        .trim()
        .replace(['/', '\\', ':', '*', '?', '"', '<', '>', '|'], "_");
    let base = if base.is_empty() || base == "." || base == ".." {
        "Untitled Case".to_string()
    } else {
        base
    };
    if !parent.join(&base).exists() {
        return base;
    }
    let mut n = 2usize;
    loop {
        let cand = format!("{base} ({n})");
        if !parent.join(&cand).exists() {
            return cand;
        }
        n += 1;
    }
}

fn unique_item_id_ext(dir: &Path, desired_raw: &str, fallback: &str, ext: &str) -> String {
    let base = slugify_filename(desired_raw, fallback);
    if !dir.join(format!("{base}.{ext}")).exists() {
        return base;
    }
    let mut n = 2usize;
    loop {
        let cand = format!("{base}_{n}");
        if !dir.join(format!("{cand}.{ext}")).exists() {
            return cand;
        }
        n += 1;
    }
}

fn unique_item_id(dir: &Path, desired_raw: &str, fallback: &str) -> String {
    unique_item_id_ext(dir, desired_raw, fallback, "toml")
}

fn now_iso() -> String {
    Utc::now().to_rfc3339()
}

fn normalize_category(raw: &str) -> String {
    match raw.trim().to_ascii_lowercase().as_str() {
        "person" | "natal" => "person".to_string(),
        "celebrity" | "celeb" | "public_figure" | "public figure" | "famous" => {
            "celebrity".to_string()
        }
        "relationship" | "synastry" | "couple" | "composite" => "relationship".to_string(),
        "election" | "electional" => "election".to_string(),
        "event" => "event".to_string(),
        "mundane" | "world" => "mundane".to_string(),
        "investigation" | "case" => "investigation".to_string(),
        "family" | "familytree" | "family tree" => "family".to_string(),
        other if !other.is_empty() => other.to_string(),
        _ => "person".to_string(),
    }
}

fn parse_legacy_date_ymd(raw: &str) -> Option<(i32, Option<u32>, Option<u32>)> {
    let t = raw.trim();
    if t.is_empty() {
        return None;
    }
    if let Ok(y) = t.parse::<i32>() {
        return Some((y, None, None));
    }
    // Try YYYY-MM
    if t.len() == 7 && t.as_bytes().get(4) == Some(&b'-') {
        if let (Ok(y), Ok(m)) = (t[0..4].parse::<i32>(), t[5..7].parse::<u32>()) {
            if (1..=12).contains(&m) {
                return Some((y, Some(m), None));
            }
        }
    }
    for fmt in [
        "%Y-%m-%d",
        "%B %d, %Y",
        "%B %e, %Y",
        "%b %d, %Y",
        "%b %e, %Y",
        "%m/%d/%Y",
    ] {
        if let Ok(d) = NaiveDate::parse_from_str(t, fmt) {
            return Some((d.year(), Some(d.month()), Some(d.day())));
        }
    }
    None
}

fn split_legacy_stem_and_version(filename: &str) -> (String, u32) {
    let base = filename.strip_suffix(".toml").unwrap_or(filename);
    if let Some(pos) = base.rfind("_v") {
        let suffix = &base[pos + 2..];
        if !suffix.is_empty() && suffix.chars().all(|c| c.is_ascii_digit()) {
            let ver: u32 = suffix.parse().unwrap_or(1);
            return (base[..pos].to_string(), ver);
        }
    }
    (base.to_string(), 0)
}

fn parse_legacy_chart_toml(
    vault_root: &Path,
    path: &Path,
    fallback_title: &str,
) -> Option<CaseChartRecord> {
    let bytes = crate::vault_crypto::read_vault_file_bytes(vault_root, path).ok()?;
    let text = String::from_utf8(bytes).ok()?;
    let val: TomlValue = toml::from_str(&text).ok()?;
    let tbl = val.as_table()?;
    let birth = tbl.get("birth")?.as_table()?;

    let chart_type = tbl
        .get("type")
        .and_then(|v| v.as_str())
        .unwrap_or("natal")
        .to_ascii_lowercase();
    let label = tbl
        .get("name")
        .or_else(|| tbl.get("source_subject"))
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(fallback_title)
        .to_string();
    let pronouns = tbl
        .get("pronouns")
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .map(str::to_string);

    let date_raw = birth.get("date").and_then(|v| v.as_str()).unwrap_or("");
    let (year, month, day) = parse_legacy_date_ymd(date_raw).unwrap_or((2000, Some(1), Some(1)));

    let time_raw = birth
        .get("time_raw")
        .or_else(|| birth.get("time"))
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let time_type_raw = birth
        .get("time_type")
        .and_then(|v| v.as_str())
        .unwrap_or_else(|| match time_raw.as_deref() {
            Some(s) if s.eq_ignore_ascii_case("unknown") => "UNKNOWN",
            Some(s) if s.eq_ignore_ascii_case("sunrise") => "SUNRISE",
            Some(s) if s.eq_ignore_ascii_case("noon") => "NOON",
            None => "UNKNOWN",
            _ => "EXACT",
        })
        .to_ascii_uppercase();

    let location_name = birth
        .get("location")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty() && *s != "Unknown Location")
        .map(str::to_string);
    let timezone = birth
        .get("timezone")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let lat = birth
        .get("lat")
        .and_then(|v| v.as_float().or_else(|| v.as_integer().map(|i| i as f64)));
    let lon = birth
        .get("lon")
        .and_then(|v| v.as_float().or_else(|| v.as_integer().map(|i| i as f64)));
    let stored_jd = birth
        .get("jd_ut")
        .and_then(|v| v.as_float().or_else(|| v.as_integer().map(|i| i as f64)));

    let fname = path
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("natal.toml");
    let (stem, _) = split_legacy_stem_and_version(fname);
    let id = slugify_filename(&stem, "natal");

    let query = SparseChartQuery {
        zodiac_mode: None,
        year,
        month,
        day,
        time_type: time_type_raw,
        time_str: time_raw.clone(),
        location_name: location_name.clone(),
        lat,
        lon,
        timezone: timezone.clone(),
        hsys: "W".to_string(),
        sidereal_ayanamsa: None,
        body_ids: vec![],
        sidereal_config: None,
    };
    let analyzed = compute_sparse_chart(&query);
    let final_jd = stored_jd.unwrap_or(analyzed.jd_ut);
    let (jd_min, jd_max) = if stored_jd.is_some() && analyzed.has_houses {
        (final_jd, final_jd)
    } else if stored_jd.is_some() && (analyzed.jd_max - analyzed.jd_min).abs() < 1e-6 {
        (final_jd, final_jd)
    } else {
        (analyzed.jd_min, analyzed.jd_max)
    };

    let has_houses = analyzed.has_houses
        || (stored_jd.is_some()
            && lat.is_some()
            && lon.is_some()
            && analyzed.time_type != "UNKNOWN");

    Some(CaseChartRecord {
        zodiac_mode: None,
        id,
        label,
        role: if chart_type == "event" {
            "event".to_string()
        } else {
            "natal".to_string()
        },
        pronouns,
        date_precision: analyzed.date_precision,
        year,
        month,
        day,
        date_display: analyzed.date_display,
        time_type: analyzed.time_type,
        time_str: time_raw,
        location_known: analyzed.has_location,
        location_name: if analyzed.has_location {
            Some(analyzed.location_name)
        } else {
            location_name
        },
        timezone: if analyzed.timezone.is_empty() {
            timezone
        } else {
            Some(analyzed.timezone)
        },
        lat: analyzed.lat.or(lat),
        lon: analyzed.lon.or(lon),
        hsys: "W".to_string(),
        sidereal_ayanamsa: None,
        jd_ut: final_jd,
        jd_min,
        jd_max,
        has_houses,
        created_utc: now_iso(),
        legacy_source: Some(fname.to_string()),
        sidereal_config: None,
        reproducibility_fingerprint: None,
        source_format: None,
        derived_from_chart_id: None,
        rodden_rating: None,
        subject_designation: default_subject_designation(),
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
    })
}

fn locked_label_hint(
    manifest: &crate::vault_crypto::VaultSecurityManifest,
    scope_kind: &str,
    case_id: &str,
    item_id: Option<&str>,
    fallback: &str,
) -> String {
    let sk = crate::vault_crypto::make_scope_key(scope_kind, case_id, item_id);
    manifest
        .protected_items
        .iter()
        .find(|p| p.scope_key == sk)
        .and_then(|p| p.label_hint.as_deref())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(fallback)
        .to_string()
}

fn redacted_locked_chart(id: &str, label: String) -> CaseChartRecord {
    CaseChartRecord {
        zodiac_mode: None,
        id: id.to_string(),
        label,
        role: "locked".to_string(),
        pronouns: None,
        date_precision: "locked".to_string(),
        year: 0,
        month: None,
        day: None,
        date_display: "Locked".to_string(),
        time_type: "UNKNOWN".to_string(),
        time_str: None,
        location_known: false,
        location_name: None,
        timezone: None,
        lat: None,
        lon: None,
        hsys: default_hsys(),
        sidereal_ayanamsa: None,
        jd_ut: 0.0,
        jd_min: 0.0,
        jd_max: 0.0,
        has_houses: false,
        created_utc: String::new(),
        legacy_source: None,
        sidereal_config: None,
        reproducibility_fingerprint: None,
        source_format: None,
        derived_from_chart_id: None,
        rodden_rating: None,
        subject_designation: default_subject_designation(),
        alerts_opt_in: None,
        contact_info: None,
        calculation_profile_id: None,
        received_settings: None,
        settings_source_label: None,
        prefer_user_defaults: false,
        varga_division: None,
        varga_conventions: None,
        is_encrypted: true,
        is_locked: true,
        photo: None,
        numerology: None,
        linked_from_case_id: None,
        linked_from_case_title: None,
    }
}

fn load_case_items_dir<T>(
    dir: &Path,
    vault_root: &Path,
    manifest: &crate::vault_crypto::VaultSecurityManifest,
    scope_kind: &str,
    case_id: &str,
    suffix: &str,
    mut on_ok: impl FnMut(Vec<u8>, &str) -> Option<T>,
    locked_fallback: &'static str,
    mut on_locked: impl FnMut(String, String) -> T,
) -> Vec<T> {
    let mut out = Vec::new();
    let Ok(entries) = fs::read_dir(dir) else {
        return out;
    };
    for entry in entries.flatten() {
        let p = entry.path();
        let Some(fname) = p.file_name().and_then(|s| s.to_str()) else {
            continue;
        };
        let Some(stem) = fname.strip_suffix(suffix) else {
            continue;
        };
        match crate::vault_crypto::read_vault_file_bytes(vault_root, &p) {
            Ok(bytes) => {
                if let Some(item) = on_ok(bytes, stem) {
                    out.push(item);
                }
            }
            Err(crate::vault_crypto::VaultIoError::Locked { .. }) => {
                let lbl =
                    locked_label_hint(manifest, scope_kind, case_id, Some(stem), locked_fallback);
                out.push(on_locked(stem.to_string(), lbl));
            }
            Err(crate::vault_crypto::VaultIoError::Io(_)) => {}
        }
    }
    out
}

fn load_investigation_case_from_dir(case_dir: &Path) -> Option<InvestigationCase> {
    if !case_dir.is_dir() {
        return None;
    }
    let dir_name = case_dir.file_name()?.to_str()?.to_string();
    let vault_root = vault_root_from_case_dir(case_dir);
    let manifest = crate::vault_crypto::load_security_manifest_in_root(&vault_root);
    let (case_enc, case_locked) =
        crate::vault_crypto::is_item_locked_in_root(&vault_root, "case", &dir_name, None);

    // 1. Metadata (`case.toml` if present)
    let meta_path = case_dir.join("case.toml");
    let meta_opt: Option<CaseMetaFile> = if meta_path.is_file() {
        match crate::vault_crypto::read_vault_file_bytes(&vault_root, &meta_path) {
            Ok(bytes) => String::from_utf8(bytes)
                .ok()
                .and_then(|s| toml::from_str(&s).ok()),
            Err(crate::vault_crypto::VaultIoError::Locked { .. }) => {
                return Some(InvestigationCase {
                    id: dir_name.clone(),
                    title: locked_label_hint(&manifest, "case", &dir_name, None, "Locked Case"),
                    category: "locked".to_string(),
                    summary: "Encrypted — unlock to view case details".to_string(),
                    tags: Vec::new(),
                    subject_pronouns: None,
                    primary_chart_id: None,
                    charts: Vec::new(),
                    notes: Vec::new(),
                    zr_pages: Vec::new(),
                    calculations: Vec::new(),
                    media: Vec::new(),
                    sheets: Vec::new(),
                    family_links: Vec::new(),
                    linked_charts: Vec::new(),
                    created_utc: String::new(),
                    updated_utc: String::new(),
                    is_encrypted: true,
                    is_locked: true,
                });
            }
            Err(crate::vault_crypto::VaultIoError::Io(_)) => None,
        }
    } else {
        None
    };

    // 2. Structured charts (`charts/*.toml`)
    let mut charts_map: BTreeMap<String, CaseChartRecord> = load_case_items_dir(
        &case_dir.join("charts"),
        &vault_root,
        &manifest,
        "chart",
        &dir_name,
        ".toml",
        |bytes, _| {
            let s = String::from_utf8(bytes).ok()?;
            let mut rec = toml::from_str::<CaseChartRecord>(&s).ok()?;
            let (c_enc, c_locked) = crate::vault_crypto::is_item_locked_in_root(
                &vault_root,
                "chart",
                &dir_name,
                Some(&rec.id),
            );
            rec.subject_designation =
                normalize_subject_designation(Some(&rec.subject_designation), &rec.role);
            rec.is_encrypted = c_enc;
            rec.is_locked = c_locked;
            Some(rec)
        },
        "Locked Chart",
        |stem, lbl| redacted_locked_chart(&stem, lbl),
    )
    .into_iter()
    .map(|rec| (rec.id.clone(), rec))
    .collect();

    // 3. Legacy root-level `*.toml` charts (`natal_v2.toml`, `*.event_v2.toml`, etc.)
    let mut legacy_best: BTreeMap<String, (u32, PathBuf)> = BTreeMap::new();
    if let Ok(entries) = fs::read_dir(case_dir) {
        for entry in entries.flatten() {
            let p = entry.path();
            if !p.is_file() || p.extension().and_then(|s| s.to_str()) != Some("toml") {
                continue;
            }
            let Some(fname) = p.file_name().and_then(|s| s.to_str()) else {
                continue;
            };
            if fname == "case.toml" || fname == "media.toml" {
                continue;
            }
            let (stem, ver) = split_legacy_stem_and_version(fname);
            match legacy_best.get(&stem) {
                Some((prev_ver, _)) if *prev_ver > ver => {}
                _ => {
                    legacy_best.insert(stem, (ver, p));
                }
            }
        }
    }
    for (_, (_, path)) in legacy_best {
        if let Some(mut rec) = parse_legacy_chart_toml(&vault_root, &path, &dir_name) {
            let (c_enc, c_locked) = crate::vault_crypto::is_item_locked_in_root(
                &vault_root,
                "chart",
                &dir_name,
                Some(&rec.id),
            );
            rec.is_encrypted = c_enc;
            rec.is_locked = c_locked;
            charts_map.entry(rec.id.clone()).or_insert(rec);
        }
    }

    let mut charts: Vec<CaseChartRecord> = charts_map.into_values().collect();
    // Linked charts read through to their home case; a dangling or clashing link is skipped.
    let mut linked_charts = Vec::new();
    for link in meta_opt.iter().flat_map(|m| &m.linked_charts) {
        if link.case_id == dir_name || charts.iter().any(|c| c.id == link.chart_id) {
            continue;
        }
        if let Some(rec) = load_linked_chart(case_dir.parent()?, &vault_root, &manifest, link) {
            charts.push(rec);
            linked_charts.push(link.clone());
        }
    }
    charts.sort_by(|a, b| {
        let rank = |r: &str| match r {
            "natal" => 0,
            "partner" => 1,
            "event" => 2,
            _ => 3,
        };
        rank(&a.role).cmp(&rank(&b.role)).then_with(|| {
            a.jd_ut
                .partial_cmp(&b.jd_ut)
                .unwrap_or(std::cmp::Ordering::Equal)
        })
    });

    // If neither `case.toml` nor any charts/notes/media exist, still skip empty non-case dirs.
    let notes_dir = case_dir.join("notes");
    let zr_dir = case_dir.join("zr");
    let calculations_dir = case_dir.join("calculations");
    let media_dir = case_dir.join("media");
    let sheets_dir = case_dir.join("sheets");
    let has_extra = notes_dir.is_dir()
        || zr_dir.is_dir()
        || calculations_dir.is_dir()
        || media_dir.is_dir()
        || sheets_dir.is_dir();
    let family_links = meta_opt.as_ref().map(|m| m.family_links.clone()).unwrap_or_default();
    let mut sheets = load_case_items_dir(
        &sheets_dir,
        &vault_root,
        &manifest,
        "sheet",
        &dir_name,
        ".toml",
        |bytes, _| {
            let s = String::from_utf8(bytes).ok()?;
            let mut sh = toml::from_str::<CaseSheet>(&s).ok()?;
            let (enc, locked) =
                crate::vault_crypto::is_item_locked_in_root(&vault_root, "sheet", &dir_name, Some(&sh.id));
            sh.is_encrypted = enc;
            sh.is_locked = locked;
            Some(sh)
        },
        "Locked Sheet",
        |stem, title| CaseSheet {
            id: stem,
            title,
            columns: Vec::new(),
            rows: Vec::new(),
            created_utc: String::new(),
            updated_utc: String::new(),
            is_encrypted: true,
            is_locked: true,
            source: None,
        },
    );
    sheets.sort_by(|a, b| b.updated_utc.cmp(&a.updated_utc));
    if meta_opt.is_none() && charts.is_empty() && !has_extra {
        return None;
    }

    // 4. Notes
    let mut notes = load_case_items_dir(
        &notes_dir,
        &vault_root,
        &manifest,
        "note",
        &dir_name,
        ".toml",
        |bytes, _| {
            let s = String::from_utf8(bytes).ok()?;
            let mut n = toml::from_str::<CaseNote>(&s).ok()?;
            let (n_enc, n_locked) = crate::vault_crypto::is_item_locked_in_root(
                &vault_root,
                "note",
                &dir_name,
                Some(&n.id),
            );
            n.is_encrypted = n_enc;
            n.is_locked = n_locked;
            Some(n)
        },
        "Locked Note",
        |stem, title| CaseNote {
            id: stem,
            title,
            content: String::new(),
            linked_chart_id: None,
            pinned: false,
            created_utc: String::new(),
            updated_utc: String::new(),
            is_encrypted: true,
            is_locked: true,
        },
    );
    notes.sort_by(|a, b| {
        b.pinned
            .cmp(&a.pinned)
            .then_with(|| b.updated_utc.cmp(&a.updated_utc))
    });

    // 5. Saved ZR Pages
    let mut zr_pages = load_case_items_dir(
        &zr_dir,
        &vault_root,
        &manifest,
        "zr_page",
        &dir_name,
        ".toml",
        |bytes, _| {
            let s = String::from_utf8(bytes).ok()?;
            let mut z = toml::from_str::<SavedZrPage>(&s).ok()?;
            let (z_enc, z_locked) = crate::vault_crypto::is_item_locked_in_root(
                &vault_root,
                "zr_page",
                &dir_name,
                Some(&z.id),
            );
            z.is_encrypted = z_enc;
            z.is_locked = z_locked;
            Some(z)
        },
        "Locked ZR Page",
        |stem, title| SavedZrPage {
            id: stem,
            title,
            chart_id: String::new(),
            lot_index: 0,
            lot_name: "Locked".to_string(),
            span_years: 0.0,
            expanded_keys: Vec::new(),
            notes: String::new(),
            created_utc: String::new(),
            is_encrypted: true,
            is_locked: true,
        },
    );
    zr_pages.sort_by(|a, b| b.created_utc.cmp(&a.created_utc));

    // 5b. Custom `.pcalc.json` script calculations
    let mut calculations = load_case_items_dir(
        &calculations_dir,
        &vault_root,
        &manifest,
        "calculation",
        &dir_name,
        ".pcalc.json",
        |bytes, stem| {
            let mut rec = serde_json::from_slice::<SavedCalculationRecord>(&bytes).ok()?;
            if rec.id.is_empty() {
                rec.id = stem.to_string();
            }
            let (c_enc, c_locked) = crate::vault_crypto::is_item_locked_in_root(
                &vault_root,
                "calculation",
                &dir_name,
                Some(&rec.id),
            );
            rec.is_encrypted = c_enc;
            rec.is_locked = c_locked;
            Some(rec)
        },
        "Locked Calculation (.pcalc.json)",
        |stem, title| SavedCalculationRecord {
            format: crate::script_model::SCRIPT_RESULT_FORMAT.to_string(),
            id: stem,
            title,
            script_source: String::new(),
            language_version: crate::script_model::SCRIPT_LANGUAGE_VERSION.to_string(),
            created_utc: String::new(),
            updated_utc: String::new(),
            duration_ms: 0,
            steps_evaluated: 0,
            hit_count: 0,
            summary: "Encrypted — unlock to view calculation results".to_string(),
            config: crate::script_model::ScriptConfig::default(),
            charts: Vec::new(),
            sections: Vec::new(),
            warnings: Vec::new(),
            notes: String::new(),
            is_encrypted: true,
            is_locked: true,
        },
    );
    calculations.sort_by(|a, b| b.updated_utc.cmp(&a.updated_utc));

    // 6. Media items
    let manifest_path = media_dir.join("manifest.toml");
    let mut media: Vec<CaseMediaItem> =
        crate::vault_crypto::read_vault_file_bytes(&vault_root, &manifest_path)
            .ok()
            .and_then(|b| String::from_utf8(b).ok())
            .and_then(|s| toml::from_str::<MediaManifestFile>(&s).ok())
            .map(|m| m.items)
            .unwrap_or_default();
    for item in &mut media {
        item.abs_path = case_dir.join(&item.rel_path).to_string_lossy().to_string();
        let fname = Path::new(&item.rel_path)
            .file_name()
            .and_then(|s| s.to_str());
        let (by_name_enc, by_name_locked) = fname
            .map(|f| {
                crate::vault_crypto::is_item_locked_in_root(
                    &vault_root,
                    "media",
                    &dir_name,
                    Some(f),
                )
            })
            .unwrap_or((false, false));
        let (by_id_enc, by_id_locked) = crate::vault_crypto::is_item_locked_in_root(
            &vault_root,
            "media",
            &dir_name,
            Some(&item.id),
        );
        item.is_encrypted = by_name_enc || by_id_enc;
        item.is_locked = by_name_locked || by_id_locked;
    }

    let meta_id = meta_opt
        .as_ref()
        .map(|m| m.id.trim())
        .filter(|id| !id.is_empty())
        .map(str::to_string);
    let (
        title,
        category,
        summary,
        tags,
        subject_pronouns,
        primary_chart_id,
        created_utc,
        updated_utc,
    ) = if let Some(m) = meta_opt {
        (
            m.title,
            normalize_category(&m.category),
            m.summary,
            m.tags,
            m.subject_pronouns,
            m.primary_chart_id,
            m.created_utc,
            m.updated_utc,
        )
    } else {
        let inferred_title = charts
            .iter()
            .find(|c| c.role == "natal")
            .map(|c| c.label.clone())
            .unwrap_or_else(|| dir_name.clone());
        let inferred_cat = if !charts.is_empty() && charts.iter().all(|c| c.role == "event") {
            "event".to_string()
        } else if charts
            .iter()
            .filter(|c| c.role == "natal" || c.role == "partner")
            .count()
            >= 2
        {
            "relationship".to_string()
        } else {
            "person".to_string()
        };
        let inferred_pronouns = charts.first().and_then(|c| c.pronouns.clone());
        let primary_id = charts.first().map(|c| c.id.clone());
        (
            inferred_title,
            inferred_cat,
            String::new(),
            Vec::new(),
            inferred_pronouns,
            primary_id,
            now_iso(),
            now_iso(),
        )
    };

    Some(InvestigationCase {
        // Preserve the on-disk case id from metadata: on case-insensitive
        // filesystems a lookup by a differently-cased alias still finds the
        // directory, but its canonical id must come from case.toml.
        id: meta_id.unwrap_or(dir_name),
        title,
        category,
        summary,
        tags,
        subject_pronouns,
        primary_chart_id,
        charts,
        notes,
        zr_pages,
        calculations,
        media,
        sheets,
        family_links,
        linked_charts,
        created_utc,
        updated_utc,
        is_encrypted: case_enc,
        is_locked: case_locked,
    })
}

fn linked_chart_path(cases_root: &Path, link: &ChartLink) -> Option<PathBuf> {
    (is_safe_segment(&link.case_id) && is_safe_segment(&link.chart_id)).then(|| {
        cases_root
            .join(&link.case_id)
            .join("charts")
            .join(format!("{}.toml", link.chart_id))
    })
}

/// The `case.toml` of a case, or `None` when missing, unreadable or locked.
fn read_case_meta_file(cases_root: &Path, case_id: &str) -> Option<CaseMetaFile> {
    if !is_safe_segment(case_id) {
        return None;
    }
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
    let bytes = crate::vault_crypto::read_vault_file_bytes(
        &vault_root,
        &cases_root.join(case_id).join("case.toml"),
    )
    .ok()?;
    toml::from_str(&String::from_utf8(bytes).ok()?).ok()
}

/// Reads a linked chart from its home case, honouring that case's locks: a locked
/// home chart (or case) comes back redacted, exactly as it shows at home.
fn load_linked_chart(
    cases_root: &Path,
    vault_root: &Path,
    manifest: &crate::vault_crypto::VaultSecurityManifest,
    link: &ChartLink,
) -> Option<CaseChartRecord> {
    let path = linked_chart_path(cases_root, link)?;
    if !path.is_file() {
        return None;
    }
    let (home, id) = (link.case_id.as_str(), link.chart_id.as_str());
    let mut rec = match crate::vault_crypto::read_vault_file_bytes(vault_root, &path) {
        Ok(bytes) => {
            let mut rec: CaseChartRecord = toml::from_str(&String::from_utf8(bytes).ok()?).ok()?;
            rec.id = id.to_string();
            rec.subject_designation =
                normalize_subject_designation(Some(&rec.subject_designation), &rec.role);
            let (enc, locked) =
                crate::vault_crypto::is_item_locked_in_root(vault_root, "chart", home, Some(id));
            rec.is_encrypted = enc;
            rec.is_locked = locked;
            rec
        }
        Err(crate::vault_crypto::VaultIoError::Locked { .. }) => redacted_locked_chart(
            id,
            locked_label_hint(manifest, "chart", home, Some(id), "Locked Chart"),
        ),
        Err(crate::vault_crypto::VaultIoError::Io(_)) => return None,
    };
    rec.linked_from_case_title = Some(
        read_case_meta_file(cases_root, home)
            .map(|m| m.title)
            .unwrap_or_else(|| locked_label_hint(manifest, "case", home, None, "Locked Case")),
    );
    rec.linked_from_case_id = Some(home.to_string());
    Some(rec)
}

/// The home case of `chart_id` when `case_id` only shows it through a link.
fn linked_home_case(cases_root: &Path, case_id: &str, chart_id: &str) -> Option<String> {
    if !is_safe_segment(case_id)
        || cases_root.join(case_id).join("charts").join(format!("{chart_id}.toml")).is_file()
    {
        return None;
    }
    read_case_meta_file(cases_root, case_id)?
        .linked_charts
        .into_iter()
        .find(|l| l.chart_id == chart_id)
        .map(|l| l.case_id)
}

/// After an edit made on a linked chart's home case, reloads the linking case
/// (the caller keeps its own case on screen).
fn reload_linking_case(
    edited_home: Result<InvestigationCase, String>,
    cases_root: &Path,
    case_id: &str,
) -> Result<InvestigationCase, String> {
    edited_home?;
    get_case_in_dir(cases_root, case_id).ok_or_else(|| format!("Case '{case_id}' not found"))
}

fn summarize_case(c: InvestigationCase) -> CaseSummary {
    let primary_chart = c
        .primary_chart_id
        .as_ref()
        .and_then(|pid| c.charts.iter().find(|ch| &ch.id == pid))
        .cloned()
        .or_else(|| c.charts.first().cloned());

    let primary_date = primary_chart
        .as_ref()
        .map(|ch| ch.date_display.clone())
        .unwrap_or_default();
    let primary_location = primary_chart
        .as_ref()
        .and_then(|ch| ch.location_name.clone())
        .unwrap_or_else(|| "No Location".to_string());

    CaseSummary {
        id: c.id,
        title: c.title,
        category: c.category,
        summary: c.summary,
        tags: c.tags,
        chart_count: c.charts.len(),
        note_count: c.notes.len(),
        zr_count: c.zr_pages.len(),
        calculation_count: c.calculations.len(),
        media_count: c.media.len(),
        primary_date,
        primary_location,
        primary_chart,
        updated_utc: c.updated_utc,
        is_encrypted: c.is_encrypted,
        is_locked: c.is_locked,
    }
}

macro_rules! forward_cases_dir {
    ($( pub fn $fn_name:ident ( $( $arg:ident : $ty:ty ),* $(,)? ) -> $ret:ty => $inner:ident ; )*) => {
        $(
            pub fn $fn_name($( $arg: $ty ),*) -> $ret {
                $inner(&resolve_vault_cases_dir(), $( $arg ),*)
            }
        )*
    };
}

pub fn list_cases() -> Vec<CaseSummary> {
    let dir = resolve_vault_cases_dir();
    let fresh = !dir.exists();
    let _ = fs::create_dir_all(&dir);
    // A fresh vault starts with a worked example. Only here, once: deleting it is final.
    if fresh && std::env::var_os("PARABOLA_NO_EXAMPLE_CASE").is_none() {
        if let Err(e) = seed_example_case_in_dir(&dir) {
            eprintln!("PARABOLA: could not add the example case: {e}");
        }
    }
    list_cases_in_dir(&dir)
}

#[derive(Deserialize)]
struct ExampleCase {
    title: String,
    category: String,
    summary: String,
    tags: Vec<String>,
    pronouns: Option<String>,
    charts: Vec<CaseChartInput>,
    notes: Vec<ExampleNote>,
}

#[derive(Deserialize)]
struct ExampleNote {
    title: String,
    content: String,
    #[serde(default)]
    pinned: bool,
}

/// Adds the example case (assets/example_vault/ada_lovelace.json) to `cases_root`.
pub(crate) fn seed_example_case_in_dir(cases_root: &Path) -> Result<InvestigationCase, String> {
    let ex: ExampleCase = serde_json::from_str(include_str!(
        "../../../assets/example_vault/ada_lovelace.json"
    ))
    .map_err(|e| format!("example case data: {e}"))?;
    let mut charts = ex.charts.into_iter();
    let mut case = create_case_in_dir(
        cases_root,
        &ex.title,
        &ex.category,
        &ex.summary,
        ex.tags,
        ex.pronouns,
        charts.next(),
    )?;
    for chart in charts {
        case = upsert_case_chart_in_dir(cases_root, &case.id, chart)?;
    }
    for note in ex.notes {
        case = upsert_case_note_in_dir(
            cases_root,
            &case.id,
            None,
            &note.title,
            &note.content,
            None,
            note.pinned,
        )?;
    }
    Ok(case)
}

forward_cases_dir! {
    pub fn get_case(case_id: &str) -> Option<InvestigationCase> => get_case_in_dir;
    pub fn restore_trash_item(trash_id: &str) -> Result<TrashRestoreResult, String> => restore_trash_item_in_cases_dir;
    pub fn purge_trash_item(trash_id: &str) -> Result<(), String> => purge_trash_item_in_cases_dir;
    pub fn empty_trash() -> Result<usize, String> => empty_trash_in_cases_dir;
    pub fn update_chart_metadata(
        case_id: &str,
        chart_id: &str,
        subject_designation: Option<&str>,
        alerts_opt_in: Option<Option<bool>>,
        contact_info: Option<Option<crate::contacts::ChartContactInfo>>,
        prefer_user_defaults: Option<bool>,
    ) -> Result<InvestigationCase, String> => update_chart_metadata_in_dir;
    pub fn set_chart_varga(
        case_id: &str,
        chart_id: &str,
        varga_division: &str,
        varga_conventions: Option<&crate::vedic::varga::VargaConventions>,
    ) -> Result<InvestigationCase, String> => set_chart_varga_in_dir;
}

pub fn list_cases_in_dir(root: &Path) -> Vec<CaseSummary> {
    let Ok(entries) = fs::read_dir(root) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    for entry in entries.flatten() {
        let p = entry.path();
        if let Some(c) = load_investigation_case_from_dir(&p) {
            out.push(summarize_case(c));
        }
    }
    out.sort_by(|a, b| a.title.to_lowercase().cmp(&b.title.to_lowercase()));
    out
}

pub fn get_case_in_dir(root: &Path, case_id: &str) -> Option<InvestigationCase> {
    if !is_safe_segment(case_id) {
        return None;
    }
    let dir = root.join(case_id);
    load_investigation_case_from_dir(&dir)
}

fn ensure_case_meta(
    case_dir: &Path,
    existing: Option<&InvestigationCase>,
) -> Result<CaseMetaFile, String> {
    let vault_root = vault_root_from_case_dir(case_dir);
    let meta_path = case_dir.join("case.toml");
    if meta_path.is_file() {
        match crate::vault_crypto::read_vault_file_bytes(&vault_root, &meta_path) {
            Ok(bytes) => {
                if let Ok(s) = String::from_utf8(bytes)
                    && let Ok(m) = toml::from_str::<CaseMetaFile>(&s)
                {
                    return Ok(m);
                }
            }
            Err(crate::vault_crypto::VaultIoError::Locked { .. }) => {
                return Err("Case is locked; unlock before modifying".to_string());
            }
            Err(crate::vault_crypto::VaultIoError::Io(_)) => {}
        }
    }
    let dir_name = case_dir
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("case")
        .to_string();
    let now = now_iso();
    let meta = if let Some(c) = existing {
        CaseMetaFile {
            id: c.id.clone(),
            title: c.title.clone(),
            category: c.category.clone(),
            summary: c.summary.clone(),
            tags: c.tags.clone(),
            subject_pronouns: c.subject_pronouns.clone(),
            primary_chart_id: c.primary_chart_id.clone(),
            created_utc: c.created_utc.clone(),
            updated_utc: now,
            family_links: c.family_links.clone(),
            linked_charts: c.linked_charts.clone(),
        }
    } else {
        CaseMetaFile {
            id: dir_name.clone(),
            title: dir_name,
            category: "person".to_string(),
            summary: String::new(),
            tags: Vec::new(),
            subject_pronouns: None,
            primary_chart_id: None,
            created_utc: now.clone(),
            updated_utc: now,
            family_links: Vec::new(),
            linked_charts: Vec::new(),
        }
    };
    let txt = toml::to_string_pretty(&meta).map_err(|e| e.to_string())?;
    crate::vault_crypto::write_vault_file_bytes(&vault_root, &meta_path, txt.as_bytes())?;
    Ok(meta)
}

fn save_chart_record_toml(path: &Path, rec: &CaseChartRecord) -> Result<(), String> {
    let val = TomlValue::try_from(rec).map_err(|e| e.to_string())?;
    let txt = toml::to_string_pretty(&val).map_err(|e| e.to_string())?;
    let case_dir = path.parent().and_then(|p| p.parent()).unwrap_or(path);
    let vault_root = vault_root_from_case_dir(case_dir);
    crate::vault_crypto::write_vault_file_bytes(&vault_root, path, txt.as_bytes())
}

fn parse_clock_hours_hms(raw: &str) -> Option<f64> {
    let upper = raw.trim().to_ascii_uppercase();
    if upper.is_empty() {
        return None;
    }
    let is_pm = upper.ends_with("PM");
    let is_am = upper.ends_with("AM");
    let core = upper.trim_end_matches("AM").trim_end_matches("PM").trim();
    let parts: Vec<&str> = core.split(':').collect();
    if parts.len() < 2 {
        return None;
    }
    let mut h: f64 = parts[0].trim().parse().ok()?;
    let m: f64 = parts[1].trim().parse().ok()?;
    let s: f64 = parts
        .get(2)
        .and_then(|p| p.trim().parse().ok())
        .unwrap_or(0.0);
    if !h.is_finite() || !m.is_finite() || !s.is_finite() {
        return None;
    }
    if is_pm && h < 12.0 {
        h += 12.0;
    } else if is_am && (h - 12.0).abs() < 1e-6 {
        h = 0.0;
    }
    Some(h + m / 60.0 + s / 3600.0)
}

pub fn build_chart_record(charts_dir: &Path, input: CaseChartInput) -> Result<CaseChartRecord, String> {
    let sidereal_ayanamsa = input.sidereal_ayanamsa.or_else(|| {
        input
            .sidereal_config
            .as_ref()
            .map(|c| c.ayanamsha.preset_id())
    });
    let q = SparseChartQuery {
        zodiac_mode: None,
        year: input.year,
        month: input.month,
        day: input.day,
        time_type: input.time_type.clone(),
        time_str: input.time_str.clone(),
        location_name: input.location_name.clone(),
        lat: input.lat,
        lon: input.lon,
        timezone: input.timezone.clone(),
        hsys: input.hsys.clone(),
        sidereal_ayanamsa,
        body_ids: vec![],
        sidereal_config: input.sidereal_config.clone(),
    };
    let analyzed = compute_sparse_chart_checked(&q)?;

    // Enrich location string via city search if coordinates were missing
    let mut loc_name = input
        .location_name
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && *s != "Unknown Location")
        .map(str::to_string);
    if loc_name.is_none() && analyzed.has_location {
        loc_name = Some(analyzed.location_name.clone());
    } else if loc_name.is_some() && !analyzed.has_location {
        if let Some(c) = search_cities(loc_name.as_deref().unwrap_or(""), 1)
            .into_iter()
            .next()
        {
            loc_name = Some(format!("{}, {}", c.name, c.country));
        }
    }

    let id = match input.id.as_deref().filter(|s| is_safe_segment(s)) {
        Some(existing) => existing.to_string(),
        None => unique_item_id(charts_dir, &input.label, "chart"),
    };

    let (jd_ut, jd_min, jd_max, has_houses) = if let Some(jd) =
        input.jd_ut_override.filter(|v| v.is_finite() && *v > 0.0)
    {
        let (jmin, jmax) = if analyzed.time_type == "UNKNOWN" {
            (analyzed.jd_min, analyzed.jd_max)
        } else {
            (jd, jd)
        };
        let hh = analyzed.has_houses
            || (analyzed.lat.is_some()
                && analyzed.lon.is_some()
                && analyzed.time_type != "UNKNOWN");
        (jd, jmin, jmax, hh)
    } else if let (Some(off_h), Some(m), Some(d)) = (
        input.utc_offset_hours.filter(|v| v.is_finite()),
        analyzed.month,
        analyzed.day,
    ) {
        if analyzed.time_type == "EXACT" {
            if let Some(loc_h) = input.time_str.as_deref().and_then(parse_clock_hours_hms) {
                let ut_h = loc_h - off_h;
                let jd = unsafe {
                    swe_julday(analyzed.year, m as i32, d as i32, ut_h, SE_GREG_CAL as i32)
                };
                let hh = analyzed.has_houses || (analyzed.lat.is_some() && analyzed.lon.is_some());
                (jd, jd, jd, hh)
            } else {
                (
                    analyzed.jd_ut,
                    analyzed.jd_min,
                    analyzed.jd_max,
                    analyzed.has_houses,
                )
            }
        } else {
            (
                analyzed.jd_ut,
                analyzed.jd_min,
                analyzed.jd_max,
                analyzed.has_houses,
            )
        }
    } else {
        (
            analyzed.jd_ut,
            analyzed.jd_min,
            analyzed.jd_max,
            analyzed.has_houses,
        )
    };

    let source_format = input.source_format.filter(|s| !s.trim().is_empty());
    let settings_source_label = input
        .settings_source_label
        .filter(|s| !s.trim().is_empty())
        .or_else(|| {
            if input.received_settings.is_some() {
                default_settings_source_label(source_format.as_deref())
                    .or_else(|| Some("Received Defaults".to_string()))
            } else {
                None
            }
        });
    Ok(CaseChartRecord {
        id,
        label: if input.label.trim().is_empty() {
            "Untitled Chart".to_string()
        } else {
            input.label.trim().to_string()
        },
        role: input.role.trim().to_ascii_lowercase(),
        pronouns: input.pronouns.filter(|s| !s.trim().is_empty()),
        date_precision: analyzed.date_precision,
        year: analyzed.year,
        month: analyzed.month,
        day: analyzed.day,
        date_display: analyzed.date_display,
        time_type: analyzed.time_type,
        time_str: input.time_str.filter(|s| !s.trim().is_empty()),
        location_known: analyzed.has_location,
        location_name: loc_name,
        timezone: if analyzed.timezone.is_empty() {
            input.timezone
        } else {
            Some(analyzed.timezone)
        },
        lat: analyzed.lat,
        lon: analyzed.lon,
        hsys: analyzed.hsys,
        sidereal_ayanamsa,
        zodiac_mode: input
            .zodiac_mode
            .filter(|z| matches!(z.as_str(), "tropical" | "actual_sky")),
        jd_ut,
        jd_min,
        jd_max,
        has_houses,
        created_utc: now_iso(),
        legacy_source: None,
        sidereal_config: input.sidereal_config,
        reproducibility_fingerprint: analyzed.reproducibility_fingerprint,
        source_format,
        derived_from_chart_id: input.derived_from_chart_id.filter(|s| !s.trim().is_empty()),
        rodden_rating: input.rodden_rating.filter(|s| !s.trim().is_empty()),
        subject_designation: normalize_subject_designation(
            input.subject_designation.as_deref(),
            &input.role,
        ),
        alerts_opt_in: input.alerts_opt_in,
        contact_info: input.contact_info.and_then(|c| c.sanitized().into_opt()),
        calculation_profile_id: input
            .calculation_profile_id
            .filter(|s| !s.trim().is_empty()),
        received_settings: input.received_settings.clone(),
        settings_source_label,
        prefer_user_defaults: input.prefer_user_defaults.unwrap_or(false),
        varga_division: input
            .varga_division
            .as_deref()
            .filter(|s| !s.trim().is_empty())
            .map(|s| crate::vedic::varga::normalize_varga_code(Some(s)))
            .filter(|c| c != "D1"),
        varga_conventions: input.varga_conventions.clone(),
        is_encrypted: false,
        is_locked: false,
        photo: None,
        numerology: None,
        linked_from_case_id: None,
        linked_from_case_title: None,
    })
}

pub fn create_case(
    title: &str,
    category: &str,
    summary: &str,
    tags: Vec<String>,
    subject_pronouns: Option<String>,
    initial_chart: Option<CaseChartInput>,
) -> Result<InvestigationCase, String> {
    create_case_in_dir(
        &resolve_vault_cases_dir(),
        title,
        category,
        summary,
        tags,
        subject_pronouns,
        initial_chart,
    )
}

pub fn create_case_in_dir(
    cases_root: &Path,
    title: &str,
    category: &str,
    summary: &str,
    tags: Vec<String>,
    subject_pronouns: Option<String>,
    initial_chart: Option<CaseChartInput>,
) -> Result<InvestigationCase, String> {
    fs::create_dir_all(cases_root).map_err(|e| e.to_string())?;

    let clean_title = if title.trim().is_empty() {
        "Untitled Case".to_string()
    } else {
        title.trim().to_string()
    };
    let case_id = unique_folder_name(cases_root, &clean_title);
    let case_dir = cases_root.join(&case_id);
    let charts_dir = case_dir.join("charts");
    fs::create_dir_all(&charts_dir).map_err(|e| e.to_string())?;

    let now = now_iso();
    let mut primary_chart_id = None;
    if let Some(ch_in) = initial_chart {
        let rec = build_chart_record(&charts_dir, ch_in)?;
        primary_chart_id = Some(rec.id.clone());
        save_chart_record_toml(&charts_dir.join(format!("{}.toml", rec.id)), &rec)?;
    }

    let meta = CaseMetaFile {
        id: case_id.clone(),
        title: clean_title,
        category: normalize_category(category),
        summary: summary.trim().to_string(),
        tags,
        subject_pronouns: subject_pronouns.filter(|s| !s.trim().is_empty()),
        primary_chart_id,
        created_utc: now.clone(),
        updated_utc: now,
        family_links: Vec::new(),
        linked_charts: Vec::new(),
    };
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
    let meta_txt = toml::to_string_pretty(&meta).map_err(|e| e.to_string())?;
    crate::vault_crypto::write_vault_file_bytes(
        &vault_root,
        &case_dir.join("case.toml"),
        meta_txt.as_bytes(),
    )?;

    get_case_in_dir(cases_root, &case_id)
        .ok_or_else(|| "Failed to load newly created case".to_string())
}

pub fn update_case_meta(
    case_id: &str,
    title: Option<String>,
    category: Option<String>,
    summary: Option<String>,
    tags: Option<Vec<String>>,
    primary_chart_id: Option<String>,
) -> Result<InvestigationCase, String> {
    update_case_meta_in_dir(
        &resolve_vault_cases_dir(),
        case_id,
        title,
        category,
        summary,
        tags,
        primary_chart_id,
    )
}

fn open_mutable_case(
    cases_root: &Path,
    case_id: &str,
    lock_verb: &str,
) -> Result<(PathBuf, PathBuf, InvestigationCase, CaseMetaFile), String> {
    if !is_safe_segment(case_id) {
        return Err("Invalid case_id".to_string());
    }
    let case_dir = cases_root.join(case_id);
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
    let existing = load_investigation_case_from_dir(&case_dir)
        .ok_or_else(|| format!("Case '{case_id}' not found"))?;
    if existing.is_locked {
        return Err(format!(
            "Case '{case_id}' is locked; unlock before {lock_verb}"
        ));
    }
    let meta = ensure_case_meta(&case_dir, Some(&existing))?;
    Ok((case_dir, vault_root, existing, meta))
}

fn commit_case_meta_updated(
    cases_root: &Path,
    vault_root: &Path,
    case_dir: &Path,
    case_id: &str,
    meta: &mut CaseMetaFile,
) -> Result<InvestigationCase, String> {
    meta.updated_utc = now_iso();
    meta.linked_charts
        .retain(|l| linked_chart_path(cases_root, l).is_some_and(|p| p.is_file()));
    let txt = toml::to_string_pretty(meta).map_err(|e| e.to_string())?;
    crate::vault_crypto::write_vault_file_bytes(
        vault_root,
        &case_dir.join("case.toml"),
        txt.as_bytes(),
    )?;
    get_case_in_dir(cases_root, case_id).ok_or_else(|| "Failed to reload case".to_string())
}

pub fn update_case_meta_in_dir(
    cases_root: &Path,
    case_id: &str,
    title: Option<String>,
    category: Option<String>,
    summary: Option<String>,
    tags: Option<Vec<String>>,
    primary_chart_id: Option<String>,
) -> Result<InvestigationCase, String> {
    let (case_dir, vault_root, _, mut meta) = open_mutable_case(cases_root, case_id, "updating")?;
    if let Some(t) = title.filter(|s| !s.trim().is_empty()) {
        meta.title = t.trim().to_string();
    }
    if let Some(c) = category {
        meta.category = normalize_category(&c);
    }
    if let Some(s) = summary {
        meta.summary = s;
    }
    if let Some(tg) = tags {
        meta.tags = tg;
    }
    if primary_chart_id.is_some() {
        meta.primary_chart_id = primary_chart_id;
    }
    commit_case_meta_updated(cases_root, &vault_root, &case_dir, case_id, &mut meta)
}

pub fn delete_case(case_id: &str) -> Result<(), String> {
    delete_case_in_dir(&resolve_vault_cases_dir(), case_id)
}

pub(crate) fn delete_case_in_dir(cases_root: &Path, case_id: &str) -> Result<(), String> {
    if !is_safe_segment(case_id) {
        return Err("Invalid case_id".to_string());
    }
    let case_dir = cases_root.join(case_id);
    if !case_dir.exists() {
        return Ok(());
    }
    let trash_root = trash_dir_for_cases_dir(cases_root);
    let case_title = load_case_title_for_trash(&case_dir, case_id);
    let (_, entry_dir) = create_trash_entry_dir(&trash_root, &format!("case_{case_id}"))?;
    let payload_case_dir = entry_dir.join("payload").join("case");
    let size_bytes = match move_dir_recursively(&case_dir, &payload_case_dir) {
        Ok(sz) => sz,
        Err(e) => {
            let _ = fs::remove_dir_all(&entry_dir);
            return Err(e);
        }
    };
    let trash_id = entry_dir
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("trash_case")
        .to_string();
    let entry = TrashEntry {
        trash_id,
        kind: "case".to_string(),
        case_id: case_id.to_string(),
        case_title: case_title.clone(),
        item_id: case_id.to_string(),
        item_label: case_title,
        deleted_utc: now_iso(),
        reason: "deleted".to_string(),
        original_rel_path: String::new(),
        extra_rel_paths: Vec::new(),
        size_bytes,
    };
    write_trash_entry_toml(&entry_dir, &entry)
}

pub fn upsert_case_chart(
    case_id: &str,
    input: CaseChartInput,
) -> Result<InvestigationCase, String> {
    upsert_case_chart_in_dir(&resolve_vault_cases_dir(), case_id, input)
}

pub fn upsert_case_chart_in_dir(
    cases_root: &Path,
    case_id: &str,
    mut input: CaseChartInput,
) -> Result<InvestigationCase, String> {
    if let Some(home) = input.id.as_deref().and_then(|id| linked_home_case(cases_root, case_id, id)) {
        let res = upsert_case_chart_in_dir(cases_root, &home, input);
        return reload_linking_case(res, cases_root, case_id);
    }
    let (case_dir, vault_root, existing, mut meta) =
        open_mutable_case(cases_root, case_id, "editing")?;
    let charts_dir = case_dir.join("charts");
    fs::create_dir_all(&charts_dir).map_err(|e| e.to_string())?;

    if let Some(ref existing_id) = input.id
        && existing
            .charts
            .iter()
            .any(|c| c.id == *existing_id && c.is_locked)
    {
        return Err(format!(
            "Chart '{existing_id}' is locked; unlock before updating"
        ));
    }

    let prev_chart = input
        .id
        .as_deref()
        .and_then(|eid| existing.charts.iter().find(|c| c.id == eid));
    if let Some(prev) = prev_chart {
        if input.received_settings.is_none() && prev.received_settings.is_some() {
            input.received_settings = prev.received_settings.clone();
            if input.prefer_user_defaults.is_none() {
                input.prefer_user_defaults = Some(prev.prefer_user_defaults);
            }
            if input.settings_source_label.is_none() {
                input.settings_source_label = prev.settings_source_label.clone();
            }
        }
        if input.source_format.is_none() {
            input.source_format = prev.source_format.clone();
        }
        if input.derived_from_chart_id.is_none() {
            input.derived_from_chart_id = prev.derived_from_chart_id.clone();
        }
        if input.rodden_rating.is_none() {
            input.rodden_rating = prev.rodden_rating.clone();
        }
        if input.varga_division.is_none() {
            input.varga_division = prev.varga_division.clone();
        }
        if input.varga_conventions.is_none() {
            input.varga_conventions = prev.varga_conventions.clone();
        }
    }

    let prev_created_utc = prev_chart.map(|p| p.created_utc.clone());
    // Chart inputs never carry the photo, so an edit keeps the existing one.
    let prev_photo = prev_chart.and_then(|p| p.photo.clone());
    let mut rec = build_chart_record(&charts_dir, input)?;
    if rec.photo.is_none() {
        rec.photo = prev_photo;
    }
    // Stored numerology survives an edit unless the birth date itself changed.
    if let Some(prev) = prev_chart
        && (prev.year, prev.month, prev.day, &prev.date_precision)
            == (rec.year, rec.month, rec.day, &rec.date_precision)
    {
        rec.numerology = prev.numerology.clone();
    }
    if let Some(created_utc) = prev_created_utc
        && !created_utc.trim().is_empty()
    {
        rec.created_utc = created_utc;
    }
    let target_path = charts_dir.join(format!("{}.toml", rec.id));
    let trash_root = trash_dir_for_cases_dir(cases_root);
    if target_path.exists() {
        let plain_prev = crate::vault_crypto::read_vault_file_bytes(&vault_root, &target_path)
            .map_err(|e| format!("Cannot overwrite locked chart '{}': {e}", rec.id))?;
        let raw_prev = fs::read(&target_path).map_err(|e| e.to_string())?;
        let prev_label = String::from_utf8(plain_prev)
            .ok()
            .and_then(|s| toml::from_str::<CaseChartRecord>(&s).ok())
            .map(|r| r.label)
            .unwrap_or_else(|| rec.label.clone());
        let _ = archive_chart_revision_bytes(
            &trash_root,
            case_id,
            &meta.title,
            &rec.id,
            &prev_label,
            &raw_prev,
        );
    } else if let Some(prev_legacy) = existing.charts.iter().find(|c| c.id == rec.id) {
        if let Ok(val) = TomlValue::try_from(prev_legacy) {
            if let Ok(prev_txt) = toml::to_string_pretty(&val) {
                let _ = archive_chart_revision_bytes(
                    &trash_root,
                    case_id,
                    &meta.title,
                    &rec.id,
                    &prev_legacy.label,
                    prev_txt.as_bytes(),
                );
            }
        }
    }

    save_chart_record_toml(&target_path, &rec)?;

    if meta.primary_chart_id.is_none() {
        meta.primary_chart_id = Some(rec.id.clone());
    }
    commit_case_meta_updated(cases_root, &vault_root, &case_dir, case_id, &mut meta)
}

pub fn link_chart_to_case(
    case_id: &str,
    source_case_id: &str,
    chart_id: &str,
) -> Result<InvestigationCase, String> {
    link_chart_to_case_in_dir(&resolve_vault_cases_dir(), case_id, source_case_id, chart_id)
}

/// Shows a chart of `source_case_id` in `case_id` too, without copying it. A chart
/// the source only links to is linked to its home case instead.
pub(crate) fn link_chart_to_case_in_dir(
    cases_root: &Path,
    case_id: &str,
    source_case_id: &str,
    chart_id: &str,
) -> Result<InvestigationCase, String> {
    let home = linked_home_case(cases_root, source_case_id, chart_id)
        .unwrap_or_else(|| source_case_id.to_string());
    let link = ChartLink { case_id: home, chart_id: chart_id.to_string() };
    if !linked_chart_path(cases_root, &link).is_some_and(|p| p.is_file()) {
        return Err(format!("Chart '{chart_id}' not found in case '{source_case_id}'"));
    }
    let (case_dir, vault_root, existing, mut meta) =
        open_mutable_case(cases_root, case_id, "adding a chart to")?;
    if let Some(c) = existing.charts.iter().find(|c| c.id == chart_id) {
        let same = link.case_id == case_id || c.linked_from_case_id.as_deref() == Some(&link.case_id);
        return if same {
            Ok(existing)
        } else {
            Err(format!("Case '{case_id}' already has a different chart with id '{chart_id}'"))
        };
    }
    meta.linked_charts.push(link);
    commit_case_meta_updated(cases_root, &vault_root, &case_dir, case_id, &mut meta)
}

pub fn unlink_chart_from_case(case_id: &str, chart_id: &str) -> Result<InvestigationCase, String> {
    unlink_chart_from_case_in_dir(&resolve_vault_cases_dir(), case_id, chart_id)
}

/// Removes a linked chart from `case_id`; the chart stays in its home case.
pub(crate) fn unlink_chart_from_case_in_dir(
    cases_root: &Path,
    case_id: &str,
    chart_id: &str,
) -> Result<InvestigationCase, String> {
    let (case_dir, vault_root, _, mut meta) =
        open_mutable_case(cases_root, case_id, "removing a chart from")?;
    let before = meta.linked_charts.len();
    meta.linked_charts.retain(|l| l.chart_id != chart_id);
    if meta.linked_charts.len() == before {
        return Err(format!("Chart '{chart_id}' is not linked into case '{case_id}'"));
    }
    if meta.primary_chart_id.as_deref() == Some(chart_id) {
        meta.primary_chart_id = None;
    }
    meta.family_links.retain(|l| l.from_chart_id != chart_id && l.to_chart_id != chart_id);
    commit_case_meta_updated(cases_root, &vault_root, &case_dir, case_id, &mut meta)
}

/// One chart of the vault with the case that stores it (for "add an existing chart").
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VaultChartEntry {
    pub case_id: String,
    pub case_title: String,
    pub case_category: String,
    pub chart: CaseChartRecord,
}

pub fn list_vault_charts() -> Vec<VaultChartEntry> {
    list_vault_charts_in_dir(&resolve_vault_cases_dir())
}

/// Every unlocked chart in the vault, once each: linked copies are left out.
pub fn list_vault_charts_in_dir(cases_root: &Path) -> Vec<VaultChartEntry> {
    let Ok(entries) = fs::read_dir(cases_root) else {
        return Vec::new();
    };
    let mut out: Vec<VaultChartEntry> = entries
        .flatten()
        .filter_map(|e| load_investigation_case_from_dir(&e.path()))
        .filter(|c| !c.is_locked)
        .flat_map(|c| {
            let (id, title, cat) = (c.id, c.title, c.category);
            c.charts
                .into_iter()
                .filter(|ch| !ch.is_locked && ch.linked_from_case_id.is_none())
                .map(move |chart| VaultChartEntry {
                    case_id: id.clone(),
                    case_title: title.clone(),
                    case_category: cat.clone(),
                    chart,
                })
        })
        .collect();
    out.sort_by(|a, b| {
        a.chart.label.to_lowercase().cmp(&b.chart.label.to_lowercase())
            .then_with(|| a.case_title.to_lowercase().cmp(&b.case_title.to_lowercase()))
    });
    out
}

/// Points every link to `from` at `to` (after a chart moved to another case).
fn retarget_chart_links(cases_root: &Path, from: &ChartLink, to: &ChartLink) {
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
    let Ok(entries) = fs::read_dir(cases_root) else { return };
    for entry in entries.flatten() {
        let Some(cid) = entry.file_name().to_str().map(str::to_string) else { continue };
        let Some(mut meta) = read_case_meta_file(cases_root, &cid) else { continue };
        if !meta.linked_charts.contains(from) {
            continue;
        }
        meta.linked_charts.retain(|l| l != from && l != to);
        if to.case_id != cid {
            meta.linked_charts.push(to.clone());
        }
        if let Ok(txt) = toml::to_string_pretty(&meta) {
            let _ = crate::vault_crypto::write_vault_file_bytes(
                &vault_root,
                &entry.path().join("case.toml"),
                txt.as_bytes(),
            );
        }
    }
}

/// A case's chart links (for backups); a locked case gives none.
pub(crate) fn case_chart_links_in_dir(cases_root: &Path, case_id: &str) -> Vec<ChartLink> {
    read_case_meta_file(cases_root, case_id).map(|m| m.linked_charts).unwrap_or_default()
}

pub fn delete_case_chart(case_id: &str, chart_id: &str) -> Result<InvestigationCase, String> {
    delete_case_chart_in_dir(&resolve_vault_cases_dir(), case_id, chart_id)
}

pub(crate) fn delete_case_chart_in_dir(
    cases_root: &Path,
    case_id: &str,
    chart_id: &str,
) -> Result<InvestigationCase, String> {
    if !is_safe_segment(chart_id) {
        return Err("Invalid identifier".to_string());
    }
    // A linked chart is only removed from this case; its home copy stays.
    if linked_home_case(cases_root, case_id, chart_id).is_some() {
        return unlink_chart_from_case_in_dir(cases_root, case_id, chart_id);
    }
    let (case_dir, vault_root, existing, mut meta) =
        open_mutable_case(cases_root, case_id, "modifying")?;
    let (_, chart_item_locked) =
        crate::vault_crypto::is_item_locked_in_root(&vault_root, "chart", case_id, Some(chart_id));
    if chart_item_locked
        || existing
            .charts
            .iter()
            .find(|c| c.id == chart_id)
            .is_some_and(|c| c.is_locked)
    {
        return Err(format!(
            "Chart '{chart_id}' is locked; unlock before deleting"
        ));
    }
    let item_label = existing
        .charts
        .iter()
        .find(|c| c.id == chart_id)
        .map(|c| c.label.clone())
        .unwrap_or_else(|| chart_id.to_string());

    let chart_file = case_dir.join("charts").join(format!("{chart_id}.toml"));
    let mut legacy_matches: Vec<(String, PathBuf)> = Vec::new();
    if let Ok(entries) = fs::read_dir(&case_dir) {
        for entry in entries.flatten() {
            let p = entry.path();
            if p.is_file() && p.extension().and_then(|s| s.to_str()) == Some("toml") {
                if let Some(fname) = p.file_name().and_then(|s| s.to_str()) {
                    if fname != "case.toml" && fname != "media.toml" {
                        let (stem, _) = split_legacy_stem_and_version(fname);
                        if slugify_filename(&stem, "natal") == chart_id {
                            legacy_matches.push((fname.to_string(), p));
                        }
                    }
                }
            }
        }
    }

    if chart_file.exists() || !legacy_matches.is_empty() {
        let structured_raw = if chart_file.exists() {
            let _ = crate::vault_crypto::read_vault_file_bytes(&vault_root, &chart_file)
                .map_err(|e| format!("Cannot delete locked chart '{chart_id}': {e}"))?;
            Some(fs::read(&chart_file).map_err(|e| e.to_string())?)
        } else {
            None
        };
        let mut legacy_blobs: Vec<(String, Vec<u8>)> = Vec::with_capacity(legacy_matches.len());
        for (fname, lpath) in &legacy_matches {
            let _ = crate::vault_crypto::read_vault_file_bytes(&vault_root, lpath)
                .map_err(|e| format!("Cannot delete locked legacy chart '{fname}': {e}"))?;
            legacy_blobs.push((fname.clone(), fs::read(lpath).map_err(|e| e.to_string())?));
        }

        let trash_root = trash_dir_for_cases_dir(cases_root);
        let (trash_id, entry_dir) =
            create_trash_entry_dir(&trash_root, &format!("chart_{chart_id}"))?;
        let payload_dir = entry_dir.join("payload");
        let mut size_bytes = 0u64;
        let mut original_rel_path = String::new();
        let mut extra_rel_paths = Vec::new();

        if let Some(bytes) = structured_raw {
            let rel = format!("charts/{chart_id}.toml");
            let dest = payload_dir.join(&rel);
            size_bytes += bytes.len() as u64;
            write_atomic(&dest, &bytes)?;
            original_rel_path = rel;
        }
        for (fname, bytes) in legacy_blobs {
            size_bytes += bytes.len() as u64;
            let dest = payload_dir.join(&fname);
            write_atomic(&dest, &bytes)?;
            if original_rel_path.is_empty() {
                original_rel_path = fname;
            } else {
                extra_rel_paths.push(fname);
            }
        }

        let entry = TrashEntry {
            trash_id,
            kind: "chart".to_string(),
            case_id: case_id.to_string(),
            case_title: meta.title.clone(),
            item_id: chart_id.to_string(),
            item_label,
            deleted_utc: now_iso(),
            reason: "deleted".to_string(),
            original_rel_path,
            extra_rel_paths,
            size_bytes,
        };
        write_trash_entry_toml(&entry_dir, &entry)?;
    }

    if chart_file.exists() {
        let _ = fs::remove_file(&chart_file);
    }
    for (_, lpath) in legacy_matches {
        let _ = fs::remove_file(&lpath);
    }

    if meta.primary_chart_id.as_deref() == Some(chart_id) {
        meta.primary_chart_id = None;
    }
    meta.family_links.retain(|l| l.from_chart_id != chart_id && l.to_chart_id != chart_id);
    commit_case_meta_updated(cases_root, &vault_root, &case_dir, case_id, &mut meta)
}

pub fn upsert_case_note(
    case_id: &str,
    note_id: Option<String>,
    title: &str,
    content: &str,
    linked_chart_id: Option<String>,
    pinned: bool,
) -> Result<InvestigationCase, String> {
    upsert_case_note_in_dir(
        &resolve_vault_cases_dir(),
        case_id,
        note_id,
        title,
        content,
        linked_chart_id,
        pinned,
    )
}

pub fn upsert_case_note_in_dir(
    cases_root: &Path,
    case_id: &str,
    note_id: Option<String>,
    title: &str,
    content: &str,
    linked_chart_id: Option<String>,
    pinned: bool,
) -> Result<InvestigationCase, String> {
    let (case_dir, vault_root, _, mut meta) = open_mutable_case(cases_root, case_id, "editing")?;
    let notes_dir = case_dir.join("notes");
    fs::create_dir_all(&notes_dir).map_err(|e| e.to_string())?;

    let id = match note_id.as_deref().filter(|s| is_safe_segment(s)) {
        Some(ex) => ex.to_string(),
        None => unique_item_id(&notes_dir, title, "note"),
    };
    let note_path = notes_dir.join(format!("{id}.toml"));
    let created_utc = if note_path.is_file() {
        match crate::vault_crypto::read_vault_file_bytes(&vault_root, &note_path) {
            Ok(bytes) => String::from_utf8(bytes)
                .ok()
                .and_then(|s| toml::from_str::<CaseNote>(&s).ok())
                .map(|n| n.created_utc)
                .unwrap_or_else(now_iso),
            Err(crate::vault_crypto::VaultIoError::Locked { .. }) => {
                return Err(format!("Note '{id}' is locked; unlock before editing"));
            }
            Err(crate::vault_crypto::VaultIoError::Io(_)) => now_iso(),
        }
    } else {
        now_iso()
    };
    let now = now_iso();
    let note = CaseNote {
        id,
        title: if title.trim().is_empty() {
            "Untitled Note".to_string()
        } else {
            title.trim().to_string()
        },
        content: content.to_string(),
        linked_chart_id: linked_chart_id.filter(|s| !s.trim().is_empty()),
        pinned,
        created_utc,
        updated_utc: now.clone(),
        is_encrypted: false,
        is_locked: false,
    };
    let txt = toml::to_string_pretty(&note).map_err(|e| e.to_string())?;
    crate::vault_crypto::write_vault_file_bytes(&vault_root, &note_path, txt.as_bytes())?;

    commit_case_meta_updated(cases_root, &vault_root, &case_dir, case_id, &mut meta)
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MoveChartResult {
    pub source_case: Option<InvestigationCase>,
    pub target_case: InvestigationCase,
    pub chart: CaseChartRecord,
}

pub fn move_chart_between_cases(
    from_case_id: &str,
    chart_id: &str,
    to_case_id: &str,
    copy: bool,
) -> Result<MoveChartResult, String> {
    move_chart_between_cases_in_dir(
        &resolve_vault_cases_dir(),
        from_case_id,
        chart_id,
        to_case_id,
        copy,
    )
}

pub(crate) fn move_chart_between_cases_in_dir(
    cases_root: &Path,
    from_case_id: &str,
    chart_id: &str,
    to_case_id: &str,
    copy: bool,
) -> Result<MoveChartResult, String> {
    if !is_safe_segment(from_case_id) || !is_safe_segment(chart_id) || !is_safe_segment(to_case_id)
    {
        return Err("Invalid case or chart identifier".to_string());
    }
    if from_case_id == to_case_id && !copy {
        let same = get_case_in_dir(cases_root, from_case_id)
            .ok_or_else(|| format!("Case '{from_case_id}' not found"))?;
        let chart = same
            .charts
            .iter()
            .find(|c| c.id == chart_id)
            .cloned()
            .ok_or_else(|| format!("Chart '{chart_id}' not found in case '{from_case_id}'"))?;
        return Ok(MoveChartResult {
            source_case: Some(same.clone()),
            target_case: same,
            chart,
        });
    }

    let src_case = get_case_in_dir(cases_root, from_case_id)
        .ok_or_else(|| format!("Source case '{from_case_id}' not found"))?;
    let src_rec = src_case
        .charts
        .iter()
        .find(|c| c.id == chart_id)
        .cloned()
        .ok_or_else(|| format!("Chart '{chart_id}' not found in case '{from_case_id}'"))?;
    // Moving a linked chart moves the link; its home copy stays put. (A copy is a real copy.)
    if let (Some(home), false) = (src_rec.linked_from_case_id.as_deref(), copy) {
        let target_case = if home == to_case_id {
            get_case_in_dir(cases_root, to_case_id)
                .ok_or_else(|| format!("Target case '{to_case_id}' not found"))?
        } else {
            link_chart_to_case_in_dir(cases_root, to_case_id, home, chart_id)?
        };
        let source_case = unlink_chart_from_case_in_dir(cases_root, from_case_id, chart_id)?;
        let chart = target_case
            .charts
            .iter()
            .find(|c| c.id == chart_id)
            .cloned()
            .unwrap_or(src_rec);
        return Ok(MoveChartResult { source_case: Some(source_case), target_case, chart });
    }

    let mut input = record_to_chart_input(&src_rec);
    input.id = None;
    let target_case_before = get_case_in_dir(cases_root, to_case_id)
        .ok_or_else(|| format!("Target case '{to_case_id}' not found"))?;
    let before_ids: Vec<String> = target_case_before
        .charts
        .iter()
        .map(|c| c.id.clone())
        .collect();
    let mut target_case = upsert_case_chart_in_dir(cases_root, to_case_id, input)?;
    let mut new_chart = target_case
        .charts
        .iter()
        .find(|c| !before_ids.contains(&c.id))
        .or_else(|| target_case.charts.last())
        .cloned()
        .ok_or_else(|| "Moved chart missing from target case".to_string())?;
    // The photo comes along. Done before the source chart is deleted.
    if let Some(photo) = src_rec.photo.as_ref() {
        let updated = if from_case_id == to_case_id {
            set_chart_photo_in_dir(cases_root, to_case_id, &new_chart.id, Some(&photo.media_id), &photo.alt_text)?
        } else if let Some(shared) = export_chart_photo_in_dir(cases_root, from_case_id, chart_id)? {
            apply_shared_chart_photo_in_dir(cases_root, to_case_id, &new_chart.id, &shared)?
        } else {
            target_case.clone()
        };
        if let Some(c) = updated.charts.iter().find(|c| c.id == new_chart.id) {
            new_chart = c.clone();
        }
        target_case = updated;
    }

    let source_case = if copy {
        Some(src_case)
    } else {
        // Cases that linked the moved chart follow it to its new home.
        retarget_chart_links(
            cases_root,
            &ChartLink { case_id: from_case_id.to_string(), chart_id: chart_id.to_string() },
            &ChartLink { case_id: to_case_id.to_string(), chart_id: new_chart.id.clone() },
        );
        Some(delete_case_chart_in_dir(
            cases_root,
            from_case_id,
            chart_id,
        )?)
    };

    Ok(MoveChartResult {
        source_case,
        target_case,
        chart: new_chart,
    })
}

pub fn attach_chart_to_new_case(
    from_case_id: Option<&str>,
    chart_id: Option<&str>,
    chart_input: CaseChartInput,
    new_case_title: &str,
    category: &str,
    tags: Vec<String>,
    summary: &str,
    remove_from_source: bool,
) -> Result<MoveChartResult, String> {
    attach_chart_to_new_case_in_dir(
        &resolve_vault_cases_dir(),
        from_case_id,
        chart_id,
        chart_input,
        new_case_title,
        category,
        tags,
        summary,
        remove_from_source,
    )
}

#[allow(clippy::too_many_arguments)]
pub(crate) fn attach_chart_to_new_case_in_dir(
    cases_root: &Path,
    from_case_id: Option<&str>,
    chart_id: Option<&str>,
    mut chart_input: CaseChartInput,
    new_case_title: &str,
    category: &str,
    tags: Vec<String>,
    summary: &str,
    remove_from_source: bool,
) -> Result<MoveChartResult, String> {
    if let (Some(fid), Some(cid)) = (from_case_id, chart_id) {
        if is_safe_segment(fid) && is_safe_segment(cid) {
            if let Some(src_case) = get_case_in_dir(cases_root, fid) {
                if let Some(src_rec) = src_case.charts.iter().find(|c| c.id == cid) {
                    if chart_input.jd_ut_override.is_none() {
                        chart_input.jd_ut_override = Some(src_rec.jd_ut);
                    }
                    if chart_input.source_format.is_none() {
                        chart_input.source_format = src_rec.source_format.clone();
                    }
                    if chart_input.rodden_rating.is_none() {
                        chart_input.rodden_rating = src_rec.rodden_rating.clone();
                    }
                    if chart_input.derived_from_chart_id.is_none() {
                        chart_input.derived_from_chart_id = src_rec.derived_from_chart_id.clone();
                    }
                    if chart_input.subject_designation.is_none() {
                        chart_input.subject_designation = Some(src_rec.subject_designation.clone());
                    }
                    if chart_input.alerts_opt_in.is_none() {
                        chart_input.alerts_opt_in = src_rec.alerts_opt_in;
                    }
                    if chart_input.contact_info.is_none() {
                        chart_input.contact_info = src_rec.contact_info.clone();
                    }
                }
            }
        }
    }
    chart_input.id = None;
    let fallback_title = if new_case_title.trim().is_empty() {
        chart_input.label.clone()
    } else {
        new_case_title.trim().to_string()
    };
    let target_case = create_case_in_dir(
        cases_root,
        &fallback_title,
        category,
        summary,
        tags,
        chart_input.pronouns.clone(),
        Some(chart_input),
    )?;
    let chart = target_case
        .charts
        .first()
        .cloned()
        .ok_or_else(|| "Attached chart missing in new case".to_string())?;

    let source_case = if remove_from_source {
        if let (Some(fid), Some(cid)) = (from_case_id, chart_id) {
            if is_safe_segment(fid)
                && is_safe_segment(cid)
                && get_case_in_dir(cases_root, fid).is_some()
            {
                Some(delete_case_chart_in_dir(cases_root, fid, cid)?)
            } else {
                None
            }
        } else {
            None
        }
    } else if let Some(fid) = from_case_id.filter(|s| is_safe_segment(s)) {
        get_case_in_dir(cases_root, fid)
    } else {
        None
    };

    Ok(MoveChartResult {
        source_case,
        target_case,
        chart,
    })
}

fn delete_case_item_to_trash(
    cases_root: &Path,
    case_id: &str,
    item_id: &str,
    kind: &str,
    trash_prefix: &str,
    rel: &str,
    extract_label: impl FnOnce(&[u8]) -> Option<String>,
) -> Result<InvestigationCase, String> {
    if !is_safe_segment(case_id) || !is_safe_segment(item_id) {
        return Err("Invalid identifier".to_string());
    }
    let case_dir = cases_root.join(case_id);
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
    let (_, is_case_locked) =
        crate::vault_crypto::is_item_locked_in_root(&vault_root, "case", case_id, None);
    if is_case_locked {
        return Err(format!(
            "Case '{case_id}' is locked; unlock before modifying"
        ));
    }
    let (_, is_item_locked) =
        crate::vault_crypto::is_item_locked_in_root(&vault_root, kind, case_id, Some(item_id));
    if is_item_locked {
        return Err(format!("Cannot delete locked {kind} '{item_id}'"));
    }
    let path = case_dir.join(rel);
    if path.exists() {
        let plain = crate::vault_crypto::read_vault_file_bytes(&vault_root, &path)
            .map_err(|e| format!("Cannot delete locked {kind} '{item_id}': {e}"))?;
        let raw_bytes = fs::read(&path).map_err(|e| e.to_string())?;
        let item_label = extract_label(&plain).unwrap_or_else(|| item_id.to_string());
        let case_title = load_case_title_for_trash(&case_dir, case_id);
        let trash_root = trash_dir_for_cases_dir(cases_root);
        let (trash_id, entry_dir) =
            create_trash_entry_dir(&trash_root, &format!("{trash_prefix}_{item_id}"))?;
        write_atomic(&entry_dir.join("payload").join(rel), &raw_bytes)?;
        let entry = TrashEntry {
            trash_id,
            kind: kind.to_string(),
            case_id: case_id.to_string(),
            case_title,
            item_id: item_id.to_string(),
            item_label,
            deleted_utc: now_iso(),
            reason: "deleted".to_string(),
            original_rel_path: rel.to_string(),
            extra_rel_paths: Vec::new(),
            size_bytes: raw_bytes.len() as u64,
        };
        write_trash_entry_toml(&entry_dir, &entry)?;
        fs::remove_file(&path).map_err(|e| e.to_string())?;
    }
    get_case_in_dir(cases_root, case_id).ok_or_else(|| "Case not found".to_string())
}

pub fn delete_case_note(case_id: &str, note_id: &str) -> Result<InvestigationCase, String> {
    delete_case_note_in_dir(&resolve_vault_cases_dir(), case_id, note_id)
}

pub(crate) fn delete_case_note_in_dir(
    cases_root: &Path,
    case_id: &str,
    note_id: &str,
) -> Result<InvestigationCase, String> {
    let rel = format!("notes/{note_id}.toml");
    delete_case_item_to_trash(
        cases_root,
        case_id,
        note_id,
        "note",
        "note",
        &rel,
        |plain| {
            String::from_utf8(plain.to_vec())
                .ok()
                .and_then(|s| toml::from_str::<CaseNote>(&s).ok())
                .map(|n| n.title)
        },
    )
}

pub fn save_case_zr_page(
    case_id: &str,
    zr_id: Option<String>,
    title: &str,
    chart_id: &str,
    lot_index: u8,
    lot_name: &str,
    span_years: f64,
    expanded_keys: Vec<String>,
    notes: &str,
) -> Result<InvestigationCase, String> {
    let cases_root = resolve_vault_cases_dir();
    let (case_dir, vault_root, _, mut meta) = open_mutable_case(&cases_root, case_id, "editing")?;
    let zr_dir = case_dir.join("zr");
    fs::create_dir_all(&zr_dir).map_err(|e| e.to_string())?;

    let id = match zr_id.as_deref().filter(|s| is_safe_segment(s)) {
        Some(ex) => {
            let (_, zr_locked) = crate::vault_crypto::is_item_locked_in_root(
                &vault_root,
                "zr_page",
                case_id,
                Some(ex),
            );
            if zr_locked {
                return Err(format!("ZR page '{ex}' is locked; unlock before editing"));
            }
            ex.to_string()
        }
        None => unique_item_id(&zr_dir, title, "zr"),
    };
    let now = now_iso();
    let page = SavedZrPage {
        id: id.clone(),
        title: if title.trim().is_empty() {
            format!("ZR — {lot_name}")
        } else {
            title.trim().to_string()
        },
        chart_id: chart_id.to_string(),
        lot_index,
        lot_name: lot_name.to_string(),
        span_years: span_years.clamp(1.0, 150.0),
        expanded_keys,
        notes: notes.to_string(),
        created_utc: now,
        is_encrypted: false,
        is_locked: false,
    };
    let txt = toml::to_string_pretty(&page).map_err(|e| e.to_string())?;
    crate::vault_crypto::write_vault_file_bytes(
        &vault_root,
        &zr_dir.join(format!("{id}.toml")),
        txt.as_bytes(),
    )?;

    commit_case_meta_updated(&cases_root, &vault_root, &case_dir, case_id, &mut meta)
}

pub fn delete_case_zr_page(case_id: &str, zr_id: &str) -> Result<InvestigationCase, String> {
    delete_case_zr_page_in_dir(&resolve_vault_cases_dir(), case_id, zr_id)
}

pub(crate) fn delete_case_zr_page_in_dir(
    cases_root: &Path,
    case_id: &str,
    zr_id: &str,
) -> Result<InvestigationCase, String> {
    let rel = format!("zr/{zr_id}.toml");
    delete_case_item_to_trash(cases_root, case_id, zr_id, "zr_page", "zr", &rel, |plain| {
        String::from_utf8(plain.to_vec())
            .ok()
            .and_then(|s| toml::from_str::<SavedZrPage>(&s).ok())
            .map(|z| z.title)
    })
}

fn infer_media_kind(filename: &str) -> &'static str {
    let lower = filename.to_ascii_lowercase();
    if lower.ends_with(".png")
        || lower.ends_with(".jpg")
        || lower.ends_with(".jpeg")
        || lower.ends_with(".webp")
        || lower.ends_with(".gif")
        || lower.ends_with(".bmp")
        || lower.ends_with(".svg")
    {
        "image"
    } else if lower.ends_with(".pdf")
        || lower.ends_with(".txt")
        || lower.ends_with(".md")
        || lower.ends_with(".toml")
        || lower.ends_with(".csv")
    {
        "document"
    } else {
        "other"
    }
}

pub fn record_to_chart_input(rec: &CaseChartRecord) -> CaseChartInput {
    CaseChartInput {
        id: None,
        label: rec.label.clone(),
        role: rec.role.clone(),
        pronouns: rec.pronouns.clone(),
        year: rec.year,
        month: rec.month,
        day: rec.day,
        time_type: rec.time_type.clone(),
        time_str: rec.time_str.clone(),
        location_name: rec.location_name.clone(),
        timezone: rec.timezone.clone(),
        lat: rec.lat,
        lon: rec.lon,
        hsys: rec.hsys.clone(),
        sidereal_ayanamsa: rec.sidereal_ayanamsa,
        zodiac_mode: rec.zodiac_mode.clone(),
        sidereal_config: rec.sidereal_config.clone(),
        jd_ut_override: Some(rec.jd_ut),
        utc_offset_hours: None,
        source_format: rec.source_format.clone(),
        derived_from_chart_id: rec.derived_from_chart_id.clone(),
        rodden_rating: rec.rodden_rating.clone(),
        subject_designation: Some(rec.subject_designation.clone()),
        alerts_opt_in: rec.alerts_opt_in,
        contact_info: rec.contact_info.clone(),
        calculation_profile_id: rec.calculation_profile_id.clone(),
        received_settings: rec.received_settings.clone(),
        settings_source_label: rec.settings_source_label.clone(),
        prefer_user_defaults: Some(rec.prefer_user_defaults),
        varga_division: rec.varga_division.clone(),
        varga_conventions: rec.varga_conventions.clone(),
    }
}

pub(crate) fn default_settings_source_label(source_format: Option<&str>) -> Option<String> {
    let raw = source_format.map(str::trim).filter(|s| !s.is_empty())?;
    let label = match raw.to_ascii_lowercase().as_str() {
        "jhd" => "Imported (.jhd / JHora)",
        "chd_binary" | "chd" => "Imported (Janus .chd)",
        "adb_xml" | "adb_json" => "Imported (AstroDataBank)",
        "qck" => "Imported (Quick*Chart)",
        "aaf" => "Imported (AAF)",
        "astrolog_as" | "astrolog" => "Imported (Astrolog)",
        "zet_zbs" | "zet" => "Imported (ZET)",
        "solarfire_astrogold" | "sfcht" => "Imported (Solar Fire / Astro Gold)",
        "astro_urls" => "Imported (Astro URL)",
        "parabola_deeplink" | "parabola_extract_v1" => "Imported (PARABOLA Extract)",
        "parabola_share" => "Received via PARABOLA Share",
        "parabola_lan" | "lan_handoff" => "Received via LAN",
        _ => return Some(format!("Imported ({raw})")),
    };
    Some(label.to_string())
}

pub fn attach_outgoing_chart_settings(input: &mut CaseChartInput, default_label: &str) {
    if input.received_settings.is_none() {
        let mut snap = crate::ui_theme::get_ui_preferences().default_chart_settings;
        if !input.hsys.trim().is_empty() {
            snap.house_system = input.hsys.trim().to_string();
        }
        if let Some(ref z) = input.zodiac_mode {
            snap.zodiac_mode = z.clone();
        } else if let Some(ay) = input.sidereal_ayanamsa {
            snap.zodiac_mode = "sidereal".to_string();
            snap.sidereal_ayanamsa = Some(ay);
        } else if let Some(ref sc) = input.sidereal_config {
            snap.zodiac_mode = "sidereal".to_string();
            snap.sidereal_ayanamsa = Some(sc.ayanamsha.preset_id());
        }
        input.received_settings = Some(snap);
    }
    if default_label != "Received via PARABOLA Share"
        && input
            .settings_source_label
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .is_none()
    {
        input.settings_source_label = default_settings_source_label(input.source_format.as_deref())
            .or_else(|| Some(default_label.to_string()));
    }
    if input.prefer_user_defaults == Some(false) {
        input.prefer_user_defaults = None;
    }
}

// ── Saved Sidereal Presets Ledger ────────────────────────────────────────────

fn sidereal_presets_file_path() -> PathBuf {
    let cases_dir = resolve_vault_cases_dir();
    cases_dir
        .parent()
        .map(Path::to_path_buf)
        .unwrap_or(cases_dir)
        .join("sidereal_presets.json")
}

pub fn list_saved_sidereal_presets() -> Vec<SiderealPresetEntry> {
    let path = sidereal_presets_file_path();
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(&resolve_vault_cases_dir());
    crate::vault_crypto::read_vault_file_bytes(&vault_root, &path)
        .ok()
        .and_then(|bytes| String::from_utf8(bytes).ok())
        .and_then(|raw| serde_json::from_str::<Vec<SiderealPresetEntry>>(&raw).ok())
        .unwrap_or_default()
}

pub fn save_sidereal_preset(
    mut entry: SiderealPresetEntry,
) -> Result<Vec<SiderealPresetEntry>, String> {
    entry.config.validate(None).map_err(|e| e.to_string())?;
    if entry.id.trim().is_empty() {
        entry.id = slugify_filename(&entry.label, "custom_preset");
    }
    if entry.label.trim().is_empty() {
        entry.label = entry.id.clone();
    }
    let path = sidereal_presets_file_path();
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let mut list = list_saved_sidereal_presets();
    if let Some(pos) = list.iter().position(|p| p.id == entry.id) {
        list[pos] = entry;
    } else {
        list.push(entry);
    }
    let json = serde_json::to_string_pretty(&list).map_err(|e| e.to_string())?;
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(&resolve_vault_cases_dir());
    crate::vault_crypto::write_vault_file_bytes(&vault_root, &path, json.as_bytes())?;
    Ok(list)
}

pub fn delete_sidereal_preset(id: &str) -> Result<Vec<SiderealPresetEntry>, String> {
    let path = sidereal_presets_file_path();
    let mut list = list_saved_sidereal_presets();
    list.retain(|p| p.id != id);
    if path.exists() {
        let json = serde_json::to_string_pretty(&list).map_err(|e| e.to_string())?;
        let vault_root = crate::vault_crypto::vault_root_from_cases_dir(&resolve_vault_cases_dir());
        crate::vault_crypto::write_vault_file_bytes(&vault_root, &path, json.as_bytes())?;
    }
    Ok(list)
}

pub fn attach_case_media(
    case_id: &str,
    source_path: &str,
    caption: &str,
) -> Result<InvestigationCase, String> {
    attach_case_media_with_name(case_id, source_path, caption, None)
}

pub fn attach_case_media_with_name(
    case_id: &str,
    source_path: &str,
    caption: &str,
    display_name: Option<&str>,
) -> Result<InvestigationCase, String> {
    attach_case_media_with_name_in_dir(
        &resolve_vault_cases_dir(),
        case_id,
        source_path,
        caption,
        display_name,
    )
}

pub(crate) fn attach_case_media_with_name_in_dir(
    cases_root: &Path,
    case_id: &str,
    source_path: &str,
    caption: &str,
    display_name: Option<&str>,
) -> Result<InvestigationCase, String> {
    let src = Path::new(source_path.trim());
    if !src.is_file() {
        return Err(format!("Source file does not exist: {}", src.display()));
    }
    let fallback_name = src
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("attachment");
    let raw_name = display_name
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(fallback_name);

    write_case_media_record_in_dir(
        cases_root,
        case_id,
        raw_name,
        caption,
        |vault_root, dest| {
            let bytes = fs::read(src).map_err(|e| e.to_string())?;
            let sz = bytes.len() as u64;
            crate::vault_crypto::write_vault_file_bytes(vault_root, dest, &bytes)?;
            Ok(sz)
        },
    )
}

pub fn attach_case_media_bytes(
    case_id: &str,
    filename: &str,
    data_base64: &str,
    caption: &str,
) -> Result<InvestigationCase, String> {
    attach_case_media_bytes_in_dir(
        &resolve_vault_cases_dir(),
        case_id,
        filename,
        data_base64,
        caption,
    )
}

pub fn attach_case_media_bytes_in_dir(
    cases_root: &Path,
    case_id: &str,
    filename: &str,
    data_base64: &str,
    caption: &str,
) -> Result<InvestigationCase, String> {
    const MAX_MEDIA_BYTES: usize = 25 * 1024 * 1024;
    let trimmed = data_base64.trim();
    let (inferred_ext, payload) = if let Some(rest) = trimmed.strip_prefix("data:") {
        if let Some((header, body)) = rest.split_once(',') {
            let mime = header
                .split(';')
                .next()
                .unwrap_or("")
                .trim()
                .to_ascii_lowercase();
            let ext = match mime.as_str() {
                "image/jpeg" | "image/jpg" => Some("jpg"),
                "image/webp" => Some("webp"),
                "image/gif" => Some("gif"),
                "application/pdf" => Some("pdf"),
                "text/plain" => Some("txt"),
                "text/markdown" => Some("md"),
                "image/png" => Some("png"),
                _ => None,
            };
            (ext, body)
        } else {
            (None, trimmed)
        }
    } else {
        (None, trimmed)
    };

    let clean_b64: String = payload
        .chars()
        .filter(|c| !c.is_ascii_whitespace())
        .collect();
    if clean_b64.is_empty() {
        return Err("Media base64 payload cannot be empty".to_string());
    }
    if clean_b64.len() > MAX_MEDIA_BYTES * 2 {
        return Err("Media payload exceeds 25 MiB limit".to_string());
    }
    let bytes = crate::codec::decode_base64_standard(&clean_b64)?;
    if bytes.is_empty() {
        return Err("Decoded media payload is empty".to_string());
    }
    if bytes.len() > MAX_MEDIA_BYTES {
        return Err("Media payload exceeds 25 MiB limit".to_string());
    }

    let trimmed_name = filename.trim();
    let base_name = if trimmed_name.is_empty() {
        "clip"
    } else {
        trimmed_name
    };
    let final_name = if Path::new(base_name).extension().is_none() {
        format!("{base_name}.{}", inferred_ext.unwrap_or("png"))
    } else {
        base_name.to_string()
    };

    write_case_media_record_in_dir(
        cases_root,
        case_id,
        &final_name,
        caption,
        |vault_root, dest| {
            crate::vault_crypto::write_vault_file_bytes(vault_root, dest, &bytes)?;
            Ok(bytes.len() as u64)
        },
    )
}

fn write_case_media_record_in_dir(
    cases_root: &Path,
    case_id: &str,
    raw_name: &str,
    caption: &str,
    writer: impl FnOnce(&Path, &Path) -> Result<u64, String>,
) -> Result<InvestigationCase, String> {
    let (case_dir, vault_root, _, mut meta) =
        open_mutable_case(cases_root, case_id, "attaching media")?;
    let media_dir = case_dir.join("media");
    fs::create_dir_all(&media_dir).map_err(|e| e.to_string())?;

    let orig_name = raw_name.replace(['/', '\\', '\0'], "_").replace("..", "_");
    let orig_name = if orig_name.is_empty() {
        "attachment".to_string()
    } else {
        orig_name
    };
    let manifest_path = media_dir.join("manifest.toml");
    let mut manifest: MediaManifestFile = if manifest_path.is_file() {
        let bytes = crate::vault_crypto::read_vault_file_bytes(&vault_root, &manifest_path)
            .map_err(|e| format!("Cannot read locked media manifest: {e}"))?;
        String::from_utf8(bytes)
            .ok()
            .and_then(|s| toml::from_str(&s).ok())
            .unwrap_or_default()
    } else {
        MediaManifestFile::default()
    };

    let mut next_num = manifest
        .items
        .iter()
        .filter_map(|m| m.id.strip_prefix("media_")?.parse::<usize>().ok())
        .max()
        .unwrap_or(0)
        .max(manifest.items.len())
        .max(manifest.last_media_num)
        + 1;
    while manifest
        .items
        .iter()
        .any(|m| m.id == format!("media_{next_num}"))
        || media_dir
            .join(format!("media_{next_num}_{orig_name}"))
            .exists()
    {
        next_num += 1;
    }
    manifest.last_media_num = next_num;
    let id = format!("media_{next_num}");
    let dest_name = format!("{id}_{orig_name}");
    let dest = media_dir.join(&dest_name);
    let size_bytes = writer(&vault_root, &dest)?;
    let rel_path = format!("media/{dest_name}");

    manifest.items.push(CaseMediaItem {
        id,
        filename: orig_name.clone(),
        rel_path,
        abs_path: dest.to_string_lossy().to_string(),
        media_kind: infer_media_kind(&orig_name).to_string(),
        caption: caption.trim().to_string(),
        size_bytes,
        added_utc: now_iso(),
        is_encrypted: false,
        is_locked: false,
    });

    let mtxt = toml::to_string_pretty(&manifest).map_err(|e| e.to_string())?;
    crate::vault_crypto::write_vault_file_bytes(&vault_root, &manifest_path, mtxt.as_bytes())?;

    commit_case_meta_updated(cases_root, &vault_root, &case_dir, case_id, &mut meta)
}

pub fn delete_case_media(case_id: &str, media_id: &str) -> Result<InvestigationCase, String> {
    delete_case_media_in_dir(&resolve_vault_cases_dir(), case_id, media_id)
}

pub(crate) fn delete_case_media_in_dir(
    cases_root: &Path,
    case_id: &str,
    media_id: &str,
) -> Result<InvestigationCase, String> {
    if !is_safe_segment(case_id) || !is_safe_segment(media_id) {
        return Err("Invalid identifier".to_string());
    }
    let case_dir = cases_root.join(case_id);
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
    let (_, is_case_locked) =
        crate::vault_crypto::is_item_locked_in_root(&vault_root, "case", case_id, None);
    if is_case_locked {
        return Err(format!(
            "Case '{case_id}' is locked; unlock before modifying"
        ));
    }
    let media_dir = case_dir.join("media");
    let manifest_path = media_dir.join("manifest.toml");
    let mut manifest: MediaManifestFile = if manifest_path.is_file() {
        let bytes = crate::vault_crypto::read_vault_file_bytes(&vault_root, &manifest_path)
            .map_err(|e| format!("Cannot read locked media manifest: {e}"))?;
        String::from_utf8(bytes)
            .ok()
            .and_then(|s| toml::from_str(&s).ok())
            .unwrap_or_default()
    } else {
        MediaManifestFile::default()
    };

    let mut next_items = Vec::new();
    for item in manifest.items {
        if item.id == media_id {
            let fp = case_dir.join(&item.rel_path);
            let case_title = load_case_title_for_trash(&case_dir, case_id);
            let trash_root = trash_dir_for_cases_dir(cases_root);
            let (trash_id, entry_dir) =
                create_trash_entry_dir(&trash_root, &format!("media_{media_id}"))?;
            let payload_dir = entry_dir.join("payload");
            if let Ok(item_txt) = toml::to_string_pretty(&item) {
                write_atomic(&payload_dir.join("media_item.toml"), item_txt.as_bytes())?;
            }
            let mut size_bytes = item.size_bytes;
            if fp.exists() {
                if let Ok(bytes) = fs::read(&fp) {
                    size_bytes = bytes.len() as u64;
                    write_atomic(&payload_dir.join(&item.rel_path), &bytes)?;
                }
                let _ = fs::remove_file(&fp);
            }
            let entry = TrashEntry {
                trash_id,
                kind: "media".to_string(),
                case_id: case_id.to_string(),
                case_title,
                item_id: item.id.clone(),
                item_label: item.filename.clone(),
                deleted_utc: now_iso(),
                reason: "deleted".to_string(),
                original_rel_path: item.rel_path.clone(),
                extra_rel_paths: Vec::new(),
                size_bytes,
            };
            write_trash_entry_toml(&entry_dir, &entry)?;
        } else {
            next_items.push(item);
        }
    }
    manifest.items = next_items;
    let mtxt = toml::to_string_pretty(&manifest).map_err(|e| e.to_string())?;
    crate::vault_crypto::write_vault_file_bytes(&vault_root, &manifest_path, mtxt.as_bytes())?;

    // A deleted image stops being any chart's photo (the charts fall back to initials).
    // shortcut: locked charts are redacted here, so a locked chart keeps a dangling id; its avatar falls back.
    if let Some(case) = get_case_in_dir(cases_root, case_id) {
        for chart in case.charts.iter().filter(|c| {
            !c.is_locked && c.photo.as_ref().is_some_and(|p| p.media_id == media_id)
        }) {
            mutate_chart_record_in_dir(cases_root, case_id, &chart.id, |rec| rec.photo = None)?;
        }
    }

    get_case_in_dir(cases_root, case_id).ok_or_else(|| "Case not found".to_string())
}

// ── Recovery Bin / Non-Destructive Soft Delete ───────────────────────────────

fn dir_size_bytes(dir: &Path) -> u64 {
    let Ok(entries) = fs::read_dir(dir) else {
        return 0;
    };
    let mut total = 0u64;
    for entry in entries.flatten() {
        let p = entry.path();
        if p.is_dir() {
            total += dir_size_bytes(&p);
        } else if let Ok(meta) = entry.metadata() {
            total += meta.len();
        }
    }
    total
}

fn copy_dir_recursively(src: &Path, dst: &Path) -> Result<u64, String> {
    fs::create_dir_all(dst).map_err(|e| e.to_string())?;
    let mut total = 0u64;
    let entries = fs::read_dir(src).map_err(|e| e.to_string())?;
    for entry in entries {
        let entry = entry.map_err(|e| e.to_string())?;
        let sp = entry.path();
        let dp = dst.join(entry.file_name());
        if sp.is_dir() {
            total += copy_dir_recursively(&sp, &dp)?;
        } else {
            let bytes = fs::read(&sp).map_err(|e| e.to_string())?;
            total += bytes.len() as u64;
            write_atomic(&dp, &bytes)?;
        }
    }
    Ok(total)
}

fn move_dir_recursively(src: &Path, dst: &Path) -> Result<u64, String> {
    if let Some(parent) = dst.parent().filter(|p| !p.as_os_str().is_empty()) {
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let size = dir_size_bytes(src);
    if fs::rename(src, dst).is_ok() {
        return Ok(size);
    }
    let copied = copy_dir_recursively(src, dst)?;
    fs::remove_dir_all(src).map_err(|e| e.to_string())?;
    Ok(copied)
}

fn load_case_title_for_trash(case_dir: &Path, fallback: &str) -> String {
    let vault_root = vault_root_from_case_dir(case_dir);
    crate::vault_crypto::read_vault_file_bytes(&vault_root, &case_dir.join("case.toml"))
        .ok()
        .and_then(|b| String::from_utf8(b).ok())
        .and_then(|s| toml::from_str::<CaseMetaFile>(&s).ok())
        .map(|m| m.title)
        .filter(|t| !t.trim().is_empty())
        .unwrap_or_else(|| fallback.to_string())
}

fn create_trash_entry_dir(trash_root: &Path, prefix: &str) -> Result<(String, PathBuf), String> {
    fs::create_dir_all(trash_root).map_err(|e| e.to_string())?;
    let ts = Utc::now().format("%Y%m%dT%H%M%SZ").to_string();
    let short_prefix: String = slugify_filename(prefix, "item").chars().take(36).collect();
    let mut idx = 1usize;
    loop {
        let tid = format!("{ts}_{short_prefix}_{idx:03}");
        let entry_dir = trash_root.join(&tid);
        if !entry_dir.exists() {
            fs::create_dir_all(entry_dir.join("payload")).map_err(|e| e.to_string())?;
            return Ok((tid, entry_dir));
        }
        idx += 1;
    }
}

fn write_trash_entry_toml(entry_dir: &Path, entry: &TrashEntry) -> Result<(), String> {
    let txt = toml::to_string_pretty(entry).map_err(|e| e.to_string())?;
    write_atomic(&entry_dir.join("entry.toml"), txt.as_bytes())
}

fn archive_chart_revision_bytes(
    trash_root: &Path,
    case_id: &str,
    case_title: &str,
    chart_id: &str,
    chart_label: &str,
    bytes: &[u8],
) -> Result<(), String> {
    let (trash_id, entry_dir) = create_trash_entry_dir(trash_root, &format!("rev_{chart_id}"))?;
    let rel = format!("charts/{chart_id}.toml");
    write_atomic(&entry_dir.join("payload").join(&rel), bytes)?;
    let entry = TrashEntry {
        trash_id,
        kind: "chart_revision".to_string(),
        case_id: case_id.to_string(),
        case_title: case_title.to_string(),
        item_id: chart_id.to_string(),
        item_label: chart_label.to_string(),
        deleted_utc: now_iso(),
        reason: "overwritten".to_string(),
        original_rel_path: rel,
        extra_rel_paths: Vec::new(),
        size_bytes: bytes.len() as u64,
    };
    write_trash_entry_toml(&entry_dir, &entry)?;
    prune_chart_revisions_in_trash(trash_root, 50);
    Ok(())
}

fn prune_chart_revisions_in_trash(trash_root: &Path, max_keep: usize) {
    let Ok(entries) = fs::read_dir(trash_root) else {
        return;
    };
    let mut revisions: Vec<(String, String, PathBuf)> = Vec::new();
    for entry in entries.flatten() {
        let p = entry.path();
        if !p.is_dir() {
            continue;
        }
        let Ok(raw) = fs::read_to_string(p.join("entry.toml")) else {
            continue;
        };
        if let Ok(parsed) = toml::from_str::<TrashEntry>(&raw) {
            if parsed.kind == "chart_revision" {
                revisions.push((parsed.deleted_utc, parsed.trash_id, p));
            }
        }
    }
    revisions.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| b.1.cmp(&a.1)));
    for (_, _, old_dir) in revisions.into_iter().skip(max_keep) {
        let _ = fs::remove_dir_all(old_dir);
    }
}

pub fn list_trash() -> Vec<TrashEntry> {
    list_trash_in_cases_dir(&resolve_vault_cases_dir())
}

pub fn list_trash_in_cases_dir(cases_root: &Path) -> Vec<TrashEntry> {
    let trash_root = trash_dir_for_cases_dir(cases_root);
    let Ok(entries) = fs::read_dir(&trash_root) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    for entry in entries.flatten() {
        let p = entry.path();
        if !p.is_dir() {
            continue;
        }
        let Ok(raw) = fs::read_to_string(p.join("entry.toml")) else {
            continue;
        };
        if let Ok(parsed) = toml::from_str::<TrashEntry>(&raw) {
            out.push(parsed);
        }
    }
    out.sort_by(|a, b| {
        b.deleted_utc
            .cmp(&a.deleted_utc)
            .then_with(|| b.trash_id.cmp(&a.trash_id))
    });
    out
}

fn read_case_trash_payload_bytes(
    vault_root: &Path,
    case_id: &str,
    scope_kind: &str,
    item_id: &str,
    src_path: &Path,
) -> Result<Vec<u8>, String> {
    if let Ok(bytes) = crate::vault_crypto::read_vault_file_bytes(vault_root, src_path) {
        return Ok(bytes);
    }
    let raw = fs::read(src_path).map_err(|e| e.to_string())?;
    if !crate::vault_crypto::is_encrypted_blob(&raw) {
        return Ok(raw);
    }
    let sk = crate::vault_crypto::make_scope_key(scope_kind, case_id, Some(item_id));
    if let Some(ik) = crate::vault_crypto::get_active_item_key_in_root(vault_root, &sk)
        && let Ok(pt) = crate::vault_crypto::open_bytes(&raw, &ik)
    {
        return Ok(pt.to_vec());
    }
    let case_sk = crate::vault_crypto::make_scope_key("case", case_id, None);
    if let Some(ck) = crate::vault_crypto::get_active_item_key_in_root(vault_root, &case_sk)
        && let Ok(pt) = crate::vault_crypto::open_bytes(&raw, &ck)
    {
        return Ok(pt.to_vec());
    }
    Err("Trashed item is encrypted; unlock vault or item before restoring".to_string())
}

fn ensure_parent_case_for_restore(
    cases_root: &Path,
    case_id: &str,
    case_title: &str,
) -> Result<PathBuf, String> {
    let case_dir = cases_root.join(case_id);
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
    if !case_dir.exists() {
        fs::create_dir_all(case_dir.join("charts")).map_err(|e| e.to_string())?;
        let now = now_iso();
        let meta = CaseMetaFile {
            id: case_id.to_string(),
            title: if case_title.trim().is_empty() {
                case_id.to_string()
            } else {
                case_title.trim().to_string()
            },
            category: "person".to_string(),
            summary: String::new(),
            tags: Vec::new(),
            subject_pronouns: None,
            primary_chart_id: None,
            created_utc: now.clone(),
            updated_utc: now,
            family_links: Vec::new(),
            linked_charts: Vec::new(),
        };
        let txt = toml::to_string_pretty(&meta).map_err(|e| e.to_string())?;
        crate::vault_crypto::write_vault_file_bytes(
            &vault_root,
            &case_dir.join("case.toml"),
            txt.as_bytes(),
        )?;
    }
    Ok(case_dir)
}

fn bump_case_meta_on_restore(
    case_dir: &Path,
    restored_chart_id: Option<&str>,
) -> Result<(), String> {
    let vault_root = vault_root_from_case_dir(case_dir);
    let existing = load_investigation_case_from_dir(case_dir);
    let mut meta = ensure_case_meta(case_dir, existing.as_ref())?;
    if meta.primary_chart_id.is_none() {
        if let Some(cid) = restored_chart_id {
            meta.primary_chart_id = Some(cid.to_string());
        }
    }
    meta.updated_utc = now_iso();
    let txt = toml::to_string_pretty(&meta).map_err(|e| e.to_string())?;
    crate::vault_crypto::write_vault_file_bytes(
        &vault_root,
        &case_dir.join("case.toml"),
        txt.as_bytes(),
    )
}

fn has_chart_id_conflict(case_dir: &Path, chart_id: &str) -> bool {
    if case_dir
        .join("charts")
        .join(format!("{chart_id}.toml"))
        .exists()
    {
        return true;
    }
    load_investigation_case_from_dir(case_dir)
        .map(|c| c.charts.iter().any(|ch| ch.id == chart_id))
        .unwrap_or(false)
}

fn make_unique_chart_restore_id(case_dir: &Path, base_id: &str) -> String {
    let clean = slugify_filename(base_id, "chart");
    let mut candidate = format!("{clean}_restored");
    if !has_chart_id_conflict(case_dir, &candidate) {
        return candidate;
    }
    let mut idx = 2usize;
    loop {
        candidate = format!("{clean}_restored_{idx}");
        if !has_chart_id_conflict(case_dir, &candidate) {
            return candidate;
        }
        idx += 1;
    }
}

fn update_chart_id_in_toml_str(raw: &str, new_id: &str) -> Result<String, String> {
    if let Ok(mut rec) = toml::from_str::<CaseChartRecord>(raw) {
        rec.id = new_id.to_string();
        let val = TomlValue::try_from(&rec).map_err(|e| e.to_string())?;
        return toml::to_string_pretty(&val).map_err(|e| e.to_string());
    }
    let mut val: TomlValue = toml::from_str(raw).map_err(|e| e.to_string())?;
    if let Some(tbl) = val.as_table_mut() {
        tbl.insert("id".to_string(), TomlValue::String(new_id.to_string()));
    }
    toml::to_string_pretty(&val).map_err(|e| e.to_string())
}

fn restore_trashed_case(
    cases_root: &Path,
    entry: &TrashEntry,
    payload_dir: &Path,
) -> Result<TrashRestoreResult, String> {
    let src_case = payload_dir.join("case");
    if !src_case.is_dir() {
        return Err("Missing case payload in Recovery Bin".to_string());
    }
    let mut target_id = if is_safe_segment(&entry.case_id) {
        entry.case_id.clone()
    } else {
        "restored_case".to_string()
    };
    let mut target_dir = cases_root.join(&target_id);
    let mut renamed = false;
    if target_dir.exists() {
        target_id = unique_folder_name(cases_root, &target_id);
        target_dir = cases_root.join(&target_id);
        renamed = true;
    }
    fs::create_dir_all(cases_root).map_err(|e| e.to_string())?;
    move_dir_recursively(&src_case, &target_dir)?;
    if renamed {
        let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
        let meta_path = target_dir.join("case.toml");
        if let Ok(bytes) = crate::vault_crypto::read_vault_file_bytes(&vault_root, &meta_path)
            && let Ok(raw) = String::from_utf8(bytes)
        {
            if let Ok(mut meta) = toml::from_str::<CaseMetaFile>(&raw) {
                meta.id = target_id.clone();
                meta.updated_utc = now_iso();
                if let Ok(txt) = toml::to_string_pretty(&meta) {
                    crate::vault_crypto::write_vault_file_bytes(
                        &vault_root,
                        &meta_path,
                        txt.as_bytes(),
                    )?;
                }
            }
        }
    }
    Ok(TrashRestoreResult {
        entry: entry.clone(),
        restored_case_id: target_id.clone(),
        restored_item_id: target_id,
        restored_path: target_dir.to_string_lossy().to_string(),
        renamed_due_to_conflict: renamed,
    })
}

fn restore_trashed_chart(
    cases_root: &Path,
    entry: &TrashEntry,
    payload_dir: &Path,
) -> Result<TrashRestoreResult, String> {
    let case_id = if is_safe_segment(&entry.case_id) {
        entry.case_id.clone()
    } else {
        "restored_case".to_string()
    };
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
    let case_dir = ensure_parent_case_for_restore(cases_root, &case_id, &entry.case_title)?;
    let charts_dir = case_dir.join("charts");
    fs::create_dir_all(&charts_dir).map_err(|e| e.to_string())?;

    let structured_rel = if entry.original_rel_path.starts_with("charts/") {
        Some(payload_dir.join(&entry.original_rel_path))
    } else {
        let cand = payload_dir
            .join("charts")
            .join(format!("{}.toml", entry.item_id));
        if cand.is_file() { Some(cand) } else { None }
    };

    if let Some(src_toml) = structured_rel.filter(|p| p.is_file()) {
        let raw_bytes = read_case_trash_payload_bytes(
            &vault_root,
            &case_id,
            "chart",
            &entry.item_id,
            &src_toml,
        )?;
        let raw = String::from_utf8(raw_bytes)
            .map_err(|e| format!("Invalid UTF-8 in trashed chart: {e}"))?;
        let base_id = toml::from_str::<CaseChartRecord>(&raw)
            .map(|r| r.id)
            .unwrap_or_else(|_| entry.item_id.clone());
        let conflict = has_chart_id_conflict(&case_dir, &base_id);
        let final_id = if conflict {
            make_unique_chart_restore_id(&case_dir, &base_id)
        } else {
            base_id
        };
        let out_txt = if conflict {
            update_chart_id_in_toml_str(&raw, &final_id)?
        } else {
            raw
        };
        let dest_path = charts_dir.join(format!("{final_id}.toml"));
        crate::vault_crypto::write_vault_file_bytes(&vault_root, &dest_path, out_txt.as_bytes())?;
        bump_case_meta_on_restore(&case_dir, Some(&final_id))?;
        return Ok(TrashRestoreResult {
            entry: entry.clone(),
            restored_case_id: case_id,
            restored_item_id: final_id,
            restored_path: dest_path.to_string_lossy().to_string(),
            renamed_due_to_conflict: conflict,
        });
    }

    let src_legacy = payload_dir.join(&entry.original_rel_path);
    if !src_legacy.is_file() {
        return Err("Missing chart payload in Recovery Bin".to_string());
    }
    let conflict = has_chart_id_conflict(&case_dir, &entry.item_id);
    if !conflict {
        let dest = case_dir.join(&entry.original_rel_path);
        let bytes = read_case_trash_payload_bytes(
            &vault_root,
            &case_id,
            "chart",
            &entry.item_id,
            &src_legacy,
        )?;
        crate::vault_crypto::write_vault_file_bytes(&vault_root, &dest, &bytes)?;
        for extra in &entry.extra_rel_paths {
            let ep = payload_dir.join(extra);
            if ep.is_file() {
                if let Ok(eb) = read_case_trash_payload_bytes(
                    &vault_root,
                    &case_id,
                    "chart",
                    &entry.item_id,
                    &ep,
                ) {
                    let _ = crate::vault_crypto::write_vault_file_bytes(
                        &vault_root,
                        &case_dir.join(extra),
                        &eb,
                    );
                }
            }
        }
        bump_case_meta_on_restore(&case_dir, Some(&entry.item_id))?;
        return Ok(TrashRestoreResult {
            entry: entry.clone(),
            restored_case_id: case_id,
            restored_item_id: entry.item_id.clone(),
            restored_path: dest.to_string_lossy().to_string(),
            renamed_due_to_conflict: false,
        });
    }

    let final_id = make_unique_chart_restore_id(&case_dir, &entry.item_id);
    let mut rec =
        parse_legacy_chart_toml(&vault_root, &src_legacy, &entry.case_title).ok_or_else(|| {
            "Failed to parse legacy chart payload for collision-safe restore".to_string()
        })?;
    rec.id = final_id.clone();
    let dest = charts_dir.join(format!("{final_id}.toml"));
    save_chart_record_toml(&dest, &rec)?;
    bump_case_meta_on_restore(&case_dir, Some(&final_id))?;
    Ok(TrashRestoreResult {
        entry: entry.clone(),
        restored_case_id: case_id,
        restored_item_id: final_id,
        restored_path: dest.to_string_lossy().to_string(),
        renamed_due_to_conflict: true,
    })
}

trait TrashedStructuredItem: Sized {
    fn item_id(&self) -> &str;
    fn set_item_id(&mut self, id: String);
    fn decode(bytes: &[u8]) -> Result<Self, String>;
    fn encode(&self) -> Result<Vec<u8>, String>;
}

impl TrashedStructuredItem for CaseSheet {
    fn item_id(&self) -> &str {
        &self.id
    }
    fn set_item_id(&mut self, id: String) {
        self.id = id;
    }
    fn decode(bytes: &[u8]) -> Result<Self, String> {
        let raw = String::from_utf8(bytes.to_vec())
            .map_err(|e| format!("Invalid UTF-8 in trashed sheet: {e}"))?;
        toml::from_str(&raw).map_err(|e| e.to_string())
    }
    fn encode(&self) -> Result<Vec<u8>, String> {
        toml::to_string_pretty(self)
            .map(|s| s.into_bytes())
            .map_err(|e| e.to_string())
    }
}

impl TrashedStructuredItem for CaseNote {
    fn item_id(&self) -> &str {
        &self.id
    }
    fn set_item_id(&mut self, id: String) {
        self.id = id;
    }
    fn decode(bytes: &[u8]) -> Result<Self, String> {
        let raw = String::from_utf8(bytes.to_vec())
            .map_err(|e| format!("Invalid UTF-8 in trashed note: {e}"))?;
        toml::from_str(&raw).map_err(|e| e.to_string())
    }
    fn encode(&self) -> Result<Vec<u8>, String> {
        toml::to_string_pretty(self)
            .map(|s| s.into_bytes())
            .map_err(|e| e.to_string())
    }
}

impl TrashedStructuredItem for SavedZrPage {
    fn item_id(&self) -> &str {
        &self.id
    }
    fn set_item_id(&mut self, id: String) {
        self.id = id;
    }
    fn decode(bytes: &[u8]) -> Result<Self, String> {
        let raw = String::from_utf8(bytes.to_vec())
            .map_err(|e| format!("Invalid UTF-8 in trashed ZR page: {e}"))?;
        toml::from_str(&raw).map_err(|e| e.to_string())
    }
    fn encode(&self) -> Result<Vec<u8>, String> {
        toml::to_string_pretty(self)
            .map(|s| s.into_bytes())
            .map_err(|e| e.to_string())
    }
}

impl TrashedStructuredItem for SavedCalculationRecord {
    fn item_id(&self) -> &str {
        &self.id
    }
    fn set_item_id(&mut self, id: String) {
        self.id = id;
    }
    fn decode(bytes: &[u8]) -> Result<Self, String> {
        serde_json::from_slice(bytes)
            .map_err(|e| format!("Invalid trashed .pcalc.json calculation: {e}"))
    }
    fn encode(&self) -> Result<Vec<u8>, String> {
        serde_json::to_vec_pretty(self).map_err(|e| e.to_string())
    }
}

fn restore_trashed_structured_item<T: TrashedStructuredItem>(
    cases_root: &Path,
    entry: &TrashEntry,
    payload_dir: &Path,
    scope_kind: &str,
    subdir: &str,
    prefix: &str,
    ext: &str,
) -> Result<TrashRestoreResult, String> {
    let case_id = if is_safe_segment(&entry.case_id) {
        entry.case_id.clone()
    } else {
        "restored_case".to_string()
    };
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
    let case_dir = ensure_parent_case_for_restore(cases_root, &case_id, &entry.case_title)?;
    let target_dir = case_dir.join(subdir);
    fs::create_dir_all(&target_dir).map_err(|e| e.to_string())?;

    let src = payload_dir.join(&entry.original_rel_path);
    let raw_bytes =
        read_case_trash_payload_bytes(&vault_root, &case_id, scope_kind, &entry.item_id, &src)?;
    let mut item = T::decode(&raw_bytes)?;
    let mut dest = target_dir.join(format!("{}.{ext}", item.item_id()));
    let mut renamed = false;
    if dest.exists() {
        let next_id = unique_item_id_ext(&target_dir, item.item_id(), prefix, ext);
        item.set_item_id(next_id);
        dest = target_dir.join(format!("{}.{ext}", item.item_id()));
        renamed = true;
    }
    let out = item.encode()?;
    crate::vault_crypto::write_vault_file_bytes(&vault_root, &dest, &out)?;
    bump_case_meta_on_restore(&case_dir, None)?;
    Ok(TrashRestoreResult {
        entry: entry.clone(),
        restored_case_id: case_id,
        restored_item_id: item.item_id().to_string(),
        restored_path: dest.to_string_lossy().to_string(),
        renamed_due_to_conflict: renamed,
    })
}

fn restore_trashed_media(
    cases_root: &Path,
    entry: &TrashEntry,
    payload_dir: &Path,
) -> Result<TrashRestoreResult, String> {
    let case_id = if is_safe_segment(&entry.case_id) {
        entry.case_id.clone()
    } else {
        "restored_case".to_string()
    };
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
    let case_dir = ensure_parent_case_for_restore(cases_root, &case_id, &entry.case_title)?;
    let media_dir = case_dir.join("media");
    fs::create_dir_all(&media_dir).map_err(|e| e.to_string())?;

    let item_raw =
        fs::read_to_string(payload_dir.join("media_item.toml")).map_err(|e| e.to_string())?;
    let mut item = toml::from_str::<CaseMediaItem>(&item_raw).map_err(|e| e.to_string())?;

    let manifest_path = media_dir.join("manifest.toml");
    let mut manifest: MediaManifestFile = if manifest_path.is_file() {
        let mbytes = crate::vault_crypto::read_vault_file_bytes(&vault_root, &manifest_path)
            .map_err(|e| format!("Cannot read locked media manifest: {e}"))?;
        String::from_utf8(mbytes)
            .ok()
            .and_then(|s| toml::from_str(&s).ok())
            .unwrap_or_default()
    } else {
        MediaManifestFile::default()
    };

    let mut renamed = false;
    if manifest.items.iter().any(|m| m.id == item.id) {
        let mut idx = 2usize;
        let base_id = item.id.clone();
        while manifest
            .items
            .iter()
            .any(|m| m.id == format!("{base_id}_r{idx}"))
        {
            idx += 1;
        }
        item.id = format!("{base_id}_r{idx}");
        renamed = true;
    }

    let src_blob = payload_dir.join(&entry.original_rel_path);
    let src_fname = src_blob
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or(&entry.item_id);
    let orig_fname = item.filename.replace(['/', '\\', '\0'], "_");
    let mut dest_name = format!("{}_{}", item.id, orig_fname);
    let mut counter = 2usize;
    while media_dir.join(&dest_name).exists() {
        dest_name = format!("{}_{counter}_{}", item.id, orig_fname);
        counter += 1;
    }
    let dest_blob = media_dir.join(&dest_name);
    if src_blob.is_file() {
        let bytes =
            read_case_trash_payload_bytes(&vault_root, &case_id, "media", src_fname, &src_blob)?;
        item.size_bytes = bytes.len() as u64;
        crate::vault_crypto::write_vault_file_bytes(&vault_root, &dest_blob, &bytes)?;
    }
    item.rel_path = format!("media/{dest_name}");
    item.abs_path = dest_blob.to_string_lossy().to_string();

    let restored_id = item.id.clone();
    manifest.items.push(item);
    let mtxt = toml::to_string_pretty(&manifest).map_err(|e| e.to_string())?;
    crate::vault_crypto::write_vault_file_bytes(&vault_root, &manifest_path, mtxt.as_bytes())?;
    bump_case_meta_on_restore(&case_dir, None)?;

    Ok(TrashRestoreResult {
        entry: entry.clone(),
        restored_case_id: case_id,
        restored_item_id: restored_id,
        restored_path: dest_blob.to_string_lossy().to_string(),
        renamed_due_to_conflict: renamed,
    })
}

pub fn restore_trash_item_in_cases_dir(
    cases_root: &Path,
    trash_id: &str,
) -> Result<TrashRestoreResult, String> {
    if !is_safe_segment(trash_id) {
        return Err("Invalid trash_id".to_string());
    }
    let trash_root = trash_dir_for_cases_dir(cases_root);
    let entry_dir = trash_root.join(trash_id);
    if !entry_dir.is_dir() {
        return Err(format!("Recovery Bin item '{trash_id}' not found"));
    }
    let raw = fs::read_to_string(entry_dir.join("entry.toml")).map_err(|e| e.to_string())?;
    let entry: TrashEntry = toml::from_str(&raw).map_err(|e| e.to_string())?;
    let payload_dir = entry_dir.join("payload");

    let res = match entry.kind.as_str() {
        "case" => restore_trashed_case(cases_root, &entry, &payload_dir)?,
        "chart" | "chart_revision" => restore_trashed_chart(cases_root, &entry, &payload_dir)?,
        "note" => restore_trashed_structured_item::<CaseNote>(
            cases_root,
            &entry,
            &payload_dir,
            "note",
            "notes",
            "note",
            "toml",
        )?,
        "zr_page" => restore_trashed_structured_item::<SavedZrPage>(
            cases_root,
            &entry,
            &payload_dir,
            "zr_page",
            "zr",
            "zr",
            "toml",
        )?,
        "calculation" => restore_trashed_structured_item::<SavedCalculationRecord>(
            cases_root,
            &entry,
            &payload_dir,
            "calculation",
            "calculations",
            "calc",
            CALCULATION_FILE_EXTENSION,
        )?,
        "sheet" => restore_trashed_structured_item::<CaseSheet>(
            cases_root,
            &entry,
            &payload_dir,
            "sheet",
            "sheets",
            "sheet",
            "toml",
        )?,
        "media" => restore_trashed_media(cases_root, &entry, &payload_dir)?,
        other => return Err(format!("Unsupported Recovery Bin entry kind: {other}")),
    };

    let _ = fs::remove_dir_all(&entry_dir);
    Ok(res)
}

pub(crate) fn purge_trash_item_in_cases_dir(
    cases_root: &Path,
    trash_id: &str,
) -> Result<(), String> {
    if !is_safe_segment(trash_id) {
        return Err("Invalid trash_id".to_string());
    }
    let entry_dir = trash_dir_for_cases_dir(cases_root).join(trash_id);
    if !entry_dir.exists() {
        return Err(format!("Recovery Bin item '{trash_id}' not found"));
    }
    fs::remove_dir_all(&entry_dir).map_err(|e| e.to_string())
}

pub(crate) fn empty_trash_in_cases_dir(cases_root: &Path) -> Result<usize, String> {
    let trash_root = trash_dir_for_cases_dir(cases_root);
    if !trash_root.exists() {
        return Ok(0);
    }
    let mut removed = 0usize;
    let entries = fs::read_dir(&trash_root).map_err(|e| e.to_string())?;
    for entry in entries.flatten() {
        let p = entry.path();
        if p.is_dir() {
            fs::remove_dir_all(&p).map_err(|e| e.to_string())?;
            removed += 1;
        } else if p.is_file() {
            fs::remove_file(&p).map_err(|e| e.to_string())?;
        }
    }
    Ok(removed)
}

// ── Metadata, Decrypted Media Bytes & Contact vCard Helpers ───────────────────

fn mutate_chart_record_in_dir(
    cases_root: &Path,
    case_id: &str,
    chart_id: &str,
    mutate: impl FnOnce(&mut CaseChartRecord),
) -> Result<InvestigationCase, String> {
    if !is_safe_segment(case_id) || !is_safe_segment(chart_id) {
        return Err("Invalid identifier".to_string());
    }
    if let Some(home) = linked_home_case(cases_root, case_id, chart_id) {
        let res = mutate_chart_record_in_dir(cases_root, &home, chart_id, mutate);
        return reload_linking_case(res, cases_root, case_id);
    }
    let case_dir = cases_root.join(case_id);
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
    let existing = load_investigation_case_from_dir(&case_dir)
        .ok_or_else(|| format!("Case '{case_id}' not found"))?;
    if existing.is_locked {
        return Err(format!(
            "Case '{case_id}' is locked; unlock before updating"
        ));
    }
    let chart_path = case_dir.join("charts").join(format!("{chart_id}.toml"));
    let mut rec: CaseChartRecord = if chart_path.is_file() {
        crate::vault_crypto::read_vault_toml(&vault_root, &chart_path)
            .map_err(|e| format!("Failed reading chart '{chart_id}': {e}"))?
    } else if let Some(found) = existing.charts.iter().find(|c| c.id == chart_id) {
        if found.is_locked {
            return Err(format!(
                "Chart '{chart_id}' is locked; unlock before updating"
            ));
        }
        found.clone()
    } else {
        return Err(format!("Chart '{chart_id}' not found in case '{case_id}'"));
    };

    mutate(&mut rec);

    fs::create_dir_all(case_dir.join("charts")).map_err(|e| e.to_string())?;
    save_chart_record_toml(&chart_path, &rec)?;
    let _ = ensure_case_meta(&case_dir, Some(&existing))?;
    bump_case_meta_on_restore(&case_dir, None)?;

    get_case_in_dir(cases_root, case_id).ok_or_else(|| "Failed to reload case".to_string())
}

pub(crate) fn update_chart_metadata_in_dir(
    cases_root: &Path,
    case_id: &str,
    chart_id: &str,
    subject_designation: Option<&str>,
    alerts_opt_in: Option<Option<bool>>,
    contact_info: Option<Option<crate::contacts::ChartContactInfo>>,
    prefer_user_defaults: Option<bool>,
) -> Result<InvestigationCase, String> {
    mutate_chart_record_in_dir(cases_root, case_id, chart_id, |rec| {
        if let Some(desig) = subject_designation {
            rec.subject_designation = normalize_subject_designation(Some(desig), &rec.role);
        }
        if let Some(opt) = alerts_opt_in {
            rec.alerts_opt_in = opt;
        }
        if let Some(ci) = contact_info {
            rec.contact_info = ci.and_then(|c| c.sanitized().into_opt());
        }
        if let Some(pref) = prefer_user_defaults {
            rec.prefer_user_defaults = pref;
        }
    })
}

pub(crate) fn set_chart_varga_in_dir(
    cases_root: &Path,
    case_id: &str,
    chart_id: &str,
    varga_division: &str,
    varga_conventions: Option<&crate::vedic::varga::VargaConventions>,
) -> Result<InvestigationCase, String> {
    let norm = crate::vedic::varga::VargaDivision::from_code(varga_division)?
        .code()
        .to_string();
    mutate_chart_record_in_dir(cases_root, case_id, chart_id, |rec| {
        rec.varga_division = if norm == "D1" { None } else { Some(norm) };
        if let Some(conv) = varga_conventions {
            rec.varga_conventions = Some(conv.clone());
        }
    })
}

/// Longest spoken description a chart photo may carry.
pub const MAX_CHART_PHOTO_ALT_CHARS: usize = 300;

fn checked_photo_alt(alt_text: &str) -> Result<String, String> {
    let alt = alt_text.trim();
    if alt.chars().count() > MAX_CHART_PHOTO_ALT_CHARS {
        return Err(format!(
            "Photo description is too long (max {MAX_CHART_PHOTO_ALT_CHARS} characters)"
        ));
    }
    Ok(alt.to_string())
}

pub fn set_chart_photo(
    case_id: &str,
    chart_id: &str,
    media_id: Option<&str>,
    alt_text: &str,
) -> Result<InvestigationCase, String> {
    set_chart_photo_in_dir(&resolve_vault_cases_dir(), case_id, chart_id, media_id, alt_text)
}

/// Sets (`media_id` = an image of the same case) or clears (`None`) a chart's photo.
pub(crate) fn set_chart_photo_in_dir(
    cases_root: &Path,
    case_id: &str,
    chart_id: &str,
    media_id: Option<&str>,
    alt_text: &str,
) -> Result<InvestigationCase, String> {
    // A linked chart's photo lives in its home case's media.
    if let Some(home) = linked_home_case(cases_root, case_id, chart_id) {
        let res = set_chart_photo_in_dir(cases_root, &home, chart_id, media_id, alt_text);
        return reload_linking_case(res, cases_root, case_id);
    }
    let photo = match media_id.map(str::trim).filter(|s| !s.is_empty()) {
        None => None,
        Some(mid) => {
            let alt_text = checked_photo_alt(alt_text)?;
            let case = get_case_in_dir(cases_root, case_id)
                .ok_or_else(|| format!("Case '{case_id}' not found"))?;
            if case.is_locked {
                return Err(format!("Case '{case_id}' is locked; unlock before updating"));
            }
            let item = case
                .media
                .iter()
                .find(|m| m.id == mid)
                .ok_or_else(|| format!("Media item '{mid}' not found in case '{case_id}'"))?;
            if item.media_kind != "image" {
                return Err(format!("'{}' is not an image", item.filename));
            }
            Some(ChartPhoto { media_id: mid.to_string(), alt_text })
        }
    };
    mutate_chart_record_in_dir(cases_root, case_id, chart_id, |rec| rec.photo = photo)
}

pub fn import_chart_photo(
    case_id: &str,
    chart_id: &str,
    source_path: &str,
    display_name: Option<&str>,
    alt_text: &str,
) -> Result<InvestigationCase, String> {
    import_chart_photo_in_dir(
        &resolve_vault_cases_dir(),
        case_id,
        chart_id,
        source_path,
        display_name,
        alt_text,
    )
}

/// Copies an image file into the case's media and makes it the chart's photo.
pub(crate) fn import_chart_photo_in_dir(
    cases_root: &Path,
    case_id: &str,
    chart_id: &str,
    source_path: &str,
    display_name: Option<&str>,
    alt_text: &str,
) -> Result<InvestigationCase, String> {
    if let Some(home) = linked_home_case(cases_root, case_id, chart_id) {
        let res =
            import_chart_photo_in_dir(cases_root, &home, chart_id, source_path, display_name, alt_text);
        return reload_linking_case(res, cases_root, case_id);
    }
    let alt_text = checked_photo_alt(alt_text)?;
    let name = display_name
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .or_else(|| Path::new(source_path.trim()).file_name().and_then(|s| s.to_str()))
        .unwrap_or("");
    if infer_media_kind(name) != "image" {
        return Err(format!("'{name}' is not an image"));
    }
    let before = get_case_in_dir(cases_root, case_id)
        .ok_or_else(|| format!("Case '{case_id}' not found"))?;
    if !before.charts.iter().any(|c| c.id == chart_id) {
        return Err(format!("Chart '{chart_id}' not found in case '{case_id}'"));
    }
    let after =
        attach_case_media_with_name_in_dir(cases_root, case_id, source_path, &alt_text, display_name)?;
    let new_id = after
        .media
        .iter()
        .find(|m| !before.media.iter().any(|b| b.id == m.id))
        .map(|m| m.id.clone())
        .ok_or_else(|| "Imported photo missing from case media".to_string())?;
    set_chart_photo_in_dir(cases_root, case_id, chart_id, Some(&new_id), &alt_text).inspect_err(
        |_| {
            let _ = delete_case_media_in_dir(cases_root, case_id, &new_id);
        },
    )
}

/// A chart's photo travelling with the chart outside its case: a move or copy to
/// another case, a `.parabola` bundle (Quick Share, AirDrop, Files) or a LAN
/// handoff. Never put in QR codes or chart codes.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SharedChartPhoto {
    pub filename: String,
    #[serde(default)]
    pub alt_text: String,
    pub data_base64: String,
}

/// The chart's photo as bytes, or `None` when it has none. Fails when the case
/// is locked, so a locked image never leaves the vault.
pub fn export_chart_photo_in_dir(
    cases_root: &Path,
    case_id: &str,
    chart_id: &str,
) -> Result<Option<SharedChartPhoto>, String> {
    if let Some(home) = linked_home_case(cases_root, case_id, chart_id) {
        return export_chart_photo_in_dir(cases_root, &home, chart_id);
    }
    let case = get_case_in_dir(cases_root, case_id)
        .ok_or_else(|| format!("Case '{case_id}' not found"))?;
    let Some(photo) = case
        .charts
        .iter()
        .find(|c| c.id == chart_id)
        .and_then(|c| c.photo.clone())
    else {
        return Ok(None);
    };
    let (item, bytes) = match read_case_media_bytes_in_dir(cases_root, case_id, &photo.media_id) {
        Ok(v) => v,
        // A photo whose image is gone just isn't sent.
        Err(_) if !case.is_locked => return Ok(None),
        Err(e) => return Err(e),
    };
    Ok(Some(SharedChartPhoto {
        filename: item.filename,
        alt_text: photo.alt_text,
        data_base64: crate::codec::encode_base64_standard(&bytes),
    }))
}

/// Adds a received photo to the case's media and sets it on the chart.
pub fn apply_shared_chart_photo_in_dir(
    cases_root: &Path,
    case_id: &str,
    chart_id: &str,
    photo: &SharedChartPhoto,
) -> Result<InvestigationCase, String> {
    let alt_text = checked_photo_alt(&photo.alt_text)?;
    let name = Path::new(photo.filename.trim())
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("")
        .to_string();
    if infer_media_kind(&name) != "image" {
        return Err(format!("'{name}' is not an image"));
    }
    let before = get_case_in_dir(cases_root, case_id)
        .ok_or_else(|| format!("Case '{case_id}' not found"))?;
    let after = attach_case_media_bytes_in_dir(cases_root, case_id, &name, &photo.data_base64, &alt_text)?;
    let new_id = after
        .media
        .iter()
        .find(|m| !before.media.iter().any(|b| b.id == m.id))
        .map(|m| m.id.clone())
        .ok_or_else(|| "Received photo missing from case media".to_string())?;
    set_chart_photo_in_dir(cases_root, case_id, chart_id, Some(&new_id), &alt_text).inspect_err(|_| {
        let _ = delete_case_media_in_dir(cases_root, case_id, &new_id);
    })
}

/// The media items holding the photos of `chart_ids` in a case, with a media
/// manifest listing only those items (for chart-scoped backups, so a shared
/// chart brings its photo but none of the case's other files).
pub(crate) fn chart_photo_media_for_backup(
    cases_root: &Path,
    case_id: &str,
    chart_ids: &[String],
) -> Option<(Vec<CaseMediaItem>, String)> {
    let case = get_case_in_dir(cases_root, case_id)?;
    if case.is_locked {
        return None;
    }
    let items: Vec<CaseMediaItem> = case
        .charts
        .iter()
        .filter(|c| chart_ids.iter().any(|id| id == &c.id))
        .filter_map(|c| c.photo.as_ref())
        .filter_map(|p| case.media.iter().find(|m| m.id == p.media_id).cloned())
        .collect();
    if items.is_empty() {
        return None;
    }
    let manifest = MediaManifestFile {
        items: items.iter().cloned().map(|mut m| { m.abs_path.clear(); m }).collect(),
        last_media_num: 0,
    };
    toml::to_string_pretty(&manifest).ok().map(|t| (items, t))
}

pub fn read_case_media_bytes(
    case_id: &str,
    media_id: &str,
) -> Result<(CaseMediaItem, Vec<u8>), String> {
    read_case_media_bytes_in_dir(&resolve_vault_cases_dir(), case_id, media_id)
}

pub(crate) fn read_case_media_bytes_in_dir(
    cases_root: &Path,
    case_id: &str,
    media_id: &str,
) -> Result<(CaseMediaItem, Vec<u8>), String> {
    if !is_safe_segment(case_id) || !is_safe_segment(media_id) {
        return Err("Invalid identifier".to_string());
    }
    let case = get_case_in_dir(cases_root, case_id)
        .ok_or_else(|| format!("Case '{case_id}' not found"))?;
    if case.is_locked {
        return Err(format!("Case '{case_id}' is locked"));
    }
    let item = case
        .media
        .into_iter()
        .find(|m| m.id == media_id)
        .ok_or_else(|| format!("Media item '{media_id}' not found"))?;
    if item.is_locked {
        return Err(format!(
            "Media item '{}' is locked; unlock to view",
            item.filename
        ));
    }
    let vault_root = crate::vault_crypto::vault_root_from_cases_dir(cases_root);
    let abs = cases_root.join(case_id).join(&item.rel_path);
    let bytes = crate::vault_crypto::read_vault_file_bytes(&vault_root, &abs)
        .map_err(|e| format!("Cannot read media '{}': {e}", item.filename))?;
    Ok((item, bytes))
}

pub fn export_chart_vcard(case_id: &str, chart_id: &str) -> Result<String, String> {
    export_chart_vcard_in_dir(&resolve_vault_cases_dir(), case_id, chart_id)
}

pub(crate) fn export_chart_vcard_in_dir(
    cases_root: &Path,
    case_id: &str,
    chart_id: &str,
) -> Result<String, String> {
    let case = get_case_in_dir(cases_root, case_id)
        .ok_or_else(|| format!("Case '{case_id}' not found"))?;
    if case.is_locked {
        return Err(format!("Case '{case_id}' is locked"));
    }
    let rec = case
        .charts
        .iter()
        .find(|c| c.id == chart_id)
        .ok_or_else(|| format!("Chart '{chart_id}' not found in case '{case_id}'"))?;
    if rec.is_locked {
        return Err(format!("Chart '{chart_id}' is locked"));
    }
    let info = rec.contact_info.clone().unwrap_or_default();
    let (birth_year, birth_month, birth_day) = if rec.year != 0 {
        (Some(rec.year), rec.month, rec.day)
    } else {
        (None, None, None)
    };
    Ok(crate::contacts::export_vcard(
        &rec.label,
        &info,
        birth_year,
        birth_month,
        birth_day,
        Some(rec.subject_designation.as_str()),
        rec.pronouns.as_deref(),
    ))
}

pub fn import_contacts_vcf_to_cases(
    vcf_raw: &str,
    default_designation: Option<&str>,
    attach_case_id: Option<&str>,
) -> Result<Vec<InvestigationCase>, String> {
    import_contacts_vcf_to_cases_in_dir(
        &resolve_vault_cases_dir(),
        vcf_raw,
        default_designation,
        attach_case_id,
    )
}

pub(crate) fn import_contacts_vcf_to_cases_in_dir(
    cases_root: &Path,
    vcf_raw: &str,
    default_designation: Option<&str>,
    attach_case_id: Option<&str>,
) -> Result<Vec<InvestigationCase>, String> {
    let records = crate::contacts::parse_vcard_contacts(vcf_raw)?;
    if records.is_empty() {
        return Err("No valid VCARD contacts found in input".to_string());
    }
    let desig = normalize_subject_designation(default_designation, "natal");

    if let Some(cid) = attach_case_id.map(str::trim).filter(|s| !s.is_empty()) {
        let existing = get_case_in_dir(cases_root, cid)
            .ok_or_else(|| format!("Target case '{cid}' not found"))?;
        if existing.is_locked {
            return Err(format!("Target case '{cid}' is locked"));
        }
        // If single contact without birthdate and case has a primary/single chart with empty contact, attach cleanly
        if records.len() == 1
            && records[0].birth_year.is_none()
            && let Some(target_chart) = existing
                .primary_chart_id
                .as_ref()
                .and_then(|pid| existing.charts.iter().find(|c| &c.id == pid))
                .or_else(|| existing.charts.first())
                .filter(|c| !c.is_locked)
        {
            let updated = update_chart_metadata_in_dir(
                cases_root,
                cid,
                &target_chart.id,
                Some(&desig),
                None,
                Some(records[0].contact_info.clone().into_opt()),
                None,
            )?;
            return Ok(vec![updated]);
        }

        let mut last_case = existing;
        for rec in records {
            let input = CaseChartInput {
                label: rec.display_name,
                role: "natal".to_string(),
                pronouns: rec.pronouns,
                year: rec.birth_year.unwrap_or(2000),
                month: rec.birth_month,
                day: rec.birth_day,
                time_type: "UNKNOWN".to_string(),
                subject_designation: Some(desig.clone()),
                contact_info: rec.contact_info.into_opt(),
                rodden_rating: rec.birth_year.is_none().then(|| "X".to_string()),
                source_format: Some("vcard".to_string()),
                ..Default::default()
            };
            last_case = upsert_case_chart_in_dir(cases_root, cid, input)?;
        }
        return Ok(vec![last_case]);
    }

    let mut created = Vec::with_capacity(records.len());
    for rec in records {
        let title = rec.display_name.clone();
        let pronouns = rec.pronouns.clone();
        let summary = if rec.birth_year.is_none() {
            "Imported contact — add birth date/time/location to cast full natal chart".to_string()
        } else {
            String::new()
        };
        let chart = CaseChartInput {
            label: title.clone(),
            role: "natal".to_string(),
            pronouns: pronouns.clone(),
            year: rec.birth_year.unwrap_or(2000),
            month: rec.birth_month,
            day: rec.birth_day,
            time_type: "UNKNOWN".to_string(),
            subject_designation: Some(desig.clone()),
            contact_info: rec.contact_info.into_opt(),
            rodden_rating: rec.birth_year.is_none().then(|| "X".to_string()),
            source_format: Some("vcard".to_string()),
            ..Default::default()
        };
        let case = create_case_in_dir(
            cases_root,
            &title,
            "person",
            &summary,
            vec!["contact".to_string()],
            pronouns,
            Some(chart),
        )?;
        created.push(case);
    }
    Ok(created)
}

pub fn save_case_calculation(
    case_id: &str,
    calculation: SavedCalculationRecord,
) -> Result<InvestigationCase, String> {
    save_case_calculation_in_dir(&resolve_vault_cases_dir(), case_id, calculation)
}

pub(crate) fn save_case_calculation_in_dir(
    cases_root: &Path,
    case_id: &str,
    mut calculation: SavedCalculationRecord,
) -> Result<InvestigationCase, String> {
    let (case_dir, vault_root, _, mut meta) = open_mutable_case(cases_root, case_id, "editing")?;
    let calc_dir = case_dir.join("calculations");
    fs::create_dir_all(&calc_dir).map_err(|e| e.to_string())?;

    let id = if is_safe_segment(&calculation.id) {
        let (_, c_locked) = crate::vault_crypto::is_item_locked_in_root(
            &vault_root,
            "calculation",
            case_id,
            Some(&calculation.id),
        );
        if c_locked {
            return Err(format!(
                "Calculation '{}' is locked; unlock before updating",
                calculation.id
            ));
        }
        calculation.id.clone()
    } else {
        unique_item_id_ext(
            &calc_dir,
            &calculation.title,
            "calc",
            CALCULATION_FILE_EXTENSION,
        )
    };
    let now = now_iso();
    calculation.id = id.clone();
    calculation.format = crate::script_model::SCRIPT_RESULT_FORMAT.to_string();
    if calculation.language_version.trim().is_empty() {
        calculation.language_version = crate::script_model::SCRIPT_LANGUAGE_VERSION.to_string();
    }
    if calculation.created_utc.trim().is_empty() {
        calculation.created_utc = now;
    }
    calculation.updated_utc = now_iso();
    calculation.is_encrypted = false;
    calculation.is_locked = false;

    let bytes = serde_json::to_vec_pretty(&calculation).map_err(|e| e.to_string())?;
    let path = calc_dir.join(format!("{id}.{CALCULATION_FILE_EXTENSION}"));
    crate::vault_crypto::write_vault_file_bytes(&vault_root, &path, &bytes)?;

    commit_case_meta_updated(cases_root, &vault_root, &case_dir, case_id, &mut meta)
}

pub fn delete_case_calculation(case_id: &str, calc_id: &str) -> Result<InvestigationCase, String> {
    delete_case_calculation_in_dir(&resolve_vault_cases_dir(), case_id, calc_id)
}

pub fn delete_case_calculation_in_dir(
    cases_root: &Path,
    case_id: &str,
    calc_id: &str,
) -> Result<InvestigationCase, String> {
    let rel = format!("calculations/{calc_id}.{CALCULATION_FILE_EXTENSION}");
    delete_case_item_to_trash(
        cases_root,
        case_id,
        calc_id,
        "calculation",
        "calc",
        &rel,
        |plain| {
            serde_json::from_slice::<SavedCalculationRecord>(plain)
                .map(|c| c.title)
                .ok()
        },
    )
}

/// Saves an executed script's result as a `.pcalc.json` calculation in a Case
/// (a new Case when `case_id` is `None`).
pub fn save_script_result_to_case_in_dir(
    cases_root: &Path,
    exec_res: crate::script_model::ScriptExecutionResult,
    case_id: Option<&str>,
    case_title: Option<&str>,
    calc_title: Option<&str>,
    notes: Option<&str>,
) -> Result<(InvestigationCase, SavedCalculationRecord, bool), String> {
    let effective_calc_title = calc_title
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&exec_res.title)
        .to_string();

    let mut created_new_case = false;
    let target_case_id = match case_id.map(str::trim).filter(|s| !s.is_empty()) {
        Some(cid) => {
            if !is_safe_segment(cid) {
                return Err("Invalid case_id".to_string());
            }
            if get_case_in_dir(cases_root, cid).is_none() {
                return Err(format!("Case '{cid}' not found"));
            }
            cid.to_string()
        }
        None => {
            let new_title = case_title
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .unwrap_or(&effective_calc_title);
            let created = create_case_in_dir(
                cases_root,
                new_title,
                "investigation",
                &format!("PARABOLA PowerGlove calculation: {}", exec_res.summary),
                vec!["script".to_string(), "custom-calculation".to_string()],
                None,
                None,
            )?;
            created_new_case = true;
            created.id
        }
    };

    let calc_dir = cases_root.join(&target_case_id).join("calculations");
    fs::create_dir_all(&calc_dir).map_err(|e| e.to_string())?;
    let calc_id = unique_item_id_ext(
        &calc_dir,
        &effective_calc_title,
        "calc",
        CALCULATION_FILE_EXTENSION,
    );
    let now = now_iso();
    let rec = SavedCalculationRecord {
        format: exec_res.format.clone(),
        id: calc_id.clone(),
        title: effective_calc_title,
        script_source: exec_res.script_source,
        language_version: exec_res.language_version,
        created_utc: now.clone(),
        updated_utc: now,
        duration_ms: exec_res.duration_ms,
        steps_evaluated: exec_res.steps_evaluated,
        hit_count: exec_res.hit_count,
        summary: exec_res.summary,
        config: exec_res.config,
        charts: exec_res.charts,
        sections: exec_res.sections,
        warnings: exec_res.warnings,
        notes: notes.unwrap_or("").trim().to_string(),
        is_encrypted: false,
        is_locked: false,
    };

    let updated_case = save_case_calculation_in_dir(cases_root, &target_case_id, rec)?;
    let saved_rec = updated_case
        .calculations
        .iter()
        .find(|c| c.id == calc_id)
        .cloned()
        .ok_or_else(|| "Saved calculation missing after write".to_string())?;
    Ok((updated_case, saved_rec, created_new_case))
}

pub fn export_case_calculation(
    case_id: &str,
    calc_id: &str,
    output_path: &str,
) -> Result<(String, usize), String> {
    export_case_calculation_in_dir(&resolve_vault_cases_dir(), case_id, calc_id, output_path)
}

pub fn export_case_calculation_in_dir(
    cases_root: &Path,
    case_id: &str,
    calc_id: &str,
    output_path: &str,
) -> Result<(String, usize), String> {
    let case = get_case_in_dir(cases_root, case_id)
        .ok_or_else(|| format!("Case '{case_id}' not found"))?;
    if case.is_locked {
        return Err(format!("Case '{case_id}' is locked"));
    }
    let rec = case
        .calculations
        .into_iter()
        .find(|c| c.id == calc_id)
        .ok_or_else(|| format!("Calculation '{calc_id}' not found in case '{case_id}'"))?;
    if rec.is_locked {
        return Err(format!(
            "Calculation '{}' is locked; unlock before exporting",
            rec.title
        ));
    }
    let bytes = serde_json::to_vec_pretty(&rec).map_err(|e| e.to_string())?;
    let p = PathBuf::from(output_path);
    if let Some(parent) = p.parent()
        && !parent.as_os_str().is_empty()
    {
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    fs::write(&p, &bytes).map_err(|e| format!("Failed writing '{}': {e}", p.display()))?;
    Ok((p.to_string_lossy().to_string(), bytes.len()))
}

pub fn import_case_calculation(
    case_id: &str,
    input_path: &str,
) -> Result<InvestigationCase, String> {
    import_case_calculation_in_dir(&resolve_vault_cases_dir(), case_id, input_path)
}

pub fn import_case_calculation_in_dir(
    cases_root: &Path,
    case_id: &str,
    input_path: &str,
) -> Result<InvestigationCase, String> {
    let raw = fs::read(input_path)
        .map_err(|e| format!("Failed reading calculation file '{input_path}': {e}"))?;
    let mut rec = serde_json::from_slice::<SavedCalculationRecord>(&raw)
        .map_err(|e| format!("Invalid .pcalc.json file: {e}"))?;
    if !rec.format.is_empty() && rec.format != crate::script_model::SCRIPT_RESULT_FORMAT {
        return Err(format!("Unsupported calculation format '{}'", rec.format));
    }
    rec.id.clear(); // allocate non-colliding ID in destination case
    save_case_calculation_in_dir(cases_root, case_id, rec)
}


// ── Family trees ─────────────────────────────────────────────────────────────

pub fn set_case_family_links(case_id: &str, links: Vec<FamilyLink>) -> Result<InvestigationCase, String> {
    set_case_family_links_in_dir(&resolve_vault_cases_dir(), case_id, links)
}

/// Replaces the case's family links after validating them as a whole.
pub fn set_case_family_links_in_dir(
    cases_root: &Path,
    case_id: &str,
    links: Vec<FamilyLink>,
) -> Result<InvestigationCase, String> {
    let (case_dir, vault_root, existing, mut meta) = open_mutable_case(cases_root, case_id, "editing")?;
    validate_family_links(&existing, &links)?;
    meta.family_links = links;
    commit_case_meta_updated(cases_root, &vault_root, &case_dir, case_id, &mut meta)
}

fn validate_family_links(case: &InvestigationCase, links: &[FamilyLink]) -> Result<(), String> {
    let label = |id: &str| case.charts.iter().find(|c| c.id == id).map(|c| c.label.clone());
    let mut seen = std::collections::HashSet::new();
    for l in links {
        let a = label(&l.from_chart_id).ok_or_else(|| format!("Unknown chart '{}'", l.from_chart_id))?;
        let b = label(&l.to_chart_id).ok_or_else(|| format!("Unknown chart '{}'", l.to_chart_id))?;
        if l.from_chart_id == l.to_chart_id {
            return Err(format!("{a} cannot be linked to themselves"));
        }
        let key = match l.kind {
            FamilyLinkKind::Parent => (l.from_chart_id.clone(), l.to_chart_id.clone(), l.kind),
            _ => {
                let (x, y) = if l.from_chart_id < l.to_chart_id {
                    (l.from_chart_id.clone(), l.to_chart_id.clone())
                } else {
                    (l.to_chart_id.clone(), l.from_chart_id.clone())
                };
                (x, y, l.kind)
            }
        };
        if !seen.insert(key) {
            return Err(format!("{a} and {b} are already linked that way"));
        }
    }
    for c in &case.charts {
        let parents = links.iter().filter(|l| l.kind == FamilyLinkKind::Parent && l.to_chart_id == c.id).count();
        if parents > 2 {
            return Err(format!("{} cannot have more than two parents", c.label));
        }
    }
    // A parent chain must never lead back to where it started.
    let children = |id: &str| -> Vec<String> {
        links
            .iter()
            .filter(|l| l.kind == FamilyLinkKind::Parent && l.from_chart_id == id)
            .map(|l| l.to_chart_id.clone())
            .collect()
    };
    for start in case.charts.iter().map(|c| c.id.as_str()) {
        let mut stack = children(start);
        let mut visited = std::collections::HashSet::new();
        while let Some(n) = stack.pop() {
            if n == start {
                return Err(format!(
                    "{} cannot be their own ancestor",
                    label(start).unwrap_or_default()
                ));
            }
            if visited.insert(n.clone()) {
                stack.extend(children(&n));
            }
        }
    }
    Ok(())
}

/// Generation per linked chart: 0 for the eldest; a child sits one below its
/// lowest parent; partners and siblings without parents share their relative's row.
pub fn family_generations(case: &InvestigationCase) -> Vec<(String, u32)> {
    let links = &case.family_links;
    let mut ids: Vec<String> = Vec::new();
    for l in links {
        for id in [&l.from_chart_id, &l.to_chart_id] {
            if !ids.contains(id) {
                ids.push(id.clone());
            }
        }
    }
    let mut level: BTreeMap<String, u32> = ids.iter().map(|i| (i.clone(), 0)).collect();
    // Relax until stable; links are acyclic for parents, and depth is bounded by the chart count.
    for _ in 0..=ids.len() {
        let mut changed = false;
        for l in links {
            let (a, b) = (level[&l.from_chart_id], level[&l.to_chart_id]);
            match l.kind {
                FamilyLinkKind::Parent if b < a + 1 => {
                    level.insert(l.to_chart_id.clone(), a + 1);
                    changed = true;
                }
                FamilyLinkKind::Partner | FamilyLinkKind::Sibling if a != b => {
                    let m = a.max(b);
                    level.insert(l.from_chart_id.clone(), m);
                    level.insert(l.to_chart_id.clone(), m);
                    changed = true;
                }
                _ => {}
            }
        }
        if !changed {
            break;
        }
    }
    ids.into_iter().map(|i| { let g = level[&i]; (i, g) }).collect()
}

// ── Spreadsheets ─────────────────────────────────────────────────────────────

pub fn upsert_case_sheet(
    case_id: &str,
    sheet_id: Option<String>,
    title: &str,
    columns: Vec<String>,
    rows: Vec<Vec<String>>,
    source: Option<SheetSource>,
) -> Result<InvestigationCase, String> {
    upsert_case_sheet_in_dir(&resolve_vault_cases_dir(), case_id, sheet_id, title, columns, rows, source)
}

pub fn upsert_case_sheet_in_dir(
    cases_root: &Path,
    case_id: &str,
    sheet_id: Option<String>,
    title: &str,
    columns: Vec<String>,
    rows: Vec<Vec<String>>,
    source: Option<SheetSource>,
) -> Result<InvestigationCase, String> {
    if let Some(src) = &source {
        src.validate()?;
    }
    const MAX_CELLS: usize = 200_000;
    if columns.len().saturating_mul(rows.len().max(1)) > MAX_CELLS {
        return Err(format!("Sheets are limited to {MAX_CELLS} cells"));
    }
    let (case_dir, vault_root, existing, mut meta) = open_mutable_case(cases_root, case_id, "editing")?;
    let dir = case_dir.join("sheets");
    fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let id = match sheet_id.as_deref().filter(|s| is_safe_segment(s)) {
        Some(ex) => ex.to_string(),
        None => unique_item_id(&dir, title, "sheet"),
    };
    let prior = existing.sheets.iter().find(|s| s.id == id);
    if prior.is_some_and(|s| s.is_locked) {
        return Err(format!("Sheet '{id}' is locked; unlock before editing"));
    }
    let width = columns.len();
    let now = now_iso();
    let sheet = CaseSheet {
        title: if title.trim().is_empty() { "Untitled Sheet".into() } else { title.trim().into() },
        // Every row has exactly one cell per column.
        rows: rows
            .into_iter()
            .map(|mut r| {
                r.resize(width, String::new());
                r
            })
            .collect(),
        columns,
        created_utc: prior.map(|s| s.created_utc.clone()).unwrap_or_else(|| now.clone()),
        updated_utc: now,
        is_encrypted: false,
        is_locked: false,
        source,
        id,
    };
    let txt = toml::to_string_pretty(&sheet).map_err(|e| e.to_string())?;
    crate::vault_crypto::write_vault_file_bytes(&vault_root, &dir.join(format!("{}.toml", sheet.id)), txt.as_bytes())?;
    commit_case_meta_updated(cases_root, &vault_root, &case_dir, case_id, &mut meta)
}

pub fn delete_case_sheet(case_id: &str, sheet_id: &str) -> Result<InvestigationCase, String> {
    delete_case_sheet_in_dir(&resolve_vault_cases_dir(), case_id, sheet_id)
}

pub(crate) fn delete_case_sheet_in_dir(
    cases_root: &Path,
    case_id: &str,
    sheet_id: &str,
) -> Result<InvestigationCase, String> {
    let rel = format!("sheets/{sheet_id}.toml");
    delete_case_item_to_trash(cases_root, case_id, sheet_id, "sheet", "sheet", &rel, |plain| {
        String::from_utf8(plain.to_vec())
            .ok()
            .and_then(|s| toml::from_str::<CaseSheet>(&s).ok())
            .map(|s| s.title)
    })
}

pub fn set_chart_numerology(
    case_id: &str,
    chart_id: &str,
    profile: Option<&crate::numerology::NumerologyProfile>,
) -> Result<InvestigationCase, String> {
    set_chart_numerology_in_dir(&resolve_vault_cases_dir(), case_id, chart_id, profile)
}

/// Saves (`Some`) or removes (`None`) a chart's numerology. The numbers are
/// recomputed from the chart's own birth date with the profile's tradition and
/// name, so a stored profile always matches the chart.
pub(crate) fn set_chart_numerology_in_dir(
    cases_root: &Path,
    case_id: &str,
    chart_id: &str,
    profile: Option<&crate::numerology::NumerologyProfile>,
) -> Result<InvestigationCase, String> {
    let checked = match profile {
        None => None,
        Some(p) => {
            let case = get_case_in_dir(cases_root, case_id)
                .ok_or_else(|| format!("Case '{case_id}' not found"))?;
            let rec = case
                .charts
                .iter()
                .find(|c| c.id == chart_id)
                .ok_or_else(|| format!("Chart '{chart_id}' not found in case '{case_id}'"))?;
            let exact = !matches!(rec.date_precision.as_str(), "year_only" | "year_month" | "locked");
            let (month, day) = if exact { (rec.month, rec.day) } else { (None, None) };
            Some(crate::numerology::compute(rec.year, month, day, &p.tradition, p.name_used.as_deref())?)
        }
    };
    mutate_chart_record_in_dir(cases_root, case_id, chart_id, |rec| rec.numerology = checked)
}

#[cfg(test)]
mod tests {
    #[test]
    fn example_case_seeds_completely() {
        let root = std::env::temp_dir().join(format!("parabola_example_{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        let case = seed_example_case_in_dir(&root.join("cases")).expect("seeds");
        assert_eq!(case.category, "celebrity");
        assert_eq!(case.charts.len(), 10);
        assert_eq!(case.notes.len(), 2);
        assert_eq!(case.charts.iter().filter(|c| c.role == "event").count(), 6);
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn celebrity_and_alias_categories_normalize() {
        assert_eq!(normalize_category("Celebrity"), "celebrity");
        assert_eq!(normalize_category("public figure"), "celebrity");
        assert_eq!(normalize_category("composite"), "relationship");
        assert_eq!(normalize_category("Electional"), "election");
        assert_eq!(normalize_category(""), "person");
    }

    use super::*;

    #[test]
    fn case_vault_multi_item_crud_and_legacy_read() {
        let tmp = std::env::temp_dir().join(format!("parabola_case_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(tmp.join("cases")).unwrap();

        // Create legacy folder mimicking PARABOLA_VAULT/cases/Sample Legacy
        let legacy_dir = tmp.join("cases").join("Sample Legacy");
        fs::create_dir_all(&legacy_dir).unwrap();
        fs::write(
            legacy_dir.join("natal.toml"),
            "name = \"Sample Legacy\"\ntype = \"natal\"\n[birth]\ndate = \"June 20, 1967\"\ntime = \"8:30 am\"\nlocation = \"Fairfax, VA\"\nlat = 38.84622\nlon = -77.30637\n",
        )
        .unwrap();
        fs::write(
            legacy_dir.join("natal_v2.toml"),
            "name = \"Sample Legacy\"\ntype = \"natal\"\n[birth]\ndate = \"June 20, 1967\"\ntime = \"8:30 am\"\ntime_type = \"EXACT\"\nlocation = \"Fairfax, VA\"\nlat = 38.84622\nlon = -77.30637\n",
        )
        .unwrap();
        fs::write(
            legacy_dir.join("Encounter.event_v2.toml"),
            "source_subject = \"Encounter\"\ntype = \"event\"\n[birth]\ndate = \"May 6, 2021\"\ntime = \"unknown\"\ntime_type = \"UNKNOWN\"\n",
        )
        .unwrap();

        // Point PARABOLA_VAULT_DIR to tmp cleanly in-test using direct helper test on load_investigation_case_from_dir
        let legacy = load_investigation_case_from_dir(&legacy_dir).expect("Legacy case loads");
        assert_eq!(legacy.charts.len(), 2);
        assert!(
            legacy
                .charts
                .iter()
                .any(|c| c.label == "Sample Legacy" && c.has_houses)
        );
        let enc = legacy
            .charts
            .iter()
            .find(|c| c.label == "Encounter")
            .unwrap();
        assert!(!enc.has_houses);
        assert_eq!((enc.year, enc.month, enc.day), (2021, Some(5), Some(6)));

        // Verify note/zr/media files round-trip inside legacy directory directly
        let notes_dir = legacy_dir.join("notes");
        fs::create_dir_all(&notes_dir).unwrap();
        let note = CaseNote {
            id: "note_1".to_string(),
            title: "Hypothesis".to_string(),
            content: "Compare Saturn transit against natal Moon".to_string(),
            linked_chart_id: Some("natal".to_string()),
            pinned: true,
            created_utc: now_iso(),
            updated_utc: now_iso(),
            is_encrypted: false,
            is_locked: false,
        };
        fs::write(
            notes_dir.join("note_1.toml"),
            toml::to_string_pretty(&note).unwrap(),
        )
        .unwrap();
        let reloaded = load_investigation_case_from_dir(&legacy_dir).unwrap();
        assert_eq!(reloaded.notes.len(), 1);
        assert_eq!(reloaded.notes[0].title, "Hypothesis");

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn case_vault_persists_advanced_sidereal_config_toml_roundtrip() {
        use laminar_one::sidereal::{Ayanamsha, SiderealConfig, SiderealPreset};

        let tmp =
            std::env::temp_dir().join(format!("parabola_sidereal_toml_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let charts_dir = tmp.join("charts");
        fs::create_dir_all(&charts_dir).unwrap();

        for (label, preset, aya) in [
            (
                "Invariable Plane Test",
                SiderealPreset::SolarSystemInvariablePlane,
                Ayanamsha::Lahiri,
            ),
            (
                "Fixed J2000 Test",
                SiderealPreset::FixedJ2000Ecliptic,
                Ayanamsha::FaganBradley,
            ),
        ] {
            let cfg = SiderealConfig::from_preset(preset, aya);
            let input = CaseChartInput {
                id: None,
                label: label.to_string(),
                role: "natal".to_string(),
                pronouns: None,
                year: 1998,
                month: Some(5),
                day: Some(12),
                time_type: "EXACT".to_string(),
                time_str: Some("05:00:00".to_string()),
                location_name: Some("Fairfax, VA".to_string()),
                timezone: Some("America/New_York".to_string()),
                lat: Some(38.84622),
                lon: Some(-77.30637),
                hsys: "W".to_string(),
                sidereal_ayanamsa: None,
                sidereal_config: Some(cfg.clone()),
                ..Default::default()
            };
            let rec = build_chart_record(&charts_dir, input).unwrap();
            let toml_path = charts_dir.join(format!("{}.toml", rec.id));
            save_chart_record_toml(&toml_path, &rec).unwrap();

            let raw = fs::read_to_string(&toml_path).unwrap();
            let decoded: CaseChartRecord = toml::from_str(&raw).unwrap();
            assert_eq!(decoded.sidereal_config.as_ref(), Some(&cfg));
            assert!(
                decoded
                    .reproducibility_fingerprint
                    .as_deref()
                    .unwrap_or("")
                    .starts_with("L1SID-v1-")
            );
        }

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn write_atomic_overwrites_cleanly_without_leftover_temps() {
        let tmp = std::env::temp_dir().join(format!("parabola_atomic_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();
        let target = tmp.join("chart.toml");

        write_atomic(&target, b"first_payload = 1\n").unwrap();
        assert_eq!(fs::read_to_string(&target).unwrap(), "first_payload = 1\n");

        write_atomic(&target, b"second_payload = 2\n").unwrap();
        assert_eq!(fs::read_to_string(&target).unwrap(), "second_payload = 2\n");

        let leftovers: Vec<_> = fs::read_dir(&tmp)
            .unwrap()
            .flatten()
            .filter(|e| e.file_name().to_string_lossy().contains(".tmp."))
            .collect();
        assert!(leftovers.is_empty(), "expected no lingering tmp files");

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn recovery_bin_soft_deletes_revisions_cap_and_collision_safe_restore() {
        let tmp = std::env::temp_dir().join(format!("parabola_trash_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let cases_root = tmp.join("cases");
        let case_dir = cases_root.join("alpha_subject");
        let charts_dir = case_dir.join("charts");
        let notes_dir = case_dir.join("notes");
        let zr_dir = case_dir.join("zr");
        fs::create_dir_all(&charts_dir).unwrap();
        fs::create_dir_all(&notes_dir).unwrap();
        fs::create_dir_all(&zr_dir).unwrap();

        let meta = CaseMetaFile {
            id: "alpha_subject".to_string(),
            title: "Alpha Subject".to_string(),
            category: "person".to_string(),
            summary: String::new(),
            tags: Vec::new(),
            subject_pronouns: None,
            primary_chart_id: Some("natal_orig".to_string()),
            created_utc: now_iso(),
            updated_utc: now_iso(),
            family_links: Vec::new(),
            linked_charts: Vec::new(),
        };
        write_atomic(
            &case_dir.join("case.toml"),
            toml::to_string_pretty(&meta).unwrap().as_bytes(),
        )
        .unwrap();

        let chart_in = |label: &str, year: i32| CaseChartInput {
            id: Some("natal_orig".to_string()),
            label: label.to_string(),
            role: "natal".to_string(),
            pronouns: None,
            year,
            month: Some(4),
            day: Some(15),
            time_type: "EXACT".to_string(),
            time_str: Some("10:00:00".to_string()),
            location_name: Some("Fairfax, VA".to_string()),
            timezone: Some("America/New_York".to_string()),
            lat: Some(38.84622),
            lon: Some(-77.30637),
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            sidereal_config: None,
            ..Default::default()
        };

        // Create initial chart then overwrite 52 times -> must keep at most 50 newest revisions.
        let _ = upsert_case_chart_in_dir(&cases_root, "alpha_subject", chart_in("Natal v0", 1990))
            .unwrap();
        for rev in 1..=52 {
            let _ = upsert_case_chart_in_dir(
                &cases_root,
                "alpha_subject",
                chart_in(&format!("Natal v{rev}"), 1990),
            )
            .unwrap();
        }
        let trash_after_revs = list_trash_in_cases_dir(&cases_root);
        let rev_count = trash_after_revs
            .iter()
            .filter(|t| t.kind == "chart_revision")
            .count();
        assert_eq!(rev_count, 50);

        // Restoring an overwritten revision while "natal_orig" exists creates a unique id & updates TOML id!
        let rev_entry = trash_after_revs
            .iter()
            .find(|t| t.kind == "chart_revision")
            .unwrap()
            .clone();
        let rev_res = restore_trash_item_in_cases_dir(&cases_root, &rev_entry.trash_id).unwrap();
        assert!(rev_res.renamed_due_to_conflict);
        assert_ne!(rev_res.restored_item_id, "natal_orig");
        let loaded = get_case_in_dir(&cases_root, "alpha_subject").unwrap();
        assert!(
            loaded
                .charts
                .iter()
                .any(|c| c.id == rev_res.restored_item_id)
        );

        // Soft-delete note + zr + chart + whole case, verify restore & purge & empty.
        let note = CaseNote {
            id: "note_1".to_string(),
            title: "Audit Note".to_string(),
            content: "Safe note".to_string(),
            linked_chart_id: Some("natal_orig".to_string()),
            pinned: false,
            created_utc: now_iso(),
            updated_utc: now_iso(),
            is_encrypted: false,
            is_locked: false,
        };
        write_atomic(
            &notes_dir.join("note_1.toml"),
            toml::to_string_pretty(&note).unwrap().as_bytes(),
        )
        .unwrap();
        let after_del_note =
            delete_case_note_in_dir(&cases_root, "alpha_subject", "note_1").unwrap();
        assert!(after_del_note.notes.is_empty());

        let trash_with_note = list_trash_in_cases_dir(&cases_root);
        let note_entry = trash_with_note.iter().find(|t| t.kind == "note").unwrap();
        let _ = restore_trash_item_in_cases_dir(&cases_root, &note_entry.trash_id).unwrap();
        assert_eq!(
            get_case_in_dir(&cases_root, "alpha_subject")
                .unwrap()
                .notes
                .len(),
            1
        );

        delete_case_in_dir(&cases_root, "alpha_subject").unwrap();
        assert!(get_case_in_dir(&cases_root, "alpha_subject").is_none());
        let case_entry = list_trash_in_cases_dir(&cases_root)
            .into_iter()
            .find(|t| t.kind == "case" && t.case_id == "alpha_subject")
            .unwrap();
        let restored_case =
            restore_trash_item_in_cases_dir(&cases_root, &case_entry.trash_id).unwrap();
        assert!(!restored_case.renamed_due_to_conflict);
        assert!(get_case_in_dir(&cases_root, "alpha_subject").is_some());

        // Purge one item and empty the rest cleanly
        if let Some(first) = list_trash_in_cases_dir(&cases_root).first() {
            purge_trash_item_in_cases_dir(&cases_root, &first.trash_id).unwrap();
        }
        let emptied = empty_trash_in_cases_dir(&cases_root).unwrap();
        assert!(emptied > 0);
        assert!(list_trash_in_cases_dir(&cases_root).is_empty());

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn jd_override_offset_move_between_cases_and_attach_new() {
        let tmp = std::env::temp_dir().join(format!("parabola_move_attach_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let cases_root = tmp.join("cases");
        fs::create_dir_all(&cases_root).unwrap();

        let src = create_case_in_dir(
            &cases_root,
            "Import Inbox",
            "investigation",
            "Inbox for imported charts",
            vec!["import-inbox".to_string()],
            None,
            Some(CaseChartInput {
                label: "Offset Natal".to_string(),
                role: "natal".to_string(),
                year: 1971,
                month: Some(11),
                day: Some(19),
                time_type: "EXACT".to_string(),
                time_str: Some("11:01:00".to_string()),
                location_name: Some("Seattle, WA, USA".to_string()),
                lat: Some(47.6061),
                lon: Some(-122.3319),
                utc_offset_hours: Some(-8.0),
                source_format: Some("qck".to_string()),
                rodden_rating: Some("AA".to_string()),
                ..Default::default()
            }),
        )
        .unwrap();
        assert_eq!(src.charts.len(), 1);
        let c0 = &src.charts[0];
        let expected_jd =
            unsafe { swe_julday(1971, 11, 19, 19.0 + 1.0 / 60.0, SE_GREG_CAL as i32) };
        assert!((c0.jd_ut - expected_jd).abs() < 1e-6);
        assert_eq!(c0.source_format.as_deref(), Some("qck"));
        assert_eq!(c0.rodden_rating.as_deref(), Some("AA"));

        let dst = create_case_in_dir(
            &cases_root,
            "Sorted Subjects",
            "person",
            "",
            vec![],
            None,
            None,
        )
        .unwrap();

        // Move chart from Inbox into Sorted Subjects -> Recovery Bin preserves deleted source copy
        let moved =
            move_chart_between_cases_in_dir(&cases_root, &src.id, &c0.id, &dst.id, false).unwrap();
        assert_eq!(moved.source_case.as_ref().unwrap().charts.len(), 0);
        assert_eq!(moved.target_case.charts.len(), 1);
        assert!((moved.chart.jd_ut - c0.jd_ut).abs() < 1e-6);

        // Attach from existing case to a brand-new case while removing from Sorted Subjects
        let attached = attach_chart_to_new_case_in_dir(
            &cases_root,
            Some(&dst.id),
            Some(&moved.chart.id),
            record_to_chart_input(&moved.chart),
            "Walter D. Pullen",
            "person",
            vec!["qck".to_string()],
            "Sorted from import inbox",
            true,
        )
        .unwrap();
        assert_eq!(attached.target_case.title, "Walter D. Pullen");
        assert_eq!(attached.target_case.charts.len(), 1);
        assert_eq!(attached.source_case.unwrap().charts.len(), 0);

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn attach_case_media_bytes_infers_extension_and_rejects_invalid_inputs() {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let tmp = std::env::temp_dir().join(format!("parabola_cases_attach_media_bytes_{nanos}"));
        let _ = std::fs::remove_dir_all(&tmp);
        std::fs::create_dir_all(&tmp).unwrap();
        let cases_root = tmp.join("cases");
        let created = create_case_in_dir(
            &cases_root,
            "Media Recon Case",
            "person",
            "",
            vec![],
            None,
            None,
        )
        .unwrap();

        // Valid minimal 1x1 PNG encoded as data URL without extension in filename
        let tiny_png_b64 = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==";
        let updated = attach_case_media_bytes_in_dir(
            &cases_root,
            &created.id,
            "screenshot_clip",
            tiny_png_b64,
            "Page capture",
        )
        .unwrap();
        assert_eq!(updated.media.len(), 1);
        assert_eq!(updated.media[0].filename, "screenshot_clip.png");
        assert_eq!(updated.media[0].media_kind, "image");
        assert!(Path::new(&updated.media[0].abs_path).exists());

        assert!(
            attach_case_media_bytes_in_dir(&cases_root, "../escape", "clip.png", tiny_png_b64, "",)
                .is_err()
        );
        assert!(
            attach_case_media_bytes_in_dir(&cases_root, &created.id, "clip.png", "   ", "",)
                .is_err()
        );

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn vault_and_selective_encryption_plus_client_vcard_roundtrip() {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let tmp = std::env::temp_dir().join(format!("parabola_cases_sec_vcard_{nanos}"));
        let _ = fs::remove_dir_all(&tmp);
        let vault_root = tmp.join("vault");
        let cases_root = vault_root.join("cases");

        let created = create_case_in_dir(
            &cases_root,
            "Ada Lovelace",
            "person",
            "Client case",
            vec!["vip".to_string()],
            Some("she/her".to_string()),
            Some(CaseChartInput {
                label: "Ada Natal".to_string(),
                role: "natal".to_string(),
                year: 1815,
                month: Some(12),
                day: Some(10),
                time_type: "EXACT".to_string(),
                time_str: Some("13:00:00".to_string()),
                location_name: Some("London, UK".to_string()),
                lat: Some(51.5074),
                lon: Some(-0.1278),
                subject_designation: Some("client".to_string()),
                alerts_opt_in: Some(true),
                contact_info: Some(crate::contacts::ChartContactInfo {
                    full_name: Some("Ada King, Countess of Lovelace".to_string()),
                    email: Some("ada@analyticalengine.org".to_string()),
                    phone: Some("+44-20-7946-0921".to_string()),
                    street_address: Some("12 St James's Square".to_string()),
                    city: Some("London".to_string()),
                    country: Some("United Kingdom".to_string()),
                    ..Default::default()
                }),
                ..Default::default()
            }),
        )
        .unwrap();

        assert_eq!(created.charts[0].subject_designation, "client");
        assert_eq!(created.charts[0].alerts_opt_in, Some(true));
        assert_eq!(
            created.charts[0]
                .contact_info
                .as_ref()
                .and_then(|c| c.email.as_deref()),
            Some("ada@analyticalengine.org")
        );

        let with_note = upsert_case_note_in_dir(
            &cases_root,
            &created.id,
            None,
            "Private Session Note",
            "Confidential reading notes",
            None,
            true,
        )
        .unwrap();
        let note_id = with_note.notes[0].id.clone();

        // vCard export + import round-trip
        let vcf =
            export_chart_vcard_in_dir(&cases_root, &created.id, &created.charts[0].id).unwrap();
        assert!(vcf.contains("EMAIL"));
        assert!(vcf.contains("ada@analyticalengine.org"));
        let imported =
            import_contacts_vcf_to_cases_in_dir(&cases_root, &vcf, Some("client"), None).unwrap();
        assert_eq!(imported.len(), 1);
        assert_eq!(imported[0].charts[0].subject_designation, "client");

        // Selective encryption of a single note with custom passphrase
        crate::vault_crypto::encrypt_vault_item_in_root(
            &vault_root,
            "note",
            &created.id,
            Some(&note_id),
            false,
            Some("note-secret-123"),
            None,
            None,
            Some("Session Note"),
        )
        .unwrap();
        crate::vault_crypto::lock_vault_item_in_root(
            &vault_root,
            "note",
            &created.id,
            Some(&note_id),
        );

        let partially_locked = get_case_in_dir(&cases_root, &created.id).unwrap();
        assert!(!partially_locked.is_locked);
        assert!(!partially_locked.charts[0].is_locked);
        assert!(partially_locked.notes[0].is_encrypted);
        assert!(partially_locked.notes[0].is_locked);
        assert!(partially_locked.notes[0].content.is_empty());

        crate::vault_crypto::unlock_vault_item_in_root(
            &vault_root,
            "note",
            &created.id,
            Some(&note_id),
            Some("note-secret-123"),
            None,
        )
        .unwrap();
        let unlocked_again = get_case_in_dir(&cases_root, &created.id).unwrap();
        assert!(!unlocked_again.notes[0].is_locked);
        assert_eq!(
            unlocked_again.notes[0].content,
            "Confidential reading notes"
        );

        // Full vault encryption + lock + unlock
        crate::vault_crypto::enable_vault_encryption_in_root(
            &vault_root,
            Some("vault-master-pass"),
            None,
            None,
            Some(true),
            Some(15),
        )
        .unwrap();
        crate::vault_crypto::lock_vault_in_root(&vault_root);

        let locked_list = list_cases_in_dir(&cases_root);
        assert!(locked_list.iter().all(|c| c.is_locked));

        crate::vault_crypto::unlock_vault_in_root(&vault_root, Some("vault-master-pass"), None)
            .unwrap();
        let unlocked_case = get_case_in_dir(&cases_root, &created.id).unwrap();
        assert!(!unlocked_case.is_locked);
        assert_eq!(unlocked_case.charts[0].label, "Ada Natal");

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn media_ids_do_not_collide_after_deletion_and_locked_chart_cannot_be_deleted() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_cases_b1_b3_{}_{:?}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let cases_root = tmp.join("cases");
        let case_rec = create_case_in_dir(
            &cases_root,
            "Media & Lock Regression",
            "person",
            "",
            Vec::new(),
            None,
            Some(CaseChartInput {
                label: "Primary".into(),
                role: "natal".into(),
                year: 1991,
                month: Some(7),
                day: Some(14),
                time_type: "NOON".into(),
                hsys: "W".into(),
                ..Default::default()
            }),
        )
        .unwrap();
        let chart_id = case_rec.charts[0].id.clone();

        // B1: Adding 3 media items, deleting middle item (media_2), then adding another must NOT reuse media_2!
        for name in ["a.txt", "b.txt", "c.txt"] {
            write_case_media_record_in_dir(&cases_root, &case_rec.id, name, name, |vr, dest| {
                crate::vault_crypto::write_vault_file_bytes(vr, dest, name.as_bytes())?;
                Ok(name.len() as u64)
            })
            .unwrap();
        }
        let after_del = delete_case_media_in_dir(&cases_root, &case_rec.id, "media_2").unwrap();
        assert_eq!(after_del.media.len(), 2);
        let after_add =
            write_case_media_record_in_dir(&cases_root, &case_rec.id, "d.txt", "d", |vr, dest| {
                crate::vault_crypto::write_vault_file_bytes(vr, dest, b"d")?;
                Ok(1)
            })
            .unwrap();
        let ids: Vec<&str> = after_add.media.iter().map(|m| m.id.as_str()).collect();
        assert_eq!(ids, vec!["media_1", "media_3", "media_4"]);

        // B3: Locking a chart individually prevents delete_case_chart_in_dir from deleting or trashing it.
        crate::vault_crypto::encrypt_vault_item_in_root(
            &tmp,
            "chart",
            &case_rec.id,
            Some(&chart_id),
            false,
            Some("ChartSecret!1"),
            None,
            None,
            Some("Primary"),
        )
        .unwrap();
        crate::vault_crypto::lock_vault_item_in_root(&tmp, "chart", &case_rec.id, Some(&chart_id));
        let err = delete_case_chart_in_dir(&cases_root, &case_rec.id, &chart_id).unwrap_err();
        assert!(err.contains("locked"), "unexpected error: {err}");
        let reloaded = get_case_in_dir(&cases_root, &case_rec.id).unwrap();
        assert_eq!(reloaded.charts.len(), 1);
        assert!(reloaded.charts[0].is_locked);

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn backward_compat_case_chart_without_profile_id_loads_cleanly() {
        let legacy_json = r#"{
            "id": "legacy_c1",
            "label": "Legacy Chart",
            "role": "natal",
            "datePrecision": "exact_date",
            "year": 1990,
            "month": 6,
            "day": 15,
            "dateDisplay": "1990-06-15 12:00 UTC",
            "timeType": "EXACT",
            "locationKnown": false,
            "hsys": "W",
            "jdUt": 2448058.0,
            "jdMin": 2448058.0,
            "jdMax": 2448058.0,
            "hasHouses": false,
            "createdUtc": "2025-01-01T00:00:00Z"
        }"#;
        let rec: CaseChartRecord =
            serde_json::from_str(legacy_json).expect("Legacy CaseChartRecord must deserialize");
        assert_eq!(rec.id, "legacy_c1");
        assert_eq!(rec.calculation_profile_id, None);
        assert_eq!(rec.received_settings, None);
        assert!(!rec.prefer_user_defaults);
    }

    #[test]
    fn imported_chart_preserves_received_settings_and_toggles_non_destructively() {
        let tmp =
            std::env::temp_dir().join(format!("parabola_received_defaults_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let cases_root = tmp.join("cases");
        let vedic = crate::ui_theme::chart_settings_for_preset("vedic_jyotish").unwrap();
        let input = CaseChartInput {
            label: "JHora Subject — Natal".to_string(),
            role: "natal".to_string(),
            year: 1990,
            month: Some(5),
            day: Some(18),
            time_type: "EXACT".to_string(),
            time_str: Some("06:15:00".to_string()),
            hsys: "W".to_string(),
            sidereal_ayanamsa: Some(1),
            source_format: Some("jhd".to_string()),
            received_settings: Some(vedic.clone()),
            settings_source_label: Some("Imported (.jhd / JHora)".to_string()),
            prefer_user_defaults: Some(false),
            ..Default::default()
        };
        let created = create_case_in_dir(
            &cases_root,
            "JHora Subject",
            "person",
            "",
            vec![],
            None,
            Some(input),
        )
        .unwrap();
        let ch = &created.charts[0];
        assert_eq!(ch.received_settings.as_ref(), Some(&vedic));
        assert_eq!(
            ch.settings_source_label.as_deref(),
            Some("Imported (.jhd / JHora)")
        );
        assert!(!ch.prefer_user_defaults);

        let toggled = update_chart_metadata_in_dir(
            &cases_root,
            &created.id,
            &ch.id,
            None,
            None,
            None,
            Some(true),
        )
        .unwrap();
        let ch_after = &toggled.charts[0];
        assert!(ch_after.prefer_user_defaults);
        // Switching to user defaults must never erase received_settings
        assert_eq!(ch_after.received_settings.as_ref(), Some(&vedic));

        let restored = update_chart_metadata_in_dir(
            &cases_root,
            &created.id,
            &ch.id,
            None,
            None,
            None,
            Some(false),
        )
        .unwrap();
        assert!(!restored.charts[0].prefer_user_defaults);
        assert_eq!(restored.charts[0].received_settings.as_ref(), Some(&vedic));

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn editing_chart_via_upsert_preserves_received_settings_and_archives_revision() {
        let tmp = std::env::temp_dir().join(format!("parabola_edit_chart_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let cases_root = tmp.join("cases");
        let vedic = crate::ui_theme::chart_settings_for_preset("vedic_jyotish").unwrap();
        let initial = CaseChartInput {
            label: "Original Birth".to_string(),
            role: "natal".to_string(),
            year: 1991,
            month: Some(4),
            day: Some(12),
            time_type: "EXACT".to_string(),
            time_str: Some("08:30:00".to_string()),
            lat: Some(51.5074),
            lon: Some(-0.1278),
            location_name: Some("London".to_string()),
            timezone: Some("Europe/London".to_string()),
            hsys: "W".to_string(),
            source_format: Some("jhd".to_string()),
            received_settings: Some(vedic.clone()),
            settings_source_label: Some("Imported (.jhd / JHora)".to_string()),
            prefer_user_defaults: Some(false),
            ..Default::default()
        };
        let created = create_case_in_dir(
            &cases_root,
            "Edit Chart Subject",
            "person",
            "",
            vec![],
            None,
            Some(initial),
        )
        .unwrap();
        let orig = &created.charts[0];
        assert_eq!(orig.label, "Original Birth");
        let orig_jd = orig.jd_ut;

        // Edit via upsert_case_chart_in_dir keeping same chart ID and leaving received_settings None
        let edit_in = CaseChartInput {
            id: Some(orig.id.clone()),
            label: "Rectified Birth".to_string(),
            role: "natal".to_string(),
            year: 1991,
            month: Some(4),
            day: Some(12),
            time_type: "EXACT".to_string(),
            time_str: Some("09:15:00".to_string()),
            lat: Some(51.5074),
            lon: Some(-0.1278),
            location_name: Some("London".to_string()),
            timezone: Some("Europe/London".to_string()),
            hsys: "P".to_string(),
            ..Default::default()
        };
        let edited_case = upsert_case_chart_in_dir(&cases_root, &created.id, edit_in).unwrap();
        assert_eq!(edited_case.charts.len(), 1);
        let edited = &edited_case.charts[0];
        assert_eq!(edited.id, orig.id);
        assert_eq!(edited.label, "Rectified Birth");
        assert_eq!(edited.hsys, "P");
        assert!((edited.jd_ut - orig_jd).abs() > 0.01);
        // Preserved imported defaults & provenance
        assert_eq!(edited.received_settings.as_ref(), Some(&vedic));
        assert_eq!(edited.source_format.as_deref(), Some("jhd"));
        assert_eq!(
            edited.settings_source_label.as_deref(),
            Some("Imported (.jhd / JHora)")
        );
        assert!(!edited.prefer_user_defaults);

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn deleted_media_ids_are_never_reused() {
        let tmp = std::env::temp_dir().join(format!("parabola_media_ids_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let cases_root = tmp.join("cases");
        let case = create_case_in_dir(&cases_root, "Ids", "person", "", vec![], None, None).unwrap();
        let png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==";
        let case = attach_case_media_bytes_in_dir(&cases_root, &case.id, "a.png", png, "").unwrap();
        let first = case.media[0].id.clone();
        let case = delete_case_media_in_dir(&cases_root, &case.id, &first).unwrap();
        let case = attach_case_media_bytes_in_dir(&cases_root, &case.id, "b.png", png, "").unwrap();
        assert_ne!(case.media[0].id, first, "a chart photo pointing at {first} would show the new image");
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn chart_photo_set_clear_import_preserve_and_lock() {
        let tmp = std::env::temp_dir().join(format!("parabola_chart_photo_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let cases_root = tmp.join("cases");
        let input = CaseChartInput {
            label: "Ada".to_string(),
            role: "natal".to_string(),
            year: 1990,
            month: Some(1),
            day: Some(2),
            time_type: "NOON".to_string(),
            ..Default::default()
        };
        let case = create_case_in_dir(&cases_root, "Ada", "person", "", vec![], None, Some(input.clone()))
            .unwrap();
        let chart_id = case.charts[0].id.clone();
        let png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==";
        let case = attach_case_media_bytes_in_dir(&cases_root, &case.id, "face.png", png, "").unwrap();
        let img_id = case.media[0].id.clone();
        let doc_src = tmp.join("notes.txt");
        fs::write(&doc_src, b"hi").unwrap();
        let case = attach_case_media_with_name_in_dir(&cases_root, &case.id, doc_src.to_str().unwrap(), "", None)
            .unwrap();
        let doc_id = case.media[1].id.clone();

        // Validation: unknown media, non-image, over-long description.
        assert!(set_chart_photo_in_dir(&cases_root, &case.id, &chart_id, Some("media_99"), "").is_err());
        assert!(set_chart_photo_in_dir(&cases_root, &case.id, &chart_id, Some(&doc_id), "").is_err());
        let long = "x".repeat(MAX_CHART_PHOTO_ALT_CHARS + 1);
        assert!(set_chart_photo_in_dir(&cases_root, &case.id, &chart_id, Some(&img_id), &long).is_err());

        let c = set_chart_photo_in_dir(&cases_root, &case.id, &chart_id, Some(&img_id), " Ada smiling ").unwrap();
        let photo = c.charts[0].photo.clone().unwrap();
        assert_eq!(photo, ChartPhoto { media_id: img_id.clone(), alt_text: "Ada smiling".to_string() });

        // An ordinary chart edit keeps the photo.
        let edit = CaseChartInput { id: Some(chart_id.clone()), label: "Ada L.".to_string(), ..input.clone() };
        let c = upsert_case_chart_in_dir(&cases_root, &case.id, edit).unwrap();
        assert_eq!(c.charts[0].photo.as_ref(), Some(&photo));
        // Shared/exported chart inputs carry no photo.
        assert!(!serde_json::to_string(&record_to_chart_input(&c.charts[0])).unwrap().contains(&img_id));

        let c = set_chart_photo_in_dir(&cases_root, &case.id, &chart_id, None, "").unwrap();
        assert!(c.charts[0].photo.is_none());

        // One-step import: non-images refused, images attached and set.
        assert!(import_chart_photo_in_dir(&cases_root, &case.id, &chart_id, doc_src.to_str().unwrap(), None, "").is_err());
        let img_src = tmp.join("pic.png");
        fs::write(&img_src, b"PNG").unwrap();
        let c = import_chart_photo_in_dir(&cases_root, &case.id, &chart_id, img_src.to_str().unwrap(), None, "Portrait")
            .unwrap();
        let new_id = c.charts[0].photo.as_ref().unwrap().media_id.clone();
        assert_eq!(c.media.len(), 3);
        assert_eq!(c.charts[0].photo.as_ref().unwrap().alt_text, "Portrait");

        // Deleting the image clears the photo.
        let c = delete_case_media_in_dir(&cases_root, &case.id, &new_id).unwrap();
        assert!(c.charts[0].photo.is_none());

        // A locked case never exposes the photo reference or its bytes.
        set_chart_photo_in_dir(&cases_root, &case.id, &chart_id, Some(&img_id), "").unwrap();
        let vault_root = crate::vault_crypto::vault_root_from_cases_dir(&cases_root);
        crate::vault_crypto::encrypt_vault_item_in_root(
            &vault_root, "case", &case.id, None, false, Some("PhotoPass!"), None, None, None,
        )
        .unwrap();
        crate::vault_crypto::lock_vault_item_in_root(&vault_root, "case", &case.id, None);
        let locked = get_case_in_dir(&cases_root, &case.id).unwrap();
        assert!(locked.is_locked);
        assert!(locked.charts.iter().all(|c| c.photo.is_none()));
        assert!(read_case_media_bytes_in_dir(&cases_root, &case.id, &img_id).is_err());
        assert!(set_chart_photo_in_dir(&cases_root, &case.id, &chart_id, None, "").is_err());

        let _ = fs::remove_dir_all(&tmp);
    }

    fn link_test_root(tag: &str) -> PathBuf {
        let tmp = std::env::temp_dir().join(format!("parabola_links_{tag}_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        tmp
    }

    fn natal(label: &str, year: i32) -> CaseChartInput {
        CaseChartInput {
            label: label.to_string(),
            role: "natal".to_string(),
            year,
            month: Some(3),
            day: Some(4),
            time_type: "NOON".to_string(),
            ..Default::default()
        }
    }

    #[test]
    fn linked_chart_lives_once_edits_home_and_unlinks() {
        let tmp = link_test_root("basic");
        let root = tmp.join("cases");
        let home = create_case_in_dir(&root, "Mum", "person", "", vec![], None, Some(natal("Mum", 1960))).unwrap();
        let mum = home.charts[0].id.clone();
        let fam = create_case_in_dir(&root, "Our Family", "Family Tree", "", vec![], None, Some(natal("Kid", 1990)))
            .unwrap();
        assert_eq!(fam.category, "family");
        let kid = fam.charts[0].id.clone();
        assert!(link_chart_to_case_in_dir(&root, &fam.id, &home.id, "nobody").is_err());

        let f = link_chart_to_case_in_dir(&root, &fam.id, &home.id, &mum).unwrap();
        let f = link_chart_to_case_in_dir(&root, &f.id, &home.id, &mum).unwrap(); // idempotent
        assert_eq!(f.charts.len(), 2);
        assert_eq!(f.linked_charts, vec![ChartLink { case_id: home.id.clone(), chart_id: mum.clone() }]);
        let linked = f.charts.iter().find(|c| c.id == mum).unwrap();
        assert_eq!(linked.linked_from_case_id.as_deref(), Some(home.id.as_str()));
        assert_eq!(linked.linked_from_case_title.as_deref(), Some("Mum"));
        assert!(!root.join(&fam.id).join("charts").join(format!("{mum}.toml")).exists(), "no copy");
        let on_disk = fs::read_to_string(root.join(&home.id).join("charts").join(format!("{mum}.toml"))).unwrap();
        assert!(!on_disk.contains("linkedFrom"));

        // Counts and the vault chart list see each chart once.
        let counts: BTreeMap<String, usize> =
            list_cases_in_dir(&root).into_iter().map(|s| (s.id, s.chart_count)).collect();
        assert_eq!((counts[&home.id], counts[&fam.id]), (1, 2));
        assert_eq!(list_vault_charts_in_dir(&root).len(), 2);
        // Linking a chart the family case only links to goes to its home.
        let other = create_case_in_dir(&root, "Other", "person", "", vec![], None, None).unwrap();
        let o = link_chart_to_case_in_dir(&root, &other.id, &fam.id, &mum).unwrap();
        assert_eq!(o.linked_charts[0].case_id, home.id);

        // Edits made from the family case change the one home file and return the family case.
        let edit = CaseChartInput { id: Some(mum.clone()), ..natal("Mum Edited", 1961) };
        let f = upsert_case_chart_in_dir(&root, &fam.id, edit).unwrap();
        assert_eq!(f.id, fam.id);
        assert_eq!(f.charts.iter().find(|c| c.id == mum).unwrap().label, "Mum Edited");
        assert_eq!(get_case_in_dir(&root, &home.id).unwrap().charts[0].label, "Mum Edited");
        update_chart_metadata_in_dir(&root, &fam.id, &mum, Some("client"), None, None, None).unwrap();
        assert_eq!(get_case_in_dir(&root, &home.id).unwrap().charts[0].subject_designation, "client");
        assert!(!root.join(&fam.id).join("charts").join(format!("{mum}.toml")).exists());

        // The photo stays in the home case's media and travels from there.
        let png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==";
        let h = attach_case_media_bytes_in_dir(&root, &home.id, "mum.png", png, "").unwrap();
        let f = set_chart_photo_in_dir(&root, &fam.id, &mum, Some(&h.media[0].id), "Mum laughing").unwrap();
        assert_eq!(f.charts.iter().find(|c| c.id == mum).unwrap().photo.as_ref().unwrap().media_id, h.media[0].id);
        assert!(f.media.is_empty());
        assert!(export_chart_photo_in_dir(&root, &fam.id, &mum).unwrap().is_some());

        // Family links may use linked charts; "remove" only unlinks and drops them.
        let rel = FamilyLink { from_chart_id: mum.clone(), to_chart_id: kid.clone(), kind: FamilyLinkKind::Parent };
        set_case_family_links_in_dir(&root, &fam.id, vec![rel]).unwrap();
        let f = delete_case_chart_in_dir(&root, &fam.id, &mum).unwrap();
        assert_eq!(f.charts.len(), 1);
        assert!(f.family_links.is_empty() && f.linked_charts.is_empty());
        assert_eq!(get_case_in_dir(&root, &home.id).unwrap().charts.len(), 1, "home keeps it");
        assert!(unlink_chart_from_case_in_dir(&root, &fam.id, &mum).is_err());

        // A deleted home chart leaves a dangling link: skipped, then dropped on the next save.
        link_chart_to_case_in_dir(&root, &fam.id, &home.id, &mum).unwrap();
        delete_case_chart_in_dir(&root, &home.id, &mum).unwrap();
        let f = get_case_in_dir(&root, &fam.id).unwrap();
        assert_eq!((f.charts.len(), f.linked_charts.len()), (1, 0));
        assert!(fs::read_to_string(root.join(&fam.id).join("case.toml")).unwrap().contains("linked_charts"));
        update_case_meta_in_dir(&root, &fam.id, None, None, Some("s".into()), None, None).unwrap();
        assert!(!fs::read_to_string(root.join(&fam.id).join("case.toml")).unwrap().contains("linked_charts"));

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn moving_linked_and_home_charts_keeps_links_working() {
        let tmp = link_test_root("move");
        let root = tmp.join("cases");
        let home = create_case_in_dir(&root, "Dad", "person", "", vec![], None, Some(natal("Dad", 1958))).unwrap();
        let dad = home.charts[0].id.clone();
        let fam = create_case_in_dir(&root, "Fam", "family", "", vec![], None, None).unwrap();
        let other = create_case_in_dir(&root, "Other", "person", "", vec![], None, None).unwrap();
        link_chart_to_case_in_dir(&root, &fam.id, &home.id, &dad).unwrap();

        // Moving the link moves only the link.
        let r = move_chart_between_cases_in_dir(&root, &fam.id, &dad, &other.id, false).unwrap();
        assert!(r.source_case.unwrap().charts.is_empty());
        assert_eq!(r.target_case.linked_charts.len(), 1);
        assert_eq!(get_case_in_dir(&root, &home.id).unwrap().charts.len(), 1);

        // Moving the home chart re-points links at its new home.
        let archive = create_case_in_dir(&root, "Archive", "person", "", vec![], None, None).unwrap();
        let r = move_chart_between_cases_in_dir(&root, &home.id, &dad, &archive.id, false).unwrap();
        let o = get_case_in_dir(&root, &other.id).unwrap();
        assert_eq!(o.charts.len(), 1);
        assert_eq!(o.charts[0].linked_from_case_id.as_deref(), Some(archive.id.as_str()));
        assert_eq!(o.charts[0].id, r.chart.id);

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn linked_chart_obeys_home_case_lock() {
        let tmp = link_test_root("lock");
        let root = tmp.join("cases");
        let home = create_case_in_dir(&root, "Private", "person", "", vec![], None, Some(natal("Secret", 1970))).unwrap();
        let id = home.charts[0].id.clone();
        let fam = create_case_in_dir(&root, "Fam", "family", "", vec![], None, None).unwrap();
        link_chart_to_case_in_dir(&root, &fam.id, &home.id, &id).unwrap();
        let vault_root = crate::vault_crypto::vault_root_from_cases_dir(&root);
        crate::vault_crypto::encrypt_vault_item_in_root(
            &vault_root, "case", &home.id, None, false, Some("LinkPass!"), None, None, None,
        )
        .unwrap();
        crate::vault_crypto::lock_vault_item_in_root(&vault_root, "case", &home.id, None);

        let f = get_case_in_dir(&root, &fam.id).unwrap();
        assert!(!f.is_locked);
        let c = &f.charts[0];
        assert!(c.is_locked && c.year == 0 && c.label != "Secret" && c.photo.is_none());
        assert!(list_vault_charts_in_dir(&root).is_empty());
        let edit = CaseChartInput { id: Some(id.clone()), ..natal("Leak", 1971) };
        assert!(upsert_case_chart_in_dir(&root, &fam.id, edit).is_err());
        // Unlinking needs no access to the locked chart.
        assert!(unlink_chart_from_case_in_dir(&root, &fam.id, &id).unwrap().charts.is_empty());

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn case_meta_without_linked_charts_still_loads() {
        let tmp = link_test_root("oldmeta");
        let dir = tmp.join("cases").join("old");
        fs::create_dir_all(&dir).unwrap();
        fs::write(
            dir.join("case.toml"),
            "id = \"old\"\ntitle = \"Old\"\ncategory = \"familytree\"\ncreated_utc = \"2020-01-01T00:00:00Z\"\nupdated_utc = \"2020-01-01T00:00:00Z\"\n",
        )
        .unwrap();
        let c = get_case_in_dir(&tmp.join("cases"), "old").unwrap();
        assert!(c.linked_charts.is_empty());
        assert_eq!(c.category, "family");
        let _ = fs::remove_dir_all(&tmp);
    }
}
