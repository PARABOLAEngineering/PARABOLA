//! Universal rival astrology chart mass-importer and smart text/HTML/AI extractor.
//!
//! Supports direct lossless import from formats reverse-engineered from real exports
//! plus every widely used astrology desktop, web, and mobile platform:
//! - Janus `.chd` binary recent/chart databases (61,159-byte fixed-stride records)
//! - AstroDataBank XML (`adb_export_*.xsd`) & JSON exports (tolerant of unescaped quotes)
//! - Astrolog / Quick*Chart fixed-width `.qck` & Astrolog `.as` command files
//! - legacy vendor / Astroplus / Sarastro / PlanetDance / Kairon / Morinus `.aaf`
//! - ZET 9 `.zbs` / `.zbf` semicolon records
//! - Solar Fire / Astro Gold text/share exports & `.sfcht` printable record extraction
//! - Astro-Seek & Astro.com chart URLs / copy-paste blocks
//! - Generic CSV / TSV / JSON spreadsheets & exports (TimePassages, Co-Star, CHANI, Time Nomad, etc.)
//! - PARABOLA AI extraction schema (`parabola-extract-v1`), `parabola://v1/cast?...` &
//!   `parabola://v1/import?data=...` deep links (Gemini / Apple Intelligence / OS Share)
//! - Offline deterministic HTML & natural-language birth-data extractor.

use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;

use laminar_one::bindings::{SE_JUL_CAL, swe_julday};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::analysis::search_cities;
use crate::cases::{
    CaseChartInput, InvestigationCase, create_case_in_dir, get_case_in_dir, list_cases_in_dir,
    resolve_vault_cases_dir, upsert_case_chart_in_dir, upsert_case_note_in_dir,
};

