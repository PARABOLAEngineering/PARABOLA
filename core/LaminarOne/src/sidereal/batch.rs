//! Cached transformation matrices, high-throughput batch API, DE441 sidereal ephemeris
//! integration, and benchmark suite (§10).

use rayon::prelude::*;
use serde::{Deserialize, Serialize};
use std::cell::RefCell;
use std::os::raw::c_char;
use std::time::Instant;

use crate::bindings::{
    swe_calc_ut, SEFLG_EQUATORIAL, SEFLG_ICRS, SEFLG_J2000, SEFLG_NONUT, SEFLG_SIDEREAL,
    SEFLG_SPEED, SEFLG_SWIEPH, SEFLG_XYZ, SE_MOON, SE_SATURN, SE_SIDBIT_ECL_DATE,
    SE_SIDBIT_ECL_T0, SE_SIDBIT_SSY_PLANE, SE_SIDBIT_USER_UT, SE_SUN,
};
use crate::sidereal::ayanamsha::Ayanamsha;
use crate::sidereal::config::SiderealConfig;
use crate::sidereal::diagnostics::{build_diagnostic_report, SiderealDiagnosticReport};
use crate::sidereal::frames::{ReferenceFrame, RotationMatrix3};
use crate::sidereal::invariable::{
    compute_instantaneous_invariable_plane, fixed_invariable_orientation,
    fixed_invariable_sidereal_matrix_from_j2000_equator, InvariablePlaneOrientation,
};
use crate::sidereal::models::{
    normalize_rad, signed_angle_diff_rad, JulianDate, SiderealError, SphericalPosition,
    SphericalState, DEG_TO_RAD, JD_B1950, JD_J2000, RAD_TO_DEG,
};
use crate::sidereal::nutation::NutationModel;
use crate::sidereal::precession::PrecessionModel;
use crate::sidereal::reference::{
    ExecutionBackend, FrameBiasModel, ProjectionMethod, ScopedSweStateGuard, SweModelTuple,
};
use crate::sidereal::transforms::{
    cartesian_to_spherical, spherical_state_to_cartesian, spherical_to_cartesian,
    transform_spherical_position, transform_spherical_state,
};

/// Cached precomputed transformation payload for one `(JulianDate, SiderealConfig)` pair.
///
/// Computing precession/nutation/invariable matrices and ayanamsha zero points **once** per
/// chart/epoch and reusing them across all planets, asteroids, stars, houses, lots, and
/// million-element batches eliminates redundant matrix & trig work.
#[derive(Debug, Clone)]
pub struct PreparedSiderealTransform {
    pub date: JulianDate,
    pub date_tt: JulianDate,
    pub date_ut: JulianDate,
    pub matrix_ecliptic_of_date_to_target: RotationMatrix3,
    pub matrix_icrs_to_target: RotationMatrix3,
    pub ayanamsha_rad: f64,
    pub ayanamsha_speed_rad_day: f64,
    pub post_longitude_offset_rad: f64,
    pub post_longitude_rate_rad_day: f64,
    pub warnings: Vec<String>,
    pub invariable_plane: Option<InvariablePlaneOrientation>,
    pub config: SiderealConfig,
}

const TLS_MATRIX_CACHE_CAP: usize = 32;

thread_local! {
    static TLS_TRANSFORM_CACHE: RefCell<Vec<(u64, PreparedSiderealTransform)>> =
        RefCell::new(Vec::with_capacity(TLS_MATRIX_CACHE_CAP));
}

fn cache_key(date: JulianDate, config: &SiderealConfig) -> u64 {
    let mut h: u64 = 0xcbf29ce484222325;
    let mut feed = |bytes: &[u8]| {
        for &b in bytes {
            h ^= b as u64;
            h = h.wrapping_mul(0x100000001b3);
        }
    };
    feed(&date.day.to_bits().to_le_bytes());
    feed(&date.fraction.to_bits().to_le_bytes());
    config.write_canonical_to(&mut feed);
    h
}

/// Clears the thread-local prepared sidereal matrix cache on the calling thread.
pub fn clear_tls_transform_cache() {
    TLS_TRANSFORM_CACHE.with(|c| c.borrow_mut().clear());
}

