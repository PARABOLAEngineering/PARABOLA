//! Phone ↔ watch protocol, `parabola-watch-v1` (docs/WATCH_INTEGRATIONS.md).
//!
//! One place defines what a watch sees (a [`WatchSnapshot`]: a 24 h timeline of
//! glanceable rows plus the chart it follows) and what a watch may ask for (a
//! [`WatchCommand`]). Android, iOS and both watch apps only encode or decode
//! this JSON; the transport (Wearable Data Layer, WatchConnectivity, a fake in
//! tests) is not this module's concern. Shared fixtures live in
//! `tests/fixtures/watch/` and are checked from Rust, Kotlin and Swift.
//!
//! Compatibility: readers ignore unknown fields and unknown row ids, and treat
//! an unknown command as `Unknown`. Adding fields or rows keeps `-v1`; a change
//! that old readers would misread needs `-v2`.

use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};

use chrono::Utc;
use serde::{Deserialize, Serialize};

use crate::cases::{get_case_in_dir, list_cases_in_dir};
use crate::vault_crypto::get_vault_security_status_in_root;
use crate::widgets::{WidgetConfig, compute_widget_timeline_in_root};

pub const WATCH_SCHEMA_VERSION: &str = "parabola-watch-v1";

/// Widget slots a watch shows, in display order. Row ids are the core's slot ids.
pub const WATCH_SLOTS: [&str; 6] = [
    "moon_pos",
    "moon_phase",
    "planetary_hour",
    "next_lunation",
    "tightest_transit",
    "retrograde_list",
];

/// Most charts offered in the watch's "follow" list (a watch list must stay short).
const MAX_CHART_CHOICES: usize = 24;
const SKY_URI: &str = "parabola://v1/open?feature=here_and_now";

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WatchChartRef {
    pub case_id: String,
    pub chart_id: String,
    /// Shown on the watch; a person's name, so it is omitted while the vault is locked.
    pub label: String,
    /// Deep link that opens this chart in the phone app.
    pub open_uri: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WatchEntry {
    /// UTC instant this entry takes effect, `YYYY-MM-DDTHH:MM:SSZ`.
    pub t: String,
    /// Slot id -> `[value, detail]`, the core's widget strings.
    #[serde(default)]
    pub rows: BTreeMap<String, [String; 2]>,
}

/// A rendered picture for surfaces that can show one (a chart wheel, say).
/// Renderer-agnostic; watches that do not know a key ignore it.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WatchImage {
    pub mime: String,
    pub width: u32,
    pub height: u32,
    pub base64: String,
    /// What a screen reader says for the picture.
    #[serde(default)]
    pub description: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WatchSnapshot {
    pub schema_version: String,
    pub generated_at_utc: String,
    /// `ok` (a chart is followed), `no_chart` (sky only), or `vault_locked`
    /// (sky only, and no names or chart data at all).
    pub chart_state: String,
    #[serde(default)]
    pub chart: Option<WatchChartRef>,
    /// Charts the watch may switch to; empty while the vault is locked.
    #[serde(default)]
    pub charts: Vec<WatchChartRef>,
    pub sky_uri: String,
    #[serde(default)]
    pub entries: Vec<WatchEntry>,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub images: BTreeMap<String, WatchImage>,
}

/// What a watch can ask the phone to do. JSON: `{"v":1,"cmd":"follow","caseId":…,"chartId":…}`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "cmd", rename_all = "snake_case")]
pub enum WatchCommand {
    /// Recompute and resend the snapshot.
    Refresh,
    /// Open the live sky (no ids) or a chart in the phone app.
    Open {
        #[serde(default, rename = "caseId", skip_serializing_if = "Option::is_none")]
        case_id: Option<String>,
    },
    /// Follow this chart for transits from now on; an empty `caseId` returns to the default (yourself).
    Follow {
        #[serde(rename = "caseId")]
        case_id: String,
        #[serde(default, rename = "chartId", skip_serializing_if = "Option::is_none")]
        chart_id: Option<String>,
    },
    #[serde(other)]
    Unknown,
}

/// What the phone app should do after a command: `resync`, `open` (with `deepLink`), or `ignored`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WatchCommandOutcome {
    pub action: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub deep_link: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reason: Option<String>,
}

