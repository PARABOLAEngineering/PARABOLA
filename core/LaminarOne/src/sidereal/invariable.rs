//! Solar-System Invariable Plane coordinate transformations.
//!
//! Explicitly separates two distinct astronomical definitions (§6.2):
//! 1. **Fixed Solar-System Invariable Plane** (`SSY_PLANE_NODE_E2000 = 107.582569°`,
//!    `SSY_PLANE_INCL = 1.578701°` relative to J2000 ecliptic — Souami & Souchay 2012,
//!    matching `SE_SIDBIT_SSY_PLANE`).
//! 2. **Experimental Instantaneous Barycentric Angular-Momentum Plane**: computes
//!    `L = ∑ GM_i (r_i × v_i)` dynamically at `date_ut` from DE441 planetary barycentric states.
//!    The instantaneous plane does *not* silently replace the fixed Souami & Souchay plane.

use serde::{Deserialize, Serialize};
use std::os::raw::c_char;

use crate::bindings::{
    swe_calc_ut, SEFLG_BARYCTR, SEFLG_EQUATORIAL, SEFLG_ICRS, SEFLG_J2000, SEFLG_SPEED,
    SEFLG_SWIEPH, SEFLG_TRUEPOS, SEFLG_XYZ, SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_NEPTUNE,
    SE_PLUTO, SE_SATURN, SE_SUN, SE_URANUS, SE_VENUS,
};
use crate::sidereal::frames::RotationMatrix3;
use crate::sidereal::models::{
    normalize_rad, CartesianPosition, JulianDate, SiderealError, DEG_TO_RAD, RAD_TO_DEG,
};
use crate::sidereal::precession::PrecessionModel;
use crate::sidereal::reference::FrameBiasModel;
use crate::sidereal::transforms::cartesian_to_spherical;

/// Ascending node of the Solar-System Invariable Plane on the J2000 ecliptic (radians).
/// Matches `SSY_PLANE_NODE_E2000 = 107.582569°` (Souami & Souchay 2012).
pub const INVARIABLE_NODE_E2000_RAD: f64 = 107.582569 * DEG_TO_RAD;

/// Inclination of the Solar-System Invariable Plane relative to the J2000 ecliptic (radians).
/// Matches `SSY_PLANE_INCL = 1.578701°` (Souami & Souchay 2012).
pub const INVARIABLE_INCL_E2000_RAD: f64 = 1.578701 * DEG_TO_RAD;

/// Orientation summary of an invariable or angular-momentum reference plane relative to J2000 ecliptic.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct InvariablePlaneOrientation {
    pub is_experimental_instantaneous: bool,
    pub node_e2000_deg: f64,
    pub inclination_e2000_deg: f64,
    pub zero_point_on_plane_rad: f64,
    pub bodies_included: Vec<String>,
    pub notes: String,
}

/// Builds the 3×3 matrix rotating **J2000 Mean Equator -> Fixed Solar-System Invariable Plane**
/// aligned with its ascending node (`R_x(+incl) * R_z(node) * R_x(eps_J2000)`).
pub fn fixed_invariable_matrix_from_j2000_equator(eps_j2000_rad: f64) -> RotationMatrix3 {
    RotationMatrix3::rot_x(INVARIABLE_INCL_E2000_RAD)
        .mul_mat(&RotationMatrix3::rot_z(INVARIABLE_NODE_E2000_RAD))
        .mul_mat(&RotationMatrix3::rot_x(eps_j2000_rad))
}

