//! Validated sidereal engine configuration types and presets (§7).
//!
//! Enforces mathematical compatibility between precession, nutation, reference frames,
//! projection conventions, and valid epoch ranges — refusing silent fallbacks.

use serde::{Deserialize, Serialize};

use crate::sidereal::ayanamsha::{Ayanamsha, AyanamshaMetadata, CustomAyanamsha};
use crate::sidereal::frames::ReferenceFrame;
use crate::sidereal::models::{JulianDate, SiderealError, TimeScale, DEG_TO_RAD};
use crate::sidereal::nutation::NutationModel;
use crate::sidereal::precession::PrecessionModel;
use crate::sidereal::reference::{ExecutionBackend, FrameBiasModel, ProjectionMethod};
use crate::sidereal::stellar::StellarAnchor;

/// Curated sidereal configuration presets exposed cleanly in the CLI and GUI dropdown.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SiderealPreset {
    /// legacy ephemeris 2.10.03 default: Vondrák 2011 + IAU 2000B + Traditional Subtraction.
    #[serde(alias = "swissEphDefault")]
    LegacyDefault,
    /// Modern astronomical standard: IAU 2006 + IAU 2000A (P03 adjusted) + Consistent Ecliptic of Date.
    ModernIau2006A,
    /// Long-term deep-time model: Vondrák 2011 + IAU 2000A across ±200 millennia.
    DeepTimeVondrak2011,
    /// Precession-corrected J2000.0 fixed-ecliptic projection (`SE_SIDBIT_ECL_T0` / J2000).
    FixedJ2000Ecliptic,
    /// Fixed Besselian B1950.0 ecliptic projection.
    FixedB1950Ecliptic,
    /// Fixed Solar-System Invariable Plane projection (`SE_SIDBIT_SSY_PLANE`).
    SolarSystemInvariablePlane,
    /// True physical star-locked Chitrapaksha (Spica anchored at 0° Libra via ICRS space motion).
    StarLockedSpica,
    /// Galactic Center (Sgr A*) anchored at 0° Sagittarius.
    StarLockedGalacticCenter,
}

/// Complete, validated configuration specifying a sidereal coordinate convention.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SiderealConfig {
    /// Selected precession theory.
    pub precession: PrecessionModel,
    /// Selected nutation theory.
    pub nutation: NutationModel,
    /// Frame bias between ICRS/GCRS and Mean J2000.0.
    #[serde(default)]
    pub frame_bias: FrameBiasModel,
    /// Ayanamsha zero-point convention.
    #[serde(deserialize_with = "deserialize_ayanamsha")]
    pub ayanamsha: Ayanamsha,
    /// Target celestial reference plane / frame.
    pub frame: ReferenceFrame,
    /// Coordinate projection / zero-point realization method.
    #[serde(default)]
    pub projection: ProjectionMethod,
    /// Interpretation of input [`JulianDate`] (default `UT`).
    #[serde(default)]
    pub time_scale: TimeScale,
    /// Execution backend (`Auto`, `NativeRustMatrix`, or `LegacyCompat`).
    #[serde(default)]
    pub backend: ExecutionBackend,
    /// When `false` (default), epochs outside a model's documented bounds return
    /// [`SiderealError::UnsupportedEpoch`]. When `true`, extrapolations proceed with a diagnostic warning.
    #[serde(default)]
    pub allow_extrapolated_epochs: bool,
    /// Optional human preset tag retained for UI & ledger reproducibility.
    #[serde(default)]
    pub preset_name: Option<String>,
}

/// Resolves `{"kind":"presetId","params":n}` to the named ayanamsha it stands for, so UIs can send
/// a bare preset id and still get the named variant's behaviour (e.g. star locking for True Citra).
fn deserialize_ayanamsha<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Ayanamsha, D::Error> {
    match Ayanamsha::deserialize(d)? {
        Ayanamsha::PresetId(id) => Ayanamsha::from_preset_id(id as i32).map_err(serde::de::Error::custom),
        other => Ok(other),
    }
}

