//! Ayanamsha zero-point definitions, metadata catalog, and legacy ephemeris parity calculation.
//!
//! Separates the **sidereal zero-point definition** (`t0`, initial offset, or stellar anchor)
//! from the **coordinate frame projection** ([`ReferenceFrame`] / [`ProjectionMethod`]).

use serde::{Deserialize, Serialize};
use std::os::raw::c_char;

use crate::bindings::{
    swe_get_ayanamsa_ex_ut, swe_get_ayanamsa_name, SEFLG_NONUT, SEFLG_SWIEPH, SE_SIDBIT_ECL_DATE,
    SE_SIDBIT_ECL_T0, SE_SIDBIT_SSY_PLANE, SE_SIDBIT_USER_UT, SE_SIDM_ALDEBARAN_15TAU,
    SE_SIDM_ARYABHATA, SE_SIDM_B1950, SE_SIDM_BABYL_BRITTON,
    SE_SIDM_BABYL_HUBER, SE_SIDM_BABYL_KUGLER1, SE_SIDM_FAGAN_BRADLEY, SE_SIDM_GALCENT_0SAG,
    SE_SIDM_GALCENT_COCHRANE, SE_SIDM_GALCENT_RGILBRAND, SE_SIDM_HIPPARCHOS,
    SE_SIDM_J2000, SE_SIDM_KRISHNAMURTI, SE_SIDM_KRISHNAMURTI_VP291, SE_SIDM_LAHIRI,
    SE_SIDM_LAHIRI_1940, SE_SIDM_LAHIRI_ICRC, SE_SIDM_LAHIRI_VP285, SE_SIDM_RAMAN,
    SE_SIDM_SURYASIDDHANTA, SE_SIDM_TRUE_CITRA, SE_SIDM_TRUE_MULA, SE_SIDM_TRUE_PUSHYA,
    SE_SIDM_TRUE_REVATI, SE_SIDM_USER, SE_SIDM_VALENS_MOON, SE_SIDM_YUKTESHWAR,
};
use crate::sidereal::frames::ReferenceFrame;
use crate::sidereal::models::{JulianDate, SiderealError, DEG_TO_RAD, JD_B1950, JD_J1900, JD_J2000};
use crate::sidereal::nutation::NutationModel;
use crate::sidereal::precession::PrecessionModel;
use crate::sidereal::reference::{ProjectionMethod, ScopedStateGuard, LegacyModelTuple};
use crate::sidereal::stellar::StellarAnchor;

/// Metadata describing an ayanamsha convention, source provenance, and reference epoch.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AyanamshaMetadata {
    pub key: String,
    pub name: String,
    pub description: String,
    pub source: Option<String>,
    pub reference_epoch: Option<JulianDate>,
    pub reference_offset_deg: Option<f64>,
    #[serde(alias = "sweId", alias = "swe_id")]
    pub preset_id: Option<i32>,
    pub stellar_anchor: Option<String>,
    pub valid_from: Option<JulianDate>,
    pub valid_until: Option<JulianDate>,
}

/// Custom user-defined ayanamsha (§4.2), supporting both epoch-offset and stellar-anchor forms.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CustomAyanamsha {
    /// Reference epoch `t0`.
    pub reference_epoch: JulianDate,
    /// True if `reference_epoch` is measured in UT; false for TT/ET.
    #[serde(default)]
    pub epoch_is_ut: bool,
    /// Zero-point ayanamsha offset at `reference_epoch` in **radians**.
    pub reference_offset: f64,
    /// Reference frame in which the zero point is defined.
    pub reference_frame: ReferenceFrame,
    /// Precession model associated with the custom definition.
    pub model: PrecessionModel,
    /// Optional fixed-star anchor; when `Some`, `star_target_longitude_rad` locks the star
    /// instead of a constant `reference_offset`.
    #[serde(default)]
    pub stellar_anchor: Option<StellarAnchor>,
    /// Target sidereal longitude for `stellar_anchor` in **radians** (e.g. `π` for Spica at 0° Libra).
    #[serde(default)]
    pub star_target_longitude_rad: Option<f64>,
    /// Descriptive metadata retained in charts and exports.
    pub metadata: AyanamshaMetadata,
}

