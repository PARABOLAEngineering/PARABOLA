//! The 28 lunar mansions (manazil al-qamar): names, marker stars, boundaries, and the
//! researched lore in `assets/knowledge/kb_mansions.json` (keyed `kb://mansions/<1-28>`,
//! plus the guide articles).
//!
//! Two divisions: 28 equal parts of the zodiac from 0° Aries, or one mansion from each
//! marker star to the next. The markers follow al-Biruni's descriptions; historical lists
//! differ by a few degrees.

use crate::star_lore::StarAmbiguity;
use laminar_one::sidereal::models::{DEG_TO_RAD, JD_J2000, JulianDate};
use laminar_one::sidereal::nutation::NutationModel;
use laminar_one::sidereal::precession::PrecessionModel;
use laminar_one::sidereal::stellar::{StellarAnchor, StellarCatalogEntry};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::sync::OnceLock;

pub const MANSION_SPAN_DEG: f64 = 360.0 / 28.0;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MansionMeta {
    /// 1–28.
    pub number: usize,
    pub name: &'static str,
    pub arabic: &'static str,
    pub meaning: &'static str,
    /// Catalogue-style id (`gam_ari`) of the star the star-based mansion begins at.
    pub star_id: &'static str,
    pub star: &'static str,
    #[serde(skip)]
    ra_deg: f64,
    #[serde(skip)]
    dec_deg: f64,
}

#[allow(clippy::too_many_arguments)]
const fn m(
    number: usize, name: &'static str, arabic: &'static str, meaning: &'static str,
    star_id: &'static str, star: &'static str, ra_deg: f64, dec_deg: f64,
) -> MansionMeta {
    MansionMeta { number, name, arabic, meaning, star_id, star, ra_deg, dec_deg }
}

/// J2000 places, checked against the Yale Bright Star Catalogue.
// shortcut: proper motion is left out (under 0.3° in 2,000 years for these stars); add it if boundaries ever need arcminutes.
pub const MANSIONS: [MansionMeta; 28] = [
    m(1, "Al-Sharatain", "الشرطين", "the two signs", "gam_ari", "Mesarthim (γ Arietis)", 28.382, 19.294),
    m(2, "Al-Butain", "البطين", "the little belly", "del_ari", "Botein (δ Arietis)", 47.907, 19.727),
    m(3, "Al-Thurayya", "الثريا", "the Pleiades", "eta_tau", "Alcyone (η Tauri)", 56.871, 24.105),
    m(4, "Al-Dabaran", "الدبران", "the follower", "alf_tau", "Aldebaran (α Tauri)", 68.980, 16.509),
    m(5, "Al-Haqa", "الهقعة", "the white spot", "lam_ori", "Meissa (λ Orionis)", 83.784, 9.934),
    m(6, "Al-Hana", "الهنعة", "the brand", "gam_gem", "Alhena (γ Geminorum)", 99.428, 16.399),
    m(7, "Al-Dhira", "الذراع", "the forearm", "alf_gem", "Castor (α Geminorum)", 113.649, 31.888),
    m(8, "Al-Nathrah", "النثرة", "the gap, or the lion's nose", "gam_cnc", "Asellus Borealis (γ Cancri)", 130.821, 21.469),
    m(9, "Al-Tarf", "الطرف", "the glance, or the lion's eyes", "lam_leo", "Alterf (λ Leonis)", 142.930, 22.968),
    m(10, "Al-Jabhah", "الجبهة", "the lion's forehead", "alf_leo", "Regulus (α Leonis)", 152.093, 11.967),
    m(11, "Al-Zubrah", "الزبرة", "the lion's mane", "del_leo", "Zosma (δ Leonis)", 168.527, 20.524),
    m(12, "Al-Sarfah", "الصرفة", "the changer of the weather", "bet_leo", "Denebola (β Leonis)", 177.265, 14.572),
    m(13, "Al-Awwa", "العواء", "the barker", "bet_vir", "Zavijava (β Virginis)", 177.674, 1.765),
    m(14, "Al-Simak", "السماك", "the unarmed one", "alf_vir", "Spica (α Virginis)", 201.298, -11.161),
    m(15, "Al-Ghafr", "الغفر", "the covering", "iot_vir", "Syrma (ι Virginis)", 214.004, -6.001),
    m(16, "Al-Zubana", "الزبانى", "the scorpion's claws", "alf_lib", "Zubenelgenubi (α Librae)", 222.720, -16.042),
    m(17, "Al-Iklil", "الإكليل", "the crown", "del_sco", "Dschubba (δ Scorpii)", 240.083, -22.622),
    m(18, "Al-Qalb", "القلب", "the scorpion's heart", "alf_sco", "Antares (α Scorpii)", 247.352, -26.432),
    m(19, "Al-Shaulah", "الشولة", "the sting", "lam_sco", "Shaula (λ Scorpii)", 263.402, -37.104),
    m(20, "Al-Naaim", "النعائم", "the ostriches", "gam_sgr", "Alnasl (γ Sagittarii)", 271.452, -30.424),
    m(21, "Al-Baldah", "البلدة", "the empty place", "pi_sgr", "Albaldah (π Sagittarii)", 287.441, -21.024),
    m(22, "Sa'd al-Dhabih", "سعد الذابح", "the fortune of the sacrificer", "bet_cap", "Dabih (β Capricorni)", 305.253, -14.781),
    m(23, "Sa'd Bula", "سعد بلع", "the fortune of the swallower", "eps_aqr", "Albali (ε Aquarii)", 311.919, -9.496),
    m(24, "Sa'd al-Su'ud", "سعد السعود", "the luckiest of the lucky", "bet_aqr", "Sadalsuud (β Aquarii)", 322.890, -5.571),
    m(25, "Sa'd al-Akhbiyah", "سعد الأخبية", "the fortune of the tents", "gam_aqr", "Sadachbia (γ Aquarii)", 335.414, -1.387),
    m(26, "Al-Fargh al-Awwal", "الفرغ الأول", "the first spout", "alf_peg", "Markab (α Pegasi)", 346.190, 15.205),
    m(27, "Al-Fargh al-Thani", "الفرغ الثاني", "the second spout", "gam_peg", "Algenib (γ Pegasi)", 3.309, 15.184),
    m(28, "Batn al-Hut", "بطن الحوت", "the belly of the fish", "bet_and", "Mirach (β Andromedae)", 17.433, 35.620),
];