pub const CHD_RECORD_SIZE: usize = 61_159;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ImportFormatDescriptor {
    pub id: String,
    pub name: String,
    pub extensions: Vec<String>,
    pub rival_apps: Vec<String>,
    pub description: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ImportedChartDraft {
    pub label: String,
    pub subject_name: String,
    pub role: String,
    pub category: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pronouns: Option<String>,
    pub year: i32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub month: Option<u32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub day: Option<u32>,
    pub time_type: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub time_str: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub location_name: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub country: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub timezone: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub utc_offset_hours: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub lat: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub lon: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub jd_ut_override: Option<f64>,
    pub hsys: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sidereal_ayanamsa: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub received_settings: Option<crate::ui_theme::DefaultChartSettings>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub settings_source_label: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub rodden_rating: Option<String>,
    pub source_format: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub notes_markdown: Option<String>,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub alternate_charts: Vec<CaseChartInput>,
    #[serde(default)]
    pub event_charts: Vec<CaseChartInput>,
}

impl Default for ImportedChartDraft {
    fn default() -> Self {
        Self {
            label: String::new(),
            subject_name: String::new(),
            role: "natal".to_string(),
            category: "person".to_string(),
            pronouns: None,
            year: 2000,
            month: None,
            day: None,
            time_type: "UNKNOWN".to_string(),
            time_str: None,
            location_name: None,
            country: None,
            timezone: None,
            utc_offset_hours: None,
            lat: None,
            lon: None,
            jd_ut_override: None,
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            sidereal_config: None,
            received_settings: None,
            settings_source_label: None,
            rodden_rating: None,
            source_format: String::new(),
            notes_markdown: None,
            tags: Vec::new(),
            alternate_charts: Vec::new(),
            event_charts: Vec::new(),
        }
    }
}

impl ImportedChartDraft {
    pub fn natal(
        subject_name: impl Into<String>,
        year: i32,
        source_format: impl Into<String>,
    ) -> Self {
        let subj = subject_name.into();
        Self {
            label: format!("{subj} — Natal"),
            subject_name: subj,
            year,
            source_format: source_format.into(),
            ..Default::default()
        }
    }

    pub fn to_case_chart_input(&self) -> CaseChartInput {
        let loc = self
            .location_name
            .as_deref()
            .and_then(|city| join_city_country(city, self.country.as_deref()))
            .or_else(|| self.location_name.clone());
        let hsys = if self.hsys.trim().is_empty() {
            "W".to_string()
        } else {
            self.hsys.clone()
        };
        let sid_ay = self.sidereal_ayanamsa.or_else(|| {
            self.received_settings
                .as_ref()
                .filter(|s| s.zodiac_mode == "sidereal")
                .and_then(|s| s.sidereal_ayanamsa)
        });
        let received_settings = self.received_settings.clone().or_else(|| {
            if self.source_format.trim().is_empty() {
                None
            } else {
                Some(synthesize_import_settings(
                    &self.source_format,
                    &hsys,
                    sid_ay,
                    None,
                ))
            }
        });
        let settings_source_label = self.settings_source_label.clone().or_else(|| {
            crate::cases::default_settings_source_label(
                (!self.source_format.trim().is_empty()).then_some(self.source_format.as_str()),
            )
        });
        CaseChartInput {
            id: None,
            label: self.label.clone(),
            role: self.role.clone(),
            pronouns: self.pronouns.clone(),
            year: self.year,
            month: self.month,
            day: self.day,
            time_type: self.time_type.clone(),
            time_str: self.time_str.clone(),
            location_name: loc,
            timezone: self.timezone.clone(),
            lat: self.lat,
            lon: self.lon,
            hsys,
            sidereal_ayanamsa: sid_ay,
            sidereal_config: self.sidereal_config.clone(),
            jd_ut_override: self.jd_ut_override,
            utc_offset_hours: self.utc_offset_hours,
            source_format: Some(self.source_format.clone()),
            derived_from_chart_id: None,
            rodden_rating: self.rodden_rating.clone(),
            received_settings,
            settings_source_label,
            prefer_user_defaults: Some(false),
            ..Default::default()
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ParsedImportBatch {
    pub format_detected: String,
    pub source_name: String,
    pub total_records_seen: usize,
    pub entries: Vec<ImportedChartDraft>,
    #[serde(default)]
    pub warnings: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CommittedImportedChart {
    pub case_id: String,
    pub case_title: String,
    pub chart_id: String,
    pub label: String,
    pub role: String,
    pub jd_ut: f64,
    pub date_display: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub location_name: Option<String>,
    pub is_new_case: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MassImportCommitReport {
    pub format_detected: String,
    pub mode: String,
    pub parsed_count: usize,
    pub imported_count: usize,
    pub skipped_count: usize,
    pub opened_directly: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub primary_draft: Option<ImportedChartDraft>,
    #[serde(default)]
    pub created_case_ids: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub inbox_case_id: Option<String>,
    #[serde(default)]
    pub imported_charts: Vec<CommittedImportedChart>,
    #[serde(default)]
    pub warnings: Vec<String>,
}

pub fn list_supported_import_formats() -> Vec<ImportFormatDescriptor> {
    vec![
        ImportFormatDescriptor {
            id: "jhd".into(),
            name: "Jagannatha Hora Chart (.jhd)".into(),
            extensions: vec!["jhd".into()],
            rival_apps: vec!["Jagannatha Hora".into()],
            description: "Jyotish text chart files preserving Sidereal Lahiri, Whole Sign houses, and Vedic chart defaults.".into(),
        },
        ImportFormatDescriptor {
            id: "chd_binary".into(),
            name: "Janus Binary Chart Database (.chd)".into(),
            extensions: vec!["chd".into()],
            rival_apps: vec!["Janus".into()],
            description: "61,159-byte fixed-stride Janus records including West-positive coordinates, UTC offsets, JD, and notes.".into(),
        },
        ImportFormatDescriptor {
            id: "adb_xml".into(),
            name: "AstroDataBank XML Export (.xml)".into(),
            extensions: vec!["xml".into()],
            rival_apps: vec!["Astrodatabank".into(), "Astrodienst".into()],
            description: "Full adb_export XML schema with Rodden ratings, biographies, categories, relationships, events, and unescaped quote recovery.".into(),
        },
        ImportFormatDescriptor {
            id: "adb_json".into(),
            name: "AstroDataBank JSON Export (.json)".into(),
            extensions: vec!["json".into()],
            rival_apps: vec!["Astrodatabank".into(), "Astrodienst".into()],
            description: "AstroDataBank JSON export with $t text nodes, categories, events, and alternative birth records.".into(),
        },
        ImportFormatDescriptor {
            id: "qck".into(),
            name: "Quick*Chart Fixed-Width (.qck)".into(),
            extensions: vec!["qck".into(), "txt".into()],
            rival_apps: vec!["Astrolog".into(), "Quick*Chart".into()],
            description: "100/101-column fixed-width records with MMM DD, YYYY, AM/PM, West-positive TZ offset, and DMS coordinates.".into(),
        },
        ImportFormatDescriptor {
            id: "aaf".into(),
            name: "Astrological Exchange Format (.aaf)".into(),
            extensions: vec!["aaf".into()],
            rival_apps: vec!["Astrodienst".into(), "Astroplus".into(), "Sarastro".into(), "PlanetDance".into(), "Kairon".into(), "Morinus".into()],
            description: "#A93/#B93/#COM standard interchange records used across European desktop suites.".into(),
        },
        ImportFormatDescriptor {
            id: "astrolog_as".into(),
            name: "Astrolog Command Scripts (.as)".into(),
            extensions: vec!["as".into()],
            rival_apps: vec!["Astrolog".into()],
            description: "Extracts single or multi-chart -qb / -q / -qa / -zi birth specifications.".into(),
        },
        ImportFormatDescriptor {
            id: "zet_zbs".into(),
            name: "ZET Database (.zbs / .zbf)".into(),
            extensions: vec!["zbs".into(), "zbf".into()],
            rival_apps: vec!["ZET 9".into()],
            description: "Semicolon-delimited ZET natal/event records.".into(),
        },
        ImportFormatDescriptor {
            id: "solarfire_astrogold".into(),
            name: "Solar Fire & Astro Gold Exports".into(),
            extensions: vec!["sfcht".into(), "txt".into()],
            rival_apps: vec!["Solar Fire".into(), "Astro Gold".into(), "TimePassages".into()],
            description: "Labeled share text, multi-block plain text exports, and printable .sfcht records.".into(),
        },
        ImportFormatDescriptor {
            id: "astro_urls".into(),
            name: "Astro-Seek & Astro.com URLs / Web Exports".into(),
            extensions: vec!["url".into(), "txt".into()],
            rival_apps: vec!["Astro-Seek".into(), "Astro.com".into(), "CHANI".into(), "Co-Star".into(), "Time Nomad".into(), "LUNA".into()],
            description: "Direct URL query parsing (narozeni_*, Astro.com links) and pasted web app profiles.".into(),
        },
        ImportFormatDescriptor {
            id: "csv_tsv_json".into(),
            name: "CSV / TSV Spreadsheets & Generic JSON".into(),
            extensions: vec!["csv".into(), "tsv".into(), "json".into()],
            rival_apps: vec!["Excel / Sheets".into(), "Co-Star".into(), "TimePassages".into(), "Custom Archives".into()],
            description: "Header-aliased CSV/TSV tables and JSON arrays/objects.".into(),
        },
        ImportFormatDescriptor {
            id: "parabola_extract_v1".into(),
            name: "Gemini / Apple Intelligence Structured Extract".into(),
            extensions: vec!["json".into(), "parabola".into()],
            rival_apps: vec!["Gemini".into(), "Apple Intelligence".into(), "Siri Shortcuts".into()],
            description: "parabola-extract-v1 JSON and parabola://v1/cast|import URIs emitted by AI assistants.".into(),
        },
        ImportFormatDescriptor {
            id: "smart_text".into(),
            name: "Smart Webpage HTML & Screen Text Extractor".into(),
            extensions: vec!["html".into(), "htm".into(), "txt".into()],
            rival_apps: vec!["Webpages".into(), "Wikipedia".into(), "OS Share / Process Text".into()],
            description: "Offline HTML/text birth-data extraction matching dates, times, DMS/decimal coords, and gazetteer cities.".into(),
        },
    ]
}

// ── Public Entry Points ──────────────────────────────────────────────────────

pub fn parse_import_bytes(
    bytes: &[u8],
    file_name: Option<&str>,
    format_hint: Option<&str>,
) -> Result<ParsedImportBatch, String> {
    if bytes.len() as u64 > MAX_IMPORT_BYTES {
        return Err("Import data is larger than the 64 MB limit".to_string());
    }
    let source_name = file_name
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "import_payload".to_string());
    let ext = file_name
        .and_then(|n| Path::new(n).extension().and_then(|s| s.to_str()))
        .map(|s| s.to_ascii_lowercase());
    let hint = format_hint
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| !s.is_empty() && s != "auto");

    // 1. Binary Janus CHD check
    let is_chd_hint = matches!(hint.as_deref(), Some("chd" | "chd_binary" | "janus"))
        || ext.as_deref() == Some("chd");
    if is_chd_hint
        || (bytes.len() >= CHD_RECORD_SIZE
            && bytes.len() % CHD_RECORD_SIZE == 0
            && looks_like_chd(bytes))
    {
        return parse_chd_bytes(bytes, &source_name);
    }

    // 2. Binary Solar Fire .sfcht printable extractor if NUL/control dense
    let is_sfcht = ext.as_deref() == Some("sfcht") || hint.as_deref() == Some("sfcht");
    if is_sfcht {
        return parse_sfcht_bytes(bytes, &source_name);
    }

    // Decode UTF-8 (fallback Latin-1 if binary-ish text)
    let text = match std::str::from_utf8(bytes) {
        Ok(s) => s.to_string(),
        Err(_) => bytes.iter().map(|&b| b as char).collect(),
    };
    let eff_hint = if ext.as_deref() == Some("jhd") && hint.is_none() {
        Some("jhd")
    } else {
        format_hint
    };
    parse_import_text(&text, Some(&source_name), eff_hint)
}

/// Largest import file read into memory.
const MAX_IMPORT_BYTES: u64 = 64 * 1024 * 1024;
/// Most records any one import will produce.
const MAX_IMPORT_RECORDS: usize = 100_000;

pub fn parse_import_file(
    file_path: &str,
    format_hint: Option<&str>,
) -> Result<ParsedImportBatch, String> {
    use std::io::Read;
    let name = Path::new(file_path)
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("import");
    // Errors name only the file, never the directory it sits in.
    let f = std::fs::File::open(file_path).map_err(|e| format!("Failed to read '{name}': {e}"))?;
    let too_big = || format!("'{name}' is larger than the 64 MB import limit");
    let len = f.metadata().map_err(|e| format!("Failed to read '{name}': {e}"))?.len();
    if len > MAX_IMPORT_BYTES {
        return Err(too_big());
    }
    let mut bytes = Vec::new();
    f.take(MAX_IMPORT_BYTES + 1)
        .read_to_end(&mut bytes)
        .map_err(|e| format!("Failed to read '{name}': {e}"))?;
    if bytes.len() as u64 > MAX_IMPORT_BYTES {
        return Err(too_big());
    }
    parse_import_bytes(&bytes, Some(name), format_hint)
}

pub fn parse_import_text(
    raw_text: &str,
    source_name: Option<&str>,
    format_hint: Option<&str>,
) -> Result<ParsedImportBatch, String> {
    let name = source_name
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "clipboard_or_text".to_string());
    let trimmed = raw_text.trim();
    if trimmed.is_empty() {
        return Ok(ParsedImportBatch {
            format_detected: "empty".to_string(),
            source_name: name,
            total_records_seen: 0,
            entries: Vec::new(),
            warnings: vec!["Input was empty.".to_string()],
        });
    }

    let hint = format_hint
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| !s.is_empty() && s != "auto");

    // 0. Deep link parabola://v1/...
    if matches!(hint.as_deref(), Some("parabola_deeplink" | "deeplink"))
        || trimmed.contains("parabola://v1/cast")
        || trimmed.contains("parabola://v1/import")
        || trimmed.contains("parabola://v1/extract")
    {
        if let Some(batch) = try_parse_parabola_deeplinks(trimmed, &name) {
            return Ok(batch);
        }
    }

    // 0b. Jagannatha Hora (.jhd)
    if hint.as_deref() == Some("jhd") || name.to_ascii_lowercase().ends_with(".jhd") {
        if let Some(batch) = parse_jhd_text(trimmed, &name) {
            return Ok(batch);
        }
    }

    // 1. JSON (ADB JSON, parabola-extract-v1, generic JSON)
    if matches!(
        hint.as_deref(),
        Some("adb_json" | "json" | "parabola_extract_v1" | "csv_tsv_json")
    ) || trimmed.starts_with('{')
        || trimmed.starts_with('[')
    {
        if let Ok(mut val) = serde_json::from_str::<Value>(trimmed) {
            // The browser extension's offline export wraps its charts in a dossier.
            if val["schema"] == "parabola-recon-dossier-v1" {
                val = val["dossier"].take();
            }
            if val.get("astrodatabank_export").is_some()
                || val.get("adb_entry").is_some()
                || hint.as_deref() == Some("adb_json")
            {
                return parse_adb_json_value(&val, &name);
            }
            if val.get("schema").and_then(|s| s.as_str()) == Some("parabola-extract-v1")
                || val.get("charts").is_some()
                || hint.as_deref() == Some("parabola_extract_v1")
            {
                if let Some(batch) = parse_parabola_extract_json(&val, &name) {
                    return Ok(batch);
                }
            }
            return parse_generic_json_value(&val, &name);
        }
    }

    // 2. ADB XML
    if hint.as_deref() == Some("adb_xml")
        || trimmed.contains("<astrodatabank_export")
        || trimmed.contains("<adb_entry")
    {
        return parse_adb_xml(trimmed, &name);
    }

    // 3. AAF (#A93: / #B93:)
    if hint.as_deref() == Some("aaf")
        || trimmed.lines().any(|l| l.trim_start().starts_with("#A93:"))
    {
        return parse_aaf(trimmed, &name);
    }

    // 4. QCK (fixed width ~100 chars or explicit hint)
    if hint.as_deref() == Some("qck") || looks_like_qck_text(trimmed) {
        return parse_qck(trimmed, &name);
    }

    // 5. Astrolog .as (-qb / -q / -qa)
    if matches!(hint.as_deref(), Some("astrolog" | "astrolog_as" | "as"))
        || trimmed.lines().any(|l| {
            let t = l.trim_start();
            t.starts_with("-qb ") || t.starts_with("-q ") || t.starts_with("-qa ")
        })
    {
        return parse_astrolog_as(trimmed, &name);
    }

    // 6. ZET 9 (.zbs / semicolon delimited)
    if matches!(hint.as_deref(), Some("zet" | "zet_zbs" | "zbs")) || looks_like_zet_zbs(trimmed) {
        return parse_zet_zbs(trimmed, &name);
    }

    // 7. Astro-Seek / Astro.com URLs
    if matches!(hint.as_deref(), Some("astro_urls" | "url"))
        || trimmed.contains("horoscopes.astro-seek.com")
        || trimmed.contains("narozeni_rok=")
    {
        if let Some(batch) = try_parse_astro_urls(trimmed, &name) {
            return Ok(batch);
        }
    }

    // 8. Solar Fire / Astro Gold key-value share blocks
    if matches!(
        hint.as_deref(),
        Some("solarfire_astrogold" | "solarfire" | "astrogold")
    ) || looks_like_key_value_chart(trimmed)
    {
        let batch = parse_solar_fire_key_values(trimmed, &name);
        if !batch.entries.is_empty() || hint.is_some() {
            return Ok(batch);
        }
    }

    // 9. CSV / TSV
    if matches!(hint.as_deref(), Some("csv" | "tsv" | "csv_tsv_json"))
        || looks_like_csv_or_tsv(trimmed)
    {
        let batch = parse_csv_or_tsv(trimmed, &name);
        if !batch.entries.is_empty() || hint.is_some() {
            return Ok(batch);
        }
    }

    // 10. Fallback: Smart HTML & Natural-Language Text Extractor
    Ok(extract_charts_from_unstructured_text(trimmed, &name))
}

pub fn commit_import_batch(
    batch: &ParsedImportBatch,
    mode: &str,
    target_case_id: Option<&str>,
    inbox_title: Option<&str>,
    force_save: bool,
) -> Result<MassImportCommitReport, String> {
    commit_import_batch_in_dir(
        &resolve_vault_cases_dir(),
        batch,
        mode,
        target_case_id,
        inbox_title,
        force_save,
    )
}

pub(crate) fn commit_import_batch_in_dir(
    cases_root: &Path,
    batch: &ParsedImportBatch,
    mode: &str,
    target_case_id: Option<&str>,
    inbox_title: Option<&str>,
    force_save: bool,
) -> Result<MassImportCommitReport, String> {
    if batch.entries.is_empty() {
        return Ok(MassImportCommitReport {
            format_detected: batch.format_detected.clone(),
            mode: mode.to_string(),
            parsed_count: 0,
            imported_count: 0,
            skipped_count: 0,
            opened_directly: false,
            primary_draft: None,
            created_case_ids: Vec::new(),
            inbox_case_id: None,
            imported_charts: Vec::new(),
            warnings: batch.warnings.clone(),
        });
    }

    let norm_mode = match mode.trim().to_ascii_lowercase().as_str() {
        "per_case" | "one_case_per_chart" | "per-case" => "one_case_per_chart",
        "inbox" | "inbox_case" => "inbox_case",
        "existing" | "existing_case" | "case" => "existing_case",
        _ => "smart",
    };

    // Smart rule requested by user:
    // If single chart (unless force_save / explicit inbox / explicit existing case):
    // open it directly without forcing vault write so the user can view & click Save!
    if norm_mode == "smart" && batch.entries.len() == 1 && !force_save && target_case_id.is_none() {
        return Ok(MassImportCommitReport {
            format_detected: batch.format_detected.clone(),
            mode: norm_mode.to_string(),
            parsed_count: 1,
            imported_count: 0,
            skipped_count: 0,
            opened_directly: true,
            primary_draft: Some(batch.entries[0].clone()),
            created_case_ids: Vec::new(),
            inbox_case_id: None,
            imported_charts: Vec::new(),
            warnings: batch.warnings.clone(),
        });
    }

    let effective_mode = if norm_mode == "smart" {
        if target_case_id.is_some() {
            "existing_case"
        } else {
            "inbox_case"
        }
    } else {
        norm_mode
    };

    let mut report = MassImportCommitReport {
        format_detected: batch.format_detected.clone(),
        mode: effective_mode.to_string(),
        parsed_count: batch.entries.len(),
        imported_count: 0,
        skipped_count: 0,
        opened_directly: false,
        primary_draft: batch.entries.first().cloned(),
        created_case_ids: Vec::new(),
        inbox_case_id: None,
        imported_charts: Vec::new(),
        warnings: batch.warnings.clone(),
    };

    match effective_mode {
        "one_case_per_chart" => {
            for draft in &batch.entries {
                match save_draft_as_new_case(cases_root, draft) {
                    Ok((case_obj, primary_rec)) => {
                        report.created_case_ids.push(case_obj.id.clone());
                        report.imported_count += 1;
                        report.imported_charts.push(CommittedImportedChart {
                            case_id: case_obj.id.clone(),
                            case_title: case_obj.title.clone(),
                            chart_id: primary_rec.id.clone(),
                            label: primary_rec.label.clone(),
                            role: primary_rec.role.clone(),
                            jd_ut: primary_rec.jd_ut,
                            date_display: primary_rec.date_display.clone(),
                            location_name: primary_rec.location_name.clone(),
                            is_new_case: true,
                        });
                    }
                    Err(e) => {
                        report.skipped_count += 1;
                        report
                            .warnings
                            .push(format!("Skipped '{}': {e}", draft.label));
                    }
                }
            }
        }
        "existing_case" => {
            let cid = target_case_id
                .filter(|s| !s.trim().is_empty())
                .ok_or_else(|| "target_case_id required for existing_case mode".to_string())?;
            let existing = get_case_in_dir(cases_root, cid)
                .ok_or_else(|| format!("Case '{cid}' not found"))?;
            append_drafts_to_case(cases_root, &existing.id, false, &batch.entries, &mut report)?;
        }
        _ => {
            // inbox_case: put all imported charts into one sortable Import Inbox case
            let clean_title = inbox_title
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
                .unwrap_or_else(|| format!("Import Inbox — {}", batch.source_name));

            // Reuse existing matching Inbox case if exact title already exists
            let existing_inbox = list_cases_in_dir(cases_root)
                .into_iter()
                .find(|s| s.title.eq_ignore_ascii_case(&clean_title));
            let (case_id, is_new) = if let Some(s) = existing_inbox {
                (s.id, false)
            } else {
                let created = create_case_in_dir(
                    cases_root,
                    &clean_title,
                    "investigation",
                    &format!(
                        "Batch import from {} ({} entries). Use Move / New Case to sort charts into individual Cases.",
                        batch.source_name,
                        batch.entries.len()
                    ),
                    vec!["import-inbox".to_string(), batch.format_detected.clone()],
                    None,
                    None,
                )?;
                report.created_case_ids.push(created.id.clone());
                (created.id, true)
            };
            report.inbox_case_id = Some(case_id.clone());
            append_drafts_to_case(cases_root, &case_id, is_new, &batch.entries, &mut report)?;
        }
    }

    Ok(report)
}

fn save_draft_as_new_case(
    cases_root: &Path,
    draft: &ImportedChartDraft,
) -> Result<(InvestigationCase, crate::cases::CaseChartRecord), String> {
    let mut tags = draft.tags.clone();
    if !tags.iter().any(|t| t == &draft.source_format) {
        tags.push(draft.source_format.clone());
    }
    if let Some(rr) = &draft.rodden_rating {
        tags.push(format!("rodden-{rr}"));
    }
    let summary = format!(
        "Imported from {}{}",
        draft.source_format,
        draft
            .rodden_rating
            .as_ref()
            .map(|r| format!(" (Rodden {r})"))
            .unwrap_or_default()
    );
    let mut case_obj = create_case_in_dir(
        cases_root,
        if draft.subject_name.trim().is_empty() {
            &draft.label
        } else {
            &draft.subject_name
        },
        &draft.category,
        &summary,
        tags,
        draft.pronouns.clone(),
        Some(draft.to_case_chart_input()),
    )?;
    let primary_rec = case_obj
        .charts
        .first()
        .cloned()
        .ok_or_else(|| "Missing primary chart after case creation".to_string())?;

    for alt in &draft.alternate_charts {
        if let Ok(updated) = upsert_case_chart_in_dir(cases_root, &case_obj.id, alt.clone()) {
            case_obj = updated;
        }
    }
    for ev in &draft.event_charts {
        if let Ok(updated) = upsert_case_chart_in_dir(cases_root, &case_obj.id, ev.clone()) {
            case_obj = updated;
        }
    }
    if let Some(notes) = draft
        .notes_markdown
        .as_deref()
        .filter(|s| !s.trim().is_empty())
    {
        if let Ok(updated) = upsert_case_note_in_dir(
            cases_root,
            &case_obj.id,
            None,
            &format!(
                "{} — Source Notes",
                draft.source_format.to_ascii_uppercase()
            ),
            notes,
            Some(primary_rec.id.clone()),
            false,
        ) {
            case_obj = updated;
        }
    }
    Ok((case_obj, primary_rec))
}

fn append_drafts_to_case(
    cases_root: &Path,
    case_id: &str,
    is_new_case: bool,
    entries: &[ImportedChartDraft],
    report: &mut MassImportCommitReport,
) -> Result<(), String> {
    let mut current = get_case_in_dir(cases_root, case_id)
        .ok_or_else(|| format!("Case '{case_id}' not found"))?;
    let mut bio_notes = Vec::new();
    for draft in entries {
        let before_ids: BTreeSet<String> = current.charts.iter().map(|c| c.id.clone()).collect();
        match upsert_case_chart_in_dir(cases_root, case_id, draft.to_case_chart_input()) {
            Ok(updated) => {
                let rec = updated
                    .charts
                    .iter()
                    .find(|c| !before_ids.contains(&c.id))
                    .or_else(|| updated.charts.last())
                    .cloned()
                    .ok_or_else(|| "Inserted chart not found".to_string())?;
                current = updated;
                report.imported_count += 1;
                report.imported_charts.push(CommittedImportedChart {
                    case_id: current.id.clone(),
                    case_title: current.title.clone(),
                    chart_id: rec.id.clone(),
                    label: rec.label.clone(),
                    role: rec.role.clone(),
                    jd_ut: rec.jd_ut,
                    date_display: rec.date_display.clone(),
                    location_name: rec.location_name.clone(),
                    is_new_case,
                });
                if let Some(n) = draft
                    .notes_markdown
                    .as_deref()
                    .filter(|s| !s.trim().is_empty())
                {
                    bio_notes.push(format!("### {}\n{}", draft.label, n.trim()));
                }
            }
            Err(e) => {
                report.skipped_count += 1;
                report
                    .warnings
                    .push(format!("Skipped '{}': {e}", draft.label));
            }
        }
    }
    if !bio_notes.is_empty() && bio_notes.len() <= 25 {
        let _ = upsert_case_note_in_dir(
            cases_root,
            case_id,
            None,
            &format!("Imported Notes ({})", entries.len()),
            &bio_notes.join("\n\n"),
            None,
            false,
        );
    }
    Ok(())
}

// ── 1. Janus .chd Binary Parser ──────────────────────────────────────────────

fn read_latin1_trimmed(slice: &[u8]) -> String {
    let cut = slice.iter().position(|&b| b == 0).unwrap_or(slice.len());
    slice[..cut]
        .iter()
        .map(|&b| b as char)
        .collect::<String>()
        .trim()
        .to_string()
}

fn read_le_i32(slice: &[u8], off: usize) -> Option<i32> {
    let arr: [u8; 4] = slice.get(off..off + 4)?.try_into().ok()?;
    Some(i32::from_le_bytes(arr))
}

fn read_le_u32(slice: &[u8], off: usize) -> Option<u32> {
    let arr: [u8; 4] = slice.get(off..off + 4)?.try_into().ok()?;
    Some(u32::from_le_bytes(arr))
}

fn read_le_f64(slice: &[u8], off: usize) -> Option<f64> {
    let arr: [u8; 8] = slice.get(off..off + 8)?.try_into().ok()?;
    let v = f64::from_le_bytes(arr);
    v.is_finite().then_some(v)
}

fn looks_like_chd(bytes: &[u8]) -> bool {
    if bytes.len() < CHD_RECORD_SIZE || bytes.len() % CHD_RECORD_SIZE != 0 {
        return false;
    }
    let Some(day) = read_le_i32(bytes, 0xd6) else {
        return false;
    };
    let Some(month) = read_le_i32(bytes, 0xda) else {
        return false;
    };
    let Some(year) = read_le_i32(bytes, 0xde) else {
        return false;
    };
    let Some(jd) = read_le_f64(bytes, 0x15d) else {
        return false;
    };
    (1..=31).contains(&day)
        && (1..=12).contains(&month)
        && (-5000..=5000).contains(&year)
        && jd > 1_000_000.0
        && jd < 4_000_000.0
}

fn decimal_hours_to_hms(hours: f64) -> String {
    let h_clamped = hours.rem_euclid(24.0);
    let total_sec = (h_clamped * 3600.0).round() as u32 % 86_400;
    let hh = total_sec / 3600;
    let mm = (total_sec % 3600) / 60;
    let ss = total_sec % 60;
    format!("{hh:02}:{mm:02}:{ss:02}")
}

fn parse_chd_bytes(bytes: &[u8], source_name: &str) -> Result<ParsedImportBatch, String> {
    if bytes.len() < CHD_RECORD_SIZE {
        return Err(format!(
            "File shorter than 1 Janus .chd record ({CHD_RECORD_SIZE} bytes)"
        ));
    }
    let mut nrecs = bytes.len() / CHD_RECORD_SIZE;
    let mut warnings = Vec::new();
    if bytes.len() % CHD_RECORD_SIZE != 0 {
        warnings.push(format!(
            "File size {} has trailing {} bytes beyond {nrecs} records",
            bytes.len(),
            bytes.len() % CHD_RECORD_SIZE
        ));
    }

    if nrecs > MAX_IMPORT_RECORDS {
        warnings.push(format!("Only the first {MAX_IMPORT_RECORDS} of {nrecs} records were read"));
        nrecs = MAX_IMPORT_RECORDS;
    }
    let mut entries = Vec::with_capacity(nrecs);
    for idx in 0..nrecs {
        let rec = &bytes[idx * CHD_RECORD_SIZE..(idx + 1) * CHD_RECORD_SIZE];
        let chart_kind = read_le_u32(rec, 0x00).unwrap_or(9);
        let name = read_latin1_trimmed(&rec[0x04..0x5e]);
        let subtitle = read_latin1_trimmed(&rec[0x5e..0xd6]);
        let day = read_le_i32(rec, 0xd6).unwrap_or(1).clamp(1, 31) as u32;
        let month = read_le_i32(rec, 0xda).unwrap_or(1).clamp(1, 12) as u32;
        let year = read_le_i32(rec, 0xde).unwrap_or(2000);
        let local_hr = read_le_f64(rec, 0xea).unwrap_or(12.0);
        let country_state = read_latin1_trimmed(&rec[0xf2..0x110]);
        let city = read_latin1_trimmed(&rec[0x110..0x12e]);
        let tz_str = read_latin1_trimmed(&rec[0x12e..0x13d]);
        let tz_west_hr = read_le_f64(rec, 0x13d);
        let lon_west = read_le_f64(rec, 0x145);
        let lat_north = read_le_f64(rec, 0x14d);
        let jd_ut = read_le_f64(rec, 0x15d).filter(|&v| v > 1_000_000.0 && v < 4_000_000.0);
        let extra_tag = read_latin1_trimmed(&rec[0x1c9..0x1e7]);
        let notes_raw = read_latin1_trimmed(&rec[0xc7d7..CHD_RECORD_SIZE]);

        let role = if chart_kind == 5 { "event" } else { "natal" };
        let category = if chart_kind == 5 { "event" } else { "person" };

        let clean_name = if name.is_empty() {
            format!("Janus Chart #{idx}")
        } else {
            name.clone()
        };
        let label = if !subtitle.is_empty() && subtitle != "<Transits>" && subtitle != clean_name {
            format!("{clean_name} — {subtitle}")
        } else {
            clean_name.clone()
        };

        let location_name = match (city.is_empty(), country_state.is_empty()) {
            (false, false) => Some(format!("{city}, {country_state}")),
            (false, true) => Some(city),
            (true, false) => Some(country_state.clone()),
            (true, true) => None,
        };

        // CRITICAL reverse-engineering finding from Janus .chd imports:
        // Janus stores West longitude positive (e.g. +122.4183 for San Francisco) and
        // TZ offset West-positive (e.g. +7.0 for PDT). Negate both to PARABOLA's East-positive convention!
        let lon = lon_west
            .map(|w| -w)
            .filter(|v| (-180.0..=180.0).contains(v));
        let lat = lat_north.filter(|v| (-90.0..=90.0).contains(v));
        let utc_offset_hours = tz_west_hr
            .map(|w| -w)
            .filter(|v| (-16.0..=16.0).contains(v));

        let mut note_parts = Vec::new();
        if !subtitle.is_empty() {
            note_parts.push(format!("Subtitle: {subtitle}"));
        }
        if !tz_str.is_empty() {
            note_parts.push(format!("Timezone string: {tz_str}"));
        }
        if !notes_raw.is_empty() {
            note_parts.push(notes_raw);
        }
        let mut tags = vec!["janus".to_string()];
        if !extra_tag.is_empty() {
            tags.push(extra_tag);
        }

        entries.push(ImportedChartDraft {
            label,
            subject_name: clean_name,
            role: role.to_string(),
            category: category.to_string(),
            pronouns: None,
            year,
            month: Some(month),
            day: Some(day),
            time_type: "EXACT".to_string(),
            time_str: Some(decimal_hours_to_hms(local_hr)),
            location_name,
            country: if country_state.is_empty() {
                None
            } else {
                Some(country_state)
            },
            timezone: None,
            utc_offset_hours,
            lat,
            lon,
            jd_ut_override: jd_ut,
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            sidereal_config: None,
            received_settings: None,
            settings_source_label: None,
            rodden_rating: None,
            source_format: "chd_binary".to_string(),
            notes_markdown: if note_parts.is_empty() {
                None
            } else {
                Some(note_parts.join("\n"))
            },
            tags,
            ..Default::default()
        });
    }

    Ok(ParsedImportBatch {
        format_detected: "chd_binary".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: nrecs,
        entries,
        warnings,
    })
}

// ── 2. AstroDataBank XML Parser (tolerant of unescaped quotes) ───────────────

fn decode_xml_entities(s: &str) -> String {
    s.replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&apos;", "'")
        .replace("\\n", "\n")
}

/// Parses XML attributes even when values contain unescaped double quotes
/// like `catnotes=""Zeller's congruence""` (seen in real Astrodatabank exports).
fn parse_xml_attrs_tolerant(attr_str: &str) -> BTreeMap<String, String> {
    let mut map = BTreeMap::new();
    let bytes = attr_str.as_bytes();
    let n = bytes.len();
    let mut i = 0;
    while i < n {
        while i < n && bytes[i].is_ascii_whitespace() {
            i += 1;
        }
        if i >= n {
            break;
        }
        let k_start = i;
        while i < n
            && (bytes[i].is_ascii_alphanumeric()
                || bytes[i] == b'_'
                || bytes[i] == b'-'
                || bytes[i] == b':')
        {
            i += 1;
        }
        let key = attr_str.get(k_start..i).unwrap_or("").trim().to_string();
        while i < n && bytes[i].is_ascii_whitespace() {
            i += 1;
        }
        if i >= n || bytes[i] != b'=' {
            // Step a whole character so the next slice starts on a boundary.
            i += 1;
            while i < n && !attr_str.is_char_boundary(i) {
                i += 1;
            }
            continue;
        }
        i += 1; // skip '='
        while i < n && bytes[i].is_ascii_whitespace() {
            i += 1;
        }
        if i >= n {
            break;
        }
        let quote = bytes[i];
        if quote != b'"' && quote != b'\'' {
            let v_start = i;
            while i < n && !bytes[i].is_ascii_whitespace() {
                i += 1;
            }
            if !key.is_empty() {
                map.insert(key, decode_xml_entities(attr_str.get(v_start..i).unwrap_or("")));
            }
            continue;
        }
        i += 1; // skip opening quote
        let v_start = i;
        let mut v_end = n;
        while i < n {
            if bytes[i] == quote {
                // Closing quote if followed by EOF or whitespace+[ident=]|> or > or /
                let after = attr_str.get(i + 1..).unwrap_or("").trim_start();
                let is_closing =
                    after.is_empty() || after.starts_with('>') || after.starts_with("/>") || {
                        // check if next token is `attr=`
                        let mut k = 0usize;
                        let ab = after.as_bytes();
                        while k < ab.len()
                            && (ab[k].is_ascii_alphanumeric() || ab[k] == b'_' || ab[k] == b'-')
                        {
                            k += 1;
                        }
                        if k > 0 {
                            let rest = after.get(k..).unwrap_or("").trim_start();
                            rest.starts_with('=')
                        } else {
                            false
                        }
                    };
                if is_closing {
                    v_end = i;
                    i += 1;
                    break;
                }
            }
            i += 1;
        }
        if !key.is_empty() {
            map.insert(key, decode_xml_entities(attr_str.get(v_start..v_end).unwrap_or("")));
        }
    }
    map
}

fn find_all_xml_elements<'a>(src: &'a str, tag: &str) -> Vec<(BTreeMap<String, String>, &'a str)> {
    let mut out = Vec::new();
    let open_pat = format!("<{tag}");
    let close_pat = format!("</{tag}>");
    let mut pos = 0usize;
    // Once a close tag is missing from the rest of the text it is missing for good;
    // remembering that keeps unclosed-tag input linear.
    let mut no_more_close = false;
    while let Some(rel) = src[pos..].find(&open_pat) {
        let start = pos + rel;
        let after_name = start + open_pat.len();
        let next_ch = src.as_bytes().get(after_name).copied().unwrap_or(0);
        if next_ch != b'>' && next_ch != b'/' && !next_ch.is_ascii_whitespace() {
            pos = after_name;
            continue;
        }
        // Locate closing '>' of start tag respecting quotes
        let mut j = after_name;
        let mut self_closing = false;
        let mut end_start_tag = None;
        let sb = src.as_bytes();
        while j < sb.len() {
            if sb[j] == b'>' {
                if j > after_name && sb[j - 1] == b'/' {
                    self_closing = true;
                }
                end_start_tag = Some(j);
                break;
            }
            j += 1;
        }
        let Some(gt) = end_start_tag else { break };
        let attr_end = if self_closing { gt - 1 } else { gt };
        let attrs = parse_xml_attrs_tolerant(&src[after_name..attr_end]);
        if self_closing {
            out.push((attrs, ""));
            pos = gt + 1;
        } else if let Some(rel_close) = (!no_more_close)
            .then(|| src[gt + 1..].find(&close_pat))
            .flatten()
        {
            let body_start = gt + 1;
            let body_end = body_start + rel_close;
            out.push((attrs, &src[body_start..body_end]));
            pos = body_end + close_pat.len();
        } else {
            no_more_close = true;
            pos = gt + 1;
        }
    }
    out
}

fn find_first_xml_element<'a>(
    src: &'a str,
    tag: &str,
) -> Option<(BTreeMap<String, String>, &'a str)> {
    find_all_xml_elements(src, tag).into_iter().next()
}