impl Default for SiderealConfig {
    fn default() -> Self {
        Self {
            precession: PrecessionModel::Vondrak2011,
            nutation: NutationModel::Iau2000B,
            frame_bias: FrameBiasModel::Iau2006,
            ayanamsha: Ayanamsha::Lahiri,
            frame: ReferenceFrame::EclipticOfDate,
            projection: ProjectionMethod::TraditionalAyanamshaSubtraction,
            time_scale: TimeScale::Ut,
            backend: ExecutionBackend::Auto,
            allow_extrapolated_epochs: false,
            preset_name: None,
        }
    }
}

impl SiderealConfig {
    /// Builds a validated configuration from a [`SiderealPreset`] and [`Ayanamsha`].
    pub fn from_preset(preset: SiderealPreset, ayanamsha: Ayanamsha) -> Self {
        match preset {
            SiderealPreset::LegacyDefault => Self {
                precession: PrecessionModel::Vondrak2011,
                nutation: NutationModel::Iau2000B,
                frame_bias: FrameBiasModel::Iau2006,
                ayanamsha,
                frame: ReferenceFrame::EclipticOfDate,
                projection: ProjectionMethod::TraditionalAyanamshaSubtraction,
                time_scale: TimeScale::Ut,
                backend: ExecutionBackend::Auto,
                allow_extrapolated_epochs: false,
                preset_name: Some("Reference Standard".to_string()),
            },
            SiderealPreset::ModernIau2006A => Self {
                precession: PrecessionModel::Iau2006,
                nutation: NutationModel::Iau2000A,
                frame_bias: FrameBiasModel::Iau2006,
                ayanamsha,
                frame: ReferenceFrame::EclipticOfDate,
                projection: ProjectionMethod::EclipticOfDateConsistent,
                time_scale: TimeScale::Ut,
                backend: ExecutionBackend::NativeRustMatrix,
                allow_extrapolated_epochs: false,
                preset_name: Some("Modern IAU 2006 / 2000A".to_string()),
            },
            SiderealPreset::DeepTimeVondrak2011 => Self {
                precession: PrecessionModel::Vondrak2011,
                nutation: NutationModel::Iau2000A,
                frame_bias: FrameBiasModel::Iau2006,
                ayanamsha,
                frame: ReferenceFrame::EclipticOfDate,
                projection: ProjectionMethod::EclipticOfDateConsistent,
                time_scale: TimeScale::Ut,
                backend: ExecutionBackend::Auto,
                allow_extrapolated_epochs: false,
                preset_name: Some("Deep-Time Vondrák 2011".to_string()),
            },
            SiderealPreset::FixedJ2000Ecliptic => Self {
                precession: PrecessionModel::Iau2006,
                nutation: NutationModel::None,
                frame_bias: FrameBiasModel::Iau2006,
                ayanamsha,
                frame: ReferenceFrame::J2000,
                projection: ProjectionMethod::ReferenceEpochProjection,
                time_scale: TimeScale::Ut,
                backend: ExecutionBackend::NativeRustMatrix,
                allow_extrapolated_epochs: true,
                preset_name: Some("J2000 Fixed Ecliptic".to_string()),
            },
            SiderealPreset::FixedB1950Ecliptic => Self {
                precession: PrecessionModel::LegacyIau1976,
                nutation: NutationModel::None,
                frame_bias: FrameBiasModel::None,
                ayanamsha,
                frame: ReferenceFrame::B1950,
                projection: ProjectionMethod::ReferenceEpochProjection,
                time_scale: TimeScale::Ut,
                backend: ExecutionBackend::NativeRustMatrix,
                allow_extrapolated_epochs: false,
                preset_name: Some("B1950 Fixed Ecliptic".to_string()),
            },
            SiderealPreset::SolarSystemInvariablePlane => Self {
                precession: PrecessionModel::Vondrak2011,
                nutation: NutationModel::Iau2000B,
                frame_bias: FrameBiasModel::Iau2006,
                ayanamsha,
                frame: ReferenceFrame::SolarSystemInvariable,
                projection: ProjectionMethod::SolarSystemPlaneProjection,
                time_scale: TimeScale::Ut,
                backend: ExecutionBackend::Auto,
                allow_extrapolated_epochs: false,
                preset_name: Some("Solar-System Invariable Plane".to_string()),
            },
            SiderealPreset::StarLockedSpica => Self {
                precession: PrecessionModel::Iau2006,
                nutation: NutationModel::Iau2000A,
                frame_bias: FrameBiasModel::Iau2006,
                ayanamsha: Ayanamsha::TrueChitrapaksha,
                frame: ReferenceFrame::EclipticOfDate,
                projection: ProjectionMethod::FixedStarBound,
                time_scale: TimeScale::Ut,
                backend: ExecutionBackend::Auto,
                allow_extrapolated_epochs: false,
                preset_name: Some("Star-Locked Spica (True Citra)".to_string()),
            },
            SiderealPreset::StarLockedGalacticCenter => Self {
                precession: PrecessionModel::Iau2006,
                nutation: NutationModel::Iau2000A,
                frame_bias: FrameBiasModel::Iau2006,
                ayanamsha: Ayanamsha::Custom(Box::new(CustomAyanamsha {
                    reference_epoch: JulianDate::j2000(),
                    epoch_is_ut: false,
                    reference_offset: 0.0,
                    reference_frame: ReferenceFrame::EclipticOfDate,
                    model: PrecessionModel::Iau2006,
                    stellar_anchor: Some(StellarAnchor::GalacticCenterSgrA),
                    star_target_longitude_rad: Some(240.0 * DEG_TO_RAD),
                    metadata: AyanamshaMetadata {
                        key: "sgr_a_star_locked".to_string(),
                        name: "Galactic Center 0° Sagittarius (Sgr A*)".to_string(),
                        description: "Sgr A* VLBI position propagated and locked at 0° Sagittarius.".to_string(),
                        source: Some("Reid & Brunthaler / ICRS".to_string()),
                        reference_epoch: Some(JulianDate::j2000()),
                        reference_offset_deg: Some(0.0),
                        preset_id: None,
                        stellar_anchor: Some("Galactic Center (Sgr A*)".to_string()),
                        valid_from: None,
                        valid_until: None,
                    },
                })),
                frame: ReferenceFrame::EclipticOfDate,
                projection: ProjectionMethod::FixedStarBound,
                time_scale: TimeScale::Ut,
                backend: ExecutionBackend::NativeRustMatrix,
                allow_extrapolated_epochs: false,
                preset_name: Some("Star-Locked Galactic Center".to_string()),
            },
        }
    }

