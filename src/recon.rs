//! PARABOLA Recon Tool — Cross-Browser WebExtension Native Messaging Host,
//! Idempotent Case Dossier Sync, and Desktop GUI Launcher.
//!
//! Connects Chromium (Chrome, Edge, Brave, Vivaldi, Opera, Arc), Firefox/LibreWolf,
//! and Safari macOS extensions directly to the PARABOLA Aphelion Intent Bus.
//!
//! IMPORTANT: While `run_native_messaging_host()` is active, `stdout` is strictly
//! reserved for 4-byte little-endian length-prefixed JSON frames per the WebExtensions
//! Native Messaging specification. Never write debug output to `stdout`.

use std::fs;
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command as ProcessCommand, Stdio};

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::cases::{
    CaseChartInput, CaseChartRecord, CaseNote, InvestigationCase, attach_case_media_bytes_in_dir,
    create_case_in_dir, get_case_in_dir, resolve_vault_cases_dir, update_case_meta_in_dir,
    upsert_case_chart_in_dir, upsert_case_note_in_dir,
};
use crate::intent::{Command, CommandResult, Intent, IntentResult, execute_command_core, parse_intent_string};

pub const RECON_NATIVE_HOST_NAME: &str = "org.deptoftheunseen.parabola.recon";
pub const RECON_FIREFOX_EXT_ID: &str = "parabola-recon@deptoftheunseen.org";
const MAX_NATIVE_MESSAGE_BYTES: usize = 32 * 1024 * 1024;

