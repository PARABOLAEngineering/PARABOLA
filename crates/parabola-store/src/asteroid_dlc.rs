//! The full Minor Planet Center catalogue (about 1.6 million asteroids) as optional
//! downloadable content. The app downloads the pinned shards into `staging_dir()`;
//! `install_from_staging` verifies every SHA-256, unpacks, and mounts the result.
//! Source checkouts and debug builds find `core/LaminarOne/ephe/mpcorb.bin` directly.

use std::fs::{self, File};
use std::io::{BufReader, Read, Write};
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

/// Published by `scripts/publish_mpcorb_release.sh`; pin a new catalogue by updating all three.
pub const MANIFEST_URL: &str = "https://github.com/PARABOLAEngineering/PARABOLA/releases/download/asteroids-mpcorb-20261209/mpcorb.parts.json";
pub const MANIFEST_SHA256: &str = "86b0a2374f6435c8e82a54aae7824f3d3f59f70364386fb8f3439b1a305ff08b";
pub const DOWNLOAD_BYTES: u64 = 58_656_905;
const MANIFEST_NAME: &str = "mpcorb.parts.json";

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct AsteroidCatalogStatus {
    pub installed: bool,
    pub objects: usize,
    pub numbered: u32,
    /// YYYYMMDD the catalogue was compiled.
    pub build_date: u32,
    pub path: Option<String>,
    /// True when the catalogue is a download that can be removed (not bundled).
    pub removable: bool,
    pub manifest_url: String,
    pub download_bytes: u64,
    pub staging_dir: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Manifest {
    sha256: String,
    parts: Vec<Part>,
}

#[derive(Deserialize)]
struct Part {
    name: String,
    bytes: u64,
    sha256: String,
}

fn dlc_dir() -> PathBuf {
    laminar_one::mpcorb::default_dlc_dir()
}

pub fn staging_dir() -> PathBuf {
    dlc_dir().join("mpcorb-staging")
}

pub fn status() -> AsteroidCatalogStatus {
    let cat = laminar_one::mpcorb::catalog();
    let installed_path = dlc_dir().join("mpcorb.bin");
    AsteroidCatalogStatus {
        installed: cat.is_some(),
        objects: cat.as_ref().map_or(0, |c| c.len()),
        numbered: cat.as_ref().map_or(0, |c| c.numbered),
        build_date: cat.as_ref().map_or(0, |c| c.build_date),
        removable: cat.as_ref().is_some_and(|c| Path::new(&c.path) == installed_path),
        path: cat.map(|c| c.path.clone()),
        manifest_url: MANIFEST_URL.to_string(),
        download_bytes: DOWNLOAD_BYTES,
        staging_dir: staging_dir().display().to_string(),
    }
}

fn sha256_hex(mut r: impl Read) -> Result<String, String> {
    let mut h = Sha256::new();
    let mut buf = vec![0u8; 1 << 20];
    loop {
        let n = r.read(&mut buf).map_err(|e| e.to_string())?;
        if n == 0 {
            break;
        }
        h.update(&buf[..n]);
    }
    Ok(h.finalize().iter().map(|b| format!("{b:02x}")).collect())
}

/// Verifies the downloaded shards in `dir` against the pinned manifest, unpacks them
/// into the DLC directory and mounts the catalogue. `expected_manifest_sha` is
/// `MANIFEST_SHA256` in the app; tests pass the one they built.
pub fn install_from_dir(dir: &Path, expected_manifest_sha: &str) -> Result<AsteroidCatalogStatus, String> {
    let manifest_path = dir.join(MANIFEST_NAME);
    let manifest_bytes = fs::read(&manifest_path).map_err(|e| format!("{}: {e}", manifest_path.display()))?;
    if sha256_hex(&manifest_bytes[..])? != expected_manifest_sha {
        return Err("The downloaded asteroid manifest does not match the pinned checksum".into());
    }
    let m: Manifest = serde_json::from_slice(&manifest_bytes).map_err(|e| e.to_string())?;
    let mut whole = Sha256::new();
    for p in &m.parts {
        if p.name.contains(['/', '\\']) || p.name.starts_with('.') {
            return Err(format!("Unsafe part name '{}'", p.name));
        }
        let path = dir.join(&p.name);
        let len = fs::metadata(&path).map_err(|e| format!("Missing part {}: {e}", p.name))?.len();
        if len != p.bytes {
            return Err(format!("Part {} is {len} bytes, expected {}", p.name, p.bytes));
        }
        let bytes = fs::read(&path).map_err(|e| e.to_string())?;
        if sha256_hex(&bytes[..])? != p.sha256 {
            return Err(format!("Part {} failed its checksum; download it again", p.name));
        }
        whole.update(&bytes);
    }
    let whole_hex: String = whole.finalize().iter().map(|b| format!("{b:02x}")).collect();
    if whole_hex != m.sha256 {
        return Err("The reassembled catalogue failed its checksum".into());
    }

    let out_dir = dlc_dir();
    fs::create_dir_all(&out_dir).map_err(|e| e.to_string())?;
    let tmp = out_dir.join("mpcorb.bin.tmp");
    {
        let mut chain: Box<dyn Read> = Box::new(std::io::empty());
        for p in &m.parts {
            let f = File::open(dir.join(&p.name)).map_err(|e| e.to_string())?;
            chain = Box::new(chain.chain(BufReader::new(f)));
        }
        let mut gz = flate2::read::GzDecoder::new(chain);
        let mut out = File::create(&tmp).map_err(|e| e.to_string())?;
        std::io::copy(&mut gz, &mut out).map_err(|e| format!("Unpacking the catalogue failed: {e}"))?;
        out.flush().map_err(|e| e.to_string())?;
    }
    // Refuse anything that is not a well-formed catalogue before it replaces the old one.
    laminar_one::mpcorb::MpcorbCatalog::open(&tmp).map_err(|e| {
        let _ = fs::remove_file(&tmp);
        e
    })?;
    let dest = out_dir.join("mpcorb.bin");
    laminar_one::mpcorb::unmount();
    fs::rename(&tmp, &dest).map_err(|e| e.to_string())?;
    laminar_one::mpcorb::mount(&dest)?;
    if dir == staging_dir() {
        let _ = fs::remove_dir_all(dir);
    }
    Ok(status())
}

pub fn install_from_staging() -> Result<AsteroidCatalogStatus, String> {
    install_from_dir(&staging_dir(), MANIFEST_SHA256)
}

/// Deletes a downloaded catalogue; a bundled one cannot be removed.
pub fn remove() -> Result<AsteroidCatalogStatus, String> {
    let s = status();
    if s.installed && !s.removable {
        return Err("This build includes the asteroid catalogue; there is no download to remove".into());
    }
    laminar_one::mpcorb::unmount();
    let path = dlc_dir().join("mpcorb.bin");
    if path.exists() {
        fs::remove_file(&path).map_err(|e| e.to_string())?;
    }
    Ok(status())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Installs from the locally built shards (scripts/shard_ephemeris_blob.py), into a
    /// temporary DLC dir, and checks a corrupted part is refused.
    #[test]
    #[ignore]
    fn installs_verified_shards() {
        let shards = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../core/LaminarOne/ephe/shards_mpcorb");
        if !shards.join(MANIFEST_NAME).is_file() {
            return;
        }
        let tmp = std::env::temp_dir().join(format!("parabola_dlc_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        // SAFETY: test-only, set before any other thread reads it.
        unsafe { std::env::set_var("PARABOLA_DLC_DIR", &tmp) };
        let s = install_from_dir(&shards, MANIFEST_SHA256).unwrap();
        assert!(s.installed && s.removable && s.objects > 1_500_000);
        assert!(laminar_one::mpcorb::catalog().unwrap().search("Sedna", 5).iter().any(|o| o.label == "Sedna"));

        let bad = tmp.join("bad");
        fs::create_dir_all(&bad).unwrap();
        for e in fs::read_dir(&shards).unwrap().flatten() {
            fs::copy(e.path(), bad.join(e.file_name())).unwrap();
        }
        let first = bad.join("mpcorb.bin.gz.part-001");
        let mut b = fs::read(&first).unwrap();
        b[100] ^= 1;
        fs::write(&first, b).unwrap();
        assert!(install_from_dir(&bad, MANIFEST_SHA256).unwrap_err().contains("checksum"));

        let s = remove().unwrap();
        assert!(!s.installed);
        let _ = fs::remove_dir_all(&tmp);
    }
}