impl PreparedSiderealTransform {
    /// Builds (or fetches from the thread-local cache) the transformation matrices and zero points
    /// for `(date, config)` after strict validation.
    pub fn prepare(date: JulianDate, config: &SiderealConfig) -> Result<Self, SiderealError> {
        let warnings = config.validate(Some(date))?;
        let key = cache_key(date, config);
        if let Some(hit) = TLS_TRANSFORM_CACHE.with(|cell| {
            let cache = cell.borrow();
            cache
                .iter()
                .rev()
                .find(|(k, p)| *k == key && p.date == date && p.config == *config)
                .map(|(_, p)| p.clone())
        }) {
            return Ok(hit);
        }

        let date_tt = config.to_tt(date);
        let date_ut = config.to_ut(date);

        let ecl_date_to_icrs = ecliptic_of_date_to_icrs_matrix(
            date_tt,
            &config.precession,
            config.nutation,
            config.frame_bias,
        );
        let mut icrs_to_target = frame_matrix_from_icrs(
            date_ut,
            date_tt,
            &config.frame,
            &config.precession,
            config.nutation,
            config.frame_bias,
        )?;

        let mut ayanamsha_rad = config.ayanamsha.evaluate_rad(
            date_ut,
            &config.precession,
            config.nutation,
            config.projection,
        )?;
        let dt_eps = 1e-3;
        let date_ut_prev = JulianDate::new(date_ut.day, date_ut.fraction - dt_eps);
        let aya_prev = config
            .ayanamsha
            .evaluate_rad(
                date_ut_prev,
                &config.precession,
                config.nutation,
                config.projection,
            )
            .unwrap_or(ayanamsha_rad);
        let ayanamsha_speed_rad_day = signed_angle_diff_rad(ayanamsha_rad, aya_prev) / dt_eps;

        let mut post_longitude_offset_rad = ayanamsha_rad;
        let mut post_longitude_rate_rad_day = ayanamsha_speed_rad_day;
        let mut invariable_plane = None;

        // Specialize Reference-Frame realizations for Fixed Epoch & Solar-System Invariable Plane:
        match &config.frame {
            ReferenceFrame::FixedEpoch(_)
            | ReferenceFrame::J2000
            | ReferenceFrame::B1950 => {
                // Determine t0 and offset on t0:
                let (t0_tt, ayan_t0_rad) = resolve_epoch_zero_point(&config.frame, &config.ayanamsha, date_ut, &config.precession, config.nutation, config.projection)?;
                let target_epoch_mat = ecliptic_of_date_to_icrs_matrix(
                    t0_tt,
                    &config.precession,
                    NutationModel::None,
                    config.frame_bias,
                )
                .transpose();
                icrs_to_target = RotationMatrix3::rot_z(ayan_t0_rad).mul_mat(&target_epoch_mat);
                ayanamsha_rad = ayan_t0_rad;
                post_longitude_offset_rad = 0.0; // already baked into R_z(ayan_t0)
                post_longitude_rate_rad_day = 0.0;
            }
            ReferenceFrame::SolarSystemInvariable => {
                let (t0_tt, ayan_t0_rad) = if let Some((t0, is_ut, _off)) = config.ayanamsha.epoch_offset_spec() {
                    let t0_tt_val = if is_ut { t0.ut_to_tt() } else { t0 };
                    let t0_ut_val = if is_ut { t0 } else { t0.tt_to_ut() };
                    let eff_ayan = config.ayanamsha.evaluate_rad(
                        t0_ut_val,
                        &config.precession,
                        NutationModel::None,
                        ProjectionMethod::TraditionalAyanamshaSubtraction,
                    )?;
                    (t0_tt_val, eff_ayan)
                } else {
                    let eff_ayan = config.ayanamsha.evaluate_rad(
                        date_ut,
                        &config.precession,
                        NutationModel::None,
                        ProjectionMethod::TraditionalAyanamshaSubtraction,
                    )?;
                    (date_tt, eff_ayan)
                };
                let j2k_eq_to_invar = fixed_invariable_sidereal_matrix_from_j2000_equator(
                    t0_tt,
                    ayan_t0_rad,
                    &config.precession,
                );
                let bias = PrecessionModel::frame_bias_gcrs_to_j2000(config.frame_bias);
                icrs_to_target = j2k_eq_to_invar.mul_mat(&bias);
                invariable_plane = Some(fixed_invariable_orientation(t0_tt, ayan_t0_rad, &config.precession));
                post_longitude_offset_rad = 0.0;
                post_longitude_rate_rad_day = 0.0;
            }
            ReferenceFrame::ExperimentalInstantaneousInvariable => {
                let (t0_tt, ayan_t0_rad) = if let Some((t0, is_ut, _off)) = config.ayanamsha.epoch_offset_spec() {
                    let t0_tt_val = if is_ut { t0.ut_to_tt() } else { t0 };
                    let t0_ut_val = if is_ut { t0 } else { t0.tt_to_ut() };
                    let eff_ayan = config.ayanamsha.evaluate_rad(
                        t0_ut_val,
                        &config.precession,
                        NutationModel::None,
                        ProjectionMethod::TraditionalAyanamshaSubtraction,
                    )?;
                    (t0_tt_val, eff_ayan)
                } else {
                    let eff_ayan = config.ayanamsha.evaluate_rad(
                        date_ut,
                        &config.precession,
                        NutationModel::None,
                        ProjectionMethod::TraditionalAyanamshaSubtraction,
                    )?;
                    (date_tt, eff_ayan)
                };
                let (j2k_eq_to_invar, orient) = compute_instantaneous_invariable_plane(
                    date_ut,
                    t0_tt,
                    ayan_t0_rad,
                    &config.precession,
                )?;
                let bias = PrecessionModel::frame_bias_gcrs_to_j2000(config.frame_bias);
                icrs_to_target = j2k_eq_to_invar.mul_mat(&bias);
                invariable_plane = Some(orient);
                post_longitude_offset_rad = 0.0;
                post_longitude_rate_rad_day = 0.0;
            }
            ReferenceFrame::Galactic | ReferenceFrame::Custom(_) => {
                // Galactic/custom frames remain pure zero-point-unshifted coordinate frames
                // unless user explicitly specifies a custom zero-point offset in CustomAyanamsha.
                if !matches!(config.ayanamsha, Ayanamsha::Custom(_)) {
                    post_longitude_offset_rad = 0.0;
                    post_longitude_rate_rad_day = 0.0;
                }
            }
            ReferenceFrame::EclipticOfDate | ReferenceFrame::MeanEclipticOfDate => {}
        }

        let matrix_ecliptic_of_date_to_target = icrs_to_target.mul_mat(&ecl_date_to_icrs);

        let prepared = Self {
            date,
            date_tt,
            date_ut,
            matrix_ecliptic_of_date_to_target,
            matrix_icrs_to_target: icrs_to_target,
            ayanamsha_rad,
            ayanamsha_speed_rad_day,
            post_longitude_offset_rad,
            post_longitude_rate_rad_day,
            warnings,
            invariable_plane,
            config: config.clone(),
        };

        TLS_TRANSFORM_CACHE.with(|cell| {
            let mut cache = cell.borrow_mut();
            if cache.len() >= TLS_MATRIX_CACHE_CAP {
                cache.remove(0);
            }
            cache.push((key, prepared.clone()));
        });

        Ok(prepared)
    }

