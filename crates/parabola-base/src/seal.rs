//! Hardened sealing: the one place PARABOLA turns secrets into bytes at rest.
//!
//! Reusable by anything that stores private data (vault files, exports, sync
//! payloads, caches). Built on XChaCha20-Poly1305 and BLAKE3, both already
//! dependencies. What a sealed blob gives away to someone without the key:
//! that it is a PARABOLA blob, and its size rounded up to a padding bucket.
//! No names, ids, paths or contexts are stored in the clear.
//!
//! Format `PENC2`: `magic(6) | nonce(24) | ciphertext+tag`.
//! - The *domain* (what kind of thing this is) is bound as associated data
//!   but never stored, so a blob sealed for one purpose won't open as another.
//! - The plaintext is framed with a length and padded (Padmé), so file sizes
//!   don't reveal exact content lengths.
//! - [`seal_at`] / [`open_at`] additionally bind a *location* and a
//!   *generation* inside the ciphertext, so callers can refuse a blob that was
//!   moved, swapped or replayed from an older version.

use chacha20poly1305::{
    XChaCha20Poly1305, XNonce,
    aead::{Aead, KeyInit, Payload},
};
use zeroize::Zeroizing;

pub const MAGIC: &[u8; 6] = b"PENC2\0";
const NONCE_LEN: usize = 24;
const TAG_LEN: usize = 16;
const KDF_CONTEXT_PREFIX: &str = "PARABOLA 2026-12 seal v2";

pub fn is_sealed(blob: &[u8]) -> bool {
    blob.starts_with(MAGIC)
}

pub fn random_key() -> Result<Zeroizing<[u8; 32]>, String> {
    let mut k = Zeroizing::new([0u8; 32]);
    getrandom::getrandom(k.as_mut()).map_err(|e| format!("OS randomness unavailable: {e}"))?;
    Ok(k)
}

/// A key for one purpose, derived from a master key (BLAKE3 derive_key).
/// Different purposes give independent keys, so a leak or misuse of one
/// never exposes another.
pub fn derive_key(master: &[u8; 32], purpose: &str) -> Zeroizing<[u8; 32]> {
    let ctx = format!("{KDF_CONTEXT_PREFIX} {purpose}");
    Zeroizing::new(blake3::derive_key(&ctx, master))
}

/// Keyed MAC (BLAKE3 keyed mode) over `msg`, separated by `domain`.
pub fn mac(key: &[u8; 32], domain: &str, msg: &[u8]) -> [u8; 32] {
    let k = derive_key(key, &format!("mac {domain}"));
    *blake3::keyed_hash(&k, msg).as_bytes()
}

/// Constant-time MAC check (`blake3::Hash`'s `PartialEq` is documented constant-time).
pub fn verify_mac(key: &[u8; 32], domain: &str, msg: &[u8], tag: &[u8]) -> bool {
    let Ok(tag) = <[u8; 32]>::try_from(tag) else {
        return false;
    };
    blake3::Hash::from(mac(key, domain, msg)) == blake3::Hash::from(tag)
}

/// A short, non-secret name for a key (to pick an index file, say), from
/// which nothing about the key can be learned.
pub fn key_id(key: &[u8; 32]) -> String {
    blake3::Hash::from(*derive_key(key, "key id")).to_hex()[..16].to_string()
}

/// Padmé padding: leaks at most O(log log n) bits of the length.
fn padded_len(n: usize) -> usize {
    if n <= 256 {
        return 256;
    }
    let e = usize::BITS - 1 - n.leading_zeros(); // floor(log2 n)
    let s = u32::BITS - e.leading_zeros(); // floor(log2 e) + 1
    let mask = (1usize << (e - s)) - 1;
    (n + mask) & !mask
}

fn aad(domain: &str) -> Vec<u8> {
    let mut a = Vec::with_capacity(MAGIC.len() + 4 + domain.len());
    a.extend_from_slice(MAGIC);
    a.extend_from_slice(&(domain.len() as u32).to_le_bytes());
    a.extend_from_slice(domain.as_bytes());
    a
}

/// Seals `plaintext` for `domain`.
pub fn seal(key: &[u8; 32], domain: &str, plaintext: &[u8]) -> Result<Vec<u8>, String> {
    let len = u32::try_from(plaintext.len()).map_err(|_| "Payload too large to seal".to_string())?;
    let mut framed = Zeroizing::new(Vec::with_capacity(padded_len(plaintext.len() + 4)));
    framed.extend_from_slice(&len.to_le_bytes());
    framed.extend_from_slice(plaintext);
    let target = padded_len(framed.len());
    framed.resize(target, 0);

    let mut nonce = [0u8; NONCE_LEN];
    getrandom::getrandom(&mut nonce).map_err(|e| format!("OS randomness unavailable: {e}"))?;
    let ct = XChaCha20Poly1305::new(key.into())
        .encrypt(XNonce::from_slice(&nonce), Payload { msg: &framed, aad: &aad(domain) })
        .map_err(|_| "Encryption failure".to_string())?;
    let mut out = Vec::with_capacity(MAGIC.len() + NONCE_LEN + ct.len());
    out.extend_from_slice(MAGIC);
    out.extend_from_slice(&nonce);
    out.extend_from_slice(&ct);
    Ok(out)
}