pub fn parse_watch_snapshot(json: &str) -> Result<WatchSnapshot, String> {
    let snap: WatchSnapshot = serde_json::from_str(json).map_err(|e| format!("Bad watch snapshot: {e}"))?;
    if snap.schema_version != WATCH_SCHEMA_VERSION {
        return Err(format!("Unsupported watch schema '{}'", snap.schema_version));
    }
    Ok(snap)
}

/// Unreadable or unknown commands become [`WatchCommand::Unknown`]: a watch can never crash the phone.
pub fn parse_watch_command(json: &str) -> WatchCommand {
    serde_json::from_str(json).unwrap_or(WatchCommand::Unknown)
}

pub fn encode_watch_command(cmd: &WatchCommand) -> String {
    let mut v = serde_json::to_value(cmd).unwrap_or_default();
    if let Some(o) = v.as_object_mut() {
        o.insert("v".into(), 1.into());
    }
    v.to_string()
}

fn follow_file(vault_root: &Path) -> PathBuf {
    vault_root.join("widgets").join("watch_follow.json")
}

#[derive(Debug, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct FollowPref {
    case_id: String,
    #[serde(default)]
    chart_id: Option<String>,
}

fn chart_uri(case_id: &str) -> String {
    format!("parabola://v1/open?case={}", url_encode(case_id))
}

fn url_encode(s: &str) -> String {
    s.bytes()
        .map(|b| match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => (b as char).to_string(),
            _ => format!("%{b:02X}"),
        })
        .collect()
}

/// Person charts the watch may follow, yourself first. Locked cases are skipped.
fn chart_choices(vault_root: &Path) -> Vec<(WatchChartRef, bool)> {
    let cases_dir = vault_root.join("cases");
    let sec = get_vault_security_status_in_root(vault_root);
    let mut out = Vec::new();
    for s in list_cases_in_dir(&cases_dir) {
        if matches!(s.category.as_str(), "event" | "mundane" | "historical" | "election") {
            continue;
        }
        let locked = sec.protected_items.iter().any(|it| it.scope_kind == "case" && it.case_id == s.id && !it.unlocked);
        if locked {
            continue;
        }
        let Some(case) = get_case_in_dir(&cases_dir, &s.id) else { continue };
        for ch in &case.charts {
            // A chart linked from another case is listed under its home case.
            if ch.role != "natal" || ch.linked_from_case_id.is_some() {
                continue;
            }
            let label = if ch.label.trim().is_empty() || ch.label == "Birth" || ch.label == "Natal" {
                case.title.trim().to_string()
            } else {
                ch.label.trim().to_string()
            };
            out.push((
                WatchChartRef {
                    case_id: case.id.clone(),
                    chart_id: ch.id.clone(),
                    label,
                    open_uri: chart_uri(&case.id),
                },
                ch.subject_designation == "self",
            ));
        }
    }
    out.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.label.to_lowercase().cmp(&b.0.label.to_lowercase())));
    out
}