    /// Transforms an input tropical ecliptic-of-date spherical position into this sidereal frame.
    #[inline]
    pub fn apply_position(&self, pos: SphericalPosition) -> Result<SphericalPosition, SiderealError> {
        if self.is_direct_ecliptic_subtraction() {
            return SphericalPosition::new(
                pos.longitude - self.post_longitude_offset_rad,
                pos.latitude,
                pos.distance,
            );
        }
        transform_spherical_position(
            pos,
            &self.matrix_ecliptic_of_date_to_target,
            self.post_longitude_offset_rad,
        )
    }

    /// Transforms an input 6D tropical ecliptic-of-date state into this sidereal frame.
    #[inline]
    pub fn apply_state(&self, state: SphericalState) -> Result<SphericalState, SiderealError> {
        if self.is_direct_ecliptic_subtraction() {
            return Ok(SphericalState {
                position: SphericalPosition::new(
                    state.position.longitude - self.post_longitude_offset_rad,
                    state.position.latitude,
                    state.position.distance,
                )?,
                lon_speed: state.lon_speed - self.post_longitude_rate_rad_day,
                lat_speed: state.lat_speed,
                dist_speed: state.dist_speed,
            });
        }
        transform_spherical_state(
            state,
            &self.matrix_ecliptic_of_date_to_target,
            self.post_longitude_offset_rad,
            self.post_longitude_rate_rad_day,
        )
    }

