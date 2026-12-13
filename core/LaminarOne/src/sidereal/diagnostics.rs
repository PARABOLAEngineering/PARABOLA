//! Diagnostic reporting and deterministic reproducibility fingerprinting (§11.2–11.3).

use serde::{Deserialize, Serialize};

use crate::get_ephemeris_blob_info;
use crate::sidereal::ayanamsha::AyanamshaMetadata;
use crate::sidereal::config::SiderealConfig;
use crate::sidereal::frames::RotationMatrix3;
use crate::sidereal::invariable::InvariablePlaneOrientation;
use crate::sidereal::models::{swiss_ephemeris_version, JulianDate, RAD_TO_DEG};
use crate::sidereal::precession::PrecessionModelMetadata;

/// Schema version tag included in every sidereal reproducibility fingerprint.
pub const SIDEREAL_FINGERPRINT_SCHEMA: &str = "L1SID-v1";

/// Detailed diagnostic & provenance report for a sidereal transformation (§11.2).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SiderealDiagnosticReport {
    pub ephemeris: String,
    pub ephemeris_version: String,
    pub de_file_identifier: String,
    pub de_epoch_range: String,
    pub precession_model: PrecessionModelMetadata,
    pub nutation_model: String,
    pub frame_bias_model: String,
    pub ayanamsha: AyanamshaMetadata,
    pub ayanamsha_deg: f64,
    pub ayanamsha_rad: f64,
    pub reference_frame: String,
    pub projection_method: String,
    pub reference_epoch: JulianDate,
    pub calculation_flags: Vec<String>,
    pub input_time_scale: String,
    pub output_coordinate_system: String,
    pub numerical_precision: String,
    pub matrix_orthogonality_error: f64,
    pub matrix_determinant: f64,
    pub supported_epoch_range: String,
    pub warnings: Vec<String>,
    pub invariable_plane: Option<InvariablePlaneOrientation>,
    pub reproducibility_fingerprint: String,
}

/// Computes a stable, cross-platform 128-bit canonical fingerprint digest (`L1SID-v1-<32hex>`)
/// derived from the exact two-part Julian Date bits, ephemeris backend, calculation flags,
/// full [`SiderealConfig`], and model/catalog versions.
pub fn reproducibility_fingerprint(
    date: JulianDate,
    calculation_flags: i32,
    config: &SiderealConfig,
) -> String {
    let mut bytes = Vec::with_capacity(256);
    bytes.extend_from_slice(SIDEREAL_FINGERPRINT_SCHEMA.as_bytes());
    bytes.extend_from_slice(b"|SE:");
    bytes.extend_from_slice(swiss_ephemeris_version().as_bytes());
    bytes.extend_from_slice(b"|DE441|jd:");
    bytes.extend_from_slice(&date.day.to_bits().to_le_bytes());
    bytes.extend_from_slice(&date.fraction.to_bits().to_le_bytes());
    bytes.extend_from_slice(b"|flags:");
    bytes.extend_from_slice(&calculation_flags.to_le_bytes());
    bytes.extend_from_slice(b"|cfg:");
    config.write_canonical_bytes(&mut bytes);

    // Two independent 64-bit FNV-1a / SplitMix accumulators -> 128-bit collision-resistant tag
    // with zero extra crate dependencies inside `laminar_one`.
    let mut h1: u64 = 0xcbf29ce484222325;
    let mut h2: u64 = 0x9e3779b97f4a7c15;
    for (idx, &b) in bytes.iter().enumerate() {
        h1 ^= b as u64;
        h1 = h1.wrapping_mul(0x100000001b3);
        h2 ^= (b as u64).wrapping_add((idx as u64).wrapping_mul(0x517cc1b727220a95));
        h2 = h2.wrapping_mul(0xbf58476d1ce4e5b9).rotate_left(17);
    }
    h1 ^= h1 >> 30;
    h1 = h1.wrapping_mul(0xbf58476d1ce4e5b9);
    h1 ^= h1 >> 27;
    h2 ^= h2 >> 31;
    h2 = h2.wrapping_mul(0x94d049bb133111eb);
    h2 ^= h2 >> 29;
    format!("{SIDEREAL_FINGERPRINT_SCHEMA}-{h1:016x}{h2:016x}")
}

/// Assembles a [`SiderealDiagnosticReport`] given prepared frame metadata.
#[allow(clippy::too_many_arguments)]
pub fn build_diagnostic_report(
    date: JulianDate,
    calculation_flags: i32,
    config: &SiderealConfig,
    ayanamsha_rad: f64,
    matrix: &RotationMatrix3,
    warnings: Vec<String>,
    invariable_plane: Option<InvariablePlaneOrientation>,
) -> SiderealDiagnosticReport {
    let blob = get_ephemeris_blob_info();
    let prec_meta = config.precession.metadata();
    let ayan_meta = config.ayanamsha.metadata();

    let mut flags = vec![format!("0x{:08x}", calculation_flags)];
    if !blob.loaded {
        flags.push("FALLBACK_MOSHIER_NO_BLOB".to_string());
    } else {
        flags.push("SEFLG_SWIEPH_DE441".to_string());
    }
    flags.push(format!("BACKEND_{:?}", config.backend).to_uppercase());
    flags.push(format!("PROJ_{:?}", config.projection).to_uppercase());

    SiderealDiagnosticReport {
        ephemeris: "LaminarOne Clean-Room (DE441)".to_string(),
        ephemeris_version: swiss_ephemeris_version(),
        de_file_identifier: if blob.loaded {
            format!("DE441 embedded/mmap blob ({} entries, {:.1} MB)", blob.entry_count, blob.size_bytes as f64 / (1024.0 * 1024.0))
        } else {
            "Moshier analytical fallback (no DE441 blob loaded)".to_string()
        },
        de_epoch_range: format!("{} .. {} CE", blob.start_year, blob.end_year),
        supported_epoch_range: format!(
            "{:.0} .. {:.0} CE",
            prec_meta.valid_from_year, prec_meta.valid_until_year
        ),
        precession_model: prec_meta,
        nutation_model: config.nutation.label().to_string(),
        frame_bias_model: format!("{:?}", config.frame_bias),
        ayanamsha: ayan_meta,
        ayanamsha_deg: ayanamsha_rad * RAD_TO_DEG,
        ayanamsha_rad,
        reference_frame: config.frame.label(),
        projection_method: config.projection.label().to_string(),
        reference_epoch: date,
        calculation_flags: flags,
        input_time_scale: format!("{:?}", config.time_scale),
        output_coordinate_system: format!(
            "Spherical Sidereal ({}, radians internal)",
            config.frame.label()
        ),
        numerical_precision: "IEEE-754 f64 (53-bit significand, two-part JulianDate)".to_string(),
        matrix_orthogonality_error: matrix.orthogonality_error(),
        matrix_determinant: matrix.determinant(),
        warnings,
        invariable_plane,
        reproducibility_fingerprint: reproducibility_fingerprint(date, calculation_flags, config),
    }
}