/// The snapshot for the chart the watch follows (default: the chart marked as yourself).
pub fn compute_watch_snapshot_in_root(vault_root: &Path, start_jd_ut: Option<f64>) -> Result<WatchSnapshot, String> {
    let sec = get_vault_security_status_in_root(vault_root);
    let vault_locked = sec.vault_encrypted && !sec.unlocked;
    let choices = if vault_locked { Vec::new() } else { chart_choices(vault_root) };
    let follow: Option<FollowPref> = fs::read_to_string(follow_file(vault_root))
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok())
        .filter(|f: &FollowPref| !f.case_id.is_empty());
    let followed = match &follow {
        Some(f) => choices
            .iter()
            .find(|(c, _)| c.case_id == f.case_id && f.chart_id.as_ref().is_none_or(|id| *id == c.chart_id))
            .map(|(c, _)| c.clone()),
        None => choices.iter().find(|(_, is_self)| *is_self).map(|(c, _)| c.clone()),
    };
    // A followed case that is locked on its own is missing from the choices: treat as locked.
    let case_locked = follow.is_some() && followed.is_none() && !vault_locked && {
        let id = &follow.as_ref().unwrap().case_id;
        sec.protected_items.iter().any(|it| it.scope_kind == "case" && it.case_id == *id && !it.unlocked)
    };
    let chart_state = if vault_locked || case_locked {
        "vault_locked"
    } else if followed.is_some() {
        "ok"
    } else {
        "no_chart"
    };

    let mut cfg = WidgetConfig::from_preset("planetary_hour_sect").ok_or("planetary_hour_sect preset missing")?;
    cfg.id = "watch".into();
    cfg.preset_id = "watch".into();
    cfg.title = "PARABOLA".into();
    cfg.mode = "modular_slots".into();
    cfg.slots = WATCH_SLOTS.iter().map(|s| s.to_string()).collect();
    cfg.privacy_mode = if chart_state == "ok" { "sky_only_when_locked".into() } else { "sky_only".into() };
    if chart_state == "ok" {
        let c = followed.as_ref().unwrap();
        cfg.case_id = Some(c.case_id.clone());
        cfg.chart_id = Some(c.chart_id.clone());
    }
    let bundle = compute_widget_timeline_in_root(vault_root, &cfg, start_jd_ut, 24)?;
    let entries = bundle
        .entries
        .iter()
        .map(|e| WatchEntry {
            t: e.evaluated_utc.clone(),
            rows: e
                .rows
                .iter()
                // Personal rows only when a chart is followed and readable.
                .filter(|r| chart_state == "ok" || r.id != "tightest_transit")
                .map(|r| (r.id.clone(), [r.value.clone(), r.detail.clone()]))
                .collect(),
        })
        .collect();
    let images = chart_wheel_image(vault_root, start_jd_ut, if chart_state == "ok" { followed.as_ref() } else { None });
    Ok(WatchSnapshot {
        schema_version: WATCH_SCHEMA_VERSION.into(),
        generated_at_utc: format!("{}Z", Utc::now().format("%Y-%m-%dT%H:%M:%S")),
        chart_state: chart_state.into(),
        chart: if chart_state == "ok" { followed } else { None },
        charts: choices.into_iter().take(MAX_CHART_CHOICES).map(|(c, _)| c).collect(),
        sky_uri: SKY_URI.into(),
        entries,
        images,
    })
}

/// Size of the `chart_wheel` picture: big enough for a 1.4–1.9" round face, small enough for
/// the Wearable Data Layer / WatchConnectivity payload (about 15 KB).
const WATCH_WHEEL_PX: u32 = 200;

/// `images["chart_wheel"]`: the followed chart with transits, or the sky now. Watches are dark.
fn chart_wheel_image(vault_root: &Path, jd_ut: Option<f64>, followed: Option<&WatchChartRef>) -> BTreeMap<String, WatchImage> {
    let req = crate::widget_wheel::ChartWheelRequest {
        case_id: followed.map(|c| c.case_id.clone()),
        chart_id: followed.map(|c| c.chart_id.clone()),
        now_sky: followed.is_none(),
        transits: followed.is_some(),
        jd_ut,
        size: WATCH_WHEEL_PX,
        theme: Some("cupertino_dark".into()),
        aspects: false,
        ..Default::default()
    };
    match crate::widget_wheel::render_chart_wheel_in_root(vault_root, &req) {
        Ok(f) => BTreeMap::from([(
            "chart_wheel".to_string(),
            WatchImage {
                mime: "image/png".into(),
                width: f.size,
                height: f.size,
                base64: f.png_base64,
                description: f.summary,
            },
        )]),
        Err(_) => BTreeMap::new(),
    }
}

