//! Serializable Multi-Tradition Calculation Profiles (`parabola-profile-v1`)
//! and Canonical `PPROF-v1` BLAKE3 Provenance Digests.
//!
//! Stores open human-readable JSON profiles under `$PARABOLA_VAULT/profiles/<id>.json`
//! so Classical Parashari, Jaimini, KP, Tajika, Hellenistic, Medieval, and Modern
//! Tropical conventions never silently overwrite one another.

use std::fs;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use crate::ui_theme::resolve_vault_root_dir;

pub const PROFILE_SCHEMA: &str = "parabola-profile-v1";

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AstronomicalProfileConfig {
    pub zodiac_mode: String, // "tropical" | "sidereal" | "draconic" | "custom_offset"
    pub sidereal_preset: String, // persisted ids: "swiss_eph_default" (legacy default) | "modern_iau_2006a" | ...
    pub ayanamsha_key: String,   // "lahiri" | "krishnamurti_vp291" | "true_citra" | ...
    pub node_type: String,       // "mean" | "true"
    pub coordinate_center: String, // "geocentric" | "topocentric" | "heliocentric" | "barycentric"
    pub position_mode: String,   // "apparent" | "true_geometric" | "astrometric"
    pub sunrise_convention: String, // "upper_limb_apparent" | "disc_center_apparent" | "disc_center_geometric"
    pub house_system: String,       // "W" | "P" | "S" | "V" | ...
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub chalit_house_system: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct JyotishProfileConfig {
    pub d2_hora: String,
    pub d3_drekkana: String,
    pub d24_siddhamsha: String,
    pub d30_trimshamsha: String,
    pub d108_mode: String,
    pub d150_nadiamsa: String,
    pub dasha_year_basis: String, // "solar_365_2422" | "julian_365_25" | "sidereal_365_2564" | "savana_360"
    pub shadbala_cheshta_mode: String,
    pub shadbala_ayana_obliquity: String,
    pub gulika_mandi_profile: String,
    pub ashtakavarga_table: String,
    pub jaimini_karakas: String,
    pub arudha_exception: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TropicalProfileConfig {
    pub bounds_profile: String,
    pub triplicity_profile: String,
    pub master_method: String,
    pub almuten_variant: String,
    pub antiscia_orb_profile: String,
    pub antiscia_zodiac_frame: String,
    pub combustion_orb_sun_deg: f64,
    pub under_beams_deg: f64,
    pub cazimi_deg: f64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PanchangaProfileConfig {
    pub lunar_month_convention: String, // "amanta" | "purnimanta"
    pub solar_month_cutoff: String,
    pub hora_mode: String, // "unequal_seasonal" | "equal_hourly"
    pub yoga_exclusion_mode: String,
    pub vishti_mode: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CalculationProfile {
    #[serde(default = "default_profile_schema")]
    pub schema: String,
    pub id: String,
    pub name: String,
    pub tradition_lens: String, // "vedic" | "hellenistic" | "medieval" | "modern" | "astronomy"
    pub astronomical: AstronomicalProfileConfig,
    pub jyotish: JyotishProfileConfig,
    pub tropical: TropicalProfileConfig,
    pub panchanga: PanchangaProfileConfig,
    #[serde(default)]
    pub is_builtin: bool,
}

fn default_profile_schema() -> String {
    PROFILE_SCHEMA.to_string()
}

fn canonical_tropical_defaults() -> TropicalProfileConfig {
    TropicalProfileConfig {
        bounds_profile: "egyptian".to_string(),
        triplicity_profile: "dorothean".to_string(),
        master_method: "auto_by_lens".to_string(),
        almuten_variant: "ibn_ezra_zoller".to_string(),
        antiscia_orb_profile: "classical_tight_1_5".to_string(),
        antiscia_zodiac_frame: "tropical_solstice".to_string(),
        combustion_orb_sun_deg: 8.5,
        under_beams_deg: 15.0,
        cazimi_deg: 17.0 / 60.0,
    }
}

fn canonical_jyotish_defaults(karakas: &str, dasha_basis: &str) -> JyotishProfileConfig {
    JyotishProfileConfig {
        d2_hora: "parashara".to_string(),
        d3_drekkana: "parashara".to_string(),
        d24_siddhamsha: "parashara_forward".to_string(),
        d30_trimshamsha: "parashara_unequal".to_string(),
        d108_mode: "d9_of_d12".to_string(),
        d150_nadiamsa: "equal_150".to_string(),
        dasha_year_basis: dasha_basis.to_string(),
        shadbala_cheshta_mode: "surya_siddhanta_kendra".to_string(),
        shadbala_ayana_obliquity: "bphs_23_45".to_string(),
        gulika_mandi_profile: "distinct_bphs_vs_phaladeepika".to_string(),
        ashtakavarga_table: "bphs_standard".to_string(),
        jaimini_karakas: karakas.to_string(),
        arudha_exception: "parashara_rath_standard".to_string(),
    }
}

fn canonical_panchanga_defaults() -> PanchangaProfileConfig {
    PanchangaProfileConfig {
        lunar_month_convention: "amanta".to_string(),
        solar_month_cutoff: "tamil_sunset".to_string(),
        hora_mode: "unequal_seasonal".to_string(),
        yoga_exclusion_mode: "classical_ghati_proportional".to_string(),
        vishti_mode: "reject_all_vishti".to_string(),
    }
}

impl CalculationProfile {
    /// Computes deterministic 128-bit BLAKE3 digest `PPROF-v1-<32hex>` over canonical profile parameters
    /// (`serde_json` `BTreeMap` backing guarantees sorted field keys across all platforms).
    pub fn compute_digest(&self) -> String {
        let mut clone = self.clone();
        clone.schema = PROFILE_SCHEMA.to_string();
        clone.is_builtin = false;
        let payload = serde_json::to_vec(&clone).unwrap_or_default();
        let hash = blake3::hash(&payload);
        let hex: String = hash.as_bytes()[..16]
            .iter()
            .map(|b| format!("{b:02x}"))
            .collect();
        format!("PPROF-v1-{hex}")
    }
}

/// Built-in canonical calculation profiles spanning Jyotish and Tropical traditions.
pub fn builtin_calculation_profiles() -> Vec<CalculationProfile> {
    vec![
        CalculationProfile {
            schema: PROFILE_SCHEMA.to_string(),
            id: "classical_parashari_lahiri".to_string(),
            name: "Classical Parashari (Lahiri / Whole Sign)".to_string(),
            tradition_lens: "vedic".to_string(),
            astronomical: AstronomicalProfileConfig {
                zodiac_mode: "sidereal".to_string(),
                sidereal_preset: "swiss_eph_default".to_string(),
                ayanamsha_key: "lahiri".to_string(),
                node_type: "mean".to_string(),
                coordinate_center: "geocentric".to_string(),
                position_mode: "apparent".to_string(),
                sunrise_convention: "disc_center_geometric".to_string(),
                house_system: "W".to_string(),
                chalit_house_system: Some("S".to_string()),
            },
            jyotish: canonical_jyotish_defaults("kn_rao_7_fixed", "savana_360"),
            tropical: canonical_tropical_defaults(),
            panchanga: canonical_panchanga_defaults(),
            is_builtin: true,
        },
        CalculationProfile {
            schema: PROFILE_SCHEMA.to_string(),
            id: "jaimini_lahiri".to_string(),
            name: "Jaimini Sutras (Lahiri / Mean Node / 7 Karakas)".to_string(),
            tradition_lens: "vedic".to_string(),
            astronomical: AstronomicalProfileConfig {
                zodiac_mode: "sidereal".to_string(),
                sidereal_preset: "swiss_eph_default".to_string(),
                ayanamsha_key: "lahiri".to_string(),
                node_type: "mean".to_string(),
                coordinate_center: "geocentric".to_string(),
                position_mode: "apparent".to_string(),
                sunrise_convention: "disc_center_geometric".to_string(),
                house_system: "W".to_string(),
                chalit_house_system: None,
            },
            jyotish: canonical_jyotish_defaults("kn_rao_7_fixed", "solar_365_2422"),
            tropical: canonical_tropical_defaults(),
            panchanga: canonical_panchanga_defaults(),
            is_builtin: true,
        },
        CalculationProfile {
            schema: PROFILE_SCHEMA.to_string(),
            id: "kp_vp291".to_string(),
            name: "Krishnamurti Padhdhati (KP New VP291 / Placidus / True Node)".to_string(),
            tradition_lens: "vedic".to_string(),
            astronomical: AstronomicalProfileConfig {
                zodiac_mode: "sidereal".to_string(),
                sidereal_preset: "swiss_eph_default".to_string(),
                ayanamsha_key: "krishnamurti_vp291".to_string(),
                node_type: "true".to_string(),
                coordinate_center: "geocentric".to_string(),
                position_mode: "apparent".to_string(),
                sunrise_convention: "upper_limb_apparent".to_string(),
                house_system: "P".to_string(),
                chalit_house_system: None,
            },
            jyotish: canonical_jyotish_defaults("kn_rao_7_fixed", "solar_365_2422"),
            tropical: canonical_tropical_defaults(),
            panchanga: canonical_panchanga_defaults(),
            is_builtin: true,
        },
        CalculationProfile {
            schema: PROFILE_SCHEMA.to_string(),
            id: "hellenistic_wsh".to_string(),
            name: "Hellenistic Whole Sign (Egyptian Bounds / Dorothean)".to_string(),
            tradition_lens: "hellenistic".to_string(),
            astronomical: AstronomicalProfileConfig {
                zodiac_mode: "tropical".to_string(),
                sidereal_preset: "swiss_eph_default".to_string(),
                ayanamsha_key: "none".to_string(),
                node_type: "mean".to_string(),
                coordinate_center: "geocentric".to_string(),
                position_mode: "apparent".to_string(),
                sunrise_convention: "upper_limb_apparent".to_string(),
                house_system: "W".to_string(),
                chalit_house_system: None,
            },
            jyotish: canonical_jyotish_defaults("kn_rao_7_fixed", "savana_360"),
            tropical: canonical_tropical_defaults(),
            panchanga: canonical_panchanga_defaults(),
            is_builtin: true,
        },
        CalculationProfile {
            schema: PROFILE_SCHEMA.to_string(),
            id: "modern_tropical_placidus".to_string(),
            name: "Modern Tropical (Placidus / True Node)".to_string(),
            tradition_lens: "modern".to_string(),
            astronomical: AstronomicalProfileConfig {
                zodiac_mode: "tropical".to_string(),
                sidereal_preset: "swiss_eph_default".to_string(),
                ayanamsha_key: "none".to_string(),
                node_type: "true".to_string(),
                coordinate_center: "geocentric".to_string(),
                position_mode: "apparent".to_string(),
                sunrise_convention: "upper_limb_apparent".to_string(),
                house_system: "P".to_string(),
                chalit_house_system: None,
            },
            jyotish: canonical_jyotish_defaults("parashara_8_with_rahu", "solar_365_2422"),
            tropical: TropicalProfileConfig {
                master_method: "chart_ruler".to_string(),
                bounds_profile: "ptolemaic_lilly".to_string(),
                ..canonical_tropical_defaults()
            },
            panchanga: canonical_panchanga_defaults(),
            is_builtin: true,
        },
    ]
}

fn sanitize_profile_id(raw: &str) -> Result<String, String> {
    let clean: String = raw
        .trim()
        .to_ascii_lowercase()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '_' || c == '-' {
                c
            } else {
                '_'
            }
        })
        .collect();
    if clean.is_empty() || clean == "." || clean == ".." {
        return Err("Profile ID cannot be empty".to_string());
    }
    Ok(clean)
}

fn profiles_dir_in_root(vault_root: &Path) -> PathBuf {
    vault_root.join("profiles")
}

pub fn list_calculation_profiles_in_root(vault_root: &Path) -> Vec<CalculationProfile> {
    let mut map = std::collections::BTreeMap::new();
    for p in builtin_calculation_profiles() {
        map.insert(p.id.clone(), p);
    }
    let dir = profiles_dir_in_root(vault_root);
    if let Ok(entries) = fs::read_dir(&dir) {
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().and_then(|e| e.to_str()) == Some("json")
                && let Ok(raw) = fs::read_to_string(&path)
                && let Ok(mut parsed) = serde_json::from_str::<CalculationProfile>(&raw)
            {
                parsed.schema = PROFILE_SCHEMA.to_string();
                parsed.is_builtin = false;
                map.insert(parsed.id.clone(), parsed);
            }
        }
    }
    map.into_values().collect()
}

pub fn get_calculation_profile_in_root(
    vault_root: &Path,
    id: &str,
) -> Result<CalculationProfile, String> {
    let clean = sanitize_profile_id(id)?;
    let path = profiles_dir_in_root(vault_root).join(format!("{clean}.json"));
    if path.exists() {
        let raw = fs::read_to_string(&path).map_err(|e| format!("Failed reading profile: {e}"))?;
        let mut parsed: CalculationProfile =
            serde_json::from_str(&raw).map_err(|e| format!("Invalid profile JSON: {e}"))?;
        parsed.schema = PROFILE_SCHEMA.to_string();
        parsed.is_builtin = false;
        return Ok(parsed);
    }
    builtin_calculation_profiles()
        .into_iter()
        .find(|p| p.id == clean)
        .ok_or_else(|| format!("Unknown calculation profile '{clean}'"))
}

pub fn save_calculation_profile_in_root(
    vault_root: &Path,
    mut profile: CalculationProfile,
) -> Result<(CalculationProfile, String), String> {
    profile.id = sanitize_profile_id(&profile.id)?;
    if profile.name.trim().is_empty() {
        return Err("Profile name cannot be empty".to_string());
    }
    profile.schema = PROFILE_SCHEMA.to_string();
    profile.is_builtin = false;
    let dir = profiles_dir_in_root(vault_root);
    fs::create_dir_all(&dir).map_err(|e| format!("Failed creating profiles dir: {e}"))?;
    let path = dir.join(format!("{}.json", profile.id));
    let tmp = dir.join(format!(".{}.json.tmp", profile.id));
    let json = serde_json::to_string_pretty(&profile)
        .map_err(|e| format!("Failed serializing profile: {e}"))?;
    fs::write(&tmp, &json).map_err(|e| format!("Failed writing profile: {e}"))?;
    fs::rename(&tmp, &path).map_err(|e| format!("Failed committing profile: {e}"))?;
    let digest = profile.compute_digest();
    Ok((profile, digest))
}

pub fn delete_calculation_profile_in_root(vault_root: &Path, id: &str) -> Result<bool, String> {
    let clean = sanitize_profile_id(id)?;
    if builtin_calculation_profiles().iter().any(|p| p.id == clean)
        && !profiles_dir_in_root(vault_root)
            .join(format!("{clean}.json"))
            .exists()
    {
        return Err("Built-in calculation profiles cannot be deleted".to_string());
    }
    let path = profiles_dir_in_root(vault_root).join(format!("{clean}.json"));
    if path.exists() {
        fs::remove_file(&path).map_err(|e| format!("Failed deleting profile: {e}"))?;
        return Ok(true);
    }
    Ok(false)
}

pub fn list_calculation_profiles() -> Vec<CalculationProfile> {
    list_calculation_profiles_in_root(&resolve_vault_root_dir())
}

pub fn get_calculation_profile(id: &str) -> Result<CalculationProfile, String> {
    get_calculation_profile_in_root(&resolve_vault_root_dir(), id)
}

pub fn save_calculation_profile(
    profile: CalculationProfile,
) -> Result<(CalculationProfile, String), String> {
    save_calculation_profile_in_root(&resolve_vault_root_dir(), profile)
}

pub fn delete_calculation_profile(id: &str) -> Result<bool, String> {
    delete_calculation_profile_in_root(&resolve_vault_root_dir(), id)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pprof_digest_is_deterministic_and_sensitive_and_crud_persists() {
        let builtins = builtin_calculation_profiles();
        assert_eq!(builtins.len(), 5);
        let parashari = &builtins[0];
        let d1 = parashari.compute_digest();
        let d2 = parashari.compute_digest();
        assert!(d1.starts_with("PPROF-v1-"));
        assert_eq!(d1, d2);

        let mut modified = parashari.clone();
        modified.astronomical.ayanamsha_key = "true_citra".to_string();
        assert_ne!(modified.compute_digest(), d1);

        let dir = std::env::temp_dir().join(format!(
            "parabola_profiles_test_{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = fs::create_dir_all(&dir);
        modified.id = "custom_citra_test".to_string();
        let (saved, digest) = save_calculation_profile_in_root(&dir, modified.clone()).unwrap();
        assert!(!digest.is_empty());
        assert_eq!(saved.schema, PROFILE_SCHEMA);

        let fetched = get_calculation_profile_in_root(&dir, "custom_citra_test").unwrap();
        assert_eq!(fetched.compute_digest(), digest);
        let all = list_calculation_profiles_in_root(&dir);
        assert!(all.iter().any(|p| p.id == "custom_citra_test"));

        assert!(delete_calculation_profile_in_root(&dir, "custom_citra_test").unwrap());
        assert!(get_calculation_profile_in_root(&dir, "custom_citra_test").is_err());
        let _ = fs::remove_dir_all(&dir);
    }
}
