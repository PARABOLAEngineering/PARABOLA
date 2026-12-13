//! PARABOLA Cross-Platform OS Widget & Custom Telemetry Engine (`parabola-widget-v1`).
//!
//! Computes deterministic Vedic, Tropical, Hybrid, Modular-Slot, and sandboxed `powerglove-v1`
//! widget snapshots, event-aligned 24-hour timelines, Windows Adaptive Card v1.5 payloads,
//! and anti-aliased Share Card PNGs (`9:16`, `1:1`, `16:9`) without new external dependencies.
//!
//! Safety & Honesty guarantees:
//! - Sunrise, sunset, Rahu/Gulika/Yamaganda Kaal, Abhijit Muhurta, Vara (sunrise-to-sunrise),
//!   and Chaldean planetary hours are computed solely from `laminar_one::geom::compute_rise_set_ut`.
//!   Missing user location or polar circumpolar regimes never fabricate `06:00`/`18:00` times.
//! - Lunar nodes (`Rahu`/`Ketu`) are never listed as retrograde planets.
//! - Encrypted or locked cases under `privacyMode == "sky_only_when_locked"` are never decoded;
//!   widgets degrade to `"Vault Locked · Tap to Unlock"` with sky-only telemetry.

use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};

use chrono::{DateTime, Datelike, NaiveDateTime, Utc};
use chrono_tz::Tz;
use image::{ImageBuffer, Rgba, RgbaImage};
use laminar_one::bindings::{
    SE_CHIRON, SE_JUPITER, SE_MARS, SE_MEAN_NODE, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PLUTO,
    SE_SATURN, SE_SUN, SE_TRUE_NODE, SE_URANUS, SE_VENUS,
};
use laminar_one::geom::{
    AngleDeg, CircleTicks, RiseSetConvention, RiseTransOutcome, TICKS_PER_KARANA,
    TICKS_PER_NAKSHATRA, TICKS_PER_PADA, TICKS_PER_TITHI, brent_root_angle_offset,
    compute_rise_set_ut, mod_360, signed_angle_diff_deg,
};
use serde::{Deserialize, Serialize};

use crate::analysis::{
    AnalyzedPlanet, FullChartAnalysis, compute_full_chart_analysis_with_sidereal,
    compute_lunation_context_out_with_sidereal, utc_ndt_to_jd,
};
use crate::arabic_parts::{compute_arabic_parts, traditional_domicile_ruler_id};
use crate::bodies::body_name;
use crate::cases::{CaseChartRecord, InvestigationCase, get_case_in_dir};
use crate::codec::encode_base64_standard;
use crate::dasha::{
    DashaSeed, DashaSystem, DashaYearBasis, compute_chart_dasha_timeline,
};
use crate::knowledge::{
    DIURNAL_FIRDARIA, NOCTURNAL_FIRDARIA, PROFECTION_HOUSES, compute_firdaria_for_year,
};
use crate::ops::{find_planet_ingress, jd_to_utc};
use crate::phenomena::compute_sky_phenomena;
use crate::profiles::get_calculation_profile_in_root;
use crate::sabian::sabian_for_longitude;
use crate::script::{execute_script, validate_script};
use crate::stickers::{
    Color4, draw_line_aa, draw_planet_glyph_aa, draw_text_aa, encode_png, fill_circle_aa,
    fill_rounded_rect_aa, lunar_phase_summary, stroke_circle_aa, stroke_rounded_rect_aa,
};
use crate::ui_theme::{
    find_theme_by_id, get_ui_preferences_in_root, parse_hex_rgba, resolve_vault_root_dir,
};
use crate::vault_crypto::get_vault_security_status_in_root;
use crate::winding::{TransitRingRequest, build_transit_ring};
use crate::zodiac::{NAKSHATRA_NAMES, SIGN_ABBR, SIGN_NAMES, Sign};

pub const WIDGET_SCHEMA_VERSION: &str = "parabola-widget-v1";
const MAX_PSCRIPT_WIDGET_STEPS: usize = 512;
const MAX_PSCRIPT_WIDGET_HITS: usize = 32;
const MAX_TIMELINE_ENTRIES: usize = 48;

// ─── Traditional & Astronomical Lookup Tables ────────────────────────────────

const VIMSHOTTARI_NAK_LORDS: [&str; 9] = [
    "Ketu", "Venus", "Sun", "Moon", "Mars", "Rahu", "Jupiter", "Saturn", "Mercury",
];

use crate::panchanga::{
    CHALDEAN_ORDER, GULIKA_DAY_OCTANT as GULIKA_OCTANT, RAHU_KAAL_OCTANT, VARA_NAMES, VARA_RULERS,
    YAMAGANDA_OCTANT, YOGA_NAMES, format_tithi_name_public as format_tithi_name,
    karana_name_for_index,
};

// ─── Data Models ─────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetConfig {
    pub id: String,
    pub preset_id: String,
    pub title: String,
    pub tradition: String, // "vedic" | "tropical" | "hybrid" | "custom"
    pub size: String,      // "lock_inline" | "lock_circular" | "lock_rect" | "small" | "medium" | "large"
    pub mode: String,      // "preset" | "modular_slots" | "pscript" (`powerglove` aliases to pscript)
    #[serde(default)]
    pub slots: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pscript_source: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub case_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub chart_id: Option<String>,
    #[serde(default = "default_privacy_mode")]
    pub privacy_mode: String, // "sky_only_when_locked" | "always_allow_natal" | "sky_only"
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub profile_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ayanamsa_id: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub hsys: Option<String>,
    #[serde(default = "default_sunrise_conv")]
    pub sunrise_convention: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub lat_override: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub lon_override: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub timezone_override: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub location_name_override: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub theme_id: Option<String>,
    /// A PARABOLA wallpaper preset id (the app's kChartWallpaperPresets) drawn behind the widget.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub wallpaper_id: Option<String>,
    #[serde(default = "default_refresh_minutes")]
    pub refresh_minutes: u32,
    #[serde(default)]
    pub pinned_platforms: Vec<String>,
}

crate::define_serde_defaults! {
    default_privacy_mode: String = "sky_only_when_locked".to_string();
    default_sunrise_conv: String = "disc_center_geometric".to_string();
    default_refresh_minutes: u32 = 15;
}

impl WidgetConfig {
    pub fn from_preset(preset_id: &str) -> Option<Self> {
        let meta = list_widget_presets().into_iter().find(|p| p.id == preset_id)?;
        let (aya, hsys, sr_conv) = match meta.tradition.as_str() {
            "vedic" => (Some(1), Some("W".to_string()), "disc_center_geometric".to_string()),
            "tropical" => (None, Some("P".to_string()), "upper_limb_apparent".to_string()),
            _ => (None, Some("W".to_string()), "upper_limb_apparent".to_string()),
        };
        Some(Self {
            id: format!("preset_{}", meta.id),
            preset_id: meta.id,
            title: meta.title,
            tradition: meta.tradition,
            size: meta.default_size,
            mode: "preset".to_string(),
            slots: meta.default_slots,
            pscript_source: None,
            case_id: None,
            chart_id: None,
            privacy_mode: default_privacy_mode(),
            profile_id: None,
            ayanamsa_id: aya,
            hsys,
            sunrise_convention: sr_conv,
            lat_override: None,
            lon_override: None,
            timezone_override: None,
            location_name_override: None,
            theme_id: None,
            wallpaper_id: None,
            refresh_minutes: 15,
            pinned_platforms: Vec::new(),
        })
    }