fn default_person_cat() -> String {
    "person".to_string()
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReconNoteInput {
    #[serde(default)]
    pub note_id: Option<String>,
    pub title: String,
    #[serde(default)]
    pub content: String,
    #[serde(default)]
    pub linked_chart_id: Option<String>,
    #[serde(default)]
    pub pinned: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReconMediaInput {
    #[serde(default)]
    pub client_id: Option<String>,
    pub filename: String,
    pub data_base64: String,
    #[serde(default)]
    pub caption: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReconDossierInput {
    #[serde(default)]
    pub case_id: Option<String>,
    #[serde(default)]
    pub title: String,
    #[serde(default = "default_person_cat")]
    pub category: String,
    #[serde(default)]
    pub summary: String,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub subject_pronouns: Option<String>,
    #[serde(default)]
    pub source_url: Option<String>,
    #[serde(default)]
    pub source_title: Option<String>,
    #[serde(default)]
    pub charts: Vec<CaseChartInput>,
    #[serde(default)]
    pub notes: Vec<ReconNoteInput>,
    #[serde(default)]
    pub media: Vec<ReconMediaInput>,
    #[serde(default)]
    pub launch_gui: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReconDossierResult {
    pub case: InvestigationCase,
    pub is_new_case: bool,
    pub synced_chart_ids: Vec<String>,
    pub synced_note_ids: Vec<String>,
    pub synced_media_ids: Vec<String>,
    pub launched_gui: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub launch_message: Option<String>,
    pub deep_link_uri: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GuiLaunchResult {
    pub launched: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub binary_path: Option<String>,
    pub deep_link_uri: String,
    pub message: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BrowserHostTarget {
    pub browser: String,
    pub manifest_path: String,
    pub format: String,
    pub installed: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReconHostStatus {
    pub host_name: String,
    pub wrapper_path: String,
    pub cli_binary_path: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub gui_binary_path: Option<String>,
    pub daemon_available: bool,
    pub vault_dir: String,
    pub targets: Vec<BrowserHostTarget>,
    pub chromium_manifest_preview: Value,
    pub firefox_manifest_preview: Value,
}

fn percent_encode_component(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    for b in raw.as_bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(*b as char);
            }
            b' ' => out.push_str("%20"),
            other => {
                out.push('%');
                out.push_str(&format!("{other:02X}"));
            }
        }
    }
    out
}

pub fn build_case_deep_link(case_id: &str, chart_id: Option<&str>) -> String {
    let base = format!("parabola://v1/case/{}", percent_encode_component(case_id));
    match chart_id.map(str::trim).filter(|s| !s.is_empty()) {
        Some(cid) => format!("{base}?chart={}", percent_encode_component(cid)),
        None => base,
    }
}

fn opt_coord_matches(a: Option<f64>, b: Option<f64>) -> bool {
    match (a, b) {
        (None, None) => true,
        (Some(x), Some(y)) => (x - y).abs() <= 1e-4,
        _ => false,
    }
}

fn chart_matches_existing(existing: &CaseChartRecord, input: &CaseChartInput) -> bool {
    if input.id.as_deref() != Some(existing.id.as_str()) {
        return false;
    }
    let clean_label = if input.label.trim().is_empty() {
        "Untitled Chart"
    } else {
        input.label.trim()
    };
    if existing.label != clean_label {
        return false;
    }
    if existing.role != input.role.trim().to_ascii_lowercase() {
        return false;
    }
    if existing.year != input.year || existing.month != input.month || existing.day != input.day {
        return false;
    }
    if existing.time_type != input.time_type.trim().to_ascii_uppercase() {
        return false;
    }
    let norm_in_time = input.time_str.as_deref().map(str::trim).filter(|s| !s.is_empty());
    if existing.time_str.as_deref() != norm_in_time {
        return false;
    }
    let norm_in_loc = input
        .location_name
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let in_has_loc = norm_in_loc.is_some() || (input.lat.is_some() && input.lon.is_some());
    if existing.location_known != in_has_loc {
        return false;
    }
    if !opt_coord_matches(existing.lat, input.lat) || !opt_coord_matches(existing.lon, input.lon) {
        return false;
    }
    if existing.hsys != input.hsys.trim() {
        return false;
    }
    if existing.rodden_rating != input.rodden_rating {
        return false;
    }
    true
}

fn note_matches_existing(existing: &CaseNote, input: &ReconNoteInput) -> bool {
    if input.note_id.as_deref() != Some(existing.id.as_str()) {
        return false;
    }
    let title = if input.title.trim().is_empty() {
        "Untitled Note"
    } else {
        input.title.trim()
    };
    existing.title == title
        && existing.content == input.content
        && existing.linked_chart_id == input.linked_chart_id
        && existing.pinned == input.pinned
}

fn decode_media_payload_len_and_bytes(raw_b64: &str) -> Option<Vec<u8>> {
    let trimmed = raw_b64.trim();
    let payload = if let Some(rest) = trimmed.strip_prefix("data:") {
        rest.split_once(',').map(|(_, b)| b).unwrap_or(trimmed)
    } else {
        trimmed
    };
    let clean: String = payload.chars().filter(|c| !c.is_ascii_whitespace()).collect();
    if clean.is_empty() {
        return None;
    }
    crate::codec::decode_base64_standard(&clean).ok()
}

pub fn save_recon_dossier(input: &ReconDossierInput) -> Result<ReconDossierResult, String> {
    save_recon_dossier_in_dir(&resolve_vault_cases_dir(), input, true)
}

fn resolve_synced_id<'a>(
    preferred: Option<&'a str>,
    before_ids: &[String],
    after_ids: impl Iterator<Item = &'a str>,
) -> Option<String> {
    let after: Vec<&str> = after_ids.collect();
    preferred
        .filter(|id| after.contains(id))
        .or_else(|| {
            after
                .iter()
                .copied()
                .find(|id| !before_ids.iter().any(|b| b == id))
        })
        .or_else(|| after.last().copied())
        .map(str::to_string)
}

pub(crate) fn save_recon_dossier_in_dir(
    cases_root: &Path,
    input: &ReconDossierInput,
    allow_launch: bool,
) -> Result<ReconDossierResult, String> {
    let mut tags: Vec<String> = Vec::new();
    for raw in &input.tags {
        let t = raw.trim();
        if !t.is_empty() && !tags.iter().any(|x| x.eq_ignore_ascii_case(t)) {
            tags.push(t.to_string());
        }
    }
    if !tags.iter().any(|x| x.eq_ignore_ascii_case("recon")) {
        tags.push("recon".to_string());
    }

    let derived_title = if !input.title.trim().is_empty() {
        input.title.trim().to_string()
    } else if let Some(ch) = input.charts.first().filter(|c| !c.label.trim().is_empty()) {
        ch.label.trim().to_string()
    } else if let Some(st) = input.source_title.as_deref().filter(|s| !s.trim().is_empty()) {
        st.trim().to_string()
    } else {
        "Browser Recon Case".to_string()
    };

    let derived_summary = if !input.summary.trim().is_empty() {
        input.summary.trim().to_string()
    } else if let Some(url) = input.source_url.as_deref().filter(|s| !s.trim().is_empty()) {
        format!("Captured from {}", url.trim())
    } else {
        String::new()
    };

    let requested_case_id = input.case_id.as_deref().map(str::trim).filter(|s| !s.is_empty());
    let (mut current_case, is_new_case) =
        match requested_case_id.and_then(|cid| get_case_in_dir(cases_root, cid)) {
            Some(existing) => {
                let mut merged_tags = existing.tags.clone();
                for t in &tags {
                    if !merged_tags.iter().any(|x| x.eq_ignore_ascii_case(t)) {
                        merged_tags.push(t.clone());
                    }
                }
                let updated = update_case_meta_in_dir(
                    cases_root,
                    &existing.id,
                    Some(derived_title),
                    Some(input.category.clone()),
                    if derived_summary.is_empty() {
                        None
                    } else {
                        Some(derived_summary)
                    },
                    Some(merged_tags),
                    None,
                )?;
                (updated, false)
            }
            None => {
                let created = create_case_in_dir(
                    cases_root,
                    &derived_title,
                    &input.category,
                    &derived_summary,
                    tags,
                    input.subject_pronouns.clone(),
                    None,
                )?;
                (created, true)
            }
        };

    let case_id = current_case.id.clone();

    // Sync charts idempotently without spamming revision history when unchanged.
    let mut synced_chart_ids = Vec::with_capacity(input.charts.len());
    for (idx, chart_in) in input.charts.iter().enumerate() {
        let mut normalized = chart_in.clone();
        if normalized.source_format.is_none() {
            normalized.source_format = Some("browser_recon".to_string());
        }
        let target_id = normalized
            .id
            .clone()
            .filter(|s| !s.trim().is_empty())
            .or_else(|| {
                current_case
                    .charts
                    .get(idx)
                    .filter(|c| c.label == normalized.label.trim())
                    .map(|c| c.id.clone())
            });
        normalized.id = target_id.clone();

        if let Some(existing_ch) = current_case
            .charts
            .iter()
            .find(|c| chart_matches_existing(c, &normalized))
        {
            synced_chart_ids.push(existing_ch.id.clone());
            continue;
        }

        let before_ids: Vec<String> = current_case.charts.iter().map(|c| c.id.clone()).collect();
        current_case = upsert_case_chart_in_dir(cases_root, &case_id, normalized.clone())?;
        if let Some(synced_id) = resolve_synced_id(
            target_id.as_deref(),
            &before_ids,
            current_case.charts.iter().map(|c| c.id.as_str()),
        ) {
            synced_chart_ids.push(synced_id);
        }
    }

    // Sync notes idempotently.
    let mut synced_note_ids = Vec::with_capacity(input.notes.len());
    for note_in in &input.notes {
        if let Some(existing_n) = current_case
            .notes
            .iter()
            .find(|n| note_matches_existing(n, note_in))
        {
            synced_note_ids.push(existing_n.id.clone());
            continue;
        }
        let before_ids: Vec<String> = current_case.notes.iter().map(|n| n.id.clone()).collect();
        current_case = upsert_case_note_in_dir(
            cases_root,
            &case_id,
            note_in.note_id.clone(),
            &note_in.title,
            &note_in.content,
            note_in.linked_chart_id.clone(),
            note_in.pinned,
        )?;
        if let Some(synced_id) = resolve_synced_id(
            note_in.note_id.as_deref(),
            &before_ids,
            current_case.notes.iter().map(|n| n.id.as_str()),
        ) {
            synced_note_ids.push(synced_id);
        }
    }

    // Attach media items with byte-level deduplication so repeated auto-saves
    // never duplicate screenshots or clipped page images.
    let mut synced_media_ids = Vec::with_capacity(input.media.len());
    for media_in in &input.media {
        let decoded = decode_media_payload_len_and_bytes(&media_in.data_base64);
        if let Some(ref bytes) = decoded {
            let byte_len = bytes.len() as u64;
            if let Some(existing_m) = current_case.media.iter().find(|em| {
                em.size_bytes == byte_len
                    && fs::read(&em.abs_path).ok().as_deref() == Some(bytes.as_slice())
            }) {
                synced_media_ids.push(existing_m.id.clone());
                continue;
            }
        }
        let before_ids: Vec<String> = current_case.media.iter().map(|m| m.id.clone()).collect();
        current_case = attach_case_media_bytes_in_dir(
            cases_root,
            &case_id,
            &media_in.filename,
            &media_in.data_base64,
            &media_in.caption,
        )?;
        if let Some(synced_id) = resolve_synced_id(
            None,
            &before_ids,
            current_case.media.iter().map(|m| m.id.as_str()),
        ) {
            synced_media_ids.push(synced_id);
        }
    }

    let primary_chart = synced_chart_ids
        .first()
        .map(String::as_str)
        .or(current_case.primary_chart_id.as_deref());
    let deep_link_uri = build_case_deep_link(&case_id, primary_chart);

    let (launched_gui, launch_message) = if allow_launch && input.launch_gui {
        let res = launch_parabola_gui(Some(&case_id), primary_chart, Some(&deep_link_uri));
        (res.launched, Some(res.message))
    } else {
        (false, None)
    };

    Ok(ReconDossierResult {
        case: current_case,
        is_new_case,
        synced_chart_ids,
        synced_note_ids,
        synced_media_ids,
        launched_gui,
        launch_message,
        deep_link_uri,
    })
}

pub fn discover_parabola_gui_binary() -> Option<PathBuf> {
    if let Ok(custom) = std::env::var("PARABOLA_GUI_BIN") {
        let p = PathBuf::from(custom.trim());
        if p.is_file() {
            return Some(p);
        }
    }

    let mut candidates: Vec<PathBuf> = Vec::new();
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            #[cfg(target_os = "windows")]
            {
                candidates.push(dir.join("flutter_ui.exe"));
                candidates.push(dir.join("parabola.exe"));
                candidates.push(dir.join("parabola_ui.exe"));
            }
            #[cfg(not(target_os = "windows"))]
            {
                candidates.push(dir.join("flutter_ui"));
                candidates.push(dir.join("parabola_ui"));
                candidates.push(dir.join("parabola-gui"));
            }
            // Also probe repo root above target/release/ or target/debug/
            if let Some(target_dir) = dir.parent() {
                if let Some(repo_root) = target_dir.parent() {
                    push_repo_gui_candidates(&mut candidates, repo_root);
                }
            }
        }
    }
    if let Ok(cwd) = std::env::current_dir() {
        push_repo_gui_candidates(&mut candidates, &cwd);
    }

    #[cfg(target_os = "linux")]
    {
        candidates.push(PathBuf::from("/usr/bin/parabola"));
        candidates.push(PathBuf::from("/usr/local/bin/parabola"));
        candidates.push(PathBuf::from("/usr/bin/flutter_ui"));
        candidates.push(PathBuf::from("/usr/local/bin/flutter_ui"));
    }
    #[cfg(target_os = "macos")]
    {
        candidates.push(PathBuf::from(
            "/Applications/PARABOLA.app/Contents/MacOS/PARABOLA",
        ));
        candidates.push(PathBuf::from(
            "/Applications/PARABOLA.app/Contents/MacOS/flutter_ui",
        ));
    }

    candidates.into_iter().find(|p| p.is_file())
}

fn push_repo_gui_candidates(out: &mut Vec<PathBuf>, root: &Path) {
    #[cfg(target_os = "linux")]
    {
        out.push(root.join("flutter_ui/build/linux/x64/release/bundle/flutter_ui"));
        out.push(root.join("flutter_ui/build/linux/arm64/release/bundle/flutter_ui"));
        out.push(root.join("flutter_ui/build/linux/x64/debug/bundle/flutter_ui"));
    }
    #[cfg(target_os = "macos")]
    {
        out.push(root.join(
            "flutter_ui/build/macos/Build/Products/Release/PARABOLA.app/Contents/MacOS/PARABOLA",
        ));
        out.push(root.join(
            "flutter_ui/build/macos/Build/Products/Release/flutter_ui.app/Contents/MacOS/flutter_ui",
        ));
    }
    #[cfg(target_os = "windows")]
    {
        out.push(root.join("flutter_ui/build/windows/x64/runner/Release/flutter_ui.exe"));
        out.push(root.join("flutter_ui/build/windows/x64/runner/Release/parabola.exe"));
    }
}

pub fn launch_parabola_gui(
    case_id: Option<&str>,
    chart_id: Option<&str>,
    deep_link_override: Option<&str>,
) -> GuiLaunchResult {
    launch_parabola_gui_window(
        None,
        None,
        None,
        case_id,
        chart_id,
        deep_link_override,
        false,
    )
}

pub fn launch_parabola_gui_window(
    route: Option<&str>,
    title: Option<&str>,
    args_json: Option<&str>,
    case_id: Option<&str>,
    chart_id: Option<&str>,
    deep_link_override: Option<&str>,
    new_window: bool,
) -> GuiLaunchResult {
    let deep_link_uri = match deep_link_override.map(str::trim).filter(|s| !s.is_empty()) {
        Some(u) => u.to_string(),
        None => match case_id.map(str::trim).filter(|s| !s.is_empty()) {
            Some(cid) => build_case_deep_link(cid, chart_id),
            None => match route.map(str::trim).filter(|s| !s.is_empty()) {
                Some("/planetarium") => "parabola://v1/planetarium".to_string(),
                Some("/timeline") => "parabola://v1/timeline".to_string(),
                Some("/pattern_search") => "parabola://v1/patterns".to_string(),
                _ => "parabola://v1/vault".to_string(),
            },
        },
    };

    fn push_trimmed_flag(args: &mut Vec<String>, flag: &str, val: Option<&str>) {
        if let Some(v) = val.map(str::trim).filter(|s| !s.is_empty()) {
            args.push(flag.to_string());
            args.push(v.to_string());
        }
    }

    fn spawn_quiet(cmd: &mut ProcessCommand) -> io::Result<()> {
        cmd.stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .map(|_| ())
    }

    let mut cli_args: Vec<String> = Vec::new();
    if new_window {
        cli_args.push("--new-window".to_string());
    }
    push_trimmed_flag(&mut cli_args, "--window-route", route);
    push_trimmed_flag(&mut cli_args, "--window-title", title);
    if let Some(aj) = args_json.map(str::trim).filter(|s| !s.is_empty()) {
        let encoded = crate::codec::encode_base64_url_nopad(aj.as_bytes());
        cli_args.push("--window-args".to_string());
        cli_args.push(encoded);
    }
    push_trimmed_flag(&mut cli_args, "--open-case", case_id);
    push_trimmed_flag(&mut cli_args, "--open-chart", chart_id);
    push_trimmed_flag(&mut cli_args, "--deep-link", deep_link_override);

    if let Some(bin) = discover_parabola_gui_binary() {
        #[cfg(target_os = "macos")]
        if new_window {
            if let Some(app_bundle) = bin
                .ancestors()
                .find(|p| p.extension().and_then(|e| e.to_str()) == Some("app"))
            {
                let mut open_cmd = ProcessCommand::new("open");
                open_cmd.arg("-n").arg(app_bundle);
                if !cli_args.is_empty() {
                    open_cmd.arg("--args");
                    open_cmd.args(&cli_args);
                }
                if spawn_quiet(&mut open_cmd).is_ok() {
                    return GuiLaunchResult {
                        launched: true,
                        binary_path: Some(app_bundle.to_string_lossy().to_string()),
                        deep_link_uri,
                        message: format!(
                            "Launched new PARABOLA macOS window ({})",
                            app_bundle.display()
                        ),
                    };
                }
            }
        }

        let mut cmd = ProcessCommand::new(&bin);
        cmd.args(&cli_args);
        match spawn_quiet(&mut cmd) {
            Ok(()) => {
                return GuiLaunchResult {
                    launched: true,
                    binary_path: Some(bin.to_string_lossy().to_string()),
                    deep_link_uri,
                    message: format!("Launched PARABOLA Desktop ({})", bin.display()),
                };
            }
            Err(e) => {
                return GuiLaunchResult {
                    launched: false,
                    binary_path: Some(bin.to_string_lossy().to_string()),
                    deep_link_uri,
                    message: format!("Failed to spawn {}: {e}", bin.display()),
                };
            }
        }
    }

    // Fallback to OS custom URL scheme handler (`parabola://v1/case/...`)
    let fallback_ok = try_open_deep_link_os(&deep_link_uri);
    GuiLaunchResult {
        launched: fallback_ok,
        binary_path: None,
        deep_link_uri: deep_link_uri.clone(),
        message: if fallback_ok {
            format!("Dispatched OS deep link {deep_link_uri}")
        } else {
            format!(
                "Saved to Vault. Could not locate PARABOLA Desktop binary automatically (set PARABOLA_GUI_BIN or build flutter_ui release bundle); deep link: {deep_link_uri}"
            )
        },
    }
}

fn try_open_deep_link_os(uri: &str) -> bool {
    #[cfg(target_os = "linux")]
    let res = ProcessCommand::new("xdg-open").arg(uri).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).spawn();
    #[cfg(target_os = "macos")]
    let res = ProcessCommand::new("open").arg(uri).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).spawn();
    #[cfg(target_os = "windows")]
    let res = ProcessCommand::new("cmd").args(["/C", "start", "", uri]).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).spawn();
    #[cfg(not(any(target_os = "linux", target_os = "macos", target_os = "windows")))]
    let res: io::Result<std::process::Child> = Err(io::Error::other("Unsupported OS"));

    res.is_ok()
}