/// Parses Astrodatabank coordinate strings like `"36n37"`, `"6w21"`, `"122w19'55"`, `"48n46"`.
pub fn parse_compass_dms(raw: &str, positive_chars: (char, char)) -> Option<f64> {
    let clean = raw.trim();
    if clean.is_empty() {
        return None;
    }
    let lower = clean.to_ascii_lowercase();
    if let Ok(v) = lower.parse::<f64>() {
        return v.is_finite().then_some(v);
    }
    let mut hemi: Option<char> = None;
    for ch in lower.chars() {
        if ch == positive_chars.0 || ch == positive_chars.1 {
            hemi = Some(ch);
            break;
        }
    }
    let dir = hemi?;
    let sign = if dir == positive_chars.1 { -1.0 } else { 1.0 };

    // Collect numeric components ignoring non-digit separators
    let mut nums = Vec::new();
    let mut cur = String::new();
    for ch in lower.chars() {
        if ch.is_ascii_digit() || ch == '.' {
            cur.push(ch);
        } else if !cur.is_empty() {
            if let Ok(v) = cur.parse::<f64>() {
                nums.push(v);
            }
            cur.clear();
        }
    }
    if !cur.is_empty() {
        if let Ok(v) = cur.parse::<f64>() {
            nums.push(v);
        }
    }
    let deg = *nums.first()?;
    let min = nums.get(1).copied().unwrap_or(0.0);
    let sec = nums.get(2).copied().unwrap_or(0.0);
    Some(sign * (deg + min / 60.0 + sec / 3600.0))
}

fn parse_adb_meridian_hours(stmerid: &str) -> Option<f64> {
    let s = stmerid.trim().to_ascii_lowercase();
    if s.starts_with('h') {
        let rest = &s[1..];
        let sign = if rest.ends_with('w') {
            -1.0
        } else if rest.ends_with('e') {
            1.0
        } else {
            return None;
        };
        let core = rest.trim_end_matches(|c: char| c == 'e' || c == 'w');
        if let Ok(hr) = core.parse::<f64>() {
            return Some(sign * hr);
        }
    } else if s.starts_with('m') {
        // e.g. m9e11 => 9°11' E local mean meridian -> +9.1833 / 15.0 hours
        let rest = &s[1..];
        if let Some(lon) = parse_compass_dms(rest, ('e', 'w')) {
            return Some(lon / 15.0);
        }
    }
    None
}

#[derive(Clone)]
enum AdbElem<'a> {
    Xml {
        attrs: BTreeMap<String, String>,
        body: &'a str,
    },
    Json(&'a Value),
}

impl<'a> AdbElem<'a> {
    fn format_tag(&self) -> &'static str {
        match self {
            Self::Xml { .. } => "adb_xml",
            Self::Json(_) => "adb_json",
        }
    }

    fn attr(&self, key: &str) -> Option<String> {
        match self {
            Self::Xml { attrs, .. } => attrs.get(key).cloned().filter(|s| !s.is_empty()),
            Self::Json(v) => json_attr(Some(v), key),
        }
    }

    fn text(&self) -> String {
        match self {
            Self::Xml { body, .. } => decode_xml_entities(body.trim()),
            Self::Json(v) => json_text(Some(v)),
        }
    }

    fn child(&self, key: &str) -> Option<Self> {
        match self {
            Self::Xml { body, .. } => {
                find_first_xml_element(body, key).map(|(attrs, b)| Self::Xml { attrs, body: b })
            }
            Self::Json(v) => v.get(key).map(Self::Json),
        }
    }

    fn children(&self, key: &str) -> Vec<Self> {
        match self {
            Self::Xml { body, .. } => find_all_xml_elements(body, key)
                .into_iter()
                .map(|(attrs, b)| Self::Xml { attrs, body: b })
                .collect(),
            Self::Json(v) => json_as_vec(v.get(key))
                .into_iter()
                .map(Self::Json)
                .collect(),
        }
    }

    fn child_text(&self, key: &str) -> String {
        self.child(key).map(|c| c.text()).unwrap_or_default()
    }

    fn child_opt_text(&self, key: &str) -> Option<String> {
        let s = self.child_text(key);
        (!s.is_empty()).then_some(s)
    }

    fn parse_sbdate(&self) -> (i32, Option<u32>, Option<u32>, bool) {
        let Some(sb) = self.child("sbdate") else {
            return (2000, None, None, false);
        };
        let y = sb
            .attr("iyear")
            .and_then(|s| s.trim().parse::<i32>().ok())
            .unwrap_or(2000);
        let m = sb
            .attr("imonth")
            .and_then(|s| s.trim().parse::<u32>().ok())
            .filter(|&v| (1..=12).contains(&v));
        let d = sb
            .attr("iday")
            .and_then(|s| s.trim().parse::<u32>().ok())
            .filter(|&v| (1..=31).contains(&v));
        let julian = sb
            .attr("ccalendar")
            .is_some_and(|c| c.eq_ignore_ascii_case("j"));
        (y, m, d, julian)
    }

    fn parse_sbtime(
        &self,
    ) -> (
        String,
        Option<String>,
        Option<f64>,
        Option<String>,
        Option<f64>,
    ) {
        let Some(st) = self.child("sbtime") else {
            return ("UNKNOWN".to_string(), None, None, None, None);
        };
        let unknown = st
            .attr("time_unknown")
            .is_some_and(|v| v == "t" || v == "1" || v.eq_ignore_ascii_case("true"))
            || st
                .attr("ctimetype")
                .is_some_and(|c| c.eq_ignore_ascii_case("u"));
        let jd = st
            .attr("jd_ut")
            .and_then(|s| s.trim().parse::<f64>().ok())
            .filter(|v| v.is_finite() && *v > 0.0);
        let tz = st
            .attr("sznabbr")
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());
        let off = st
            .attr("stmerid")
            .and_then(|s| parse_adb_meridian_hours(&s));
        let clean_t = st.text();
        if unknown || clean_t.is_empty() {
            ("UNKNOWN".to_string(), None, jd, tz, off)
        } else {
            ("EXACT".to_string(), Some(clean_t), jd, tz, off)
        }
    }

    fn parse_place(&self) -> (String, Option<f64>, Option<f64>) {
        self.child("place")
            .map(|pl| {
                (
                    pl.text(),
                    pl.attr("slati")
                        .and_then(|v| parse_compass_dms(&v, ('n', 's'))),
                    pl.attr("slong")
                        .and_then(|v| parse_compass_dms(&v, ('e', 'w'))),
                )
            })
            .unwrap_or_default()
    }
}

fn julian_jd_fallback(
    is_julian: bool,
    year: i32,
    month: Option<u32>,
    day: Option<u32>,
    time_str: Option<&str>,
    off_hrs: Option<f64>,
) -> Option<f64> {
    if !(-5000..=5000).contains(&year) {
        return None;
    }
    is_julian.then(|| {
        let m = month.unwrap_or(1).clamp(1, 12) as i32;
        let d = day.unwrap_or(1).clamp(1, 31) as i32;
        let ut_h = time_str
            .and_then(parse_hhmm_to_hours)
            .map(|h| h - off_hrs.unwrap_or(0.0))
            .unwrap_or(12.0);
        unsafe { swe_julday(year, m, d, ut_h, SE_JUL_CAL as i32) }
    })
}

fn parse_adb_entry(entry: &AdbElem<'_>) -> ImportedChartDraft {
    let fmt = entry.format_tag();
    let adb_id = entry.attr("adb_id").unwrap_or_default();
    let pub_el = entry.child("public_data").unwrap_or_else(|| entry.clone());

    let name_comma = pub_el.child_text("name");
    let sflname = pub_el.child_text("sflname");
    let birthname = pub_el.child_opt_text("birthname");
    let gender = pub_el
        .child("gender")
        .map(|g| g.attr("csex").unwrap_or_else(|| g.text()))
        .unwrap_or_default();
    let rodden = pub_el.child_opt_text("roddenrating");
    let dt = pub_el.child("datatype");
    let pronouns = match gender.to_ascii_lowercase().as_str() {
        "f" => Some("she/her".to_string()),
        "m" => Some("he/him".to_string()),
        _ => None,
    };
    let subject_name = if !sflname.is_empty() {
        sflname
    } else if !name_comma.is_empty() {
        name_comma
    } else {
        format!("ADB #{adb_id}")
    };
    let is_event = dt
        .as_ref()
        .and_then(|d| d.attr("sdatatype"))
        .is_some_and(|s| {
            let low = s.to_ascii_lowercase();
            low.contains("event") || low.contains("mundane")
        });

    let bdata = pub_el.child("bdata").unwrap_or_else(|| pub_el.clone());
    let (year, month, day, is_julian) = bdata.parse_sbdate();
    let (time_type, time_str, jd_override, tz_abbr, off_hrs) = bdata.parse_sbtime();
    let (place_name, lat, lon) = bdata.parse_place();
    let country = bdata.child_opt_text("country");
    let final_jd = jd_override
        .or_else(|| julian_jd_fallback(is_julian, year, month, day, time_str.as_deref(), off_hrs));

    let mut alternate_charts = Vec::new();
    for alt in pub_el.children("bdata_alt") {
        let ev_type = alt
            .child_opt_text("event_type")
            .unwrap_or_else(|| "Alternative".to_string());
        let (ay, am, ad, aj) = alt.parse_sbdate();
        let (att, ats, ajd, _, aoff) = alt.parse_sbtime();
        let (ap, alat, alon) = alt.parse_place();
        let ac = alt.child_opt_text("country");
        alternate_charts.push(CaseChartInput {
            label: format!("{subject_name} — {ev_type}"),
            role: "natal".to_string(),
            pronouns: pronouns.clone(),
            year: ay,
            month: am,
            day: ad,
            time_type: att,
            time_str: ats,
            location_name: join_city_country(&ap, ac.as_deref()),
            lat: alat,
            lon: alon,
            utc_offset_hours: aoff,
            jd_ut_override: ajd.or_else(|| julian_jd_fallback(aj, ay, am, ad, None, None)),
            source_format: Some(fmt.to_string()),
            rodden_rating: rodden.clone(),
            ..Default::default()
        });
    }

    let mut note_lines = Vec::new();
    if let Some(bn) = &birthname {
        note_lines.push(format!("Birth name: {bn}"));
    }
    if !adb_id.is_empty() {
        note_lines.push(format!("ADB ID: {adb_id}"));
    }
    if let Some(ds) = dt.as_ref().and_then(|d| d.attr("sdatasource")) {
        note_lines.push(format!("Source: {ds}"));
    }
    if let Some(td) = entry
        .child("text_data")
        .or_else(|| pub_el.child("text_data"))
    {
        if let Some(b) = td.child_opt_text("shortbiography") {
            note_lines.push(format!("\n{b}"));
        }
        if let Some(sn) = td.child_opt_text("sourcenotes") {
            note_lines.push(format!("\nSource Notes:\n{sn}"));
        }
        if let Some(wl) = td.child_opt_text("wikipedia_link") {
            note_lines.push(format!("Wikipedia: {wl}"));
        }
        if let Some(al) = td.child_opt_text("adb_link") {
            note_lines.push(format!("Astrodatabank: {al}"));
        }
    }

    let mut tags = vec!["astrodatabank".to_string()];
    let mut event_charts = Vec::new();
    if let Some(rd) = entry.child("research_data") {
        let cats = match &rd {
            AdbElem::Xml { .. } => rd.children("category"),
            AdbElem::Json(_) => rd
                .child("categories")
                .map(|c| c.children("category"))
                .unwrap_or_default(),
        };
        for cat in cats {
            let c = cat.text();
            if !c.is_empty() && tags.len() < 12 {
                tags.push(c);
            }
        }
        let evs = match &rd {
            AdbElem::Xml { .. } => rd.children("event"),
            AdbElem::Json(_) => rd
                .child("events")
                .map(|x| x.children("event"))
                .unwrap_or_default(),
        };
        for ev in evs {
            let code = ev.attr("sevcode").unwrap_or_else(|| "Event".to_string());
            let evn = ev.attr("evnotes");
            let edata = ev.child("event_data").unwrap_or(ev);
            let (ey, em, ed, ej) = edata.parse_sbdate();
            if ey == 0 {
                continue;
            }
            let (ett, ets, ejd, _, eoff) = edata.parse_sbtime();
            let (ep, elat, elon) = edata.parse_place();
            let ec = edata.child_opt_text("country");
            let lbl = match evn {
                Some(n) => format!("{code} ({n})"),
                None => code,
            };
            event_charts.push(CaseChartInput {
                label: lbl,
                role: "event".to_string(),
                year: ey,
                month: em,
                day: ed,
                time_type: ett,
                time_str: ets,
                location_name: join_city_country(&ep, ec.as_deref())
                    .or_else(|| join_city_country(&place_name, country.as_deref())),
                lat: elat.or(lat),
                lon: elon.or(lon),
                utc_offset_hours: eoff,
                jd_ut_override: ejd.or_else(|| julian_jd_fallback(ej, ey, em, ed, None, None)),
                source_format: Some(fmt.to_string()),
                ..Default::default()
            });
        }
    }

    ImportedChartDraft {
        label: if is_event {
            subject_name.clone()
        } else {
            format!("{subject_name} — Natal")
        },
        subject_name,
        role: if is_event { "event" } else { "natal" }.to_string(),
        category: if is_event { "event" } else { "person" }.to_string(),
        pronouns,
        year,
        month,
        day,
        time_type,
        time_str,
        location_name: if place_name.is_empty() {
            country.clone()
        } else {
            Some(place_name)
        },
        country,
        timezone: tz_abbr,
        utc_offset_hours: off_hrs,
        lat,
        lon,
        jd_ut_override: final_jd,
        rodden_rating: rodden,
        source_format: fmt.to_string(),
        notes_markdown: (!note_lines.is_empty()).then(|| note_lines.join("\n")),
        tags,
        alternate_charts,
        event_charts,
        ..Default::default()
    }
}

fn parse_adb_xml(xml: &str, source_name: &str) -> Result<ParsedImportBatch, String> {
    let entries_raw = find_all_xml_elements(xml, "adb_entry");
    if entries_raw.is_empty() {
        return Err("No <adb_entry> records found in XML".to_string());
    }
    let entries: Vec<ImportedChartDraft> = entries_raw
        .into_iter()
        .map(|(attrs, body)| parse_adb_entry(&AdbElem::Xml { attrs, body }))
        .collect();
    let total = entries.len();
    Ok(ParsedImportBatch {
        format_detected: "adb_xml".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: total,
        entries,
        warnings: Vec::new(),
    })
}