/// Ayanamsha zero-point convention selector (§4.1–4.2).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
#[serde(tag = "kind", content = "params", rename_all = "camelCase")]
pub enum Ayanamsha {
    /// Standard Indian Lahiri (Chitrapaksha) reference.
    #[default]
    Lahiri,
    /// Western Fagan/Bradley SVP reference.
    FaganBradley,
    /// B.V. Raman sidereal reference.
    Raman,
    /// Krishnamurti Paddhati (KP) reference.
    Krishnamurti,
    /// True Chitrapaksha (Spica anchored continuously at 0° Libra / 180°).
    TrueChitrapaksha,
    /// True Revati (ζ Psc anchored at 29°50' Pisces).
    TrueRevati,
    /// True Pushya (δ Cnc anchored at 16° Cancer).
    TruePushya,
    /// True Mula (λ Sco / Shaula anchored at 0° Sagittarius).
    TrueMula,
    /// Galactic Center (Sgr A*) anchored at 0° Sagittarius.
    GalacticCenter0Sag,
    /// Raymond Gilbrand Galactic Center calibration.
    GalacticCenterBrand,
    /// David Cochrane Galactic Center at 0° Capricorn.
    Cochrane,
    /// Aldebaran at 15° Taurus.
    Aldebaran15Tau,
    /// Hipparchos historical calibration.
    Hipparchos,
    /// Sri Yukteshwar calibration.
    Yukteshwar,
    /// Traditional Surya Siddhanta zero point.
    Suryasiddhanta,
    /// Aryabhata calibration.
    Aryabhata,
    /// Babylonian (Kugler 1).
    BabylonianKugler1,
    /// Babylonian (Huber).
    BabylonianHuber,
    /// Babylonian (Britton 2010).
    BabylonianBritton,
    /// Vettius Valens (Moon, 150 CE).
    ValensMoon,
    /// Lahiri 1940 (Panchanga Darpan).
    Lahiri1940,
    /// Lahiri VP285 (Vernal Point 285 CE).
    LahiriVp285,
    /// Krishnamurti VP291.
    KrishnamurtiVp291,
    /// Lahiri original ICRC 1956.
    LahiriIcrc,
    /// Standard equinox J2000.0 (zero ayanamsha at J2000.0).
    J2000,
    /// Standard equinox B1950.0.
    B1950,
    /// Any predefined sidereal mode ID in the interoperability numbering (`0..=46`).
    #[serde(alias = "swissEphId", alias = "sweId")]
    PresetId(u8),
    /// User-defined epoch-offset or star-locked ayanamsha.
    Custom(Box<CustomAyanamsha>),
}

impl Ayanamsha {
    /// Returns the `SE_SIDM_*` interoperability ID when backed by a predefined mode.
    pub fn preset_id(&self) -> i32 {
        match self {
            Self::FaganBradley => SE_SIDM_FAGAN_BRADLEY as i32,
            Self::Lahiri => SE_SIDM_LAHIRI as i32,
            Self::Raman => SE_SIDM_RAMAN as i32,
            Self::Krishnamurti => SE_SIDM_KRISHNAMURTI as i32,
            Self::TrueChitrapaksha => SE_SIDM_TRUE_CITRA as i32,
            Self::TrueRevati => SE_SIDM_TRUE_REVATI as i32,
            Self::TruePushya => SE_SIDM_TRUE_PUSHYA as i32,
            Self::TrueMula => SE_SIDM_TRUE_MULA as i32,
            Self::GalacticCenter0Sag => SE_SIDM_GALCENT_0SAG as i32,
            Self::GalacticCenterBrand => SE_SIDM_GALCENT_RGILBRAND as i32,
            Self::Cochrane => SE_SIDM_GALCENT_COCHRANE as i32,
            Self::Aldebaran15Tau => SE_SIDM_ALDEBARAN_15TAU as i32,
            Self::Hipparchos => SE_SIDM_HIPPARCHOS as i32,
            Self::Yukteshwar => SE_SIDM_YUKTESHWAR as i32,
            Self::Suryasiddhanta => SE_SIDM_SURYASIDDHANTA as i32,
            Self::Aryabhata => SE_SIDM_ARYABHATA as i32,
            Self::BabylonianKugler1 => SE_SIDM_BABYL_KUGLER1 as i32,
            Self::BabylonianHuber => SE_SIDM_BABYL_HUBER as i32,
            Self::BabylonianBritton => SE_SIDM_BABYL_BRITTON as i32,
            Self::ValensMoon => SE_SIDM_VALENS_MOON as i32,
            Self::Lahiri1940 => SE_SIDM_LAHIRI_1940 as i32,
            Self::LahiriVp285 => SE_SIDM_LAHIRI_VP285 as i32,
            Self::KrishnamurtiVp291 => SE_SIDM_KRISHNAMURTI_VP291 as i32,
            Self::LahiriIcrc => SE_SIDM_LAHIRI_ICRC as i32,
            Self::J2000 => SE_SIDM_J2000 as i32,
            Self::B1950 => SE_SIDM_B1950 as i32,
            Self::PresetId(id) => *id as i32,
            Self::Custom(_) => SE_SIDM_USER as i32,
        }
    }

