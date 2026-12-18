//! Authenticated Local-Network (LAN) WebSocket Pairing, Remote Document Handoff,
//! and Bidirectional Multi-Device Vault Sync (`parabola-lan-v1`).
//!
//! Security model:
//! - Pairing window is strictly CLOSED by default and must be intentionally opened
//!   by the user (`open_pairing_session`), generating a single-use short-TTL secret + QR/URI.
//! - Supports an **unlimited** number of paired PARABOLA instances per device/vault,
//!   each receiving its own independent 256-bit shared key (`XChaCha20-Poly1305` + `BLAKE3`).
//! - Unpaired clients are rejected immediately; individual peers can be revoked
//!   without disturbing any other paired devices.

use std::collections::HashMap;
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use chrono::{DateTime, Duration as ChronoDuration, Utc};
use serde::{Deserialize, Serialize};
use zeroize::Zeroizing;

use crate::backup::{
    BackupArchiveSummary, BackupEncryptionOptions, BackupRestoreReport, BackupScope, RestoreMode,
    create_vault_backup_with_options_in_root, restore_vault_backup_with_auth_in_root,
};
use crate::cases::{
    CALCULATION_FILE_EXTENSION, CaseChartInput, SavedCalculationRecord, create_case_in_dir,
    get_case_in_dir, list_cases_in_dir, save_case_calculation_in_dir, upsert_case_chart_in_dir,
};
use crate::codec::{decode_base64_standard, encode_base64_standard};
use crate::share::QrFrameOut;
use crate::ui_theme::resolve_vault_root_dir;
use crate::vault_crypto::{
    EncryptedEnvelope, VaultIoError, get_active_vault_key_in_root, load_security_manifest_in_root,
    open_envelope, random_bytes, read_vault_file_bytes, seal_envelope_with_raw_key,
    write_vault_file_bytes,
};

pub const LAN_CONFIG_FILENAME: &str = "lan_peers.json";
pub const LAN_DEFAULT_WS_PORT: u16 = 47470;
pub const LAN_PAIR_SCHEME: &str = "parabola-pair://v1";
pub const LAN_PROTOCOL_VERSION: &str = "parabola-lan-v1";

// ─────────────────────────────────────────────────────────────────────────────
// Persistent Config & Unlimited Peer Registry
// ─────────────────────────────────────────────────────────────────────────────

use crate::serde_defaults::default_true;

fn default_ws_port() -> u16 {
    LAN_DEFAULT_WS_PORT
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PairedPeerRecord {
    pub peer_id: String,
    pub device_name: String,
    pub platform: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ws_url: Option<String>,
    pub shared_key_b64: String,
    pub fingerprint: String,
    pub paired_utc: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_seen_utc: Option<String>,
    #[serde(default = "default_true")]
    pub allow_open_remote: bool,
    #[serde(default = "default_true")]
    pub allow_receive_documents: bool,
    #[serde(default = "default_true")]
    pub allow_vault_sync: bool,
}

/// Sanitized public view (omitting raw `shared_key_b64`) safe for UI display.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PublicPeerSummary {
    pub peer_id: String,
    pub device_name: String,
    pub platform: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ws_url: Option<String>,
    pub fingerprint: String,
    pub paired_utc: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_seen_utc: Option<String>,
    pub allow_open_remote: bool,
    pub allow_receive_documents: bool,
    pub allow_vault_sync: bool,
}