    /// Transforms an ICRS J2000 Cartesian 6-state (such as DE441 raw coordinates) directly into
    /// this target sidereal spherical state using only ONE 3×3 matrix multiply.
    #[inline]
    pub fn apply_icrs_cartesian_state(
        &self,
        state: crate::sidereal::models::CartesianState,
    ) -> Result<SphericalState, SiderealError> {
        let rotated = self.matrix_icrs_to_target.apply_state(state);
        let mut sph = crate::sidereal::transforms::cartesian_state_to_spherical(rotated)?;
        if self.post_longitude_offset_rad != 0.0 {
            sph.position.longitude =
                normalize_rad(sph.position.longitude - self.post_longitude_offset_rad);
            sph.lon_speed -= self.post_longitude_rate_rad_day;
        }
        Ok(sph)
    }

    #[inline]
    fn is_direct_ecliptic_subtraction(&self) -> bool {
        matches!(
            self.config.frame,
            ReferenceFrame::EclipticOfDate | ReferenceFrame::MeanEclipticOfDate
        ) && matches!(
            self.config.projection,
            ProjectionMethod::TraditionalAyanamshaSubtraction
                | ProjectionMethod::EclipticOfDateConsistent
                | ProjectionMethod::FixedStarBound
        )
    }

    /// Builds a [`SiderealDiagnosticReport`] for this prepared transformation.
    pub fn diagnostic_report(&self, calculation_flags: i32) -> SiderealDiagnosticReport {
        build_diagnostic_report(
            self.date,
            calculation_flags,
            &self.config,
            self.ayanamsha_rad,
            &self.matrix_icrs_to_target,
            self.warnings.clone(),
            self.invariable_plane.clone(),
        )
    }
}

fn resolve_epoch_zero_point(
    frame: &ReferenceFrame,
    ayanamsha: &Ayanamsha,
    _date_ut: JulianDate,
    precession: &PrecessionModel,
    _nutation: NutationModel,
    _projection: ProjectionMethod,
) -> Result<(JulianDate, f64), SiderealError> {
    match frame {
        ReferenceFrame::J2000 => {
            let t0 = JulianDate::j2000();
            let offset = if matches!(ayanamsha, Ayanamsha::J2000) {
                0.0
            } else {
                ayanamsha.evaluate_rad(
                    t0.tt_to_ut(),
                    precession,
                    NutationModel::None,
                    ProjectionMethod::TraditionalAyanamshaSubtraction,
                )?
            };
            Ok((t0, offset))
        }
        ReferenceFrame::B1950 => {
            let t0 = JulianDate::b1950();
            let offset = if matches!(ayanamsha, Ayanamsha::B1950) {
                0.0
            } else {
                ayanamsha.evaluate_rad(
                    t0.tt_to_ut(),
                    precession,
                    NutationModel::None,
                    ProjectionMethod::TraditionalAyanamshaSubtraction,
                )?
            };
            Ok((t0, offset))
        }
        ReferenceFrame::FixedEpoch(t0) => {
            let t0_tt = *t0;
            let offset = ayanamsha.evaluate_rad(
                t0_tt.tt_to_ut(),
                precession,
                NutationModel::None,
                ProjectionMethod::TraditionalAyanamshaSubtraction,
            )?;
            Ok((t0_tt, offset))
        }
        _ => Ok((JulianDate::j2000(), 0.0)),
    }
}

/// Computes `(Mean or True) Ecliptic of date_tt -> ICRS` matrix.
fn ecliptic_of_date_to_icrs_matrix(
    date_tt: JulianDate,
    prec: &PrecessionModel,
    nut: NutationModel,
    bias: FrameBiasModel,
) -> RotationMatrix3 {
    let mean_eps = prec.mean_obliquity_rad(date_tt);
    let true_eps = if nut == NutationModel::None {
        mean_eps
    } else {
        mean_eps + nut.evaluate(date_tt, prec).delta_eps_rad
    };
    let b = PrecessionModel::frame_bias_gcrs_to_j2000(bias);
    let p = prec.matrix_j2000_to_date_equatorial(date_tt);
    let n = nut.matrix_mean_to_true_equatorial(date_tt, mean_eps, prec);
    let icrs_to_ecl = RotationMatrix3::rot_x(true_eps).mul_mat(&n.mul_mat(&p.mul_mat(&b)));
    icrs_to_ecl.transpose()
}