/// Finds the 3D rotation matrix from **J2000 Mean Equator** onto the Fixed Solar-System Invariable Plane (Souami & Souchay 2012)
/// whose zero point `(x = 1, y = 0, z = 0)` corresponds to `t0`'s vernal point minus `ayan_t0`
/// along the invariable plane.
pub fn fixed_invariable_sidereal_matrix_from_j2000_equator(
    t0_tt: JulianDate,
    ayan_t0_rad: f64,
    prec_for_t0: &PrecessionModel,
) -> RotationMatrix3 {
    let eps2000 = prec_for_t0.mean_obliquity_rad(JulianDate::j2000());
    let j2000_eq_to_plane = fixed_invariable_matrix_from_j2000_equator(eps2000);

    // Precess t0's vernal point (1, 0, 0) from t0 to J2000 Mean Equator:
    let p_j2k_to_t0 = prec_for_t0.matrix_j2000_to_date_equatorial(t0_tt);
    let x0_j2k_eq = p_j2k_to_t0.transpose().mul_vec(CartesianPosition {
        x: 1.0,
        y: 0.0,
        z: 0.0,
    });
    let x0_plane = j2000_eq_to_plane.mul_vec(x0_j2k_eq);
    let sph0 = cartesian_to_spherical(x0_plane).unwrap_or(crate::sidereal::models::SphericalPosition {
        longitude: 0.0,
        latitude: 0.0,
        distance: 1.0,
    });
    let zero_shift = normalize_rad(sph0.longitude + ayan_t0_rad);
    RotationMatrix3::rot_z(zero_shift).mul_mat(&j2000_eq_to_plane)
}

/// IAU / DE440-441 approximate `GM` ratios `(GM_i / GM_Sun)` for Sun + planets (+ Earth-Moon split)
/// used only for the explicitly marked `ExperimentalInstantaneousInvariable` calculation.
const INSTANTANEOUS_GM_TABLE: &[(i32, &str, f64)] = &[
    (SE_SUN as i32, "Sun", 1.0),
    (SE_MERCURY as i32, "Mercury", 1.0 / 6_023_682.155592),
    (SE_VENUS as i32, "Venus", 1.0 / 408_523.718658),
    // Earth (SE_EARTH = 14) / Moon combined in DE441: query SE_MOON (Moon geocentric) & Sun->Earth via -Sun bary:
    // Better: compute Earth barycentric directly via SE_EARTH (14) + SE_MOON! Let's check SE_EARTH barycentric below.
    (14, "Earth", 1.0 / 332_946.048834),
    (SE_MOON as i32, "Moon", 1.0 / (332_946.048834 * 81.300568)),
    (SE_MARS as i32, "Mars", 1.0 / 3_098_703.59),
    (SE_JUPITER as i32, "Jupiter", 1.0 / 1_047.348625),
    (SE_SATURN as i32, "Saturn", 1.0 / 3_497.898),
    (SE_URANUS as i32, "Uranus", 1.0 / 22_902.98),
    (SE_NEPTUNE as i32, "Neptune", 1.0 / 19_412.24),
    (SE_PLUTO as i32, "Pluto", 1.0 / 135_210_000.0),
];