fn join_city_country(city: &str, country: Option<&str>) -> Option<String> {
    let c = city.trim();
    match (
        c.is_empty(),
        country.map(str::trim).filter(|s| !s.is_empty()),
    ) {
        (false, Some(k)) if !c.to_ascii_lowercase().contains(&k.to_ascii_lowercase()) => {
            Some(format!("{c}, {k}"))
        }
        (false, _) => Some(c.to_string()),
        (true, Some(k)) => Some(k.to_string()),
        (true, None) => None,
    }
}

// ── 3. AstroDataBank JSON Parser ─────────────────────────────────────────────

fn json_text(v: Option<&Value>) -> String {
    match v {
        Some(Value::String(s)) => s.trim().to_string(),
        Some(Value::Object(map)) => map
            .get("$t")
            .or_else(|| map.get("text"))
            .and_then(|x| x.as_str())
            .unwrap_or("")
            .trim()
            .to_string(),
        Some(Value::Number(n)) => n.to_string(),
        _ => String::new(),
    }
}

fn json_attr(v: Option<&Value>, key: &str) -> Option<String> {
    v.and_then(|x| x.as_object())
        .and_then(|m| m.get(key))
        .and_then(|val| match val {
            Value::String(s) => Some(s.trim().to_string()),
            Value::Number(n) => Some(n.to_string()),
            _ => None,
        })
        .filter(|s| !s.is_empty())
}

fn json_as_vec(v: Option<&Value>) -> Vec<&Value> {
    match v {
        Some(Value::Array(arr)) => arr.iter().collect(),
        Some(o @ Value::Object(_)) => vec![o],
        _ => Vec::new(),
    }
}

fn parse_adb_json_value(val: &Value, source_name: &str) -> Result<ParsedImportBatch, String> {
    let root = val.get("astrodatabank_export").unwrap_or(val);
    let raw_entries = json_as_vec(root.get("adb_entry"));
    if raw_entries.is_empty() {
        return Err("No adb_entry entries found in JSON".to_string());
    }
    let entries: Vec<ImportedChartDraft> = raw_entries
        .into_iter()
        .map(|e| parse_adb_entry(&AdbElem::Json(e)))
        .collect();
    let total = entries.len();
    Ok(ParsedImportBatch {
        format_detected: "adb_json".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: total,
        entries,
        warnings: Vec::new(),
    })
}

// ── 4. Quick*Chart (.qck) Fixed-Width Parser ─────────────────────────────────

fn parse_month_name(tok: &str) -> Option<u32> {
    match tok.trim().to_ascii_lowercase().get(0..3)? {
        "jan" => Some(1),
        "feb" => Some(2),
        "mar" => Some(3),
        "apr" => Some(4),
        "may" => Some(5),
        "jun" => Some(6),
        "jul" => Some(7),
        "aug" => Some(8),
        "sep" => Some(9),
        "oct" => Some(10),
        "nov" => Some(11),
        "dec" => Some(12),
        _ => None,
    }
}

fn looks_like_qck_text(text: &str) -> bool {
    text.lines().any(|line| {
        let len = line.trim_end_matches('\r').len();
        if (95..=105).contains(&len) && line.len() >= 75 {
            let slice_date = line.get(23..35).unwrap_or("");
            let slice_tz = line.get(50..56).unwrap_or("");
            return slice_date.get(0..3).and_then(parse_month_name).is_some()
                && (slice_tz.starts_with('+') || slice_tz.starts_with('-'));
        }
        false
    })
}

fn parse_signed_offset_hhmm(raw: &str) -> Option<f64> {
    let clean = raw.trim();
    let sign = if clean.starts_with('-') {
        -1.0
    } else if clean.starts_with('+') {
        1.0
    } else {
        1.0
    };
    let unsigned = clean.trim_start_matches(['+', '-']);
    let parts: Vec<&str> = unsigned.split(':').collect();
    let hh = parts.first()?.trim().parse::<f64>().ok()?;
    let mm = parts
        .get(1)
        .and_then(|p| p.trim().parse::<f64>().ok())
        .unwrap_or(0.0);
    Some(sign * (hh + mm / 60.0))
}

fn parse_qck_date(raw: &str) -> Option<(i32, u32, u32)> {
    // e.g. "NOV 19, 1971" or "NOV  9, 1971"
    let clean = raw.replace(',', " ");
    let parts: Vec<&str> = clean.split_whitespace().collect();
    if parts.len() >= 3 {
        let m = parse_month_name(parts[0])?;
        let d = parts[1]
            .parse::<u32>()
            .ok()
            .filter(|&v| (1..=31).contains(&v))?;
        let y = parts[2].parse::<i32>().ok()?;
        return Some((y, m, d));
    }
    None
}

fn parse_qck(text: &str, source_name: &str) -> Result<ParsedImportBatch, String> {
    let mut entries = Vec::new();
    let mut warnings = Vec::new();
    let mut total = 0usize;

    for (idx, raw_line) in text.lines().enumerate() {
        let line = raw_line.trim_end_matches('\r');
        if line.trim().is_empty() || line.starts_with('#') || line.starts_with(';') {
            continue;
        }
        // Skip instructional header lines if pasted directly from docs
        if line.starts_with("Free astrology") || line.starts_with("Note the fixed") {
            continue;
        }
        total += 1;
        if let Some(b_name) = line.get(0..23) {
            if let (
                Some(b_date),
                Some(b_time),
                Some(b_tz_abbr),
                Some(b_tz_off),
                Some(b_lon),
                Some(b_lat),
            ) = (
                line.get(23..35),
                line.get(35..47),
                line.get(47..50),
                line.get(50..56),
                line.get(56..66),
                line.get(66..75),
            ) {
                if let Some((year, month, day)) = parse_qck_date(b_date) {
                    let place = line.get(75..).unwrap_or("").trim().to_string();
                    let name = b_name.trim().to_string();
                    let subject_name = if name.is_empty() {
                        format!("QCK Chart #{}", entries.len() + 1)
                    } else {
                        name
                    };
                    let (time_type, time_str) = classify_imported_time(b_time);
                    // QCK zone offsets are West-positive (PST = +08:00), so negate for East-positive UTC offset!
                    let utc_offset_hours = parse_signed_offset_hhmm(b_tz_off).map(|z| -z);
                    let lon = parse_compass_dms(b_lon, ('e', 'w'));
                    let lat = parse_compass_dms(b_lat, ('n', 's'));
                    let tz_abbr = {
                        let s = b_tz_abbr.trim().to_string();
                        (!s.is_empty()).then_some(s)
                    };
                    entries.push(ImportedChartDraft {
                        month: Some(month),
                        day: Some(day),
                        time_type,
                        time_str,
                        location_name: (!place.is_empty()).then_some(place),
                        timezone: tz_abbr,
                        utc_offset_hours,
                        lat,
                        lon,
                        tags: vec!["qck".to_string(), "quickchart".to_string()],
                        ..ImportedChartDraft::natal(subject_name, year, "qck")
                    });
                    continue;
                }
            }
        }
        // Fallback: run unstructured single-line extractor
        let fallback = extract_charts_from_unstructured_text(line, source_name);
        if !fallback.entries.is_empty() {
            for mut d in fallback.entries {
                d.source_format = "qck".to_string();
                entries.push(d);
            }
        } else {
            warnings.push(format!("Could not parse QCK line {}", idx + 1));
        }
    }

    Ok(ParsedImportBatch {
        format_detected: "qck".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: total,
        entries,
        warnings,
    })
}

// ── 5. legacy vendor / Sarastro / Astroplus (.aaf) Parser ──────────────────────

fn parse_aaf(text: &str, source_name: &str) -> Result<ParsedImportBatch, String> {
    let mut entries = Vec::new();
    let mut warnings = Vec::new();
    let mut current: Option<ImportedChartDraft> = None;
    let mut total = 0usize;

    for raw in text.lines() {
        let line = raw.trim();
        if line.is_empty() {
            if let Some(d) = current.take() {
                entries.push(d);
            }
            continue;
        }
        if let Some(rest) = line.strip_prefix("#A93:") {
            if let Some(d) = current.take() {
                entries.push(d);
            }
            total += 1;
            let cols: Vec<&str> = rest.split(',').map(str::trim).collect();
            let last = cols.first().copied().unwrap_or("");
            let first = cols.get(1).copied().unwrap_or("");
            let sex = cols.get(2).copied().unwrap_or("");
            let date_raw = cols.get(3).copied().unwrap_or("");
            let time_raw = cols.get(4).copied().unwrap_or("");
            let city = cols.get(5).copied().unwrap_or("");
            let country = cols.get(6).copied().unwrap_or("");

            let subject_name = match (first.is_empty(), last.is_empty()) {
                (false, false) => format!("{first} {last}"),
                (false, true) => first.to_string(),
                (true, false) => last.to_string(),
                (true, true) => format!("AAF Subject #{}", total),
            };
            let pronouns = match sex.to_ascii_lowercase().as_str() {
                "f" | "w" => Some("she/her".to_string()),
                "m" => Some("he/him".to_string()),
                _ => None,
            };
            let is_event = sex.eq_ignore_ascii_case("e");
            let (year, month, day) = parse_flexible_date(date_raw).unwrap_or((2000, None, None));
            let (time_type, time_str) =
                classify_imported_time(if time_raw == "*" { "" } else { time_raw });
            let loc = join_city_country(city, (!country.is_empty()).then_some(country));
            let (lat, lon) = resolve_city_coords(loc.as_deref().unwrap_or(""));

            current = Some(ImportedChartDraft {
                label: if is_event {
                    subject_name.clone()
                } else {
                    format!("{subject_name} — Natal")
                },
                subject_name,
                role: if is_event { "event" } else { "natal" }.to_string(),
                category: if is_event { "event" } else { "person" }.to_string(),
                pronouns,
                year,
                month,
                day,
                time_type,
                time_str,
                location_name: loc,
                country: (!country.is_empty()).then_some(country.to_string()),
                lat,
                lon,
                source_format: "aaf".to_string(),
                tags: vec!["aaf".to_string()],
                ..Default::default()
            });
        } else if let Some(rest) = line.strip_prefix("#B93:") {
            if let Some(d) = current.as_mut() {
                let cols: Vec<&str> = rest.split(',').map(str::trim).collect();
                if let Some(jd) = cols
                    .first()
                    .and_then(|s| s.parse::<f64>().ok())
                    .filter(|&v| v > 1_000_000.0 && v < 4_000_000.0)
                {
                    d.jd_ut_override = Some(jd);
                }
                if let Some(lat) = cols.get(1).and_then(|s| parse_compass_dms(s, ('n', 's'))) {
                    d.lat = Some(lat);
                }
                if let Some(lon) = cols.get(2).and_then(|s| parse_compass_dms(s, ('e', 'w'))) {
                    d.lon = Some(lon);
                }
                if let Some(tz_tok) = cols.get(3).filter(|s| !s.is_empty() && **s != "*") {
                    if let Some(off) = parse_signed_offset_hhmm(tz_tok) {
                        d.utc_offset_hours = Some(off);
                    } else {
                        d.timezone = Some(tz_tok.to_string());
                    }
                }
            }
        } else if let Some(rest) = line.strip_prefix("#COM:") {
            if let Some(d) = current.as_mut() {
                let note = rest.trim().to_string();
                if !note.is_empty() {
                    d.notes_markdown = Some(match d.notes_markdown.take() {
                        Some(prev) => format!("{prev}\n{note}"),
                        None => note,
                    });
                }
            }
        } else if !line.starts_with('#') && current.is_none() {
            warnings.push(format!("Ignored non-AAF line: {line}"));
        }
    }
    if let Some(d) = current.take() {
        entries.push(d);
    }

    Ok(ParsedImportBatch {
        format_detected: "aaf".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: total,
        entries,
        warnings,
    })
}

// ── 6. Astrolog Command Script (.as) Parser ──────────────────────────────────

fn tokenize_shell_words(line: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut cur = String::new();
    let mut in_quote: Option<char> = None;
    for ch in line.chars() {
        match (in_quote, ch) {
            (Some(q), c) if c == q => in_quote = None,
            (Some(_), c) => cur.push(c),
            (None, '"') | (None, '\'') => in_quote = Some(ch),
            (None, c) if c.is_whitespace() => {
                if !cur.is_empty() {
                    out.push(std::mem::take(&mut cur));
                }
            }
            (None, c) => cur.push(c),
        }
    }
    if !cur.is_empty() {
        out.push(cur);
    }
    out
}

fn parse_astrolog_zone(tok: &str) -> Option<f64> {
    let clean = tok.trim();
    if clean.contains(':') {
        let sign = if clean.starts_with('-') { -1.0 } else { 1.0 };
        let unsigned = clean.trim_start_matches(['+', '-']);
        let parts: Vec<&str> = unsigned.split(':').collect();
        let h = parts.first()?.parse::<f64>().ok()?;
        let m = parts
            .get(1)
            .and_then(|p| p.parse::<f64>().ok())
            .unwrap_or(0.0);
        // Astrolog zone is West-positive, so East-positive = -(sign * (h + m/60))
        return Some(-(sign * (h + m / 60.0)));
    }
    if let Ok(z) = clean.parse::<f64>() {
        return Some(-z);
    }
    None
}

fn parse_astrolog_lonlat(tok: &str, positive_chars: (char, char)) -> Option<f64> {
    if let Some(v) = parse_compass_dms(tok, positive_chars) {
        return Some(v);
    }
    let clean = tok.trim();
    let parts: Vec<&str> = clean.split(':').collect();
    if parts.len() == 2 {
        let deg = parts[0].parse::<f64>().ok()?;
        let min = parts[1].parse::<f64>().ok()?;
        let sign = if deg < 0.0 { -1.0 } else { 1.0 };
        return Some(sign * (deg.abs() + min / 60.0));
    }
    clean.parse::<f64>().ok()
}

fn parse_astrolog_as(text: &str, source_name: &str) -> Result<ParsedImportBatch, String> {
    let mut entries = Vec::new();
    let mut pending_draft: Option<ImportedChartDraft> = None;
    let mut idx_counter = 0usize;

    for raw in text.lines() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with(';') || line.starts_with('@') {
            continue;
        }
        let tokens = tokenize_shell_words(line);
        let mut i = 0;
        while i < tokens.len() {
            match tokens[i].as_str() {
                "-qb" | "-q" => {
                    if let Some(d) = pending_draft.take() {
                        entries.push(d);
                    }
                    let is_qb = tokens[i] == "-qb";
                    let needed = if is_qb { 8 } else { 4 };
                    if i + needed < tokens.len() {
                        let m = parse_month_name(&tokens[i + 1])
                            .or_else(|| tokens[i + 1].parse::<u32>().ok());
                        let d = tokens[i + 2].parse::<u32>().ok();
                        let y = tokens[i + 3].parse::<i32>().unwrap_or(2000);
                        let t = normalize_time_to_24h(&tokens[i + 4]);
                        idx_counter += 1;
                        let mut draft = ImportedChartDraft::natal(
                            format!("Astrolog Chart #{idx_counter}"),
                            y,
                            "astrolog_as",
                        );
                        draft.month = m;
                        draft.day = d;
                        draft.time_type = if t.is_some() { "EXACT" } else { "UNKNOWN" }.to_string();
                        draft.time_str = t;
                        draft.tags = vec!["astrolog".to_string()];
                        if is_qb {
                            let dst_adj = match tokens[i + 5].as_str() {
                                "1" | "y" | "Y" | "yes" | "d" | "D" => 1.0,
                                _ => 0.0,
                            };
                            draft.utc_offset_hours =
                                parse_astrolog_zone(&tokens[i + 6]).map(|z| z + dst_adj);
                            // Astrolog West lon is positive by default when unsigned or marked W
                            draft.lon =
                                parse_astrolog_lonlat(&tokens[i + 7], ('e', 'w')).map(|v| {
                                    let low = tokens[i + 7].to_ascii_lowercase();
                                    if !low.contains('e') && !low.contains('w') {
                                        -v
                                    } else {
                                        v
                                    }
                                });
                            draft.lat = parse_astrolog_lonlat(&tokens[i + 8], ('n', 's'));
                        }
                        pending_draft = Some(draft);
                        i += needed + 1;
                        continue;
                    }
                }
                "-zi" => {
                    if i + 2 < tokens.len() {
                        if let Some(d) = pending_draft.as_mut() {
                            let nm = tokens[i + 1].trim();
                            let loc = tokens[i + 2].trim();
                            if !nm.is_empty() {
                                d.subject_name = nm.to_string();
                                d.label = format!("{nm} — Natal");
                            }
                            if !loc.is_empty() {
                                d.location_name = Some(loc.to_string());
                            }
                        }
                        i += 3;
                        continue;
                    }
                }
                _ => {}
            }
            i += 1;
        }
    }
    if let Some(d) = pending_draft.take() {
        entries.push(d);
    }

    let n = entries.len();
    Ok(ParsedImportBatch {
        format_detected: "astrolog_as".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: n,
        entries,
        warnings: Vec::new(),
    })
}

// ── 7. ZET 9 (.zbs / .zbf) Parser ────────────────────────────────────────────

fn looks_like_zet_zbs(text: &str) -> bool {
    text.lines().any(|line| {
        let parts: Vec<&str> = line.split(';').collect();
        parts.len() >= 5 && parse_flexible_date(parts[1].trim()).is_some()
    })
}

fn parse_zet_zbs(text: &str, source_name: &str) -> Result<ParsedImportBatch, String> {
    let mut entries = Vec::new();
    let mut total = 0usize;
    for line in text.lines() {
        let clean = line.trim();
        if clean.is_empty() || clean.starts_with('#') || clean.starts_with("//") {
            continue;
        }
        let cols: Vec<&str> = clean.split(';').map(str::trim).collect();
        if cols.len() < 4 {
            continue;
        }
        let Some((year, month, day)) = parse_flexible_date(cols[1]) else {
            continue;
        };
        total += 1;
        let name = if cols[0].is_empty() {
            format!("ZET Chart #{total}")
        } else {
            cols[0].to_string()
        };
        let (time_type, time_str) = if cols[2].is_empty() || cols[2].eq_ignore_ascii_case("unknown")
        {
            ("UNKNOWN".to_string(), None)
        } else {
            ("EXACT".to_string(), normalize_time_to_24h(cols[2]))
        };
        let utc_offset_hours = parse_signed_offset_hhmm(cols[3]);
        let place = cols.get(4).copied().unwrap_or("").trim().to_string();
        let lat = cols.get(5).and_then(|s| parse_compass_dms(s, ('n', 's')));
        let lon = cols.get(6).and_then(|s| parse_compass_dms(s, ('e', 'w')));
        let gender = cols.get(7).copied().unwrap_or("");
        let pronouns = match gender.to_ascii_lowercase().as_str() {
            "f" | "ж" => Some("she/her".to_string()),
            "m" | "м" => Some("he/him".to_string()),
            _ => None,
        };
        let note = cols.get(8).copied().unwrap_or("").trim().to_string();
        entries.push(ImportedChartDraft {
            pronouns,
            month,
            day,
            time_type,
            time_str,
            location_name: (!place.is_empty()).then_some(place),
            utc_offset_hours,
            lat,
            lon,
            notes_markdown: (!note.is_empty()).then_some(note),
            tags: vec!["zet".to_string()],
            ..ImportedChartDraft::natal(name, year, "zet_zbs")
        });
    }

    Ok(ParsedImportBatch {
        format_detected: "zet_zbs".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: total,
        entries,
        warnings: Vec::new(),
    })
}

