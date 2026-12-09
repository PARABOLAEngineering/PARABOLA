//! Saved PARABOLA PowerGlove results (`.pcalc.json`): the data the vault stores and exports.

use std::collections::BTreeMap;

use laminar_one::sidereal::SiderealConfig;
use serde::{Deserialize, Serialize};

pub const SCRIPT_RESULT_FORMAT: &str = "parabola-calc-v1";
pub const SCRIPT_LANGUAGE_VERSION: &str = "powerglove-v1";
pub const DEFAULT_MAX_STEPS: usize = 250_000;
pub const HARD_MAX_STEPS: usize = 1_000_000;
pub const DEFAULT_MAX_HITS: usize = 500;
pub const HARD_MAX_HITS: usize = 5_000;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScriptConfig {
    pub zodiac: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sidereal_ayanamsa: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sidereal_config: Option<SiderealConfig>,
    pub houses: String,
    pub location_name: String,
    pub lat: f64,
    pub lon: f64,
    pub max_steps: usize,
    pub max_hits: usize,
}

impl Default for ScriptConfig {
    fn default() -> Self {
        Self {
            zodiac: "tropical".to_string(),
            sidereal_ayanamsa: None,
            sidereal_config: None,
            houses: "W".to_string(),
            location_name: "Greenwich, UK".to_string(),
            lat: 51.4769,
            lon: 0.0,
            max_steps: DEFAULT_MAX_STEPS,
            max_hits: DEFAULT_MAX_HITS,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScriptChartSummary {
    pub alias: String,
    pub source_label: String,
    pub jd_ut: f64,
    pub utc_label: String,
    pub location_name: String,
    pub lat: f64,
    pub lon: f64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub asc_deg: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub mc_deg: Option<f64>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScriptResultRow {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub peak_jd_ut: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub peak_utc: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub start_utc: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub end_utc: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub duration_days: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub tightest_orb_deg: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub label: Option<String>,
    #[serde(default)]
    pub cells: BTreeMap<String, serde_json::Value>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScriptOutputSection {
    pub kind: String, // "scan_hits" | "sample_series" | "chart_comparison" | "intent_output"
    pub heading: String,
    #[serde(default)]
    pub columns: Vec<String>,
    #[serde(default)]
    pub rows: Vec<ScriptResultRow>,
    #[serde(default)]
    pub stats: BTreeMap<String, serde_json::Value>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub raw_json: Option<serde_json::Value>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScriptExecutionResult {
    pub format: String,
    pub language_version: String,
    pub title: String,
    pub script_source: String,
    pub executed_utc: String,
    pub duration_ms: u64,
    pub steps_evaluated: usize,
    pub hit_count: usize,
    pub summary: String,
    pub config: ScriptConfig,
    #[serde(default)]
    pub charts: Vec<ScriptChartSummary>,
    #[serde(default)]
    pub sections: Vec<ScriptOutputSection>,
    #[serde(default)]
    pub warnings: Vec<String>,
}

pub fn script_result_to_csv(res: &ScriptExecutionResult) -> String {
    let mut lines = Vec::new();
    for sec in &res.sections {
        if !lines.is_empty() {
            lines.push(String::new());
        }
        lines.push(format!("# Section: {}", sec.heading));
        let mut all_cols = vec![
            "label".to_string(),
            "peak_utc".to_string(),
            "peak_jd_ut".to_string(),
            "start_utc".to_string(),
            "end_utc".to_string(),
            "duration_days".to_string(),
            "tightest_orb_deg".to_string(),
        ];
        for c in &sec.columns {
            if !all_cols.contains(c) {
                all_cols.push(c.clone());
            }
        }
        lines.push(
            all_cols
                .iter()
                .map(|c| csv_escape(c))
                .collect::<Vec<_>>()
                .join(","),
        );
        for row in &sec.rows {
            let mut vals = Vec::with_capacity(all_cols.len());
            for c in &all_cols {
                let s = match c.as_str() {
                    "label" => row.label.clone().unwrap_or_default(),
                    "peak_utc" => row.peak_utc.clone().unwrap_or_default(),
                    "peak_jd_ut" => row
                        .peak_jd_ut
                        .map(|j| format!("{j:.6}"))
                        .unwrap_or_default(),
                    "start_utc" => row.start_utc.clone().unwrap_or_default(),
                    "end_utc" => row.end_utc.clone().unwrap_or_default(),
                    "duration_days" => row
                        .duration_days
                        .map(|d| format!("{d:.2}"))
                        .unwrap_or_default(),
                    "tightest_orb_deg" => row
                        .tightest_orb_deg
                        .map(|o| format!("{o:.4}"))
                        .unwrap_or_default(),
                    other => row
                        .cells
                        .get(other)
                        .map(|v| match v {
                            serde_json::Value::String(s) => s.clone(),
                            serde_json::Value::Null => String::new(),
                            other => other.to_string(),
                        })
                        .unwrap_or_default(),
                };
                vals.push(csv_escape(&s));
            }
            lines.push(vals.join(","));
        }
    }
    lines.join("\n")
}

fn csv_escape(s: &str) -> String {
    if s.contains(',') || s.contains('"') || s.contains('\n') {
        format!("\"{}\"", s.replace('"', "\"\""))
    } else {
        s.to_string()
    }
}
