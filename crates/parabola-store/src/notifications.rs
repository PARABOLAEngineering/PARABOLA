//! Cross-Platform Notification Bus (`notification_bus.json` + `notification_state.json`).
//!
//! Automatically monitors the investigator's own chart(s) in advance unless opted out,
//! and monitors other charts (personal subjects, friends/family, or `"client"` charts)
//! only when explicitly opted in. Generates personal actionable guidance vs practitioner
//! client check-in prompts across lunations, eclipses, lifecycle returns, major transits,
//! Zodiacal Releasing shifts, planetary stations, and custom pattern watches.

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::os::raw::c_char;
use std::path::Path;

use chrono::{DateTime, Duration as ChronoDuration, NaiveDate, Timelike, Utc};
use laminar_one::bindings::{
    SE_CHIRON, SE_GREG_CAL, SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PLUTO,
    SE_SATURN, SE_SUN, SE_TRUE_NODE, SE_URANUS, SE_VENUS, SEFLG_SIDEREAL, SEFLG_SPEED,
    SEFLG_SWIEPH, swe_calc_ut, swe_revjul, swe_set_sid_mode,
};
use laminar_one::sidereal::{ScopedStateGuard, SiderealConfig, calculate_planets_sidereal};
use serde::{Deserialize, Serialize};

use crate::analysis::{
    compute_full_chart_analysis_with_sidereal, lot_from_index,
    zr_periods_for_chart_lot_with_sidereal,
};
use crate::cases::{
    CaseChartRecord, InvestigationCase, get_case_in_dir, list_cases_in_dir,
    normalize_subject_designation, update_chart_metadata_in_dir,
};
use crate::lots::normalize_deg;
use crate::lunations::{EphemerisConfig, LunationKind, ScanOptions, scan_lunations};
use crate::ops::ZodiacCalculation;
use crate::patterns::{current_utc_jd, evaluate_pattern_alerts_in_dir};
use crate::ui_theme::{InvestigatorProfile, get_ui_preferences_in_root, resolve_vault_root_dir};
use crate::vault_crypto::{read_vault_file_bytes, write_vault_file_bytes};
use crate::vedic::varga::{VargaDivision, compute_varga_position};
use crate::vedic::varga_transits::{
    DEFAULT_VARGA_INGRESS_BODIES, find_varga_ingress_events, house_from_varga_lagna,
};
use crate::zodiac::Sign;

pub const NOTIFICATION_PREFS_FILENAME: &str = "notification_bus.json";
pub const NOTIFICATION_STATE_FILENAME: &str = "notification_state.json";
const STARGAZING_LINK: &str = "parabola://v1/stargazing";

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NotificationCategorySettings {
    #[serde(default = "default_true")]
    pub lunations: bool,
    #[serde(default = "default_true")]
    pub eclipses: bool,
    #[serde(default = "default_true")]
    pub major_transits: bool,
    #[serde(default = "default_true")]
    pub lifecycle_returns: bool,
    #[serde(default = "default_true")]
    pub zr_shifts: bool,
    #[serde(default = "default_true")]
    pub dasha_shifts: bool,
    #[serde(default = "default_true")]
    pub stations: bool,
    #[serde(default = "default_true")]
    pub custom_watches: bool,
    /// Custom-election reminders created from the Electional Lab or CLI.
    #[serde(default = "default_true")]
    pub elections: bool,
    /// Planting-by-the-signs reminders for the jobs in `almanac_jobs`. Off until asked for.
    #[serde(default)]
    pub almanac: bool,
    /// Stargazing at the saved place; each stays off until switched on. Events the user
    /// taps "Alert me" on are delivered regardless.
    #[serde(default)]
    pub planet_parades: bool,
    #[serde(default)]
    pub meteor_showers: bool,
    #[serde(default)]
    pub milky_way: bool,
    #[serde(default)]
    pub dark_weekends: bool,
    #[serde(default)]
    pub local_eclipses: bool,
    /// Transits into the varga lagna / 7th (D9) and 10th (D10) signs. Modern
    /// divisional practice, off until switched on — see
    /// `kb://transits/transits-to-varga-charts`.
    #[serde(default)]
    pub varga_ingresses: bool,
}

