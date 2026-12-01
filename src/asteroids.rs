//! NASA/JPL NAIF 300-Asteroid Catalog, Tier Presets, Contact Scanner & Chart Overlay.
//!
//! Uses LaminarOne's derived `ast300_cheb.bin` (1799-12-30 to 2199-12-13 TDB) so all
//! 300 asteroids inherit light-time, relativistic deflection, aberration, precession,
//! nutation, topocentric parallax, and 3D `PreparedSiderealTransform` automatically.

use laminar_one::bindings::{
    swe_calc_ut, swe_set_topo, SEFLG_EQUATORIAL, SEFLG_SIDEREAL, SEFLG_SPEED, SE_AST_OFFSET,
    SE_CERES, SE_JUNO, SE_PALLAS, SE_VESTA,
};
use laminar_one::geom::{mod_360, signed_angle_diff_deg};
use laminar_one::sidereal::{calculate_planets_sidereal, JulianDate, ScopedStateGuard};
use laminar_one::swe_set_sid_mode_if_changed;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::ffi::CStr;
use std::os::raw::c_char;

use crate::analysis::{
    base_planet_iflag, compute_full_chart_analysis_with_options, house_for_longitude,
    resolve_effective_sidereal, true_obliquity_deg, FullChartAnalysis,
};
use crate::bodies::DEFAULT_BODY_IDS;
use crate::sabian::sabian_for_longitude;
use crate::ui_theme::DefaultChartSettings;
use crate::zodiac::{ZodiacPosition, SIGN_NAMES};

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

