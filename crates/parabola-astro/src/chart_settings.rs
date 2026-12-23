//! Default chart settings: the user's chart preferences (house system,
//! zodiac, bodies, aspects, display) as plain data with sanitizing and the
//! effective body list. Lives in the astro layer because the chart
//! computations read it; the vault stores it (see `ui_theme`).

use laminar_one::bindings::{
    SE_ADMETOS, SE_APOLLON, SE_CERES, SE_CHIRON, SE_CUPIDO, SE_HADES, SE_INTP_APOG, SE_JUNO,
    SE_JUPITER, SE_KRONOS, SE_MARS, SE_MEAN_APOG, SE_MEAN_NODE, SE_MERCURY, SE_MOON, SE_NEPTUNE,
    SE_OSCU_APOG, SE_PALLAS, SE_PHOLUS, SE_PLUTO, SE_POSEIDON, SE_SATURN, SE_SUN, SE_TRUE_NODE,
    SE_URANUS, SE_VENUS, SE_VESTA, SE_VULKANUS, SE_WHITE_MOON, SE_ZEUS,
};
use serde::{Deserialize, Serialize};

use crate::bodies::{DEFAULT_BODY_IDS, SOUTH_NODE_ID};
use crate::chart_model::HouseSystem;

pub fn default_true_flag() -> bool {
    crate::serde_defaults::default_true()
}

pub fn sanitize_choice(raw: &str, allowed: &[&str], fallback: fn() -> String) -> String {
    let norm = raw.trim().to_ascii_lowercase();
    if allowed.contains(&norm.as_str()) { norm } else { fallback() }
}

pub(crate) fn clamp_finite_or(val: f64, min: f64, max: f64, fallback: f64) -> f64 {
    if val.is_finite() { val.clamp(min, max) } else { fallback }
}

pub fn dedup_lower_strings(items: Vec<String>) -> Vec<String> {
    let mut out = Vec::new();
    for raw in items {
        let clean = raw.trim().to_ascii_lowercase();
        if !clean.is_empty() && !out.contains(&clean) {
            out.push(clean);
        }
    }
    out
}

pub(crate) fn sanitize_asteroid_id_list(ids: Vec<i32>, max_len: usize) -> Vec<i32> {
    let mut out = Vec::new();
    for raw in ids {
        let cid = crate::asteroid_catalog::canonical_body_id(raw);
        if crate::asteroid_catalog::is_known_asteroid(cid) && !out.contains(&cid) {
            out.push(cid);
            if out.len() >= max_len {
                break;
            }
        }
    }
    out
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
}

crate::define_serde_defaults! {
    default_vedic_planet_label_style: String = "vedic_abbr".to_string();
    default_chart_style: String = "western_wheel".to_string();
    default_dasha_system: String = "vimshottari".to_string();
    default_dasha_year_basis: String = "tropical_365_2422".to_string();
    default_varga_division: String = "D1".to_string();
    default_fixed_star_catalog: String = "royal_behenian".to_string();
    default_fixed_star_orb: f64 = 1.5;
    default_asteroid_catalog_tier: String = "goddess_4".to_string();
    default_asteroid_orb: f64 = 1.5;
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
    /// Jaimini chara-karaka role (AK, AmK … DK) under each planet glyph.
    #[serde(default)]
    pub show_karaka_badges: bool,
    /// Rank Rahu too: the eight-karaka scheme, which adds the Pitrikaraka.
    #[serde(default)]
    pub karaka_eight: bool,

    #[serde(default = "default_time_precision")]
    pub default_time_precision: String,
    #[serde(default = "default_timeline_span")]
    pub default_timeline_span: String,

    #[serde(default)]
    pub show_arabic_parts_default: bool,
    #[serde(default)]
    pub pinned_arabic_part_ids: Vec<String>,
    #[serde(default = "default_true_flag")]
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
    /// The lunar-mansion ring: `off`, `equal` (28 parts from 0° Aries) or `stars`.
    #[serde(default = "default_lunar_mansions")]
    pub lunar_mansions: String,
    #[serde(default = "default_varga_division")]
    pub varga_division: String,
    #[serde(default)]
    pub varga_conventions: crate::chart_model::VargaConventions,
    #[serde(default)]
    pub chart_overlays: ChartOverlayPreferences,
}

fn default_lunar_mansions() -> String {
    "off".to_string()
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
            show_karaka_badges: false,
            karaka_eight: false,
            default_time_precision: default_time_precision(),
            default_timeline_span: default_timeline_span(),
            show_arabic_parts_default: false,
            pinned_arabic_part_ids: Vec::new(),
            show_fixed_stars_default: true,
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
            lunar_mansions: default_lunar_mansions(),
            varga_division: default_varga_division(),
            varga_conventions: crate::chart_model::VargaConventions::default(),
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
            &["tropical", "sidereal", "draconic", "custom_offset", "actual_sky"],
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
            &["standard", "tight", "wide", "luminary_boost", "hellenistic_3deg", "uranian_1_5deg", "moiety_classical", "custom"],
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
        self.lunar_mansions = sanitize_choice(
            &self.lunar_mansions,
            &["off", "equal", "stars"],
            default_lunar_mansions,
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
            "royal_behenian" | "royal_and_behenian" | "royal19" => "royal_behenian".to_string(),
            "major" | "major_30" | "major30" | "standard" => "major_30".to_string(),
            "all" | "full" | "extended" => "all".to_string(),
            _ => default_fixed_star_catalog(),
        };
        self.fixed_star_orb_deg =
            clamp_finite_or(self.fixed_star_orb_deg, 0.5, 3.0, default_fixed_star_orb());
        self.pinned_arabic_part_ids = dedup_lower_strings(self.pinned_arabic_part_ids);
        self.pinned_fixed_star_ids = dedup_lower_strings(self.pinned_fixed_star_ids);
        self.asteroid_catalog_tier =
            crate::asteroid_catalog::normalize_asteroid_tier(Some(&self.asteroid_catalog_tier));
        self.asteroid_orb_deg =
            clamp_finite_or(self.asteroid_orb_deg, 0.25, 5.0, default_asteroid_orb());
        self.pinned_asteroid_ids = sanitize_asteroid_id_list(self.pinned_asteroid_ids, 300);
        self.promoted_asteroid_body_ids = sanitize_asteroid_id_list(
            self.promoted_asteroid_body_ids,
            crate::asteroid_catalog::MAX_PROMOTED_ASTEROIDS,
        );

        self.chart_style = sanitize_choice(
            &self.chart_style,
            &["western_wheel", "vedic_north", "vedic_south", "actual_sky"],
            default_chart_style,
        );
        self.dasha_system = sanitize_choice(
            &self.dasha_system,
            &["vimshottari", "yogini"],
            default_dasha_system,
        );
        self.dasha_year_basis = crate::chart_model::DashaYearBasis::parse_loose(&self.dasha_year_basis)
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
            crate::chart_model::normalize_varga_code(Some(&self.varga_division));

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
                .map(|&id| crate::asteroid_catalog::canonical_body_id(id))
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
            let id = crate::asteroid_catalog::canonical_body_id(raw_id);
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