/// Applies a command on the phone. `follow` is persisted here; the app performs `resync` and `open`.
pub fn apply_watch_command_in_root(vault_root: &Path, json: &str) -> WatchCommandOutcome {
    let ignored = |reason: &str| WatchCommandOutcome {
        action: "ignored".into(),
        deep_link: None,
        reason: Some(reason.into()),
    };
    match parse_watch_command(json) {
        WatchCommand::Refresh => WatchCommandOutcome { action: "resync".into(), deep_link: None, reason: None },
        WatchCommand::Open { case_id: None } => {
            WatchCommandOutcome { action: "open".into(), deep_link: Some(SKY_URI.into()), reason: None }
        }
        WatchCommand::Open { case_id: Some(id) } => {
            if get_case_in_dir(&vault_root.join("cases"), &id).is_none() {
                return ignored("unknown case");
            }
            WatchCommandOutcome { action: "open".into(), deep_link: Some(chart_uri(&id)), reason: None }
        }
        WatchCommand::Follow { case_id, chart_id } => {
            if !case_id.is_empty()
                && !chart_choices(vault_root)
                    .iter()
                    .any(|(c, _)| c.case_id == case_id && chart_id.as_ref().is_none_or(|id| *id == c.chart_id))
            {
                return ignored("chart not available");
            }
            let path = follow_file(vault_root);
            let pref = FollowPref { case_id, chart_id };
            let saved = fs::create_dir_all(path.parent().unwrap_or(vault_root))
                .and_then(|_| fs::write(&path, serde_json::to_string(&pref).unwrap_or_default()));
            match saved {
                Ok(()) => WatchCommandOutcome { action: "resync".into(), deep_link: None, reason: None },
                Err(e) => ignored(&format!("could not save: {e}")),
            }
        }
        WatchCommand::Unknown => ignored("unknown command"),
    }
}

pub fn compute_watch_snapshot(start_jd_ut: Option<f64>) -> Result<WatchSnapshot, String> {
    compute_watch_snapshot_in_root(&crate::ui_theme::resolve_vault_root_dir(), start_jd_ut)
}