const MODERN_ARCHETYPES_24_MPC: &[u32] = &[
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

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AsteroidCatalogItem {
    pub body_id: i32,
    pub mpc_number: u32,
    pub naif_id: i32,
    pub name: String,
    pub glyph: String,
    pub orbit_class: String,
    pub semi_major_au: f64,
    pub eccentricity: f64,
    pub max_geo_speed_deg_day: f64,
    pub tiers: Vec<String>,
    pub coverage_start_year: i32,
    pub coverage_end_year: i32,
}

fn entry_to_catalog_item(e: &RawAsteroidEntry) -> AsteroidCatalogItem {
    AsteroidCatalogItem {
        body_id: canonical_body_id_for_mpc(e.mpc_number),
        mpc_number: e.mpc_number,
        naif_id: e.naif_id,
        name: e.name.to_string(),
        glyph: asteroid_glyph(e.mpc_number)
            .map(str::to_string)
            .unwrap_or_else(|| format!("#{}", e.mpc_number)),
        orbit_class: e.orbit_class.as_str().to_string(),
        semi_major_au: e.semi_major_au,
        eccentricity: e.eccentricity,
        max_geo_speed_deg_day: e.max_geo_speed_deg_day,
        tiers: tiers_for_mpc(e.mpc_number),
        coverage_start_year: 1800,
        coverage_end_year: 2199,
    }
}

pub fn list_asteroid_catalog(
    tier: Option<&str>,
    query: Option<&str>,
    orbit_class: Option<&str>,
    limit: Option<usize>,
) -> Vec<AsteroidCatalogItem> {
    let tier_norm = tier.map(|t| normalize_asteroid_tier(Some(t)));
    let ql = query.map(|q| q.trim().to_ascii_lowercase()).unwrap_or_default();
    let oc = orbit_class
        .map(|s| s.trim().to_ascii_lowercase())
        .unwrap_or_default();
    let max_items = limit.unwrap_or(AST300_RAW_TABLE.len()).clamp(1, 300);

    AST300_RAW_TABLE
        .iter()
        .filter(|e| {
            if let Some(ref t) = tier_norm {
                if t == "off" {
                    return false;
                }
                let in_t = match t.as_str() {
                    "goddess_4" => e.mpc_number <= 4,
                    "classical_10" => e.mpc_number <= 10,
                    "modern_archetypes_24" => MODERN_ARCHETYPES_24_MPC.contains(&e.mpc_number),
                    "pinned_only" => false,
                    _ => true,
                };
                if !in_t {
                    return false;
                }
            }
            if !oc.is_empty() && oc != "all" && e.orbit_class.as_str() != oc {
                return false;
            }
            if !ql.is_empty() {
                let mpc_str = e.mpc_number.to_string();
                let hash_mpc = format!("#{}", e.mpc_number);
                let swe_str = canonical_body_id_for_mpc(e.mpc_number).to_string();
                return e.name.to_ascii_lowercase().contains(&ql)
                    || mpc_str == ql
                    || hash_mpc == ql
                    || swe_str == ql;
            }
            true
        })
        .take(max_items)
        .map(entry_to_catalog_item)
        .collect()
}

pub fn resolve_asteroid_ids_for_selection(
    tier: &str,
    explicit_ids: &[i32],
    pinned_ids: &[i32],
) -> Vec<i32> {
    let mut out = Vec::new();
    let mut push_canon = |raw_id: i32| {
        let cid = canonical_body_id(raw_id);
        if lookup_asteroid_by_body_id(cid).is_some() && !out.contains(&cid) {
            out.push(cid);
        }
    };

    if !explicit_ids.is_empty() {
        for &id in explicit_ids {
            push_canon(id);
        }
        return out;
    }

    match tier {
        "off" => {}
        "goddess_4" => {
            for &m in &[1u32, 2, 3, 4] {
                push_canon(canonical_body_id_for_mpc(m));
            }
        }
        "classical_10" => {
            for m in 1u32..=10 {
                push_canon(canonical_body_id_for_mpc(m));
            }
        }
        "modern_archetypes_24" => {
            for &m in MODERN_ARCHETYPES_24_MPC {
                push_canon(canonical_body_id_for_mpc(m));
            }
        }
        "pinned_only" => {}
        _ => {
            for e in AST300_RAW_TABLE {
                push_canon(canonical_body_id_for_mpc(e.mpc_number));
            }
        }
    }

    if tier != "off" || !pinned_ids.is_empty() && tier == "pinned_only" {
        for &pid in pinned_ids {
            push_canon(pid);
        }
    }
    out
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AsteroidContact {
    pub target_name: String,
    pub target_kind: String, // "planet" | "angle"
    pub aspect_name: String,
    pub aspect_deg: f64,
    pub orb_deg: f64,
    pub is_applying: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AnalyzedAsteroid {
    pub body_id: i32,
    pub mpc_number: u32,
    pub naif_id: i32,
    pub name: String,
    pub glyph: String,
    pub orbit_class: String,
    pub lon: f64,
    pub lat: f64,
    pub dist_au: f64,
    pub speed_lon: f64,
    pub is_retrograde: bool,
    pub sign: u8,
    pub sign_name: String,
    pub deg_in_sign: f64,
    pub formatted_lon: String,
    pub house: u8,
    pub ra: f64,
    pub dec: f64,
    pub is_out_of_bounds: bool,
    pub sabian_index: u16,
    pub contacts: Vec<AsteroidContact>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AsteroidAnalysisResult {
    pub jd_ut: f64,
    pub zodiac_mode: String,
    pub ayanamsa_deg: f64,
    pub tier_used: String,
    pub orb_deg: f64,
    pub conjunctions_only: bool,
    pub total_catalog_count: usize,
    pub coverage_available: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub coverage_note: Option<String>,
    pub asteroids: Vec<AnalyzedAsteroid>,
}

fn eval_single_asteroid_raw(
    jd_ut: f64,
    body_id: i32,
    planet_iflag: i32,
    eq_iflag: i32,
) -> Result<([f64; 6], [f64; 6]), String> {
    let mut xx_ecl = [0.0f64; 6];
    let mut xx_eq = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let rc_ecl = unsafe {
        swe_calc_ut(
            jd_ut,
            body_id,
            planet_iflag,
            xx_ecl.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    if rc_ecl < 0 {
        let msg = unsafe { CStr::from_ptr(serr.as_ptr()) }
            .to_string_lossy()
            .into_owned();
        return Err(msg);
    }
    let mut serr_eq = [0 as c_char; 256];
    let _ = unsafe {
        swe_calc_ut(
            jd_ut,
            body_id,
            eq_iflag,
            xx_eq.as_mut_ptr(),
            serr_eq.as_mut_ptr(),
        )
    };
    Ok((xx_ecl, xx_eq))
}

fn detect_contacts(
    chart: &FullChartAnalysis,
    ast_body_id: i32,
    ast_lon: f64,
    ast_speed: f64,
    max_orb: f64,
    aspect_mode: &str,
) -> Vec<AsteroidContact> {
    let ast_canon = canonical_body_id(ast_body_id);
    let aspect_angles: &[(f64, &str)] = match aspect_mode {
        "hard" => &[
            (0.0, "Conjunction"),
            (90.0, "Square"),
            (180.0, "Opposition"),
        ],
        "major" => &[
            (0.0, "Conjunction"),
            (60.0, "Sextile"),
            (90.0, "Square"),
            (120.0, "Trine"),
            (180.0, "Opposition"),
        ],
        _ => &[(0.0, "Conjunction")],
    };

    let mut contacts = Vec::new();
    let check_point = |target_name: &str,
                       target_kind: &str,
                       t_lon: f64,
                       t_speed: f64,
                       out: &mut Vec<AsteroidContact>| {
        let mut best: Option<AsteroidContact> = None;
        for &(deg, label) in aspect_angles {
            let d = signed_angle_diff_deg(t_lon, ast_lon);
            let orb = if deg == 0.0 {
                d.abs()
            } else {
                (d.abs() - deg).abs()
            };
            if orb <= max_orb {
                let v_rel = ast_speed - t_speed;
                let is_applying = orb < 1e-4 || ((d.abs() - deg) * d * v_rel) < 0.0;
                if best.as_ref().map(|b| orb < b.orb_deg).unwrap_or(true) {
                    best = Some(AsteroidContact {
                        target_name: target_name.to_string(),
                        target_kind: target_kind.to_string(),
                        aspect_name: label.to_string(),
                        aspect_deg: deg,
                        orb_deg: orb,
                        is_applying,
                    });
                }
            }
        }
        if let Some(c) = best {
            out.push(c);
        }
    };

    for p in &chart.planets {
        if canonical_body_id(p.id) == ast_canon {
            continue;
        }
        check_point(&p.name, "planet", p.lon, p.speed_lon, &mut contacts);
    }
    check_point("Ascendant", "angle", chart.asc, 0.0, &mut contacts);
    check_point("MC", "angle", chart.mc, 0.0, &mut contacts);
    // With oppositions in the aspect set these would only repeat the ASC/MC contacts.
    if !aspect_angles.iter().any(|&(deg, _)| deg == 180.0) {
        check_point("Descendant", "angle", chart.dsc, 0.0, &mut contacts);
        check_point("IC", "angle", chart.ic, 0.0, &mut contacts);
    }
    check_point("Vertex", "angle", chart.vertex, 0.0, &mut contacts);
    contacts.sort_by(|a, b| a.orb_deg.total_cmp(&b.orb_deg));
    contacts
}

#[allow(clippy::too_many_arguments)]
pub fn compute_asteroids(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: &str,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&laminar_one::sidereal::SiderealConfig>,
    options: Option<&DefaultChartSettings>,
    body_ids: &[i32],
    tier: Option<&str>,
    explicit_asteroid_ids: &[i32],
    orb_deg: Option<f64>,
    conjunctions_only: Option<bool>,
    pinned_ids: &[i32],
    include_contacts: bool,
) -> Result<AsteroidAnalysisResult, String> {
    laminar_one::ensure_ephe_blob_mounted();
    let eff_bodies = if body_ids.is_empty() {
        DEFAULT_BODY_IDS.to_vec()
    } else {
        body_ids.to_vec()
    };
    let chart = compute_full_chart_analysis_with_options(
        jd_ut,
        lat,
        lon,
        hsys,
        sidereal_ayanamsa,
        sidereal_config,
        &eff_bodies,
        options,
    )?;

    let tier_used = normalize_asteroid_tier(tier);
    let max_orb = orb_deg.unwrap_or(1.5).clamp(0.1, 8.0);
    let conj_only = conjunctions_only.unwrap_or(true);
    let aspect_mode = if conj_only { "conjunction" } else { "major" };

    let in_coverage =
        jd_ut >= AST300_COVERAGE_JD_START - 30.0 && jd_ut <= AST300_COVERAGE_JD_END + 30.0;
    let selected_ids =
        resolve_asteroid_ids_for_selection(&tier_used, explicit_asteroid_ids, pinned_ids);

    if selected_ids.is_empty() {
        return Ok(AsteroidAnalysisResult {
            jd_ut,
            zodiac_mode: chart.zodiac_mode,
            ayanamsa_deg: chart.ayanamsa_deg,
            tier_used,
            orb_deg: max_orb,
            conjunctions_only: conj_only,
            total_catalog_count: AST300_RAW_TABLE.len(),
            coverage_available: in_coverage,
            coverage_note: (!in_coverage).then(|| {
                "NASA NAIF 300-asteroid kernel covers 1799-12-30 to 2199-12-13 TDB.".to_string()
            }),
            asteroids: Vec::new(),
        });
    }

    let opts_sanitized = options.cloned().map(DefaultChartSettings::sanitized);
    let opts_ref = opts_sanitized.as_ref();
    let (mut planet_iflag, is_topocentric) = base_planet_iflag(opts_ref);
    let (eff_sidereal_cfg_owned, eff_sidereal_ayanamsa) =
        resolve_effective_sidereal(sidereal_ayanamsa, sidereal_config, opts_ref);
    let eff_sidereal_cfg = sidereal_config.or(eff_sidereal_cfg_owned.as_ref());

    let _swe_guard = ScopedStateGuard::reset_on_drop();
    if is_topocentric {
        let elev = opts_ref.map(|o| o.observer_elevation_m).unwrap_or(0.0);
        unsafe {
            swe_set_topo(lon, lat, elev);
        }
    }
    if eff_sidereal_cfg.is_none() {
        if let Some(ayan_id) = eff_sidereal_ayanamsa {
            unsafe {
                swe_set_sid_mode_if_changed(ayan_id, 0.0, 0.0);
            }
            planet_iflag |= SEFLG_SIDEREAL as i32;
        }
    }

    let eq_iflag =
        ((planet_iflag as u32) & !SEFLG_SIDEREAL) as i32 | SEFLG_EQUATORIAL as i32 | SEFLG_SPEED as i32;
    let eps_true = true_obliquity_deg(jd_ut);
    let mut cusps13 = [0.0f64; 13];
    for (dst, &src) in cusps13.iter_mut().zip(chart.cusps.iter()) {
        *dst = src;
    }
    let hsys_char = chart.hsys.chars().next().unwrap_or('W');
    let wheel_shift = if eff_sidereal_cfg.is_none() && eff_sidereal_ayanamsa.is_none() {
        match opts_ref.map(|o| o.zodiac_mode.as_str()).unwrap_or("tropical") {
            "draconic" => chart.ayanamsa_deg,
            "custom_offset" => opts_ref.map(|o| o.custom_zodiac_offset_deg).unwrap_or(0.0),
            _ => 0.0,
        }
    } else {
        0.0
    };
    let harmonic_h = opts_ref.map(|o| o.harmonic_number).unwrap_or(1).max(1);
    let harmonic = harmonic_h as f64;

    let sidereal_states: Option<HashMap<i32, (f64, f64, f64, f64)>> = if let Some(cfg) = eff_sidereal_cfg {
        let states = calculate_planets_sidereal(JulianDate::from_f64(jd_ut), &selected_ids, cfg)
            .map_err(|e| e.to_string())?;
        let mut map = HashMap::with_capacity(states.len());
        for (id, st) in states {
            let (l, b, r) = st.position.to_degrees();
            map.insert(id, (l, b, r, st.lon_speed.to_degrees()));
        }
        Some(map)
    } else {
        None
    };

    let mut asteroids = Vec::with_capacity(selected_ids.len());
    let mut oob_err = None;
    for &body_id in &selected_ids {
        let Some(meta) = lookup_asteroid_by_body_id(body_id) else {
            continue;
        };
        let (mut raw_lon, raw_lat, dist_au, mut speed_lon, xx_eq) = if let Some(ref map) = sidereal_states {
            let Some(&(l, b, r, v)) = map.get(&body_id) else {
                continue;
            };
            let mut xx_eq = [0.0f64; 6];
            let mut serr_eq = [0 as c_char; 256];
            let _ = unsafe { swe_calc_ut(jd_ut, body_id, eq_iflag, xx_eq.as_mut_ptr(), serr_eq.as_mut_ptr()) };
            (l, b, r, v, xx_eq)
        } else {
            match eval_single_asteroid_raw(jd_ut, body_id, planet_iflag, eq_iflag) {
                Ok((xx_ecl, xx_eq)) => (xx_ecl[0], xx_ecl[1], xx_ecl[2], xx_ecl[3], xx_eq),
                Err(e) => {
                    if oob_err.is_none() {
                        oob_err = Some(e);
                    }
                    continue;
                }
            }
        };

        raw_lon = mod_360(raw_lon - wheel_shift);
        if harmonic_h > 1 {
            raw_lon = mod_360(raw_lon * harmonic);
            speed_lon *= harmonic;
        }
        let z = ZodiacPosition::from_lon(raw_lon);
        let h = house_for_longitude(raw_lon, hsys_char, chart.asc, &cusps13);
        let contacts = if include_contacts {
            detect_contacts(&chart, body_id, raw_lon, speed_lon, max_orb, aspect_mode)
        } else {
            Vec::new()
        };
        let deg_in_sign = z.degrees as f64 + z.minutes as f64 / 60.0 + z.seconds as f64 / 3600.0;
        let sign_idx = z.sign as usize;
        let sabian = sabian_for_longitude(raw_lon);
        asteroids.push(AnalyzedAsteroid {
            body_id,
            mpc_number: meta.mpc_number,
            naif_id: meta.naif_id,
            name: meta.name.to_string(),
            glyph: asteroid_glyph(meta.mpc_number)
                .map(str::to_string)
                .unwrap_or_else(|| format!("#{}", meta.mpc_number)),
            orbit_class: meta.orbit_class.as_str().to_string(),
            lon: raw_lon,
            lat: raw_lat,
            dist_au,
            speed_lon,
            is_retrograde: speed_lon < 0.0,
            sign: sign_idx as u8,
            sign_name: SIGN_NAMES[sign_idx].to_string(),
            deg_in_sign,
            formatted_lon: format!("{}°{:02}' {}", z.degrees, z.minutes, SIGN_NAMES[sign_idx]),
            house: h,
            ra: mod_360(xx_eq[0]),
            dec: xx_eq[1],
            is_out_of_bounds: xx_eq[1].abs() > eps_true,
            sabian_index: sabian.index,
            contacts,
        });
    }

    let coverage_ok = !asteroids.is_empty() && in_coverage;
    let coverage_note = if asteroids.is_empty() && oob_err.is_some() {
        oob_err
    } else if !in_coverage {
        Some("NASA NAIF 300-asteroid kernel covers 1799-12-30 to 2199-12-13 TDB.".to_string())
    } else {
        None
    };

    Ok(AsteroidAnalysisResult {
        jd_ut,
        zodiac_mode: chart.zodiac_mode,
        ayanamsa_deg: chart.ayanamsa_deg,
        tier_used,
        orb_deg: max_orb,
        conjunctions_only: conj_only,
        total_catalog_count: AST300_RAW_TABLE.len(),
        coverage_available: coverage_ok,
        coverage_note,
        asteroids,
    })
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScannedAsteroidHit {
    pub body_id: i32,
    pub mpc_number: u32,
    pub name: String,
    pub glyph: String,
    pub orbit_class: String,
    pub asteroid_lon: f64,
    pub formatted_lon: String,
    pub is_retrograde: bool,
    pub house: u8,
    pub contact: AsteroidContact,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AsteroidScanResult {
    pub jd_ut: f64,
    pub zodiac_mode: String,
    pub max_orb_deg: f64,
    pub aspect_mode: String,
    pub coverage_available: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub coverage_note: Option<String>,
    pub total_scanned: usize,
    pub hits: Vec<ScannedAsteroidHit>,
}

/// Scans all 300 NASA asteroids against a chart and returns the tightest aspect hits (`top_n`).
#[allow(clippy::too_many_arguments)]
pub fn scan_chart_asteroids(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: &str,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&laminar_one::sidereal::SiderealConfig>,
    options: Option<&DefaultChartSettings>,
    max_orb_deg: Option<f64>,
    aspect_mode: Option<&str>,
    top_n: Option<usize>,
) -> Result<AsteroidScanResult, String> {
    let orb = max_orb_deg.unwrap_or(1.5).clamp(0.05, 5.0);
    let mode = match aspect_mode
        .map(str::trim)
        .unwrap_or("conjunction")
        .to_ascii_lowercase()
        .as_str()
    {
        "hard" => "hard",
        "major" | "all_major" => "major",
        _ => "conjunction",
    };
    let conj_only = mode == "conjunction";
    let res = compute_asteroids(
        jd_ut,
        lat,
        lon,
        hsys,
        sidereal_ayanamsa,
        sidereal_config,
        options,
        &[],
        Some("all_300"),
        &[],
        Some(orb),
        Some(conj_only),
        &[],
        true,
    )?;

    // If aspect_mode == "hard" and compute_asteroids ran "major", filter cleanly
    let mut hits: Vec<ScannedAsteroidHit> = Vec::new();
    for a in &res.asteroids {
        for c in &a.contacts {
            if mode == "hard" && !matches!(c.aspect_deg as i32, 0 | 90 | 180) {
                continue;
            }
            hits.push(ScannedAsteroidHit {
                body_id: a.body_id,
                mpc_number: a.mpc_number,
                name: a.name.clone(),
                glyph: a.glyph.clone(),
                orbit_class: a.orbit_class.clone(),
                asteroid_lon: a.lon,
                formatted_lon: a.formatted_lon.clone(),
                is_retrograde: a.is_retrograde,
                house: a.house,
                contact: c.clone(),
            });
        }
    }
    hits.sort_by(|a, b| a.contact.orb_deg.total_cmp(&b.contact.orb_deg));
    if let Some(limit) = top_n {
        hits.truncate(limit.max(1));
    }

    Ok(AsteroidScanResult {
        jd_ut: res.jd_ut,
        zodiac_mode: res.zodiac_mode,
        max_orb_deg: orb,
        aspect_mode: mode.to_string(),
        coverage_available: res.coverage_available,
        coverage_note: res.coverage_note,
        total_scanned: res.asteroids.len(),
        hits,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn catalog_canonical_ids_and_specs() {
        assert_eq!(AST300_RAW_TABLE.len(), 300);
        assert_eq!(canonical_body_id(SE_AST_OFFSET as i32 + 1), SE_CERES as i32);
        assert_eq!(canonical_body_id(SE_AST_OFFSET as i32 + 4), SE_VESTA as i32);
        assert_eq!(canonical_body_id(SE_AST_OFFSET as i32 + 433), 10433);
        assert_eq!(parse_asteroid_spec("Eros").unwrap(), 10433);
        assert_eq!(parse_asteroid_spec("#433").unwrap(), 10433);
        assert_eq!(parse_asteroid_spec("Ceres").unwrap(), SE_CERES as i32);
        assert_eq!(list_asteroid_catalog(Some("goddess_4"), None, None, None).len(), 4);
        assert_eq!(list_asteroid_catalog(Some("all_300"), None, None, None).len(), 300);
    }

    #[test]
    fn descendant_and_ic_contacts_only_when_oppositions_are_off() {
        let chart = crate::analysis::compute_full_chart_analysis_with_options(
            2451545.0, 40.7128, -74.006, "W", None, None, &[0, 1], None,
        )
        .expect("chart");
        let names = |mode: &str| -> Vec<(String, String)> {
            detect_contacts(&chart, 17, chart.dsc, 0.0, 1.0, mode)
                .into_iter()
                .map(|c| (c.target_name, c.aspect_name))
                .collect()
        };
        let conj = names("conjunction");
        assert!(conj.iter().any(|(t, _)| t == "Descendant"), "{conj:?}");
        let hard = names("hard");
        assert!(!hard.iter().any(|(t, _)| t == "Descendant"), "{hard:?}");
        assert!(hard.iter().any(|(t, a)| t == "Ascendant" && a == "Opposition"), "{hard:?}");
    }

    #[test]
    fn compute_asteroids_j2000_no_self_contact_and_coverage_limits() {
        let j2000 = 2451545.0;
        let res = compute_asteroids(
            j2000,
            40.7128,
            -74.006,
            "W",
            None,
            None,
            None,
            &[0, 1, SE_CERES as i32],
            Some("goddess_4"),
            &[],
            Some(2.0),
            Some(false),
            &[10433],
            true,
        )
        .unwrap();
        assert!(res.coverage_available);
        assert_eq!(res.asteroids.len(), 5);
        let ceres = res.asteroids.iter().find(|a| a.mpc_number == 1).unwrap();
        assert!(!ceres.contacts.iter().any(|c| c.target_name == "Ceres"));

        // Year 1790 is outside ast300_cheb.bin (1799-12-30..2199-12-13) for minor planet #433 Eros
        let res_oob = compute_asteroids(
            2374836.5,
            40.7128,
            -74.006,
            "W",
            None,
            None,
            None,
            &[],
            Some("pinned_only"),
            &[],
            Some(1.5),
            Some(true),
            &[10433],
            true,
        )
        .unwrap();
        assert!(!res_oob.coverage_available);
        assert!(res_oob.asteroids.is_empty());
        assert!(res_oob.coverage_note.is_some());
    }

    #[test]
    fn scan_all_300_asteroids_j2000() {
        let scan = scan_chart_asteroids(
            2451545.0,
            40.7128,
            -74.006,
            "W",
            None,
            None,
            None,
            Some(1.5),
            Some("major"),
            Some(15),
        )
        .unwrap();
        assert!(scan.coverage_available);
        assert_eq!(scan.total_scanned, 300);
        for w in scan.hits.windows(2) {
            assert!(w[0].contact.orb_deg <= w[1].contact.orb_deg + 1e-12);
        }
    }
}
