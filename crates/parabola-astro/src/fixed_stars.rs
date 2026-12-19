//! Fixed Stars Engine (Royal 4, Behenian 15, Major 30 & Extended Hipparcos Catalog).
//!
//! Propagates ICRS J2000.0 6-parameter astrometric coordinates `(RA, Dec, PM,
//! Parallax, Radial Velocity)` through `laminar_one::sidereal::stellar` into
//! any chart epoch, aligns with the active Tropical/Sidereal/Draconic zodiac,
//! and detects tight ecliptic conjunctions with chart planets and angles.

use laminar_one::sidereal::models::{JulianDate, DEG_TO_RAD, JD_J2000};
use laminar_one::sidereal::nutation::NutationModel;
use laminar_one::sidereal::precession::PrecessionModel;
use laminar_one::sidereal::stellar::{StellarAnchor, StellarCatalogEntry};
use laminar_one::sidereal::{PreparedSiderealTransform, SiderealConfig, SphericalPosition};
use serde::{Deserialize, Serialize};

use crate::analysis::{
    compute_full_chart_analysis_with_options, house_for_longitude, resolve_effective_sidereal,
    signed_lon_diff,
};
use crate::bodies::DEFAULT_BODY_IDS;
use crate::chart_settings::DefaultChartSettings;
use crate::zodiac::ZodiacPosition;

struct FixedStarDef {
    id: &'static str,
    name: &'static str,
    bayer: &'static str,
    constellation: &'static str,
    mag: f64,
    nature: &'static str,
    brief: &'static str,
    is_royal: bool,
    is_behenian: bool,
    is_major_30: bool,
    ra_deg: f64,
    dec_deg: f64,
    pm_ra_cosdec: f64,
    pm_dec: f64,
    parallax_mas: f64,
    rv_km_s: f64,
    anchor: Option<StellarAnchorKind>,
}

#[derive(Copy, Clone)]
enum StellarAnchorKind {
    Aldebaran,
    Regulus,
    Spica,
    Antares,
    GalacticCenter,
}

#[allow(clippy::too_many_arguments)]
const fn star(
    id: &'static str,
    name: &'static str,
    bayer: &'static str,
    constellation: &'static str,
    mag: f64,
    nature: &'static str,
    brief: &'static str,
    is_royal: bool,
    is_behenian: bool,
    is_major_30: bool,
    ra_deg: f64,
    dec_deg: f64,
    pm_ra_cosdec: f64,
    pm_dec: f64,
    parallax_mas: f64,
    rv_km_s: f64,
) -> FixedStarDef {
    FixedStarDef {
        id,
        name,
        bayer,
        constellation,
        mag,
        nature,
        brief,
        is_royal,
        is_behenian,
        is_major_30,
        ra_deg,
        dec_deg,
        pm_ra_cosdec,
        pm_dec,
        parallax_mas,
        rv_km_s,
        anchor: None,
    }
}

#[allow(clippy::too_many_arguments)]
const fn anchor_star(
    id: &'static str,
    name: &'static str,
    bayer: &'static str,
    constellation: &'static str,
    mag: f64,
    nature: &'static str,
    brief: &'static str,
    is_royal: bool,
    is_behenian: bool,
    is_major_30: bool,
    anchor: StellarAnchorKind,
) -> FixedStarDef {
    FixedStarDef {
        id,
        name,
        bayer,
        constellation,
        mag,
        nature,
        brief,
        is_royal,
        is_behenian,
        is_major_30,
        ra_deg: 0.0,
        dec_deg: 0.0,
        pm_ra_cosdec: 0.0,
        pm_dec: 0.0,
        parallax_mas: 0.0,
        rv_km_s: 0.0,
        anchor: Some(anchor),
    }
}