// ── Aphelion Daemon Socket Bridge + Stdio Native Messaging Loop ───────────────

/// The daemon socket lives in the user's private runtime dir, never a shared
/// /tmp path another local user could squat or impersonate.
pub fn apheliond_socket_path() -> std::path::PathBuf {
    std::env::var_os("XDG_RUNTIME_DIR")
        .or_else(|| std::env::var_os("HOME"))
        .map(std::path::PathBuf::from)
        .unwrap_or_else(std::env::temp_dir)
        .join("parabola.sock")
}

pub fn is_apheliond_available() -> bool {
    #[cfg(unix)]
    {
        use std::os::unix::net::UnixStream;
        UnixStream::connect(apheliond_socket_path()).is_ok()
    }
    #[cfg(not(unix))]
    {
        false
    }
}

#[cfg(unix)]
fn try_dispatch_via_apheliond(cmd: &Command) -> Option<CommandResult> {
    use std::io::{BufRead, BufReader};
    use std::os::unix::net::UnixStream;
    use std::time::Duration;

    let mut stream = UnixStream::connect(apheliond_socket_path()).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(2)));
    let payload = serde_json::to_string(&Intent::Command(cmd.clone())).ok()?;
    stream.write_all(payload.as_bytes()).ok()?;
    stream.write_all(b"\n").ok()?;
    stream.flush().ok()?;

    let mut line = String::new();
    let mut reader = BufReader::new(stream);
    reader.read_line(&mut line).ok()?;
    match serde_json::from_str::<IntentResult>(line.trim()).ok()? {
        IntentResult::CommandResult(res) => Some(res),
        IntentResult::Error { reason } => Some(CommandResult::Error { reason }),
    }
}