// ── 8. Solar Fire / Astro Gold Key-Value & .sfcht Scanner ────────────────────

fn looks_like_key_value_chart(text: &str) -> bool {
    let low = text.to_ascii_lowercase();
    (low.contains("name:") || low.contains("subject:"))
        && (low.contains("date:") || low.contains("birth date:") || low.contains("born:"))
}

fn parse_solar_fire_key_values(text: &str, source_name: &str) -> ParsedImportBatch {
    let mut entries = Vec::new();
    let mut cur: BTreeMap<String, String> = BTreeMap::new();
    let flush = |cur: &mut BTreeMap<String, String>, entries: &mut Vec<ImportedChartDraft>| {
        if cur.is_empty() {
            return;
        }
        let date_raw = cur
            .get("date")
            .or_else(|| cur.get("birth date"))
            .or_else(|| cur.get("born"))
            .cloned()
            .unwrap_or_default();
        if let Some((year, month, day)) = parse_flexible_date(&date_raw) {
            let name = cur
                .get("name")
                .or_else(|| cur.get("subject"))
                .cloned()
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| format!("Imported Chart #{}", entries.len() + 1));
            let time_raw = cur
                .get("time")
                .or_else(|| cur.get("birth time"))
                .cloned()
                .unwrap_or_default();
            let (time_type, time_str) = classify_imported_time(&time_raw);
            let place = cur
                .get("place")
                .or_else(|| cur.get("location"))
                .or_else(|| cur.get("birth place"))
                .or_else(|| cur.get("city"))
                .cloned()
                .filter(|s| !s.is_empty());
            let tz_raw = cur
                .get("zone")
                .or_else(|| cur.get("tz"))
                .or_else(|| cur.get("time zone"))
                .or_else(|| cur.get("timezone"))
                .cloned();
            let off = tz_raw
                .as_deref()
                .and_then(|s| parse_signed_offset_hhmm(s).or_else(|| lookup_tz_abbr_offset(s)));
            let lat = cur
                .get("lat")
                .or_else(|| cur.get("latitude"))
                .and_then(|s| {
                    parse_compass_dms(s, ('n', 's')).or_else(|| s.trim().parse::<f64>().ok())
                });
            let lon = cur
                .get("lon")
                .or_else(|| cur.get("long"))
                .or_else(|| cur.get("longitude"))
                .and_then(|s| {
                    parse_compass_dms(s, ('e', 'w')).or_else(|| s.trim().parse::<f64>().ok())
                });
            let (r_lat, r_lon) = if lat.is_some() && lon.is_some() {
                (lat, lon)
            } else {
                resolve_city_coords(place.as_deref().unwrap_or(""))
            };
            let hsys = cur
                .get("house system")
                .or_else(|| cur.get("houses"))
                .map(|s| map_house_name_to_code(s))
                .unwrap_or_else(|| "W".to_string());
            let notes = cur.get("notes").or_else(|| cur.get("comments")).cloned();
            let role = cur
                .get("type")
                .or_else(|| cur.get("role"))
                .map(|s| {
                    if s.to_ascii_lowercase().contains("event") {
                        "event"
                    } else {
                        "natal"
                    }
                })
                .unwrap_or("natal");
            let sid_ay = cur
                .get("ayanamsa")
                .or_else(|| cur.get("zodiac"))
                .and_then(|s| parse_imported_ayanamsa(s));
            entries.push(ImportedChartDraft {
                label: if role == "event" {
                    name.clone()
                } else {
                    format!("{name} — Natal")
                },
                subject_name: name,
                role: role.to_string(),
                category: if role == "event" { "event" } else { "person" }.to_string(),
                year,
                month,
                day,
                time_type,
                time_str,
                location_name: place,
                timezone: tz_raw,
                utc_offset_hours: off,
                lat: r_lat,
                lon: r_lon,
                hsys,
                sidereal_ayanamsa: sid_ay,
                rodden_rating: cur.get("rodden").or_else(|| cur.get("rating")).cloned(),
                source_format: "solarfire_astrogold".to_string(),
                notes_markdown: notes,
                tags: vec!["solarfire-astrogold".to_string()],
                ..Default::default()
            });
        }
        cur.clear();
    };

    for raw in text.lines() {
        let line = raw.trim();
        if line.is_empty() {
            flush(&mut cur, &mut entries);
            continue;
        }
        if let Some((k, v)) = line.split_once(':') {
            let key = k.trim().to_ascii_lowercase();
            let val = v.trim().to_string();
            if (key == "name" || key == "subject") && cur.contains_key(&key) {
                flush(&mut cur, &mut entries);
            }
            cur.insert(key, val);
        }
    }
    flush(&mut cur, &mut entries);
    let n = entries.len();
    ParsedImportBatch {
        format_detected: "solarfire_astrogold".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: n,
        entries,
        warnings: Vec::new(),
    }
}

fn parse_sfcht_bytes(bytes: &[u8], source_name: &str) -> Result<ParsedImportBatch, String> {
    // Try binary record parsing first (Astro Gold .sfcht stores lat/lon as f32,
    // date/time as u16/u8 fields, and timezone as a 3-char abbreviation in a
    // fixed 22-byte trailer per record: lon f32, lat f32, year u16, month u8,
    // day u8, hour u8, min u8, sec u8, utc_offset f32, tz [u8;3]).
    if let Some(batch) = parse_sfcht_binary_records(bytes, source_name) {
        if !batch.entries.is_empty() {
            return Ok(batch);
        }
    }

    // Fall back to printable-ASCII extraction (handles text-based SF exports).
    let mut printable = String::new();
    let mut run = String::new();
    for &b in bytes {
        if (0x20..=0x7e).contains(&b) {
            run.push(b as char);
        } else {
            if run.len() >= 4 {
                printable.push_str(run.trim());
                printable.push('\n');
            }
            run.clear();
        }
    }
    if run.len() >= 4 {
        printable.push_str(run.trim());
    }
    let mut kv = parse_solar_fire_key_values(&printable, source_name);
    if !kv.entries.is_empty() {
        return Ok(kv);
    }
    let mut smart = extract_charts_from_unstructured_text(&printable, source_name);
    for d in &mut smart.entries {
        d.source_format = "solarfire_astrogold".to_string();
    }
    smart.format_detected = "solarfire_astrogold".to_string();
    if smart.entries.is_empty() {
        kv.warnings
            .push("No readable chart dates found inside .sfcht binary stream.".to_string());
        return Ok(kv);
    }
    Ok(smart)
}

/// Parse .sfcht binary records. Returns None if no valid binary records found.
fn parse_sfcht_binary_records(bytes: &[u8], source_name: &str) -> Option<ParsedImportBatch> {
    const TZ_ABBRS: &[&[u8]] = &[
        b"EST", b"EDT", b"CET", b"CEST", b"PST", b"PDT",
        b"CST", b"CDT", b"MST", b"MDT", b"GMT", b"UTC",
        b"AKST", b"HST",
    ];
    const BIN_SIZE: usize = 19; // bytes before the 3-char tz string

    let mut entries = Vec::new();
    let mut seen_positions: std::collections::HashSet<usize> = std::collections::HashSet::new();

    for &tz_abbr in TZ_ABBRS {
        let mut search_from = 0;
        while let Some(tz_pos) = find_subsequence(bytes, search_from, tz_abbr) {
            if tz_pos < BIN_SIZE || seen_positions.contains(&tz_pos) {
                search_from = tz_pos + 1;
                continue;
            }

            let bin_start = tz_pos - BIN_SIZE;
            let bin = &bytes[bin_start..tz_pos];

            // Parse binary fields
            let lon = f32::from_le_bytes([bin[0], bin[1], bin[2], bin[3]]);
            let lat = f32::from_le_bytes([bin[4], bin[5], bin[6], bin[7]]);
            let year = u16::from_le_bytes([bin[8], bin[9]]) as i32;
            let month = bin[10];
            let day = bin[11];
            let hour = bin[12];
            let minute = bin[13];
            let second = bin[14];
            let offset = f32::from_le_bytes([bin[15], bin[16], bin[17], bin[18]]);

            // Validate ranges — reject false-positive tz matches in text
            if !lon.is_finite() || lon.abs() > 180.0 {
                search_from = tz_pos + 1;
                continue;
            }
            if !lat.is_finite() || lat.abs() > 90.0 {
                search_from = tz_pos + 1;
                continue;
            }
            if year < 1900 || year > 2100 {
                search_from = tz_pos + 1;
                continue;
            }
            if month == 0 || month > 12 {
                search_from = tz_pos + 1;
                continue;
            }
            if day == 0 || day > 31 {
                search_from = tz_pos + 1;
                continue;
            }
            if hour > 23 || minute > 59 || second > 59 {
                search_from = tz_pos + 1;
                continue;
            }
            if !offset.is_finite() || offset.abs() > 14.0 {
                search_from = tz_pos + 1;
                continue;
            }

            if entries.len() >= MAX_IMPORT_RECORDS {
                break;
            }
            seen_positions.insert(tz_pos);

            // Extract printable text fields (name, city, state) before the binary block.
            // SFcht text layout: [Name] [City] [State/Country], all space-padded in one field.
            let text = extract_sfcht_text_before(bytes, bin_start);
            let words: Vec<&str> = text.split_whitespace().collect();

            let (subject_name, location_name) = if words.is_empty() {
                (String::new(), None)
            } else {
                // Step 1: Detect state/country suffix (1-2 words at the end).
                let mut loc_suffix: Vec<&str> = Vec::new();
                let mut after_name_end = words.len();

                if words.len() >= 2 {
                    let two_word = format!("{} {}", words[words.len() - 2], words[words.len() - 1]);
                    if is_known_state_or_country(&two_word) {
                        loc_suffix.push(words[words.len() - 2]);
                        loc_suffix.push(words[words.len() - 1]);
                        after_name_end -= 2;
                    }
                }
                if loc_suffix.is_empty()
                    && is_known_state_or_country(words[words.len() - 1])
                {
                    loc_suffix.push(words[words.len() - 1]);
                    after_name_end -= 1;
                }

                // Step 2: From the remaining [Name + City] words, detect a city
                // suffix (1-2 words) using the gazetteer. Everything before it
                // is the subject name.
                let name_city = &words[..after_name_end];
                let mut city_words: Vec<&str> = Vec::new();
                let mut name_end = name_city.len();

                if !name_city.is_empty() {
                    // Try 2-word city first (e.g. "Manassas Park", "Virginia Beach")
                    if name_city.len() >= 2 {
                        let city2 = format!("{} {}", name_city[name_city.len() - 2], name_city[name_city.len() - 1]);
                        if search_cities(&city2, 1).into_iter().next().is_some() {
                            // Only treat as city if there's still something left for the name.
                            if name_city.len() - 2 > 0 {
                                city_words.push(name_city[name_city.len() - 2]);
                                city_words.push(name_city[name_city.len() - 1]);
                                name_end -= 2;
                            }
                        }
                    }
                    // Try 1-word city (e.g. "Reston", "Wiesbaden", "Bluefield")
                    if city_words.is_empty() && !name_city.is_empty() {
                        let city1 = name_city[name_city.len() - 1];
                        if search_cities(city1, 1).into_iter().next().is_some() {
                            if name_city.len() - 1 > 0 {
                                city_words.push(city1);
                                name_end -= 1;
                            }
                        }
                    }
                }

                let subject: String = name_city[..name_end].join(" ");
                let city: Option<String> = if city_words.is_empty() {
                    None
                } else {
                    Some(city_words.join(" "))
                };

                let state_country: Option<String> = if loc_suffix.is_empty() {
                    None
                } else {
                    Some(loc_suffix.join(" "))
                };

                let location = match (city, state_country) {
                    (Some(c), Some(s)) => Some(format!("{c}, {s}")),
                    (Some(c), None) => Some(c),
                    (None, Some(s)) => Some(s),
                    (None, None) => None,
                };

                if subject.is_empty() {
                    (text, location)
                } else {
                    (subject, location)
                }
            };

            // Compute Julian Day UT from local time + offset
            let local_h = hour as f64 + minute as f64 / 60.0 + second as f64 / 3600.0;
            let ut_h = local_h + offset as f64;
            let jd_ut = unsafe { swe_julday(year, month as i32, day as i32, ut_h, SE_JUL_CAL as i32) };

            let tz_str = std::str::from_utf8(tz_abbr).unwrap_or("UTC").to_string();

            entries.push(ImportedChartDraft {
                label: if subject_name.is_empty() {
                    "Imported Chart".to_string()
                } else {
                    format!("{subject_name} — Natal")
                },
                subject_name,
                role: "natal".to_string(),
                category: "person".to_string(),
                year,
                month: Some(month as u32),
                day: Some(day as u32),
                time_type: "EXACT".to_string(),
                time_str: Some(format!("{hour:02}:{minute:02}:{second:02}")),
                location_name,
                timezone: Some(tz_str),
                utc_offset_hours: Some(offset as f64),
                lat: Some(lat as f64),
                lon: Some(lon as f64),
                jd_ut_override: Some(jd_ut),
                hsys: "W".to_string(),
                source_format: "solarfire_astrogold".to_string(),
                tags: vec!["solarfire-astrogold".to_string()],
                ..Default::default()
            });

            search_from = tz_pos + 1;
        }
    }

    if entries.is_empty() {
        return None;
    }

    Some(ParsedImportBatch {
        format_detected: "solarfire_astrogold".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: entries.len(),
        entries,
        warnings: Vec::new(),
    })
}

/// Find the next occurrence of `needle` in `haystack` starting at `from`.
fn find_subsequence(haystack: &[u8], from: usize, needle: &[u8]) -> Option<usize> {
    if needle.is_empty() || from >= haystack.len() || haystack.len() - from < needle.len() {
        return None;
    }
    haystack[from..]
        .windows(needle.len())
        .position(|w| w == needle)
        .map(|p| p + from)
}

/// Extract printable text immediately before `bin_start`, skipping padding/nulls.
fn extract_sfcht_text_before(bytes: &[u8], bin_start: usize) -> String {
    if bin_start == 0 {
        return String::new();
    }

    // Find end of text: scan backwards from bin_start, skipping spaces/nulls
    let mut text_end = bin_start;
    while text_end > 0 && (bytes[text_end - 1] == 0x20 || bytes[text_end - 1] == 0x00) {
        text_end -= 1;
    }

    // Find start of text: scan backwards through printable ASCII
    let mut text_start = text_end;
    while text_start > 0 {
        let b = bytes[text_start - 1];
        if (0x20..=0x7e).contains(&b) {
            text_start -= 1;
        } else {
            break;
        }
    }

    String::from_utf8_lossy(&bytes[text_start..text_end]).trim().to_string()
}

/// Check if a string is a known US state or country name.
fn is_known_state_or_country(s: &str) -> bool {
    matches!(s.trim(),
        "Alabama" | "Alaska" | "Arizona" | "Arkansas" | "California" | "Colorado" |
        "Connecticut" | "Delaware" | "Florida" | "Georgia" | "Hawaii" | "Idaho" |
        "Illinois" | "Indiana" | "Iowa" | "Kansas" | "Kentucky" | "Louisiana" |
        "Maine" | "Maryland" | "Massachusetts" | "Michigan" | "Minnesota" |
        "Mississippi" | "Missouri" | "Montana" | "Nebraska" | "Nevada" |
        "New Hampshire" | "New Jersey" | "New Mexico" | "New York" |
        "North Carolina" | "North Dakota" | "Ohio" | "Oklahoma" | "Oregon" |
        "Pennsylvania" | "Rhode Island" | "South Carolina" | "South Dakota" |
        "Tennessee" | "Texas" | "Utah" | "Vermont" | "Virginia" |
        "Washington" | "West Virginia" | "Wisconsin" | "Wyoming" |
        "District of Columbia" | "Canada" | "Mexico" | "Germany" | "UK" |
        "United Kingdom" | "France" | "Italy" | "Spain" | "Australia" | "Japan" |
        "China" | "India" | "Brazil" | "Argentina" | "Chile" | "South Africa" |
        "New Zealand"
    )
}

// ── 9. Astro-Seek URL & Deep-Link Parsers ────────────────────────────────────

fn try_parse_astro_urls(text: &str, source_name: &str) -> Option<ParsedImportBatch> {
    let mut entries = Vec::new();
    for token in text.split_whitespace() {
        if !(token.contains("narozeni_rok=") || token.contains("astro.com/cgi")) {
            continue;
        }
        let query = token.split('?').nth(1).unwrap_or(token);
        let params = parse_query_params(query);
        if let Some(y_str) = params.get("narozeni_rok") {
            let Ok(year) = y_str.parse::<i32>() else {
                continue;
            };
            let month = params
                .get("narozeni_mesic")
                .and_then(|s| s.parse::<u32>().ok());
            let day = params
                .get("narozeni_den")
                .and_then(|s| s.parse::<u32>().ok());
            let hh = params
                .get("narozeni_hodina")
                .and_then(|s| s.parse::<u32>().ok());
            let mm = params
                .get("narozeni_minuta")
                .and_then(|s| s.parse::<u32>().ok());
            let (time_type, time_str) = match (hh, mm) {
                (Some(h), Some(m)) if h < 24 && m < 60 => {
                    ("EXACT".to_string(), Some(format!("{h:02}:{m:02}:00")))
                }
                _ => ("UNKNOWN".to_string(), None),
            };
            let lat_d = params
                .get("narozeni_sirka_stupne")
                .and_then(|s| s.parse::<f64>().ok());
            let lat_m = params
                .get("narozeni_sirka_minuty")
                .and_then(|s| s.parse::<f64>().ok())
                .unwrap_or(0.0);
            let lat_dir = if params
                .get("narozeni_sirka_smer")
                .map(|s| s == "1")
                .unwrap_or(false)
            {
                -1.0
            } else {
                1.0
            };
            let lat = lat_d.map(|d| lat_dir * (d + lat_m / 60.0));

            let lon_d = params
                .get("narozeni_delka_stupne")
                .and_then(|s| s.parse::<f64>().ok());
            let lon_m = params
                .get("narozeni_delka_minuty")
                .and_then(|s| s.parse::<f64>().ok())
                .unwrap_or(0.0);
            let lon_dir = if params
                .get("narozeni_delka_smer")
                .map(|s| s == "1")
                .unwrap_or(false)
            {
                -1.0
            } else {
                1.0
            };
            let lon = lon_d.map(|d| lon_dir * (d + lon_m / 60.0));

            let place = params
                .get("narozeni_city")
                .or_else(|| params.get("narozeni_place"))
                .cloned()
                .filter(|s| !s.is_empty());
            let name = params
                .get("name")
                .or_else(|| params.get("jmeno"))
                .cloned()
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| format!("Astro-Seek Chart #{}", entries.len() + 1));

            entries.push(ImportedChartDraft {
                label: format!("{name} — Natal"),
                subject_name: name,
                role: "natal".to_string(),
                category: "person".to_string(),
                pronouns: None,
                year,
                month,
                day,
                time_type,
                time_str,
                location_name: place,
                country: None,
                timezone: None,
                utc_offset_hours: None,
                lat,
                lon,
                jd_ut_override: None,
                hsys: "W".to_string(),
                rodden_rating: None,
                source_format: "astro_urls".to_string(),
                notes_markdown: Some(format!("Imported from URL:\n{token}")),
                tags: vec!["astro-seek".to_string()],
                ..Default::default()
            });
        }
    }
    if entries.is_empty() {
        return None;
    }
    let n = entries.len();
    Some(ParsedImportBatch {
        format_detected: "astro_urls".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: n,
        entries,
        warnings: Vec::new(),
    })
}