pub fn apply_watch_command(json: &str) -> WatchCommandOutcome {
    apply_watch_command_in_root(&crate::ui_theme::resolve_vault_root_dir(), json)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cases::{CaseChartInput, create_case_in_dir, upsert_case_chart_in_dir};
    use crate::vault_crypto::{enable_vault_encryption_in_root, lock_vault_in_root};

    fn fixture(name: &str) -> String {
        fs::read_to_string(Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/watch").join(name)).unwrap()
    }

    struct Tmp(PathBuf);
    impl Tmp {
        fn new(tag: &str) -> Self {
            let p = std::env::temp_dir().join(format!("parabola_watch_test_{tag}_{}", std::process::id()));
            let _ = fs::remove_dir_all(&p);
            fs::create_dir_all(&p).unwrap();
            Self(p)
        }
    }
    impl Drop for Tmp {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    fn add_person(root: &Path, title: &str, designation: &str) -> String {
        let cases = root.join("cases");
        let c = create_case_in_dir(&cases, title.into(), "person", "", vec![], None, None).unwrap();
        upsert_case_chart_in_dir(
            &cases,
            &c.id,
            CaseChartInput {
                id: Some("natal_1".into()),
                label: "Birth".into(),
                role: "natal".into(),
                year: 1990,
                month: Some(4),
                day: Some(18),
                time_type: "EXACT".into(),
                time_str: Some("12:00".into()),
                location_name: Some("New York, US".into()),
                timezone: Some("America/New_York".into()),
                lat: Some(40.71),
                lon: Some(-74.0),
                hsys: "P".into(),
                jd_ut_override: Some(2448000.5),
                subject_designation: Some(designation.into()),
                ..CaseChartInput::default()
            },
        )
        .unwrap();
        c.id
    }

    #[test]
    fn fixture_snapshot_decodes_tolerantly_and_round_trips() {
        let snap = parse_watch_snapshot(&fixture("snapshot_v1.json")).unwrap();
        assert_eq!(snap.chart_state, "ok");
        assert_eq!(snap.entries.len(), 2);
        assert_eq!(snap.entries[0].rows["planetary_hour"][0], "Venus Hr · Moon Day");
        // The fixture carries a field and a row no reader knows yet; both are tolerated.
        assert!(snap.entries[0].rows.contains_key("future_row"));
        let again = parse_watch_snapshot(&serde_json::to_string(&snap).unwrap()).unwrap();
        assert_eq!(again, snap);
        assert!(parse_watch_snapshot(&fixture("snapshot_v1.json").replace("-v1", "-v9")).is_err());
    }

    #[test]
    fn fixture_commands_decode_and_encode_identically() {
        let all: Vec<serde_json::Value> = serde_json::from_str(&fixture("commands_v1.json")).unwrap();
        let want = [
            WatchCommand::Refresh,
            WatchCommand::Open { case_id: None },
            WatchCommand::Open { case_id: Some("case_123".into()) },
            WatchCommand::Follow { case_id: "case_123".into(), chart_id: Some("natal_1".into()) },
            WatchCommand::Follow { case_id: String::new(), chart_id: None },
            WatchCommand::Unknown,
        ];
        assert_eq!(all.len(), want.len());
        for (json, cmd) in all.iter().zip(want.iter()) {
            assert_eq!(&parse_watch_command(&json.to_string()), cmd, "{json}");
            if *cmd != WatchCommand::Unknown {
                let encoded: serde_json::Value = serde_json::from_str(&encode_watch_command(cmd)).unwrap();
                assert_eq!(&encoded, json);
            }
        }
        assert_eq!(parse_watch_command("not json"), WatchCommand::Unknown);
    }

    #[test]
    fn snapshot_states_follow_and_privacy() {
        let tmp = Tmp::new("states");
        // No charts at all: sky only.
        let s = compute_watch_snapshot_in_root(&tmp.0, Some(2461206.75)).unwrap();
        assert_eq!(s.chart_state, "no_chart");
        assert!(s.entries.iter().all(|e| !e.rows.contains_key("tightest_transit")));
        assert!(s.entries[0].rows.contains_key("moon_pos"));

        // Yourself is followed by default; another chart can be followed by command.
        let me = add_person(&tmp.0, "Me", "self");
        let friend = add_person(&tmp.0, "Ana", "personal");
        let s = compute_watch_snapshot_in_root(&tmp.0, Some(2461206.75)).unwrap();
        assert_eq!(s.chart_state, "ok");
        assert_eq!(s.chart.as_ref().unwrap().case_id, me);
        assert_eq!(s.charts.len(), 2);
        assert!(s.entries[0].rows.contains_key("tightest_transit"));

        let out = apply_watch_command_in_root(&tmp.0, &format!(r#"{{"v":1,"cmd":"follow","caseId":"{friend}"}}"#));
        assert_eq!(out.action, "resync");
        let s = compute_watch_snapshot_in_root(&tmp.0, Some(2461206.75)).unwrap();
        assert_eq!(s.chart.as_ref().unwrap().case_id, friend);
        let wheel = &s.images["chart_wheel"];
        assert_eq!((wheel.width, wheel.mime.as_str()), (WATCH_WHEEL_PX, "image/png"));
        assert!(wheel.base64.len() > 1000);
        assert!(wheel.description.starts_with("Natal chart of Ana with transits"), "{}", wheel.description);
        assert_eq!(apply_watch_command_in_root(&tmp.0, r#"{"cmd":"follow","caseId":"nope"}"#).action, "ignored");
        let open = apply_watch_command_in_root(&tmp.0, &format!(r#"{{"cmd":"open","caseId":"{friend}"}}"#));
        assert_eq!(open.deep_link.unwrap(), chart_uri(&friend));
        assert_eq!(apply_watch_command_in_root(&tmp.0, r#"{"cmd":"refresh"}"#).action, "resync");

        // Locked vault: no names, no charts, no transits.
        enable_vault_encryption_in_root(&tmp.0, Some("correct horse battery staple"), None, None, Some(true), Some(15))
            .unwrap();
        let _ = lock_vault_in_root(&tmp.0);
        let s = compute_watch_snapshot_in_root(&tmp.0, Some(2461206.75)).unwrap();
        assert_eq!(s.chart_state, "vault_locked");
        assert!(s.images["chart_wheel"].description.starts_with("Sky now"));
        assert!(s.chart.is_none() && s.charts.is_empty());
        let json = serde_json::to_string(&s).unwrap();
        assert!(!json.contains("Ana") && !json.contains(&friend) && !json.contains("tightest_transit"), "{json}");
    }
}