    /// Parses short preset or ayanamsha CLI/intent identifiers such as `"lahiri"`, `"fagan"`,
    /// `"invariable"`, `"iau2006"`, `"j2000"`, `"vondrak"`, `"true_citra"`.
    pub fn from_short_spec(spec: &str) -> Result<Self, SiderealError> {
        let trimmed = spec.trim();
        let norm = trimmed.to_ascii_lowercase().replace(['-', ' '], "_");
        match norm.as_str() {
            "iau2006" | "iau2006a" | "modern" => {
                return Ok(Self::from_preset(
                    SiderealPreset::ModernIau2006A,
                    Ayanamsha::Lahiri,
                ));
            }
            "vondrak" | "deep_time" | "vondrak2011" => {
                return Ok(Self::from_preset(
                    SiderealPreset::DeepTimeVondrak2011,
                    Ayanamsha::Lahiri,
                ));
            }
            "invariable" | "ssy_plane" | "solar_system_plane" => {
                return Ok(Self::from_preset(
                    SiderealPreset::SolarSystemInvariablePlane,
                    Ayanamsha::FaganBradley,
                ));
            }
            "j2000_fixed" => {
                return Ok(Self::from_preset(
                    SiderealPreset::FixedJ2000Ecliptic,
                    Ayanamsha::Lahiri,
                ));
            }
            "b1950_fixed" => {
                return Ok(Self::from_preset(
                    SiderealPreset::FixedB1950Ecliptic,
                    Ayanamsha::FaganBradley,
                ));
            }
            "spica_locked" => {
                return Ok(Self::from_preset(
                    SiderealPreset::StarLockedSpica,
                    Ayanamsha::TrueChitrapaksha,
                ));
            }
            "galcent_locked" | "sgr_a" => {
                return Ok(Self::from_preset(
                    SiderealPreset::StarLockedGalacticCenter,
                    Ayanamsha::GalacticCenter0Sag,
                ));
            }
            _ => {}
        }

        if let Some(ayan) = Ayanamsha::parse_key(trimmed) {
            return Ok(match ayan {
                Ayanamsha::J2000 => Self::from_preset(SiderealPreset::FixedJ2000Ecliptic, ayan),
                Ayanamsha::B1950 => Self::from_preset(SiderealPreset::FixedB1950Ecliptic, ayan),
                Ayanamsha::TrueChitrapaksha
                | Ayanamsha::TrueRevati
                | Ayanamsha::TruePushya
                | Ayanamsha::TrueMula => Self {
                    projection: ProjectionMethod::FixedStarBound,
                    ..Self::from_preset(SiderealPreset::LegacyDefault, ayan)
                },
                other => Self::from_preset(SiderealPreset::LegacyDefault, other),
            });
        }

        Err(SiderealError::InvalidConfiguration(format!(
            "Unknown sidereal preset or ayanamsha '{spec}'"
        )))
    }