/// Computes the instantaneous Solar-System Angular-Momentum Plane orientation and matrix from
/// **J2000 Mean Equator** at `jd_ut` using DE441 barycentric 6-states.
pub fn compute_instantaneous_invariable_plane(
    jd_ut: JulianDate,
    t0_tt: JulianDate,
    ayan_t0_rad: f64,
    prec_for_t0: &PrecessionModel,
) -> Result<(RotationMatrix3, InvariablePlaneOrientation), SiderealError> {
    let eps2000 = prec_for_t0.mean_obliquity_rad(JulianDate::j2000());
    let icrs_to_j2k_ecl = RotationMatrix3::rot_x(eps2000).mul_mat(
        &PrecessionModel::frame_bias_gcrs_to_j2000(FrameBiasModel::Iau2006),
    );

    let iflag = (SEFLG_SWIEPH
        | SEFLG_BARYCTR
        | SEFLG_TRUEPOS
        | SEFLG_J2000
        | SEFLG_ICRS
        | SEFLG_EQUATORIAL
        | SEFLG_XYZ
        | SEFLG_SPEED) as i32;
    let jd = jd_ut.to_f64();

    let mut total_l = CartesianPosition {
        x: 0.0,
        y: 0.0,
        z: 0.0,
    };
    let mut bodies = Vec::with_capacity(INSTANTANEOUS_GM_TABLE.len());
    for &(id, name, mass_ratio) in INSTANTANEOUS_GM_TABLE {
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        let rc = unsafe { swe_calc_ut(jd, id, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
        if rc < 0 {
            continue;
        }
        // Convert ICRS/J2000 Equatorial -> J2000 Mean Ecliptic:
        let pos = icrs_to_j2k_ecl.mul_vec(CartesianPosition {
            x: xx[0],
            y: xx[1],
            z: xx[2],
        });
        let vel = icrs_to_j2k_ecl.mul_vec(CartesianPosition {
            x: xx[3],
            y: xx[4],
            z: xx[5],
        });
        let r_cross_v = pos.cross(vel);
        total_l.x += mass_ratio * r_cross_v.x;
        total_l.y += mass_ratio * r_cross_v.y;
        total_l.z += mass_ratio * r_cross_v.z;
        bodies.push(name.to_string());
    }

    let l_hat = total_l.normalized().map_err(|_| {
        SiderealError::FrameConversionFailure(
            "Degenerate barycentric angular momentum vector in DE441".to_string(),
        )
    })?;

    // North pole of plane with node `Omega` and inclination `i` on J2000 ecliptic:
    // n = (sin(i)*sin(Omega), -sin(i)*cos(Omega), cos(i))
    let incl_rad = l_hat.z.clamp(-1.0, 1.0).acos();
    let node_rad = normalize_rad(l_hat.x.atan2(-l_hat.y));

    let j2k_eq_to_plane = RotationMatrix3::rot_x(incl_rad)
        .mul_mat(&RotationMatrix3::rot_z(node_rad))
        .mul_mat(&RotationMatrix3::rot_x(eps2000));

    let p_j2k_to_t0 = prec_for_t0.matrix_j2000_to_date_equatorial(t0_tt);
    let x0_j2k_eq = p_j2k_to_t0.transpose().mul_vec(CartesianPosition {
        x: 1.0,
        y: 0.0,
        z: 0.0,
    });
    let x0_plane = j2k_eq_to_plane.mul_vec(x0_j2k_eq);
    let sph0 = cartesian_to_spherical(x0_plane)?;
    let zero_shift = normalize_rad(sph0.longitude + ayan_t0_rad);
    let final_mat = RotationMatrix3::rot_z(zero_shift).mul_mat(&j2k_eq_to_plane);

    Ok((
        final_mat,
        InvariablePlaneOrientation {
            is_experimental_instantaneous: true,
            node_e2000_deg: node_rad * RAD_TO_DEG,
            inclination_e2000_deg: incl_rad * RAD_TO_DEG,
            zero_point_on_plane_rad: zero_shift,
            bodies_included: bodies,
            notes: "Experimental DE441 instantaneous barycentric total angular momentum plane (GM-weighted r x v).".to_string(),
        },
    ))
}

/// Returns standard fixed Solar-System Invariable Plane orientation metadata.
pub fn fixed_invariable_orientation(
    t0_tt: JulianDate,
    ayan_t0_rad: f64,
    prec_for_t0: &PrecessionModel,
) -> InvariablePlaneOrientation {
    let eps2000 = prec_for_t0.mean_obliquity_rad(JulianDate::j2000());
    let j2000_eq_to_plane = fixed_invariable_matrix_from_j2000_equator(eps2000);
    let p_j2k_to_t0 = prec_for_t0.matrix_j2000_to_date_equatorial(t0_tt);
    let x0_j2k_eq = p_j2k_to_t0.transpose().mul_vec(CartesianPosition {
        x: 1.0,
        y: 0.0,
        z: 0.0,
    });
    let x0_plane = j2000_eq_to_plane.mul_vec(x0_j2k_eq);
    let sph0 = cartesian_to_spherical(x0_plane).unwrap_or(crate::sidereal::models::SphericalPosition {
        longitude: 0.0,
        latitude: 0.0,
        distance: 1.0,
    });
    let zero_shift = normalize_rad(sph0.longitude + ayan_t0_rad);
    InvariablePlaneOrientation {
        is_experimental_instantaneous: false,
        node_e2000_deg: INVARIABLE_NODE_E2000_RAD * RAD_TO_DEG,
        inclination_e2000_deg: INVARIABLE_INCL_E2000_RAD * RAD_TO_DEG,
        zero_point_on_plane_rad: zero_shift,
        bodies_included: vec!["Fixed Souami & Souchay (2012) Solution".to_string()],
        notes: "Standard fixed Solar-System Invariable Plane compatible with the legacy `SE_SIDBIT_SSY_PLANE` bit.".to_string(),
    }
}
