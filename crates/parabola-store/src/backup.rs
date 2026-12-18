//! Full-Vault Portable Backup & Restore Engine (`.parabola-backup`).
//!
//! Covers offline manual `.parabola-backup` file export/import, local snapshot
//! rotation, desktop cloud-sync folder mirroring (iCloud Drive / Google Drive /
//! Nextcloud / Syncthing), BLAKE3 per-entry & whole-payload cryptographic
//! verification, non-destructive Merge vs Replace restore with pre-restore
//! safety snapshots, and strict vault-relative path traversal validation.

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};

use crate::codec::{decode_base64_standard, encode_base64_standard, user_home_dir};
use chrono::Utc;
use flate2::Compression;
use flate2::read::DeflateDecoder;
use flate2::write::DeflateEncoder;
use serde::{Deserialize, Serialize};

use crate::knowledge::{KB_USER_STORE_FILENAME, UserKnowledgeStore};
use crate::patterns::PatternWatchRule;
use crate::ui_theme::resolve_vault_root_dir;

pub const BACKUP_FORMAT_VERSION: &str = "parabola-vault-backup-v1";
pub const BACKUP_FILE_EXTENSION: &str = "parabola-backup";
const MAX_BACKUP_DECOMPRESSED_BYTES: usize = 256 * 1024 * 1024;
/// Archive file on disk (JSON + base64 of the deflated payload) and its entry table.
const MAX_BACKUP_FILE_BYTES: u64 = 512 * 1024 * 1024;
const MAX_BACKUP_B64_CHARS: usize = MAX_BACKUP_DECOMPRESSED_BYTES / 3 * 4 + 8;
const MAX_BACKUP_ENTRIES: usize = 100_000;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupSettings {
    #[serde(default = "default_provider", alias = "preferred_provider")]
    pub preferred_provider: String, // "none" | "icloud" | "google_drive" | "cloud_folder"
    #[serde(default, alias = "auto_backup_enabled")]
    pub auto_backup_enabled: bool,
    #[serde(default = "default_true", alias = "include_media")]
    pub include_media: bool,
    #[serde(default = "default_max_snapshots", alias = "max_auto_snapshots")]
    pub max_auto_snapshots: usize,
    #[serde(default, alias = "cloud_folder_path")]
    pub cloud_folder_path: Option<String>,
    #[serde(default, alias = "google_drive_client_id")]
    pub google_drive_client_id: Option<String>,
    #[serde(default, alias = "google_drive_use_app_data")]
    pub google_drive_use_app_data: bool,
    #[serde(default, alias = "last_backup_utc")]
    pub last_backup_utc: Option<String>,
    #[serde(default, alias = "last_backup_provider")]
    pub last_backup_provider: Option<String>,
    #[serde(default, alias = "last_backup_hash8")]
    pub last_backup_hash8: Option<String>,
}

fn default_provider() -> String {
    "none".to_string()
}

fn default_true() -> bool {
    true
}

fn default_max_snapshots() -> usize {
    10
}

impl Default for BackupSettings {
    fn default() -> Self {
        Self {
            preferred_provider: default_provider(),
            auto_backup_enabled: false,
            include_media: true,
            max_auto_snapshots: default_max_snapshots(),
            cloud_folder_path: None,
            google_drive_client_id: None,
            google_drive_use_app_data: false,
            last_backup_utc: None,
            last_backup_provider: None,
            last_backup_hash8: None,
        }
    }
}