/// Opens a blob sealed by [`seal`] for the same `domain`. Every failure
/// (wrong key, wrong domain, tampering, truncation) gives the same error.
pub fn open(key: &[u8; 32], domain: &str, blob: &[u8]) -> Result<Zeroizing<Vec<u8>>, String> {
    const ERR: &str = "Incorrect key/passphrase or corrupted encrypted data";
    if !is_sealed(blob) || blob.len() < MAGIC.len() + NONCE_LEN + TAG_LEN {
        return Err(ERR.to_string());
    }
    let (nonce, ct) = blob[MAGIC.len()..].split_at(NONCE_LEN);
    let mut framed = Zeroizing::new(
        XChaCha20Poly1305::new(key.into())
            .decrypt(XNonce::from_slice(nonce), Payload { msg: ct, aad: &aad(domain) })
            .map_err(|_| ERR.to_string())?,
    );
    let len = framed
        .get(..4)
        .map(|b| u32::from_le_bytes(b.try_into().unwrap()) as usize)
        .filter(|l| 4 + l <= framed.len())
        .ok_or_else(|| ERR.to_string())?;
    framed.truncate(4 + len);
    framed.drain(..4);
    Ok(framed)
}

/// What [`open_at`] found inside a location-bound blob.
pub struct Bound {
    pub location: String,
    pub generation: u64,
    pub data: Zeroizing<Vec<u8>>,
}

/// Seals `data` together with where it belongs and its version number.
pub fn seal_at(
    key: &[u8; 32],
    domain: &str,
    location: &str,
    generation: u64,
    data: &[u8],
) -> Result<Vec<u8>, String> {
    let mut rec = Zeroizing::new(Vec::with_capacity(12 + location.len() + data.len()));
    rec.extend_from_slice(&generation.to_le_bytes());
    rec.extend_from_slice(&(location.len() as u32).to_le_bytes());
    rec.extend_from_slice(location.as_bytes());
    rec.extend_from_slice(data);
    seal(key, domain, &rec)
}

pub fn open_at(key: &[u8; 32], domain: &str, blob: &[u8]) -> Result<Bound, String> {
    let rec = open(key, domain, blob)?;
    let bad = || "Corrupted encrypted record".to_string();
    let generation = u64::from_le_bytes(rec.get(..8).ok_or_else(bad)?.try_into().unwrap());
    let loc_len = u32::from_le_bytes(rec.get(8..12).ok_or_else(bad)?.try_into().unwrap()) as usize;
    let loc_end = 12usize.checked_add(loc_len).filter(|e| *e <= rec.len()).ok_or_else(bad)?;
    let location = String::from_utf8(rec[12..loc_end].to_vec()).map_err(|_| bad())?;
    Ok(Bound { location, generation, data: Zeroizing::new(rec[loc_end..].to_vec()) })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roundtrip_padding_and_domain_separation() {
        let k = random_key().unwrap();
        for n in [0usize, 1, 255, 256, 300, 4096, 70_000] {
            let pt = vec![7u8; n];
            let blob = seal(&k, "test", &pt).unwrap();
            assert_eq!(open(&k, "test", &blob).unwrap().as_slice(), pt.as_slice());
            // Size is a bucket, not the exact length.
            assert_eq!(blob.len(), MAGIC.len() + NONCE_LEN + TAG_LEN + padded_len(n + 4));
            assert!(open(&k, "other", &blob).is_err());
        }
        // Lengths in the same bucket are indistinguishable.
        assert_eq!(seal(&k, "t", b"a").unwrap().len(), seal(&k, "t", &[0u8; 200]).unwrap().len());
        let other = random_key().unwrap();
        assert!(open(&other, "test", &seal(&k, "test", b"x").unwrap()).is_err());
    }

    #[test]
    fn tamper_truncate_and_junk_fail_closed() {
        let k = random_key().unwrap();
        let blob = seal(&k, "d", b"secret").unwrap();
        for i in 0..blob.len() {
            let mut b = blob.clone();
            b[i] ^= 1;
            assert!(open(&k, "d", &b).is_err(), "bit flip at {i} accepted");
        }
        for cut in 0..blob.len() {
            assert!(open(&k, "d", &blob[..cut]).is_err());
        }
        assert!(open_at(&k, "d", b"PENC2\0junk").is_err());
    }

    #[test]
    fn bound_records_carry_location_and_generation() {
        let k = random_key().unwrap();
        let blob = seal_at(&k, "vault-file", "cases/a/notes/n.toml", 7, b"hi").unwrap();
        let b = open_at(&k, "vault-file", &blob).unwrap();
        assert_eq!((b.location.as_str(), b.generation, b.data.as_slice()), ("cases/a/notes/n.toml", 7, &b"hi"[..]));
        let m = mac(&k, "manifest", b"abc");
        assert!(verify_mac(&k, "manifest", b"abc", &m));
        assert!(!verify_mac(&k, "manifest", b"abd", &m));
        assert!(!verify_mac(&k, "other", b"abc", &m));
        assert_ne!(*derive_key(&k, "a"), *derive_key(&k, "b"));
        assert_eq!(key_id(&k).len(), 16);
    }
}
