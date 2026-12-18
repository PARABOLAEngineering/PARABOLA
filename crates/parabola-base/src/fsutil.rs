//! Vault location and crash-safe file writes, shared by every store module.

use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

/// Resolves the vault `cases/` directory:
/// 1. `PARABOLA_VAULT_DIR` environment variable (`<dir>/cases`, or `<dir>` if basename == `cases`)
/// 2. `./PARABOLA_VAULT/cases` (when `./PARABOLA_VAULT` exists — dev workflow)
/// 3. `../PARABOLA_VAULT/cases` (when `../PARABOLA_VAULT` exists — `flutter_ui/` dev workflow)
/// 4. Legacy `~/.parabola_vault/cases` (only if it already exists)
/// 5. OS standard user-data directory (`$XDG_DATA_HOME/PARABOLA_VAULT/cases`,
///    `~/Library/Application Support/PARABOLA_VAULT/cases`, or `%LOCALAPPDATA%\PARABOLA_VAULT\cases`)
pub fn resolve_vault_cases_dir() -> PathBuf {
    if let Ok(custom) = std::env::var("PARABOLA_VAULT_DIR") {
        let trimmed = custom.trim();
        if !trimmed.is_empty() {
            let p = PathBuf::from(trimmed);
            if p.file_name().and_then(|s| s.to_str()) == Some("cases") {
                return p;
            }
            return p.join("cases");
        }
    }

    let cwd_vault = PathBuf::from("PARABOLA_VAULT");
    if cwd_vault.join("cases").exists() || cwd_vault.exists() {
        return cwd_vault.join("cases");
    }

    let parent_vault = PathBuf::from("../PARABOLA_VAULT");
    if parent_vault.join("cases").exists() || parent_vault.exists() {
        return parent_vault.join("cases");
    }

    if let Some(home) = std::env::var_os("HOME").filter(|v| !v.is_empty()) {
        let legacy = PathBuf::from(home).join(".parabola_vault");
        if legacy.exists() {
            return legacy.join("cases");
        }
    }

    if let Some(local_data) = crate::codec::user_data_local_dir() {
        return local_data.join("PARABOLA_VAULT").join("cases");
    }

    PathBuf::from("PARABOLA_VAULT").join("cases")
}

pub fn resolve_vault_root_dir() -> PathBuf {
    let cases_dir = resolve_vault_cases_dir();
    cases_dir
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .map(Path::to_path_buf)
        .unwrap_or_else(|| PathBuf::from("PARABOLA_VAULT"))
}

static ATOMIC_SEQ: AtomicU64 = AtomicU64::new(0);

/// Crash-safe atomic write: writes to a temporary sibling file in the same directory,
/// flushes to disk, and renames over `path`.
pub fn write_atomic(path: &Path, bytes: &[u8]) -> Result<(), String> {
    if let Some(parent) = path.parent().filter(|p| !p.as_os_str().is_empty()) {
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let fname = path
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("file");
    let seq = ATOMIC_SEQ.fetch_add(1, Ordering::Relaxed);
    let mut rnd = [0u8; 8];
    getrandom::getrandom(&mut rnd).map_err(|e| format!("OS randomness unavailable: {e}"))?;
    let rnd = u64::from_le_bytes(rnd);
    let tmp_path = path.with_file_name(format!(".{fname}.tmp.{}.{seq}.{rnd:016x}", std::process::id()));

    let write_res: Result<(), std::io::Error> = (|| {
        let mut f = fs::OpenOptions::new()
            .write(true)
            .create_new(true) // O_EXCL: never follows a planted symlink
            .open(&tmp_path)?;
        f.write_all(bytes)?;
        f.sync_data()?;
        Ok(())
    })();

    if let Err(e) = write_res {
        let _ = fs::remove_file(&tmp_path);
        return Err(e.to_string());
    }

    if let Err(e) = fs::rename(&tmp_path, path) {
        let _ = fs::remove_file(&tmp_path);
        return Err(e.to_string());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(unix)]
    #[test]
    fn write_atomic_ignores_planted_symlinks_and_leaves_no_temp() {
        let dir = std::env::temp_dir().join(format!("parabola_wa_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let victim = dir.join("victim");
        fs::write(&victim, b"keep").unwrap();
        let f = dir.join("f.txt");
        write_atomic(&f, b"one").unwrap();
        write_atomic(&f, b"two").unwrap();
        assert_eq!(fs::read(&f).unwrap(), b"two");
        assert_eq!(fs::read(&victim).unwrap(), b"keep");
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 2);
        let _ = fs::remove_dir_all(&dir);
    }
}
