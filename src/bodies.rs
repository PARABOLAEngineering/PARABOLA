//! Single source of truth for "which celestial bodies does PARABOLA know
//! about, and what are they called" — so that tracking more bodies (extra
//! asteroids, nodes, etc.) or fewer (a lean scripted query over just Sun +
//! Moon) is a matter of passing a different `&[i32]` of legacy ephemeris body
//! IDs, not editing fixed-size arrays scattered across the codebase.
//!
//! Every per-body computation in `ops.rs` takes a `body_ids: &[i32]` slice
//! rather than assuming a fixed count or a fixed identity-by-position; this
//! module just supplies sensible IDs/names/defaults for callers that don't
//! want to build their own list (the common case), while leaving the door
//! open for scripted callers (the daemon's intent bus) to request an
//! arbitrary set.

use laminar_one::bindings::{
    SE_ADMETOS, SE_APOLLON, SE_CERES, SE_CHIRON, SE_CUPIDO, SE_EARTH, SE_HADES, SE_INTP_APOG,
    SE_JUNO, SE_JUPITER, SE_KRONOS, SE_MARS, SE_MEAN_APOG, SE_MEAN_NODE, SE_MERCURY, SE_MOON,
    SE_NEPTUNE, SE_OSCU_APOG, SE_PALLAS, SE_PHOLUS, SE_PLUTO, SE_POSEIDON, SE_SATURN, SE_SUN,
    SE_TRUE_NODE, SE_URANUS, SE_VENUS, SE_VESTA, SE_VULKANUS, SE_WHITE_MOON, SE_ZEUS,
};

/// Synthetic body ID representing the opposite Lunar Node (`North Node + 180°`).
pub const SOUTH_NODE_ID: i32 = -101;

/// A known body: its legacy ephemeris ID (or synthetic negative ID) and a display name.
#[derive(Debug, Clone, Copy)]
pub struct BodyDef {
    pub id: i32,
    pub name: &'static str,
}

/// Every body PARABOLA has a name for. Not exhaustive of everything Swiss
/// Ephemeris supports (arbitrary asteroid numbers, fixed stars, etc. can
/// still be requested by ID — see [`body_name`]'s fallback) but covers the
/// bodies anyone is likely to want by default or via Chart Defaults presets.
pub const KNOWN_BODIES: &[BodyDef] = &[
    BodyDef { id: SE_SUN as i32, name: "Sun" },
    BodyDef { id: SE_MOON as i32, name: "Moon" },
    BodyDef { id: SE_MERCURY as i32, name: "Mercury" },
    BodyDef { id: SE_VENUS as i32, name: "Venus" },
    BodyDef { id: SE_MARS as i32, name: "Mars" },
    BodyDef { id: SE_JUPITER as i32, name: "Jupiter" },
    BodyDef { id: SE_SATURN as i32, name: "Saturn" },
    BodyDef { id: SE_URANUS as i32, name: "Uranus" },
    BodyDef { id: SE_NEPTUNE as i32, name: "Neptune" },
    BodyDef { id: SE_PLUTO as i32, name: "Pluto" },
    BodyDef { id: SE_MEAN_NODE as i32, name: "Mean Node" },
    BodyDef { id: SE_TRUE_NODE as i32, name: "True Node" },
    BodyDef { id: SOUTH_NODE_ID, name: "South Node" },
    BodyDef { id: SE_MEAN_APOG as i32, name: "Lilith" },
    BodyDef { id: SE_OSCU_APOG as i32, name: "True Lilith" },
    BodyDef { id: SE_INTP_APOG as i32, name: "Interpolated Lilith" },
    BodyDef { id: SE_EARTH as i32, name: "Earth" },
    BodyDef { id: SE_WHITE_MOON as i32, name: "Selena (White Moon)" },
    BodyDef { id: SE_CHIRON as i32, name: "Chiron" },
    BodyDef { id: SE_PHOLUS as i32, name: "Pholus" },
    BodyDef { id: SE_CERES as i32, name: "Ceres" },
    BodyDef { id: SE_PALLAS as i32, name: "Pallas" },
    BodyDef { id: SE_JUNO as i32, name: "Juno" },
    BodyDef { id: SE_VESTA as i32, name: "Vesta" },
    BodyDef { id: SE_CUPIDO as i32, name: "Cupido" },
    BodyDef { id: SE_HADES as i32, name: "Hades" },
    BodyDef { id: SE_ZEUS as i32, name: "Zeus" },
    BodyDef { id: SE_KRONOS as i32, name: "Kronos" },
    BodyDef { id: SE_APOLLON as i32, name: "Apollon" },
    BodyDef { id: SE_ADMETOS as i32, name: "Admetos" },
    BodyDef { id: SE_VULKANUS as i32, name: "Vulkanus" },
    BodyDef { id: SE_POSEIDON as i32, name: "Poseidon" },
    // Chart points: derived from the houses (see `points`), usable like any body.
    BodyDef { id: crate::points::ASC_ID, name: "Ascendant" },
    BodyDef { id: crate::points::MC_ID, name: "Midheaven" },
    BodyDef { id: crate::points::DSC_ID, name: "Descendant" },
    BodyDef { id: crate::points::IC_ID, name: "Imum Coeli" },
    BodyDef { id: crate::points::VERTEX_ID, name: "Vertex" },
    BodyDef { id: crate::points::ANTI_VERTEX_ID, name: "Anti-Vertex" },
    BodyDef { id: crate::points::EAST_POINT_ID, name: "East Point" },
    BodyDef { id: crate::points::FORTUNE_ID, name: "Lot of Fortune" },
    BodyDef { id: crate::points::SPIRIT_ID, name: "Lot of Spirit" },
];

