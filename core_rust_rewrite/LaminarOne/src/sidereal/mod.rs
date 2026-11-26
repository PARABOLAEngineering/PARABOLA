//! Laminar One Advanced Sidereal Coordinate Transformation Engine (`laminar_one::sidereal`).
//!
//! Exposes precession, nutation, reference frames, projection methods, fixed-star anchors,
//! solar-system invariable plane calculations, matrix-cached batch execution, diagnostics,
//! and reproducibility fingerprinting without breaking existing Swiss Ephemeris outputs.
//!
//! All angular APIs inside this module accept and return **radians** unless explicitly
//! suffixed with `_deg` or `_arcsec`, and use two-part [`JulianDate`] epochs.

pub mod ayanamsha;
pub mod batch;
pub mod config;
pub mod diagnostics;
pub mod frames;
pub mod invariable;
pub mod models;
pub mod nutation;
pub mod precession;
pub mod reference;
pub mod stellar;
pub mod transforms;

#[cfg(test)]
mod tests;

pub use ayanamsha::{builtin_ayanamsha_catalog, Ayanamsha, AyanamshaMetadata, CustomAyanamsha};
pub use batch::{
    calculate_planets_sidereal, calculate_sidereal_into, clear_tls_transform_cache,
    run_sidereal_benchmarks, PreparedSiderealTransform, SiderealBenchmarkEntry,
    SiderealBenchmarkSuiteResult,
};
pub use config::{builtin_sidereal_presets, SiderealConfig, SiderealPreset, SiderealPresetEntry};
pub use diagnostics::{reproducibility_fingerprint, SiderealDiagnosticReport};
pub use frames::{CustomReferenceFrame, ReferenceFrame, RotationMatrix3};
pub use invariable::InvariablePlaneOrientation;
pub use models::{
    nakshatra_from_sidereal_lon_rad, normalize_deg, normalize_rad, signed_angle_diff_rad,
    swiss_ephemeris_version, CartesianPosition, CartesianState, JulianDate, NakshatraInfo,
    SiderealDifference, SiderealError, SphericalPosition, SphericalState, TimeScale, ARCSEC_TO_RAD,
    DEG_TO_RAD, JD_B1950, JD_J1900, JD_J2000, RAD_TO_ARCSEC, RAD_TO_DEG, TWO_PI,
};
pub use nutation::{nutation_model_catalog, NutationAngles, NutationModel, NutationModelMetadata};
pub use precession::{
    precession_model_catalog, CustomPrecessionModel, PrecessionModel, PrecessionModelMetadata,
};
pub use reference::{ExecutionBackend, FrameBiasModel, ProjectionMethod, ScopedSweStateGuard};
pub use stellar::{builtin_stellar_catalog, StellarAnchor, StellarCatalogEntry};
pub use transforms::{
    cartesian_state_to_spherical, cartesian_to_spherical, spherical_state_to_cartesian,
    spherical_to_cartesian, transform_spherical_position, transform_spherical_state,
};

use batch::frame_matrix_from_icrs;

/// Transforms a single spherical coordinate (in **radians**) from tropical ecliptic of date into
/// the sidereal coordinate frame specified by `config`.
pub fn calculate_sidereal(
    position: &SphericalPosition,
    date: JulianDate,
    config: &SiderealConfig,
) -> Result<SphericalPosition, SiderealError> {
    crate::ensure_ephe_blob_mounted();
    let prep = PreparedSiderealTransform::prepare(date, config)?;
    prep.apply_position(*position)
}

/// Transforms a full 6D spherical state (position + `rad/day` speeds) into `config`'s frame.
pub fn calculate_sidereal_state(
    state: &SphericalState,
    date: JulianDate,
    config: &SiderealConfig,
) -> Result<SphericalState, SiderealError> {
    crate::ensure_ephe_blob_mounted();
    let prep = PreparedSiderealTransform::prepare(date, config)?;
    prep.apply_state(*state)
}

/// Batch transformation reusing precomputed/cached 3×3 transformation matrices across all positions.
pub fn calculate_sidereal_batch(
    positions: &[SphericalPosition],
    date: JulianDate,
    config: &SiderealConfig,
) -> Result<Vec<SphericalPosition>, SiderealError> {
    crate::ensure_ephe_blob_mounted();
    if positions.is_empty() {
        PreparedSiderealTransform::prepare(date, config)?;
        return Ok(Vec::new());
    }
    let mut out = vec![
        SphericalPosition {
            longitude: 0.0,
            latitude: 0.0,
            distance: 1.0,
        };
        positions.len()
    ];
    calculate_sidereal_into(positions, &mut out, date, config)?;
    Ok(out)
}