    /// Reconstructs an [`Ayanamsha`] from a legacy `SE_SIDM_*` interoperability code.
    pub fn from_preset_id(id: i32) -> Result<Self, SiderealError> {
        if !(0..=46).contains(&id) && !matches!(id, 100 | 101) {
            return Err(SiderealError::InvalidConfiguration(format!(
                "Unsupported sidereal mode ID {id} (valid 0..=46, 100, 101)"
            )));
        }
        Ok(match id as u32 {
            SE_SIDM_FAGAN_BRADLEY => Self::FaganBradley,
            SE_SIDM_LAHIRI => Self::Lahiri,
            SE_SIDM_RAMAN => Self::Raman,
            SE_SIDM_KRISHNAMURTI => Self::Krishnamurti,
            SE_SIDM_TRUE_CITRA => Self::TrueChitrapaksha,
            SE_SIDM_TRUE_REVATI => Self::TrueRevati,
            SE_SIDM_TRUE_PUSHYA => Self::TruePushya,
            SE_SIDM_TRUE_MULA => Self::TrueMula,
            SE_SIDM_GALCENT_0SAG => Self::GalacticCenter0Sag,
            SE_SIDM_GALCENT_RGILBRAND => Self::GalacticCenterBrand,
            SE_SIDM_GALCENT_COCHRANE => Self::Cochrane,
            SE_SIDM_ALDEBARAN_15TAU => Self::Aldebaran15Tau,
            SE_SIDM_HIPPARCHOS => Self::Hipparchos,
            SE_SIDM_YUKTESHWAR => Self::Yukteshwar,
            SE_SIDM_SURYASIDDHANTA => Self::Suryasiddhanta,
            SE_SIDM_ARYABHATA => Self::Aryabhata,
            SE_SIDM_BABYL_KUGLER1 => Self::BabylonianKugler1,
            SE_SIDM_BABYL_HUBER => Self::BabylonianHuber,
            SE_SIDM_BABYL_BRITTON => Self::BabylonianBritton,
            SE_SIDM_VALENS_MOON => Self::ValensMoon,
            SE_SIDM_LAHIRI_1940 => Self::Lahiri1940,
            SE_SIDM_LAHIRI_VP285 => Self::LahiriVp285,
            SE_SIDM_KRISHNAMURTI_VP291 => Self::KrishnamurtiVp291,
            SE_SIDM_LAHIRI_ICRC => Self::LahiriIcrc,
            SE_SIDM_J2000 => Self::J2000,
            SE_SIDM_B1950 => Self::B1950,
            other => Self::PresetId(other as u8),
        })
    }