    /// Validates internal mathematical consistency and documented epoch limits.
    /// Returns a list of explicit diagnostic warnings (if any) on success, or an explicit [`SiderealError`].
    pub fn validate(&self, date: Option<JulianDate>) -> Result<Vec<String>, SiderealError> {
        let mut warnings = Vec::new();

        // 1. Precession + Nutation model pairing compatibility:
        self.nutation
            .is_compatible_with(&self.precession)
            .map_err(SiderealError::IncompatibleModels)?;

        // 2. Reference frame vs Nutation consistency:
        match (&self.frame, self.nutation) {
            (ReferenceFrame::MeanEclipticOfDate, n) if n != NutationModel::None => {
                return Err(SiderealError::IncompatibleModels(
                    "MeanEclipticOfDate excludes nutation; set nutation to NutationModel::None or choose EclipticOfDate.".to_string(),
                ));
            }
            (ReferenceFrame::EclipticOfDate, NutationModel::None) => {
                return Err(SiderealError::IncompatibleModels(
                    "True EclipticOfDate requires an active nutation model; select MeanEclipticOfDate for nutation-free calculations.".to_string(),
                ));
            }
            _ => {}
        }

        // 3. Projection method vs Reference frame consistency:
        match (&self.frame, self.projection) {
            (
                ReferenceFrame::SolarSystemInvariable
                | ReferenceFrame::ExperimentalInstantaneousInvariable,
                p,
            ) if p != ProjectionMethod::SolarSystemPlaneProjection => {
                return Err(SiderealError::IncompatibleModels(format!(
                    "{} requires ProjectionMethod::SolarSystemPlaneProjection",
                    self.frame.label()
                )));
            }
            (f, ProjectionMethod::SolarSystemPlaneProjection)
                if !matches!(
                    f,
                    ReferenceFrame::SolarSystemInvariable
                        | ReferenceFrame::ExperimentalInstantaneousInvariable
                ) =>
            {
                return Err(SiderealError::IncompatibleModels(
                    "ProjectionMethod::SolarSystemPlaneProjection requires ReferenceFrame::SolarSystemInvariable or ExperimentalInstantaneousInvariable".to_string(),
                ));
            }
            (ReferenceFrame::J2000 | ReferenceFrame::B1950 | ReferenceFrame::FixedEpoch(_), ProjectionMethod::TraditionalAyanamshaSubtraction) => {
                return Err(SiderealError::IncompatibleModels(
                    "Fixed-epoch frames require ProjectionMethod::ReferenceEpochProjection rather than ecliptic-of-date ayanamsha subtraction".to_string(),
                ));
            }
            _ => {}
        }

        if matches!(
            self.frame,
            ReferenceFrame::ExperimentalInstantaneousInvariable
        ) {
            warnings.push(
                "Using EXPERIMENTAL instantaneous DE441 barycentric angular-momentum plane instead of fixed Souami & Souchay invariable plane.".to_string(),
            );
        }

        // 4. Epoch validation:
        if let Some(d) = date {
            if !d.is_finite() {
                return Err(SiderealError::InvalidCoordinates(
                    "JulianDate is non-finite".to_string(),
                ));
            }
            let d_tt = match self.time_scale {
                TimeScale::Ut => d.ut_to_tt(),
                TimeScale::Tt => d,
            };
            if let Some(w) = self
                .precession
                .validate_epoch(d_tt, self.allow_extrapolated_epochs)?
            {
                warnings.push(w);
            }
            if let ReferenceFrame::FixedEpoch(ref t0) = self.frame {
                if !t0.is_finite() {
                    return Err(SiderealError::InvalidConfiguration(
                        "ReferenceFrame::FixedEpoch contains non-finite JulianDate".to_string(),
                    ));
                }
            }
        }

        // 5. Custom ayanamsha finite check:
        if let Ayanamsha::Custom(ref c) = self.ayanamsha {
            if !c.reference_epoch.is_finite() || !c.reference_offset.is_finite() {
                return Err(SiderealError::InvalidConfiguration(
                    "CustomAyanamsha contains non-finite epoch or offset".to_string(),
                ));
            }
        }

        Ok(warnings)
    }

