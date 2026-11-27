//! Precession models, model registry with documented epoch bounds, and pure-Rust / SwissEph
//! 3×3 precession rotation matrices.
//!
//! Supported models:
//! - [`PrecessionModel::Vondrak2011`]: Long-term precession (Vondrák, Capitaine & Wallace 2011,
//!   valid across `[-200,000, +200,000]` years from J2000.0; delegates to SwissEph 2.10.03).
//! - [`PrecessionModel::Iau2006`]: IAU 2006 P03 precession (Capitaine et al. 2003, pure Rust).
//! - [`PrecessionModel::Iau2000`]: IAU 2000 precession (Mathews/Lieske, pure Rust).
//! - [`PrecessionModel::LegacyIau1976`]: Lieske et al. (1977/1979) historical compatibility model.
//! - [`PrecessionModel::Laskar1986`]: Laskar (1986) / Bretagnon-Francou 10th-order polynomial (±10 kyr).
//! - [`PrecessionModel::Custom`]: User-defined polynomial precession with explicit epoch bounds.
//!
//! Note: Owen (1990) is intentionally omitted until independently validated reference test vectors
//! are incorporated.

use serde::{Deserialize, Serialize};

use crate::bindings::{
    SEMOD_PREC_IAU_1976, SEMOD_PREC_IAU_2000, SEMOD_PREC_IAU_2006, SEMOD_PREC_LASKAR_1986,
    SEMOD_PREC_VONDRAK_2011,
};
use crate::sidereal::frames::RotationMatrix3;
use crate::sidereal::models::{
    JulianDate, SiderealError, ARCSEC_TO_RAD, DAYS_PER_JULIAN_CENTURY, DEG_TO_RAD, JD_J2000,
    RAD_TO_ARCSEC,
};
use crate::sidereal::reference::FrameBiasModel;

/// User-defined polynomial precession model specified around J2000.0 in Julian centuries `T`.
///
/// Equatorial Euler angles `(zeta_A, z_A, theta_A)` in arcseconds and mean obliquity `eps_A` in
/// arcseconds are evaluated as `c0 + c1*T + c2*T^2 + c3*T^3 + ...` with Horner's rule.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CustomPrecessionModel {
    pub name: String,
    pub zeta_arcsec_poly: Vec<f64>,
    pub z_arcsec_poly: Vec<f64>,
    pub theta_arcsec_poly: Vec<f64>,
    pub eps_arcsec_poly: Vec<f64>,
    pub valid_from_year: f64,
    pub valid_until_year: f64,
}

/// Precession models supported by the Laminar One sidereal engine.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
#[serde(tag = "kind", content = "params", rename_all = "camelCase")]
pub enum PrecessionModel {
    /// Vondrák, Capitaine & Wallace (2011), valid ±200 millennia.
    #[default]
    Vondrak2011,
    /// IAU 2006 P03 modern standard (Capitaine et al. 2003).
    Iau2006,
    /// IAU 2000 precession expressions.
    Iau2000,
    /// Lieske et al. (1977) legacy model (for historical compatibility).
    LegacyIau1976,
    /// Laskar (1986) long-term polynomial (±10,000 years around J2000).
    Laskar1986,
    /// Custom user-defined polynomial precession with explicit epoch range metadata.
    Custom(CustomPrecessionModel),
}

/// Registry metadata describing a precession model's capabilities and supported epoch span.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PrecessionModelMetadata {
    pub id: String,
    pub name: String,
    pub citation: String,
    pub valid_from_year: f64,
    pub valid_until_year: f64,
    pub default_frame_bias: FrameBiasModel,
    pub recommended_nutation: String,
    pub notes: String,
}

fn eval_poly_horner(coeffs_asc: &[f64], t: f64) -> f64 {
    let mut acc = 0.0;
    for &c in coeffs_asc.iter().rev() {
        acc = acc * t + c;
    }
    acc
}

