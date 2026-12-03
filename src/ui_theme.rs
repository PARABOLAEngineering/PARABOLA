//! Cross-layer PARABOLA Theme Registry, Apple-Inspired Presets,
//! Colorblind-Safe Palettes, WCAG 2.1 Contrast Auditing & UI Preferences Vault.

use std::fs;
use std::path::{Path, PathBuf};

use laminar_one::bindings::{
    SE_ADMETOS, SE_APOLLON, SE_CERES, SE_CHIRON, SE_CUPIDO, SE_HADES, SE_INTP_APOG, SE_JUNO,
    SE_JUPITER, SE_KRONOS, SE_MARS, SE_MEAN_APOG, SE_MEAN_NODE, SE_MERCURY, SE_MOON, SE_NEPTUNE,
    SE_OSCU_APOG, SE_PALLAS, SE_PHOLUS, SE_PLUTO, SE_POSEIDON, SE_SATURN, SE_SUN, SE_TRUE_NODE,
    SE_URANUS, SE_VENUS, SE_VESTA, SE_VULKANUS, SE_WHITE_MOON, SE_ZEUS,
};
use serde::{Deserialize, Serialize};

use crate::accessibility::AccessibilityPreferences;
use crate::bodies::{DEFAULT_BODY_IDS, SOUTH_NODE_ID};
use crate::cases::resolve_vault_cases_dir;
use crate::ops::HouseSystem;