/// Computes `ICRS -> Target ReferenceFrame` rotation matrix.
pub fn frame_matrix_from_icrs(
    date_ut: JulianDate,
    date_tt: JulianDate,
    frame: &ReferenceFrame,
    prec: &PrecessionModel,
    nut: NutationModel,
    bias: FrameBiasModel,
) -> Result<RotationMatrix3, SiderealError> {
    let b = PrecessionModel::frame_bias_gcrs_to_j2000(bias);
    Ok(match frame {
        ReferenceFrame::EclipticOfDate => {
            let eff_nut = if nut == NutationModel::None {
                NutationModel::Iau2000B
            } else {
                nut
            };
            ecliptic_of_date_to_icrs_matrix(date_tt, prec, eff_nut, bias).transpose()
        }
        ReferenceFrame::MeanEclipticOfDate => {
            ecliptic_of_date_to_icrs_matrix(date_tt, prec, NutationModel::None, bias).transpose()
        }
        ReferenceFrame::J2000 => {
            let eps2000 = prec.mean_obliquity_rad(JulianDate::j2000());
            RotationMatrix3::rot_x(eps2000).mul_mat(&b)
        }
        ReferenceFrame::B1950 => ecliptic_of_date_to_icrs_matrix(
            JulianDate::b1950(),
            &PrecessionModel::LegacyIau1976,
            NutationModel::None,
            FrameBiasModel::None,
        )
        .transpose(),
        ReferenceFrame::FixedEpoch(t0) => ecliptic_of_date_to_icrs_matrix(
            *t0,
            prec,
            NutationModel::None,
            bias,
        )
        .transpose(),
        ReferenceFrame::SolarSystemInvariable => {
            let eps2000 = prec.mean_obliquity_rad(JulianDate::j2000());
            crate::sidereal::invariable::fixed_invariable_matrix_from_j2000_equator(eps2000)
                .mul_mat(&b)
        }
        ReferenceFrame::ExperimentalInstantaneousInvariable => {
            let (m, _) = compute_instantaneous_invariable_plane(
                date_ut,
                JulianDate::j2000(),
                0.0,
                prec,
            )?;
            m.mul_mat(&b)
        }
        ReferenceFrame::Galactic => {
            ReferenceFrame::j2000_equatorial_to_galactic_matrix().mul_mat(&b)
        }
        ReferenceFrame::Custom(c) => {
            let eps2000 = prec.mean_obliquity_rad(JulianDate::j2000());
            RotationMatrix3::rot_z(c.argument_offset_rad)
                .mul_mat(&RotationMatrix3::rot_x(c.inclination_rad))
                .mul_mat(&RotationMatrix3::rot_z(c.ascending_node_rad))
                .mul_mat(&RotationMatrix3::rot_x(eps2000))
                .mul_mat(&b)
        }
    })
}

