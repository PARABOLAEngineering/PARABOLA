//! Full-Vault & Selective Item Encryption Engine (`PENC1\0`, Argon2id + XChaCha20-Poly1305).
//!
//! Supports:
//! - Whole-vault transparent encryption at rest (`cases/`, preferences, watches, custom KB).
//! - Selective per-case, per-chart, per-note, per-ZR, or per-media encryption.
//! - OS Screen Lock / hardware-backed keychains (Android Keystore + BiometricPrompt,
//!   iOS/macOS Keychain + LocalAuthentication, Windows DPAPI + Hello, Linux Secret Service)
//!   AND/OR user-supplied custom passphrases (Argon2id KDF).
//! - Memory zeroization on lock (`zeroize::Zeroizing`).

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{LazyLock, RwLock};

use argon2::{Algorithm, Argon2, Params, Version};
use chacha20poly1305::aead::{Aead, KeyInit, Payload};
use chacha20poly1305::{XChaCha20Poly1305, XNonce};
use serde::{Deserialize, Serialize};
use zeroize::{Zeroize, Zeroizing};

use crate::cases::write_atomic;
use crate::codec::{decode_base64_standard, encode_base64_standard};
use crate::ui_theme::resolve_vault_root_dir;

pub const VAULT_ENC_MAGIC: &[u8; 6] = b"PENC1\0";
pub const ENVELOPE_FORMAT: &str = "parabola-enc-v1";
pub const SECURITY_MANIFEST_FILENAME: &str = "vault_security.json";
const KEY_CHECK_PLAINTEXT: &[u8] = b"PARABOLA-KEY-VERIFIED-v1";

pub const DEFAULT_ARGON2_M_KIB: u32 = 19_456;
pub const DEFAULT_ARGON2_T_COST: u32 = 2;
pub const DEFAULT_ARGON2_P_COST: u32 = 1;
pub const MAX_ARGON2_M_KIB: u32 = 262_144;
pub const MAX_ARGON2_T_COST: u32 = 16;
pub const MAX_ARGON2_P_COST: u32 = 8;
pub const MAX_PENC1_HEADER_BYTES: usize = 1_048_576;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum VaultIoError {
    Locked {
        scope_key: String,
        auth_mode: String,
        platform_key_alias: Option<String>,
    },
    Io(String),
}

