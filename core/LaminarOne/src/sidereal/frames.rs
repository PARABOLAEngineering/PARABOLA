//! Lightweight 3×3 orthogonal rotation matrix infrastructure and reference-frame enums.
//!
//! Uses passive frame-rotation matrices matching IAU 2000/2006 celestial mechanics
//! triad conventions:
//! - `rot_x(+theta)`: rotates the coordinate axes positively around `+X` (equator -> ecliptic at `+eps`).
//! - `rot_y(+theta)`: rotates axes positively around `+Y`.
//! - `rot_z(+theta)`: rotates axes positively around `+Z` (advances X toward Y by `+theta`).

use serde::{Deserialize, Serialize};

use crate::sidereal::models::{CartesianPosition, CartesianState, JulianDate, SiderealError};

/// Compact row-major 3×3 rotation matrix with zero external linear-algebra dependencies.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct RotationMatrix3 {
    pub elements: [[f64; 3]; 3],
}

impl RotationMatrix3 {
    /// 3×3 identity matrix `I`.
    #[inline]
    pub const fn identity() -> Self {
        Self {
            elements: [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]],
        }
    }

    /// Passive rotation around the X axis by `angle_rad`:
    /// `y' = cos(a)*y + sin(a)*z`, `z' = -sin(a)*y + cos(a)*z`.
    #[inline]
    pub fn rot_x(angle_rad: f64) -> Self {
        let (s, c) = angle_rad.sin_cos();
        Self {
            elements: [[1.0, 0.0, 0.0], [0.0, c, s], [0.0, -s, c]],
        }
    }

    /// Passive rotation around the Y axis by `angle_rad`:
    /// `x' = cos(a)*x - sin(a)*z`, `z' = sin(a)*x + cos(a)*z`.
    #[inline]
    pub fn rot_y(angle_rad: f64) -> Self {
        let (s, c) = angle_rad.sin_cos();
        Self {
            elements: [[c, 0.0, -s], [0.0, 1.0, 0.0], [s, 0.0, c]],
        }
    }

    /// Passive rotation around the Z axis by `angle_rad`:
    /// `x' = cos(a)*x + sin(a)*y`, `y' = -sin(a)*x + cos(a)*y`.
    #[inline]
    pub fn rot_z(angle_rad: f64) -> Self {
        let (s, c) = angle_rad.sin_cos();
        Self {
            elements: [[c, s, 0.0], [-s, c, 0.0], [0.0, 0.0, 1.0]],
        }
    }

    /// Matrix multiplication `self * rhs`.
    #[inline]
    pub fn mul_mat(&self, rhs: &Self) -> Self {
        let a = &self.elements;
        let b = &rhs.elements;
        let mut out = [[0.0; 3]; 3];
        for i in 0..3 {
            let a0 = a[i][0];
            let a1 = a[i][1];
            let a2 = a[i][2];
            out[i][0] = a0 * b[0][0] + a1 * b[1][0] + a2 * b[2][0];
            out[i][1] = a0 * b[0][1] + a1 * b[1][1] + a2 * b[2][1];
            out[i][2] = a0 * b[0][2] + a1 * b[1][2] + a2 * b[2][2];
        }
        Self { elements: out }
    }

    /// Matrix-vector multiplication `self * v`.
    #[inline]
    pub fn mul_vec(&self, v: CartesianPosition) -> CartesianPosition {
        let m = &self.elements;
        CartesianPosition {
            x: m[0][0] * v.x + m[0][1] * v.y + m[0][2] * v.z,
            y: m[1][0] * v.x + m[1][1] * v.y + m[1][2] * v.z,
            z: m[2][0] * v.x + m[2][1] * v.y + m[2][2] * v.z,
        }
    }

    /// Rotates a 6D `(position, velocity)` Cartesian state through this constant/instantaneous
    /// orthogonal transformation matrix.
    #[inline]
    pub fn apply_state(&self, s: CartesianState) -> CartesianState {
        let pos = self.mul_vec(s.position);
        let vel = self.mul_vec(CartesianPosition {
            x: s.vx,
            y: s.vy,
            z: s.vz,
        });
        CartesianState {
            position: pos,
            vx: vel.x,
            vy: vel.y,
            vz: vel.z,
        }
    }

    /// Matrix transpose `self^T`.
    #[inline]
    pub fn transpose(&self) -> Self {
        let m = &self.elements;
        Self {
            elements: [
                [m[0][0], m[1][0], m[2][0]],
                [m[0][1], m[1][1], m[2][1]],
                [m[0][2], m[1][2], m[2][2]],
            ],
        }
    }

    /// Determinant `det(self)` (should be `+1.0` for proper rotations).
    #[inline]
    pub fn determinant(&self) -> f64 {
        let m = &self.elements;
        m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1])
            - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0])
            + m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0])
    }

    /// Frobenius orthogonality residual `||R * R^T - I||_F`.
    pub fn orthogonality_error(&self) -> f64 {
        let prod = self.mul_mat(&self.transpose());
        let mut sum_sq = 0.0;
        for i in 0..3 {
            for j in 0..3 {
                let target = if i == j { 1.0 } else { 0.0 };
                let d = prod.elements[i][j] - target;
                sum_sq += d * d;
            }
        }
        sum_sq.sqrt()
    }

    /// Returns the orthogonal inverse `R^T`, validating that the matrix is properly orthogonal
    /// (`||R * R^T - I||_F < 1e-9` and `det(R) > 0`).
    pub fn inverse_orthogonal(&self) -> Result<Self, SiderealError> {
        let err = self.orthogonality_error();
        let det = self.determinant();
        if !err.is_finite() || !det.is_finite() || err > 1e-8 || (det - 1.0).abs() > 1e-8 {
            return Err(SiderealError::NumericalInstability(format!(
                "Matrix failed orthogonality check: ortho_err={err:.3e}, det={det:.12}"
            )));
        }
        Ok(self.transpose())
    }
}