impl PrecessionModel {
    /// Returns documented metadata and valid epoch bounds from the model registry.
    pub fn metadata(&self) -> PrecessionModelMetadata {
        match self {
            Self::Vondrak2011 => PrecessionModelMetadata {
                id: "Vondrak2011".to_string(),
                name: "Vondrák, Capitaine & Wallace (2011)".to_string(),
                citation: "A&A 534, A22 (2011)".to_string(),
                valid_from_year: -198_000.0,
                valid_until_year: 202_000.0,
                default_frame_bias: FrameBiasModel::Iau2006,
                recommended_nutation: "Iau2000A".to_string(),
                notes: "Primary long-term precession model matching IAU 2006 near J2000 and bounded over ±200 kyr.".to_string(),
            },
            Self::Iau2006 => PrecessionModelMetadata {
                id: "Iau2006".to_string(),
                name: "IAU 2006 P03 (Capitaine et al.)".to_string(),
                citation: "Capitaine, Wallace & Chapront, A&A 412, 567 (2003); IAU 2006 Res. B1".to_string(),
                valid_from_year: -1_000.0,
                valid_until_year: 3_000.0,
                default_frame_bias: FrameBiasModel::Iau2006,
                recommended_nutation: "Iau2000A".to_string(),
                notes: "Modern contemporary reference precession; pair with IAU 2000A (+P03 adjustment) for sub-mas accuracy.".to_string(),
            },
            Self::Iau2000 => PrecessionModelMetadata {
                id: "Iau2000".to_string(),
                name: "IAU 2000".to_string(),
                citation: "Mathews, Herring & Buffett (2002) / Astronomical Almanac 2006 B28".to_string(),
                valid_from_year: 1_000.0,
                valid_until_year: 3_000.0,
                default_frame_bias: FrameBiasModel::Iau2000,
                recommended_nutation: "Iau2000A".to_string(),
                notes: "Distinguished from IAU 2000A nutation; transitional precession prior to P03.".to_string(),
            },
            Self::LegacyIau1976 => PrecessionModelMetadata {
                id: "LegacyIau1976".to_string(),
                name: "Legacy IAU 1976 (Lieske)".to_string(),
                citation: "Lieske et al., A&A 58, 1–16 (1977)".to_string(),
                valid_from_year: 1_800.0,
                valid_until_year: 2_200.0,
                default_frame_bias: FrameBiasModel::None,
                recommended_nutation: "Iau1980".to_string(),
                notes: "FK5-era equatorial precession maintained for historical ephemeris reproduction.".to_string(),
            },
            Self::Laskar1986 => PrecessionModelMetadata {
                id: "Laskar1986".to_string(),
                name: "Laskar (1986) 10th-Order".to_string(),
                citation: "Laskar, A&A 157, 59–70 (1986); Bretagnon & Francou (1988)".to_string(),
                valid_from_year: -8_000.0,
                valid_until_year: 12_000.0,
                default_frame_bias: FrameBiasModel::Iau2006,
                recommended_nutation: "Iau2000B".to_string(),
                notes: "10th-degree ecliptic/planetary precession polynomial valid over ±10,000 years around J2000.".to_string(),
            },
            Self::Custom(c) => PrecessionModelMetadata {
                id: "Custom".to_string(),
                name: format!("Custom ({})", c.name),
                citation: "User-defined polynomial precession".to_string(),
                valid_from_year: c.valid_from_year,
                valid_until_year: c.valid_until_year,
                default_frame_bias: FrameBiasModel::Iau2006,
                recommended_nutation: "Iau2000B".to_string(),
                notes: "User-supplied equatorial precession and obliquity polynomials.".to_string(),
            },
        }
    }

    /// Swiss Ephemeris `SEMOD_PREC_*` constant when mapped, or `None` for custom pure-Rust models.
    pub fn swe_code(&self) -> Option<u32> {
        match self {
            Self::Vondrak2011 => Some(SEMOD_PREC_VONDRAK_2011),
            Self::Iau2006 => Some(SEMOD_PREC_IAU_2006),
            Self::Iau2000 => Some(SEMOD_PREC_IAU_2000),
            Self::LegacyIau1976 => Some(SEMOD_PREC_IAU_1976),
            Self::Laskar1986 => Some(SEMOD_PREC_LASKAR_1986),
            Self::Custom(_) => None,
        }
    }

    /// Validates that `date_tt` falls within the documented operating interval of this model.
    pub fn validate_epoch(
        &self,
        date_tt: JulianDate,
        allow_extrapolated: bool,
    ) -> Result<Option<String>, SiderealError> {
        let meta = self.metadata();
        let yr = date_tt.approx_julian_year();
        if yr < meta.valid_from_year || yr > meta.valid_until_year {
            let msg = format!(
                "Epoch ~{:.1} CE is outside {} documented range [{:.0}, {:.0}] CE",
                yr, meta.name, meta.valid_from_year, meta.valid_until_year
            );
            if allow_extrapolated {
                Ok(Some(msg))
            } else {
                Err(SiderealError::UnsupportedEpoch(msg))
            }
        } else {
            Ok(None)
        }
    }