    /// Parses a human CLI/UI key (e.g. `"lahiri"`, `"fagan"`, `"true_citra"`, `"cochrane"`, `"1"`).
    pub fn parse_key(raw: &str) -> Option<Self> {
        let k = raw.trim().to_ascii_lowercase().replace(['-', ' ', '/'], "_");
        if let Ok(num) = k.parse::<i32>() {
            return Self::from_preset_id(num).ok();
        }
        match k.as_str() {
            "lahiri" | "chitrapaksha" => Some(Self::Lahiri),
            "fagan" | "fagan_bradley" | "faganbradley" => Some(Self::FaganBradley),
            "raman" => Some(Self::Raman),
            "krishnamurti" | "kp" => Some(Self::Krishnamurti),
            "kp_new" | "senthilathiban" => Some(Self::KrishnamurtiVp291),
            "true_citra" | "true_chitrapaksha" | "citra" | "spica" => Some(Self::TrueChitrapaksha),
            "true_revati" | "revati" => Some(Self::TrueRevati),
            "true_pushya" | "pushya" | "pushya_paksha" => Some(Self::TruePushya),
            "true_mula" | "mula" => Some(Self::TrueMula),
            "galactic" | "galactic_center" | "galcent" | "galcent_0sag" => {
                Some(Self::GalacticCenter0Sag)
            }
            "galcent_rgilbrand" | "brand" => Some(Self::GalacticCenterBrand),
            "cochrane" => Some(Self::Cochrane),
            "aldebaran" | "aldebaran_15tau" => Some(Self::Aldebaran15Tau),
            "hipparchos" => Some(Self::Hipparchos),
            "yukteshwar" => Some(Self::Yukteshwar),
            "suryasiddhanta" | "surya_siddhanta" => Some(Self::Suryasiddhanta),
            "aryabhata" => Some(Self::Aryabhata),
            "kugler1" | "babyl_kugler1" => Some(Self::BabylonianKugler1),
            "huber" | "babyl_huber" => Some(Self::BabylonianHuber),
            "britton" | "babyl_britton" => Some(Self::BabylonianBritton),
            "valens" | "valens_moon" => Some(Self::ValensMoon),
            "lahiri_1940" => Some(Self::Lahiri1940),
            "lahiri_vp285" | "vp285" => Some(Self::LahiriVp285),
            "krishnamurti_vp291" | "vp291" => Some(Self::KrishnamurtiVp291),
            "lahiri_icrc" | "icrc" => Some(Self::LahiriIcrc),
            "j2000" => Some(Self::J2000),
            "b1950" => Some(Self::B1950),
            _ => None,
        }
    }

    /// Returns fixed-star anchor & designated target sidereal longitude (radians) if star-locked.
    pub fn stellar_anchor_spec(&self) -> Option<(StellarAnchor, f64)> {
        match self {
            Self::TrueChitrapaksha => Some((StellarAnchor::Spica, std::f64::consts::PI)),
            Self::TrueRevati => Some((StellarAnchor::RevatiZetaPsc, 359.8333333333 * DEG_TO_RAD)),
            Self::TruePushya => Some((StellarAnchor::PushyaDeltaCnc, 106.0 * DEG_TO_RAD)),
            Self::TrueMula => Some((StellarAnchor::MulaLambdaSco, 240.0 * DEG_TO_RAD)),
            Self::GalacticCenter0Sag => {
                Some((StellarAnchor::GalacticCenterSgrA, 240.0 * DEG_TO_RAD))
            }
            Self::GalacticCenterBrand => Some((
                StellarAnchor::GalacticCenterSgrA,
                (210.0 + 90.0 * 0.3819660113) * DEG_TO_RAD,
            )),
            Self::Cochrane => Some((StellarAnchor::GalacticCenterSgrA, 270.0 * DEG_TO_RAD)),
            Self::Aldebaran15Tau => Some((StellarAnchor::Aldebaran, 45.0 * DEG_TO_RAD)),
            Self::Custom(c) => c
                .stellar_anchor
                .clone()
                .map(|star| (star, c.star_target_longitude_rad.unwrap_or(0.0))),
            _ => None,
        }
    }

    /// Returns `(t0_tt, ayan_t0_rad)` when defined as a reference-epoch zero point.
    pub fn epoch_offset_spec(&self) -> Option<(JulianDate, bool, f64)> {
        match self {
            Self::FaganBradley => Some((JulianDate::j1950_svpn(), false, 24.042044444 * DEG_TO_RAD)),
            Self::Lahiri => Some((JulianDate::from_f64(2435553.5), false, (23.250182778 - 0.004658035) * DEG_TO_RAD)),
            Self::Raman => Some((JulianDate::from_f64(2415020.0), false, 21.013972 * DEG_TO_RAD)),
            Self::Krishnamurti => Some((JulianDate::from_f64(2415020.0), false, 22.363889 * DEG_TO_RAD)),
            Self::J2000 => Some((JulianDate::j2000(), false, 0.0)),
            Self::B1950 => Some((JulianDate::b1950(), false, 0.0)),
            Self::Custom(c) if c.stellar_anchor.is_none() => Some((
                c.reference_epoch,
                c.epoch_is_ut,
                c.reference_offset,
            )),
            _ => None,
        }
    }