impl std::fmt::Display for VaultIoError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            VaultIoError::Locked {
                scope_key,
                auth_mode,
                ..
            } => write!(f, "Vault scope '{scope_key}' is locked ({auth_mode})"),
            VaultIoError::Io(msg) => write!(f, "{msg}"),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EncryptedHeader {
    pub format: String,
    pub cipher: String,
    pub kdf: String, // "argon2id-v19" | "raw-key-v1"
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub salt_b64: Option<String>,
    #[serde(default)]
    pub argon2_m_kib: u32,
    #[serde(default)]
    pub argon2_t_cost: u32,
    #[serde(default)]
    pub argon2_p_cost: u32,
    pub nonce_b64: String,
    pub aad_context: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EncryptedEnvelope {
    pub header: EncryptedHeader,
    pub ciphertext_b64: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProtectedItemEntry {
    pub scope_key: String,
    pub scope_kind: String, // "case" | "chart" | "note" | "zr_page" | "media"
    pub case_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub item_id: Option<String>,
    pub auth_mode: String, // "vault_key" | "platform_lock" | "custom_passphrase"
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub platform_key_alias: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub platform_wrapped_key: Option<EncryptedEnvelope>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub custom_wrapped_key: Option<EncryptedEnvelope>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub key_check_token: Option<EncryptedEnvelope>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub label_hint: Option<String>,
    pub created_utc: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VaultSecurityManifest {
    #[serde(default)]
    pub version: u32,
    #[serde(default)]
    pub vault_encrypted: bool,
    #[serde(default = "default_auth_mode")]
    pub auth_mode: String, // "none" | "platform_lock" | "passphrase" | "platform_and_passphrase"
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub platform_key_alias: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub platform_wrapped_key: Option<EncryptedEnvelope>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub passphrase_wrapped_key: Option<EncryptedEnvelope>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub key_check_token: Option<EncryptedEnvelope>,
    #[serde(default = "default_auto_lock_minutes")]
    pub auto_lock_minutes: u32,
    #[serde(default)]
    pub encrypt_backups_by_default: bool,
    #[serde(default)]
    pub protected_items: Vec<ProtectedItemEntry>,
}

fn default_auth_mode() -> String {
    "none".to_string()
}

fn default_auto_lock_minutes() -> u32 {
    15
}

impl Default for VaultSecurityManifest {
    fn default() -> Self {
        Self {
            version: 1,
            vault_encrypted: false,
            auth_mode: default_auth_mode(),
            platform_key_alias: None,
            platform_wrapped_key: None,
            passphrase_wrapped_key: None,
            key_check_token: None,
            auto_lock_minutes: default_auto_lock_minutes(),
            encrypt_backups_by_default: false,
            protected_items: Vec::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProtectedItemStatus {
    pub scope_key: String,
    pub scope_kind: String,
    pub case_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub item_id: Option<String>,
    pub auth_mode: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub platform_key_alias: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub label_hint: Option<String>,
    pub unlocked: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VaultSecurityStatus {
    pub vault_root: String,
    pub vault_encrypted: bool,
    pub unlocked: bool,
    pub auth_mode: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub platform_key_alias: Option<String>,
    pub has_platform_unlock: bool,
    pub has_passphrase_unlock: bool,
    pub auto_lock_minutes: u32,
    pub encrypt_backups_by_default: bool,
    pub protected_items: Vec<ProtectedItemStatus>,
}

#[derive(Default)]
struct VaultKeyringState {
    vault_keys: BTreeMap<PathBuf, Zeroizing<[u8; 32]>>,
    item_keys: BTreeMap<(PathBuf, String), Zeroizing<[u8; 32]>>,
}

static VAULT_KEYRING: LazyLock<RwLock<VaultKeyringState>> =
    LazyLock::new(|| RwLock::new(VaultKeyringState::default()));

fn normalize_vault_key(vault_root: &Path) -> PathBuf {
    fs::canonicalize(vault_root).unwrap_or_else(|_| vault_root.to_path_buf())
}

pub fn random_bytes<const N: usize>() -> Result<Zeroizing<[u8; N]>, String> {
    let mut buf = Zeroizing::new([0u8; N]);
    getrandom::getrandom(buf.as_mut())
        .map_err(|e| format!("CSPRNG failed while generating random bytes: {e}"))?;
    Ok(buf)
}

pub fn decode_platform_key_b64(raw: &str) -> Result<Zeroizing<[u8; 32]>, String> {
    let bytes = Zeroizing::new(decode_base64_standard(raw.trim())?);
    if bytes.len() != 32 {
        return Err(format!(
            "Platform security key must be 32 bytes (got {})",
            bytes.len()
        ));
    }
    let mut key = Zeroizing::new([0u8; 32]);
    key.copy_from_slice(&bytes);
    Ok(key)
}

pub fn derive_key_argon2id_with_params(
    passphrase: &str,
    salt: &[u8],
    m_kib: u32,
    t_cost: u32,
    p_cost: u32,
) -> Result<Zeroizing<[u8; 32]>, String> {
    if m_kib == 0 || m_kib > MAX_ARGON2_M_KIB {
        return Err(format!(
            "Argon2id memory parameter m_kib ({m_kib}) is outside allowed bounds (1..={MAX_ARGON2_M_KIB})"
        ));
    }
    if t_cost == 0 || t_cost > MAX_ARGON2_T_COST {
        return Err(format!(
            "Argon2id time parameter t_cost ({t_cost}) is outside allowed bounds (1..={MAX_ARGON2_T_COST})"
        ));
    }
    if p_cost == 0 || p_cost > MAX_ARGON2_P_COST {
        return Err(format!(
            "Argon2id parallelism parameter p_cost ({p_cost}) is outside allowed bounds (1..={MAX_ARGON2_P_COST})"
        ));
    }
    let params = Params::new(m_kib, t_cost, p_cost, Some(32))
        .map_err(|e| format!("Invalid Argon2id parameters: {e}"))?;
    let argon2 = Argon2::new(Algorithm::Argon2id, Version::V0x13, params);
    let mut out = Zeroizing::new([0u8; 32]);
    argon2
        .hash_password_into(passphrase.as_bytes(), salt, out.as_mut())
        .map_err(|e| format!("Argon2id key derivation failed: {e}"))?;
    Ok(out)
}

pub fn derive_key_argon2id(passphrase: &str, salt: &[u8]) -> Result<Zeroizing<[u8; 32]>, String> {
    derive_key_argon2id_with_params(
        passphrase,
        salt,
        DEFAULT_ARGON2_M_KIB,
        DEFAULT_ARGON2_T_COST,
        DEFAULT_ARGON2_P_COST,
    )
}

fn build_raw_header(nonce: &[u8; 24], aad_context: &str) -> EncryptedHeader {
    EncryptedHeader {
        format: ENVELOPE_FORMAT.to_string(),
        cipher: "xchacha20poly1305".to_string(),
        kdf: "raw-key-v1".to_string(),
        salt_b64: None,
        argon2_m_kib: 0,
        argon2_t_cost: 0,
        argon2_p_cost: 0,
        nonce_b64: encode_base64_standard(nonce.as_ref()),
        aad_context: aad_context.to_string(),
    }
}

fn build_passphrase_header(
    salt: &[u8; 16],
    m_kib: u32,
    t_cost: u32,
    p_cost: u32,
    nonce: &[u8; 24],
    aad_context: &str,
) -> EncryptedHeader {
    EncryptedHeader {
        format: ENVELOPE_FORMAT.to_string(),
        cipher: "xchacha20poly1305".to_string(),
        kdf: "argon2id-v19".to_string(),
        salt_b64: Some(encode_base64_standard(salt.as_ref())),
        argon2_m_kib: m_kib,
        argon2_t_cost: t_cost,
        argon2_p_cost: p_cost,
        nonce_b64: encode_base64_standard(nonce.as_ref()),
        aad_context: aad_context.to_string(),
    }
}

fn aead_encrypt_payload(
    key: &[u8; 32],
    nonce: &[u8; 24],
    header: &EncryptedHeader,
    plaintext: &[u8],
) -> Result<(Vec<u8>, Vec<u8>), String> {
    let header_json = serde_json::to_vec(header).map_err(|e| e.to_string())?;
    let cipher = XChaCha20Poly1305::new(key.into());
    let ct = cipher
        .encrypt(
            XNonce::from_slice(nonce.as_ref()),
            Payload {
                msg: plaintext,
                aad: &header_json,
            },
        )
        .map_err(|_| "Encryption failure (XChaCha20-Poly1305)".to_string())?;
    Ok((header_json, ct))
}

fn aead_decrypt_payload(
    header: &EncryptedHeader,
    header_json: &[u8],
    ciphertext: &[u8],
    raw_key: Option<&[u8; 32]>,
    passphrase: Option<&str>,
) -> Result<Zeroizing<Vec<u8>>, String> {
    let nonce = decode_base64_standard(&header.nonce_b64)?;
    if nonce.len() != 24 {
        return Err("Invalid 24-byte XChaCha20 nonce".to_string());
    }
    let key = resolve_open_key(header, raw_key, passphrase)?;
    let cipher = XChaCha20Poly1305::new(key.as_ref().into());
    let pt = cipher
        .decrypt(
            XNonce::from_slice(&nonce),
            Payload {
                msg: ciphertext,
                aad: header_json,
            },
        )
        .map_err(|_| "Incorrect key/passphrase or corrupted encrypted data".to_string())?;
    Ok(Zeroizing::new(pt))
}

pub fn seal_bytes_with_raw_key(
    key: &[u8; 32],
    plaintext: &[u8],
    aad_context: &str,
) -> Result<Vec<u8>, String> {
    let nonce = random_bytes::<24>()?;
    let header = build_raw_header(&nonce, aad_context);
    encode_binary_penc1(&header, key, &nonce, plaintext)
}

pub fn seal_bytes_with_passphrase(
    passphrase: &str,
    plaintext: &[u8],
    aad_context: &str,
) -> Result<Vec<u8>, String> {
    seal_bytes_with_passphrase_params(
        passphrase,
        plaintext,
        aad_context,
        DEFAULT_ARGON2_M_KIB,
        DEFAULT_ARGON2_T_COST,
        DEFAULT_ARGON2_P_COST,
    )
}

pub fn seal_bytes_with_passphrase_params(
    passphrase: &str,
    plaintext: &[u8],
    aad_context: &str,
    m_kib: u32,
    t_cost: u32,
    p_cost: u32,
) -> Result<Vec<u8>, String> {
    if passphrase.is_empty() {
        return Err("Passphrase cannot be empty".to_string());
    }
    let salt = random_bytes::<16>()?;
    let nonce = random_bytes::<24>()?;
    let key = derive_key_argon2id_with_params(passphrase, salt.as_ref(), m_kib, t_cost, p_cost)?;
    let header = build_passphrase_header(&salt, m_kib, t_cost, p_cost, &nonce, aad_context);
    encode_binary_penc1(&header, &key, &nonce, plaintext)
}

pub fn seal_envelope_with_raw_key(
    key: &[u8; 32],
    plaintext: &[u8],
    aad_context: &str,
) -> Result<EncryptedEnvelope, String> {
    let nonce = random_bytes::<24>()?;
    let header = build_raw_header(&nonce, aad_context);
    let (_, ct) = aead_encrypt_payload(key, &nonce, &header, plaintext)?;
    Ok(EncryptedEnvelope {
        header,
        ciphertext_b64: encode_base64_standard(&ct),
    })
}

pub fn seal_envelope_with_passphrase(
    passphrase: &str,
    plaintext: &[u8],
    aad_context: &str,
) -> Result<EncryptedEnvelope, String> {
    if passphrase.is_empty() {
        return Err("Passphrase cannot be empty".to_string());
    }
    let salt = random_bytes::<16>()?;
    let nonce = random_bytes::<24>()?;
    let key = derive_key_argon2id(passphrase, salt.as_ref())?;
    let header = build_passphrase_header(
        &salt,
        DEFAULT_ARGON2_M_KIB,
        DEFAULT_ARGON2_T_COST,
        DEFAULT_ARGON2_P_COST,
        &nonce,
        aad_context,
    );
    let (_, ct) = aead_encrypt_payload(&key, &nonce, &header, plaintext)?;
    Ok(EncryptedEnvelope {
        header,
        ciphertext_b64: encode_base64_standard(&ct),
    })
}

pub fn open_envelope(
    env: &EncryptedEnvelope,
    raw_key: Option<&[u8; 32]>,
    passphrase: Option<&str>,
) -> Result<Zeroizing<Vec<u8>>, String> {
    if env.header.format != ENVELOPE_FORMAT || env.header.cipher != "xchacha20poly1305" {
        return Err(format!(
            "Unsupported encryption envelope '{}'",
            env.header.format
        ));
    }
    let header_json = serde_json::to_vec(&env.header).map_err(|e| e.to_string())?;
    let ct = decode_base64_standard(&env.ciphertext_b64)?;
    aead_decrypt_payload(&env.header, &header_json, &ct, raw_key, passphrase)
}

fn resolve_open_key(
    header: &EncryptedHeader,
    raw_key: Option<&[u8; 32]>,
    passphrase: Option<&str>,
) -> Result<Zeroizing<[u8; 32]>, String> {
    match header.kdf.as_str() {
        "raw-key-v1" => {
            let k = raw_key.ok_or_else(|| "Decryption key is required".to_string())?;
            Ok(Zeroizing::new(*k))
        }
        "argon2id-v19" => {
            let pass = passphrase
                .filter(|s| !s.is_empty())
                .ok_or_else(|| "Passphrase is required to decrypt".to_string())?;
            let salt_b64 = header
                .salt_b64
                .as_deref()
                .ok_or_else(|| "Encrypted header missing Argon2 salt".to_string())?;
            let salt = decode_base64_standard(salt_b64)?;
            let m = if header.argon2_m_kib > 0 {
                header.argon2_m_kib
            } else {
                DEFAULT_ARGON2_M_KIB
            };
            let t = if header.argon2_t_cost > 0 {
                header.argon2_t_cost
            } else {
                DEFAULT_ARGON2_T_COST
            };
            let p = if header.argon2_p_cost > 0 {
                header.argon2_p_cost
            } else {
                DEFAULT_ARGON2_P_COST
            };
            derive_key_argon2id_with_params(pass, &salt, m, t, p)
        }
        other => Err(format!("Unsupported KDF '{other}'")),
    }
}

fn encode_binary_penc1(
    header: &EncryptedHeader,
    key: &[u8; 32],
    nonce: &[u8; 24],
    plaintext: &[u8],
) -> Result<Vec<u8>, String> {
    let (header_json, ct) = aead_encrypt_payload(key, nonce, header, plaintext)?;
    let header_len = u32::try_from(header_json.len())
        .map_err(|_| "Encrypted header exceeds u32 length".to_string())?;

    let mut out = Vec::with_capacity(VAULT_ENC_MAGIC.len() + 4 + header_json.len() + ct.len());
    out.extend_from_slice(VAULT_ENC_MAGIC);
    out.extend_from_slice(&header_len.to_le_bytes());
    out.extend_from_slice(&header_json);
    out.extend_from_slice(&ct);
    Ok(out)
}

fn parse_penc1_header(blob: &[u8]) -> Result<(EncryptedHeader, &[u8], &[u8]), String> {
    if blob.len() < VAULT_ENC_MAGIC.len() + 4 || !blob.starts_with(VAULT_ENC_MAGIC) {
        return Err("Not a valid PENC1 encrypted blob".to_string());
    }
    let len_bytes: [u8; 4] = blob[6..10]
        .try_into()
        .map_err(|_| "Corrupted encrypted header length".to_string())?;
    let header_len = u32::from_le_bytes(len_bytes) as usize;
    if header_len == 0 || header_len > MAX_PENC1_HEADER_BYTES {
        return Err(format!(
            "Invalid PENC1 header length {header_len} (must be 1..={MAX_PENC1_HEADER_BYTES})"
        ));
    }
    let header_end = 10usize
        .checked_add(header_len)
        .ok_or_else(|| "Corrupted encrypted header offset".to_string())?;
    if header_end > blob.len() {
        return Err("Truncated PENC1 encrypted header".to_string());
    }
    let header_json = &blob[10..header_end];
    let header: EncryptedHeader = serde_json::from_slice(header_json)
        .map_err(|e| format!("Invalid PENC1 header JSON: {e}"))?;
    if header.format != ENVELOPE_FORMAT || header.cipher != "xchacha20poly1305" {
        return Err(format!("Unsupported PENC1 cipher/format '{}'", header.format));
    }
    Ok((header, header_json, &blob[header_end..]))
}

pub fn open_bytes(
    blob: &[u8],
    raw_key: Option<&[u8; 32]>,
    passphrase: Option<&str>,
) -> Result<Zeroizing<Vec<u8>>, String> {
    let (header, header_json, payload) = parse_penc1_header(blob)?;
    aead_decrypt_payload(&header, header_json, payload, raw_key, passphrase)
}

pub fn is_encrypted_blob(bytes: &[u8]) -> bool {
    bytes.starts_with(VAULT_ENC_MAGIC)
}

pub fn load_security_manifest_in_root(vault_root: &Path) -> VaultSecurityManifest {
    let path = vault_root.join(SECURITY_MANIFEST_FILENAME);
    let Ok(raw) = fs::read_to_string(&path) else {
        return VaultSecurityManifest::default();
    };
    serde_json::from_str::<VaultSecurityManifest>(&raw).unwrap_or_default()
}

pub fn save_security_manifest_in_root(
    vault_root: &Path,
    manifest: &VaultSecurityManifest,
) -> Result<(), String> {
    fs::create_dir_all(vault_root).map_err(|e| e.to_string())?;
    let json = serde_json::to_string_pretty(manifest).map_err(|e| e.to_string())?;
    write_atomic(&vault_root.join(SECURITY_MANIFEST_FILENAME), json.as_bytes())
}

pub fn make_scope_key(scope_kind: &str, case_id: &str, item_id: Option<&str>) -> String {
    match scope_kind {
        "case" => format!("case:{case_id}"),
        _ => format!(
            "{scope_kind}:{case_id}:{}",
            item_id.unwrap_or_default().trim()
        ),
    }
}

pub fn get_active_vault_key_in_root(vault_root: &Path) -> Option<Zeroizing<[u8; 32]>> {
    let norm = normalize_vault_key(vault_root);
    let guard = VAULT_KEYRING.read().unwrap_or_else(|e| e.into_inner());
    guard.vault_keys.get(&norm).cloned()
}

pub fn get_active_item_key_in_root(
    vault_root: &Path,
    scope_key: &str,
) -> Option<Zeroizing<[u8; 32]>> {
    let norm = normalize_vault_key(vault_root);
    let guard = VAULT_KEYRING.read().unwrap_or_else(|e| e.into_inner());
    guard
        .item_keys
        .get(&(norm, scope_key.to_string()))
        .cloned()
}

pub fn set_active_vault_key_in_root(vault_root: &Path, key: Zeroizing<[u8; 32]>) {
    let norm = normalize_vault_key(vault_root);
    let mut guard = VAULT_KEYRING.write().unwrap_or_else(|e| e.into_inner());
    guard.vault_keys.insert(norm, key);
}

pub fn set_active_item_key_in_root(
    vault_root: &Path,
    scope_key: &str,
    key: Zeroizing<[u8; 32]>,
) {
    let norm = normalize_vault_key(vault_root);
    let mut guard = VAULT_KEYRING.write().unwrap_or_else(|e| e.into_inner());
    guard.item_keys.insert((norm, scope_key.to_string()), key);
}

pub fn get_vault_security_status() -> VaultSecurityStatus {
    get_vault_security_status_in_root(&resolve_vault_root_dir())
}

pub fn get_vault_security_status_in_root(vault_root: &Path) -> VaultSecurityStatus {
    let manifest = load_security_manifest_in_root(vault_root);
    let norm = normalize_vault_key(vault_root);
    let guard = VAULT_KEYRING.read().unwrap_or_else(|e| e.into_inner());
    let vault_unlocked = !manifest.vault_encrypted || guard.vault_keys.contains_key(&norm);

    let protected_items = manifest
        .protected_items
        .iter()
        .map(|it| {
            let unlocked = match it.auth_mode.as_str() {
                "vault_key" => vault_unlocked || guard.item_keys.contains_key(&(norm.clone(), it.scope_key.clone())),
                _ => guard.item_keys.contains_key(&(norm.clone(), it.scope_key.clone())),
            };
            ProtectedItemStatus {
                scope_key: it.scope_key.clone(),
                scope_kind: it.scope_kind.clone(),
                case_id: it.case_id.clone(),
                item_id: it.item_id.clone(),
                auth_mode: it.auth_mode.clone(),
                platform_key_alias: it.platform_key_alias.clone(),
                label_hint: it.label_hint.clone(),
                unlocked,
            }
        })
        .collect();

    VaultSecurityStatus {
        vault_root: vault_root.to_string_lossy().to_string(),
        vault_encrypted: manifest.vault_encrypted,
        unlocked: vault_unlocked,
        auth_mode: manifest.auth_mode,
        platform_key_alias: manifest.platform_key_alias,
        has_platform_unlock: manifest.platform_wrapped_key.is_some(),
        has_passphrase_unlock: manifest.passphrase_wrapped_key.is_some(),
        auto_lock_minutes: manifest.auto_lock_minutes,
        encrypt_backups_by_default: manifest.encrypt_backups_by_default,
        protected_items,
    }
}

fn verify_wrapped_master_key(
    candidate: &Zeroizing<Vec<u8>>,
    check_token: Option<&EncryptedEnvelope>,
) -> Result<Zeroizing<[u8; 32]>, String> {
    if candidate.len() != 32 {
        return Err("Unwrapped master key has invalid length".to_string());
    }
    let mut key = Zeroizing::new([0u8; 32]);
    key.copy_from_slice(candidate);
    if let Some(chk) = check_token {
        let verified = open_envelope(chk, Some(&key), None)?;
        if verified.as_slice() != KEY_CHECK_PLAINTEXT {
            return Err("Master key verification check failed".to_string());
        }
    }
    Ok(key)
}

fn open_passphrase_envelope_compat(
    wrapped: &EncryptedEnvelope,
    passphrase: &str,
) -> Result<Zeroizing<Vec<u8>>, String> {
    match open_envelope(wrapped, None, Some(passphrase)) {
        Ok(raw) => Ok(raw),
        Err(first_err) => {
            let trimmed = passphrase.trim();
            if trimmed != passphrase && !trimmed.is_empty() {
                open_envelope(wrapped, None, Some(trimmed)).map_err(|_| first_err)
            } else {
                Err(first_err)
            }
        }
    }
}

fn unwrap_vault_master_key(
    manifest: &VaultSecurityManifest,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<Zeroizing<[u8; 32]>, String> {
    let mut last_err = "Provide a valid passphrase or platform screen lock key".to_string();

    if let Some(p_b64) = platform_key_b64.filter(|s| !s.trim().is_empty())
        && let Some(wrapped) = manifest.platform_wrapped_key.as_ref()
    {
        match decode_platform_key_b64(p_b64)
            .and_then(|pk| open_envelope(wrapped, Some(&pk), None))
            .and_then(|raw| verify_wrapped_master_key(&raw, manifest.key_check_token.as_ref()))
        {
            Ok(mk) => return Ok(mk),
            Err(e) => last_err = e,
        }
    }

    if let Some(pass) = passphrase.filter(|s| !s.is_empty())
        && let Some(wrapped) = manifest.passphrase_wrapped_key.as_ref()
    {
        match open_passphrase_envelope_compat(wrapped, pass)
            .and_then(|raw| verify_wrapped_master_key(&raw, manifest.key_check_token.as_ref()))
        {
            Ok(mk) => return Ok(mk),
            Err(e) => last_err = e,
        }
    }

    Err(last_err)
}

fn build_wrapped_slots(
    master_key: &[u8; 32],
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
    platform_key_alias: Option<&str>,
    context_label: &str,
) -> Result<
    (
        String,
        Option<String>,
        Option<EncryptedEnvelope>,
        Option<EncryptedEnvelope>,
        EncryptedEnvelope,
    ),
    String,
> {
    let clean_pass = passphrase.filter(|s| !s.is_empty());
    let clean_plat = platform_key_b64.map(str::trim).filter(|s| !s.is_empty());
    if clean_pass.is_none() && clean_plat.is_none() {
        return Err(
            "Provide either a platform screen-lock key or a custom passphrase".to_string(),
        );
    }

    let platform_wrapped = if let Some(pk_b64) = clean_plat {
        let pk = decode_platform_key_b64(pk_b64)?;
        Some(seal_envelope_with_raw_key(
            &pk,
            master_key,
            &format!("{context_label}:platform_wrap"),
        )?)
    } else {
        None
    };

    let passphrase_wrapped = if let Some(pass) = clean_pass {
        Some(seal_envelope_with_passphrase(
            pass,
            master_key,
            &format!("{context_label}:passphrase_wrap"),
        )?)
    } else {
        None
    };

    let auth_mode = match (platform_wrapped.is_some(), passphrase_wrapped.is_some()) {
        (true, true) => "platform_and_passphrase",
        (true, false) => "platform_lock",
        (false, true) => "passphrase",
        (false, false) => "none",
    }
    .to_string();

    let alias = if platform_wrapped.is_some() {
        Some(
            platform_key_alias
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .unwrap_or("parabola_vault_screenlock")
                .to_string(),
        )
    } else {
        None
    };

    let check = seal_envelope_with_raw_key(
        master_key,
        KEY_CHECK_PLAINTEXT,
        &format!("{context_label}:key_check"),
    )?;

    Ok((auth_mode, alias, platform_wrapped, passphrase_wrapped, check))
}

fn rel_path_in_vault(vault_root: &Path, abs_path: &Path) -> Option<String> {
    abs_path
        .strip_prefix(vault_root)
        .ok()
        .map(|p| p.to_string_lossy().replace('\\', "/"))
}

pub fn is_vault_sensitive_rel_path(rel: &str) -> bool {
    if rel.is_empty()
        || rel == SECURITY_MANIFEST_FILENAME
        || rel.starts_with("backups/")
        || rel.starts_with('.')
    {
        return false;
    }
    rel.starts_with("cases/")
        || rel.starts_with("wallpapers/")
        || matches!(
            rel,
            "ui_preferences.json"
                | "investigator_profile.json"
                | "lan_peers.json"
                | "pattern_watches.json"
                | "knowledge_user.json"
                | "sidereal_presets.json"
                | "notification_bus.json"
                | "notification_state.json"
                | "backup_settings.json"
                | "preferences.json"
        )
}

fn collect_all_sensitive_vault_files(vault_root: &Path) -> Vec<PathBuf> {
    let mut out = Vec::new();
    for top in [
        "ui_preferences.json",
        "investigator_profile.json",
        "lan_peers.json",
        "pattern_watches.json",
        "knowledge_user.json",
        "sidereal_presets.json",
        "notification_bus.json",
        "notification_state.json",
        "backup_settings.json",
        "preferences.json",
    ] {
        let p = vault_root.join(top);
        if p.is_file() {
            out.push(p);
        }
    }
    for dir_name in ["cases", "wallpapers"] {
        let dir = vault_root.join(dir_name);
        if dir.is_dir() {
            collect_files_recursive(&dir, &mut out);
        }
    }
    out
}

fn collect_files_recursive(dir: &Path, out: &mut Vec<PathBuf>) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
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
        let p = entry.path();
        if ft.is_dir() {
            collect_files_recursive(&p, out);
        } else if ft.is_file() {
            out.push(p);
        }
    }
}

fn match_protected_item<'a>(
    manifest: &'a VaultSecurityManifest,
    rel: &str,
) -> Option<&'a ProtectedItemEntry> {
    let parts: Vec<&str> = rel.split('/').collect();
    if parts.len() < 3 || parts[0] != "cases" {
        return None;
    }
    let case_id = parts[1];

    // Prefer more specific item protection over case-level protection if both exist.
    if parts.len() == 4 && parts[2] == "charts" && parts[3].ends_with(".toml") {
        let id = parts[3].trim_end_matches(".toml");
        let sk = make_scope_key("chart", case_id, Some(id));
        if let Some(found) = manifest.protected_items.iter().find(|p| p.scope_key == sk) {
            return Some(found);
        }
    } else if parts.len() == 4 && parts[2] == "notes" && parts[3].ends_with(".toml") {
        let id = parts[3].trim_end_matches(".toml");
        let sk = make_scope_key("note", case_id, Some(id));
        if let Some(found) = manifest.protected_items.iter().find(|p| p.scope_key == sk) {
            return Some(found);
        }
    } else if parts.len() == 4 && parts[2] == "zr" && parts[3].ends_with(".toml") {
        let id = parts[3].trim_end_matches(".toml");
        let sk = make_scope_key("zr_page", case_id, Some(id));
        if let Some(found) = manifest.protected_items.iter().find(|p| p.scope_key == sk) {
            return Some(found);
        }
    } else if parts.len() == 4 && parts[2] == "calculations" && parts[3].ends_with(".pcalc.json") {
        let id = parts[3].trim_end_matches(".pcalc.json");
        let sk = make_scope_key("calculation", case_id, Some(id));
        if let Some(found) = manifest.protected_items.iter().find(|p| p.scope_key == sk) {
            return Some(found);
        }
    } else if parts.len() == 4 && parts[2] == "media" && parts[3] != "manifest.toml" {
        let sk = make_scope_key("media", case_id, Some(parts[3]));
        if let Some(found) = manifest.protected_items.iter().find(|p| p.scope_key == sk) {
            return Some(found);
        }
        let media_prefix = format!("media:{case_id}:");
        if let Some(found) = manifest.protected_items.iter().find(|p| {
            p.scope_key
                .strip_prefix(&media_prefix)
                .is_some_and(|mid| parts[3] == mid || parts[3].starts_with(&format!("{mid}_")))
        }) {
            return Some(found);
        }
    }

    let case_sk = make_scope_key("case", case_id, None);
    manifest
        .protected_items
        .iter()
        .find(|p| p.scope_key == case_sk)
}

pub fn scope_files_in_vault(
    vault_root: &Path,
    scope_kind: &str,
    case_id: &str,
    item_id: Option<&str>,
) -> Result<(String, Vec<PathBuf>), String> {
    let case_dir = vault_root.join("cases").join(case_id);
    if !case_dir.is_dir() {
        return Err(format!("Case '{case_id}' not found"));
    }
    let scope_key = make_scope_key(scope_kind, case_id, item_id);
    let mut files = Vec::new();
    match scope_kind {
        "case" => {
            collect_files_recursive(&case_dir, &mut files);
        }
        "chart" => {
            let cid = item_id
                .filter(|s| !s.trim().is_empty())
                .ok_or_else(|| "chart_id is required".to_string())?;
            let p = case_dir.join("charts").join(format!("{cid}.toml"));
            if !p.is_file() {
                return Err(format!("Chart '{cid}' not found in case '{case_id}'"));
            }
            files.push(p);
        }
        "note" => {
            let nid = item_id
                .filter(|s| !s.trim().is_empty())
                .ok_or_else(|| "note_id is required".to_string())?;
            let p = case_dir.join("notes").join(format!("{nid}.toml"));
            if !p.is_file() {
                return Err(format!("Note '{nid}' not found in case '{case_id}'"));
            }
            files.push(p);
        }
        "zr_page" => {
            let zid = item_id
                .filter(|s| !s.trim().is_empty())
                .ok_or_else(|| "zr_id is required".to_string())?;
            let p = case_dir.join("zr").join(format!("{zid}.toml"));
            if !p.is_file() {
                return Err(format!("ZR page '{zid}' not found in case '{case_id}'"));
            }
            files.push(p);
        }
        "calculation" => {
            let cid = item_id
                .filter(|s| !s.trim().is_empty())
                .ok_or_else(|| "calc_id is required".to_string())?;
            let p = case_dir.join("calculations").join(format!("{cid}.pcalc.json"));
            if !p.is_file() {
                return Err(format!("Calculation '{cid}' not found in case '{case_id}'"));
            }
            files.push(p);
        }
        "media" => {
            let mid = item_id
                .filter(|s| !s.trim().is_empty())
                .ok_or_else(|| "media_id or filename is required".to_string())?;
            let direct = case_dir.join("media").join(mid);
            if direct.is_file() {
                files.push(direct);
            } else {
                // Allow looking up by CaseMediaItem.id inside media/manifest.toml
                #[derive(Deserialize)]
                #[serde(rename_all = "camelCase")]
                struct MediaManifestLookup {
                    #[serde(default)]
                    items: Vec<MediaManifestItemLookup>,
                }
                #[derive(Deserialize)]
                #[serde(rename_all = "camelCase")]
                struct MediaManifestItemLookup {
                    id: String,
                    rel_path: String,
                }
                let manifest_path = case_dir.join("media").join("manifest.toml");
                let raw_bytes = read_vault_file_bytes(vault_root, &manifest_path)
                    .map_err(|e| format!("Failed reading media manifest: {e}"))?;
                let txt = String::from_utf8(raw_bytes)
                    .map_err(|e| format!("Invalid UTF-8 in media manifest: {e}"))?;
                let parsed: MediaManifestLookup = toml::from_str(&txt)
                    .map_err(|e| format!("Invalid media manifest TOML: {e}"))?;
                let matched = parsed
                    .items
                    .into_iter()
                    .find(|it| it.id == mid)
                    .ok_or_else(|| format!("Media item '{mid}' not found in case '{case_id}'"))?;
                let target = case_dir.join(&matched.rel_path);
                if !target.is_file() {
                    return Err(format!("Media file '{}' not found on disk", matched.rel_path));
                }
                files.push(target);
            }
        }
        other => return Err(format!("Unsupported encryption scope_kind '{other}'")),
    }
    Ok((scope_key, files))
}

pub fn enable_vault_encryption(
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
    platform_key_alias: Option<&str>,
    encrypt_backups_by_default: Option<bool>,
    auto_lock_minutes: Option<u32>,
) -> Result<VaultSecurityStatus, String> {
    enable_vault_encryption_in_root(
        &resolve_vault_root_dir(),
        passphrase,
        platform_key_b64,
        platform_key_alias,
        encrypt_backups_by_default,
        auto_lock_minutes,
    )
}

pub fn enable_vault_encryption_in_root(
    vault_root: &Path,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
    platform_key_alias: Option<&str>,
    encrypt_backups_by_default: Option<bool>,
    auto_lock_minutes: Option<u32>,
) -> Result<VaultSecurityStatus, String> {
    fs::create_dir_all(vault_root).map_err(|e| e.to_string())?;
    let mut manifest = load_security_manifest_in_root(vault_root);
    if manifest.vault_encrypted {
        return Err(
            "Vault encryption is already enabled; use ChangeVaultPassphrase to update credentials"
                .to_string(),
        );
    }

    let master_key = random_bytes::<32>()?;
    let (auth_mode, alias, platform_wrapped, passphrase_wrapped, check) = build_wrapped_slots(
        &master_key,
        passphrase,
        platform_key_b64,
        platform_key_alias,
        "vault",
    )?;

    manifest.version = 1;
    manifest.vault_encrypted = true;
    manifest.auth_mode = auth_mode;
    manifest.platform_key_alias = alias;
    manifest.platform_wrapped_key = platform_wrapped;
    manifest.passphrase_wrapped_key = passphrase_wrapped;
    manifest.key_check_token = Some(check);
    manifest.encrypt_backups_by_default = encrypt_backups_by_default.unwrap_or(true);
    if let Some(mins) = auto_lock_minutes {
        manifest.auto_lock_minutes = mins.clamp(0, 1440);
    }

    // Encrypt every sensitive plaintext file currently inside the vault, rolling back on error.
    let mut sealed_paths: Vec<PathBuf> = Vec::new();
    for path in collect_all_sensitive_vault_files(vault_root) {
        let res: Result<(), String> = (|| {
            let raw = fs::read(&path).map_err(|e| e.to_string())?;
            if is_encrypted_blob(&raw) {
                // Preserve any pre-existing selectively encrypted PENC1 item.
                return Ok(());
            }
            let sealed = seal_bytes_with_raw_key(&master_key, &raw, "vault")?;
            write_atomic(&path, &sealed)?;
            sealed_paths.push(path.clone());
            Ok(())
        })();
        if let Err(err) = res {
            let mut rollback_ok = true;
            for p in &sealed_paths {
                let rb_ok = fs::read(p)
                    .ok()
                    .filter(|b| is_encrypted_blob(b))
                    .and_then(|b| open_bytes(&b, Some(&master_key), None).ok())
                    .and_then(|pt| write_atomic(p, &pt).ok())
                    .is_some();
                if !rb_ok {
                    rollback_ok = false;
                }
            }
            if !rollback_ok {
                save_security_manifest_in_root(vault_root, &manifest)?;
                set_active_vault_key_in_root(vault_root, master_key);
                return Err(format!(
                    "Partial vault encryption occurred; vault manifest saved to preserve key access: {err}"
                ));
            }
            return Err(format!("Vault encryption aborted cleanly: {err}"));
        }
    }

    save_security_manifest_in_root(vault_root, &manifest)?;
    set_active_vault_key_in_root(vault_root, master_key);
    Ok(get_vault_security_status_in_root(vault_root))
}

pub fn unlock_vault(
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<VaultSecurityStatus, String> {
    unlock_vault_in_root(&resolve_vault_root_dir(), passphrase, platform_key_b64)
}

pub fn unlock_vault_in_root(
    vault_root: &Path,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<VaultSecurityStatus, String> {
    let manifest = load_security_manifest_in_root(vault_root);
    if !manifest.vault_encrypted {
        return Ok(get_vault_security_status_in_root(vault_root));
    }
    let mk = unwrap_vault_master_key(&manifest, passphrase, platform_key_b64)?;
    set_active_vault_key_in_root(vault_root, mk);
    Ok(get_vault_security_status_in_root(vault_root))
}

pub fn lock_vault() -> VaultSecurityStatus {
    lock_vault_in_root(&resolve_vault_root_dir())
}

pub fn lock_vault_in_root(vault_root: &Path) -> VaultSecurityStatus {
    let norm = normalize_vault_key(vault_root);
    let mut guard = VAULT_KEYRING.write().unwrap_or_else(|e| e.into_inner());
    if let Some(mut k) = guard.vault_keys.remove(&norm) {
        k.zeroize();
    }
    let keys_to_remove: Vec<(PathBuf, String)> = guard
        .item_keys
        .keys()
        .filter(|(root, _)| *root == norm)
        .cloned()
        .collect();
    for key_id in keys_to_remove {
        if let Some(mut ik) = guard.item_keys.remove(&key_id) {
            ik.zeroize();
        }
    }
    drop(guard);
    get_vault_security_status_in_root(vault_root)
}

pub fn disable_vault_encryption(
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<VaultSecurityStatus, String> {
    disable_vault_encryption_in_root(&resolve_vault_root_dir(), passphrase, platform_key_b64)
}

pub fn disable_vault_encryption_in_root(
    vault_root: &Path,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<VaultSecurityStatus, String> {
    let mut manifest = load_security_manifest_in_root(vault_root);
    if !manifest.vault_encrypted {
        return Ok(get_vault_security_status_in_root(vault_root));
    }

    let mk = match get_active_vault_key_in_root(vault_root) {
        Some(active) => {
            if passphrase.is_some() || platform_key_b64.is_some() {
                unwrap_vault_master_key(&manifest, passphrase, platform_key_b64)?
            } else {
                active
            }
        }
        None => unwrap_vault_master_key(&manifest, passphrase, platform_key_b64)?,
    };

    // Pass 1: Verify every vault-encrypted file can be decrypted BEFORE mutating disk or manifest.
    let mut vault_owned_paths: Vec<PathBuf> = Vec::new();
    for path in collect_all_sensitive_vault_files(vault_root) {
        let rel = rel_path_in_vault(vault_root, &path).unwrap_or_default();
        if let Some(prot) = match_protected_item(&manifest, &rel)
            && prot.auth_mode != "vault_key"
        {
            // Keep independently encrypted selective items sealed with their own key.
            continue;
        }
        let raw = fs::read(&path).map_err(|e| {
            format!(
                "Failed reading '{rel}' while verifying vault decryption: {e}. Vault remains encrypted."
            )
        })?;
        if is_encrypted_blob(&raw) {
            let (header, _, _) = parse_penc1_header(&raw).map_err(|e| {
                format!("Invalid encrypted header in '{rel}': {e}. Vault remains encrypted.")
            })?;
            let is_vault_owned = header.aad_context == "vault"
                || match_protected_item(&manifest, &rel)
                    .is_some_and(|p| p.auth_mode == "vault_key");
            if is_vault_owned {
                let _plain = open_bytes(&raw, Some(&mk), None).map_err(|e| {
                    format!(
                        "Failed verifying decryption of '{rel}': {e}. Vault remains encrypted so no data is lost."
                    )
                })?;
                vault_owned_paths.push(path);
            }
        }
    }

    // Pass 2: Atomically rewrite each verified encrypted file back to plaintext.
    for path in vault_owned_paths {
        let rel = rel_path_in_vault(vault_root, &path).unwrap_or_default();
        let raw = fs::read(&path)
            .map_err(|e| format!("Failed re-reading '{rel}' during decryption: {e}"))?;
        if is_encrypted_blob(&raw) {
            let plain = open_bytes(&raw, Some(&mk), None).map_err(|e| {
                format!("Failed decrypting '{rel}': {e}. Vault key preserved to prevent data loss.")
            })?;
            write_atomic(&path, &plain)?;
        }
    }

    manifest.vault_encrypted = false;
    manifest.auth_mode = default_auth_mode();
    manifest.platform_key_alias = None;
    manifest.platform_wrapped_key = None;
    manifest.passphrase_wrapped_key = None;
    manifest.key_check_token = None;
    // Remove item entries that relied purely on the vault key.
    manifest
        .protected_items
        .retain(|it| it.auth_mode != "vault_key");
    save_security_manifest_in_root(vault_root, &manifest)?;

    let norm = normalize_vault_key(vault_root);
    let mut guard = VAULT_KEYRING.write().unwrap_or_else(|e| e.into_inner());
    if let Some(mut k) = guard.vault_keys.remove(&norm) {
        k.zeroize();
    }
    drop(guard);

    Ok(get_vault_security_status_in_root(vault_root))
}

#[allow(clippy::too_many_arguments)]
pub fn change_vault_passphrase_in_root(
    vault_root: &Path,
    current_passphrase: Option<&str>,
    current_platform_key_b64: Option<&str>,
    new_passphrase: Option<&str>,
    new_platform_key_b64: Option<&str>,
    new_platform_key_alias: Option<&str>,
    clear_passphrase: bool,
    clear_platform_lock: bool,
    auto_lock_minutes: Option<u32>,
    encrypt_backups_by_default: Option<bool>,
) -> Result<VaultSecurityStatus, String> {
    let mut manifest = load_security_manifest_in_root(vault_root);
    if !manifest.vault_encrypted {
        return Err("Vault encryption is not currently enabled".to_string());
    }

    let mk = if current_passphrase.is_some() || current_platform_key_b64.is_some() {
        unwrap_vault_master_key(&manifest, current_passphrase, current_platform_key_b64)?
    } else if let Some(active) = get_active_vault_key_in_root(vault_root) {
        active
    } else {
        return Err("Unlock the vault or supply current credentials first".to_string());
    };

    if clear_passphrase {
        manifest.passphrase_wrapped_key = None;
    } else if let Some(pass) = new_passphrase.filter(|s| !s.is_empty()) {
        manifest.passphrase_wrapped_key = Some(seal_envelope_with_passphrase(
            pass,
            mk.as_ref(),
            "vault:passphrase_wrap",
        )?);
    }

    if clear_platform_lock {
        manifest.platform_wrapped_key = None;
        manifest.platform_key_alias = None;
    } else if let Some(pk_b64) = new_platform_key_b64.map(str::trim).filter(|s| !s.is_empty()) {
        let pk = decode_platform_key_b64(pk_b64)?;
        manifest.platform_wrapped_key = Some(seal_envelope_with_raw_key(
            &pk,
            mk.as_ref(),
            "vault:platform_wrap",
        )?);
        let alias = new_platform_key_alias
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string)
            .or_else(|| manifest.platform_key_alias.clone())
            .unwrap_or_else(|| "parabola_vault_screenlock".to_string());
        manifest.platform_key_alias = Some(alias);
    }

    if manifest.platform_wrapped_key.is_none() && manifest.passphrase_wrapped_key.is_none() {
        return Err(
            "Vault must keep at least one unlock method; use Disable Vault Encryption instead"
                .to_string(),
        );
    }

    manifest.auth_mode = match (
        manifest.platform_wrapped_key.is_some(),
        manifest.passphrase_wrapped_key.is_some(),
    ) {
        (true, true) => "platform_and_passphrase",
        (true, false) => "platform_lock",
        (false, true) => "passphrase",
        (false, false) => "none",
    }
    .to_string();

    if manifest.key_check_token.is_none() {
        manifest.key_check_token = Some(seal_envelope_with_raw_key(
            &mk,
            KEY_CHECK_PLAINTEXT,
            "vault:key_check",
        )?);
    }

    if let Some(mins) = auto_lock_minutes {
        manifest.auto_lock_minutes = mins.clamp(0, 1440);
    }
    if let Some(enc_bkp) = encrypt_backups_by_default {
        manifest.encrypt_backups_by_default = enc_bkp;
    }

    save_security_manifest_in_root(vault_root, &manifest)?;
    set_active_vault_key_in_root(vault_root, mk);
    Ok(get_vault_security_status_in_root(vault_root))
}

#[allow(clippy::too_many_arguments)]
pub fn encrypt_vault_item(
    scope_kind: &str,
    case_id: &str,
    item_id: Option<&str>,
    use_vault_key: bool,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
    platform_key_alias: Option<&str>,
    label_hint: Option<&str>,
) -> Result<VaultSecurityStatus, String> {
    encrypt_vault_item_in_root(
        &resolve_vault_root_dir(),
        scope_kind,
        case_id,
        item_id,
        use_vault_key,
        passphrase,
        platform_key_b64,
        platform_key_alias,
        label_hint,
    )
}

#[allow(clippy::too_many_arguments)]
pub fn encrypt_vault_item_in_root(
    vault_root: &Path,
    scope_kind: &str,
    case_id: &str,
    item_id: Option<&str>,
    use_vault_key: bool,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
    platform_key_alias: Option<&str>,
    label_hint: Option<&str>,
) -> Result<VaultSecurityStatus, String> {
    let mut manifest = load_security_manifest_in_root(vault_root);
    let (scope_key, files) = scope_files_in_vault(vault_root, scope_kind, case_id, item_id)?;

    let (auth_mode, item_key, entry) = if use_vault_key {
        let mk = get_active_vault_key_in_root(vault_root)
            .ok_or_else(|| "Vault master key is unavailable (unlock or enable vault encryption first)".to_string())?;
        let entry = ProtectedItemEntry {
            scope_key: scope_key.clone(),
            scope_kind: scope_kind.to_string(),
            case_id: case_id.to_string(),
            item_id: item_id.map(str::to_string),
            auth_mode: "vault_key".to_string(),
            platform_key_alias: manifest.platform_key_alias.clone(),
            platform_wrapped_key: None,
            custom_wrapped_key: None,
            key_check_token: None,
            label_hint: label_hint.map(str::to_string),
            created_utc: chrono::Utc::now().to_rfc3339(),
        };
        ("vault_key".to_string(), mk, entry)
    } else {
        let item_key = random_bytes::<32>()?;
        let (raw_mode, alias, plat_wrap, pass_wrap, check) = build_wrapped_slots(
            &item_key,
            passphrase,
            platform_key_b64,
            platform_key_alias,
            &scope_key,
        )?;
        let item_mode = match (plat_wrap.is_some(), pass_wrap.is_some()) {
            (true, true) => "platform_and_passphrase",
            (true, false) => "platform_lock",
            _ => {
                let _ = raw_mode;
                "custom_passphrase"
            }
        };
        let entry = ProtectedItemEntry {
            scope_key: scope_key.clone(),
            scope_kind: scope_kind.to_string(),
            case_id: case_id.to_string(),
            item_id: item_id.map(str::to_string),
            auth_mode: item_mode.to_string(),
            platform_key_alias: alias,
            platform_wrapped_key: plat_wrap,
            custom_wrapped_key: pass_wrap,
            key_check_token: Some(check),
            label_hint: label_hint.map(str::to_string),
            created_utc: chrono::Utc::now().to_rfc3339(),
        };
        (item_mode.to_string(), item_key, entry)
    };

    for path in files {
        let plain = Zeroizing::new(
            read_vault_file_bytes(vault_root, &path)
                .map_err(|e| format!("Cannot re-seal '{}': {e}", path.display()))?,
        );
        let aad = format!("item:{scope_key}");
        let sealed = seal_bytes_with_raw_key(&item_key, &plain, &aad)?;
        write_atomic(&path, &sealed)?;
    }

    manifest.protected_items.retain(|it| it.scope_key != scope_key);
    manifest.protected_items.push(entry);
    save_security_manifest_in_root(vault_root, &manifest)?;
    if auth_mode != "vault_key" {
        set_active_item_key_in_root(vault_root, &scope_key, item_key);
    }
    Ok(get_vault_security_status_in_root(vault_root))
}

fn unwrap_item_key(
    vault_root: &Path,
    manifest: &VaultSecurityManifest,
    entry: &ProtectedItemEntry,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<Zeroizing<[u8; 32]>, String> {
    if entry.auth_mode == "vault_key" {
        return get_active_vault_key_in_root(vault_root)
            .ok_or_else(|| "Main vault is locked".to_string());
    }
    if let Some(p_b64) = platform_key_b64.filter(|s| !s.trim().is_empty())
        && let Some(wrapped) = entry.platform_wrapped_key.as_ref()
    {
        if let Ok(pk) = decode_platform_key_b64(p_b64)
            && let Ok(raw) = open_envelope(wrapped, Some(&pk), None)
            && let Ok(ik) = verify_wrapped_master_key(&raw, entry.key_check_token.as_ref())
        {
            return Ok(ik);
        }
    }
    if let Some(pass) = passphrase.filter(|s| !s.is_empty())
        && let Some(wrapped) = entry.custom_wrapped_key.as_ref()
    {
        let raw = open_passphrase_envelope_compat(wrapped, pass)?;
        return verify_wrapped_master_key(&raw, entry.key_check_token.as_ref());
    }
    if let Some(active) = get_active_item_key_in_root(vault_root, &entry.scope_key) {
        return Ok(active);
    }
    let _ = manifest;
    Err(format!("Unlock required for protected item '{}'", entry.scope_key))
}

pub fn unlock_vault_item(
    scope_kind: &str,
    case_id: &str,
    item_id: Option<&str>,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<VaultSecurityStatus, String> {
    unlock_vault_item_in_root(
        &resolve_vault_root_dir(),
        scope_kind,
        case_id,
        item_id,
        passphrase,
        platform_key_b64,
    )
}

pub fn unlock_vault_item_in_root(
    vault_root: &Path,
    scope_kind: &str,
    case_id: &str,
    item_id: Option<&str>,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<VaultSecurityStatus, String> {
    let manifest = load_security_manifest_in_root(vault_root);
    let scope_key = make_scope_key(scope_kind, case_id, item_id);
    let entry = manifest
        .protected_items
        .iter()
        .find(|p| p.scope_key == scope_key)
        .ok_or_else(|| format!("No item protection found for '{scope_key}'"))?;
    let ik = unwrap_item_key(vault_root, &manifest, entry, passphrase, platform_key_b64)?;
    set_active_item_key_in_root(vault_root, &scope_key, ik);
    Ok(get_vault_security_status_in_root(vault_root))
}

pub fn lock_vault_item(
    scope_kind: &str,
    case_id: &str,
    item_id: Option<&str>,
) -> VaultSecurityStatus {
    lock_vault_item_in_root(&resolve_vault_root_dir(), scope_kind, case_id, item_id)
}

pub fn lock_vault_item_in_root(
    vault_root: &Path,
    scope_kind: &str,
    case_id: &str,
    item_id: Option<&str>,
) -> VaultSecurityStatus {
    let norm = normalize_vault_key(vault_root);
    let scope_key = make_scope_key(scope_kind, case_id, item_id);
    let mut guard = VAULT_KEYRING.write().unwrap_or_else(|e| e.into_inner());
    if let Some(mut ik) = guard.item_keys.remove(&(norm, scope_key)) {
        ik.zeroize();
    }
    drop(guard);
    get_vault_security_status_in_root(vault_root)
}

pub fn decrypt_vault_item(
    scope_kind: &str,
    case_id: &str,
    item_id: Option<&str>,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<VaultSecurityStatus, String> {
    decrypt_vault_item_in_root(
        &resolve_vault_root_dir(),
        scope_kind,
        case_id,
        item_id,
        passphrase,
        platform_key_b64,
    )
}

fn blob_item_scope_key(raw: &[u8]) -> Option<String> {
    let (hdr, _, _) = parse_penc1_header(raw).ok()?;
    hdr.aad_context.strip_prefix("item:").map(str::to_string)
}

pub fn decrypt_vault_item_in_root(
    vault_root: &Path,
    scope_kind: &str,
    case_id: &str,
    item_id: Option<&str>,
    passphrase: Option<&str>,
    platform_key_b64: Option<&str>,
) -> Result<VaultSecurityStatus, String> {
    let mut manifest = load_security_manifest_in_root(vault_root);
    let (mut scope_key, files) = scope_files_in_vault(vault_root, scope_kind, case_id, item_id)?;
    let mut entry = manifest
        .protected_items
        .iter()
        .find(|p| p.scope_key == scope_key)
        .cloned();
    if entry.is_none()
        && let Some(hdr_sk) = files
            .iter()
            .filter_map(|p| fs::read(p).ok())
            .find_map(|raw| blob_item_scope_key(&raw))
        && let Some(found) = manifest.protected_items.iter().find(|p| p.scope_key == hdr_sk)
    {
        scope_key = hdr_sk;
        entry = Some(found.clone());
    }

    let item_key = if let Some(ref e) = entry {
        unwrap_item_key(vault_root, &manifest, e, passphrase, platform_key_b64)?
    } else if let Some(vk) = get_active_vault_key_in_root(vault_root) {
        vk
    } else {
        return Err(format!("Protected item '{scope_key}' is not registered"));
    };

    let active_vk = get_active_vault_key_in_root(vault_root);
    let mut target_paths: Vec<PathBuf> = Vec::new();
    for path in files {
        let rel = rel_path_in_vault(vault_root, &path).unwrap_or_default();
        let raw = fs::read(&path).map_err(|e| e.to_string())?;
        let prot_sk = match_protected_item(&manifest, &rel)
            .map(|p| p.scope_key.clone())
            .or_else(|| blob_item_scope_key(&raw));
        if scope_kind == "case" && prot_sk.as_deref().is_some_and(|sk| sk != scope_key) {
            // Preserve independently encrypted notes/charts/ZR/media items inside the case.
            continue;
        }
        if is_encrypted_blob(&raw) {
            let _ = open_bytes(&raw, Some(&item_key), passphrase)?;
        }
        target_paths.push(path);
    }

    for path in target_paths {
        let raw = fs::read(&path).map_err(|e| e.to_string())?;
        let plain = if is_encrypted_blob(&raw) {
            open_bytes(&raw, Some(&item_key), passphrase)?
        } else {
            Zeroizing::new(raw)
        };
        if manifest.vault_encrypted {
            let vk = active_vk.as_ref().ok_or_else(|| {
                "Vault must be unlocked to re-seal item under main vault key".to_string()
            })?;
            let sealed = seal_bytes_with_raw_key(vk, &plain, "vault")?;
            write_atomic(&path, &sealed)?;
        } else {
            write_atomic(&path, &plain)?;
        }
    }

    manifest.protected_items.retain(|it| it.scope_key != scope_key);
    save_security_manifest_in_root(vault_root, &manifest)?;
    let _ = lock_vault_item_in_root(vault_root, scope_kind, case_id, item_id);
    if scope_key != make_scope_key(scope_kind, case_id, item_id) {
        let norm = normalize_vault_key(vault_root);
        let mut guard = VAULT_KEYRING.write().unwrap_or_else(|e| e.into_inner());
        if let Some(mut ik) = guard.item_keys.remove(&(norm, scope_key)) {
            ik.zeroize();
        }
    }
    Ok(get_vault_security_status_in_root(vault_root))
}

pub fn read_vault_file_bytes(vault_root: &Path, abs_path: &Path) -> Result<Vec<u8>, VaultIoError> {
    let raw = fs::read(abs_path).map_err(|e| VaultIoError::Io(e.to_string()))?;
    if !is_encrypted_blob(&raw) {
        return Ok(raw);
    }

    let manifest = load_security_manifest_in_root(vault_root);
    let rel = rel_path_in_vault(vault_root, abs_path).unwrap_or_default();
    let header_scope = blob_item_scope_key(&raw);

    if let Some(entry) = match_protected_item(&manifest, &rel).or_else(|| {
        header_scope
            .as_deref()
            .and_then(|sk| manifest.protected_items.iter().find(|p| p.scope_key == sk))
    }) {
        if entry.auth_mode == "vault_key" {
            if let Some(vk) = get_active_vault_key_in_root(vault_root)
                && let Ok(pt) = open_bytes(&raw, Some(&vk), None)
            {
                return Ok(pt.to_vec());
            }
            if let Some(ik) = get_active_item_key_in_root(vault_root, &entry.scope_key)
                && let Ok(pt) = open_bytes(&raw, Some(&ik), None)
            {
                return Ok(pt.to_vec());
            }
            return Err(VaultIoError::Locked {
                scope_key: entry.scope_key.clone(),
                auth_mode: entry.auth_mode.clone(),
                platform_key_alias: entry.platform_key_alias.clone(),
            });
        }
        if let Some(ik) = get_active_item_key_in_root(vault_root, &entry.scope_key)
            && let Ok(pt) = open_bytes(&raw, Some(&ik), None)
        {
            return Ok(pt.to_vec());
        }
        return Err(VaultIoError::Locked {
            scope_key: entry.scope_key.clone(),
            auth_mode: entry.auth_mode.clone(),
            platform_key_alias: entry.platform_key_alias.clone(),
        });
    }

    if let Some(ref sk) = header_scope
        && let Some(ik) = get_active_item_key_in_root(vault_root, sk)
        && let Ok(pt) = open_bytes(&raw, Some(&ik), None)
    {
        return Ok(pt.to_vec());
    }

    if let Some(vk) = get_active_vault_key_in_root(vault_root)
        && let Ok(pt) = open_bytes(&raw, Some(&vk), None)
    {
        return Ok(pt.to_vec());
    }

    Err(VaultIoError::Locked {
        scope_key: header_scope.unwrap_or_else(|| "vault".to_string()),
        auth_mode: manifest.auth_mode,
        platform_key_alias: manifest.platform_key_alias,
    })
}

pub fn write_vault_file_bytes(
    vault_root: &Path,
    abs_path: &Path,
    plaintext: &[u8],
) -> Result<(), String> {
    if is_encrypted_blob(plaintext) {
        return write_atomic(abs_path, plaintext);
    }
    let manifest = load_security_manifest_in_root(vault_root);
    let rel = rel_path_in_vault(vault_root, abs_path).unwrap_or_default();
    let header_entry = if match_protected_item(&manifest, &rel).is_none() && abs_path.is_file() {
        fs::read(abs_path).ok().and_then(|raw| {
            let sk = blob_item_scope_key(&raw)?;
            manifest
                .protected_items
                .iter()
                .find(|p| p.scope_key == sk)
                .cloned()
        })
    } else {
        None
    };

    if let Some(entry) = match_protected_item(&manifest, &rel).or(header_entry.as_ref()) {
        let key = if entry.auth_mode == "vault_key" {
            get_active_vault_key_in_root(vault_root)
                .ok_or_else(|| "Vault is locked; unlock before modifying protected item".to_string())?
        } else {
            get_active_item_key_in_root(vault_root, &entry.scope_key)
                .ok_or_else(|| format!("Protected item '{}' is locked; unlock before modifying", entry.scope_key))?
        };
        let sealed = seal_bytes_with_raw_key(&key, plaintext, &format!("item:{}", entry.scope_key))?;
        return write_atomic(abs_path, &sealed);
    }

    if manifest.vault_encrypted && is_vault_sensitive_rel_path(&rel) {
        let vk = get_active_vault_key_in_root(vault_root)
            .ok_or_else(|| "Vault is locked; unlock before modifying vault files".to_string())?;
        let sealed = seal_bytes_with_raw_key(&vk, plaintext, "vault")?;
        return write_atomic(abs_path, &sealed);
    }

    write_atomic(abs_path, plaintext)
}

pub(crate) fn read_vault_toml<T: serde::de::DeserializeOwned>(
    vault_root: &Path,
    abs_path: &Path,
) -> Result<T, VaultIoError> {
    let bytes = read_vault_file_bytes(vault_root, abs_path)?;
    let raw = String::from_utf8(bytes).map_err(|e| VaultIoError::Io(e.to_string()))?;
    toml::from_str(&raw).map_err(|e| VaultIoError::Io(e.to_string()))
}

#[allow(dead_code)]
pub(crate) fn write_vault_toml<T: serde::Serialize>(
    vault_root: &Path,
    abs_path: &Path,
    val: &T,
) -> Result<(), String> {
    let txt = toml::to_string_pretty(val).map_err(|e| e.to_string())?;
    write_vault_file_bytes(vault_root, abs_path, txt.as_bytes())
}

fn entry_lock_state(
    vault_root: &Path,
    manifest: &VaultSecurityManifest,
    entry: &ProtectedItemEntry,
) -> (bool, bool) {
    let norm = normalize_vault_key(vault_root);
    let guard = VAULT_KEYRING.read().unwrap_or_else(|e| e.into_inner());
    let unlocked = match entry.auth_mode.as_str() {
        "vault_key" => {
            !manifest.vault_encrypted
                || guard.vault_keys.contains_key(&norm)
                || guard.item_keys.contains_key(&(norm, entry.scope_key.clone()))
        }
        _ => guard.item_keys.contains_key(&(norm, entry.scope_key.clone())),
    };
    (true, !unlocked)
}

pub fn is_item_locked_in_root(
    vault_root: &Path,
    scope_kind: &str,
    case_id: &str,
    item_id: Option<&str>,
) -> (bool, bool) {
    let manifest = load_security_manifest_in_root(vault_root);
    let sk = make_scope_key(scope_kind, case_id, item_id);
    if let Some(entry) = manifest.protected_items.iter().find(|p| p.scope_key == sk) {
        return entry_lock_state(vault_root, &manifest, entry);
    }
    if scope_kind != "case" {
        let case_sk = make_scope_key("case", case_id, None);
        if let Some(entry) = manifest.protected_items.iter().find(|p| p.scope_key == case_sk) {
            return entry_lock_state(vault_root, &manifest, entry);
        }
    }
    if manifest.vault_encrypted {
        let unlocked = get_active_vault_key_in_root(vault_root).is_some();
        return (true, !unlocked);
    }
    (false, false)
}

/// Resolves the vault root directory from a `cases` directory path (`<vault_root>/cases`).
pub fn vault_root_from_cases_dir(cases_root: &Path) -> PathBuf {
    cases_root
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .map(Path::to_path_buf)
        .unwrap_or_else(|| cases_root.to_path_buf())
}

pub fn unlocked_protected_case_ids(vault_root: &Path) -> BTreeSet<String> {
    let mut set = BTreeSet::new();
    let status = get_vault_security_status_in_root(vault_root);
    for it in status.protected_items {
        if it.scope_kind == "case" && !it.unlocked {
            set.insert(it.case_id);
        }
    }
    set
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_vault_dir(tag: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("parabola_crypto_{tag}_{nanos}"));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(dir.join("cases")).unwrap();
        dir
    }

    #[test]
    fn penc1_passphrase_roundtrip_and_tamper_rejection() {
        let msg = b"Sensitive astrological birth data & session notes";
        let blob = seal_bytes_with_passphrase_params("SecretPass!42", msg, "test:unit", 1024, 1, 1)
            .expect("seal succeeds");
        assert!(is_encrypted_blob(&blob));
        let opened = open_bytes(&blob, None, Some("SecretPass!42")).expect("open succeeds");
        assert_eq!(opened.as_slice(), msg);

        assert!(open_bytes(&blob, None, Some("WrongPass!")).is_err());

        let mut tampered = blob.clone();
        let last = tampered.len() - 1;
        tampered[last] ^= 0xFF;
        assert!(open_bytes(&tampered, None, Some("SecretPass!42")).is_err());
    }

    #[test]
    fn full_vault_encryption_lock_unlock_and_selective_case_chart_note_work() {
        let root = temp_vault_dir("full_selective");
        let case_dir = root.join("cases").join("alice_client");
        fs::create_dir_all(case_dir.join("charts")).unwrap();
        fs::create_dir_all(case_dir.join("notes")).unwrap();

        let case_toml = case_dir.join("case.toml");
        let chart_toml = case_dir.join("charts").join("natal.toml");
        let note_toml = case_dir.join("notes").join("session_1.toml");

        fs::write(&case_toml, b"id = \"alice_client\"\ntitle = \"Alice\"\n").unwrap();
        fs::write(&chart_toml, b"id = \"natal\"\nlabel = \"Alice Natal\"\n").unwrap();
        fs::write(&note_toml, b"id = \"session_1\"\ntitle = \"Private Note\"\ncontent = \"Top secret\"\n").unwrap();

        let platform_key = encode_base64_standard(&[0x5Au8; 32]);

        // 1. Encrypt single note alone with its own dedicated passphrase (vault itself still unencrypted)
        let st1 = encrypt_vault_item_in_root(
            &root,
            "note",
            "alice_client",
            Some("session_1"),
            false,
            Some("note-only-pass"),
            None,
            None,
            Some("Private Note"),
        )
        .expect("selective note encrypt succeeds");
        assert!(!st1.vault_encrypted);
        assert_eq!(st1.protected_items.len(), 1);
        assert!(is_encrypted_blob(&fs::read(&note_toml).unwrap()));
        assert!(!is_encrypted_blob(&fs::read(&chart_toml).unwrap()));

        // Lock item -> reading must return VaultIoError::Locked
        let st_locked = lock_vault_item_in_root(&root, "note", "alice_client", Some("session_1"));
        assert!(!st_locked.protected_items[0].unlocked);
        assert!(matches!(
            read_vault_file_bytes(&root, &note_toml),
            Err(VaultIoError::Locked { .. })
        ));
        // Wrong pass rejected, right pass unlocks
        assert!(unlock_vault_item_in_root(&root, "note", "alice_client", Some("session_1"), Some("bad"), None).is_err());
        unlock_vault_item_in_root(&root, "note", "alice_client", Some("session_1"), Some("note-only-pass"), None).unwrap();
        let plain_note = read_vault_file_bytes(&root, &note_toml).unwrap();
        assert!(String::from_utf8_lossy(&plain_note).contains("Top secret"));

        // 2. Enable full-vault encryption with OS Screen Lock key + recovery passphrase
        let st2 = enable_vault_encryption_in_root(
            &root,
            Some("VaultMasterPass!99"),
            Some(&platform_key),
            Some("android_keystore_screenlock"),
            Some(true),
            Some(10),
        )
        .expect("full vault encryption succeeds");
        assert!(st2.vault_encrypted);
        assert!(st2.unlocked);
        assert_eq!(st2.auth_mode, "platform_and_passphrase");
        assert!(is_encrypted_blob(&fs::read(&case_toml).unwrap()));
        assert!(is_encrypted_blob(&fs::read(&chart_toml).unwrap()));

        // Lock whole vault -> chart_toml locked, unlock via platform key restores access
        let st3 = lock_vault_in_root(&root);
        assert!(!st3.unlocked);
        assert!(matches!(
            read_vault_file_bytes(&root, &chart_toml),
            Err(VaultIoError::Locked { .. })
        ));

        let st4 = unlock_vault_in_root(&root, None, Some(&platform_key)).expect("platform unlock works");
        assert!(st4.unlocked);
        let chart_bytes = read_vault_file_bytes(&root, &chart_toml).unwrap();
        assert!(String::from_utf8_lossy(&chart_bytes).contains("Alice Natal"));

        // Note with custom passphrase stays independently protected and decryptable via its own pass
        decrypt_vault_item_in_root(
            &root,
            "note",
            "alice_client",
            Some("session_1"),
            Some("note-only-pass"),
            None,
        )
        .unwrap();

        // Disable vault encryption -> decrypts vault files back to plaintext
        let st5 = disable_vault_encryption_in_root(&root, Some("VaultMasterPass!99"), None).unwrap();
        assert!(!st5.vault_encrypted);
        assert!(!is_encrypted_blob(&fs::read(&case_toml).unwrap()));
        assert!(!is_encrypted_blob(&fs::read(&note_toml).unwrap()));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn change_passphrase_preserves_and_clears_slots_safely() {
        let root = temp_vault_dir("change_slots");
        let plat_key = encode_base64_standard(&[0x44u8; 32]);
        let st1 = enable_vault_encryption_in_root(
            &root,
            Some("InitPass#1"),
            Some(&plat_key),
            Some("plat_alias"),
            Some(true),
            Some(15),
        )
        .unwrap();
        assert_eq!(st1.auth_mode, "platform_and_passphrase");

        // Changing passphrase alone MUST preserve the platform slot.
        let st2 = change_vault_passphrase_in_root(
            &root,
            None,
            None,
            Some("UpdatedPass#2"),
            None,
            None,
            false,
            false,
            Some(30),
            None,
        )
        .unwrap();
        assert!(st2.has_platform_unlock);
        assert!(st2.has_passphrase_unlock);
        assert_eq!(st2.auto_lock_minutes, 30);

        // Clearing platform lock leaves passphrase-only intact, and rejecting clearing both!
        let st3 = change_vault_passphrase_in_root(
            &root,
            None,
            None,
            None,
            None,
            None,
            false,
            true,
            None,
            None,
        )
        .unwrap();
        assert!(!st3.has_platform_unlock);
        assert!(st3.has_passphrase_unlock);
        assert_eq!(st3.auth_mode, "passphrase");

        assert!(
            change_vault_passphrase_in_root(
                &root,
                None,
                None,
                None,
                None,
                None,
                true,
                false,
                None,
                None,
            )
            .is_err()
        );

        lock_vault_in_root(&root);
        assert!(unlock_vault_in_root(&root, None, Some(&plat_key)).is_err());
        let st4 = unlock_vault_in_root(&root, Some("UpdatedPass#2"), None).unwrap();
        assert!(st4.unlocked);
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn disable_encryption_aborts_without_losing_key_on_corrupted_vault_file_and_handles_extra_json_files() {
        let root = temp_vault_dir("abort_disable");
        let inv_profile = root.join("investigator_profile.json");
        let lan_peers = root.join("lan_peers.json");
        let extra = root.join("ui_preferences.json");
        fs::write(&inv_profile, b"{\"displayName\":\"Ada\"}").unwrap();
        fs::write(&lan_peers, b"{\"deviceName\":\"workstation\"}").unwrap();
        fs::write(&extra, b"{\"theme\":\"midnight\"}").unwrap();

        enable_vault_encryption_in_root(&root, Some("StrongPass"), None, None, None, None).unwrap();
        assert!(is_encrypted_blob(&fs::read(&inv_profile).unwrap()));
        assert!(is_encrypted_blob(&fs::read(&lan_peers).unwrap()));
        assert!(is_encrypted_blob(&fs::read(&extra).unwrap()));

        // Corrupt a single byte in ui_preferences ciphertext -> disable MUST abort cleanly,
        // keeping vault_encrypted == true and leaving inv_profile & lan_peers encrypted and readable!
        let mut corrupted = fs::read(&extra).unwrap();
        let last = corrupted.len() - 1;
        corrupted[last] ^= 0x55;
        fs::write(&extra, &corrupted).unwrap();

        let err = disable_vault_encryption_in_root(&root, Some("StrongPass"), None).unwrap_err();
        assert!(err.contains("Vault remains encrypted"));
        let st = get_vault_security_status_in_root(&root);
        assert!(st.vault_encrypted);
        assert!(st.unlocked);
        assert!(is_encrypted_blob(&fs::read(&inv_profile).unwrap()));
        assert!(read_vault_file_bytes(&root, &inv_profile).unwrap().starts_with(b"{\"displayName\""));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn open_bytes_rejects_oversized_argon2_and_header_params() {
        let header = EncryptedHeader {
            format: ENVELOPE_FORMAT.to_string(),
            cipher: "xchacha20poly1305".to_string(),
            kdf: "argon2id-v19".to_string(),
            salt_b64: Some(encode_base64_standard(&[0x11u8; 16])),
            argon2_m_kib: MAX_ARGON2_M_KIB + 1,
            argon2_t_cost: 2,
            argon2_p_cost: 1,
            nonce_b64: encode_base64_standard(&[0x22u8; 24]),
            aad_context: "vault".to_string(),
        };
        let header_json = serde_json::to_vec(&header).unwrap();
        let mut blob = Vec::new();
        blob.extend_from_slice(VAULT_ENC_MAGIC);
        blob.extend_from_slice(&(header_json.len() as u32).to_le_bytes());
        blob.extend_from_slice(&header_json);
        blob.extend_from_slice(&[0u8; 32]);
        let err = open_bytes(&blob, None, Some("Pass123")).unwrap_err();
        assert!(err.contains("outside allowed bounds"));

        let mut big_hdr = Vec::new();
        big_hdr.extend_from_slice(VAULT_ENC_MAGIC);
        big_hdr.extend_from_slice(&((MAX_PENC1_HEADER_BYTES as u32) + 1).to_le_bytes());
        assert!(open_bytes(&big_hdr, Some(&[0x11u8; 32]), None).is_err());
    }

    #[test]
    fn passphrase_trailing_space_roundtrip_and_trimmed_compat() {
        let root = temp_vault_dir("pass_spaces");
        enable_vault_encryption_in_root(&root, Some("pass with space "), None, None, None, None)
            .unwrap();
        lock_vault_in_root(&root);
        // Exact passphrase with trailing space works; without it fails
        assert!(unlock_vault_in_root(&root, Some("pass with space"), None).is_err());
        assert!(unlock_vault_in_root(&root, Some("pass with space "), None).is_ok());
        // Legacy trimmed-secret envelope still opens when user enters trimmed input
        let mk = random_bytes::<32>().unwrap();
        let legacy_wrapped = seal_envelope_with_passphrase("trimmed", mk.as_ref(), "compat").unwrap();
        assert_eq!(
            open_passphrase_envelope_compat(&legacy_wrapped, " trimmed ").unwrap().as_slice(),
            mk.as_slice()
        );
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn protected_item_header_aad_fallback_for_media_and_moved_files() {
        let root = temp_vault_dir("item_aad_fallback");
        let media_dir = root.join("cases").join("c1").join("media");
        fs::create_dir_all(&media_dir).unwrap();
        let manifest_path = media_dir.join("manifest.toml");
        let img_path = media_dir.join("media_1_evidence.png");
        fs::write(
            &manifest_path,
            b"[[items]]\nid = \"media_1\"\nfilename = \"evidence.png\"\nrelPath = \"media/media_1_evidence.png\"\nabsPath = \"\"\nmediaKind = \"image\"\ncaption = \"\"\nsizeBytes = 4\naddedUtc = \"\"\n",
        )
        .unwrap();
        fs::write(&img_path, b"PNG!").unwrap();

        // Protect media item by ID ("media_1"), even though filename on disk is media_1_evidence.png
        encrypt_vault_item_in_root(
            &root,
            "media",
            "c1",
            Some("media_1"),
            false,
            Some("MediaPass!"),
            None,
            None,
            Some("evidence.png"),
        )
        .unwrap();
        assert!(is_encrypted_blob(&fs::read(&img_path).unwrap()));

        // Moving to trash/ or another folder still unlocks & reads via header AAD fallback
        let trash_copy = root.join("trash").join("t1").join("evidence.png");
        fs::create_dir_all(trash_copy.parent().unwrap()).unwrap();
        fs::copy(&img_path, &trash_copy).unwrap();

        lock_vault_item_in_root(&root, "media", "c1", Some("media_1"));
        assert!(read_vault_file_bytes(&root, &img_path).is_err());
        assert!(read_vault_file_bytes(&root, &trash_copy).is_err());

        unlock_vault_item_in_root(&root, "media", "c1", Some("media_1"), Some("MediaPass!"), None)
            .unwrap();
        assert_eq!(read_vault_file_bytes(&root, &img_path).unwrap(), b"PNG!");
        assert_eq!(read_vault_file_bytes(&root, &trash_copy).unwrap(), b"PNG!");

        // Decrypt by filename also resolves the effective item scope_key via header AAD
        decrypt_vault_item_in_root(
            &root,
            "media",
            "c1",
            Some("media_1_evidence.png"),
            Some("MediaPass!"),
            None,
        )
        .unwrap();
        assert_eq!(fs::read(&img_path).unwrap(), b"PNG!");
        assert!(load_security_manifest_in_root(&root).protected_items.is_empty());

        let _ = fs::remove_dir_all(&root);
    }
}