    /// Computes Mean Obliquity of the Ecliptic `eps_A` in **radians** at `date_tt`.
    pub fn mean_obliquity_rad(&self, date_tt: JulianDate) -> f64 {
        let t = date_tt.julian_centuries_j2000();
        match self {
            Self::Vondrak2011 => {
                crate::frames::mean_obliquity_rad(date_tt.to_f64(), SEMOD_PREC_VONDRAK_2011 as i32)
            }
            Self::Iau2006 => {
                // Capitaine et al. (2003), A&A 412, 567 (Eq. 38 / P03):
                let arcsec = ((((-4.34e-8 * t - 5.76e-7) * t + 2.0034e-3) * t - 1.831e-4) * t
                    - 46.836769)
                    * t
                    + 84381.406;
                arcsec * ARCSEC_TO_RAD
            }
            Self::Iau2000 => {
                let arcsec = ((1.813e-3 * t - 5.9e-4) * t - 46.84024) * t + 84381.406;
                arcsec * ARCSEC_TO_RAD
            }
            Self::LegacyIau1976 => {
                let arcsec = ((1.813e-3 * t - 5.9e-4) * t - 46.8150) * t + 84381.448;
                arcsec * ARCSEC_TO_RAD
            }
            Self::Laskar1986 => {
                // Laskar (1986) A&A 157, 59 in u = T / 10 (millennia since J2000):
                let u = t / 10.0;
                let arcsec = (((((((((2.45e-10 * u + 5.79e-9) * u + 2.787e-7) * u + 7.12e-7)
                    * u
                    - 3.905e-5)
                    * u
                    - 2.4967e-3)
                    * u
                    - 5.138e-3)
                    * u
                    + 1.99925)
                    * u
                    - 0.0155)
                    * u
                    - 468.093)
                    * u
                    + 84381.448;
                arcsec * ARCSEC_TO_RAD
            }
            Self::Custom(c) => {
                if c.eps_arcsec_poly.is_empty() {
                    84381.406 * ARCSEC_TO_RAD
                } else {
                    eval_poly_horner(&c.eps_arcsec_poly, t) * ARCSEC_TO_RAD
                }
            }
        }
    }

    /// Computes ICRS/GCRS <-> Mean J2000.0 frame-bias matrix (`GCRS -> Mean J2000`).
    ///
    /// Implements the IAU 2006 / Capitaine et al. (2003) frame-bias rotation.
    pub fn frame_bias_gcrs_to_j2000(bias: FrameBiasModel) -> RotationMatrix3 {
        // Orthogonalized GCRS <-> J2000 bias matrix (IERS Conventions 2010, Ch. 5).
        match bias {
            FrameBiasModel::None => RotationMatrix3::identity(),
            FrameBiasModel::Iau2006 => RotationMatrix3 {
                elements: [
                    [0.99999999999999412, 0.00000007078368695, -0.00000008056214212],
                    [-0.00000007078368961, 0.99999999999999700, -0.00000003306427981],
                    [0.00000008056213978, 0.00000003306428553, 0.99999999999999634],
                ],
            }
            .transpose(),
            FrameBiasModel::Iau2000 => RotationMatrix3 {
                elements: [
                    [0.9999999999999942, 0.0000000707827948, -0.0000000805621738],
                    [-0.0000000707827974, 0.9999999999999969, -0.0000000330604088],
                    [0.0000000805621715, 0.0000000330604145, 0.9999999999999962],
                ],
            }
            .transpose(),
        }
    }