    /// Returns rich metadata describing this ayanamsha.
    pub fn metadata(&self) -> AyanamshaMetadata {
        if let Self::Custom(c) = self {
            return c.metadata.clone();
        }
        let id = self.preset_id();
        let preset_name = unsafe {
            let ptr = swe_get_ayanamsa_name(id);
            if ptr.is_null() {
                format!("Sidereal Mode {id}")
            } else {
                std::ffi::CStr::from_ptr(ptr).to_string_lossy().into_owned()
            }
        };
        let key = self.canonical_key();
        let (description, source, ref_epoch, ref_off, star) = match self {
            Self::Lahiri => (
                "Official Indian Calendar Reform Committee reference (Spica ~180° at 1956 equinox epoch).",
                Some("Indian Astronomical Ephemeris / preset #1"),
                Some(JulianDate::from_f64(2435553.5)),
                Some(23.245524743),
                None,
            ),
            Self::FaganBradley => (
                "Western sidereal Synetic Vernal Point (SVP = 335°57'28.64\" at 1950.0).",
                Some("Cyril Fagan & Donald Bradley / preset #0"),
                Some(JulianDate::from_f64(2433282.42345905)),
                Some(24.042044444),
                None,
            ),
            Self::Raman => (
                "B.V. Raman sidereal ayanamsha (epoch 1900.0).",
                Some("B.V. Raman / preset #3"),
                Some(JulianDate::j1900()),
                Some(21.013972),
                None,
            ),
            Self::Krishnamurti => (
                "Krishnamurti Paddhati (KP) ayanamsha referenced to 1900.0.",
                Some("K.S. Krishnamurti / preset #5"),
                Some(JulianDate::j1900()),
                Some(22.363889),
                None,
            ),
            Self::TrueChitrapaksha => (
                "True physical star-anchored Chitrapaksha: α Vir (Spica) fixed at 0° Libra (180°).",
                Some("Hipparcos / ICRS J2000 Space Motion / preset #27"),
                None,
                Some(0.0),
                Some("Spica (α Vir)"),
            ),
            Self::TrueRevati => (
                "True star-anchored Revati: ζ Psc fixed at 29°50' Pisces (359.8333°).",
                Some("Hipparcos / ICRS J2000 Space Motion / preset #28"),
                None,
                None,
                Some("Revati (ζ Psc)"),
            ),
            Self::TruePushya => (
                "True star-anchored Pushya: δ Cnc fixed at 16° Cancer (106°).",
                Some("Hipparcos / ICRS J2000 Space Motion / preset #29"),
                None,
                None,
                Some("Pushya (δ Cnc)"),
            ),
            Self::TrueMula => (
                "True star-anchored Mula: λ Sco fixed at 0° Sagittarius (240°).",
                Some("Hipparcos / ICRS J2000 Space Motion / preset #35"),
                None,
                None,
                Some("Shaula (λ Sco)"),
            ),
            Self::GalacticCenter0Sag => (
                "Galactic Center (Sgr A*) anchored at 0° Sagittarius (240°).",
                Some("VLBI / ICRS Sgr A* / preset #17"),
                None,
                None,
                Some("Galactic Center (Sgr A*)"),
            ),
            Self::GalacticCenterBrand => (
                "Galactic Center calibrated by golden ratio in Sagittarius (R. Gilbrand).",
                Some("preset #30"),
                None,
                None,
                Some("Galactic Center (Sgr A*)"),
            ),
            Self::Cochrane => (
                "Galactic Center (Sgr A*) anchored at 0° Capricorn (270°) — Cochrane.",
                Some("David Cochrane / preset #40"),
                None,
                None,
                Some("Galactic Center (Sgr A*)"),
            ),
            Self::J2000 => (
                "Standard IAU/DE441 J2000.0 fixed-equinox ecliptic frame.",
                Some("preset #18"),
                Some(JulianDate::j2000()),
                Some(0.0),
                None,
            ),
            Self::B1950 => (
                "Standard Besselian B1950.0 fixed-equinox ecliptic frame.",
                Some("preset #20"),
                Some(JulianDate::b1950()),
                Some(0.0),
                None,
            ),
            _ => (
                "Predefined sidereal zero-point convention (legacy interoperability numbering).",
                None,
                None,
                None,
                None,
            ),
        };
        AyanamshaMetadata {
            key,
            name: preset_name,
            description: description.to_string(),
            source: source.map(str::to_string),
            reference_epoch: ref_epoch,
            reference_offset_deg: ref_off,
            preset_id: Some(id),
            stellar_anchor: star.map(str::to_string),
            valid_from: None,
            valid_until: None,
        }
    }