    /// Appends a deterministic canonical byte encoding of the full configuration
    /// (preserving IEEE-754 float bit patterns and enum variants) for matrix caching
    /// and reproducibility fingerprinting without requiring `serde_json`.
    pub fn write_canonical_bytes(&self, out: &mut Vec<u8>) {
        self.write_canonical_to(&mut |slice| out.extend_from_slice(slice));
    }

    /// Streams canonical configuration bytes into any caller-supplied sink (`Vec<u8>`, stack hasher, etc.)
    /// without allocating.
    pub fn write_canonical_to(&self, sink: &mut impl FnMut(&[u8])) {
        fn push_str(sink: &mut impl FnMut(&[u8]), s: &str) {
            sink(&(s.len() as u32).to_le_bytes());
            sink(s.as_bytes());
        }
        fn push_jd(sink: &mut impl FnMut(&[u8]), jd: JulianDate) {
            sink(&jd.day.to_bits().to_le_bytes());
            sink(&jd.fraction.to_bits().to_le_bytes());
        }
        fn push_frame(sink: &mut impl FnMut(&[u8]), f: &ReferenceFrame) {
            match f {
                ReferenceFrame::EclipticOfDate => sink(&[0]),
                ReferenceFrame::MeanEclipticOfDate => sink(&[1]),
                ReferenceFrame::J2000 => sink(&[2]),
                ReferenceFrame::B1950 => sink(&[3]),
                ReferenceFrame::FixedEpoch(jd) => {
                    sink(&[4]);
                    push_jd(sink, *jd);
                }
                ReferenceFrame::SolarSystemInvariable => sink(&[5]),
                ReferenceFrame::ExperimentalInstantaneousInvariable => sink(&[6]),
                ReferenceFrame::Galactic => sink(&[7]),
                ReferenceFrame::Custom(c) => {
                    sink(&[8]);
                    push_str(sink, &c.name);
                    sink(&c.ascending_node_rad.to_bits().to_le_bytes());
                    sink(&c.inclination_rad.to_bits().to_le_bytes());
                    sink(&c.argument_offset_rad.to_bits().to_le_bytes());
                }
            }
        }
        fn push_prec(sink: &mut impl FnMut(&[u8]), p: &PrecessionModel) {
            match p {
                PrecessionModel::Vondrak2011 => sink(&[0]),
                PrecessionModel::Iau2006 => sink(&[1]),
                PrecessionModel::Iau2000 => sink(&[2]),
                PrecessionModel::LegacyIau1976 => sink(&[3]),
                PrecessionModel::Laskar1986 => sink(&[4]),
                PrecessionModel::Custom(c) => {
                    sink(&[5]);
                    push_str(sink, &c.name);
                    for slice in [
                        &c.zeta_arcsec_poly,
                        &c.z_arcsec_poly,
                        &c.theta_arcsec_poly,
                        &c.eps_arcsec_poly,
                    ] {
                        sink(&(slice.len() as u32).to_le_bytes());
                        for v in slice {
                            sink(&v.to_bits().to_le_bytes());
                        }
                    }
                    sink(&c.valid_from_year.to_bits().to_le_bytes());
                    sink(&c.valid_until_year.to_bits().to_le_bytes());
                }
            }
        }

        push_prec(sink, &self.precession);
        sink(&[match self.nutation {
            NutationModel::Iau2000A => 0,
            NutationModel::Iau2000B => 1,
            NutationModel::Iau1980 => 2,
            NutationModel::None => 3,
        }]);
        sink(&[match self.frame_bias {
            FrameBiasModel::Iau2006 => 0,
            FrameBiasModel::Iau2000 => 1,
            FrameBiasModel::None => 2,
        }]);
        push_str(sink, &self.ayanamsha.canonical_key());
        sink(&self.ayanamsha.preset_id().to_le_bytes());
        if let Ayanamsha::Custom(c) = &self.ayanamsha {
            push_jd(sink, c.reference_epoch);
            sink(&[u8::from(c.epoch_is_ut)]);
            sink(&c.reference_offset.to_bits().to_le_bytes());
            push_frame(sink, &c.reference_frame);
            push_prec(sink, &c.model);
            if let Some(ref star) = c.stellar_anchor {
                sink(&[1]);
                push_str(sink, &star.catalog_entry().key);
                let se = star.catalog_entry();
                sink(&se.ra_j2000_rad.to_bits().to_le_bytes());
                sink(&se.dec_j2000_rad.to_bits().to_le_bytes());
                sink(&se.pm_ra_cosdec_mas_yr.to_bits().to_le_bytes());
                sink(&se.pm_dec_mas_yr.to_bits().to_le_bytes());
            } else {
                sink(&[0]);
            }
            sink(
                &c.star_target_longitude_rad
                    .unwrap_or(0.0)
                    .to_bits()
                    .to_le_bytes(),
            );
        }
        push_frame(sink, &self.frame);
        sink(&[match self.projection {
            ProjectionMethod::TraditionalAyanamshaSubtraction => 0,
            ProjectionMethod::EclipticOfDateConsistent => 1,
            ProjectionMethod::ReferenceEpochProjection => 2,
            ProjectionMethod::FixedStarBound => 3,
            ProjectionMethod::SolarSystemPlaneProjection => 4,
        }]);
        sink(&[match self.time_scale {
            TimeScale::Ut => 0,
            TimeScale::Tt => 1,
        }]);
        sink(&[match self.backend {
            ExecutionBackend::Auto => 0,
            ExecutionBackend::NativeRustMatrix => 1,
            ExecutionBackend::LegacyCompat => 2,
        }]);
        sink(&[u8::from(self.allow_extrapolated_epochs)]);
    }