    /// Computes the pure equatorial precession matrix transforming **Mean Equator J2000 -> Mean
    /// Equator of `date_tt`** (or inverse if `date_to_j2000` via transpose).
    pub fn matrix_j2000_to_date_equatorial(&self, date_tt: JulianDate) -> RotationMatrix3 {
        let jd = date_tt.to_f64();
        if (jd - JD_J2000).abs() < 1e-13 {
            return RotationMatrix3::identity();
        }
        let t = date_tt.julian_centuries_j2000();

        match self {
            Self::Vondrak2011 => RotationMatrix3 {
                elements: crate::frames::precession_j2000_to_date_matrix(
                    jd,
                    SEMOD_PREC_VONDRAK_2011 as i32,
                ),
            },
            Self::Iau2006 => {
                // Capitaine et al. (2003) P03 equatorial precession Euler angles (arcsec):
                let zeta = (((((-0.0000003173 * t - 0.000005971) * t + 0.01801828) * t
                    + 0.2988499)
                    * t
                    + 2306.083227)
                    * t
                    + 2.650545)
                    * ARCSEC_TO_RAD;
                let z = (((((-0.0000002904 * t - 0.000028596) * t + 0.01826837) * t
                    + 1.0927348)
                    * t
                    + 2306.077181)
                    * t
                    - 2.650545)
                    * ARCSEC_TO_RAD;
                // Capitaine et al. (2003) eq. (40): theta_A t^5 coefficient is -0.0000001274"
                let theta = ((((-0.0000001274 * t - 0.000007089) * t - 0.04182264) * t
                    - 0.4294934)
                    * t
                    + 2004.191903)
                    * t
                    * ARCSEC_TO_RAD;
                euler_z_th_z_matrix(zeta, z, theta)
            }
            Self::Iau2000 => {
                let zeta = (((((-0.0000002 * t - 0.0000327) * t + 0.0179663) * t + 0.3019015)
                    * t
                    + 2306.0809506)
                    * t
                    + 2.5976176)
                    * ARCSEC_TO_RAD;
                // Capitaine et al. (2003) eq. (21): z_A t^4 coefficient is +0.0000470"
                let z = (((((-0.0000003 * t + 0.000047) * t + 0.0182237) * t + 1.0947790) * t
                    + 2306.0803226)
                    * t
                    - 2.5976176)
                    * ARCSEC_TO_RAD;
                let theta = ((((-0.0000001 * t - 0.0000601) * t - 0.0418251) * t - 0.4269353)
                    * t
                    + 2004.1917476)
                    * t
                    * ARCSEC_TO_RAD;
                euler_z_th_z_matrix(zeta, z, theta)
            }
            Self::LegacyIau1976 => {
                // Lieske et al. (1977) A&A 58, 1-16:
                let zeta = ((0.017998 * t + 0.30188) * t + 2306.2181) * t * ARCSEC_TO_RAD;
                let z = ((0.018203 * t + 1.09468) * t + 2306.2181) * t * ARCSEC_TO_RAD;
                let theta = ((-0.041833 * t - 0.42665) * t + 2004.3109) * t * ARCSEC_TO_RAD;
                euler_z_th_z_matrix(zeta, z, theta)
            }
            Self::Laskar1986 => {
                // Laskar (1986) A&A 157, 59 via elementary rotations from J2000 equator to date equator:
                // 1) Equator J2000 -> Ecliptic J2000 (eps0)
                // 2) R_z(W) -> R_x(-incl) -> R_z(-W - pA)
                // 3) Ecliptic of date -> Equator of date (-eps_date)
                let u = t / 10.0;
                const PA_COF: [f64; 10] = [
                    50290.966,
                    111.1971,
                    0.07732,
                    -0.235316,
                    -1.8055e-3,
                    1.7451e-4,
                    1.3095e-5,
                    2.424e-7,
                    -4.759e-8,
                    -8.66e-10,
                ];
                const NODE_COF: [f64; 11] = [
                    3.052112654975,
                    -0.042078604317,
                    7.4394531426e-5,
                    2.75036225e-8,
                    -1.813065896e-7,
                    -3.48388152e-9,
                    6.3190131e-10,
                    7.521313e-12,
                    -1.547021e-12,
                    -2.69151e-15,
                    6.6402e-16,
                ];
                const INCL_COF: [f64; 11] = [
                    0.0,
                    0.002278495537,
                    -1.6242797091e-5,
                    -5.998737027e-7,
                    1.32115526e-9,
                    -5.4000441e-11,
                    2.4650839e-11,
                    2.503410e-13,
                    -8.26287e-14,
                    7.3759e-17,
                    1.2147e-16,
                ];
                let pa = eval_poly_horner(&PA_COF, u) * ARCSEC_TO_RAD * u;
                let w = eval_poly_horner(&NODE_COF, u);
                let incl = eval_poly_horner(&INCL_COF, u);
                let eps0 = self.mean_obliquity_rad(JulianDate::j2000());
                let eps_d = self.mean_obliquity_rad(date_tt);

                RotationMatrix3::rot_x(-eps_d)
                    .mul_mat(&RotationMatrix3::rot_z(-w - pa))
                    .mul_mat(&RotationMatrix3::rot_x(incl))
                    .mul_mat(&RotationMatrix3::rot_z(w))
                    .mul_mat(&RotationMatrix3::rot_x(eps0))
            }
            Self::Custom(c) => {
                let zeta = eval_poly_horner(&c.zeta_arcsec_poly, t) * ARCSEC_TO_RAD;
                let z = eval_poly_horner(&c.z_arcsec_poly, t) * ARCSEC_TO_RAD;
                let theta = eval_poly_horner(&c.theta_arcsec_poly, t) * ARCSEC_TO_RAD;
                euler_z_th_z_matrix(zeta, z, theta)
            }
        }
    }