impl Default for NotificationCategorySettings {
    fn default() -> Self {
        Self {
            lunations: true,
            eclipses: true,
            major_transits: true,
            lifecycle_returns: true,
            zr_shifts: true,
            dasha_shifts: true,
            stations: true,
            custom_watches: true,
            elections: true,
            almanac: false,
            planet_parades: false,
            meteor_showers: false,
            milky_way: false,
            dark_weekends: false,
            local_eclipses: false,
            varga_ingresses: false,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartNotificationOverride {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub enabled: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub lead_days: Option<u32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub categories_override: Option<Vec<String>>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NotificationPreferences {
    #[serde(default = "default_true")]
    pub enabled: bool,
    #[serde(default = "default_true")]
    pub investigator_alerts_enabled: bool,
    #[serde(default = "default_lead_days")]
    pub default_lead_days: u32,
    #[serde(default = "default_horizon_days")]
    pub horizon_days: u32,
    #[serde(default = "default_check_interval")]
    pub check_interval_minutes: u32,
    #[serde(default)]
    pub categories: NotificationCategorySettings,
    #[serde(default = "default_zr_lots")]
    pub zr_lots: Vec<u8>,
    #[serde(default = "default_zr_min_level")]
    pub zr_min_level: u8,
    #[serde(default = "default_dasha_system")]
    pub dasha_system: String,
    #[serde(default = "default_dasha_min_level")]
    pub dasha_min_level: u8,
    #[serde(default = "default_dasha_year_basis")]
    pub dasha_year_basis: String,
    #[serde(default)]
    pub quiet_hours_enabled: bool,
    #[serde(default = "default_quiet_start")]
    pub quiet_start_hour: u8,
    #[serde(default = "default_quiet_end")]
    pub quiet_end_hour: u8,
    #[serde(default)]
    pub per_chart_overrides: BTreeMap<String, ChartNotificationOverride>,
    /// Extra natal points outer-planet transit alerts watch besides Sun, Moon,
    /// Venus, Mars and the angles: any point, midpoints included (the name
    /// predates that and stays for stored preferences).
    #[serde(default)]
    pub midpoint_targets: Vec<i32>,
    /// Almanac jobs (`almanac::JOBS`) to be reminded of the evening before their next good day.
    #[serde(default)]
    pub almanac_jobs: Vec<String>,
    /// Sidereal ayanamsa code for the almanac's Moon signs; `None` is tropical, as most almanacs.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub almanac_sidereal_ayanamsa: Option<i32>,
}

use crate::serde_defaults::default_true;

/// Natal points outer-planet transit alerts always watch; users add more.
const BASE_TRANSIT_TARGETS: &[i32] = &[
    SE_SUN as i32,
    SE_MOON as i32,
    SE_VENUS as i32,
    SE_MARS as i32,
];
/// Angles that outer-planet transit alerts watch when the birth time is known.
const NATAL_ANGLE_TARGETS: &[i32] = &[
    crate::points::ASC_ID,
    crate::points::MC_ID,
    crate::points::VERTEX_ID,
];

crate::define_serde_defaults! {
    default_lead_days: u32 = 7;
    default_horizon_days: u32 = 30;
    default_check_interval: u32 = 60;
    default_zr_lots: Vec<u8> = vec![0, 1];
    default_zr_min_level: u8 = 2;
    default_dasha_system: String = "vimshottari".to_string();
    default_dasha_min_level: u8 = 2;
    default_dasha_year_basis: String = "tropical_365_2422".to_string();
    default_quiet_start: u8 = 22;
    default_quiet_end: u8 = 8;
}

impl Default for NotificationPreferences {
    fn default() -> Self {
        Self {
            enabled: true,
            investigator_alerts_enabled: true,
            default_lead_days: default_lead_days(),
            horizon_days: default_horizon_days(),
            check_interval_minutes: default_check_interval(),
            categories: NotificationCategorySettings::default(),
            zr_lots: default_zr_lots(),
            zr_min_level: default_zr_min_level(),
            dasha_system: default_dasha_system(),
            dasha_min_level: default_dasha_min_level(),
            dasha_year_basis: default_dasha_year_basis(),
            quiet_hours_enabled: false,
            quiet_start_hour: default_quiet_start(),
            quiet_end_hour: default_quiet_end(),
            per_chart_overrides: BTreeMap::new(),
            midpoint_targets: Vec::new(),
            almanac_jobs: Vec::new(),
            almanac_sidereal_ayanamsa: None,
        }
    }
}

impl NotificationPreferences {
    pub fn sanitized(mut self) -> Self {
        // Any point: midpoints, asteroids, lots, angles (not only midpoints, despite the name).
        self.midpoint_targets.retain(|&id| {
            crate::body_categories::is_known_body(id)
                && !BASE_TRANSIT_TARGETS.contains(&id)
                && !NATAL_ANGLE_TARGETS.contains(&id)
        });
        self.midpoint_targets.sort_unstable();
        self.midpoint_targets.dedup();
        self.midpoint_targets.truncate(24);
        self.almanac_jobs.retain(|j| crate::almanac::JOBS.contains(&j.as_str()));
        self.almanac_jobs.sort_unstable();
        self.almanac_jobs.dedup();
        self.default_lead_days = self.default_lead_days.clamp(0, 60);
        self.horizon_days = self.horizon_days.clamp(1, 180);
        self.check_interval_minutes = self.check_interval_minutes.clamp(5, 1440);
        self.zr_min_level = self.zr_min_level.clamp(1, 4);
        let ds = self.dasha_system.trim().to_ascii_lowercase();
        self.dasha_system = match ds.as_str() {
            "vimshottari" | "yogini" | "both" => ds,
            _ => default_dasha_system(),
        };
        self.dasha_min_level = self.dasha_min_level.clamp(1, 3);
        self.dasha_year_basis = crate::dasha::DashaYearBasis::parse_loose(&self.dasha_year_basis)
            .map(|b| b.id().to_string())
            .unwrap_or_else(|_| default_dasha_year_basis());
        self.quiet_start_hour = self.quiet_start_hour.min(23);
        self.quiet_end_hour = self.quiet_end_hour.min(23);
        let mut lots: Vec<u8> = self.zr_lots.into_iter().filter(|l| *l <= 6).collect();
        lots.sort_unstable();
        lots.dedup();
        if lots.is_empty() {
            lots = vec![0, 1];
        }
        self.zr_lots = lots;
        self
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NotificationLedgerState {
    #[serde(default)]
    pub delivered_ids: BTreeMap<String, String>,
    #[serde(default)]
    pub dismissed_ids: BTreeSet<String>,
    #[serde(default)]
    pub snoozed_until_utc: BTreeMap<String, String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_evaluated_utc: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AstroAlertItem {
    pub id: String,
    pub category: String, // "lunation" | "eclipse" | "major_transit" | "lifecycle_return" | "zr_shift" | "station" | "custom_watch"
    pub audience: String, // "personal" | "client"
    pub severity: String, // "info" | "notable" | "major"
    pub case_id: String,
    pub chart_id: String,
    pub chart_label: String,
    pub title: String,
    pub body: String,
    pub event_utc: String,
    pub event_jd: f64,
    pub notify_at_utc: String,
    pub days_until: i64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub house_number: Option<u8>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sign_name: Option<String>,
    pub deep_link_uri: String,
    pub dismissed: bool,
    pub delivered: bool,
    /// Message keys (app ARB names) the app renders in the user's language from
    /// `args`; `title` and `body` stay the English fallback. Empty = no template.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub title_key: String,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub body_key: String,
    /// Raw values: English body, sign and lot names and ids the app localizes itself.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub args: BTreeMap<String, String>,
}

/// Message arguments from `(name, value)` pairs, plus `house` when it is known.
fn msg_args<const N: usize>(pairs: [(&str, &str); N], house: Option<u8>) -> BTreeMap<String, String> {
    let mut args: BTreeMap<String, String> =
        pairs.into_iter().map(|(k, v)| (k.to_string(), v.to_string())).collect();
    if let Some(h) = house {
        args.insert("house".into(), h.to_string());
    }
    args
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MonitoredChartSummary {
    pub case_id: String,
    pub case_title: String,
    pub chart_id: String,
    pub chart_label: String,
    pub subject_designation: String,
    pub is_investigator: bool,
    pub alerts_enabled: bool,
    pub is_locked: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NotificationBusSnapshot {
    pub preferences: NotificationPreferences,
    pub monitored_charts: Vec<MonitoredChartSummary>,
    pub alerts: Vec<AstroAlertItem>,
    pub due_now: Vec<AstroAlertItem>,
    pub upcoming_schedule: Vec<AstroAlertItem>,
    pub evaluated_utc: String,
}

fn chart_key(case_id: &str, chart_id: &str) -> String {
    format!("{case_id}:{chart_id}")
}

fn prefs_path_in_root(vault_root: &Path) -> std::path::PathBuf {
    vault_root.join(NOTIFICATION_PREFS_FILENAME)
}

fn state_path_in_root(vault_root: &Path) -> std::path::PathBuf {
    vault_root.join(NOTIFICATION_STATE_FILENAME)
}

pub fn load_notification_preferences() -> NotificationPreferences {
    load_notification_preferences_in_root(&resolve_vault_root_dir())
}

pub fn load_notification_preferences_in_root(vault_root: &Path) -> NotificationPreferences {
    let path = prefs_path_in_root(vault_root);
    let Ok(bytes) = read_vault_file_bytes(vault_root, &path) else {
        return NotificationPreferences::default();
    };
    let Ok(raw) = String::from_utf8(bytes) else {
        return NotificationPreferences::default();
    };
    let mut prefs = serde_json::from_str::<NotificationPreferences>(&raw)
        .map(NotificationPreferences::sanitized)
        .unwrap_or_default();
    follow_synced_chart_flags(vault_root, &mut prefs);
    prefs
}

/// Chart files sync between paired devices; this per-device file does not (a LAN or
/// backup merge keeps the local copy). So each chart's synced `alertsOptIn` flag decides
/// its on/off on every device, and the local override only keeps device-local tuning
/// (lead days, categories). Without this, enabling a chart's alerts on one device never
/// reached a device that had toggled that chart before.
fn follow_synced_chart_flags(vault_root: &Path, prefs: &mut NotificationPreferences) {
    let cases_root = vault_root.join("cases");
    if !cases_root.is_dir() {
        return;
    }
    for summary in list_cases_in_dir(&cases_root) {
        let Some(case) = get_case_in_dir(&cases_root, &summary.id) else {
            continue;
        };
        for ch in case.charts.iter().filter(|c| c.linked_from_case_id.is_none()) {
            if let Some(flag) = ch.alerts_opt_in {
                prefs
                    .per_chart_overrides
                    .entry(chart_key(&case.id, &ch.id))
                    .or_default()
                    .enabled = Some(flag);
            }
        }
    }
}

pub fn save_notification_preferences(
    prefs: NotificationPreferences,
) -> Result<NotificationPreferences, String> {
    save_notification_preferences_in_root(&resolve_vault_root_dir(), prefs)
}

pub fn save_notification_preferences_in_root(
    vault_root: &Path,
    prefs: NotificationPreferences,
) -> Result<NotificationPreferences, String> {
    fs::create_dir_all(vault_root).map_err(|e| format!("Create vault dir: {e}"))?;
    let clean = prefs.sanitized();
    let json = serde_json::to_string_pretty(&clean).map_err(|e| e.to_string())?;
    write_vault_file_bytes(vault_root, &prefs_path_in_root(vault_root), json.as_bytes())?;
    Ok(clean)
}

fn load_ledger_state_in_root(vault_root: &Path) -> NotificationLedgerState {
    let path = state_path_in_root(vault_root);
    let Ok(bytes) = read_vault_file_bytes(vault_root, &path) else {
        return NotificationLedgerState::default();
    };
    let Ok(raw) = String::from_utf8(bytes) else {
        return NotificationLedgerState::default();
    };
    serde_json::from_str::<NotificationLedgerState>(&raw).unwrap_or_default()
}

fn save_ledger_state_in_root(
    vault_root: &Path,
    state: &NotificationLedgerState,
) -> Result<(), String> {
    fs::create_dir_all(vault_root).map_err(|e| format!("Create vault dir: {e}"))?;
    let json = serde_json::to_string_pretty(state).map_err(|e| e.to_string())?;
    write_vault_file_bytes(vault_root, &state_path_in_root(vault_root), json.as_bytes())
}

pub fn set_chart_alert_subscription(
    case_id: &str,
    chart_id: &str,
    enabled: bool,
    lead_days: Option<u32>,
) -> Result<NotificationPreferences, String> {
    set_chart_alert_subscription_in_root(
        &resolve_vault_root_dir(),
        case_id,
        chart_id,
        enabled,
        lead_days,
    )
}

pub fn set_chart_alert_subscription_in_root(
    vault_root: &Path,
    case_id: &str,
    chart_id: &str,
    enabled: bool,
    lead_days: Option<u32>,
) -> Result<NotificationPreferences, String> {
    let cases_root = vault_root.join("cases");
    let _ = update_chart_metadata_in_dir(
        &cases_root,
        case_id,
        chart_id,
        None,
        Some(Some(enabled)),
        None,
        None,
    )?;

    let mut prefs = load_notification_preferences_in_root(vault_root);
    let key = chart_key(case_id, chart_id);
    let entry = prefs.per_chart_overrides.entry(key).or_default();
    entry.enabled = Some(enabled);
    if let Some(ld) = lead_days {
        entry.lead_days = Some(ld.clamp(0, 60));
    }
    save_notification_preferences_in_root(vault_root, prefs)
}

/// Alert categories a chart can be configured with, one switch each.
pub const ALERT_CATEGORIES: &[&str] = &[
    "lunation",
    "eclipse",
    "major_transit",
    "lifecycle_return",
    "zr_shift",
    "dasha_shift",
    "station",
    "custom_watch",
    "varga_ingress",
];

/// Chooses which alert categories one chart gets. `None` goes back to the
/// global defaults; `Some(list)` overrides them for this chart only.
pub fn set_chart_alert_categories(
    case_id: &str,
    chart_id: &str,
    categories: Option<Vec<String>>,
) -> Result<NotificationPreferences, String> {
    set_chart_alert_categories_in_root(&resolve_vault_root_dir(), case_id, chart_id, categories)
}

pub fn set_chart_alert_categories_in_root(
    vault_root: &Path,
    case_id: &str,
    chart_id: &str,
    categories: Option<Vec<String>>,
) -> Result<NotificationPreferences, String> {
    let list = match categories {
        None => None,
        Some(raw) => {
            let mut out: Vec<String> = Vec::new();
            for c in raw {
                let c = c.trim().to_ascii_lowercase();
                if !ALERT_CATEGORIES.contains(&c.as_str()) {
                    return Err(format!(
                        "unknown alert category '{c}' (expected one of: {})",
                        ALERT_CATEGORIES.join(", ")
                    ));
                }
                if !out.contains(&c) {
                    out.push(c);
                }
            }
            Some(out)
        }
    };
    let mut prefs = load_notification_preferences_in_root(vault_root);
    prefs
        .per_chart_overrides
        .entry(chart_key(case_id, chart_id))
        .or_default()
        .categories_override = list;
    save_notification_preferences_in_root(vault_root, prefs)
}

#[allow(clippy::too_many_arguments)]
pub fn subscribe_chart_dasha_alerts(
    case_id: &str,
    chart_id: &str,
    enabled: bool,
    system: Option<&str>,
    min_level: Option<u8>,
    year_basis: Option<&str>,
    lead_days: Option<u32>,
) -> Result<NotificationPreferences, String> {
    subscribe_chart_dasha_alerts_in_root(
        &resolve_vault_root_dir(),
        case_id,
        chart_id,
        enabled,
        system,
        min_level,
        year_basis,
        lead_days,
    )
}

#[allow(clippy::too_many_arguments)]
pub fn subscribe_chart_dasha_alerts_in_root(
    vault_root: &Path,
    case_id: &str,
    chart_id: &str,
    enabled: bool,
    system: Option<&str>,
    min_level: Option<u8>,
    year_basis: Option<&str>,
    lead_days: Option<u32>,
) -> Result<NotificationPreferences, String> {
    let mut prefs = if enabled {
        set_chart_alert_subscription_in_root(vault_root, case_id, chart_id, true, lead_days)?
    } else {
        load_notification_preferences_in_root(vault_root)
    };

    if enabled {
        prefs.categories.dasha_shifts = true;
    }
    if let Some(sys) = system {
        prefs.dasha_system = sys.to_string();
    }
    if let Some(lvl) = min_level {
        prefs.dasha_min_level = lvl;
    }
    if let Some(yb) = year_basis {
        prefs.dasha_year_basis = yb.to_string();
    }

    let key = chart_key(case_id, chart_id);
    if enabled {
        let entry = prefs.per_chart_overrides.entry(key).or_default();
        if let Some(ref mut list) = entry.categories_override
            && !list.iter().any(|c| c.eq_ignore_ascii_case("dasha_shift"))
        {
            list.push("dasha_shift".to_string());
        }
    } else {
        let mut fallback = Vec::new();
        if prefs.categories.lunations {
            fallback.push("lunation".to_string());
        }
        if prefs.categories.eclipses {
            fallback.push("eclipse".to_string());
        }
        if prefs.categories.major_transits {
            fallback.push("major_transit".to_string());
        }
        if prefs.categories.lifecycle_returns {
            fallback.push("lifecycle_return".to_string());
        }
        if prefs.categories.zr_shifts {
            fallback.push("zr_shift".to_string());
        }
        if prefs.categories.stations {
            fallback.push("station".to_string());
        }
        if prefs.categories.custom_watches {
            fallback.push("custom_watch".to_string());
        }
        if prefs.categories.elections {
            fallback.push("election".to_string());
        }
        let entry = prefs.per_chart_overrides.entry(key).or_default();
        let list = entry.categories_override.get_or_insert(fallback);
        list.retain(|c| {
            !c.eq_ignore_ascii_case("dasha_shift") && !c.eq_ignore_ascii_case("dashas")
        });
    }

    save_notification_preferences_in_root(vault_root, prefs)
}

pub fn mark_notifications_delivered(ids: &[String]) -> Result<(), String> {
    mark_notifications_delivered_in_root(&resolve_vault_root_dir(), ids)
}

pub fn mark_notifications_delivered_in_root(
    vault_root: &Path,
    ids: &[String],
) -> Result<(), String> {
    if ids.is_empty() {
        return Ok(());
    }
    let mut state = load_ledger_state_in_root(vault_root);
    let now = Utc::now().to_rfc3339();
    for id in ids {
        if !id.trim().is_empty() {
            state.delivered_ids.insert(id.clone(), now.clone());
        }
    }
    save_ledger_state_in_root(vault_root, &state)?;
    // Mirror delivery into the election store so `due_election_alerts` stops
    // re-reporting an election the user has already been notified about.
    let mut election_alerts = crate::election_store::list_election_alerts(vault_root);
    let mut changed = false;
    for alert in election_alerts.iter_mut() {
        if ids.iter().any(|id| id == &alert.id) && !alert.delivered {
            alert.delivered = true;
            changed = true;
        }
    }
    if changed {
        let _ = crate::election_store::save_election_alerts(vault_root, &election_alerts);
    }
    Ok(())
}

pub fn dismiss_notification(alert_id: &str) -> Result<(), String> {
    dismiss_notification_in_root(&resolve_vault_root_dir(), alert_id)
}

pub fn dismiss_notification_in_root(vault_root: &Path, alert_id: &str) -> Result<(), String> {
    let mut state = load_ledger_state_in_root(vault_root);
    state.dismissed_ids.insert(alert_id.to_string());
    state.snoozed_until_utc.remove(alert_id);
    save_ledger_state_in_root(vault_root, &state)?;
    let mut election_alerts = crate::election_store::list_election_alerts(vault_root);
    let mut changed = false;
    for alert in election_alerts.iter_mut() {
        if alert.id == alert_id && !alert.dismissed {
            alert.dismissed = true;
            changed = true;
        }
    }
    if changed {
        let _ = crate::election_store::save_election_alerts(vault_root, &election_alerts);
    }
    Ok(())
}

pub fn snooze_notification(alert_id: &str, hours: u32) -> Result<String, String> {
    snooze_notification_in_root(&resolve_vault_root_dir(), alert_id, hours)
}

pub fn snooze_notification_in_root(
    vault_root: &Path,
    alert_id: &str,
    hours: u32,
) -> Result<String, String> {
    let until = (Utc::now() + ChronoDuration::hours(hours.clamp(1, 720) as i64)).to_rfc3339();
    let mut state = load_ledger_state_in_root(vault_root);
    state
        .snoozed_until_utc
        .insert(alert_id.to_string(), until.clone());
    save_ledger_state_in_root(vault_root, &state)?;
    Ok(until)
}

fn jd_to_datetime_utc(jd_ut: f64) -> DateTime<Utc> {
    let mut y: i32 = 2000;
    let mut m: i32 = 1;
    let mut d: i32 = 1;
    let mut h: f64 = 0.0;
    unsafe {
        swe_revjul(jd_ut, SE_GREG_CAL as i32, &mut y, &mut m, &mut d, &mut h);
    }
    let hr = h.floor().clamp(0.0, 23.0) as u32;
    let min_rem = (h - hr as f64) * 60.0;
    let mn = min_rem.floor().clamp(0.0, 59.0) as u32;
    let sc = ((min_rem - mn as f64) * 60.0).floor().clamp(0.0, 59.0) as u32;
    NaiveDate::from_ymd_opt(y, m as u32, d as u32)
        .and_then(|nd| nd.and_hms_opt(hr, mn, sc))
        .map(|ndt| ndt.and_utc())
        .unwrap_or_else(Utc::now)
}

/// One reminder per chosen job: its next best day in the horizon, else its next good
/// one, never today. Notified at about 18:00 local the evening before.
fn almanac_alerts(prefs: &NotificationPreferences, tz_name: &str, now_dt: DateTime<Utc>) -> Vec<AstroAlertItem> {
    let Ok(tz) = tz_name.parse::<chrono_tz::Tz>() else { return Vec::new() };
    let today = now_dt.with_timezone(&tz).date_naive().format("%Y-%m-%d").to_string();
    let Ok(days) = crate::almanac::compute_almanac(
        &today,
        prefs.horizon_days.clamp(2, 180),
        tz_name,
        prefs.almanac_sidereal_ayanamsa,
    ) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    for job in &prefs.almanac_jobs {
        let pick = |want: &str| {
            days.iter().skip(1).find_map(|d| {
                let v = d.jobs.iter().find(|v| &v.job == job && v.verdict == want)?;
                Some((d, v))
            })
        };
        let Some((d, v)) = pick("best").or_else(|| pick("good")) else { continue };
        let event_dt = jd_to_datetime_utc(d.jd_start);
        // shortcut: 6 h before local midnight is 18:00 except on a DST change night.
        let notify_dt = jd_to_datetime_utc(d.jd_start - 0.25).max(now_dt);
        let label = crate::almanac::job_label(job);
        let title = if v.verdict == "best" {
            format!("Tomorrow is one of the best days to {label}")
        } else {
            format!("Tomorrow is a good day to {label}")
        };
        let reason = v.reasons.iter().find(|r| r.stance == crate::almanac::Stance::Favour);
        let why = reason.map(|r| format!(" {}", r.text)).unwrap_or_default();
        let light = if d.waxing { "light" } else { "dark" };
        let args = msg_args([
            ("job", job.as_str()),
            ("verdict", v.verdict.as_str()),
            ("sign", d.sign_name.as_str()),
            ("part", d.body_part.as_str()),
            ("light", light),
            ("rule", reason.map_or("", |r| r.rule.as_str())),
        ], None);
        out.push(AstroAlertItem {
            id: format!("almanac:{job}:{}", d.date),
            category: "almanac".into(),
            audience: "personal".into(),
            severity: "info".into(),
            case_id: String::new(),
            chart_id: String::new(),
            chart_label: "Almanac".into(),
            title,
            body: format!("Moon in {} ({}), {light} of the Moon.{why}", d.sign_name, d.body_part),
            event_utc: event_dt.to_rfc3339(),
            event_jd: d.jd_start,
            notify_at_utc: notify_dt.to_rfc3339(),
            days_until: calendar_days_between(now_dt, event_dt),
            house_number: None,
            sign_name: Some(d.sign_name.clone()),
            deep_link_uri: format!("parabola://v1/almanac?date={}&job={job}", d.date),
            dismissed: false,
            delivered: false,
            title_key: "alertAlmanacTitle".into(),
            body_key: "alertAlmanacBody".into(),
            args,
        });
    }
    out
}

fn calendar_days_between(now_dt: DateTime<Utc>, event_dt: DateTime<Utc>) -> i64 {
    event_dt
        .date_naive()
        .signed_duration_since(now_dt.date_naive())
        .num_days()
}

fn timing_phrase(days_until: i64) -> String {
    match days_until {
        d if d < 0 => format!("{}d ago", -d),
        0 => "today".to_string(),
        1 => "tomorrow".to_string(),
        d => format!("in {d} days"),
    }
}

fn ordinal_house(house: u8) -> &'static str {
    match house {
        1 => "first house",
        2 => "second house",
        3 => "third house",
        4 => "fourth house",
        5 => "fifth house",
        6 => "sixth house",
        7 => "seventh house",
        8 => "eighth house",
        9 => "ninth house",
        10 => "tenth house",
        11 => "eleventh house",
        12 => "twelfth house",
        _ => "chart",
    }
}

fn personal_house_guidance(house: u8) -> &'static str {
    match house {
        1 => {
            "selfhood, vitality, and personal direction step into focus — pace yourself and set clear intentions."
        }
        2 => {
            "finances, possessions, and personal values come to the forefront — review commitments calmly."
        }
        3 => {
            "messages, siblings, neighbors, and short trips may pick up — double-check details and tone."
        }
        4 => "home, family, roots, and quiet grounding take priority — carve out restorative rest.",
        5 => "creativity, romance, children, and playfulness come forward — make room for joy.",
        6 => {
            "work, chores, health, or pets may come to the forefront. Make sure to drink enough water."
        }
        7 => "partnerships, close allies, and agreements come into view — listen with patience.",
        8 => "shared resources, obligations, or deeper transitions emerge — move thoughtfully.",
        9 => {
            "study, travel, publishing, and big-picture beliefs expand — leave extra margin in plans."
        }
        10 => {
            "career, public visibility, and key responsibilities take center stage — pace your energy."
        }
        11 => {
            "friends, communities, networks, and future hopes light up — reconnect intentionally."
        }
        12 => {
            "solitude, dreams, hidden patterns, and rest ask for space — protect your quiet hours."
        }
        _ => "notable themes come into focus — stay grounded and observant.",
    }
}

// Framing: name the traditional difficulty plainly, then say what the period asks
// for and that it passes (see kb://transits/challenging-periods). No guaranteed outcomes.

/// One "working with it" line for an outer-planet transit, with its message id;
/// `hard` = square or opposition. Saturn, Uranus and Pluto conjunctions are
/// traditionally hard too, so they ignore `hard`.
fn transit_working_line(body: &str, hard: bool) -> (&'static str, &'static str) {
    match (body, hard) {
        ("Saturn", _) => (
            "saturn",
            "a traditionally demanding contact that tests structures; steady effort and realistic commitments carry you through, and it passes.",
        ),
        ("Jupiter", true) => ("jupiter_hard", "growth can overreach under this contact; right-size plans and promises."),
        ("Jupiter", false) => ("jupiter", "an opening for growth; say yes to what fits your real priorities."),
        ("Uranus", _) => (
            "uranus",
            "traditionally unsettling; leave room for the unexpected and make changes on purpose rather than in reaction.",
        ),
        ("Neptune", true) => (
            "neptune_hard",
            "a foggy contact; double-check facts and agreements, and give intuition time to settle before acting.",
        ),
        ("Neptune", false) => ("neptune", "a softening, imaginative contact; keep one foot on practical ground."),
        ("Pluto", _) => ("pluto", "an intense, slow pressure for change; name what has run its course and let help in."),
        ("Chiron", _) => ("chiron", "old sore spots may surface; treat them gently and with care."),
        _ => ("other", "reflect on what needs patience or steady focus."),
    }
}

/// One line for lifecycle returns and quarter-cycles, keyed by KB slug tail.
pub(crate) fn lifecycle_working_line(kb_slug: &str) -> &'static str {
    match kb_slug.rsplit('/').next().unwrap_or(kb_slug) {
        "saturn-return" => {
            "traditionally a demanding passage of maturity: review what you've built, keep what holds, and commit to what you choose — it is time-limited."
        }
        "saturn-square" => {
            "traditionally a stress test of your structures; fix the bottlenecks you can, one at a time."
        }
        "saturn-opposition" => {
            "traditionally a weigh-in on past commitments; rebalance obligations while you still have room to choose."
        }
        "uranus-opposition" => {
            "traditionally a restless midlife turn; change what needs changing on purpose, not in a rush."
        }
        "chiron-return" => "old wounds may resurface to be understood; be patient and kind with yourself.",
        "nodal-return" => "a cycle of direction comes round again; revisit where you are headed.",
        _ => "an important milestone for long-term commitments.",
    }
}

/// A line for Dasha periods of the traditional malefics; empty for the rest.
fn dasha_working_line(lord: &str) -> &'static str {
    match lord {
        "Saturn" => {
            " Saturn periods traditionally bring heavier duties and slower results; patience, routine and honest effort are what they reward."
        }
        "Mars" => " Mars periods traditionally raise heat and friction; channel the drive into one clear goal and pause before reacting.",
        "Rahu" => " Rahu periods traditionally stir ambition and restlessness; check that what you chase is really yours.",
        "Ketu" => " Ketu periods traditionally loosen attachments; simplify, and let go of what no longer fits.",
        "Sun" => " Sun periods can test pride and authority; lead by example and stay open to feedback.",
        _ => "",
    }
}

fn sign_name_str(sign: Sign) -> &'static str {
    match sign {
        Sign::Aries => "Aries",
        Sign::Taurus => "Taurus",
        Sign::Gemini => "Gemini",
        Sign::Cancer => "Cancer",
        Sign::Leo => "Leo",
        Sign::Virgo => "Virgo",
        Sign::Libra => "Libra",
        Sign::Scorpio => "Scorpio",
        Sign::Sagittarius => "Sagittarius",
        Sign::Capricorn => "Capricorn",
        Sign::Aquarius => "Aquarius",
        Sign::Pisces => "Pisces",
    }
}

fn sign_title_name(sign_idx: u8) -> &'static str {
    sign_name_str(Sign::from_index(sign_idx as usize))
}

fn lunation_label(kind: LunationKind) -> &'static str {
    match kind {
        LunationKind::New => "New Moon",
        LunationKind::Full => "Full Moon",
        LunationKind::SolarEclipse => "Solar Eclipse",
        LunationKind::LunarEclipse => "Lunar Eclipse",
    }
}

fn is_in_quiet_hours(dt: DateTime<Utc>, prefs: &NotificationPreferences) -> bool {
    if !prefs.quiet_hours_enabled {
        return false;
    }
    let h = dt.hour() as u8;
    let start = prefs.quiet_start_hour;
    let end = prefs.quiet_end_hour;
    if start == end {
        return false;
    }
    if start < end {
        h >= start && h < end
    } else {
        h >= start || h < end
    }
}

pub(crate) fn body_display_name(ipl: i32) -> &'static str {
    match ipl {
        x if x == SE_SUN as i32 => "Sun",
        x if x == SE_MOON as i32 => "Moon",
        x if x == SE_MERCURY as i32 => "Mercury",
        x if x == SE_VENUS as i32 => "Venus",
        x if x == SE_MARS as i32 => "Mars",
        x if x == SE_JUPITER as i32 => "Jupiter",
        x if x == SE_SATURN as i32 => "Saturn",
        x if x == SE_URANUS as i32 => "Uranus",
        x if x == SE_NEPTUNE as i32 => "Neptune",
        x if x == SE_PLUTO as i32 => "Pluto",
        x if x == SE_TRUE_NODE as i32 => "North Node",
        x if x == SE_CHIRON as i32 => "Chiron",
        _ => "Planet",
    }
}

pub fn sample_body_lon_speed(
    jd_ut: f64,
    ipl: i32,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Option<(f64, f64)> {
    if let Some(cfg) = sidereal_config {
        let map = calculate_planets_sidereal(
            laminar_one::sidereal::JulianDate::from_f64(jd_ut),
            &[ipl],
            cfg,
        )
        .ok()?;
        let (_, state) = map.into_iter().find(|(id, _)| *id == ipl)?;
        let deg = state.to_degrees();
        return Some((normalize_deg(deg[0]), deg[3]));
    }
    let _guard = ScopedStateGuard::reset_on_drop();
    let mut iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    if let Some(aya) = sidereal_ayanamsa {
        unsafe {
            swe_set_sid_mode(aya, 0.0, 0.0);
        }
        iflag |= SEFLG_SIDEREAL as i32;
    }
    let mut xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let rc = unsafe { swe_calc_ut(jd_ut, ipl, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
    if rc < 0 {
        return None;
    }
    Some((normalize_deg(xx[0]), xx[3]))
}

#[derive(Clone)]
struct CachedStation {
    body_id: i32,
    body_name: &'static str,
    jd: f64,
    direction: &'static str, // "Retrograde" | "Direct"
    sign_idx: u8,
}

fn scan_stations_window(
    jd_start: f64,
    jd_end: f64,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Vec<CachedStation> {
    let station_bodies = [
        SE_MERCURY as i32,
        SE_VENUS as i32,
        SE_MARS as i32,
        SE_JUPITER as i32,
        SE_SATURN as i32,
    ];
    let mut out = Vec::new();
    let steps = ((jd_end - jd_start).max(1.0)).ceil() as usize;

    for ipl in station_bodies {
        let mut prev_t = jd_start;
        let Some((_, mut prev_v)) =
            sample_body_lon_speed(prev_t, ipl, sidereal_ayanamsa, sidereal_config)
        else {
            continue;
        };
        for i in 1..=steps {
            let cur_t = (jd_start + i as f64).min(jd_end);
            let Some((_, cur_v)) =
                sample_body_lon_speed(cur_t, ipl, sidereal_ayanamsa, sidereal_config)
            else {
                prev_t = cur_t;
                continue;
            };
            if (prev_v > 0.0 && cur_v <= 0.0) || (prev_v < 0.0 && cur_v >= 0.0) {
                let mut lo = prev_t;
                let mut hi = cur_t;
                let lo_pos = prev_v > 0.0;
                for _ in 0..16 {
                    let mid = 0.5 * (lo + hi);
                    let Some((_, mv)) =
                        sample_body_lon_speed(mid, ipl, sidereal_ayanamsa, sidereal_config)
                    else {
                        break;
                    };
                    if (mv > 0.0) == lo_pos {
                        lo = mid;
                    } else {
                        hi = mid;
                    }
                }
                let exact_jd = 0.5 * (lo + hi);
                let (lon, _) =
                    sample_body_lon_speed(exact_jd, ipl, sidereal_ayanamsa, sidereal_config)
                        .unwrap_or((0.0, 0.0));
                out.push(CachedStation {
                    body_id: ipl,
                    body_name: body_display_name(ipl),
                    jd: exact_jd,
                    direction: if lo_pos { "Retrograde" } else { "Direct" },
                    sign_idx: ((lon / 30.0).floor() as u8) % 12,
                });
            }
            prev_t = cur_t;
            prev_v = cur_v;
        }
    }
    out
}

pub fn signed_angular_delta(a: f64, b: f64) -> f64 {
    let mut d = normalize_deg(a) - normalize_deg(b);
    if d > 180.0 {
        d -= 360.0;
    } else if d < -180.0 {
        d += 360.0;
    }
    d
}

fn scan_exact_longitude_pass(
    samples: &[(f64, f64)],
    target_lon: f64,
    ipl: i32,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Option<f64> {
    if samples.len() < 2 {
        return None;
    }
    for win in samples.windows(2) {
        let (t0, l0) = win[0];
        let (t1, l1) = win[1];
        let d0 = signed_angular_delta(l0, target_lon);
        let d1 = signed_angular_delta(l1, target_lon);
        // Reject antiscia/180-wrap false crossings when step jump is huge
        if d0.abs() > 40.0 || d1.abs() > 40.0 {
            continue;
        }
        if d0 == 0.0 {
            return Some(t0);
        }
        if (d0 < 0.0 && d1 >= 0.0) || (d0 > 0.0 && d1 <= 0.0) {
            let mut lo = t0;
            let mut hi = t1;
            let lo_neg = d0 < 0.0;
            for _ in 0..16 {
                let mid = 0.5 * (lo + hi);
                let Some((mlon, _)) =
                    sample_body_lon_speed(mid, ipl, sidereal_ayanamsa, sidereal_config)
                else {
                    break;
                };
                let md = signed_angular_delta(mlon, target_lon);
                if (md < 0.0) == lo_neg {
                    lo = mid;
                } else {
                    hi = mid;
                }
            }
            return Some(0.5 * (lo + hi));
        }
    }
    None
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
struct EphCacheKey {
    aya: Option<i32>,
    cfg_json: Option<String>,
}

impl EphCacheKey {
    fn from_chart(ch: &CaseChartRecord) -> Self {
        Self {
            aya: ch.sidereal_ayanamsa,
            cfg_json: ch
                .sidereal_config
                .as_ref()
                .and_then(|c| serde_json::to_string(c).ok()),
        }
    }
}

fn chart_is_investigator(
    ch: &CaseChartRecord,
    case_id: &str,
    profile: &InvestigatorProfile,
) -> bool {
    if ch.subject_designation.eq_ignore_ascii_case("self") {
        return true;
    }
    if let Some(pid) = profile.chart_id.as_deref()
        && pid == ch.id
    {
        return match profile.case_id.as_deref() {
            Some(pcid) => pcid == case_id,
            None => true,
        };
    }
    false
}

fn chart_category_allowed(
    prefs: &NotificationPreferences,
    ov: Option<&ChartNotificationOverride>,
    cat: &str,
) -> bool {
    if let Some(list) = ov.and_then(|o| o.categories_override.as_ref()) {
        return list.iter().any(|c| c.eq_ignore_ascii_case(cat));
    }
    match cat {
        "lunation" => prefs.categories.lunations,
        "eclipse" => prefs.categories.eclipses,
        "major_transit" => prefs.categories.major_transits,
        "lifecycle_return" => prefs.categories.lifecycle_returns,
        "zr_shift" => prefs.categories.zr_shifts,
        "dasha_shift" | "dashas" => prefs.categories.dasha_shifts,
        "station" => prefs.categories.stations,
        "custom_watch" => prefs.categories.custom_watches,
        "election" | "elections" => prefs.categories.elections,
        "almanac" => prefs.categories.almanac,
        "varga_ingress" => prefs.categories.varga_ingresses,
        _ => true,
    }
}

pub fn evaluate_notification_bus(
    reference_jd_ut: Option<f64>,
) -> Result<NotificationBusSnapshot, String> {
    evaluate_notification_bus_in_root(&resolve_vault_root_dir(), reference_jd_ut)
}

pub fn evaluate_notification_bus_in_root(
    vault_root: &Path,
    reference_jd_ut: Option<f64>,
) -> Result<NotificationBusSnapshot, String> {
    let prefs = load_notification_preferences_in_root(vault_root);
    let mut state = load_ledger_state_in_root(vault_root);
    let ui_prefs = get_ui_preferences_in_root(vault_root);
    let profile = ui_prefs.investigator_profile;

    let check_jd = reference_jd_ut.unwrap_or_else(current_utc_jd);
    let now_dt = if reference_jd_ut.is_some() {
        jd_to_datetime_utc(check_jd)
    } else {
        Utc::now()
    };
    let evaluated_utc = now_dt.to_rfc3339();
    let cases_root = vault_root.join("cases");

    let mut cases: Vec<InvestigationCase> = if cases_root.is_dir() {
        list_cases_in_dir(&cases_root)
            .into_iter()
            .filter_map(|s| get_case_in_dir(&cases_root, &s.id))
            .collect()
    } else {
        Vec::new()
    };
    cases.sort_by(|a, b| a.id.cmp(&b.id));

    let mut monitored_charts = Vec::new();
    let mut active_targets: Vec<(&InvestigationCase, &CaseChartRecord, bool, u32)> = Vec::new();

    for c in &cases {
        if c.is_locked {
            continue;
        }
        for ch in &c.charts {
            // Linked charts are watched once, in their home case.
            if ch.is_locked || ch.linked_from_case_id.is_some() {
                continue;
            }
            let is_inv = chart_is_investigator(ch, &c.id, &profile);
            let desig = if is_inv {
                "self".to_string()
            } else {
                normalize_subject_designation(Some(&ch.subject_designation), &ch.role)
            };
            let key = chart_key(&c.id, &ch.id);
            let ov = prefs.per_chart_overrides.get(&key);
            let ov_enabled = ov.and_then(|o| o.enabled);

            // Auto-monitor investigator unless opted out; all other charts are opt-in only!
            let chart_sub = if is_inv {
                prefs.investigator_alerts_enabled
                    && ov_enabled.unwrap_or_else(|| ch.alerts_opt_in.unwrap_or(true))
            } else {
                ov_enabled.unwrap_or_else(|| ch.alerts_opt_in.unwrap_or(false))
            };
            let eff_enabled = prefs.enabled && chart_sub;

            monitored_charts.push(MonitoredChartSummary {
                case_id: c.id.clone(),
                case_title: c.title.clone(),
                chart_id: ch.id.clone(),
                chart_label: ch.label.clone(),
                subject_designation: desig,
                is_investigator: is_inv,
                alerts_enabled: eff_enabled,
                is_locked: ch.is_locked,
            });

            if eff_enabled {
                let lead = ov
                    .and_then(|o| o.lead_days)
                    .unwrap_or(prefs.default_lead_days);
                active_targets.push((c, ch, is_inv, lead));
            }
        }
    }

    let horizon_f = prefs.horizon_days as f64;
    let scan_end_jd = check_jd + horizon_f;

    // Cache geocentric lunations & stations per ephemeris configuration.
    let mut lunation_cache: BTreeMap<EphCacheKey, Vec<crate::lunations::Lunation>> =
        BTreeMap::new();
    let mut station_cache: BTreeMap<EphCacheKey, Vec<CachedStation>> = BTreeMap::new();
    let mut outer_pos_cache: BTreeMap<(EphCacheKey, i32), Vec<(f64, f64)>> = BTreeMap::new();

    let mut alerts = Vec::new();
    let mut seen_ids = BTreeSet::new();

    // Sky-only Pattern Watch rules have no case or chart to hang off, so they
    // are collected up front and delivered as global alerts. A rule may watch
    // any sky-to-sky aspect (Mars trine Saturn), an ingress to a sign cusp, or
    // an exact fixed degree — with no natal chart involved.
    let mut case_watch_alerts: Vec<crate::patterns::PatternAlertNotification> = Vec::new();
    if prefs.enabled
        && prefs.categories.custom_watches
        && let Ok(eval) =
            evaluate_pattern_alerts_in_dir(&cases_root, horizon_f, None, false, Some(check_jd))
    {
        for w in eval.alerts {
            if w.case_id.is_some() {
                case_watch_alerts.push(w);
                continue;
            }
            let event_dt = jd_to_datetime_utc(w.peak_jd);
            let notify_dt = event_dt - ChronoDuration::days(prefs.default_lead_days as i64);
            let eff_notify = if notify_dt < now_dt {
                now_dt
            } else {
                notify_dt
            };
            let days_until = calendar_days_between(now_dt, event_dt);
            let id = format!("watch:sky:{}", w.id);
            if seen_ids.insert(id.clone()) {
                alerts.push(AstroAlertItem {
                    dismissed: state.dismissed_ids.contains(&id),
                    delivered: state.delivered_ids.contains_key(&id),
                    id,
                    category: "custom_watch".to_string(),
                    audience: "personal".to_string(),
                    severity: "notable".to_string(),
                    case_id: String::new(),
                    chart_id: String::new(),
                    chart_label: "Sky transit".to_string(),
                    title_key: if w.args.is_empty() { "" } else { "alertWatchTitle" }.into(),
                    body_key: if w.args.is_empty() { "" } else { "alertWatchBody" }.into(),
                    args: w.args,
                    title: w.title,
                    body: w.body,
                    event_utc: event_dt.to_rfc3339(),
                    event_jd: w.peak_jd,
                    notify_at_utc: eff_notify.to_rfc3339(),
                    days_until,
                    house_number: None,
                    sign_name: None,
                    deep_link_uri: w.deep_link_uri,
                });
            }
        }
    }

    let mut push_alert = |id: String,
                          category: &str,
                          audience: &str,
                          severity: &str,
                          case_ref: &InvestigationCase,
                          ch: &CaseChartRecord,
                          title: String,
                          body: String,
                          event_dt: DateTime<Utc>,
                          event_jd: f64,
                          notify_at_utc: String,
                          days_until: i64,
                          house_number: Option<u8>,
                          sign_name: Option<&str>,
                          deep_link_uri: String,
                          (title_key, body_key, args): (&str, &str, BTreeMap<String, String>)| {
        if seen_ids.insert(id.clone()) {
            let dismissed = state.dismissed_ids.contains(&id);
            let delivered = state.delivered_ids.contains_key(&id);
            alerts.push(AstroAlertItem {
                id,
                category: category.to_string(),
                audience: audience.to_string(),
                severity: severity.to_string(),
                case_id: case_ref.id.clone(),
                chart_id: ch.id.clone(),
                chart_label: ch.label.clone(),
                title,
                body,
                event_utc: event_dt.to_rfc3339(),
                event_jd,
                notify_at_utc,
                days_until,
                house_number,
                sign_name: sign_name.map(str::to_string),
                deep_link_uri,
                dismissed,
                delivered,
                title_key: title_key.to_string(),
                body_key: body_key.to_string(),
                args,
            });
        }
    };

    for &(case_ref, ch, is_inv, lead_days) in &active_targets {
        let key = chart_key(&case_ref.id, &ch.id);
        let ov = prefs.per_chart_overrides.get(&key);
        let is_client = !is_inv && ch.subject_designation.eq_ignore_ascii_case("client");
        let audience = if is_client { "client" } else { "personal" };
        let display_name = if ch.label.trim().is_empty() {
            case_ref.title.as_str()
        } else {
            ch.label.as_str()
        };
        let eph_key = EphCacheKey::from_chart(ch);

        // Compute natal analysis when coordinates/time permit houses & body longitudes
        let natal_lat = ch.lat.unwrap_or(0.0);
        let natal_lon = ch.lon.unwrap_or(0.0);
        let natal_bodies = [
            SE_SUN as i32,
            SE_MOON as i32,
            SE_MERCURY as i32,
            SE_VENUS as i32,
            SE_MARS as i32,
            SE_JUPITER as i32,
            SE_SATURN as i32,
            SE_URANUS as i32,
            SE_TRUE_NODE as i32,
            SE_CHIRON as i32,
        ]
        .into_iter()
        .chain(
            ch.has_houses
                .then_some(NATAL_ANGLE_TARGETS)
                .into_iter()
                .flatten()
                .copied(),
        )
        .chain(prefs.midpoint_targets.iter().copied())
        .fold(Vec::<i32>::new(), |mut v, id| {
            if !v.contains(&id) {
                v.push(id);
            }
            v
        });
        let analysis_opt = if ch.jd_ut > 0.0 {
            compute_full_chart_analysis_with_sidereal(
                ch.jd_ut,
                natal_lat,
                natal_lon,
                &ch.hsys,
                ch.sidereal_ayanamsa,
                ch.sidereal_config.as_ref(),
                &natal_bodies,
            )
            .ok()
        } else {
            None
        };
        let asc_sign_idx: Option<u8> = analysis_opt.as_ref().and_then(|a| {
            if ch.has_houses {
                Some(((normalize_deg(a.asc) / 30.0).floor() as u8) % 12)
            } else {
                None
            }
        });

        let make_notify_at = |event_dt: DateTime<Utc>, jd_ev: f64| -> (String, i64, String) {
            let notify_dt = event_dt - ChronoDuration::days(lead_days as i64);
            let days_until = calendar_days_between(now_dt, event_dt);
            let effective_notify = if notify_dt < now_dt {
                now_dt
            } else {
                notify_dt
            };
            let _ = jd_ev;
            (
                effective_notify.to_rfc3339(),
                days_until,
                timing_phrase(days_until),
            )
        };

        // 1. Lunations & Eclipses
        let want_lun = chart_category_allowed(&prefs, ov, "lunation");
        let want_ecl = chart_category_allowed(&prefs, ov, "eclipse");
        if want_lun || want_ecl {
            let luns = lunation_cache.entry(eph_key.clone()).or_insert_with(|| {
                let eph = EphemerisConfig {
                    zodiac: if ch.sidereal_config.is_some() || ch.sidereal_ayanamsa.is_some() {
                        ZodiacCalculation::Sidereal {
                            ayanamsa: crate::analysis::ayanamsa_from_swe_code(
                                ch.sidereal_ayanamsa.unwrap_or(1),
                            ),
                        }
                    } else {
                        ZodiacCalculation::Tropical
                    },
                    sidereal_config: ch.sidereal_config.clone(),
                };
                scan_lunations(check_jd - 0.25, scan_end_jd, &eph, ScanOptions::default())
            });

            for lun in luns {
                if lun.jd < check_jd - 0.25 || lun.jd > scan_end_jd {
                    continue;
                }
                let cat = if lun.is_eclipse {
                    "eclipse"
                } else {
                    "lunation"
                };
                if !chart_category_allowed(&prefs, ov, cat) {
                    continue;
                }
                let sign_idx = lun.sign % 12;
                let sign_name = sign_title_name(sign_idx);
                let house_num = asc_sign_idx.map(|asc_s| ((12 + sign_idx - asc_s) % 12) + 1);
                let lun_name = lunation_label(lun.kind);
                let event_dt = jd_to_datetime_utc(lun.jd);
                let (notify_at_utc, days_until, timing) = make_notify_at(event_dt, lun.jd);

                let (title, body) = if is_client {
                    let loc_desc = match house_num {
                        Some(h) => format!("in their {} ({sign_name})", ordinal_house(h)),
                        None => format!("in {sign_name}"),
                    };
                    (
                        format!("{display_name} • {lun_name} ({sign_name})"),
                        format!("{display_name} has a {lun_name} {loc_desc} {timing}; check in?"),
                    )
                } else {
                    let ecl = if lun.is_eclipse {
                        " Eclipses are traditionally read as unsettling turning points; observe what shifts before forcing decisions."
                    } else {
                        ""
                    };
                    let body_txt = match house_num {
                        Some(h) => format!(
                            "{lun_name} {timing} in your {} ({sign_name}) — {}{ecl}",
                            ordinal_house(h),
                            personal_house_guidance(h)
                        ),
                        None => format!(
                            "{lun_name} {timing} in {sign_name} — take a quiet moment to note what is shifting.{ecl}"
                        ),
                    };
                    (format!("{lun_name} in {sign_name}"), body_txt)
                };

                let kind = lun_name.replace(' ', "_").to_ascii_lowercase();
                let id = format!("lun:{}:{}:{kind}:{:.2}", case_ref.id, ch.id, lun.jd);
                let l10n = match (is_client, house_num.is_some()) {
                    (true, true) => ("alertClientLunationTitle", "alertClientLunationBodyHouse"),
                    (true, false) => ("alertClientLunationTitle", "alertClientLunationBody"),
                    (false, true) => ("alertLunationTitle", "alertLunationBodyHouse"),
                    (false, false) => ("alertLunationTitle", "alertLunationBody"),
                };
                let args = msg_args([("name", display_name), ("kind", &kind), ("sign", sign_name)], house_num);
                let sev = if lun.is_eclipse { "major" } else { "notable" };
                push_alert(
                    id,
                    cat,
                    audience,
                    sev,
                    case_ref,
                    ch,
                    title,
                    body,
                    event_dt,
                    lun.jd,
                    notify_at_utc,
                    days_until,
                    house_num,
                    Some(sign_name),
                    format!(
                        "parabola://v1/cases/{}/charts/{}?jd={:.5}",
                        case_ref.id, ch.id, lun.jd
                    ),
                    (l10n.0, l10n.1, args),
                );
            }
        }

        // 2. Stations
        if chart_category_allowed(&prefs, ov, "station") {
            let stations = station_cache.entry(eph_key.clone()).or_insert_with(|| {
                scan_stations_window(
                    check_jd,
                    scan_end_jd,
                    ch.sidereal_ayanamsa,
                    ch.sidereal_config.as_ref(),
                )
            });
            for st in stations {
                let sign_name = sign_title_name(st.sign_idx);
                let house_num = asc_sign_idx.map(|asc_s| ((12 + st.sign_idx - asc_s) % 12) + 1);
                let event_dt = jd_to_datetime_utc(st.jd);
                let (notify_at_utc, days_until, timing) = make_notify_at(event_dt, st.jd);

                let (title, body) = if is_client {
                    let loc = match house_num {
                        Some(h) => format!("in their {} ({sign_name})", ordinal_house(h)),
                        None => format!("in {sign_name}"),
                    };
                    (
                        format!(
                            "{display_name} • {} Stations {}",
                            st.body_name, st.direction
                        ),
                        format!(
                            "{display_name}'s chart sees {} station {} {loc} {timing}; check in?",
                            st.body_name, st.direction
                        ),
                    )
                } else {
                    let loc = match house_num {
                        Some(h) => format!("your {} ({sign_name})", ordinal_house(h)),
                        None => format!("{sign_name}"),
                    };
                    (
                        format!("{} Stations {} in {sign_name}", st.body_name, st.direction),
                        format!(
                            "{} stations {} {timing} in {loc} — pause before rushing key decisions.",
                            st.body_name, st.direction
                        ),
                    )
                };

                let id = format!("sta:{}:{}:{}:{:.2}", case_ref.id, ch.id, st.body_id, st.jd);
                let l10n = match (is_client, house_num.is_some()) {
                    (true, true) => ("alertClientStationTitle", "alertClientStationBodyHouse"),
                    (true, false) => ("alertClientStationTitle", "alertClientStationBody"),
                    (false, true) => ("alertStationTitle", "alertStationBodyHouse"),
                    (false, false) => ("alertStationTitle", "alertStationBody"),
                };
                let direction = st.direction.to_ascii_lowercase();
                let args = msg_args(
                    [("name", display_name), ("body", st.body_name), ("direction", &direction), ("sign", sign_name)],
                    house_num,
                );
                let sev = if st.body_id == SE_MERCURY as i32 {
                    "notable"
                } else {
                    "major"
                };
                push_alert(
                    id,
                    "station",
                    audience,
                    sev,
                    case_ref,
                    ch,
                    title,
                    body,
                    event_dt,
                    st.jd,
                    notify_at_utc,
                    days_until,
                    house_num,
                    Some(sign_name),
                    format!(
                        "parabola://v1/cases/{}/charts/{}?jd={:.5}",
                        case_ref.id, ch.id, st.jd
                    ),
                    (l10n.0, l10n.1, args),
                );
            }
        }

        // 3. Lifecycle Returns & Major Outer Transits (fast cached outer longitude table)
        let want_ret =
            chart_category_allowed(&prefs, ov, "lifecycle_return") && check_jd > ch.jd_ut + 120.0;
        let want_tr =
            chart_category_allowed(&prefs, ov, "major_transit") && check_jd > ch.jd_ut + 30.0;
        if (want_ret || want_tr)
            && let Some(ref analysis) = analysis_opt
        {
            let outer_bodies = [
                SE_JUPITER as i32,
                SE_SATURN as i32,
                SE_URANUS as i32,
                SE_NEPTUNE as i32,
                SE_PLUTO as i32,
                SE_TRUE_NODE as i32,
                SE_CHIRON as i32,
            ];
            for &ipl in &outer_bodies {
                let samples = outer_pos_cache
                    .entry((eph_key.clone(), ipl))
                    .or_insert_with(|| {
                        let step = 3.0;
                        let mut pts = Vec::new();
                        let mut t = check_jd - 2.0;
                        while t <= scan_end_jd + 3.0 {
                            if let Some((lon, _)) = sample_body_lon_speed(
                                t,
                                ipl,
                                ch.sidereal_ayanamsa,
                                ch.sidereal_config.as_ref(),
                            ) {
                                pts.push((t, lon));
                            }
                            t += step;
                        }
                        pts
                    })
                    .clone();

                // Check lifecycle return targets
                if want_ret {
                    let targets: &[(f64, &str, &str)] = if ipl == SE_SATURN as i32 {
                        &[
                            (0.0, "Saturn Return", "saturn-return"),
                            (180.0, "Saturn Opposition", "saturn-opposition"),
                            (90.0, "Saturn Square", "saturn-square"),
                            (270.0, "Saturn Square", "saturn-square"),
                        ]
                    } else if ipl == SE_JUPITER as i32 {
                        &[(0.0, "Jupiter Return", "jupiter-return")]
                    } else if ipl == SE_URANUS as i32 {
                        &[(180.0, "Uranus Opposition", "uranus-opposition")]
                    } else if ipl == SE_TRUE_NODE as i32 {
                        &[(0.0, "Nodal Return", "nodal-return")]
                    } else if ipl == SE_CHIRON as i32 {
                        &[(0.0, "Chiron Return", "chiron-return")]
                    } else {
                        &[]
                    };

                    if let Some(natal_p) = analysis.planets.iter().find(|p| p.id == ipl) {
                        for &(ang, ret_name, kb_slug) in targets {
                            let tgt_lon = normalize_deg(natal_p.lon + ang);
                            if let Some(exact_jd) = scan_exact_longitude_pass(
                                &samples,
                                tgt_lon,
                                ipl,
                                ch.sidereal_ayanamsa,
                                ch.sidereal_config.as_ref(),
                            ) && exact_jd >= check_jd - 2.0
                                && exact_jd <= scan_end_jd
                            {
                                let sign_idx = ((tgt_lon / 30.0).floor() as u8) % 12;
                                let sign_name = sign_title_name(sign_idx);
                                let house_num =
                                    asc_sign_idx.map(|asc_s| ((12 + sign_idx - asc_s) % 12) + 1);
                                let event_dt = jd_to_datetime_utc(exact_jd);
                                let (notify_at_utc, days_until, timing) =
                                    make_notify_at(event_dt, exact_jd);

                                let (title, body) = if is_client {
                                    let tail = if days_until > 0 {
                                        "is coming up; check in?".to_string()
                                    } else {
                                        format!("is {timing}; check in?")
                                    };
                                    (
                                        format!("{display_name} • {ret_name}"),
                                        format!("{display_name}'s {ret_name} {tail}"),
                                    )
                                } else {
                                    let house_phrase =
                                        house_num.map(ordinal_house).unwrap_or("natal chart");
                                    (
                                        format!("Your {ret_name} ({sign_name})"),
                                        format!(
                                            "Your {ret_name} hits exact {timing} in your {house_phrase} ({sign_name}) — {}",
                                            lifecycle_working_line(kb_slug)
                                        ),
                                    )
                                };

                                let l10n = match (is_client, days_until > 0) {
                                    (true, true) => ("alertClientReturnTitle", "alertClientReturnSoonBody"),
                                    (true, false) => ("alertClientReturnTitle", "alertClientReturnBody"),
                                    (false, _) => ("alertReturnTitle", "alertReturnBody"),
                                };
                                let kind = kb_slug.replace('-', "_");
                                let args = msg_args(
                                    [("name", display_name), ("kind", &kind), ("sign", sign_name)],
                                    house_num,
                                );
                                let id = format!(
                                    "ret:{}:{}:{}:{:.1}",
                                    case_ref.id,
                                    ch.id,
                                    ret_name.replace(' ', "_").to_ascii_lowercase(),
                                    exact_jd
                                );
                                push_alert(
                                    id,
                                    "lifecycle_return",
                                    audience,
                                    "major",
                                    case_ref,
                                    ch,
                                    title,
                                    body,
                                    event_dt,
                                    exact_jd,
                                    notify_at_utc,
                                    days_until,
                                    house_num,
                                    Some(sign_name),
                                    // Opens this person's chart at the return (in their
                                    // case); `kb` keeps the article one tap away.
                                    format!(
                                        "parabola://v1/cases/{}/charts/{}?jd={:.5}&kb=transits/{kb_slug}",
                                        case_ref.id, ch.id, exact_jd
                                    ),
                                    (l10n.0, l10n.1, args),
                                );
                            }
                        }
                    }
                }

                // Major outer hard transits to personal natal points
                if want_tr && ipl != SE_TRUE_NODE as i32 && ipl != SE_CHIRON as i32 {
                    // Personal planets, angles (when the time is known) and chosen midpoints.
                    let natal_pts: Vec<(String, f64)> = BASE_TRANSIT_TARGETS
                        .iter()
                        .chain(NATAL_ANGLE_TARGETS)
                        .chain(&prefs.midpoint_targets)
                        .filter_map(|&pid| analysis.planets.iter().find(|p| p.id == pid))
                        .map(|np| (np.name.clone(), np.lon))
                        .collect();

                    let aspects = [
                        (0.0, "conjunct"),
                        (90.0, "square"),
                        (180.0, "opposite"),
                        (270.0, "square"),
                    ];
                    let t_name = body_display_name(ipl);
                    for (pt_name, pt_lon) in natal_pts {
                        for &(ang, asp_word) in &aspects {
                            let tgt_lon = normalize_deg(pt_lon + ang);
                            if let Some(exact_jd) = scan_exact_longitude_pass(
                                &samples,
                                tgt_lon,
                                ipl,
                                ch.sidereal_ayanamsa,
                                ch.sidereal_config.as_ref(),
                            ) && exact_jd >= check_jd - 1.0
                                && exact_jd <= scan_end_jd
                            {
                                let sign_idx = ((tgt_lon / 30.0).floor() as u8) % 12;
                                let sign_name = sign_title_name(sign_idx);
                                let house_num =
                                    asc_sign_idx.map(|asc_s| ((12 + sign_idx - asc_s) % 12) + 1);
                                let event_dt = jd_to_datetime_utc(exact_jd);
                                let (notify_at_utc, days_until, timing) =
                                    make_notify_at(event_dt, exact_jd);

                                let (line_id, line) = transit_working_line(t_name, ang != 0.0);
                                let l10n = if is_client {
                                    ("alertClientTransitTitle", "alertClientTransitBody")
                                } else {
                                    ("alertTransitTitle", "alertTransitBody")
                                };
                                let args = msg_args(
                                    [
                                        ("name", display_name),
                                        ("body", t_name),
                                        ("aspect", asp_word),
                                        ("point", &pt_name),
                                        ("sign", sign_name),
                                        ("line", line_id),
                                    ],
                                    house_num,
                                );
                                let (title, body) = if is_client {
                                    (
                                        format!("{display_name} • {t_name} {asp_word} {pt_name}"),
                                        format!(
                                            "{display_name} has transiting {t_name} {asp_word} natal {pt_name} {timing}; check in?"
                                        ),
                                    )
                                } else {
                                    (
                                        format!("Transit {t_name} {asp_word} natal {pt_name}"),
                                        format!(
                                            "Transiting {t_name} peaks {asp_word} your natal {pt_name} in {sign_name} {timing} — {line}"
                                        ),
                                    )
                                };

                                let id = format!(
                                    "tr:{}:{}:{}:{}:{}:{:.1}",
                                    case_ref.id,
                                    ch.id,
                                    ipl,
                                    pt_name.to_ascii_lowercase(),
                                    asp_word,
                                    exact_jd
                                );
                                push_alert(
                                    id,
                                    "major_transit",
                                    audience,
                                    "notable",
                                    case_ref,
                                    ch,
                                    title,
                                    body,
                                    event_dt,
                                    exact_jd,
                                    notify_at_utc,
                                    days_until,
                                    house_num,
                                    Some(sign_name),
                                    format!(
                                        "parabola://v1/cases/{}/charts/{}?jd={:.5}",
                                        case_ref.id, ch.id, exact_jd
                                    ),
                                    (l10n.0, l10n.1, args),
                                );
                            }
                        }
                    }
                }
            }
        }

        // 3b. Varga Ingresses (modern divisional transits; opt-in by category).
        // D9: the varga lagna and its 7th (marriage); D10: the lagna and its
        // 10th (career). Geometric ingress only — interpretation and sources
        // live in `kb://transits/transits-to-varga-charts`.
        if chart_category_allowed(&prefs, ov, "varga_ingress")
            && ch.jd_ut > 0.0
            && check_jd > ch.jd_ut + 30.0
            && let Some(ref analysis) = analysis_opt
        {
            let conv = ch.varga_conventions.clone().unwrap_or_default();
            for (div, offsets) in [
                (VargaDivision::D9, [0usize, 6usize]),
                (VargaDivision::D10, [0usize, 9usize]),
            ] {
                let asc_sign = compute_varga_position(analysis.asc, div, &conv).0;
                let targets: Vec<(VargaDivision, usize)> = offsets
                    .iter()
                    .map(|&o| (div, (asc_sign + o) % 12))
                    .collect();
                for ev in find_varga_ingress_events(
                    check_jd,
                    scan_end_jd,
                    &DEFAULT_VARGA_INGRESS_BODIES,
                    &targets,
                    &conv,
                    analysis,
                ) {
                    let house_num = house_from_varga_lagna(ev.target_sign, asc_sign);
                    let house_name = ordinal_house(house_num);
                    let sign_name = sign_title_name(ev.target_sign as u8);
                    let event_dt = jd_to_datetime_utc(ev.jd_ut);
                    let (notify_at_utc, days_until, timing) = make_notify_at(event_dt, ev.jd_ut);
                    let title = format!("{} enters {} {}", ev.body_name, div.code(), house_name);
                    let body = format!(
                        "{} enters the {} from the {} lagna in {} {} — divisional transit (modern practice)",
                        ev.body_name, house_name, div.code(), sign_name, timing
                    );
                    let id = format!(
                        "ving:{}:{}:{}:{}:{}:{:.3}",
                        case_ref.id, ch.id, div.code(), ev.body_id, ev.target_sign, ev.jd_ut
                    );
                    let args = msg_args(
                        [
                            ("name", display_name),
                            ("body", ev.body_name.as_str()),
                            ("varga", div.code()),
                            ("sign", sign_name),
                        ],
                        Some(house_num),
                    );
                    push_alert(
                        id,
                        "varga_ingress",
                        audience,
                        "notable",
                        case_ref,
                        ch,
                        title,
                        body,
                        event_dt,
                        ev.jd_ut,
                        notify_at_utc,
                        days_until,
                        Some(house_num),
                        Some(sign_name),
                        format!(
                            "parabola://v1/cases/{}/charts/{}?jd={:.5}&varga={}",
                            case_ref.id, ch.id, ev.jd_ut, div.code()
                        ),
                        ("alertVargaIngressTitle", "alertVargaIngressBody", args),
                    );
                }
            }
        }

        // 4. Zodiacal Releasing Shifts (L1 + L2)
        if chart_category_allowed(&prefs, ov, "zr_shift") && ch.has_houses && ch.jd_ut > 0.0 {
            let age_years = ((scan_end_jd - ch.jd_ut) / 365.25).max(5.0) + 15.0;
            let span_years = age_years.clamp(15.0, 140.0);
            for &lot_idx in &prefs.zr_lots {
                let Some(lot_enum) = lot_from_index(lot_idx) else {
                    continue;
                };
                let lot_name = format!("{lot_enum:?}");
                if let Ok((l1, l2)) = zr_periods_for_chart_lot_with_sidereal(
                    ch.jd_ut,
                    natal_lat,
                    natal_lon,
                    ch.hsys.chars().next().unwrap_or('W') as i32,
                    span_years,
                    lot_idx,
                    ch.sidereal_ayanamsa,
                    ch.sidereal_config.as_ref(),
                    &[],
                ) {
                    let periods = if prefs.zr_min_level <= 1 {
                        l1.into_iter().collect::<Vec<_>>()
                    } else {
                        l1.into_iter().chain(l2).collect::<Vec<_>>()
                    };
                    for p in periods {
                        if p.start_jd < check_jd || p.start_jd > scan_end_jd {
                            continue;
                        }
                        let sign_idx = p.sign as u8;
                        let sign_name = sign_name_str(p.sign);
                        let house_num =
                            asc_sign_idx.map(|asc_s| ((12 + sign_idx - asc_s) % 12) + 1);
                        let event_dt = p.start.and_utc();
                        let (notify_at_utc, days_until, timing) =
                            make_notify_at(event_dt, p.start_jd);
                        let lb_note = if p.is_lob {
                            " (Loosing of the Bond)"
                        } else {
                            ""
                        };

                        let (title, body) = if is_client {
                            (
                                format!(
                                    "{display_name} • ZR {lot_name} L{} ({sign_name})",
                                    p.level
                                ),
                                format!(
                                    "{display_name} enters a new ZR {lot_name} L{} period in {sign_name}{lb_note} {timing}; check in?",
                                    p.level
                                ),
                            )
                        } else {
                            let h_desc = house_num
                                .map(|h| format!(" (activating your {})", ordinal_house(h)))
                                .unwrap_or_default();
                            (
                                format!("ZR {lot_name} L{} shift -> {sign_name}{lb_note}", p.level),
                                format!(
                                    "Your Zodiacal Releasing from {lot_name} enters a Level {} period in {sign_name}{h_desc}{lb_note} {timing}.",
                                    p.level
                                ),
                            )
                        };

                        let l10n = if is_client {
                            ("alertClientZrTitle", "alertClientZrBody")
                        } else {
                            ("alertZrTitle", "alertZrBody")
                        };
                        let level = p.level.to_string();
                        let args = msg_args(
                            [
                                ("name", display_name),
                                ("lot", &lot_name),
                                ("level", &level),
                                ("sign", sign_name),
                                ("lb", if p.is_lob { "1" } else { "" }),
                            ],
                            house_num,
                        );
                        let id = format!(
                            "zr:{}:{}:{}:l{}:{:.2}",
                            case_ref.id, ch.id, lot_idx, p.level, p.start_jd
                        );
                        let sev = if p.level == 1 || p.is_lob {
                            "major"
                        } else {
                            "notable"
                        };
                        push_alert(
                            id,
                            "zr_shift",
                            audience,
                            sev,
                            case_ref,
                            ch,
                            title,
                            body,
                            event_dt,
                            p.start_jd,
                            notify_at_utc,
                            days_until,
                            house_num,
                            Some(sign_name),
                            format!(
                                "parabola://v1/cases/{}/charts/{}?tab=zr&lot={}",
                                case_ref.id, ch.id, lot_idx
                            ),
                            (l10n.0, l10n.1, args),
                        );
                    }
                }
            }
        }

        // 4b. Vedic Dasha Shifts (Vimshottari / Yogini)
        if chart_category_allowed(&prefs, ov, "dasha_shift") && ch.jd_ut > 0.0 {
            let systems: Vec<crate::dasha::DashaSystem> = match prefs.dasha_system.as_str() {
                "yogini" => vec![crate::dasha::DashaSystem::Yogini],
                "both" => vec![
                    crate::dasha::DashaSystem::Vimshottari,
                    crate::dasha::DashaSystem::Yogini,
                ],
                _ => vec![crate::dasha::DashaSystem::Vimshottari],
            };
            let year_basis = crate::dasha::DashaYearBasis::parse_loose(&prefs.dasha_year_basis)
                .unwrap_or(crate::dasha::DashaYearBasis::Tropical3652422);
            for sys in systems {
                if let Ok(transitions) = crate::dasha::collect_dasha_transitions_in_window(
                    ch.jd_ut,
                    sys,
                    year_basis,
                    prefs.dasha_min_level,
                    check_jd,
                    scan_end_jd,
                    ch.sidereal_ayanamsa,
                    ch.sidereal_config.as_ref(),
                ) {
                    let sys_title = match sys {
                        crate::dasha::DashaSystem::Vimshottari => "Vimshottari",
                        crate::dasha::DashaSystem::Yogini => "Yogini",
                        crate::dasha::DashaSystem::Ashtottari => "Ashtottari",
                        crate::dasha::DashaSystem::DwisaptatiSama => "Dwisaptati Sama",
                        crate::dasha::DashaSystem::ShattrimshatSama => "Shattrimshat Sama",
                    };
                    for p in transitions {
                        let event_dt = jd_to_datetime_utc(p.start_jd);
                        let (notify_at_utc, days_until, timing) =
                            make_notify_at(event_dt, p.start_jd);
                        let level_lbl = crate::dasha::dasha_level_label(p.level);
                        let lord_display = match &p.yogini_name {
                            Some(y) => format!("{y} ({})", p.lord),
                            None => p.lord.clone(),
                        };
                        let (title, body) = if is_client {
                            (
                                format!("{display_name} • {sys_title} {level_lbl}: {}", p.path),
                                format!(
                                    "{display_name}'s {sys_title} {level_lbl} shifts into {lord_display} ({}) {timing}; check in?",
                                    p.path
                                ),
                            )
                        } else {
                            (
                                format!("{sys_title} {level_lbl} shifts to {}", p.path),
                                format!(
                                    "Your {sys_title} {level_lbl} shifts into {lord_display} ({}) {timing}.{}",
                                    p.path,
                                    dasha_working_line(&p.lord)
                                ),
                            )
                        };
                        let l10n = if is_client {
                            ("alertClientDashaTitle", "alertClientDashaBody")
                        } else {
                            ("alertDashaTitle", "alertDashaBody")
                        };
                        let level = p.level.to_string();
                        let args = msg_args(
                            [
                                ("name", display_name),
                                ("system", sys_title),
                                ("level", &level),
                                ("path", &p.path),
                                ("lord", &p.lord),
                                ("lordDisplay", &lord_display),
                            ],
                            None,
                        );
                        let id = format!(
                            "dasha:{}:{}:{}:l{}:{}:{:.2}",
                            case_ref.id,
                            ch.id,
                            sys.id(),
                            p.level,
                            p.path.replace(' ', "_").to_ascii_lowercase(),
                            p.start_jd
                        );
                        let sev = match p.level {
                            1 => "major",
                            2 => "notable",
                            _ => "info",
                        };
                        push_alert(
                            id,
                            "dasha_shift",
                            audience,
                            sev,
                            case_ref,
                            ch,
                            title,
                            body,
                            event_dt,
                            p.start_jd,
                            notify_at_utc,
                            days_until,
                            None,
                            None,
                            format!(
                                "parabola://v1/cases/{}/charts/{}?tab=dasha&system={}",
                                case_ref.id,
                                ch.id,
                                sys.id()
                            ),
                            (l10n.0, l10n.1, args),
                        );
                    }
                }
            }
        }
    }

    // 5. Chart-linked Pattern Watch alerts follow the monitored chart they name.
    // (Sky-only watches were delivered globally above, so an empty Vault or a
    // chart-less Vault can still receive any upcoming transit alert.)
    for w in case_watch_alerts {
        let target = active_targets
            .iter()
            .find(|(c, ch, _, _)| {
                w.case_id.as_deref() == Some(c.id.as_str())
                    && w.chart_id
                        .as_deref()
                        .map(|id| id == ch.id.as_str())
                        .unwrap_or(true)
            })
            .copied();
        let Some((case_ref, ch, is_inv, lead_days)) = target else {
            continue;
        };
        let is_client = !is_inv && ch.subject_designation.eq_ignore_ascii_case("client");
        let event_dt = jd_to_datetime_utc(w.peak_jd);
        let notify_dt = event_dt - ChronoDuration::days(lead_days as i64);
        let eff_notify = if notify_dt < now_dt {
            now_dt
        } else {
            notify_dt
        };
        let days_until = calendar_days_between(now_dt, event_dt);
        let timing = timing_phrase(days_until);

        let id = format!("watch:{}:{}:{}", case_ref.id, ch.id, w.id);
        let mut args = w.args;
        let l10n = match (args.is_empty(), is_client) {
            (true, _) => ("", ""),
            (false, true) => ("alertWatchTitle", "alertClientWatchBody"),
            (false, false) => ("alertWatchTitle", "alertWatchBody"),
        };
        if is_client && !args.is_empty() {
            args.insert("name".into(), ch.label.clone());
        }
        let (title, body) = if is_client {
            (
                w.title,
                format!(
                    "{}: pattern watch window peaks {timing}; check in?",
                    ch.label
                ),
            )
        } else {
            (w.title, w.body)
        };
        push_alert(
            id,
            "custom_watch",
            if is_client { "client" } else { "personal" },
            "notable",
            case_ref,
            ch,
            title,
            body,
            event_dt,
            w.peak_jd,
            eff_notify.to_rfc3339(),
            days_until,
            None,
            None,
            w.deep_link_uri,
            (l10n.0, l10n.1, args),
        );
    }

    // 6. PARABOLA Link rules (fired when scripts push data, or by transit timers).
    if prefs.enabled {
        for la in crate::link_store::list_alerts(vault_root) {
            let event_dt = DateTime::from_timestamp(la.at_unix as i64, 0).unwrap_or(now_dt);
            if (now_dt - event_dt).num_days() > 3 || !seen_ids.insert(la.id.clone()) {
                continue;
            }
            alerts.push(AstroAlertItem {
                dismissed: state.dismissed_ids.contains(&la.id),
                delivered: state.delivered_ids.contains_key(&la.id),
                id: la.id,
                category: "link_rule".into(),
                audience: "personal".into(),
                severity: "notable".into(),
                case_id: String::new(),
                chart_id: String::new(),
                chart_label: String::new(),
                title: la.title,
                body: la.body,
                event_utc: event_dt.to_rfc3339(),
                event_jd: la.at_unix / 86_400.0 + 2_440_587.5,
                notify_at_utc: event_dt.to_rfc3339(),
                days_until: 0,
                house_number: None,
                sign_name: None,
                deep_link_uri: "parabola://v1/settings/link".into(),
                // Written by the user's own scripts: shown as written.
                title_key: String::new(),
                body_key: String::new(),
                args: BTreeMap::new(),
            });
        }
    }

    // 7. Custom election reminders (Electional Lab / `parabola elections alert-set`), and the
    // stargazing events the user tapped "Alert me" on, which share the store.
    if prefs.enabled {
        for ea in crate::election_store::list_election_alerts(vault_root) {
            let stargazing = ea.category.starts_with("stargazing");
            if ea.dismissed || (!stargazing && !prefs.categories.elections) {
                continue;
            }
            let notify_jd = ea.target_jd_ut - ea.lead_minutes as f64 / 1440.0;
            // Keep the alert visible for a few days after the moment passes,
            // but do not resurrect long-expired elections.
            if ea.target_jd_ut + 3.0 < check_jd || notify_jd > scan_end_jd {
                continue;
            }
            if !seen_ids.insert(ea.id.clone()) {
                continue;
            }
            let notify_dt = jd_to_datetime_utc(notify_jd);
            let event_dt = jd_to_datetime_utc(ea.target_jd_ut);
            let score = ea.score.map(|s| format!("{s:.1}")).unwrap_or_default();
            // The title is the user's (or the app's, already in their language) and stays as is.
            let args = msg_args([("score", score.as_str()), ("note", ea.note.as_str())], None);
            let mut body = String::new();
            if !score.is_empty() {
                body.push_str(&format!("Fitness score {score}. "));
            }
            if !ea.note.is_empty() {
                body.push_str(&ea.note);
            }
            if body.trim().is_empty() {
                body.push_str(if stargazing { "Clear skies." } else { "Custom election reminder." });
            }
            alerts.push(AstroAlertItem {
                dismissed: state.dismissed_ids.contains(&ea.id),
                delivered: ea.delivered || state.delivered_ids.contains_key(&ea.id),
                id: ea.id.clone(),
                category: if stargazing { "stargazing" } else { "election" }.into(),
                audience: "personal".into(),
                severity: "notable".into(),
                case_id: String::new(),
                chart_id: String::new(),
                chart_label: String::new(),
                title: ea.title.clone(),
                body,
                event_utc: event_dt.to_rfc3339(),
                event_jd: ea.target_jd_ut,
                notify_at_utc: notify_dt.to_rfc3339(),
                days_until: (ea.target_jd_ut - check_jd).round() as i64,
                house_number: None,
                sign_name: None,
                deep_link_uri: if stargazing { STARGAZING_LINK } else { "parabola://v1/observatory/electional_lab" }.into(),
                title_key: String::new(),
                body_key: if stargazing { "alertStargazingNoteBody" } else { "alertElectionBody" }.into(),
                args,
            });
        }
    }

    // 8. Stargazing at the saved place, for the kinds switched on.
    let cats = &prefs.categories;
    let star_kinds: Vec<String> = [
        (cats.planet_parades, "planet_parade"),
        (cats.meteor_showers, "meteor_shower"),
        (cats.milky_way, "milky_way"),
        (cats.dark_weekends, "dark_weekend"),
        (cats.local_eclipses, "eclipse"),
    ]
    .iter()
    .filter(|(on, _)| *on)
    .map(|(_, k)| k.to_string())
    .collect();
    let place = ui_prefs.user_location.as_ref().filter(|l| l.source != "fallback");
    if let (true, false, Some(place)) = (prefs.enabled, star_kinds.is_empty(), place) {
        // shortcut: scans at most 60 days so the bus stays quick; raise it if alerts need more notice.
        let end = check_jd + horizon_f.min(60.0);
        let events = crate::stargazing::stargazing_outlook(check_jd, end, place.lat, place.lon, 4, &star_kinds).unwrap_or_default();
        for ev in events {
            // One alert per kind and night, stable across evaluations.
            let id = format!("stargazing:{}:{}:{}", ev.kind, ev.code, (ev.jd_ut + place.lon / 360.0).floor() as i64);
            if !seen_ids.insert(id.clone()) {
                continue;
            }
            // A few hours ahead, so there is time to plan the evening.
            let notify_jd = ev.jd_ut - 0.25;
            // The app builds its own title from the event's fields, as on the Stargazing screen.
            let event = serde_json::to_string(&ev).unwrap_or_default();
            let args = msg_args([("event", event.as_str()), ("place", place.location_name.as_str())], None);
            alerts.push(AstroAlertItem {
                dismissed: state.dismissed_ids.contains(&id),
                delivered: state.delivered_ids.contains_key(&id),
                category: "stargazing".into(),
                audience: "personal".into(),
                severity: if ev.kind == "eclipse" { "major" } else { "notable" }.into(),
                case_id: String::new(),
                chart_id: String::new(),
                chart_label: String::new(),
                body: format!("From {}.", place.location_name),
                title: ev.title,
                event_utc: jd_to_datetime_utc(ev.jd_ut).to_rfc3339(),
                event_jd: ev.jd_ut,
                notify_at_utc: jd_to_datetime_utc(notify_jd).to_rfc3339(),
                days_until: (ev.jd_ut - check_jd).round() as i64,
                house_number: None,
                sign_name: None,
                deep_link_uri: STARGAZING_LINK.into(),
                id,
                title_key: "stargazingEvent".into(),
                body_key: "alertFromPlace".into(),
                args,
            });
        }
    }

    // 8. Planting by the signs: the evening before each chosen job's next good day.
    if prefs.enabled && prefs.categories.almanac && !prefs.almanac_jobs.is_empty() {
        let tz = ui_prefs
            .user_location
            .as_ref()
            .map_or("UTC", |l| l.timezone.as_str());
        for a in almanac_alerts(&prefs, tz, now_dt) {
            if seen_ids.insert(a.id.clone()) {
                alerts.push(AstroAlertItem {
                    dismissed: state.dismissed_ids.contains(&a.id),
                    delivered: state.delivered_ids.contains_key(&a.id),
                    ..a
                });
            }
        }
    }

    alerts.sort_by(|a, b| {
        a.event_jd
            .partial_cmp(&b.event_jd)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| a.id.cmp(&b.id))
    });

    let quiet_now = is_in_quiet_hours(now_dt, &prefs);
    let mut due_now = Vec::new();
    let mut upcoming_schedule = Vec::new();
    for item in &alerts {
        if item.dismissed {
            continue;
        }
        let snoozed = state
            .snoozed_until_utc
            .get(&item.id)
            .and_then(|s| DateTime::parse_from_rfc3339(s).ok())
            .map(|dt| dt.with_timezone(&Utc) > now_dt)
            .unwrap_or(false);
        if snoozed {
            continue;
        }
        let notify_due = DateTime::parse_from_rfc3339(&item.notify_at_utc)
            .map(|dt| dt.with_timezone(&Utc) <= now_dt)
            .unwrap_or(true);

        if notify_due && !item.delivered && !quiet_now {
            due_now.push(item.clone());
        } else if !item.delivered {
            upcoming_schedule.push(item.clone());
        }
    }

    state.last_evaluated_utc = Some(evaluated_utc.clone());
    // Save ledger best-effort if vault is unlocked/writable; ignore lock errors cleanly.
    let _ = save_ledger_state_in_root(vault_root, &state);

    Ok(NotificationBusSnapshot {
        preferences: prefs,
        monitored_charts,
        alerts,
        due_now,
        upcoming_schedule,
        evaluated_utc,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hard_periods_are_named_and_framed() {
        let (_, sat) = transit_working_line("Saturn", false);
        assert!(sat.contains("traditionally demanding") && sat.contains("passes"));
        assert!(lifecycle_working_line("kb://transits/saturn-return").contains("time-limited"));
        assert!(dasha_working_line("Saturn").contains("patience"));
        assert!(dasha_working_line("Venus").is_empty());
    }
    use crate::cases::{CaseChartInput, create_case_in_dir};
    use crate::ui_theme::set_investigator_profile_in_root;
    use laminar_one::bindings::swe_julday;

    fn make_self_and_client_vault(root: &Path) -> (String, String, String, String) {
        let cases_root = root.join("cases");
        // Self natal chart on 1990-05-12 around 05:15 UTC in London -> Taurus Ascendant, so Libra is Whole Sign House 6.
        let self_case = create_case_in_dir(
            &cases_root,
            "Investigator Self",
            "person",
            "My chart",
            vec![],
            None,
            Some(CaseChartInput {
                label: "Investigator Self".to_string(),
                role: "natal".to_string(),
                year: 1990,
                month: Some(5),
                day: Some(12),
                time_type: "EXACT".to_string(),
                time_str: Some("05:15:00".to_string()),
                location_name: Some("London, UK".to_string()),
                lat: Some(51.5074),
                lon: Some(-0.1278),
                hsys: "W".to_string(),
                subject_designation: Some("self".to_string()),
                ..Default::default()
            }),
        )
        .unwrap();
        let self_chart_id = self_case.charts[0].id.clone();

        // Register investigator profile too
        let _ = set_investigator_profile_in_root(
            root,
            InvestigatorProfile {
                display_name: "Investigator".to_string(),
                case_id: Some(self_case.id.clone()),
                chart_id: Some(self_chart_id.clone()),
                prompt_completed: true,
                ..Default::default()
            },
        );

        // Client chart born 1996-05-10 12:00 London -> Saturn at ~3 Aries (~14 Pisces at Saturn Return ~2026)
        //Wait: born 1997-04-15 (Saturn ~11 Aries): Saturn returns around June 2026!
        let client_case = create_case_in_dir(
            &cases_root,
            "Morgan Client",
            "person",
            "Astrology client",
            vec![],
            None,
            Some(CaseChartInput {
                label: "Morgan".to_string(),
                role: "natal".to_string(),
                year: 1997,
                month: Some(4),
                day: Some(15),
                time_type: "EXACT".to_string(),
                time_str: Some("12:00:00".to_string()),
                location_name: Some("London, UK".to_string()),
                lat: Some(51.5074),
                lon: Some(-0.1278),
                hsys: "W".to_string(),
                subject_designation: Some("client".to_string()),
                alerts_opt_in: Some(false), // Opt-in only!
                ..Default::default()
            }),
        )
        .unwrap();
        let client_chart_id = client_case.charts[0].id.clone();

        (self_case.id, self_chart_id, client_case.id, client_chart_id)
    }

    #[test]
    fn chartless_pattern_watch_fires_global_alert_without_any_chart() {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let tmp = std::env::temp_dir().join(format!("parabola_notify_sky_{nanos}"));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();
        let cases_root = tmp.join("cases");
        fs::create_dir_all(&cases_root).unwrap();

        // Reference 31 Mar 2026: the early-April 2026 Full Moon is 2 days ahead.
        let reference = unsafe { swe_julday(2026, 3, 31, 0.0, SE_GREG_CAL as i32) };
        crate::patterns::save_pattern_watch_in_dir(
            &cases_root,
            crate::patterns::PatternWatchRule {
                id: "sky_full_moon".into(),
                title: "Sky Full Moon".into(),
                enabled: true,
                case_id: None,
                chart_id: None,
                lookahead_days: 30.0,
                query: crate::patterns::CelestialPatternQuery {
                    clauses: vec![crate::patterns::AspectClauseSpec::sky(
                        SE_MOON as i32,
                        SE_SUN as i32,
                        180.0,
                        2.0,
                    )],
                    ..Default::default()
                },
                knowledge_slugs: vec!["kb://lunations/full-moon".to_string()],
                created_utc: "2026-01-01T00:00:00Z".into(),
            },
        )
        .unwrap();

        let snap = evaluate_notification_bus_in_root(&tmp, Some(reference)).unwrap();
        let alert = snap
            .alerts
            .iter()
            .find(|a| a.category == "custom_watch")
            .expect("a sky-only watch must alert with no chart in the Vault");
        assert!(alert.case_id.is_empty());
        assert!(alert.chart_id.is_empty());
        assert!(alert.days_until <= 30);
        assert_eq!((alert.title_key.as_str(), alert.body_key.as_str()), ("alertWatchTitle", "alertWatchBody"));
        assert_eq!(alert.args.get("title").map(String::as_str), Some("Sky Full Moon"));
        assert!(!alert.dismissed);
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn almanac_alerts_are_off_by_default_and_remind_the_evening_before() {
        let tmp = std::env::temp_dir().join(format!("parabola_notify_almanac_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();
        let reference = unsafe { swe_julday(2026, 4, 1, 12.0, SE_GREG_CAL as i32) };

        let snap = evaluate_notification_bus_in_root(&tmp, Some(reference)).unwrap();
        assert!(!snap.preferences.categories.almanac);
        assert!(snap.alerts.iter().all(|a| a.category != "almanac"));

        let mut prefs = load_notification_preferences_in_root(&tmp);
        prefs.categories.almanac = true;
        prefs.almanac_jobs = vec!["plant_root".into(), "not_a_job".into(), "weed".into()];
        save_notification_preferences_in_root(&tmp, prefs).unwrap();
        let snap = evaluate_notification_bus_in_root(&tmp, Some(reference)).unwrap();
        assert_eq!(snap.preferences.almanac_jobs, vec!["plant_root".to_string(), "weed".to_string()]);
        let hits: Vec<_> = snap.alerts.iter().filter(|a| a.category == "almanac").collect();
        assert_eq!(hits.len(), 2, "one reminder per job");
        for a in hits {
            assert!(a.days_until >= 1, "never today: {}", a.id);
            assert!(a.title.starts_with("Tomorrow"));
            assert_eq!((a.title_key.as_str(), a.body_key.as_str()), ("alertAlmanacTitle", "alertAlmanacBody"));
            assert!(a.id.contains(&a.args["job"]) && !a.args["part"].is_empty());
            assert!(a.deep_link_uri.starts_with("parabola://v1/almanac?date="));
            let notify = DateTime::parse_from_rfc3339(&a.notify_at_utc).unwrap();
            let event = DateTime::parse_from_rfc3339(&a.event_utc).unwrap();
            assert_eq!((event - notify).num_hours(), 6, "the evening before");
        }
        let _ = fs::remove_dir_all(&tmp);
    }

    /// Alerts saved or sent before message keys existed still load, with empty keys.
    #[test]
    fn alert_items_without_message_keys_still_deserialize() {
        let old = r#"{"id":"x","category":"lunation","audience":"personal","severity":"info",
            "caseId":"","chartId":"","chartLabel":"","title":"Full Moon in Libra","body":"b",
            "eventUtc":"","eventJd":0.0,"notifyAtUtc":"","daysUntil":1,"deepLinkUri":"",
            "dismissed":false,"delivered":false}"#;
        let a: AstroAlertItem = serde_json::from_str(old).unwrap();
        assert!(a.title_key.is_empty() && a.body_key.is_empty() && a.args.is_empty());
        assert_eq!(a.title, "Full Moon in Libra");
        let json = serde_json::to_string(&a).unwrap();
        assert!(!json.contains("titleKey"), "empty keys stay out of the JSON");
    }

    #[test]
    fn per_chart_alert_categories_override_and_reset() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_notify_cats_{}",
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir_all(&tmp).unwrap();
        let prefs = set_chart_alert_categories_in_root(
            &tmp,
            "c1",
            "ch1",
            Some(vec![
                "Eclipse".into(),
                "major_transit".into(),
                "eclipse".into(),
            ]),
        )
        .unwrap();
        let ov = prefs
            .per_chart_overrides
            .get(&chart_key("c1", "ch1"))
            .unwrap();
        assert_eq!(
            ov.categories_override.as_deref(),
            Some(&["eclipse".to_string(), "major_transit".to_string()][..])
        );
        assert!(chart_category_allowed(&prefs, Some(ov), "eclipse"));
        assert!(!chart_category_allowed(&prefs, Some(ov), "lunation"));

        assert!(
            set_chart_alert_categories_in_root(&tmp, "c1", "ch1", Some(vec!["bogus".into()]))
                .is_err()
        );

        let prefs = set_chart_alert_categories_in_root(&tmp, "c1", "ch1", None).unwrap();
        let ov = prefs
            .per_chart_overrides
            .get(&chart_key("c1", "ch1"))
            .unwrap();
        assert!(ov.categories_override.is_none());
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn investigator_auto_monitored_client_opt_in_and_distinct_copy() {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let tmp = std::env::temp_dir().join(format!("parabola_notify_test_{nanos}"));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();

        let (self_cid, self_chid, client_cid, client_chid) = make_self_and_client_vault(&tmp);

        // Choose JD right on the April 2, 2026 Full Moon in Libra!
        let libra_full_moon_jd = unsafe { swe_julday(2026, 4, 2, 0.0, SE_GREG_CAL as i32) };

        let snap_default =
            evaluate_notification_bus_in_root(&tmp, Some(libra_full_moon_jd)).unwrap();

        // Investigator MUST be monitored automatically; client MUST NOT be monitored until opted in.
        let self_mon = snap_default
            .monitored_charts
            .iter()
            .find(|m| m.chart_id == self_chid)
            .unwrap();
        assert!(self_mon.is_investigator);
        assert!(self_mon.alerts_enabled);

        let client_mon = snap_default
            .monitored_charts
            .iter()
            .find(|m| m.chart_id == client_chid)
            .unwrap();
        assert!(!client_mon.alerts_enabled);
        assert!(
            snap_default
                .alerts
                .iter()
                .all(|a| a.chart_id != client_chid)
        );

        // Verify self chart has a Libra 6th House Full Moon alert with the health/water personal copy
        // (Let's check exact Ascendant sign for self chart first if Taurus: sign 1 -> Libra (sign 6) is house 6!)
        let libra_fm = snap_default
            .alerts
            .iter()
            .find(|a| {
                a.chart_id == self_chid
                    && a.category == "lunation"
                    && a.sign_name.as_deref() == Some("Libra")
            })
            .expect("Expected Libra Full Moon alert for self chart");
        assert_eq!(libra_fm.audience, "personal");
        assert_eq!(libra_fm.house_number, Some(6));
        assert!(libra_fm.body.contains("sixth house (Libra)"));
        assert!(libra_fm.body.contains("drink enough water"));
        // The app renders these in the user's language from keys and raw arguments.
        assert_eq!(libra_fm.title_key, "alertLunationTitle");
        assert_eq!(libra_fm.body_key, "alertLunationBodyHouse");
        assert_eq!(libra_fm.args.get("kind").map(String::as_str), Some("full_moon"));
        assert_eq!(libra_fm.args.get("sign").map(String::as_str), Some("Libra"));
        assert_eq!(libra_fm.args.get("house").map(String::as_str), Some("6"));
        for a in snap_default.alerts.iter().filter(|a| !a.case_id.is_empty()) {
            assert!(!a.title_key.is_empty() && !a.body_key.is_empty(), "unkeyed chart alert {}", a.id);
        }

        // Opt IN client chart and check upcoming Saturn Return alert (~June 2026)
        set_chart_alert_subscription_in_root(&tmp, &client_cid, &client_chid, true, Some(14))
            .unwrap();
        let before_saturn_ret_jd = unsafe { swe_julday(2026, 5, 22, 0.0, SE_GREG_CAL as i32) };
        let snap_client =
            evaluate_notification_bus_in_root(&tmp, Some(before_saturn_ret_jd)).unwrap();

        let sat_ret = snap_client
            .alerts
            .iter()
            .find(|a| {
                a.chart_id == client_chid
                    && a.category == "lifecycle_return"
                    && a.title.contains("Saturn Return")
            })
            .expect("Expected opted-in client Saturn Return alert");
        assert_eq!(sat_ret.audience, "client");
        assert_eq!(
            sat_ret.body,
            "Morgan's Saturn Return is coming up; check in?"
        );
        assert_eq!(sat_ret.body_key, "alertClientReturnSoonBody");
        assert_eq!(sat_ret.args.get("kind").map(String::as_str), Some("saturn_return"));
        assert_eq!(sat_ret.args.get("name").map(String::as_str), Some("Morgan"));

        // Opt OUT self chart -> no more alerts for self
        set_chart_alert_subscription_in_root(&tmp, &self_cid, &self_chid, false, None).unwrap();
        let snap_opt_out =
            evaluate_notification_bus_in_root(&tmp, Some(libra_full_moon_jd)).unwrap();
        assert!(snap_opt_out.alerts.iter().all(|a| a.chart_id != self_chid));

        // Dismiss & mark delivered persistence check
        mark_notifications_delivered_in_root(&tmp, &[sat_ret.id.clone()]).unwrap();
        let snap_after_deliver =
            evaluate_notification_bus_in_root(&tmp, Some(before_saturn_ret_jd)).unwrap();
        assert!(
            snap_after_deliver
                .due_now
                .iter()
                .all(|a| a.id != sat_ret.id)
        );
        dismiss_notification_in_root(&tmp, &sat_ret.id).unwrap();
        let snap_after_dismiss =
            evaluate_notification_bus_in_root(&tmp, Some(before_saturn_ret_jd)).unwrap();
        assert!(
            snap_after_dismiss
                .alerts
                .iter()
                .find(|a| a.id == sat_ret.id)
                .is_some_and(|a| a.dismissed)
        );

        let _ = fs::remove_dir_all(&tmp);
    }

    /// Alerts enabled on one synced device must win over another device's stale local
    /// override: only the chart file travels between devices.
    #[test]
    fn synced_chart_flag_overrides_stale_local_alert_override() {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let tmp = std::env::temp_dir().join(format!("parabola_notify_sync_{nanos}"));
        fs::create_dir_all(&tmp).unwrap();
        let (_, _, client_cid, client_chid) = make_self_and_client_vault(&tmp);

        // Device B once switched this chart off: its local file says "off".
        set_chart_alert_subscription_in_root(&tmp, &client_cid, &client_chid, false, None).unwrap();
        // Device A switches it on; only the chart file arrives here via sync.
        update_chart_metadata_in_dir(
            &tmp.join("cases"),
            &client_cid,
            &client_chid,
            None,
            Some(Some(true)),
            None,
            None,
        )
        .unwrap();

        let key = chart_key(&client_cid, &client_chid);
        let prefs = load_notification_preferences_in_root(&tmp);
        assert_eq!(
            prefs.per_chart_overrides.get(&key).and_then(|o| o.enabled),
            Some(true)
        );
        let snap = evaluate_notification_bus_in_root(&tmp, None).unwrap();
        let mon = snap
            .monitored_charts
            .iter()
            .find(|m| m.chart_id == client_chid)
            .unwrap();
        assert!(
            mon.alerts_enabled,
            "chart enabled on another device must be monitored here"
        );
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn dasha_shift_alerts_fire_within_horizon_and_respect_subscribe_toggle() {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let tmp = std::env::temp_dir().join(format!("parabola_dasha_notify_test_{nanos}"));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();

        let (_self_cid, _self_chid, client_cid, client_chid) = make_self_and_client_vault(&tmp);
        let client_case = get_case_in_dir(&tmp.join("cases"), &client_cid).unwrap();
        let client_chart = client_case
            .charts
            .iter()
            .find(|c| c.id == client_chid)
            .unwrap();
        let natal_jd = client_chart.jd_ut;
        let transitions = crate::dasha::collect_dasha_transitions_in_window(
            natal_jd,
            crate::dasha::DashaSystem::Vimshottari,
            crate::dasha::DashaYearBasis::Tropical3652422,
            3,
            natal_jd + 1000.0,
            natal_jd + 10000.0,
            client_chart.sidereal_ayanamsa,
            client_chart.sidereal_config.as_ref(),
        )
        .unwrap();
        let target_shift = transitions
            .iter()
            .find(|p| p.level <= 2)
            .expect("expected Vimshottari L1/L2 transition in window");

        let prefs = subscribe_chart_dasha_alerts_in_root(
            &tmp,
            &client_cid,
            &client_chid,
            true,
            Some("vimshottari"),
            Some(2),
            Some("tropical_365_2422"),
            Some(7),
        )
        .unwrap();
        assert!(prefs.categories.dasha_shifts);

        let check_jd = target_shift.start_jd - 3.0;
        let snap = evaluate_notification_bus_in_root(&tmp, Some(check_jd)).unwrap();
        let hit = snap
            .alerts
            .iter()
            .find(|a| a.chart_id == client_chid && a.category == "dasha_shift")
            .expect("expected client dasha_shift alert within horizon");
        assert_eq!(hit.audience, "client");
        assert!(hit.title.contains("Vimshottari"));
        assert!(hit.deep_link_uri.contains("tab=dasha"));

        // Unsubscribing Dasha alerts removes dasha_shift for this chart without removing client subscription
        let _ = subscribe_chart_dasha_alerts_in_root(
            &tmp,
            &client_cid,
            &client_chid,
            false,
            None,
            None,
            None,
            None,
        )
        .unwrap();
        let snap_off = evaluate_notification_bus_in_root(&tmp, Some(check_jd)).unwrap();
        assert!(
            snap_off
                .alerts
                .iter()
                .all(|a| !(a.chart_id == client_chid && a.category == "dasha_shift"))
        );

        let _ = fs::remove_dir_all(&tmp);
    }
    #[test]
    fn election_alert_surfaces_and_is_marked_delivered() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_notif_election_test_{}",
            std::process::id()
        ));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();

        let target = 2_460_000.0;
        let alert = crate::election_store::ElectionAlert {
            id: "election-test".into(),
            title: "Best marriage election".into(),
            category: "marriage".into(),
            target_jd_ut: target,
            target_utc: "2026-01-01T12:00:00Z".into(),
            lead_minutes: 120,
            created_utc: "2025-12-01T00:00:00Z".into(),
            note: "Auto-saved from the Electional Lab.".into(),
            delivered: false,
            dismissed: false,
            score: Some(78.5),
        };
        crate::election_store::upsert_election_alert(&tmp, alert).unwrap();

        // 3 days before the election: the reminder window (2h lead) is clear.
        let check_jd = target - 3.0;
        let snap = evaluate_notification_bus_in_root(&tmp, Some(check_jd)).unwrap();
        let hit = snap
            .alerts
            .iter()
            .find(|a| a.id == "election-test")
            .expect("election reminder should be in the bus snapshot");
        assert_eq!(hit.category, "election");
        assert!(hit.title.contains("marriage"));
        assert!(hit.body.contains("78.5"));
        assert_eq!(hit.body_key, "alertElectionBody");
        assert_eq!(hit.args.get("score").map(String::as_str), Some("78.5"));
        assert!(
            snap.upcoming_schedule
                .iter()
                .any(|a| a.id == "election-test")
        );

        // At the delivery moment it becomes due now.
        let snap_due = evaluate_notification_bus_in_root(&tmp, Some(target - 1.0 / 24.0)).unwrap();
        assert!(snap_due.due_now.iter().any(|a| a.id == "election-test"));

        // Marking delivered mirrors into the election store.
        mark_notifications_delivered_in_root(&tmp, &["election-test".into()]).unwrap();
        assert!(
            crate::election_store::due_election_alerts(&tmp, target)
                .iter()
                .all(|a| a.id != "election-test")
        );
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn varga_ingress_alerts_are_opt_in_and_link_to_the_varga_chart() {
        use crate::vedic::varga::VargaDivision;
        use crate::vedic::varga_transits::{
            DEFAULT_VARGA_INGRESS_BODIES, VargaTransitOverlayRequest, compute_varga_transit_overlay,
        };

        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let tmp = std::env::temp_dir().join(format!("parabola_varga_notify_test_{nanos}"));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();

        let (self_cid, self_chid, _, _) = make_self_and_client_vault(&tmp);
        assert!(
            !load_notification_preferences_in_root(&tmp)
                .categories
                .varga_ingresses,
            "divisional transit alerts are off until asked for"
        );
        let case = get_case_in_dir(&tmp.join("cases"), &self_cid).unwrap();
        let ch = case.charts.iter().find(|c| c.id == self_chid).unwrap();
        let conv = ch.varga_conventions.clone().unwrap_or_default();
        let natal = compute_full_chart_analysis_with_sidereal(
            ch.jd_ut,
            ch.lat.unwrap_or(0.0),
            ch.lon.unwrap_or(0.0),
            &ch.hsys,
            ch.sidereal_ayanamsa,
            ch.sidereal_config.as_ref(),
            &[],
        )
        .unwrap();
        let start = ch.jd_ut + 100.0;
        let overlay = compute_varga_transit_overlay(&VargaTransitOverlayRequest {
            natal: &natal,
            transit_jd_ut: start,
            division: VargaDivision::D9,
            conventions: &conv,
            window: (start, start + 1200.0),
            bodies: &[],
            ingress_bodies: &DEFAULT_VARGA_INGRESS_BODIES,
        });
        let ev = overlay
            .ingresses
            .first()
            .expect("a transit must enter a D9 lagna/7th sign within ~3 years");
        let check_jd = ev.jd_ut - 3.0;

        // Off by default: even an auto-monitored self chart gets no varga alerts.
        let snap_off = evaluate_notification_bus_in_root(&tmp, Some(check_jd)).unwrap();
        assert!(
            snap_off
                .alerts
                .iter()
                .all(|a| a.category != "varga_ingress")
        );

        // Opting in by category (also exercises ALERT_CATEGORIES validation).
        let prefs = set_chart_alert_categories_in_root(
            &tmp,
            &self_cid,
            &self_chid,
            Some(vec!["varga_ingress".into()]),
        )
        .unwrap();
        assert!(chart_category_allowed(
            &prefs,
            prefs.per_chart_overrides.get(&chart_key(&self_cid, &self_chid)),
            "varga_ingress"
        ));
        let snap = evaluate_notification_bus_in_root(&tmp, Some(check_jd)).unwrap();
        let varga_alerts: Vec<_> = snap
            .alerts
            .iter()
            .filter(|a| a.category == "varga_ingress" && a.chart_id == self_chid)
            .collect();
        assert!(
            varga_alerts.iter().any(|a| a.args.get("varga").map(String::as_str) == Some("D10")),
            "D10 lagna/10th ingresses must also be watched"
        );
        let hit = varga_alerts
            .iter()
            .find(|a| a.args.get("varga").map(String::as_str) == Some("D9"))
            .expect("opted-in chart must receive the D9 varga_ingress alert");
        assert!(hit.id.starts_with("ving:"));
        assert_eq!(hit.title_key, "alertVargaIngressTitle");
        assert_eq!(hit.body_key, "alertVargaIngressBody");
        assert_eq!(hit.args.get("varga").map(String::as_str), Some("D9"));
        assert!(hit.deep_link_uri.contains("varga=D9"));
        assert!(hit.title.contains("D9") && hit.body.contains("modern practice"));

        let _ = fs::remove_dir_all(&tmp);
    }
}
