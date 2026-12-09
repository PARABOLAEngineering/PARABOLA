//! PARABOLA Link's on-disk store (`<vault>/link/`): the parts the notification
//! bus reads without depending on the Link server.

use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

pub fn dir(root: &Path) -> PathBuf {
    root.join("link")
}

pub fn load<T: for<'de> Deserialize<'de> + Default>(path: &Path) -> T {
    std::fs::read(path)
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default()
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct LinkAlert {
    pub id: String,
    pub rule_id: String,
    pub title: String,
    pub body: String,
    pub at_unix: f64,
    #[serde(default)]
    pub delivered: bool,
}

pub fn alerts_path(root: &Path) -> PathBuf {
    dir(root).join("alerts.json")
}

pub fn list_alerts(root: &Path) -> Vec<LinkAlert> {
    load(&alerts_path(root))
}