static FIXED_STARS: &[FixedStarDef] = &[
    // ── Royal Stars & Behenian 15 + Major Zodiacal & Parans Stars (48) ────────
    star("alf_and", "Alpheratz", "α And", "Andromeda", 2.07, "Jupiter • Venus", "Winged horse head star linked with speed, independence, and high favor.", false, false, true, 2.097, 29.091, 137.46, -163.44, 33.62, -10.1),
    star("gam_peg", "Algenib", "γ Peg", "Pegasus", 2.83, "Mars • Mercury", "Sharp intellect, outspoken conviction, and impulsive ambition.", false, false, false, 3.309, 15.184, 4.70, -8.24, 8.33, 4.1),
    star("zet_psc", "Revati", "ζ Psc", "Pisces", 5.21, "Saturn • Mercury", "Faint star on the Fishes' cord; junction star of Revati and the old zero point of the Hindu zodiac.", false, false, false, 18.433, 7.575, 145.00, -55.69, 18.76, 9.0),
    star("alf_eri", "Achernar", "α Eri", "Eridanus", 0.45, "Jupiter", "Southern river-mouth star associated with honor, philosophy, and decisive turns.", false, false, false, 24.429, -57.237, 87.00, -38.24, 23.39, 16.0),
    star("bet_ari", "Sheratan", "β Ari", "Aries", 2.64, "Mars • Saturn", "Boldness, fierce resolve, and overcoming resistance through discipline.", false, false, false, 28.660, 20.808, 98.82, -110.37, 54.74, -1.9),
    star("alf_ari", "Hamal", "α Ari", "Aries", 2.01, "Mars • Saturn", "Head of the Ram; strong drive, independence, and blunt leadership.", false, false, true, 31.793, 23.462, 188.55, -148.08, 49.56, -14.3),
    star("alf_umi", "Polaris", "α UMi", "Ursa Minor", 1.97, "Saturn • Venus", "North Pole compass star signifying fixed purpose and navigation.", false, false, true, 37.954, 89.264, 44.48, -11.85, 7.54, -16.4),
    star("alf_cet", "Menkar", "α Cet", "Cetus", 2.54, "Saturn", "Throat of Cetus; endurance through adversity and deep oceanic trials.", false, false, false, 45.570, 4.090, -11.81, -78.76, 13.09, -25.9),
    star("41_ari", "Bharani", "41 Ari", "Aries", 3.61, "Unassigned", "Brightest of the small triangle above the Ram; junction star of Bharani, ruled by Yama.", false, false, false, 42.496, 27.261, 66.81, -116.52, 19.69, 4.0),
    star("bet_per", "Algol", "β Per", "Perseus", 2.09, "Saturn • Jupiter", "Behenian eclipsing binary; fierce intensity, vigilance, and raw power.", false, true, true, 47.042, 40.956, 2.99, -1.66, 36.27, 4.0),
    star("eta_tau", "Alcyone", "η Tau", "Taurus", 2.85, "Moon • Mars", "Brightest of the Seven Sisters (Pleiades); keen vision and mystic insight.", false, true, true, 56.871, 24.105, 19.34, -43.67, 8.09, 10.1),
    anchor_star("alf_tau", "Aldebaran", "α Tau", "Taurus", 0.87, "Mars", "Royal Watcher of the East; courage, integrity, and public eminence.", true, true, true, StellarAnchorKind::Aldebaran),
    star("bet_ori", "Rigel", "β Ori", "Orion", 0.18, "Jupiter • Saturn", "Foot of Orion; inventive mastery, renown, and sustained craftsmanship.", false, false, true, 78.634, -8.202, 1.31, 0.50, 3.78, 17.8),
    star("alf_aur", "Capella", "α Aur", "Auriga", 0.08, "Mars • Mercury", "Behenian Goat Star; curiosity, learning, civic honor, and swift movement.", false, true, true, 79.172, 45.998, 75.25, -426.89, 76.20, 29.2),
    star("gam_ori", "Bellatrix", "γ Ori", "Orion", 1.64, "Mars • Mercury", "Warrior star granting quick renown earned through courage and wit.", false, false, true, 81.283, 6.350, -8.11, -12.88, 12.92, 18.2),
    star("lam_ori", "Meissa", "λ Ori", "Orion", 3.39, "Jupiter • Saturn", "Head of Orion; junction star of Mrigashira, the antelope's head.", false, false, false, 83.784, 9.934, -0.34, -2.94, 2.97, 34.0),
    star("bet_tau", "Elnath", "β Tau", "Taurus", 1.65, "Mars", "Tip of the Bull's horn; direct thrust, luck in competitive enterprise.", false, false, false, 81.573, 28.607, 22.76, -173.58, 24.36, 9.2),
    star("alf_ori", "Betelgeuse", "α Ori", "Orion", 0.45, "Mars • Mercury", "Shoulder of Orion; martial distinction, charisma, and wide authority.", false, false, true, 88.793, 7.407, 27.54, 11.30, 6.55, 21.9),
    star("alf_car", "Canopus", "α Car", "Carina", -0.62, "Saturn • Jupiter", "Pilot of the Argo; conservative wisdom, long voyages, and high office.", false, false, true, 95.988, -52.696, 19.93, 23.24, 10.55, 20.3),
    star("gam_gem", "Alhena", "γ Gem", "Gemini", 1.93, "Mercury • Venus", "Bright foot of the Twin; artistic gift, diplomatic tact, and literary poise.", false, false, false, 99.428, 16.399, -2.04, -66.92, 29.84, -12.5),
    star("alf_cma", "Sirius", "α CMa", "Canis Major", -1.46, "Jupiter • Mars", "Brightest night star & Behenian guardian; sacred ambition and honor.", false, true, true, 101.287, -16.716, -546.01, -1223.07, 379.21, -5.5),
    star("alf_gem", "Castor", "α Gem", "Gemini", 1.58, "Mercury", "Mortal Twin; penetrating analytical intellect and expressive versatility.", false, false, true, 113.649, 31.888, -191.45, -145.19, 64.12, 6.0),
    star("alf_cmi", "Procyon", "α CMi", "Canis Minor", 0.40, "Mercury • Mars", "Behenian herald of Sirius; rapid rise, sharp mind, and restless energy.", false, true, true, 114.825, 5.225, -714.59, -1036.80, 284.56, -3.2),
    star("bet_gem", "Pollux", "β Gem", "Gemini", 1.16, "Mars", "Immortal Twin; bold pugilism, endurance, and strategic cunning.", false, false, true, 116.329, 28.026, -626.55, -45.80, 96.54, 3.2),
    star("gam_cnc", "Asellus Borealis", "γ Cnc", "Cancer", 4.66, "Sun • Mars", "Northern star flanking Praesepe; courageous defense and persistence.", false, false, false, 130.821, 21.469, -102.31, -43.93, 17.92, 26.8),
    star("del_cnc", "Asellus Australis", "δ Cnc", "Cancer", 3.94, "Sun • Mars", "Southern guardian of Pushya; steady nourishment and protective strength.", false, false, false, 131.171, 18.154, -16.82, -229.26, 24.98, 17.14),
    star("eps_hya", "Ashlesha", "ε Hya", "Hydra", 3.38, "Saturn • Venus", "Head of the Hydra; junction star of Ashlesha, the entwiner, ruled by the serpents.", false, false, false, 131.694, 6.419, -228.11, -43.82, 25.23, 36.0),
    star("alf_cnc", "Acubens", "α Cnc", "Cancer", 4.26, "Saturn • Mercury", "Claw of the Crab; perseverance, philosophical acuity, and revival.", false, false, false, 134.622, 11.858, 37.24, -36.59, 18.38, -13.8),
    star("alf_hya", "Alphard", "α Hya", "Hydra", 1.99, "Saturn • Venus", "Heart of the Serpent; intense passion, deep artistic focus, and passion.", false, false, false, 141.897, -8.659, -15.23, 34.37, 18.09, -4.3),
    anchor_star("alf_leo", "Regulus", "α Leo", "Leo", 1.36, "Mars • Jupiter", "Royal Watcher of the North (Heart of the Lion); nobility, leadership, renown.", true, true, true, StellarAnchorKind::Regulus),
    star("del_leo", "Zosma", "δ Leo", "Leo", 2.56, "Saturn • Venus", "Back of the Lion; prophetic sensibility, service, and resilience.", false, false, false, 168.527, 20.524, 143.42, -129.87, 55.82, -20.2),
    star("bet_leo", "Denebola", "β Leo", "Leo", 2.14, "Saturn • Venus", "Tail of the Lion; unorthodox outlook, swift turns, and public service.", false, false, true, 177.265, 14.572, -497.68, -114.67, 90.91, -0.2),
    star("del_crv", "Algorab", "δ Crv", "Corvus", 2.95, "Mars • Saturn", "Behenian Crow's Wing; trenchant realism, strategy, and critical acumen.", false, true, true, 187.466, -16.515, -210.50, -139.00, 37.55, 8.7),
    star("eps_vir", "Vindemiatrix", "ε Vir", "Virgo", 2.85, "Saturn • Mercury", "Grape Gatherer; shrewd harvest accounting, architectural & scholarly rigor.", false, false, false, 195.544, 10.959, -274.11, 19.89, 29.76, -14.3),
    anchor_star("alf_vir", "Spica", "α Vir", "Virgo", 0.98, "Venus • Mars", "Royal-class Behenian ear of wheat (Chitra); brilliance, honor, artistry.", false, true, true, StellarAnchorKind::Spica),
    star("eta_uma", "Alkaid", "η UMa", "Ursa Major", 1.85, "Mars", "Behenian Tip of the Dipper; fierce command over thresholds and transformations.", false, true, true, 206.885, 49.313, -121.17, -14.91, 31.38, -13.4),
    star("alf_boo", "Arcturus", "α Boo", "Boötes", -0.05, "Mars • Jupiter", "Behenian Bear-Watcher; pioneering exploration, pathfinding, and lasting fame.", false, true, true, 213.915, 19.182, -1093.39, -2000.06, 88.83, -5.19),
    star("alf_lib", "Zubenelgenubi", "α Lib", "Libra", 2.75, "Saturn • Mars", "Southern Scale; social reform, sacrifice for principle, and legal acumen.", false, false, true, 222.720, -16.042, -105.68, -68.40, 43.03, -10.0),
    star("bet_lib", "Zubeneschamali", "β Lib", "Libra", 2.61, "Jupiter • Mercury", "Northern Scale; civic fortune, philanthropy, and high literary achievement.", false, false, true, 229.252, -9.383, -97.60, -12.90, 17.62, -35.2),
    star("alf_crb", "Alphecca", "α CrB", "Corona Borealis", 2.22, "Venus • Mercury", "Behenian Crown Jewel; poetic grace, courtly diplomacy, and refinement.", false, true, true, 233.672, 26.715, 120.27, -89.58, 43.46, 1.7),
    star("alf_ser", "Unukalhai", "α Ser", "Serpens", 2.63, "Saturn • Mars", "Serpent's Neck; deep medical/toxicological mastery and tenacity.", false, false, false, 236.067, 6.426, 134.81, 40.37, 44.10, 2.9),
    star("del_sco", "Dschubba", "δ Sco", "Scorpius", 2.29, "Mars • Saturn", "Front of the Scorpion (Robson's Isidis); junction star of Anuradha, ruled by Mitra.", false, false, false, 240.083, -22.622, -10.21, -35.41, 6.64, -7.0),
    anchor_star("alf_sco", "Antares", "α Sco", "Scorpius", 1.06, "Mars • Jupiter", "Royal Watcher of the West (Heart of the Scorpion); fearlessness and strategic vision.", true, true, true, StellarAnchorKind::Antares),
    star("alf_oph", "Rasalhague", "α Oph", "Ophiuchus", 2.08, "Saturn • Venus", "Head of the Serpent-Bearer; healing skill, philosophical gravity.", false, false, false, 263.734, 12.560, 108.07, -221.57, 67.13, 12.6),
    star("lam_sco", "Shaula", "λ Sco", "Scorpius", 1.62, "Mercury • Mars", "Sting of the Scorpion (Mula); piercing truth and penetrating investigation.", false, false, false, 263.402, -37.104, -8.53, -30.80, 5.71, -3.0),
    anchor_star("sgr_a", "Galactic Center", "Sgr A*", "Sagittarius", 6.0, "Jupiter • Sun", "Milky Way core axis; vast cosmological vision and collective synthesis.", false, false, true, StellarAnchorKind::GalacticCenter),
    star("del_sgr", "Kaus Media", "δ Sgr", "Sagittarius", 2.72, "Jupiter • Mars", "Middle of the Archer's bow; junction star of Purva Ashadha.", false, false, false, 275.249, -29.828, 32.54, -25.57, 9.38, -20.0),
    star("eps_sgr", "Kaus Australis", "ε Sgr", "Sagittarius", 1.79, "Jupiter • Saturn", "Base of the Archer's Bow; wide aim, generosity, and organizing vision.", false, false, false, 276.043, -34.384, -39.42, -124.20, 22.76, -15.0),
    star("alf_lyr", "Vega", "α Lyr", "Lyra", 0.03, "Venus • Mercury", "Behenian Falling Eagle; musical enchantment, refinement, and quiet gravity.", false, true, true, 279.235, 38.784, 200.94, 286.23, 130.23, -13.9),
    star("sig_sgr", "Nunki", "σ Sgr", "Sagittarius", 2.05, "Jupiter • Mercury", "Vane of the Arrow; truthful testimony, scholarly reach, and steady voyages.", false, false, false, 283.816, -26.297, 15.14, -53.43, 14.32, -11.2),
    star("alf_aql", "Altair", "α Aql", "Aquila", 0.76, "Mars • Jupiter", "Flying Eagle; daring ambition, swift decisive action, and boldness.", false, false, true, 297.696, 8.868, 536.23, 385.29, 194.95, -26.1),
    star("bet_del", "Rotanev", "β Del", "Delphinus", 3.64, "Saturn • Mars", "Head of the Dolphin; junction star of Dhanishtha.", false, false, false, 309.387, 14.595, 118.09, -48.06, 32.33, -23.0),
    star("alf_cyg", "Deneb", "α Cyg", "Cygnus", 1.25, "Venus • Mercury", "Swan's Tail; idealistic poise, elevated command, and artistic reach.", false, false, false, 310.358, 45.280, 2.01, 1.85, 2.31, -4.9),
    star("del_cap", "Deneb Algedi", "δ Cap", "Capricornus", 2.85, "Saturn • Jupiter", "Behenian Goat's Tail; juridical wisdom, civic guardianship, integrity.", false, true, true, 326.760, -16.127, 261.26, -296.69, 84.27, -2.0),
    star("bet_aqr", "Sadalsuud", "β Aqr", "Aquarius", 2.90, "Saturn • Mercury", "Luckiest of the Lucky; fortune through originality and foresight.", false, false, false, 322.890, -5.571, 23.62, -9.90, 6.07, 6.5),
    star("alf_aqr", "Sadalmelik", "α Aqr", "Aquarius", 2.95, "Saturn • Mercury", "Lucky Star of the Sovereign; clear judgment and durable goodwill.", false, false, false, 331.446, -0.320, 17.90, -9.92, 6.22, 7.5),
    star("lam_aqr", "Hydor", "λ Aqr", "Aquarius", 3.73, "Saturn • Jupiter", "In the Water-bearer's stream; junction star of Shatabhisha, the hundred physicians.", false, false, false, 343.154, -7.580, 17.02, 33.03, 8.47, -9.0),
    star("alf_psa", "Fomalhaut", "α PsA", "Piscis Austrinus", 1.17, "Venus • Mercury", "Royal Watcher of the South; poetic idealism, mystical charisma, vision.", true, false, true, 344.413, -29.622, 328.95, -164.67, 129.81, 6.5),
    star("bet_peg", "Scheat", "β Peg", "Pegasus", 2.44, "Mars • Mercury", "Shoulder of Pegasus; inventive restlessness and bold intellectual leaps.", false, false, false, 345.944, 28.083, 187.65, 136.93, 16.64, 8.7),
    star("alf_peg", "Markab", "α Peg", "Pegasus", 2.49, "Mars • Mercury", "Saddle of Pegasus; literary vigor, ambition, and mental steadiness.", false, false, false, 346.190, 15.205, 60.40, -41.30, 24.46, -2.7),
];

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FixedStarCatalogEntry {
    pub id: String,
    pub name: String,
    pub bayer: String,
    pub constellation: String,
    pub mag: f64,
    pub nature: String,
    pub brief: String,
    pub is_royal: bool,
    pub is_behenian: bool,
    pub is_major_30: bool,
    pub ra_j2000_deg: f64,
    pub dec_j2000_deg: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FixedStarContact {
    pub target_name: String,
    pub target_kind: String, // "planet" | "angle"
    pub orb_deg: f64,
    pub is_applying: bool,
    /// What the star's lore says of this planet or angle, naming its authors (None when none is written).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub interpretation: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AnalyzedFixedStar {
    pub id: String,
    pub name: String,
    pub bayer: String,
    pub constellation: String,
    pub mag: f64,
    pub nature: String,
    pub brief: String,
    pub is_royal: bool,
    pub is_behenian: bool,
    pub is_major_30: bool,
    pub lon: f64,
    pub ecl_lat_deg: f64,
    pub sign_index: u8,
    pub sign_name: String,
    pub deg: u8,
    pub min: u8,
    pub sec: u8,
    pub house: u8,
    pub contacts: Vec<FixedStarContact>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FixedStarsResult {
    pub jd_ut: f64,
    pub zodiac_mode: String,
    pub ayanamsa_deg: f64,
    pub catalog_used: String,
    pub orb_deg: f64,
    pub conjunctions_only: bool,
    pub total_catalog_count: usize,
    pub stars: Vec<AnalyzedFixedStar>,
}

pub fn normalize_star_catalog_name(raw: Option<&str>) -> String {
    match raw.map(str::trim).unwrap_or("royal_behenian").to_ascii_lowercase().as_str() {
        "royal" | "royal_4" | "royal4" => "royal_4".to_string(),
        "behenian" | "behenian_15" | "behenian15" => "behenian_15".to_string(),
        "royal_behenian" | "royal_and_behenian" | "royal19" => "royal_behenian".to_string(),
        "major" | "major_30" | "major30" | "standard" => "major_30".to_string(),
        "all" | "full" | "extended" => "all".to_string(),
        _ => "royal_behenian".to_string(),
    }
}

fn star_in_catalog(def: &FixedStarDef, catalog: &str) -> bool {
    match catalog {
        "royal_4" => def.is_royal,
        "behenian_15" => def.is_behenian,
        "royal_behenian" => def.is_royal || def.is_behenian,
        "major_30" => def.is_major_30 || def.is_royal || def.is_behenian,
        _ => true,
    }
}

pub fn list_fixed_stars_catalog(catalog: Option<&str>) -> Vec<FixedStarCatalogEntry> {
    let norm = normalize_star_catalog_name(catalog);
    FIXED_STARS
        .iter()
        .filter(|s| catalog.is_none() || star_in_catalog(s, &norm))
        .map(|s| {
            let (ra_j2000_deg, dec_j2000_deg) = if s.anchor.is_some() {
                let entry = build_stellar_anchor(s).catalog_entry();
                (entry.ra_j2000_rad.to_degrees(), entry.dec_j2000_rad.to_degrees())
            } else {
                (s.ra_deg, s.dec_deg)
            };
            FixedStarCatalogEntry {
                id: s.id.to_string(),
                name: s.name.to_string(),
                bayer: s.bayer.to_string(),
                constellation: s.constellation.to_string(),
                mag: s.mag,
                nature: s.nature.to_string(),
                brief: s.brief.to_string(),
                is_royal: s.is_royal,
                is_behenian: s.is_behenian,
                is_major_30: s.is_major_30,
                ra_j2000_deg,
                dec_j2000_deg,
            }
        })
        .collect()
}

/// `(id, name, magnitude, ICRS direction)` of every catalogue star, carried to the date by its
/// own proper motion.
pub(crate) fn catalogue_directions(jd_tt: f64) -> Vec<(&'static str, &'static str, f64, [f64; 3])> {
    FIXED_STARS
        .iter()
        .filter_map(|d| {
            let v = build_stellar_anchor(d).icrs_unit_vector_at(JulianDate::from_f64(jd_tt)).ok()?;
            Some((d.id, d.name, d.mag, [v.x, v.y, v.z]))
        })
        .collect()
}

fn build_stellar_anchor(def: &FixedStarDef) -> StellarAnchor {
    match def.anchor {
        Some(StellarAnchorKind::Aldebaran) => StellarAnchor::Aldebaran,
        Some(StellarAnchorKind::Regulus) => StellarAnchor::Regulus,
        Some(StellarAnchorKind::Spica) => StellarAnchor::Spica,
        Some(StellarAnchorKind::Antares) => StellarAnchor::Antares,
        Some(StellarAnchorKind::GalacticCenter) => StellarAnchor::GalacticCenterSgrA,
        None => StellarAnchor::Custom(StellarCatalogEntry {
            key: def.id.to_string(),
            common_name: def.name.to_string(),
            bayer_designation: def.bayer.to_string(),
            swe_lookup_key: None,
            ra_j2000_rad: def.ra_deg * DEG_TO_RAD,
            dec_j2000_rad: def.dec_deg * DEG_TO_RAD,
            pm_ra_cosdec_mas_yr: def.pm_ra_cosdec,
            pm_dec_mas_yr: def.pm_dec,
            parallax_mas: def.parallax_mas,
            radial_velocity_km_s: def.rv_km_s,
            epoch: JulianDate::new(JD_J2000, 0.0),
            source: "Hipparcos / ICRS J2000.0".to_string(),
        }),
    }
}

#[allow(clippy::too_many_arguments)]
pub fn compute_fixed_stars(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: &str,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
    options: Option<&DefaultChartSettings>,
    body_ids: &[i32],
    catalog: Option<&str>,
    orb_deg: Option<f64>,
    conjunctions_only: Option<bool>,
    max_magnitude: Option<f64>,
    pinned_ids: &[String],
) -> Result<FixedStarsResult, String> {
    let active_bodies = if body_ids.is_empty() {
        options.map(|o| o.effective_body_ids()).unwrap_or_else(|| DEFAULT_BODY_IDS.to_vec())
    } else {
        body_ids.to_vec()
    };

    let analysis = compute_full_chart_analysis_with_options(
        jd_ut,
        lat,
        lon,
        hsys,
        sidereal_ayanamsa,
        sidereal_config,
        &active_bodies,
        options,
    )?;

    let cat_norm = normalize_star_catalog_name(catalog.or_else(|| options.map(|o| o.fixed_star_catalog.as_str())));
    let mag_weighted = orb_deg.is_none();
    let eff_orb = orb_deg
        .or_else(|| options.map(|o| o.fixed_star_orb_deg))
        .unwrap_or(1.5)
        .clamp(0.5, 3.0);
    let eff_conj_only = conjunctions_only
        .or_else(|| options.map(|o| o.fixed_star_conjunctions_only))
        .unwrap_or(false);

    let (eff_sidereal_cfg_owned, _) =
        resolve_effective_sidereal(sidereal_ayanamsa, sidereal_config, options);
    let eff_sidereal_cfg = sidereal_config.or(eff_sidereal_cfg_owned.as_ref());
    let prep_opt = match eff_sidereal_cfg {
        Some(cfg) => Some(
            PreparedSiderealTransform::prepare(JulianDate::from_f64(jd_ut), cfg)
                .map_err(|e| e.to_string())?,
        ),
        None => None,
    };

    let (precession, nutation) = if let Some(ref sc) = analysis.sidereal_config {
        (sc.precession.clone(), sc.nutation)
    } else if options.is_some_and(|o| !o.nutation_enabled) {
        (PrecessionModel::Vondrak2011, NutationModel::None)
    } else {
        (PrecessionModel::Vondrak2011, NutationModel::Iau2000B)
    };

    let jd_tt = JulianDate::from_f64(jd_ut).ut_to_tt();
    let harmonic = options.map(|o| o.harmonic_number.max(1)).unwrap_or(1);

    let mut cusps_arr = [0.0f64; 13];
    for (idx, val) in analysis.cusps.iter().enumerate().take(13) {
        cusps_arr[idx] = *val;
    }
    let hsys_char = analysis
        .hsys
        .chars()
        .next()
        .unwrap_or('W')
        .to_ascii_uppercase();

    // In the actual sky a contact is a real angle on the sphere, not a shared longitude.
    let on_sphere = analysis.framework.as_deref() == Some("actual_sky") && harmonic == 1;

    // Targets for conjunctions: active planets + 4 angles + Vertex, as (name, kind, lon, speed, lat).
    let mut targets: Vec<(String, &'static str, f64, f64, f64)> = Vec::with_capacity(analysis.planets.len() + 5);
    for p in &analysis.planets {
        targets.push((p.name.clone(), "planet", p.lon, p.speed_lon, p.lat));
    }
    targets.push(("Ascendant".to_string(), "angle", analysis.asc, 0.0, 0.0));
    targets.push(("Midheaven".to_string(), "angle", analysis.mc, 0.0, 0.0));
    targets.push(("Descendant".to_string(), "angle", analysis.dsc, 0.0, 0.0));
    targets.push(("IC".to_string(), "angle", analysis.ic, 0.0, 0.0));
    targets.push(("Vertex".to_string(), "angle", analysis.vertex, 0.0, 0.0));

    let is_pinned = |def: &FixedStarDef| -> bool {
        pinned_ids
            .iter()
            .any(|id| id.eq_ignore_ascii_case(def.id) || id.eq_ignore_ascii_case(def.name))
    };

    let mut stars = Vec::new();
    for def in FIXED_STARS {
        let pinned = is_pinned(def);
        if !pinned && !star_in_catalog(def, &cat_norm) {
            continue;
        }
        if !pinned {
            if let Some(max_mag) = max_magnitude {
                if def.mag > max_mag {
                    continue;
                }
            }
        }

        let anchor = build_stellar_anchor(def);
        let (mut star_lon, ecl_lat_deg) = if let Some(ref prep) = prep_opt {
            let trop_sph = anchor
                .ecliptic_position_at(
                    jd_tt,
                    &PrecessionModel::Vondrak2011,
                    NutationModel::Iau2000B,
                )
                .map_err(|e| e.to_string())?;
            let sid_pos = prep
                .apply_position(SphericalPosition {
                    longitude: trop_sph.longitude,
                    latitude: trop_sph.latitude,
                    distance: 1.0,
                })
                .map_err(|e| e.to_string())?;
            (
                sid_pos.longitude.to_degrees().rem_euclid(360.0),
                sid_pos.latitude.to_degrees(),
            )
        } else {
            let sph = anchor
                .ecliptic_position_at(jd_tt, &precession, nutation)
                .map_err(|e| e.to_string())?;
            (
                (sph.longitude.to_degrees() - analysis.ayanamsa_deg).rem_euclid(360.0),
                sph.latitude.to_degrees(),
            )
        };
        if harmonic > 1 {
            star_lon = (star_lon * harmonic as f64).rem_euclid(360.0);
        }

        let star_max_orb = if mag_weighted {
            (eff_orb * (1.15 - 0.15 * def.mag.max(0.0))).clamp(0.5, eff_orb)
        } else {
            eff_orb
        };

        let lore = crate::star_lore::star_lore(def.id);
        let mut contacts = Vec::new();
        for (t_name, t_kind, t_lon, t_speed, t_lat) in &targets {
            let signed = signed_lon_diff(star_lon, *t_lon);
            let abs_orb = if on_sphere {
                crate::constellations::sky_separation_deg((star_lon, ecl_lat_deg), (*t_lon, *t_lat))
            } else {
                signed.abs()
            };
            if abs_orb <= star_max_orb {
                // Target moves toward star if (t_speed > 0 and star is ahead, i.e., signed > 0)
                // or (t_speed < 0 and signed < 0).
                let is_applying = if *t_kind == "angle" {
                    signed > 0.0
                } else if t_speed.abs() < 1e-6 {
                    false
                } else {
                    (*t_speed > 0.0 && signed >= 0.0) || (*t_speed < 0.0 && signed <= 0.0)
                };
                contacts.push(FixedStarContact {
                    target_name: t_name.clone(),
                    target_kind: (*t_kind).to_string(),
                    orb_deg: (abs_orb * 100.0).round() / 100.0,
                    is_applying,
                    interpretation: lore.and_then(|l| l.contacts.get(t_name.as_str()).cloned()),
                });
            }
        }
        contacts.sort_by(|a, b| {
            a.orb_deg
                .partial_cmp(&b.orb_deg)
                .unwrap_or(std::cmp::Ordering::Equal)
        });

        if eff_conj_only && !pinned && contacts.is_empty() {
            continue;
        }

        let zp = ZodiacPosition::from_lon(star_lon);
        let house = house_for_longitude(star_lon, hsys_char, analysis.asc, &cusps_arr);
        stars.push(AnalyzedFixedStar {
            id: def.id.to_string(),
            name: def.name.to_string(),
            bayer: def.bayer.to_string(),
            constellation: def.constellation.to_string(),
            mag: def.mag,
            nature: def.nature.to_string(),
            brief: def.brief.to_string(),
            is_royal: def.is_royal,
            is_behenian: def.is_behenian,
            is_major_30: def.is_major_30,
            lon: zp.total_degrees,
            ecl_lat_deg: (ecl_lat_deg * 10000.0).round() / 10000.0,
            sign_index: zp.sign as u8,
            sign_name: format!("{:?}", zp.sign),
            deg: zp.degrees,
            min: zp.minutes,
            sec: zp.seconds,
            house,
            contacts,
        });
    }

    Ok(FixedStarsResult {
        jd_ut,
        zodiac_mode: analysis.zodiac_mode,
        ayanamsa_deg: analysis.ayanamsa_deg,
        catalog_used: cat_norm,
        orb_deg: eff_orb,
        conjunctions_only: eff_conj_only,
        total_catalog_count: FIXED_STARS.len(),
        stars,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sun_on_spica_reports_its_lore_interpretation() {
        // 2000-10-16 12:00 UT: the Sun is within a degree of Spica (~203.8 deg).
        let res = compute_fixed_stars(
            2451834.0, 40.7128, -74.0060, "W", None, None, None, &[],
            Some("royal_behenian"), Some(1.5), Some(true), None, &[],
        )
        .expect("royal_behenian");
        let spica = res.stars.iter().find(|s| s.id == "alf_vir").expect("Spica in contact");
        let sun = spica.contacts.iter().find(|c| c.target_name == "Sun").expect("Sun contact");
        assert!(sun.interpretation.as_deref().is_some_and(|t| !t.is_empty()));
        // Fomalhaut (Royal, not Behenian) is part of the combined catalogue.
        let ids: Vec<_> = list_fixed_stars_catalog(Some("royal_behenian")).into_iter().map(|s| s.id).collect();
        assert!(ids.contains(&"alf_psa".to_string()) && ids.contains(&"alf_vir".to_string()));
    }

    #[test]
    fn j2000_classical_longitudes_match_astronomical_reference() {
        let res = compute_fixed_stars(
            JD_J2000,
            40.7128,
            -74.0060,
            "W",
            None,
            None,
            None,
            &[],
            Some("behenian_15"),
            Some(1.5),
            Some(false),
            None,
            &[],
        )
        .expect("behenian_15");

        let find = |id: &str| res.stars.iter().find(|s| s.id == id).unwrap().lon;
        // Spica J2000 ~ 203.84 deg (23°50' Libra)
        assert!((find("alf_vir") - 203.84).abs() < 0.05);
        // Regulus J2000 ~ 149.83 deg (29°50' Leo)
        assert!((find("alf_leo") - 149.83).abs() < 0.05);
        // Aldebaran J2000 ~ 69.79 deg (9°47' Gemini)
        assert!((find("alf_tau") - 69.79).abs() < 0.05);
        // Antares J2000 ~ 249.76 deg (9°46' Sagittarius)
        assert!((find("alf_sco") - 249.76).abs() < 0.05);
        // Algol J2000 ~ 56.17 deg (26°10' Taurus)
        assert!((find("bet_per") - 56.17).abs() < 0.08);
    }

    #[test]
    fn precession_sidereal_and_conjunctions_work_accurately() {
        let j1900 = compute_fixed_stars(
            2415020.0,
            51.5,
            -0.12,
            "W",
            None,
            None,
            None,
            &[],
            Some("royal_4"),
            Some(2.0),
            Some(false),
            None,
            &[],
        )
        .expect("1900");
        let j2026 = compute_fixed_stars(
            2461041.5,
            51.5,
            -0.12,
            "W",
            None,
            None,
            None,
            &[],
            Some("royal_4"),
            Some(2.0),
            Some(false),
            None,
            &[],
        )
        .expect("2026");

        let reg_1900 = j1900.stars.iter().find(|s| s.id == "alf_leo").unwrap().lon;
        let reg_2026 = j2026.stars.iter().find(|s| s.id == "alf_leo").unwrap().lon;
        let drift = (reg_2026 - reg_1900).rem_euclid(360.0);
        // ~126 years * 50.29"/yr ~ 1.76 deg
        assert!((drift - 1.76).abs() < 0.08, "drift={drift}");

        // Sidereal Fagan/Lahiri puts Spica right near 0° Libra (~180° / ~179.9°)
        let sid = compute_fixed_stars(
            JD_J2000,
            40.7128,
            -74.0060,
            "W",
            Some(1),
            None,
            None,
            &[],
            Some("all"),
            Some(1.5),
            Some(false),
            None,
            &[],
        )
        .expect("sidereal");
        let spica_sid = sid.stars.iter().find(|s| s.id == "alf_vir").unwrap().lon;
        assert!((spica_sid - 180.0).abs() < 0.15, "spica sid={spica_sid}");

        // Verify pinned star is always returned even when conjunctions_only = true
        let conj = compute_fixed_stars(
            JD_J2000,
            40.7128,
            -74.0060,
            "W",
            None,
            None,
            None,
            &[],
            Some("all"),
            Some(1.5),
            Some(true),
            None,
            &["bet_per".to_string()],
        )
        .expect("conjunctions only + pinned");
        assert!(conj.stars.iter().any(|s| s.id == "bet_per"));
        for s in &conj.stars {
            if s.id != "bet_per" {
                assert!(!s.contacts.is_empty());
            }
        }
    }
}
