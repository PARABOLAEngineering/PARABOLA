//! NASA/JPL NAIF 300-asteroid catalog: static entries, body-ID mapping and
//! tier presets. Pure data, below `bodies` so body names can include asteroids.

use laminar_one::bindings::{SE_AST_OFFSET, SE_CERES, SE_JUNO, SE_PALLAS, SE_VESTA};
use serde::{Deserialize, Serialize};

/// Dynamical orbital classification derived from NASA/JPL NAIF orbital elements.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum OrbitClass {
    MainBelt,
    MarsCrosserOrNea,
    Trojan,
    Hilda,
    Hungaria,
}

impl OrbitClass {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::MainBelt => "main_belt",
            Self::MarsCrosserOrNea => "nea_mars_crosser",
            Self::Trojan => "trojan",
            Self::Hilda => "hilda",
            Self::Hungaria => "hungaria",
        }
    }
}

/// Static asteroid entry generated from `codes_300ast_20100725.bsp` + `.tf`.
#[derive(Debug, Clone, Copy)]
pub struct RawAsteroidEntry {
    pub mpc_number: u32,
    pub naif_id: i32,
    pub name: &'static str,
    pub orbit_class: OrbitClass,
    pub semi_major_au: f64,
    pub eccentricity: f64,
    pub max_geo_speed_deg_day: f64,
}

include!("asteroids_table.rs");

/// Maximum promoted asteroids injected directly into a chart's core aspect ring.
pub const MAX_PROMOTED_ASTEROIDS: usize = 16;

pub(crate) const MODERN_ARCHETYPES_24_MPC: &[u32] = &[
    1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 16, 18, 19, 24, 26, 29, 30, 34, 42, 46, 80, 128, 433,
];

/// Canonicalizes `SE_AST_OFFSET + 1..=4` onto `SE_CERES..=SE_VESTA` so the four
/// major goddess asteroids never duplicate or self-aspect on a chart wheel.
pub const fn canonical_body_id(id: i32) -> i32 {
    let ast_off = SE_AST_OFFSET as i32;
    if id >= ast_off + 1 && id <= ast_off + 4 {
        let idx = id - (ast_off + 1);
        match idx {
            0 => SE_CERES as i32,
            1 => SE_PALLAS as i32,
            2 => SE_JUNO as i32,
            3 => SE_VESTA as i32,
            _ => id,
        }
    } else {
        id
    }
}

/// Converts a canonical `SE_CERES..=SE_VESTA` or `SE_AST_OFFSET + mpc` into an MPC number.
pub const fn mpc_number_for_body_id(body_id: i32) -> Option<u32> {
    if body_id == SE_CERES as i32 {
        Some(1)
    } else if body_id == SE_PALLAS as i32 {
        Some(2)
    } else if body_id == SE_JUNO as i32 {
        Some(3)
    } else if body_id == SE_VESTA as i32 {
        Some(4)
    } else if body_id > SE_AST_OFFSET as i32 {
        Some((body_id - SE_AST_OFFSET as i32) as u32)
    } else {
        None
    }
}

/// Canonical legacy ephemeris body ID for an MPC minor planet number.
pub const fn canonical_body_id_for_mpc(mpc_number: u32) -> i32 {
    canonical_body_id(SE_AST_OFFSET as i32 + mpc_number as i32)
}

/// Glyphs for widely used asteroids; others render as compact `#<mpc>` badges in wheels.
pub fn asteroid_glyph(mpc_number: u32) -> Option<&'static str> {
    match mpc_number {
        1 => Some("⚳"),
        2 => Some("⚴"),
        3 => Some("⚵"),
        4 => Some("⚶"),
        5 => Some("⚖"),
        10 => Some("⚕"),
        16 => Some("Ψ"),
        433 => Some("💘"),
        _ => None,
    }
}

pub fn lookup_asteroid_by_mpc(mpc_number: u32) -> Option<&'static RawAsteroidEntry> {
    AST300_RAW_TABLE
        .binary_search_by_key(&mpc_number, |e| e.mpc_number)
        .ok()
        .map(|i| &AST300_RAW_TABLE[i])
}

pub fn lookup_asteroid_by_body_id(body_id: i32) -> Option<&'static RawAsteroidEntry> {
    let mpc = mpc_number_for_body_id(body_id)?;
    lookup_asteroid_by_mpc(mpc)
}

/// Parses an asteroid specification (`"Eros"`, `"#433"`, `"433"`, `"10433"`) into its canonical SWE ID.
pub fn parse_asteroid_spec(raw: &str) -> Result<i32, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("Empty asteroid specification".to_string());
    }
    let stripped = trimmed.strip_prefix('#').unwrap_or(trimmed).trim();
    if let Ok(num) = stripped.parse::<i32>() {
        if let Some(entry) = lookup_asteroid_by_body_id(num) {
            return Ok(canonical_body_id_for_mpc(entry.mpc_number));
        }
        if num > 0 {
            if let Some(entry) = lookup_asteroid_by_mpc(num as u32) {
                return Ok(canonical_body_id_for_mpc(entry.mpc_number));
            }
        }
    }
    let norm = trimmed.to_ascii_lowercase().replace(['_', '-', ' '], "");
    if let Some(found) = AST300_RAW_TABLE
        .iter()
        .find(|e| e.name.to_ascii_lowercase().replace(['_', '-', ' '], "") == norm)
    {
        return Ok(canonical_body_id_for_mpc(found.mpc_number));
    }
    Err(format!(
        "Unknown NASA 300-asteroid specification '{raw}' (pass name like 'Eros', '#433', or SWE ID '10433')"
    ))
}

pub fn normalize_asteroid_tier(raw: Option<&str>) -> String {
    match raw
        .map(str::trim)
        .unwrap_or("goddess_4")
        .to_ascii_lowercase()
        .as_str()
    {
        "off" | "none" => "off".to_string(),
        "goddess" | "goddess_4" | "goddess4" | "major_4" => "goddess_4".to_string(),
        "classical" | "classical_10" | "classical10" => "classical_10".to_string(),
        "archetypes" | "modern_archetypes" | "modern_archetypes_24" | "archetypes_24" => {
            "modern_archetypes_24".to_string()
        }
        "pinned" | "pinned_only" => "pinned_only".to_string(),
        "all" | "all_300" | "full" => "all_300".to_string(),
        _ => "goddess_4".to_string(),
    }
}

pub fn tiers_for_mpc(mpc: u32) -> Vec<String> {
    let mut t = vec!["all_300".to_string()];
    if mpc <= 4 {
        t.push("goddess_4".to_string());
    }
    if mpc <= 10 {
        t.push("classical_10".to_string());
    }
    if MODERN_ARCHETYPES_24_MPC.contains(&mpc) {
        t.push("modern_archetypes_24".to_string());
    }
    t
}