    /// Ensures the active ephemeris date is in TT given `time_scale`.
    #[inline]
    pub fn to_tt(&self, date: JulianDate) -> JulianDate {
        match self.time_scale {
            TimeScale::Ut => date.ut_to_tt(),
            TimeScale::Tt => date,
        }
    }

    /// Ensures the active ephemeris date is in UT given `time_scale`.
    #[inline]
    pub fn to_ut(&self, date: JulianDate) -> JulianDate {
        match self.time_scale {
            TimeScale::Ut => date,
            TimeScale::Tt => date.tt_to_ut(),
        }
    }
}

/// Summary descriptor for built-in presets exported to CLI/UI.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SiderealPresetEntry {
    pub id: String,
    pub label: String,
    pub summary: String,
    pub config: SiderealConfig,
}

/// Returns curated presets ready for the "Advanced Sidereal Options" UI & CLI.
pub fn builtin_sidereal_presets(ayanamsha: Ayanamsha) -> Vec<SiderealPresetEntry> {
    vec![
        SiderealPresetEntry {
            id: "swiss_eph_default".to_string(),
            label: "Reference Standard".to_string(),
            summary: "Vondrák 2011 · IAU 2000B · Traditional Ecliptic of Date".to_string(),
            config: SiderealConfig::from_preset(SiderealPreset::LegacyDefault, ayanamsha.clone()),
        },
        SiderealPresetEntry {
            id: "modern_iau2006a".to_string(),
            label: "Modern IAU 2006 / 2000A (P03)".to_string(),
            summary: "IAU 2006 P03 · IAU 2000A (P03) · Consistent 3D Matrix".to_string(),
            config: SiderealConfig::from_preset(SiderealPreset::ModernIau2006A, ayanamsha.clone()),
        },
        SiderealPresetEntry {
            id: "deep_time_vondrak".to_string(),
            label: "Deep-Time Vondrák 2011 (±200k yr)".to_string(),
            summary: "Vondrák 2011 · IAU 2000A · Extended DE441 Paleoclimate/Historical".to_string(),
            config: SiderealConfig::from_preset(SiderealPreset::DeepTimeVondrak2011, ayanamsha.clone()),
        },
        SiderealPresetEntry {
            id: "fixed_j2000".to_string(),
            label: "Fixed J2000.0 Ecliptic".to_string(),
            summary: "IAU 2006 · Zero Nutation · Projected onto J2000.0 Ecliptic".to_string(),
            config: SiderealConfig::from_preset(SiderealPreset::FixedJ2000Ecliptic, ayanamsha.clone()),
        },
        SiderealPresetEntry {
            id: "fixed_b1950".to_string(),
            label: "Fixed B1950.0 Ecliptic".to_string(),
            summary: "IAU 1976 · Zero Nutation · Projected onto B1950.0 Ecliptic".to_string(),
            config: SiderealConfig::from_preset(SiderealPreset::FixedB1950Ecliptic, ayanamsha.clone()),
        },
        SiderealPresetEntry {
            id: "solar_system_invariable".to_string(),
            label: "Solar-System Invariable Plane".to_string(),
            summary: "Souami & Souchay 2012 Invariable Plane (SE_SIDBIT_SSY_PLANE)".to_string(),
            config: SiderealConfig::from_preset(SiderealPreset::SolarSystemInvariablePlane, ayanamsha),
        },
        SiderealPresetEntry {
            id: "star_locked_spica".to_string(),
            label: "Star-Locked Spica (True Chitrapaksha)".to_string(),
            summary: "IAU 2006/2000A · α Vir ICRS Space Motion pinned at 0° Libra".to_string(),
            config: SiderealConfig::from_preset(SiderealPreset::StarLockedSpica, Ayanamsha::TrueChitrapaksha),
        },
        SiderealPresetEntry {
            id: "star_locked_galcent".to_string(),
            label: "Star-Locked Galactic Center (Sgr A*)".to_string(),
            summary: "IAU 2006/2000A · Sgr A* VLBI Position pinned at 0° Sagittarius".to_string(),
            config: SiderealConfig::from_preset(SiderealPreset::StarLockedGalacticCenter, Ayanamsha::GalacticCenter0Sag),
        },
    ]
}