/// Evaluates the ayanamsha zero-point offset in **radians** at `date` under `config`.
pub fn calculate_ayanamsha(
    date: JulianDate,
    config: &SiderealConfig,
) -> Result<f64, SiderealError> {
    crate::ensure_ephe_blob_mounted();
    let prep = PreparedSiderealTransform::prepare(date, config)?;
    Ok(prep.ayanamsha_rad)
}

/// Transforms a Cartesian position vector from frame `from` to frame `to` at `date` (TT/UT
/// using default Vondrák 2011 / IAU 2000B models).
pub fn transform_frame(
    position: &CartesianPosition,
    date: JulianDate,
    from: ReferenceFrame,
    to: ReferenceFrame,
) -> Result<CartesianPosition, SiderealError> {
    transform_frame_with_models(
        position,
        date,
        from,
        to,
        &PrecessionModel::Iau2006,
        NutationModel::Iau2000A,
        FrameBiasModel::Iau2006,
    )
}

/// Transforms a Cartesian position vector between two [`ReferenceFrame`]s using explicit
/// precession, nutation, and frame-bias models.
pub fn transform_frame_with_models(
    position: &CartesianPosition,
    date: JulianDate,
    from: ReferenceFrame,
    to: ReferenceFrame,
    precession: &PrecessionModel,
    nutation: NutationModel,
    bias: FrameBiasModel,
) -> Result<CartesianPosition, SiderealError> {
    if !position.x.is_finite() || !position.y.is_finite() || !position.z.is_finite() {
        return Err(SiderealError::InvalidCoordinates(
            "Cartesian position contains non-finite value".to_string(),
        ));
    }
    if from == to {
        return Ok(*position);
    }
    let date_tt = date.ut_to_tt();
    let icrs_from_m = frame_matrix_from_icrs(date, date_tt, &from, precession, nutation, bias)?;
    let from_to_icrs = icrs_from_m.inverse_orthogonal()?;
    let icrs_to_m = frame_matrix_from_icrs(date, date_tt, &to, precession, nutation, bias)?;
    let composite = icrs_to_m.mul_mat(&from_to_icrs);
    Ok(composite.mul_vec(*position))
}

/// Compares two sidereal configurations on the same tropical position at `date`, returning exact
/// longitudinal, latitudinal, speed, and 3D spherical separation deltas in radians.
pub fn compare_sidereal_configs(
    position: &SphericalPosition,
    date: JulianDate,
    a: &SiderealConfig,
    b: &SiderealConfig,
) -> Result<SiderealDifference, SiderealError> {
    let prep_a = PreparedSiderealTransform::prepare(date, a)?;
    let prep_b = PreparedSiderealTransform::prepare(date, b)?;

    let out_a = prep_a.apply_position(*position)?;
    let out_b = prep_b.apply_position(*position)?;

    let dummy_state = SphericalState {
        position: *position,
        lon_speed: 1.0 * DEG_TO_RAD,
        lat_speed: 0.0,
        dist_speed: 0.0,
    };
    let state_a = prep_a.apply_state(dummy_state)?;
    let state_b = prep_b.apply_state(dummy_state)?;

    Ok(SiderealDifference {
        longitude_delta: signed_angle_diff_rad(out_b.longitude, out_a.longitude),
        latitude_delta: out_b.latitude - out_a.latitude,
        speed_delta: state_b.lon_speed - state_a.lon_speed,
        angular_separation: out_a.angular_separation(out_b),
    })
}

/// Returns complete diagnostic metadata and reproducibility fingerprint for `(date, config)`.
pub fn diagnose_sidereal_config(
    date: JulianDate,
    config: &SiderealConfig,
) -> Result<SiderealDiagnosticReport, SiderealError> {
    let prep = PreparedSiderealTransform::prepare(date, config)?;
    let flags = match config.backend {
        ExecutionBackend::SwissEphCompat => crate::bindings::SEFLG_SWIEPH as i32,
        _ => (crate::bindings::SEFLG_SWIEPH | crate::bindings::SEFLG_SPEED) as i32,
    };
    Ok(prep.diagnostic_report(flags))
}