/// Tropical longitude of each marker star at `jd_ut`, mansion 1 first: where the
/// star-based mansions begin.
pub fn star_mansion_starts(jd_ut: f64) -> Result<Vec<f64>, String> {
    let jd_tt = JulianDate::from_f64(jd_ut).ut_to_tt();
    MANSIONS
        .iter()
        .map(|d| {
            StellarAnchor::Custom(StellarCatalogEntry {
                key: d.star_id.to_string(),
                common_name: d.star.to_string(),
                bayer_designation: String::new(),
                swe_lookup_key: None,
                ra_j2000_rad: d.ra_deg * DEG_TO_RAD,
                dec_j2000_rad: d.dec_deg * DEG_TO_RAD,
                pm_ra_cosdec_mas_yr: 0.0,
                pm_dec_mas_yr: 0.0,
                parallax_mas: 0.0,
                radial_velocity_km_s: 0.0,
                epoch: JulianDate::new(JD_J2000, 0.0),
                source: "Yale Bright Star Catalogue".to_string(),
            })
            .ecliptic_position_at(jd_tt, &PrecessionModel::Vondrak2011, NutationModel::Iau2000B)
            .map(|p| p.longitude.to_degrees().rem_euclid(360.0))
            .map_err(|e| e.to_string())
        })
        .collect()
}

/// A talisman the old books give for a mansion.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct MansionTalisman {
    pub purpose: String,
    pub image: String,
    pub material: String,
    pub incense: String,
    pub spirit: String,
    pub source: String,
}

/// One entry of `kb_mansions.json`: a mansion, or a guide article (which has a `title`).
#[derive(Debug, Clone, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct MansionLore {
    pub title: String,
    pub summary: String,
    pub disambiguation: String,
    pub in_depth: String,
    pub ambiguities: Vec<StarAmbiguity>,
    /// What it means to be born with the Moon here.
    pub natal: String,
    pub favours: Vec<String>,
    pub avoid: Vec<String>,
    pub talisman: Option<MansionTalisman>,
    pub keywords: Vec<String>,
    pub sources: Vec<String>,
}

/// Lore for `1` … `28` or a guide such as `overview`.
pub fn mansion_lore(id: &str) -> Option<&'static MansionLore> {
    static MAP: OnceLock<HashMap<String, MansionLore>> = OnceLock::new();
    MAP.get_or_init(|| {
        serde_json::from_str(include_str!("../../../assets/knowledge/kb_mansions.json"))
            .expect("assets/knowledge/kb_mansions.json is valid")
    })
    .get(&format!("kb://mansions/{id}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn star_mansions_run_in_order_and_precess() {
        let j2000 = star_mansion_starts(2_451_545.0).unwrap();
        assert_eq!(j2000.len(), 28);
        assert!((j2000[13] - 203.84).abs() < 0.05, "Spica {}", j2000[13]);
        for jd in [990_575.0, 2_451_545.0, 2_816_788.0] {
            // 2000 BCE, 2000 CE, 3000 CE: the mansions still go once round, in order.
            let s = star_mansion_starts(jd).unwrap();
            let widths: Vec<f64> =
                (0..28).map(|i| (s[(i + 1) % 28] - s[i]).rem_euclid(360.0)).collect();
            assert!(widths.iter().all(|w| *w > 1.0 && *w < 40.0), "{jd}: {widths:?}");
            assert!((widths.iter().sum::<f64>() - 360.0).abs() < 1e-6);
        }
        let y1900 = star_mansion_starts(2_415_020.5).unwrap();
        assert!((j2000[13] - y1900[13] - 1.397).abs() < 0.02);
    }

    #[test]
    fn every_mansion_has_a_reading() {
        for d in &MANSIONS {
            let l = mansion_lore(&d.number.to_string()).expect(d.name);
            assert!(!l.summary.is_empty() && !l.natal.is_empty(), "{}", d.name);
            assert!(!l.in_depth.is_empty() && !l.favours.is_empty() && !l.sources.is_empty(), "{}", d.name);
        }
    }
}
