//! On-disk store for election alerts (`<vault>/election_alerts.json`).
//!
//! An alert is a reminder for a custom election (a moment the user chose) or a
//! best election found by the search. The daemon/GUI delivers it when
//! `target_jd_ut` minus `lead_minutes` is reached.

use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ElectionAlert {
    pub id: String,
    pub title: String,
    /// "custom" or an election category label.
    pub category: String,
    pub target_jd_ut: f64,
    pub target_utc: String,
    pub lead_minutes: u32,
    pub created_utc: String,
    #[serde(default)]
    pub note: String,
    #[serde(default)]
    pub delivered: bool,
    #[serde(default)]
    pub dismissed: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub score: Option<f64>,
}

pub fn election_alerts_path(root: &Path) -> PathBuf {
    root.join("election_alerts.json")
}

pub fn list_election_alerts(root: &Path) -> Vec<ElectionAlert> {
    std::fs::read(election_alerts_path(root))
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default()
}

pub fn save_election_alerts(root: &Path, alerts: &[ElectionAlert]) -> Result<(), String> {
    let path = election_alerts_path(root);
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let json = serde_json::to_vec_pretty(alerts).map_err(|e| e.to_string())?;
    std::fs::write(&path, json).map_err(|e| e.to_string())
}

pub fn upsert_election_alert(
    root: &Path,
    alert: ElectionAlert,
) -> Result<Vec<ElectionAlert>, String> {
    let mut alerts = list_election_alerts(root);
    if let Some(existing) = alerts.iter_mut().find(|a| a.id == alert.id) {
        *existing = alert;
    } else {
        alerts.push(alert);
    }
    alerts.sort_by(|a, b| {
        a.target_jd_ut
            .partial_cmp(&b.target_jd_ut)
            .unwrap_or(std::cmp::Ordering::Equal)
    });
    save_election_alerts(root, &alerts)?;
    Ok(alerts)
}

pub fn delete_election_alert(root: &Path, id: &str) -> Result<bool, String> {
    let mut alerts = list_election_alerts(root);
    let before = alerts.len();
    alerts.retain(|a| a.id != id);
    let removed = alerts.len() != before;
    save_election_alerts(root, &alerts)?;
    Ok(removed)
}

/// Alerts whose delivery moment (`target_jd_ut` minus `lead_minutes`) has arrived.
pub fn due_election_alerts(root: &Path, now_jd_ut: f64) -> Vec<ElectionAlert> {
    let lead_jd = |minutes: u32| minutes as f64 / (24.0 * 60.0);
    list_election_alerts(root)
        .into_iter()
        .filter(|a| {
            !a.dismissed && !a.delivered && a.target_jd_ut - lead_jd(a.lead_minutes) <= now_jd_ut
        })
        .collect()
}

pub fn mark_election_alert_delivered(root: &Path, id: &str) -> Result<(), String> {
    let mut alerts = list_election_alerts(root);
    if let Some(a) = alerts.iter_mut().find(|a| a.id == id) {
        a.delivered = true;
    }
    save_election_alerts(root, &alerts)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tmp_root() -> PathBuf {
        let p = std::env::temp_dir().join(format!(
            "parabola_election_store_test_{}",
            std::process::id()
        ));
        std::fs::create_dir_all(&p).unwrap();
        p
    }

    #[test]
    fn upsert_list_due_and_delete() {
        let root = tmp_root();
        let alert = ElectionAlert {
            id: "a1".into(),
            title: "Custom election".into(),
            category: "custom".into(),
            target_jd_ut: 2_460_000.0,
            target_utc: "2026-01-01T00:00:00Z".into(),
            lead_minutes: 60,
            created_utc: "2025-01-01T00:00:00Z".into(),
            note: String::new(),
            delivered: false,
            dismissed: false,
            score: None,
        };
        upsert_election_alert(&root, alert.clone()).unwrap();
        assert_eq!(list_election_alerts(&root).len(), 1);
        assert!(due_election_alerts(&root, 2_460_000.0).len() == 1);
        assert!(due_election_alerts(&root, 2_460_000.0 - 2.0).is_empty());
        mark_election_alert_delivered(&root, "a1").unwrap();
        assert!(due_election_alerts(&root, 2_460_000.0).is_empty());
        assert!(delete_election_alert(&root, "a1").unwrap());
    }
}