fn try_parse_parabola_deeplinks(text: &str, source_name: &str) -> Option<ParsedImportBatch> {
    let mut entries = Vec::new();
    for token in text.split_whitespace() {
        if let Some(pos) = token.find("parabola://v1/import?") {
            let query = &token[pos + "parabola://v1/import?".len()..];
            let params = parse_query_params(query);
            if let Some(encoded) = params.get("data") {
                if let Some(decoded) = decode_base64url(encoded) {
                    if let Ok(json_str) = String::from_utf8(decoded) {
                        if let Ok(val) = serde_json::from_str::<Value>(&json_str) {
                            if let Some(batch) = parse_parabola_extract_json(&val, source_name) {
                                entries.extend(batch.entries);
                            }
                        }
                    }
                }
            }
        } else if let Some(pos) = token.find("parabola://v1/cast?") {
            let query = &token[pos + "parabola://v1/cast?".len()..];
            let p = parse_query_params(query);
            let date_raw = p.get("date").map(String::as_str).unwrap_or("");
            if let Some((year, month, day)) = parse_flexible_date(date_raw) {
                let name = p
                    .get("name")
                    .or_else(|| p.get("label"))
                    .cloned()
                    .filter(|s| !s.is_empty())
                    .unwrap_or_else(|| format!("AI Extracted Chart #{}", entries.len() + 1));
                let time_raw = p.get("time").cloned().unwrap_or_default();
                let (mut tt, ts) = classify_imported_time(&time_raw);
                if let Some(explicit_tt) = p.get("time_type").or_else(|| p.get("timeType")) {
                    if !explicit_tt.trim().is_empty() {
                        tt = explicit_tt.trim().to_ascii_uppercase();
                    }
                }
                let loc = p
                    .get("location")
                    .or_else(|| p.get("place"))
                    .cloned()
                    .filter(|s| !s.is_empty());
                let mut lat = p.get("lat").and_then(|s| s.parse::<f64>().ok());
                let mut lon = p.get("lon").and_then(|s| s.parse::<f64>().ok());
                if lat.is_none() || lon.is_none() {
                    if let (Some(cl), Some(co)) = resolve_city_coords(loc.as_deref().unwrap_or(""))
                    {
                        lat = Some(cl);
                        lon = Some(co);
                    }
                }
                let role = p
                    .get("role")
                    .cloned()
                    .unwrap_or_else(|| "natal".to_string());
                let cat = p.get("category").cloned().unwrap_or_else(|| {
                    if role == "event" { "event" } else { "person" }.to_string()
                });
                entries.push(ImportedChartDraft {
                    label: if role == "event" {
                        name.clone()
                    } else {
                        format!("{name} — Natal")
                    },
                    subject_name: name,
                    role,
                    category: cat,
                    pronouns: None,
                    year,
                    month,
                    day,
                    time_type: tt,
                    time_str: ts,
                    location_name: loc,
                    country: None,
                    timezone: p.get("tz").or_else(|| p.get("timezone")).cloned(),
                    utc_offset_hours: p.get("offset").and_then(|s| parse_signed_offset_hhmm(s)),
                    lat,
                    lon,
                    jd_ut_override: None,
                    hsys: p.get("hsys").cloned().unwrap_or_else(|| "W".to_string()),
                    sidereal_ayanamsa: p
                        .get("ayanamsa")
                        .or_else(|| p.get("sidereal"))
                        .and_then(|s| s.parse::<i32>().ok().or_else(|| parse_imported_ayanamsa(s))),
                    source_format: "parabola_deeplink".to_string(),
                    notes_markdown: p.get("notes").cloned(),
                    tags: vec!["ai-assistant".to_string()],
                    ..Default::default()
                });
            }
        } else if let Some(pos) = token.find("parabola://v1/extract?") {
            let query = &token[pos + "parabola://v1/extract?".len()..];
            let p = parse_query_params(query);
            if let Some(raw) = p
                .get("text")
                .or_else(|| p.get("raw"))
                .or_else(|| p.get("q"))
            {
                if !raw.trim().is_empty() && !raw.contains("parabola://v1/extract") {
                    if let Ok(sub) = parse_import_text(raw, Some(source_name), None) {
                        entries.extend(sub.entries);
                    }
                }
            }
        }
    }
    if entries.is_empty() {
        return None;
    }
    let n = entries.len();
    Some(ParsedImportBatch {
        format_detected: "parabola_deeplink".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: n,
        entries,
        warnings: Vec::new(),
    })
}

fn parse_query_params(query: &str) -> BTreeMap<String, String> {
    let mut map = BTreeMap::new();
    for pair in query.split('&') {
        if let Some((k, v)) = pair.split_once('=') {
            map.insert(percent_decode(k), percent_decode(v));
        }
    }
    map
}

fn percent_decode(raw: &str) -> String {
    let bytes = raw.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'+' => {
                out.push(b' ');
                i += 1;
            }
            b'%' if i + 2 < bytes.len() => {
                let hex = std::str::from_utf8(&bytes[i + 1..i + 3]).ok();
                if let Some(b) = hex.and_then(|h| u8::from_str_radix(h, 16).ok()) {
                    out.push(b);
                    i += 3;
                } else {
                    out.push(bytes[i]);
                    i += 1;
                }
            }
            b => {
                out.push(b);
                i += 1;
            }
        }
    }
    String::from_utf8_lossy(&out).to_string()
}

pub fn decode_base64url(input: &str) -> Option<Vec<u8>> {
    let clean: String = input
        .bytes()
        .filter(|&b| !b.is_ascii_whitespace() && b != b'=')
        .map(|b| match b {
            b'+' => '-',
            b'/' => '_',
            _ => b as char,
        })
        .collect();
    crate::codec::decode_base64_url_nopad(&clean).ok()
}

// ── 10. CSV / TSV & JSON (parabola-extract-v1 + generic) ─────────────────────

fn looks_like_csv_or_tsv(text: &str) -> bool {
    let lines: Vec<&str> = text
        .lines()
        .filter(|l| !l.trim().is_empty())
        .take(3)
        .collect();
    if lines.len() < 2 {
        return false;
    }
    let delim = if lines[0].contains('\t') { '\t' } else { ',' };
    let c0 = lines[0].split(delim).count();
    let c1 = lines[1].split(delim).count();
    c0 >= 3 && c1 >= 2
}

fn split_delimited_row(line: &str, delim: char) -> Vec<String> {
    let mut out = Vec::new();
    let mut cur = String::new();
    let mut in_quotes = false;
    let mut chars = line.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '"' {
            if in_quotes && chars.peek() == Some(&'"') {
                cur.push('"');
                chars.next();
            } else {
                in_quotes = !in_quotes;
            }
        } else if c == delim && !in_quotes {
            out.push(std::mem::take(&mut cur).trim().to_string());
        } else {
            cur.push(c);
        }
    }
    out.push(cur.trim().to_string());
    out
}

fn parse_csv_or_tsv(text: &str, source_name: &str) -> ParsedImportBatch {
    let lines: Vec<&str> = text.lines().filter(|l| !l.trim().is_empty()).collect();
    if lines.len() < 2 {
        return ParsedImportBatch {
            format_detected: "csv_tsv_json".into(),
            source_name: source_name.into(),
            total_records_seen: 0,
            entries: Vec::new(),
            warnings: vec!["CSV requires a header row and at least 1 data row.".into()],
        };
    }
    let delim = if lines[0].matches('\t').count() >= lines[0].matches(',').count()
        && lines[0].contains('\t')
    {
        '\t'
    } else if lines[0].matches(';').count() > lines[0].matches(',').count() {
        ';'
    } else {
        ','
    };
    let headers: Vec<String> = split_delimited_row(lines[0], delim)
        .into_iter()
        .map(|h| h.to_ascii_lowercase().replace([' ', '-'], "_"))
        .collect();

    let mut entries = Vec::new();
    let mut total = 0usize;
    for row_line in lines[1..].iter().take(MAX_IMPORT_RECORDS) {
        total += 1;
        let cols = split_delimited_row(row_line, delim);
        let mut obj = serde_json::Map::new();
        for (i, h) in headers.iter().enumerate() {
            if let Some(v) = cols.get(i).filter(|s| !s.is_empty()) {
                obj.insert(h.clone(), Value::String(v.clone()));
            }
        }
        if let Some(d) = object_to_chart_draft(&obj, "csv_tsv_json") {
            entries.push(d);
        }
    }
    ParsedImportBatch {
        format_detected: "csv_tsv_json".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: total,
        entries,
        warnings: Vec::new(),
    }
}

fn parse_parabola_extract_json(val: &Value, source_name: &str) -> Option<ParsedImportBatch> {
    let src_url = val
        .get("sourceUrl")
        .or_else(|| val.get("source_url"))
        .and_then(|v| v.as_str())
        .map(str::to_string);
    let arr: Vec<&Value> = if let Some(a) = val.get("charts").and_then(|c| c.as_array()) {
        a.iter().collect()
    } else if val.is_array() {
        val.as_array()
            .map(|a| a.iter().collect())
            .unwrap_or_default()
    } else if val.is_object() {
        vec![val]
    } else {
        return None;
    };
    let mut entries = Vec::new();
    for item in &arr {
        if let Some(obj) = item.as_object() {
            if let Some(mut d) = object_to_chart_draft(obj, "parabola_extract_v1") {
                if let Some(u) = &src_url {
                    d.notes_markdown = Some(match d.notes_markdown.take() {
                        Some(n) => format!("{n}\nSource URL: {u}"),
                        None => format!("Source URL: {u}"),
                    });
                }
                entries.push(d);
            }
        }
    }
    if entries.is_empty() {
        return None;
    }
    Some(ParsedImportBatch {
        format_detected: "parabola_extract_v1".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: arr.len(),
        entries,
        warnings: Vec::new(),
    })
}

fn parse_generic_json_value(val: &Value, source_name: &str) -> Result<ParsedImportBatch, String> {
    let arr: Vec<&Value> = if let Some(a) = val.as_array() {
        a.iter().collect()
    } else if let Some(a) = val
        .get("records")
        .or_else(|| val.get("entries"))
        .or_else(|| val.get("charts"))
        .and_then(|v| v.as_array())
    {
        a.iter().collect()
    } else if val.is_object() {
        vec![val]
    } else {
        Vec::new()
    };
    let total = arr.len();
    let mut entries = Vec::new();
    for item in arr {
        if let Some(obj) = item.as_object() {
            if let Some(d) = object_to_chart_draft(obj, "csv_tsv_json") {
                entries.push(d);
            }
        }
    }
    Ok(ParsedImportBatch {
        format_detected: "csv_tsv_json".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: total,
        entries,
        warnings: Vec::new(),
    })
}

fn get_obj_str(obj: &serde_json::Map<String, Value>, keys: &[&str]) -> Option<String> {
    for k in keys {
        if let Some(v) = obj.get(*k) {
            match v {
                Value::String(s) if !s.trim().is_empty() => return Some(s.trim().to_string()),
                Value::Number(n) => return Some(n.to_string()),
                _ => {}
            }
        }
    }
    None
}

fn get_obj_f64(obj: &serde_json::Map<String, Value>, keys: &[&str]) -> Option<f64> {
    for k in keys {
        if let Some(v) = obj.get(*k) {
            if let Some(f) = v.as_f64() {
                if f.is_finite() {
                    return Some(f);
                }
            }
            if let Some(s) = v.as_str() {
                if let Ok(f) = s.trim().parse::<f64>() {
                    if f.is_finite() {
                        return Some(f);
                    }
                }
            }
        }
    }
    None
}

fn object_to_chart_draft(
    obj: &serde_json::Map<String, Value>,
    default_fmt: &str,
) -> Option<ImportedChartDraft> {
    let year_num = get_obj_f64(obj, &["year", "birth_year", "iyear"])
        .filter(|f| (-5000.0..=5000.0).contains(f))
        .map(|f| f as i32);
    let month_num = get_obj_f64(obj, &["month", "birth_month", "imonth"]).map(|f| f as u32);
    let day_num = get_obj_f64(obj, &["day", "birth_day", "iday"]).map(|f| f as u32);
    let date_raw = get_obj_str(obj, &["date", "birth_date", "birthdate", "dob", "bdate"]);

    let (year, month, day) = if let Some(y) = year_num {
        (
            y,
            month_num.filter(|&m| (1..=12).contains(&m)),
            day_num.filter(|&d| (1..=31).contains(&d)),
        )
    } else if let Some(d_str) = date_raw {
        parse_flexible_date(&d_str)?
    } else {
        return None;
    };

    let subject_name = get_obj_str(
        obj,
        &[
            "subjectName",
            "name",
            "subject",
            "title",
            "label",
            "full_name",
        ],
    )
    .unwrap_or_else(|| {
        format!(
            "{year:04}-{:02}-{:02}",
            month.unwrap_or(1),
            day.unwrap_or(1)
        )
    });
    let label = get_obj_str(obj, &["label"]).unwrap_or_else(|| format!("{subject_name} — Natal"));
    let time_raw = get_obj_str(
        obj,
        &[
            "time",
            "timeStr",
            "time_str",
            "birth_time",
            "birthtime",
            "tob",
        ],
    )
    .unwrap_or_default();
    let (mut time_type, time_str) = classify_imported_time(&time_raw);
    if let Some(explicit_tt) = get_obj_str(obj, &["timeType", "time_type"]) {
        time_type = explicit_tt.to_ascii_uppercase();
    }
    let place = get_obj_str(
        obj,
        &[
            "location",
            "locationName",
            "location_name",
            "place",
            "city",
            "birthplace",
            "birth_place",
        ],
    );
    let country = get_obj_str(obj, &["country", "nation"]);
    let lat = get_obj_f64(obj, &["lat", "latitude"]).or_else(|| {
        get_obj_str(obj, &["lat", "latitude"]).and_then(|s| parse_compass_dms(&s, ('n', 's')))
    });
    let lon = get_obj_f64(obj, &["lon", "lng", "long", "longitude"]).or_else(|| {
        get_obj_str(obj, &["lon", "lng", "long", "longitude"])
            .and_then(|s| parse_compass_dms(&s, ('e', 'w')))
    });
    let (r_lat, r_lon) = if lat.is_some() && lon.is_some() {
        (lat, lon)
    } else {
        resolve_city_coords(place.as_deref().unwrap_or(""))
    };
    let tz = get_obj_str(obj, &["timezone", "tz", "iana_tz"]);
    let off = get_obj_f64(
        obj,
        &["utcOffsetHours", "utc_offset_hours", "offset", "zone"],
    )
    .or_else(|| {
        tz.as_deref()
            .and_then(|s| parse_signed_offset_hhmm(s).or_else(|| lookup_tz_abbr_offset(s)))
    });
    let role = get_obj_str(obj, &["role", "chart_type"]).unwrap_or_else(|| "natal".to_string());
    let category = get_obj_str(obj, &["category"]).unwrap_or_else(|| {
        if role.eq_ignore_ascii_case("event") {
            "event"
        } else {
            "person"
        }
        .to_string()
    });
    let notes = get_obj_str(obj, &["notes", "note", "comments", "summary", "bio"]);
    let hsys = get_obj_str(obj, &["hsys", "houseSystem", "house_system"])
        .map(|s| map_house_name_to_code(&s))
        .unwrap_or_else(|| "W".to_string());
    let mut tags: Vec<String> = obj
        .get("tags")
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|v| v.as_str().map(str::to_string))
                .collect()
        })
        .unwrap_or_default();
    if tags.is_empty() {
        tags.push(default_fmt.to_string());
    }

    let explicit_received_settings: Option<crate::ui_theme::DefaultChartSettings> = obj
        .get("receivedSettings")
        .or_else(|| obj.get("received_settings"))
        .or_else(|| obj.get("chartSettings"))
        .or_else(|| obj.get("chart_settings"))
        .and_then(|v| serde_json::from_value(v.clone()).ok());
    let explicit_ayanamsa =
        get_obj_f64(obj, &["siderealAyanamsa", "sidereal_ayanamsa", "ayanamsa"])
            .map(|v| v.round() as i32)
            .or_else(|| {
                get_obj_str(
                    obj,
                    &[
                        "siderealAyanamsa",
                        "sidereal_ayanamsa",
                        "ayanamsa",
                        "zodiacMode",
                        "zodiac_mode",
                    ],
                )
                .and_then(|s| parse_imported_ayanamsa(&s))
            })
            .or_else(|| {
                explicit_received_settings
                    .as_ref()
                    .filter(|s| s.zodiac_mode == "sidereal")
                    .and_then(|s| s.sidereal_ayanamsa)
            });
    let explicit_chart_style = get_obj_str(obj, &["chartStyle", "chart_style"]);
    let received_settings = explicit_received_settings.or_else(|| {
        if explicit_ayanamsa.is_some() || explicit_chart_style.is_some() {
            Some(synthesize_import_settings(
                default_fmt,
                &hsys,
                explicit_ayanamsa,
                explicit_chart_style.as_deref(),
            ))
        } else {
            None
        }
    });

    Some(ImportedChartDraft {
        label,
        subject_name,
        role,
        category,
        pronouns: get_obj_str(obj, &["pronouns", "gender"]),
        year,
        month,
        day,
        time_type,
        time_str,
        location_name: place,
        country,
        timezone: tz,
        utc_offset_hours: off,
        lat: r_lat,
        lon: r_lon,
        jd_ut_override: get_obj_f64(obj, &["jdUt", "jd_ut", "jd"]),
        hsys,
        sidereal_ayanamsa: explicit_ayanamsa,
        received_settings,
        rodden_rating: get_obj_str(obj, &["rodden", "roddenRating", "rodden_rating", "rating"]),
        source_format: default_fmt.to_string(),
        notes_markdown: notes,
        tags,
        ..Default::default()
    })
}

