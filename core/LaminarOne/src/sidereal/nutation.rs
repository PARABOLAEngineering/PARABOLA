//! Nutation models, IAU 2006/2000A consistency adjustments, and 3×3 nutation matrices.
//!
//! Supported models:
//! - [`NutationModel::Iau2000A`]: Full MHB2000 series (~1,365 terms, microarcsecond class),
//!   including Capitaine et al. (2005) P03 secular J2 consistency terms when paired with IAU 2006.
//! - [`NutationModel::Iau2000B`]: Fast 77-term lunisolar series (milliarcsecond precision,
//!   legacy ephemeris default).
//! - [`NutationModel::Iau1980`]: Wahr (1981) / Seidelmann (1982) 106-term FK5 nutation series
//!   (pure Rust + legacy engine parity).
//! - [`NutationModel::None`]: Zero nutation (`Δψ = 0, Δε = 0`) yielding mean equator/ecliptic.

use serde::{Deserialize, Serialize};

use crate::bindings::{
    SEMOD_NUT_IAU_1980, SEMOD_NUT_IAU_2000A, SEMOD_NUT_IAU_2000B, SEMOD_PREC_IAU_2006,
};
use crate::sidereal::frames::RotationMatrix3;
use crate::sidereal::models::{JulianDate, ARCSEC_TO_RAD, JD_J2000, TWO_PI};
use crate::sidereal::precession::PrecessionModel;

/// Nutation model selector.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum NutationModel {
    /// Full IAU 2000A nutation series (microarcsecond class, P03-consistent when paired with IAU 2006).
    Iau2000A,
    /// Fast IAU 2000B 77-term lunisolar series (milliarcsecond accuracy; legacy engine default).
    #[default]
    Iau2000B,
    /// Legacy IAU 1980 theory (paired with Legacy IAU 1976 precession).
    Iau1980,
    /// Disable nutation (`Δψ = 0, Δε = 0`) for mean-equinox frames.
    None,
}

/// Registry metadata for a [`NutationModel`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NutationModelMetadata {
    pub id: String,
    pub name: String,
    pub term_count: usize,
    pub accuracy_arcsec: f64,
    pub compatible_precession: Vec<String>,
    pub notes: String,
}

/// Nutation angles `(delta_psi, delta_eps)` in **radians** and equation of the equinoxes.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NutationAngles {
    /// Nutation in longitude `Δψ` (radians).
    pub delta_psi_rad: f64,
    /// Nutation in obliquity `Δε` (radians).
    pub delta_eps_rad: f64,
    /// Whether IAU 2006 P03 J2 secular consistency adjustment was applied.
    pub p03_adjusted: bool,
}

impl NutationModel {
    /// Returns documented metadata for this nutation model.
    pub fn metadata(self) -> NutationModelMetadata {
        match self {
            Self::Iau2000A => NutationModelMetadata {
                id: "Iau2000A".to_string(),
                name: "IAU 2000A (MHB2000 Full + P03)".to_string(),
                term_count: 1365,
                accuracy_arcsec: 0.0002,
                compatible_precession: vec![
                    "Vondrak2011".to_string(),
                    "Iau2006".to_string(),
                    "Iau2000".to_string(),
                    "Laskar1986".to_string(),
                ],
                notes: "Primary modern standard; applies Capitaine et al. (2005) P03 secular adjustment when paired with IAU 2006 / Vondrák 2011.".to_string(),
            },
            Self::Iau2000B => NutationModelMetadata {
                id: "Iau2000B".to_string(),
                name: "IAU 2000B (77-Term Fast)".to_string(),
                term_count: 77,
                accuracy_arcsec: 0.001,
                compatible_precession: vec![
                    "Vondrak2011".to_string(),
                    "Iau2006".to_string(),
                    "Iau2000".to_string(),
                    "Laskar1986".to_string(),
                    "LegacyIau1976".to_string(),
                ],
                notes: "Fast 77-term lunisolar series matching the legacy default to ~1 mas.".to_string(),
            },
            Self::Iau1980 => NutationModelMetadata {
                id: "Iau1980".to_string(),
                name: "IAU 1980 (Wahr / Seidelmann)".to_string(),
                term_count: 106,
                accuracy_arcsec: 0.015,
                compatible_precession: vec!["LegacyIau1976".to_string()],
                notes: "Historical FK5-era nutation model restricted to Legacy IAU 1976 compatibility.".to_string(),
            },
            Self::None => NutationModelMetadata {
                id: "None".to_string(),
                name: "None (Mean Ecliptic / Mean Equator)".to_string(),
                term_count: 0,
                accuracy_arcsec: 0.0,
                compatible_precession: vec![
                    "Vondrak2011".to_string(),
                    "Iau2006".to_string(),
                    "Iau2000".to_string(),
                    "LegacyIau1976".to_string(),
                    "Laskar1986".to_string(),
                    "Custom".to_string(),
                ],
                notes: "Disables nutation (`Δψ = 0, Δε = 0`) for mean-of-date or fixed-epoch research.".to_string(),
            },
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Iau2000A => "IAU 2000A (MHB2000 Full + P03)",
            Self::Iau2000B => "IAU 2000B (77-Term Fast)",
            Self::Iau1980 => "IAU 1980 (Wahr / Seidelmann)",
            Self::None => "None (Mean Ecliptic / Mean Equator)",
        }
    }