    /// Computes **Mean Ecliptic J2000 -> Mean Ecliptic of `date_tt`** rotation matrix.
    pub fn matrix_ecliptic_j2000_to_date(&self, date_tt: JulianDate) -> RotationMatrix3 {
        let eps0 = self.mean_obliquity_rad(JulianDate::j2000());
        let eps_d = self.mean_obliquity_rad(date_tt);
        let p_eq = self.matrix_j2000_to_date_equatorial(date_tt);
        RotationMatrix3::rot_x(eps_d)
            .mul_mat(&p_eq)
            .mul_mat(&RotationMatrix3::rot_x(-eps0))
    }

    /// Decomposes GCRS -> Mean Equator of Date into the four Fukushima-Williams angles
    /// `(gamma_bar, phi_bar, psi_bar, eps_a)` in **radians**.
    pub fn fukushima_williams_angles(
        &self,
        date_tt: JulianDate,
        bias: FrameBiasModel,
    ) -> (f64, f64, f64, f64) {
        let eps_a = self.mean_obliquity_rad(date_tt);
        let b = Self::frame_bias_gcrs_to_j2000(bias);
        let p = self.matrix_j2000_to_date_equatorial(date_tt);
        let e = RotationMatrix3::rot_x(eps_a).mul_mat(&p.mul_mat(&b));
        let m = &e.elements;
        let phi_bar = (m[2][0] * m[2][0] + m[2][1] * m[2][1]).sqrt().atan2(m[2][2]);
        let gamma_bar = m[2][0].atan2(-m[2][1]);
        let psi_bar = (-m[0][2]).atan2(m[1][2]);
        (gamma_bar, phi_bar, psi_bar, eps_a)
    }

    /// Computes general precession in longitude from `J2000` to `date_tt` (radians), defined via
    /// the equatorial/ecliptic precession matrix acting on the J2000 vernal equinox.
    pub fn accumulated_precession_rad(&self, date_tt: JulianDate) -> f64 {
        // Precess J2000 vernal point (1, 0, 0) from date back to J2000 or vice versa,
        // or return Laskar/IAU ecliptic precession. Specifically, the longitude of the
        // J2000 vernal equinox on the mean ecliptic of date gives `-p_A` (mod 2pi):
        let e = self.matrix_ecliptic_j2000_to_date(date_tt);
        let p_of_j2000_on_date = e.mul_vec(crate::sidereal::models::CartesianPosition {
            x: 1.0,
            y: 0.0,
            z: 0.0,
        });
        let raw_lon = p_of_j2000_on_date.y.atan2(p_of_j2000_on_date.x);
        raw_lon
    }

    /// Returns clean-room J2000 equatorial precession rotation matrix for compatibility comparison in tests.
    pub fn swe_j2000_to_date_matrix_via_c(&self, date_tt: JulianDate) -> Option<RotationMatrix3> {
        let code = self.swe_code()?;
        let jd = date_tt.to_f64();
        let _ = (DEG_TO_RAD, RAD_TO_ARCSEC, DAYS_PER_JULIAN_CENTURY);
        Some(RotationMatrix3 {
            elements: crate::frames::precession_j2000_to_date_matrix(jd, code as i32),
        })
    }
}

/// Constructs `R_z(-z) * R_y(theta) * R_z(-zeta)` for equatorial precession J2000 -> date.
#[inline]
pub fn euler_z_th_z_matrix(zeta: f64, z: f64, theta: f64) -> RotationMatrix3 {
    RotationMatrix3::rot_z(-z)
        .mul_mat(&RotationMatrix3::rot_y(theta))
        .mul_mat(&RotationMatrix3::rot_z(-zeta))
}

/// Returns complete catalog metadata for all 5 standard precession models.
pub fn precession_model_catalog() -> Vec<PrecessionModelMetadata> {
    vec![
        PrecessionModel::Vondrak2011.metadata(),
        PrecessionModel::Iau2006.metadata(),
        PrecessionModel::Iau2000.metadata(),
        PrecessionModel::LegacyIau1976.metadata(),
        PrecessionModel::Laskar1986.metadata(),
    ]
}
