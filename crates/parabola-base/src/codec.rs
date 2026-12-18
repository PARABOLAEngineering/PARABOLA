//! Zero-dependency Base64 (RFC 4648 Standard & URL-safe) codecs and user
//! directory resolution helpers, replacing external `base64` and `dirs` crates.

use std::path::PathBuf;

const STD_ALPHABET: &[u8; 64] =
    b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
const URL_ALPHABET: &[u8; 64] =
    b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

const fn build_decode_lut(url_safe: bool) -> [i8; 256] {
    let mut lut = [-1i8; 256];
    let alphabet = if url_safe { URL_ALPHABET } else { STD_ALPHABET };
    let mut idx = 0usize;
    while idx < 64 {
        lut[alphabet[idx] as usize] = idx as i8;
        idx += 1;
    }
    lut
}

const STD_LUT: [i8; 256] = build_decode_lut(false);
const URL_LUT: [i8; 256] = build_decode_lut(true);

fn encode_base64_inner(input: &[u8], alphabet: &[u8; 64], pad: bool) -> String {
    if input.is_empty() {
        return String::new();
    }
    let out_len = if pad {
        input.len().div_ceil(3) * 4
    } else {
        (input.len() * 4).div_ceil(3)
    };
    let mut out = Vec::with_capacity(out_len);

    for chunk in input.chunks(3) {
        match chunk.len() {
            3 => {
                let n = ((chunk[0] as u32) << 16) | ((chunk[1] as u32) << 8) | (chunk[2] as u32);
                out.push(alphabet[((n >> 18) & 0x3f) as usize]);
                out.push(alphabet[((n >> 12) & 0x3f) as usize]);
                out.push(alphabet[((n >> 6) & 0x3f) as usize]);
                out.push(alphabet[(n & 0x3f) as usize]);
            }
            2 => {
                let n = ((chunk[0] as u32) << 16) | ((chunk[1] as u32) << 8);
                out.push(alphabet[((n >> 18) & 0x3f) as usize]);
                out.push(alphabet[((n >> 12) & 0x3f) as usize]);
                out.push(alphabet[((n >> 6) & 0x3f) as usize]);
                if pad {
                    out.push(b'=');
                }
            }
            1 => {
                let n = (chunk[0] as u32) << 16;
                out.push(alphabet[((n >> 18) & 0x3f) as usize]);
                out.push(alphabet[((n >> 12) & 0x3f) as usize]);
                if pad {
                    out.push(b'=');
                    out.push(b'=');
                }
            }
            _ => {}
        }
    }

    // SAFETY: alphabets and '=' are strictly 7-bit ASCII.
    unsafe { String::from_utf8_unchecked(out) }
}

fn decode_base64_inner(raw: &str, lut: &[i8; 256], require_valid_pad: bool) -> Result<Vec<u8>, String> {
    let trimmed = raw.trim_matches(|c: char| c.is_ascii_whitespace());
    if trimmed.is_empty() {
        return Ok(Vec::new());
    }
    let bytes = trimmed.as_bytes();
    if require_valid_pad && !bytes.len().is_multiple_of(4) {
        return Err("Invalid base64 length".to_string());
    }

    let mut pad_count = 0usize;
    let mut idx = bytes.len();
    while idx > 0 && bytes[idx - 1] == b'=' && pad_count < 2 {
        pad_count += 1;
        idx -= 1;
    }
    let payload = &bytes[..idx];
    if payload.len() % 4 == 1 {
        return Err("Invalid base64 remainder length".to_string());
    }
    if pad_count > 0 && !bytes.len().is_multiple_of(4) {
        return Err("Invalid base64 padding".to_string());
    }

    let mut out = Vec::with_capacity(payload.len() / 4 * 3 + 3);
    let mut i = 0usize;
    while i + 4 <= payload.len() {
        let a = lut[payload[i] as usize];
        let b = lut[payload[i + 1] as usize];
        let c = lut[payload[i + 2] as usize];
        let d = lut[payload[i + 3] as usize];
        if (a | b | c | d) < 0 {
            return Err("Invalid base64 byte".to_string());
        }
        let n = ((a as u32) << 18) | ((b as u32) << 12) | ((c as u32) << 6) | (d as u32);
        out.push((n >> 16) as u8);
        out.push((n >> 8) as u8);
        out.push(n as u8);
        i += 4;
    }

    let rem = payload.len() - i;
    if rem == 2 {
        let a = lut[payload[i] as usize];
        let b = lut[payload[i + 1] as usize];
        if (a | b) < 0 {
            return Err("Invalid base64 byte".to_string());
        }
        let n = ((a as u32) << 18) | ((b as u32) << 12);
        out.push((n >> 16) as u8);
    } else if rem == 3 {
        let a = lut[payload[i] as usize];
        let b = lut[payload[i + 1] as usize];
        let c = lut[payload[i + 2] as usize];
        if (a | b | c) < 0 {
            return Err("Invalid base64 byte".to_string());
        }
        let n = ((a as u32) << 18) | ((b as u32) << 12) | ((c as u32) << 6);
        out.push((n >> 16) as u8);
        out.push((n >> 8) as u8);
    }

    Ok(out)
}