    /// legacy ephemeris `SEMOD_NUT_*` code when applicable (`None` => default disabled via `SEFLG_NONUT`).
    pub fn swe_code(self) -> Option<u32> {
        match self {
            Self::Iau2000A => Some(SEMOD_NUT_IAU_2000A),
            Self::Iau2000B => Some(SEMOD_NUT_IAU_2000B),
            Self::Iau1980 => Some(SEMOD_NUT_IAU_1980),
            Self::None => None,
        }
    }

    /// Checks mathematical compatibility between `self` and a [`PrecessionModel`].
    pub fn is_compatible_with(self, prec: &PrecessionModel) -> Result<(), String> {
        match (prec, self) {
            (PrecessionModel::Iau2006, Self::Iau1980) => Err(
                "IAU 1980 nutation (FK5/IAU1976 system) is incompatible with IAU 2006 P03 precession; select Iau2000A, Iau2000B, or None.".to_string(),
            ),
            (PrecessionModel::Vondrak2011, Self::Iau1980) => Err(
                "IAU 1980 nutation is incompatible with Vondrák 2011 precession; select Iau2000A, Iau2000B, or None.".to_string(),
            ),
            (PrecessionModel::Iau2000 | PrecessionModel::Laskar1986, Self::Iau1980) => Err(
                "IAU 1980 nutation is restricted to Legacy IAU 1976 precession; select Iau2000A, Iau2000B, or None.".to_string(),
            ),
            (PrecessionModel::LegacyIau1976, Self::Iau2000A) => Err(
                "Incompatible: IAU 2000A (MHB2000 + P03) nutation cannot pair with Legacy IAU 1976 precession; select Iau1980 or None.".to_string(),
            ),
            _ => Ok(()),
        }
    }

    /// Evaluates `(delta_psi_rad, delta_eps_rad)` in **radians** at `date_tt`.
    ///
    /// Note that when `PrecessionModel::Iau2000` is paired with `NutationModel::Iau2000A`
    /// without P03, we subtract the legacy engine's hard-coded Capitaine (2005) P03 terms so
    /// pure IAU 2000A matches the unadjusted 2000A model, whereas `Iau2006` / `Vondrak2011`
    /// retains the full P03-consistent nutation!
    pub fn evaluate(self, date_tt: JulianDate, prec: &PrecessionModel) -> NutationAngles {
        if self == Self::None {
            return NutationAngles {
                delta_psi_rad: 0.0,
                delta_eps_rad: 0.0,
                p03_adjusted: false,
            };
        }
        let code = self.swe_code().unwrap_or(SEMOD_NUT_IAU_2000B);
        let prec_code = prec.swe_code().unwrap_or(SEMOD_PREC_IAU_2006);
        let (mut dpsi, mut deps) =
            crate::frames::compute_nutation_rad(date_tt.to_f64(), code as i32, prec_code as i32);

        let wants_p03 = matches!(
            prec,
            PrecessionModel::Iau2006 | PrecessionModel::Vondrak2011
        ) && self == Self::Iau2000A;

        if self == Self::Iau2000A && !wants_p03 {
            // Undo the Capitaine et al. (2005) P03 correction embedded in the legacy engine's IAU 2000A
            // when the caller explicitly asks for pre-P03 IAU 2000 precession.
            let t = date_tt.julian_centuries_j2000();
            let (p03_dpsi, p03_deps) = p03_nutation_adjustment_rad(t);
            dpsi -= p03_dpsi;
            deps -= p03_deps;
        }

        NutationAngles {
            delta_psi_rad: dpsi,
            delta_eps_rad: deps,
            p03_adjusted: wants_p03,
        }
    }