#[cfg(not(unix))]
fn try_dispatch_via_apheliond(_cmd: &Command) -> Option<CommandResult> {
    None
}

fn dispatch_intent_to_bus(cmd: &Command) -> CommandResult {
    try_dispatch_via_apheliond(cmd).unwrap_or_else(|| execute_command_core(cmd))
}

fn parse_command_value(val: &Value) -> Result<Command, String> {
    if let Some(s) = val.as_str() {
        return parse_intent_string(s);
    }
    if let Some(obj) = val.as_object() {
        if let Some(cmd_val) = obj.get("Command") {
            return serde_json::from_value::<Command>(cmd_val.clone()).map_err(|e| e.to_string());
        }
    }
    serde_json::from_value::<Command>(val.clone()).map_err(|e| e.to_string())
}

pub fn handle_native_message_json(raw: &str) -> String {
    let val: Value = match serde_json::from_str(raw.trim()) {
        Ok(v) => v,
        Err(e) => {
            return serde_json::to_string(&json!({
                "ok": false,
                "error": format!("Invalid JSON message: {e}")
            }))
            .unwrap_or_else(|_| "{\"ok\":false}".to_string());
        }
    };

    let op = val
        .get("op")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .unwrap_or("");

    if op.eq_ignore_ascii_case("ping") {
        return serde_json::to_string(&json!({
            "ok": true,
            "protocol": "parabola-recon-v1",
            "version": env!("CARGO_PKG_VERSION"),
            "daemonAvailable": is_apheliond_available(),
            "vaultDir": resolve_vault_cases_dir()
                .parent()
                .unwrap_or_else(|| Path::new("."))
                .to_string_lossy(),
            "guiBinary": discover_parabola_gui_binary().map(|p| p.to_string_lossy().to_string()),
        }))
        .unwrap_or_else(|_| "{\"ok\":false}".to_string());
    }

    if op.eq_ignore_ascii_case("status") {
        let status = recon_host_status(&[], RECON_FIREFOX_EXT_ID, None);
        return serde_json::to_string(&json!({
            "ok": true,
            "status": status,
        }))
        .unwrap_or_else(|_| "{\"ok\":false}".to_string());
    }

    let intent_val = if op.eq_ignore_ascii_case("intent") {
        val.get("intent").cloned().unwrap_or(Value::Null)
    } else if val.get("intent").is_some() {
        val.get("intent").cloned().unwrap_or(Value::Null)
    } else {
        val
    };

    let cmd = match parse_command_value(&intent_val) {
        Ok(c) => c,
        Err(reason) => {
            return serde_json::to_string(&json!({
                "ok": false,
                "error": format!("Invalid Intent command: {reason}")
            }))
            .unwrap_or_else(|_| "{\"ok\":false}".to_string());
        }
    };

    // The browser extension never manages API tokens, rules or the local server.
    if matches!(cmd, Command::Link { .. }) {
        return serde_json::to_string(&json!({"ok": false, "error": "PARABOLA Link is managed in the app only"}))
            .unwrap_or_else(|_| "{\"ok\":false}".to_string());
    }
    let res = dispatch_intent_to_bus(&cmd);
    match res {
        CommandResult::Error { reason } => serde_json::to_string(&json!({
            "ok": false,
            "error": reason,
            "result": { "Error": { "reason": reason } },
        }))
        .unwrap_or_else(|_| "{\"ok\":false}".to_string()),
        other => serde_json::to_string(&json!({
            "ok": true,
            "result": other,
        }))
        .unwrap_or_else(|_| "{\"ok\":false}".to_string()),
    }
}