/// Transforms a batch of spherical positions into caller-provided `out` slice with zero
/// per-element heap allocation and Rayon parallel chunking for large arrays (`>= 4096`).
pub fn calculate_sidereal_into(
    positions: &[SphericalPosition],
    out: &mut [SphericalPosition],
    date: JulianDate,
    config: &SiderealConfig,
) -> Result<(), SiderealError> {
    if out.len() < positions.len() {
        return Err(SiderealError::InvalidCoordinates(format!(
            "Output slice length {} is smaller than input length {}",
            out.len(),
            positions.len()
        )));
    }
    let prep = PreparedSiderealTransform::prepare(date, config)?;
    let n = positions.len();
    if n == 0 {
        return Ok(());
    }

    let mat = prep.matrix_ecliptic_of_date_to_target;
    let offset = prep.post_longitude_offset_rad;
    let direct = prep.is_direct_ecliptic_subtraction();

    if direct {
        for (src, dst) in positions.iter().zip(out.iter_mut()) {
            *dst = SphericalPosition::new(src.longitude - offset, src.latitude, src.distance)?;
        }
        return Ok(());
    }

    if n < 4096 {
        for (src, dst) in positions.iter().zip(out.iter_mut()) {
            *dst = transform_spherical_position(*src, &mat, offset)?;
        }
        return Ok(());
    }

    // Parallel SIMD-friendly chunk loop for large ephemeris grids (e.g. 1,000,000 positions):
    let chunk_size = 4096usize;
    let err_found: Option<SiderealError> = positions
        .par_chunks(chunk_size)
        .zip(out.par_chunks_mut(chunk_size))
        .map(|(src_chunk, dst_chunk)| {
            for (src, dst) in src_chunk.iter().zip(dst_chunk.iter_mut()) {
                match transform_spherical_position(*src, &mat, offset) {
                    Ok(v) => *dst = v,
                    Err(e) => return Some(e),
                }
            }
            None
        })
        .find_any(|r| r.is_some())
        .flatten();

    if let Some(e) = err_found {
        return Err(e);
    }
    Ok(())
}