pub const DEFAULT_THEME_ID: &str = "cupertino_dark";
pub const RELEASE_CASTING_ENABLED: bool = false;
pub const RELEASE_KNOWLEDGE_LIBRARY_ENABLED: bool = true;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct DeveloperPreferences {
    #[serde(default)]
    pub developer_options_enabled: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FeatureGates {
    pub casting_enabled: bool,
    pub knowledge_library_enabled: bool,
    pub developer_tools_enabled: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ThemePalette {
    pub id: String,
    pub name: String,
    pub subtitle: String,
    #[serde(default)]
    pub is_builtin: bool,
    #[serde(default = "default_true_flag")]
    pub is_dark: bool,
    #[serde(default)]
    pub is_colorblind_safe: bool,
    #[serde(default = "default_surface_style")]
    pub surface_style: String, // "apple_frosted" | "flat_high_contrast" | "classic_observatory"
    #[serde(default = "default_corner_radius")]
    pub corner_radius: f64,
    #[serde(default)]
    pub use_aspect_dash_patterns: bool,
    pub background: String,
    pub app_bar_surface: String,
    pub surface: String,
    pub surface_highlight: String,
    pub primary: String,
    pub secondary: String,
    pub text: String,
    pub text_muted: String,
    pub gold: String,
    pub warning: String,
    pub error: String,
    pub success: String,
    pub border: String,
    pub fire_element: String,
    pub earth_element: String,
    pub air_element: String,
    pub water_element: String,
    pub aspect_conjunction: String,
    pub aspect_opposition: String,
    pub aspect_trine: String,
    pub aspect_square: String,
    pub aspect_sextile: String,
    pub aspect_quincunx: String,
}

fn default_true_flag() -> bool {
    crate::serde_defaults::default_true()
}

crate::define_serde_defaults! {
    default_surface_style: String = "apple_frosted".to_string();
    default_corner_radius: f64 = 16.0;
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ThemeContrastReport {
    pub theme_id: String,
    pub text_on_background: f64,
    pub text_on_surface: f64,
    pub muted_on_surface: f64,
    pub primary_on_surface: f64,
    pub wcag_aa_normal: bool,
    pub wcag_aaa_normal: bool,
    pub warnings: Vec<String>,
}

fn default_enabled_lenses() -> Vec<String> {
    vec![
        "astronomy".to_string(),
        "hellenistic".to_string(),
        "medieval".to_string(),
        "vedic".to_string(),
        "modern".to_string(),
        "uranian".to_string(),
        "mundane".to_string(),
        "personal".to_string(),
    ]
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KnowledgeLensPreferences {
    #[serde(default = "default_true_flag")]
    pub show_all_lenses: bool,
    #[serde(default = "default_enabled_lenses")]
    pub enabled_lenses: Vec<String>,
}

impl Default for KnowledgeLensPreferences {
    fn default() -> Self {
        Self {
            show_all_lenses: true,
            enabled_lenses: default_enabled_lenses(),
        }
    }
}

fn sanitize_choice(raw: &str, allowed: &[&str], fallback: fn() -> String) -> String {
    let norm = raw.trim().to_ascii_lowercase();
    if allowed.contains(&norm.as_str()) { norm } else { fallback() }
}

fn clamp_finite_or(val: f64, min: f64, max: f64, fallback: f64) -> f64 {
    if val.is_finite() { val.clamp(min, max) } else { fallback }
}

fn dedup_lower_strings(items: Vec<String>) -> Vec<String> {
    let mut out = Vec::new();
    for raw in items {
        let clean = raw.trim().to_ascii_lowercase();
        if !clean.is_empty() && !out.contains(&clean) {
            out.push(clean);
        }
    }
    out
}

impl KnowledgeLensPreferences {
    pub fn sanitized(mut self) -> Self {
        self.enabled_lenses = dedup_lower_strings(self.enabled_lenses);
        self
    }
}

pub const ALL_TIMELINE_LENSES: &[&str] = &[
    "transits",
    "zr_spirit",
    "zr_fortune",
    "progressions",
    "solar_arc",
    "profections",
];

fn default_timeline_lenses() -> Vec<String> {
    vec!["transits".to_string()]
}

pub fn normalize_timeline_lens_id(raw: &str) -> Option<String> {
    let clean = raw.trim().to_ascii_lowercase().replace('-', "_");
    match clean.as_str() {
        "transits" | "transit" | "natal_transits" => Some("transits".to_string()),
        "zr_spirit" | "spirit" | "zr" | "zodiacal_releasing" => Some("zr_spirit".to_string()),
        "zr_fortune" | "fortune" => Some("zr_fortune".to_string()),
        "progressions" | "progression" | "secondary_progressions" | "prog" => {
            Some("progressions".to_string())
        }
        "solar_arc" | "sa" | "solar_arcs" | "directions" => Some("solar_arc".to_string()),
        "profections" | "profection" | "firdaria" | "prof_firdaria" | "annual_profections" => {
            Some("profections".to_string())
        }
        _ => None,
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimelineLensPreferences {
    #[serde(default = "default_timeline_lenses")]
    pub enabled_lenses: Vec<String>,
}

impl Default for TimelineLensPreferences {
    fn default() -> Self {
        Self {
            enabled_lenses: default_timeline_lenses(),
        }
    }
}

impl TimelineLensPreferences {
    pub fn sanitized(mut self) -> Self {
        let mut dedup: Vec<String> = Vec::new();
        for raw in self.enabled_lenses {
            if raw.trim().eq_ignore_ascii_case("all") {
                for id in ALL_TIMELINE_LENSES {
                    let s = (*id).to_string();
                    if !dedup.contains(&s) {
                        dedup.push(s);
                    }
                }
                continue;
            }
            if let Some(norm) = normalize_timeline_lens_id(&raw)
                && !dedup.contains(&norm)
            {
                dedup.push(norm);
            }
        }
        self.enabled_lenses = dedup;
        self
    }
}

fn default_wallpaper_kind() -> String {
    "none".to_string()
}

fn default_wallpaper_preset() -> String {
    "none".to_string()
}

fn default_wallpaper_dim() -> f64 {
    0.35
}

/// Deterministic, dependency-free wallpaper id derived from its vault path.
fn wallpaper_id_for_path(path: &str) -> String {
    let hex = blake3::hash(path.as_bytes()).to_hex().to_string();
    format!("wp_{}", &hex[..12])
}

/// Trim/dedupe the wallpaper library, migrate the legacy single active
/// wallpaper into it, and cap the total at 24 entries.
fn sanitize_custom_wallpapers(
    items: Vec<CustomWallpaper>,
    active_path: Option<&str>,
) -> Vec<CustomWallpaper> {
    let mut library: Vec<CustomWallpaper> = Vec::new();
    for mut item in items {
        item.path = item.path.trim().to_string();
        if item.path.is_empty() || library.iter().any(|existing| existing.path == item.path) {
            continue;
        }
        item.id = item.id.trim().to_string();
        if item.id.is_empty() || library.iter().any(|existing| existing.id == item.id) {
            item.id = wallpaper_id_for_path(&item.path);
        }
        item.label = item
            .label
            .map(|l| l.trim().to_string())
            .filter(|l| !l.is_empty());
        library.push(item);
    }
    if let Some(active) = active_path
        && !library.iter().any(|item| item.path == active)
    {
        library.push(CustomWallpaper {
            id: wallpaper_id_for_path(active),
            path: active.to_string(),
            label: None,
        });
    }
    library.truncate(24);
    library
}

fn default_wheel_blur_sigma() -> f64 {
    14.0
}

fn default_wheel_glass_opacity() -> f64 {
    0.62
}

/// One imported custom chart wallpaper kept in the vault library.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CustomWallpaper {
    pub id: String,
    pub path: String,
    #[serde(default)]
    pub label: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartAppearancePreferences {
    #[serde(default = "default_wallpaper_kind")]
    pub wallpaper_kind: String, // "none" | "preset" | "custom_file"
    #[serde(default = "default_wallpaper_preset")]
    pub wallpaper_preset_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub custom_wallpaper_path: Option<String>,
    #[serde(default)]
    pub custom_wallpapers: Vec<CustomWallpaper>,
    #[serde(default = "default_wallpaper_dim")]
    pub wallpaper_dim: f64,
    #[serde(default)]
    pub wheel_frosted_glass: bool,
    #[serde(default = "default_wheel_blur_sigma")]
    pub wheel_blur_sigma: f64,
    #[serde(default = "default_wheel_glass_opacity")]
    pub wheel_glass_opacity: f64,
    #[serde(default)]
    pub glyphs: GlyphPreferences,
}

impl Default for ChartAppearancePreferences {
    fn default() -> Self {
        Self {
            wallpaper_kind: default_wallpaper_kind(),
            wallpaper_preset_id: default_wallpaper_preset(),
            custom_wallpaper_path: None,
            custom_wallpapers: Vec::new(),
            wallpaper_dim: default_wallpaper_dim(),
            wheel_frosted_glass: false,
            wheel_blur_sigma: default_wheel_blur_sigma(),
            wheel_glass_opacity: default_wheel_glass_opacity(),
            glyphs: GlyphPreferences::default(),
        }
    }
}

impl ChartAppearancePreferences {
    pub fn sanitized(mut self) -> Self {
        self.wallpaper_kind = match self.wallpaper_kind.trim().to_ascii_lowercase().as_str() {
            "preset" => "preset".to_string(),
            "custom_file" => "custom_file".to_string(),
            _ => "none".to_string(),
        };
        let preset_norm = self.wallpaper_preset_id.trim().to_ascii_lowercase();
        self.wallpaper_preset_id = match preset_norm.as_str() {
            "deep_sky" | "galactic_center" | "lunar_eclipse" | "solar_eclipse" | "saturn"
            | "earth_orbit" | "midnight_aurora" | "desert_joshua_tree" | "canyon_grand_canyon"
            | "moonset_yellowstone" | "lake_mcdonald" | "aurora_moon_glacier_bay"
            | "star_trails_arches" | "prairie_glacier" | "aurora_boreal_forest" => preset_norm,
            _ => "none".to_string(),
        };
        self.custom_wallpaper_path = self
            .custom_wallpaper_path
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());
        self.custom_wallpapers = sanitize_custom_wallpapers(
            std::mem::take(&mut self.custom_wallpapers),
            self.custom_wallpaper_path.as_deref(),
        );
        if self.wallpaper_kind == "custom_file" && self.custom_wallpaper_path.is_none() {
            self.wallpaper_kind = if self.wallpaper_preset_id != "none" {
                "preset".to_string()
            } else {
                "none".to_string()
            };
        }
        if self.wallpaper_kind == "preset" && self.wallpaper_preset_id == "none" {
            self.wallpaper_kind = "none".to_string();
        }
        self.wallpaper_dim = self.wallpaper_dim.clamp(0.0, 0.85);
        self.wheel_blur_sigma = self.wheel_blur_sigma.clamp(0.0, 28.0);
        self.wheel_glass_opacity = self.wheel_glass_opacity.clamp(0.25, 0.96);
        self.glyphs = std::mem::take(&mut self.glyphs).sanitized();
        self
    }
}

// ---------------------------------------------------------------------------
// Planet glyph customization
// ---------------------------------------------------------------------------

/// One body's deviation from the active glyph pack.
///
/// Resolution order is `asset` -> `text` -> pack glyph. `color` is independent
/// and applies to whichever glyph wins. Empty/absent fields mean "inherit".
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct GlyphOverride {
    #[serde(default)]
    pub body: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub text: Option<String>,
    /// Vault-relative path, e.g. `glyphs/sun_ab12cd34.png` or `.svg`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub asset: Option<String>,
    /// `#RRGGBB`. Absent means the theme's glyph colour.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub color: Option<String>,
}

impl GlyphOverride {
    fn is_empty(&self) -> bool {
        self.text.is_none() && self.asset.is_none() && self.color.is_none()
    }
}

fn default_glyph_pack() -> String {
    "classic".to_string()
}

/// The glyph packs PARABOLA ships: classic Unicode symbols, the emoji pack, and
/// emoji_paired (classic symbols tinted to their emoji's colour, emoji beside
/// them). Anything unrecognised falls back to classic.
pub const GLYPH_PACKS: &[&str] = &["classic", "emoji", "emoji_paired"];

pub fn normalize_glyph_pack(raw: &str) -> String {
    let clean = raw.trim().to_ascii_lowercase().replace('-', "_");
    match clean.as_str() {
        "emoji" | "emojis" | "emoji_pack" => "emoji".to_string(),
        "emoji_paired" | "emojipaired" | "paired" | "emoji_glyph" => "emoji_paired".to_string(),
        _ => "classic".to_string(),
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GlyphPreferences {
    /// Active glyph pack: `classic` (Unicode) or `emoji`.
    #[serde(default = "default_glyph_pack")]
    pub pack: String,
    /// Draw the Sun across its daily states and the Moon as its current phase
    /// instead of one static symbol. Applies to both packs.
    #[serde(default = "default_true_flag")]
    pub dynamic_sun_moon: bool,
    #[serde(default)]
    pub overrides: Vec<GlyphOverride>,
}

impl Default for GlyphPreferences {
    fn default() -> Self {
        Self {
            pack: default_glyph_pack(),
            dynamic_sun_moon: true,
            overrides: Vec::new(),
        }
    }
}

/// Canonical body key used in overrides: lowercase, single spaces.
fn normalize_glyph_body(raw: &str) -> Option<String> {
    let body = raw
        .trim()
        .to_ascii_lowercase()
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ");
    if body.is_empty() || body.len() > 32 {
        return None;
    }
    if !body
        .chars()
        .all(|c| c.is_ascii_alphanumeric() || c == ' ' || c == '-' || c == '_')
    {
        return None;
    }
    Some(body)
}

/// Accepts `#RRGGBB`, `RRGGBB`, `#RGB`, `#RRGGBBAA` (alpha dropped).
fn normalize_glyph_color(raw: &str) -> Option<String> {
    let hex = raw.trim().trim_start_matches('#');
    let upper = hex.to_ascii_uppercase();
    if !upper.chars().all(|c| c.is_ascii_hexdigit()) {
        return None;
    }
    match upper.len() {
        3 => {
            let mut expanded = String::with_capacity(6);
            for c in upper.chars() {
                expanded.push(c);
                expanded.push(c);
            }
            Some(format!("#{expanded}"))
        }
        6 => Some(format!("#{upper}")),
        8 => Some(format!("#{}", &upper[..6])),
        _ => None,
    }
}

/// Vault-relative glyph asset: exactly one file in `glyphs/`, png or svg.
fn normalize_glyph_asset(raw: &str) -> Option<String> {
    let path = raw.trim().replace('\\', "/");
    let rest = path.strip_prefix("glyphs/")?;
    if rest.is_empty() || rest.len() > 96 || rest.contains('/') || rest.contains("..") {
        return None;
    }
    let ext = rest.rsplit_once('.').map(|(_, e)| e.to_ascii_lowercase())?;
    if !matches!(ext.as_str(), "png" | "svg") {
        return None;
    }
    let stem_ok = rest
        .rsplit_once('.')
        .map(|(s, _)| {
            !s.is_empty()
                && s.chars()
                    .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
        })
        .unwrap_or(false);
    if !stem_ok {
        return None;
    }
    Some(format!("glyphs/{rest}"))
}

impl GlyphPreferences {
    pub fn sanitized(mut self) -> Self {
        self.pack = normalize_glyph_pack(&self.pack);
        let mut clean: Vec<GlyphOverride> = Vec::new();
        for mut ov in std::mem::take(&mut self.overrides) {
            let Some(body) = normalize_glyph_body(&ov.body) else {
                continue;
            };
            ov.body = body;
            ov.text = ov
                .text
                .map(|t| t.trim().to_string())
                .filter(|t| !t.is_empty() && t.chars().count() <= 8);
            ov.asset = ov.asset.as_deref().and_then(normalize_glyph_asset);
            ov.color = ov.color.as_deref().and_then(normalize_glyph_color);
            if ov.is_empty() {
                continue;
            }
            // Last override for a body wins; keeps the list deterministic.
            if let Some(existing) = clean.iter_mut().find(|e| e.body == ov.body) {
                *existing = ov;
            } else if clean.len() < 40 {
                clean.push(ov);
            }
        }
        self.overrides = clean;
        self
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartSettingsPresetInfo {
    pub id: String,
    pub name: String,
    pub subtitle: String,
    pub badge: String,
    pub settings: DefaultChartSettings,
}

crate::define_serde_defaults! {
    default_hsys_code: String = "W".to_string();
    default_zodiac_mode: String = "tropical".to_string();
    default_sidereal_ayanamsa_opt: Option<i32> = Some(1);
    default_sidereal_preset: String = "swiss_eph_default".to_string();
    default_coord_center: String = "geocentric".to_string();
    default_position_mode: String = "apparent".to_string();
    default_plane_mode: String = "ecliptic".to_string();
    default_harmonic_one: u16 = 1;
    default_body_preset: String = "standard".to_string();
    default_body_ids_vec: Vec<i32> = DEFAULT_BODY_IDS.to_vec();
    default_node_type: String = "true".to_string();
    default_none_str: String = "none".to_string();
    default_standard_str: String = "standard".to_string();
    default_orb_scale: f64 = 1.0;
    default_dec_orb: f64 = 1.2;
    default_lot_polarity: String = "day_night".to_string();
    default_sect_boundary: String = "horizon".to_string();
    default_dignity_tradition: String = "traditional".to_string();
    default_firdaria_night_rule: String = "abu_mashar".to_string();
    default_wheel_orientation: String = "asc_left".to_string();
    default_wheel_direction: String = "counterclockwise".to_string();
    default_deg_precision: String = "deg_min".to_string();
    default_glyph_spread: f64 = 9.5;
    default_time_precision: String = "EXACT".to_string();
    default_timeline_span: String = "rolling_5y".to_string();
    default_focus_tradition: String = "eclectic".to_string();
    default_primary_language: String = "en".to_string();
    default_tab_kind: String = "chart".to_string();
    default_tab_bar_position: String = "top".to_string();
    default_exposure_level: String = "standard".to_string();
}

pub const SUPPORTED_LANGUAGE_CODES: [&str; 15] = [
    "en", "es", "fr", "ja", "el", "ru", "ar", "pt_BR", "hi", "bn", "mr", "ta", "zh_Hans",
    "zh_Hant", "ko",
];

pub fn normalize_language_code(raw: &str) -> String {
    let cleaned = raw.trim().replace('-', "_").to_ascii_lowercase();
    match cleaned.as_str() {
        "" | "en" | "en_us" | "en_gb" | "english" => "en".to_string(),
        "es" | "es_es" | "es_419" | "spanish" | "espanol" => "es".to_string(),
        "fr" | "fr_fr" | "french" | "francais" => "fr".to_string(),
        "ja" | "jp" | "ja_jp" | "japanese" => "ja".to_string(),
        "el" | "gr" | "el_gr" | "greek" => "el".to_string(),
        "ru" | "ru_ru" | "russian" => "ru".to_string(),
        "ar" | "ar_sa" | "ar_eg" | "arabic" => "ar".to_string(),
        "pt_br" | "pt" | "pt_pt" | "portuguese" | "brazilian_portuguese" => "pt_BR".to_string(),
        "hi" | "hi_in" | "hindi" => "hi".to_string(),
        "bn" | "bn_in" | "bn_bd" | "bengali" | "bangla" => "bn".to_string(),
        "mr" | "mr_in" | "marathi" => "mr".to_string(),
        "ta" | "ta_in" | "ta_lk" | "ta_sg" | "tamil" => "ta".to_string(),
        "zh_hans" | "zh_cn" | "zh_sg" | "zh" | "zh_chs" | "chinese_simplified" => {
            "zh_Hans".to_string()
        }
        "zh_hant" | "zh_tw" | "zh_hk" | "zh_mo" | "zh_cht" | "chinese_traditional" => {
            "zh_Hant".to_string()
        }
        "ko" | "kr" | "ko_kr" | "korean" => "ko".to_string(),
        _ => "en".to_string(),
    }
}

pub fn normalize_optional_language_code(raw: Option<&str>) -> Option<String> {
    let s = raw?.trim();
    if s.is_empty()
        || s.eq_ignore_ascii_case("none")
        || s.eq_ignore_ascii_case("off")
        || s.eq_ignore_ascii_case("null")
    {
        return None;
    }
    Some(normalize_language_code(s))
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct PinnedFeatureRef {
    pub id: String,
    #[serde(default)]
    pub kind: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub label: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub target_arg: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ChartOverlayPreferences {
    #[serde(default)]
    pub antiscia_mirrors: bool,
    #[serde(default)]
    pub contra_antiscia_mirrors: bool,
    #[serde(default)]
    pub fixed_star_glyphs: bool,
    #[serde(default)]
    pub bounds_terms_ring: bool,
    #[serde(default)]
    pub nakshatra_ring: bool,
    #[serde(default)]
    pub special_lagnas: bool,
    #[serde(default)]
    pub arudha_padas: bool,
    #[serde(default)]
    pub almuten_highlight: bool,
}

fn sanitize_pinned_features(items: Vec<PinnedFeatureRef>, max_len: usize) -> Vec<PinnedFeatureRef> {
    let mut out = Vec::new();
    for mut item in items {
        item.id = item.id.trim().to_string();
        if item.id.is_empty() {
            continue;
        }
        item.kind = item.kind.trim().to_string();
        if item.kind.is_empty() {
            item.kind = "observatory_page".to_string();
        }
        item.label = item.label.map(|s| s.trim().to_string()).filter(|s| !s.is_empty());
        item.target_arg = item.target_arg.map(|s| s.trim().to_string()).filter(|s| !s.is_empty());
        if out.iter().any(|existing: &PinnedFeatureRef| existing.id == item.id && existing.target_arg == item.target_arg) {
            continue;
        }
        out.push(item);
        if out.len() >= max_len {
            break;
        }
    }
    out
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SavedWorkspaceTab {
    pub id: String,
    #[serde(default = "default_tab_kind")]
    pub kind: String,
    pub title: String,
    pub route: String,
    #[serde(default)]
    pub args_json: String,
    #[serde(default)]
    pub pinned: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub group_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub group_color: Option<String>,
    #[serde(default)]
    pub linked_time: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkspacePreferences {
    #[serde(default)]
    pub multi_tab_enabled: bool,
    #[serde(default = "default_true_flag")]
    pub multi_window_enabled: bool,
    #[serde(default = "default_true_flag")]
    pub reopen_tabs_on_startup: bool,
    #[serde(default = "default_true_flag")]
    pub link_time_across_split: bool,
    #[serde(default = "default_tab_bar_position")]
    pub tab_bar_position: String,
    #[serde(default)]
    pub saved_tabs: Vec<SavedWorkspaceTab>,
    #[serde(default)]
    pub active_tab_index: usize,
    #[serde(default = "default_exposure_level")]
    pub exposure_level: String,
    #[serde(default)]
    pub pinned_dashboard_features: Vec<PinnedFeatureRef>,
    #[serde(default)]
    pub recent_dashboard_features: Vec<PinnedFeatureRef>,
    /// "cases" (default) or "here_and_now": the live chart of this moment at
    /// the user's location opens first, with cases on their own tab.
    #[serde(default = "default_home_page")]
    pub home_page: String,
}

fn default_home_page() -> String {
    "cases".to_string()
}

impl Default for WorkspacePreferences {
    fn default() -> Self {
        Self {
            home_page: default_home_page(),
            multi_tab_enabled: false,
            multi_window_enabled: true,
            reopen_tabs_on_startup: true,
            link_time_across_split: true,
            tab_bar_position: default_tab_bar_position(),
            saved_tabs: Vec::new(),
            active_tab_index: 0,
            exposure_level: default_exposure_level(),
            pinned_dashboard_features: Vec::new(),
            recent_dashboard_features: Vec::new(),
        }
    }
}

impl WorkspacePreferences {
    pub fn sanitized(mut self) -> Self {
        if self.home_page != "here_and_now" {
            self.home_page = default_home_page();
        }
        let pos = self.tab_bar_position.trim().to_ascii_lowercase();
        self.tab_bar_position = if pos == "bottom" {
            "bottom".to_string()
        } else {
            default_tab_bar_position()
        };

        let mut clean_tabs = Vec::new();
        for mut tab in self.saved_tabs {
            tab.route = tab.route.trim().to_string();
            if tab.route.is_empty() {
                continue;
            }
            tab.id = tab.id.trim().to_string();
            if tab.id.is_empty() {
                tab.id = format!("tab_{}", clean_tabs.len() + 1);
            }
            tab.kind = tab.kind.trim().to_ascii_lowercase();
            if tab.kind.is_empty() {
                tab.kind = default_tab_kind();
            }
            tab.title = tab.title.trim().to_string();
            if tab.title.is_empty() {
                tab.title = "Tab".to_string();
            }
            tab.group_id = tab
                .group_id
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty());
            tab.group_color = tab
                .group_color
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty());
            clean_tabs.push(tab);
            if clean_tabs.len() >= 40 {
                break;
            }
        }
        self.saved_tabs = clean_tabs;
        self.active_tab_index = if self.saved_tabs.is_empty() {
            0
        } else {
            self.active_tab_index.min(self.saved_tabs.len() - 1)
        };
        self.exposure_level = sanitize_choice(
            &self.exposure_level,
            &["standard", "advanced", "research"],
            default_exposure_level,
        );
        self.pinned_dashboard_features =
            sanitize_pinned_features(self.pinned_dashboard_features, 24);
        self.recent_dashboard_features =
            sanitize_pinned_features(self.recent_dashboard_features, 12);
        self
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DefaultChartSettings {
    #[serde(default = "default_hsys_code")]
    pub house_system: String,
    #[serde(default = "default_zodiac_mode")]
    pub zodiac_mode: String,
    #[serde(default = "default_sidereal_ayanamsa_opt")]
    pub sidereal_ayanamsa: Option<i32>,
    #[serde(default = "default_sidereal_preset")]
    pub sidereal_preset: String,
    #[serde(default)]
    pub custom_zodiac_offset_deg: f64,

    #[serde(default = "default_coord_center")]
    pub coordinate_center: String,
    #[serde(default)]
    pub observer_elevation_m: f64,
    #[serde(default = "default_position_mode")]
    pub position_mode: String,
    #[serde(default = "default_plane_mode")]
    pub plane_mode: String,
    #[serde(default = "default_true_flag")]
    pub nutation_enabled: bool,
    #[serde(default = "default_harmonic_one")]
    pub harmonic_number: u16,
    #[serde(default)]
    pub parallax_moon_correction: bool,

    #[serde(default = "default_body_preset")]
    pub body_preset: String,
    #[serde(default = "default_body_ids_vec")]
    pub default_body_ids: Vec<i32>,
    /// Midpoints (virtual body IDs) added on top of any body preset.
    #[serde(default)]
    pub midpoint_body_ids: Vec<i32>,
    #[serde(default = "default_node_type")]
    pub node_type: String,
    #[serde(default)]
    pub include_south_node: bool,
    #[serde(default = "default_none_str")]
    pub lilith_type: String,
    #[serde(default)]
    pub include_major_asteroids: bool,
    #[serde(default)]
    pub include_pholus: bool,
    #[serde(default)]
    pub include_white_moon_selena: bool,
    #[serde(default)]
    pub include_uranian_tnps: bool,

    #[serde(default = "default_standard_str")]
    pub aspect_set: String,
    #[serde(default = "default_standard_str")]
    pub orb_profile: String,
    #[serde(default = "default_orb_scale")]
    pub orb_scale: f64,
    #[serde(default)]
    pub applying_only_aspects: bool,
    #[serde(default)]
    pub include_declination_aspects: bool,
    #[serde(default = "default_dec_orb")]
    pub declination_orb_deg: f64,

    #[serde(default = "default_lot_polarity")]
    pub lot_polarity_mode: String,
    #[serde(default = "default_sect_boundary")]
    pub sect_day_boundary: String,
    #[serde(default = "default_dignity_tradition")]
    pub dignity_tradition: String,
    #[serde(default)]
    pub allow_modern_master_of_nativity: bool,
    #[serde(default = "default_firdaria_night_rule")]
    pub firdaria_night_rule: String,

    #[serde(default = "default_wheel_orientation")]
    pub wheel_orientation: String,
    #[serde(default)]
    pub wheel_rotation_offset_deg: f64,
    #[serde(default = "default_wheel_direction")]
    pub wheel_direction: String,
    #[serde(default = "default_true_flag")]
    pub show_aspects_default: bool,
    #[serde(default = "default_true_flag")]
    pub show_lots_default: bool,
    #[serde(default)]
    pub show_transits_default: bool,
    #[serde(default = "default_true_flag")]
    pub show_degree_indicators_default: bool,
    #[serde(default = "default_deg_precision")]
    pub degree_label_precision: String,
    #[serde(default = "default_standard_str")]
    pub zodiac_ring_style: String,
    #[serde(default = "default_glyph_spread")]
    pub planet_glyph_spread_deg: f64,
    #[serde(default = "default_true_flag")]
    pub show_retrograde_badge: bool,
    #[serde(default = "default_true_flag")]
    pub show_oob_badge: bool,

    #[serde(default = "default_time_precision")]
    pub default_time_precision: String,
    #[serde(default = "default_timeline_span")]
    pub default_timeline_span: String,

    #[serde(default)]
    pub show_arabic_parts_default: bool,
    #[serde(default)]
    pub pinned_arabic_part_ids: Vec<String>,
    #[serde(default)]
    pub show_fixed_stars_default: bool,
    #[serde(default = "default_fixed_star_catalog")]
    pub fixed_star_catalog: String,
    #[serde(default = "default_fixed_star_orb")]
    pub fixed_star_orb_deg: f64,
    #[serde(default = "default_true_flag")]
    pub fixed_star_conjunctions_only: bool,
    #[serde(default)]
    pub pinned_fixed_star_ids: Vec<String>,
    #[serde(default)]
    pub show_asteroids_overlay_default: bool,
    #[serde(default = "default_asteroid_catalog_tier")]
    pub asteroid_catalog_tier: String,
    #[serde(default = "default_asteroid_orb")]
    pub asteroid_orb_deg: f64,
    #[serde(default = "default_true_flag")]
    pub asteroid_conjunctions_only: bool,
    #[serde(default)]
    pub pinned_asteroid_ids: Vec<i32>,
    #[serde(default)]
    pub promoted_asteroid_body_ids: Vec<i32>,

    #[serde(default = "default_chart_style")]
    pub chart_style: String,
    #[serde(default = "default_dasha_system")]
    pub dasha_system: String,
    #[serde(default = "default_dasha_year_basis")]
    pub dasha_year_basis: String,
    #[serde(default = "default_vedic_planet_label_style")]
    pub vedic_planet_label_style: String,
    #[serde(default)]
    pub show_nakshatras_default: bool,
    #[serde(default = "default_varga_division")]
    pub varga_division: String,
    #[serde(default)]
    pub varga_conventions: crate::vedic::varga::VargaConventions,
    #[serde(default)]
    pub chart_overlays: ChartOverlayPreferences,
}

crate::define_serde_defaults! {
    default_vedic_planet_label_style: String = "vedic_abbr".to_string();
    default_chart_style: String = "western_wheel".to_string();
    default_dasha_system: String = "vimshottari".to_string();
    default_dasha_year_basis: String = "tropical_365_2422".to_string();
    default_varga_division: String = "D1".to_string();
    default_fixed_star_catalog: String = "behenian_15".to_string();
    default_fixed_star_orb: f64 = 1.5;
    default_asteroid_catalog_tier: String = "goddess_4".to_string();
    default_asteroid_orb: f64 = 1.5;
}

impl Default for DefaultChartSettings {
    fn default() -> Self {
        Self {
            house_system: default_hsys_code(),
            zodiac_mode: default_zodiac_mode(),
            sidereal_ayanamsa: default_sidereal_ayanamsa_opt(),
            sidereal_preset: default_sidereal_preset(),
            custom_zodiac_offset_deg: 0.0,
            coordinate_center: default_coord_center(),
            observer_elevation_m: 0.0,
            position_mode: default_position_mode(),
            plane_mode: default_plane_mode(),
            nutation_enabled: true,
            harmonic_number: 1,
            parallax_moon_correction: false,
            body_preset: default_body_preset(),
            default_body_ids: default_body_ids_vec(),
            midpoint_body_ids: Vec::new(),
            node_type: default_node_type(),
            include_south_node: false,
            lilith_type: default_none_str(),
            include_major_asteroids: false,
            include_pholus: false,
            include_white_moon_selena: false,
            include_uranian_tnps: false,
            aspect_set: default_standard_str(),
            orb_profile: default_standard_str(),
            orb_scale: 1.0,
            applying_only_aspects: false,
            include_declination_aspects: false,
            declination_orb_deg: 1.2,
            lot_polarity_mode: default_lot_polarity(),
            sect_day_boundary: default_sect_boundary(),
            dignity_tradition: default_dignity_tradition(),
            allow_modern_master_of_nativity: false,
            firdaria_night_rule: default_firdaria_night_rule(),
            wheel_orientation: default_wheel_orientation(),
            wheel_rotation_offset_deg: 0.0,
            wheel_direction: default_wheel_direction(),
            show_aspects_default: true,
            show_lots_default: true,
            show_transits_default: false,
            show_degree_indicators_default: true,
            degree_label_precision: default_deg_precision(),
            zodiac_ring_style: default_standard_str(),
            planet_glyph_spread_deg: 9.5,
            show_retrograde_badge: true,
            show_oob_badge: true,
            default_time_precision: default_time_precision(),
            default_timeline_span: default_timeline_span(),
            show_arabic_parts_default: false,
            pinned_arabic_part_ids: Vec::new(),
            show_fixed_stars_default: false,
            fixed_star_catalog: default_fixed_star_catalog(),
            fixed_star_orb_deg: 1.5,
            fixed_star_conjunctions_only: true,
            pinned_fixed_star_ids: Vec::new(),
            show_asteroids_overlay_default: false,
            asteroid_catalog_tier: default_asteroid_catalog_tier(),
            asteroid_orb_deg: default_asteroid_orb(),
            asteroid_conjunctions_only: true,
            pinned_asteroid_ids: Vec::new(),
            promoted_asteroid_body_ids: Vec::new(),
            chart_style: default_chart_style(),
            dasha_system: default_dasha_system(),
            dasha_year_basis: default_dasha_year_basis(),
            vedic_planet_label_style: default_vedic_planet_label_style(),
            show_nakshatras_default: false,
            varga_division: default_varga_division(),
            varga_conventions: crate::vedic::varga::VargaConventions::default(),
            chart_overlays: ChartOverlayPreferences::default(),
        }
    }
}

impl DefaultChartSettings {
    pub fn sanitized(mut self) -> Self {
        self.house_system = HouseSystem::from_code_str(&self.house_system)
            .map(|h| (h.code() as u8 as char).to_string())
            .unwrap_or_else(default_hsys_code);
        self.zodiac_mode = sanitize_choice(
            &self.zodiac_mode,
            &["tropical", "sidereal", "draconic", "custom_offset"],
            default_zodiac_mode,
        );
        let sp = self.sidereal_preset.trim().to_ascii_lowercase();
        self.sidereal_preset = match sp.as_str() {
            "swiss_eph_default"
            | "modern_iau_2006a"
            | "deep_time_vondrak_2011"
            | "fixed_j2000_ecliptic"
            | "fixed_b1950_ecliptic"
            | "solar_system_invariable_plane"
            | "star_locked_spica"
            | "star_locked_galactic_center" => sp,
            "true_3d" => "modern_iau_2006a".to_string(),
            "classical_projection" => "fixed_j2000_ecliptic".to_string(),
            "mean_equinox" => "deep_time_vondrak_2011".to_string(),
            "icrs_galactic" => "star_locked_galactic_center".to_string(),
            _ => default_sidereal_preset(),
        };
        self.custom_zodiac_offset_deg =
            clamp_finite_or(self.custom_zodiac_offset_deg, -180.0, 180.0, 0.0);

        self.coordinate_center = sanitize_choice(
            &self.coordinate_center,
            &["geocentric", "topocentric", "heliocentric", "barycentric"],
            default_coord_center,
        );
        self.observer_elevation_m =
            clamp_finite_or(self.observer_elevation_m, -500.0, 10000.0, 0.0);
        self.position_mode = sanitize_choice(
            &self.position_mode,
            &["apparent", "true_geometric", "astrometric"],
            default_position_mode,
        );
        self.plane_mode = sanitize_choice(
            &self.plane_mode,
            &["ecliptic", "equatorial_ra"],
            default_plane_mode,
        );
        self.harmonic_number = self.harmonic_number.clamp(1, 360);

        self.body_preset = sanitize_choice(
            &self.body_preset,
            &["standard", "classical_7", "modern_full", "uranian_tnp", "maximalist", "custom"],
            default_body_preset,
        );
        let mut clean_bodies = Vec::new();
        for id in self.default_body_ids {
            if !clean_bodies.contains(&id) {
                clean_bodies.push(id);
            }
        }
        if clean_bodies.is_empty() {
            clean_bodies = DEFAULT_BODY_IDS.to_vec();
        }
        self.default_body_ids = clean_bodies;
        self.midpoint_body_ids.retain(|&id| crate::midpoints::is_midpoint_id(id));
        self.midpoint_body_ids.dedup();

        self.node_type = sanitize_choice(&self.node_type, &["mean", "true"], default_node_type);
        self.lilith_type = sanitize_choice(
            &self.lilith_type,
            &["none", "mean", "true_osculating", "interpolated"],
            default_none_str,
        );

        self.aspect_set = sanitize_choice(
            &self.aspect_set,
            &["standard", "ptolemaic", "modern_minor", "kepler_harmonic", "whole_sign", "uranian_hard"],
            default_standard_str,
        );
        self.orb_profile = sanitize_choice(
            &self.orb_profile,
            &["standard", "tight", "wide", "luminary_boost", "hellenistic_3deg", "uranian_1_5deg", "custom"],
            default_standard_str,
        );
        self.orb_scale = clamp_finite_or(self.orb_scale, 0.25, 2.5, 1.0);
        self.declination_orb_deg = clamp_finite_or(self.declination_orb_deg, 0.2, 3.0, 1.2);

        self.lot_polarity_mode = sanitize_choice(
            &self.lot_polarity_mode,
            &["day_night", "always_day", "always_night"],
            default_lot_polarity,
        );
        self.sect_day_boundary = sanitize_choice(
            &self.sect_day_boundary,
            &["horizon", "twilight_civil", "whole_sign_above"],
            default_sect_boundary,
        );
        self.dignity_tradition = sanitize_choice(
            &self.dignity_tradition,
            &["traditional", "modern", "both"],
            default_dignity_tradition,
        );
        self.firdaria_night_rule = sanitize_choice(
            &self.firdaria_night_rule,
            &["abu_mashar", "bonatti"],
            default_firdaria_night_rule,
        );

        self.wheel_orientation = sanitize_choice(
            &self.wheel_orientation,
            &["asc_left", "aries_left", "mc_top", "asc_top", "south_up", "custom"],
            default_wheel_orientation,
        );
        self.wheel_rotation_offset_deg = if self.wheel_rotation_offset_deg.is_finite() {
            self.wheel_rotation_offset_deg.rem_euclid(360.0).clamp(0.0, 359.0)
        } else {
            0.0
        };
        self.wheel_direction = sanitize_choice(
            &self.wheel_direction,
            &["counterclockwise", "clockwise"],
            default_wheel_direction,
        );
        self.degree_label_precision = sanitize_choice(
            &self.degree_label_precision,
            &["deg_min", "deg_only", "deg_sign_min", "decimal"],
            default_deg_precision,
        );
        self.zodiac_ring_style = sanitize_choice(
            &self.zodiac_ring_style,
            &["standard", "element_tint", "decans", "bounds_egyptian", "nakshatras"],
            default_standard_str,
        );
        self.planet_glyph_spread_deg = clamp_finite_or(self.planet_glyph_spread_deg, 5.0, 16.0, 9.5);

        let tp = self.default_time_precision.trim().to_ascii_uppercase();
        self.default_time_precision = match tp.as_str() {
            "EXACT" | "NOON" | "SUNRISE" | "UNKNOWN" => tp,
            _ => default_time_precision(),
        };
        self.default_timeline_span = sanitize_choice(
            &self.default_timeline_span,
            &["rolling_1y", "rolling_5y", "rolling_10y", "life_120y"],
            default_timeline_span,
        );

        let fsc = self.fixed_star_catalog.trim().to_ascii_lowercase();
        self.fixed_star_catalog = match fsc.as_str() {
            "royal" | "royal_4" | "royal4" => "royal_4".to_string(),
            "behenian" | "behenian_15" | "behenian15" => "behenian_15".to_string(),
            "major" | "major_30" | "major30" | "standard" => "major_30".to_string(),
            "all" | "full" | "extended" => "all".to_string(),
            _ => default_fixed_star_catalog(),
        };
        self.fixed_star_orb_deg =
            clamp_finite_or(self.fixed_star_orb_deg, 0.5, 3.0, default_fixed_star_orb());
        self.pinned_arabic_part_ids = dedup_lower_strings(self.pinned_arabic_part_ids);
        self.pinned_fixed_star_ids = dedup_lower_strings(self.pinned_fixed_star_ids);
        self.asteroid_catalog_tier =
            crate::asteroids::normalize_asteroid_tier(Some(&self.asteroid_catalog_tier));
        self.asteroid_orb_deg =
            clamp_finite_or(self.asteroid_orb_deg, 0.25, 5.0, default_asteroid_orb());
        self.pinned_asteroid_ids = sanitize_asteroid_id_list(self.pinned_asteroid_ids, 300);
        self.promoted_asteroid_body_ids = sanitize_asteroid_id_list(
            self.promoted_asteroid_body_ids,
            crate::asteroids::MAX_PROMOTED_ASTEROIDS,
        );

        self.chart_style = sanitize_choice(
            &self.chart_style,
            &["western_wheel", "vedic_north", "vedic_south"],
            default_chart_style,
        );
        self.dasha_system = sanitize_choice(
            &self.dasha_system,
            &["vimshottari", "yogini"],
            default_dasha_system,
        );
        self.dasha_year_basis = crate::dasha::DashaYearBasis::parse_loose(&self.dasha_year_basis)
            .map(|b| b.id().to_string())
            .unwrap_or_else(|_| default_dasha_year_basis());
        let vls = self.vedic_planet_label_style.trim().to_ascii_lowercase();
        self.vedic_planet_label_style = match vls.as_str() {
            "vedic_abbr" | "vedic" => "vedic_abbr".to_string(),
            "western_glyphs" | "western" | "glyphs" => "western_glyphs".to_string(),
            "both" => "both".to_string(),
            _ => default_vedic_planet_label_style(),
        };
        self.varga_division =
            crate::vedic::varga::normalize_varga_code(Some(&self.varga_division));

        self
    }

    pub fn effective_body_ids(&self) -> Vec<i32> {
        let classical_7 = vec![
            SE_SUN as i32,
            SE_MOON as i32,
            SE_MERCURY as i32,
            SE_VENUS as i32,
            SE_MARS as i32,
            SE_JUPITER as i32,
            SE_SATURN as i32,
        ];
        let north_node_id = if self.node_type == "mean" {
            SE_MEAN_NODE as i32
        } else {
            SE_TRUE_NODE as i32
        };

        let mut ids: Vec<i32> = match self.body_preset.as_str() {
            "classical_7" => classical_7,
            "modern_full" => {
                let mut v = DEFAULT_BODY_IDS.to_vec();
                v.extend_from_slice(&[
                    north_node_id,
                    SE_OSCU_APOG as i32,
                    SE_CERES as i32,
                    SE_PALLAS as i32,
                    SE_JUNO as i32,
                    SE_VESTA as i32,
                ]);
                v
            }
            "uranian_tnp" => vec![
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
                north_node_id,
                SE_CUPIDO as i32,
                SE_HADES as i32,
                SE_ZEUS as i32,
                SE_KRONOS as i32,
                SE_APOLLON as i32,
                SE_ADMETOS as i32,
                SE_VULKANUS as i32,
                SE_POSEIDON as i32,
            ],
            "maximalist" => vec![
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
                north_node_id,
                SOUTH_NODE_ID,
                SE_OSCU_APOG as i32,
                SE_WHITE_MOON as i32,
                SE_CHIRON as i32,
                SE_PHOLUS as i32,
                SE_CERES as i32,
                SE_PALLAS as i32,
                SE_JUNO as i32,
                SE_VESTA as i32,
                SE_CUPIDO as i32,
                SE_HADES as i32,
                SE_ZEUS as i32,
                SE_KRONOS as i32,
                SE_APOLLON as i32,
                SE_ADMETOS as i32,
                SE_VULKANUS as i32,
                SE_POSEIDON as i32,
            ],
            "custom" => self
                .default_body_ids
                .iter()
                .map(|&id| crate::asteroids::canonical_body_id(id))
                .collect(),
            _ => DEFAULT_BODY_IDS.to_vec(),
        };

        // Respect node_type swap when either North Node is already present
        if self.node_type == "mean" {
            for slot in &mut ids {
                if *slot == SE_TRUE_NODE as i32 {
                    *slot = SE_MEAN_NODE as i32;
                }
            }
        } else {
            for slot in &mut ids {
                if *slot == SE_MEAN_NODE as i32 {
                    *slot = SE_TRUE_NODE as i32;
                }
            }
        }

        let mut push_unique = |raw_id: i32| {
            let id = crate::asteroids::canonical_body_id(raw_id);
            if !ids.contains(&id) {
                ids.push(id);
            }
        };

        for &id in &self.midpoint_body_ids {
            push_unique(id);
        }
        if self.include_south_node {
            push_unique(north_node_id);
            push_unique(SOUTH_NODE_ID);
        }
        match self.lilith_type.as_str() {
            "mean" => push_unique(SE_MEAN_APOG as i32),
            "true_osculating" => push_unique(SE_OSCU_APOG as i32),
            "interpolated" => push_unique(SE_INTP_APOG as i32),
            _ => {}
        }
        if self.include_major_asteroids {
            for id in [SE_CERES, SE_PALLAS, SE_JUNO, SE_VESTA] {
                push_unique(id as i32);
            }
        }
        if self.include_pholus {
            push_unique(SE_PHOLUS as i32);
        }
        if self.include_white_moon_selena {
            push_unique(SE_WHITE_MOON as i32);
        }
        if self.include_uranian_tnps {
            for id in [
                SE_CUPIDO,
                SE_HADES,
                SE_ZEUS,
                SE_KRONOS,
                SE_APOLLON,
                SE_ADMETOS,
                SE_VULKANUS,
                SE_POSEIDON,
            ] {
                push_unique(id as i32);
            }
        }
        for &id in &self.promoted_asteroid_body_ids {
            push_unique(id);
        }

        if ids.is_empty() {
            DEFAULT_BODY_IDS.to_vec()
        } else {
            ids
        }
    }
}

pub fn builtin_chart_settings_presets() -> Vec<ChartSettingsPresetInfo> {
    let std = DefaultChartSettings::default();

    let hellenistic = DefaultChartSettings {
        house_system: "W".to_string(),
        zodiac_mode: "tropical".to_string(),
        body_preset: "classical_7".to_string(),
        node_type: "true".to_string(),
        include_south_node: true,
        aspect_set: "whole_sign".to_string(),
        orb_profile: "hellenistic_3deg".to_string(),
        lot_polarity_mode: "day_night".to_string(),
        sect_day_boundary: "horizon".to_string(),
        dignity_tradition: "traditional".to_string(),
        firdaria_night_rule: "abu_mashar".to_string(),
        zodiac_ring_style: "bounds_egyptian".to_string(),
        ..DefaultChartSettings::default()
    };

    let vedic = DefaultChartSettings {
        house_system: "W".to_string(),
        zodiac_mode: "sidereal".to_string(),
        sidereal_ayanamsa: Some(1),
        sidereal_preset: "swiss_eph_default".to_string(),
        parallax_moon_correction: true,
        body_preset: "classical_7".to_string(),
        node_type: "true".to_string(),
        include_south_node: true,
        aspect_set: "whole_sign".to_string(),
        dignity_tradition: "traditional".to_string(),
        zodiac_ring_style: "decans".to_string(),
        show_lots_default: false,
        chart_style: "vedic_north".to_string(),
        dasha_system: "vimshottari".to_string(),
        show_nakshatras_default: true,
        ..DefaultChartSettings::default()
    };

    let modern = DefaultChartSettings {
        house_system: "P".to_string(),
        zodiac_mode: "tropical".to_string(),
        body_preset: "modern_full".to_string(),
        lilith_type: "true_osculating".to_string(),
        include_major_asteroids: true,
        aspect_set: "modern_minor".to_string(),
        orb_profile: "standard".to_string(),
        dignity_tradition: "both".to_string(),
        zodiac_ring_style: "element_tint".to_string(),
        ..DefaultChartSettings::default()
    };

    let uranian = DefaultChartSettings {
        house_system: "X".to_string(),
        zodiac_mode: "tropical".to_string(),
        harmonic_number: 4,
        body_preset: "uranian_tnp".to_string(),
        node_type: "mean".to_string(),
        include_uranian_tnps: true,
        aspect_set: "uranian_hard".to_string(),
        orb_profile: "uranian_1_5deg".to_string(),
        wheel_orientation: "aries_left".to_string(),
        show_lots_default: false,
        ..DefaultChartSettings::default()
    };

    let astronomer = DefaultChartSettings {
        house_system: "M".to_string(),
        zodiac_mode: "tropical".to_string(),
        coordinate_center: "topocentric".to_string(),
        position_mode: "true_geometric".to_string(),
        parallax_moon_correction: true,
        body_preset: "modern_full".to_string(),
        include_pholus: true,
        include_declination_aspects: true,
        declination_orb_deg: 1.0,
        orb_profile: "tight".to_string(),
        wheel_orientation: "mc_top".to_string(),
        degree_label_precision: "decimal".to_string(),
        ..DefaultChartSettings::default()
    };

    let draconic = DefaultChartSettings {
        house_system: "W".to_string(),
        zodiac_mode: "draconic".to_string(),
        harmonic_number: 5,
        body_preset: "standard".to_string(),
        node_type: "true".to_string(),
        include_south_node: true,
        include_white_moon_selena: true,
        aspect_set: "kepler_harmonic".to_string(),
        wheel_orientation: "south_up".to_string(),
        zodiac_ring_style: "decans".to_string(),
        ..DefaultChartSettings::default()
    };

    vec![
        ChartSettingsPresetInfo {
            id: "parabola_standard".to_string(),
            name: "PARABOLA Standard".to_string(),
            subtitle: "Tropical Whole Sign, Sun–Pluto + Chiron, classic Hermetic Lots".to_string(),
            badge: "DEFAULT".to_string(),
            settings: std,
        },
        ChartSettingsPresetInfo {
            id: "hellenistic_purist".to_string(),
            name: "Hellenistic Purist".to_string(),
            subtitle: "Whole Sign, Classical 7 + Nodes, Whole-Sign Aspects, Egyptian Bounds".to_string(),
            badge: "ANCIENT".to_string(),
            settings: hellenistic,
        },
        ChartSettingsPresetInfo {
            id: "vedic_jyotish".to_string(),
            name: "Jyotish / Sidereal".to_string(),
            subtitle: "Lahiri Ayanamsa, North/South Vedic Square, Rahu/Ketu & Vimshottari Dashas".to_string(),
            badge: "SIDEREAL".to_string(),
            settings: vedic,
        },
        ChartSettingsPresetInfo {
            id: "modern_psychological".to_string(),
            name: "Modern Psychological".to_string(),
            subtitle: "Placidus, Outers + Chiron + True Lilith + Asteroids + Minor Aspects".to_string(),
            badge: "MODERN".to_string(),
            settings: modern,
        },
        ChartSettingsPresetInfo {
            id: "uranian_cosmobiology".to_string(),
            name: "Uranian & Cosmobiology".to_string(),
            subtitle: "Meridian houses, 8 Hamburg TNPs, 4th Harmonic dial, 1.5° hard aspects".to_string(),
            badge: "URANIAN".to_string(),
            settings: uranian,
        },
        ChartSettingsPresetInfo {
            id: "astronomer_odd_lab".to_string(),
            name: "Astronomer Odd Lab".to_string(),
            subtitle: "Topocentric, True Geometric, MC Top, Declination Parallels, Decimal °".to_string(),
            badge: "ODD / LAB".to_string(),
            settings: astronomer,
        },
        ChartSettingsPresetInfo {
            id: "draconic_mystic".to_string(),
            name: "Draconic & Harmonic".to_string(),
            subtitle: "Draconic 0°♈ = North Node, H5 Quintile Harmonics, Selena, South-Up".to_string(),
            badge: "DRACONIC".to_string(),
            settings: draconic,
        },
    ]
}

pub fn chart_settings_for_preset(preset_id: &str) -> Option<DefaultChartSettings> {
    let norm = match preset_id.trim().to_ascii_lowercase().as_str() {
        "vedic" | "jyotish" => "vedic_jyotish".to_string(),
        other => other.to_string(),
    };
    builtin_chart_settings_presets()
        .into_iter()
        .find(|p| p.id == norm)
        .map(|p| p.settings)
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct InvestigatorProfile {
    #[serde(default)]
    pub display_name: String,
    #[serde(default)]
    pub handle: String,
    #[serde(default)]
    pub pronouns: String,
    #[serde(default = "default_focus_tradition")]
    pub focus_tradition: String,
    #[serde(default)]
    pub bio: String,
    #[serde(default = "default_primary_language")]
    pub primary_language: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub secondary_language: Option<String>,
    #[serde(default)]
    pub active_language: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub case_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub chart_id: Option<String>,
    #[serde(default)]
    pub prompt_completed: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub created_utc: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub updated_utc: Option<String>,
}

impl Default for InvestigatorProfile {
    fn default() -> Self {
        let primary = default_primary_language();
        Self {
            display_name: String::new(),
            handle: String::new(),
            pronouns: String::new(),
            focus_tradition: default_focus_tradition(),
            bio: String::new(),
            primary_language: primary.clone(),
            secondary_language: None,
            active_language: primary,
            case_id: None,
            chart_id: None,
            prompt_completed: false,
            created_utc: None,
            updated_utc: None,
        }
    }
}

impl InvestigatorProfile {
    pub fn effective_language(&self) -> &str {
        if self.active_language.trim().is_empty() {
            &self.primary_language
        } else {
            &self.active_language
        }
    }

    pub fn sanitized(mut self) -> Self {
        self.display_name = self.display_name.trim().to_string();
        self.handle = self.handle.trim().to_string();
        self.pronouns = self.pronouns.trim().to_string();
        let ft = self.focus_tradition.trim().to_ascii_lowercase();
        self.focus_tradition = match ft.as_str() {
            "eclectic" | "hellenistic" | "vedic" | "modern" | "medieval" | "uranian"
            | "astronomy" | "draconic" => ft,
            _ => default_focus_tradition(),
        };
        self.bio = self.bio.trim().to_string();
        self.primary_language = normalize_language_code(&self.primary_language);
        self.secondary_language = normalize_optional_language_code(self.secondary_language.as_deref())
            .filter(|sec| sec != &self.primary_language);
        let raw_active = self.active_language.trim();
        self.active_language = if raw_active.is_empty() {
            self.primary_language.clone()
        } else {
            let norm = normalize_language_code(raw_active);
            if norm == self.primary_language
                || self.secondary_language.as_deref() == Some(norm.as_str())
            {
                norm
            } else {
                self.primary_language.clone()
            }
        };
        self.case_id = self.case_id.map(|s| s.trim().to_string()).filter(|s| !s.is_empty());
        self.chart_id = self.chart_id.map(|s| s.trim().to_string()).filter(|s| !s.is_empty());
        self
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DetectedUserLocation {
    pub lat: f64,
    pub lon: f64,
    pub location_name: String,
    pub timezone: String,
    pub source: String,
    pub detected_at_utc: String,
    #[serde(default = "default_true_flag")]
    pub auto_detect_enabled: bool,
}

impl Default for DetectedUserLocation {
    fn default() -> Self {
        Self {
            lat: 51.4779,
            lon: -0.0015,
            location_name: "Greenwich Observatory".to_string(),
            timezone: "UTC".to_string(),
            source: "fallback".to_string(),
            detected_at_utc: String::new(),
            auto_detect_enabled: true,
        }
    }
}

impl DetectedUserLocation {
    pub fn sanitized(mut self) -> Self {
        if !self.lat.is_finite() || self.lat.abs() > 90.0 {
            self.lat = 51.4779;
        }
        if !self.lon.is_finite() || self.lon.abs() > 180.0 {
            self.lon = -0.0015;
        }
        self.location_name = self.location_name.trim().to_string();
        if self.location_name.is_empty() {
            self.location_name = format!("{:.2}°, {:.2}°", self.lat, self.lon);
        }
        self.timezone = self.timezone.trim().to_string();
        if self.timezone.is_empty() {
            self.timezone = "UTC".to_string();
        }
        self.source = self.source.trim().to_ascii_lowercase();
        if self.source.is_empty() {
            self.source = "detected".to_string();
        }
        self.detected_at_utc = self.detected_at_utc.trim().to_string();
        self
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UiPreferencesPayload {
    pub active_theme_id: String,
    pub active_theme: ThemePalette,
    pub themes: Vec<ThemePalette>,
    pub custom_themes: Vec<ThemePalette>,
    pub accessibility: AccessibilityPreferences,
    pub developer: DeveloperPreferences,
    pub feature_gates: FeatureGates,
    pub contrast: ThemeContrastReport,
    #[serde(default)]
    pub knowledge_lenses: KnowledgeLensPreferences,
    #[serde(default)]
    pub timeline_lenses: TimelineLensPreferences,
    #[serde(default)]
    pub chart_appearance: ChartAppearancePreferences,
    #[serde(default)]
    pub default_chart_settings: DefaultChartSettings,
    #[serde(default)]
    pub chart_settings_presets: Vec<ChartSettingsPresetInfo>,
    #[serde(default)]
    pub investigator_profile: InvestigatorProfile,
    #[serde(default)]
    pub workspace: WorkspacePreferences,
    #[serde(default = "default_exposure_level")]
    pub exposure_level: String,
    #[serde(default)]
    pub pinned_dashboard_features: Vec<PinnedFeatureRef>,
    #[serde(default)]
    pub recent_dashboard_features: Vec<PinnedFeatureRef>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub user_location: Option<DetectedUserLocation>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
struct UiPreferencesStoreFile {
    #[serde(default = "default_theme_id_fn")]
    active_theme_id: String,
    #[serde(default)]
    custom_themes: Vec<ThemePalette>,
    #[serde(default)]
    accessibility: AccessibilityPreferences,
    #[serde(default)]
    developer: DeveloperPreferences,
    #[serde(default)]
    knowledge_lenses: KnowledgeLensPreferences,
    #[serde(default)]
    timeline_lenses: TimelineLensPreferences,
    #[serde(default)]
    chart_appearance: ChartAppearancePreferences,
    #[serde(default)]
    default_chart_settings: DefaultChartSettings,
    #[serde(default)]
    investigator_profile: InvestigatorProfile,
    #[serde(default)]
    workspace: WorkspacePreferences,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    user_location: Option<DetectedUserLocation>,
}

fn default_theme_id_fn() -> String {
    DEFAULT_THEME_ID.to_string()
}

pub fn builtin_themes() -> Vec<ThemePalette> {
    vec![
        ThemePalette {
            id: "cupertino_dark".to_string(),
            name: "Cupertino Midnight".to_string(),
            subtitle: "Default Apple HIG dark surfaces, system blue & translucent chrome"
                .to_string(),
            is_builtin: true,
            is_dark: true,
            is_colorblind_safe: false,
            surface_style: "apple_frosted".to_string(),
            corner_radius: 16.0,
            use_aspect_dash_patterns: false,
            background: "#0B0C0F".to_string(),
            app_bar_surface: "#161618".to_string(),
            surface: "#1C1C1E".to_string(),
            surface_highlight: "#2C2C2E".to_string(),
            primary: "#0A84FF".to_string(),
            secondary: "#64D2FF".to_string(),
            text: "#F5F5F7".to_string(),
            text_muted: "#A1A1AA".to_string(),
            gold: "#FFD60A".to_string(),
            warning: "#FF9F0A".to_string(),
            error: "#FF453A".to_string(),
            success: "#30D158".to_string(),
            border: "#38383A".to_string(),
            fire_element: "#FF6961".to_string(),
            earth_element: "#30D158".to_string(),
            air_element: "#FFD60A".to_string(),
            water_element: "#5AC8FA".to_string(),
            aspect_conjunction: "#FFD60A".to_string(),
            aspect_opposition: "#FF453A".to_string(),
            aspect_trine: "#30D158".to_string(),
            aspect_square: "#FF6961".to_string(),
            aspect_sextile: "#64D2FF".to_string(),
            aspect_quincunx: "#BF5AF2".to_string(),
        },
        ThemePalette {
            id: "cupertino_light".to_string(),
            name: "Cupertino Daylight".to_string(),
            subtitle: "Apple HIG light grouped cards, crisp graphite typography & vibrancy"
                .to_string(),
            is_builtin: true,
            is_dark: false,
            is_colorblind_safe: false,
            surface_style: "apple_frosted".to_string(),
            corner_radius: 16.0,
            use_aspect_dash_patterns: false,
            background: "#F2F2F7".to_string(),
            app_bar_surface: "#F9F9FB".to_string(),
            surface: "#FFFFFF".to_string(),
            surface_highlight: "#E5E5EA".to_string(),
            primary: "#007AFF".to_string(),
            secondary: "#0066CC".to_string(),
            text: "#1D1D1F".to_string(),
            text_muted: "#5C5C62".to_string(),
            gold: "#B25000".to_string(),
            warning: "#C93400".to_string(),
            error: "#D70015".to_string(),
            success: "#1F7A38".to_string(),
            border: "#D1D1D6".to_string(),
            fire_element: "#D70015".to_string(),
            earth_element: "#1F7A38".to_string(),
            air_element: "#B25000".to_string(),
            water_element: "#007AFF".to_string(),
            aspect_conjunction: "#B25000".to_string(),
            aspect_opposition: "#D70015".to_string(),
            aspect_trine: "#1F7A38".to_string(),
            aspect_square: "#C93400".to_string(),
            aspect_sextile: "#007AFF".to_string(),
            aspect_quincunx: "#8944AB".to_string(),
        },
        ThemePalette {
            id: "colorblind_okabe_ito".to_string(),
            name: "Okabe–Ito Colorblind Safe".to_string(),
            subtitle:
                "Deuteranopia, protanopia & tritanopia safe palette + distinct aspect dash geometry"
                    .to_string(),
            is_builtin: true,
            is_dark: true,
            is_colorblind_safe: true,
            surface_style: "apple_frosted".to_string(),
            corner_radius: 16.0,
            use_aspect_dash_patterns: true,
            background: "#0D1117".to_string(),
            app_bar_surface: "#121822".to_string(),
            surface: "#18202C".to_string(),
            surface_highlight: "#222D3D".to_string(),
            primary: "#56B4E9".to_string(),
            secondary: "#F0E442".to_string(),
            text: "#F7FAFC".to_string(),
            text_muted: "#B0BAC9".to_string(),
            gold: "#F0E442".to_string(),
            warning: "#E69F00".to_string(),
            error: "#D55E00".to_string(),
            success: "#56B4E9".to_string(),
            border: "#364459".to_string(),
            fire_element: "#D55E00".to_string(),
            earth_element: "#E69F00".to_string(),
            air_element: "#F0E442".to_string(),
            water_element: "#56B4E9".to_string(),
            aspect_conjunction: "#F0E442".to_string(),
            aspect_opposition: "#D55E00".to_string(),
            aspect_trine: "#56B4E9".to_string(),
            aspect_square: "#E69F00".to_string(),
            aspect_sextile: "#CC79A7".to_string(),
            aspect_quincunx: "#C7D2E0".to_string(),
        },
        ThemePalette {
            id: "high_contrast_aaa".to_string(),
            name: "WCAG AAA High Contrast".to_string(),
            subtitle:
                "Maximum 21:1 text contrast, crisp borders & aspect geometry for low vision"
                    .to_string(),
            is_builtin: true,
            is_dark: true,
            is_colorblind_safe: true,
            surface_style: "flat_high_contrast".to_string(),
            corner_radius: 12.0,
            use_aspect_dash_patterns: true,
            background: "#000000".to_string(),
            app_bar_surface: "#050505".to_string(),
            surface: "#0A0A0A".to_string(),
            surface_highlight: "#1C1C1E".to_string(),
            primary: "#FFD60A".to_string(),
            secondary: "#64D2FF".to_string(),
            text: "#FFFFFF".to_string(),
            text_muted: "#E2E8F0".to_string(),
            gold: "#FFD60A".to_string(),
            warning: "#FFB340".to_string(),
            error: "#FF6961".to_string(),
            success: "#5EE685".to_string(),
            border: "#8E8E93".to_string(),
            fire_element: "#FF6961".to_string(),
            earth_element: "#FFD60A".to_string(),
            air_element: "#FFFFFF".to_string(),
            water_element: "#64D2FF".to_string(),
            aspect_conjunction: "#FFFFFF".to_string(),
            aspect_opposition: "#FF6961".to_string(),
            aspect_trine: "#64D2FF".to_string(),
            aspect_square: "#FFD60A".to_string(),
            aspect_sextile: "#FF85C0".to_string(),
            aspect_quincunx: "#D1D6DF".to_string(),
        },
        ThemePalette {
            id: "obsidian_classic".to_string(),
            name: "Obsidian Classic".to_string(),
            subtitle: "Original PARABOLA deep obsidian observatory aesthetic".to_string(),
            is_builtin: true,
            is_dark: true,
            is_colorblind_safe: false,
            surface_style: "classic_observatory".to_string(),
            corner_radius: 14.0,
            use_aspect_dash_patterns: false,
            background: "#070B12".to_string(),
            app_bar_surface: "#0A101B".to_string(),
            surface: "#0F1623".to_string(),
            surface_highlight: "#172133".to_string(),
            primary: "#5E8BFF".to_string(),
            secondary: "#7CE0F4".to_string(),
            text: "#EDF2FA".to_string(),
            text_muted: "#8E9BB5".to_string(),
            gold: "#F3C969".to_string(),
            warning: "#F0A952".to_string(),
            error: "#FF6B81".to_string(),
            success: "#3DDC97".to_string(),
            border: "#2E3A4D".to_string(),
            fire_element: "#FF6B6B".to_string(),
            earth_element: "#6BCB77".to_string(),
            air_element: "#FFD93D".to_string(),
            water_element: "#4D9FFF".to_string(),
            aspect_conjunction: "#F3C969".to_string(),
            aspect_opposition: "#FF4A6B".to_string(),
            aspect_trine: "#00E676".to_string(),
            aspect_square: "#FF6B6B".to_string(),
            aspect_sextile: "#00F0FF".to_string(),
            aspect_quincunx: "#AA88FF".to_string(),
        },
        ThemePalette {
            id: "liquid_glass".to_string(),
            name: "Liquid Glass".to_string(),
            subtitle:
                "Refractive specular glass panels, floating luminous chrome & deep prism backdrop"
                    .to_string(),
            is_builtin: true,
            is_dark: true,
            is_colorblind_safe: false,
            surface_style: "liquid_glass".to_string(),
            corner_radius: 22.0,
            use_aspect_dash_patterns: false,
            background: "#07111F".to_string(),
            app_bar_surface: "#0D1C31".to_string(),
            surface: "#12243D".to_string(),
            surface_highlight: "#1C3456".to_string(),
            primary: "#5AC8FA".to_string(),
            secondary: "#8EE3FF".to_string(),
            text: "#F5FAFF".to_string(),
            text_muted: "#AEC4DE".to_string(),
            gold: "#FFE066".to_string(),
            warning: "#FFB340".to_string(),
            error: "#FF5E7E".to_string(),
            success: "#4CE8A2".to_string(),
            border: "#67A7DB".to_string(),
            fire_element: "#FF6E7F".to_string(),
            earth_element: "#4CE8A2".to_string(),
            air_element: "#FFE066".to_string(),
            water_element: "#5AC8FA".to_string(),
            aspect_conjunction: "#FFE066".to_string(),
            aspect_opposition: "#FF5E7E".to_string(),
            aspect_trine: "#4CE8A2".to_string(),
            aspect_square: "#FF8A5B".to_string(),
            aspect_sextile: "#7CE8FF".to_string(),
            aspect_quincunx: "#C996FF".to_string(),
        },
        ThemePalette {
            id: "frosted_glass".to_string(),
            name: "Frosted Glass".to_string(),
            subtitle:
                "Heavy satin frosted acrylic panes, soft diffused blur & airy glacial surfaces"
                    .to_string(),
            is_builtin: true,
            is_dark: false,
            is_colorblind_safe: false,
            surface_style: "heavy_frosted".to_string(),
            corner_radius: 18.0,
            use_aspect_dash_patterns: false,
            background: "#E2EBF5".to_string(),
            app_bar_surface: "#EDF3FA".to_string(),
            surface: "#F4F8FD".to_string(),
            surface_highlight: "#DCE6F2".to_string(),
            primary: "#0063CC".to_string(),
            secondary: "#0E7C9E".to_string(),
            text: "#101A26".to_string(),
            text_muted: "#3D4F63".to_string(),
            gold: "#9E5300".to_string(),
            warning: "#B84000".to_string(),
            error: "#C4162A".to_string(),
            success: "#166E3F".to_string(),
            border: "#B7C8DC".to_string(),
            fire_element: "#C4162A".to_string(),
            earth_element: "#166E3F".to_string(),
            air_element: "#9E5300".to_string(),
            water_element: "#0063CC".to_string(),
            aspect_conjunction: "#9E5300".to_string(),
            aspect_opposition: "#C4162A".to_string(),
            aspect_trine: "#166E3F".to_string(),
            aspect_square: "#C24A0A".to_string(),
            aspect_sextile: "#0063CC".to_string(),
            aspect_quincunx: "#7B3FA0".to_string(),
        },
        ThemePalette {
            id: "neon_hacker".to_string(),
            name: "Neon Terminal".to_string(),
            subtitle:
                "Ultra-dark cyber console, glowing phosphor neon green & sharp terminal geometry"
                    .to_string(),
            is_builtin: true,
            is_dark: true,
            is_colorblind_safe: false,
            surface_style: "hacker_terminal".to_string(),
            corner_radius: 6.0,
            use_aspect_dash_patterns: false,
            background: "#030805".to_string(),
            app_bar_surface: "#050E08".to_string(),
            surface: "#08140C".to_string(),
            surface_highlight: "#0F2417".to_string(),
            primary: "#00FF66".to_string(),
            secondary: "#39FF14".to_string(),
            text: "#D8FFE4".to_string(),
            text_muted: "#6CE59A".to_string(),
            gold: "#C6FF00".to_string(),
            warning: "#FFB000".to_string(),
            error: "#FF2A6D".to_string(),
            success: "#00FF66".to_string(),
            border: "#1B5E34".to_string(),
            fire_element: "#FF2A6D".to_string(),
            earth_element: "#00FF66".to_string(),
            air_element: "#C6FF00".to_string(),
            water_element: "#00F0FF".to_string(),
            aspect_conjunction: "#C6FF00".to_string(),
            aspect_opposition: "#FF2A6D".to_string(),
            aspect_trine: "#00FF66".to_string(),
            aspect_square: "#FF6B00".to_string(),
            aspect_sextile: "#00F0FF".to_string(),
            aspect_quincunx: "#B967FF".to_string(),
        },
        ThemePalette {
            id: "kawaii_blossom".to_string(),
            name: "Kawaii Blossom".to_string(),
            subtitle:
                "Gentle Material 3 pink, rounded sakura cards, soft plum type & candy accents"
                    .to_string(),
            is_builtin: true,
            is_dark: false,
            is_colorblind_safe: false,
            surface_style: "apple_frosted".to_string(),
            corner_radius: 24.0,
            use_aspect_dash_patterns: false,
            background: "#FFF1F6".to_string(),
            app_bar_surface: "#FFE8F1".to_string(),
            surface: "#FFFFFF".to_string(),
            surface_highlight: "#FFE0EC".to_string(),
            primary: "#D81B60".to_string(),
            secondary: "#8E24AA".to_string(),
            text: "#3B1E2B".to_string(),
            text_muted: "#6E4C5D".to_string(),
            gold: "#A15C00".to_string(),
            warning: "#A84A00".to_string(),
            error: "#C62828".to_string(),
            success: "#1B7A43".to_string(),
            border: "#F2BDD2".to_string(),
            fire_element: "#D81B60".to_string(),
            earth_element: "#1B7A43".to_string(),
            air_element: "#A15C00".to_string(),
            water_element: "#0277BD".to_string(),
            aspect_conjunction: "#A15C00".to_string(),
            aspect_opposition: "#C62828".to_string(),
            aspect_trine: "#1B7A43".to_string(),
            aspect_square: "#C2410C".to_string(),
            aspect_sextile: "#0277BD".to_string(),
            aspect_quincunx: "#8E24AA".to_string(),
        },
        ThemePalette {
            id: "gentle_violet".to_string(),
            name: "Gentle Violet".to_string(),
            subtitle: "Soft lavender dusk, low-glare violet surfaces & warm moonlit accents".to_string(),
            is_builtin: true,
            is_dark: true,
            is_colorblind_safe: false,
            surface_style: "apple_frosted".to_string(),
            corner_radius: 20.0,
            use_aspect_dash_patterns: false,
            background: "#16121F".to_string(),
            app_bar_surface: "#1C1727".to_string(),
            surface: "#211B2E".to_string(),
            surface_highlight: "#2C2440".to_string(),
            primary: "#B9A2FF".to_string(),
            secondary: "#E3B5F5".to_string(),
            text: "#F4EFFC".to_string(),
            text_muted: "#BDB2D1".to_string(),
            gold: "#F0D08A".to_string(),
            warning: "#F3B16C".to_string(),
            error: "#FF8FA3".to_string(),
            success: "#94D9AE".to_string(),
            border: "#3E3456".to_string(),
            fire_element: "#FF9E8A".to_string(),
            earth_element: "#94D9AE".to_string(),
            air_element: "#F0D08A".to_string(),
            water_element: "#9CC8FF".to_string(),
            aspect_conjunction: "#F0D08A".to_string(),
            aspect_opposition: "#FF8FA3".to_string(),
            aspect_trine: "#94D9AE".to_string(),
            aspect_square: "#FF9E8A".to_string(),
            aspect_sextile: "#9CC8FF".to_string(),
            aspect_quincunx: "#D7A6FF".to_string(),
        },
        ThemePalette {
            id: "lilac_haze".to_string(),
            name: "Lilac Haze".to_string(),
            subtitle: "Soft lilac paper, deep plum ink & lavender light".to_string(),
            is_builtin: true,
            is_dark: false,
            is_colorblind_safe: false,
            surface_style: "apple_frosted".to_string(),
            corner_radius: 20.0,
            use_aspect_dash_patterns: false,
            background: "#F6F1FB".to_string(),
            app_bar_surface: "#F1EAF9".to_string(),
            surface: "#FFFFFF".to_string(),
            surface_highlight: "#EDE3F7".to_string(),
            primary: "#7442A8".to_string(),
            secondary: "#8E3F8C".to_string(),
            text: "#2A1B3D".to_string(),
            text_muted: "#5E4D72".to_string(),
            gold: "#8A5A00".to_string(),
            warning: "#9A4A00".to_string(),
            error: "#B3261E".to_string(),
            success: "#2E6B3F".to_string(),
            border: "#CDBDE0".to_string(),
            fire_element: "#B2402A".to_string(),
            earth_element: "#3F6B2E".to_string(),
            air_element: "#8A5A00".to_string(),
            water_element: "#1F5F99".to_string(),
            aspect_conjunction: "#8A5A00".to_string(),
            aspect_opposition: "#B3261E".to_string(),
            aspect_trine: "#2E6B3F".to_string(),
            aspect_square: "#B2402A".to_string(),
            aspect_sextile: "#1F5F99".to_string(),
            aspect_quincunx: "#7442A8".to_string(),
        },
        ThemePalette {
            id: "lilac_night".to_string(),
            name: "Lilac Night".to_string(),
            subtitle: "Aubergine dusk with pink-lilac starlight".to_string(),
            is_builtin: true,
            is_dark: true,
            is_colorblind_safe: false,
            surface_style: "apple_frosted".to_string(),
            corner_radius: 20.0,
            use_aspect_dash_patterns: false,
            background: "#1A1220".to_string(),
            app_bar_surface: "#201627".to_string(),
            surface: "#261A2F".to_string(),
            surface_highlight: "#33243F".to_string(),
            primary: "#D4B3F5".to_string(),
            secondary: "#F2B8E0".to_string(),
            text: "#F7EEFB".to_string(),
            text_muted: "#C7B5D3".to_string(),
            gold: "#F2D28C".to_string(),
            warning: "#F5B27A".to_string(),
            error: "#FF94A8".to_string(),
            success: "#9EDDB4".to_string(),
            border: "#4A3858".to_string(),
            fire_element: "#FFA08C".to_string(),
            earth_element: "#9EDDB4".to_string(),
            air_element: "#F2D28C".to_string(),
            water_element: "#A3CBFF".to_string(),
            aspect_conjunction: "#F2D28C".to_string(),
            aspect_opposition: "#FF94A8".to_string(),
            aspect_trine: "#9EDDB4".to_string(),
            aspect_square: "#FFA08C".to_string(),
            aspect_sextile: "#A3CBFF".to_string(),
            aspect_quincunx: "#E0B0FF".to_string(),
        },
        ThemePalette {
            id: "sage_garden".to_string(),
            name: "Sage Garden".to_string(),
            subtitle: "Warm cream, muted sage & pressed-leaf greens".to_string(),
            is_builtin: true,
            is_dark: false,
            is_colorblind_safe: false,
            surface_style: "apple_frosted".to_string(),
            corner_radius: 20.0,
            use_aspect_dash_patterns: false,
            background: "#F5F3EA".to_string(),
            app_bar_surface: "#EEEDE1".to_string(),
            surface: "#FFFEF8".to_string(),
            surface_highlight: "#E6E9DA".to_string(),
            primary: "#3E6B4A".to_string(),
            secondary: "#5A6B2E".to_string(),
            text: "#1F2A1F".to_string(),
            text_muted: "#4C5A4B".to_string(),
            gold: "#7A5C00".to_string(),
            warning: "#8F4E00".to_string(),
            error: "#A8322A".to_string(),
            success: "#2F6B3A".to_string(),
            border: "#C3CBB2".to_string(),
            fire_element: "#A4432B".to_string(),
            earth_element: "#4C6B23".to_string(),
            air_element: "#7A5C00".to_string(),
            water_element: "#2B5E8A".to_string(),
            aspect_conjunction: "#7A5C00".to_string(),
            aspect_opposition: "#A8322A".to_string(),
            aspect_trine: "#2F6B3A".to_string(),
            aspect_square: "#A4432B".to_string(),
            aspect_sextile: "#2B5E8A".to_string(),
            aspect_quincunx: "#6E4A8C".to_string(),
        },
        ThemePalette {
            id: "ocean_depths".to_string(),
            name: "Ocean Depths".to_string(),
            subtitle: "Midnight navy, bioluminescent teal & sea glass".to_string(),
            is_builtin: true,
            is_dark: true,
            is_colorblind_safe: false,
            surface_style: "apple_frosted".to_string(),
            corner_radius: 20.0,
            use_aspect_dash_patterns: false,
            background: "#0A1621".to_string(),
            app_bar_surface: "#0E1C29".to_string(),
            surface: "#122331".to_string(),
            surface_highlight: "#1A3042".to_string(),
            primary: "#5FD4D0".to_string(),
            secondary: "#8EC9FF".to_string(),
            text: "#EAF4FA".to_string(),
            text_muted: "#A9C0CF".to_string(),
            gold: "#F0CF84".to_string(),
            warning: "#F5B072".to_string(),
            error: "#FF8C99".to_string(),
            success: "#7FE0B0".to_string(),
            border: "#28435A".to_string(),
            fire_element: "#FF9C86".to_string(),
            earth_element: "#7FE0B0".to_string(),
            air_element: "#F0CF84".to_string(),
            water_element: "#8EC9FF".to_string(),
            aspect_conjunction: "#F0CF84".to_string(),
            aspect_opposition: "#FF8C99".to_string(),
            aspect_trine: "#7FE0B0".to_string(),
            aspect_square: "#FF9C86".to_string(),
            aspect_sextile: "#8EC9FF".to_string(),
            aspect_quincunx: "#C9A8FF".to_string(),
        },
        ThemePalette {
            id: "desert_dawn".to_string(),
            name: "Desert Dawn".to_string(),
            subtitle: "Sunlit sand, terracotta & apricot sky".to_string(),
            is_builtin: true,
            is_dark: false,
            is_colorblind_safe: false,
            surface_style: "apple_frosted".to_string(),
            corner_radius: 20.0,
            use_aspect_dash_patterns: false,
            background: "#FBF4EA".to_string(),
            app_bar_surface: "#F6ECDD".to_string(),
            surface: "#FFFBF5".to_string(),
            surface_highlight: "#F2E3CF".to_string(),
            primary: "#A2462A".to_string(),
            secondary: "#8A5300".to_string(),
            text: "#2E1E14".to_string(),
            text_muted: "#654C3B".to_string(),
            gold: "#7D5800".to_string(),
            warning: "#8F4A00".to_string(),
            error: "#AE2A2A".to_string(),
            success: "#3A6630".to_string(),
            border: "#DEC6AA".to_string(),
            fire_element: "#A2462A".to_string(),
            earth_element: "#4F6626".to_string(),
            air_element: "#7D5800".to_string(),
            water_element: "#245E86".to_string(),
            aspect_conjunction: "#7D5800".to_string(),
            aspect_opposition: "#AE2A2A".to_string(),
            aspect_trine: "#3A6630".to_string(),
            aspect_square: "#A2462A".to_string(),
            aspect_sextile: "#245E86".to_string(),
            aspect_quincunx: "#7A4688".to_string(),
        },
        ThemePalette {
            id: "ember_noir".to_string(),
            name: "Ember Noir".to_string(),
            subtitle: "Charcoal hearth, glowing embers & smoke".to_string(),
            is_builtin: true,
            is_dark: true,
            is_colorblind_safe: false,
            surface_style: "apple_frosted".to_string(),
            corner_radius: 20.0,
            use_aspect_dash_patterns: false,
            background: "#141212".to_string(),
            app_bar_surface: "#1A1716".to_string(),
            surface: "#201C1B".to_string(),
            surface_highlight: "#2C2624".to_string(),
            primary: "#FF8A4C".to_string(),
            secondary: "#FFB070".to_string(),
            text: "#F6EEEA".to_string(),
            text_muted: "#BFB0A8".to_string(),
            gold: "#F2C86A".to_string(),
            warning: "#FFB066".to_string(),
            error: "#FF7A7A".to_string(),
            success: "#8FD9A0".to_string(),
            border: "#433834".to_string(),
            fire_element: "#FF8A4C".to_string(),
            earth_element: "#8FD9A0".to_string(),
            air_element: "#F2C86A".to_string(),
            water_element: "#8CC4FF".to_string(),
            aspect_conjunction: "#F2C86A".to_string(),
            aspect_opposition: "#FF7A7A".to_string(),
            aspect_trine: "#8FD9A0".to_string(),
            aspect_square: "#FF8A4C".to_string(),
            aspect_sextile: "#8CC4FF".to_string(),
            aspect_quincunx: "#D2A8FF".to_string(),
        },
    ]
}

pub(crate) fn parse_hex_rgba(hex: &str) -> Result<(u8, u8, u8, u8), String> {
    let raw = hex.trim().trim_start_matches('#');
    match raw.len() {
        6 => {
            let v = u32::from_str_radix(raw, 16)
                .map_err(|_| format!("Invalid hex color '{hex}'"))?;
            Ok((
                255,
                ((v >> 16) & 0xFF) as u8,
                ((v >> 8) & 0xFF) as u8,
                (v & 0xFF) as u8,
            ))
        }
        8 => {
            let v = u32::from_str_radix(raw, 16)
                .map_err(|_| format!("Invalid hex color '{hex}'"))?;
            Ok((
                ((v >> 24) & 0xFF) as u8,
                ((v >> 16) & 0xFF) as u8,
                ((v >> 8) & 0xFF) as u8,
                (v & 0xFF) as u8,
            ))
        }
        _ => Err(format!("Hex color '{hex}' must be #RRGGBB or #AARRGGBB")),
    }
}

fn normalize_hex(hex: &str) -> Result<String, String> {
    let (a, r, g, b) = parse_hex_rgba(hex)?;
    if a == 255 {
        Ok(format!("#{r:02X}{g:02X}{b:02X}"))
    } else {
        Ok(format!("#{a:02X}{r:02X}{g:02X}{b:02X}"))
    }
}

fn validate_and_normalize_theme(mut t: ThemePalette) -> Result<ThemePalette, String> {
    let clean_id: String = t
        .id
        .trim()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '_' || c == '-' {
                c.to_ascii_lowercase()
            } else {
                '_'
            }
        })
        .collect();
    if clean_id.is_empty() {
        t.id = format!(
            "custom_{}",
            chrono::Utc::now().timestamp_millis().unsigned_abs()
        );
    } else {
        t.id = clean_id;
    }
    if t.name.trim().is_empty() {
        t.name = "Custom Theme".to_string();
    } else {
        t.name = t.name.trim().to_string();
    }
    if t.subtitle.trim().is_empty() {
        t.subtitle = "User-defined PARABOLA theme".to_string();
    }
    if !t.corner_radius.is_finite() {
        t.corner_radius = 16.0;
    }
    t.corner_radius = t.corner_radius.clamp(0.0, 28.0);
    if !matches!(
        t.surface_style.as_str(),
        "apple_frosted"
            | "flat_high_contrast"
            | "classic_observatory"
            | "liquid_glass"
            | "heavy_frosted"
            | "hacker_terminal"
    ) {
        t.surface_style = "apple_frosted".to_string();
    }

    t.background = normalize_hex(&t.background)?;
    t.app_bar_surface = normalize_hex(&t.app_bar_surface)?;
    t.surface = normalize_hex(&t.surface)?;
    t.surface_highlight = normalize_hex(&t.surface_highlight)?;
    t.primary = normalize_hex(&t.primary)?;
    t.secondary = normalize_hex(&t.secondary)?;
    t.text = normalize_hex(&t.text)?;
    t.text_muted = normalize_hex(&t.text_muted)?;
    t.gold = normalize_hex(&t.gold)?;
    t.warning = normalize_hex(&t.warning)?;
    t.error = normalize_hex(&t.error)?;
    t.success = normalize_hex(&t.success)?;
    t.border = normalize_hex(&t.border)?;
    t.fire_element = normalize_hex(&t.fire_element)?;
    t.earth_element = normalize_hex(&t.earth_element)?;
    t.air_element = normalize_hex(&t.air_element)?;
    t.water_element = normalize_hex(&t.water_element)?;
    t.aspect_conjunction = normalize_hex(&t.aspect_conjunction)?;
    t.aspect_opposition = normalize_hex(&t.aspect_opposition)?;
    t.aspect_trine = normalize_hex(&t.aspect_trine)?;
    t.aspect_square = normalize_hex(&t.aspect_square)?;
    t.aspect_sextile = normalize_hex(&t.aspect_sextile)?;
    t.aspect_quincunx = normalize_hex(&t.aspect_quincunx)?;
    Ok(t)
}

fn srgb_channel_luminance(c: u8) -> f64 {
    let v = c as f64 / 255.0;
    if v <= 0.03928 {
        v / 12.92
    } else {
        ((v + 0.055) / 1.055).powf(2.4)
    }
}

fn composite_rgb(fg: (u8, u8, u8, u8), bg: (u8, u8, u8)) -> (u8, u8, u8) {
    let a = fg.0 as f64 / 255.0;
    let r = (fg.1 as f64 * a + bg.0 as f64 * (1.0 - a)).round() as u8;
    let g = (fg.2 as f64 * a + bg.1 as f64 * (1.0 - a)).round() as u8;
    let b = (fg.3 as f64 * a + bg.2 as f64 * (1.0 - a)).round() as u8;
    (r, g, b)
}

fn relative_luminance(rgb: (u8, u8, u8)) -> f64 {
    0.2126 * srgb_channel_luminance(rgb.0)
        + 0.7152 * srgb_channel_luminance(rgb.1)
        + 0.0722 * srgb_channel_luminance(rgb.2)
}

fn contrast_ratio_hex(fg_hex: &str, bg_hex: &str) -> f64 {
    let (_, br, bg, bb) = parse_hex_rgba(bg_hex).unwrap_or((255, 11, 12, 15));
    let fg_rgba = parse_hex_rgba(fg_hex).unwrap_or((255, 245, 245, 247));
    let fg_rgb = composite_rgb(fg_rgba, (br, bg, bb));
    let l1 = relative_luminance(fg_rgb);
    let l2 = relative_luminance((br, bg, bb));
    let (hi, lo) = if l1 > l2 { (l1, l2) } else { (l2, l1) };
    ((hi + 0.05) / (lo + 0.05) * 100.0).round() / 100.0
}

pub fn audit_theme_contrast(theme: &ThemePalette) -> ThemeContrastReport {
    let text_on_background = contrast_ratio_hex(&theme.text, &theme.background);
    let text_on_surface = contrast_ratio_hex(&theme.text, &theme.surface);
    let muted_on_surface = contrast_ratio_hex(&theme.text_muted, &theme.surface);
    let primary_on_surface = contrast_ratio_hex(&theme.primary, &theme.surface);

    let mut warnings = Vec::new();
    if text_on_background < 4.5 {
        warnings.push(format!(
            "Body text vs background contrast ({text_on_background:.2}:1) is below WCAG AA 4.5:1"
        ));
    }
    if text_on_surface < 4.5 {
        warnings.push(format!(
            "Body text vs card surface contrast ({text_on_surface:.2}:1) is below WCAG AA 4.5:1"
        ));
    }
    if muted_on_surface < 4.5 {
        warnings.push(format!(
            "Muted text vs card surface contrast ({muted_on_surface:.2}:1) is below WCAG AA 4.5:1"
        ));
    }
    if primary_on_surface < 3.0 {
        warnings.push(format!(
            "Primary accent vs card surface contrast ({primary_on_surface:.2}:1) is below WCAG UI 3.0:1"
        ));
    }

    ThemeContrastReport {
        theme_id: theme.id.clone(),
        text_on_background,
        text_on_surface,
        muted_on_surface,
        primary_on_surface,
        wcag_aa_normal: text_on_background >= 4.5
            && text_on_surface >= 4.5
            && muted_on_surface >= 4.5,
        wcag_aaa_normal: text_on_background >= 7.0
            && text_on_surface >= 7.0
            && muted_on_surface >= 7.0,
        warnings,
    }
}

pub fn resolve_vault_root_dir() -> PathBuf {
    let cases_dir = resolve_vault_cases_dir();
    cases_dir
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .map(Path::to_path_buf)
        .unwrap_or_else(|| PathBuf::from("PARABOLA_VAULT"))
}

fn prefs_path_in_root(vault_root: &Path) -> PathBuf {
    vault_root.join("ui_preferences.json")
}

fn load_store_file_in_root(vault_root: &Path) -> UiPreferencesStoreFile {
    let path = prefs_path_in_root(vault_root);
    if let Ok(bytes) = crate::vault_crypto::read_vault_file_bytes(vault_root, &path)
        && let Ok(raw) = String::from_utf8(bytes)
        && let Ok(mut parsed) = serde_json::from_str::<UiPreferencesStoreFile>(&raw)
    {
        parsed.accessibility = parsed.accessibility.sanitized();
        parsed.knowledge_lenses = parsed.knowledge_lenses.sanitized();
        parsed.timeline_lenses = parsed.timeline_lenses.sanitized();
        parsed.chart_appearance = parsed.chart_appearance.sanitized();
        parsed.default_chart_settings = parsed.default_chart_settings.sanitized();
        parsed.investigator_profile = parsed.investigator_profile.sanitized();
        parsed.workspace = parsed.workspace.sanitized();
        parsed.user_location = parsed.user_location.map(DetectedUserLocation::sanitized);
        return parsed;
    }
    UiPreferencesStoreFile::default()
}

fn save_store_file_in_root(
    vault_root: &Path,
    store: &UiPreferencesStoreFile,
) -> Result<(), String> {
    fs::create_dir_all(vault_root)
        .map_err(|e| format!("Could not create vault directory: {e}"))?;
    let json = serde_json::to_string_pretty(store)
        .map_err(|e| format!("Failed to serialize UI preferences: {e}"))?;
    crate::vault_crypto::write_vault_file_bytes(
        vault_root,
        &prefs_path_in_root(vault_root),
        json.as_bytes(),
    )
        .map_err(|e| format!("Failed to write UI preferences: {e}"))
}

fn materialize_payload(store: &UiPreferencesStoreFile) -> UiPreferencesPayload {
    let builtins = builtin_themes();
    let mut all_themes = builtins.clone();
    let mut customs = Vec::new();
    for mut c in store.custom_themes.clone() {
        c.is_builtin = false;
        if let Ok(norm) = validate_and_normalize_theme(c)
            && !builtins.iter().any(|b| b.id == norm.id)
        {
            all_themes.push(norm.clone());
            customs.push(norm);
        }
    }

    let active_theme = all_themes
        .iter()
        .find(|t| t.id == store.active_theme_id)
        .cloned()
        .unwrap_or_else(|| builtins[0].clone());
    let contrast = audit_theme_contrast(&active_theme);

    UiPreferencesPayload {
        active_theme_id: active_theme.id.clone(),
        active_theme,
        themes: all_themes,
        custom_themes: customs,
        accessibility: store.accessibility.clone(),
        developer: store.developer.clone(),
        feature_gates: FeatureGates {
            casting_enabled: RELEASE_CASTING_ENABLED,
            knowledge_library_enabled: RELEASE_KNOWLEDGE_LIBRARY_ENABLED,
            developer_tools_enabled: store.developer.developer_options_enabled,
        },
        contrast,
        knowledge_lenses: store.knowledge_lenses.clone(),
        timeline_lenses: store.timeline_lenses.clone(),
        chart_appearance: store.chart_appearance.clone(),
        default_chart_settings: store.default_chart_settings.clone(),
        chart_settings_presets: builtin_chart_settings_presets(),
        investigator_profile: store.investigator_profile.clone(),
        workspace: store.workspace.clone(),
        exposure_level: store.workspace.exposure_level.clone(),
        pinned_dashboard_features: store.workspace.pinned_dashboard_features.clone(),
        recent_dashboard_features: store.workspace.recent_dashboard_features.clone(),
        user_location: store.user_location.clone(),
    }
}

pub(crate) fn get_ui_preferences_in_root(vault_root: &Path) -> UiPreferencesPayload {
    let store = load_store_file_in_root(vault_root);
    materialize_payload(&store)
}

pub(crate) fn set_active_theme_in_root(
    vault_root: &Path,
    theme_id: &str,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    let builtins = builtin_themes();
    let exists = builtins.iter().any(|t| t.id == theme_id)
        || store.custom_themes.iter().any(|t| t.id == theme_id);
    if !exists {
        return Err(format!("Theme '{theme_id}' not found"));
    }
    store.active_theme_id = theme_id.to_string();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub(crate) fn save_custom_theme_in_root(
    vault_root: &Path,
    mut theme: ThemePalette,
    activate: bool,
) -> Result<UiPreferencesPayload, String> {
    let builtins = builtin_themes();
    theme.is_builtin = false;
    let mut norm = validate_and_normalize_theme(theme)?;
    if builtins.iter().any(|b| b.id == norm.id) {
        norm.id = format!("custom_{}", norm.id);
    }

    let mut store = load_store_file_in_root(vault_root);
    if let Some(slot) = store.custom_themes.iter_mut().find(|t| t.id == norm.id) {
        *slot = norm.clone();
    } else {
        store.custom_themes.push(norm.clone());
    }
    if activate {
        store.active_theme_id = norm.id.clone();
    }
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub(crate) fn delete_custom_theme_in_root(
    vault_root: &Path,
    theme_id: &str,
) -> Result<UiPreferencesPayload, String> {
    if builtin_themes().iter().any(|b| b.id == theme_id) {
        return Err(format!("Cannot delete built-in theme '{theme_id}'"));
    }
    let mut store = load_store_file_in_root(vault_root);
    let before = store.custom_themes.len();
    store.custom_themes.retain(|t| t.id != theme_id);
    if store.custom_themes.len() == before {
        return Err(format!("Custom theme '{theme_id}' not found"));
    }
    if store.active_theme_id == theme_id {
        store.active_theme_id = DEFAULT_THEME_ID.to_string();
    }
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub(crate) fn import_theme_json_in_root(
    vault_root: &Path,
    raw_json: &str,
    activate: bool,
) -> Result<UiPreferencesPayload, String> {
    let parsed: ThemePalette =
        serde_json::from_str(raw_json).map_err(|e| format!("Invalid theme JSON: {e}"))?;
    save_custom_theme_in_root(vault_root, parsed, activate)
}

pub(crate) fn set_accessibility_preferences_in_root(
    vault_root: &Path,
    prefs: AccessibilityPreferences,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    store.accessibility = prefs.sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn get_ui_preferences() -> UiPreferencesPayload {
    get_ui_preferences_in_root(&resolve_vault_root_dir())
}

pub fn set_active_theme(theme_id: &str) -> Result<UiPreferencesPayload, String> {
    set_active_theme_in_root(&resolve_vault_root_dir(), theme_id)
}

pub fn save_custom_theme(
    theme: ThemePalette,
    activate: bool,
) -> Result<UiPreferencesPayload, String> {
    save_custom_theme_in_root(&resolve_vault_root_dir(), theme, activate)
}

pub fn delete_custom_theme(theme_id: &str) -> Result<UiPreferencesPayload, String> {
    delete_custom_theme_in_root(&resolve_vault_root_dir(), theme_id)
}

pub fn import_theme_json(raw_json: &str, activate: bool) -> Result<UiPreferencesPayload, String> {
    import_theme_json_in_root(&resolve_vault_root_dir(), raw_json, activate)
}

pub fn set_accessibility_preferences(
    prefs: AccessibilityPreferences,
) -> Result<UiPreferencesPayload, String> {
    set_accessibility_preferences_in_root(&resolve_vault_root_dir(), prefs)
}

pub(crate) fn set_developer_options_in_root(
    vault_root: &Path,
    enabled: bool,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    store.developer.developer_options_enabled = enabled;
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn set_developer_options(enabled: bool) -> Result<UiPreferencesPayload, String> {
    set_developer_options_in_root(&resolve_vault_root_dir(), enabled)
}

pub(crate) fn set_knowledge_lenses_in_root(
    vault_root: &Path,
    show_all_lenses: bool,
    enabled_lenses: Vec<String>,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    store.knowledge_lenses = KnowledgeLensPreferences {
        show_all_lenses,
        enabled_lenses,
    }
    .sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn set_knowledge_lenses(
    show_all_lenses: bool,
    enabled_lenses: Vec<String>,
) -> Result<UiPreferencesPayload, String> {
    set_knowledge_lenses_in_root(&resolve_vault_root_dir(), show_all_lenses, enabled_lenses)
}

pub(crate) fn set_timeline_lenses_in_root(
    vault_root: &Path,
    enabled_lenses: Vec<String>,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    store.timeline_lenses = TimelineLensPreferences { enabled_lenses }.sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn set_timeline_lenses(
    enabled_lenses: Vec<String>,
) -> Result<UiPreferencesPayload, String> {
    set_timeline_lenses_in_root(&resolve_vault_root_dir(), enabled_lenses)
}

pub(crate) fn set_chart_appearance_in_root(
    vault_root: &Path,
    appearance: ChartAppearancePreferences,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    store.chart_appearance = appearance.sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn set_chart_appearance(
    appearance: ChartAppearancePreferences,
) -> Result<UiPreferencesPayload, String> {
    set_chart_appearance_in_root(&resolve_vault_root_dir(), appearance)
}

pub(crate) fn import_chart_wallpaper_in_root(
    vault_root: &Path,
    source_path: &str,
    label: Option<&str>,
) -> Result<UiPreferencesPayload, String> {
    const MAX_WALLPAPER_BYTES: u64 = 25 * 1024 * 1024;
    let src = Path::new(source_path.trim());
    if !src.is_file() {
        return Err(format!("Wallpaper image not found at '{}'", src.display()));
    }
    let meta = fs::metadata(src)
        .map_err(|e| format!("Failed reading wallpaper '{}': {e}", src.display()))?;
    if meta.len() == 0 {
        return Err("Wallpaper image file is empty".to_string());
    }
    if meta.len() > MAX_WALLPAPER_BYTES {
        return Err("Wallpaper image exceeds 25 MiB limit".to_string());
    }
    let ext = src
        .extension()
        .and_then(|s| s.to_str())
        .map(|s| s.trim().to_ascii_lowercase())
        .unwrap_or_default();
    if !matches!(
        ext.as_str(),
        "jpg" | "jpeg" | "png" | "webp" | "gif" | "bmp"
    ) {
        return Err(format!(
            "Unsupported wallpaper image extension '.{ext}' (expected jpg, png, webp, gif, or bmp)"
        ));
    }

    let bytes = fs::read(src)
        .map_err(|e| format!("Failed reading wallpaper bytes '{}': {e}", src.display()))?;
    let hash8 = &blake3::hash(&bytes).to_hex().to_string()[..8];
    let raw_stem = label
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .or_else(|| src.file_stem().and_then(|s| s.to_str()))
        .unwrap_or("wallpaper");
    let safe_stem: String = raw_stem
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '-' || c == '_' {
                c.to_ascii_lowercase()
            } else {
                '_'
            }
        })
        .collect::<String>()
        .trim_matches('_')
        .chars()
        .take(36)
        .collect();
    let stem = if safe_stem.is_empty() {
        "wallpaper".to_string()
    } else {
        safe_stem
    };

    let wallpapers_dir = vault_root.join("wallpapers");
    fs::create_dir_all(&wallpapers_dir)
        .map_err(|e| format!("Failed creating wallpapers directory: {e}"))?;
    let filename = format!("{stem}_{hash8}.{ext}");
    let dest = wallpapers_dir.join(&filename);
    crate::cases::write_atomic(&dest, &bytes)
        .map_err(|e| format!("Failed copying wallpaper into Vault: {e}"))?;

    let rel_path = format!("wallpapers/{filename}");
    let mut store = load_store_file_in_root(vault_root);
    if let Some(existing) = store
        .chart_appearance
        .custom_wallpapers
        .iter_mut()
        .find(|item| item.path == rel_path)
    {
        existing.label = Some(stem.clone());
    } else {
        store.chart_appearance.custom_wallpapers.push(CustomWallpaper {
            id: wallpaper_id_for_path(&rel_path),
            path: rel_path.clone(),
            label: Some(stem.clone()),
        });
    }
    store.chart_appearance.wallpaper_kind = "custom_file".to_string();
    store.chart_appearance.custom_wallpaper_path = Some(rel_path);
    store.chart_appearance = store.chart_appearance.sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn import_chart_wallpaper(
    source_path: &str,
    label: Option<&str>,
) -> Result<UiPreferencesPayload, String> {
    import_chart_wallpaper_in_root(&resolve_vault_root_dir(), source_path, label)
}

/// Absolute path of a wallpaper file, only when `rel` points into the
/// vault-owned `wallpapers/` directory used by imports.
fn vault_wallpaper_file_path(vault_root: &Path, rel: &str) -> Option<PathBuf> {
    let mut comps = Path::new(rel).components();
    match (comps.next(), comps.next(), comps.next()) {
        (
            Some(std::path::Component::Normal(dir)),
            Some(std::path::Component::Normal(file)),
            None,
        ) if dir == std::ffi::OsStr::new("wallpapers") => {
            Some(vault_root.join("wallpapers").join(file))
        }
        _ => None,
    }
}

pub(crate) fn remove_chart_wallpaper_in_root(
    vault_root: &Path,
    id: &str,
) -> Result<UiPreferencesPayload, String> {
    let key = id.trim();
    if key.is_empty() {
        return Err("RemoveChartWallpaper requires a wallpaper id".to_string());
    }
    let mut store = load_store_file_in_root(vault_root);
    let removed = {
        let library = &mut store.chart_appearance.custom_wallpapers;
        let idx = library
            .iter()
            .position(|item| item.id == key)
            .ok_or_else(|| format!("No custom wallpaper with id '{key}'"))?;
        library.remove(idx)
    };

    if let Some(file) = vault_wallpaper_file_path(vault_root, &removed.path) {
        let _ = fs::remove_file(file);
    }

    let mut appearance = std::mem::take(&mut store.chart_appearance);
    if appearance.custom_wallpaper_path.as_deref() == Some(removed.path.as_str()) {
        if let Some(next) = appearance.custom_wallpapers.first() {
            appearance.custom_wallpaper_path = Some(next.path.clone());
            appearance.wallpaper_kind = "custom_file".to_string();
        } else {
            appearance.custom_wallpaper_path = None;
            appearance.wallpaper_kind = "none".to_string();
        }
    }
    store.chart_appearance = appearance.sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn remove_chart_wallpaper(id: &str) -> Result<UiPreferencesPayload, String> {
    remove_chart_wallpaper_in_root(&resolve_vault_root_dir(), id)
}

// ---------------------------------------------------------------------------
// Glyph preferences + artwork import
// ---------------------------------------------------------------------------

pub(crate) fn set_glyph_preferences_in_root(
    vault_root: &Path,
    glyphs: GlyphPreferences,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    store.chart_appearance.glyphs = glyphs.sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn set_glyph_preferences(glyphs: GlyphPreferences) -> Result<UiPreferencesPayload, String> {
    set_glyph_preferences_in_root(&resolve_vault_root_dir(), glyphs)
}

const GLYPH_MAX_BYTES: u64 = 4 * 1024 * 1024;
const GLYPH_CANVAS_PX: u32 = 256;
const GLYPH_ART_PX: u32 = 240;

/// Converts any raster glyph into a square, tint-ready RGBA PNG.
///
/// * Artwork on a solid white/black background is converted to alpha coverage,
///   so screenshots and flat PNGs tint correctly instead of painting a block.
/// * Transparent artwork keeps its own alpha, so multi-colour SVGs/PNGs survive.
/// * The visible marks are cropped, padded and centred so every body renders at
///   a consistent optical size regardless of the source framing.
fn normalize_glyph_raster(bytes: &[u8]) -> Result<Vec<u8>, String> {
    use image::ImageEncoder;
    use image::RgbaImage;

    let decoded = image::load_from_memory(bytes)
        .map_err(|e| format!("Unsupported or corrupt glyph image: {e}"))?;
    let rgba = decoded.to_rgba8();
    let (width, height) = rgba.dimensions();
    if width == 0 || height == 0 {
        return Err("Glyph image has no pixels".to_string());
    }

    let corners = [
        (0, 0),
        (width - 1, 0),
        (0, height - 1),
        (width - 1, height - 1),
    ];
    let opaque_corners = corners
        .iter()
        .all(|&(x, y)| rgba.get_pixel(x, y)[3] >= 250);
    // `Some(255)` = white paper, `Some(0)` = black paper, `None` = real alpha.
    let mut paper: Option<u8> = None;
    if opaque_corners {
        let mut luma_sum = 0.0f64;
        for &(x, y) in &corners {
            let px = rgba.get_pixel(x, y);
            luma_sum += 0.299 * f64::from(px[0])
                + 0.587 * f64::from(px[1])
                + 0.114 * f64::from(px[2]);
        }
        let avg = luma_sum / corners.len() as f64;
        if avg >= 200.0 {
            paper = Some(255);
        } else if avg <= 60.0 {
            paper = Some(0);
        }
    }

    let mut ink = RgbaImage::new(width, height);
    let mut min_x = width;
    let mut min_y = height;
    let mut max_x = 0u32;
    let mut max_y = 0u32;
    let mut found = false;
    for y in 0..height {
        for x in 0..width {
            let px = rgba.get_pixel(x, y);
            let coverage = match paper {
                Some(backdrop) => {
                    let luma = 0.299 * f64::from(px[0])
                        + 0.587 * f64::from(px[1])
                        + 0.114 * f64::from(px[2]);
                    let raw = if backdrop == 255 {
                        255.0 - luma
                    } else {
                        luma
                    };
                    raw.clamp(0.0, 255.0) as u8
                }
                None => px[3],
            };
            if coverage >= 24 {
                found = true;
                min_x = min_x.min(x);
                min_y = min_y.min(y);
                max_x = max_x.max(x);
                max_y = max_y.max(y);
            }
            ink.put_pixel(x, y, image::Rgba([255, 255, 255, coverage]));
        }
    }
    if !found {
        return Err("Glyph image has no visible marks (all transparent)".to_string());
    }

    let pad = 2u32;
    let bx = min_x.saturating_sub(pad);
    let by = min_y.saturating_sub(pad);
    let bw = (max_x - min_x + 1 + pad * 2).min(width - bx);
    let bh = (max_y - min_y + 1 + pad * 2).min(height - by);
    let cropped = image::imageops::crop_imm(&ink, bx, by, bw, bh).to_image();

    let scale = (GLYPH_ART_PX as f64 / bw as f64).min(GLYPH_ART_PX as f64 / bh as f64);
    let tw = ((bw as f64 * scale).round() as u32).clamp(1, GLYPH_ART_PX);
    let th = ((bh as f64 * scale).round() as u32).clamp(1, GLYPH_ART_PX);
    let resized = image::imageops::resize(&cropped, tw, th, image::imageops::FilterType::Lanczos3);

    let mut canvas = RgbaImage::new(GLYPH_CANVAS_PX, GLYPH_CANVAS_PX);
    let ox = (GLYPH_CANVAS_PX - tw) / 2;
    let oy = (GLYPH_CANVAS_PX - th) / 2;
    image::imageops::overlay(&mut canvas, &resized, i64::from(ox), i64::from(oy));

    let mut out = Vec::new();
    image::codecs::png::PngEncoder::new(&mut out)
        .write_image(
            canvas.as_raw(),
            GLYPH_CANVAS_PX,
            GLYPH_CANVAS_PX,
            image::ExtendedColorType::Rgba8,
        )
        .map_err(|e| format!("Failed encoding glyph PNG: {e}"))?;
    Ok(out)
}

fn svg_is_safe(text: &str) -> bool {
    let lower = text.to_ascii_lowercase();
    lower.contains("<svg")
        && !lower.contains("<script")
        && !lower.contains("<!entity")
        && !lower.contains("href=\"http")
        && !lower.contains("href='http")
        && !lower.contains("javascript:")
}

pub(crate) fn import_glyph_image_in_root(
    vault_root: &Path,
    source_path: &str,
    body: &str,
    label: Option<&str>,
) -> Result<UiPreferencesPayload, String> {
    let body_key = normalize_glyph_body(body)
        .ok_or_else(|| format!("Invalid glyph body name '{body}'"))?;
    let src = Path::new(source_path.trim());
    if !src.is_file() {
        return Err(format!("Glyph image not found at '{}'", src.display()));
    }
    let meta = fs::metadata(src)
        .map_err(|e| format!("Failed reading glyph image '{}': {e}", src.display()))?;
    if meta.len() == 0 {
        return Err("Glyph image file is empty".to_string());
    }
    if meta.len() > GLYPH_MAX_BYTES {
        return Err("Glyph image exceeds 4 MiB limit".to_string());
    }

    let ext = src
        .extension()
        .and_then(|s| s.to_str())
        .map(|s| s.trim().to_ascii_lowercase())
        .unwrap_or_default();
    let bytes = fs::read(src)
        .map_err(|e| format!("Failed reading glyph bytes '{}': {e}", src.display()))?;
    let hash8 = &blake3::hash(&bytes).to_hex().to_string()[..8];

    let raw_stem = label
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .or_else(|| src.file_stem().and_then(|s| s.to_str()))
        .unwrap_or("glyph");
    let safe_stem: String = raw_stem
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '-' || c == '_' {
                c.to_ascii_lowercase()
            } else {
                '_'
            }
        })
        .collect::<String>()
        .trim_matches('_')
        .chars()
        .take(36)
        .collect();

    let (payload, out_ext) = match ext.as_str() {
        "svg" => {
            let text = String::from_utf8_lossy(&bytes);
            if !svg_is_safe(&text) {
                return Err(
                    "SVG glyph rejected: expected a plain <svg> without scripts, entities or remote references"
                        .to_string(),
                );
            }
            (bytes, "svg")
        }
        "png" | "jpg" | "jpeg" | "webp" => (normalize_glyph_raster(&bytes)?, "png"),
        other => {
            return Err(format!(
                "Unsupported glyph format '.{other}' (expected png, jpg, webp or svg)"
            ))
        }
    };

    let glyphs_dir = vault_root.join("glyphs");
    fs::create_dir_all(&glyphs_dir)
        .map_err(|e| format!("Failed creating glyphs directory: {e}"))?;
    let stem = if safe_stem.is_empty() {
        "glyph".to_string()
    } else {
        safe_stem
    };
    let filename = format!("{stem}_{body_key}_{hash8}.{out_ext}")
        .replace(' ', "_");
    let dest = glyphs_dir.join(&filename);
    crate::cases::write_atomic(&dest, &payload)
        .map_err(|e| format!("Failed writing glyph into Vault: {e}"))?;

    let mut store = load_store_file_in_root(vault_root);
    let asset = format!("glyphs/{filename}");
    let mut glyphs = store.chart_appearance.glyphs.clone();
    if let Some(existing) = glyphs.overrides.iter_mut().find(|o| o.body == body_key) {
        existing.asset = Some(asset);
        existing.text = None;
    } else {
        glyphs.overrides.push(GlyphOverride {
            body: body_key,
            text: None,
            asset: Some(asset),
            color: None,
        });
    }
    store.chart_appearance.glyphs = glyphs.sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn import_glyph_image(
    source_path: &str,
    body: &str,
    label: Option<&str>,
) -> Result<UiPreferencesPayload, String> {
    import_glyph_image_in_root(&resolve_vault_root_dir(), source_path, body, label)
}

pub(crate) fn set_default_chart_settings_in_root(
    vault_root: &Path,
    settings: DefaultChartSettings,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    store.default_chart_settings = settings.sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn set_default_chart_settings(
    settings: DefaultChartSettings,
) -> Result<UiPreferencesPayload, String> {
    set_default_chart_settings_in_root(&resolve_vault_root_dir(), settings)
}

pub(crate) fn sanitize_asteroid_id_list(ids: Vec<i32>, max_len: usize) -> Vec<i32> {
    let mut out = Vec::new();
    for raw in ids {
        let cid = crate::asteroids::canonical_body_id(raw);
        if crate::asteroids::lookup_asteroid_by_body_id(cid).is_some() && !out.contains(&cid) {
            out.push(cid);
            if out.len() >= max_len {
                break;
            }
        }
    }
    out
}

#[allow(clippy::too_many_arguments)]
pub(crate) fn set_asteroid_preferences_in_root(
    vault_root: &Path,
    show_overlay: Option<bool>,
    tier: Option<&str>,
    orb_deg: Option<f64>,
    conjunctions_only: Option<bool>,
    pinned_ids: Option<Vec<i32>>,
    promoted_body_ids: Option<Vec<i32>>,
    add_pinned_ids: &[i32],
    remove_pinned_ids: &[i32],
    add_promoted_ids: &[i32],
    remove_promoted_ids: &[i32],
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    let d = &mut store.default_chart_settings;
    if let Some(v) = show_overlay {
        d.show_asteroids_overlay_default = v;
    }
    if let Some(t) = tier {
        d.asteroid_catalog_tier = t.to_string();
    }
    if let Some(orb) = orb_deg {
        d.asteroid_orb_deg = orb;
    }
    if let Some(conj) = conjunctions_only {
        d.asteroid_conjunctions_only = conj;
    }
    if let Some(pins) = pinned_ids {
        d.pinned_asteroid_ids = pins;
    }
    for &id in add_pinned_ids {
        let cid = crate::asteroids::canonical_body_id(id);
        if crate::asteroids::lookup_asteroid_by_body_id(cid).is_some()
            && !d.pinned_asteroid_ids.contains(&cid)
        {
            d.pinned_asteroid_ids.push(cid);
        }
    }
    if !remove_pinned_ids.is_empty() {
        let rem: Vec<i32> = remove_pinned_ids
            .iter()
            .map(|&id| crate::asteroids::canonical_body_id(id))
            .collect();
        d.pinned_asteroid_ids
            .retain(|id| !rem.contains(&crate::asteroids::canonical_body_id(*id)));
    }
    if let Some(prom) = promoted_body_ids {
        d.promoted_asteroid_body_ids = prom;
    }
    for &id in add_promoted_ids {
        let cid = crate::asteroids::canonical_body_id(id);
        if crate::asteroids::lookup_asteroid_by_body_id(cid).is_some()
            && !d.promoted_asteroid_body_ids.contains(&cid)
        {
            d.promoted_asteroid_body_ids.push(cid);
        }
    }
    if !remove_promoted_ids.is_empty() {
        let rem: Vec<i32> = remove_promoted_ids
            .iter()
            .map(|&id| crate::asteroids::canonical_body_id(id))
            .collect();
        d.promoted_asteroid_body_ids
            .retain(|id| !rem.contains(&crate::asteroids::canonical_body_id(*id)));
    }
    store.default_chart_settings = store.default_chart_settings.sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

#[allow(clippy::too_many_arguments)]
pub fn set_asteroid_preferences(
    show_overlay: Option<bool>,
    tier: Option<&str>,
    orb_deg: Option<f64>,
    conjunctions_only: Option<bool>,
    pinned_ids: Option<Vec<i32>>,
    promoted_body_ids: Option<Vec<i32>>,
    add_pinned_ids: &[i32],
    remove_pinned_ids: &[i32],
    add_promoted_ids: &[i32],
    remove_promoted_ids: &[i32],
) -> Result<UiPreferencesPayload, String> {
    set_asteroid_preferences_in_root(
        &resolve_vault_root_dir(),
        show_overlay,
        tier,
        orb_deg,
        conjunctions_only,
        pinned_ids,
        promoted_body_ids,
        add_pinned_ids,
        remove_pinned_ids,
        add_promoted_ids,
        remove_promoted_ids,
    )
}

pub(crate) fn apply_chart_settings_preset_in_root(
    vault_root: &Path,
    preset_id: &str,
) -> Result<UiPreferencesPayload, String> {
    let Some(preset) = chart_settings_for_preset(preset_id) else {
        return Err(format!("Chart settings preset '{preset_id}' not found"));
    };
    set_default_chart_settings_in_root(vault_root, preset)
}

pub fn apply_chart_settings_preset(preset_id: &str) -> Result<UiPreferencesPayload, String> {
    apply_chart_settings_preset_in_root(&resolve_vault_root_dir(), preset_id)
}

pub(crate) fn reset_default_chart_settings_in_root(
    vault_root: &Path,
) -> Result<UiPreferencesPayload, String> {
    set_default_chart_settings_in_root(vault_root, DefaultChartSettings::default())
}

pub(crate) fn set_user_location_in_root(
    vault_root: &Path,
    location: DetectedUserLocation,
) -> Result<(DetectedUserLocation, UiPreferencesPayload), String> {
    let clean = location.sanitized();
    let mut store = load_store_file_in_root(vault_root);
    store.user_location = Some(clean.clone());
    save_store_file_in_root(vault_root, &store)?;
    Ok((clean, materialize_payload(&store)))
}

pub fn set_user_location(
    location: DetectedUserLocation,
) -> Result<(DetectedUserLocation, UiPreferencesPayload), String> {
    set_user_location_in_root(&resolve_vault_root_dir(), location)
}

pub(crate) fn detect_or_resolve_user_location_in_root(
    vault_root: &Path,
    lat: Option<f64>,
    lon: Option<f64>,
    timezone_hint: Option<&str>,
    source: Option<&str>,
    persist: bool,
) -> (DetectedUserLocation, UiPreferencesPayload) {
    let store = load_store_file_in_root(vault_root);
    let now_utc = chrono::Utc::now().to_rfc3339();
    let resolved = match (lat, lon) {
        (Some(la), Some(lo)) if la.is_finite() && lo.is_finite() && la.abs() <= 90.0 && lo.abs() <= 180.0 => {
            let nearest = crate::location::nearest_city(la, lo);
            let name = nearest
                .as_ref()
                .map(crate::location::format_location_display)
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| format!("{la:.2}°, {lo:.2}°"));
            let tz = timezone_hint
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(|s| s.to_string())
                .or_else(|| nearest.as_ref().map(|c| c.timezone.clone()))
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| "UTC".to_string());
            DetectedUserLocation {
                lat: la,
                lon: lo,
                location_name: name,
                timezone: tz,
                source: source
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .unwrap_or("os_location")
                    .to_string(),
                detected_at_utc: now_utc,
                auto_detect_enabled: store
                    .user_location
                    .as_ref()
                    .map(|l| l.auto_detect_enabled)
                    .unwrap_or(true),
            }
        }
        _ => {
            let tz_candidate = timezone_hint
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
                .or_else(crate::location::detect_system_timezone);
            if let Some(tz_str) = tz_candidate
                && let Some(city) = crate::location::city_for_timezone(&tz_str)
            {
                let name = crate::location::format_location_display(&city);
                DetectedUserLocation {
                    lat: city.latitude,
                    lon: city.longitude,
                    location_name: if name.is_empty() {
                        "Local Observatory".to_string()
                    } else {
                        name
                    },
                    timezone: if city.timezone.trim().is_empty() {
                        tz_str
                    } else {
                        city.timezone
                    },
                    source: "timezone".to_string(),
                    detected_at_utc: now_utc,
                    auto_detect_enabled: store
                        .user_location
                        .as_ref()
                        .map(|l| l.auto_detect_enabled)
                        .unwrap_or(true),
                }
            } else if let Some(existing) = store.user_location.clone() {
                existing
            } else {
                DetectedUserLocation::default()
            }
        }
    }
    .sanitized();

    if persist && resolved.source != "fallback"
        && let Ok((saved, payload)) = set_user_location_in_root(vault_root, resolved.clone())
    {
        return (saved, payload);
    }
    (resolved, materialize_payload(&store))
}

pub fn detect_or_resolve_user_location(
    lat: Option<f64>,
    lon: Option<f64>,
    timezone_hint: Option<&str>,
    source: Option<&str>,
    persist: bool,
) -> (DetectedUserLocation, UiPreferencesPayload) {
    detect_or_resolve_user_location_in_root(
        &resolve_vault_root_dir(),
        lat,
        lon,
        timezone_hint,
        source,
        persist,
    )
}

pub fn reset_default_chart_settings() -> Result<UiPreferencesPayload, String> {
    reset_default_chart_settings_in_root(&resolve_vault_root_dir())
}

pub(crate) fn set_investigator_profile_in_root(
    vault_root: &Path,
    mut profile: InvestigatorProfile,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    let now_utc = chrono::Utc::now().to_rfc3339();
    if profile.created_utc.is_none() {
        profile.created_utc = store
            .investigator_profile
            .created_utc
            .clone()
            .or_else(|| Some(now_utc.clone()));
    }
    profile.updated_utc = Some(now_utc);
    store.investigator_profile = profile.sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn set_investigator_profile(
    profile: InvestigatorProfile,
) -> Result<UiPreferencesPayload, String> {
    set_investigator_profile_in_root(&resolve_vault_root_dir(), profile)
}

pub(crate) fn dismiss_investigator_prompt_in_root(
    vault_root: &Path,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    store.investigator_profile.prompt_completed = true;
    store.investigator_profile.updated_utc = Some(chrono::Utc::now().to_rfc3339());
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn dismiss_investigator_prompt() -> Result<UiPreferencesPayload, String> {
    dismiss_investigator_prompt_in_root(&resolve_vault_root_dir())
}

pub(crate) fn set_active_language_in_root(
    vault_root: &Path,
    language: &str,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    let norm = normalize_language_code(language);
    let prof = &mut store.investigator_profile;
    if prof.secondary_language.as_deref() == Some(norm.as_str()) || norm == prof.primary_language {
        prof.active_language = norm;
    } else {
        prof.primary_language = norm.clone();
        prof.active_language = norm;
    }
    prof.updated_utc = Some(chrono::Utc::now().to_rfc3339());
    store.investigator_profile = store.investigator_profile.clone().sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn set_active_language(language: &str) -> Result<UiPreferencesPayload, String> {
    set_active_language_in_root(&resolve_vault_root_dir(), language)
}

pub(crate) fn toggle_secondary_language_in_root(
    vault_root: &Path,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    let sanitized = store.investigator_profile.clone().sanitized();
    let Some(sec) = sanitized.secondary_language.clone() else {
        return Ok(materialize_payload(&store));
    };
    let next_lang = if sanitized.effective_language() == sanitized.primary_language {
        sec
    } else {
        sanitized.primary_language.clone()
    };
    store.investigator_profile = InvestigatorProfile {
        active_language: next_lang,
        updated_utc: Some(chrono::Utc::now().to_rfc3339()),
        ..sanitized
    }
    .sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn toggle_secondary_language() -> Result<UiPreferencesPayload, String> {
    toggle_secondary_language_in_root(&resolve_vault_root_dir())
}

pub(crate) fn set_workspace_preferences_in_root(
    vault_root: &Path,
    prefs: WorkspacePreferences,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    store.workspace = prefs.sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn set_workspace_preferences(
    prefs: WorkspacePreferences,
) -> Result<UiPreferencesPayload, String> {
    set_workspace_preferences_in_root(&resolve_vault_root_dir(), prefs)
}

pub(crate) fn set_multi_tab_enabled_in_root(
    vault_root: &Path,
    enabled: bool,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    store.workspace.multi_tab_enabled = enabled;
    store.workspace = store.workspace.sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn set_multi_tab_enabled(enabled: bool) -> Result<UiPreferencesPayload, String> {
    set_multi_tab_enabled_in_root(&resolve_vault_root_dir(), enabled)
}

pub(crate) fn set_multi_window_enabled_in_root(
    vault_root: &Path,
    enabled: bool,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    store.workspace.multi_window_enabled = enabled;
    store.workspace = store.workspace.sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn set_multi_window_enabled(enabled: bool) -> Result<UiPreferencesPayload, String> {
    set_multi_window_enabled_in_root(&resolve_vault_root_dir(), enabled)
}

pub(crate) fn save_workspace_session_in_root(
    vault_root: &Path,
    tabs: Vec<SavedWorkspaceTab>,
    active_tab_index: usize,
) -> Result<UiPreferencesPayload, String> {
    let mut store = load_store_file_in_root(vault_root);
    store.workspace.saved_tabs = tabs;
    store.workspace.active_tab_index = active_tab_index;
    store.workspace = store.workspace.sanitized();
    save_store_file_in_root(vault_root, &store)?;
    Ok(materialize_payload(&store))
}

pub fn save_workspace_session(
    tabs: Vec<SavedWorkspaceTab>,
    active_tab_index: usize,
) -> Result<UiPreferencesPayload, String> {
    save_workspace_session_in_root(&resolve_vault_root_dir(), tabs, active_tab_index)
}

pub fn find_theme_by_id(id: &str) -> Option<ThemePalette> {
    let prefs = get_ui_preferences();
    prefs.themes.into_iter().find(|t| t.id == id)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builtin_themes_pass_wcag_aa_and_include_apple_and_colorblind() {
        let builtins = builtin_themes();
        assert_eq!(builtins.len(), 16);
        assert_eq!(builtins[0].id, "cupertino_dark");

        for theme in &builtins {
            let report = audit_theme_contrast(theme);
            assert!(
                report.wcag_aa_normal,
                "Theme '{}' failed WCAG AA: {:?}",
                theme.id, report.warnings
            );
        }

        let lg = builtins.iter().find(|t| t.id == "liquid_glass").unwrap();
        assert_eq!(lg.surface_style, "liquid_glass");
        let fg = builtins.iter().find(|t| t.id == "frosted_glass").unwrap();
        assert_eq!(fg.surface_style, "heavy_frosted");
        let nh = builtins.iter().find(|t| t.id == "neon_hacker").unwrap();
        assert_eq!(nh.surface_style, "hacker_terminal");

        let kw = builtins.iter().find(|t| t.id == "kawaii_blossom").unwrap();
        assert!(!kw.is_dark);
        assert_eq!(kw.surface_style, "apple_frosted");
        assert_eq!(kw.corner_radius, 24.0);

        let cb = builtins
            .iter()
            .find(|t| t.id == "colorblind_okabe_ito")
            .unwrap();
        assert!(cb.is_colorblind_safe);
        assert!(cb.use_aspect_dash_patterns);

        let aaa = builtins
            .iter()
            .find(|t| t.id == "high_contrast_aaa")
            .unwrap();
        assert!(audit_theme_contrast(aaa).wcag_aaa_normal);
    }

    #[test]
    fn custom_theme_crud_and_accessibility_prefs_persist_hermetically() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_ui_theme_test_{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = fs::create_dir_all(&tmp);

        let initial = get_ui_preferences_in_root(&tmp);
        assert_eq!(initial.active_theme_id, "cupertino_dark");

        let mut custom = builtin_themes()[0].clone();
        custom.id = "solar_ivory".to_string();
        custom.name = "Solar Ivory".to_string();
        custom.is_dark = false;
        custom.background = "#FAF6EE".to_string();
        custom.surface = "#FFFFFF".to_string();
        custom.text = "#1A1916".to_string();
        custom.text_muted = "#57534E".to_string();
        custom.primary = "#0055CC".to_string();

        let saved = save_custom_theme_in_root(&tmp, custom, true).unwrap();
        assert_eq!(saved.active_theme_id, "solar_ivory");
        assert_eq!(saved.custom_themes.len(), 1);
        assert!(saved.contrast.wcag_aa_normal);

        let mut a11y = saved.accessibility.clone();
        a11y.screen_reader_optimized = true;
        a11y.large_text_scale = 1.3;
        let updated_a11y = set_accessibility_preferences_in_root(&tmp, a11y).unwrap();
        assert!(updated_a11y.accessibility.screen_reader_optimized);
        assert!((updated_a11y.accessibility.large_text_scale - 1.3).abs() < 1e-6);

        assert!(delete_custom_theme_in_root(&tmp, "cupertino_dark").is_err());
        let after_del = delete_custom_theme_in_root(&tmp, "solar_ivory").unwrap();
        assert_eq!(after_del.active_theme_id, "cupertino_dark");
        assert!(after_del.custom_themes.is_empty());

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn developer_options_and_release_feature_gates_persist_hermetically() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_dev_gates_test_{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = fs::create_dir_all(&tmp);

        let initial = get_ui_preferences_in_root(&tmp);
        assert!(!initial.developer.developer_options_enabled);
        assert!(!initial.feature_gates.casting_enabled);
        assert!(initial.feature_gates.knowledge_library_enabled);
        assert!(!initial.feature_gates.developer_tools_enabled);

        let enabled = set_developer_options_in_root(&tmp, true).unwrap();
        assert!(enabled.developer.developer_options_enabled);
        assert!(enabled.feature_gates.developer_tools_enabled);
        assert!(!enabled.feature_gates.casting_enabled);
        assert!(enabled.feature_gates.knowledge_library_enabled);

        let reloaded = get_ui_preferences_in_root(&tmp);
        assert!(reloaded.developer.developer_options_enabled);
        assert!(reloaded.feature_gates.developer_tools_enabled);

        let disabled = set_developer_options_in_root(&tmp, false).unwrap();
        assert!(!disabled.developer.developer_options_enabled);
        assert!(!disabled.feature_gates.developer_tools_enabled);

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn knowledge_lenses_and_chart_wallpaper_persist_hermetically() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_lenses_wallpaper_test_{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = fs::create_dir_all(&tmp);

        let initial = get_ui_preferences_in_root(&tmp);
        assert!(initial.knowledge_lenses.show_all_lenses);
        assert_eq!(initial.chart_appearance.wallpaper_kind, "none");
        assert!(!initial.chart_appearance.wheel_frosted_glass);

        let lenses_updated = set_knowledge_lenses_in_root(
            &tmp,
            false,
            vec!["Hellenistic".to_string(), "astronomy".to_string(), "astronomy".to_string()],
        )
        .unwrap();
        assert!(!lenses_updated.knowledge_lenses.show_all_lenses);
        assert_eq!(
            lenses_updated.knowledge_lenses.enabled_lenses,
            vec!["hellenistic".to_string(), "astronomy".to_string()]
        );

        let sample_png = tmp.join("sky_photo.png");
        fs::write(&sample_png, b"\x89PNG\r\n\x1a\nfake_png_bytes").unwrap();
        let with_wp = import_chart_wallpaper_in_root(
            &tmp,
            sample_png.to_str().unwrap(),
            Some("Obs Night"),
        )
        .unwrap();
        assert_eq!(with_wp.chart_appearance.wallpaper_kind, "custom_file");
        let rel = with_wp.chart_appearance.custom_wallpaper_path.clone().unwrap();
        assert!(rel.starts_with("wallpapers/obs_night_"));
        assert!(tmp.join(&rel).is_file());

        let mut custom_app = with_wp.chart_appearance.clone();
        custom_app.wheel_frosted_glass = true;
        custom_app.wheel_blur_sigma = 18.0;
        custom_app.wheel_glass_opacity = 0.55;
        custom_app.wallpaper_dim = 0.42;
        let saved_app = set_chart_appearance_in_root(&tmp, custom_app).unwrap();
        assert!(saved_app.chart_appearance.wheel_frosted_glass);
        assert!((saved_app.chart_appearance.wheel_blur_sigma - 18.0).abs() < 1e-6);

        assert_eq!(initial.timeline_lenses.enabled_lenses, vec!["transits".to_string()]);
        let saved_tl = set_timeline_lenses_in_root(
            &tmp,
            vec![
                "zr_spirit".to_string(),
                "progressions".to_string(),
                "ZR".to_string(),
                "invalid_lens".to_string(),
            ],
        )
        .unwrap();
        assert_eq!(
            saved_tl.timeline_lenses.enabled_lenses,
            vec!["zr_spirit".to_string(), "progressions".to_string()]
        );
        let reloaded = get_ui_preferences_in_root(&tmp);
        assert_eq!(reloaded.timeline_lenses.enabled_lenses, saved_tl.timeline_lenses.enabled_lenses);

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn emoji_paired_pack_and_gentle_violet_theme_exist() {
        assert_eq!(normalize_glyph_pack("emoji_paired"), "emoji_paired");
        assert_eq!(normalize_glyph_pack("Emoji-Paired"), "emoji_paired");
        assert_eq!(normalize_glyph_pack("nonsense"), "classic");
        assert!(builtin_themes().iter().any(|t| t.id == "gentle_violet" && t.is_dark));
    }

    #[test]
    fn new_night_sky_wallpaper_presets_survive_sanitized() {
        let mut app = ChartAppearancePreferences {
            wallpaper_kind: "preset".to_string(),
            wallpaper_preset_id: "lake_mcdonald".to_string(),
            ..ChartAppearancePreferences::default()
        };
        let sanitized = app.clone().sanitized();
        assert_eq!(sanitized.wallpaper_preset_id, "lake_mcdonald");
        app.wallpaper_preset_id = "unknown_crater".to_string();
        assert_eq!(app.sanitized().wallpaper_preset_id, "none");
    }

    #[test]
    fn legacy_single_custom_wallpaper_migrates_into_library() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_wallpaper_legacy_test_{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = fs::create_dir_all(&tmp);
        fs::write(
            tmp.join("ui_preferences.json"),
            r#"{"chartAppearance":{"wallpaperKind":"custom_file","customWallpaperPath":"wallpapers/legacy_shot.png"}}"#,
        )
        .unwrap();

        let prefs = get_ui_preferences_in_root(&tmp);
        let app = &prefs.chart_appearance;
        assert_eq!(app.wallpaper_kind, "custom_file");
        assert_eq!(app.custom_wallpaper_path.as_deref(), Some("wallpapers/legacy_shot.png"));
        assert_eq!(app.custom_wallpapers.len(), 1);
        assert_eq!(app.custom_wallpapers[0].path, "wallpapers/legacy_shot.png");
        assert!(!app.custom_wallpapers[0].id.is_empty());

        let ids = app.custom_wallpapers.iter().map(|w| w.id.clone()).collect::<Vec<_>>();
        let second_load = get_ui_preferences_in_root(&tmp);
        assert_eq!(
            ids,
            second_load.chart_appearance.custom_wallpapers.iter().map(|w| w.id.clone()).collect::<Vec<_>>()
        );

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn wallpaper_library_appends_imports_and_removes_safely() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_wallpaper_library_test_{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = fs::create_dir_all(&tmp);

        let img_a = tmp.join("alpha.png");
        fs::write(&img_a, b"\x89PNG\r\n\x1a\nalpha_bytes").unwrap();
        let first = import_chart_wallpaper_in_root(&tmp, img_a.to_str().unwrap(), Some("Alpha"))
            .unwrap();
        let first_path = first.chart_appearance.custom_wallpaper_path.clone().unwrap();
        let first_id = first
            .chart_appearance
            .custom_wallpapers
            .iter()
            .find(|w| w.path == first_path)
            .unwrap()
            .id
            .clone();
        assert_eq!(first.chart_appearance.custom_wallpapers.len(), 1);

        let img_b = tmp.join("beta.png");
        fs::write(&img_b, b"\x89PNG\r\n\x1a\nbeta_bytes").unwrap();
        let second = import_chart_wallpaper_in_root(&tmp, img_b.to_str().unwrap(), Some("Beta"))
            .unwrap();
        let second_path = second.chart_appearance.custom_wallpaper_path.clone().unwrap();
        let second_id = second
            .chart_appearance
            .custom_wallpapers
            .iter()
            .find(|w| w.path == second_path)
            .unwrap()
            .id
            .clone();

        assert_ne!(first_path, second_path);
        assert_eq!(second.chart_appearance.custom_wallpapers.len(), 2);
        assert_eq!(second.chart_appearance.wallpaper_kind, "custom_file");
        assert_eq!(second.chart_appearance.custom_wallpaper_path.as_deref(), Some(second_path.as_str()));
        assert!(second.chart_appearance.custom_wallpapers.iter().any(|w| w.path == first_path && w.id == first_id));
        assert!(tmp.join(&first_path).is_file());
        assert!(tmp.join(&second_path).is_file());

        // Removing the active wallpaper activates the remaining one and deletes
        // only the vault-owned file it referenced.
        let removed_second = remove_chart_wallpaper_in_root(&tmp, &second_id).unwrap();
        assert_eq!(removed_second.chart_appearance.custom_wallpapers.len(), 1);
        assert_eq!(removed_second.chart_appearance.wallpaper_kind, "custom_file");
        assert_eq!(
            removed_second.chart_appearance.custom_wallpaper_path.as_deref(),
            Some(first_path.as_str())
        );
        assert!(!tmp.join(&second_path).exists());
        assert!(tmp.join(&first_path).is_file());

        // A library entry outside the vault wallpaper directory keeps its file.
        let outside = tmp.join("outside_shot.png");
        fs::write(&outside, b"\x89PNG\r\n\x1a\noutside").unwrap();
        let mut app = removed_second.chart_appearance.clone();
        app.custom_wallpapers.push(CustomWallpaper {
            id: "outside_one".to_string(),
            path: "outside_shot.png".to_string(),
            label: None,
        });
        let outside_saved = set_chart_appearance_in_root(&tmp, app).unwrap();
        assert_eq!(outside_saved.chart_appearance.custom_wallpapers.len(), 2);
        let after_outside = remove_chart_wallpaper_in_root(&tmp, "outside_one").unwrap();
        assert_eq!(after_outside.chart_appearance.custom_wallpapers.len(), 1);
        assert!(outside.is_file());

        // Removing the last wallpaper clears the active selection.
        let first_id_after = after_outside.chart_appearance.custom_wallpapers[0].id.clone();
        let empty = remove_chart_wallpaper_in_root(&tmp, &first_id_after).unwrap();
        assert!(empty.chart_appearance.custom_wallpapers.is_empty());
        assert_eq!(empty.chart_appearance.wallpaper_kind, "none");
        assert_eq!(empty.chart_appearance.custom_wallpaper_path, None);
        assert!(!tmp.join(&first_path).exists());

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn default_chart_settings_presets_sanitization_and_investigator_profile_persist() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_chart_defaults_profile_test_{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = fs::create_dir_all(&tmp);

        let initial = get_ui_preferences_in_root(&tmp);
        assert_eq!(initial.default_chart_settings.house_system, "W");
        assert_eq!(initial.default_chart_settings.zodiac_mode, "tropical");
        assert!(!initial.default_chart_settings.show_arabic_parts_default);
        assert!(initial.default_chart_settings.pinned_arabic_part_ids.is_empty());
        assert!(!initial.default_chart_settings.show_fixed_stars_default);
        assert_eq!(initial.default_chart_settings.fixed_star_catalog, "behenian_15");
        assert!((initial.default_chart_settings.fixed_star_orb_deg - 1.5).abs() < 1e-6);
        assert!(initial.default_chart_settings.fixed_star_conjunctions_only);
        assert!(initial.default_chart_settings.pinned_fixed_star_ids.is_empty());
        assert!(!initial.default_chart_settings.show_asteroids_overlay_default);
        assert_eq!(initial.default_chart_settings.asteroid_catalog_tier, "goddess_4");
        assert!((initial.default_chart_settings.asteroid_orb_deg - 1.5).abs() < 1e-6);
        assert!(initial.default_chart_settings.asteroid_conjunctions_only);
        assert!(initial.default_chart_settings.pinned_asteroid_ids.is_empty());
        assert!(initial.default_chart_settings.promoted_asteroid_body_ids.is_empty());
        assert_eq!(initial.chart_settings_presets.len(), 7);
        assert!(!initial.investigator_profile.prompt_completed);

        // Apply preset & verify odd toggles
        let applied = apply_chart_settings_preset_in_root(&tmp, "astronomer_odd_lab").unwrap();
        assert_eq!(applied.default_chart_settings.house_system, "M");
        assert_eq!(applied.default_chart_settings.coordinate_center, "topocentric");
        assert_eq!(applied.default_chart_settings.position_mode, "true_geometric");
        assert!(applied.default_chart_settings.include_declination_aspects);
        assert_eq!(applied.default_chart_settings.wheel_orientation, "mc_top");
        assert_eq!(applied.default_chart_settings.degree_label_precision, "decimal");

        // Clamping & invalid fallback checks
        let mut odd = applied.default_chart_settings.clone();
        odd.harmonic_number = 999;
        odd.orb_scale = 9.0;
        odd.observer_elevation_m = 50000.0;
        odd.house_system = "Z_INVALID".to_string();
        odd.include_uranian_tnps = true;
        odd.include_white_moon_selena = true;
        odd.include_south_node = true;
        odd.show_arabic_parts_default = true;
        odd.pinned_arabic_part_ids = vec![
            "part_of_fortune".to_string(),
            " PART_OF_FORTUNE ".to_string(),
            "part_of_marriage_hermetic".to_string(),
        ];
        odd.show_fixed_stars_default = true;
        odd.fixed_star_catalog = "Royal".to_string();
        odd.fixed_star_orb_deg = 99.0;
        odd.fixed_star_conjunctions_only = false;
        odd.pinned_fixed_star_ids = vec![
            "regulus".to_string(),
            "REGULUS".to_string(),
            "spica".to_string(),
        ];
        odd.show_asteroids_overlay_default = true;
        odd.asteroid_catalog_tier = "archetypes_24".to_string();
        odd.asteroid_orb_deg = 25.0;
        odd.asteroid_conjunctions_only = false;
        odd.pinned_asteroid_ids = vec![10001, 17, 10433, 10433, 999_999];
        odd.promoted_asteroid_body_ids = (1..=25).map(|m| 10_000 + m).collect();
        let saved_odd = set_default_chart_settings_in_root(&tmp, odd).unwrap();
        assert_eq!(saved_odd.default_chart_settings.harmonic_number, 360);
        assert!((saved_odd.default_chart_settings.orb_scale - 2.5).abs() < 1e-6);
        assert!((saved_odd.default_chart_settings.observer_elevation_m - 10000.0).abs() < 1e-6);
        assert_eq!(saved_odd.default_chart_settings.house_system, "W");
        assert!(saved_odd.default_chart_settings.show_arabic_parts_default);
        assert_eq!(
            saved_odd.default_chart_settings.pinned_arabic_part_ids,
            vec![
                "part_of_fortune".to_string(),
                "part_of_marriage_hermetic".to_string()
            ]
        );
        assert!(saved_odd.default_chart_settings.show_fixed_stars_default);
        assert_eq!(saved_odd.default_chart_settings.fixed_star_catalog, "royal_4");
        assert!((saved_odd.default_chart_settings.fixed_star_orb_deg - 3.0).abs() < 1e-6);
        assert!(!saved_odd.default_chart_settings.fixed_star_conjunctions_only);
        assert_eq!(
            saved_odd.default_chart_settings.pinned_fixed_star_ids,
            vec!["regulus".to_string(), "spica".to_string()]
        );
        assert!(saved_odd.default_chart_settings.show_asteroids_overlay_default);
        assert_eq!(
            saved_odd.default_chart_settings.asteroid_catalog_tier,
            "modern_archetypes_24"
        );
        assert!((saved_odd.default_chart_settings.asteroid_orb_deg - 5.0).abs() < 1e-6);
        assert!(!saved_odd.default_chart_settings.asteroid_conjunctions_only);
        assert_eq!(
            saved_odd.default_chart_settings.pinned_asteroid_ids,
            vec![17, 10433]
        );
        assert_eq!(saved_odd.default_chart_settings.promoted_asteroid_body_ids.len(), 16);
        let eff_ids = saved_odd.default_chart_settings.effective_body_ids();
        assert!(eff_ids.contains(&SOUTH_NODE_ID));
        assert!(eff_ids.contains(&(SE_WHITE_MOON as i32)));
        assert!(eff_ids.contains(&(SE_CUPIDO as i32)));
        assert!(eff_ids.contains(&(SE_POSEIDON as i32)));
        assert!(eff_ids.contains(&17));
        assert!(eff_ids.contains(&10005));

        // Investigator profile persistence & prompt dismiss
        let dismissed = dismiss_investigator_prompt_in_root(&tmp).unwrap();
        assert!(dismissed.investigator_profile.prompt_completed);

        let prof = InvestigatorProfile {
            display_name: "Ada Lovelace".to_string(),
            handle: "@ada_obs".to_string(),
            pronouns: "she/her".to_string(),
            focus_tradition: "astronomy".to_string(),
            bio: "Analytical ephemeris research".to_string(),
            case_id: Some("case_ada_1".to_string()),
            chart_id: Some("natal_1".to_string()),
            prompt_completed: true,
            ..Default::default()
        };
        let saved_prof = set_investigator_profile_in_root(&tmp, prof).unwrap();
        assert_eq!(saved_prof.investigator_profile.display_name, "Ada Lovelace");
        assert_eq!(saved_prof.investigator_profile.case_id.as_deref(), Some("case_ada_1"));

        let reset = reset_default_chart_settings_in_root(&tmp).unwrap();
        assert_eq!(reset.default_chart_settings, DefaultChartSettings::default());

        let reloaded = get_ui_preferences_in_root(&tmp);
        assert_eq!(reloaded.investigator_profile.display_name, "Ada Lovelace");

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn workspace_preferences_sanitize_and_persist_hermetically() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_workspace_prefs_test_{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = fs::create_dir_all(&tmp);

        let initial = get_ui_preferences_in_root(&tmp);
        assert!(!initial.workspace.multi_tab_enabled);
        assert!(initial.workspace.multi_window_enabled);
        assert!(initial.workspace.reopen_tabs_on_startup);
        assert!(initial.workspace.link_time_across_split);
        assert_eq!(initial.workspace.tab_bar_position, "top");

        let toggled = set_multi_tab_enabled_in_root(&tmp, true).unwrap();
        assert!(toggled.workspace.multi_tab_enabled);

        let win_off = set_multi_window_enabled_in_root(&tmp, false).unwrap();
        assert!(!win_off.workspace.multi_window_enabled);

        let mut custom_tabs = vec![
            SavedWorkspaceTab {
                id: "t_home".to_string(),
                kind: "HOME".to_string(),
                title: "  Cases Vault  ".to_string(),
                route: "/".to_string(),
                args_json: String::new(),
                pinned: true,
                group_id: Some(" Research ".to_string()),
                group_color: Some(" #0A84FF ".to_string()),
                linked_time: false,
            },
            SavedWorkspaceTab {
                id: "".to_string(),
                kind: "".to_string(),
                title: "Empty Route Dropped".to_string(),
                route: "   ".to_string(),
                args_json: String::new(),
                pinned: false,
                group_id: None,
                group_color: None,
                linked_time: false,
            },
        ];
        for i in 0..45 {
            custom_tabs.push(SavedWorkspaceTab {
                id: format!("extra_{i}"),
                kind: "chart".to_string(),
                title: format!("Chart {i}"),
                route: "/chart_view".to_string(),
                args_json: format!(r#"{{"index":{i}}}"#),
                pinned: false,
                group_id: None,
                group_color: None,
                linked_time: i == 0,
            });
        }

        let mut next = win_off.workspace.clone();
        next.tab_bar_position = "BOTTOM".to_string();
        next.saved_tabs = custom_tabs.clone();
        next.active_tab_index = 999;
        let saved = set_workspace_preferences_in_root(&tmp, next).unwrap();
        assert_eq!(saved.workspace.tab_bar_position, "bottom");
        assert_eq!(saved.workspace.saved_tabs.len(), 40);
        assert_eq!(saved.workspace.active_tab_index, 39);
        assert_eq!(saved.workspace.saved_tabs[0].kind, "home");
        assert_eq!(saved.workspace.saved_tabs[0].title, "Cases Vault");
        assert!(saved.workspace.saved_tabs[0].pinned);

        let invalid_pos = WorkspacePreferences {
            tab_bar_position: "diagonal".to_string(),
            ..saved.workspace.clone()
        };
        let sanitized_pos = set_workspace_preferences_in_root(&tmp, invalid_pos).unwrap();
        assert_eq!(sanitized_pos.workspace.tab_bar_position, "top");

        let sess = save_workspace_session_in_root(
            &tmp,
            vec![SavedWorkspaceTab {
                id: "tab_sky".to_string(),
                kind: "planetarium".to_string(),
                title: "Live Sky".to_string(),
                route: "/planetarium".to_string(),
                args_json: r#"{"jdUt":2451545.0}"#.to_string(),
                pinned: false,
                group_id: None,
                group_color: None,
                linked_time: true,
            }],
            4,
        )
        .unwrap();
        assert_eq!(sess.workspace.saved_tabs.len(), 1);
        assert_eq!(sess.workspace.active_tab_index, 0);

        let reloaded = get_ui_preferences_in_root(&tmp);
        assert!(reloaded.workspace.multi_tab_enabled);
        assert!(!reloaded.workspace.multi_window_enabled);
        assert_eq!(reloaded.workspace.saved_tabs[0].id, "tab_sky");

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn detected_user_location_resolves_and_persists_hermetically() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_user_location_test_{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = fs::create_dir_all(&tmp);

        let (tz_loc, _) = detect_or_resolve_user_location_in_root(
            &tmp,
            None,
            None,
            Some("America/New_York"),
            None,
            false,
        );
        assert_eq!(tz_loc.source, "timezone");
        assert!(tz_loc.location_name.contains("US"));
        assert!((tz_loc.lat - 40.71).abs() < 1.5);

        let (gps_loc, payload) = detect_or_resolve_user_location_in_root(
            &tmp,
            Some(37.7749),
            Some(-122.4194),
            Some("America/Los_Angeles"),
            Some("corelocation"),
            true,
        );
        assert_eq!(gps_loc.source, "corelocation");
        assert!((gps_loc.lat - 37.7749).abs() < 1e-4);
        assert!((gps_loc.lon - (-122.4194)).abs() < 1e-4);
        assert!(gps_loc.location_name.contains("San Francisco"));
        assert_eq!(payload.user_location.as_ref().unwrap().source, "corelocation");

        let reloaded = get_ui_preferences_in_root(&tmp);
        assert_eq!(
            reloaded.user_location.as_ref().unwrap().location_name,
            gps_loc.location_name
        );

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn phase7_exposure_pins_and_overlays_roundtrip_and_backcompat() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_phase7_prefs_test_{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = fs::create_dir_all(&tmp);

        // Backward compatibility: legacy store without new keys deserializes with "standard" defaults
        fs::write(tmp.join("ui_preferences.json"), r#"{"activeThemeId":"cupertino_dark"}"#).unwrap();
        let initial = get_ui_preferences_in_root(&tmp);
        assert_eq!(initial.exposure_level, "standard");
        assert_eq!(initial.workspace.exposure_level, "standard");
        assert!(initial.pinned_dashboard_features.is_empty());
        assert!(!initial.default_chart_settings.chart_overlays.antiscia_mirrors);

        // Chart overlay defaults persistence
        let mut settings = get_ui_preferences_in_root(&tmp).default_chart_settings;
        settings.chart_overlays.antiscia_mirrors = true;
        settings.chart_overlays.special_lagnas = true;
        settings.chart_overlays.bounds_terms_ring = true;
        let saved_settings = set_default_chart_settings_in_root(&tmp, settings).unwrap();
        assert!(saved_settings.default_chart_settings.chart_overlays.antiscia_mirrors);
        assert!(saved_settings.default_chart_settings.chart_overlays.special_lagnas);
        assert!(!saved_settings.default_chart_settings.chart_overlays.arudha_padas);

        let reloaded = get_ui_preferences_in_root(&tmp);
        assert!(reloaded.default_chart_settings.chart_overlays.bounds_terms_ring);

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn investigator_profile_language_defaults_and_dual_toggle() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_profile_lang_test_{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = fs::remove_dir_all(&tmp);
        let _ = fs::create_dir_all(&tmp);

        // Legacy profile without language fields defaults cleanly to "en"
        fs::write(
            tmp.join("ui_preferences.json"),
            r#"{"investigatorProfile":{"displayName":"Hypatia","promptCompleted":true}}"#,
        )
        .unwrap();
        let initial = get_ui_preferences_in_root(&tmp);
        assert_eq!(initial.investigator_profile.primary_language, "en");
        assert_eq!(initial.investigator_profile.secondary_language, None);
        assert_eq!(initial.investigator_profile.effective_language(), "en");

        // Configure primary + secondary language (alias normalized)
        let mut prof = initial.investigator_profile;
        prof.primary_language = normalize_language_code("pt-BR");
        prof.secondary_language = normalize_optional_language_code(Some("zh-TW"));
        prof.active_language = "pt_BR".to_string();
        let saved = set_investigator_profile_in_root(&tmp, prof).unwrap();
        assert_eq!(saved.investigator_profile.primary_language, "pt_BR");
        assert_eq!(
            saved.investigator_profile.secondary_language.as_deref(),
            Some("zh_Hant")
        );
        assert_eq!(saved.investigator_profile.effective_language(), "pt_BR");

        // Toggle back and forth between primary & secondary
        let toggled1 = toggle_secondary_language_in_root(&tmp).unwrap();
        assert_eq!(toggled1.investigator_profile.effective_language(), "zh_Hant");
        let toggled2 = toggle_secondary_language_in_root(&tmp).unwrap();
        assert_eq!(toggled2.investigator_profile.effective_language(), "pt_BR");

        // Direct set_active_language to unknown updates primary to "es"
        let switched = set_active_language_in_root(&tmp, "es").unwrap();
        assert_eq!(switched.investigator_profile.primary_language, "es");
        assert_eq!(switched.investigator_profile.effective_language(), "es");

        let _ = fs::remove_dir_all(&tmp);
    }
    #[test]
    fn glyph_colors_accept_common_hex_forms() {
        assert_eq!(normalize_glyph_color("#abc").as_deref(), Some("#AABBCC"));
        assert_eq!(normalize_glyph_color("ff8800").as_deref(), Some("#FF8800"));
        assert_eq!(normalize_glyph_color("#FF880080").as_deref(), Some("#FF8800"));
        assert_eq!(normalize_glyph_color("#12").as_deref(), None);
        assert_eq!(normalize_glyph_color("nope").as_deref(), None);
    }

    #[test]
    fn glyph_assets_are_vault_relative_and_extension_limited() {
        assert_eq!(
            normalize_glyph_asset("glyphs/sun_a1b2c3d4.png").as_deref(),
            Some("glyphs/sun_a1b2c3d4.png")
        );
        assert_eq!(
            normalize_glyph_asset("glyphs\\moon_a1.svg").as_deref(),
            Some("glyphs/moon_a1.svg")
        );
        assert_eq!(normalize_glyph_asset("glyphs/../secret.png"), None);
        assert_eq!(normalize_glyph_asset("/abs/path.png"), None);
        assert_eq!(normalize_glyph_asset("glyphs/file.gif"), None);
        assert_eq!(normalize_glyph_asset("glyphs/noext"), None);
    }

    #[test]
    fn glyph_preferences_sanitize_duplicates_and_bad_entries() {
        let prefs = GlyphPreferences {
            pack: "emoji".to_string(),
            dynamic_sun_moon: true,
            overrides: vec![
                GlyphOverride {
                    body: " Sun ".to_string(),
                    text: Some("☀".to_string()),
                    asset: None,
                    color: Some("#abc".to_string()),
                },
                GlyphOverride {
                    body: "sun".to_string(),
                    text: Some("SOL".to_string()),
                    asset: None,
                    color: Some("#FF8800".to_string()),
                },
                GlyphOverride {
                    body: "Moon".to_string(),
                    text: Some("too-long-text".to_string()),
                    asset: None,
                    color: None,
                },
                GlyphOverride {
                    body: "bad body!".to_string(),
                    text: Some("X".to_string()),
                    asset: None,
                    color: None,
                },
                GlyphOverride {
                    body: "Mars".to_string(),
                    text: None,
                    asset: Some("glyphs/mars.png".to_string()),
                    color: None,
                },
            ],
        };
        let clean = prefs.sanitized();
        assert_eq!(clean.pack, "emoji");
        assert_eq!(clean.overrides.len(), 2);
        let sun = clean.overrides.iter().find(|o| o.body == "sun").unwrap();
        assert_eq!(sun.text.as_deref(), Some("SOL"));
        assert_eq!(sun.color.as_deref(), Some("#FF8800"));
        let mars = clean.overrides.iter().find(|o| o.body == "mars").unwrap();
        assert_eq!(mars.asset.as_deref(), Some("glyphs/mars.png"));
        assert!(clean.overrides.iter().all(|o| o.body != "moon"));
        assert!(clean.overrides.iter().all(|o| o.body != "bad body!"));
    }

    #[test]
    fn glyph_pack_names_normalize_to_the_shipped_packs() {
        assert_eq!(normalize_glyph_pack("Emoji"), "emoji");
        assert_eq!(normalize_glyph_pack("emoji-pack"), "emoji");
        assert_eq!(normalize_glyph_pack("emoji_pack"), "emoji");
        assert_eq!(normalize_glyph_pack("classic"), "classic");
        assert_eq!(normalize_glyph_pack("unicode"), "classic");
        assert_eq!(normalize_glyph_pack("  "), "classic");
        assert_eq!(GLYPH_PACKS.len(), 3);
    }

    #[test]
    fn glyph_preferences_round_trip_through_wire_names() {
        let prefs = GlyphPreferences {
            pack: "classic".to_string(),
            dynamic_sun_moon: false,
            overrides: vec![GlyphOverride {
                body: "jupiter".to_string(),
                text: Some("J".to_string()),
                asset: None,
                color: Some("#FFD60A".to_string()),
            }],
        };
        let json = serde_json::to_string(&prefs).unwrap();
        assert!(json.contains("\"pack\":\"classic\""));
        assert!(json.contains("\"dynamicSunMoon\":false"));
        assert!(json.contains("\"body\":\"jupiter\""));
        let back: GlyphPreferences = serde_json::from_str(&json).unwrap();
        assert!(!back.dynamic_sun_moon);
        assert_eq!(back.overrides[0].text.as_deref(), Some("J"));
    }

}