impl From<&PairedPeerRecord> for PublicPeerSummary {
    fn from(p: &PairedPeerRecord) -> Self {
        Self {
            peer_id: p.peer_id.clone(),
            device_name: p.device_name.clone(),
            platform: p.platform.clone(),
            ws_url: p.ws_url.clone(),
            fingerprint: p.fingerprint.clone(),
            paired_utc: p.paired_utc.clone(),
            last_seen_utc: p.last_seen_utc.clone(),
            allow_open_remote: p.allow_open_remote,
            allow_receive_documents: p.allow_receive_documents,
            allow_vault_sync: p.allow_vault_sync,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LanSyncConfig {
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    #[serde(default = "default_ws_port")]
    pub listen_port: u16,
    #[serde(default = "default_true")]
    pub auto_start_on_desktop: bool,
    /// Unbounded peer list — supports pairing an unlimited number of PARABOLA instances.
    #[serde(default)]
    pub peers: Vec<PairedPeerRecord>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LanStatusPayload {
    pub vault_root: String,
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    pub listen_port: u16,
    pub auto_start_on_desktop: bool,
    pub pairing_window_open: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pairing_expires_utc: Option<String>,
    pub peer_count: usize,
    pub peers: Vec<PublicPeerSummary>,
}

fn current_platform_tag() -> String {
    if cfg!(target_os = "android") {
        "android".to_string()
    } else if cfg!(target_os = "ios") {
        "ios".to_string()
    } else if cfg!(target_os = "macos") {
        "macos".to_string()
    } else if cfg!(target_os = "windows") {
        "windows".to_string()
    } else {
        "linux".to_string()
    }
}

fn default_device_name() -> String {
    let host = std::env::var("HOSTNAME")
        .or_else(|_| std::env::var("COMPUTERNAME"))
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());
    match host {
        Some(h) => format!("PARABOLA ({h})"),
        None => format!("PARABOLA ({})", current_platform_tag()),
    }
}

fn new_random_hex(bytes_len: usize) -> Result<String, String> {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut buf = vec![0u8; bytes_len];
    getrandom::getrandom(&mut buf).map_err(|e| format!("OS randomness unavailable: {e}"))?;
    let mut out = String::with_capacity(bytes_len * 2);
    for b in buf {
        out.push(HEX[(b >> 4) as usize] as char);
        out.push(HEX[(b & 15) as usize] as char);
    }
    Ok(out)
}

const LAN_MAX_CONNECTIONS: usize = 32;

/// A fresh temp folder only this user can open (0700), removed on drop even on
/// error: snapshots in it are unencrypted vault copies.
struct PrivateTmpDir(PathBuf);

impl PrivateTmpDir {
    fn new() -> Result<Self, String> {
        let p = std::env::temp_dir().join(format!("parabola_lan_{}", new_random_hex(16)?));
        let mut b = std::fs::DirBuilder::new();
        #[cfg(unix)]
        std::os::unix::fs::DirBuilderExt::mode(&mut b, 0o700);
        b.create(&p).map_err(|e| format!("Could not make a private temp folder: {e}"))?;
        Ok(Self(p))
    }
}

impl Drop for PrivateTmpDir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

const LAN_MAX_CONNECTIONS: usize = 32;

/// A fresh temp folder only this user can open (0700), removed on drop even on
/// error: snapshots in it are unencrypted vault copies.
struct PrivateTmpDir(PathBuf);

impl PrivateTmpDir {
    fn new() -> Result<Self, String> {
        let p = std::env::temp_dir().join(format!("parabola_lan_{}", new_random_hex(16)));
        let mut b = std::fs::DirBuilder::new();
        #[cfg(unix)]
        std::os::unix::fs::DirBuilderExt::mode(&mut b, 0o700);
        b.create(&p).map_err(|e| format!("Could not make a private temp folder: {e}"))?;
        Ok(Self(p))
    }
}

impl Drop for PrivateTmpDir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn normalize_root_key(vault_root: &Path) -> PathBuf {
    vault_root
        .canonicalize()
        .unwrap_or_else(|_| vault_root.to_path_buf())
}

pub fn load_lan_config_in_root(vault_root: &Path) -> Result<LanSyncConfig, String> {
    let path = vault_root.join(LAN_CONFIG_FILENAME);
    match read_vault_file_bytes(vault_root, &path) {
        Ok(bytes) => serde_json::from_slice::<LanSyncConfig>(&bytes)
            .map_err(|e| format!("Corrupt LAN config: {e}")),
        Err(VaultIoError::Locked { scope_key, .. }) => Err(format!(
            "VAULT_LOCKED: Unlock '{scope_key}' to access paired LAN devices"
        )),
        // First run only when there is no file: any other read error must not
        // replace a config that holds every pairing and shared key.
        Err(VaultIoError::Io(e)) if path.exists() => Err(format!("Could not read the LAN config: {e}")),
        Err(VaultIoError::Io(_)) => {
            let cfg = LanSyncConfig {
                device_id: format!("parabola_{}", new_random_hex(12)?),
                device_name: default_device_name(),
                platform: current_platform_tag(),
                listen_port: LAN_DEFAULT_WS_PORT,
                auto_start_on_desktop: true,
                peers: Vec::new(),
            };
            let _ = save_lan_config_in_root(vault_root, &cfg);
            Ok(cfg)
        }
    }
}

pub fn save_lan_config_in_root(vault_root: &Path, cfg: &LanSyncConfig) -> Result<(), String> {
    std::fs::create_dir_all(vault_root).map_err(|e| e.to_string())?;
    let json = serde_json::to_vec_pretty(cfg).map_err(|e| e.to_string())?;
    write_vault_file_bytes(vault_root, &vault_root.join(LAN_CONFIG_FILENAME), &json)
}

pub fn get_lan_status() -> Result<LanStatusPayload, String> {
    get_lan_status_in_root(&resolve_vault_root_dir())
}

pub fn get_lan_status_in_root(vault_root: &Path) -> Result<LanStatusPayload, String> {
    let cfg = load_lan_config_in_root(vault_root)?;
    let now = Utc::now();
    let sess_guard = pairing_sessions().lock().unwrap_or_else(|e| e.into_inner());
    let key = normalize_root_key(vault_root);
    let active_exp = sess_guard
        .get(&key)
        .filter(|s| s.expires_utc > now)
        .map(|s| s.expires_utc.to_rfc3339());
    let peers: Vec<PublicPeerSummary> = cfg.peers.iter().map(PublicPeerSummary::from).collect();
    Ok(LanStatusPayload {
        vault_root: vault_root.to_string_lossy().to_string(),
        device_id: cfg.device_id,
        device_name: cfg.device_name,
        platform: cfg.platform,
        listen_port: cfg.listen_port,
        auto_start_on_desktop: cfg.auto_start_on_desktop,
        pairing_window_open: active_exp.is_some(),
        pairing_expires_utc: active_exp,
        peer_count: peers.len(),
        peers,
    })
}

pub fn set_device_config_in_root(
    vault_root: &Path,
    device_name: Option<&str>,
    listen_port: Option<u16>,
    auto_start_on_desktop: Option<bool>,
) -> Result<LanStatusPayload, String> {
    let mut cfg = load_lan_config_in_root(vault_root)?;
    if let Some(name) = device_name.map(str::trim).filter(|s| !s.is_empty()) {
        cfg.device_name = name.to_string();
    }
    if let Some(p) = listen_port.filter(|&p| p > 0) {
        cfg.listen_port = p;
    }
    if let Some(a) = auto_start_on_desktop {
        cfg.auto_start_on_desktop = a;
    }
    save_lan_config_in_root(vault_root, &cfg)?;
    get_lan_status_in_root(vault_root)
}

// ─────────────────────────────────────────────────────────────────────────────
// Intentional Zero-Trust Pairing Protocol
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone)]
struct ActivePairingSession {
    session_id: String,
    code: String,
    pairing_secret: Zeroizing<[u8; 32]>,
    expires_utc: DateTime<Utc>,
    failed_attempts: u32,
}

/// Wrong code/proof tries before the window closes (6 digits must not be brute-forced).
const MAX_PAIRING_ATTEMPTS: u32 = 5;

static PAIRING_SESSIONS: OnceLock<Mutex<HashMap<PathBuf, ActivePairingSession>>> = OnceLock::new();

fn pairing_sessions() -> &'static Mutex<HashMap<PathBuf, ActivePairingSession>> {
    PAIRING_SESSIONS.get_or_init(|| Mutex::new(HashMap::new()))
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PairingSessionOffer {
    pub session_id: String,
    pub code: String,
    pub pairing_secret_b64: String,
    pub ws_url: String,
    pub host_device_id: String,
    pub host_device_name: String,
    pub host_platform: String,
    pub pair_uri: String,
    pub expires_utc: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub qr_matrix: Option<QrFrameOut>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ParsedPairingUri {
    pub ws_url: String,
    pub session_id: String,
    pub code: String,
    pub pairing_secret_b64: String,
    pub host_device_id: String,
    pub host_device_name: String,
    pub host_platform: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PairRequestPayload {
    pub session_id: String,
    pub code: String,
    pub client_device_id: String,
    pub client_device_name: String,
    pub client_platform: String,
    pub client_nonce_b64: String,
    pub proof_tag: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SealedPeerKeyInner {
    pub shared_key_b64: String,
    pub host_device_id: String,
    pub host_device_name: String,
    pub host_platform: String,
    pub fingerprint: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PairAcceptedPayload {
    pub host_device_id: String,
    pub host_device_name: String,
    pub host_platform: String,
    pub fingerprint: String,
    pub sealed_key_envelope: EncryptedEnvelope,
}

fn pct_encode(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    for b in raw.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

fn pct_decode(raw: &str) -> String {
    let bytes = raw.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex_s) = std::str::from_utf8(&bytes[i + 1..i + 3])
                && let Ok(val) = u8::from_str_radix(hex_s, 16)
            {
                out.push(val);
                i += 3;
                continue;
            }
        } else if bytes[i] == b'+' {
            out.push(b' ');
            i += 1;
            continue;
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).to_string()
}

pub fn open_pairing_session_in_root(
    vault_root: &Path,
    ws_url: Option<&str>,
    ttl_secs: Option<u64>,
) -> Result<PairingSessionOffer, String> {
    let cfg = load_lan_config_in_root(vault_root)?;
    let secret = random_bytes::<32>()?;
    let session_id = new_random_hex(12)?;
    let rand_u32_bytes = random_bytes::<4>()?;
    let code_num = u32::from_le_bytes(*rand_u32_bytes) % 1_000_000;
    let code = format!("{code_num:06}");
    let sec_b64 = encode_base64_standard(&*secret);
    let eff_ttl = ttl_secs.unwrap_or(180).clamp(30, 600);
    let expires = Utc::now() + ChronoDuration::seconds(eff_ttl as i64);

    let eff_ws = ws_url
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .unwrap_or_else(|| format!("ws://127.0.0.1:{}/parabola-sync", cfg.listen_port));

    let pair_uri = format!(
        "{LAN_PAIR_SCHEME}?ws={}&sid={}&code={}&sec={}&host={}&name={}&plat={}",
        pct_encode(&eff_ws),
        pct_encode(&session_id),
        pct_encode(&code),
        pct_encode(&sec_b64),
        pct_encode(&cfg.device_id),
        pct_encode(&cfg.device_name),
        pct_encode(&cfg.platform),
    );

    let qr_matrix = crate::share::encode_text_qr_matrix(&pair_uri).ok();

    {
        let mut guard = pairing_sessions().lock().unwrap_or_else(|e| e.into_inner());
        guard.insert(
            normalize_root_key(vault_root),
            ActivePairingSession {
                session_id: session_id.clone(),
                code: code.clone(),
                pairing_secret: secret,
                expires_utc: expires,
                failed_attempts: 0,
            },
        );
    }

    Ok(PairingSessionOffer {
        session_id,
        code,
        pairing_secret_b64: sec_b64,
        ws_url: eff_ws,
        host_device_id: cfg.device_id,
        host_device_name: cfg.device_name,
        host_platform: cfg.platform,
        pair_uri,
        expires_utc: expires.to_rfc3339(),
        qr_matrix,
    })
}

pub fn cancel_pairing_session_in_root(vault_root: &Path) {
    let mut guard = pairing_sessions().lock().unwrap_or_else(|e| e.into_inner());
    guard.remove(&normalize_root_key(vault_root));
}

pub fn parse_pairing_uri(uri: &str) -> Result<ParsedPairingUri, String> {
    let trimmed = uri.trim();
    let query = trimmed
        .strip_prefix("parabola-pair://v1?")
        .or_else(|| trimmed.strip_prefix("parabola-pair://v1/?"))
        .ok_or_else(|| "Invalid pairing URI: must start with parabola-pair://v1?".to_string())?;
    let mut map = HashMap::<String, String>::new();
    for pair in query.split('&') {
        if let Some((k, v)) = pair.split_once('=') {
            map.insert(pct_decode(k), pct_decode(v));
        }
    }
    Ok(ParsedPairingUri {
        ws_url: map
            .remove("ws")
            .filter(|s| !s.is_empty())
            .ok_or("Pairing URI missing ws URL")?,
        session_id: map
            .remove("sid")
            .filter(|s| !s.is_empty())
            .ok_or("Pairing URI missing sessionId")?,
        code: map
            .remove("code")
            .filter(|s| !s.is_empty())
            .ok_or("Pairing URI missing code")?,
        pairing_secret_b64: map
            .remove("sec")
            .filter(|s| !s.is_empty())
            .ok_or("Pairing URI missing pairing secret")?,
        host_device_id: map
            .remove("host")
            .filter(|s| !s.is_empty())
            .ok_or("Pairing URI missing host device ID")?,
        host_device_name: map
            .remove("name")
            .unwrap_or_else(|| "PARABOLA Desktop".to_string()),
        host_platform: map.remove("plat").unwrap_or_else(|| "desktop".to_string()),
    })
}

fn decode_key32_b64(b64: &str) -> Result<Zeroizing<[u8; 32]>, String> {
    let raw = decode_base64_standard(b64.trim())?;
    if raw.len() != 32 {
        return Err(format!("Expected 32-byte key, got {} bytes", raw.len()));
    }
    let mut out = Zeroizing::new([0u8; 32]);
    out.copy_from_slice(&raw);
    Ok(out)
}

fn compute_pairing_proof(
    pairing_secret: &[u8; 32],
    session_id: &str,
    client_device_id: &str,
    client_nonce_b64: &str,
) -> String {
    let msg = format!("parabola-pair-v1|{session_id}|{client_device_id}|{client_nonce_b64}");
    blake3::keyed_hash(pairing_secret, msg.as_bytes())
        .to_hex()
        .to_string()
}

pub fn build_pair_request_in_root(
    vault_root: &Path,
    pair_uri: &str,
) -> Result<(ParsedPairingUri, PairRequestPayload), String> {
    let parsed = parse_pairing_uri(pair_uri)?;
    let secret = decode_key32_b64(&parsed.pairing_secret_b64)?;
    let cfg = load_lan_config_in_root(vault_root)?;
    let nonce = random_bytes::<24>()?;
    let nonce_b64 = encode_base64_standard(&*nonce);
    let proof_tag = compute_pairing_proof(&secret, &parsed.session_id, &cfg.device_id, &nonce_b64);
    let req = PairRequestPayload {
        session_id: parsed.session_id.clone(),
        code: parsed.code.clone(),
        client_device_id: cfg.device_id,
        client_device_name: cfg.device_name,
        client_platform: cfg.platform,
        client_nonce_b64: nonce_b64,
        proof_tag,
    };
    Ok((parsed, req))
}

fn key_fingerprint(key: &[u8; 32]) -> String {
    let h = blake3::hash(key).to_hex().to_string();
    h[..16].to_string()
}

pub fn handle_pair_request_in_root(
    vault_root: &Path,
    req: &PairRequestPayload,
) -> Result<PairAcceptedPayload, String> {
    let key = normalize_root_key(vault_root);
    let session = {
        let mut guard = pairing_sessions().lock().unwrap_or_else(|e| e.into_inner());
        let Some(active) = guard.get_mut(&key) else {
            return Err(
                "PAIRING_CLOSED: No active pairing window is open on this PARABOLA instance"
                    .to_string(),
            );
        };
        if active.expires_utc <= Utc::now() {
            guard.remove(&key);
            return Err(
                "PAIRING_EXPIRED: The pairing window expired; generate a new pairing code"
                    .to_string(),
            );
        }
        let expected = compute_pairing_proof(
            &active.pairing_secret,
            &req.session_id,
            &req.client_device_id,
            &req.client_nonce_b64,
        );
        // `&` not `&&`: every check runs, so timing says nothing about which failed.
        let ok = constant_time_eq_ascii(&active.session_id, &req.session_id)
            & constant_time_eq_ascii(&active.code, req.code.trim())
            & constant_time_eq_ascii(&expected, &req.proof_tag);
        if !ok {
            active.failed_attempts += 1;
            if active.failed_attempts >= MAX_PAIRING_ATTEMPTS {
                guard.remove(&key);
                return Err("PAIRING_CLOSED: Too many wrong attempts; generate a new pairing code".to_string());
            }
            return Err("PAIRING_REJECTED: Invalid pairing session, code or proof".to_string());
        }
        // Single-use: close session immediately once verified!
        let Some(session) = guard.remove(&key) else {
            return Err("PAIRING_CLOSED: Pairing window closed".to_string());
        };
        session
    };

    let shared_key = random_bytes::<32>()?;
    let shared_b64 = encode_base64_standard(&*shared_key);
    let fp = key_fingerprint(&shared_key);
    let mut cfg = load_lan_config_in_root(vault_root)?;

    let now = Utc::now().to_rfc3339();
    let rec = PairedPeerRecord {
        peer_id: req.client_device_id.clone(),
        device_name: req.client_device_name.clone(),
        platform: req.client_platform.clone(),
        ws_url: None,
        shared_key_b64: shared_b64.clone(),
        fingerprint: fp.clone(),
        paired_utc: now.clone(),
        last_seen_utc: Some(now),
        allow_open_remote: true,
        allow_receive_documents: true,
        allow_vault_sync: true,
    };

    cfg.peers.retain(|p| p.peer_id != rec.peer_id);
    cfg.peers.push(rec);
    save_lan_config_in_root(vault_root, &cfg)?;

    let inner = SealedPeerKeyInner {
        shared_key_b64: shared_b64,
        host_device_id: cfg.device_id.clone(),
        host_device_name: cfg.device_name.clone(),
        host_platform: cfg.platform.clone(),
        fingerprint: fp.clone(),
    };
    let inner_bytes = serde_json::to_vec(&inner).map_err(|e| e.to_string())?;
    let sealed = seal_envelope_with_raw_key(
        &session.pairing_secret,
        &inner_bytes,
        "parabola-pair-key-v1",
    )?;

    Ok(PairAcceptedPayload {
        host_device_id: cfg.device_id,
        host_device_name: cfg.device_name,
        host_platform: cfg.platform,
        fingerprint: fp,
        sealed_key_envelope: sealed,
    })
}

pub fn complete_client_pairing_in_root(
    vault_root: &Path,
    pair_uri: &str,
    accepted: &PairAcceptedPayload,
) -> Result<PublicPeerSummary, String> {
    let parsed = parse_pairing_uri(pair_uri)?;
    let secret = decode_key32_b64(&parsed.pairing_secret_b64)?;
    let plain = open_envelope(&accepted.sealed_key_envelope, Some(&*secret), None)?;
    let inner: SealedPeerKeyInner = serde_json::from_slice(&plain)
        .map_err(|e| format!("Invalid sealed pairing key payload: {e}"))?;
    let _ = decode_key32_b64(&inner.shared_key_b64)?;

    let mut cfg = load_lan_config_in_root(vault_root)?;
    let now = Utc::now().to_rfc3339();
    let rec = PairedPeerRecord {
        peer_id: inner.host_device_id,
        device_name: inner.host_device_name,
        platform: inner.host_platform,
        ws_url: Some(parsed.ws_url),
        shared_key_b64: inner.shared_key_b64,
        fingerprint: inner.fingerprint,
        paired_utc: now.clone(),
        last_seen_utc: Some(now),
        allow_open_remote: true,
        allow_receive_documents: true,
        allow_vault_sync: true,
    };
    let summary = PublicPeerSummary::from(&rec);
    cfg.peers.retain(|p| p.peer_id != rec.peer_id);
    cfg.peers.push(rec);
    save_lan_config_in_root(vault_root, &cfg)?;
    Ok(summary)
}

pub fn revoke_paired_peer_in_root(vault_root: &Path, peer_id: &str) -> Result<bool, String> {
    let mut cfg = load_lan_config_in_root(vault_root)?;
    let before = cfg.peers.len();
    cfg.peers.retain(|p| p.peer_id != peer_id);
    let removed = cfg.peers.len() < before;
    if removed {
        save_lan_config_in_root(vault_root, &cfg)?;
    }
    Ok(removed)
}

pub fn update_peer_permissions_in_root(
    vault_root: &Path,
    peer_id: &str,
    allow_open_remote: Option<bool>,
    allow_receive_documents: Option<bool>,
    allow_vault_sync: Option<bool>,
    ws_url: Option<&str>,
) -> Result<PublicPeerSummary, String> {
    let mut cfg = load_lan_config_in_root(vault_root)?;
    let peer = cfg
        .peers
        .iter_mut()
        .find(|p| p.peer_id == peer_id)
        .ok_or_else(|| format!("Paired peer '{peer_id}' not found"))?;
    if let Some(v) = allow_open_remote {
        peer.allow_open_remote = v;
    }
    if let Some(v) = allow_receive_documents {
        peer.allow_receive_documents = v;
    }
    if let Some(v) = allow_vault_sync {
        peer.allow_vault_sync = v;
    }
    if let Some(u) = ws_url.map(str::trim).filter(|s| !s.is_empty()) {
        peer.ws_url = Some(u.to_string());
    }
    let summary = PublicPeerSummary::from(&*peer);
    save_lan_config_in_root(vault_root, &cfg)?;
    Ok(summary)
}

fn constant_time_eq_ascii(a: &str, b: &str) -> bool {
    let ab = a.as_bytes();
    let bb = b.as_bytes();
    if ab.len() != bb.len() {
        return false;
    }
    let mut diff = 0u8;
    for (&x, &y) in ab.iter().zip(bb.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

// ─────────────────────────────────────────────────────────────────────────────
// Mutual Challenge-Response Auth & Per-Peer AEAD Framing
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClientAuthHello {
    pub peer_id: String,
    pub client_challenge_b64: String,
    pub client_auth_tag: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ServerAuthVerified {
    pub peer: PublicPeerSummary,
    pub server_auth_tag: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LanMessageFrame {
    pub sender_id: String,
    pub seq: u64,
    pub msg_type: String,
    pub payload: serde_json::Value,
}

pub fn create_auth_challenge() -> Result<String, String> {
    let bytes = random_bytes::<32>()?;
    Ok(encode_base64_standard(&*bytes))
}

fn auth_tag(key: &[u8; 32], domain: &str, ch1: &str, ch2: &str) -> String {
    let msg = format!("{domain}|{ch1}|{ch2}");
    blake3::keyed_hash(key, msg.as_bytes()).to_hex().to_string()
}

fn load_peer_and_key(
    vault_root: &Path,
    peer_id: &str,
    not_found_prefix: &str,
) -> Result<(LanSyncConfig, usize, Zeroizing<[u8; 32]>), String> {
    let cfg = load_lan_config_in_root(vault_root)?;
    let idx = cfg
        .peers
        .iter()
        .position(|p| p.peer_id == peer_id)
        .ok_or_else(|| format!("{not_found_prefix}"))?;
    let key = decode_key32_b64(&cfg.peers[idx].shared_key_b64)?;
    Ok((cfg, idx, key))
}

pub fn compute_client_auth_in_root(
    vault_root: &Path,
    peer_id: &str,
    server_challenge_b64: &str,
) -> Result<ClientAuthHello, String> {
    let (cfg, _, key) = load_peer_and_key(
        vault_root,
        peer_id,
        &format!("UNPAIRED_PEER: Device '{peer_id}' is not paired"),
    )?;
    let client_ch = create_auth_challenge()?;
    let tag = auth_tag(
        &key,
        "parabola-auth-client-v1",
        server_challenge_b64,
        &client_ch,
    );
    Ok(ClientAuthHello {
        peer_id: cfg.device_id,
        client_challenge_b64: client_ch,
        client_auth_tag: tag,
    })
}

pub fn verify_client_auth_in_root(
    vault_root: &Path,
    peer_id: &str,
    server_challenge_b64: &str,
    client_auth_tag: &str,
    client_challenge_b64: &str,
) -> Result<ServerAuthVerified, String> {
    let (mut cfg, idx, key) = load_peer_and_key(
        vault_root,
        peer_id,
        &format!("UNPAIRED_PEER: Unknown/revoked device '{peer_id}' rejected"),
    )?;
    let expected = auth_tag(
        &key,
        "parabola-auth-client-v1",
        server_challenge_b64,
        client_challenge_b64,
    );
    if !constant_time_eq_ascii(&expected, client_auth_tag) {
        return Err("AUTH_FAILED: Peer HMAC signature mismatch".to_string());
    }
    cfg.peers[idx].last_seen_utc = Some(Utc::now().to_rfc3339());
    let summary = PublicPeerSummary::from(&cfg.peers[idx]);
    save_lan_config_in_root(vault_root, &cfg)?;
    let srv_tag = auth_tag(
        &key,
        "parabola-auth-server-v1",
        client_challenge_b64,
        server_challenge_b64,
    );
    Ok(ServerAuthVerified {
        peer: summary,
        server_auth_tag: srv_tag,
    })
}

pub fn verify_server_auth_in_root(
    vault_root: &Path,
    peer_id: &str,
    client_challenge_b64: &str,
    server_challenge_b64: &str,
    server_auth_tag: &str,
) -> Result<bool, String> {
    let (_, _, key) = load_peer_and_key(
        vault_root,
        peer_id,
        &format!("UNPAIRED_PEER: Host '{peer_id}' is not paired"),
    )?;
    let expected = auth_tag(
        &key,
        "parabola-auth-server-v1",
        client_challenge_b64,
        server_challenge_b64,
    );
    if constant_time_eq_ascii(&expected, server_auth_tag) {
        Ok(true)
    } else {
        Err("AUTH_FAILED: Server mutual authentication tag invalid".to_string())
    }
}

/// Seals a JSON message frame with the paired shared key (`parabola-lan-v1`).
/// Future `parabola-lan-v2`: derive directional per-session AEAD keys via HKDF over
/// `(shared_key, client_challenge, server_challenge, role)`.
pub fn seal_peer_message_in_root(
    vault_root: &Path,
    peer_id: &str,
    seq: u64,
    msg_type: &str,
    payload: &serde_json::Value,
) -> Result<EncryptedEnvelope, String> {
    let (cfg, _, key) = load_peer_and_key(
        vault_root,
        peer_id,
        &format!("UNPAIRED_PEER: Peer '{peer_id}' not found"),
    )?;
    let frame = LanMessageFrame {
        sender_id: cfg.device_id,
        seq,
        msg_type: msg_type.to_string(),
        payload: payload.clone(),
    };
    let bytes = serde_json::to_vec(&frame).map_err(|e| e.to_string())?;
    seal_envelope_with_raw_key(&*key, &bytes, "parabola-lan-msg-v1")
}

/// Decrypts an incoming `parabola-lan-v1` envelope and binds `sender_id` to `peer_id`.
/// Future `parabola-lan-v2`: use directional per-session keys instead of symmetric `shared_key`.
pub fn open_peer_message_in_root(
    vault_root: &Path,
    peer_id: &str,
    envelope: &EncryptedEnvelope,
) -> Result<LanMessageFrame, String> {
    let (_, _, key) = load_peer_and_key(
        vault_root,
        peer_id,
        &format!("UNPAIRED_PEER: Peer '{peer_id}' not found"),
    )?;
    let plain = open_envelope(envelope, Some(&*key), None)?;
    let frame = serde_json::from_slice::<LanMessageFrame>(&plain)
        .map_err(|e| format!("Corrupt LAN message frame: {e}"))?;
    if frame.sender_id != peer_id {
        return Err(format!(
            "AUTH_FAILED: LAN sender mismatch (expected '{peer_id}', got '{}')",
            frame.sender_id
        ));
    }
    Ok(frame)
}

// ─────────────────────────────────────────────────────────────────────────────
// Vault Sync & Remote Document Handoff Payloads
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LanVaultSnapshotBundle {
    pub archive_b64: String,
    pub size_bytes: usize,
    pub blake3_hash8: String,
    pub summary: BackupArchiveSummary,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LanDocumentHandoff {
    pub kind: String, // "chart_handoff" | "calculation_handoff" | "case_handoff" | "exported_file"
    #[serde(default)]
    pub open_immediately: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub target_case_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub title: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub filename: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub chart: Option<CaseChartInput>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub calculation: Option<SavedCalculationRecord>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub bundle_inputs: Option<Vec<String>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub content_base64: Option<String>,
    /// The chart's photo (chart_handoff). Filled in by the sender from
    /// `source_case_id`/`source_chart_id`, which never go over the wire.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub photo: Option<crate::cases::SharedChartPhoto>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub source_case_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub source_chart_id: Option<String>,
}

/// Attaches the source chart's photo to an outgoing chart handoff and strips
/// the local ids. A locked case sends no photo rather than failing the send.
pub fn prepare_outgoing_handoff_in_root(vault_root: &Path, handoff: &LanDocumentHandoff) -> LanDocumentHandoff {
    let mut out = handoff.clone();
    let (case_id, chart_id) = (out.source_case_id.take(), out.source_chart_id.take());
    if out.kind.eq_ignore_ascii_case("chart_handoff") && out.photo.is_none() {
        if let (Some(cid), Some(chid)) = (case_id, chart_id) {
            out.photo = crate::cases::export_chart_photo_in_dir(&vault_root.join("cases"), &cid, &chid)
                .ok()
                .flatten();
        }
    }
    out
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LanHandoffIngestResult {
    pub kind: String,
    pub open_immediately: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub open_route: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub case_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub chart_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub calc_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub saved_path: Option<String>,
    pub message: String,
}

pub fn build_lan_vault_snapshot_in_root(
    vault_root: &Path,
    case_ids: Vec<String>,
    include_media: bool,
) -> Result<LanVaultSnapshotBundle, String> {
    let manifest = load_security_manifest_in_root(vault_root);
    if manifest.vault_encrypted && get_active_vault_key_in_root(vault_root).is_none() {
        return Err("VAULT_LOCKED: Unlock vault before syncing with paired devices".to_string());
    }
    let tmp_dir = PrivateTmpDir::new()?;
    let tmp = tmp_dir.0.join("snapshot.parabola-backup");
    let scope = if case_ids.is_empty() {
        None
    } else {
        Some(BackupScope {
            case_ids,
            include_preferences: false,
            ..Default::default()
        })
    };
    let summary = create_vault_backup_with_options_in_root(
        vault_root,
        Some(&tmp.to_string_lossy()),
        Some("LAN Sync Snapshot"),
        Some(include_media),
        Some("lan_ws_sync"),
        scope,
        Some(BackupEncryptionOptions {
            encrypt: false,
            ..Default::default()
        }),
    )?;
    let raw = std::fs::read(&tmp).map_err(|e| format!("Failed reading temp snapshot: {e}"))?;
    let b3 = blake3::hash(&raw).to_hex().to_string();
    Ok(LanVaultSnapshotBundle {
        archive_b64: encode_base64_standard(&raw),
        size_bytes: raw.len(),
        blake3_hash8: b3[..8].to_string(),
        summary,
    })
}

pub fn apply_lan_vault_snapshot_in_root(
    vault_root: &Path,
    archive_b64: &str,
) -> Result<BackupRestoreReport, String> {
    let bytes = decode_base64_standard(archive_b64)?;
    let tmp_dir = PrivateTmpDir::new()?;
    let tmp = tmp_dir.0.join("received.parabola-backup");
    std::fs::write(&tmp, &bytes).map_err(|e| e.to_string())?;
    restore_vault_backup_with_auth_in_root(vault_root, &tmp.to_string_lossy(), RestoreMode::Merge, None, None)
}

const MAX_EXPORTED_FILE_BYTES: usize = 64 * 1024 * 1024;

pub fn ingest_lan_document_handoff_in_root(
    vault_root: &Path,
    handoff: &LanDocumentHandoff,
) -> Result<LanHandoffIngestResult, String> {
    let cases_root = vault_root.join("cases");
    std::fs::create_dir_all(&cases_root).map_err(|e| e.to_string())?;
    let kind = handoff.kind.trim().to_ascii_lowercase();

    match kind.as_str() {
        "chart_handoff" => {
            let mut ch = handoff
                .chart
                .clone()
                .ok_or("chart_handoff requires 'chart'")?;
            ch.id = None;
            crate::cases::attach_outgoing_chart_settings(&mut ch, "Received via LAN");
            let label = ch.label.clone();
            let (case, chart_id) = if let Some(cid) = handoff
                .target_case_id
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty() && get_case_in_dir(&cases_root, s).is_some())
            {
                let upd = upsert_case_chart_in_dir(&cases_root, cid, ch)?;
                let chid = upd
                    .charts
                    .iter()
                    .find(|c| c.label == label)
                    .map(|c| c.id.clone())
                    .or_else(|| upd.charts.last().map(|c| c.id.clone()));
                (upd, chid)
            } else {
                let ctitle = handoff
                    .title
                    .as_deref()
                    .filter(|s| !s.trim().is_empty())
                    .unwrap_or(&label);
                let created = create_case_in_dir(
                    &cases_root,
                    ctitle,
                    if ch.role == "event" {
                        "event"
                    } else {
                        "person"
                    },
                    "Received via PARABOLA LAN Handoff",
                    vec!["lan-handoff".to_string()],
                    ch.pronouns.clone(),
                    Some(ch),
                )?;
                let chid = created.charts.first().map(|c| c.id.clone());
                (created, chid)
            };
            if let (Some(photo), Some(chid)) = (handoff.photo.as_ref(), chart_id.as_deref()) {
                // A bad photo never costs the receiver the chart itself.
                let _ = crate::cases::apply_shared_chart_photo_in_dir(&cases_root, &case.id, chid, photo);
            }
            Ok(LanHandoffIngestResult {
                kind,
                open_immediately: handoff.open_immediately,
                open_route: Some("/chart_view".to_string()),
                case_id: Some(case.id),
                chart_id,
                calc_id: None,
                saved_path: None,
                message: format!("Received chart '{}' via LAN", label),
            })
        }
        "calculation_handoff" => {
            let mut rec = handoff
                .calculation
                .clone()
                .ok_or("calculation_handoff requires 'calculation'")?;
            rec.id.clear();
            let ctitle = handoff
                .title
                .as_deref()
                .filter(|s| !s.trim().is_empty())
                .unwrap_or(&rec.title)
                .to_string();
            let target_cid = if let Some(cid) = handoff
                .target_case_id
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty() && get_case_in_dir(&cases_root, s).is_some())
            {
                cid.to_string()
            } else {
                let existing_id = list_cases_in_dir(&cases_root)
                    .into_iter()
                    .find(|c| c.title == ctitle && !c.is_locked)
                    .map(|c| c.id);
                if let Some(eid) = existing_id {
                    eid
                } else {
                    create_case_in_dir(
                        &cases_root,
                        &ctitle,
                        "investigation",
                        "Received custom .pcalc.json calculation via LAN",
                        vec!["lan-handoff".to_string(), "script".to_string()],
                        None,
                        None,
                    )?
                    .id
                }
            };
            let updated = save_case_calculation_in_dir(&cases_root, &target_cid, rec)?;
            let newest_id = updated.calculations.first().map(|c| c.id.clone());
            Ok(LanHandoffIngestResult {
                kind,
                open_immediately: handoff.open_immediately,
                open_route: Some("/case_workspace".to_string()),
                case_id: Some(updated.id),
                chart_id: None,
                calc_id: newest_id,
                saved_path: None,
                message: format!(
                    "Saved calculation '{ctitle}' (`.{CALCULATION_FILE_EXTENSION}`) to Case"
                ),
            })
        }
        "case_handoff" => {
            let inputs = handoff
                .bundle_inputs
                .as_ref()
                .filter(|v| !v.is_empty())
                .ok_or("case_handoff requires 'bundleInputs'")?;
            let insp = crate::share::inspect_share_payload(inputs)?;
            let payload = match insp {
                crate::share::ShareInspection::Ready { payload, .. } => payload,
                crate::share::ShareInspection::Incomplete { .. } => {
                    return Err("Incomplete share payload in case_handoff".to_string());
                }
            };
            let imported = import_shared_payload_into_cases(
                &cases_root,
                payload,
                handoff.target_case_id.as_deref(),
            )?;
            Ok(LanHandoffIngestResult {
                kind,
                open_immediately: handoff.open_immediately,
                open_route: Some("/case_workspace".to_string()),
                case_id: Some(imported.id.clone()),
                chart_id: imported.primary_chart_id,
                calc_id: None,
                saved_path: None,
                message: format!("Imported Case '{}' via LAN", imported.title),
            })
        }
        "exported_file" => {
            let b64 = handoff
                .content_base64
                .as_deref()
                .ok_or("exported_file requires 'contentBase64'")?;
            if b64.len() > MAX_EXPORTED_FILE_BYTES / 3 * 4 + 4 {
                return Err("exported_file is larger than the 64 MiB limit".to_string());
            }
            let bytes = decode_base64_standard(b64)?;
            if bytes.len() > MAX_EXPORTED_FILE_BYTES {
                return Err("exported_file is larger than the 64 MiB limit".to_string());
            }
            let safe_name: String = handoff
                .filename
                .as_deref()
                .unwrap_or("lan_export.txt")
                .chars()
                .map(|c| {
                    if c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_') {
                        c
                    } else {
                        '_'
                    }
                })
                .collect();
            let dir = vault_root.join("inbox_exports");
            std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
            let dest = dir.join(if safe_name.is_empty() || safe_name.chars().all(|c| c == '.') {
                "lan_export.txt"
            } else {
                &safe_name
            });
            if std::fs::symlink_metadata(&dest).is_ok_and(|m| m.file_type().is_symlink()) {
                return Err("Refusing to write through a symbolic link".to_string());
            }
            std::fs::write(&dest, &bytes).map_err(|e| e.to_string())?;
            Ok(LanHandoffIngestResult {
                kind,
                open_immediately: handoff.open_immediately,
                open_route: None,
                case_id: handoff.target_case_id.clone(),
                chart_id: None,
                calc_id: None,
                saved_path: Some(dest.to_string_lossy().to_string()),
                message: format!("Saved exported document to {}", dest.display()),
            })
        }
        other => Err(format!("Unsupported LAN handoff kind '{other}'")),
    }
}

fn import_shared_payload_into_cases(
    cases_root: &Path,
    payload: crate::share::SharedPayload,
    target_case_id: Option<&str>,
) -> Result<crate::cases::InvestigationCase, String> {
    match payload {
        crate::share::SharedPayload::Chart { mut chart, .. } => {
            chart.id = None;
            crate::cases::attach_outgoing_chart_settings(&mut chart, "Received via LAN");
            if let Some(cid) = target_case_id.filter(|s| !s.trim().is_empty()) {
                upsert_case_chart_in_dir(cases_root, cid, chart)
            } else {
                let title = chart.label.clone();
                create_case_in_dir(
                    cases_root,
                    &title,
                    if chart.role == "event" {
                        "event"
                    } else {
                        "person"
                    },
                    "Received via PARABOLA LAN",
                    vec!["lan-handoff".to_string()],
                    chart.pronouns.clone(),
                    Some(chart),
                )
            }
        }
        crate::share::SharedPayload::Case {
            title,
            category,
            summary,
            tags,
            subject_pronouns,
            mut charts,
            ..
        } => {
            for c in &mut charts {
                c.id = None;
                crate::cases::attach_outgoing_chart_settings(c, "Received via LAN");
            }
            let first = charts.first().cloned();
            let mut created = create_case_in_dir(
                cases_root,
                &title,
                &category,
                &summary,
                tags,
                subject_pronouns,
                first,
            )?;
            for extra in charts.into_iter().skip(1) {
                created = upsert_case_chart_in_dir(cases_root, &created.id, extra)?;
            }
            Ok(created)
        }
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// Pure-Rust RFC 6455 WebSocket Server & Client (Zero External Crates)
// ─────────────────────────────────────────────────────────────────────────────

const WS_MAGIC_GUID: &str = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";

fn sha1_digest(data: &[u8]) -> [u8; 20] {
    let mut h: [u32; 5] = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0];
    let mut msg = data.to_vec();
    let bit_len = (data.len() as u64) * 8;
    msg.push(0x80);
    while msg.len() % 64 != 56 {
        msg.push(0);
    }
    msg.extend_from_slice(&bit_len.to_be_bytes());
    for chunk in msg.chunks_exact(64) {
        let mut w = [0u32; 80];
        for i in 0..16 {
            w[i] = u32::from_be_bytes(chunk[i * 4..i * 4 + 4].try_into().unwrap());
        }
        for i in 16..80 {
            w[i] = (w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]).rotate_left(1);
        }
        let (mut a, mut b, mut c, mut d, mut e) = (h[0], h[1], h[2], h[3], h[4]);
        for i in 0..80 {
            let (f, k) = match i {
                0..=19 => ((b & c) | ((!b) & d), 0x5A827999u32),
                20..=39 => (b ^ c ^ d, 0x6ED9EBA1u32),
                40..=59 => ((b & c) | (b & d) | (c & d), 0x8F1BBCDCu32),
                _ => (b ^ c ^ d, 0xCA62C1D6u32),
            };
            let temp = a
                .rotate_left(5)
                .wrapping_add(f)
                .wrapping_add(e)
                .wrapping_add(k)
                .wrapping_add(w[i]);
            e = d;
            d = c;
            c = b.rotate_left(30);
            b = a;
            a = temp;
        }
        h[0] = h[0].wrapping_add(a);
        h[1] = h[1].wrapping_add(b);
        h[2] = h[2].wrapping_add(c);
        h[3] = h[3].wrapping_add(d);
        h[4] = h[4].wrapping_add(e);
    }
    let mut out = [0u8; 20];
    for (i, word) in h.iter().enumerate() {
        out[i * 4..i * 4 + 4].copy_from_slice(&word.to_be_bytes());
    }
    out
}

fn ws_accept_header(key: &str) -> String {
    let mut input = key.trim().to_string();
    input.push_str(WS_MAGIC_GUID);
    encode_base64_standard(&sha1_digest(input.as_bytes()))
}

fn write_ws_frame(
    stream: &mut TcpStream,
    opcode: u8,
    payload: &[u8],
    mask: bool,
) -> std::io::Result<()> {
    let mut header = Vec::with_capacity(14);
    header.push(0x80 | (opcode & 0x0F));
    let mask_bit = if mask { 0x80 } else { 0 };
    let len = payload.len();
    if len < 126 {
        header.push(mask_bit | (len as u8));
    } else if len <= u16::MAX as usize {
        header.push(mask_bit | 126);
        header.extend_from_slice(&(len as u16).to_be_bytes());
    } else {
        header.push(mask_bit | 127);
        header.extend_from_slice(&(len as u64).to_be_bytes());
    }
    if mask {
        let mut mkey = [0u8; 4];
        getrandom::getrandom(&mut mkey)
            .map_err(|e| std::io::Error::other(format!("OS randomness unavailable: {e}")))?;
        header.extend_from_slice(&mkey);
        stream.write_all(&header)?;
        // Masked in 16 KiB chunks: no full copy of a large payload.
        for (n, chunk) in payload.chunks(16 * 1024).enumerate() {
            let base = n * 16 * 1024;
            let masked: Vec<u8> = chunk.iter().enumerate().map(|(i, &b)| b ^ mkey[(base + i) % 4]).collect();
            stream.write_all(&masked)?;
        }
    } else {
        stream.write_all(&header)?;
        stream.write_all(payload)?;
    }
    stream.flush()
}

const MAX_HTTP_HEADER_LINE_BYTES: usize = 8 * 1024;
const MAX_HTTP_HEADERS: usize = 64;
const MAX_PREAUTH_WS_FRAME_BYTES: usize = 64 * 1024;
const MAX_AUTHED_WS_FRAME_BYTES: usize = 64 * 1024 * 1024;

fn read_bounded_http_line<R: std::io::BufRead>(reader: &mut R) -> Result<String, String> {
    let mut line = String::new();
    let n = reader
        .take(MAX_HTTP_HEADER_LINE_BYTES as u64 + 1)
        .read_line(&mut line)
        .map_err(|e| format!("HTTP read failed: {e}"))?;
    if n > MAX_HTTP_HEADER_LINE_BYTES {
        return Err("HTTP header line exceeds 8 KiB limit".to_string());
    }
    if n == 0 {
        return Err("Unexpected EOF reading HTTP headers".to_string());
    }
    Ok(line)
}

fn read_http_headers<R: std::io::BufRead>(
    reader: &mut R,
) -> Result<(String, Vec<(String, String)>), String> {
    let start_line = read_bounded_http_line(reader)?;
    let mut headers = Vec::new();
    loop {
        if headers.len() >= MAX_HTTP_HEADERS {
            return Err("Too many HTTP headers in WebSocket handshake".to_string());
        }
        let line = read_bounded_http_line(reader)?;
        let trimmed = line.trim();
        if trimmed.is_empty() {
            break;
        }
        if let Some((k, v)) = trimmed.split_once(':') {
            headers.push((k.trim().to_string(), v.trim().to_string()));
        }
    }
    Ok((start_line, headers))
}

fn write_ws_text(stream: &mut TcpStream, text: &str, mask: bool) -> std::io::Result<()> {
    write_ws_frame(stream, 0x1, text.as_bytes(), mask)
}

fn write_ws_json(
    stream: &mut TcpStream,
    val: &serde_json::Value,
    mask: bool,
) -> Result<(), String> {
    write_ws_text(stream, &val.to_string(), mask).map_err(|e| e.to_string())
}

fn write_ws_error(stream: &mut TcpStream, reason: &str, mask: bool) {
    let err = serde_json::json!({ "op": "error", "reason": reason });
    let _ = write_ws_text(stream, &err.to_string(), mask);
}

fn read_ws_frame<R: Read>(
    reader: &mut R,
    max_payload_bytes: usize,
) -> std::io::Result<(u8, Vec<u8>)> {
    let mut b2 = [0u8; 2];
    reader.read_exact(&mut b2)?;
    let opcode = b2[0] & 0x0F;
    let masked = (b2[1] & 0x80) != 0;
    let mut len = (b2[1] & 0x7F) as u64;
    if len == 126 {
        let mut ext = [0u8; 2];
        reader.read_exact(&mut ext)?;
        len = u16::from_be_bytes(ext) as u64;
    } else if len == 127 {
        let mut ext = [0u8; 8];
        reader.read_exact(&mut ext)?;
        len = u64::from_be_bytes(ext);
    }
    if len > max_payload_bytes as u64 {
        return Err(std::io::Error::new(
            std::io::ErrorKind::InvalidData,
            format!("WebSocket frame exceeds {max_payload_bytes}-byte limit"),
        ));
    }
    let mkey = if masked {
        let mut k = [0u8; 4];
        reader.read_exact(&mut k)?;
        Some(k)
    } else {
        None
    };
    let mut remaining = len as usize;
    let mut payload = Vec::with_capacity(remaining.min(64 * 1024));
    let mut chunk_buf = [0u8; 16 * 1024];
    while remaining > 0 {
        let to_read = remaining.min(chunk_buf.len());
        let n = reader.read(&mut chunk_buf[..to_read])?;
        if n == 0 {
            return Err(std::io::Error::new(
                std::io::ErrorKind::UnexpectedEof,
                "Truncated WebSocket frame payload",
            ));
        }
        payload.extend_from_slice(&chunk_buf[..n]);
        remaining -= n;
    }
    if let Some(k) = mkey {
        for (i, b) in payload.iter_mut().enumerate() {
            *b ^= k[i % 4];
        }
    }
    Ok((opcode, payload))
}

fn read_ws_text<R: Read>(reader: &mut R, max_payload_bytes: usize) -> Result<String, String> {
    loop {
        let (op, payload) =
            read_ws_frame(reader, max_payload_bytes).map_err(|e| format!("WS read failed: {e}"))?;
        match op {
            0x1 | 0x2 => {
                return String::from_utf8(payload)
                    .map_err(|e| format!("Invalid UTF-8 WebSocket frame: {e}"));
            }
            0x8 => return Err("WebSocket closed by peer".to_string()),
            0x9 | 0xA => continue,
            _ => continue,
        }
    }
}

fn read_ws_json_checked<R: Read>(
    reader: &mut R,
    max_payload_bytes: usize,
    default_err: &str,
) -> Result<serde_json::Value, String> {
    let txt = read_ws_text(reader, max_payload_bytes)?;
    let val: serde_json::Value = serde_json::from_str(&txt).map_err(|e| e.to_string())?;
    if val.get("op").and_then(|v| v.as_str()) == Some("error") {
        let rsn = val
            .get("reason")
            .and_then(|v| v.as_str())
            .unwrap_or(default_err);
        return Err(rsn.to_string());
    }
    Ok(val)
}

pub struct LanWsServerHandle {
    pub local_addr: String,
    pub ws_url: String,
    stop: Arc<AtomicBool>,
    join: Option<std::thread::JoinHandle<()>>,
}

impl LanWsServerHandle {
    pub fn stop(mut self) {
        self.stop.store(true, Ordering::SeqCst);
        let _ = TcpStream::connect(&self.local_addr);
        if let Some(j) = self.join.take() {
            let _ = j.join();
        }
    }
}

pub fn spawn_lan_ws_server_in_root(
    vault_root: PathBuf,
    bind_addr: &str,
) -> Result<LanWsServerHandle, String> {
    let listener = TcpListener::bind(bind_addr)
        .map_err(|e| format!("Failed binding LAN WebSocket server on '{bind_addr}': {e}"))?;
    let addr = listener.local_addr().map_err(|e| e.to_string())?;
    let local_addr = addr.to_string();
    let ws_url = format!("ws://{local_addr}/parabola-sync");
    let _ = listener.set_nonblocking(true);

    let stop = Arc::new(AtomicBool::new(false));
    let stop_flag = Arc::clone(&stop);

    let open_conns = Arc::new(std::sync::atomic::AtomicUsize::new(0));
    let join = std::thread::spawn(move || {
        while !stop_flag.load(Ordering::SeqCst) {
            match listener.accept() {
                Ok((stream, _)) => {
                    if stop_flag.load(Ordering::SeqCst) {
                        break;
                    }
                    // Anyone on the network can connect before pairing: cap them.
                    if open_conns.fetch_add(1, Ordering::SeqCst) >= LAN_MAX_CONNECTIONS {
                        open_conns.fetch_sub(1, Ordering::SeqCst);
                        continue;
                    }
                    let vr = vault_root.clone();
                    let count = Arc::clone(&open_conns);
                    std::thread::spawn(move || {
                        let _ = handle_ws_server_conn(stream, &vr);
                        count.fetch_sub(1, Ordering::SeqCst);
                    });
                }
                Err(ref e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                    std::thread::sleep(Duration::from_millis(20));
                }
                Err(_) => break,
            }
        }
    });

    Ok(LanWsServerHandle {
        local_addr,
        ws_url,
        stop,
        join: Some(join),
    })
}

fn handle_ws_server_conn(mut stream: TcpStream, vault_root: &Path) -> Result<(), String> {
    let _ = stream.set_nonblocking(false);
    let _ = stream.set_read_timeout(Some(Duration::from_secs(15)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(15)));

    let mut cloned = stream.try_clone().map_err(|e| e.to_string())?;
    let mut reader = BufReader::new(&mut cloned);

    let (_, headers) = read_http_headers(&mut reader)?;
    // PARABOLA peers send no Origin; a browser always does. Web pages may not
    // reach the pairing handshake.
    if headers.iter().any(|(k, _)| k.eq_ignore_ascii_case("Origin")) {
        let _ = stream.write_all(b"HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
        return Err("Refused a browser connection".into());
    }
    let key = headers
        .iter()
        .find(|(k, _)| k.eq_ignore_ascii_case("Sec-WebSocket-Key"))
        .map(|(_, v)| v.clone())
        .ok_or("Missing Sec-WebSocket-Key header")?;
    let accept = ws_accept_header(&key);
    let resp = format!(
        "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {accept}\r\n\r\n"
    );
    stream
        .write_all(resp.as_bytes())
        .map_err(|e| e.to_string())?;
    stream.flush().map_err(|e| e.to_string())?;

    // Send initial auth challenge
    let cfg = load_lan_config_in_root(vault_root)?;
    let srv_ch = create_auth_challenge()?;
    let challenge_json = serde_json::json!({
        "op": "challenge",
        "protocol": LAN_PROTOCOL_VERSION,
        "serverChallengeB64": srv_ch,
        "hostDeviceId": cfg.device_id,
        "hostDeviceName": cfg.device_name,
    });
    write_ws_json(&mut stream, &challenge_json, false)?;

    let mut authed_peer_id: Option<String> = None;
    let mut last_client_seq: Option<u64> = None;

    loop {
        let max_bytes = if authed_peer_id.is_some() {
            MAX_AUTHED_WS_FRAME_BYTES
        } else {
            MAX_PREAUTH_WS_FRAME_BYTES
        };
        let msg_txt = match read_ws_text(&mut reader, max_bytes) {
            Ok(s) => s,
            Err(_) => break,
        };
        let val: serde_json::Value = match serde_json::from_str(&msg_txt) {
            Ok(v) => v,
            Err(_) => {
                write_ws_error(&mut stream, "Invalid message", false);
                continue;
            }
        };
        let op = val.get("op").and_then(|v| v.as_str()).unwrap_or("");
        match op {
            "pair_request" => {
                let req_res = serde_json::from_value::<PairRequestPayload>(val.clone());
                let reply = match req_res {
                    Ok(pr) => match handle_pair_request_in_root(vault_root, &pr) {
                        Ok(acc) => {
                            let mut obj = serde_json::to_value(acc).unwrap_or_default();
                            if let Some(m) = obj.as_object_mut() {
                                m.insert("op".to_string(), serde_json::json!("pair_accepted"));
                            }
                            obj
                        }
                        Err(e) => serde_json::json!({ "op": "error", "reason": e }),
                    },
                    Err(_) => serde_json::json!({ "op": "error", "reason": "Invalid pair_request" }),
                };
                let _ = write_ws_json(&mut stream, &reply, false);
                break;
            }
            "auth" => {
                let pid = val.get("peerId").and_then(|v| v.as_str()).unwrap_or("");
                let cch = val
                    .get("clientChallengeB64")
                    .and_then(|v| v.as_str())
                    .unwrap_or("");
                let tag = val
                    .get("clientAuthTag")
                    .and_then(|v| v.as_str())
                    .unwrap_or("");
                match verify_client_auth_in_root(vault_root, pid, &srv_ch, tag, cch) {
                    Ok(ver) => {
                        authed_peer_id = Some(pid.to_string());
                        let ok = serde_json::json!({
                            "op": "auth_ok",
                            "serverAuthTag": ver.server_auth_tag,
                        });
                        let _ = write_ws_json(&mut stream, &ok, false);
                    }
                    Err(e) => {
                        write_ws_error(&mut stream, &e, false);
                        break;
                    }
                }
            }
            "sealed" => {
                let Some(ref pid) = authed_peer_id else {
                    write_ws_error(
                        &mut stream,
                        "UNAUTHORIZED: Authenticate before sending sealed messages",
                        false,
                    );
                    break;
                };
                let env_val = val.get("envelope").cloned().unwrap_or_default();
                let env: EncryptedEnvelope = match serde_json::from_value(env_val) {
                    Ok(e) => e,
                    Err(_) => {
                        write_ws_error(&mut stream, "Invalid envelope", false);
                        continue;
                    }
                };
                let opened = match open_peer_message_in_root(vault_root, pid, &env) {
                    Ok(f) => f,
                    Err(e) => {
                        write_ws_error(&mut stream, &e, false);
                        continue;
                    }
                };
                if last_client_seq.is_some_and(|prev| opened.seq <= prev) {
                    write_ws_error(
                        &mut stream,
                        "REPLAY_DETECTED: Non-monotonic LAN sequence number",
                        false,
                    );
                    continue;
                }
                last_client_seq = Some(opened.seq);
                let cur_cfg = load_lan_config_in_root(vault_root)?;
                let peer_perms = cur_cfg
                    .peers
                    .iter()
                    .find(|p| &p.peer_id == pid)
                    .cloned()
                    .ok_or("Peer no longer paired")?;

                let resp_msg: (String, serde_json::Value) = match opened.msg_type.as_str() {
                    "document_handoff" => {
                        if !peer_perms.allow_receive_documents {
                            (
                                "error".to_string(),
                                serde_json::json!({"reason": "Peer lacks permission to send documents"}),
                            )
                        } else {
                            match serde_json::from_value::<LanDocumentHandoff>(opened.payload) {
                                Ok(mut hd) => {
                                    if hd.open_immediately && !peer_perms.allow_open_remote {
                                        hd.open_immediately = false;
                                    }
                                    match ingest_lan_document_handoff_in_root(vault_root, &hd) {
                                        Ok(res) => (
                                            "handoff_ack".to_string(),
                                            serde_json::to_value(res).unwrap_or_default(),
                                        ),
                                        Err(e) => {
                                            ("error".to_string(), serde_json::json!({"reason": e}))
                                        }
                                    }
                                }
                                Err(_) => (
                                    "error".to_string(),
                                    serde_json::json!({"reason": "Invalid handoff payload"}),
                                ),
                            }
                        }
                    }
                    "vault_pull" => {
                        if !peer_perms.allow_vault_sync {
                            (
                                "error".to_string(),
                                serde_json::json!({"reason": "Peer lacks Vault sync permission"}),
                            )
                        } else {
                            match build_lan_vault_snapshot_in_root(vault_root, Vec::new(), true) {
                                Ok(snap) => (
                                    "vault_snapshot".to_string(),
                                    serde_json::to_value(snap).unwrap_or_default(),
                                ),
                                Err(e) => ("error".to_string(), serde_json::json!({"reason": e})),
                            }
                        }
                    }
                    "vault_push" => {
                        if !peer_perms.allow_vault_sync {
                            (
                                "error".to_string(),
                                serde_json::json!({"reason": "Peer lacks Vault sync permission"}),
                            )
                        } else {
                            let ab64 = opened
                                .payload
                                .get("archiveB64")
                                .and_then(|v| v.as_str())
                                .unwrap_or("");
                            match apply_lan_vault_snapshot_in_root(vault_root, ab64) {
                                Ok(rep) => (
                                    "vault_sync_ack".to_string(),
                                    serde_json::to_value(rep).unwrap_or_default(),
                                ),
                                Err(e) => ("error".to_string(), serde_json::json!({"reason": e})),
                            }
                        }
                    }
                    other => (
                        "error".to_string(),
                        serde_json::json!({"reason": format!("Unknown LAN message '{other}'")}),
                    ),
                };

                let sealed_reply = seal_peer_message_in_root(
                    vault_root,
                    pid,
                    opened.seq + 1,
                    &resp_msg.0,
                    &resp_msg.1,
                )?;
                let out_json = serde_json::json!({
                    "op": "sealed",
                    "envelope": sealed_reply,
                });
                let _ = write_ws_json(&mut stream, &out_json, false);
            }
            _ => {
                write_ws_error(&mut stream, &format!("Unsupported op '{op}'"), false);
            }
        }
    }
    Ok(())
}

fn ws_client_connect(
    ws_url: &str,
) -> Result<(TcpStream, BufReader<TcpStream>, serde_json::Value), String> {
    let stripped = ws_url
        .trim()
        .strip_prefix("ws://")
        .ok_or_else(|| format!("Expected ws:// URL, got '{ws_url}'"))?;
    let (host_port, path) = match stripped.find('/') {
        Some(idx) => (&stripped[..idx], &stripped[idx..]),
        None => (stripped, "/parabola-sync"),
    };
    let mut stream = TcpStream::connect(host_port)
        .map_err(|e| format!("Failed connecting to LAN host '{host_port}': {e}"))?;
    let _ = stream.set_read_timeout(Some(Duration::from_secs(15)));

    let key_bytes = random_bytes::<16>()?;
    let ws_key = encode_base64_standard(&*key_bytes);
    let req = format!(
        "GET {path} HTTP/1.1\r\nHost: {host_port}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {ws_key}\r\nSec-WebSocket-Version: 13\r\n\r\n"
    );
    stream
        .write_all(req.as_bytes())
        .map_err(|e| e.to_string())?;
    stream.flush().map_err(|e| e.to_string())?;

    let cloned = stream.try_clone().map_err(|e| e.to_string())?;
    let mut reader = BufReader::new(cloned);
    let (status_line, headers) = read_http_headers(&mut reader)?;
    if !status_line.contains("101") {
        return Err(format!("WebSocket upgrade failed: {status_line}"));
    }
    let expected_accept = ws_accept_header(&ws_key);
    let accept_ok = headers
        .iter()
        .any(|(k, v)| k.eq_ignore_ascii_case("Sec-WebSocket-Accept") && v == &expected_accept);
    if !accept_ok {
        return Err("Invalid Sec-WebSocket-Accept from LAN host".to_string());
    }

    let first_txt = read_ws_text(&mut reader, MAX_PREAUTH_WS_FRAME_BYTES)?;
    let ch_val: serde_json::Value =
        serde_json::from_str(&first_txt).map_err(|e| format!("Invalid server challenge: {e}"))?;
    Ok((stream, reader, ch_val))
}

pub fn ws_client_pair_in_root(
    vault_root: &Path,
    pair_uri: &str,
) -> Result<PublicPeerSummary, String> {
    let (parsed, req) = build_pair_request_in_root(vault_root, pair_uri)?;
    let (mut stream, mut reader, _ch) = ws_client_connect(&parsed.ws_url)?;
    let mut val = serde_json::to_value(&req).map_err(|e| e.to_string())?;
    if let Some(m) = val.as_object_mut() {
        m.insert("op".to_string(), serde_json::json!("pair_request"));
    }
    write_ws_json(&mut stream, &val, true)?;
    let resp_val =
        read_ws_json_checked(&mut reader, MAX_PREAUTH_WS_FRAME_BYTES, "Pairing rejected")?;
    let acc: PairAcceptedPayload =
        serde_json::from_value(resp_val).map_err(|e| format!("Invalid pair_accepted: {e}"))?;
    complete_client_pairing_in_root(vault_root, pair_uri, &acc)
}

fn ws_client_open_authed(
    vault_root: &Path,
    peer_id: &str,
    override_ws_url: Option<&str>,
) -> Result<(TcpStream, BufReader<TcpStream>), String> {
    let cfg = load_lan_config_in_root(vault_root)?;
    let peer = cfg
        .peers
        .iter()
        .find(|p| p.peer_id == peer_id)
        .ok_or_else(|| format!("Peer '{peer_id}' is not paired"))?;
    let ws_url = override_ws_url
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .or(peer.ws_url.as_deref())
        .ok_or_else(|| format!("No WebSocket URL saved for peer '{}'", peer.device_name))?;

    let (mut stream, mut reader, ch_val) = ws_client_connect(ws_url)?;
    let srv_ch = ch_val
        .get("serverChallengeB64")
        .and_then(|v| v.as_str())
        .ok_or("Missing server challenge")?;
    let hello = compute_client_auth_in_root(vault_root, peer_id, srv_ch)?;
    let auth_msg = serde_json::json!({
        "op": "auth",
        "peerId": hello.peer_id,
        "clientChallengeB64": hello.client_challenge_b64,
        "clientAuthTag": hello.client_auth_tag,
    });
    write_ws_json(&mut stream, &auth_msg, true)?;

    let resp_val = read_ws_json_checked(
        &mut reader,
        MAX_PREAUTH_WS_FRAME_BYTES,
        "Authentication rejected",
    )?;
    if resp_val.get("op").and_then(|v| v.as_str()) != Some("auth_ok") {
        return Err("Authentication rejected".to_string());
    }
    let srv_tag = resp_val
        .get("serverAuthTag")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    verify_server_auth_in_root(
        vault_root,
        peer_id,
        &hello.client_challenge_b64,
        srv_ch,
        srv_tag,
    )?;
    Ok((stream, reader))
}

fn ws_client_exchange_sealed(
    vault_root: &Path,
    peer_id: &str,
    stream: &mut TcpStream,
    reader: &mut BufReader<TcpStream>,
    seq: u64,
    msg_type: &str,
    payload: serde_json::Value,
) -> Result<LanMessageFrame, String> {
    let env = seal_peer_message_in_root(vault_root, peer_id, seq, msg_type, &payload)?;
    let out = serde_json::json!({ "op": "sealed", "envelope": env });
    write_ws_json(stream, &out, true)?;
    let resp_val = read_ws_json_checked(reader, MAX_AUTHED_WS_FRAME_BYTES, "Remote error")?;
    let reply_env: EncryptedEnvelope =
        serde_json::from_value(resp_val.get("envelope").cloned().unwrap_or_default())
            .map_err(|e| format!("Invalid encrypted reply: {e}"))?;
    let frame = open_peer_message_in_root(vault_root, peer_id, &reply_env)?;
    if frame.seq != seq + 1 {
        return Err(format!(
            "REPLAY_DETECTED: Unexpected reply sequence {} (expected {})",
            frame.seq,
            seq + 1
        ));
    }
    if frame.msg_type == "error" {
        let rsn = frame
            .payload
            .get("reason")
            .and_then(|v| v.as_str())
            .unwrap_or("Remote operation failed");
        return Err(rsn.to_string());
    }
    Ok(frame)
}

pub fn ws_client_send_document_in_root(
    vault_root: &Path,
    peer_id: &str,
    override_ws_url: Option<&str>,
    handoff: &LanDocumentHandoff,
) -> Result<LanHandoffIngestResult, String> {
    let (mut stream, mut reader) = ws_client_open_authed(vault_root, peer_id, override_ws_url)?;
    let reply = ws_client_exchange_sealed(
        vault_root,
        peer_id,
        &mut stream,
        &mut reader,
        1,
        "document_handoff",
        serde_json::to_value(prepare_outgoing_handoff_in_root(vault_root, handoff)).map_err(|e| e.to_string())?,
    )?;
    serde_json::from_value(reply.payload).map_err(|e| format!("Invalid handoff_ack: {e}"))
}

pub fn ws_client_two_way_sync_in_root(
    vault_root: &Path,
    peer_id: &str,
    override_ws_url: Option<&str>,
) -> Result<(BackupRestoreReport, BackupRestoreReport), String> {
    let (mut stream, mut reader) = ws_client_open_authed(vault_root, peer_id, override_ws_url)?;

    // 1. Pull remote snapshot and merge locally
    let pull_reply = ws_client_exchange_sealed(
        vault_root,
        peer_id,
        &mut stream,
        &mut reader,
        1,
        "vault_pull",
        serde_json::json!({}),
    )?;
    let snap: LanVaultSnapshotBundle = serde_json::from_value(pull_reply.payload)
        .map_err(|e| format!("Invalid remote vault snapshot: {e}"))?;
    let local_merge_report = apply_lan_vault_snapshot_in_root(vault_root, &snap.archive_b64)?;

    // 2. Push combined local snapshot back to remote peer
    let local_snap = build_lan_vault_snapshot_in_root(vault_root, Vec::new(), true)?;
    let push_reply = ws_client_exchange_sealed(
        vault_root,
        peer_id,
        &mut stream,
        &mut reader,
        3,
        "vault_push",
        serde_json::json!({ "archiveB64": local_snap.archive_b64 }),
    )?;
    let remote_merge_report: BackupRestoreReport = serde_json::from_value(push_reply.payload)
        .map_err(|e| format!("Invalid remote sync ack: {e}"))?;

    Ok((local_merge_report, remote_merge_report))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pairing_window_closes_after_wrong_attempts() {
        let host = tmp_vault("pair_attempts");
        let offer = open_pairing_session_in_root(&host, None, Some(60)).unwrap();
        let bad = PairRequestPayload {
            session_id: offer.session_id.clone(),
            code: "000000".to_string(),
            client_device_id: "rogue".to_string(),
            client_device_name: "x".to_string(),
            client_platform: "linux".to_string(),
            client_nonce_b64: encode_base64_standard(&[1u8; 24]),
            proof_tag: "deadbeef".to_string(),
        };
        for _ in 0..MAX_PAIRING_ATTEMPTS {
            assert!(handle_pair_request_in_root(&host, &bad).is_err());
        }
        let cv = tmp_vault("pair_attempts_client");
        let (_, good) = build_pair_request_in_root(&cv, &offer.pair_uri).unwrap();
        assert!(handle_pair_request_in_root(&host, &good).unwrap_err().starts_with("PAIRING_CLOSED"));
    }

    #[test]
    fn exported_file_size_cap_and_dot_names() {
        let root = tmp_vault("exported");
        let mut h: LanDocumentHandoff = serde_json::from_value(serde_json::json!({
            "kind": "exported_file", "filename": "..", "contentBase64": encode_base64_standard(b"hi")
        })).unwrap();
        let r = ingest_lan_document_handoff_in_root(&root, &h).unwrap();
        assert!(r.saved_path.unwrap().ends_with("lan_export.txt"));
        h.content_base64 = Some("A".repeat(MAX_EXPORTED_FILE_BYTES / 3 * 4 + 8));
        assert!(ingest_lan_document_handoff_in_root(&root, &h).is_err());
    }
    use crate::cases::{CaseChartInput, create_case_in_dir, save_script_result_to_case_in_dir};

    fn tmp_vault(tag: &str) -> PathBuf {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let p = std::env::temp_dir().join(format!("parabola_lan_test_{tag}_{nanos}"));
        let _ = std::fs::remove_dir_all(&p);
        std::fs::create_dir_all(p.join("cases")).unwrap();
        p
    }

    #[test]
    fn zero_trust_pairing_unlimited_instances_and_independent_revocation() {
        let host = tmp_vault("host_multi");
        let _ = load_lan_config_in_root(&host).unwrap();

        // Pairing MUST fail when window is closed
        let rogue_req = PairRequestPayload {
            session_id: "fake".to_string(),
            code: "123456".to_string(),
            client_device_id: "rogue".to_string(),
            client_device_name: "Attacker".to_string(),
            client_platform: "linux".to_string(),
            client_nonce_b64: encode_base64_standard(&[1u8; 24]),
            proof_tag: "deadbeef".to_string(),
        };
        assert!(handle_pair_request_in_root(&host, &rogue_req).is_err());

        // Pair 12 distinct PARABOLA instances sequentially -> zero cap!
        let mut client_vaults = Vec::new();
        for idx in 0..12 {
            let cv = tmp_vault(&format!("client_{idx}"));
            set_device_config_in_root(&cv, Some(&format!("Device-{idx}")), None, None).unwrap();
            let offer = open_pairing_session_in_root(
                &host,
                Some("ws://127.0.0.1:47470/parabola-sync"),
                Some(60),
            )
            .unwrap();
            let (_, req) = build_pair_request_in_root(&cv, &offer.pair_uri).unwrap();
            let accepted = handle_pair_request_in_root(&host, &req).unwrap();
            complete_client_pairing_in_root(&cv, &offer.pair_uri, &accepted).unwrap();

            // Reusing same offer a second time must fail (single-use!)
            assert!(handle_pair_request_in_root(&host, &req).is_err());
            client_vaults.push(cv);
        }

        let st = get_lan_status_in_root(&host).unwrap();
        assert_eq!(st.peer_count, 12);

        // Revoke client #3 and verify ONLY #3 is rejected while the other 11 still authenticate cleanly!
        let cfg3 = load_lan_config_in_root(&client_vaults[3]).unwrap();
        assert!(revoke_paired_peer_in_root(&host, &cfg3.device_id).unwrap());

        for (idx, cv) in client_vaults.iter().enumerate() {
            let ch = create_auth_challenge().unwrap();
            let host_cfg = load_lan_config_in_root(&host).unwrap();
            let hello = compute_client_auth_in_root(cv, &host_cfg.device_id, &ch).unwrap();
            let ver = verify_client_auth_in_root(
                &host,
                &hello.peer_id,
                &ch,
                &hello.client_auth_tag,
                &hello.client_challenge_b64,
            );
            if idx == 3 {
                assert!(ver.is_err(), "Revoked peer 3 must be rejected");
            } else {
                let sv = ver.expect("Non-revoked peer must authenticate");
                assert!(
                    verify_server_auth_in_root(
                        cv,
                        &host_cfg.device_id,
                        &hello.client_challenge_b64,
                        &ch,
                        &sv.server_auth_tag,
                    )
                    .unwrap()
                );
            }
        }

        let _ = std::fs::remove_dir_all(&host);
        for cv in client_vaults {
            let _ = std::fs::remove_dir_all(&cv);
        }
    }

    #[test]
    fn web_pages_cannot_reach_the_pairing_handshake() {
        use std::io::{Read, Write};
        let root = tmp_vault("origin_refused");
        let server = spawn_lan_ws_server_in_root(root, "127.0.0.1:0").unwrap();
        let mut c = std::net::TcpStream::connect(&server.local_addr).unwrap();
        write!(
            c,
            "GET /parabola-sync HTTP/1.1\r\nHost: {}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\nOrigin: https://evil.example\r\n\r\n",
            server.local_addr
        )
        .unwrap();
        let mut out = String::new();
        let _ = c.read_to_string(&mut out);
        assert!(out.starts_with("HTTP/1.1 403"), "{out}");
        server.stop();
    }

    #[test]
    fn live_loopback_ws_pairing_remote_handoff_and_two_way_vault_sync() {
        let desktop = tmp_vault("desktop_ws");
        let phone = tmp_vault("phone_ws");
        let unpaired = tmp_vault("unpaired_ws");

        // Seed desktop with a Case + a custom .pcalc.json calculation
        // A saved script result; running scripts is the app layer's job.
        let calc = crate::script_model::ScriptExecutionResult {
            format: crate::script_model::SCRIPT_RESULT_FORMAT.to_string(),
            language_version: crate::script_model::SCRIPT_LANGUAGE_VERSION.to_string(),
            title: "Desktop Moon Scan".to_string(),
            script_source: "TITLE \"Desktop Moon Scan\"\nSCAN FROM 2026-03-25 TO 2026-04-06 STEP 1d WHERE moon_phase(\"Full Moon\", 6.0)\nSELECT sign(Moon)".to_string(),
            executed_utc: String::new(),
            duration_ms: 0,
            steps_evaluated: 0,
            hit_count: 0,
            summary: "Desktop Moon Scan".to_string(),
            config: Default::default(),
            charts: Vec::new(),
            sections: Vec::new(),
            warnings: Vec::new(),
        };
        let (_, desktop_calc, _) = save_script_result_to_case_in_dir(
            &desktop.join("cases"),
            calc,
            None,
            Some("Desktop Moon Study"),
            None,
            None,
        )
        .unwrap();

        // Seed phone with a separate Case
        let _ = create_case_in_dir(
            &phone.join("cases"),
            "Phone Travel Chart",
            "event",
            "Seeded on phone",
            vec![],
            None,
            Some(CaseChartInput {
                label: "Phone Departure".to_string(),
                role: "event".to_string(),
                year: 2026,
                month: Some(7),
                day: Some(10),
                time_type: "EXACT".to_string(),
                time_str: Some("09:00:00".to_string()),
                location_name: Some("Paris, France".to_string()),
                lat: Some(48.8566),
                lon: Some(2.3522),
                hsys: "W".to_string(),
                ..Default::default()
            }),
        )
        .unwrap();

        let server = spawn_lan_ws_server_in_root(desktop.clone(), "127.0.0.1:0").unwrap();
        let offer =
            open_pairing_session_in_root(&desktop, Some(&server.ws_url), Some(120)).unwrap();

        // 1. Pair phone over live WebSocket
        let paired_host =
            ws_client_pair_in_root(&phone, &offer.pair_uri).expect("ws pair succeeds");

        // 2. Unpaired attacker rejected on send / auth
        assert!(
            ws_client_send_document_in_root(
                &unpaired,
                &paired_host.peer_id,
                Some(&server.ws_url),
                &LanDocumentHandoff {
                    kind: "chart_handoff".to_string(),
                    open_immediately: true,
                    target_case_id: None,
                    title: Some("Attacker Inject".to_string()),
                    filename: None,
                    chart: Some(CaseChartInput {
                        label: "Rogue".to_string(),
                        ..Default::default()
                    }),
                    calculation: None,
                    bundle_inputs: None,
                    content_base64: None,
                    photo: None,
                    source_case_id: None,
                    source_chart_id: None,
                },
            )
            .is_err()
        );

        // 3. Phone remotely sends a chart with openImmediately=true to Desktop!
        let handoff_ack = ws_client_send_document_in_root(
            &phone,
            &paired_host.peer_id,
            Some(&server.ws_url),
            &LanDocumentHandoff {
                kind: "chart_handoff".to_string(),
                open_immediately: true,
                target_case_id: None,
                title: Some("Sent From Phone".to_string()),
                filename: None,
                chart: Some(CaseChartInput {
                    label: "Phone Handoff Chart".to_string(),
                    role: "event".to_string(),
                    year: 2026,
                    month: Some(8),
                    day: Some(12),
                    time_type: "EXACT".to_string(),
                    time_str: Some("14:30:00".to_string()),
                    location_name: Some("Tokyo, Japan".to_string()),
                    lat: Some(35.6762),
                    lon: Some(139.6503),
                    hsys: "W".to_string(),
                    ..Default::default()
                }),
                calculation: None,
                bundle_inputs: None,
                content_base64: None,
                photo: None,
                source_case_id: None,
                source_chart_id: None,
            },
        )
        .expect("remote handoff succeeds");
        assert!(handoff_ack.open_immediately);
        assert_eq!(handoff_ack.open_route.as_deref(), Some("/chart_view"));

        // 4. Two-way Vault Sync over live WebSocket: Phone gets Desktop's .pcalc.json case, Desktop gets Phone's Travel Chart case!
        let (_local_rep, _remote_rep) =
            ws_client_two_way_sync_in_root(&phone, &paired_host.peer_id, Some(&server.ws_url))
                .expect("two-way vault sync succeeds");

        let phone_cases = list_cases_in_dir(&phone.join("cases"));
        assert!(
            phone_cases
                .iter()
                .any(|c| c.title == "Desktop Moon Study" && c.calculation_count == 1),
            "Phone must receive Desktop's .pcalc.json calculation case; got: {phone_cases:?}"
        );
        let desktop_cases = list_cases_in_dir(&desktop.join("cases"));
        assert!(
            desktop_cases
                .iter()
                .any(|c| c.title == "Phone Travel Chart"),
            "Desktop must receive Phone's case; got: {desktop_cases:?}"
        );
        let _ = desktop_calc;

        server.stop();
        let _ = std::fs::remove_dir_all(&desktop);
        let _ = std::fs::remove_dir_all(&phone);
        let _ = std::fs::remove_dir_all(&unpaired);
    }
}
