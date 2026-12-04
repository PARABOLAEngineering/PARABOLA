//! PARABOLA Planetarium ephemeris backend:
//! - Bright Star & Constellation catalog precessed from J2000 to JD UT
//! - Apparent horizon coordinates (Altitude, Azimuth 0=N/90=E/180=S/270=W)
//! - Planetary phase fraction & visual magnitude via `swe_pheno_ut`
//! - Heliocentric 3D ecliptic Cartesian positions (AU) + sampled 3D orbit loops
//! - Ecliptic great-circle guide points for horizon & sky dome overlays

use std::os::raw::c_char;

use laminar_one::bindings::{
    SEFLG_EQUATORIAL, SEFLG_HELCTR, SEFLG_SPEED, SEFLG_SWIEPH, SEFLG_TOPOCTR, SEFLG_XYZ,
    SE_CERES, SE_CHIRON, SE_EARTH, SE_JUNO, SE_JUPITER, SE_MARS, SE_MEAN_APOG, SE_MEAN_NODE,
    SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PALLAS, SE_PHOLUS, SE_PLUTO, SE_SATURN, SE_SUN,
    SE_TRUE_NODE, SE_URANUS, SE_VENUS, SE_VESTA, swe_calc_ut, swe_houses_ex2, swe_pheno_ut,
    swe_refrac, swe_set_topo,
};
use laminar_one::sidereal::ScopedStateGuard;
use serde::{Deserialize, Serialize};