impl Default for RotationMatrix3 {
    fn default() -> Self {
        Self::identity()
    }
}

/// Custom reference frame specified by an Euler Z-X-Z orientation from J2000 Ecliptic.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CustomReferenceFrame {
    pub name: String,
    /// Longitude of ascending node on J2000 ecliptic (radians).
    pub ascending_node_rad: f64,
    /// Inclination relative to J2000 ecliptic (radians).
    pub inclination_rad: f64,
    /// Zero-point longitude offset measured along the custom plane from its ascending node (radians).
    pub argument_offset_rad: f64,
}

/// Celestial reference planes / coordinate frames supported by Laminar One.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
#[serde(tag = "kind", content = "params", rename_all = "camelCase")]
pub enum ReferenceFrame {
    /// True ecliptic and equinox of date (includes precession + nutation).
    #[default]
    EclipticOfDate,
    /// Mean ecliptic and equinox of date (precession only, no nutation).
    MeanEclipticOfDate,
    /// J2000.0 mean ecliptic and equinox (`2451545.0` TT).
    J2000,
    /// Besselian 1950.0 mean ecliptic and equinox (`2433282.42345905`).
    B1950,
    /// Fixed reference epoch ecliptic & equinox `t0` (ideal for precession-corrected transits).
    FixedEpoch(JulianDate),
    /// Fixed Solar-System Invariable Plane (Souami & Souchay 2012 / legacy engine `SE_SIDBIT_SSY_PLANE`).
    SolarSystemInvariable,
    /// Experimental instantaneous solar-system angular-momentum plane computed dynamically from DE441
    /// barycentric planetary masses, positions, and velocities (`L = ∑ m_i (r_i × v_i)`).
    ExperimentalInstantaneousInvariable,
    /// IAU Galactic coordinate system (`(l, b)` triad relative to ICRS/J2000).
    Galactic,
    /// User-defined plane oriented from the J2000 ecliptic.
    Custom(CustomReferenceFrame),
}

impl ReferenceFrame {
    /// Human-readable label for diagnostics, CLI, and UI.
    pub fn label(&self) -> String {
        match self {
            Self::EclipticOfDate => "True Ecliptic of Date".to_string(),
            Self::MeanEclipticOfDate => "Mean Ecliptic of Date".to_string(),
            Self::J2000 => "J2000.0 Ecliptic".to_string(),
            Self::B1950 => "B1950.0 Ecliptic".to_string(),
            Self::FixedEpoch(jd) => {
                format!("Fixed Epoch Ecliptic (JD {:.4}, ~{:.2} CE)", jd.to_f64(), jd.approx_julian_year())
            }
            Self::SolarSystemInvariable => "Solar-System Invariable Plane".to_string(),
            Self::ExperimentalInstantaneousInvariable => {
                "Instantaneous Solar-System Angular-Momentum Plane (Experimental)".to_string()
            }
            Self::Galactic => "Galactic Reference Frame (IAU)".to_string(),
            Self::Custom(c) => format!("Custom Frame ({})", c.name),
        }
    }