// ── 11. Smart HTML & Natural-Language Birth Data Extractor ───────────────────

/// Removes every `<tag ...> ... </tag>` block in one forward pass (no re-scans).
fn strip_blocks(src: &str, tag: &str) -> String {
    let (open, close) = (format!("<{tag}"), format!("</{tag}>"));
    let lower = src.to_ascii_lowercase(); // ASCII only, so byte offsets match `src`
    let mut out = String::with_capacity(src.len());
    let mut pos = 0;
    while let Some(s) = lower[pos..].find(&open).map(|r| pos + r) {
        let Some(e) = lower[s..].find(&close) else { break };
        out.push_str(&src[pos..s]);
        out.push(' ');
        pos = s + e + close.len();
    }
    out.push_str(&src[pos..]);
    out
}

fn strip_html_tags(html: &str) -> String {
    let mut clean = html.to_string();
    for tag in ["script", "style", "noscript", "svg"] {
        clean = strip_blocks(&clean, tag);
    }
    let mut out = String::with_capacity(clean.len());
    let mut in_tag = false;
    for ch in clean.chars() {
        match ch {
            '<' => in_tag = true,
            '>' => {
                in_tag = false;
                out.push('\n');
            }
            c if !in_tag => out.push(c),
            _ => {}
        }
    }
    decode_xml_entities(&out)
        .replace("&nbsp;", " ")
        .replace('\r', "\n")
}

pub fn extract_charts_from_unstructured_text(raw: &str, source_name: &str) -> ParsedImportBatch {
    let plain = if raw.contains('<')
        && (raw.contains("</")
            || raw.contains("<html")
            || raw.contains("<p")
            || raw.contains("<td")
            || raw.contains("<tr")
            || raw.contains("<br"))
    {
        strip_html_tags(raw)
    } else {
        raw.to_string()
    };

    // Group or scan line-by-line (also join consecutive short lines when blank lines separate entries)
    let blocks: Vec<String> = if plain.contains("\n\n") {
        plain
            .split("\n\n")
            .map(|b| {
                b.lines()
                    .map(str::trim)
                    .filter(|l| !l.is_empty())
                    .collect::<Vec<_>>()
                    .join(" • ")
            })
            .filter(|b| !b.is_empty())
            .collect()
    } else {
        plain
            .lines()
            .map(str::trim)
            .filter(|l| !l.is_empty())
            .map(str::to_string)
            .collect()
    };

    let mut entries = Vec::new();
    for block in &blocks {
        if let Some(d) = extract_single_chart_from_text_block(block, entries.len() + 1) {
            entries.push(d);
        }
    }
    if entries.is_empty() && blocks.len() > 1 {
        let joined = blocks.join(" • ");
        if let Some(d) = extract_single_chart_from_text_block(&joined, 1) {
            entries.push(d);
        }
    }

    let n = entries.len();
    ParsedImportBatch {
        format_detected: "smart_text".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: n,
        entries,
        warnings: if n == 0 {
            vec!["No recognizable birth/event dates found in text or webpage.".to_string()]
        } else {
            Vec::new()
        },
    }
}

fn extract_single_chart_from_text_block(block: &str, idx: usize) -> Option<ImportedChartDraft> {
    let (year, month, day, date_span_start) = find_date_in_text(block)?;
    let (time_type, time_str) = find_time_in_text(block);

    // Candidate subject name: text before date / "born" / "—" / "|"
    let prefix = block[..date_span_start].trim();
    let mut subject_name = prefix
        .split(" born")
        .next()
        .unwrap_or(prefix)
        .split('|')
        .next()
        .unwrap_or(prefix)
        .split('—')
        .next()
        .unwrap_or(prefix)
        .trim_end_matches(|c: char| !c.is_alphanumeric() && c != ')')
        .trim()
        .to_string();
    if subject_name.len() > 64 {
        subject_name = subject_name.chars().take(64).collect();
    }
    if subject_name.is_empty() {
        subject_name = format!("Extracted Chart #{idx}");
    }

    // Check explicit DMS coordinates or gazetteer city search in trailing clauses
    let mut location_name: Option<String> = None;
    let mut lat: Option<f64> = None;
    let mut lon: Option<f64> = None;
    for tok in block.split_whitespace() {
        let clean = tok.trim_matches(|c: char| c == ',' || c == ';');
        if lat.is_none()
            && (clean.contains('N')
                || clean.contains('S')
                || clean.contains('n')
                || clean.contains('s'))
            && clean.chars().any(|c| c.is_ascii_digit())
        {
            if let Some(v) =
                parse_compass_dms(clean, ('n', 's')).filter(|v| (-90.0..=90.0).contains(v))
            {
                lat = Some(v);
            }
        }
        if lon.is_none()
            && (clean.contains('E')
                || clean.contains('W')
                || clean.contains('e')
                || clean.contains('w'))
            && clean.chars().any(|c| c.is_ascii_digit())
        {
            if let Some(v) =
                parse_compass_dms(clean, ('e', 'w')).filter(|v| (-180.0..=180.0).contains(v))
            {
                lon = Some(v);
            }
        }
    }

    // Try matching city after ` in ` or comma-separated trailing segment via pure-source gazetteer
    let lower = block.to_ascii_lowercase();
    let tail_candidates: Vec<&str> = [
        lower.rfind(" in ").map(|p| block[p + 4..].trim()),
        lower.rfind(" at ").map(|p| block[p + 4..].trim()),
        Some(block[date_span_start..].trim()),
    ]
    .into_iter()
    .flatten()
    .collect();

    'outer: for cand in tail_candidates {
        for seg in cand.split(['|', ';', '\n', '•']) {
            let trimmed_seg = seg.trim();
            if trimmed_seg.is_empty() {
                continue;
            }
            // Try progressively shorter tail phrases (last 1..=3 comma chunks)
            let commas: Vec<&str> = trimmed_seg
                .split(',')
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .collect();
            for start in 0..commas.len() {
                let query = commas[start..].join(", ");
                if query.len() < 3 {
                    continue;
                }
                let hits = search_cities(&query, 1);
                if let Some(city) = hits.first() {
                    if query
                        .to_ascii_lowercase()
                        .contains(&city.name.to_ascii_lowercase())
                    {
                        location_name = Some(format!("{}, {}", city.name, city.country));
                        if lat.is_none() {
                            lat = Some(city.lat as f64);
                        }
                        if lon.is_none() {
                            lon = Some(city.lon as f64);
                        }
                        break 'outer;
                    }
                }
            }
            // Fallback single capitalized token matching city
            let words: Vec<&str> = trimmed_seg.split_whitespace().collect();
            for w_idx in (0..words.len()).rev() {
                let w = words[w_idx].trim_matches(|c: char| !c.is_alphabetic());
                if w.len() >= 4 && w.chars().next().is_some_and(|c| c.is_uppercase()) {
                    let hits = search_cities(w, 1);
                    if let Some(city) = hits.first() {
                        if city.name.eq_ignore_ascii_case(w) {
                            location_name = Some(format!("{}, {}", city.name, city.country));
                            if lat.is_none() {
                                lat = Some(city.lat as f64);
                            }
                            if lon.is_none() {
                                lon = Some(city.lon as f64);
                            }
                            break 'outer;
                        }
                    }
                }
            }
        }
    }

    let tz_abbr = block.split_whitespace().find_map(|tok| {
        let clean = tok
            .trim_matches(|c: char| !c.is_ascii_alphanumeric() && c != '+' && c != '-' && c != ':');
        lookup_tz_abbr_offset(clean).map(|off| (clean.to_string(), off))
    });

    Some(ImportedChartDraft {
        label: format!("{subject_name} — Natal"),
        subject_name,
        role: "natal".to_string(),
        category: "person".to_string(),
        pronouns: None,
        year,
        month,
        day,
        time_type,
        time_str,
        location_name,
        country: None,
        timezone: tz_abbr.as_ref().map(|t| t.0.clone()),
        utc_offset_hours: tz_abbr.map(|t| t.1),
        lat,
        lon,
        jd_ut_override: None,
        hsys: "W".to_string(),
        rodden_rating: None,
        source_format: "smart_text".to_string(),
        notes_markdown: Some(block.to_string()),
        tags: vec!["extracted".to_string()],
        ..Default::default()
    })
}

fn parse_imported_ayanamsa(raw: &str) -> Option<i32> {
    let low = raw.trim().to_ascii_lowercase();
    if low.is_empty() || low.contains("tropical") || low.contains("sayana") {
        return None;
    }
    if low.contains("raman") {
        return Some(3);
    }
    if low.contains("krishnamurti") || low == "kp" || low.contains("kp ") {
        return Some(5);
    }
    if low.contains("fagan") || low.contains("bradley") {
        return Some(0);
    }
    if low.contains("yukteshwar") {
        return Some(7);
    }
    if low.contains("true citra") || low.contains("true chitra") {
        return Some(27);
    }
    if low.contains("lahiri")
        || low.contains("chitra")
        || low.contains("nirayana")
        || low.contains("sidereal")
    {
        return Some(1);
    }
    None
}

pub(crate) fn synthesize_import_settings(
    source_format: &str,
    hsys: &str,
    sidereal_ayanamsa: Option<i32>,
    chart_style: Option<&str>,
) -> crate::ui_theme::DefaultChartSettings {
    let fmt = source_format.trim().to_ascii_lowercase();
    let is_vedic = fmt == "jhd" || sidereal_ayanamsa.is_some();
    let mut cfg = if is_vedic {
        crate::ui_theme::chart_settings_for_preset("vedic_jyotish").unwrap_or_default()
    } else {
        crate::ui_theme::DefaultChartSettings::default()
    };
    if !hsys.trim().is_empty() {
        cfg.house_system = hsys.trim().to_string();
    }
    if let Some(ay) = sidereal_ayanamsa {
        cfg.zodiac_mode = "sidereal".to_string();
        cfg.sidereal_ayanamsa = Some(ay);
    } else if !is_vedic {
        cfg.zodiac_mode = "tropical".to_string();
        cfg.sidereal_ayanamsa = None;
    }
    if let Some(style) = chart_style.filter(|s| !s.trim().is_empty()) {
        cfg.chart_style = style.trim().to_string();
    }
    cfg
}

fn parse_jhd_packed_hms(tok: &str) -> Option<(i32, u32, u32)> {
    let v = tok.trim().parse::<f64>().ok()?;
    let sign = if v < 0.0 { -1 } else { 1 };
    let abs = v.abs();
    let deg_h = abs.floor() as i32;
    let frac = abs - (deg_h as f64);
    let min_f = frac * 100.0 + 1e-9;
    let min = (min_f.floor() as u32).min(59);
    let sec_f = (min_f - (min as f64)) * 100.0 + 1e-6;
    let sec = (sec_f.round() as u32).min(59);
    Some((sign * deg_h, min, sec))
}

fn parse_jhd_decimal_deg(tok: &str) -> Option<f64> {
    let (h, m, s) = parse_jhd_packed_hms(tok)?;
    let sign = if h < 0 { -1.0 } else { 1.0 };
    Some(sign * ((h.abs() as f64) + (m as f64) / 60.0 + (s as f64) / 3600.0))
}

fn parse_jhd_text(text: &str, source_name: &str) -> Option<ParsedImportBatch> {
    let lines: Vec<&str> = text
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty())
        .collect();
    if lines.len() < 7 {
        return None;
    }
    let month = lines[0]
        .parse::<u32>()
        .ok()
        .filter(|&m| (1..=12).contains(&m))?;
    let day = lines[1]
        .parse::<u32>()
        .ok()
        .filter(|&d| (1..=31).contains(&d))?;
    let year = lines[2].parse::<i32>().ok()?;
    let (th, tm, ts) = parse_jhd_packed_hms(lines[3])?;
    let time_str = Some(format!("{:02}:{:02}:{:02}", th.rem_euclid(24), tm, ts));
    // JHora stores timezone & longitude as West-positive; negate for East-positive internal conventions.
    let utc_offset_hours = parse_jhd_decimal_deg(lines[4]).map(|z| -z);
    let lon = parse_jhd_decimal_deg(lines[5]).map(|l| -l);
    let lat = parse_jhd_decimal_deg(lines[6]);
    let location_name = lines
        .iter()
        .skip(8)
        .find(|s| !s.is_empty() && s.chars().any(|c| c.is_ascii_alphabetic()))
        .map(|s| (*s).to_string());
    let base_name = Path::new(source_name)
        .file_stem()
        .and_then(|s| s.to_str())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or("JHora Chart")
        .to_string();
    let settings = synthesize_import_settings("jhd", "W", Some(1), Some("vedic_north"));
    let draft = ImportedChartDraft {
        label: format!("{base_name} — Natal"),
        subject_name: base_name,
        role: "natal".to_string(),
        category: "person".to_string(),
        year,
        month: Some(month),
        day: Some(day),
        time_type: "EXACT".to_string(),
        time_str,
        location_name,
        utc_offset_hours,
        lat,
        lon,
        hsys: "W".to_string(),
        sidereal_ayanamsa: Some(1),
        received_settings: Some(settings),
        settings_source_label: Some("Imported (.jhd / JHora)".to_string()),
        source_format: "jhd".to_string(),
        tags: vec!["jhd".to_string(), "jyotish".to_string()],
        ..Default::default()
    };
    Some(ParsedImportBatch {
        format_detected: "jhd".to_string(),
        source_name: source_name.to_string(),
        total_records_seen: 1,
        entries: vec![draft],
        warnings: Vec::new(),
    })
}

// ── Shared Parsing Utilities ─────────────────────────────────────────────────

fn parse_flexible_date(raw: &str) -> Option<(i32, Option<u32>, Option<u32>)> {
    let clean = raw.trim();
    if clean.is_empty() {
        return None;
    }
    // ISO YYYY-MM-DD or YYYY/MM/DD or YYYY
    let norm = clean.replace('/', "-");
    if let Some((y, m, d)) = parse_iso_like_ymd(&norm) {
        return Some((y, m, d));
    }
    // DD.MM.YYYY (European / AAF / ZET)
    let dots: Vec<&str> = clean.split('.').collect();
    if dots.len() == 3 {
        if let (Ok(d), Ok(m), Ok(y)) = (
            dots[0].trim().parse::<u32>(),
            dots[1].trim().parse::<u32>(),
            dots[2].trim().parse::<i32>(),
        ) {
            if (1..=31).contains(&d) && (1..=12).contains(&m) {
                return Some((y, Some(m), Some(d)));
            }
        }
    }
    // Month DD, YYYY or DD Month YYYY
    find_date_in_text(clean).map(|(y, m, d, _)| (y, m, d))
}

fn parse_iso_like_ymd(s: &str) -> Option<(i32, Option<u32>, Option<u32>)> {
    let first_tok = s.split_whitespace().next().unwrap_or(s);
    if let Some(after_sign) = first_tok.strip_prefix('-') {
        let p: Vec<&str> = after_sign.split('-').collect();
        let y = p[0].parse::<i32>().ok()?.checked_neg()?;
        let m = p
            .get(1)
            .and_then(|v| v.parse::<u32>().ok())
            .filter(|&v| (1..=12).contains(&v));
        let d = p
            .get(2)
            .and_then(|v| v.parse::<u32>().ok())
            .filter(|&v| (1..=31).contains(&v));
        return Some((y, m, d));
    }
    let p: Vec<&str> = first_tok.split('-').collect();
    if p.len() == 3 {
        let a = p[0].parse::<i32>().ok()?;
        let b = p[1].parse::<u32>().ok()?;
        let c = p[2].parse::<i32>().ok()?;
        if a > 31 || p[0].len() == 4 {
            return Some((
                a,
                (1..=12).contains(&b).then_some(b),
                u32::try_from(c).ok().filter(|&v| (1..=31).contains(&v)),
            ));
        }
        // MM-DD-YYYY
        if (1..=12).contains(&(a as u32)) && (1..=31).contains(&b) {
            return Some((c, Some(a as u32), Some(b)));
        }
    } else if p.len() == 2 {
        let y = p[0].parse::<i32>().ok()?;
        let m = p[1].parse::<u32>().ok().filter(|&v| (1..=12).contains(&v));
        if p[0].len() == 4 {
            return Some((y, m, None));
        }
    } else if first_tok.len() == 4 && first_tok.chars().all(|c| c.is_ascii_digit()) {
        if let Ok(y) = first_tok.parse::<i32>() {
            return Some((y, None, None));
        }
    }
    None
}

fn find_date_in_text(text: &str) -> Option<(i32, Option<u32>, Option<u32>, usize)> {
    // 1. Scan tokens for YYYY-MM-DD / YYYY/MM/DD / DD.MM.YYYY / MM/DD/YYYY
    for (byte_idx, tok) in split_tokens_with_offsets(text) {
        let clean = tok
            .trim_matches(|c: char| !c.is_ascii_alphanumeric() && c != '-' && c != '/' && c != '.');
        if clean.contains('-') || clean.contains('/') || clean.contains('.') {
            if clean.chars().filter(|c| c.is_ascii_digit()).count() >= 5 {
                if clean.contains('.') {
                    let dots: Vec<&str> = clean.split('.').collect();
                    if dots.len() == 3 {
                        if let (Ok(d), Ok(m), Ok(y)) = (
                            dots[0].parse::<u32>(),
                            dots[1].parse::<u32>(),
                            dots[2].parse::<i32>(),
                        ) {
                            if (1..=31).contains(&d) && (1..=12).contains(&m) {
                                return Some((y, Some(m), Some(d), byte_idx));
                            }
                        }
                    }
                } else {
                    let norm = clean.replace('/', "-");
                    if let Some((y, m, d)) = parse_iso_like_ymd(&norm) {
                        if m.is_some() && d.is_some() {
                            return Some((y, m, d, byte_idx));
                        }
                    }
                }
            }
        }
    }

    // 2. Scan adjacent tokens for "Month DD, YYYY" or "DD Month YYYY"
    let toks = split_tokens_with_offsets(text);
    for w in 0..toks.len() {
        let (off, raw_t) = toks[w];
        let clean_m = raw_t.trim_matches(|c: char| !c.is_alphabetic());
        if let Some(m) = parse_month_name(clean_m) {
            if w + 2 < toks.len() {
                let d_clean = toks[w + 1].1.trim_matches(|c: char| !c.is_ascii_digit());
                let y_clean = toks[w + 2].1.trim_matches(|c: char| !c.is_ascii_digit());
                if let (Ok(d), Ok(y)) = (d_clean.parse::<u32>(), y_clean.parse::<i32>()) {
                    if (1..=31).contains(&d) && (-5000..=5000).contains(&y) {
                        return Some((y, Some(m), Some(d), off));
                    }
                }
            }
            if w >= 1 && w + 1 < toks.len() {
                let d_clean = toks[w - 1].1.trim_matches(|c: char| !c.is_ascii_digit());
                let y_clean = toks[w + 1].1.trim_matches(|c: char| !c.is_ascii_digit());
                if let (Ok(d), Ok(y)) = (d_clean.parse::<u32>(), y_clean.parse::<i32>()) {
                    if (1..=31).contains(&d) && (-5000..=5000).contains(&y) {
                        return Some((y, Some(m), Some(d), toks[w - 1].0));
                    }
                }
            }
        }
    }
    None
}