use crate::bodies::{DEFAULT_BODY_IDS, body_name};
use crate::ops::compute_gst;
use crate::zodiac::ZodiacPosition;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlanetariumBody {
    pub id: i32,
    pub name: String,
    pub ecl_lon: f64,
    pub ecl_lat: f64,
    pub dist_au: f64,
    pub speed_lon: f64,
    pub is_retrograde: bool,
    pub sign_index: u8,
    pub sign_name: String,
    pub ra_deg: f64,
    pub dec_deg: f64,
    pub azimuth_deg: f64,
    pub altitude_deg: f64,
    pub phase_fraction: f64,
    pub visual_mag: f64,
    pub helio_x_au: f64,
    pub helio_y_au: f64,
    pub helio_z_au: f64,
    pub has_helio_orbit: bool,
    pub orbit_xyz: Vec<[f64; 3]>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlanetariumStar {
    pub id: String,
    pub name: String,
    pub constellation: String,
    pub mag: f64,
    pub bv: f64,
    pub ra_deg: f64,
    pub dec_deg: f64,
    pub azimuth_deg: f64,
    pub altitude_deg: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConstellationSegment {
    pub constellation: String,
    pub a_id: String,
    pub b_id: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SkyCurvePoint {
    pub ra_deg: f64,
    pub dec_deg: f64,
    pub azimuth_deg: f64,
    pub altitude_deg: f64,
    pub ecl_lon: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HorizonSceneryProfile {
    pub archetype: String, // "metropolis_skyline" | "alpine_metropolis" | "high_mountain_countryside" | "town_and_hills" | "countryside_woodland" | "oceanic_coast"
    pub archetype_label: String,
    pub nearest_city_name: String,
    pub nearest_city_admin1: String,
    pub nearest_city_country: String,
    pub distance_km: f64,
    pub population: u32,
    pub estimated_elevation_m: i32,
    pub relief_prominence_m: i32,
    pub dominant_ridge_az_deg: f32,
    pub silhouette_alt_deg: Vec<f32>, // 144 samples at 2.5 deg azimuth steps (0..357.5)
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlanetariumBodyFacts {
    pub name: String,
    pub symbol: String,
    pub category: String,
    pub headline: String,
    pub astronomy_facts: Vec<String>,
    pub astrology_facts: Vec<String>,
    pub observation_tip: String,
    pub kb_slug: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlanetariumFrame {
    pub jd_ut: f64,
    pub has_observer: bool,
    pub lat: f64,
    pub lon: f64,
    pub gst_deg: f64,
    pub lst_deg: f64,
    pub true_obliquity_deg: f64,
    pub sun_altitude_deg: f64,
    pub asc: Option<f64>,
    pub mc: Option<f64>,
    pub armc: Option<f64>,
    pub vertex: Option<f64>,
    /// Lahiri ayanamsa (deg) for placing the sidereal sign and nakshatra pictograms.
    pub ayanamsa_deg: f64,
    pub cusps: Vec<f64>,
    pub bodies: Vec<PlanetariumBody>,
    pub stars: Vec<PlanetariumStar>,
    pub constellations: Vec<ConstellationSegment>,
    pub ecliptic_points: Vec<SkyCurvePoint>,
    pub ecliptic_north_points: Vec<SkyCurvePoint>,
    pub ecliptic_south_points: Vec<SkyCurvePoint>,
    pub horizon_scenery: HorizonSceneryProfile,
}

pub(crate) struct StarDef {
    pub(crate) id: &'static str,
    pub(crate) name: &'static str,
    pub(crate) con: &'static str,
    pub(crate) ra_deg: f64,
    pub(crate) dec_deg: f64,
    pub(crate) mag: f64,
    pub(crate) bv: f64,
}

// Catalog of bright J2000 stars (Zodiacal constellations + major N/S constellations).
pub(crate) const STARS: &[StarDef] = &[
    // Aries
    StarDef { id: "alf_ari", name: "Hamal", con: "Ari", ra_deg: 31.793, dec_deg: 23.462, mag: 2.01, bv: 1.15 },
    StarDef { id: "bet_ari", name: "Sheratan", con: "Ari", ra_deg: 28.660, dec_deg: 20.808, mag: 2.64, bv: 0.13 },
    StarDef { id: "gam_ari", name: "Mesarthim", con: "Ari", ra_deg: 28.382, dec_deg: 19.294, mag: 3.88, bv: -0.02 },
    StarDef { id: "41_ari", name: "Bharani", con: "Ari", ra_deg: 42.496, dec_deg: 27.261, mag: 3.61, bv: -0.09 },
    // Taurus
    StarDef { id: "alf_tau", name: "Aldebaran", con: "Tau", ra_deg: 68.980, dec_deg: 16.509, mag: 0.87, bv: 1.54 },
    StarDef { id: "bet_tau", name: "Elnath", con: "Tau", ra_deg: 81.573, dec_deg: 28.607, mag: 1.65, bv: -0.13 },
    StarDef { id: "zet_tau", name: "Tianguan", con: "Tau", ra_deg: 84.411, dec_deg: 21.143, mag: 2.97, bv: -0.18 },
    StarDef { id: "eta_tau", name: "Alcyone", con: "Tau", ra_deg: 56.871, dec_deg: 24.105, mag: 2.85, bv: -0.09 },
    StarDef { id: "lam_tau", name: "Lambda Tau", con: "Tau", ra_deg: 60.170, dec_deg: 12.490, mag: 3.41, bv: -0.10 },
    StarDef { id: "gam_tau", name: "Hyadum I", con: "Tau", ra_deg: 64.948, dec_deg: 15.628, mag: 3.65, bv: 0.99 },
    // Gemini
    StarDef { id: "alf_gem", name: "Castor", con: "Gem", ra_deg: 113.649, dec_deg: 31.888, mag: 1.58, bv: 0.03 },
    StarDef { id: "bet_gem", name: "Pollux", con: "Gem", ra_deg: 116.329, dec_deg: 28.026, mag: 1.16, bv: 1.00 },
    StarDef { id: "gam_gem", name: "Alhena", con: "Gem", ra_deg: 99.428, dec_deg: 16.399, mag: 1.93, bv: 0.00 },
    StarDef { id: "mu_gem", name: "Tejat", con: "Gem", ra_deg: 95.740, dec_deg: 22.514, mag: 2.87, bv: 1.64 },
    StarDef { id: "eps_gem", name: "Mebsuta", con: "Gem", ra_deg: 100.983, dec_deg: 25.131, mag: 3.06, bv: 1.40 },
    StarDef { id: "del_gem", name: "Wasat", con: "Gem", ra_deg: 110.031, dec_deg: 21.982, mag: 3.50, bv: 0.34 },
    // Cancer
    StarDef { id: "bet_cnc", name: "Tarf", con: "Cnc", ra_deg: 124.129, dec_deg: 9.186, mag: 3.53, bv: 1.48 },
    StarDef { id: "del_cnc", name: "Asellus Australis", con: "Cnc", ra_deg: 131.171, dec_deg: 18.154, mag: 3.94, bv: 1.08 },
    StarDef { id: "gam_cnc", name: "Asellus Borealis", con: "Cnc", ra_deg: 130.821, dec_deg: 21.469, mag: 4.66, bv: 0.02 },
    StarDef { id: "iot_cnc", name: "Iota Cnc", con: "Cnc", ra_deg: 131.674, dec_deg: 28.760, mag: 4.03, bv: 1.00 },
    StarDef { id: "alf_cnc", name: "Acubens", con: "Cnc", ra_deg: 134.622, dec_deg: 11.858, mag: 4.26, bv: 0.14 },
    // Leo
    StarDef { id: "alf_leo", name: "Regulus", con: "Leo", ra_deg: 152.093, dec_deg: 11.967, mag: 1.36, bv: -0.11 },
    StarDef { id: "bet_leo", name: "Denebola", con: "Leo", ra_deg: 177.265, dec_deg: 14.572, mag: 2.14, bv: 0.09 },
    StarDef { id: "gam_leo", name: "Algieba", con: "Leo", ra_deg: 154.993, dec_deg: 19.842, mag: 2.01, bv: 1.15 },
    StarDef { id: "del_leo", name: "Zosma", con: "Leo", ra_deg: 168.527, dec_deg: 20.524, mag: 2.56, bv: 0.12 },
    StarDef { id: "the_leo", name: "Chertan", con: "Leo", ra_deg: 168.560, dec_deg: 15.429, mag: 3.32, bv: -0.01 },
    StarDef { id: "eta_leo", name: "Eta Leo", con: "Leo", ra_deg: 151.833, dec_deg: 16.763, mag: 3.48, bv: -0.03 },
    StarDef { id: "eps_leo", name: "Algenubi", con: "Leo", ra_deg: 146.463, dec_deg: 23.774, mag: 2.97, bv: 0.81 },
    // Virgo
    StarDef { id: "alf_vir", name: "Spica", con: "Vir", ra_deg: 201.298, dec_deg: -11.161, mag: 0.98, bv: -0.23 },
    StarDef { id: "gam_vir", name: "Porrima", con: "Vir", ra_deg: 190.415, dec_deg: -1.449, mag: 2.74, bv: 0.36 },
    StarDef { id: "eps_vir", name: "Vindemiatrix", con: "Vir", ra_deg: 195.544, dec_deg: 10.959, mag: 2.85, bv: 0.94 },
    StarDef { id: "del_vir", name: "Auva", con: "Vir", ra_deg: 193.901, dec_deg: 3.397, mag: 3.39, bv: 1.57 },
    StarDef { id: "zet_vir", name: "Heze", con: "Vir", ra_deg: 203.673, dec_deg: -0.596, mag: 3.38, bv: 0.11 },
    StarDef { id: "bet_vir", name: "Zavijava", con: "Vir", ra_deg: 177.674, dec_deg: 1.765, mag: 3.59, bv: 0.55 },
    // Libra
    StarDef { id: "alf_lib", name: "Zubenelgenubi", con: "Lib", ra_deg: 222.720, dec_deg: -16.042, mag: 2.75, bv: 0.15 },
    StarDef { id: "bet_lib", name: "Zubeneschamali", con: "Lib", ra_deg: 229.252, dec_deg: -9.383, mag: 2.61, bv: -0.11 },
    StarDef { id: "sig_lib", name: "Brachium", con: "Lib", ra_deg: 226.018, dec_deg: -25.282, mag: 3.25, bv: 1.67 },
    StarDef { id: "gam_lib", name: "Zubenelhakrabi", con: "Lib", ra_deg: 233.882, dec_deg: -14.790, mag: 3.91, bv: 1.01 },
    // Scorpius
    StarDef { id: "alf_sco", name: "Antares", con: "Sco", ra_deg: 247.352, dec_deg: -26.432, mag: 1.06, bv: 1.83 },
    StarDef { id: "lam_sco", name: "Shaula", con: "Sco", ra_deg: 263.402, dec_deg: -37.104, mag: 1.62, bv: -0.22 },
    StarDef { id: "the_sco", name: "Sargas", con: "Sco", ra_deg: 264.330, dec_deg: -42.998, mag: 1.86, bv: 0.40 },
    StarDef { id: "del_sco", name: "Dschubba", con: "Sco", ra_deg: 240.083, dec_deg: -22.622, mag: 2.29, bv: -0.12 },
    StarDef { id: "bet_sco", name: "Graffias", con: "Sco", ra_deg: 241.359, dec_deg: -19.805, mag: 2.56, bv: -0.07 },
    StarDef { id: "eps_sco", name: "Larawag", con: "Sco", ra_deg: 252.541, dec_deg: -34.293, mag: 2.29, bv: 1.15 },
    StarDef { id: "kap_sco", name: "Girtab", con: "Sco", ra_deg: 265.622, dec_deg: -39.030, mag: 2.39, bv: -0.22 },
    // Sagittarius
    StarDef { id: "eps_sgr", name: "Kaus Australis", con: "Sgr", ra_deg: 276.043, dec_deg: -34.384, mag: 1.79, bv: -0.03 },
    StarDef { id: "sig_sgr", name: "Nunki", con: "Sgr", ra_deg: 283.816, dec_deg: -26.297, mag: 2.05, bv: -0.22 },
    StarDef { id: "zet_sgr", name: "Ascella", con: "Sgr", ra_deg: 285.653, dec_deg: -29.880, mag: 2.60, bv: 0.08 },
    StarDef { id: "del_sgr", name: "Kaus Media", con: "Sgr", ra_deg: 275.249, dec_deg: -29.828, mag: 2.72, bv: 1.38 },
    StarDef { id: "lam_sgr", name: "Kaus Borealis", con: "Sgr", ra_deg: 276.993, dec_deg: -25.421, mag: 2.82, bv: 1.04 },
    StarDef { id: "phi_sgr", name: "Phi Sgr", con: "Sgr", ra_deg: 281.414, dec_deg: -26.991, mag: 3.17, bv: -0.11 },
    // Capricornus
    StarDef { id: "del_cap", name: "Deneb Algedi", con: "Cap", ra_deg: 326.760, dec_deg: -16.127, mag: 2.85, bv: 0.29 },
    StarDef { id: "bet_cap", name: "Dabih", con: "Cap", ra_deg: 305.253, dec_deg: -14.781, mag: 3.05, bv: 0.79 },
    StarDef { id: "alf_cap", name: "Algedi", con: "Cap", ra_deg: 304.514, dec_deg: -12.545, mag: 3.57, bv: 1.07 },
    StarDef { id: "gam_cap", name: "Nashira", con: "Cap", ra_deg: 325.023, dec_deg: -16.662, mag: 3.69, bv: 0.32 },
    StarDef { id: "zet_cap", name: "Zeta Cap", con: "Cap", ra_deg: 321.667, dec_deg: -22.411, mag: 3.77, bv: 1.00 },
    // Aquarius
    StarDef { id: "bet_aqr", name: "Sadalsuud", con: "Aqr", ra_deg: 322.890, dec_deg: -5.571, mag: 2.90, bv: 0.83 },
    StarDef { id: "alf_aqr", name: "Sadalmelik", con: "Aqr", ra_deg: 331.446, dec_deg: -0.320, mag: 2.95, bv: 0.97 },
    StarDef { id: "del_aqr", name: "Skat", con: "Aqr", ra_deg: 343.663, dec_deg: -15.821, mag: 3.27, bv: 0.06 },
    StarDef { id: "gam_aqr", name: "Sadachbia", con: "Aqr", ra_deg: 335.414, dec_deg: -1.387, mag: 3.86, bv: -0.05 },
    StarDef { id: "lam_aqr", name: "Hydor", con: "Aqr", ra_deg: 343.154, dec_deg: -7.580, mag: 3.73, bv: 1.64 },
    // Pisces
    StarDef { id: "eta_psc", name: "Alpherg", con: "Psc", ra_deg: 22.871, dec_deg: 15.346, mag: 3.62, bv: 0.97 },
    StarDef { id: "alf_psc", name: "Alrescha", con: "Psc", ra_deg: 30.512, dec_deg: 2.764, mag: 3.82, bv: 0.02 },
    StarDef { id: "gam_psc", name: "Gamma Psc", con: "Psc", ra_deg: 349.291, dec_deg: 3.282, mag: 3.70, bv: 0.92 },
    StarDef { id: "ome_psc", name: "Omega Psc", con: "Psc", ra_deg: 359.828, dec_deg: 6.863, mag: 4.03, bv: 0.42 },
    StarDef { id: "iot_psc", name: "Iota Psc", con: "Psc", ra_deg: 354.988, dec_deg: 5.626, mag: 4.13, bv: 0.51 },
    // Orion
    StarDef { id: "alf_ori", name: "Betelgeuse", con: "Ori", ra_deg: 88.793, dec_deg: 7.407, mag: 0.45, bv: 1.85 },
    StarDef { id: "bet_ori", name: "Rigel", con: "Ori", ra_deg: 78.634, dec_deg: -8.202, mag: 0.18, bv: -0.03 },
    StarDef { id: "gam_ori", name: "Bellatrix", con: "Ori", ra_deg: 81.283, dec_deg: 6.350, mag: 1.64, bv: -0.22 },
    StarDef { id: "del_ori", name: "Mintaka", con: "Ori", ra_deg: 83.002, dec_deg: -0.299, mag: 2.25, bv: -0.22 },
    StarDef { id: "eps_ori", name: "Alnilam", con: "Ori", ra_deg: 84.053, dec_deg: -1.202, mag: 1.69, bv: -0.19 },
    StarDef { id: "zet_ori", name: "Alnitak", con: "Ori", ra_deg: 85.190, dec_deg: -1.943, mag: 1.74, bv: -0.21 },
    StarDef { id: "kap_ori", name: "Saiph", con: "Ori", ra_deg: 86.939, dec_deg: -9.670, mag: 2.07, bv: -0.18 },
    // Ursa Major (Big Dipper)
    StarDef { id: "alf_uma", name: "Dubhe", con: "UMa", ra_deg: 165.932, dec_deg: 61.751, mag: 1.81, bv: 1.07 },
    StarDef { id: "bet_uma", name: "Merak", con: "UMa", ra_deg: 165.460, dec_deg: 56.382, mag: 2.34, bv: -0.02 },
    StarDef { id: "gam_uma", name: "Phecda", con: "UMa", ra_deg: 178.458, dec_deg: 53.695, mag: 2.41, bv: 0.00 },
    StarDef { id: "del_uma", name: "Megrez", con: "UMa", ra_deg: 183.856, dec_deg: 57.033, mag: 3.32, bv: 0.08 },
    StarDef { id: "eps_uma", name: "Alioth", con: "UMa", ra_deg: 193.507, dec_deg: 55.960, mag: 1.76, bv: -0.02 },
    StarDef { id: "zet_uma", name: "Mizar", con: "UMa", ra_deg: 200.981, dec_deg: 54.925, mag: 2.23, bv: 0.02 },
    StarDef { id: "eta_uma", name: "Alkaid", con: "UMa", ra_deg: 206.885, dec_deg: 49.313, mag: 1.85, bv: -0.19 },
    // Ursa Minor
    StarDef { id: "alf_umi", name: "Polaris", con: "UMi", ra_deg: 37.954, dec_deg: 89.264, mag: 1.97, bv: 0.60 },
    StarDef { id: "bet_umi", name: "Kochab", con: "UMi", ra_deg: 222.676, dec_deg: 74.156, mag: 2.07, bv: 1.47 },
    StarDef { id: "gam_umi", name: "Pherkad", con: "UMi", ra_deg: 230.182, dec_deg: 71.834, mag: 3.00, bv: 0.05 },
    StarDef { id: "del_umi", name: "Yildun", con: "UMi", ra_deg: 263.054, dec_deg: 86.586, mag: 4.35, bv: 0.02 },
    // Cassiopeia
    StarDef { id: "alf_cas", name: "Schedar", con: "Cas", ra_deg: 10.127, dec_deg: 56.537, mag: 2.24, bv: 1.17 },
    StarDef { id: "bet_cas", name: "Caph", con: "Cas", ra_deg: 2.295, dec_deg: 59.150, mag: 2.28, bv: 0.34 },
    StarDef { id: "gam_cas", name: "Navi", con: "Cas", ra_deg: 14.177, dec_deg: 60.717, mag: 2.15, bv: -0.15 },
    StarDef { id: "del_cas", name: "Ruchbah", con: "Cas", ra_deg: 21.454, dec_deg: 60.235, mag: 2.66, bv: 0.13 },
    StarDef { id: "eps_cas", name: "Segin", con: "Cas", ra_deg: 28.599, dec_deg: 63.670, mag: 3.35, bv: -0.15 },
    // Cygnus
    StarDef { id: "alf_cyg", name: "Deneb", con: "Cyg", ra_deg: 310.358, dec_deg: 45.280, mag: 1.25, bv: 0.09 },
    StarDef { id: "gam_cyg", name: "Sadr", con: "Cyg", ra_deg: 305.557, dec_deg: 40.257, mag: 2.23, bv: 0.67 },
    StarDef { id: "bet_cyg", name: "Albireo", con: "Cyg", ra_deg: 292.680, dec_deg: 27.960, mag: 3.05, bv: 1.13 },
    StarDef { id: "eps_cyg", name: "Aljanah", con: "Cyg", ra_deg: 311.553, dec_deg: 33.970, mag: 2.48, bv: 1.03 },
    StarDef { id: "del_cyg", name: "Fawaris", con: "Cyg", ra_deg: 296.244, dec_deg: 45.131, mag: 2.86, bv: -0.03 },
    // Lyra & Aquila
    StarDef { id: "alf_lyr", name: "Vega", con: "Lyr", ra_deg: 279.235, dec_deg: 38.784, mag: 0.03, bv: 0.00 },
    StarDef { id: "bet_lyr", name: "Sheliak", con: "Lyr", ra_deg: 282.520, dec_deg: 33.363, mag: 3.52, bv: 0.00 },
    StarDef { id: "gam_lyr", name: "Sulafat", con: "Lyr", ra_deg: 284.736, dec_deg: 32.690, mag: 3.25, bv: -0.05 },
    StarDef { id: "alf_aql", name: "Altair", con: "Aql", ra_deg: 297.696, dec_deg: 8.868, mag: 0.76, bv: 0.22 },
    StarDef { id: "gam_aql", name: "Tarazed", con: "Aql", ra_deg: 296.565, dec_deg: 10.613, mag: 2.72, bv: 1.52 },
    StarDef { id: "bet_aql", name: "Alshain", con: "Aql", ra_deg: 298.828, dec_deg: 6.407, mag: 3.71, bv: 0.86 },
    // Canis Major / Minor / Auriga / Bootes / Pegasus / Perseus
    StarDef { id: "alf_cma", name: "Sirius", con: "CMa", ra_deg: 101.287, dec_deg: -16.716, mag: -1.46, bv: 0.00 },
    StarDef { id: "eps_cma", name: "Adhara", con: "CMa", ra_deg: 104.656, dec_deg: -28.972, mag: 1.50, bv: -0.21 },
    StarDef { id: "bet_cma", name: "Mirzam", con: "CMa", ra_deg: 95.675, dec_deg: -17.956, mag: 1.98, bv: -0.24 },
    StarDef { id: "del_cma", name: "Wezen", con: "CMa", ra_deg: 107.098, dec_deg: -26.393, mag: 1.83, bv: 0.67 },
    StarDef { id: "alf_cmi", name: "Procyon", con: "CMi", ra_deg: 114.825, dec_deg: 5.225, mag: 0.40, bv: 0.42 },
    StarDef { id: "bet_cmi", name: "Gomeisa", con: "CMi", ra_deg: 111.788, dec_deg: 8.289, mag: 2.89, bv: -0.09 },
    StarDef { id: "alf_aur", name: "Capella", con: "Aur", ra_deg: 79.172, dec_deg: 45.998, mag: 0.08, bv: 0.80 },
    StarDef { id: "bet_aur", name: "Menkalinan", con: "Aur", ra_deg: 89.882, dec_deg: 44.947, mag: 1.90, bv: 0.03 },
    StarDef { id: "the_aur", name: "Mahasim", con: "Aur", ra_deg: 89.930, dec_deg: 37.213, mag: 2.65, bv: -0.08 },
    StarDef { id: "alf_boo", name: "Arcturus", con: "Boo", ra_deg: 213.915, dec_deg: 19.182, mag: -0.05, bv: 1.23 },
    StarDef { id: "eps_boo", name: "Izar", con: "Boo", ra_deg: 221.247, dec_deg: 27.074, mag: 2.35, bv: 0.97 },
    StarDef { id: "alf_peg", name: "Markab", con: "Peg", ra_deg: 346.190, dec_deg: 15.205, mag: 2.49, bv: -0.04 },
    StarDef { id: "bet_peg", name: "Scheat", con: "Peg", ra_deg: 345.944, dec_deg: 28.083, mag: 2.44, bv: 1.67 },
    StarDef { id: "gam_peg", name: "Algenib", con: "Peg", ra_deg: 3.309, dec_deg: 15.184, mag: 2.83, bv: -0.23 },
    StarDef { id: "alf_and", name: "Alpheratz", con: "And", ra_deg: 2.097, dec_deg: 29.091, mag: 2.07, bv: -0.11 },
    StarDef { id: "alf_per", name: "Mirfak", con: "Per", ra_deg: 51.081, dec_deg: 49.861, mag: 1.79, bv: 0.48 },
    StarDef { id: "bet_per", name: "Algol", con: "Per", ra_deg: 47.042, dec_deg: 40.956, mag: 2.09, bv: -0.05 },
    // Southern highlights
    StarDef { id: "alf_psa", name: "Fomalhaut", con: "PsA", ra_deg: 344.413, dec_deg: -29.622, mag: 1.17, bv: 0.14 },
    StarDef { id: "alf_eri", name: "Achernar", con: "Eri", ra_deg: 24.429, dec_deg: -57.237, mag: 0.45, bv: -0.16 },
    StarDef { id: "alf_car", name: "Canopus", con: "Car", ra_deg: 95.988, dec_deg: -52.696, mag: -0.62, bv: 0.15 },
    StarDef { id: "alf_cen", name: "Rigil Kentaurus", con: "Cen", ra_deg: 219.902, dec_deg: -60.834, mag: -0.01, bv: 0.71 },
    StarDef { id: "bet_cen", name: "Hadar", con: "Cen", ra_deg: 210.956, dec_deg: -60.373, mag: 0.61, bv: -0.23 },
    StarDef { id: "alf_cru", name: "Acrux", con: "Cru", ra_deg: 186.650, dec_deg: -63.099, mag: 0.77, bv: -0.24 },
    StarDef { id: "bet_cru", name: "Mimosa", con: "Cru", ra_deg: 191.930, dec_deg: -59.689, mag: 1.25, bv: -0.23 },
    StarDef { id: "gam_cru", name: "Gacrux", con: "Cru", ra_deg: 187.791, dec_deg: -57.113, mag: 1.59, bv: 1.59 },
    StarDef { id: "alf_oph", name: "Rasalhague", con: "Oph", ra_deg: 263.734, dec_deg: 12.560, mag: 2.08, bv: 0.15 },
    // Ophiuchus, Serpens and Cetus cross the ecliptic band; FK6 (CC0) J2000 positions.
    // shortcut: bv is a neutral 0.6 placeholder (colour only), replace with catalogue B-V if one is added.
    StarDef { id: "bet_oph", name: "Cebalrai", con: "Oph", ra_deg: 265.868, dec_deg: 4.567, mag: 2.76, bv: 0.6 },
    StarDef { id: "kap_oph", name: "Kappa Oph", con: "Oph", ra_deg: 254.417, dec_deg: 9.375, mag: 3.19, bv: 0.6 },
    StarDef { id: "del_oph", name: "Yed Prior", con: "Oph", ra_deg: 243.586, dec_deg: -3.694, mag: 2.73, bv: 0.6 },
    StarDef { id: "zet_oph", name: "Zeta Oph", con: "Oph", ra_deg: 249.290, dec_deg: -10.567, mag: 2.54, bv: 0.6 },
    StarDef { id: "nu_oph", name: "Nu Oph", con: "Oph", ra_deg: 269.757, dec_deg: -9.774, mag: 3.32, bv: 0.6 },
    StarDef { id: "gam_oph", name: "Gamma Oph", con: "Oph", ra_deg: 266.973, dec_deg: 2.707, mag: 3.75, bv: 0.6 },
    StarDef { id: "44_oph", name: "44 Oph", con: "Oph", ra_deg: 261.593, dec_deg: -24.175, mag: 4.16, bv: 0.6 },
    StarDef { id: "alf_ser", name: "Unukalhai", con: "Ser", ra_deg: 236.067, dec_deg: 6.426, mag: 2.63, bv: 0.6 },
    StarDef { id: "eps_ser", name: "Epsilon Ser", con: "Ser", ra_deg: 237.704, dec_deg: 4.478, mag: 3.71, bv: 0.6 },
    StarDef { id: "gam_ser", name: "Gamma Ser", con: "Ser", ra_deg: 239.113, dec_deg: 15.662, mag: 3.85, bv: 0.6 },
    StarDef { id: "kap_ser", name: "Kappa Ser", con: "Ser", ra_deg: 237.185, dec_deg: 18.142, mag: 4.09, bv: 0.6 },
    StarDef { id: "eta_ser", name: "Eta Ser", con: "Ser", ra_deg: 275.328, dec_deg: -2.899, mag: 3.23, bv: 0.6 },
    StarDef { id: "bet_cet", name: "Diphda", con: "Cet", ra_deg: 10.897, dec_deg: -17.987, mag: 2.04, bv: 0.6 },
    StarDef { id: "alf_cet", name: "Menkar", con: "Cet", ra_deg: 45.570, dec_deg: 4.090, mag: 2.54, bv: 0.6 },
    StarDef { id: "eta_cet", name: "Eta Cet", con: "Cet", ra_deg: 17.147, dec_deg: -10.182, mag: 3.46, bv: 0.6 },
    StarDef { id: "tau_cet", name: "Tau Cet", con: "Cet", ra_deg: 26.017, dec_deg: -15.937, mag: 3.49, bv: 0.6 },
    StarDef { id: "iot_cet", name: "Iota Cet", con: "Cet", ra_deg: 4.857, dec_deg: -8.824, mag: 3.56, bv: 0.6 },
    StarDef { id: "the_cet", name: "Theta Cet", con: "Cet", ra_deg: 21.006, dec_deg: -8.183, mag: 3.60, bv: 0.6 },
    StarDef { id: "del_cet", name: "Delta Cet", con: "Cet", ra_deg: 39.871, dec_deg: 0.329, mag: 4.08, bv: 0.6 },
    StarDef { id: "alf_hya", name: "Alphard", con: "Hya", ra_deg: 141.897, dec_deg: -8.659, mag: 1.99, bv: 1.44 },
    StarDef { id: "alf_crb", name: "Alphecca", con: "CrB", ra_deg: 233.672, dec_deg: 26.715, mag: 2.22, bv: -0.02 },
];

pub(crate) const CONSTELLATION_LINES: &[(&str, &str, &str)] = &[
    // Aries
    ("Ari", "alf_ari", "bet_ari"),
    ("Ari", "bet_ari", "gam_ari"),
    ("Ari", "alf_ari", "41_ari"),
    // Taurus
    ("Tau", "bet_tau", "gam_tau"),
    ("Tau", "gam_tau", "alf_tau"),
    ("Tau", "alf_tau", "zet_tau"),
    ("Tau", "gam_tau", "lam_tau"),
    // Gemini
    ("Gem", "alf_gem", "eps_gem"),
    ("Gem", "eps_gem", "mu_gem"),
    ("Gem", "bet_gem", "del_gem"),
    ("Gem", "del_gem", "gam_gem"),
    ("Gem", "alf_gem", "bet_gem"),
    // Cancer
    ("Cnc", "iot_cnc", "gam_cnc"),
    ("Cnc", "gam_cnc", "del_cnc"),
    ("Cnc", "del_cnc", "bet_cnc"),
    ("Cnc", "del_cnc", "alf_cnc"),
    // Leo
    ("Leo", "eps_leo", "eta_leo"),
    ("Leo", "eta_leo", "alf_leo"),
    ("Leo", "eta_leo", "gam_leo"),
    ("Leo", "gam_leo", "del_leo"),
    ("Leo", "del_leo", "bet_leo"),
    ("Leo", "bet_leo", "the_leo"),
    ("Leo", "the_leo", "alf_leo"),
    // Virgo
    ("Vir", "bet_vir", "gam_vir"),
    ("Vir", "gam_vir", "del_vir"),
    ("Vir", "del_vir", "eps_vir"),
    ("Vir", "gam_vir", "alf_vir"),
    ("Vir", "del_vir", "zet_vir"),
    ("Vir", "zet_vir", "alf_vir"),
    // Libra
    ("Lib", "bet_lib", "alf_lib"),
    ("Lib", "alf_lib", "sig_lib"),
    ("Lib", "bet_lib", "gam_lib"),
    ("Lib", "gam_lib", "sig_lib"),
    // Scorpius
    ("Sco", "bet_sco", "del_sco"),
    ("Sco", "del_sco", "alf_sco"),
    ("Sco", "alf_sco", "eps_sco"),
    ("Sco", "eps_sco", "the_sco"),
    ("Sco", "the_sco", "kap_sco"),
    ("Sco", "kap_sco", "lam_sco"),
    // Sagittarius
    ("Sgr", "lam_sgr", "del_sgr"),
    ("Sgr", "del_sgr", "eps_sgr"),
    ("Sgr", "del_sgr", "phi_sgr"),
    ("Sgr", "phi_sgr", "sig_sgr"),
    ("Sgr", "sig_sgr", "zet_sgr"),
    ("Sgr", "zet_sgr", "eps_sgr"),
    // Capricornus
    ("Cap", "alf_cap", "bet_cap"),
    ("Cap", "bet_cap", "zet_cap"),
    ("Cap", "zet_cap", "gam_cap"),
    ("Cap", "gam_cap", "del_cap"),
    ("Cap", "del_cap", "bet_cap"),
    // Aquarius
    ("Aqr", "bet_aqr", "alf_aqr"),
    ("Aqr", "alf_aqr", "gam_aqr"),
    ("Aqr", "gam_aqr", "lam_aqr"),
    ("Aqr", "lam_aqr", "del_aqr"),
    // Pisces
    ("Psc", "gam_psc", "iot_psc"),
    ("Psc", "iot_psc", "ome_psc"),
    ("Psc", "ome_psc", "alf_psc"),
    ("Psc", "alf_psc", "eta_psc"),
    // Orion
    ("Ori", "alf_ori", "gam_ori"),
    ("Ori", "gam_ori", "del_ori"),
    ("Ori", "del_ori", "eps_ori"),
    ("Ori", "eps_ori", "zet_ori"),
    ("Ori", "alf_ori", "zet_ori"),
    ("Ori", "del_ori", "bet_ori"),
    ("Ori", "zet_ori", "kap_ori"),
    ("Ori", "bet_ori", "kap_ori"),
    // Ursa Major
    ("UMa", "alf_uma", "bet_uma"),
    ("UMa", "bet_uma", "gam_uma"),
    ("UMa", "gam_uma", "del_uma"),
    ("UMa", "del_uma", "alf_uma"),
    ("UMa", "del_uma", "eps_uma"),
    ("UMa", "eps_uma", "zet_uma"),
    ("UMa", "zet_uma", "eta_uma"),
    // Ursa Minor
    ("UMi", "alf_umi", "del_umi"),
    ("UMi", "bet_umi", "gam_umi"),
    ("UMi", "del_umi", "bet_umi"),
    // Cassiopeia
    ("Cas", "bet_cas", "alf_cas"),
    ("Cas", "alf_cas", "gam_cas"),
    ("Cas", "gam_cas", "del_cas"),
    ("Cas", "del_cas", "eps_cas"),
    // Cygnus
    ("Cyg", "alf_cyg", "gam_cyg"),
    ("Cyg", "gam_cyg", "bet_cyg"),
    ("Cyg", "del_cyg", "gam_cyg"),
    ("Cyg", "gam_cyg", "eps_cyg"),
    // Pegasus Square
    ("Peg", "alf_peg", "bet_peg"),
    ("Peg", "bet_peg", "alf_and"),
    ("Peg", "alf_and", "gam_peg"),
    ("Peg", "gam_peg", "alf_peg"),
    // Southern Cross
    ("Cru", "alf_cru", "gam_cru"),
    ("Cru", "bet_cru", "alf_cru"),
    ("Cru", "bet_cru", "gam_cru"),
    // Canis Major
    ("CMa", "bet_cma", "alf_cma"),
    ("CMa", "alf_cma", "del_cma"),
    ("CMa", "del_cma", "eps_cma"),
    // Aquila & Lyra
    ("Aql", "gam_aql", "alf_aql"),
    ("Aql", "alf_aql", "bet_aql"),
    ("Lyr", "alf_lyr", "bet_lyr"),
    ("Lyr", "bet_lyr", "gam_lyr"),
    ("Lyr", "gam_lyr", "alf_lyr"),
    // Ophiuchus, Serpens, Cetus (PARABOLA's own simple figures)
    ("Oph", "alf_oph", "kap_oph"),
    ("Oph", "kap_oph", "del_oph"),
    ("Oph", "del_oph", "zet_oph"),
    ("Oph", "zet_oph", "44_oph"),
    ("Oph", "44_oph", "nu_oph"),
    ("Oph", "nu_oph", "bet_oph"),
    ("Oph", "bet_oph", "alf_oph"),
    ("Oph", "bet_oph", "gam_oph"),
    ("Ser", "kap_ser", "gam_ser"),
    ("Ser", "gam_ser", "alf_ser"),
    ("Ser", "alf_ser", "eps_ser"),
    ("Cet", "iot_cet", "bet_cet"),
    ("Cet", "bet_cet", "tau_cet"),
    ("Cet", "bet_cet", "eta_cet"),
    ("Cet", "eta_cet", "the_cet"),
    ("Cet", "the_cet", "del_cet"),
    ("Cet", "del_cet", "alf_cet"),
];

/// Applies precomputed J2000->date transformation matrix to a star catalog vector.
fn rotate_j2000_star(
    ra_deg: f64,
    dec_deg: f64,
    precession_mat: Option<&laminar_one::sidereal::RotationMatrix3>,
) -> (f64, f64) {
    let Some(mat) = precession_mat else {
        return (ra_deg.rem_euclid(360.0), dec_deg);
    };
    let cart = laminar_one::sidereal::spherical_to_cartesian(laminar_one::sidereal::SphericalPosition {
        longitude: ra_deg.to_radians(),
        latitude: dec_deg.to_radians(),
        distance: 1.0,
    });
    let rotated = mat.mul_vec(cart);
    match laminar_one::sidereal::cartesian_to_spherical(rotated) {
        Ok(s) => (s.longitude.to_degrees().rem_euclid(360.0), s.latitude.to_degrees()),
        Err(_) => (ra_deg, dec_deg),
    }
}

/// Converts apparent `(RA, Dec)` to `(azimuth_deg 0=N/90=E/180=S/270=W, apparent_altitude_deg)`.
fn eq_to_az_alt(ra_deg: f64, dec_deg: f64, lat_deg: f64, lst_deg: f64) -> (f64, f64) {
    let h_rad = (lst_deg - ra_deg).to_radians();
    let dec_r = dec_deg.to_radians();
    let lat_r = lat_deg.to_radians();
    let (s_dec, c_dec) = dec_r.sin_cos();
    let (s_lat, c_lat) = lat_r.sin_cos();
    let (s_h, c_h) = h_rad.sin_cos();

    let sin_alt = (s_lat * s_dec + c_lat * c_dec * c_h).clamp(-1.0, 1.0);
    let alt_true = sin_alt.asin().to_degrees();
    let alt_app = if alt_true > -2.0 {
        unsafe { swe_refrac(alt_true, 1013.25, 15.0, 0) }
    } else {
        alt_true
    };

    let num = -c_dec * s_h;
    let den = s_dec * c_lat - c_dec * s_lat * c_h;
    let az = num.atan2(den).to_degrees().rem_euclid(360.0);
    (az, alt_app)
}

fn orbital_period_days(id: i32) -> f64 {
    match u32::try_from(id).ok() {
        Some(SE_MERCURY) => 87.97,
        Some(SE_VENUS) => 224.70,
        Some(SE_EARTH) => 365.256,
        Some(SE_MARS) => 686.98,
        Some(SE_JUPITER) => 4332.59,
        Some(SE_SATURN) => 10759.22,
        Some(SE_URANUS) => 30688.5,
        Some(SE_NEPTUNE) => 60195.0,
        Some(SE_PLUTO) => 90560.0,
        Some(SE_CHIRON) => 18400.0,
        Some(SE_PHOLUS) => 33600.0,
        Some(SE_CERES) => 1681.6,
        Some(SE_PALLAS) => 1686.0,
        Some(SE_JUNO) => 1593.0,
        Some(SE_VESTA) => 1325.0,
        _ => 0.0,
    }
}

fn supports_pheno(id: i32) -> bool {
    id != SE_SUN as i32
        && id != SE_EARTH as i32
        && id != SE_MEAN_NODE as i32
        && id != SE_TRUE_NODE as i32
        && id != SE_MEAN_APOG as i32
}

/// Computes the complete Night Sky Dome + Heliocentric 3D Solar System state for `jd_ut`.
pub fn compute_planetarium_frame(
    jd_ut: f64,
    lat: Option<f64>,
    lon: Option<f64>,
    hsys: &str,
    body_ids: &[i32],
) -> PlanetariumFrame {
    let has_observer = lat.is_some() && lon.is_some();
    let obs_lat = lat.unwrap_or(51.4779).clamp(-89.9, 89.9);
    let obs_lon = lon.unwrap_or(0.0);

    let gst_deg = compute_gst(jd_ut).to_degrees().rem_euclid(360.0);
    let lst_deg = (gst_deg + obs_lon).rem_euclid(360.0);

    let mut serr = [0 as c_char; 256];
    let true_obliquity_deg = crate::analysis::true_obliquity_deg(jd_ut);

    let iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    let eq_iflag = (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_EQUATORIAL) as i32;
    let helio_xyz_iflag = (SEFLG_SWIEPH | SEFLG_HELCTR | SEFLG_XYZ) as i32;
    let geo_xyz_iflag = (SEFLG_SWIEPH | SEFLG_XYZ) as i32;

    // Optional Houses if observer coordinates are known
    let hsys_char = hsys.trim().chars().next().unwrap_or('W');
    let (asc, mc, armc, vertex, cusps) = if has_observer {
        let mut c = [0.0f64; 13];
        let mut a = [0.0f64; 10];
        let mut cs = [0.0f64; 13];
        let mut as_ = [0.0f64; 10];
        let rc_h = unsafe {
            swe_houses_ex2(
                jd_ut,
                iflag,
                obs_lat,
                obs_lon,
                hsys_char as i32,
                c.as_mut_ptr(),
                a.as_mut_ptr(),
                cs.as_mut_ptr(),
                as_.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };
        if rc_h >= 0 {
            (
                Some(a[0].rem_euclid(360.0)),
                Some(a[1].rem_euclid(360.0)),
                Some(a[2].rem_euclid(360.0)),
                Some(a[3].rem_euclid(360.0)),
                c.to_vec(),
            )
        } else {
            (None, None, None, None, Vec::new())
        }
    } else {
        (None, None, None, None, Vec::new())
    };

    // Earth heliocentric vector for Solar System view & Moon offset
    let mut earth_xyz = [0.0f64; 6];
    let rc_earth = unsafe {
        swe_calc_ut(
            jd_ut,
            SE_EARTH as i32,
            helio_xyz_iflag,
            earth_xyz.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    let (ex, ey, ez) = if rc_earth >= 0 {
        (earth_xyz[0], earth_xyz[1], earth_xyz[2])
    } else {
        (1.0, 0.0, 0.0)
    };

    let raw_ids: Vec<i32> = if body_ids.is_empty() {
        let mut v = DEFAULT_BODY_IDS.to_vec();
        if !v.contains(&(SE_EARTH as i32)) {
            v.push(SE_EARTH as i32);
        }
        v
    } else {
        let mut v = body_ids.to_vec();
        if !v.contains(&(SE_EARTH as i32)) {
            v.push(SE_EARTH as i32);
        }
        v
    };

    let _swe_guard = ScopedStateGuard::reset_on_drop();
    if has_observer {
        unsafe {
            swe_set_topo(obs_lon, obs_lat, 0.0);
        }
    }

    let mut sun_alt = -15.0;
    let mut bodies = Vec::with_capacity(raw_ids.len());

    for &id in &raw_ids {
        let name = if id == SE_EARTH as i32 {
            "Earth".to_string()
        } else {
            body_name(id)
        };

        let mut ecl = [0.0f64; 6];
        let mut eq = [0.0f64; 6];
        let (ecl_lon, ecl_lat, dist_au, speed_lon, ra_deg, dec_deg, azimuth_deg, altitude_deg) =
            if id == SE_EARTH as i32 {
                // Heliocentric ecliptic longitude of Earth is Sun_geo + 180°.
                let mut sun_ecl = [0.0f64; 6];
                let _ = unsafe { swe_calc_ut(jd_ut, SE_SUN as i32, iflag, sun_ecl.as_mut_ptr(), serr.as_mut_ptr()) };
                let e_lon = (sun_ecl[0] + 180.0).rem_euclid(360.0);
                (e_lon, 0.0, sun_ecl[2], sun_ecl[3], 0.0, 0.0, 0.0, -90.0)
            } else {
                let topo_bit = if has_observer && id == SE_MOON as i32 {
                    SEFLG_TOPOCTR as i32
                } else {
                    0
                };
                let rc1 = unsafe { swe_calc_ut(jd_ut, id, iflag | topo_bit, ecl.as_mut_ptr(), serr.as_mut_ptr()) };
                if rc1 < 0 {
                    continue;
                }
                let rc2 = unsafe { swe_calc_ut(jd_ut, id, eq_iflag | topo_bit, eq.as_mut_ptr(), serr.as_mut_ptr()) };
                let (ra, dec) = if rc2 >= 0 {
                    (eq[0].rem_euclid(360.0), eq[1])
                } else {
                    (0.0, 0.0)
                };
                let (az, alt) = eq_to_az_alt(ra, dec, obs_lat, lst_deg);
                if id == SE_SUN as i32 {
                    sun_alt = alt;
                }
                (
                    ecl[0].rem_euclid(360.0),
                    ecl[1],
                    ecl[2],
                    ecl[3],
                    ra,
                    dec,
                    az,
                    alt,
                )
            };

        let (phase_fraction, visual_mag) = if supports_pheno(id) {
            let mut attr = [0.0f64; 20];
            let rc_p = unsafe {
                swe_pheno_ut(jd_ut, id, SEFLG_SWIEPH as i32, attr.as_mut_ptr(), serr.as_mut_ptr())
            };
            if rc_p >= 0 {
                (attr[1].clamp(0.0, 1.0), attr[4])
            } else {
                (1.0, 2.0)
            }
        } else if id == SE_SUN as i32 {
            (1.0, -26.7)
        } else {
            (1.0, 0.0)
        };

        // Heliocentric 3D Ecliptic Cartesian (AU)
        let mut h_xyz = [0.0f64; 6];
        let period = orbital_period_days(id);
        let (hx, hy, hz, has_helio_orbit) = if id == SE_SUN as i32 {
            (0.0, 0.0, 0.0, true)
        } else if id == SE_MOON as i32 {
            let rc_m = unsafe {
                swe_calc_ut(jd_ut, SE_MOON as i32, geo_xyz_iflag, h_xyz.as_mut_ptr(), serr.as_mut_ptr())
            };
            if rc_m >= 0 {
                (ex + h_xyz[0], ey + h_xyz[1], ez + h_xyz[2], false)
            } else {
                (ex, ey, ez, false)
            }
        } else if period > 0.0 {
            let rc_h = unsafe {
                swe_calc_ut(jd_ut, id, helio_xyz_iflag, h_xyz.as_mut_ptr(), serr.as_mut_ptr())
            };
            if rc_h >= 0 {
                (h_xyz[0], h_xyz[1], h_xyz[2], true)
            } else {
                (0.0, 0.0, 0.0, false)
            }
        } else {
            (0.0, 0.0, 0.0, false)
        };

        // Sample 3D orbit ellipse centered on `jd_ut`
        let mut orbit_xyz = Vec::new();
        if has_helio_orbit && period > 0.0 {
            let samples = 48usize;
            orbit_xyz.reserve(samples);
            for k in 0..samples {
                let frac = (k as f64) / (samples as f64);
                let t = jd_ut + (frac - 0.5) * period;
                let mut ox = [0.0f64; 6];
                let rc_o = unsafe {
                    swe_calc_ut(t, id, helio_xyz_iflag, ox.as_mut_ptr(), serr.as_mut_ptr())
                };
                if rc_o >= 0 {
                    orbit_xyz.push([ox[0], ox[1], ox[2]]);
                }
            }
        }

        let zp = ZodiacPosition::from_lon(ecl_lon);
        bodies.push(PlanetariumBody {
            id,
            name,
            ecl_lon,
            ecl_lat,
            dist_au,
            speed_lon,
            is_retrograde: speed_lon < 0.0,
            sign_index: zp.sign as u8,
            sign_name: format!("{:?}", zp.sign),
            ra_deg,
            dec_deg,
            azimuth_deg,
            altitude_deg,
            phase_fraction,
            visual_mag,
            helio_x_au: hx,
            helio_y_au: hy,
            helio_z_au: hz,
            has_helio_orbit,
            orbit_xyz,
        });
    }

    // Bright stars precessed (hoisted Vondrak 2011 matrix once per frame) & projected to local sky
    let star_prec_mat = if (jd_ut - 2451545.0).abs() >= 0.04 {
        let jd_tt = laminar_one::sidereal::JulianDate::from_f64(jd_ut).ut_to_tt();
        Some(laminar_one::sidereal::PrecessionModel::Vondrak2011.matrix_j2000_to_date_equatorial(jd_tt))
    } else {
        None
    };
    let stars: Vec<PlanetariumStar> = STARS
        .iter()
        .map(|s| {
            let (ra_deg, dec_deg) = rotate_j2000_star(s.ra_deg, s.dec_deg, star_prec_mat.as_ref());
            let (azimuth_deg, altitude_deg) = eq_to_az_alt(ra_deg, dec_deg, obs_lat, lst_deg);
            PlanetariumStar {
                id: s.id.to_string(),
                name: s.name.to_string(),
                constellation: s.con.to_string(),
                mag: s.mag,
                bv: s.bv,
                ra_deg,
                dec_deg,
                azimuth_deg,
                altitude_deg,
            }
        })
        .collect();

    let constellations: Vec<ConstellationSegment> = CONSTELLATION_LINES
        .iter()
        .map(|&(con, a_id, b_id)| ConstellationSegment {
            constellation: con.to_string(),
            a_id: a_id.to_string(),
            b_id: b_id.to_string(),
        })
        .collect();

    // Ecliptic centerline + ±8° Zodiacal Belt bounds sampled every 5°
    let eps_r = true_obliquity_deg.to_radians();
    let (s_eps, c_eps) = eps_r.sin_cos();
    let sample_ecliptic_curve = |ecl_lat_deg: f64| -> Vec<SkyCurvePoint> {
        let b_r = ecl_lat_deg.to_radians();
        let (s_b, c_b) = b_r.sin_cos();
        (0..72)
            .map(|k| {
                let ecl_lon = (k as f64) * 5.0;
                let l_r = ecl_lon.to_radians();
                let (s_l, c_l) = l_r.sin_cos();
                let ra_deg = (s_l * c_eps * c_b - s_eps * s_b)
                    .atan2(c_l * c_b)
                    .to_degrees()
                    .rem_euclid(360.0);
                let dec_deg = (s_b * c_eps + c_b * s_eps * s_l)
                    .clamp(-1.0, 1.0)
                    .asin()
                    .to_degrees();
                let (azimuth_deg, altitude_deg) = eq_to_az_alt(ra_deg, dec_deg, obs_lat, lst_deg);
                SkyCurvePoint {
                    ra_deg,
                    dec_deg,
                    azimuth_deg,
                    altitude_deg,
                    ecl_lon,
                }
            })
            .collect()
    };

    let ecliptic_points = sample_ecliptic_curve(0.0);
    let ecliptic_north_points = sample_ecliptic_curve(8.0);
    let ecliptic_south_points = sample_ecliptic_curve(-8.0);
    let horizon_scenery = compute_horizon_scenery(obs_lat, obs_lon, has_observer);

    PlanetariumFrame {
        jd_ut,
        has_observer,
        lat: obs_lat,
        lon: obs_lon,
        gst_deg,
        lst_deg,
        true_obliquity_deg,
        sun_altitude_deg: sun_alt,
        asc,
        mc,
        armc,
        vertex,
        ayanamsa_deg: crate::dasha::lahiri_ayanamsa_deg_for_jd(jd_ut),
        cusps,
        bodies,
        stars,
        constellations,
        ecliptic_points,
        ecliptic_north_points,
        ecliptic_south_points,
        horizon_scenery,
    }
}

struct ReliefZone {
    lat_min: f64,
    lat_max: f64,
    lon_min: f64,
    lon_max: f64,
    base_elev_m: i32,
    prominence_m: i32,
    ridge_az_deg: f32,
}

const RELIEF_ZONES: &[ReliefZone] = &[
    // Himalayas & Tibetan Plateau
    ReliefZone { lat_min: 26.0, lat_max: 37.5, lon_min: 72.0, lon_max: 102.0, base_elev_m: 3400, prominence_m: 3200, ridge_az_deg: 20.0 },
    // Hindu Kush / Karakoram / Pamirs
    ReliefZone { lat_min: 33.5, lat_max: 42.5, lon_min: 66.0, lon_max: 78.0, base_elev_m: 2600, prominence_m: 2800, ridge_az_deg: 45.0 },
    // European Alps & Dolomites
    ReliefZone { lat_min: 44.0, lat_max: 48.0, lon_min: 5.5, lon_max: 16.5, base_elev_m: 1250, prominence_m: 2100, ridge_az_deg: 165.0 },
    // Pyrenees
    ReliefZone { lat_min: 42.0, lat_max: 43.3, lon_min: -1.8, lon_max: 3.2, base_elev_m: 1100, prominence_m: 1600, ridge_az_deg: 180.0 },
    // Caucasus
    ReliefZone { lat_min: 41.0, lat_max: 44.2, lon_min: 39.5, lon_max: 49.0, base_elev_m: 1700, prominence_m: 2400, ridge_az_deg: 35.0 },
    // Scottish Highlands
    ReliefZone { lat_min: 56.2, lat_max: 58.6, lon_min: -6.5, lon_max: -3.2, base_elev_m: 450, prominence_m: 850, ridge_az_deg: 300.0 },
    // Scandinavian Mountains
    ReliefZone { lat_min: 60.0, lat_max: 69.5, lon_min: 5.0, lon_max: 18.5, base_elev_m: 780, prominence_m: 1150, ridge_az_deg: 95.0 },
    // Andes (North / Ecuador / Colombia)
    ReliefZone { lat_min: -6.0, lat_max: 10.5, lon_min: -79.5, lon_max: -72.0, base_elev_m: 2550, prominence_m: 2200, ridge_az_deg: 110.0 },
    // Andes (Central / Peru / Bolivia)
    ReliefZone { lat_min: -24.0, lat_max: -6.0, lon_min: -77.5, lon_max: -64.0, base_elev_m: 3300, prominence_m: 2600, ridge_az_deg: 75.0 },
    // Andes (Southern / Chile / Patagonia)
    ReliefZone { lat_min: -53.0, lat_max: -24.0, lon_min: -73.8, lon_max: -67.5, base_elev_m: 1800, prominence_m: 2500, ridge_az_deg: 90.0 },
    // Rocky Mountains & Front Range (incl. Denver/Boulder/Banff)
    ReliefZone { lat_min: 34.5, lat_max: 53.5, lon_min: -118.0, lon_max: -104.5, base_elev_m: 1720, prominence_m: 1950, ridge_az_deg: 270.0 },
    // Cascades
    ReliefZone { lat_min: 41.5, lat_max: 49.5, lon_min: -123.0, lon_max: -120.5, base_elev_m: 980, prominence_m: 1900, ridge_az_deg: 90.0 },
    // Sierra Nevada
    ReliefZone { lat_min: 35.5, lat_max: 40.5, lon_min: -121.0, lon_max: -118.0, base_elev_m: 1650, prominence_m: 2050, ridge_az_deg: 85.0 },
    // Mexican Highlands / Volcanic Belt
    ReliefZone { lat_min: 17.5, lat_max: 24.5, lon_min: -104.0, lon_max: -96.5, base_elev_m: 2150, prominence_m: 1650, ridge_az_deg: 135.0 },
    // Appalachians / Blue Ridge
    ReliefZone { lat_min: 34.5, lat_max: 44.5, lon_min: -84.0, lon_max: -71.5, base_elev_m: 420, prominence_m: 580, ridge_az_deg: 295.0 },
    // Atlas Mountains
    ReliefZone { lat_min: 30.0, lat_max: 35.5, lon_min: -9.5, lon_max: 4.5, base_elev_m: 1350, prominence_m: 1700, ridge_az_deg: 150.0 },
    // Ethiopian Highlands & East African Rift
    ReliefZone { lat_min: -4.0, lat_max: 14.0, lon_min: 34.0, lon_max: 42.0, base_elev_m: 1950, prominence_m: 1500, ridge_az_deg: 115.0 },
    // Japanese Alps
    ReliefZone { lat_min: 34.8, lat_max: 37.5, lon_min: 136.8, lon_max: 139.2, base_elev_m: 1100, prominence_m: 1700, ridge_az_deg: 280.0 },
    // Zagros / Iranian Plateau
    ReliefZone { lat_min: 28.0, lat_max: 37.5, lon_min: 44.5, lon_max: 58.0, base_elev_m: 1480, prominence_m: 1550, ridge_az_deg: 45.0 },
    // Southern Alps (NZ)
    ReliefZone { lat_min: -45.8, lat_max: -42.0, lon_min: 167.5, lon_max: 172.0, base_elev_m: 1100, prominence_m: 1850, ridge_az_deg: 305.0 },
];

fn haversine_km(lat1: f64, lon1: f64, lat2: f64, lon2: f64) -> f64 {
    const R_KM: f64 = 6371.0;
    let p1 = lat1.to_radians();
    let p2 = lat2.to_radians();
    let dp = (lat2 - lat1).to_radians();
    let dl = (lon2 - lon1).to_radians();
    let a = (dp * 0.5).sin().powi(2) + p1.cos() * p2.cos() * (dl * 0.5).sin().powi(2);
    2.0 * R_KM * a.sqrt().clamp(0.0, 1.0).asin()
}

fn estimate_topography(lat: f64, lon: f64) -> (i32, i32, f32) {
    let mut best_base = 85.0_f64;
    let mut best_prom = 60.0_f64;
    let mut best_az = 270.0_f32;
    let mut best_score = 0.0_f64;

    for z in RELIEF_ZONES {
        let d_lat = if lat < z.lat_min {
            z.lat_min - lat
        } else if lat > z.lat_max {
            lat - z.lat_max
        } else {
            0.0
        };
        let d_lon = if lon < z.lon_min {
            z.lon_min - lon
        } else if lon > z.lon_max {
            lon - z.lon_max
        } else {
            0.0
        };
        let deg_dist = (d_lat * d_lat + d_lon * d_lon).sqrt();
        // Smooth influence tapering off over ~2.2 degrees outside belt
        let weight = if deg_dist == 0.0 {
            1.0
        } else if deg_dist < 2.2 {
            1.0 - (deg_dist / 2.2)
        } else {
            continue;
        };
        let score = (z.base_elev_m as f64 + z.prominence_m as f64) * weight;
        if score > best_score {
            best_score = score;
            best_base = z.base_elev_m as f64 * weight;
            best_prom = z.prominence_m as f64 * weight;
            best_az = z.ridge_az_deg;
        }
    }

    (
        best_base.round() as i32,
        best_prom.round() as i32,
        best_az,
    )
}

fn deterministic_hash(seed: u64) -> f64 {
    let mut x = seed.wrapping_mul(0x9E37_79B9_7F4A_7C15);
    x ^= x >> 30;
    x = x.wrapping_mul(0xBF58_476D_1CE4_E5B9);
    x ^= x >> 27;
    x = x.wrapping_mul(0x94D0_49BB_1331_11EB);
    x ^= x >> 31;
    (x & 0xFFFF_FFFF) as f64 / (u32::MAX as f64)
}

pub fn compute_horizon_scenery(lat: f64, lon: f64, has_observer: bool) -> HorizonSceneryProfile {
    if !has_observer {
        return HorizonSceneryProfile {
            archetype: "countryside_woodland".to_string(),
            archetype_label: "Geocentric Reference Horizon".to_string(),
            nearest_city_name: "Geocentric Origin".to_string(),
            nearest_city_admin1: String::new(),
            nearest_city_country: String::new(),
            distance_km: 0.0,
            population: 0,
            estimated_elevation_m: 0,
            relief_prominence_m: 0,
            dominant_ridge_az_deg: 180.0,
            silhouette_alt_deg: vec![0.0; 144],
        };
    }

    let db = &crate::location::LOCATIONS_DB;
    let cos_lat = lat.to_radians().cos().abs().max(0.15);
    let mut best_idx = 0usize;
    let mut best_approx = f64::INFINITY;
    for i in 0..db.count {
        let dlat = (db.lat[i] as f64) - lat;
        let mut dlon = (db.lon[i] as f64) - lon;
        if dlon > 180.0 {
            dlon -= 360.0;
        } else if dlon < -180.0 {
            dlon += 360.0;
        }
        let d2 = dlat * dlat + (dlon * cos_lat) * (dlon * cos_lat);
        if d2 < best_approx {
            best_approx = d2;
            best_idx = i;
        }
    }

    let city_lat = db.lat[best_idx] as f64;
    let city_lon = db.lon[best_idx] as f64;
    let distance_km = haversine_km(lat, lon, city_lat, city_lon);
    let population = db.pop[best_idx];
    let (estimated_elevation_m, relief_prominence_m, dominant_ridge_az_deg) =
        estimate_topography(lat, lon);

    let (archetype, archetype_label) =
        if distance_km > 130.0 {
            ("oceanic_coast", "Open Ocean & Distant Coast")
        } else if (estimated_elevation_m >= 850 || relief_prominence_m >= 950)
            && population >= 250_000
            && distance_km <= 45.0
        {
            ("alpine_metropolis", "High-Elevation City Skyline & Alpine Peaks")
        } else if population >= 650_000 && distance_km <= 42.0 {
            ("metropolis_skyline", "Metropolitan City Skyline")
        } else if estimated_elevation_m >= 800 || relief_prominence_m >= 900 {
            ("high_mountain_countryside", "High Mountain Countryside")
        } else if population >= 30_000 && distance_km <= 35.0 {
            ("town_and_hills", "Township & Rolling Hills")
        } else {
            ("countryside_woodland", "Pastoral Countryside & Woodland")
        };

    // Bearing toward nearest city centers skyline towers realistically on one horizon sector
    let y = (city_lon - lon).to_radians().sin() * city_lat.to_radians().cos();
    let x = lat.to_radians().cos() * city_lat.to_radians().sin()
        - lat.to_radians().sin()
            * city_lat.to_radians().cos()
            * (city_lon - lon).to_radians().cos();
    let city_bearing_deg = y.atan2(x).to_degrees().rem_euclid(360.0) as f32;
    let skyline_focus_az = if distance_km < 12.0 {
        180.0
    } else {
        city_bearing_deg
    };

    let seed_base = ((lat + 90.0) * 10_000.0).round() as u64 * 1_000_003
        + ((lon + 180.0) * 10_000.0).round() as u64;
    let ridge_scale = (relief_prominence_m as f32 / 2400.0).clamp(0.25, 1.35);
    let pop_scale = ((population.max(10_000) as f32).log10() - 4.0).clamp(0.15, 2.5);

    let mut silhouette_alt_deg = Vec::with_capacity(144);
    for k in 0..144usize {
        let az = (k as f32) * 2.5;
        let az_r = az.to_radians();
        let h1 = deterministic_hash(seed_base ^ (k as u64).wrapping_mul(0x517CC1B727220A95)) as f32;
        let ridge_cos = 0.5 + 0.5 * ((az - dominant_ridge_az_deg).to_radians()).cos();
        let city_cos = 0.4 + 0.6 * ((az - skyline_focus_az).to_radians()).cos();

        let alt = match archetype {
            "metropolis_skyline" => {
                let block = if k % 3 == 0 {
                    2.6
                } else if k % 5 == 0 {
                    4.1
                } else {
                    1.1
                };
                let tower = if k % 11 == 0 { 1.9 + h1 * 1.6 } else { h1 * 1.1 };
                (0.7 + (block + tower) * city_cos * (0.55 + 0.25 * pop_scale)).clamp(0.6, 7.8)
            }
            "alpine_metropolis" => {
                let mountain = 2.0
                    + (3.8 * ridge_cos * ridge_scale)
                    + 1.6 * (3.0 * az_r).sin().abs()
                    + h1 * 1.4;
                let tower = if k % 7 == 0 { 1.6 + h1 * 1.3 } else { 0.4 };
                mountain.max(0.8 + tower * city_cos * 1.2).clamp(1.0, 10.8)
            }
            "high_mountain_countryside" => {
                let ridge = 1.6
                    + 5.4 * ridge_cos * ridge_scale
                    + 2.2 * (4.0 * az_r + 0.7).sin().abs() * ridge_scale
                    + 1.1 * (9.0 * az_r).cos().abs()
                    + h1 * 1.3;
                ridge.clamp(1.4, 12.0)
            }
            "town_and_hills" => {
                let hill = 0.8 + 1.5 * ridge_cos + 0.65 * (3.0 * az_r).sin().abs();
                let roof = if k % 9 == 0 { 1.1 * city_cos } else { 0.25 * h1 };
                (hill + roof).clamp(0.5, 4.6)
            }
            "oceanic_coast" => {
                let distant_cape = if (az - skyline_focus_az).abs() < 28.0 {
                    0.9 * (1.0 - ((az - skyline_focus_az).abs() / 28.0)) + 0.3 * h1
                } else {
                    0.06 + 0.08 * h1
                };
                distant_cape.clamp(0.05, 1.8)
            }
            _ => {
                // countryside_woodland: gentle hills + uneven treetop silhouette
                let hill = 0.7 + 1.3 * ridge_cos + 0.55 * (2.0 * az_r + 0.4).sin().abs();
                let canopy = 0.35 + h1 * 1.25;
                (hill + canopy).clamp(0.5, 3.8)
            }
        };
        silhouette_alt_deg.push((alt * 100.0).round() / 100.0);
    }

    HorizonSceneryProfile {
        archetype: archetype.to_string(),
        archetype_label: archetype_label.to_string(),
        nearest_city_name: db.name(best_idx).to_string(),
        nearest_city_admin1: db.admin1(best_idx).to_string(),
        nearest_city_country: db.country(best_idx).to_string(),
        distance_km: (distance_km * 10.0).round() / 10.0,
        population,
        estimated_elevation_m,
        relief_prominence_m,
        dominant_ridge_az_deg,
        silhouette_alt_deg,
    }
}

struct BodyFactRow(
    &'static [&'static str], &'static str, &'static str, &'static str, &'static str,
    &'static [&'static str], &'static [&'static str], &'static str, &'static str,
);

const BODY_FACTS: &[BodyFactRow] = &[
    BodyFactRow(&["sun"], "Sun", "☉", "Luminary", "G2V Main-Sequence Star • Solar System Barycentric Anchor", &[
        "Radius: 696,340 km (109× Earth); accounts for 99.86% of Solar System mass.",
        "Mean distance: 1.000 AU (8 min 19 s light travel time); apparent mag −26.7.",
    ], &[
        "Signifies vitality, central purpose, sovereign consciousness, and sect ruler of diurnal charts.",
        "Ruler of Leo; exalted in Aries; ~1° daily apparent motion along the ecliptic.",
    ], "Never view through unfiltered optics; track altitude relative to twilight arcs.", "kb://planetarium/bodies/sun"),
    BodyFactRow(&["moon"], "Moon", "☽", "Luminary", "Earth's Natural Satellite • Fastest Classical Body (~13.2°/day)", &[
        "Mean distance: 384,400 km (0.00257 AU); orbit inclined 5.14° to the ecliptic.",
        "Synodic cycle: 29.53 days across 8 lunar octants; drives solar & lunar eclipses.",
    ], &[
        "Signifies somatic rhythm, memory, instinct, tides of daily life, and nocturnal sect authority.",
        "Ruler of Cancer; exalted in Taurus; marks timing triggers when Void of Course or phasing.",
    ], "Along the terminator, craters and mare shadows sharpen at First & Last Quarter.", "kb://planetarium/bodies/moon"),
    BodyFactRow(&["mercury"], "Mercury", "☿", "Inner Planet", "Innermost Rocky World • 88-Day Heliocentric Orbit", &[
        "Semi-major axis: 0.387 AU; maximum elongation 18°–28° from the Sun.",
        "Undergoes retrograde loops ~3× per year during inferior conjunctions.",
    ], &[
        "Signifies articulation, perception, exchange, calculation, and crossroads messaging.",
        "Ruler of Gemini and Virgo; exalted in Virgo.",
    ], "Look low near the eastern dawn or western dusk horizon within 28° of the Sun.", "kb://planetarium/bodies/mercury"),
    BodyFactRow(&["venus"], "Venus", "♀", "Inner Planet", "Brightest Planet in Earth's Sky • Full Phase Cycle Like the Moon", &[
        "Orbit: 0.723 AU (224.7 days); maximum elongation ~47°; peaks near −4.7 mag.",
        "Exhibits dramatic crescent-to-gibbous telescopic phases as it approaches Earth.",
    ], &[
        "Signifies harmony, desire, aesthetic value, diplomacy, and cohesive attraction.",
        "Ruler of Taurus and Libra; exalted in Pisces; Morning Star vs Evening Star synodic phases.",
    ], "Often visible even in civil twilight as a dazzling silver beacon above the horizon.", "kb://planetarium/bodies/venus"),
    BodyFactRow(&["mars"], "Mars", "♂", "Terrestrial Planet", "Iron-Oxide Red Planet • 687-Day Orbit & ~26-Month Synodic Return", &[
        "Semi-major axis: 1.524 AU; high eccentricity shifts opposition brightness from −1.2 to −2.9.",
        "Orbital period: 687 days; retrogrades ~72 days centered near solar opposition.",
    ], &[
        "Signifies drive, incisive courage, severance, heat, and directed assertion.",
        "Ruler of Aries and Scorpio; exalted in Capricorn; Greater Malefic of the nocturnal sect.",
    ], "Distinctive warm copper-orange hue stands out against zodiacal backdrop stars.", "kb://planetarium/bodies/mars"),
    BodyFactRow(&["jupiter"], "Jupiter", "♃", "Gas Giant", "Largest Planet in the Solar System • 11.86-Year Sidereal Cycle", &[
        "Equatorial radius: 71,492 km (11.2× Earth); semi-major axis 5.204 AU; orbital period 11.862 years.",
        "Second-brightest planet (up to −2.94 mag) with 4 Galilean moons (Io, Europa, Ganymede, Callisto) visible in binoculars.",
        "Spends roughly one zodiac sign per year and forms the 19.86-year Great Conjunction cycle with Saturn.",
    ], &[
        "Signifies expansion, abundance, ethical order, pedagogy, long-range synthesis, and fortune.",
        "Domicile ruler of Sagittarius and Pisces; exalted in Cancer; Greater Benefic of the diurnal sect; ~11.86-year Jupiter Return.",
    ], "Spot its steady golden-white beacon; ordinary 10×50 binoculars reveal the Galilean moons aligned in its equatorial plane.", "kb://planetarium/bodies/jupiter"),
    BodyFactRow(&["saturn"], "Saturn", "♄", "Ringed Gas Giant", "29.46-Year Ringed Chronokrator • Guardian of Limits & Structure", &[
        "Semi-major axis: 9.58 AU; orbital period 29.457 Julian years (~10,759 days).",
        "Extensive water-ice ring system spans >270,000 km across while averaging only meters thick.",
    ], &[
        "Signifies structure, time, responsibility, endurance, boundaries, and somatic maturation.",
        "Ruler of Capricorn and Aquarius; exalted in Libra; marks the ~29.5-year Saturn Return.",
    ], "Warm cream-gold steady light; even a small 25× telescope resolves Titan and the rings.", "kb://transits/saturn-return"),
    BodyFactRow(&["uranus"], "Uranus", "♅", "Ice Giant", "84.0-Year Axial-Tilted Ice Giant • Threshold of Opposition Midlife", &[
        "Semi-major axis: 19.19 AU; orbits once every 84.02 years tilted 97.8° on its side.",
        "Mean visual magnitude ~+5.7, sitting right near the dark-sky naked-eye threshold.",
    ], &[
        "Signifies sudden awakening, paradigm rupture, invention, eccentricity, and liberation.",
        "Governs the ~42-year Uranus Opposition & ~84-year Uranian Return.",
    ], "Appears as a pale cyan pinprick in binoculars once pinned along the ecliptic belt.", "kb://transits/uranus-opposition"),
    BodyFactRow(&["neptune"], "Neptune", "♆", "Ice Giant", "Outermost Major Planet • 164.8-Year Cycle at 30.1 AU", &[
        "Semi-major axis: 30.07 AU; completes one Solar orbit every 164.8 Julian years.",
        "Visual magnitude +7.8 (binocular/telescopic object with deep methane-blue color).",
    ], &["Signifies dissolution of boundaries, oceanic imagination, mysticism, longing, and collective resonance."], "Requires binoculars or small scope and star-chart comparison along its ecliptic degree.", "kb://planetarium/bodies/neptune"),
    BodyFactRow(&["pluto"], "Pluto", "♇", "Kuiper Belt Dwarf Planet", "247.9-Year Eccentric Orbit • Deep Transformation & Generational Epoch", &[
        "Eccentric orbit (e = 0.249) swings from 29.7 to 49.3 AU with 17.1° inclination to the ecliptic.",
        "Requires ~14+ mag amateur aperture visually; tracked accurately via DE441 barycentric ephemeris.",
    ], &["Signifies tectonic depth, power metamorphosis, purification, and slow generational inflection points."], "Often lies off the strict 0° ecliptic centerline due to its 17° orbital inclination.", "kb://cycles/saturn-pluto"),
    BodyFactRow(&["chiron"], "Chiron", "⚷", "Centaur Minor Planet", "50.4-Year Centaur Bridge Between Saturn & Uranus", &[
        "Crosses Saturn's orbit and approaches Uranus (8.5–18.9 AU) every 50.4 years.",
        "First recognized Centaur showing both cometary coma activity and minor-planet orbit.",
    ], &["Signifies the wounded healer, mentorship through integration, and the ~50-year Chiron Return."], "Faint telescopic object (+15 to +18 mag) computed from DE441/astorb elements.", "kb://transits/chiron-return"),
    BodyFactRow(&["sirius", "sirius (cma)"], "Sirius", "★", "Fixed Star", "Brightest Star in Earth's Night Sky (α Canis Majoris • −1.46 mag)", &[
        "Distance: 8.6 light-years; A1V star in binary orbit with white dwarf Sirius B.",
        "Ecliptic projection lies near mid-Cancer (~14° Cancer); follows Orion's Belt southeast.",
    ], &["Traditional star of brilliance, renown, guardianship, and the heliacal Sothic renewal."], "Trace the 3 stars of Orion's Belt downward toward the southeastern sky to pinpoint Sirius.", "kb://planetarium/stars/alf_cma"),
];

pub fn get_planetarium_body_facts(target_name: &str) -> Option<PlanetariumBodyFacts> {
    let trimmed = target_name.trim();
    let key = trimmed.to_ascii_lowercase();
    if let Some(r) = BODY_FACTS.iter().find(|e| e.0.contains(&key.as_str())) {
        let strs = |xs: &[&str]| xs.iter().map(|s| (*s).to_string()).collect();
        return Some(PlanetariumBodyFacts {
            name: r.1.to_string(),
            symbol: r.2.to_string(),
            category: r.3.to_string(),
            headline: r.4.to_string(),
            astronomy_facts: strs(r.5),
            astrology_facts: strs(r.6),
            observation_tip: r.7.to_string(),
            kb_slug: r.8.to_string(),
        });
    }
    let st = STARS.iter().find(|s| {
        s.name.eq_ignore_ascii_case(trimmed) || s.id.eq_ignore_ascii_case(trimmed)
    })?;
    Some(PlanetariumBodyFacts {
        name: st.name.to_string(),
        symbol: "✦".to_string(),
        category: format!("Fixed Star ({})", st.con),
        headline: format!("{} • Constellation {} • Magnitude {:.2}", st.name, st.con, st.mag),
        astronomy_facts: vec![
            format!("J2000 Coordinates: RA {:.2}°, Dec {:.2}°; B-V Color Index {:.2}.", st.ra_deg, st.dec_deg, st.bv),
            format!("Visual brightness {:.2} mag precessed in PARABOLA from J2000 to chart epoch.", st.mag),
        ],
        astrology_facts: vec![
            format!("Constellation marker in {} used for horizon paran & fixed-star visual context.", st.con),
        ],
        observation_tip: "Compare altitude against the zodiacal belt & constellation stick lines in Night Sky mode.".to_string(),
        kb_slug: format!("kb://planetarium/stars/{}", st.id),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashSet;

    #[test]
    fn constellation_star_ids_are_all_valid() {
        let ids: HashSet<&'static str> = STARS.iter().map(|s| s.id).collect();
        for &(con, a, b) in CONSTELLATION_LINES {
            assert!(ids.contains(a), "Missing star {a} in {con}");
            assert!(ids.contains(b), "Missing star {b} in {con}");
        }
    }

    #[test]
    fn planetarium_frame_populates_sky_and_helio_orbits() {
        let frame = compute_planetarium_frame(2451545.0, Some(38.84622), Some(-77.30637), "W", &[]);
        assert!(frame.has_observer);
        assert!(frame.asc.is_some());
        assert!(frame.vertex.is_some());
        assert!((frame.ayanamsa_deg - 23.85).abs() < 0.1);
        assert_eq!(frame.ecliptic_points.len(), 72);
        assert_eq!(frame.ecliptic_north_points.len(), 72);
        assert_eq!(frame.ecliptic_south_points.len(), 72);
        assert_eq!(frame.horizon_scenery.silhouette_alt_deg.len(), 144);
        assert!(frame.stars.len() > 80);

        let earth = frame.bodies.iter().find(|b| b.name == "Earth").expect("Earth present");
        let r_earth = (earth.helio_x_au.powi(2) + earth.helio_y_au.powi(2) + earth.helio_z_au.powi(2)).sqrt();
        assert!((r_earth - 0.983).abs() < 0.05, "J2000 perihelion r_earth={r_earth}");
        assert_eq!(earth.orbit_xyz.len(), 48);

        let venus = frame.bodies.iter().find(|b| b.name == "Venus").expect("Venus present");
        assert!(venus.phase_fraction > 0.0 && venus.phase_fraction <= 1.0);
        assert_eq!(venus.orbit_xyz.len(), 48);
    }

    #[test]
    fn horizon_scenery_varies_by_city_population_and_elevation() {
        // Manhattan, New York -> dense metropolis skyline
        let nyc = compute_horizon_scenery(40.7128, -74.0060, true);
        assert_eq!(nyc.archetype, "metropolis_skyline");
        assert!(nyc.population >= 650_000);
        assert_eq!(nyc.silhouette_alt_deg.len(), 144);

        // Denver -> alpine_metropolis (high elevation + major city)
        let denver = compute_horizon_scenery(39.7392, -104.9903, true);
        assert_eq!(denver.archetype, "alpine_metropolis");
        assert!(denver.estimated_elevation_m >= 850);

        // Rural Swiss Alps -> high_mountain_countryside
        let zermatt = compute_horizon_scenery(46.0207, 7.7491, true);
        assert_eq!(zermatt.archetype, "high_mountain_countryside");
        assert!(zermatt.relief_prominence_m >= 950);

        // Jupiter facts lookup for AR tooltip
        let jup = get_planetarium_body_facts("Jupiter").expect("Jupiter facts present");
        assert_eq!(jup.symbol, "♃");
        assert!(jup.astronomy_facts.iter().any(|f| f.contains("11.862 years")));
    }

    #[test]
    fn precess_j2000_to_j2050_increases_ra_at_equinox() {
        let jd_tt = laminar_one::sidereal::JulianDate::from_f64(2451545.0 + 18262.5).ut_to_tt();
        let mat = laminar_one::sidereal::PrecessionModel::Vondrak2011.matrix_j2000_to_date_equatorial(jd_tt);
        let p = mat.mul_vec(laminar_one::sidereal::CartesianPosition { x: 1.0, y: 0.0, z: 0.0 });
        let ra = p.y.atan2(p.x).to_degrees().rem_euclid(360.0);
        let dec = p.z.clamp(-1.0, 1.0).asin().to_degrees();
        assert!(ra > 0.5 && ra < 0.8, "Expected +0.64 deg RA precession at J2050, got {ra}");
        assert!(dec > 0.2 && dec < 0.35, "Expected +0.28 deg Dec precession at J2050, got {dec}");
    }
}