    pub fn canonical_key(&self) -> String {
        match self {
            Self::Lahiri => "lahiri".to_string(),
            Self::FaganBradley => "fagan_bradley".to_string(),
            Self::Raman => "raman".to_string(),
            Self::Krishnamurti => "krishnamurti".to_string(),
            Self::TrueChitrapaksha => "true_citra".to_string(),
            Self::TrueRevati => "true_revati".to_string(),
            Self::TruePushya => "true_pushya".to_string(),
            Self::TrueMula => "true_mula".to_string(),
            Self::GalacticCenter0Sag => "galcent_0sag".to_string(),
            Self::GalacticCenterBrand => "galcent_rgilbrand".to_string(),
            Self::Cochrane => "cochrane".to_string(),
            Self::Aldebaran15Tau => "aldebaran_15tau".to_string(),
            Self::Hipparchos => "hipparchos".to_string(),
            Self::Yukteshwar => "yukteshwar".to_string(),
            Self::Suryasiddhanta => "suryasiddhanta".to_string(),
            Self::Aryabhata => "aryabhata".to_string(),
            Self::BabylonianKugler1 => "babyl_kugler1".to_string(),
            Self::BabylonianHuber => "babyl_huber".to_string(),
            Self::BabylonianBritton => "babyl_britton".to_string(),
            Self::ValensMoon => "valens_moon".to_string(),
            Self::Lahiri1940 => "lahiri_1940".to_string(),
            Self::LahiriVp285 => "lahiri_vp285".to_string(),
            Self::KrishnamurtiVp291 => "krishnamurti_vp291".to_string(),
            Self::LahiriIcrc => "lahiri_icrc".to_string(),
            Self::J2000 => "j2000".to_string(),
            Self::B1950 => "b1950".to_string(),
            Self::PresetId(id) => format!("preset_{id}"),
            Self::Custom(c) => format!("custom_{}", c.metadata.key),
        }
    }

    /// Evaluates the scalar ayanamsha angle in **radians** via legacy ephemeris compatibility
    /// or native star propagation when custom/pure-Rust models are selected.
    pub fn evaluate_rad(
        &self,
        date_ut: JulianDate,
        precession: &PrecessionModel,
        nutation: NutationModel,
        projection: ProjectionMethod,
    ) -> Result<f64, SiderealError> {
        if let Self::Custom(c) = self {
            if let Some(star) = &c.stellar_anchor {
                let target = c.star_target_longitude_rad.unwrap_or(0.0);
                let date_tt = date_ut.ut_to_tt();
                return star.star_locked_ayanamsha_rad(target, date_tt, precession, nutation);
            }
            let (t0, ayan_deg) = (
                c.reference_epoch.to_f64(),
                c.reference_offset * crate::sidereal::models::RAD_TO_DEG,
            );
            let mut mode = SE_SIDM_USER as i32;
            if c.epoch_is_ut {
                mode |= SE_SIDBIT_USER_UT as i32;
            }
            match projection {
                ProjectionMethod::EclipticOfDateConsistent => mode |= SE_SIDBIT_ECL_DATE as i32,
                ProjectionMethod::ReferenceEpochProjection => mode |= SE_SIDBIT_ECL_T0 as i32,
                ProjectionMethod::SolarSystemPlaneProjection => mode |= SE_SIDBIT_SSY_PLANE as i32,
                _ => {}
            }
            return eval_swe_ayanamsa_rad(date_ut, mode, t0, ayan_deg, precession, nutation);
        }

        // Standard predefined interoperability mode:
        let mut mode = self.preset_id();
        match projection {
            ProjectionMethod::EclipticOfDateConsistent => mode |= SE_SIDBIT_ECL_DATE as i32,
            ProjectionMethod::ReferenceEpochProjection => mode |= SE_SIDBIT_ECL_T0 as i32,
            ProjectionMethod::SolarSystemPlaneProjection => mode |= SE_SIDBIT_SSY_PLANE as i32,
            _ => {}
        }

        // For non-legacy engine custom precession models, fall back to native star or matrix offset:
        if precession.swe_code().is_none() {
            if let Some((star, target_lon)) = self.stellar_anchor_spec() {
                return star.star_locked_ayanamsha_rad(
                    target_lon,
                    date_ut.ut_to_tt(),
                    precession,
                    nutation,
                );
            }
        }

        eval_swe_ayanamsa_rad(date_ut, mode, 0.0, 0.0, precession, nutation)
    }
}