fn split_tokens_with_offsets(s: &str) -> Vec<(usize, &str)> {
    let mut out = Vec::new();
    let mut start: Option<usize> = None;
    for (idx, ch) in s.char_indices() {
        if ch.is_whitespace() {
            if let Some(st) = start.take() {
                out.push((st, &s[st..idx]));
            }
        } else if start.is_none() {
            start = Some(idx);
        }
    }
    if let Some(st) = start {
        out.push((st, &s[st..]));
    }
    out
}

fn normalize_time_to_24h(raw: &str) -> Option<String> {
    let clean = raw.trim();
    if clean.is_empty() {
        return None;
    }
    let upper = clean.to_ascii_uppercase();
    let is_pm = upper.ends_with("PM") || upper.ends_with(" P.M.");
    let is_am = upper.ends_with("AM") || upper.ends_with(" A.M.");
    let stripped = upper
        .trim_end_matches("A.M.")
        .trim_end_matches("P.M.")
        .trim_end_matches("AM")
        .trim_end_matches("PM")
        .trim();
    let parts: Vec<&str> = stripped.split(':').collect();
    if parts.len() < 2 {
        return None;
    }
    let mut hh = parts[0].trim().parse::<u32>().ok()?;
    let mm = parts[1].trim().parse::<u32>().ok()?;
    let ss = parts
        .get(2)
        .and_then(|p| p.trim().parse::<u32>().ok())
        .unwrap_or(0);
    if mm >= 60 || ss >= 60 {
        return None;
    }
    if is_pm && hh < 12 {
        hh += 12;
    } else if is_am && hh == 12 {
        hh = 0;
    }
    if hh >= 24 {
        return None;
    }
    Some(format!("{hh:02}:{mm:02}:{ss:02}"))
}

fn classify_imported_time(raw: &str) -> (String, Option<String>) {
    let t = raw.trim();
    if t.is_empty() {
        return ("UNKNOWN".to_string(), None);
    }
    let low = t.to_ascii_lowercase();
    if low.contains("sunrise") {
        return ("SUNRISE".to_string(), None);
    }
    if low.contains("noon") {
        return ("NOON".to_string(), None);
    }
    if low.contains("unknown") || low.contains("untimed") || t == "*" {
        return ("UNKNOWN".to_string(), None);
    }
    if let Some(hms) = normalize_time_to_24h(t) {
        ("EXACT".to_string(), Some(hms))
    } else {
        ("UNKNOWN".to_string(), None)
    }
}

fn find_time_in_text(text: &str) -> (String, Option<String>) {
    let toks = split_tokens_with_offsets(text);
    for (idx, (_, raw)) in toks.iter().enumerate() {
        let clean = raw.trim_matches(|c: char| !c.is_ascii_alphanumeric() && c != ':');
        if clean.contains(':') && clean.chars().any(|c| c.is_ascii_digit()) {
            let mut candidate = clean.to_string();
            if let Some((_, next)) = toks.get(idx + 1) {
                let nu = next
                    .trim_matches(|c: char| !c.is_alphabetic())
                    .to_ascii_uppercase();
                if nu == "AM" || nu == "PM" {
                    candidate.push(' ');
                    candidate.push_str(&nu);
                }
            }
            if let Some(hms) = normalize_time_to_24h(&candidate) {
                return ("EXACT".to_string(), Some(hms));
            }
        }
    }
    let low = text.to_ascii_lowercase();
    if low.contains("sunrise") {
        ("SUNRISE".to_string(), None)
    } else if low.contains("noon") {
        ("NOON".to_string(), None)
    } else {
        ("UNKNOWN".to_string(), None)
    }
}

fn parse_hhmm_to_hours(raw: &str) -> Option<f64> {
    let clean = normalize_time_to_24h(raw)?;
    let p: Vec<&str> = clean.split(':').collect();
    let h = p.first()?.parse::<f64>().ok()?;
    let m = p.get(1)?.parse::<f64>().ok()?;
    let s = p.get(2).and_then(|v| v.parse::<f64>().ok()).unwrap_or(0.0);
    Some(h + m / 60.0 + s / 3600.0)
}

fn resolve_city_coords(place: &str) -> (Option<f64>, Option<f64>) {
    let clean = place.trim();
    if clean.is_empty() {
        return (None, None);
    }
    if let Some(c) = search_cities(clean, 1).into_iter().next() {
        (Some(c.lat as f64), Some(c.lon as f64))
    } else {
        (None, None)
    }
}

fn lookup_tz_abbr_offset(abbr: &str) -> Option<f64> {
    match abbr.trim().to_ascii_uppercase().as_str() {
        "UTC" | "GMT" | "UT" | "WET" => Some(0.0),
        "BST" | "WEST" | "CET" | "IST_IR" => Some(1.0),
        "CEST" | "EET" | "SAST" => Some(2.0),
        "EEST" | "MSK" | "EAT" => Some(3.0),
        "IST" => Some(5.5),
        "JST" | "KST" => Some(9.0),
        "AEST" => Some(10.0),
        "EST" => Some(-5.0),
        "EDT" => Some(-4.0),
        "CST" => Some(-6.0),
        "CDT" => Some(-5.0),
        "MST" => Some(-7.0),
        "MDT" => Some(-6.0),
        "PST" => Some(-8.0),
        "PDT" => Some(-7.0),
        "AKST" => Some(-9.0),
        "HST" => Some(-10.0),
        _ => None,
    }
}

fn map_house_name_to_code(raw: &str) -> String {
    let s = raw.trim();
    if s.len() == 1 {
        return s.to_ascii_uppercase();
    }
    match s.to_ascii_lowercase().as_str() {
        x if x.contains("whole") => "W",
        x if x.contains("placid") => "P",
        x if x.contains("koch") => "K",
        x if x.contains("regiom") => "R",
        x if x.contains("campan") => "C",
        x if x.contains("porph") => "O",
        x if x.contains("alcab") => "B",
        x if x.contains("equal") => "E",
        x if x.contains("morin") => "M",
        _ => "W",
    }
    .to_string()
}

// ── Unit Tests ───────────────────────────────────────────────────────────────

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn malformed_input_does_not_panic() {
        // non-ASCII right after a bare key used to slice mid-codepoint
        let _ = parse_xml_attrs_tolerant("é x=\"1\" ü=\"é");
        let _ = parse_xml_attrs_tolerant("a=\"é");
        assert_eq!(parse_iso_like_ymd("-2147483648-01-01"), None);
        assert!(julian_jd_fallback(true, i32::MAX, Some(99), Some(99), None, None).is_none());
        // unclosed tags stay linear and finish
        let many = "<adb_entry a=\"1\">".repeat(20_000);
        assert_eq!(find_all_xml_elements(&many, "adb_entry").len(), 0);
        // percent sign at the very end
        assert_eq!(percent_decode("a%4"), "a%4");
        assert_eq!(percent_decode("a%41"), "aA");
    }

    #[test]
    fn strip_html_is_linear_and_correct() {
        let html = format!("<p>hi</p>{}<SCRIPT>x</SCRIPT>end", "<script>a</script>".repeat(20_000));
        let t = std::time::Instant::now();
        let out = strip_html_tags(&html);
        assert!(t.elapsed().as_secs() < 2);
        assert!(out.contains("hi") && out.contains("end") && !out.contains('a'));
    }

    #[test]
    fn import_file_limits_and_error_paths() {
        let d = std::env::temp_dir().join(format!("rival_{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        let p = d.join("big.csv");
        std::fs::File::create(&p).unwrap().set_len(MAX_IMPORT_BYTES + 1).unwrap();
        let e = parse_import_file(p.to_str().unwrap(), None).unwrap_err();
        assert!(e.contains("big.csv") && !e.contains(d.to_str().unwrap()));
        let e = parse_import_file(d.join("none.csv").to_str().unwrap(), None).unwrap_err();
        assert!(!e.contains(d.to_str().unwrap()));
        let _ = std::fs::remove_dir_all(&d);
    }
    use std::fs;
    use std::path::PathBuf;

    fn repo_file(rel: &str) -> PathBuf {
        PathBuf::from(concat!(env!("CARGO_MANIFEST_DIR"), "/../..")).join(rel)
    }

    /// `RE_charts/` is local-only sample data (`.gitignore`), so a fresh
    /// worktree or CI checkout has no corpus. These end-to-end corpus tests
    /// skip in that case; the format parsers themselves are still covered by
    /// the inline fixtures below.
    fn sample_dir() -> Option<PathBuf> {
        let dir = repo_file("RE_charts");
        if dir.is_dir() {
            Some(dir)
        } else {
            eprintln!(
                "SKIP: local RE_charts sample corpus not present at {}",
                dir.display()
            );
            None
        }
    }

    #[test]
    fn re_charts_janus_chd_parses_all_17_records_with_negated_west_lon_and_offsets() {
        let Some(dir) = sample_dir() else { return };
        let p = dir.join("00 recent charts.chd");
        let batch = parse_import_file(p.to_str().unwrap(), None).unwrap();
        assert_eq!(batch.format_detected, "chd_binary");
        assert_eq!(batch.total_records_seen, 17);
        assert_eq!(batch.entries.len(), 17);

        let r0 = &batch.entries[0];
        assert_eq!(r0.role, "event");
        // The local sample corpus holds private charts, so assert parser invariants
        // only rather than embedding a real subject's date/place/coordinates.
        assert!(r0.year >= 1900 && r0.year <= 2100);
        assert!(r0.month.is_some() && r0.day.is_some());
        // Janus stores west longitude positive; it must end up negative (east-positive).
        assert!(matches!(r0.lon, Some(lon) if lon < 0.0));
        assert!(matches!(r0.lat, Some(lat) if lat > 0.0));
        assert!(r0.utc_offset_hours.is_some());
        assert!(r0.jd_ut_override.is_some());

        // A second record must parse with the same west-negative longitude convention.
        let r1 = &batch.entries[1];
        assert_eq!(r1.role, "natal");
        assert!(matches!(r1.lon, Some(lon) if lon < 0.0));
        assert!(r1.utc_offset_hours.is_some());
    }

    #[test]
    fn re_charts_adb_xml_and_json_parse_all_30_with_exact_jd_and_quote_recovery() {
        let Some(dir) = sample_dir() else { return };
        let xml_p = dir.join("adb_export_sample.xml");
        let json_p = dir.join("adb_export_sample.json");

        let bx = parse_import_file(xml_p.to_str().unwrap(), None).unwrap();
        let bj = parse_import_file(json_p.to_str().unwrap(), None).unwrap();

        assert_eq!(bx.format_detected, "adb_xml");
        assert_eq!(bj.format_detected, "adb_json");
        assert_eq!(bx.entries.len(), 30);
        assert_eq!(bj.entries.len(), 30);

        for (x, j) in bx.entries.iter().zip(bj.entries.iter()) {
            assert_eq!(x.subject_name, j.subject_name);
            assert_eq!(x.year, j.year);
            assert_eq!(x.month, j.month);
            assert_eq!(x.day, j.day);
            assert!((x.jd_ut_override.unwrap() - j.jd_ut_override.unwrap()).abs() < 1e-6);
            assert_eq!(x.rodden_rating, j.rodden_rating);
            assert_eq!(x.event_charts.len(), j.event_charts.len());
        }

        // Verify Arryn Zech + Christian Zeller (had unescaped quotes in XML + 2 events including year-only 1898)
        let arryn = &bx.entries[0];
        assert_eq!(arryn.subject_name, "Arryn Zech");
        assert_eq!(arryn.rodden_rating.as_deref(), Some("C"));
        assert!((arryn.lat.unwrap() - (36.0 + 37.0 / 60.0)).abs() < 1e-4);
        assert!((arryn.lon.unwrap() + (6.0 + 21.0 / 60.0)).abs() < 1e-4);

        let zeller = &bx.entries[1];
        assert_eq!(zeller.subject_name, "Christian Zeller");
        assert_eq!(zeller.rodden_rating.as_deref(), Some("AA"));
        assert_eq!(zeller.event_charts.len(), 2);
        assert_eq!(zeller.event_charts[0].year, 1898);
        assert_eq!(zeller.event_charts[0].month, None); // iyear=1898 imonth=00
    }

    #[test]
    fn re_charts_qck_and_other_rival_formats_parse_and_commit_cleanly() {
        let qck_line = "Walter D. Pullen       NOV 19, 197111:01:00 AM PST+08:00122W19'55 47N36'22 Seattle, WA, USA          ";
        let bq = parse_import_text(qck_line, Some("pullen.qck"), Some("qck")).unwrap();
        assert_eq!(bq.format_detected, "qck");
        assert_eq!(bq.entries.len(), 1);
        let wp = &bq.entries[0];
        assert_eq!(wp.subject_name, "Walter D. Pullen");
        assert_eq!(wp.year, 1971);
        assert_eq!(wp.month, Some(11));
        assert_eq!(wp.day, Some(19));
        assert_eq!(wp.time_str.as_deref(), Some("11:01:00"));
        assert!((wp.utc_offset_hours.unwrap() + 8.0).abs() < 1e-6);
        assert!((wp.lon.unwrap() + (122.0 + 19.0 / 60.0 + 55.0 / 3600.0)).abs() < 1e-4);
        assert!((wp.lat.unwrap() - (47.0 + 36.0 / 60.0 + 22.0 / 3600.0)).abs() < 1e-4);

        // Single chart smart commit => opens directly without writing to Vault!
        let tmp = std::env::temp_dir().join(format!("parabola_rival_imp_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let cases_root = tmp.join("cases");
        fs::create_dir_all(&cases_root).unwrap();

        let single_rep =
            commit_import_batch_in_dir(&cases_root, &bq, "smart", None, None, false).unwrap();
        assert!(single_rep.opened_directly);
        assert_eq!(single_rep.imported_count, 0);
        assert!(list_cases_in_dir(&cases_root).is_empty());

        // AAF, Astrolog .as, ZET .zbs, Solar Fire, Astro-Seek URL, Deep Link, CSV, Unstructured HTML
        let aaf = "#A93:Lovelace,Ada,F,10.12.1815,13:00,London,UK\n#B93:2384318.041667,51n30,0w07,0\n#COM:First programmer";
        assert_eq!(parse_import_text(aaf, None, None).unwrap().entries.len(), 1);

        let as_src =
            "-qb 12 10 1815 13:00 0 0:00 0:08W 51:30N\n-zi \"Ada Lovelace\" \"London, UK\"";
        let bas = parse_import_text(as_src, None, None).unwrap();
        assert_eq!(bas.format_detected, "astrolog_as");
        assert_eq!(bas.entries[0].subject_name, "Ada Lovelace");

        let zet = "Kepler; 27.12.1571; 14:30; +00:35; Weil der Stadt; 48n45; 8e52; M; Astrologer";
        assert_eq!(parse_import_text(zet, None, None).unwrap().entries.len(), 1);

        let sf = "Name: Carl Jung\nDate: Jul 26, 1875\nTime: 7:29 PM\nZone: +01:00\nPlace: Kesswil, Switzerland\n";
        assert_eq!(parse_import_text(sf, None, None).unwrap().entries.len(), 1);

        let aseek = "https://horoscopes.astro-seek.com/calculate-birth-chart-horoscope-online/?narozeni_rok=1815&narozeni_mesic=12&narozeni_den=10&narozeni_hodina=13&narozeni_minuta=0&narozeni_sirka_stupne=51&narozeni_sirka_minuty=30&narozeni_sirka_smer=0&narozeni_delka_stupne=0&narozeni_delka_minuty=7&narozeni_delka_smer=1&narozeni_city=London&name=Ada+Lovelace";
        let baseek = parse_import_text(aseek, None, None).unwrap();
        assert_eq!(baseek.format_detected, "astro_urls");
        assert_eq!(baseek.entries[0].year, 1815);

        let dlink = "parabola://v1/cast?name=Hypatia&date=2001-05-09&time=14:20&location=Alexandria%2C%20Egypt&offset=%2B02%3A00";
        let bdl = parse_import_text(dlink, None, None).unwrap();
        assert_eq!(bdl.format_detected, "parabola_deeplink");
        assert_eq!(bdl.entries[0].subject_name, "Hypatia");

        let html = "<html><body><p>Ada Lovelace born December 10, 1815 1:00 PM in London</p><p>Marie Curie born November 7, 1867 12:00 PM in Warsaw</p></body></html>";
        let bhtml = extract_charts_from_unstructured_text(html, "wiki.html");
        assert_eq!(bhtml.entries.len(), 2);

        // Multi-chart smart commit -> creates Import Inbox case with both charts!
        let inbox_rep =
            commit_import_batch_in_dir(&cases_root, &bhtml, "smart", None, None, false).unwrap();
        assert!(!inbox_rep.opened_directly);
        assert_eq!(inbox_rep.imported_count, 2);
        assert!(inbox_rep.inbox_case_id.is_some());

        // .jhd Jagannatha Hora import preserves Vedic / Sidereal Lahiri received_settings
        let jhd_raw =
            "8\n15\n1947\n0.000000\n-5.300000\n-77.120000\n28.360000\n0\nNew Delhi\nIndia\n";
        let bjhd = parse_import_text(jhd_raw, Some("india_1947.jhd"), Some("jhd")).unwrap();
        assert_eq!(bjhd.format_detected, "jhd");
        assert_eq!(bjhd.entries.len(), 1);
        let jhd_input = bjhd.entries[0].to_case_chart_input();
        assert_eq!(jhd_input.sidereal_ayanamsa, Some(1));
        assert_eq!(jhd_input.prefer_user_defaults, Some(false));
        assert_eq!(
            jhd_input.settings_source_label.as_deref(),
            Some("Imported (.jhd / JHora)")
        );
        let rs = jhd_input
            .received_settings
            .expect("jhd must preserve received_settings");
        assert_eq!(rs.zodiac_mode, "sidereal");
        assert_eq!(rs.chart_style, "vedic_north");

        let _ = fs::remove_dir_all(&tmp);
    }
}