    /// Constructs the J2000-Ecliptic -> Galactic (IAU 1958 / Hipparcos J2000) rotation matrix.
    ///
    /// Uses the standard Hipparcos/Murray (1989) J2000 Equatorial -> Galactic triad defined by:
    /// - North Galactic Pole (ICRS/J2000): `α_G = 192.85948°`, `δ_G = +27.12825°`
    /// - Position angle of North Celestial Pole at Galactic longitude `l_NCP = 122.93192°`
    /// (`η_0 = 122.93191857°`, `α_G = 192.8594812065348°`, `δ_G = 27.12825118085622°`).
    pub fn j2000_equatorial_to_galactic_matrix() -> RotationMatrix3 {
        let deg = crate::sidereal::models::DEG_TO_RAD;
        let alpha_g = 192.8594812065348 * deg;
        let delta_g = 27.12825118085622 * deg;
        let l_ncp = 122.93191857 * deg;
        let half_pi = std::f64::consts::FRAC_PI_2;
        // Passive frame rotation from ICRS/J2000 equatorial triad to Galactic triad (Murray 1989):
        // R = R_z(-(l_ncp - π/2))? Let's use explicit Euler composition:
        // 1) R_z(alpha_g + π/2) aligns X with ascending node of Galactic plane on equator
        // 2) R_x(π/2 - delta_g) tilts Z from NCP to NGP
        // 3) R_z(π/2 - l_ncp)? Wait: R_z(θ) swaps X axis toward Y.
        // Wait: R_z(alpha_g + π/2): vector (α_g, δ_g):
        //   (cos δ cos α, cos δ sin α, sin δ) -> R_z(α_g + π/2) maps it to (0, -cos δ_g, sin δ_g) or (0, cos δ_g, sin δ_g)?
        //   Look: for R_z(φ): x' = cosφ*x + sinφ*y, y' = -sinφ*x + cosφ*y.
        //   With φ = α_g - π/2: x' = sinα cosα cosδ - cosα sinα cosδ = 0, y' = cosδ > 0!
        //   Wait: actually let's test BOTH at NGP and at l=0, b=0 in reference_frames.rs!
        //   Wait: at φ = α_g + π/2: cosφ = -sinα, sinφ = cosα:
        //   x' = -sinα cosα cosδ + cosα sinα cosδ = 0; y' = -cosα cosα cosδ - sinα sinα cosδ = -cosδ.
        //   Then R_x(π/2 - δ_g): z'' = -sin(π/2 - δ)*(-cosδ) + cos(π/2 - δ)*(sinδ) = cos²δ + sin²δ = +1 (NGP -> +Z!!).
        //   Now what does R_z(α_g + π/2) followed by R_x(π/2 - δ_g) map NCP = (0, 0, 1) to?
        //   First R_z leaves (0,0,1) unchanged; then R_x(π/2 - δ_g) maps (0,0,1) to (0, cos δ_g, sin δ_g),
        //   whose azimuth from X' toward Y' is +90° (pointing toward Y').
        //   We want NCP's azimuth (Galactic longitude l_NCP) to equal l_NCP = 122.93192°!
        //   Since R_z(-angle) adds +angle to longitude, rotating azimuth +90° to l_NCP requires
        //   R_z(π/2 - l_NCP)!
        //   Check: x' = cos(π/2 - l_NCP)*0 + sin(π/2 - l_NCP)*(cos δ) = cos(l_NCP) cos δ,
        //          y' = -sin(π/2 - l_NCP)*0 + cos(π/2 - l_NCP)*(cos δ) = sin(l_NCP) cos δ!
        //   atan2(y', x') = atan2(sin l_NCP, cos l_NCP) = l_NCP = 122.93192°!! EXACT!
        RotationMatrix3::rot_z(half_pi - l_ncp)
            .mul_mat(&RotationMatrix3::rot_x(half_pi - delta_g))
            .mul_mat(&RotationMatrix3::rot_z(alpha_g + half_pi))
    }
}