    pub fn sanitized(mut self) -> Self {
        self.id = self
            .id
            .trim()
            .chars()
            .filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-')
            .collect();
        if self.id.is_empty() {
            self.id = format!("custom_{}", chrono::Utc::now().timestamp());
        }
        self.size = match self.size.trim().to_ascii_lowercase().as_str() {
            "lock_inline" | "lock_circular" | "lock_rect" | "small" | "medium" | "large" => {
                self.size.trim().to_ascii_lowercase()
            }
            _ => "medium".to_string(),
        };
        self.tradition = match self.tradition.trim().to_ascii_lowercase().as_str() {
            "vedic" | "tropical" | "hybrid" | "custom" => self.tradition.trim().to_ascii_lowercase(),
            _ => "hybrid".to_string(),
        };
        self.mode = match self.mode.trim().to_ascii_lowercase().as_str() {
            "powerglove" => "pscript".to_string(),
            "preset" | "modular_slots" | "pscript" => self.mode.trim().to_ascii_lowercase(),
            _ => "modular_slots".to_string(),
        };
        self.privacy_mode = match self.privacy_mode.trim().to_ascii_lowercase().as_str() {
            "always_allow_natal" | "sky_only" | "sky_only_when_locked" => {
                self.privacy_mode.trim().to_ascii_lowercase()
            }
            _ => "sky_only_when_locked".to_string(),
        };
        if self.slots.len() > 6 {
            self.slots.truncate(6);
        }
        self.refresh_minutes = self.refresh_minutes.clamp(5, 1440);
        self
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetPresetMeta {
    pub id: String,
    pub title: String,
    pub tradition: String,
    pub default_size: String,
    pub description: String,
    pub tagline: String,
    pub requires_chart: bool,
    pub requires_location: bool,
    pub recommended_sizes: Vec<String>,
    pub default_slots: Vec<String>,
    pub kb_slug: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetSlotMeta {
    pub id: String,
    pub label: String,
    pub tradition: String,
    pub category: String,
    pub requires_chart: bool,
    pub requires_location: bool,
    pub kb_slug: String,
    pub sample_preview: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetMetricBadge {
    pub id: String,
    pub label: String,
    pub value: String,
    pub glyph: String,
    pub tone: String, // "neutral" | "gold" | "caution" | "good" | "accent"
    pub kb_slug: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetRow {
    pub id: String,
    pub label: String,
    pub value: String,
    pub detail: String,
    pub glyph: String,
    pub tone: String,
    pub kb_slug: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetSnapshot {
    pub schema_version: String,
    pub widget_id: String,
    pub preset_id: String,
    pub tradition: String,
    pub size: String,
    pub title: String,
    pub subtitle: String,
    pub headline: String,
    pub secondary_line: String,
    pub tertiary_line: String,
    pub lock_inline_text: String,
    pub lock_circular_label: String,
    pub lock_circular_value: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub progress_fraction: Option<f64>,
    pub status_badge: String,
    pub vault_locked_redacted: bool,
    pub requires_location_hint: bool,
    pub evaluated_jd_ut: f64,
    pub evaluated_utc: String,
    pub local_time_label: String,
    pub next_refresh_jd_ut: f64,
    pub next_refresh_utc: String,
    pub deep_link_uri: String,
    #[serde(default)]
    pub badges: Vec<WidgetMetricBadge>,
    #[serde(default)]
    pub rows: Vec<WidgetRow>,
    #[serde(default)]
    pub provenance: BTreeMap<String, String>,
    pub accent_hex: String,
    pub surface_hex: String,
    pub bg_hex: String,
    pub text_hex: String,
    pub muted_hex: String,
    pub is_dark: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub wallpaper_id: Option<String>,
    #[serde(default)]
    pub warnings: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetTimelineBundle {
    pub schema_version: String,
    pub widget_id: String,
    pub generated_at_utc: String,
    pub entries: Vec<WidgetSnapshot>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetRenderCardResult {
    pub aspect: String,
    pub width: u32,
    pub height: u32,
    pub png_base64: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub output_path: Option<String>,
    pub blake3_hex: String,
    pub deep_link_uri: String,
    pub alt_text: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct WidgetStoreFile {
    #[serde(default)]
    configs: Vec<WidgetConfig>,
}

// ─── Preset & Slot Catalogs ──────────────────────────────────────────────────

type PresetSpec = (
    &'static str,
    &'static str,
    &'static str,
    &'static str,
    &'static str,
    &'static str,
    bool,
    bool,
    &'static [&'static str],
    &'static [&'static str],
    &'static str,
);

const WIDGET_PRESET_SPECS: &[PresetSpec] = &[
    (
        "daily_panchanga", "Daily Panchanga", "vedic", "medium",
        "5 classical limbs: Vara (sunrise weekday), Tithi, Janma/Sky Nakshatra & Pada, Yoga, and Karana using exact integer CircleTicks.",
        "Tithi · Nakshatra · Yoga · Karana · Vara",
        false, true,
        &["small", "medium", "large", "lock_rect"],
        &["tithi", "nakshatra", "yoga_panchanga", "karana"],
        "kb://vedic/panchanga",
    ),
    (
        "rahu_kaal_muhurta", "Rahu Kaal & Muhurta", "vedic", "medium",
        "Real Sunrise-to-Sunset octants for Rahu Kaal, Yamaganda, Gulika Kaal, plus Abhijit midday Muhurta.",
        "Live kaal timer & clear auspicious windows",
        false, true,
        &["lock_inline", "lock_rect", "small", "medium"],
        &["rahu_kaal", "abhijit_muhurta", "tithi", "nakshatra"],
        "kb://vedic/rahu-kaal",
    ),
    (
        "active_dasha_beacon", "Active Dasha Beacon", "vedic", "medium",
        "Live Vimshottari Mahadasha / Antardasha / Pratyantardasha stack and next exact Pratyantardasha shift countdown.",
        "MD / AD / PD + next shift countdown",
        true, false,
        &["lock_rect", "small", "medium", "large"],
        &["active_dasha", "nakshatra", "chandra_bala", "tara_bala"],
        "kb://vedic/vimshottari-dasha",
    ),
    (
        "chandra_gochar_pulse", "Chandra Gochar & Tara Bala", "vedic", "medium",
        "Sidereal Moon transit degree, Nakshatra Pada, plus personal Chandra Bala house count and 9-star Tara Bala when a natal chart is linked.",
        "Moon transit · Chandra & Tara Bala",
        false, false,
        &["small", "medium", "lock_circular"],
        &["moon_pos", "nakshatra", "chandra_bala", "tara_bala"],
        "kb://vedic/tara-bala",
    ),
    (
        "daily_sky_pulse", "Daily Sky Pulse", "tropical", "medium",
        "Live tropical Sun, Moon, Rising & MC degrees, lunar illumination percentage, and next New/Full/Eclipse lunation.",
        "Sun · Moon · Asc · Lunar Phase",
        false, true,
        &["lock_circular", "lock_rect", "small", "medium", "large"],
        &["sun_pos", "moon_pos", "asc_mc", "moon_phase"],
        "kb://charts/the-big-three",
    ),
    (
        "planetary_hour_sect", "Planetary Hour & Sect", "tropical", "small",
        "Traditional Chaldean Day/Hour ruler computed from exact local sunrise and sunset intervals, with remaining progress bar.",
        "Chaldean Day & Hour lord + Diurnal/Nocturnal sect",
        false, true,
        &["lock_inline", "lock_rect", "small", "medium"],
        &["planetary_hour", "sun_pos", "moon_phase"],
        "kb://timing/planetary-hours",
    ),
    (
        "retrograde_voc_radar", "Retrograde & VoC Radar", "tropical", "medium",
        "Active retrograde planets (strictly excluding nodes), Void-of-Course Moon alert, and Cazimi / Out-of-Bounds / Station telemetry.",
        "Rx count · Void Moon · Cazimi & OOB",
        false, false,
        &["small", "medium", "large"],
        &["retrograde_list", "voc_moon", "cazimi_oob", "next_lunation"],
        "kb://motions/retrograde-planets",
    ),
    (
        "time_lord_beacon", "Hellenistic Time Lords", "tropical", "medium",
        "Combines Zodiacal Releasing (Spirit/Fortune L1->L3), Annual Profection house & lord of the year, and Diurnal/Nocturnal Firdaria.",
        "ZR L1-L3 · Annual Profection · Firdaria",
        true, false,
        &["medium", "large", "lock_rect"],
        &["zr_period", "annual_profection", "firdaria"],
        "kb://timing/zodiacal-releasing",
    ),
    (
        "cosmic_dashboard", "Cosmic Dashboard", "hybrid", "large",
        "Full observatory view combining Tropical Sun/Moon/Phase, Sidereal Panchanga (Tithi/Nakshatra), Planetary Hour/Rahu Kaal, and personal Time Lords.",
        "Complete cross-system sky + personal timing hub",
        false, true,
        &["medium", "large"],
        &["sun_pos", "moon_pos", "tithi", "nakshatra", "planetary_hour", "rahu_kaal"],
        "kb://foundations/zodiac-systems",
    ),
    (
        "next_sky_shift", "Next Sky Shift", "hybrid", "small",
        "Ultra-scannable Lock Screen & desktop pill: countdown to the earliest upcoming Nakshatra, Tithi, Moon sign, Sunrise/Sunset, or Lunation transition.",
        "Soonest astronomical boundary countdown",
        false, true,
        &["lock_inline", "lock_circular", "lock_rect", "small"],
        &["next_lunation", "nakshatra", "tithi"],
        "kb://motions/lunar-phases",
    ),
    (
        "personal_transit_radar", "Personal Transit Radar", "hybrid", "large",
        "Ranks tightest applying sky-to-natal aspects, transiting Moon natal house, plus active Dasha or Zodiacal Releasing chapter.",
        "Tightest applying transits to your chart",
        true, false,
        &["medium", "large"],
        &["tightest_transit", "chandra_bala", "active_dasha", "zr_period"],
        "kb://timing/transits",
    ),
];

pub fn list_widget_presets() -> Vec<WidgetPresetMeta> {
    WIDGET_PRESET_SPECS
        .iter()
        .map(
            |&(
                id,
                title,
                tradition,
                default_size,
                description,
                tagline,
                requires_chart,
                requires_location,
                recommended_sizes,
                default_slots,
                kb_slug,
            )| WidgetPresetMeta {
                id: id.to_string(),
                title: title.to_string(),
                tradition: tradition.to_string(),
                default_size: default_size.to_string(),
                description: description.to_string(),
                tagline: tagline.to_string(),
                requires_chart,
                requires_location,
                recommended_sizes: recommended_sizes.iter().map(|s| (*s).to_string()).collect(),
                default_slots: default_slots.iter().map(|s| (*s).to_string()).collect(),
                kb_slug: kb_slug.to_string(),
            },
        )
        .collect()
}


pub fn list_widget_slots() -> Vec<WidgetSlotMeta> {
    vec![
        slot_meta("sun_pos", "Sun Longitude", "hybrid", "Core Sky", false, false, "kb://bodies/sun", "☉ 02° Sag 14′"),
        slot_meta("moon_pos", "Moon Longitude", "hybrid", "Core Sky", false, false, "kb://bodies/moon", "☽ 18° Tau 42′"),
        slot_meta("asc_mc", "Ascendant & MC", "hybrid", "Core Sky", false, true, "kb://houses/angles", "Asc Can · MC Pis"),
        slot_meta("moon_phase", "Lunar Phase & Illum%", "tropical", "Core Sky", false, false, "kb://motions/lunar-phases", "Waxing 64%"),
        slot_meta("tithi", "Vedic Tithi", "vedic", "Panchanga", false, false, "kb://vedic/panchanga", "Shukla Navami"),
        slot_meta("nakshatra", "Moon Nakshatra & Pada", "vedic", "Panchanga", false, false, "kb://vedic/nakshatras", "Rohini P2"),
        slot_meta("yoga_panchanga", "Panchanga Yoga", "vedic", "Panchanga", false, false, "kb://vedic/panchanga", "Saubhagya"),
        slot_meta("karana", "Panchanga Karana", "vedic", "Panchanga", false, false, "kb://vedic/panchanga", "Kaulava"),
        slot_meta("rahu_kaal", "Rahu Kaal Window", "vedic", "Muhurta", false, true, "kb://vedic/rahu-kaal", "15:18–16:44"),
        slot_meta("abhijit_muhurta", "Abhijit Muhurta", "vedic", "Muhurta", false, true, "kb://vedic/muhurta", "11:51–12:39"),
        slot_meta("planetary_hour", "Planetary Hour & Sect", "tropical", "Muhurta", false, true, "kb://timing/planetary-hours", "Day: Sun · Hr: Ven"),
        slot_meta("chandra_bala", "Chandra Bala (Gochar)", "vedic", "Personal", true, false, "kb://vedic/gochar", "11th H · Good"),
        slot_meta("tara_bala", "Tara Bala (9-Star)", "vedic", "Personal", true, false, "kb://vedic/tara-bala", "Sadhaka (6th)"),
        slot_meta("retrograde_list", "Retrograde Planets", "tropical", "Telemetry", false, false, "kb://motions/retrograde-planets", "☿ ♃ Rx"),
        slot_meta("voc_moon", "Void-of-Course Moon", "tropical", "Telemetry", false, false, "kb://motions/lunar-phases", "Active / Clear"),
        slot_meta("cazimi_oob", "Cazimi / Combust / OOB", "tropical", "Telemetry", false, false, "kb://astronomy/planetary-phases-and-seasons", "☉♃ Cazimi · ♀ OOB"),
        slot_meta("active_dasha", "Vimshottari MD/AD/PD", "vedic", "Time Lords", true, false, "kb://vedic/vimshottari-dasha", "Ven/Sat/Mer"),
        slot_meta("zr_period", "Zodiacal Releasing", "tropical", "Time Lords", true, false, "kb://timing/zodiacal-releasing", "L1 Leo · L2 Sco"),
        slot_meta("annual_profection", "Annual Profection", "tropical", "Time Lords", true, false, "kb://timing/profections", "7H Lib · ♀ Lord"),
        slot_meta("firdaria", "Firdaria Major/Sub", "tropical", "Time Lords", true, false, "kb://timing/firdaria", "Jupiter / Mars"),
        slot_meta("tightest_transit", "Tightest Sky-to-Natal", "hybrid", "Personal", true, false, "kb://timing/transits", "♄ □ ☉ 0°14′"),
        slot_meta("part_of_fortune", "Part of Fortune", "tropical", "Arabic Parts", false, true, "kb://lots/part-of-fortune", "⊗ 11° Lib 05′"),
        slot_meta("sabian_sun", "Sun Sabian Symbol", "tropical", "Symbols", false, false, "kb://sabian/overview", "3° Sagittarius"),
        slot_meta("sabian_moon", "Moon Sabian Symbol", "tropical", "Symbols", false, false, "kb://sabian/overview", "19° Taurus"),
        slot_meta("next_lunation", "Next Lunation / Eclipse", "hybrid", "Telemetry", false, false, "kb://motions/eclipses", "Full Moon in 4d"),
        slot_meta("ayanamsa_val", "Live Ayanamsa", "vedic", "Telemetry", false, false, "kb://vedic/ayanamsa", "24°13′42″ Lahiri"),
    ]
}

#[allow(clippy::too_many_arguments)]
fn slot_meta(
    id: &str,
    label: &str,
    tradition: &str,
    category: &str,
    requires_chart: bool,
    requires_location: bool,
    kb_slug: &str,
    sample_preview: &str,
) -> WidgetSlotMeta {
    WidgetSlotMeta {
        id: id.to_string(),
        label: label.to_string(),
        tradition: tradition.to_string(),
        category: category.to_string(),
        requires_chart,
        requires_location,
        kb_slug: kb_slug.to_string(),
        sample_preview: sample_preview.to_string(),
    }
}

// ─── Vault Storage Helpers ───────────────────────────────────────────────────

fn widgets_dir_in_root(vault_root: &Path) -> PathBuf {
    vault_root.join("widgets")
}

fn configs_file_in_root(vault_root: &Path) -> PathBuf {
    widgets_dir_in_root(vault_root).join("configs.json")
}

fn timeline_cache_file_in_root(vault_root: &Path) -> PathBuf {
    widgets_dir_in_root(vault_root).join("timeline_cache.json")
}

pub fn list_widget_configs() -> Vec<WidgetConfig> {
    list_widget_configs_in_root(&resolve_vault_root_dir())
}

pub fn list_widget_configs_in_root(vault_root: &Path) -> Vec<WidgetConfig> {
    let path = configs_file_in_root(vault_root);
    let Ok(raw) = fs::read_to_string(&path) else {
        return Vec::new();
    };
    let parsed: WidgetStoreFile = serde_json::from_str(&raw).unwrap_or_default();
    parsed.configs
}

fn write_widget_configs_file(vault_root: &Path, all: Vec<WidgetConfig>) -> Result<(), String> {
    let dir = widgets_dir_in_root(vault_root);
    fs::create_dir_all(&dir).map_err(|e| format!("Failed creating widgets dir: {e}"))?;
    let store = WidgetStoreFile { configs: all };
    let serialized =
        serde_json::to_string_pretty(&store).map_err(|e| format!("Serialize error: {e}"))?;
    fs::write(configs_file_in_root(vault_root), serialized)
        .map_err(|e| format!("Failed writing widget configs: {e}"))
}

pub fn save_widget_config(cfg: WidgetConfig) -> Result<WidgetConfig, String> {
    save_widget_config_in_root(&resolve_vault_root_dir(), cfg)
}

pub fn save_widget_config_in_root(
    vault_root: &Path,
    cfg: WidgetConfig,
) -> Result<WidgetConfig, String> {
    let clean = cfg.sanitized();
    let mut all = list_widget_configs_in_root(vault_root);
    if let Some(slot) = all.iter_mut().find(|c| c.id == clean.id) {
        *slot = clean.clone();
    } else {
        all.push(clean.clone());
    }
    write_widget_configs_file(vault_root, all)?;
    Ok(clean)
}

pub fn delete_widget_config(id: &str) -> Result<bool, String> {
    delete_widget_config_in_root(&resolve_vault_root_dir(), id)
}

pub fn delete_widget_config_in_root(vault_root: &Path, id: &str) -> Result<bool, String> {
    let mut all = list_widget_configs_in_root(vault_root);
    let before = all.len();
    all.retain(|c| c.id != id);
    let deleted = all.len() != before;
    if deleted {
        write_widget_configs_file(vault_root, all)?;
    }
    Ok(deleted)
}

pub fn resolve_widget_config_in_root(
    vault_root: &Path,
    id_or_preset: &str,
) -> Result<WidgetConfig, String> {
    if let Some(saved) = list_widget_configs_in_root(vault_root)
        .into_iter()
        .find(|c| c.id == id_or_preset)
    {
        return Ok(saved);
    }
    let trimmed = id_or_preset.trim().trim_start_matches("preset_");
    WidgetConfig::from_preset(trimmed)
        .or_else(|| WidgetConfig::from_preset(id_or_preset))
        .ok_or_else(|| format!("Widget config or preset '{id_or_preset}' not found"))
}

// ─── Astronomical Computation Core for Widgets ───────────────────────────────

#[derive(Debug, Clone)]
struct SolarWindowInfo {
    location_present: bool,
    location_name: String,
    timezone: String,
    lat: f64,
    lon: f64,
    status: SolarDayStatus,
    sunrise_jd: Option<f64>,
    sunset_jd: Option<f64>,
    next_sunrise_jd: Option<f64>,
    is_daytime: Option<bool>,
    vara_weekday_idx: Option<usize>, // 0=Sun..6=Sat
    next_boundary_jd: Option<f64>,
    next_boundary_label: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
enum SolarDayStatus {
    Available,
    MissingLocation,
    CircumpolarDay,
    CircumpolarNight,
    Unavailable(String),
}

fn parse_tz_or_utc(raw: &str) -> Tz {
    raw.trim().parse::<Tz>().unwrap_or(chrono_tz::UTC)
}

fn jd_to_local_hm(jd_ut: f64, tz_name: &str) -> String {
    let ndt = jd_to_utc(jd_ut);
    let dt_utc: DateTime<Utc> = DateTime::from_naive_utc_and_offset(ndt, Utc);
    if let Ok(tz) = tz_name.trim().parse::<Tz>() {
        let local = dt_utc.with_timezone(&tz);
        format!("{}", local.format("%H:%M"))
    } else {
        format!("{} UTC", dt_utc.format("%H:%M"))
    }
}

fn jd_to_local_datetime_label(jd_ut: f64, tz_name: &str, has_explicit_loc: bool) -> String {
    let ndt = jd_to_utc(jd_ut);
    let dt_utc: DateTime<Utc> = DateTime::from_naive_utc_and_offset(ndt, Utc);
    if has_explicit_loc {
        if let Ok(tz) = tz_name.trim().parse::<Tz>() {
            let local = dt_utc.with_timezone(&tz);
            return format!("{}", local.format("%a %H:%M %Z"));
        }
    }
    format!("{} UTC", dt_utc.format("%a %H:%M"))
}

fn weekday_sun0_from_jd_tz(jd_ut: f64, tz_name: &str) -> usize {
    let ndt = jd_to_utc(jd_ut);
    let dt_utc: DateTime<Utc> = DateTime::from_naive_utc_and_offset(ndt, Utc);
    let tz = parse_tz_or_utc(tz_name);
    let wd = dt_utc.with_timezone(&tz).weekday();
    wd.num_days_from_sunday() as usize
}

fn compute_solar_window(
    jd_ut: f64,
    has_explicit_loc: bool,
    lat: f64,
    lon: f64,
    tz_name: &str,
    location_name: &str,
    conv: RiseSetConvention,
) -> SolarWindowInfo {
    if !has_explicit_loc {
        return SolarWindowInfo {
            location_present: false,
            location_name: location_name.to_string(),
            timezone: tz_name.to_string(),
            lat,
            lon,
            status: SolarDayStatus::MissingLocation,
            sunrise_jd: None,
            sunset_jd: None,
            next_sunrise_jd: None,
            is_daytime: None,
            vara_weekday_idx: None,
            next_boundary_jd: None,
            next_boundary_label: None,
        };
    }

    // Search backwards up to 1.25 days to bracket the most recent sunrise <= jd_ut.
    let mut prev_sr = match compute_rise_set_ut(jd_ut - 1.2, SE_SUN as i32, lat, lon, 0.0, true, conv) {
        RiseTransOutcome::Event { jd_ut: sr } => sr,
        RiseTransOutcome::CircumpolarAlwaysAbove { .. } => {
            return SolarWindowInfo {
                location_present: true,
                location_name: location_name.to_string(),
                timezone: tz_name.to_string(),
                lat,
                lon,
                status: SolarDayStatus::CircumpolarDay,
                sunrise_jd: None,
                sunset_jd: None,
                next_sunrise_jd: None,
                is_daytime: Some(true),
                vara_weekday_idx: None,
                next_boundary_jd: None,
                next_boundary_label: None,
            };
        }
        RiseTransOutcome::CircumpolarAlwaysBelow { .. } => {
            return SolarWindowInfo {
                location_present: true,
                location_name: location_name.to_string(),
                timezone: tz_name.to_string(),
                lat,
                lon,
                status: SolarDayStatus::CircumpolarNight,
                sunrise_jd: None,
                sunset_jd: None,
                next_sunrise_jd: None,
                is_daytime: Some(false),
                vara_weekday_idx: None,
                next_boundary_jd: None,
                next_boundary_label: None,
            };
        }
        RiseTransOutcome::Unavailable { reason } => {
            return SolarWindowInfo {
                location_present: true,
                location_name: location_name.to_string(),
                timezone: tz_name.to_string(),
                lat,
                lon,
                status: SolarDayStatus::Unavailable(reason),
                sunrise_jd: None,
                sunset_jd: None,
                next_sunrise_jd: None,
                is_daytime: None,
                vara_weekday_idx: None,
                next_boundary_jd: None,
                next_boundary_label: None,
            };
        }
    };

    // If prev_sr happened to land > jd_ut (e.g. close to solar rise yesterday), step back 1.05d
    if prev_sr > jd_ut {
        if let RiseTransOutcome::Event { jd_ut: earlier } =
            compute_rise_set_ut(jd_ut - 2.25, SE_SUN as i32, lat, lon, 0.0, true, conv)
        {
            prev_sr = earlier;
        }
    }
    // Or if another sunrise occurred between prev_sr + 0.08 and jd_ut, advance once
    for _ in 0..2 {
        if let RiseTransOutcome::Event { jd_ut: cand } =
            compute_rise_set_ut(prev_sr + 0.08, SE_SUN as i32, lat, lon, 0.0, true, conv)
        {
            if cand <= jd_ut {
                prev_sr = cand;
            } else {
                let next_sr = cand;
                let sunset_opt = match compute_rise_set_ut(
                    prev_sr + 0.01,
                    SE_SUN as i32,
                    lat,
                    lon,
                    0.0,
                    false,
                    conv,
                ) {
                    RiseTransOutcome::Event { jd_ut: ss } if ss > prev_sr && ss < next_sr => Some(ss),
                    _ => None,
                };
                if let Some(ss) = sunset_opt {
                    let is_day = jd_ut < ss;
                    let (nb_jd, nb_lbl) = if is_day {
                        (Some(ss), Some("Sunset".to_string()))
                    } else {
                        (Some(next_sr), Some("Sunrise".to_string()))
                    };
                    let vara_idx = Some(weekday_sun0_from_jd_tz(prev_sr, tz_name));
                    return SolarWindowInfo {
                        location_present: true,
                        location_name: location_name.to_string(),
                        timezone: tz_name.to_string(),
                        lat,
                        lon,
                        status: SolarDayStatus::Available,
                        sunrise_jd: Some(prev_sr),
                        sunset_jd: Some(ss),
                        next_sunrise_jd: Some(next_sr),
                        is_daytime: Some(is_day),
                        vara_weekday_idx: vara_idx,
                        next_boundary_jd: nb_jd,
                        next_boundary_label: nb_lbl,
                    };
                }
                break;
            }
        } else {
            break;
        }
    }

    SolarWindowInfo {
        location_present: true,
        location_name: location_name.to_string(),
        timezone: tz_name.to_string(),
        lat,
        lon,
        status: SolarDayStatus::Unavailable("Sunrise/Sunset transition outside bracket".into()),
        sunrise_jd: None,
        sunset_jd: None,
        next_sunrise_jd: None,
        is_daytime: None,
        vara_weekday_idx: None,
        next_boundary_jd: None,
        next_boundary_label: None,
    }
}

#[derive(Debug, Clone)]
struct KaalWindow {
    name: &'static str,
    start_jd: f64,
    end_jd: f64,
    active_now: bool,
}

#[derive(Debug, Clone)]
struct PanchangaSummary {
    tithi_number: usize,    // 1..30
    paksha: &'static str,   // Shukla / Krishna
    tithi_name: String,
    tithi_elapsed_pct: f64,
    tithi_end_jd: Option<f64>,
    nakshatra_index: usize, // 0..26
    nakshatra_name: &'static str,
    nakshatra_pada: u8,     // 1..4
    nakshatra_lord: &'static str,
    nakshatra_elapsed_pct: f64,
    nakshatra_end_jd: Option<f64>,
    yoga_name: &'static str,
    yoga_elapsed_pct: f64,
    karana_index: usize,    // 0..59
    karana_name: &'static str,
    vara_label: String,
    vara_ruler: String,
    rahu_kaal: Option<KaalWindow>,
    yamaganda: Option<KaalWindow>,
    gulika: Option<KaalWindow>,
    abhijit_muhurta: Option<KaalWindow>,
    is_wednesday_no_abhijit: bool,
}

fn fast_sidereal_sun_moon(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    ayanamsa_id: i32,
) -> Option<(f64, f64)> {
    let a = compute_full_chart_analysis_with_sidereal(
        jd_ut,
        lat,
        lon,
        "W",
        Some(ayanamsa_id),
        None,
        &[SE_SUN as i32, SE_MOON as i32],
    )
    .ok()?;
    let sun = a.planets.iter().find(|p| p.id == SE_SUN as i32)?.lon;
    let moon = a.planets.iter().find(|p| p.id == SE_MOON as i32)?.lon;
    Some((sun, moon))
}

fn compute_panchanga(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    ayanamsa_id: i32,
    sidereal_analysis: &FullChartAnalysis,
    solar: &SolarWindowInfo,
) -> Option<PanchangaSummary> {
    let sun = sidereal_analysis.planets.iter().find(|p| p.id == SE_SUN as i32)?;
    let moon = sidereal_analysis.planets.iter().find(|p| p.id == SE_MOON as i32)?;

    // Tithi uses Moon - Sun elongation (frame-invariant) via exact integer CircleTicks
    let diff_deg = mod_360(moon.lon - sun.lon);
    let diff_ticks = CircleTicks::from_deg(diff_deg);
    let (tithi_cell, tithi_rem) = diff_ticks.partition_exact(TICKS_PER_TITHI);
    let tithi_index = (tithi_cell as usize) % 30;
    let (paksha, tithi_name) = format_tithi_name(tithi_index);
    let tithi_elapsed_pct = (tithi_rem as f64 / TICKS_PER_TITHI as f64) * 100.0;
    let target_tithi_deg = ((tithi_index + 1) as f64 * 12.0) % 360.0;
    let tithi_end_jd = brent_root_angle_offset(
        jd_ut,
        0.0,
        1.45,
        1e-5,
        48,
        |t| {
            let (s, m) = fast_sidereal_sun_moon(t, lat, lon, ayanamsa_id).unwrap_or((sun.lon, moon.lon));
            signed_angle_diff_deg(mod_360(m - s), target_tithi_deg)
        },
    );

    // Nakshatra & Pada from exact sidereal Moon ticks
    let moon_ticks = CircleTicks::from_deg(moon.lon);
    let (nak_cell, nak_rem) = moon_ticks.partition_exact(TICKS_PER_NAKSHATRA);
    let nakshatra_index = (nak_cell as usize) % 27;
    let (pada_cell, _) = moon_ticks.partition_exact(TICKS_PER_PADA);
    let nakshatra_pada = ((pada_cell % 4) + 1) as u8;
    let nakshatra_elapsed_pct = (nak_rem as f64 / TICKS_PER_NAKSHATRA as f64) * 100.0;
    let target_nak_deg = (((nakshatra_index + 1) as f64) * (360.0 / 27.0)) % 360.0;
    let nakshatra_end_jd = brent_root_angle_offset(
        jd_ut,
        0.0,
        1.35,
        1e-5,
        48,
        |t| {
            let (_, m) = fast_sidereal_sun_moon(t, lat, lon, ayanamsa_id).unwrap_or((sun.lon, moon.lon));
            signed_angle_diff_deg(m, target_nak_deg)
        },
    );

    // Yoga from sidereal (Sun + Moon) ticks
    let sum_ticks = CircleTicks::from_deg(mod_360(sun.lon + moon.lon));
    let (yoga_cell, yoga_rem) = sum_ticks.partition_exact(TICKS_PER_NAKSHATRA);
    let yoga_index = (yoga_cell as usize) % 27;
    let yoga_elapsed_pct = (yoga_rem as f64 / TICKS_PER_NAKSHATRA as f64) * 100.0;

    // Karana from exact half-tithi ticks
    let (karana_cell, _) = diff_ticks.partition_exact(TICKS_PER_KARANA);
    let karana_index = (karana_cell as usize) % 60;

    let (vara_label, vara_ruler) = match solar.vara_weekday_idx {
        Some(wd) => (
            VARA_NAMES[wd % 7].to_string(),
            VARA_RULERS[wd % 7].to_string(),
        ),
        None => (
            match solar.status {
                SolarDayStatus::MissingLocation => "Vara requires city (sunrise)".to_string(),
                _ => "Vara unavailable (circumpolar)".to_string(),
            },
            "—".to_string(),
        ),
    };

    let (mut rahu_kaal, mut yamaganda, mut gulika, mut abhijit) = (None, None, None, None);
    let mut is_wed = false;
    if let (Some(sr), Some(ss), Some(wd)) = (solar.sunrise_jd, solar.sunset_jd, solar.vara_weekday_idx) {
        let wd = wd % 7;
        is_wed = wd == 3;
        let span = ss - sr;
        if span > 0.0 {
            let oct = span / 8.0;
            let make_oct = |name: &'static str, slot: usize| {
                let s = sr + (slot as f64) * oct;
                let e = s + oct;
                KaalWindow {
                    name,
                    start_jd: s,
                    end_jd: e,
                    active_now: jd_ut >= s && jd_ut < e,
                }
            };
            rahu_kaal = Some(make_oct("Rahu Kaal", RAHU_KAAL_OCTANT[wd]));
            yamaganda = Some(make_oct("Yamaganda", YAMAGANDA_OCTANT[wd]));
            gulika = Some(make_oct("Gulika Kaal", GULIKA_OCTANT[wd]));

            if !is_wed {
                let mid = (sr + ss) * 0.5;
                let half_muhurta = span / 30.0; // 1/15th of daytime centered at local apparent noon
                let s = mid - half_muhurta;
                let e = mid + half_muhurta;
                abhijit = Some(KaalWindow {
                    name: "Abhijit Muhurta",
                    start_jd: s,
                    end_jd: e,
                    active_now: jd_ut >= s && jd_ut < e,
                });
            }
        }
    }

    Some(PanchangaSummary {
        tithi_number: tithi_index + 1,
        paksha,
        tithi_name,
        tithi_elapsed_pct,
        tithi_end_jd,
        nakshatra_index,
        nakshatra_name: NAKSHATRA_NAMES[nakshatra_index],
        nakshatra_pada,
        nakshatra_lord: VIMSHOTTARI_NAK_LORDS[nakshatra_index % 9],
        nakshatra_elapsed_pct,
        nakshatra_end_jd,
        yoga_name: YOGA_NAMES[yoga_index],
        yoga_elapsed_pct,
        karana_index,
        karana_name: karana_name_for_index(karana_index),
        vara_label,
        vara_ruler,
        rahu_kaal,
        yamaganda,
        gulika,
        abhijit_muhurta: abhijit,
        is_wednesday_no_abhijit: is_wed,
    })
}

#[derive(Debug, Clone)]
struct PlanetaryHourInfo {
    day_lord: String,
    hour_lord: String,
    is_day: bool,
    hour_index_1based: u8, // 1..12 in day or night
    start_jd: f64,
    end_jd: f64,
    progress_pct: f64,
}

fn compute_planetary_hour(jd_ut: f64, solar: &SolarWindowInfo) -> Option<PlanetaryHourInfo> {
    let (Some(sr), Some(ss), Some(next_sr), Some(wd)) = (
        solar.sunrise_jd,
        solar.sunset_jd,
        solar.next_sunrise_jd,
        solar.vara_weekday_idx,
    ) else {
        return None;
    };
    let day_lord = VARA_RULERS[wd % 7];
    let chaldean_start = CHALDEAN_ORDER
        .iter()
        .position(|&n| n == day_lord)
        .unwrap_or(3);

    if jd_ut >= sr && jd_ut < ss && ss > sr {
        let len = (ss - sr) / 12.0;
        let idx0 = (((jd_ut - sr) / len).floor() as usize).min(11);
        let h_start = sr + idx0 as f64 * len;
        let h_end = h_start + len;
        let prog = ((jd_ut - h_start) / len * 100.0).clamp(0.0, 100.0);
        let hour_lord = CHALDEAN_ORDER[(chaldean_start + idx0) % 7];
        Some(PlanetaryHourInfo {
            day_lord: day_lord.to_string(),
            hour_lord: hour_lord.to_string(),
            is_day: true,
            hour_index_1based: (idx0 + 1) as u8,
            start_jd: h_start,
            end_jd: h_end,
            progress_pct: prog,
        })
    } else if jd_ut >= ss && jd_ut < next_sr && next_sr > ss {
        let len = (next_sr - ss) / 12.0;
        let idx0 = (((jd_ut - ss) / len).floor() as usize).min(11);
        let h_start = ss + idx0 as f64 * len;
        let h_end = h_start + len;
        let prog = ((jd_ut - h_start) / len * 100.0).clamp(0.0, 100.0);
        let hour_lord = CHALDEAN_ORDER[(chaldean_start + 12 + idx0) % 7];
        Some(PlanetaryHourInfo {
            day_lord: day_lord.to_string(),
            hour_lord: hour_lord.to_string(),
            is_day: false,
            hour_index_1based: (idx0 + 1) as u8,
            start_jd: h_start,
            end_jd: h_end,
            progress_pct: prog,
        })
    } else {
        None
    }
}

fn format_sign_deg(p: &AnalyzedPlanet) -> String {
    let abbr = SIGN_ABBR[(p.sign_index as usize) % 12];
    let rx = if p.is_retrograde && !is_lunar_node_body(p.id, &p.name) {
        " Rx"
    } else {
        ""
    };
    format!("{}° {} {:02}′{}", p.deg, abbr, p.min, rx)
}

fn format_angle_short(lon: f64) -> String {
    let a = AngleDeg::new(lon);
    let (deg, min, _) = a.dms();
    let abbr = SIGN_ABBR[(a.sign_index() as usize) % 12];
    format!("{deg}° {abbr} {min:02}′")
}

fn planet_glyph_char(id: i32, name: &str) -> &'static str {
    match id as u32 {
        SE_SUN => "☉",
        SE_MOON => "☽",
        SE_MERCURY => "☿",
        SE_VENUS => "♀",
        SE_MARS => "♂",
        SE_JUPITER => "♃",
        SE_SATURN => "♄",
        SE_URANUS => "♅",
        SE_NEPTUNE => "♆",
        SE_PLUTO => "♇",
        SE_CHIRON => "⚷",
        SE_MEAN_NODE | SE_TRUE_NODE => "☊",
        _ => match name {
            "Ketu" | "South Node" => "☋",
            _ => "★",
        },
    }
}

#[inline]
fn is_lunar_node_body(id: i32, name: &str) -> bool {
    id == SE_MEAN_NODE as i32
        || id == SE_TRUE_NODE as i32
        || id == -2
        || name.eq_ignore_ascii_case("Rahu")
        || name.eq_ignore_ascii_case("Ketu")
        || name.eq_ignore_ascii_case("North Node")
        || name.eq_ignore_ascii_case("South Node")
}

fn compute_tara_bala_for(natal_moon_nak: usize, transit_moon_nak: usize) -> (u8, &'static str, &'static str) {
    // Vedic Tara cycle 1..=9 counting from Janma Nakshatra inclusively
    let count = ((transit_moon_nak + 27 - (natal_moon_nak % 27)) % 27) % 9 + 1;
    let (name, quality) = match count {
        1 => ("Janma", "Caution · Mixed"),
        2 => ("Sampat", "Auspicious (Wealth)"),
        3 => ("Vipat", "Obstacles · Allow extra time"),
        4 => ("Kshema", "Favorable (Wellbeing)"),
        5 => ("Pratyak", "Friction · Pause"),
        6 => ("Sadhaka", "Success (Achievement)"),
        7 => ("Naidhana", "Inauspicious · Defer new starts"),
        8 => ("Mitra", "Supportive (Friend)"),
        _ => ("Paramamitra", "Highly Auspicious"),
    };
    (count as u8, name, quality)
}

fn compute_chandra_bala_for(natal_moon_rashi: usize, transit_moon_rashi: usize) -> (u8, bool, &'static str) {
    let house = (((transit_moon_rashi + 12 - (natal_moon_rashi % 12)) % 12) + 1) as u8;
    let favorable = matches!(house, 1 | 3 | 6 | 7 | 10 | 11);
    let summary = if favorable {
        "Chandra Bala Strong"
    } else if matches!(house, 4 | 8 | 12) {
        "Ashtama/Dusthana Caution"
    } else {
        "Moderate Gochar"
    };
    (house, favorable, summary)
}

// ─── Vault Lock & Natal Chart Resolution ─────────────────────────────────────

pub(crate) enum PersonalChartResolution {
    NoneRequested,
    VaultLockedRedacted { reason: String },
    Resolved {
        case_title: String,
        chart: CaseChartRecord,
    },
}

pub(crate) fn resolve_personal_chart_in_root(
    vault_root: &Path,
    cfg: &WidgetConfig,
) -> PersonalChartResolution {
    if cfg.privacy_mode == "sky_only" {
        return PersonalChartResolution::NoneRequested;
    }
    let Some(ref cid) = cfg.case_id else {
        return PersonalChartResolution::NoneRequested;
    };
    if cid.trim().is_empty() {
        return PersonalChartResolution::NoneRequested;
    }

    let sec = get_vault_security_status_in_root(vault_root);
    let case_locked = sec.protected_items.iter().any(|it| {
        it.scope_kind == "case" && it.case_id == *cid && !it.unlocked
    });
    if cfg.privacy_mode != "always_allow_natal"
        && ((sec.vault_encrypted && !sec.unlocked) || case_locked)
    {
        return PersonalChartResolution::VaultLockedRedacted {
            reason: "Vault Locked · Tap to Unlock".to_string(),
        };
    }

    let cases_dir = vault_root.join("cases");
    let Some(c): Option<InvestigationCase> = get_case_in_dir(&cases_dir, cid) else {
        return PersonalChartResolution::VaultLockedRedacted {
            reason: format!("Linked case '{cid}' unavailable"),
        };
    };

    let target_chart = if let Some(ref ch_id) = cfg.chart_id {
        c.charts
            .iter()
            .find(|ch| ch.id == *ch_id)
            .cloned()
            .or_else(|| c.charts.first().cloned())
    } else {
        c.charts.first().cloned()
    };

    match target_chart {
        Some(ch) => PersonalChartResolution::Resolved {
            case_title: c.title,
            chart: ch,
        },
        None => PersonalChartResolution::VaultLockedRedacted {
            reason: format!("Case '{}' has no charts yet", c.title),
        },
    }
}

// ─── Shared Context & Slot Evaluator ─────────────────────────────────────────

struct EvalCtx<'a> {
    jd_ut: f64,
    cfg: &'a WidgetConfig,
    trop_analysis: &'a FullChartAnalysis,
    sid_analysis: &'a FullChartAnalysis,
    sid_ayanamsa_id: i32,
    solar: &'a SolarWindowInfo,
    panchanga: Option<&'a PanchangaSummary>,
    hour_info: Option<&'a PlanetaryHourInfo>,
    natal_case_title: Option<&'a str>,
    natal_chart: Option<&'a CaseChartRecord>,
    natal_trop: Option<&'a FullChartAnalysis>,
    natal_sid: Option<&'a FullChartAnalysis>,
    vault_redacted: bool,
}

fn evaluate_atomic_slot(slot_id: &str, ctx: &EvalCtx<'_>) -> WidgetRow {
    let active_analysis = if ctx.cfg.tradition == "vedic" {
        ctx.sid_analysis
    } else {
        ctx.trop_analysis
    };
    let tz = &ctx.solar.timezone;

    match slot_id {
        "sun_pos" => {
            if let Some(p) = active_analysis.planets.iter().find(|p| p.id == SE_SUN as i32) {
                WidgetRow {
                    id: "sun_pos".into(),
                    label: "Sun".into(),
                    value: format_sign_deg(p),
                    detail: if ctx.cfg.tradition == "vedic" {
                        "Sidereal Lahiri".into()
                    } else {
                        "Tropical".into()
                    },
                    glyph: "☉".into(),
                    tone: "gold".into(),
                    kb_slug: "kb://bodies/sun".into(),
                }
            } else {
                empty_slot("sun_pos", "Sun", "Unavailable", "kb://bodies/sun")
            }
        }
        "moon_pos" => {
            if let Some(p) = active_analysis.planets.iter().find(|p| p.id == SE_MOON as i32) {
                let nak_detail = match (&p.nakshatra, p.nakshatra_pada) {
                    (Some(n), Some(pd)) => format!("{n} P{pd}"),
                    _ => p.sign_name.clone(),
                };
                WidgetRow {
                    id: "moon_pos".into(),
                    label: "Moon".into(),
                    value: format_sign_deg(p),
                    detail: nak_detail,
                    glyph: "☽".into(),
                    tone: "accent".into(),
                    kb_slug: "kb://bodies/moon".into(),
                }
            } else {
                empty_slot("moon_pos", "Moon", "Unavailable", "kb://bodies/moon")
            }
        }
        "asc_mc" => {
            if !ctx.solar.location_present {
                WidgetRow {
                    id: "asc_mc".into(),
                    label: "Asc & MC".into(),
                    value: "Set city".into(),
                    detail: "Required for angles".into(),
                    glyph: "AC".into(),
                    tone: "caution".into(),
                    kb_slug: "kb://houses/angles".into(),
                }
            } else {
                WidgetRow {
                    id: "asc_mc".into(),
                    label: "Asc & MC".into(),
                    value: format!("{} · {}", format_angle_short(active_analysis.asc), format_angle_short(active_analysis.mc)),
                    detail: format!("Houses {}", active_analysis.hsys),
                    glyph: "AC".into(),
                    tone: "neutral".into(),
                    kb_slug: "kb://houses/angles".into(),
                }
            }
        }
        "moon_phase" => {
            let sun_lon = ctx.trop_analysis.planets.iter().find(|p| p.id == SE_SUN as i32).map(|p| p.lon).unwrap_or(0.0);
            let moon_lon = ctx.trop_analysis.planets.iter().find(|p| p.id == SE_MOON as i32).map(|p| p.lon).unwrap_or(0.0);
            let (_, illum, name) = lunar_phase_summary(sun_lon, moon_lon);
            WidgetRow {
                id: "moon_phase".into(),
                label: "Lunar Phase".into(),
                value: format!("{name} ({illum:.0}%)"),
                detail: ctx
                    .panchanga
                    .map(|p| p.tithi_name.clone())
                    .unwrap_or_else(|| "Synodic Cycle".into()),
                glyph: "◑".into(),
                tone: "accent".into(),
                kb_slug: "kb://motions/lunar-phases".into(),
            }
        }
        "tithi" => match ctx.panchanga {
            Some(p) => {
                let end_str = p
                    .tithi_end_jd
                    .map(|jd| format!("Ends {}", jd_to_local_hm(jd, tz)))
                    .unwrap_or_else(|| format!("{:.0}% elapsed", p.tithi_elapsed_pct));
                WidgetRow {
                    id: "tithi".into(),
                    label: "Tithi".into(),
                    value: p.tithi_name.clone(),
                    detail: format!("#{} · {end_str}", p.tithi_number),
                    glyph: "◐".into(),
                    tone: "gold".into(),
                    kb_slug: "kb://vedic/panchanga".into(),
                }
            }
            None => empty_slot("tithi", "Tithi", "Unavailable", "kb://vedic/panchanga"),
        },
        "nakshatra" => match ctx.panchanga {
            Some(p) => {
                let end_str = p
                    .nakshatra_end_jd
                    .map(|jd| format!("Ends {}", jd_to_local_hm(jd, tz)))
                    .unwrap_or_else(|| format!("{:.0}%", p.nakshatra_elapsed_pct));
                WidgetRow {
                    id: "nakshatra".into(),
                    label: "Nakshatra".into(),
                    value: format!("{} P{}", p.nakshatra_name, p.nakshatra_pada),
                    detail: format!("Lord: {} · {end_str}", p.nakshatra_lord),
                    glyph: "★".into(),
                    tone: "accent".into(),
                    kb_slug: "kb://vedic/nakshatras".into(),
                }
            }
            None => empty_slot("nakshatra", "Nakshatra", "Unavailable", "kb://vedic/nakshatras"),
        },
        "yoga_panchanga" => match ctx.panchanga {
            Some(p) => WidgetRow {
                id: "yoga_panchanga".into(),
                label: "Yoga".into(),
                value: p.yoga_name.to_string(),
                detail: format!("{:.0}% elapsed", p.yoga_elapsed_pct),
                glyph: "ॐ".into(),
                tone: "neutral".into(),
                kb_slug: "kb://vedic/panchanga".into(),
            },
            None => empty_slot("yoga_panchanga", "Yoga", "Unavailable", "kb://vedic/panchanga"),
        },
        "karana" => match ctx.panchanga {
            Some(p) => WidgetRow {
                id: "karana".into(),
                label: "Karana".into(),
                value: p.karana_name.to_string(),
                detail: format!("Half-Tithi {}/60", p.karana_index + 1),
                glyph: "❖".into(),
                tone: if p.karana_name == "Vishti" { "caution".into() } else { "neutral".into() },
                kb_slug: "kb://vedic/panchanga".into(),
            },
            None => empty_slot("karana", "Karana", "Unavailable", "kb://vedic/panchanga"),
        },
        "rahu_kaal" => match ctx.panchanga.and_then(|p| p.rahu_kaal.as_ref()) {
            Some(rk) => WidgetRow {
                id: "rahu_kaal".into(),
                label: "Rahu Kaal".into(),
                value: format!("{}–{}", jd_to_local_hm(rk.start_jd, tz), jd_to_local_hm(rk.end_jd, tz)),
                detail: if rk.active_now {
                    "ACTIVE NOW · Caution".into()
                } else if ctx.jd_ut < rk.start_jd {
                    let mins = ((rk.start_jd - ctx.jd_ut) * 1440.0).round() as i64;
                    format!("Starts in {}h {:02}m", mins / 60, mins % 60)
                } else {
                    "Cleared for today".into()
                },
                glyph: "☊".into(),
                tone: if rk.active_now { "caution".into() } else { "good".into() },
                kb_slug: "kb://vedic/rahu-kaal".into(),
            },
            None => WidgetRow {
                id: "rahu_kaal".into(),
                label: "Rahu Kaal".into(),
                value: match ctx.solar.status {
                    SolarDayStatus::MissingLocation => "Set city".into(),
                    SolarDayStatus::CircumpolarDay => "Polar day".into(),
                    SolarDayStatus::CircumpolarNight => "Polar night".into(),
                    _ => "Unavailable".into(),
                },
                detail: "Needs valid sunrise/sunset".into(),
                glyph: "☊".into(),
                tone: "caution".into(),
                kb_slug: "kb://vedic/rahu-kaal".into(),
            },
        },
        "abhijit_muhurta" => match ctx.panchanga {
            Some(p) if p.is_wednesday_no_abhijit => WidgetRow {
                id: "abhijit_muhurta".into(),
                label: "Abhijit Muhurta".into(),
                value: "Omitted (Budhavara)".into(),
                detail: "Traditional Wednesday rule".into(),
                glyph: "☀".into(),
                tone: "caution".into(),
                kb_slug: "kb://vedic/muhurta".into(),
            },
            Some(p) => match &p.abhijit_muhurta {
                Some(ab) => WidgetRow {
                    id: "abhijit_muhurta".into(),
                    label: "Abhijit Muhurta".into(),
                    value: format!("{}–{}", jd_to_local_hm(ab.start_jd, tz), jd_to_local_hm(ab.end_jd, tz)),
                    detail: if ab.active_now {
                        "ACTIVE NOW · Auspicious".into()
                    } else {
                        "Solar Noon 1/15th window".into()
                    },
                    glyph: "☀".into(),
                    tone: if ab.active_now { "good".into() } else { "gold".into() },
                    kb_slug: "kb://vedic/muhurta".into(),
                },
                None => empty_slot("abhijit_muhurta", "Abhijit Muhurta", "Needs Sunrise/Sunset", "kb://vedic/muhurta"),
            },
            None => empty_slot("abhijit_muhurta", "Abhijit Muhurta", "Unavailable", "kb://vedic/muhurta"),
        },
        "planetary_hour" => match ctx.hour_info {
            Some(hr) => {
                let mins_left = ((hr.end_jd - ctx.jd_ut) * 1440.0).max(0.0).round() as i64;
                WidgetRow {
                    id: "planetary_hour".into(),
                    label: "Planetary Hour".into(),
                    value: format!("{} Hr · {} Day", hr.hour_lord, hr.day_lord),
                    detail: format!(
                        "{} #{} · {}m left ({}–{})",
                        if hr.is_day { "Diurnal" } else { "Nocturnal" },
                        hr.hour_index_1based,
                        mins_left,
                        jd_to_local_hm(hr.start_jd, tz),
                        jd_to_local_hm(hr.end_jd, tz),
                    ),
                    glyph: "⌛".into(),
                    tone: "gold".into(),
                    kb_slug: "kb://timing/planetary-hours".into(),
                }
            }
            None => WidgetRow {
                id: "planetary_hour".into(),
                label: "Planetary Hour".into(),
                value: match ctx.solar.status {
                    SolarDayStatus::MissingLocation => "Set city".into(),
                    _ => "Circumpolar".into(),
                },
                detail: "Chaldean hours follow local horizon".into(),
                glyph: "⌛".into(),
                tone: "caution".into(),
                kb_slug: "kb://timing/planetary-hours".into(),
            },
        },
        "chandra_bala" => {
            if ctx.vault_redacted {
                return locked_slot("chandra_bala", "Chandra Bala", "kb://vedic/gochar");
            }
            match (ctx.natal_sid, ctx.sid_analysis.planets.iter().find(|p| p.id == SE_MOON as i32)) {
                (Some(ns), Some(tr_moon)) => {
                    if let Some(nat_moon) = ns.planets.iter().find(|p| p.id == SE_MOON as i32) {
                        let (house, fav, summary) =
                            compute_chandra_bala_for(nat_moon.sign_index as usize, tr_moon.sign_index as usize);
                        WidgetRow {
                            id: "chandra_bala".into(),
                            label: "Chandra Bala".into(),
                            value: format!("{house}H from Janma"),
                            detail: format!("{summary} ({})", ctx.natal_case_title.unwrap_or("Chart")),
                            glyph: "☽".into(),
                            tone: if fav { "good".into() } else { "caution".into() },
                            kb_slug: "kb://vedic/gochar".into(),
                        }
                    } else {
                        empty_slot("chandra_bala", "Chandra Bala", "Natal Moon missing", "kb://vedic/gochar")
                    }
                }
                _ => empty_slot("chandra_bala", "Chandra Bala", "Link a natal chart", "kb://vedic/gochar"),
            }
        }
        "tara_bala" => {
            if ctx.vault_redacted {
                return locked_slot("tara_bala", "Tara Bala", "kb://vedic/tara-bala");
            }
            match (ctx.natal_sid, ctx.panchanga) {
                (Some(ns), Some(p)) => {
                    if let Some(nat_moon) = ns.planets.iter().find(|m| m.id == SE_MOON as i32) {
                        let (natal_nak, _) = CircleTicks::from_deg(nat_moon.lon).partition_exact(TICKS_PER_NAKSHATRA);
                        let (t_num, t_name, t_qual) = compute_tara_bala_for(natal_nak as usize, p.nakshatra_index);
                        WidgetRow {
                            id: "tara_bala".into(),
                            label: "Tara Bala".into(),
                            value: format!("{t_name} ({t_num}/9)"),
                            detail: format!("{t_qual} · Janma {}", NAKSHATRA_NAMES[(natal_nak as usize) % 27]),
                            glyph: "✦".into(),
                            tone: if matches!(t_num, 2 | 4 | 6 | 8 | 9) { "good".into() } else { "caution".into() },
                            kb_slug: "kb://vedic/tara-bala".into(),
                        }
                    } else {
                        empty_slot("tara_bala", "Tara Bala", "Natal Moon missing", "kb://vedic/tara-bala")
                    }
                }
                _ => empty_slot("tara_bala", "Tara Bala", "Link a natal chart", "kb://vedic/tara-bala"),
            }
        }
        "retrograde_list" => {
            let rx: Vec<&AnalyzedPlanet> = active_analysis
                .planets
                .iter()
                .filter(|p| !is_lunar_node_body(p.id, &p.name) && p.is_retrograde)
                .collect();
            if rx.is_empty() {
                WidgetRow {
                    id: "retrograde_list".into(),
                    label: "Retrogrades".into(),
                    value: "0 Rx · All Direct".into(),
                    detail: "Mercury through Pluto direct".into(),
                    glyph: "→".into(),
                    tone: "good".into(),
                    kb_slug: "kb://motions/retrograde-planets".into(),
                }
            } else {
                let glyphs: Vec<String> = rx
                    .iter()
                    .map(|p| format!("{} {}", planet_glyph_char(p.id, &p.name), p.name))
                    .collect();
                WidgetRow {
                    id: "retrograde_list".into(),
                    label: "Retrogrades".into(),
                    value: format!("{} Rx", rx.len()),
                    detail: glyphs.join(" · "),
                    glyph: "℞".into(),
                    tone: "caution".into(),
                    kb_slug: "kb://motions/retrograde-planets".into(),
                }
            }
        }
        "voc_moon" => {
            let lun = compute_lunation_context_out_with_sidereal(
                ctx.jd_ut,
                2.0,
                35.0,
                ctx.cfg.ayanamsa_id,
                None,
            );
            match lun {
                Ok(out) => WidgetRow {
                    id: "voc_moon".into(),
                    label: "Moon Void of Course".into(),
                    value: if out.is_moon_void_of_course {
                        "Void of Course".into()
                    } else {
                        "Applying In-Sign".into()
                    },
                    detail: format!("Phase: {}", out.moon_phase_name),
                    glyph: "☽".into(),
                    tone: if out.is_moon_void_of_course { "caution".into() } else { "good".into() },
                    kb_slug: "kb://motions/lunar-phases".into(),
                },
                Err(_) => empty_slot("voc_moon", "Moon VoC", "Unavailable", "kb://motions/lunar-phases"),
            }
        }
        "cazimi_oob" => {
            let phen = compute_sky_phenomena(
                ctx.jd_ut,
                &[
                    SE_MOON as i32,
                    SE_MERCURY as i32,
                    SE_VENUS as i32,
                    SE_MARS as i32,
                    SE_JUPITER as i32,
                    SE_SATURN as i32,
                ],
            );
            let mut tags = Vec::new();
            for ph in &phen {
                let low = ph.solar_visibility_state.to_ascii_lowercase();
                if low.contains("cazimi") {
                    tags.push(format!("{} Cazimi!", ph.name));
                } else if low.contains("combust") {
                    tags.push(format!("{} Combust", ph.name));
                }
            }
            for p in ctx.trop_analysis.planets.iter().filter(|p| p.is_out_of_bounds) {
                tags.push(format!("{} OOB ({:.1}°)", p.name, p.dec));
            }
            WidgetRow {
                id: "cazimi_oob".into(),
                label: "Cazimi & OOB".into(),
                value: if tags.is_empty() {
                    "Clear · Normal bounds".into()
                } else {
                    tags.into_iter().take(2).collect::<Vec<_>>().join(" · ")
                },
                detail: "Solar orb & >23°26′ declination".into(),
                glyph: "☉".into(),
                tone: "gold".into(),
                kb_slug: "kb://astronomy/planetary-phases-and-seasons".into(),
            }
        }
        "active_dasha" => {
            if ctx.vault_redacted {
                return locked_slot("active_dasha", "Vimshottari Dasha", "kb://vedic/vimshottari-dasha");
            }
            match ctx.natal_chart {
                Some(ch) => {
                    let hsys = ch.hsys.as_str();
                    match compute_chart_dasha_timeline(
                        ch.jd_ut,
                        ch.lat,
                        ch.lon,
                        hsys,
                        DashaSystem::Vimshottari,
                        DashaYearBasis::Tropical3652422,
                        DashaSeed::Moon,
                        3,
                        120.0,
                        Some(ctx.jd_ut),
                        Some(ctx.sid_ayanamsa_id),
                        None,
                    ) {
                        Ok(res) => {
                            let stack = &res.active;
                            let shift_detail = stack
                                .next_pratyantardasha_shift
                                .as_ref()
                                .or(stack.next_antardasha_shift.as_ref())
                                .map(|s| format!("Next {} {} in {:.1}d", s.level_label, s.lord, s.days_until))
                                .unwrap_or_else(|| format!("Birth Nakshatra: {}", res.nakshatra_name));
                            WidgetRow {
                                id: "active_dasha".into(),
                                label: "Vimshottari".into(),
                                value: stack.summary_line.clone(),
                                detail: shift_detail,
                                glyph: "ॐ".into(),
                                tone: "gold".into(),
                                kb_slug: "kb://vedic/vimshottari-dasha".into(),
                            }
                        }
                        Err(e) => empty_slot("active_dasha", "Vimshottari", &e, "kb://vedic/vimshottari-dasha"),
                    }
                }
                None => empty_slot("active_dasha", "Vimshottari", "Link a natal chart", "kb://vedic/vimshottari-dasha"),
            }
        }
        "zr_period" => {
            if ctx.vault_redacted {
                return locked_slot("zr_period", "Zodiacal Releasing", "kb://timing/zodiacal-releasing");
            }
            match (ctx.natal_chart, ctx.natal_trop) {
                (Some(ch), Some(nt)) => {
                    // Fortune = lot index 0; Spirit = lot index 1
                    let lot_entry = nt.lots.get(1).or_else(|| nt.lots.first());
                    if let Some(lot) = lot_entry {
                        let lot_sign = Sign::from_index(lot.sign_index as usize);
                        let birth_ndt = jd_to_utc(ch.jd_ut);
                        let at_ndt = jd_to_utc(ctx.jd_ut);
                        let l1 = crate::zr::compute_l1(birth_ndt, lot_sign, 110.0);
                        let l2 = crate::zr::compute_subperiods(&l1, 2);
                        let active_l1 = l1.iter().find(|p| p.start <= at_ndt && at_ndt < p.end);
                        let active_l2 = l2.iter().find(|p| p.start <= at_ndt && at_ndt < p.end);
                        let val = match (active_l1, active_l2) {
                            (Some(a), Some(b)) => format!("L1 {:?} · L2 {:?}", a.sign, b.sign),
                            (Some(a), None) => format!("L1 {:?}", a.sign),
                            _ => "Out of 110y span".to_string(),
                        };
                        let lob_note = active_l2.map(|b| if b.is_lob { " · LoB Peak" } else { "" }).unwrap_or("");
                        WidgetRow {
                            id: "zr_period".into(),
                            label: format!("ZR ({})", lot.name),
                            value: val,
                            detail: format!("Peak angularity & bounds{lob_note}"),
                            glyph: "⏳".into(),
                            tone: "accent".into(),
                            kb_slug: "kb://timing/zodiacal-releasing".into(),
                        }
                    } else {
                        empty_slot("zr_period", "Zodiacal Releasing", "Natal lots unavailable", "kb://timing/zodiacal-releasing")
                    }
                }
                _ => empty_slot("zr_period", "Zodiacal Releasing", "Link a natal chart", "kb://timing/zodiacal-releasing"),
            }
        }
        "annual_profection" => {
            if ctx.vault_redacted {
                return locked_slot("annual_profection", "Annual Profection", "kb://timing/profections");
            }
            match (ctx.natal_chart, ctx.natal_trop) {
                (Some(ch), Some(nt)) if ctx.jd_ut >= ch.jd_ut => {
                    let age = ((ctx.jd_ut - ch.jd_ut) / 365.24219878).floor() as u32;
                    let house_idx = (age % 12) as usize;
                    let asc_sign_idx = (nt.asc.rem_euclid(360.0) / 30.0).floor() as usize % 12;
                    let prof_sign_idx = (asc_sign_idx + house_idx) % 12;
                    let lord_id = traditional_domicile_ruler_id(Sign::from_index(prof_sign_idx));
                    let prof = &PROFECTION_HOUSES[house_idx];
                    WidgetRow {
                        id: "annual_profection".into(),
                        label: "Annual Profection".into(),
                        value: format!("Age {age}: {}H {}", prof.ordinal, SIGN_NAMES[prof_sign_idx]),
                        detail: format!("Time Lord: {} ({})", body_name(lord_id), prof.angularity),
                        glyph: "☉".into(),
                        tone: "gold".into(),
                        kb_slug: "kb://timing/profections".into(),
                    }
                }
                _ => empty_slot("annual_profection", "Annual Profection", "Link a natal chart", "kb://timing/profections"),
            }
        }
        "firdaria" => {
            if ctx.vault_redacted {
                return locked_slot("firdaria", "Firdaria", "kb://timing/firdaria");
            }
            match (ctx.natal_chart, ctx.natal_trop) {
                (Some(ch), Some(nt)) if ctx.jd_ut >= ch.jd_ut => {
                    let age = ((ctx.jd_ut - ch.jd_ut) / 365.24219878).floor() as u32;
                    let sched = if nt.is_day_chart {
                        &DIURNAL_FIRDARIA
                    } else {
                        &NOCTURNAL_FIRDARIA
                    };
                    let f = compute_firdaria_for_year(age, sched);
                    WidgetRow {
                        id: "firdaria".into(),
                        label: "Firdaria".into(),
                        value: f.short_label,
                        detail: if nt.is_day_chart {
                            "Diurnal Sect".into()
                        } else {
                            "Nocturnal Sect".into()
                        },
                        glyph: "☽".into(),
                        tone: "neutral".into(),
                        kb_slug: "kb://timing/firdaria".into(),
                    }
                }
                _ => empty_slot("firdaria", "Firdaria", "Link a natal chart", "kb://timing/firdaria"),
            }
        }
        "tightest_transit" => {
            if ctx.vault_redacted {
                return locked_slot("tightest_transit", "Tightest Transit", "kb://timing/transits");
            }
            match ctx.natal_chart {
                Some(ch) => {
                    let req = TransitRingRequest {
                        base_jd_ut: ch.jd_ut,
                        transit_jd_ut: ctx.jd_ut,
                        has_location: ch.lat.is_some() && ch.lon.is_some(),
                        lat: ch.lat.unwrap_or(ctx.solar.lat),
                        lon: ch.lon.unwrap_or(ctx.solar.lon),
                        hsys: ch.hsys.clone(),
                        transit_lat: Some(ctx.solar.lat),
                        transit_lon: Some(ctx.solar.lon),
                        sidereal_ayanamsa: if ctx.cfg.tradition == "vedic" {
                            Some(ctx.sid_ayanamsa_id)
                        } else {
                            None
                        },
                        sidereal_config: None,
                        body_ids: vec![],
                        chart_options: None,
                        ring_label: Some("Widget Transit".into()),
                    };
                    match build_transit_ring(&req) {
                        Ok(tr) => {
                            if let Some(best) = tr
                                .cross_aspects
                                .iter()
                                .min_by(|a, b| a.orb_deg.partial_cmp(&b.orb_deg).unwrap_or(std::cmp::Ordering::Equal))
                            {
                                WidgetRow {
                                    id: "tightest_transit".into(),
                                    label: "Tightest Transit".into(),
                                    value: format!("{} {} {}", best.body_a, best.aspect_name, best.body_b),
                                    detail: format!(
                                        "Orb {:.2}° ({})",
                                        best.orb_deg,
                                        if best.is_applying { "Applying" } else { "Separating" }
                                    ),
                                    glyph: "☌".into(),
                                    tone: if best.is_applying { "accent".into() } else { "neutral".into() },
                                    kb_slug: "kb://timing/transits".into(),
                                }
                            } else {
                                empty_slot("tightest_transit", "Tightest Transit", "No tight orbs", "kb://timing/transits")
                            }
                        }
                        Err(e) => empty_slot("tightest_transit", "Tightest Transit", &e, "kb://timing/transits"),
                    }
                }
                None => empty_slot("tightest_transit", "Tightest Transit", "Link a natal chart", "kb://timing/transits"),
            }
        }
        "part_of_fortune" => {
            if !ctx.solar.location_present {
                return empty_slot("part_of_fortune", "Part of Fortune", "Set city", "kb://lots/part-of-fortune");
            }
            match compute_arabic_parts(
                ctx.jd_ut,
                ctx.solar.lat,
                ctx.solar.lon,
                ctx.cfg.hsys.as_deref().unwrap_or("W"),
                ctx.cfg.ayanamsa_id,
                None,
                None,
                None,
                None,
                true,
                None,
                &["fortune".to_string()],
            ) {
                Ok(res) => {
                    if let Some(f) = res.parts.first() {
                        let abbr = SIGN_ABBR[(f.sign_index as usize) % 12];
                        WidgetRow {
                            id: "part_of_fortune".into(),
                            label: "Part of Fortune".into(),
                            value: format!("{}° {} {:02}′", f.deg, abbr, f.min),
                            detail: format!("House {} · {}", f.house, if res.is_day_chart { "Day" } else { "Night" }),
                            glyph: "⊗".into(),
                            tone: "gold".into(),
                            kb_slug: "kb://lots/part-of-fortune".into(),
                        }
                    } else {
                        empty_slot("part_of_fortune", "Part of Fortune", "Unavailable", "kb://lots/part-of-fortune")
                    }
                }
                Err(_) => empty_slot("part_of_fortune", "Part of Fortune", "Unavailable", "kb://lots/part-of-fortune"),
            }
        }
        "sabian_sun" => {
            let sun_lon = ctx.trop_analysis.planets.iter().find(|p| p.id == SE_SUN as i32).map(|p| p.lon).unwrap_or(0.0);
            let s = sabian_for_longitude(sun_lon);
            WidgetRow {
                id: "sabian_sun".into(),
                label: "Sun Sabian".into(),
                value: format!("{}° {}", s.degree, s.sign),
                detail: s.image_title,
                glyph: "☉".into(),
                tone: "gold".into(),
                kb_slug: "kb://sabian/overview".into(),
            }
        }
        "sabian_moon" => {
            let moon_lon = ctx.trop_analysis.planets.iter().find(|p| p.id == SE_MOON as i32).map(|p| p.lon).unwrap_or(0.0);
            let s = sabian_for_longitude(moon_lon);
            WidgetRow {
                id: "sabian_moon".into(),
                label: "Moon Sabian".into(),
                value: format!("{}° {}", s.degree, s.sign),
                detail: s.image_title,
                glyph: "☽".into(),
                tone: "accent".into(),
                kb_slug: "kb://sabian/overview".into(),
            }
        }
        "next_lunation" => {
            match compute_lunation_context_out_with_sidereal(
                ctx.jd_ut,
                1.0,
                32.0,
                ctx.cfg.ayanamsa_id,
                None,
            ) {
                Ok(out) => {
                    if let Some(ev) = out.events.iter().find(|e| e.jd > ctx.jd_ut) {
                        let days = ev.jd - ctx.jd_ut;
                        let hours = days * 24.0;
                        let when = if days >= 1.5 {
                            format!("in {:.1}d", days)
                        } else {
                            format!("in {:.1}h", hours)
                        };
                        WidgetRow {
                            id: "next_lunation".into(),
                            label: "Next Lunation".into(),
                            value: format!("{} ({when})", ev.kind),
                            detail: format!("{} · {}", ev.sign, jd_to_local_datetime_label(ev.jd, tz, ctx.solar.location_present)),
                            glyph: if ev.kind.contains("New") { "🌑".into() } else { "🌕".into() },
                            tone: if ev.is_eclipse { "caution".into() } else { "accent".into() },
                            kb_slug: "kb://motions/eclipses".into(),
                        }
                    } else {
                        empty_slot("next_lunation", "Next Lunation", "Beyond 32d window", "kb://motions/lunar-phases")
                    }
                }
                Err(_) => empty_slot("next_lunation", "Next Lunation", "Unavailable", "kb://motions/lunar-phases"),
            }
        }
        "ayanamsa_val" => {
            let deg = ctx.sid_analysis.ayanamsa_deg;
            let a = AngleDeg::new(deg);
            let (d, m, s) = a.dms();
            WidgetRow {
                id: "ayanamsa_val".into(),
                label: "Ayanamsa".into(),
                value: format!("{d}° {m:02}′ {s:02}″"),
                detail: ctx.sid_analysis.zodiac_mode.clone(),
                glyph: "AY".into(),
                tone: "neutral".into(),
                kb_slug: "kb://vedic/ayanamsa".into(),
            }
        }
        other if body_slot_id(other).is_some() => {
            let id = body_slot_id(other).unwrap_or_default();
            let name = crate::bodies::body_name(id);
            let midpoint = crate::midpoints::is_midpoint_id(id);
            let kb_slug = if midpoint {
                MIDPOINTS_KB_SLUG.to_string()
            } else {
                format!("kb://bodies/{}", name.to_ascii_lowercase().replace(' ', "-"))
            };
            match active_analysis.planets.iter().find(|p| p.id == id) {
                Some(p) => WidgetRow {
                    id: other.to_string(),
                    label: name,
                    value: format_sign_deg(p),
                    detail: if midpoint { "Midpoint".into() } else { crate::points::category(id).to_string() },
                    glyph: crate::points::virtual_glyph(id).unwrap_or(if midpoint { "◐" } else { "●" }).into(),
                    tone: "neutral".into(),
                    kb_slug,
                },
                None => empty_slot(other, &name, "Unavailable (needs a birth time?)", &kb_slug),
            }
        }
        other => empty_slot(other, other, "Unknown slot ID", "kb://foundations/intro"),
    }
}

const MIDPOINTS_KB_SLUG: &str = "kb://traditions/uranian-midpoints-90-dial";

/// `body:<spec>` slots show any one point: `body:Ceres`, `body:ASC`,
/// `body:Sun/Moon`, `body:-201`. `midpoint:<spec>` is the older spelling.
fn body_slot_id(slot: &str) -> Option<i32> {
    let spec = slot.strip_prefix("body:").or_else(|| slot.strip_prefix("midpoint:"))?;
    crate::bodies::parse_body_spec(spec)
        .ok()
        .filter(|&id| crate::body_categories::is_known_body(id))
}

fn empty_slot(id: &str, label: &str, msg: &str, kb_slug: &str) -> WidgetRow {
    WidgetRow {
        id: id.to_string(),
        label: label.to_string(),
        value: msg.to_string(),
        detail: String::new(),
        glyph: "•".to_string(),
        tone: "neutral".to_string(),
        kb_slug: kb_slug.to_string(),
    }
}

fn locked_slot(id: &str, label: &str, kb_slug: &str) -> WidgetRow {
    WidgetRow {
        id: id.to_string(),
        label: label.to_string(),
        value: "Vault Locked".into(),
        detail: "Tap to unlock personal chart".into(),
        glyph: "🔒".into(),
        tone: "caution".into(),
        kb_slug: kb_slug.into(),
    }
}

// ─── Preset Builders & Main Evaluation Entry ─────────────────────────────────

pub fn evaluate_widget(
    cfg: &WidgetConfig,
    jd_ut: Option<f64>,
) -> Result<WidgetSnapshot, String> {
    evaluate_widget_in_root(&resolve_vault_root_dir(), cfg, jd_ut)
}

pub fn evaluate_widget_in_root(
    vault_root: &Path,
    raw_cfg: &WidgetConfig,
    jd_ut_opt: Option<f64>,
) -> Result<WidgetSnapshot, String> {
    let cfg = raw_cfg.clone().sanitized();
    let jd_ut = jd_ut_opt.unwrap_or_else(|| utc_ndt_to_jd(Utc::now().naive_utc()));
    if !jd_ut.is_finite() {
        return Err("Widget Julian Date must be finite".to_string());
    }

    let prefs = get_ui_preferences_in_root(vault_root);
    let theme = cfg
        .theme_id
        .as_deref()
        .and_then(find_theme_by_id)
        .unwrap_or_else(|| prefs.active_theme.clone());

    // Optional calculation profile resolution
    let mut sid_aya = cfg.ayanamsa_id;
    let mut hsys = cfg.hsys.clone().unwrap_or_else(|| {
        if cfg.tradition == "vedic" {
            "W".to_string()
        } else {
            prefs.default_chart_settings.house_system.clone()
        }
    });
    let mut sr_conv_str = cfg.sunrise_convention.clone();
    let mut profile_digest = String::new();
    if let Some(ref pid) = cfg.profile_id {
        if let Ok(prof) = get_calculation_profile_in_root(vault_root, pid) {
            profile_digest = prof.compute_digest();
            if sid_aya.is_none() && prof.astronomical.zodiac_mode == "sidereal" {
                sid_aya = Some(match prof.astronomical.ayanamsha_key.as_str() {
                    "fagan_bradley" => 0,
                    "raman" => 3,
                    "krishnamurti" => 5,
                    "yukteshwar" => 7,
                    "true_citra" => 27,
                    "krishnamurti_vp291" => 45,
                    _ => 1,
                });
            }
            if cfg.hsys.is_none() {
                hsys = prof.astronomical.house_system;
            }
            sr_conv_str = prof.astronomical.sunrise_convention;
        }
    }
    let sid_ayanamsa_id = sid_aya.unwrap_or(1);

    // Location & truthfulness gate
    let (has_explicit_loc, lat, lon, tz_name, loc_name) =
        if let (Some(la), Some(lo)) = (cfg.lat_override, cfg.lon_override) {
            if la.is_finite() && lo.is_finite() && la.abs() <= 90.0 && lo.abs() <= 180.0 {
                (
                    true,
                    la,
                    lo,
                    cfg.timezone_override
                        .clone()
                        .unwrap_or_else(|| "UTC".to_string()),
                    cfg.location_name_override
                        .clone()
                        .unwrap_or_else(|| format!("{la:.2}°, {lo:.2}°")),
                )
            } else {
                (false, 51.4779, -0.0015, "UTC".to_string(), "Unset".to_string())
            }
        } else if let Some(ref ul) = prefs.user_location {
            let explicit = ul.source != "fallback" && !ul.location_name.is_empty();
            (
                explicit,
                ul.lat,
                ul.lon,
                ul.timezone.clone(),
                ul.location_name.clone(),
            )
        } else {
            (false, 51.4779, -0.0015, "UTC".to_string(), "Unset".to_string())
        };

    let conv = RiseSetConvention::from_key(&sr_conv_str);
    let solar = compute_solar_window(jd_ut, has_explicit_loc, lat, lon, &tz_name, &loc_name, conv);

    let default_bodies: Vec<i32> = [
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
        SE_TRUE_NODE as i32,
    ]
    .into_iter()
    .collect::<Vec<i32>>();
    let mut default_bodies = default_bodies;
    for id in cfg.slots.iter().filter_map(|s| body_slot_id(s)) {
        if !default_bodies.contains(&id) {
            default_bodies.push(id);
        }
    }
    let trop_analysis = compute_full_chart_analysis_with_sidereal(
        jd_ut,
        lat,
        lon,
        &hsys,
        None,
        None,
        &default_bodies,
    )?;
    let sid_analysis = compute_full_chart_analysis_with_sidereal(
        jd_ut,
        lat,
        lon,
        "W",
        Some(sid_ayanamsa_id),
        None,
        &default_bodies,
    )?;

    let panchanga = compute_panchanga(jd_ut, lat, lon, sid_ayanamsa_id, &sid_analysis, &solar);
    let hour_info = compute_planetary_hour(jd_ut, &solar);

    // Optional personal chart resolution with strict vault privacy lock
    let personal = resolve_personal_chart_in_root(vault_root, &cfg);
    let (vault_redacted, lock_reason, natal_case_title, natal_chart, natal_trop, natal_sid) =
        match personal {
            PersonalChartResolution::NoneRequested => (false, None, None, None, None, None),
            PersonalChartResolution::VaultLockedRedacted { reason } => {
                (true, Some(reason), None, None, None, None)
            }
            PersonalChartResolution::Resolved { case_title, chart } => {
                let nh = chart.hsys.as_str();
                let clat = chart.lat.unwrap_or(lat);
                let clon = chart.lon.unwrap_or(lon);
                let nt = compute_full_chart_analysis_with_sidereal(
                    chart.jd_ut,
                    clat,
                    clon,
                    nh,
                    None,
                    None,
                    &default_bodies,
                )
                .ok();
                let ns = compute_full_chart_analysis_with_sidereal(
                    chart.jd_ut,
                    clat,
                    clon,
                    "W",
                    Some(sid_ayanamsa_id),
                    None,
                    &default_bodies,
                )
                .ok();
                (false, None, Some(case_title), Some(chart), nt, ns)
            }
        };

    let utc_dt: NaiveDateTime = jd_to_utc(jd_ut);
    let utc_str = format!("{}Z", utc_dt.format("%Y-%m-%dT%H:%M:%S"));
    let local_time_label = jd_to_local_datetime_label(jd_ut, &tz_name, has_explicit_loc);

    let ctx = EvalCtx {
        jd_ut,
        cfg: &cfg,
        trop_analysis: &trop_analysis,
        sid_analysis: &sid_analysis,
        sid_ayanamsa_id,
        solar: &solar,
        panchanga: panchanga.as_ref(),
        hour_info: hour_info.as_ref(),
        natal_case_title: natal_case_title.as_deref(),
        natal_chart: natal_chart.as_ref(),
        natal_trop: natal_trop.as_ref(),
        natal_sid: natal_sid.as_ref(),
        vault_redacted,
    };

    let mut provenance = BTreeMap::new();
    provenance.insert("schema".into(), WIDGET_SCHEMA_VERSION.into());
    provenance.insert(
        "zodiac".into(),
        if cfg.tradition == "vedic" {
            sid_analysis.zodiac_mode.clone()
        } else if cfg.tradition == "tropical" {
            "Tropical (True Equinox of Date)".into()
        } else {
            format!("Tropical + {}", sid_analysis.zodiac_mode)
        },
    );
    provenance.insert("houseSystem".into(), hsys.clone());
    provenance.insert("sunriseConvention".into(), sr_conv_str.clone());
    provenance.insert(
        "sect".into(),
        match solar.is_daytime {
            Some(true) => "Diurnal (Day)",
            Some(false) => "Nocturnal (Night)",
            None => "Undetermined",
        }
        .into(),
    );
    if !profile_digest.is_empty() {
        provenance.insert("profileDigest".into(), profile_digest);
    }

    let mut warnings = Vec::new();
    let requires_location_hint = match &solar.status {
        SolarDayStatus::MissingLocation => {
            warnings.push("Location not configured: Sunrise/Sunset, Rahu Kaal & Planetary Hours paused.".into());
            true
        }
        SolarDayStatus::CircumpolarDay => {
            warnings.push("Polar day at high latitude: Sun stays above horizon.".into());
            false
        }
        SolarDayStatus::CircumpolarNight => {
            warnings.push("Polar night at high latitude: Sun stays below horizon.".into());
            false
        }
        SolarDayStatus::Unavailable(r) => {
            warnings.push(format!("Solar horizon event unavailable: {r}"));
            false
        }
        SolarDayStatus::Available => false,
    };
    if let Some(ref lr) = lock_reason {
        warnings.push(lr.clone());
    }

    // Dispatch computation mode
    let mut subtitle = if has_explicit_loc {
        format!("{loc_name} · {local_time_label}")
    } else {
        format!("Geocentric Sky · {local_time_label}")
    };
    let headline;
    let secondary_line;
    let mut tertiary_line = String::new();
    let lock_inline_text;
    let lock_circular_label;
    let lock_circular_value;
    let mut progress_fraction = None;
    let mut badges: Vec<WidgetMetricBadge> = Vec::new();
    let mut rows: Vec<WidgetRow> = Vec::new();

    if cfg.mode == "pscript" {
        let src = cfg.pscript_source.as_deref().unwrap_or("");
        let report = validate_script(src);
        if !report.valid {
            let msg = report
                .diagnostics
                .first()
                .map(|d| format!("Line {}: {}", d.line, d.message))
                .unwrap_or_else(|| "Invalid PowerGlove formula".to_string());
            return Err(format!("Custom widget formula invalid: {msg}"));
        }
        let exec = execute_script(
            src,
            Some(MAX_PSCRIPT_WIDGET_STEPS),
            Some(MAX_PSCRIPT_WIDGET_HITS),
        )?;
        headline = if exec.summary.trim().is_empty() {
            format!("{} ({} hits)", exec.title, exec.hit_count)
        } else {
            exec.summary.lines().next().unwrap_or(&exec.title).to_string()
        };
        secondary_line = format!("PowerGlove · {} steps · {} hits", exec.steps_evaluated, exec.hit_count);
        tertiary_line = format!("{}ms sandboxed", exec.duration_ms);
        lock_inline_text = headline.chars().take(36).collect();
        lock_circular_label = "SCRIPT".to_string();
        lock_circular_value = format!("{}h", exec.hit_count);
        badges.push(WidgetMetricBadge {
            id: "pscript_hits".into(),
            label: "Hits".into(),
            value: exec.hit_count.to_string(),
            glyph: "λ".into(),
            tone: "accent".into(),
            kb_slug: "kb://foundations/intro".into(),
        });
        for (idx, sec) in exec.sections.iter().enumerate() {
            for (r_idx, r) in sec.rows.iter().take(4).enumerate() {
                let lbl = r.label.clone().unwrap_or_else(|| format!("Row {}", r_idx + 1));
                let val = r
                    .peak_utc
                    .clone()
                    .or_else(|| r.start_utc.clone())
                    .or_else(|| r.cells.values().next().map(|v| v.to_string()))
                    .unwrap_or_else(|| "Matched".to_string());
                rows.push(WidgetRow {
                    id: format!("ps_{idx}_{r_idx}"),
                    label: sec.heading.clone(),
                    value: lbl,
                    detail: val,
                    glyph: "ƒ".into(),
                    tone: "neutral".into(),
                    kb_slug: "kb://foundations/intro".into(),
                });
            }
        }
        if rows.is_empty() {
            rows.push(WidgetRow {
                id: "ps_summary".into(),
                label: exec.title.clone(),
                value: headline.clone(),
                detail: secondary_line.clone(),
                glyph: "ƒ".into(),
                tone: "gold".into(),
                kb_slug: "kb://foundations/intro".into(),
            });
        }
    } else if cfg.mode == "modular_slots" {
        let slots = if cfg.slots.is_empty() {
            vec!["sun_pos".into(), "moon_pos".into(), "tithi".into()]
        } else {
            cfg.slots.clone()
        };
        for s in slots.iter().take(6) {
            rows.push(evaluate_atomic_slot(s, &ctx));
        }
        headline = rows
            .first()
            .map(|r| format!("{}: {}", r.label, r.value))
            .unwrap_or_else(|| cfg.title.clone());
        secondary_line = rows
            .get(1)
            .map(|r| format!("{}: {}", r.label, r.value))
            .unwrap_or_else(|| local_time_label.clone());
        tertiary_line = rows
            .get(2)
            .map(|r| format!("{}: {}", r.label, r.value))
            .unwrap_or_default();
        lock_inline_text = headline.chars().take(36).collect();
        lock_circular_label = rows.first().map(|r| r.glyph.clone()).unwrap_or_else(|| "★".into());
        lock_circular_value = rows
            .first()
            .map(|r| r.value.split_whitespace().next().unwrap_or(&r.value).to_string())
            .unwrap_or_else(|| "OK".into());
        for r in rows.iter().take(3) {
            badges.push(WidgetMetricBadge {
                id: r.id.clone(),
                label: r.label.clone(),
                value: r.value.clone(),
                glyph: r.glyph.clone(),
                tone: r.tone.clone(),
                kb_slug: r.kb_slug.clone(),
            });
        }
    } else {
        // Built-in 11 Presets
        let slot_list: Vec<String> = match cfg.preset_id.as_str() {
            "daily_panchanga" => vec![
                "tithi".into(),
                "nakshatra".into(),
                "yoga_panchanga".into(),
                "karana".into(),
                "rahu_kaal".into(),
            ],
            "rahu_kaal_muhurta" => vec![
                "rahu_kaal".into(),
                "abhijit_muhurta".into(),
                "tithi".into(),
                "nakshatra".into(),
            ],
            "active_dasha_beacon" => vec![
                "active_dasha".into(),
                "nakshatra".into(),
                "chandra_bala".into(),
                "tara_bala".into(),
            ],
            "chandra_gochar_pulse" => vec![
                "moon_pos".into(),
                "nakshatra".into(),
                "chandra_bala".into(),
                "tara_bala".into(),
            ],
            "daily_sky_pulse" => vec![
                "sun_pos".into(),
                "moon_pos".into(),
                "asc_mc".into(),
                "moon_phase".into(),
                "next_lunation".into(),
            ],
            "planetary_hour_sect" => vec![
                "planetary_hour".into(),
                "sun_pos".into(),
                "moon_phase".into(),
                "part_of_fortune".into(),
            ],
            "retrograde_voc_radar" => vec![
                "retrograde_list".into(),
                "voc_moon".into(),
                "cazimi_oob".into(),
                "next_lunation".into(),
            ],
            "time_lord_beacon" => vec![
                "zr_period".into(),
                "annual_profection".into(),
                "firdaria".into(),
                "tightest_transit".into(),
            ],
            "cosmic_dashboard" => vec![
                "sun_pos".into(),
                "moon_pos".into(),
                "tithi".into(),
                "nakshatra".into(),
                "planetary_hour".into(),
                "rahu_kaal".into(),
            ],
            "next_sky_shift" => vec![
                "next_lunation".into(),
                "nakshatra".into(),
                "tithi".into(),
                "planetary_hour".into(),
            ],
            "personal_transit_radar" => vec![
                "tightest_transit".into(),
                "chandra_bala".into(),
                "active_dasha".into(),
                "zr_period".into(),
            ],
            _ => vec!["sun_pos".into(), "moon_pos".into(), "tithi".into()],
        };
        for s in &slot_list {
            rows.push(evaluate_atomic_slot(s, &ctx));
        }

        // Preset-specific crisp headlines & lockscreen telemetry
        match cfg.preset_id.as_str() {
            "daily_panchanga" => {
                let p = panchanga.as_ref().expect("panchanga always computes");
                headline = format!("{} · {} P{}", p.tithi_name, p.nakshatra_name, p.nakshatra_pada);
                secondary_line = format!(
                    "{} ({}) · {} Paksha · Yoga {} · {}",
                    p.vara_label, p.vara_ruler, p.paksha, p.yoga_name, p.karana_name
                );
                tertiary_line = p
                    .rahu_kaal
                    .as_ref()
                    .map(|rk| format!("Rahu Kaal {}–{}", jd_to_local_hm(rk.start_jd, &tz_name), jd_to_local_hm(rk.end_jd, &tz_name)))
                    .unwrap_or_else(|| "Set city for Sunrise/Rahu Kaal".into());
                lock_inline_text = format!("{} · {}", p.tithi_name, p.nakshatra_name);
                lock_circular_label = "TITHI".into();
                lock_circular_value = format!("T{}", p.tithi_number);
                progress_fraction = Some((p.tithi_elapsed_pct / 100.0).clamp(0.0, 1.0));
            }
            "rahu_kaal_muhurta" => {
                let p = panchanga.as_ref().expect("panchanga always computes");
                for opt_k in [&p.yamaganda, &p.gulika] {
                    if let Some(k) = opt_k {
                        rows.push(WidgetRow {
                            id: k.name.to_ascii_lowercase().replace(' ', "_"),
                            label: k.name.to_string(),
                            value: format!(
                                "{}–{}",
                                jd_to_local_hm(k.start_jd, &tz_name),
                                jd_to_local_hm(k.end_jd, &tz_name)
                            ),
                            detail: if k.active_now {
                                "ACTIVE NOW".into()
                            } else {
                                solar.location_name.clone()
                            },
                            glyph: "⏳".into(),
                            tone: if k.active_now { "caution".into() } else { "neutral".into() },
                            kb_slug: "kb://vedic/rahu-kaal".into(),
                        });
                    }
                }
                match (&p.rahu_kaal, &p.abhijit_muhurta) {
                    (Some(rk), ab) => {
                        let s_str = jd_to_local_hm(rk.start_jd, &tz_name);
                        let e_str = jd_to_local_hm(rk.end_jd, &tz_name);
                        headline = if rk.active_now {
                            format!("Rahu Kaal ACTIVE ({s_str}–{e_str})")
                        } else {
                            format!("Rahu Kaal {s_str}–{e_str}")
                        };
                        secondary_line = if let Some(ab) = ab {
                            format!(
                                "Abhijit {}-{} · {}",
                                jd_to_local_hm(ab.start_jd, &tz_name),
                                jd_to_local_hm(ab.end_jd, &tz_name),
                                p.vara_label
                            )
                        } else if p.is_wednesday_no_abhijit {
                            format!("No Abhijit (Budhavara) · {}", p.vara_label)
                        } else {
                            p.vara_label.clone()
                        };
                        if rk.active_now && rk.end_jd > rk.start_jd {
                            progress_fraction =
                                Some(((jd_ut - rk.start_jd) / (rk.end_jd - rk.start_jd)).clamp(0.0, 1.0));
                        }
                        lock_inline_text = if rk.active_now {
                            format!("⚠ Rahu Kaal until {e_str}")
                        } else {
                            format!("RK {s_str}–{e_str}")
                        };
                        lock_circular_label = "KAAL".into();
                        lock_circular_value = if rk.active_now { "ACT".into() } else { s_str };
                    }
                    (None, _) => {
                        let msg = match &solar.status {
                            SolarDayStatus::MissingLocation => "Set city for Sunrise/Kaal",
                            SolarDayStatus::CircumpolarDay => "Polar day — no Rahu Kaal",
                            SolarDayStatus::CircumpolarNight => "Polar night — no Rahu Kaal",
                            _ => "Sunrise unavailable",
                        };
                        headline = msg.into();
                        secondary_line = format!("{} · {}", p.tithi_name, p.nakshatra_name);
                        lock_inline_text = msg.into();
                        lock_circular_label = "KAAL".into();
                        lock_circular_value = "—".into();
                    }
                }
            }
            "planetary_hour_sect" => {
                if let Some(hr) = &hour_info {
                    let mins_left = ((hr.end_jd - jd_ut) * 1440.0).max(0.0).round() as i64;
                    headline = format!("{} Hour ({}m left)", hr.hour_lord, mins_left);
                    secondary_line = format!(
                        "{} Day · {} #{} ({}–{})",
                        hr.day_lord,
                        if hr.is_day { "Day" } else { "Night" },
                        hr.hour_index_1based,
                        jd_to_local_hm(hr.start_jd, &tz_name),
                        jd_to_local_hm(hr.end_jd, &tz_name)
                    );
                    progress_fraction = Some((hr.progress_pct / 100.0).clamp(0.0, 1.0));
                    lock_inline_text = format!("⌛ {} Hr · {}m", hr.hour_lord, mins_left);
                    lock_circular_label = "HOUR".into();
                    lock_circular_value = hr.hour_lord.chars().take(3).collect();
                } else {
                    let msg = if has_explicit_loc {
                        "Polar horizon — planetary hours paused"
                    } else {
                        "Set city for Planetary Hours"
                    };
                    headline = msg.into();
                    secondary_line = rows.get(1).map(|r| r.value.clone()).unwrap_or_default();
                    lock_inline_text = msg.into();
                    lock_circular_label = "HOUR".into();
                    lock_circular_value = "—".into();
                }
            }
            "next_sky_shift" => {
                // Find soonest event among: solar horizon boundary, Tithi end, Nakshatra end, next Moon sign ingress
                let mut candidates: Vec<(f64, String)> = Vec::new();
                if let (Some(nb), Some(lbl)) = (solar.next_boundary_jd, &solar.next_boundary_label) {
                    if nb > jd_ut {
                        candidates.push((nb, format!("{lbl} {}", jd_to_local_hm(nb, &tz_name))));
                    }
                }
                if let Some(p) = &panchanga {
                    if let Some(t_end) = p.tithi_end_jd {
                        if t_end > jd_ut {
                            candidates.push((t_end, format!("Next Tithi {}", jd_to_local_hm(t_end, &tz_name))));
                        }
                    }
                    if let Some(n_end) = p.nakshatra_end_jd {
                        if n_end > jd_ut {
                            candidates.push((n_end, format!("Next Nakshatra {}", jd_to_local_hm(n_end, &tz_name))));
                        }
                    }
                }
                if let Some(moon) = trop_analysis.planets.iter().find(|m| m.id == SE_MOON as i32) {
                    let next_sign_idx = ((moon.sign_index + 1) % 12) as usize;
                    let target = next_sign_idx as f64 * 30.0;
                    if let Some(ing_jd) = find_planet_ingress(jd_ut, jd_ut + 3.0, SE_MOON as i32, target, true) {
                        candidates.push((
                            ing_jd,
                            format!("☽ enters {} {}", SIGN_ABBR[next_sign_idx], jd_to_local_hm(ing_jd, &tz_name)),
                        ));
                    }
                }
                candidates.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
                if let Some((ev_jd, ev_label)) = candidates.first() {
                    let mins = ((ev_jd - jd_ut) * 1440.0).max(0.0).round() as i64;
                    headline = ev_label.clone();
                    secondary_line = format!("In {}h {:02}m", mins / 60, mins % 60);
                    lock_inline_text = format!("Next: {ev_label}");
                    lock_circular_label = "SHIFT".into();
                    lock_circular_value = if mins >= 60 {
                        format!("{}h", mins / 60)
                    } else {
                        format!("{mins}m")
                    };
                } else {
                    headline = "No immediate sky shift".into();
                    secondary_line = local_time_label.clone();
                    lock_inline_text = headline.clone();
                    lock_circular_label = "SHIFT".into();
                    lock_circular_value = "OK".into();
                }
            }
            _ => {
                if vault_redacted && rows.iter().any(|r| r.value == "Vault Locked") {
                    headline = "Vault Locked · Tap to Unlock".into();
                    secondary_line = rows
                        .iter()
                        .find(|r| r.value != "Vault Locked")
                        .map(|r| format!("{}: {}", r.label, r.value))
                        .unwrap_or_else(|| "Sky telemetry remains active".into());
                    subtitle = format!("{subtitle} · Privacy Protected");
                    lock_inline_text = "🔒 Vault Locked".into();
                    lock_circular_label = "LOCK".into();
                    lock_circular_value = "🔒".into();
                } else {
                    headline = rows
                        .first()
                        .map(|r| {
                            if matches!(cfg.preset_id.as_str(), "active_dasha_beacon" | "time_lord_beacon") {
                                r.value.clone()
                            } else {
                                format!("{}: {}", r.label, r.value)
                            }
                        })
                        .unwrap_or_else(|| cfg.title.clone());
                    secondary_line = rows
                        .get(1)
                        .map(|r| format!("{}: {}", r.label, r.value))
                        .unwrap_or_else(|| local_time_label.clone());
                    tertiary_line = rows
                        .get(2)
                        .map(|r| format!("{}: {}", r.label, r.value))
                        .unwrap_or_default();
                    lock_inline_text = rows
                        .iter()
                        .take(2)
                        .map(|r| format!("{} {}", r.glyph, r.value))
                        .collect::<Vec<_>>()
                        .join(" · ");
                    lock_circular_label = rows
                        .first()
                        .map(|r| r.label.split_whitespace().next().unwrap_or("SKY").to_ascii_uppercase())
                        .unwrap_or_else(|| "SKY".into());
                    lock_circular_value = rows
                        .first()
                        .map(|r| r.value.split_whitespace().next().unwrap_or("OK").to_string())
                        .unwrap_or_else(|| "OK".into());
                }
            }
        }

        for r in rows.iter().take(4) {
            badges.push(WidgetMetricBadge {
                id: r.id.clone(),
                label: r.label.clone(),
                value: r.value.clone(),
                glyph: r.glyph.clone(),
                tone: r.tone.clone(),
                kb_slug: r.kb_slug.clone(),
            });
        }
    }

    let status_badge = if vault_redacted {
        "Vault Locked · Tap to Unlock".to_string()
    } else if requires_location_hint {
        "Set city for Sunrise/Kaal".to_string()
    } else {
        match solar.status {
            SolarDayStatus::CircumpolarDay => "Polar Day".to_string(),
            SolarDayStatus::CircumpolarNight => "Polar Night".to_string(),
            _ => "Live".to_string(),
        }
    };

    let next_refresh_jd_ut = jd_ut + (cfg.refresh_minutes as f64 / 1440.0);
    let next_refresh_utc = format!("{}Z", jd_to_utc(next_refresh_jd_ut).format("%Y-%m-%dT%H:%M:%S"));
    let deep_link_uri = format!(
        "parabola://v1/widget/{}?preset={}&tradition={}",
        cfg.id, cfg.preset_id, cfg.tradition
    );

    let accent_hex = if cfg.tradition == "vedic" {
        theme.gold.clone()
    } else {
        theme.primary.clone()
    };

    Ok(WidgetSnapshot {
        schema_version: WIDGET_SCHEMA_VERSION.to_string(),
        widget_id: cfg.id,
        preset_id: cfg.preset_id,
        tradition: cfg.tradition,
        size: cfg.size,
        title: cfg.title,
        subtitle,
        headline,
        secondary_line,
        tertiary_line,
        lock_inline_text,
        lock_circular_label,
        lock_circular_value,
        progress_fraction,
        status_badge,
        vault_locked_redacted: vault_redacted,
        requires_location_hint,
        evaluated_jd_ut: jd_ut,
        evaluated_utc: utc_str,
        local_time_label,
        next_refresh_jd_ut,
        next_refresh_utc,
        deep_link_uri,
        badges,
        rows,
        provenance,
        accent_hex,
        surface_hex: theme.surface.clone(),
        bg_hex: theme.background.clone(),
        text_hex: theme.text.clone(),
        muted_hex: theme.text_muted.clone(),
        is_dark: theme.is_dark,
        wallpaper_id: cfg.wallpaper_id.clone().filter(|w| !w.trim().is_empty()),
        warnings,
    })
}

// ─── 24h Event-Aligned Timeline Cache ────────────────────────────────────────

pub fn compute_widget_timeline(
    cfg: &WidgetConfig,
    start_jd_ut: Option<f64>,
    hours: u32,
) -> Result<WidgetTimelineBundle, String> {
    compute_widget_timeline_in_root(&resolve_vault_root_dir(), cfg, start_jd_ut, hours)
}

pub fn compute_widget_timeline_in_root(
    vault_root: &Path,
    raw_cfg: &WidgetConfig,
    start_jd_ut: Option<f64>,
    hours: u32,
) -> Result<WidgetTimelineBundle, String> {
    let cfg = raw_cfg.clone().sanitized();
    let start_jd = start_jd_ut.unwrap_or_else(|| utc_ndt_to_jd(Utc::now().naive_utc()));
    let hours_clamped = hours.clamp(1, 24);
    let end_jd = start_jd + (hours_clamped as f64 / 24.0);

    // Build baseline snapshot + collect astronomical transition boundaries
    let first = evaluate_widget_in_root(vault_root, &cfg, Some(start_jd))?;
    let mut jds: Vec<f64> = vec![start_jd];

    // Hourly steps guarantee monotonic coverage across diurnal shifts
    for h in 1..hours_clamped {
        jds.push(start_jd + (h as f64 / 24.0));
    }

    // Add high-precision sunrise/sunset & Tithi/Nakshatra/Moon ingress transitions if available
    let prefs = get_ui_preferences_in_root(vault_root);
    let (has_loc, lat, lon, tz, loc_name) = match (cfg.lat_override, cfg.lon_override) {
        (Some(la), Some(lo)) => (true, la, lo, cfg.timezone_override.clone().unwrap_or_else(|| "UTC".into()), String::new()),
        _ => match prefs.user_location {
            Some(ref u) if u.source != "fallback" => (true, u.lat, u.lon, u.timezone.clone(), u.location_name.clone()),
            _ => (false, 51.4779, -0.0015, "UTC".into(), String::new()),
        },
    };
    let solar = compute_solar_window(
        start_jd,
        has_loc,
        lat,
        lon,
        &tz,
        &loc_name,
        RiseSetConvention::from_key(&cfg.sunrise_convention),
    );
    // Planetary hours are twelfths of the day or night, not clock hours: tick at each
    // boundary (up to the next sunrise) and drop the hourly ticks they replace, so a
    // clock tick just before a boundary can never shadow it in the 5-minute merge below.
    if cfg.slots.iter().any(|s| s == "planetary_hour") {
        let mut ph_ticks = Vec::new();
        let mut t = start_jd;
        while let Some(hr) = compute_planetary_hour(t, &solar) {
            if hr.end_jd >= end_jd || ph_ticks.len() >= 24 {
                break;
            }
            t = hr.end_jd + 1.0 / 86400.0;
            ph_ticks.push(t);
        }
        if let Some(&last) = ph_ticks.last() {
            jds.retain(|&j| j == start_jd || j > last);
            jds.extend(ph_ticks);
        }
    }
    if let (Some(sr), Some(ss), Some(nsr)) = (solar.sunrise_jd, solar.sunset_jd, solar.next_sunrise_jd) {
        if ss > start_jd && ss < end_jd {
            jds.push(ss + 1.0 / 86400.0);
        }
        if nsr > start_jd && nsr < end_jd {
            jds.push(nsr + 1.0 / 86400.0);
        }
        if sr < ss {
            let oct = (ss - sr) / 8.0;
            if let Some(wd) = solar.vara_weekday_idx {
                let rk_s = sr + RAHU_KAAL_OCTANT[wd % 7] as f64 * oct;
                let rk_e = rk_s + oct;
                for t in [rk_s, rk_e] {
                    if t > start_jd && t < end_jd {
                        jds.push(t + 1.0 / 86400.0);
                    }
                }
            }
        }
    }

    jds.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    jds.dedup_by(|a, b| (*a - *b).abs() < (5.0 / 1440.0)); // Merge ticks < 5m apart
    jds.truncate(MAX_TIMELINE_ENTRIES);

    let mut entries = Vec::with_capacity(jds.len());
    entries.push(first);
    for &t in jds.iter().skip(1) {
        entries.push(evaluate_widget_in_root(vault_root, &cfg, Some(t))?);
    }

    let bundle = WidgetTimelineBundle {
        schema_version: WIDGET_SCHEMA_VERSION.to_string(),
        widget_id: cfg.id,
        generated_at_utc: format!("{}Z", Utc::now().format("%Y-%m-%dT%H:%M:%S")),
        entries,
    };

    // Best-effort persist timeline cache in Vault
    let dir = widgets_dir_in_root(vault_root);
    if fs::create_dir_all(&dir).is_ok() {
        let mut all_bundles: BTreeMap<String, WidgetTimelineBundle> =
            fs::read_to_string(timeline_cache_file_in_root(vault_root))
                .ok()
                .and_then(|s| serde_json::from_str(&s).ok())
                .unwrap_or_default();
        all_bundles.insert(bundle.widget_id.clone(), bundle.clone());
        if let Ok(json) = serde_json::to_string_pretty(&all_bundles) {
            let _ = fs::write(timeline_cache_file_in_root(vault_root), json);
        }
    }

    Ok(bundle)
}

// ─── Windows 11 Adaptive Card v1.5 Serializer ─────────────────────────────────

pub fn to_adaptive_card_v15(snap: &WidgetSnapshot) -> serde_json::Value {
    let mut facts = Vec::new();
    for r in snap.rows.iter().take(6) {
        let val = if r.detail.is_empty() {
            r.value.clone()
        } else {
            format!("{} ({})", r.value, r.detail)
        };
        facts.push(serde_json::json!({
            "title": format!("{} {}", r.glyph, r.label),
            "value": val
        }));
    }

    serde_json::json!({
        "type": "AdaptiveCard",
        "$schema": "http://adaptivecards.io/schemas/adaptive-card.json",
        "version": "1.5",
        "body": [
            {
                "type": "ColumnSet",
                "columns": [
                    {
                        "type": "Column",
                        "width": "stretch",
                        "items": [
                            {
                                "type": "TextBlock",
                                "text": snap.title,
                                "weight": "Bolder",
                                "size": "Medium",
                                "wrap": true
                            },
                            {
                                "type": "TextBlock",
                                "text": snap.subtitle,
                                "isSubtle": true,
                                "spacing": "None",
                                "size": "Small",
                                "wrap": true
                            }
                        ]
                    },
                    {
                        "type": "Column",
                        "width": "auto",
                        "items": [
                            {
                                "type": "TextBlock",
                                "text": snap.status_badge,
                                "color": if snap.vault_locked_redacted || snap.requires_location_hint { "Warning" } else { "Accent" },
                                "size": "Small",
                                "horizontalAlignment": "Right"
                            }
                        ]
                    }
                ]
            },
            {
                "type": "TextBlock",
                "text": snap.headline,
                "size": "Large",
                "weight": "Bolder",
                "wrap": true,
                "spacing": "Medium"
            },
            {
                "type": "TextBlock",
                "text": snap.secondary_line,
                "wrap": true,
                "spacing": "Small"
            },
            {
                "type": "FactSet",
                "facts": facts,
                "spacing": "Medium"
            },
            {
                "type": "TextBlock",
                "text": format!("PARABOLA · {} · {}", snap.tradition.to_ascii_uppercase(), snap.evaluated_utc),
                "isSubtle": true,
                "size": "Small",
                "wrap": true,
                "spacing": "Medium"
            }
        ],
        "actions": [
            {
                "type": "Action.OpenUrl",
                "title": "Open in PARABOLA",
                "url": snap.deep_link_uri
            }
        ]
    })
}

// ─── Offline Anti-Aliased PNG Share Card Renderer ─────────────────────────────

fn color4_from_hex(hex: &str, fallback: Color4) -> Color4 {
    match parse_hex_rgba(hex) {
        Ok((a, r, g, b)) => Color4::rgba(r, g, b, a),
        Err(_) => fallback,
    }
}

fn strip_non_ascii_glyphs(s: &str) -> String {
    // Minimal vector stroke font renders printable ASCII cleanly; map common glyphs to crisp text tags
    s.replace('☉', "SUN ")
        .replace('☽', "MOON ")
        .replace('☿', "MER ")
        .replace('♀', "VEN ")
        .replace('♂', "MAR ")
        .replace('♃', "JUP ")
        .replace('♄', "SAT ")
        .replace('☊', "RAHU ")
        .replace('☋', "KETU ")
        .replace('°', "deg")
        .replace('′', "'")
        .replace('″', "\"")
        .replace('·', " | ")
        .replace('–', "-")
        .replace('⌛', "")
        .replace('🔒', "LOCK ")
        .replace('⚠', "! ")
        .replace('★', "* ")
        .replace('✦', "* ")
        .replace('ॐ', "OM ")
        .chars()
        .filter(|c| c.is_ascii())
        .collect::<String>()
        .trim()
        .to_string()
}

pub fn render_widget_share_card_png(
    cfg: &WidgetConfig,
    aspect: &str,
    jd_ut: Option<f64>,
    output_path: Option<&str>,
) -> Result<WidgetRenderCardResult, String> {
    render_widget_share_card_png_in_root(&resolve_vault_root_dir(), cfg, aspect, jd_ut, output_path)
}

pub fn render_widget_share_card_png_in_root(
    vault_root: &Path,
    cfg: &WidgetConfig,
    aspect: &str,
    jd_ut: Option<f64>,
    output_path: Option<&str>,
) -> Result<WidgetRenderCardResult, String> {
    let snap = evaluate_widget_in_root(vault_root, cfg, jd_ut)?;
    let (w, h, norm_aspect) = match aspect.trim().to_ascii_lowercase().as_str() {
        "story_9x16" | "9x16" | "story" => (720u32, 1280u32, "story_9x16".to_string()),
        "wide_16x9" | "16x9" | "wide" => (1280u32, 720u32, "wide_16x9".to_string()),
        _ => (900u32, 900u32, "square_1x1".to_string()),
    };

    let bg = color4_from_hex(&snap.bg_hex, Color4::rgb(13, 18, 30));
    let surface = color4_from_hex(&snap.surface_hex, Color4::rgb(22, 30, 48));
    let accent = color4_from_hex(&snap.accent_hex, Color4::rgb(243, 198, 108));
    let text = color4_from_hex(&snap.text_hex, Color4::rgb(245, 242, 232));
    let muted = color4_from_hex(&snap.muted_hex, Color4::rgb(160, 174, 198));

    let mut img: RgbaImage = ImageBuffer::from_pixel(w, h, Rgba([bg.r, bg.g, bg.b, 255]));

    // Outer Observatory Frame
    let pad = (w.min(h) as f32) * 0.045;
    fill_rounded_rect_aa(
        &mut img,
        pad,
        pad,
        w as f32 - 2.0 * pad,
        h as f32 - 2.0 * pad,
        28.0,
        surface,
    );
    stroke_rounded_rect_aa(
        &mut img,
        pad,
        pad,
        w as f32 - 2.0 * pad,
        h as f32 - 2.0 * pad,
        28.0,
        2.5,
        accent.with_alpha(0.55),
    );

    // Header badge & Solar/Lunar crest
    let header_y = pad + 42.0;
    let crest_cx = w as f32 - pad - 56.0;
    let crest_cy = header_y + 18.0;
    stroke_circle_aa(&mut img, crest_cx, crest_cy, 24.0, 2.0, accent.with_alpha(0.65));
    fill_circle_aa(&mut img, crest_cx, crest_cy, 19.0, bg.with_alpha(0.7));
    draw_planet_glyph_aa(&mut img, SE_SUN as i32, crest_cx - 6.0, crest_cy, 9.0, accent);
    draw_planet_glyph_aa(&mut img, SE_MOON as i32, crest_cx + 7.0, crest_cy, 8.0, text);

    let title_ascii = strip_non_ascii_glyphs(&format!("PARABOLA // {}", snap.title.to_ascii_uppercase()));
    draw_text_aa(&mut img, &title_ascii, pad + 32.0, header_y, 20.0, accent, false);

    let sub_ascii = strip_non_ascii_glyphs(&snap.subtitle);
    draw_text_aa(&mut img, &sub_ascii, pad + 32.0, header_y + 34.0, 15.0, muted, false);

    // Divider line
    let div_y = header_y + 68.0;
    draw_line_aa(&mut img, pad + 32.0, div_y, w as f32 - pad - 32.0, div_y, 1.5, accent.with_alpha(0.3));

    // Headline + Secondary lines
    let headline_ascii = strip_non_ascii_glyphs(&snap.headline);
    draw_text_aa(&mut img, &headline_ascii, pad + 32.0, div_y + 28.0, 26.0, text, false);

    let sec_ascii = strip_non_ascii_glyphs(&snap.secondary_line);
    draw_text_aa(&mut img, &sec_ascii, pad + 32.0, div_y + 72.0, 18.0, accent, false);

    // Telemetry Rows
    let mut row_y = div_y + 130.0;
    let row_gap = if norm_aspect == "story_9x16" { 98.0 } else { 68.0 };
    let max_rows = if norm_aspect == "wide_16x9" { 4 } else { 6 };
    for r in snap.rows.iter().take(max_rows) {
        if row_y + row_gap > h as f32 - pad - 70.0 {
            break;
        }
        fill_rounded_rect_aa(
            &mut img,
            pad + 28.0,
            row_y,
            w as f32 - 2.0 * (pad + 28.0),
            row_gap - 14.0,
            14.0,
            bg.with_alpha(0.65),
        );
        let row_left = strip_non_ascii_glyphs(&r.label);
        let row_val = strip_non_ascii_glyphs(&r.value);
        draw_text_aa(&mut img, &row_left, pad + 44.0, row_y + 14.0, 15.0, muted, false);
        draw_text_aa(&mut img, &row_val, pad + 44.0, row_y + 38.0, 18.0, text, false);
        if norm_aspect == "story_9x16" && !r.detail.is_empty() {
            let det = strip_non_ascii_glyphs(&r.detail);
            draw_text_aa(&mut img, &det, pad + 44.0, row_y + 62.0, 13.0, accent.with_alpha(0.85), false);
        }
        row_y += row_gap;
    }

    // Footer provenance
    let foot = strip_non_ascii_glyphs(&format!(
        "{} | {}",
        snap.provenance.get("zodiac").map(String::as_str).unwrap_or("Tropical"),
        snap.evaluated_utc
    ));
    draw_text_aa(&mut img, &foot, pad + 32.0, h as f32 - pad - 38.0, 13.0, muted, false);

    let png_bytes = encode_png(&img)?;
    let blake3_hex = blake3::hash(&png_bytes).to_hex().to_string();
    let png_base64 = encode_base64_standard(&png_bytes);
    let saved_path = if let Some(out) = output_path {
        let p = PathBuf::from(out);
        if let Some(parent) = p.parent() {
            let _ = fs::create_dir_all(parent);
        }
        fs::write(&p, &png_bytes).map_err(|e| format!("Failed writing widget card '{out}': {e}"))?;
        Some(p.to_string_lossy().to_string())
    } else {
        None
    };

    Ok(WidgetRenderCardResult {
        aspect: norm_aspect,
        width: w,
        height: h,
        png_base64,
        output_path: saved_path,
        blake3_hex,
        deep_link_uri: snap.deep_link_uri,
        alt_text: format!("PARABOLA {} widget card: {} — {}", snap.title, snap.headline, snap.secondary_line),
    })
}

// ─── Unit Tests ──────────────────────────────────────────────────────────────

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cases::{CaseChartInput, create_case_in_dir, upsert_case_chart_in_dir};
    use crate::ui_theme::{DetectedUserLocation, set_user_location_in_root};
    use crate::vault_crypto::{enable_vault_encryption_in_root, lock_vault_in_root};

    struct TempDirGuard(PathBuf);
    impl TempDirGuard {
        fn new(tag: &str) -> Self {
            let p = std::env::temp_dir().join(format!(
                "parabola_widget_test_{tag}_{}",
                std::process::id()
            ));
            let _ = fs::remove_dir_all(&p);
            fs::create_dir_all(&p).unwrap();
            Self(p)
        }
    }
    impl Drop for TempDirGuard {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn all_11_presets_evaluate_cleanly_with_city() {
        let tmp = TempDirGuard::new("presets");
        let _ = set_user_location_in_root(
            &tmp.0,
            DetectedUserLocation {
                lat: 40.7128,
                lon: -74.0060,
                location_name: "New York, US".into(),
                timezone: "America/New_York".into(),
                source: "manual".into(),
                detected_at_utc: "2026-06-15T12:00:00Z".into(),
                auto_detect_enabled: false,
            },
        );
        // 2026-06-15 16:00 UTC (mid-day in NYC)
        let jd = utc_ndt_to_jd(
            NaiveDateTime::parse_from_str("2026-06-15T16:00:00", "%Y-%m-%dT%H:%M:%S").unwrap(),
        );
        let presets = list_widget_presets();
        assert_eq!(presets.len(), 11);
        for p in presets {
            let cfg = WidgetConfig::from_preset(&p.id).expect("preset resolves");
            let snap = evaluate_widget_in_root(&tmp.0, &cfg, Some(jd)).expect("evaluates");
            assert_eq!(snap.schema_version, WIDGET_SCHEMA_VERSION);
            assert!(!snap.headline.is_empty(), "empty headline for {}", p.id);
            assert!(!snap.rows.is_empty(), "empty rows for {}", p.id);
        }
    }

    #[test]
    fn rahu_kaal_missing_location_and_polar_never_fabricate_0600() {
        let tmp = TempDirGuard::new("honesty");
        // No user location persisted in tmp Vault
        let jd = utc_ndt_to_jd(
            NaiveDateTime::parse_from_str("2026-06-21T12:00:00", "%Y-%m-%dT%H:%M:%S").unwrap(),
        );
        let cfg = WidgetConfig::from_preset("rahu_kaal_muhurta").unwrap();
        let snap = evaluate_widget_in_root(&tmp.0, &cfg, Some(jd)).unwrap();
        assert!(snap.requires_location_hint);
        assert_eq!(snap.status_badge, "Set city for Sunrise/Kaal");
        assert!(!snap.headline.contains("06:00"));

        // Arctic polar summer in Svalbard (78.22° N) on June solstice
        let mut polar_cfg = cfg.clone();
        polar_cfg.lat_override = Some(78.22);
        polar_cfg.lon_override = Some(15.63);
        polar_cfg.timezone_override = Some("Arctic/Longyearbyen".into());
        polar_cfg.location_name_override = Some("Longyearbyen".into());
        let snap_polar = evaluate_widget_in_root(&tmp.0, &polar_cfg, Some(jd)).unwrap();
        assert_eq!(snap_polar.status_badge, "Polar Day");
        assert!(snap_polar.headline.to_ascii_lowercase().contains("polar"));
    }

    #[test]
    fn retrograde_radar_never_marks_rahu_or_ketu_retrograde() {
        let tmp = TempDirGuard::new("nodes");
        let jd = 2461200.5;
        let cfg = WidgetConfig::from_preset("retrograde_voc_radar").unwrap();
        let snap = evaluate_widget_in_root(&tmp.0, &cfg, Some(jd)).unwrap();
        let rx_row = snap.rows.iter().find(|r| r.id == "retrograde_list").unwrap();
        assert!(!rx_row.detail.contains("Rahu"));
        assert!(!rx_row.detail.contains("Ketu"));
        assert!(!rx_row.detail.contains("Node"));
    }

    #[test]
    fn locked_vault_redacts_personal_widgets_safely() {
        let tmp = TempDirGuard::new("vault_lock");
        let cases_dir = tmp.0.join("cases");
        let case_rec = create_case_in_dir(
            &cases_dir,
            "Secret Natal".into(),
            "person",
            "",
            vec![],
            None,
            None,
        )
        .unwrap();
        let _ = upsert_case_chart_in_dir(
            &cases_dir,
            &case_rec.id,
            CaseChartInput {
                id: Some("natal_1".into()),
                label: "Birth".into(),
                role: "natal".into(),
                year: 1990,
                month: Some(4),
                day: Some(18),
                time_type: "EXACT".into(),
                time_str: Some("12:00".into()),
                location_name: Some("New York, US".into()),
                timezone: Some("America/New_York".into()),
                lat: Some(40.71),
                lon: Some(-74.0),
                hsys: "W".into(),
                sidereal_ayanamsa: Some(1),
                jd_ut_override: Some(2448000.5),
                ..CaseChartInput::default()
            },
        )
        .unwrap();

        enable_vault_encryption_in_root(
            &tmp.0,
            Some("correct horse battery staple"),
            None,
            None,
            Some(true),
            Some(15),
        )
        .unwrap();
        let _ = lock_vault_in_root(&tmp.0);

        let mut cfg = WidgetConfig::from_preset("active_dasha_beacon").unwrap();
        cfg.case_id = Some(case_rec.id.clone());
        cfg.chart_id = Some("natal_1".into());
        cfg.privacy_mode = "sky_only_when_locked".into();

        let snap = evaluate_widget_in_root(&tmp.0, &cfg, Some(2461200.5)).unwrap();
        assert!(snap.vault_locked_redacted);
        assert_eq!(snap.status_badge, "Vault Locked · Tap to Unlock");
    }

    #[test]
    fn custom_modular_slots_and_pscript_sandbox_both_evaluate() {
        let tmp = TempDirGuard::new("custom");
        let mod_cfg = WidgetConfig {
            id: "my_modular".into(),
            preset_id: "custom".into(),
            title: "My Custom Blend".into(),
            tradition: "hybrid".into(),
            size: "medium".into(),
            mode: "modular_slots".into(),
            slots: vec!["sun_pos".into(), "tithi".into(), "sabian_moon".into(), "ayanamsa_val".into()],
            ..WidgetConfig::from_preset("daily_sky_pulse").unwrap()
        };
        let saved = save_widget_config_in_root(&tmp.0, mod_cfg).unwrap();
        assert_eq!(list_widget_configs_in_root(&tmp.0).len(), 1);
        let snap = evaluate_widget_in_root(&tmp.0, &saved, Some(2461200.5)).unwrap();
        assert_eq!(snap.rows.len(), 4);

        // One chosen midpoint as a slot.
        let mp_cfg = WidgetConfig {
            slots: vec!["midpoint:Sun/Moon".into()],
            wallpaper_id: Some("lake_mcdonald".into()),
            ..saved.clone()
        };
        let mp = evaluate_widget_in_root(&tmp.0, &mp_cfg, Some(2461200.5)).unwrap();
        assert_eq!(mp.rows[0].label, "Sun/Moon");
        assert_eq!(mp.rows[0].detail, "Midpoint");
        assert_eq!(mp.wallpaper_id.as_deref(), Some("lake_mcdonald"));
        // Any point as a slot: an asteroid, a lot, and (with no birth place) an angle.
        let any_cfg = WidgetConfig { slots: vec!["body:Ceres".into(), "body:Sun/ASC".into()], ..saved.clone() };
        let any = evaluate_widget_in_root(&tmp.0, &any_cfg, Some(2461200.5)).unwrap();
        assert_eq!(any.rows[0].label, "Ceres");
        assert_ne!(any.rows[0].value, "Unavailable");
        assert_eq!(any.rows[1].label, "Sun/Ascendant");

        // Sandboxed powerglove-v1 widget formula
        let ps_cfg = WidgetConfig {
            id: "my_script".into(),
            preset_id: "custom".into(),
            title: "Saturn-Sun Tracker".into(),
            tradition: "tropical".into(),
            size: "small".into(),
            mode: "pscript".into(),
            pscript_source: Some(
                "TITLE \"Lunar Check\"\nSAMPLE FROM 2026-06-15 TO 2026-06-17 STEP 1d SELECT sign(Sun), sign(Moon), sep(Sun, Moon)".into(),
            ),
            ..WidgetConfig::from_preset("daily_sky_pulse").unwrap()
        };
        let ps_snap = evaluate_widget_in_root(&tmp.0, &ps_cfg, Some(2461200.5)).unwrap();
        assert!(!ps_snap.headline.is_empty());
        assert!(delete_widget_config_in_root(&tmp.0, "my_modular").unwrap());
    }


    #[test]
    fn powerglove_mode_alias_normalizes_to_legacy_pscript_storage() {
        let cfg = WidgetConfig {
            mode: "powerglove".into(),
            ..WidgetConfig::from_preset("daily_sky_pulse").unwrap()
        };
        assert_eq!(cfg.sanitized().mode, "pscript");
    }

    #[test]
    fn timeline_adaptive_card_and_png_render_produce_valid_outputs() {
        let tmp = TempDirGuard::new("timeline_png");
        let _ = set_user_location_in_root(
            &tmp.0,
            DetectedUserLocation {
                lat: 19.0760,
                lon: 72.8777,
                location_name: "Mumbai, IN".into(),
                timezone: "Asia/Kolkata".into(),
                source: "manual".into(),
                detected_at_utc: "2026-06-15T06:00:00Z".into(),
                auto_detect_enabled: false,
            },
        );
        let cfg = WidgetConfig::from_preset("daily_panchanga").unwrap();
        let snap = evaluate_widget_in_root(&tmp.0, &cfg, Some(2461206.75)).unwrap();
        assert!(
            snap.next_refresh_jd_ut > 2461206.75 && snap.next_refresh_jd_ut <= 2461208.25,
            "unexpected next_refresh_jd_ut={}",
            snap.next_refresh_jd_ut
        );
        let tl = compute_widget_timeline_in_root(&tmp.0, &cfg, Some(2461206.75), 12).unwrap();
        assert!(tl.entries.len() >= 10 && tl.entries.len() <= MAX_TIMELINE_ENTRIES);
        for w in tl.entries.windows(2) {
            assert!(w[1].evaluated_jd_ut > w[0].evaluated_jd_ut);
        }

        let card = to_adaptive_card_v15(&tl.entries[0]);
        assert_eq!(card["type"], "AdaptiveCard");
        assert_eq!(card["version"], "1.5");

        let rendered = render_widget_share_card_png_in_root(
            &tmp.0,
            &cfg,
            "story_9x16",
            Some(2461206.75),
            None,
        )
        .unwrap();
        assert_eq!(rendered.width, 720);
        assert_eq!(rendered.height, 1280);
        // Base64 PNG header starts with "iVBORw0K"
        assert!(rendered.png_base64.starts_with("iVBORw0K"));
    }

    #[test]
    fn planetary_hour_timeline_ticks_at_every_hour_boundary() {
        let tmp = TempDirGuard::new("ph_ticks");
        let _ = set_user_location_in_root(
            &tmp.0,
            DetectedUserLocation {
                lat: 40.7128,
                lon: -74.0060,
                location_name: "New York, US".into(),
                timezone: "America/New_York".into(),
                source: "manual".into(),
                detected_at_utc: "2026-06-15T12:00:00Z".into(),
                auto_detect_enabled: false,
            },
        );
        let jd = utc_ndt_to_jd(
            NaiveDateTime::parse_from_str("2026-06-15T16:00:00", "%Y-%m-%dT%H:%M:%S").unwrap(),
        );
        let cfg = WidgetConfig::from_preset("planetary_hour_sect").unwrap();
        let tl = compute_widget_timeline_in_root(&tmp.0, &cfg, Some(jd), 12).unwrap();
        let hour = |s: &WidgetSnapshot| {
            s.rows.iter().find(|r| r.id == "planetary_hour").map(|r| r.value.clone()).unwrap()
        };
        // Each entry's hour lord must hold until the next entry: no boundary is skipped.
        for w in tl.entries.windows(2) {
            let before_next =
                evaluate_widget_in_root(&tmp.0, &cfg, Some(w[1].evaluated_jd_ut - 2.0 / 1440.0)).unwrap();
            assert_eq!(hour(&w[0]), hour(&before_next), "hour changed between ticks at {}", w[0].evaluated_utc);
        }
    }
}