/// Canonicalizes alias asteroid IDs (`SE_AST_OFFSET + 1..=4`) onto `SE_CERES..=SE_VESTA`.
pub const fn canonical_body_id(id: i32) -> i32 {
    crate::asteroids::canonical_body_id(id)
}

/// Display name for a body ID. Resolves all built-in bodies AND all 300 NASA NAIF
/// asteroids (`10005..=11467`), falling back to `"Body<id>"` only for arbitrary IDs.
pub fn body_name(id: i32) -> String {
    if let Some((a, b)) = crate::midpoints::midpoint_pair(id) {
        return format!("{}/{}", body_name(a), body_name(b));
    }
    let cid = canonical_body_id(id);
    if let Some(found) = KNOWN_BODIES.iter().find(|b| b.id == cid) {
        return found.name.to_string();
    }
    if let Some(ast) = crate::asteroids::lookup_asteroid_by_body_id(cid) {
        return ast.name.to_string();
    }
    format!("Body{id}")
}

/// Resolves a celestial body name, `#<mpc>`, or integer ID into a canonical SWE ID.
pub fn parse_body_spec(raw: &str) -> Result<i32, String> {
    let trimmed = raw.trim();
    if let Ok(id) = trimmed.parse::<i32>() {
        return Ok(canonical_body_id(id));
    }
    // "Sun/Moon" or "midpoint(Sun, Moon)": a midpoint virtual body.
    let inner = trimmed
        .strip_prefix("midpoint(")
        .or_else(|| trimmed.strip_prefix("Midpoint("))
        .and_then(|r| r.strip_suffix(')'));
    if let Some((a, b)) = inner
        .and_then(|r| r.split_once(','))
        .or_else(|| trimmed.split_once('/'))
    {
        let (a, b) = (parse_body_spec(a)?, parse_body_spec(b)?);
        return crate::midpoints::midpoint_id(a, b)
            .ok_or_else(|| format!("No midpoint of '{}' and '{}'", a, b));
    }
    let norm = trimmed.to_ascii_lowercase().replace(['_', '-', ' '], "");
    if let Some(found) = KNOWN_BODIES.iter().find(|b| {
        b.name
            .to_ascii_lowercase()
            .replace(['_', '-', ' '], "")
            == norm
    }) {
        return Ok(canonical_body_id(found.id));
    }
    match norm.as_str() {
        "northnode" | "node" | "truenode" => Ok(SE_TRUE_NODE as i32),
        "meannode" => Ok(SE_MEAN_NODE as i32),
        "blackmoonlilith" | "meanapog" | "apogee" => Ok(SE_MEAN_APOG as i32),
        "asc" | "ac" | "rising" => Ok(crate::points::ASC_ID),
        "mc" => Ok(crate::points::MC_ID),
        "dsc" | "dc" => Ok(crate::points::DSC_ID),
        "ic" => Ok(crate::points::IC_ID),
        "vx" => Ok(crate::points::VERTEX_ID),
        "fortune" | "partoffortune" | "pof" => Ok(crate::points::FORTUNE_ID),
        "spirit" | "partofspirit" => Ok(crate::points::SPIRIT_ID),
        "ketu" => Ok(SOUTH_NODE_ID),
        _ => crate::asteroids::parse_asteroid_spec(trimmed)
            .map_err(|_| format!("Unknown celestial body '{raw}'")),
    }
}

/// The body set every screen showed before body lists became configurable —
/// the default for callers that don't specify their own (e.g. the GUI's
/// current chart wheel). Sun..Pluto + Chiron, in display order.
pub const DEFAULT_BODY_IDS: &[i32] = &[
    SE_SUN as i32,
    SE_MOON as i32,
    SE_MERCURY as i32,
    SE_VENUS as i32,
    SE_MARS as i32,
    SE_JUPITER as i32,
    SE_SATURN as i32,
    SE_URANUS as i32,
    SE_NEPTUNE as i32,
    SE_PLUTO as i32,
    SE_CHIRON as i32,
];