/// Fetches geocentric planetary states once from DE441 (`swe_calc_ut` in tropical true or
/// ICRS) and transforms every requested body through a validated [`SiderealConfig`].
pub fn calculate_planets_sidereal(
    date: JulianDate,
    body_ids: &[i32],
    config: &SiderealConfig,
) -> Result<Vec<(i32, SphericalState)>, SiderealError> {
    let prep = PreparedSiderealTransform::prepare(date, config)?;
    let jd_ut = prep.date_ut.to_f64();

    let mut out = Vec::with_capacity(body_ids.len());
    let mut serr = [0 as c_char; 256];
    let base_iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    let prec_code = config.precession.swe_code();
    let nut_code = config.nutation.swe_code();

    if config.backend == ExecutionBackend::LegacyCompat {
        if let Some(p_code) = prec_code {
            let mut sid_mode = config.ayanamsha.preset_id();
            match config.projection {
                ProjectionMethod::EclipticOfDateConsistent => {
                    sid_mode |= SE_SIDBIT_ECL_DATE as i32
                }
                ProjectionMethod::ReferenceEpochProjection => sid_mode |= SE_SIDBIT_ECL_T0 as i32,
                ProjectionMethod::SolarSystemPlaneProjection => {
                    sid_mode |= SE_SIDBIT_SSY_PLANE as i32
                }
                _ => {}
            }
            let (t0, ayan_deg) = if let Ayanamsha::Custom(ref c) = config.ayanamsha {
                if c.epoch_is_ut {
                    sid_mode |= SE_SIDBIT_USER_UT as i32;
                }
                (c.reference_epoch.to_f64(), c.reference_offset * RAD_TO_DEG)
            } else {
                (0.0, 0.0)
            };
            let _guard = ScopedSweStateGuard::enter(
                SweModelTuple {
                    prec_long: p_code,
                    prec_short: p_code,
                    nut: nut_code.unwrap_or(4),
                    bias: config.frame_bias.swe_code(),
                },
                sid_mode,
                t0,
                ayan_deg,
            );
            let mut iflag = base_iflag | (SEFLG_SIDEREAL as i32);
            if config.nutation == NutationModel::None {
                iflag |= SEFLG_NONUT as i32;
            }
            for &id in body_ids {
                let mut xx = [0.0f64; 6];
                serr[0] = 0;
                let rc =
                    unsafe { swe_calc_ut(jd_ut, id, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
                if rc < 0 {
                    continue;
                }
                out.push((
                    id,
                    SphericalState::from_degrees(xx[0], xx[1], xx[2], xx[3], xx[4], xx[5])?,
                ));
            }
            return Ok(out);
        }
    }

    let icrs_iflag = (SEFLG_SWIEPH
        | SEFLG_SPEED
        | SEFLG_J2000
        | SEFLG_ICRS
        | SEFLG_EQUATORIAL
        | SEFLG_XYZ) as i32;
    let _guard = ScopedSweStateGuard::with_models(SweModelTuple {
        prec_long: prec_code.unwrap_or(9),
        prec_short: prec_code.unwrap_or(9),
        nut: nut_code.unwrap_or(4),
        bias: config.frame_bias.swe_code(),
    });
    let ecl_iflag = if config.nutation == NutationModel::None {
        base_iflag | (SEFLG_NONUT as i32)
    } else {
        base_iflag
    };

    for &id in body_ids {
        let mut xx = [0.0f64; 6];
        serr[0] = 0;
        let is_ecl_analytic = (10..=13).contains(&id);
        if is_ecl_analytic || (prep.is_direct_ecliptic_subtraction() && prec_code.is_some()) {
            let rc =
                unsafe { swe_calc_ut(jd_ut, id, ecl_iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            if rc < 0 {
                continue;
            }
            let trop = SphericalState::from_degrees(xx[0], xx[1], xx[2], xx[3], xx[4], xx[5])?;
            out.push((id, prep.apply_state(trop)?));
        } else {
            let rc =
                unsafe { swe_calc_ut(jd_ut, id, icrs_iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
            if rc < 0 {
                continue;
            }
            let icrs = crate::sidereal::models::CartesianState {
                position: crate::sidereal::models::CartesianPosition {
                    x: xx[0],
                    y: xx[1],
                    z: xx[2],
                },
                vx: xx[3],
                vy: xx[4],
                vz: xx[5],
            };
            out.push((id, prep.apply_icrs_cartesian_state(icrs)?));
        }
    }
    Ok(out)
}

/// Benchmarks all 7 workloads required by spec §10.4 and returns real measured durations.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SiderealBenchmarkEntry {
    pub name: String,
    pub iterations: usize,
    pub total_ms: f64,
    pub per_op_ns: f64,
    pub throughput_ops_sec: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SiderealBenchmarkSuiteResult {
    pub benchmarks: Vec<SiderealBenchmarkEntry>,
}

pub fn run_sidereal_benchmarks() -> SiderealBenchmarkSuiteResult {
    let mut results = Vec::with_capacity(7);
    let jd = JulianDate::from_f64(2460000.5);
    let cfg = SiderealConfig::from_preset(
        crate::sidereal::config::SiderealPreset::ModernIau2006A,
        Ayanamsha::Lahiri,
    );
    let pos0 = SphericalPosition::from_degrees(145.32, 1.25, 1.0).unwrap();

    // 1. Single-position transformation (warm cache, 10,000 repeats for stable timing)
    clear_tls_transform_cache();
    let _ = crate::sidereal::calculate_sidereal(&pos0, jd, &cfg);
    let n1 = 10_000usize;
    let t1 = Instant::now();
    let mut sink = 0.0f64;
    for _ in 0..n1 {
        if let Ok(r) = crate::sidereal::calculate_sidereal(&pos0, jd, &cfg) {
            sink += r.longitude;
        }
    }
    let dt1 = t1.elapsed().as_secs_f64();
    results.push(make_bench("1. Single-position transform (warm)", n1, dt1, sink));

    // 2. Ten-position chart transformation (1,000 repeats)
    let chart_pos: Vec<SphericalPosition> = (0..10)
        .map(|i| SphericalPosition::from_degrees((i as f64) * 33.7, (i as f64) * 0.4 - 2.0, 1.0 + i as f64 * 0.2).unwrap())
        .collect();
    let mut chart_out = vec![pos0; 10];
    let n2 = 1_000usize;
    let t2 = Instant::now();
    for _ in 0..n2 {
        let _ = calculate_sidereal_into(&chart_pos, &mut chart_out, jd, &cfg);
        sink += chart_out[0].longitude;
    }
    let dt2 = t2.elapsed().as_secs_f64();
    results.push(make_bench("2. 10-position chart transform (cached)", n2, dt2, sink));

    // 3. 1,000-position batch (matrix pipeline via Invariable frame)
    let invar_cfg = SiderealConfig::from_preset(
        crate::sidereal::config::SiderealPreset::SolarSystemInvariablePlane,
        Ayanamsha::FaganBradley,
    );
    let batch_1k: Vec<SphericalPosition> = (0..1_000)
        .map(|i| SphericalPosition::from_degrees((i as f64 * 0.36) % 360.0, ((i % 20) as f64 - 10.0) * 0.3, 1.0).unwrap())
        .collect();
    let mut out_1k = vec![pos0; 1_000];
    let n3 = 50usize;
    let t3 = Instant::now();
    for _ in 0..n3 {
        let _ = calculate_sidereal_into(&batch_1k, &mut out_1k, jd, &invar_cfg);
        sink += out_1k[999].longitude;
    }
    let dt3 = t3.elapsed().as_secs_f64();
    results.push(make_bench("3. 1,000-position 3D frame batch", n3, dt3, sink));

    // 4. 1,000,000-position batch (Rayon parallel + zero-alloc output buffer)
    let batch_1m: Vec<SphericalPosition> = (0..1_000_000)
        .map(|i| SphericalPosition {
            longitude: (i as f64) * 1e-5,
            latitude: 0.02 * ((i % 7) as f64 - 3.0),
            distance: 1.0,
        })
        .collect();
    let mut out_1m = vec![pos0; 1_000_000];
    let t4 = Instant::now();
    let _ = calculate_sidereal_into(&batch_1m, &mut out_1m, jd, &invar_cfg);
    sink += out_1m[500_000].longitude;
    let dt4 = t4.elapsed().as_secs_f64();
    results.push(make_bench("4. 1,000,000-position parallel 3D batch", 1_000_000, dt4, sink));

    // 5. Multi-epoch chart calculation (10 epochs x 10 planets from DE441)
    let body_ids = [
        SE_SUN as i32,
        SE_MOON as i32,
        2, 3, 4, 5,
        SE_SATURN as i32,
        7, 8, 9,
    ];
    let t5 = Instant::now();
    for k in 0..10 {
        let e = JulianDate::from_f64(2415020.0 + (k as f64) * 5000.0);
        if let Ok(rows) = calculate_planets_sidereal(e, &body_ids, &cfg) {
            sink += rows.len() as f64;
        }
    }
    let dt5 = t5.elapsed().as_secs_f64();
    results.push(make_bench("5. Multi-epoch DE441 chart (10 epochs x 10 bodies)", 10, dt5, sink));

    // 6. Ayanamsha calculation across 6,000 days
    let t6 = Instant::now();
    for d in 0..6_000 {
        if let Ok(a) = crate::sidereal::calculate_ayanamsha(JulianDate::from_f64(2451545.0 + d as f64), &cfg) {
            sink += a;
        }
    }
    let dt6 = t6.elapsed().as_secs_f64();
    results.push(make_bench("6. Ayanamsha sweep (6,000 daily epochs)", 6_000, dt6, sink));

    // 7. Multi-config comparison across 5 ayanamshas/models
    let cfgs = [
        SiderealConfig::from_short_spec("lahiri").unwrap(),
        SiderealConfig::from_short_spec("fagan").unwrap(),
        SiderealConfig::from_short_spec("raman").unwrap(),
        SiderealConfig::from_short_spec("true_citra").unwrap(),
        SiderealConfig::from_short_spec("invariable").unwrap(),
    ];
    let t7 = Instant::now();
    for c in &cfgs {
        for other in &cfgs {
            if let Ok(diff) = crate::sidereal::compare_sidereal_configs(&pos0, jd, c, other) {
                sink += diff.angular_separation;
            }
        }
    }
    let dt7 = t7.elapsed().as_secs_f64();
    results.push(make_bench("7. Multi-config 5x5 matrix comparison", 25, dt7, sink));

    std::hint::black_box(sink);
    SiderealBenchmarkSuiteResult { benchmarks: results }
}

fn make_bench(name: &str, iterations: usize, total_s: f64, _sink: f64) -> SiderealBenchmarkEntry {
    let safe_s = total_s.max(1e-9);
    let ops = iterations.max(1) as f64;
    SiderealBenchmarkEntry {
        name: name.to_string(),
        iterations,
        total_ms: total_s * 1000.0,
        per_op_ns: (total_s * 1e9) / ops,
        throughput_ops_sec: ops / safe_s,
    }
}

/// Ensures `DEG_TO_RAD`, `spherical_state_to_cartesian`, `spherical_to_cartesian`, and
/// `cartesian_to_spherical` stay available inside `batch.rs` for batch helpers.
pub(crate) fn _keep_imports() {
    let _ = (DEG_TO_RAD, JD_B1950, JD_J2000, spherical_to_cartesian, spherical_state_to_cartesian, cartesian_to_spherical);
}