pub fn read_framed_message<R: Read>(reader: &mut R) -> Result<Option<String>, String> {
    let mut len_buf = [0u8; 4];
    match reader.read_exact(&mut len_buf) {
        Ok(()) => {}
        Err(e) if e.kind() == io::ErrorKind::UnexpectedEof => return Ok(None),
        Err(e) => return Err(format!("Failed to read native message length: {e}")),
    }
    let len = u32::from_le_bytes(len_buf) as usize;
    if len == 0 {
        return Ok(Some(String::new()));
    }
    if len > MAX_NATIVE_MESSAGE_BYTES {
        return Err(format!(
            "Incoming native message length {len} exceeds 32 MiB limit"
        ));
    }
    let mut payload = vec![0u8; len];
    reader
        .read_exact(&mut payload)
        .map_err(|e| format!("Failed to read native message body: {e}"))?;
    String::from_utf8(payload).map(Some).map_err(|e| format!("Invalid UTF-8 frame: {e}"))
}

pub fn write_framed_message<W: Write>(writer: &mut W, json_text: &str) -> Result<(), String> {
    let bytes = json_text.as_bytes();
    let len: u32 = bytes
        .len()
        .try_into()
        .map_err(|_| "Response frame exceeds 4 GiB".to_string())?;
    writer
        .write_all(&len.to_le_bytes())
        .map_err(|e| format!("Failed writing frame length: {e}"))?;
    writer
        .write_all(bytes)
        .map_err(|e| format!("Failed writing frame payload: {e}"))?;
    writer
        .flush()
        .map_err(|e| format!("Failed flushing stdout frame: {e}"))
}