trait JulianExt {
    fn j1950_svpn() -> Self;
}
impl JulianExt for JulianDate {
    fn j1950_svpn() -> Self {
        JulianDate::from_f64(2433282.42345905)
    }
}

fn eval_swe_ayanamsa_rad(
    date_ut: JulianDate,
    sid_mode: i32,
    t0: f64,
    ayan_t0_deg: f64,
    precession: &PrecessionModel,
    nutation: NutationModel,
) -> Result<f64, SiderealError> {
    let prec_code = precession.swe_code().unwrap_or(9);
    let nut_code = nutation.swe_code().unwrap_or(4);
    let bias_code = precession.metadata().default_frame_bias.swe_code();
    let _guard = ScopedStateGuard::enter(
        LegacyModelTuple {
            prec_long: prec_code,
            prec_short: prec_code,
            nut: nut_code,
            bias: bias_code,
        },
        sid_mode,
        t0,
        ayan_t0_deg,
    );
    let mut iflag = SEFLG_SWIEPH as i32;
    if nutation == NutationModel::None {
        iflag |= SEFLG_NONUT as i32;
    }
    let mut aya_deg = 0.0f64;
    let mut serr = [0 as c_char; 256];
    let rc = unsafe {
        swe_get_ayanamsa_ex_ut(date_ut.to_f64(), iflag, &mut aya_deg, serr.as_mut_ptr())
    };
    if rc < 0 {
        let msg = unsafe { std::ffi::CStr::from_ptr(serr.as_ptr()) }
            .to_string_lossy()
            .into_owned();
        return Err(SiderealError::EphemerisFailure(msg));
    }
    Ok(aya_deg * DEG_TO_RAD)
}

/// Returns catalog metadata for the curated primary ayanamsha suite plus key variants.
pub fn builtin_ayanamsha_catalog() -> Vec<AyanamshaMetadata> {
    let primary = [
        Ayanamsha::Lahiri,
        Ayanamsha::FaganBradley,
        Ayanamsha::Raman,
        Ayanamsha::Krishnamurti,
        Ayanamsha::TrueChitrapaksha,
        Ayanamsha::TrueRevati,
        Ayanamsha::TruePushya,
        Ayanamsha::TrueMula,
        Ayanamsha::GalacticCenter0Sag,
        Ayanamsha::GalacticCenterBrand,
        Ayanamsha::Cochrane,
        Ayanamsha::Aldebaran15Tau,
        Ayanamsha::Hipparchos,
        Ayanamsha::Yukteshwar,
        Ayanamsha::Suryasiddhanta,
        Ayanamsha::Aryabhata,
        Ayanamsha::BabylonianKugler1,
        Ayanamsha::BabylonianHuber,
        Ayanamsha::BabylonianBritton,
        Ayanamsha::ValensMoon,
        Ayanamsha::Lahiri1940,
        Ayanamsha::LahiriVp285,
        Ayanamsha::KrishnamurtiVp291,
        Ayanamsha::LahiriIcrc,
        Ayanamsha::J2000,
        Ayanamsha::B1950,
    ];
    let _ = (JD_B1950, JD_J1900, JD_J2000);
    primary.iter().map(Ayanamsha::metadata).collect()
}