impl BackupSettings {
    pub fn sanitized(mut self) -> Self {
        let p = self.preferred_provider.trim().to_ascii_lowercase();
        self.preferred_provider = match p.as_str() {
            "icloud" | "google_drive" | "cloud_folder" | "none" => p,
            "gdrive" => "google_drive".to_string(),
            "folder" => "cloud_folder".to_string(),
            _ => "none".to_string(),
        };
        self.max_auto_snapshots = self.max_auto_snapshots.clamp(1, 100);
        self.cloud_folder_path = self
            .cloud_folder_path
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());
        self.google_drive_client_id = self
            .google_drive_client_id
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());
        self
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupArchiveSummary {
    pub path: String,
    pub file_name: String,
    pub size_bytes: u64,
    pub uncompressed_bytes: u64,
    pub created_utc: String,
    pub app_version: String,
    #[serde(default)]
    pub label: Option<String>,
    pub blake3_hex: String,
    pub hash8: String,
    pub includes_media: bool,
    pub case_count: usize,
    pub chart_count: usize,
    pub note_count: usize,
    pub zr_page_count: usize,
    #[serde(default)]
    pub calculation_count: usize,
    pub media_file_count: usize,
    pub custom_theme_count: usize,
    pub pattern_watch_count: usize,
    #[serde(default)]
    pub user_knowledge_count: usize,
    #[serde(default)]
    pub user_factoid_count: usize,
    #[serde(default)]
    pub encrypted: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub encryption_mode: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub key_hint: Option<String>,
    #[serde(default)]
    pub selective: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub scope_summary: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupInspection {
    pub summary: BackupArchiveSummary,
    pub case_titles: Vec<String>,
    pub entry_count: usize,
    pub verified: bool,
    #[serde(default)]
    pub locked: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupScope {
    #[serde(default)]
    pub case_ids: Vec<String>,
    #[serde(default)]
    pub chart_ids: Vec<String>,
    #[serde(default)]
    pub note_ids: Vec<String>,
    #[serde(default)]
    pub zr_ids: Vec<String>,
    #[serde(default)]
    pub calculation_ids: Vec<String>,
    #[serde(default = "default_true")]
    pub include_preferences: bool,
}

impl BackupScope {
    pub fn full() -> Self {
        Self {
            include_preferences: true,
            ..Default::default()
        }
    }

    pub fn is_selective(&self) -> bool {
        !self.case_ids.is_empty()
            || !self.chart_ids.is_empty()
            || !self.note_ids.is_empty()
            || !self.zr_ids.is_empty()
            || !self.calculation_ids.is_empty()
            || !self.include_preferences
    }

    pub fn summary_label(&self) -> Option<String> {
        if !self.is_selective() {
            return None;
        }
        let mut parts = Vec::new();
        if !self.case_ids.is_empty() {
            parts.push(format!("cases: {}", self.case_ids.join(", ")));
        }
        if !self.chart_ids.is_empty() {
            parts.push(format!("charts: {}", self.chart_ids.join(", ")));
        }
        if !self.note_ids.is_empty() {
            parts.push(format!("notes: {}", self.note_ids.join(", ")));
        }
        if !self.zr_ids.is_empty() {
            parts.push(format!("zr: {}", self.zr_ids.join(", ")));
        }
        if !self.calculation_ids.is_empty() {
            parts.push(format!("calcs: {}", self.calculation_ids.join(", ")));
        }
        if !self.include_preferences {
            parts.push("no-prefs".to_string());
        }
        Some(parts.join(" | "))
    }

    pub fn redacted_summary_label(&self) -> Option<String> {
        if !self.is_selective() {
            return None;
        }
        let mut parts = Vec::new();
        if !self.case_ids.is_empty() {
            parts.push(format!("{} case(s)", self.case_ids.len()));
        }
        if !self.chart_ids.is_empty() {
            parts.push(format!("{} chart(s)", self.chart_ids.len()));
        }
        if !self.note_ids.is_empty() {
            parts.push(format!("{} note(s)", self.note_ids.len()));
        }
        if !self.zr_ids.is_empty() {
            parts.push(format!("{} zr(s)", self.zr_ids.len()));
        }
        if !self.calculation_ids.is_empty() {
            parts.push(format!("{} calc(s)", self.calculation_ids.len()));
        }
        if !self.include_preferences {
            parts.push("no-prefs".to_string());
        }
        Some(parts.join(" | "))
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupEncryptionOptions {
    #[serde(default)]
    pub encrypt: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub passphrase: Option<String>,
    #[serde(default)]
    pub use_vault_key: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub platform_key_b64: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub key_hint: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum RestoreMode {
    Merge,
    Replace,
}

impl Default for RestoreMode {
    fn default() -> Self {
        Self::Merge
    }
}

impl RestoreMode {
    pub fn from_str_lossy(raw: &str) -> Result<Self, String> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "" | "merge" => Ok(Self::Merge),
            "replace" | "overwrite" => Ok(Self::Replace),
            other => Err(format!(
                "Invalid restore mode '{other}'. Expected 'merge' or 'replace'."
            )),
        }
    }

    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Merge => "merge",
            Self::Replace => "replace",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupRestoreReport {
    pub mode: String,
    pub restored_cases: usize,
    pub restored_charts: usize,
    pub restored_notes: usize,
    pub restored_zr_pages: usize,
    #[serde(default)]
    pub restored_calculations: usize,
    pub restored_media_files: usize,
    pub restored_custom_themes: usize,
    pub restored_pattern_watches: usize,
    #[serde(default)]
    pub restored_user_knowledge: usize,
    #[serde(default)]
    pub restored_user_factoids: usize,
    #[serde(default)]
    pub pre_restore_snapshot_path: Option<String>,
    pub blake3_hex: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DetectedCloudFolder {
    pub provider: String,
    pub label: String,
    pub path: String,
    pub writable: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupSystemStatus {
    pub vault_root: String,
    pub case_count: usize,
    pub chart_count: usize,
    pub note_count: usize,
    pub zr_page_count: usize,
    #[serde(default)]
    pub calculation_count: usize,
    pub media_file_count: usize,
    pub custom_theme_count: usize,
    pub pattern_watch_count: usize,
    #[serde(default)]
    pub user_knowledge_count: usize,
    #[serde(default)]
    pub user_factoid_count: usize,
    pub settings: BackupSettings,
    pub local_backups: Vec<BackupArchiveSummary>,
    pub detected_cloud_folders: Vec<DetectedCloudFolder>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct VaultBackupEntry {
    rel_path: String,
    size_bytes: u64,
    blake3_hex: String,
    data_b64: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct VaultSnapshotPayload {
    created_utc: String,
    app_version: String,
    includes_media: bool,
    entries: Vec<VaultBackupEntry>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    protected_items: Vec<crate::vault_crypto::ProtectedItemEntry>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct BackupArchiveEnvelope {
    format: String,
    created_utc: String,
    app_version: String,
    #[serde(default)]
    label: Option<String>,
    blake3_hex: String,
    hash8: String,
    includes_media: bool,
    uncompressed_bytes: u64,
    case_count: usize,
    chart_count: usize,
    note_count: usize,
    zr_page_count: usize,
    #[serde(default)]
    calculation_count: usize,
    media_file_count: usize,
    custom_theme_count: usize,
    pattern_watch_count: usize,
    #[serde(default)]
    user_knowledge_count: usize,
    #[serde(default)]
    user_factoid_count: usize,
    #[serde(default)]
    case_titles: Vec<String>,
    #[serde(default)]
    encrypted: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    encryption_mode: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    key_hint: Option<String>,
    #[serde(default)]
    selective: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    scope_summary: Option<String>,
    #[serde(default)]
    payload_deflate_b64: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    payload_encrypted: Option<crate::vault_crypto::EncryptedEnvelope>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    platform_wrapped_key: Option<crate::vault_crypto::EncryptedEnvelope>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    passphrase_wrapped_key: Option<crate::vault_crypto::EncryptedEnvelope>,
}

const VAULT_ROOT_CONFIG_FILES: &[&str] = &[
    "ui_preferences.json",
    "pattern_watches.json",
    "preferences.json",
    KB_USER_STORE_FILENAME,
    "notification_bus.json",
    "sidereal_presets.json",
];

impl BackupArchiveEnvelope {
    fn to_summary(
        &self,
        path: &Path,
        file_name: String,
        size_bytes: u64,
        counts: Option<&CollectedCounts>,
    ) -> BackupArchiveSummary {
        BackupArchiveSummary {
            path: path.to_string_lossy().to_string(),
            file_name,
            size_bytes,
            uncompressed_bytes: self.uncompressed_bytes,
            created_utc: self.created_utc.clone(),
            app_version: self.app_version.clone(),
            label: self.label.clone(),
            blake3_hex: self.blake3_hex.clone(),
            hash8: self.hash8.clone(),
            includes_media: self.includes_media,
            case_count: counts.map_or(self.case_count, |c| c.case_count),
            chart_count: counts.map_or(self.chart_count, |c| c.chart_count),
            note_count: counts.map_or(self.note_count, |c| c.note_count),
            zr_page_count: counts.map_or(self.zr_page_count, |c| c.zr_page_count),
            calculation_count: counts.map_or(self.calculation_count, |c| c.calculation_count),
            media_file_count: counts.map_or(self.media_file_count, |c| c.media_file_count),
            custom_theme_count: counts.map_or(self.custom_theme_count, |c| c.custom_theme_count),
            pattern_watch_count: counts.map_or(self.pattern_watch_count, |c| c.pattern_watch_count),
            user_knowledge_count: counts
                .map_or(self.user_knowledge_count, |c| c.user_knowledge_count),
            user_factoid_count: counts.map_or(self.user_factoid_count, |c| c.user_factoid_count),
            encrypted: self.encrypted,
            encryption_mode: self.encryption_mode.clone(),
            key_hint: self.key_hint.clone(),
            selective: self.selective,
            scope_summary: self.scope_summary.clone(),
        }
    }
}

#[derive(Debug, Default)]
struct CollectedCounts {
    case_count: usize,
    chart_count: usize,
    note_count: usize,
    zr_page_count: usize,
    calculation_count: usize,
    media_file_count: usize,
    custom_theme_count: usize,
    pattern_watch_count: usize,
    user_knowledge_count: usize,
    user_factoid_count: usize,
    case_titles: Vec<String>,
}

fn backup_settings_path_in_root(vault_root: &Path) -> PathBuf {
    vault_root.join("backup_settings.json")
}

pub fn load_backup_settings_in_root(vault_root: &Path) -> BackupSettings {
    let path = backup_settings_path_in_root(vault_root);
    let Ok(bytes) = crate::vault_crypto::read_vault_file_bytes(vault_root, &path) else {
        return BackupSettings::default();
    };
    let Ok(raw) = String::from_utf8(bytes) else {
        return BackupSettings::default();
    };
    serde_json::from_str::<BackupSettings>(&raw)
        .map(BackupSettings::sanitized)
        .unwrap_or_default()
}

pub fn save_backup_settings(settings: BackupSettings) -> Result<BackupSettings, String> {
    save_backup_settings_in_root(&resolve_vault_root_dir(), settings)
}

pub fn save_backup_settings_in_root(
    vault_root: &Path,
    settings: BackupSettings,
) -> Result<BackupSettings, String> {
    let clean = settings.sanitized();
    fs::create_dir_all(vault_root).map_err(|e| format!("Failed creating vault directory: {e}"))?;
    let json = serde_json::to_string_pretty(&clean)
        .map_err(|e| format!("Failed serializing backup settings: {e}"))?;
    crate::vault_crypto::write_vault_file_bytes(
        vault_root,
        &backup_settings_path_in_root(vault_root),
        json.as_bytes(),
    )
    .map_err(|e| format!("Failed writing backup settings: {e}"))?;
    Ok(clean)
}

pub fn is_safe_backup_rel_path(rel: &str) -> bool {
    if rel.is_empty() || rel.starts_with('/') || rel.contains('\\') {
        return false;
    }
    if rel.chars().any(|c| c.is_control() || c == ':' || c == '\0') {
        return false;
    }
    let parts: Vec<&str> = rel.split('/').collect();
    if parts
        .iter()
        .any(|p| p.is_empty() || *p == "." || *p == "..")
    {
        return false;
    }
    VAULT_ROOT_CONFIG_FILES.contains(&rel)
        || (parts[0] == "cases" && parts.len() >= 2)
        || (parts[0] == "wallpapers" && parts.len() == 2)
        || (parts[0] == "glyphs" && parts.len() == 2)
}

fn collect_vault_files_recursive(
    base_dir: &Path,
    cur_dir: &Path,
    rel_prefix: &str,
    include_media: bool,
    out: &mut Vec<(String, PathBuf)>,
) -> Result<(), String> {
    if !cur_dir.exists() {
        return Ok(());
    }
    let entries = fs::read_dir(cur_dir)
        .map_err(|e| format!("Failed reading directory '{}': {e}", cur_dir.display()))?;
    for entry in entries.flatten() {
        let Ok(ft) = entry.file_type() else {
            continue;
        };
        if ft.is_symlink() {
            continue;
        }
        let name = entry.file_name().to_string_lossy().to_string();
        if name.starts_with('.') {
            continue;
        }
        let rel = if rel_prefix.is_empty() {
            name.clone()
        } else {
            format!("{rel_prefix}/{name}")
        };
        if !include_media && is_media_rel_path(&rel) {
            continue;
        }
        let path = entry.path();
        if ft.is_dir() {
            collect_vault_files_recursive(base_dir, &path, &rel, include_media, out)?;
        } else if ft.is_file() && is_safe_backup_rel_path(&rel) {
            out.push((rel, path));
        }
    }
    Ok(())
}

fn is_media_rel_path(rel: &str) -> bool {
    let parts: Vec<&str> = rel.split('/').collect();
    (parts.len() >= 3 && parts[0] == "cases" && parts[2] == "media")
        || (parts.len() == 2 && parts[0] == "wallpapers")
        || (parts.len() == 2 && parts[0] == "glyphs")
}

fn extract_toml_title(raw_bytes: &[u8]) -> Option<String> {
    let txt = std::str::from_utf8(raw_bytes).ok()?;
    let val = toml::from_str::<toml::Value>(txt).ok()?;
    val.get("title")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
}

fn count_custom_themes_in_json(raw_bytes: &[u8]) -> usize {
    serde_json::from_slice::<serde_json::Value>(raw_bytes)
        .ok()
        .and_then(|v| v.get("customThemes")?.as_array().map(Vec::len))
        .unwrap_or(0)
}

fn count_pattern_watches_in_json(raw_bytes: &[u8]) -> usize {
    serde_json::from_slice::<Vec<serde_json::Value>>(raw_bytes)
        .map(|v| v.len())
        .unwrap_or(0)
}

fn count_user_knowledge_in_json(raw_bytes: &[u8]) -> (usize, usize) {
    serde_json::from_slice::<UserKnowledgeStore>(raw_bytes)
        .map(|s| (s.articles.len(), s.factoid_additions.len()))
        .unwrap_or((0, 0))
}

fn compute_counts_from_raw<'a, I>(files: I) -> CollectedCounts
where
    I: Iterator<Item = (&'a str, &'a [u8])>,
{
    let mut counts = CollectedCounts::default();
    let mut case_ids: BTreeSet<String> = BTreeSet::new();
    let mut titles_by_case: BTreeMap<String, String> = BTreeMap::new();

    for (rel, bytes) in files {
        let parts: Vec<&str> = rel.split('/').collect();
        if parts.len() >= 3 && parts[0] == "cases" {
            let cid = parts[1].to_string();
            case_ids.insert(cid.clone());
            if parts.len() == 3 && parts[2] == "case.toml" {
                if let Some(t) = extract_toml_title(bytes) {
                    titles_by_case.insert(cid, t);
                }
            } else if (parts.len() == 4 && parts[2] == "charts" && parts[3].ends_with(".toml"))
                || (parts.len() == 3 && parts[2].ends_with(".toml") && parts[2] != "case.toml")
            {
                counts.chart_count += 1;
            } else if parts.len() == 4 && parts[2] == "notes" {
                counts.note_count += 1;
            } else if parts.len() == 4 && parts[2] == "zr" {
                counts.zr_page_count += 1;
            } else if parts.len() == 4
                && parts[2] == "calculations"
                && parts[3].ends_with(".pcalc.json")
            {
                counts.calculation_count += 1;
            } else if parts.len() == 4 && parts[2] == "media" && parts[3] != "manifest.toml" {
                counts.media_file_count += 1;
            }
        } else if rel == "ui_preferences.json" {
            counts.custom_theme_count = count_custom_themes_in_json(bytes);
        } else if rel == "pattern_watches.json" {
            counts.pattern_watch_count = count_pattern_watches_in_json(bytes);
        } else if rel == KB_USER_STORE_FILENAME {
            let (art_n, fac_n) = count_user_knowledge_in_json(bytes);
            counts.user_knowledge_count = art_n;
            counts.user_factoid_count = fac_n;
        }
    }

    counts.case_count = case_ids.len();
    for cid in case_ids {
        counts
            .case_titles
            .push(titles_by_case.get(&cid).cloned().unwrap_or(cid));
    }
    counts
}

fn path_matches_scope(rel: &str, scope: &BackupScope) -> bool {
    if !scope.is_selective() {
        return true;
    }
    let parts: Vec<&str> = rel.split('/').collect();
    if parts.is_empty() {
        return false;
    }
    if parts[0] != "cases" {
        return scope.include_preferences;
    }
    if parts.len() < 3 {
        return false;
    }
    let cid = parts[1];
    if !scope.case_ids.is_empty() && !scope.case_ids.iter().any(|c| c == cid) {
        return false;
    }
    let has_item_filters = !scope.chart_ids.is_empty()
        || !scope.note_ids.is_empty()
        || !scope.zr_ids.is_empty()
        || !scope.calculation_ids.is_empty();
    if !has_item_filters {
        return true;
    }
    if parts.len() == 3 && parts[2] == "case.toml" {
        return true;
    }
    let stem = Path::new(parts.last().copied().unwrap_or(""))
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("");
    if parts.len() == 4 && parts[2] == "charts" && parts[3].ends_with(".toml") {
        return scope.chart_ids.iter().any(|x| x == stem);
    }
    if parts.len() == 4 && parts[2] == "notes" && parts[3].ends_with(".toml") {
        return scope.note_ids.iter().any(|x| x == stem);
    }
    if parts.len() == 4 && parts[2] == "zr" && parts[3].ends_with(".toml") {
        return scope.zr_ids.iter().any(|x| x == stem);
    }
    if parts.len() == 4 && parts[2] == "calculations" && parts[3].ends_with(".pcalc.json") {
        let calc_stem = parts[3].trim_end_matches(".pcalc.json");
        return scope.calculation_ids.iter().any(|x| x == calc_stem);
    }
    false
}

fn collect_vault_paths_in_root(
    vault_root: &Path,
    include_media: bool,
    scope: &BackupScope,
) -> Result<Vec<(String, PathBuf)>, String> {
    let mut paths: Vec<(String, PathBuf)> = Vec::new();
    collect_vault_files_recursive(
        vault_root,
        &vault_root.join("cases"),
        "cases",
        include_media,
        &mut paths,
    )?;
    collect_vault_files_recursive(
        vault_root,
        &vault_root.join("queries"),
        "queries",
        false,
        &mut paths,
    )?;
    if include_media && (!scope.is_selective() || scope.include_preferences) {
        collect_vault_files_recursive(
            vault_root,
            &vault_root.join("wallpapers"),
            "wallpapers",
            true,
            &mut paths,
        )?;
        collect_vault_files_recursive(
            vault_root,
            &vault_root.join("glyphs"),
            "glyphs",
            true,
            &mut paths,
        )?;
    }

    if !scope.is_selective() || scope.include_preferences {
        for cfg_name in VAULT_ROOT_CONFIG_FILES {
            let cfg_path = vault_root.join(cfg_name);
            if cfg_path.is_file() {
                paths.push(((*cfg_name).to_string(), cfg_path));
            }
        }
    }

    if scope.is_selective() {
        paths.retain(|(rel, _)| path_matches_scope(rel, scope));
        // A linked chart is stored in its home case: bring that chart along (with the
        // home case.toml, so the link still finds it after a restore).
        let cases_root = vault_root.join("cases");
        let in_scope: Vec<String> = paths
            .iter()
            .filter_map(|(rel, _)| {
                let parts: Vec<&str> = rel.split('/').collect();
                (parts.len() == 3 && parts[0] == "cases" && parts[2] == "case.toml")
                    .then(|| parts[1].to_string())
            })
            .collect();
        for cid in in_scope {
            for link in crate::cases::case_chart_links_in_dir(&cases_root, &cid) {
                if !scope.chart_ids.is_empty() && !scope.chart_ids.contains(&link.chart_id) {
                    continue;
                }
                for rel in [
                    format!("cases/{}/charts/{}.toml", link.case_id, link.chart_id),
                    format!("cases/{}/case.toml", link.case_id),
                ] {
                    let abs = vault_root.join(&rel);
                    if is_safe_backup_rel_path(&rel) && abs.is_file() && !paths.iter().any(|(r, _)| *r == rel) {
                        paths.push((rel, abs));
                    }
                }
            }
        }
        let has_item_filters = !scope.chart_ids.is_empty()
            || !scope.note_ids.is_empty()
            || !scope.zr_ids.is_empty()
            || !scope.calculation_ids.is_empty();
        if has_item_filters {
            let active_cases: BTreeSet<String> = paths
                .iter()
                .filter_map(|(rel, _)| {
                    let parts: Vec<&str> = rel.split('/').collect();
                    (parts.len() >= 4 && parts[0] == "cases").then(|| parts[1].to_string())
                })
                .collect();
            paths.retain(|(rel, _)| {
                let parts: Vec<&str> = rel.split('/').collect();
                !(parts.len() == 3 && parts[0] == "cases" && parts[2] == "case.toml")
                    || active_cases.contains(parts[1])
            });
        }
    }

    paths.sort_by(|a, b| a.0.cmp(&b.0));
    Ok(paths)
}

fn collect_vault_entries_scoped_in_root(
    vault_root: &Path,
    include_media: bool,
    scope: &BackupScope,
) -> Result<
    (
        Vec<VaultBackupEntry>,
        CollectedCounts,
        Vec<crate::vault_crypto::ProtectedItemEntry>,
    ),
    String,
> {
    let paths = collect_vault_paths_in_root(vault_root, include_media, scope)?;

    let sec_manifest = crate::vault_crypto::load_security_manifest_in_root(vault_root);
    let mut preserved_protected: Vec<crate::vault_crypto::ProtectedItemEntry> = Vec::new();
    let mut seen_protected_keys: BTreeSet<String> = BTreeSet::new();

    let mut raw_blobs: Vec<(String, Vec<u8>)> = Vec::with_capacity(paths.len());
    let mut entries = Vec::with_capacity(paths.len());

    for (rel, abs) in paths {
        let bytes = match crate::vault_crypto::read_vault_file_bytes(vault_root, &abs) {
            Ok(pt) => pt,
            Err(crate::vault_crypto::VaultIoError::Locked { scope_key, .. })
                if scope_key != "vault" =>
            {
                let raw = fs::read(&abs)
                    .map_err(|e| format!("Cannot read locked item '{}' for backup: {e}", rel))?;
                if !crate::vault_crypto::is_encrypted_blob(&raw) {
                    return Err(format!(
                        "Locked item '{}' is not valid encrypted ciphertext",
                        rel
                    ));
                }
                if let Some(entry) = sec_manifest
                    .protected_items
                    .iter()
                    .find(|p| p.scope_key == scope_key)
                    && seen_protected_keys.insert(entry.scope_key.clone())
                {
                    preserved_protected.push(entry.clone());
                }
                raw
            }
            Err(e) => {
                return Err(format!(
                    "Cannot include '{}' in backup (unlock first): {e}",
                    rel
                ));
            }
        };
        let digest = blake3::hash(&bytes).to_hex().to_string();
        entries.push(VaultBackupEntry {
            rel_path: rel.clone(),
            size_bytes: bytes.len() as u64,
            blake3_hex: digest,
            data_b64: encode_base64_standard(&bytes),
        });
        raw_blobs.push((rel, bytes));
    }

    // Chart-scoped backups (and linked charts' home cases) drop case media; a
    // chart's own photo still travels.
    if include_media {
        let cases_root = vault_root.join("cases");
        let mut case_charts: BTreeMap<String, Vec<String>> = BTreeMap::new();
        for e in &entries {
            let parts: Vec<&str> = e.rel_path.split('/').collect();
            if parts.len() == 4 && parts[0] == "cases" && parts[2] == "charts" {
                if let Some(stem) = parts[3].strip_suffix(".toml") {
                    case_charts.entry(parts[1].to_string()).or_default().push(stem.to_string());
                }
            }
        }
        for (cid, chart_ids) in case_charts {
            let manifest_rel = format!("cases/{cid}/media/manifest.toml");
            if entries.iter().any(|e| e.rel_path == manifest_rel) {
                continue;
            }
            let Some((items, manifest)) =
                crate::cases::chart_photo_media_for_backup(&cases_root, &cid, &chart_ids)
            else {
                continue;
            };
            let mut add = |rel: String, bytes: Vec<u8>| {
                entries.push(VaultBackupEntry {
                    rel_path: rel.clone(),
                    size_bytes: bytes.len() as u64,
                    blake3_hex: blake3::hash(&bytes).to_hex().to_string(),
                    data_b64: encode_base64_standard(&bytes),
                });
                raw_blobs.push((rel, bytes));
            };
            for item in items {
                let rel = format!("cases/{cid}/{}", item.rel_path);
                if !is_safe_backup_rel_path(&rel) {
                    continue;
                }
                if let Ok(bytes) = crate::vault_crypto::read_vault_file_bytes(vault_root, &vault_root.join(&rel)) {
                    add(rel, bytes);
                }
            }
            add(manifest_rel, manifest.into_bytes());
        }
    }

    let counts = compute_counts_from_raw(raw_blobs.iter().map(|(r, b)| (r.as_str(), b.as_slice())));
    Ok((entries, counts, preserved_protected))
}

pub fn create_vault_backup_in_root(
    vault_root: &Path,
    output_path: Option<&str>,
    label: Option<&str>,
    include_media: Option<bool>,
    provider_tag: Option<&str>,
) -> Result<BackupArchiveSummary, String> {
    create_vault_backup_with_options_in_root(
        vault_root,
        output_path,
        label,
        include_media,
        provider_tag,
        None,
        None,
    )
}

pub fn create_vault_backup_with_options(
    output_path: Option<&str>,
    label: Option<&str>,
    include_media: Option<bool>,
    provider_tag: Option<&str>,
    scope: Option<BackupScope>,
    encryption: Option<BackupEncryptionOptions>,
) -> Result<BackupArchiveSummary, String> {
    create_vault_backup_with_options_in_root(
        &resolve_vault_root_dir(),
        output_path,
        label,
        include_media,
        provider_tag,
        scope,
        encryption,
    )
}

pub fn create_vault_backup_with_options_in_root(
    vault_root: &Path,
    output_path: Option<&str>,
    label: Option<&str>,
    include_media: Option<bool>,
    provider_tag: Option<&str>,
    scope: Option<BackupScope>,
    encryption: Option<BackupEncryptionOptions>,
) -> Result<BackupArchiveSummary, String> {
    let mut settings = load_backup_settings_in_root(vault_root);
    let eff_media = include_media.unwrap_or(settings.include_media);
    let eff_scope = scope.unwrap_or_else(BackupScope::full);
    let manifest = crate::vault_crypto::load_security_manifest_in_root(vault_root);
    let mut eff_enc = encryption.unwrap_or_default();
    if !eff_enc.encrypt
        && manifest.vault_encrypted
        && manifest.encrypt_backups_by_default
        && eff_enc.passphrase.is_none()
        && eff_enc.platform_key_b64.is_none()
    {
        eff_enc.encrypt = true;
        eff_enc.use_vault_key = true;
    }

    let now = Utc::now();
    let created_utc = now.to_rfc3339();
    let stamp = now.format("%Y%m%d_%H%M%S_%3f");

    let dest_path = match output_path.map(str::trim).filter(|s| !s.is_empty()) {
        Some(p) => PathBuf::from(p),
        None => vault_root
            .join("backups")
            .join(format!("parabola_backup_{stamp}.{BACKUP_FILE_EXTENSION}")),
    };

    if let Some(parent) = dest_path.parent()
        && !parent.as_os_str().is_empty()
    {
        fs::create_dir_all(parent).map_err(|e| {
            format!(
                "Failed creating backup output directory '{}': {e}",
                parent.display()
            )
        })?;
    }

    let (entries, counts, protected_items) =
        collect_vault_entries_scoped_in_root(vault_root, eff_media, &eff_scope)?;
    let app_version = env!("CARGO_PKG_VERSION").to_string();
    let payload = VaultSnapshotPayload {
        created_utc: created_utc.clone(),
        app_version: app_version.clone(),
        includes_media: eff_media,
        entries,
        protected_items,
    };
    let payload_bytes = serde_json::to_vec(&payload)
        .map_err(|e| format!("Failed serializing vault snapshot: {e}"))?;
    let uncompressed_bytes = payload_bytes.len() as u64;

    let mut encoder = DeflateEncoder::new(Vec::new(), Compression::fast());
    encoder
        .write_all(&payload_bytes)
        .map_err(|e| format!("Failed compressing backup snapshot: {e}"))?;
    let compressed = encoder
        .finish()
        .map_err(|e| format!("Failed finalizing backup compression: {e}"))?;

    let clean_label = label
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let selective = eff_scope.is_selective();
    let scope_summary = if eff_enc.encrypt {
        eff_scope.redacted_summary_label()
    } else {
        eff_scope.summary_label()
    };
    let key_hint = eff_enc
        .key_hint
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);

    let (
        blake3_hex,
        hash8,
        case_titles,
        encrypted,
        encryption_mode,
        payload_deflate_b64,
        payload_encrypted,
        platform_wrapped_key,
        passphrase_wrapped_key,
    ) = if eff_enc.encrypt {
        let pass = eff_enc.passphrase.as_deref().filter(|s| !s.is_empty());
        let plat = eff_enc
            .platform_key_b64
            .as_deref()
            .filter(|s| !s.trim().is_empty());

        let (enc_mode, sealed_payload, plat_wrap, pass_wrap) = if pass.is_some() || plat.is_some() {
            let archive_key = crate::vault_crypto::random_bytes::<32>()?;
            let p_wrap = match plat {
                Some(pb64) => {
                    let pk = crate::vault_crypto::decode_platform_key_b64(pb64)?;
                    Some(crate::vault_crypto::seal_envelope_with_raw_key(
                        &pk,
                        archive_key.as_slice(),
                        "parabola-backup-key-platform",
                    )?)
                }
                None => None,
            };
            let pw_wrap = match pass {
                Some(pw) => Some(crate::vault_crypto::seal_envelope_with_passphrase(
                    pw,
                    archive_key.as_slice(),
                    "parabola-backup-key-passphrase",
                )?),
                None => None,
            };
            let mode = match (p_wrap.is_some(), pw_wrap.is_some()) {
                (true, true) => "platform_and_passphrase",
                (true, false) => "platform_lock",
                _ => "passphrase",
            };
            let sealed = crate::vault_crypto::seal_envelope_with_raw_key(
                &archive_key,
                &compressed,
                "parabola-backup-v1",
            )?;
            (mode.to_string(), sealed, p_wrap, pw_wrap)
        } else if eff_enc.use_vault_key {
            let vk =
                crate::vault_crypto::get_active_vault_key_in_root(vault_root).ok_or_else(|| {
                    "Vault master key unavailable (unlock vault or specify a backup passphrase)"
                        .to_string()
                })?;
            let sealed = crate::vault_crypto::seal_envelope_with_raw_key(
                &vk,
                &compressed,
                "parabola-backup-vault-v1",
            )?;
            ("vault_key".to_string(), sealed, None, None)
        } else {
            return Err(
                "Encrypted backup requires a passphrase, platform key, or --use-vault-key"
                    .to_string(),
            );
        };

        let outer_b3 = blake3::hash(sealed_payload.ciphertext_b64.as_bytes())
            .to_hex()
            .to_string();
        let outer_h8 = outer_b3[..8].to_string();
        (
            outer_b3,
            outer_h8,
            Vec::new(),
            true,
            Some(enc_mode),
            String::new(),
            Some(sealed_payload),
            plat_wrap,
            pass_wrap,
        )
    } else {
        let plain_b3 = blake3::hash(&payload_bytes).to_hex().to_string();
        let plain_h8 = plain_b3[..8].to_string();
        (
            plain_b3,
            plain_h8,
            counts.case_titles.clone(),
            false,
            None,
            encode_base64_standard(&compressed),
            None,
            None,
            None,
        )
    };

    let envelope = BackupArchiveEnvelope {
        format: BACKUP_FORMAT_VERSION.to_string(),
        created_utc: created_utc.clone(),
        app_version: app_version.clone(),
        label: clean_label.clone(),
        blake3_hex: blake3_hex.clone(),
        hash8: hash8.clone(),
        includes_media: eff_media,
        uncompressed_bytes,
        case_count: counts.case_count,
        chart_count: counts.chart_count,
        note_count: counts.note_count,
        zr_page_count: counts.zr_page_count,
        calculation_count: counts.calculation_count,
        media_file_count: counts.media_file_count,
        custom_theme_count: counts.custom_theme_count,
        pattern_watch_count: counts.pattern_watch_count,
        user_knowledge_count: counts.user_knowledge_count,
        user_factoid_count: counts.user_factoid_count,
        case_titles,
        encrypted,
        encryption_mode: encryption_mode.clone(),
        key_hint: key_hint.clone(),
        selective,
        scope_summary: scope_summary.clone(),
        payload_deflate_b64,
        payload_encrypted,
        platform_wrapped_key,
        passphrase_wrapped_key,
    };

    let envelope_json = serde_json::to_vec_pretty(&envelope)
        .map_err(|e| format!("Failed encoding backup envelope: {e}"))?;
    if fs::symlink_metadata(&dest_path).is_ok_and(|m| m.file_type().is_symlink()) {
        return Err(format!("Refusing to write through symbolic link '{}'", dest_path.display()));
    }
    crate::fsutil::write_atomic(&dest_path, &envelope_json).map_err(|e| {
        format!(
            "Failed writing backup archive '{}': {e}",
            dest_path.display()
        )
    })?;

    settings.last_backup_utc = Some(created_utc.clone());
    settings.last_backup_provider = Some(
        provider_tag
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or("manual_file")
            .to_string(),
    );
    settings.last_backup_hash8 = Some(hash8.clone());
    let _ = save_backup_settings_in_root(vault_root, settings);

    let file_name = dest_path
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("backup.parabola-backup")
        .to_string();

    Ok(envelope.to_summary(&dest_path, file_name, envelope_json.len() as u64, None))
}

fn open_wrapped_archive_key(
    pe: &crate::vault_crypto::EncryptedEnvelope,
    wrapped: &crate::vault_crypto::EncryptedEnvelope,
    raw_key: Option<&[u8; 32]>,
    passphrase: Option<&str>,
    unwrap_err: &str,
) -> Result<Vec<u8>, String> {
    let ak_bytes = crate::vault_crypto::open_envelope(wrapped, raw_key, passphrase)
        .map_err(|_| unwrap_err.to_string())?;
    let ak: zeroize::Zeroizing<[u8; 32]> = zeroize::Zeroizing::new(
        ak_bytes
            .as_slice()
            .try_into()
            .map_err(|_| "Corrupted backup key length".to_string())?,
    );
    crate::vault_crypto::open_envelope(pe, Some(&ak), None)
        .map(|pt| pt.to_vec())
        .map_err(|_| "Failed decrypting backup payload".to_string())
}

fn decode_and_verify_backup_file_with_auth(
    archive_path: &Path,
    vault_root: Option<&Path>,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<
    (
        BackupArchiveEnvelope,
        Vec<(String, Vec<u8>)>,
        CollectedCounts,
        Vec<crate::vault_crypto::ProtectedItemEntry>,
    ),
    String,
> {
    let meta = fs::metadata(archive_path)
        .map_err(|e| format!("Cannot read backup '{}': {e}", archive_path.display()))?;
    if !meta.is_file() {
        return Err(format!(
            "'{}' is not a regular file",
            archive_path.display()
        ));
    }
    if meta.len() > MAX_BACKUP_FILE_BYTES {
        return Err("Backup archive file is larger than the 512 MiB safety limit".to_string());
    }
    let raw = fs::read(archive_path)
        .map_err(|e| format!("Failed reading backup '{}': {e}", archive_path.display()))?;
    let env: BackupArchiveEnvelope = serde_json::from_slice(&raw)
        .map_err(|e| format!("Invalid PARABOLA backup envelope: {e}"))?;
    if env.format != BACKUP_FORMAT_VERSION {
        return Err(format!(
            "Unsupported backup format '{}' (expected '{BACKUP_FORMAT_VERSION}')",
            env.format
        ));
    }

    let compressed: Vec<u8> = if env.encrypted {
        let pe = env
            .payload_encrypted
            .as_ref()
            .ok_or_else(|| "Encrypted backup missing payloadEncrypted block".to_string())?;
        let computed_outer = blake3::hash(pe.ciphertext_b64.as_bytes())
            .to_hex()
            .to_string();
        if !computed_outer.eq_ignore_ascii_case(&env.blake3_hex)
            || !computed_outer[..8].eq_ignore_ascii_case(&env.hash8)
        {
            return Err(format!(
                "Backup integrity check failed (expected BLAKE3 {}, got {})",
                env.blake3_hex, computed_outer
            ));
        }

        let mut decrypted: Option<Vec<u8>> = None;
        let pass = passphrase.filter(|s| !s.is_empty());
        let plat = platform_key_b64.filter(|s| !s.trim().is_empty());

        if let (Some(pw), Some(wrapped)) = (pass, env.passphrase_wrapped_key.as_ref()) {
            decrypted = Some(open_wrapped_archive_key(
                pe,
                wrapped,
                None,
                Some(pw),
                "Incorrect backup passphrase",
            )?);
        }
        if decrypted.is_none()
            && let (Some(pb64), Some(wrapped)) = (plat, env.platform_wrapped_key.as_ref())
        {
            let pk = crate::vault_crypto::decode_platform_key_b64(pb64)?;
            decrypted = Some(open_wrapped_archive_key(
                pe,
                wrapped,
                Some(&pk),
                None,
                "Platform key does not unlock this backup",
            )?);
        }
        if decrypted.is_none()
            && env.encryption_mode.as_deref() == Some("vault_key")
            && let Some(vk) = vault_root.and_then(crate::vault_crypto::get_active_vault_key_in_root)
            && let Ok(pt) = crate::vault_crypto::open_envelope(pe, Some(&vk), None)
        {
            decrypted = Some(pt.to_vec());
        }

        match decrypted {
            Some(bytes) => bytes,
            None => {
                return Err(
                    "BACKUP_LOCKED: Encrypted backup requires passphrase or active vault key"
                        .to_string(),
                );
            }
        }
    } else {
        if env.payload_deflate_b64.len() > MAX_BACKUP_B64_CHARS {
            return Err("Backup payload exceeds the safety limit".to_string());
        }
        decode_base64_standard(&env.payload_deflate_b64)
            .map_err(|e| format!("Invalid backup payload encoding: {e}"))?
    };

    let mut decoder =
        DeflateDecoder::new(&compressed[..]).take(MAX_BACKUP_DECOMPRESSED_BYTES as u64 + 1);
    let mut payload_bytes = Vec::new();
    decoder
        .read_to_end(&mut payload_bytes)
        .map_err(|e| format!("Failed decompressing backup payload: {e}"))?;
    if payload_bytes.len() > MAX_BACKUP_DECOMPRESSED_BYTES {
        return Err("Backup archive exceeds 256 MiB decompressed safety limit".to_string());
    }

    if env.uncompressed_bytes != 0 && env.uncompressed_bytes != payload_bytes.len() as u64 {
        return Err("Backup size does not match its header".to_string());
    }
    if !env.encrypted {
        let computed_hex = blake3::hash(&payload_bytes).to_hex().to_string();
        if !computed_hex.eq_ignore_ascii_case(&env.blake3_hex)
            || !computed_hex[..8].eq_ignore_ascii_case(&env.hash8)
        {
            return Err(format!(
                "Backup integrity check failed (expected BLAKE3 {}, got {})",
                env.blake3_hex, computed_hex
            ));
        }
    }

    let payload: VaultSnapshotPayload = serde_json::from_slice(&payload_bytes)
        .map_err(|e| format!("Corrupted backup snapshot JSON: {e}"))?;

    if payload.entries.len() > MAX_BACKUP_ENTRIES {
        return Err(format!("Backup has too many files (limit {MAX_BACKUP_ENTRIES})"));
    }
    let mut verified_files = Vec::with_capacity(payload.entries.len());
    for entry in &payload.entries {
        if !is_safe_backup_rel_path(&entry.rel_path) {
            return Err(format!(
                "Backup rejected unsafe archive path '{}'",
                entry.rel_path
            ));
        }
        if entry.data_b64.len() > MAX_BACKUP_B64_CHARS {
            return Err(format!("File '{}' exceeds the safety limit", entry.rel_path));
        }
        let data = decode_base64_standard(&entry.data_b64)
            .map_err(|e| format!("Failed decoding '{}': {e}", entry.rel_path))?;
        if data.len() as u64 != entry.size_bytes {
            return Err(format!(
                "Size mismatch for '{}': expected {}, got {}",
                entry.rel_path,
                entry.size_bytes,
                data.len()
            ));
        }
        let item_hex = blake3::hash(&data).to_hex().to_string();
        if !item_hex.eq_ignore_ascii_case(&entry.blake3_hex) {
            return Err(format!("File checksum mismatch for '{}'", entry.rel_path));
        }
        verified_files.push((entry.rel_path.clone(), data));
    }

    let counts = compute_counts_from_raw(
        verified_files
            .iter()
            .map(|(r, b)| (r.as_str(), b.as_slice())),
    );
    Ok((env, verified_files, counts, payload.protected_items))
}

pub fn inspect_vault_backup(archive_path: &str) -> Result<BackupInspection, String> {
    inspect_vault_backup_with_auth_in_root(&resolve_vault_root_dir(), archive_path, None, None)
}

pub fn inspect_vault_backup_with_auth(
    archive_path: &str,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<BackupInspection, String> {
    inspect_vault_backup_with_auth_in_root(
        &resolve_vault_root_dir(),
        archive_path,
        passphrase,
        platform_key_b64,
    )
}

pub fn inspect_vault_backup_with_auth_in_root(
    vault_root: &Path,
    archive_path: &str,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<BackupInspection, String> {
    let p = Path::new(archive_path);
    let file_size = fs::metadata(p).map(|m| m.len()).unwrap_or(0);
    let file_name = p
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("backup.parabola-backup")
        .to_string();

    match decode_and_verify_backup_file_with_auth(p, Some(vault_root), passphrase, platform_key_b64)
    {
        Ok((env, files, counts, _)) => Ok(BackupInspection {
            summary: env.to_summary(p, file_name, file_size, Some(&counts)),
            case_titles: counts.case_titles,
            entry_count: files.len(),
            verified: true,
            locked: false,
        }),
        Err(err) if err.starts_with("BACKUP_LOCKED:") => {
            let raw =
                fs::read(p).map_err(|e| format!("Failed reading backup '{}': {e}", p.display()))?;
            let mut env: BackupArchiveEnvelope = serde_json::from_slice(&raw)
                .map_err(|e| format!("Invalid PARABOLA backup envelope: {e}"))?;
            // Verify outer ciphertext integrity before returning locked summary.
            if let Some(pe) = env.payload_encrypted.as_ref() {
                let outer = blake3::hash(pe.ciphertext_b64.as_bytes())
                    .to_hex()
                    .to_string();
                if !outer.eq_ignore_ascii_case(&env.blake3_hex)
                    || !outer[..8].eq_ignore_ascii_case(&env.hash8)
                {
                    return Err(
                        "Encrypted backup archive failed outer integrity verification".to_string(),
                    );
                }
            }
            env.encrypted = true;
            Ok(BackupInspection {
                summary: env.to_summary(p, file_name, file_size, None),
                case_titles: Vec::new(),
                entry_count: 0,
                verified: false,
                locked: true,
            })
        }
        Err(e) => Err(e),
    }
}

fn rewrite_case_toml_id(bytes: &[u8], new_id: &str) -> Option<Vec<u8>> {
    let txt = std::str::from_utf8(bytes).ok()?;
    let mut val = toml::from_str::<toml::Value>(txt).ok()?;
    if let Some(tbl) = val.as_table_mut() {
        tbl.insert("id".to_string(), toml::Value::String(new_id.to_string()));
        return toml::to_string_pretty(&val).ok().map(String::into_bytes);
    }
    None
}

fn non_colliding_case_id(cases_root: &Path, desired_id: &str) -> String {
    let mut cand = format!("{desired_id}_imported");
    if !cases_root.join(&cand).exists() {
        return cand;
    }
    let mut idx = 2usize;
    loop {
        cand = format!("{desired_id}_imported_{idx}");
        if !cases_root.join(&cand).exists() {
            return cand;
        }
        idx += 1;
    }
}

fn merge_ui_preferences_bytes(
    vault_root: &Path,
    existing_path: &Path,
    incoming_bytes: &[u8],
) -> Result<usize, String> {
    if !existing_path.exists() {
        crate::vault_crypto::write_vault_file_bytes(vault_root, existing_path, incoming_bytes)
            .map_err(|e| format!("Failed restoring ui_preferences.json: {e}"))?;
        return Ok(count_custom_themes_in_json(incoming_bytes));
    }

    let Ok(existing_raw) = crate::vault_crypto::read_vault_file_bytes(vault_root, existing_path)
    else {
        crate::vault_crypto::write_vault_file_bytes(vault_root, existing_path, incoming_bytes)
            .map_err(|e| format!("Failed restoring ui_preferences.json: {e}"))?;
        return Ok(count_custom_themes_in_json(incoming_bytes));
    };

    let mut base: serde_json::Map<String, serde_json::Value> =
        serde_json::from_slice::<serde_json::Value>(&existing_raw)
            .ok()
            .and_then(|v| v.as_object().cloned())
            .unwrap_or_default();
    let incoming: serde_json::Map<String, serde_json::Value> =
        serde_json::from_slice::<serde_json::Value>(incoming_bytes)
            .ok()
            .and_then(|v| v.as_object().cloned())
            .unwrap_or_default();

    let mut existing_themes = base
        .get("customThemes")
        .and_then(|v| v.as_array())
        .cloned()
        .unwrap_or_default();
    let mut seen_ids: BTreeSet<String> = existing_themes
        .iter()
        .filter_map(|v| v.get("id").and_then(|s| s.as_str()).map(str::to_string))
        .collect();

    let mut merged_count = 0usize;
    if let Some(inc_arr) = incoming.get("customThemes").and_then(|v| v.as_array()) {
        for t in inc_arr {
            if let Some(id) = t.get("id").and_then(|s| s.as_str())
                && seen_ids.insert(id.to_string())
            {
                existing_themes.push(t.clone());
                merged_count += 1;
            }
        }
    }
    base.insert(
        "customThemes".to_string(),
        serde_json::Value::Array(existing_themes),
    );
    for key in [
        "activeThemeId",
        "accessibility",
        "knowledgeLenses",
        "timelineLenses",
        "chartAppearance",
        "defaultChartSettings",
        "investigatorProfile",
    ] {
        if !base.contains_key(key)
            && let Some(val) = incoming.get(key)
        {
            base.insert(key.to_string(), val.clone());
        }
    }

    let out = serde_json::to_vec_pretty(&serde_json::Value::Object(base))
        .map_err(|e| format!("Failed merging ui_preferences.json: {e}"))?;
    crate::vault_crypto::write_vault_file_bytes(vault_root, existing_path, &out)
        .map_err(|e| format!("Failed writing merged ui_preferences.json: {e}"))?;
    Ok(merged_count)
}

fn merge_user_knowledge_bytes(
    vault_root: &Path,
    existing_path: &Path,
    incoming_bytes: &[u8],
) -> Result<(usize, usize), String> {
    let incoming: UserKnowledgeStore = serde_json::from_slice(incoming_bytes).unwrap_or_default();
    if !existing_path.exists() {
        crate::vault_crypto::write_vault_file_bytes(vault_root, existing_path, incoming_bytes)
            .map_err(|e| format!("Failed restoring knowledge_user.json: {e}"))?;
        return Ok((incoming.articles.len(), incoming.factoid_additions.len()));
    }
    let existing_raw =
        crate::vault_crypto::read_vault_file_bytes(vault_root, existing_path).unwrap_or_default();
    let mut merged: UserKnowledgeStore = serde_json::from_slice(&existing_raw).unwrap_or_default();
    let mut seen_slugs: BTreeSet<String> = merged
        .articles
        .iter()
        .map(|a| a.slug.to_ascii_lowercase())
        .collect();
    let mut added_articles = 0usize;
    for art in incoming.articles {
        if seen_slugs.insert(art.slug.to_ascii_lowercase()) {
            merged.articles.push(art);
            added_articles += 1;
        }
    }
    let mut seen_factoids: BTreeSet<String> = merged
        .factoid_additions
        .iter()
        .map(|f| format!("{}::{}", f.target_slug.to_ascii_lowercase(), f.factoid.id))
        .collect();
    let mut added_factoids = 0usize;
    for fac in incoming.factoid_additions {
        let key = format!(
            "{}::{}",
            fac.target_slug.to_ascii_lowercase(),
            fac.factoid.id
        );
        if seen_factoids.insert(key) {
            merged.factoid_additions.push(fac);
            added_factoids += 1;
        }
    }
    let json = serde_json::to_string_pretty(&merged)
        .map_err(|e| format!("Failed merging knowledge_user.json: {e}"))?;
    crate::vault_crypto::write_vault_file_bytes(vault_root, existing_path, json.as_bytes())
        .map_err(|e| format!("Failed writing merged knowledge_user.json: {e}"))?;
    Ok((added_articles, added_factoids))
}

fn merge_pattern_watches_bytes(
    vault_root: &Path,
    existing_path: &Path,
    incoming_bytes: &[u8],
) -> Result<usize, String> {
    let incoming: Vec<PatternWatchRule> =
        serde_json::from_slice(incoming_bytes).unwrap_or_default();
    if !existing_path.exists() {
        crate::vault_crypto::write_vault_file_bytes(vault_root, existing_path, incoming_bytes)
            .map_err(|e| format!("Failed restoring pattern_watches.json: {e}"))?;
        return Ok(incoming.len());
    }
    let existing_raw =
        crate::vault_crypto::read_vault_file_bytes(vault_root, existing_path).unwrap_or_default();
    let mut merged: Vec<PatternWatchRule> =
        serde_json::from_slice(&existing_raw).unwrap_or_default();
    let mut seen: BTreeSet<String> = merged.iter().map(|w| w.id.clone()).collect();
    let mut added = 0usize;
    for w in incoming {
        if seen.insert(w.id.clone()) {
            merged.push(w);
            added += 1;
        }
    }
    let json = serde_json::to_string_pretty(&merged)
        .map_err(|e| format!("Failed merging pattern_watches.json: {e}"))?;
    crate::vault_crypto::write_vault_file_bytes(vault_root, existing_path, json.as_bytes())
        .map_err(|e| format!("Failed writing merged pattern_watches.json: {e}"))?;
    Ok(added)
}

pub fn restore_vault_backup_with_auth(
    archive_path: &str,
    mode: RestoreMode,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<BackupRestoreReport, String> {
    restore_vault_backup_with_auth_in_root(
        &resolve_vault_root_dir(),
        archive_path,
        mode,
        passphrase,
        platform_key_b64,
    )
}

pub fn restore_vault_backup_in_root(
    vault_root: &Path,
    archive_path: &str,
    mode: RestoreMode,
) -> Result<BackupRestoreReport, String> {
    restore_vault_backup_with_auth_in_root(vault_root, archive_path, mode, None, None)
}

pub fn restore_vault_backup_with_auth_in_root(
    vault_root: &Path,
    archive_path: &str,
    mode: RestoreMode,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<BackupRestoreReport, String> {
    let manifest = crate::vault_crypto::load_security_manifest_in_root(vault_root);
    if manifest.vault_encrypted
        && crate::vault_crypto::get_active_vault_key_in_root(vault_root).is_none()
    {
        return Err(
            "Target vault is encrypted and locked; unlock vault before restoring".to_string(),
        );
    }

    let (env, files, counts, incoming_protected) = decode_and_verify_backup_file_with_auth(
        Path::new(archive_path),
        Some(vault_root),
        passphrase,
        platform_key_b64,
    )?;
    fs::create_dir_all(vault_root).map_err(|e| format!("Failed creating vault directory: {e}"))?;

    let cases_root = vault_root.join("cases");
    let mut pre_restore_snapshot_path: Option<String> = None;

    if mode == RestoreMode::Replace {
        let has_existing_data = (cases_root.exists()
            && fs::read_dir(&cases_root)
                .map(|mut it| it.next().is_some())
                .unwrap_or(false))
            || vault_root.join("ui_preferences.json").exists()
            || vault_root.join("pattern_watches.json").exists()
            || vault_root.join(KB_USER_STORE_FILENAME).exists()
            || (vault_root.join("wallpapers").exists()
                && fs::read_dir(vault_root.join("wallpapers"))
                    .map(|mut it| it.next().is_some())
                    .unwrap_or(false))
            || (vault_root.join("glyphs").exists()
                && fs::read_dir(vault_root.join("glyphs"))
                    .map(|mut it| it.next().is_some())
                    .unwrap_or(false));
        if has_existing_data {
            let stamp = Utc::now().format("%Y%m%d_%H%M%S_%3f");
            let snap_path = vault_root
                .join("backups")
                .join(format!("pre_restore_{stamp}.{BACKUP_FILE_EXTENSION}"));
            let snap = create_vault_backup_in_root(
                vault_root,
                Some(&snap_path.to_string_lossy()),
                Some("Automatic Pre-Restore Safety Snapshot"),
                Some(true),
                Some("pre_restore"),
            )?;
            pre_restore_snapshot_path = Some(snap.path);
        }

        if cases_root.exists() {
            fs::remove_dir_all(&cases_root).map_err(|e| {
                format!("Failed clearing existing cases before replace restore: {e}")
            })?;
        }
        let wallpapers_root = vault_root.join("wallpapers");
        if wallpapers_root.exists() {
            fs::remove_dir_all(&wallpapers_root).map_err(|e| {
                format!("Failed clearing existing wallpapers before replace restore: {e}")
            })?;
        }
        let glyphs_root = vault_root.join("glyphs");
        if glyphs_root.exists() {
            fs::remove_dir_all(&glyphs_root).map_err(|e| {
                format!("Failed clearing existing glyphs before replace restore: {e}")
            })?;
        }
        fs::create_dir_all(&cases_root)
            .map_err(|e| format!("Failed recreating cases directory: {e}"))?;

        let mut custom_themes_restored = 0usize;
        let mut watches_restored = 0usize;
        let mut kb_articles_restored = 0usize;
        let mut kb_factoids_restored = 0usize;
        for (rel, data) in &files {
            if !is_safe_backup_rel_path(rel) {
                continue;
            }
            let dest = vault_root.join(rel);
            if let Some(parent) = dest.parent() {
                fs::create_dir_all(parent)
                    .map_err(|e| format!("Failed creating '{}': {e}", parent.display()))?;
            }
            crate::vault_crypto::write_vault_file_bytes(vault_root, &dest, data)
                .map_err(|e| format!("Failed writing restored file '{}': {e}", dest.display()))?;
            if rel == "ui_preferences.json" {
                custom_themes_restored = count_custom_themes_in_json(data);
            } else if rel == "pattern_watches.json" {
                watches_restored = count_pattern_watches_in_json(data);
            } else if rel == KB_USER_STORE_FILENAME {
                let (an, fn_) = count_user_knowledge_in_json(data);
                kb_articles_restored = an;
                kb_factoids_restored = fn_;
            }
        }

        let mut target_manifest = crate::vault_crypto::load_security_manifest_in_root(vault_root);
        if !incoming_protected.is_empty() || !target_manifest.protected_items.is_empty() {
            target_manifest.protected_items = incoming_protected;
            crate::vault_crypto::save_security_manifest_in_root(vault_root, &target_manifest)?;
        }

        return Ok(BackupRestoreReport {
            mode: mode.as_str().to_string(),
            restored_cases: counts.case_count,
            restored_charts: counts.chart_count,
            restored_notes: counts.note_count,
            restored_zr_pages: counts.zr_page_count,
            restored_calculations: counts.calculation_count,
            restored_media_files: counts.media_file_count,
            restored_custom_themes: custom_themes_restored,
            restored_pattern_watches: watches_restored,
            restored_user_knowledge: kb_articles_restored,
            restored_user_factoids: kb_factoids_restored,
            pre_restore_snapshot_path,
            blake3_hex: env.blake3_hex,
        });
    }

    // Merge mode: remap conflicting case IDs whose existing title differs
    fs::create_dir_all(&cases_root).map_err(|e| format!("Failed creating cases directory: {e}"))?;

    let mut incoming_titles: BTreeMap<String, String> = BTreeMap::new();
    for (rel, data) in &files {
        let parts: Vec<&str> = rel.split('/').collect();
        if parts.len() == 3
            && parts[0] == "cases"
            && parts[2] == "case.toml"
            && let Some(t) = extract_toml_title(data)
        {
            incoming_titles.insert(parts[1].to_string(), t);
        }
    }

    let mut case_remap: BTreeMap<String, String> = BTreeMap::new();
    for (rel, _) in &files {
        let parts: Vec<&str> = rel.split('/').collect();
        if parts.len() >= 2 && parts[0] == "cases" {
            let cid = parts[1];
            if case_remap.contains_key(cid) {
                continue;
            }
            let existing_dir = cases_root.join(cid);
            if existing_dir.exists() {
                let existing_title = crate::vault_crypto::read_vault_file_bytes(
                    vault_root,
                    &existing_dir.join("case.toml"),
                )
                .ok()
                .and_then(|b| extract_toml_title(&b));
                let inc_title = incoming_titles.get(cid).cloned();
                let same_case = match (existing_title, inc_title) {
                    (Some(a), Some(b)) => a.eq_ignore_ascii_case(&b),
                    (None, None) => true,
                    _ => false,
                };
                if same_case {
                    case_remap.insert(cid.to_string(), cid.to_string());
                } else {
                    case_remap.insert(cid.to_string(), non_colliding_case_id(&cases_root, cid));
                }
            } else {
                case_remap.insert(cid.to_string(), cid.to_string());
            }
        }
    }

    let mut restored_custom_themes = 0usize;
    let mut restored_pattern_watches = 0usize;
    let mut restored_user_knowledge = 0usize;
    let mut restored_user_factoids = 0usize;
    for (rel, data) in &files {
        if rel == "ui_preferences.json" {
            restored_custom_themes = merge_ui_preferences_bytes(
                vault_root,
                &vault_root.join("ui_preferences.json"),
                data,
            )?;
            continue;
        }
        if rel == "pattern_watches.json" {
            restored_pattern_watches = merge_pattern_watches_bytes(
                vault_root,
                &vault_root.join("pattern_watches.json"),
                data,
            )?;
            continue;
        }
        if rel == KB_USER_STORE_FILENAME {
            let (ak, fk) = merge_user_knowledge_bytes(
                vault_root,
                &vault_root.join(KB_USER_STORE_FILENAME),
                data,
            )?;
            restored_user_knowledge = ak;
            restored_user_factoids = fk;
            continue;
        }
        if rel == "preferences.json"
            || rel == "notification_bus.json"
            || rel == "sidereal_presets.json"
        {
            let p = vault_root.join(rel);
            if !p.exists() {
                crate::vault_crypto::write_vault_file_bytes(vault_root, &p, data)
                    .map_err(|e| format!("Failed restoring {rel}: {e}"))?;
            }
            continue;
        }

        let parts: Vec<&str> = rel.split('/').collect();
        if parts.len() == 2 && (parts[0] == "wallpapers" || parts[0] == "glyphs") {
            let dest = vault_root.join(rel);
            if let Some(parent) = dest.parent() {
                fs::create_dir_all(parent)
                    .map_err(|e| format!("Failed creating '{}': {e}", parent.display()))?;
            }
            if !dest.exists() {
                crate::vault_crypto::write_vault_file_bytes(vault_root, &dest, data)
                    .map_err(|e| format!("Failed writing media asset '{}': {e}", dest.display()))?;
            }
            continue;
        }
        if parts.len() >= 3 && parts[0] == "cases" {
            let orig_cid = parts[1];
            let target_cid = case_remap
                .get(orig_cid)
                .map(String::as_str)
                .unwrap_or(orig_cid);
            let mut remapped_parts = vec!["cases", target_cid];
            remapped_parts.extend_from_slice(&parts[2..]);
            let dest = vault_root.join(remapped_parts.join("/"));
            if let Some(parent) = dest.parent() {
                fs::create_dir_all(parent)
                    .map_err(|e| format!("Failed creating '{}': {e}", parent.display()))?;
            }
            if target_cid != orig_cid
                && parts.len() == 3
                && parts[2] == "case.toml"
                && let Some(rewritten) = rewrite_case_toml_id(data, target_cid)
            {
                crate::vault_crypto::write_vault_file_bytes(vault_root, &dest, &rewritten)
                    .map_err(|e| format!("Failed writing remapped case.toml: {e}"))?;
                continue;
            }
            crate::vault_crypto::write_vault_file_bytes(vault_root, &dest, data)
                .map_err(|e| format!("Failed writing restored file '{}': {e}", dest.display()))?;
        }
    }

    if !incoming_protected.is_empty() {
        let mut target_manifest = crate::vault_crypto::load_security_manifest_in_root(vault_root);
        let mut changed = false;
        for mut entry in incoming_protected {
            if let Some(remapped_cid) = case_remap.get(&entry.case_id) {
                entry.case_id = remapped_cid.clone();
                entry.scope_key = crate::vault_crypto::make_scope_key(
                    &entry.scope_kind,
                    &entry.case_id,
                    entry.item_id.as_deref(),
                );
            }
            if !target_manifest
                .protected_items
                .iter()
                .any(|p| p.scope_key == entry.scope_key)
            {
                target_manifest.protected_items.push(entry);
                changed = true;
            }
        }
        if changed {
            crate::vault_crypto::save_security_manifest_in_root(vault_root, &target_manifest)?;
        }
    }

    Ok(BackupRestoreReport {
        mode: mode.as_str().to_string(),
        restored_cases: counts.case_count,
        restored_charts: counts.chart_count,
        restored_notes: counts.note_count,
        restored_zr_pages: counts.zr_page_count,
        restored_calculations: counts.calculation_count,
        restored_media_files: counts.media_file_count,
        restored_custom_themes,
        restored_pattern_watches,
        restored_user_knowledge,
        restored_user_factoids,
        pre_restore_snapshot_path,
        blake3_hex: env.blake3_hex,
    })
}

pub fn list_local_backups(dir: Option<&str>) -> Vec<BackupArchiveSummary> {
    match dir.map(str::trim).filter(|s| !s.is_empty()) {
        Some(custom) => list_backups_in_dir(Path::new(custom)),
        None => list_backups_in_dir(&resolve_vault_root_dir().join("backups")),
    }
}

pub fn list_backups_in_dir(dir: &Path) -> Vec<BackupArchiveSummary> {
    let Ok(entries) = fs::read_dir(dir) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    for entry in entries.flatten() {
        let p = entry.path();
        if !p.is_file() {
            continue;
        }
        let ext = p.extension().and_then(|s| s.to_str()).unwrap_or("");
        if ext != BACKUP_FILE_EXTENSION {
            continue;
        }
        let Ok(raw) = fs::read(&p) else {
            continue;
        };
        let Ok(env) = serde_json::from_slice::<BackupArchiveEnvelope>(&raw) else {
            continue;
        };
        if env.format != BACKUP_FORMAT_VERSION {
            continue;
        }
        let file_name = p
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("backup.parabola-backup")
            .to_string();
        out.push(BackupArchiveSummary {
            path: p.to_string_lossy().to_string(),
            file_name,
            size_bytes: raw.len() as u64,
            uncompressed_bytes: env.uncompressed_bytes,
            created_utc: env.created_utc,
            app_version: env.app_version,
            label: env.label,
            blake3_hex: env.blake3_hex,
            hash8: env.hash8,
            includes_media: env.includes_media,
            case_count: env.case_count,
            chart_count: env.chart_count,
            note_count: env.note_count,
            zr_page_count: env.zr_page_count,
            calculation_count: env.calculation_count,
            media_file_count: env.media_file_count,
            custom_theme_count: env.custom_theme_count,
            pattern_watch_count: env.pattern_watch_count,
            user_knowledge_count: env.user_knowledge_count,
            user_factoid_count: env.user_factoid_count,
            encrypted: env.encrypted,
            encryption_mode: env.encryption_mode,
            key_hint: env.key_hint,
            selective: env.selective,
            scope_summary: env.scope_summary,
        });
    }
    out.sort_by(|a, b| b.created_utc.cmp(&a.created_utc));
    out
}

pub fn delete_local_backup(path: &str) -> Result<bool, String> {
    delete_local_backup_in_root(&resolve_vault_root_dir(), path)
}

pub fn delete_local_backup_in_root(vault_root: &Path, path: &str) -> Result<bool, String> {
    let p = Path::new(path);
    if !p.exists() {
        return Ok(false);
    }
    let ext = p.extension().and_then(|s| s.to_str()).unwrap_or("");
    if ext != BACKUP_FILE_EXTENSION {
        return Err(format!(
            "Refusing to delete non-backup file '{}'",
            p.display()
        ));
    }
    // Only plain files inside the vault's backups folder or the chosen cloud folder.
    if fs::symlink_metadata(p).is_ok_and(|m| m.file_type().is_symlink()) {
        return Err(format!("Refusing to delete symbolic link '{}'", p.display()));
    }
    let parent = p
        .canonicalize()
        .ok()
        .and_then(|c| c.parent().map(Path::to_path_buf))
        .ok_or_else(|| format!("Cannot resolve '{}'", p.display()))?;
    let mut allowed = vec![vault_root.join("backups")];
    allowed.extend(load_backup_settings_in_root(vault_root).cloud_folder_path.map(PathBuf::from));
    if !allowed.iter().filter_map(|a| a.canonicalize().ok()).any(|a| parent == a) {
        return Err(format!(
            "Refusing to delete '{}': it is outside the backup folders",
            p.display()
        ));
    }
    fs::remove_file(p).map_err(|e| format!("Failed deleting backup '{}': {e}", p.display()))?;
    Ok(true)
}

fn dir_is_writable(dir: &Path) -> bool {
    if !dir.is_dir() {
        return false;
    }
    let mut rnd = [0u8; 8];
    let _ = getrandom::getrandom(&mut rnd);
    let probe = dir.join(format!(".parabola_write_probe_{}_{:016x}", std::process::id(), u64::from_le_bytes(rnd)));
    // create_new: never follows a planted symlink.
    match fs::OpenOptions::new().write(true).create_new(true).open(&probe).and_then(|mut f| f.write_all(b"ok")) {
        Ok(_) => {
            let _ = fs::remove_file(&probe);
            true
        }
        Err(_) => false,
    }
}

pub fn detect_desktop_cloud_folders() -> Vec<DetectedCloudFolder> {
    let mut out = Vec::new();
    let mut seen: BTreeSet<PathBuf> = BTreeSet::new();

    let mut push_if_exists = |provider: &str, label: String, dir: PathBuf| {
        if dir.is_dir() && seen.insert(dir.clone()) {
            out.push(DetectedCloudFolder {
                provider: provider.to_string(),
                label,
                path: dir.to_string_lossy().to_string(),
                writable: dir_is_writable(&dir),
            });
        }
    };

    if let Ok(env_ic) = std::env::var("PARABOLA_ICLOUD_DIR") {
        let trimmed = env_ic.trim();
        if !trimmed.is_empty() {
            push_if_exists(
                "icloud",
                "iCloud Drive (Configured)".to_string(),
                PathBuf::from(trimmed),
            );
        }
    }
    if let Ok(env_gd) = std::env::var("PARABOLA_GDRIVE_DIR") {
        let trimmed = env_gd.trim();
        if !trimmed.is_empty() {
            push_if_exists(
                "google_drive",
                "Google Drive (Configured)".to_string(),
                PathBuf::from(trimmed),
            );
        }
    }

    if let Some(home) = user_home_dir() {
        let icloud_docs = home.join("Library/Mobile Documents/com~apple~CloudDocs");
        push_if_exists("icloud", "iCloud Drive".to_string(), icloud_docs);

        let cloud_storage = home.join("Library/CloudStorage");
        if let Ok(entries) = fs::read_dir(&cloud_storage) {
            for e in entries.flatten() {
                let name = e.file_name().to_string_lossy().to_string();
                if name.starts_with("GoogleDrive") && e.path().is_dir() {
                    let my_drive = e.path().join("My Drive");
                    let target = if my_drive.is_dir() {
                        my_drive
                    } else {
                        e.path()
                    };
                    push_if_exists("google_drive", format!("Google Drive ({name})"), target);
                }
            }
        }

        for candidate in ["Google Drive", "GoogleDrive", "My Drive"] {
            let p = home.join(candidate);
            if p.is_dir() {
                push_if_exists("google_drive", format!("Google Drive ({candidate})"), p);
            }
        }
    }

    out
}

pub fn sync_cloud_folder_backup(
    folder_path: Option<&str>,
    provider_tag: Option<&str>,
    include_media: Option<bool>,
) -> Result<BackupArchiveSummary, String> {
    sync_cloud_folder_backup_in_root(
        &resolve_vault_root_dir(),
        folder_path,
        provider_tag,
        include_media,
    )
}

pub fn sync_cloud_folder_backup_in_root(
    vault_root: &Path,
    folder_path: Option<&str>,
    provider_tag: Option<&str>,
    include_media: Option<bool>,
) -> Result<BackupArchiveSummary, String> {
    let settings = load_backup_settings_in_root(vault_root);
    let detected = detect_desktop_cloud_folders();
    let eff_folder = folder_path
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .or_else(|| settings.cloud_folder_path.as_deref().map(PathBuf::from))
        .or_else(|| {
            if let Some(tag) = provider_tag {
                detected
                    .iter()
                    .find(|d| d.provider.eq_ignore_ascii_case(tag))
                    .map(|d| PathBuf::from(&d.path))
            } else {
                detected.first().map(|d| PathBuf::from(&d.path))
            }
        })
        .ok_or_else(|| {
            "No cloud sync folder configured or detected. Choose a folder or use Manual File Backup."
                .to_string()
        })?;

    let target_dir = if eff_folder
        .file_name()
        .and_then(|s| s.to_str())
        .map(|s| s.eq_ignore_ascii_case("PARABOLA Backups"))
        .unwrap_or(false)
    {
        eff_folder
    } else {
        eff_folder.join("PARABOLA Backups")
    };
    fs::create_dir_all(&target_dir).map_err(|e| {
        format!(
            "Failed creating cloud backup folder '{}': {e}",
            target_dir.display()
        )
    })?;

    let stamp = Utc::now().format("%Y%m%d_%H%M%S_%3f");
    let tag = provider_tag
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("cloud_folder");
    let dest = target_dir.join(format!("parabola_auto_{stamp}.{BACKUP_FILE_EXTENSION}"));

    let summary = create_vault_backup_in_root(
        vault_root,
        Some(&dest.to_string_lossy()),
        Some(&format!("Auto-Sync ({tag})")),
        include_media,
        Some(tag),
    )?;

    // Prune older automatic snapshots beyond max_auto_snapshots
    let max_keep = settings.max_auto_snapshots.clamp(1, 100);
    let mut autos: Vec<BackupArchiveSummary> = list_backups_in_dir(&target_dir)
        .into_iter()
        .filter(|b| b.file_name.starts_with("parabola_auto_"))
        .collect();
    if autos.len() > max_keep {
        for old in autos.drain(max_keep..) {
            let _ = fs::remove_file(&old.path);
        }
    }

    Ok(summary)
}

pub fn get_backup_system_status() -> BackupSystemStatus {
    get_backup_system_status_in_root(&resolve_vault_root_dir())
}

pub fn get_backup_system_status_in_root(vault_root: &Path) -> BackupSystemStatus {
    let settings = load_backup_settings_in_root(vault_root);
    let mut paths: Vec<(String, PathBuf)> = Vec::new();
    let _ = collect_vault_files_recursive(
        vault_root,
        &vault_root.join("cases"),
        "cases",
        true,
        &mut paths,
    );
    let _ = collect_vault_files_recursive(
        vault_root,
        &vault_root.join("wallpapers"),
        "wallpapers",
        true,
        &mut paths,
    );
    let _ = collect_vault_files_recursive(
        vault_root,
        &vault_root.join("glyphs"),
        "glyphs",
        true,
        &mut paths,
    );
    for cfg in [
        "ui_preferences.json",
        "pattern_watches.json",
        "preferences.json",
        KB_USER_STORE_FILENAME,
        "notification_bus.json",
        "sidereal_presets.json",
    ] {
        let p = vault_root.join(cfg);
        if p.is_file() {
            paths.push((cfg.to_string(), p));
        }
    }
    let mut blobs: Vec<(String, Vec<u8>)> = Vec::with_capacity(paths.len());
    for (rel, p) in paths {
        if let Ok(b) = crate::vault_crypto::read_vault_file_bytes(vault_root, &p) {
            blobs.push((rel, b));
        }
    }
    let counts = compute_counts_from_raw(blobs.iter().map(|(r, b)| (r.as_str(), b.as_slice())));

    BackupSystemStatus {
        vault_root: vault_root.to_string_lossy().to_string(),
        case_count: counts.case_count,
        chart_count: counts.chart_count,
        note_count: counts.note_count,
        zr_page_count: counts.zr_page_count,
        calculation_count: counts.calculation_count,
        media_file_count: counts.media_file_count,
        custom_theme_count: counts.custom_theme_count,
        pattern_watch_count: counts.pattern_watch_count,
        user_knowledge_count: counts.user_knowledge_count,
        user_factoid_count: counts.user_factoid_count,
        settings,
        local_backups: list_backups_in_dir(&vault_root.join("backups")),
        detected_cloud_folders: detect_desktop_cloud_folders(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn delete_local_backup_refuses_files_outside_backup_folders() {
        let tmp = std::env::temp_dir().join(format!("parabola_del_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let (vault, other) = (tmp.join("vault"), tmp.join("other"));
        fs::create_dir_all(vault.join("backups")).unwrap();
        fs::create_dir_all(&other).unwrap();
        let outside = other.join("x.parabola-backup");
        let inside = vault.join("backups/y.parabola-backup");
        fs::write(&outside, b"x").unwrap();
        fs::write(&inside, b"y").unwrap();
        assert!(delete_local_backup_in_root(&vault, &outside.to_string_lossy()).is_err());
        assert!(outside.exists());
        assert!(delete_local_backup_in_root(&vault, &inside.to_string_lossy()).unwrap());
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn restore_refuses_garbage_archive() {
        let tmp = std::env::temp_dir().join(format!("parabola_cap_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();
        let p = tmp.join("a.parabola-backup");
        fs::write(&p, b"{not json").unwrap();
        assert!(restore_vault_backup_in_root(&tmp, &p.to_string_lossy(), RestoreMode::Merge).is_err());
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn case_scoped_backup_keeps_linked_chart_and_its_photo() {
        use crate::cases::*;
        let tmp = std::env::temp_dir().join(format!("parabola_backup_links_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let (src, dst) = (tmp.join("src"), tmp.join("dst"));
        let root = src.join("cases");
        let chart = CaseChartInput {
            label: "Gran".to_string(),
            role: "natal".to_string(),
            year: 1940,
            month: Some(5),
            day: Some(6),
            time_type: "NOON".to_string(),
            ..Default::default()
        };
        let home = create_case_in_dir(&root, "Gran", "person", "", vec![], None, Some(chart)).unwrap();
        let gran = home.charts[0].id.clone();
        let png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==";
        let h = attach_case_media_bytes_in_dir(&root, &home.id, "gran.png", png, "").unwrap();
        set_chart_photo_in_dir(&root, &home.id, &gran, Some(&h.media[0].id), "Gran").unwrap();
        let fam = create_case_in_dir(&root, "Family", "family", "", vec![], None, None).unwrap();
        link_chart_to_case_in_dir(&root, &fam.id, &home.id, &gran).unwrap();

        let archive = tmp.join("fam.parabola-backup");
        let scope = BackupScope { case_ids: vec![fam.id.clone()], include_preferences: false, ..Default::default() };
        create_vault_backup_with_options_in_root(
            &src, Some(&archive.to_string_lossy()), Some("Family only"), Some(true), Some("manual_file"),
            Some(scope), None,
        )
        .unwrap();
        restore_vault_backup_in_root(&dst, &archive.to_string_lossy(), RestoreMode::Merge).unwrap();

        let restored = get_case_in_dir(&dst.join("cases"), &fam.id).unwrap();
        assert_eq!(restored.charts.len(), 1);
        let c = &restored.charts[0];
        assert_eq!((c.label.as_str(), c.linked_from_case_id.as_deref()), ("Gran", Some(home.id.as_str())));
        assert!(export_chart_photo_in_dir(&dst.join("cases"), &fam.id, &gran).unwrap().is_some());
        // Restoring into the original vault reuses the home case instead of duplicating it.
        restore_vault_backup_in_root(&src, &archive.to_string_lossy(), RestoreMode::Merge).unwrap();
        assert_eq!(list_cases_in_dir(&root).len(), 2);
        let _ = fs::remove_dir_all(&tmp);
    }

    fn seed_test_vault(root: &Path) {
        let case_a = root.join("cases/case_alpha");
        fs::create_dir_all(case_a.join("charts")).unwrap();
        fs::create_dir_all(case_a.join("notes")).unwrap();
        fs::create_dir_all(case_a.join("zr")).unwrap();
        fs::create_dir_all(case_a.join("media")).unwrap();
        fs::write(
            case_a.join("case.toml"),
            "id = \"case_alpha\"\ntitle = \"Alpha Subject\"\ncategory = \"person\"\ncreated_utc = \"2026-01-01T00:00:00Z\"\nupdated_utc = \"2026-01-01T00:00:00Z\"\n",
        )
        .unwrap();
        fs::write(
            case_a.join("charts/natal.toml"),
            "title = \"Natal\"\n[birth]\nyear = 1990\nmonth = 6\nday = 15\n",
        )
        .unwrap();
        fs::write(case_a.join("notes/n1.md"), "# Note 1\nBody").unwrap();
        fs::write(
            case_a.join("zr/zr_fortune.toml"),
            "lot_name = \"Fortune\"\n",
        )
        .unwrap();
        fs::write(case_a.join("media/manifest.toml"), "items = []\n").unwrap();
        fs::write(case_a.join("media/photo.png"), b"\x89PNG\r\n\x1a\nFAKEPNG").unwrap();

        fs::create_dir_all(root.join("wallpapers")).unwrap();
        fs::write(
            root.join("wallpapers/obs_night.png"),
            b"\x89PNG\r\n\x1a\nWALL",
        )
        .unwrap();

        fs::write(
            root.join(KB_USER_STORE_FILENAME),
            r#"{"articles":[{"slug":"kb://user/almuten-note","category":"traditions","title":"Almuten Field Note","subtitle":"Custom score","symbol":"⚜","body":"Weighted dignity test","notes":"","traditions":["medieval","personal"],"tags":["dignity"],"relatedSlugs":[],"factoids":[],"createdUtc":"2026-01-01T00:00:00Z","updatedUtc":"2026-01-01T00:00:00Z"}],"factoidAdditions":[{"targetSlug":"kb://bodies/saturn","factoid":{"id":"uf_test_1","tradition":"hellenistic","term":"Kronos","text":"Attached note","tags":["test"],"isUserContributed":true}}]}"#,
        )
        .unwrap();

        fs::write(
            root.join("ui_preferences.json"),
            r#"{"activeThemeId":"cupertino_dark","customThemes":[{"id":"custom_teal","name":"Teal","subtitle":"Custom"}],"timelineLenses":{"enabledLenses":["transits","zr_spirit"]},"defaultChartSettings":{"houseSystem":"M","harmonicNumber":9},"investigatorProfile":{"displayName":"Kepler","promptCompleted":true}}"#,
        )
        .unwrap();
        fs::write(root.join("pattern_watches.json"), "[]").unwrap();
        fs::write(
            root.join("backup_settings.json"),
            r#"{"preferredProvider":"none"}"#,
        )
        .unwrap();
    }

    #[test]
    fn full_backup_inspect_and_restore_merge_replace_round_trip() {
        let tmp = std::env::temp_dir().join(format!("parabola_backup_rt_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let vault_a = tmp.join("vault_a");
        seed_test_vault(&vault_a);

        let archive_path = tmp.join("manual_export.parabola-backup");
        let summary = create_vault_backup_in_root(
            &vault_a,
            Some(&archive_path.to_string_lossy()),
            Some("Manual Archive"),
            Some(true),
            Some("manual_file"),
        )
        .unwrap();

        assert_eq!(summary.case_count, 1);
        assert_eq!(summary.chart_count, 1);
        assert_eq!(summary.note_count, 1);
        assert_eq!(summary.zr_page_count, 1);
        assert_eq!(summary.media_file_count, 1);
        assert_eq!(summary.custom_theme_count, 1);
        assert_eq!(summary.user_knowledge_count, 1);
        assert_eq!(summary.user_factoid_count, 1);
        assert_eq!(summary.hash8.len(), 8);

        let inspected = inspect_vault_backup(&summary.path).unwrap();
        assert!(inspected.verified);
        assert_eq!(inspected.summary.user_knowledge_count, 1);
        assert_eq!(inspected.case_titles, vec!["Alpha Subject"]);
        // backup_settings.json must never be included in the backup archive
        assert!(
            !fs::read_to_string(&archive_path)
                .unwrap()
                .contains("backup_settings.json")
        );

        // Replace restore onto a vault with an existing case -> creates pre-restore safety snapshot
        let vault_b = tmp.join("vault_b");
        fs::create_dir_all(vault_b.join("cases/old_case")).unwrap();
        fs::write(
            vault_b.join("cases/old_case/case.toml"),
            "id = \"old_case\"\ntitle = \"Existing Case\"\ncategory = \"person\"\ncreated_utc = \"2026-01-01T00:00:00Z\"\nupdated_utc = \"2026-01-01T00:00:00Z\"\n",
        )
        .unwrap();
        let rep_report =
            restore_vault_backup_in_root(&vault_b, &summary.path, RestoreMode::Replace).unwrap();
        assert!(rep_report.pre_restore_snapshot_path.is_some());
        assert!(Path::new(rep_report.pre_restore_snapshot_path.as_ref().unwrap()).is_file());
        assert_eq!(rep_report.restored_user_knowledge, 1);
        assert_eq!(rep_report.restored_user_factoids, 1);
        assert!(!vault_b.join("cases/old_case").exists());
        assert!(vault_b.join("cases/case_alpha/media/photo.png").is_file());
        assert!(vault_b.join("wallpapers/obs_night.png").is_file());
        assert!(vault_b.join(KB_USER_STORE_FILENAME).is_file());

        // Merge restore onto a vault where case_alpha exists with a DIFFERENT title -> remaps safely!
        let vault_c = tmp.join("vault_c");
        fs::create_dir_all(vault_c.join("cases/case_alpha")).unwrap();
        fs::write(
            vault_c.join("cases/case_alpha/case.toml"),
            "id = \"case_alpha\"\ntitle = \"Different Person\"\ncategory = \"person\"\ncreated_utc = \"2026-01-01T00:00:00Z\"\nupdated_utc = \"2026-01-01T00:00:00Z\"\n",
        )
        .unwrap();
        fs::write(
            vault_c.join("ui_preferences.json"),
            r#"{"activeThemeId":"cupertino_light","customThemes":[{"id":"local_only","name":"Local","subtitle":"L"}]}"#,
        )
        .unwrap();
        fs::write(
            vault_c.join(KB_USER_STORE_FILENAME),
            r#"{"articles":[{"slug":"kb://user/local-kb","category":"user_notes","title":"Local KB","subtitle":"","symbol":"✎","body":"Local note","notes":"","traditions":["personal"],"tags":[],"relatedSlugs":[],"factoids":[],"createdUtc":"2026-01-01T00:00:00Z","updatedUtc":"2026-01-01T00:00:00Z"}],"factoidAdditions":[]}"#,
        )
        .unwrap();
        let merge_report =
            restore_vault_backup_in_root(&vault_c, &summary.path, RestoreMode::Merge).unwrap();
        assert_eq!(merge_report.restored_cases, 1);
        assert_eq!(merge_report.restored_custom_themes, 1);
        assert_eq!(merge_report.restored_user_knowledge, 1);
        assert_eq!(merge_report.restored_user_factoids, 1);
        assert!(vault_c.join("cases/case_alpha/case.toml").is_file());
        assert!(
            vault_c
                .join("cases/case_alpha_imported/case.toml")
                .is_file()
        );
        assert!(vault_c.join("wallpapers/obs_night.png").is_file());
        let merged_ui = fs::read_to_string(vault_c.join("ui_preferences.json")).unwrap();
        assert!(merged_ui.contains("local_only"));
        assert!(merged_ui.contains("custom_teal"));
        assert!(merged_ui.contains("defaultChartSettings"));
        assert!(merged_ui.contains("investigatorProfile"));
        assert!(merged_ui.contains("zr_spirit"));
        let merged_kb = fs::read_to_string(vault_c.join(KB_USER_STORE_FILENAME)).unwrap();
        assert!(merged_kb.contains("local-kb"));
        assert!(merged_kb.contains("almuten-note"));

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn tampered_checksum_and_path_traversal_are_rejected() {
        let tmp = std::env::temp_dir().join(format!("parabola_backup_sec_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let vault = tmp.join("vault");
        seed_test_vault(&vault);

        let archive = tmp.join("clean.parabola-backup");
        let summary = create_vault_backup_in_root(
            &vault,
            Some(&archive.to_string_lossy()),
            None,
            Some(false),
            None,
        )
        .unwrap();
        assert_eq!(summary.media_file_count, 0);

        let raw = fs::read_to_string(&archive).unwrap();
        let tampered = raw.replacen(&summary.hash8, "deadbeef", 1);
        let tampered_path = tmp.join("tampered.parabola-backup");
        fs::write(&tampered_path, tampered).unwrap();
        assert!(inspect_vault_backup(&tampered_path.to_string_lossy()).is_err());

        // Craft archive with ../evil relPath and valid outer BLAKE3
        assert!(!is_safe_backup_rel_path("../evil.txt"));
        assert!(!is_safe_backup_rel_path("cases/a/../../evil.txt"));
        assert!(!is_safe_backup_rel_path("/etc/passwd"));
        assert!(!is_safe_backup_rel_path("backup_settings.json"));
        assert!(!is_safe_backup_rel_path(".cloud_credentials.json"));

        let evil_bytes = b"evil";
        let evil_entry = VaultBackupEntry {
            rel_path: "../evil.txt".to_string(),
            size_bytes: evil_bytes.len() as u64,
            blake3_hex: blake3::hash(evil_bytes).to_hex().to_string(),
            data_b64: encode_base64_standard(evil_bytes),
        };
        let payload = serde_json::to_vec(&VaultSnapshotPayload {
            created_utc: Utc::now().to_rfc3339(),
            app_version: "0.1.0".to_string(),
            includes_media: false,
            entries: vec![evil_entry],
            protected_items: Vec::new(),
        })
        .unwrap();
        let b3 = blake3::hash(&payload).to_hex().to_string();
        let mut enc = DeflateEncoder::new(Vec::new(), Compression::best());
        enc.write_all(&payload).unwrap();
        let comp = enc.finish().unwrap();
        let env = BackupArchiveEnvelope {
            format: BACKUP_FORMAT_VERSION.to_string(),
            created_utc: Utc::now().to_rfc3339(),
            app_version: "0.1.0".to_string(),
            label: None,
            blake3_hex: b3.clone(),
            hash8: b3[..8].to_string(),
            includes_media: false,
            uncompressed_bytes: payload.len() as u64,
            case_count: 0,
            chart_count: 0,
            note_count: 0,
            zr_page_count: 0,
            calculation_count: 0,
            media_file_count: 0,
            custom_theme_count: 0,
            pattern_watch_count: 0,
            user_knowledge_count: 0,
            user_factoid_count: 0,
            case_titles: vec![],
            encrypted: false,
            encryption_mode: None,
            key_hint: None,
            selective: false,
            scope_summary: None,
            payload_deflate_b64: encode_base64_standard(&comp),
            payload_encrypted: None,
            platform_wrapped_key: None,
            passphrase_wrapped_key: None,
        };
        let evil_path = tmp.join("evil.parabola-backup");
        fs::write(&evil_path, serde_json::to_vec(&env).unwrap()).unwrap();
        assert!(
            restore_vault_backup_in_root(
                &tmp.join("target_vault"),
                &evil_path.to_string_lossy(),
                RestoreMode::Merge
            )
            .is_err()
        );

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn cloud_folder_sync_prunes_old_auto_snapshots() {
        let tmp =
            std::env::temp_dir().join(format!("parabola_backup_prune_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let vault = tmp.join("vault");
        let cloud_dir = tmp.join("mock_icloud_drive");
        seed_test_vault(&vault);
        fs::create_dir_all(&cloud_dir).unwrap();

        save_backup_settings_in_root(
            &vault,
            BackupSettings {
                preferred_provider: "icloud".to_string(),
                auto_backup_enabled: true,
                include_media: true,
                max_auto_snapshots: 2,
                cloud_folder_path: Some(cloud_dir.to_string_lossy().to_string()),
                ..Default::default()
            },
        )
        .unwrap();

        for i in 0..4 {
            // Slight delay ensures distinct millisecond timestamps
            std::thread::sleep(std::time::Duration::from_millis(5));
            let s = sync_cloud_folder_backup_in_root(&vault, None, Some("icloud"), None).unwrap();
            assert!(Path::new(&s.path).is_file(), "iter {i}");
        }

        let stored = list_backups_in_dir(&cloud_dir.join("PARABOLA Backups"));
        assert_eq!(stored.len(), 2);

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn encrypted_full_and_selective_backups_roundtrip_and_reject_wrong_passphrase() {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let tmp = std::env::temp_dir().join(format!("parabola_backup_enc_sel_{nanos}"));
        let _ = fs::remove_dir_all(&tmp);
        let vault_a = tmp.join("vault_a");
        seed_test_vault(&vault_a);
        // Add a second case so selective scoping can isolate case_beta alone
        let case_b = vault_a.join("cases/case_beta");
        fs::create_dir_all(case_b.join("charts")).unwrap();
        fs::create_dir_all(case_b.join("notes")).unwrap();
        fs::write(
            case_b.join("case.toml"),
            "id = \"case_beta\"\ntitle = \"Beta Secret Case\"\ncategory = \"person\"\ncreated_utc = \"2026-01-01T00:00:00Z\"\nupdated_utc = \"2026-01-01T00:00:00Z\"\n",
        )
        .unwrap();
        fs::write(
            case_b.join("notes/secret_note.toml"),
            "id = \"secret_note\"\ntitle = \"Secret Note\"\ncontent = \"Confidential note\"\npinned = false\ncreated_utc = \"2026-01-01T00:00:00Z\"\nupdated_utc = \"2026-01-01T00:00:00Z\"\n",
        )
        .unwrap();

        let enc_archive = tmp.join("encrypted_full.parabola-backup");
        let summary = create_vault_backup_with_options_in_root(
            &vault_a,
            Some(&enc_archive.to_string_lossy()),
            Some("Encrypted Vault Archive"),
            Some(true),
            Some("manual_file"),
            None,
            Some(BackupEncryptionOptions {
                encrypt: true,
                passphrase: Some("archive-pass-999".to_string()),
                use_vault_key: false,
                platform_key_b64: None,
                key_hint: Some("Favorite star".to_string()),
            }),
        )
        .unwrap();
        assert!(summary.encrypted);
        assert_eq!(summary.case_count, 2);

        // Plaintext archive inspection without passphrase must return locked=true and leak NO titles!
        let disk_raw = fs::read_to_string(&enc_archive).unwrap();
        assert!(!disk_raw.contains("Alpha Subject"));
        assert!(!disk_raw.contains("Beta Secret Case"));
        let locked_insp = inspect_vault_backup(&enc_archive.to_string_lossy()).unwrap();
        assert!(locked_insp.locked);
        assert!(!locked_insp.verified);
        assert!(locked_insp.case_titles.is_empty());
        assert_eq!(
            locked_insp.summary.key_hint.as_deref(),
            Some("Favorite star")
        );

        // Wrong passphrase must fail cleanly
        assert!(
            inspect_vault_backup_with_auth_in_root(
                &vault_a,
                &enc_archive.to_string_lossy(),
                Some("wrong-pass"),
                None,
            )
            .is_err()
        );

        // Correct passphrase verifies & reveals titles
        let ok_insp = inspect_vault_backup_with_auth_in_root(
            &vault_a,
            &enc_archive.to_string_lossy(),
            Some("archive-pass-999"),
            None,
        )
        .unwrap();
        assert!(ok_insp.verified);
        assert!(!ok_insp.locked);
        assert_eq!(
            ok_insp.case_titles,
            vec!["Alpha Subject", "Beta Secret Case"]
        );

        // Selective encrypted single-note backup -> restores ONLY case_beta & secret_note into an encrypted vault!
        let sel_archive = tmp.join("selective_note.parabola-backup");
        let sel_summary = create_vault_backup_with_options_in_root(
            &vault_a,
            Some(&sel_archive.to_string_lossy()),
            Some("Just Secret Note"),
            Some(false),
            Some("manual_file"),
            Some(BackupScope {
                case_ids: vec![],
                chart_ids: vec![],
                note_ids: vec!["secret_note".to_string()],
                zr_ids: vec![],
                calculation_ids: vec![],
                include_preferences: false,
            }),
            Some(BackupEncryptionOptions {
                encrypt: true,
                passphrase: Some("note-backup-key".to_string()),
                ..Default::default()
            }),
        )
        .unwrap();
        assert!(sel_summary.selective);
        assert_eq!(sel_summary.case_count, 1);
        assert_eq!(sel_summary.note_count, 1);
        assert_eq!(sel_summary.custom_theme_count, 0);
        assert_eq!(
            sel_summary.scope_summary.as_deref(),
            Some("1 note(s) | no-prefs")
        );
        let sel_raw = fs::read_to_string(&sel_archive).unwrap();
        assert!(!sel_raw.contains("secret_note"));
        assert!(!sel_raw.contains("Beta Secret Case"));

        let target_vault = tmp.join("target_enc_vault");
        fs::create_dir_all(&target_vault).unwrap();
        crate::vault_crypto::enable_vault_encryption_in_root(
            &target_vault,
            Some("target-vault-pw"),
            None,
            None,
            Some(true),
            Some(30),
        )
        .unwrap();

        let report = restore_vault_backup_with_auth_in_root(
            &target_vault,
            &sel_archive.to_string_lossy(),
            RestoreMode::Merge,
            Some("note-backup-key"),
            None,
        )
        .unwrap();
        assert_eq!(report.restored_cases, 1);
        assert_eq!(report.restored_notes, 1);
        assert!(!target_vault.join("cases/case_alpha").exists());
        assert!(
            target_vault
                .join("cases/case_beta/notes/secret_note.toml")
                .is_file()
        );
        // Restored file must be encrypted on disk inside the encrypted target vault!
        let restored_raw =
            fs::read(target_vault.join("cases/case_beta/notes/secret_note.toml")).unwrap();
        assert!(crate::vault_crypto::is_encrypted_blob(&restored_raw));

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn full_backup_preserves_locked_selective_item_zero_knowledge_and_restores_still_encrypted() {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let tmp = std::env::temp_dir().join(format!("parabola_backup_zk_{nanos}"));
        let _ = fs::remove_dir_all(&tmp);
        let src_vault = tmp.join("src_vault");
        let case_dir = src_vault.join("cases").join("private_case");
        fs::create_dir_all(case_dir.join("charts")).unwrap();
        fs::write(
            case_dir.join("case.toml"),
            b"id = \"private_case\"\ntitle = \"Client One\"\n",
        )
        .unwrap();
        fs::write(
            case_dir.join("charts/natal.toml"),
            b"id = \"natal\"\nlabel = \"Confidential Natal Secret\"\n",
        )
        .unwrap();

        // Encrypt & lock ONLY the chart (leaving vault unencrypted)
        crate::vault_crypto::encrypt_vault_item_in_root(
            &src_vault,
            "chart",
            "private_case",
            Some("natal"),
            false,
            Some("chart-item-pass"),
            None,
            None,
            Some("Confidential Chart"),
        )
        .unwrap();
        crate::vault_crypto::lock_vault_item_in_root(
            &src_vault,
            "chart",
            "private_case",
            Some("natal"),
        );

        // Full unencrypted backup must succeed while chart stays locked & opaque ciphertext!
        let archive = tmp.join("full_with_locked.parabola-backup");
        let sum = create_vault_backup_in_root(
            &src_vault,
            Some(&archive.to_string_lossy()),
            Some("ZK Test"),
            Some(true),
            None,
        )
        .expect("full backup succeeds even with a locked selective chart");
        assert_eq!(sum.case_count, 1);
        assert_eq!(sum.chart_count, 1);

        let raw_archive = fs::read_to_string(&archive).unwrap();
        assert!(!raw_archive.contains("Confidential Natal Secret"));

        // Restore into a fresh vault -> chart arrives still locked/encrypted, and unlockable with item passphrase
        let dst_vault = tmp.join("dst_vault");
        fs::create_dir_all(&dst_vault).unwrap();
        let rep = restore_vault_backup_in_root(
            &dst_vault,
            &archive.to_string_lossy(),
            RestoreMode::Replace,
        )
        .unwrap();
        assert_eq!(rep.restored_cases, 1);
        assert_eq!(rep.restored_charts, 1);

        let dst_chart = dst_vault.join("cases/private_case/charts/natal.toml");
        assert!(crate::vault_crypto::is_encrypted_blob(
            &fs::read(&dst_chart).unwrap()
        ));
        assert!(matches!(
            crate::vault_crypto::read_vault_file_bytes(&dst_vault, &dst_chart),
            Err(crate::vault_crypto::VaultIoError::Locked { .. })
        ));

        crate::vault_crypto::unlock_vault_item_in_root(
            &dst_vault,
            "chart",
            "private_case",
            Some("natal"),
            Some("chart-item-pass"),
            None,
        )
        .unwrap();
        let recovered = crate::vault_crypto::read_vault_file_bytes(&dst_vault, &dst_chart).unwrap();
        assert!(String::from_utf8_lossy(&recovered).contains("Confidential Natal Secret"));

        let _ = fs::remove_dir_all(&tmp);
    }
}