#[inline]
pub fn encode_base64_standard(input: &[u8]) -> String {
    encode_base64_inner(input, STD_ALPHABET, true)
}

#[inline]
pub fn decode_base64_standard(raw: &str) -> Result<Vec<u8>, String> {
    decode_base64_inner(raw, &STD_LUT, false)
}

#[inline]
pub fn encode_base64_url_nopad(input: &[u8]) -> String {
    encode_base64_inner(input, URL_ALPHABET, false)
}

#[inline]
pub fn decode_base64_url_nopad(raw: &str) -> Result<Vec<u8>, String> {
    decode_base64_inner(raw, &URL_LUT, false)
}

/// Resolves the current user's home directory without an external crate.
pub fn user_home_dir() -> Option<PathBuf> {
    #[cfg(target_os = "windows")]
    {
        std::env::var_os("USERPROFILE")
            .filter(|v| !v.is_empty())
            .map(PathBuf::from)
            .or_else(|| {
                std::env::var_os("HOME")
                    .filter(|v| !v.is_empty())
                    .map(PathBuf::from)
            })
    }
    #[cfg(not(target_os = "windows"))]
    {
        std::env::var_os("HOME")
            .filter(|v| !v.is_empty())
            .map(PathBuf::from)
    }
}

/// Resolves the user's standard configuration directory (`~/.config`, `~/Library/Application Support`, `%APPDATA%`).
pub fn user_config_dir() -> Option<PathBuf> {
    #[cfg(target_os = "macos")]
    {
        return user_home_dir().map(|h| h.join("Library").join("Application Support"));
    }
    #[cfg(target_os = "windows")]
    {
        return std::env::var_os("APPDATA")
            .filter(|v| !v.is_empty())
            .map(PathBuf::from)
            .or_else(|| user_home_dir().map(|h| h.join("AppData").join("Roaming")));
    }
    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    {
        if let Some(xdg) = std::env::var_os("XDG_CONFIG_HOME").filter(|v| !v.is_empty()) {
            return Some(PathBuf::from(xdg));
        }
        user_home_dir().map(|h| h.join(".config"))
    }
}

/// Resolves the user's local application data directory (`~/.local/share`, `~/Library/Application Support`, `%LOCALAPPDATA%`).
pub fn user_data_local_dir() -> Option<PathBuf> {
    #[cfg(target_os = "macos")]
    {
        return user_home_dir().map(|h| h.join("Library").join("Application Support"));
    }
    #[cfg(target_os = "windows")]
    {
        return std::env::var_os("LOCALAPPDATA")
            .filter(|v| !v.is_empty())
            .map(PathBuf::from)
            .or_else(|| user_home_dir().map(|h| h.join("AppData").join("Local")));
    }
    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    {
        if let Some(xdg) = std::env::var_os("XDG_DATA_HOME").filter(|v| !v.is_empty()) {
            return Some(PathBuf::from(xdg));
        }
        user_home_dir().map(|h| h.join(".local").join("share"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn base64_rfc4648_vectors_and_binary_roundtrip() {
        let vectors = [
            ("", ""),
            ("f", "Zg=="),
            ("fo", "Zm8="),
            ("foo", "Zm9v"),
            ("foob", "Zm9vYg=="),
            ("fooba", "Zm9vYmE="),
            ("foobar", "Zm9vYmFy"),
        ];
        for (plain, expected) in vectors {
            let enc = encode_base64_standard(plain.as_bytes());
            assert_eq!(enc, expected);
            let dec = decode_base64_standard(&enc).unwrap();
            assert_eq!(dec, plain.as_bytes());
        }

        // URL-safe nopad across every length 0..=256 and byte value
        let all_bytes: Vec<u8> = (0u8..=255).collect();
        for len in 0..=256 {
            let slice = &all_bytes[..len];
            let url = encode_base64_url_nopad(slice);
            assert!(!url.contains('='));
            assert!(!url.contains('+'));
            assert!(!url.contains('/'));
            assert_eq!(decode_base64_url_nopad(&url).unwrap(), slice);

            let std_enc = encode_base64_standard(slice);
            assert_eq!(decode_base64_standard(&std_enc).unwrap(), slice);
        }

        assert!(decode_base64_standard("a").is_err());
        assert!(decode_base64_url_nopad("****").is_err());
    }
}