pub fn run_native_messaging_host() -> Result<(), String> {
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut reader = stdin.lock();
    let mut writer = stdout.lock();

    while let Some(raw_msg) = read_framed_message(&mut reader)? {
        if raw_msg.trim().is_empty() {
            continue;
        }
        let reply = handle_native_message_json(&raw_msg);
        write_framed_message(&mut writer, &reply)?;
    }
    Ok(())
}

// ── Cross-Browser NativeMessagingHosts Manifest Generation & Installation ────

pub fn resolve_cli_binary_path(override_bin: Option<&str>) -> PathBuf {
    if let Some(raw) = override_bin.map(str::trim).filter(|s| !s.is_empty()) {
        return PathBuf::from(raw);
    }
    std::env::current_exe().unwrap_or_else(|_| PathBuf::from("parabola_cli"))
}

pub fn resolve_host_wrapper_path() -> PathBuf {
    let home = crate::codec::user_home_dir().unwrap_or_else(|| PathBuf::from("."));
    #[cfg(target_os = "windows")]
    {
        let base = std::env::var_os("LOCALAPPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|| home.join("AppData").join("Local"));
        return base.join("PARABOLA").join("NativeMessaging").join("parabola-recon-host.cmd");
    }
    #[cfg(not(target_os = "windows"))]
    {
        let base = std::env::var_os("XDG_DATA_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| home.join(".local").join("share"));
        base.join("parabola").join("parabola-recon-host.sh")
    }
}

pub fn build_chromium_host_manifest(wrapper_path: &Path, chrome_ids: &[String]) -> Value {
    let origins: Vec<String> = if chrome_ids.is_empty() {
        vec!["chrome-extension://REPLACE_WITH_YOUR_EXTENSION_ID/".to_string()]
    } else {
        chrome_ids
            .iter()
            .map(|id| id.trim().trim_end_matches('/').trim_start_matches("chrome-extension://"))
            .filter(|id| !id.is_empty())
            .map(|id| format!("chrome-extension://{id}/"))
            .collect()
    };
    json!({
        "name": RECON_NATIVE_HOST_NAME,
        "description": "PARABOLA Recon Tool — Aphelion Intent Bus & Vault Bridge",
        "path": wrapper_path.to_string_lossy(),
        "type": "stdio",
        "allowed_origins": origins
    })
}

pub fn build_firefox_host_manifest(wrapper_path: &Path, firefox_id: &str) -> Value {
    let clean_id = if firefox_id.trim().is_empty() {
        RECON_FIREFOX_EXT_ID
    } else {
        firefox_id.trim()
    };
    json!({
        "name": RECON_NATIVE_HOST_NAME,
        "description": "PARABOLA Recon Tool — Aphelion Intent Bus & Vault Bridge",
        "path": wrapper_path.to_string_lossy(),
        "type": "stdio",
        "allowed_extensions": [clean_id]
    })
}

pub fn enumerate_browser_host_targets() -> Vec<BrowserHostTarget> {
    let home = crate::codec::user_home_dir().unwrap_or_else(|| PathBuf::from("."));
    let fname = format!("{RECON_NATIVE_HOST_NAME}.json");
    let mut specs: Vec<(&str, PathBuf, &str)> = Vec::new();

    #[cfg(target_os = "linux")]
    {
        let cfg = std::env::var_os("XDG_CONFIG_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| home.join(".config"));
        specs.push(("Google Chrome", cfg.join("google-chrome/NativeMessagingHosts").join(&fname), "chromium"));
        specs.push(("Chromium", cfg.join("chromium/NativeMessagingHosts").join(&fname), "chromium"));
        specs.push(("Brave", cfg.join("BraveSoftware/Brave-Browser/NativeMessagingHosts").join(&fname), "chromium"));
        specs.push(("Microsoft Edge", cfg.join("microsoft-edge/NativeMessagingHosts").join(&fname), "chromium"));
        specs.push(("Vivaldi", cfg.join("vivaldi/NativeMessagingHosts").join(&fname), "chromium"));
        specs.push(("Opera", cfg.join("opera/NativeMessagingHosts").join(&fname), "chromium"));
        specs.push(("Mozilla Firefox", home.join(".mozilla/native-messaging-hosts").join(&fname), "firefox"));
        specs.push(("LibreWolf", home.join(".librewolf/native-messaging-hosts").join(&fname), "firefox"));
    }

    #[cfg(target_os = "macos")]
    {
        let app_sup = home.join("Library/Application Support");
        specs.push(("Google Chrome", app_sup.join("Google/Chrome/NativeMessagingHosts").join(&fname), "chromium"));
        specs.push(("Chromium", app_sup.join("Chromium/NativeMessagingHosts").join(&fname), "chromium"));
        specs.push(("Brave", app_sup.join("BraveSoftware/Brave-Browser/NativeMessagingHosts").join(&fname), "chromium"));
        specs.push(("Microsoft Edge", app_sup.join("Microsoft Edge/NativeMessagingHosts").join(&fname), "chromium"));
        specs.push(("Vivaldi", app_sup.join("Vivaldi/NativeMessagingHosts").join(&fname), "chromium"));
        specs.push(("Opera", app_sup.join("com.operasoftware.Opera/NativeMessagingHosts").join(&fname), "chromium"));
        specs.push(("Arc", app_sup.join("Arc/User Data/NativeMessagingHosts").join(&fname), "chromium"));
        specs.push(("Mozilla Firefox", app_sup.join("Mozilla/NativeMessagingHosts").join(&fname), "firefox"));
    }

    #[cfg(target_os = "windows")]
    {
        let base = std::env::var_os("LOCALAPPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|| home.join("AppData").join("Local"));
        let nm = base.join("PARABOLA").join("NativeMessaging");
        specs.push(("Chromium Browsers (Chrome / Edge / Brave / Vivaldi)", nm.join(format!("{RECON_NATIVE_HOST_NAME}.chromium.json")), "chromium"));
        specs.push(("Mozilla Firefox / LibreWolf", nm.join(format!("{RECON_NATIVE_HOST_NAME}.firefox.json")), "firefox"));
    }

    specs
        .into_iter()
        .map(|(browser, path, fmt)| BrowserHostTarget {
            browser: browser.to_string(),
            installed: path.is_file(),
            manifest_path: path.to_string_lossy().to_string(),
            format: fmt.to_string(),
        })
        .collect()
}

pub fn recon_host_status(
    chrome_ids: &[String],
    firefox_id: &str,
    host_bin_override: Option<&str>,
) -> ReconHostStatus {
    let cli_bin = resolve_cli_binary_path(host_bin_override);
    let wrapper = resolve_host_wrapper_path();
    ReconHostStatus {
        host_name: RECON_NATIVE_HOST_NAME.to_string(),
        wrapper_path: wrapper.to_string_lossy().to_string(),
        cli_binary_path: cli_bin.to_string_lossy().to_string(),
        gui_binary_path: discover_parabola_gui_binary().map(|p| p.to_string_lossy().to_string()),
        daemon_available: is_apheliond_available(),
        vault_dir: resolve_vault_cases_dir()
            .parent()
            .unwrap_or_else(|| Path::new("."))
            .to_string_lossy()
            .to_string(),
        targets: enumerate_browser_host_targets(),
        chromium_manifest_preview: build_chromium_host_manifest(&wrapper, chrome_ids),
        firefox_manifest_preview: build_firefox_host_manifest(&wrapper, firefox_id),
    }
}

pub fn install_native_messaging_hosts(
    chrome_ids: &[String],
    firefox_id: &str,
    host_bin_override: Option<&str>,
    dry_run: bool,
) -> Result<ReconHostStatus, String> {
    let cli_bin = resolve_cli_binary_path(host_bin_override);
    let wrapper = resolve_host_wrapper_path();
    let chromium_json = build_chromium_host_manifest(&wrapper, chrome_ids);
    let firefox_json = build_firefox_host_manifest(&wrapper, firefox_id);
    let targets = enumerate_browser_host_targets();

    if !dry_run {
        if let Some(parent) = wrapper.parent() {
            fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
        #[cfg(target_os = "windows")]
        let script = format!("@echo off\r\n\"{}\" recon host %*\r\n", cli_bin.display());
        #[cfg(not(target_os = "windows"))]
        let script = format!(
            "#!/bin/sh\nexec \"{}\" recon host \"$@\"\n",
            cli_bin.to_string_lossy().replace('"', "\\\"")
        );
        fs::write(&wrapper, script.as_bytes()).map_err(|e| e.to_string())?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let mut perms = fs::metadata(&wrapper).map_err(|e| e.to_string())?.permissions();
            perms.set_mode(0o755);
            fs::set_permissions(&wrapper, perms).map_err(|e| e.to_string())?;
        }

        for target in &targets {
            let path = Path::new(&target.manifest_path);
            if let Some(parent) = path.parent() {
                fs::create_dir_all(parent).map_err(|e| e.to_string())?;
            }
            let payload = if target.format == "firefox" {
                &firefox_json
            } else {
                &chromium_json
            };
            let formatted = serde_json::to_string_pretty(payload).map_err(|e| e.to_string())?;
            fs::write(path, formatted.as_bytes()).map_err(|e| e.to_string())?;
        }

        #[cfg(target_os = "windows")]
        install_windows_registry_keys(&targets);
    }

    Ok(recon_host_status(chrome_ids, firefox_id, host_bin_override))
}

#[cfg(target_os = "windows")]
fn install_windows_registry_keys(targets: &[BrowserHostTarget]) {
    let chrom = targets
        .iter()
        .find(|t| t.format == "chromium")
        .map(|t| t.manifest_path.as_str())
        .unwrap_or("");
    let ff = targets
        .iter()
        .find(|t| t.format == "firefox")
        .map(|t| t.manifest_path.as_str())
        .unwrap_or("");

    let keys = [
        (format!("HKCU\\Software\\Google\\Chrome\\NativeMessagingHosts\\{RECON_NATIVE_HOST_NAME}"), chrom),
        (format!("HKCU\\Software\\Microsoft\\Edge\\NativeMessagingHosts\\{RECON_NATIVE_HOST_NAME}"), chrom),
        (format!("HKCU\\Software\\BraveSoftware\\Brave-Browser\\NativeMessagingHosts\\{RECON_NATIVE_HOST_NAME}"), chrom),
        (format!("HKCU\\Software\\Vivaldi\\NativeMessagingHosts\\{RECON_NATIVE_HOST_NAME}"), chrom),
        (format!("HKCU\\Software\\Mozilla\\NativeMessagingHosts\\{RECON_NATIVE_HOST_NAME}"), ff),
    ];
    for (reg_key, manifest_path) in keys {
        if manifest_path.is_empty() {
            continue;
        }
        let _ = ProcessCommand::new("reg")
            .args(["add", &reg_key, "/ve", "/t", "REG_SZ", "/d", manifest_path, "/f"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    fn unique_temp_dir(tag: &str) -> PathBuf {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let p = std::env::temp_dir().join(format!("parabola_recon_test_{tag}_{nanos}"));
        let _ = fs::remove_dir_all(&p);
        fs::create_dir_all(&p).unwrap();
        p
    }

    #[test]
    fn native_messaging_binary_framing_roundtrip_and_ping() {
        let req_json = r#"{"op":"ping"}"#;
        let mut wire = Vec::new();
        write_framed_message(&mut wire, req_json).unwrap();
        assert_eq!(&wire[..4], &(req_json.len() as u32).to_le_bytes());

        let mut cur = Cursor::new(wire);
        let decoded = read_framed_message(&mut cur).unwrap().unwrap();
        assert_eq!(decoded, req_json);
        assert!(read_framed_message(&mut cur).unwrap().is_none());

        let reply_str = handle_native_message_json(&decoded);
        let reply: Value = serde_json::from_str(&reply_str).unwrap();
        assert_eq!(reply["ok"], true);
        assert_eq!(reply["protocol"], "parabola-recon-v1");
    }

    #[test]
    fn recon_dossier_save_is_idempotent_with_multi_charts_notes_and_media() {
        let tmp = unique_temp_dir("dossier_idempotent");
        let cases_root = tmp.join("cases");
        let tiny_png_b64 = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==";

        let input = ReconDossierInput {
            case_id: None,
            title: "Ada Lovelace — Web Recon".to_string(),
            category: "person".to_string(),
            summary: "Captured from biography page.".to_string(),
            tags: vec!["scientist".to_string()],
            subject_pronouns: Some("she/her".to_string()),
            source_url: Some("https://example.org/ada".to_string()),
            source_title: Some("Ada Bio".to_string()),
            charts: vec![
                CaseChartInput {
                    id: Some("recon_chart_1".to_string()),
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
                    hsys: "W".to_string(),
                    ..Default::default()
                },
                CaseChartInput {
                    id: Some("recon_chart_2".to_string()),
                    label: "Babbage Demo Event".to_string(),
                    role: "event".to_string(),
                    year: 1843,
                    month: Some(8),
                    day: Some(1),
                    time_type: "UNKNOWN".to_string(),
                    location_name: Some("London, UK".to_string()),
                    lat: Some(51.5074),
                    lon: Some(-0.1278),
                    hsys: "W".to_string(),
                    ..Default::default()
                },
            ],
            notes: vec![ReconNoteInput {
                note_id: Some("recon_note_1".to_string()),
                title: "Page Quote".to_string(),
                content: "Born December 10, 1815 in London.".to_string(),
                linked_chart_id: Some("recon_chart_1".to_string()),
                pinned: true,
            }],
            media: vec![ReconMediaInput {
                client_id: Some("clip_1".to_string()),
                filename: "portrait.png".to_string(),
                data_base64: tiny_png_b64.to_string(),
                caption: "Portrait from bio".to_string(),
            }],
            launch_gui: false,
        };

        let first = save_recon_dossier_in_dir(&cases_root, &input, false).unwrap();
        assert!(first.is_new_case);
        assert_eq!(first.case.charts.len(), 2);
        assert_eq!(first.case.notes.len(), 1);
        assert_eq!(first.case.media.len(), 1);
        assert!(first.deep_link_uri.starts_with("parabola://v1/case/"));

        // Re-save targeting the created caseId -> MUST NOT duplicate charts, notes, or media
        let mut second_input = input.clone();
        second_input.case_id = Some(first.case.id.clone());
        let second = save_recon_dossier_in_dir(&cases_root, &second_input, false).unwrap();
        assert!(!second.is_new_case);
        assert_eq!(second.case.id, first.case.id);
        assert_eq!(second.case.charts.len(), 2);
        assert_eq!(second.case.notes.len(), 1);
        assert_eq!(second.case.media.len(), 1);

        // B3: Changing Option<f64> coordinate presence (Some <-> None) MUST NOT match as identical
        let mut modified = second_input;
        modified.charts[0].lat = None;
        let existing_ch = &second.case.charts[0];
        assert!(!chart_matches_existing(existing_ch, &modified.charts[0]));
        let mut with_zero = modified.clone();
        with_zero.charts[0].lat = Some(0.0);
        assert!(!chart_matches_existing(existing_ch, &with_zero.charts[0]));

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn browser_host_manifests_format_origins_cleanly() {
        let p = Path::new("/home/user/.local/share/parabola/parabola-recon-host.sh");
        let ch = build_chromium_host_manifest(p, &["abcdefghijklmnopabcdefghijklmnop".to_string()]);
        assert_eq!(ch["name"], RECON_NATIVE_HOST_NAME);
        assert_eq!(
            ch["allowed_origins"][0],
            "chrome-extension://abcdefghijklmnopabcdefghijklmnop/"
        );

        let ff = build_firefox_host_manifest(p, RECON_FIREFOX_EXT_ID);
        assert_eq!(ff["allowed_extensions"][0], RECON_FIREFOX_EXT_ID);
    }
}