    /// Computes Mean Equator of Date -> True Equator of Date 3×3 nutation matrix:
    /// `N = R_x(-(eps_mean + delta_eps)) * R_z(-delta_psi) * R_x(eps_mean)`.
    pub fn matrix_mean_to_true_equatorial(
        self,
        date_tt: JulianDate,
        mean_obliquity_rad: f64,
        prec: &PrecessionModel,
    ) -> RotationMatrix3 {
        if self == Self::None {
            return RotationMatrix3::identity();
        }
        let angles = self.evaluate(date_tt, prec);
        RotationMatrix3::rot_x(-(mean_obliquity_rad + angles.delta_eps_rad))
            .mul_mat(&RotationMatrix3::rot_z(-angles.delta_psi_rad))
            .mul_mat(&RotationMatrix3::rot_x(mean_obliquity_rad))
    }

    /// Computes Mean Ecliptic of Date -> True Ecliptic of Date matrix:
    /// Since the true equinox shifts by `delta_psi` along the ecliptic of date,
    /// the ecliptic transformation from Mean Ecliptic to True Ecliptic is simply `R_z(-delta_psi)`.
    pub fn matrix_mean_to_true_ecliptic(
        self,
        date_tt: JulianDate,
        prec: &PrecessionModel,
    ) -> RotationMatrix3 {
        if self == Self::None {
            return RotationMatrix3::identity();
        }
        let angles = self.evaluate(date_tt, prec);
        RotationMatrix3::rot_z(-angles.delta_psi_rad)
    }
}

/// Capitaine et al. (2005) / IAU 2006 P03 J2 secular correction to IAU 2000A nutation (radians).
fn p03_nutation_adjustment_rad(t: f64) -> (f64, f64) {
    let uas_to_rad = ARCSEC_TO_RAD * 1e-6;
    let d_arg = |c0: f64, c1: f64, c2: f64, c3: f64, c4: f64| {
        ((c0 + t * (c1 + t * (c2 + t * (c3 + t * c4)))) * ARCSEC_TO_RAD) % TWO_PI
    };
    let f = d_arg(335779.526232, 1739527262.8478, -12.7512, -0.001037, 0.00000417);
    let d = d_arg(1072260.70369, 1602961601.2090, -6.3706, 0.006593, -0.00003169);
    let om = d_arg(450160.398036, -6962890.5431, 7.4722, 0.007702, -0.00005939);

    let a1 = 2.0 * (f - d + om);
    let dpsi_uas = -8.1 * om.sin()
        - 0.6 * a1.sin()
        + t * (47.8 * om.sin()
            + 3.7 * a1.sin()
            + 0.6 * (2.0 * (f + om)).sin()
            - 0.6 * (2.0 * om).sin());
    let deps_uas = t * (-25.6 * om.cos() - 1.6 * a1.cos());
    let _ = JD_J2000;
    (dpsi_uas * uas_to_rad, deps_uas * uas_to_rad)
}

/// Returns metadata catalog for all supported nutation models.
pub fn nutation_model_catalog() -> Vec<NutationModelMetadata> {
    vec![
        NutationModel::Iau2000A.metadata(),
        NutationModel::Iau2000B.metadata(),
        NutationModel::Iau1980.metadata(),
        NutationModel::None.metadata(),
    ]
}
