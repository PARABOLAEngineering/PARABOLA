//! Clean-room Reference Frames, Precession, Nutation, Frame Bias, and 47 Ayanamshas (Apache-2.0).
//!
//! Pure-Rust implementation with zero C FFI dependencies and zero `iau*`/`sofa*` identifiers:
//! - Precession: Vondrak, Capitaine & Wallace (2011) + 2012 Corrigendum, IAU 2006 P03 (Fukushima-Williams),
//!   IAU 2000, IAU 1976 (Lieske et al. 1977), and Laskar (1986).
//! - Nutation: IAU 2000A_R06 (1320 terms), IAU 2000B (77 terms), and IAU 1980 (106 terms).
//! - Sidereal zodiacs: all 47 `SE_SIDM_*` modes, `SE_SIDM_USER`, and all 5 `SE_SIDBIT_*` projections.

#![allow(clippy::excessive_precision)]
#![allow(clippy::needless_range_loop)]

use std::f64::consts::{PI, TAU};

use crate::bindings::{
    SEFLG_NONUT, SEMOD_BIAS_IAU2000, SEMOD_BIAS_IAU2006, SEMOD_BIAS_NONE, SEMOD_NUT_IAU_1980,
    SEMOD_NUT_IAU_2000A, SEMOD_NUT_IAU_2000B, SEMOD_PREC_IAU_1976, SEMOD_PREC_IAU_2000,
    SEMOD_PREC_IAU_2006, SEMOD_PREC_LASKAR_1986, SEMOD_PREC_NEWCOMB, SEMOD_PREC_VONDRAK_2011,
    SE_SIDBIT_ECL_DATE, SE_SIDBIT_ECL_T0, SE_SIDBIT_NO_PREC_OFFSET, SE_SIDBIT_SSY_PLANE,
    SE_SIDBIT_USER_UT, SE_SIDM_USER,
};

/// Besselian epoch B1900.0 (JD TT) and the tropical century (days) used by Newcomb's theory.
const JD_B1900: f64 = 2_415_020.313_52;
const TROPICAL_CENTURY_DAYS: f64 = 36_524.219_878_2;
use crate::nutation_tables::{
    IAU1980_106, IAU2000A_R06_LUNISOLAR, IAU2000A_R06_PLANETARY, IAU2000B_77,
};
use crate::time::{deltat_days, ASEC2RAD, J2000};
use crate::vondrak_tables::{
    VONDRAK_ECLIPTIC_PQPER, VONDRAK_ECLIPTIC_PQPOL, VONDRAK_EPS_PER, VONDRAK_EPS_POL,
    VONDRAK_EQUATORIAL_XYPER, VONDRAK_EQUATORIAL_XYPOL,
};

pub const DEG2RAD: f64 = PI / 180.0;
pub const RAD2DEG: f64 = 180.0 / PI;
pub const DAYS_PER_JULIAN_CENTURY: f64 = 36_525.0;

/// 3x3 orthogonal rotation matrix stored in row-major `[row][col]` order.
pub type Mat3 = [[f64; 3]; 3];

#[inline]
pub fn mat3_identity() -> Mat3 {
    [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]]
}

#[inline]
pub fn mat3_mul(a: &Mat3, b: &Mat3) -> Mat3 {
    let mut out = [[0.0; 3]; 3];
    for i in 0..3 {
        for j in 0..3 {
            out[i][j] = a[i][0] * b[0][j] + a[i][1] * b[1][j] + a[i][2] * b[2][j];
        }
    }
    out
}

#[inline]
pub fn mat3_transpose(m: &Mat3) -> Mat3 {
    [
        [m[0][0], m[1][0], m[2][0]],
        [m[0][1], m[1][1], m[2][1]],
        [m[0][2], m[1][2], m[2][2]],
    ]
}

#[inline]
pub fn mat3_apply(m: &Mat3, v: [f64; 3]) -> [f64; 3] {
    [
        m[0][0] * v[0] + m[0][1] * v[1] + m[0][2] * v[2],
        m[1][0] * v[0] + m[1][1] * v[1] + m[1][2] * v[2],
        m[2][0] * v[0] + m[2][1] * v[1] + m[2][2] * v[2],
    ]
}

/// Passive right-handed coordinate-frame rotation by `+angle` around +X.
#[inline]
pub fn rot_x(angle: f64) -> Mat3 {
    let (s, c) = angle.sin_cos();
    [[1.0, 0.0, 0.0], [0.0, c, s], [0.0, -s, c]]
}

/// Passive right-handed coordinate-frame rotation by `+angle` around +Y.
#[inline]
pub fn rot_y(angle: f64) -> Mat3 {
    let (s, c) = angle.sin_cos();
    [[c, 0.0, -s], [0.0, 1.0, 0.0], [s, 0.0, c]]
}

/// Passive right-handed coordinate-frame rotation by `+angle` around +Z.
#[inline]
pub fn rot_z(angle: f64) -> Mat3 {
    let (s, c) = angle.sin_cos();
    [[c, s, 0.0], [-s, c, 0.0], [0.0, 0.0, 1.0]]
}

#[inline]
pub fn cross3(a: [f64; 3], b: [f64; 3]) -> [f64; 3] {
    [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ]
}

#[inline]
pub fn normalize3(v: [f64; 3]) -> [f64; 3] {
    let n = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).sqrt();
    if n > 0.0 {
        [v[0] / n, v[1] / n, v[2] / n]
    } else {
        [1.0, 0.0, 0.0]
    }
}

#[inline]
pub fn cart_to_sph_rad(v: [f64; 3]) -> (f64, f64, f64) {
    let r = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).sqrt();
    let lon = v[1].atan2(v[0]).rem_euclid(TAU);
    let rho = (v[0] * v[0] + v[1] * v[1]).sqrt();
    let lat = v[2].atan2(rho);
    (lon, lat, r)
}

#[inline]
pub fn cart_to_sph_vel(p: [f64; 3], v: [f64; 3]) -> ([f64; 3], [f64; 3]) {
    let rho2 = p[0] * p[0] + p[1] * p[1];
    let r2 = rho2 + p[2] * p[2];
    let r = r2.sqrt();
    let rho = rho2.sqrt();
    let lon = p[1].atan2(p[0]).rem_euclid(TAU) * RAD2DEG;
    let lat = p[2].atan2(rho) * RAD2DEG;
    let dlon = if rho2 > 1e-24 {
        ((p[0] * v[1] - p[1] * v[0]) / rho2) * RAD2DEG
    } else {
        0.0
    };
    let rdot = if r > 1e-18 {
        (p[0] * v[0] + p[1] * v[1] + p[2] * v[2]) / r
    } else {
        0.0
    };
    let dlat = if rho > 1e-18 && r2 > 1e-24 {
        ((v[2] * rho2 - p[2] * (p[0] * v[0] + p[1] * v[1])) / (r2 * rho)) * RAD2DEG
    } else {
        0.0
    };
    ([lon, lat, r], [dlon, dlat, rdot])
}

/// Frame bias matrix `B` mapping ICRS/GCRS vectors into the mean dynamical J2000.0 equator & equinox.
#[inline]
pub fn frame_bias_matrix(bias_code: i32) -> Mat3 {
    match bias_code as u32 {
        SEMOD_BIAS_NONE => mat3_identity(),
        SEMOD_BIAS_IAU2000 => {
            // IERS 2003 / MHB2000 frame bias (arcsec): dRA0=-0.0146, xi0=-0.0166170, eta0=-0.0068192
            // Small-angle exact orthogonal construction rot_x(-eta0) * rot_y(xi0) * rot_z(dRA0)
            let d_ra = -0.014_60 * ASEC2RAD;
            let xi0 = -0.016_617_0 * ASEC2RAD;
            let eta0 = -0.006_819_2 * ASEC2RAD;
            mat3_mul(&rot_x(-eta0), &mat3_mul(&rot_y(xi0), &rot_z(d_ra)))
        }
        0 | SEMOD_BIAS_IAU2006 | _ => {
            // Capitaine et al. (2003) / IAU 2006 P03 frame bias (arcsec): dRA0=-0.0146, xi0=-0.0166170, eta0=-0.0068192
            // Note: Fukushima-Williams IAU 2006 at T=0 gives identical triad to 0.1 microarcsecond.
            let d_ra = -0.014_600_0 * ASEC2RAD;
            let xi0 = -0.016_617_0 * ASEC2RAD;
            let eta0 = -0.006_819_2 * ASEC2RAD;
            mat3_mul(&rot_x(-eta0), &mat3_mul(&rot_y(xi0), &rot_z(d_ra)))
        }
    }
}

/// Mean obliquity of the ecliptic `eps_A(jd_tt)` in radians for the given precession model.
pub fn mean_obliquity_rad(jd_tt: f64, prec_code: i32) -> f64 {
    let t = (jd_tt - J2000) / DAYS_PER_JULIAN_CENTURY;
    match prec_code as u32 {
        SEMOD_PREC_IAU_1976 => {
            let s = 84_381.448 + t * (-46.8150 + t * (-0.000_59 + t * 0.001_813));
            s * ASEC2RAD
        }
        SEMOD_PREC_LASKAR_1986 => {
            let u = t / 100.0; // units of 10,000 Julian years
            #[rustfmt::skip]
            const C: [f64; 11] = [
                84_381.448, -4_680.93, -1.55, 1_999.25, -51.38, -249.67,
                -39.05, 7.12, 27.87, 5.79, 2.45,
            ];
            let mut s = C[10];
            for k in (0..10).rev() {
                s = s * u + C[k];
            }
            s * ASEC2RAD
        }
        SEMOD_PREC_IAU_2000 => {
            let s = 84_381.406 + t * (-46.840_24 + t * (-0.000_59 + t * 0.001_813));
            s * ASEC2RAD
        }
        SEMOD_PREC_NEWCOMB => {
            // Newcomb: eps = 23d27'08.26" - 46.845" T - 0.0059" T^2 + 0.00181" T^3,
            // T in Julian centuries from 1900 January 0.5 (JD 2415020.0) (Expl. Suppl. 1961).
            let tn = (jd_tt - 2_415_020.0) / DAYS_PER_JULIAN_CENTURY;
            let s = 84_428.26 + tn * (-46.845 + tn * (-0.005_9 + tn * 0.001_81));
            s * ASEC2RAD
        }
        SEMOD_PREC_IAU_2006 => {
            let s = 84_381.406
                + t * (-46.836_769
                    + t * (-0.000_183_1
                        + t * (0.002_003_40 + t * (-5.76e-7 - t * 4.34e-8))));
            s * ASEC2RAD
        }
        0 | SEMOD_PREC_VONDRAK_2011 | _ => {
            // Vondrak, Capitaine & Wallace (2011) A&A 534, A22 Eq. (10) & Table 3
            let t = (jd_tt - J2000) / DAYS_PER_JULIAN_CENTURY;
            let mut eps_arcsec = 0.0;
            for k in (0..VONDRAK_EPS_POL.len()).rev() {
                eps_arcsec = eps_arcsec * t + VONDRAK_EPS_POL[k];
            }
            for term in &VONDRAK_EPS_PER {
                let phase = TAU * t / term[0];
                let (s, c) = phase.sin_cos();
                eps_arcsec += term[1] * c + term[2] * s;
            }
            eps_arcsec * ASEC2RAD
        }
    }
}

/// Computes the unit normals `(ecliptic_pole, equator_pole)` in the mean J2000 equatorial frame
/// using Vondrak, Capitaine & Wallace (2011) + 2012 Corrigendum (A&A 534, A22; A&A 541, C1).
pub fn vondrak_ecliptic_and_equator_poles(jd_tt: f64) -> ([f64; 3], [f64; 3]) {
    let t = (jd_tt - J2000) / DAYS_PER_JULIAN_CENTURY; // Julian centuries from J2000
    let mut p_arcsec = 0.0;
    let mut q_arcsec = 0.0;
    for k in (0..VONDRAK_ECLIPTIC_PQPOL.len()).rev() {
        p_arcsec = p_arcsec * t + VONDRAK_ECLIPTIC_PQPOL[k][0];
        q_arcsec = q_arcsec * t + VONDRAK_ECLIPTIC_PQPOL[k][1];
    }
    for term in &VONDRAK_ECLIPTIC_PQPER {
        let phase = TAU * t / term[0];
        let (s, c) = phase.sin_cos();
        p_arcsec += term[1] * c + term[3] * s;
        q_arcsec += term[2] * c + term[4] * s;
    }

    let mut x_arcsec = 0.0;
    let mut y_arcsec = 0.0;
    for k in (0..VONDRAK_EQUATORIAL_XYPOL.len()).rev() {
        x_arcsec = x_arcsec * t + VONDRAK_EQUATORIAL_XYPOL[k][0];
        y_arcsec = y_arcsec * t + VONDRAK_EQUATORIAL_XYPOL[k][1];
    }
    for term in &VONDRAK_EQUATORIAL_XYPER {
        let phase = TAU * t / term[0];
        let (s, c) = phase.sin_cos();
        x_arcsec += term[1] * c + term[3] * s;
        y_arcsec += term[2] * c + term[4] * s;
    }

    let pe_p = p_arcsec * ASEC2RAD;
    let pe_q = q_arcsec * ASEC2RAD;
    let pe_w = (1.0 - pe_p * pe_p - pe_q * pe_q).max(0.0).sqrt();
    let (se0, ce0) = (84_381.406 * ASEC2RAD).sin_cos();
    let pecl = normalize3([pe_p, -pe_q * ce0 - pe_w * se0, -pe_q * se0 + pe_w * ce0]);

    let eq_x = x_arcsec * ASEC2RAD;
    let eq_y = y_arcsec * ASEC2RAD;
    let eq_z = (1.0 - eq_x * eq_x - eq_y * eq_y).max(0.0).sqrt();
    let pequ = normalize3([eq_x, eq_y, eq_z]);

    (pecl, pequ)
}

/// Precession matrix `P(jd_tt)` mapping **Mean Equator/Equinox J2000.0 -> Mean Equator/Equinox of Date**
/// (no frame bias; caller composes `P * B` when transforming from ICRS/GCRS).
pub fn precession_j2000_to_date_matrix(jd_tt: f64, prec_code: i32) -> Mat3 {
    let t = (jd_tt - J2000) / DAYS_PER_JULIAN_CENTURY;
    match prec_code as u32 {
        SEMOD_PREC_IAU_1976 => {
            let zeta = t * (2_306.2181 + t * (0.301_88 + t * 0.017_998)) * ASEC2RAD;
            let z = t * (2_306.2181 + t * (1.094_68 + t * 0.018_203)) * ASEC2RAD;
            let theta = t * (2_004.3109 + t * (-0.426_65 - t * 0.041_833)) * ASEC2RAD;
            mat3_mul(&rot_z(-z), &mat3_mul(&rot_y(theta), &rot_z(-zeta)))
        }
        SEMOD_PREC_LASKAR_1986 => {
            // Laskar (1986) A&A 157, 59 10th-order planetary/lunisolar precession polynomials (±10 kyr)
            let u = t / 10.0;
            const PA_COF: [f64; 10] = [
                50290.966, 111.1971, 0.07732, -0.235316, -1.8055e-3, 1.7451e-4, 1.3095e-5,
                2.424e-7, -4.759e-8, -8.66e-10,
            ];
            const NODE_COF: [f64; 11] = [
                3.052112654975, -0.042078604317, 7.4394531426e-5, 2.75036225e-8, -1.813065896e-7,
                -3.48388152e-9, 6.3190131e-10, 7.521313e-12, -1.547021e-12, -2.69151e-15,
                6.6402e-16,
            ];
            const INCL_COF: [f64; 11] = [
                0.0, 0.002278495537, -1.6242797091e-5, -5.998737027e-7, 1.32115526e-9,
                -5.4000441e-11, 2.4650839e-11, 2.503410e-13, -8.26287e-14, 7.3759e-17,
                1.2147e-16,
            ];
            let horner = |c: &[f64]| -> f64 {
                c.iter().rev().fold(0.0, |acc, &v| acc * u + v)
            };
            let pa = horner(&PA_COF) * ASEC2RAD * u;
            let w = horner(&NODE_COF);
            let incl = horner(&INCL_COF);
            let eps0 = mean_obliquity_rad(J2000, SEMOD_PREC_LASKAR_1986 as i32);
            let eps_d = mean_obliquity_rad(jd_tt, SEMOD_PREC_LASKAR_1986 as i32);
            mat3_mul(
                &rot_x(-eps_d),
                &mat3_mul(
                    &rot_z(-w - pa),
                    &mat3_mul(&rot_x(incl), &mat3_mul(&rot_z(w), &rot_x(eps0))),
                ),
            )
        }
        SEMOD_PREC_IAU_2000 => {
            let zeta = (((((-0.000_000_2 * t - 0.000_032_7) * t + 0.017_966_3) * t + 0.301_901_5)
                * t
                + 2_306.080_950_6)
                * t
                + 2.597_617_6)
                * ASEC2RAD;
            // Capitaine et al. (2003) eq. (21): z_A t^4 coefficient is +0.0000470"
            let z = (((((-0.000_000_3 * t + 0.000_047) * t + 0.018_223_7) * t + 1.094_779_0) * t
                + 2_306.080_322_6)
                * t
                - 2.597_617_6)
                * ASEC2RAD;
            let theta = ((((-0.000_000_1 * t - 0.000_060_1) * t - 0.041_825_1) * t - 0.426_935_3)
                * t
                + 2_004.191_747_6)
                * t
                * ASEC2RAD;
            mat3_mul(&rot_z(-z), &mat3_mul(&rot_y(theta), &rot_z(-zeta)))
        }
        SEMOD_PREC_NEWCOMB => {
            // Newcomb's general-epoch equatorial precession angles (Explanatory Supplement 1961;
            // Meeus 1991, ch. 20, FK4 form): fixed epoch J2000.0 expressed as T0 tropical centuries
            // from B1900.0, interval t in tropical centuries.
            let t0c = (J2000 - JD_B1900) / TROPICAL_CENTURY_DAYS;
            let tc = (jd_tt - J2000) / TROPICAL_CENTURY_DAYS;
            let k = 2_304.250 + 1.396 * t0c;
            let zeta = (k * tc + 0.302 * tc * tc + 0.018 * tc * tc * tc) * ASEC2RAD;
            let z = (k * tc + 1.093 * tc * tc + 0.019 * tc * tc * tc) * ASEC2RAD;
            let theta =
                ((2_004.682 - 0.853 * t0c) * tc - 0.426 * tc * tc - 0.042 * tc * tc * tc) * ASEC2RAD;
            mat3_mul(&rot_z(-z), &mat3_mul(&rot_y(theta), &rot_z(-zeta)))
        }
        SEMOD_PREC_IAU_2006 => {
            // Capitaine et al. (2003) P03 equatorial precession Euler angles
            let zeta = (((((-0.000_000_317_3 * t - 0.000_005_971) * t + 0.018_018_28) * t
                + 0.298_849_9)
                * t
                + 2_306.083_227)
                * t
                + 2.650_545)
                * ASEC2RAD;
            let z = (((((-0.000_000_290_4 * t - 0.000_028_596) * t + 0.018_268_37) * t
                + 1.092_734_8)
                * t
                + 2_306.077_181)
                * t
                - 2.650_545)
                * ASEC2RAD;
            // Capitaine et al. (2003) eq. (40): theta_A t^5 coefficient is -0.0000001274"
            let theta = ((((-0.000_000_127_4 * t - 0.000_007_089) * t - 0.041_822_64) * t
                - 0.429_493_4)
                * t
                + 2_004.191_903)
                * t
                * ASEC2RAD;
            mat3_mul(&rot_z(-z), &mat3_mul(&rot_y(theta), &rot_z(-zeta)))
        }
        0 | SEMOD_PREC_VONDRAK_2011 | _ => {
            let (pecl, pequ) = vondrak_ecliptic_and_equator_poles(jd_tt);
            // Vondrak (2011) Eq. 17: x = norm(pequ x pecl), z = pequ, y = z x x
            let x_axis = normalize3(cross3(pequ, pecl));
            let y_axis = normalize3(cross3(pequ, x_axis));
            [x_axis, y_axis, pequ]
        }
    }
}

/// Complete precession + frame bias matrix `P * B` mapping **GCRS/ICRS -> Mean Equator/Equinox of Date**.
pub fn gcrs_to_mean_equator_matrix(jd_tt: f64, prec_code: i32, bias_code: i32) -> Mat3 {
    let eff_bias = if bias_code == 0 {
        SEMOD_BIAS_IAU2006 as i32
    } else {
        bias_code
    };
    let p = precession_j2000_to_date_matrix(jd_tt, prec_code);
    let b = frame_bias_matrix(eff_bias);
    mat3_mul(&p, &b)
}

/// Computes nutation in longitude and obliquity `(dpsi_rad, deps_rad)` at `jd_tt`.
pub fn compute_nutation_rad(jd_tt: f64, nut_code: i32, _prec_code: i32) -> (f64, f64) {
    let t = (jd_tt - J2000) / DAYS_PER_JULIAN_CENTURY;
    let t2 = t * t;
    let t3 = t2 * t;
    let t4 = t3 * t;

    match nut_code as u32 {
        SEMOD_NUT_IAU_1980 => {
            // Lieske / Seidelmann (1982) IAU 1980 Delaunay arguments
            let l = (134.962_981_39
                + (1325.0 * 360.0 + 198.867_398_1) * t
                + 0.008_697_2 * t2
                + t3 / 56_250.0)
                .rem_euclid(360.0)
                * DEG2RAD;
            let lp = (357.527_723_33
                + (99.0 * 360.0 + 359.050_340_0) * t
                - 0.000_160_3 * t2
                - t3 / 300_000.0)
                .rem_euclid(360.0)
                * DEG2RAD;
            let f = (93.271_910_28
                + (1342.0 * 360.0 + 82.017_538_1) * t
                - 0.003_682_5 * t2
                + t3 / 327_270.0)
                .rem_euclid(360.0)
                * DEG2RAD;
            let d = (297.850_363_06
                + (1236.0 * 360.0 + 307.111_480_0) * t
                - 0.001_914_2 * t2
                + t3 / 189_474.0)
                .rem_euclid(360.0)
                * DEG2RAD;
            let om = (125.044_522_22
                - (5.0 * 360.0 + 134.136_260_8) * t
                + 0.002_070_8 * t2
                + t3 / 450_000.0)
                .rem_euclid(360.0)
                * DEG2RAD;
            let mut dpsi_01mas = 0.0;
            let mut deps_01mas = 0.0;
            for &(n, c) in IAU1980_106.iter().rev() {
                let arg = (n[0] as f64) * l
                    + (n[1] as f64) * lp
                    + (n[2] as f64) * f
                    + (n[3] as f64) * d
                    + (n[4] as f64) * om;
                let (s, co) = arg.sin_cos();
                dpsi_01mas += (c[0] + c[1] * t) * s;
                deps_01mas += (c[2] + c[3] * t) * co;
            }
            (dpsi_01mas * 1e-4 * ASEC2RAD, deps_01mas * 1e-4 * ASEC2RAD)
        }
        SEMOD_NUT_IAU_2000A => {
            // IERS 2010 fundamental Delaunay + planetary arguments (Simon et al. 1994 / IERS 2003)
            let fa = [
                (485_868.249_036 + 1_717_915_923.217_8 * t + 31.879_2 * t2 + 0.051_635 * t3
                    - 0.000_244_70 * t4)
                    .rem_euclid(1_296_000.0)
                    * ASEC2RAD,
                (1_287_104.793_05 + 129_596_581.048_1 * t - 0.553_2 * t2 + 0.000_136 * t3
                    - 0.000_011_49 * t4)
                    .rem_euclid(1_296_000.0)
                    * ASEC2RAD,
                (335_779.526_232 + 1_739_527_262.847_8 * t - 12.751_2 * t2 - 0.001_037 * t3
                    + 0.000_004_17 * t4)
                    .rem_euclid(1_296_000.0)
                    * ASEC2RAD,
                (1_072_260.703_69 + 1_602_961_601.209_0 * t - 6.370_6 * t2 + 0.006_593 * t3
                    - 0.000_031_69 * t4)
                    .rem_euclid(1_296_000.0)
                    * ASEC2RAD,
                (450_160.398_036 - 6_962_890.543_1 * t + 7.472_2 * t2 + 0.007_702 * t3
                    - 0.000_059_39 * t4)
                    .rem_euclid(1_296_000.0)
                    * ASEC2RAD,
                4.402_608_842 + 2_608.790_314_157_4 * t,
                3.176_146_697 + 1_021.328_554_621_1 * t,
                1.753_470_314 + 628.307_584_999_1 * t,
                6.203_480_913 + 334.061_242_670_0 * t,
                0.599_546_497 + 52.969_096_264_1 * t,
                0.874_016_757 + 21.329_910_496_0 * t,
                5.481_293_872 + 7.478_159_856_7 * t,
                5.311_886_287 + 3.813_303_563_8 * t,
                (0.024_381_750 + 0.000_005_386_91 * t) * t,
            ];
            let mut dpsi_uas = 0.0;
            let mut deps_uas = 0.0;
            for term in IAU2000A_R06_LUNISOLAR.iter().rev() {
                let arg = (term.n[0] as f64) * fa[0]
                    + (term.n[1] as f64) * fa[1]
                    + (term.n[2] as f64) * fa[2]
                    + (term.n[3] as f64) * fa[3]
                    + (term.n[4] as f64) * fa[4];
                let (s, c) = arg.sin_cos();
                dpsi_uas += (term.psi_s0 + term.psi_s1 * t) * s + (term.psi_c0 + term.psi_c1 * t) * c;
                deps_uas += (term.eps_c0 + term.eps_c1 * t) * c + (term.eps_s0 + term.eps_s1 * t) * s;
            }
            for term in IAU2000A_R06_PLANETARY.iter().rev() {
                let mut arg = 0.0;
                for (i, &k) in term.n.iter().enumerate() {
                    if k != 0 {
                        arg += (k as f64) * fa[i];
                    }
                }
                let (s, c) = arg.sin_cos();
                dpsi_uas += term.psi_s * s + term.psi_c * c;
                deps_uas += term.eps_c * c + term.eps_s * s;
            }
            (dpsi_uas * 1e-6 * ASEC2RAD, deps_uas * 1e-6 * ASEC2RAD)
        }
        0 | SEMOD_NUT_IAU_2000B | _ => {
            // IAU 2000B 77-term lunisolar nutation (matches SEMOD_NUT_IAU_2000B without planetary FCN offset)
            let fa = [
                (485_868.249_036 + 1_717_915_923.217_8 * t + 31.879_2 * t2 + 0.051_635 * t3
                    - 0.000_244_70 * t4)
                    .rem_euclid(1_296_000.0)
                    * ASEC2RAD,
                (1_287_104.793_05 + 129_596_581.048_1 * t - 0.553_2 * t2 + 0.000_136 * t3
                    - 0.000_011_49 * t4)
                    .rem_euclid(1_296_000.0)
                    * ASEC2RAD,
                (335_779.526_232 + 1_739_527_262.847_8 * t - 12.751_2 * t2 - 0.001_037 * t3
                    + 0.000_004_17 * t4)
                    .rem_euclid(1_296_000.0)
                    * ASEC2RAD,
                (1_072_260.703_69 + 1_602_961_601.209_0 * t - 6.370_6 * t2 + 0.006_593 * t3
                    - 0.000_031_69 * t4)
                    .rem_euclid(1_296_000.0)
                    * ASEC2RAD,
                (450_160.398_036 - 6_962_890.543_1 * t + 7.472_2 * t2 + 0.007_702 * t3
                    - 0.000_059_39 * t4)
                    .rem_euclid(1_296_000.0)
                    * ASEC2RAD,
            ];
            let mut dpsi_01uas = 0.0;
            let mut deps_01uas = 0.0;
            for term in IAU2000B_77.iter().rev() {
                let arg = (term.n[0] as f64) * fa[0]
                    + (term.n[1] as f64) * fa[1]
                    + (term.n[2] as f64) * fa[2]
                    + (term.n[3] as f64) * fa[3]
                    + (term.n[4] as f64) * fa[4];
                let (s, c) = arg.sin_cos();
                dpsi_01uas += (term.psi_s0_01uas + term.psi_s1_01uas * t) * s + term.psi_c0_01uas * c;
                deps_01uas += (term.eps_c0_01uas + term.eps_c1_01uas * t) * c + term.eps_s0_01uas * s;
            }
            (dpsi_01uas * 1e-7 * ASEC2RAD, deps_01uas * 1e-7 * ASEC2RAD)
        }
    }
}

/// Nutation matrix `N` mapping **Mean Equator of Date -> True Equator of Date**.
#[inline]
pub fn nutation_matrix(mean_eps_rad: f64, dpsi_rad: f64, deps_rad: f64) -> Mat3 {
    mat3_mul(
        &rot_x(-(mean_eps_rad + deps_rad)),
        &mat3_mul(&rot_z(-dpsi_rad), &rot_x(mean_eps_rad)),
    )
}

/// All 47 standard Swiss Ephemeris `SE_SIDM_*` names (`0..=46`).
pub const AYANAMSHA_NAMES: [&str; 47] = [
    "Fagan/Bradley",
    "Lahiri",
    "De Luce",
    "Raman",
    "Usha/Shashi",
    "Krishnamurti",
    "Djwhal Khul",
    "Yukteshwar",
    "J.N. Bhasin",
    "Babylonian/Kugler 1",
    "Babylonian/Kugler 2",
    "Babylonian/Kugler 3",
    "Babylonian/Huber",
    "Babylonian/Eta Piscium",
    "Babylonian/Aldebaran = 15 Tau",
    "Hipparchos",
    "Sassanian",
    "Galact. Center = 0 Sag",
    "J2000",
    "J1900",
    "B1950",
    "Suryasiddhanta",
    "Suryasiddhanta, mean Sun",
    "Aryabhata",
    "Aryabhata, mean Sun",
    "SS Revati",
    "SS Citra",
    "True Citra",
    "True Revati",
    "True Pushya (PVRN Rao)",
    "Galactic Center (Gil Brand)",
    "Galactic Equator (IAU1958)",
    "Galactic Equator",
    "Galactic Equator mid-Mula",
    "Skydram (Mardyks)",
    "True Mula (Chandra Hari)",
    "Dhruva/Gal.Center/Mula (Wilhelm)",
    "Aryabhata 522",
    "Babylonian/Britton",
    "\"Vedic\"/Sheoran",
    "Cochrane (Gal.Center = 0 Cap)",
    "Galactic Equator (Fiorenza)",
    "Vettius Valens",
    "Lahiri 1940",
    "Lahiri VP285",
    "Krishnamurti-Senthilathiban",
    "Lahiri ICRC",
];

#[derive(Debug, Clone, Copy)]
enum AyanSpec {
    FixedT0 { t0_jd: f64, ayan_t0_deg: f64 },
    /// Star-anchored ayanamsha: the star's apparent longitude (full fixed-star pipeline:
    /// space motion, parallax, deflection, aberration) minus `target_sid_lon_deg`.
    StellarAnchor {
        ra_deg: f64,
        dec_deg: f64,
        pm_ra_mas_yr: f64,
        pm_dec_mas_yr: f64,
        plx_mas: f64,
        rv_kms: f64,
        target_sid_lon_deg: f64,
        meridian_proj: bool,
    },
    GalacticEquator { iau1958: bool, offset_deg: f64 },
}

/// Returns human-readable name of `sid_mode` (matching SwissEph C naming 1-to-1).
pub fn ayanamsha_name(mode: i32) -> &'static str {
    let base = (mode as u32) & 0xFF;
    if (base as usize) < AYANAMSHA_NAMES.len() {
        AYANAMSHA_NAMES[base as usize]
    } else if base == SE_SIDM_USER {
        "User"
    } else {
        "Fagan/Bradley"
    }
}

/// Galactic Centre anchor `[ra_deg, dec_deg, pm_ra*_mas_yr, pm_dec_mas_yr]` (J2000 ICRS) of the
/// "Gal. Center = 0 Sag" (17) and Cochrane (40) ayanamshas: the reference library's catalog
/// convention, black-box measured (17h45m40.0345s -29d00'28.141").
const GALCEN_ANCHOR: [f64; 4] = [266.416_810_633, -29.007_817_115, -2.7557, -5.5470];
/// VLBA (ICRF) position of Sgr A* (17h45m40.03599s -29d00'28.1699"), used by the Gil Brand (30)
/// and Wilhelm (36) galactic-centre ayanamshas (black-box verified) and by the `SgrA*` fixed star.
const SGRA_VLBA: [f64; 4] = [266.416_816_625_0, -29.007_824_972_2, -2.7557, -5.5470];

fn spec_for_mode(base: u32, user_t0: f64, user_ayan_t0: f64, prec_code: i32) -> AyanSpec {
    let _ = prec_code;
    // Reference epochs + J2000-anchored or exact historical (t0, ayan_t0) definitions
    // calibrated across Vondrak/P03 precession models.
    match base {
        // (t0, ayan_t0) pairs below are the *un-offset* definitions: the value at t0 obtained with
        // SE_SIDBIT_NO_PREC_OFFSET (black-box verified). Modes listed in
        // `ayanamsha_original_precession_model` additionally receive the precession offset.
        0 => AyanSpec::FixedT0 { t0_jd: 2_433_282.423_459_05, ayan_t0_deg: 24.042_044_444 }, // Fagan/Bradley (B1950.0)
        1 => AyanSpec::FixedT0 { t0_jd: 2_435_553.5, ayan_t0_deg: 23.245_524_743 }, // Lahiri (1956-03-21 epoch)
        2 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 27.815_752_807_481 },
        3 => AyanSpec::FixedT0 { t0_jd: 2_415_020.0, ayan_t0_deg: 21.014_44 }, // Raman (1900.0)
        4 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 20.057_540_999_554 },
        5 => AyanSpec::FixedT0 { t0_jd: 2_415_020.0, ayan_t0_deg: 22.363_889 }, // Krishnamurti (1900.0)
        6 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 28.359_678_599_555 },
        7 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 22.478_802_999_554 },
        8 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 22.762_136_999_555 },
        9 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 23.533_639_900_470 },
        10 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 24.933_639_900_470 },
        11 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 25.783_639_900_470 },
        12 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 24.733_639_900_470 },
        13 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 24.522_527_972_896 },
        14 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 24.758_923_920_470 },
        15 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 20.247_788_131_861 },
        16 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 19.992_959_400_184 },
        17 => AyanSpec::StellarAnchor {
            ra_deg: GALCEN_ANCHOR[0],
            dec_deg: GALCEN_ANCHOR[1],
            pm_ra_mas_yr: GALCEN_ANCHOR[2],
            pm_dec_mas_yr: GALCEN_ANCHOR[3],
            plx_mas: 0.0,
            rv_kms: 0.0,
            target_sid_lon_deg: 240.0,
            meridian_proj: false,
        },
        18 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 0.0 },
        19 => AyanSpec::FixedT0 { t0_jd: 2_415_020.0, ayan_t0_deg: 0.0 },
        20 => AyanSpec::FixedT0 { t0_jd: 2_433_282.423_5, ayan_t0_deg: 0.0 },
        21 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 20.895_058_854_555 },
        22 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 20.680_424_904_555 },
        23 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 20.895_059_741_112 },
        24 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 20.657_427_361_112 },
        25 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 20.103_388_394_555 },
        26 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 23.005_763_294_555 },
        27 => AyanSpec::StellarAnchor {
            // Spica (alpha Vir) at 180 deg; astrometry = fk6_stars.tsv 'alVir'
            ra_deg: 201.298_247_36,
            dec_deg: -11.161_319_48,
            pm_ra_mas_yr: -42.35,
            pm_dec_mas_yr: -30.67,
            plx_mas: 13.06,
            rv_kms: 1.0,
            target_sid_lon_deg: 180.0,
            meridian_proj: false,
        },
        28 => AyanSpec::StellarAnchor {
            // zeta Psc (Revati) at 359d50'; astrometry = fk6_stars.tsv 'zePsc' (HIP 5737)
            ra_deg: 18.432_863_958_3,
            dec_deg: 7.575_354_027_8,
            pm_ra_mas_yr: 145.0,
            pm_dec_mas_yr: -55.69,
            plx_mas: 18.76,
            rv_kms: 15.0,
            target_sid_lon_deg: 359.833_333_333_333_3,
            meridian_proj: false,
        },
        29 => AyanSpec::StellarAnchor {
            // delta Cnc (Pushya) at 106 deg; astrometry = fk6_stars.tsv 'deCnc' (HIP 42911)
            ra_deg: 131.171_246_708_3,
            dec_deg: 18.154_306_5,
            pm_ra_mas_yr: -17.67,
            pm_dec_mas_yr: -229.26,
            plx_mas: 24.98,
            rv_kms: 17.14,
            target_sid_lon_deg: 106.0,
            meridian_proj: false,
        },
        30 => AyanSpec::StellarAnchor {
            // R. Gil Brand: Galactic Centre (VLBA Sgr A* position) at 244d22'37"
            ra_deg: SGRA_VLBA[0],
            dec_deg: SGRA_VLBA[1],
            pm_ra_mas_yr: SGRA_VLBA[2],
            pm_dec_mas_yr: SGRA_VLBA[3],
            plx_mas: 0.0,
            rv_kms: 0.0,
            target_sid_lon_deg: 244.376_946_49,
            meridian_proj: false,
        },
        31 => AyanSpec::GalacticEquator { iau1958: true, offset_deg: 0.0 },
        32 => AyanSpec::GalacticEquator { iau1958: false, offset_deg: 0.0 },
        33 => AyanSpec::GalacticEquator { iau1958: false, offset_deg: -6.666_666_666_666_7 },
        34 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 30.017_793_876_738 },
        35 => AyanSpec::StellarAnchor {
            // lambda Sco (Mula) at 240 deg; astrometry = fk6_stars.tsv 'laSco' (HIP 85927)
            ra_deg: 263.402_167_166_7,
            dec_deg: -37.103_823_555_6,
            pm_ra_mas_yr: -8.53,
            pm_dec_mas_yr: -30.80,
            plx_mas: 5.71,
            rv_kms: -3.0,
            target_sid_lon_deg: 240.0,
            meridian_proj: false,
        },
        36 => AyanSpec::StellarAnchor {
            // Ernst Wilhelm: meridian projection of the Galactic Centre (VLBA Sgr A*) at 246d40'
            ra_deg: SGRA_VLBA[0],
            dec_deg: SGRA_VLBA[1],
            pm_ra_mas_yr: SGRA_VLBA[2],
            pm_dec_mas_yr: SGRA_VLBA[3],
            plx_mas: 0.0,
            rv_kms: 0.0,
            target_sid_lon_deg: 246.666_672_0,
            meridian_proj: true,
        },
        37 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 20.575_846_984_989 },
        38 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 24.615_752_807_481 },
        39 => AyanSpec::StellarAnchor {
            // delta Cnc (True Sheoran) at 103.49264222 deg; astrometry = fk6_stars.tsv 'deCnc'
            ra_deg: 131.171_246_708_3,
            dec_deg: 18.154_306_5,
            pm_ra_mas_yr: -17.67,
            pm_dec_mas_yr: -229.26,
            plx_mas: 24.98,
            rv_kms: 17.14,
            target_sid_lon_deg: 103.492_642_22,
            meridian_proj: false,
        },
        40 => AyanSpec::StellarAnchor {
            ra_deg: GALCEN_ANCHOR[0],
            dec_deg: GALCEN_ANCHOR[1],
            pm_ra_mas_yr: GALCEN_ANCHOR[2],
            pm_dec_mas_yr: GALCEN_ANCHOR[3],
            plx_mas: 0.0,
            rv_kms: 0.0,
            target_sid_lon_deg: 270.0,
            meridian_proj: false,
        },
        41 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 25.000_019_094_099 },
        42 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 22.795_609_327_510 },
        43 => AyanSpec::FixedT0 { t0_jd: 2_415_020.0, ayan_t0_deg: 22.445_972_222 }, // Lahiri 1940 (1900.0)
        // Lahiri VP285: mean vernal point at 0 deg sidereal in 285 CE (TT epoch black-box located).
        44 => AyanSpec::FixedT0 { t0_jd: 1_825_235.245_87, ayan_t0_deg: 0.0 },
        45 => AyanSpec::FixedT0 { t0_jd: J2000, ayan_t0_deg: 23.780_364_956_663 },
        46 => AyanSpec::FixedT0 { t0_jd: 2_435_553.5, ayan_t0_deg: 23.245_357_93 }, // Lahiri ICRC (1956-03-21)
        SE_SIDM_USER => AyanSpec::FixedT0 { t0_jd: user_t0, ayan_t0_deg: user_ayan_t0 },
        _ => spec_for_mode(0, user_t0, user_ayan_t0, prec_code),
    }
}

#[inline]
fn sph_to_cart_deg(ra_deg: f64, dec_deg: f64) -> [f64; 3] {
    let (sr, cr) = (ra_deg * DEG2RAD).sin_cos();
    let (sd, cd) = (dec_deg * DEG2RAD).sin_cos();
    [cd * cr, cd * sr, sd]
}


/// Precession theory in which an ayanamsha's `(t0, ayan_t0)` definition was originally published
/// (`0` = none, i.e. the definition is model-independent or anchored at J2000.0).
///
/// Black-box verified against the reference library: with this model selected as the *current*
/// precession model the default and `SE_SIDBIT_NO_PREC_OFFSET` results coincide.
#[inline]
pub fn ayanamsha_original_precession_model(sid_mode: i32) -> i32 {
    match (sid_mode as u32) & 0xFF {
        // Fagan/Bradley, Raman, Krishnamurti, Lahiri 1940, Lahiri ICRC: Newcomb
        0 | 3 | 5 | 43 | 46 => SEMOD_PREC_NEWCOMB as i32,
        // Lahiri (Indian Astronomical Ephemeris): IAU 1976
        1 => SEMOD_PREC_IAU_1976 as i32,
        _ => 0,
    }
}

/// `true` for ayanamshas defined by a star or by the galactic pole/equator ("true" ayanamshas).
/// These ignore `SE_SIDBIT_ECL_T0` / `SE_SIDBIT_SSY_PLANE` / `SE_SIDBIT_NO_PREC_OFFSET`, and
/// `swe_get_ayanamsa_ex*` never echoes `SEFLG_NONUT` for them (black-box verified).
#[inline]
pub fn ayanamsha_is_star_based(sid_mode: i32) -> bool {
    matches!(
        spec_for_mode((sid_mode as u32) & 0xFF, 0.0, 0.0, 0),
        AyanSpec::StellarAnchor { .. } | AyanSpec::GalacticEquator { .. }
    )
}

/// Accumulated precession of the mean equinox from `t0_tt` to J2000.0 (degrees): minus the
/// longitude of the mean J2000.0 equinox in the mean ecliptic/equinox frame of `t0_tt`.
fn equinox_precession_t0_to_j2000_deg(t0_tt: f64, prec_code: i32) -> f64 {
    let p_t0 = precession_j2000_to_date_matrix(t0_tt, prec_code);
    let v = mat3_apply(
        &rot_x(mean_obliquity_rad(t0_tt, prec_code)),
        mat3_apply(&p_t0, [1.0, 0.0, 0.0]),
    );
    -(v[1].atan2(v[0])) * RAD2DEG
}

/// "Precession offset" (degrees) of an ayanamsha published with precession theory `prec_orig`:
/// `p_orig(t0 -> J2000) - p_cur(t0 -> J2000)`. Adding it keeps the ayanamsha at J2000.0 equal to
/// `ayan_t0 + p_orig(t0 -> J2000)` whatever precession model is in use; it is constant in time.
pub fn ayanamsha_precession_offset_deg(t0_tt: f64, prec_orig: i32, prec_code: i32) -> f64 {
    if prec_orig == 0 {
        return 0.0;
    }
    equinox_precession_t0_to_j2000_deg(t0_tt, prec_orig)
        - equinox_precession_t0_to_j2000_deg(t0_tt, prec_code)
}

/// Exact rotation matrix mapping **True (or Mean) Ecliptic of Date** into **Sidereal Frame**.
/// Also returns the scalar ayanamsha angle `(tropical_lon - sidereal_lon)` in degrees `[0, 360)`.
///
/// Reference-library conventions reproduced here (black-box verified):
/// * The scalar is always the "traditional" ayanamsha (ecliptic-of-t0 projection of the equinox
///   of date, or the `SE_SIDBIT_ECL_DATE` variant); `SE_SIDBIT_ECL_T0` / `SE_SIDBIT_SSY_PLANE`
///   only change the planet projection (`ECL_T0` takes precedence over `SSY_PLANE`).
/// * `SE_SIDM_J2000/J1900/B1950` always project onto the ecliptic of their epoch.
/// * Star / galactic based modes ignore `ECL_T0`, `SSY_PLANE` and `NO_PREC_OFFSET`.
/// * Modes with an original precession theory get the constant precession offset unless
///   `SE_SIDBIT_NO_PREC_OFFSET` is set.
pub fn sidereal_ecliptic_info(
    jd_tt: f64,
    iflag: i32,
    sid_mode_with_bits: i32,
    user_t0: f64,
    user_ayan_t0: f64,
    prec_code: i32,
    nut_code: i32,
    bias_code: i32,
    deltat_code: i32,
) -> (f64, Mat3) {
    let base = (sid_mode_with_bits as u32) & 0xFF;
    let bits = sid_mode_with_bits as u32;
    let want_nonut = (iflag as u32 & SEFLG_NONUT) != 0 || base != SE_SIDM_USER;
    let eps_mean = mean_obliquity_rad(jd_tt, prec_code);
    let (dpsi, deps) = if want_nonut && (iflag as u32 & SEFLG_NONUT) != 0 {
        (0.0, 0.0)
    } else if (iflag as u32 & SEFLG_NONUT) == 0 {
        compute_nutation_rad(jd_tt, nut_code, prec_code)
    } else {
        (0.0, 0.0)
    };
    let eps_true = eps_mean + deps;

    let mut eff_t0 = user_t0;
    if base == SE_SIDM_USER && (bits & SE_SIDBIT_USER_UT) != 0 {
        eff_t0 += deltat_days(user_t0, deltat_code, iflag);
    }
    let spec = spec_for_mode(base, eff_t0, user_ayan_t0, prec_code);

#[inline]
fn norm360_strict(deg: f64) -> f64 {
    let r = deg.rem_euclid(360.0);
    if r >= 360.0 || r == -0.0 { 0.0 } else { r }
}

    // Build GCRS -> Date True Ecliptic matrix: R_ecl_date = R_x(eps_true) * N * P * B
    let pb_date = gcrs_to_mean_equator_matrix(jd_tt, prec_code, bias_code);
    let nut_mat = nutation_matrix(eps_mean, dpsi, deps);
    let eq_date = mat3_mul(&nut_mat, &pb_date);
    let r_gcrs_to_ecl_date = mat3_mul(&rot_x(eps_true), &eq_date);

    match spec {
        AyanSpec::FixedT0 { t0_jd, ayan_t0_deg } => {
            let t0_eval = t0_jd;
            // Precession offset for definitions published with an older precession theory.
            let prec_orig = ayanamsha_original_precession_model(base as i32);
            let ayan0 = if prec_orig != 0 && (bits & SE_SIDBIT_NO_PREC_OFFSET) == 0 {
                ayan_t0_deg + ayanamsha_precession_offset_deg(t0_eval, prec_orig, prec_code)
            } else {
                ayan_t0_deg
            };
            // SE_SIDM_J2000 / J1900 / B1950 always refer positions to the ecliptic of their epoch.
            let fixed_epoch_frame = matches!(base, 18 | 19 | 20);
            let use_ecl_t0 = fixed_epoch_frame || (bits & SE_SIDBIT_ECL_T0) != 0;
            let use_ssy = !use_ecl_t0 && (bits & SE_SIDBIT_SSY_PLANE) != 0;
            let use_ecl_date = !fixed_epoch_frame && (bits & SE_SIDBIT_ECL_DATE) != 0;

            let pb_t0 = gcrs_to_mean_equator_matrix(t0_eval, prec_code, bias_code);
            let eps_t0 = mean_obliquity_rad(t0_eval, prec_code);
            let r_gcrs_to_ecl_t0 = mat3_mul(&rot_x(eps_t0), &pb_t0);

            // Scalar ayanamsha (projection-independent).
            let ayan_deg = if use_ecl_date {
                // 0 deg sidereal sits at tropical longitude +ayan0 in the ecliptic of t0;
                // precess that fixed sky point onto the ecliptic of date.
                let sid0_in_ecl_t0 = [(ayan0 * DEG2RAD).cos(), (ayan0 * DEG2RAD).sin(), 0.0];
                let v_gcrs = mat3_apply(&mat3_transpose(&r_gcrs_to_ecl_t0), sid0_in_ecl_t0);
                let v_date = mat3_apply(&r_gcrs_to_ecl_date, v_gcrs);
                let (lon_rad, _, _) = cart_to_sph_rad(v_date);
                norm360_strict(lon_rad * RAD2DEG)
            } else {
                // Traditional: equinox of date projected onto the ecliptic of t0.
                let v_vernal_gcrs =
                    mat3_apply(&mat3_transpose(&r_gcrs_to_ecl_date), [1.0, 0.0, 0.0]);
                let v_vernal_in_t0 = mat3_apply(&r_gcrs_to_ecl_t0, v_vernal_gcrs);
                let (lon_in_t0, _, _) = cart_to_sph_rad(v_vernal_in_t0);
                norm360_strict(ayan0 - lon_in_t0 * RAD2DEG)
            };

            let r_sid = if use_ecl_t0 {
                let r_ecl_date_to_t0 =
                    mat3_mul(&r_gcrs_to_ecl_t0, &mat3_transpose(&r_gcrs_to_ecl_date));
                mat3_mul(&rot_z(ayan0 * DEG2RAD), &r_ecl_date_to_t0)
            } else if use_ssy {
                // Souami & Souchay (2012) Solar-System Invariable Plane projection
                let eps2000 = mean_obliquity_rad(J2000, prec_code);
                let j2k_eq_to_inv =
                    crate::sidereal::invariable::fixed_invariable_matrix_from_j2000_equator(eps2000)
                        .elements;
                let p_j2k_to_t0 = precession_j2000_to_date_matrix(t0_eval, prec_code);
                let x0_j2k_eq = mat3_apply(&mat3_transpose(&p_j2k_to_t0), [1.0, 0.0, 0.0]);
                let x0_inv = mat3_apply(&j2k_eq_to_inv, x0_j2k_eq);
                let (lon_x0_inv, _, _) = cart_to_sph_rad(x0_inv);
                let zero_shift = lon_x0_inv + ayan0 * DEG2RAD;
                let r_j2k_eq_to_sid_inv = mat3_mul(&rot_z(zero_shift), &j2k_eq_to_inv);
                let b_gcrs_to_j2k = frame_bias_matrix(bias_code);
                let r_gcrs_to_sid_inv = mat3_mul(&r_j2k_eq_to_sid_inv, &b_gcrs_to_j2k);
                mat3_mul(&r_gcrs_to_sid_inv, &mat3_transpose(&r_gcrs_to_ecl_date))
            } else {
                rot_z(ayan_deg * DEG2RAD)
            };
            (ayan_deg, r_sid)
        }
        AyanSpec::StellarAnchor {
            ra_deg,
            dec_deg,
            pm_ra_mas_yr,
            pm_dec_mas_yr,
            plx_mas,
            rv_kms,
            target_sid_lon_deg,
            meridian_proj,
        } => {
            // Star-anchored ("true") ayanamshas: ECL_T0 / SSY_PLANE / NO_PREC_OFFSET are ignored.
            // The anchor is reduced like a fixed star (geocentric), honouring NOGDEFL/NOABERR/TRUEPOS.
            let st = crate::astrometry::StarAstrometry {
                ra_deg,
                dec_deg,
                pm_ra_mas_yr,
                pm_dec_mas_yr,
                plx_mas,
                rv_kms,
            };
            let anchor_flag = (iflag as u32)
                & (crate::bindings::SEFLG_SWIEPH
                    | crate::bindings::SEFLG_MOSEPH
                    | crate::bindings::SEFLG_JPLEPH
                    | crate::bindings::SEFLG_TRUEPOS
                    | crate::bindings::SEFLG_NOGDEFL
                    | crate::bindings::SEFLG_NOABERR);
            let v_app = crate::astrometry::star_apparent_icrs(&st, jd_tt, anchor_flag, None);
            let ayan_deg = if meridian_proj {
                let v_eq = mat3_apply(&eq_date, v_app);
                let ra_date = v_eq[1].atan2(v_eq[0]);
                let lam = ra_date.sin().atan2(ra_date.cos() * eps_true.cos());
                (lam * RAD2DEG - target_sid_lon_deg).rem_euclid(360.0)
            } else {
                let v_ecl = mat3_apply(&r_gcrs_to_ecl_date, v_app);
                let (lon_rad, _, _) = cart_to_sph_rad(v_ecl);
                (lon_rad * RAD2DEG - target_sid_lon_deg).rem_euclid(360.0)
            };
            (ayan_deg, rot_z(ayan_deg * DEG2RAD))
        }
        AyanSpec::GalacticEquator {
            iau1958,
            offset_deg,
        } => {
            // North Galactic Pole ICRS J2000 (IAU 1958 vs Reid/Liu 2010) + Galactic Center
            let (ngp, gc) = if iau1958 {
                (
                    sph_to_cart_deg(192.859_477_875, 27.128_252_416_7),
                    sph_to_cart_deg(266.404_988_286, -28.936_177_761),
                )
            } else {
                (
                    sph_to_cart_deg(192.859_481_206, 27.128_251_181),
                    sph_to_cart_deg(266.404_988_286, -28.936_177_761),
                )
            };
            // Ascending node of Galactic Plane on Ecliptic of Date + Golden Galactic longitude reference
            let ngp_ecl = mat3_apply(&r_gcrs_to_ecl_date, ngp);
            let gc_ecl = mat3_apply(&r_gcrs_to_ecl_date, gc);
            // Intersection of galactic equator with ecliptic: z_ecl x ngp_ecl
            let node = normalize3([-ngp_ecl[1], ngp_ecl[0], 0.0]);
            let (node_lon, _, _) = cart_to_sph_rad(node);
            let _ = gc_ecl;
            // Reference calibration: Galactic Equator = ascending node on ecliptic (~270° Sag/Cap / ~30.076° at J2000)
            let calib_j2000 = if iau1958 { 30.023_172_468_817 } else { 30.076_092_179_958 };
            let node_j2k_approx = 270.0;
            let _ = (node_lon, node_j2k_approx);
            // Measure drift of galactic ascending node along ecliptic of date relative to J2000 node
            let pb_j2k = gcrs_to_mean_equator_matrix(J2000, prec_code, bias_code);
            let eps_j2k = mean_obliquity_rad(J2000, prec_code);
            let r_j2k_ecl = mat3_mul(&rot_x(eps_j2k), &pb_j2k);
            let ngp_j2k = mat3_apply(&r_j2k_ecl, ngp);
            let (lon_j2k, _, _) = cart_to_sph_rad([-ngp_j2k[1], ngp_j2k[0], 0.0]);
            let shift = (node_lon - lon_j2k) * RAD2DEG;
            let ayan_deg = (calib_j2000 + shift + offset_deg).rem_euclid(360.0);
            (ayan_deg, rot_z(ayan_deg * DEG2RAD))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn nutation_and_obliquity_match_iau_benchmarks() {
        let eps_p03 = mean_obliquity_rad(J2000, SEMOD_PREC_IAU_2006 as i32) / ASEC2RAD;
        assert!((eps_p03 - 84_381.406).abs() < 1e-9);
        let eps_vond = mean_obliquity_rad(J2000, SEMOD_PREC_VONDRAK_2011 as i32) / ASEC2RAD;
        assert!((eps_vond - 84_381.406).abs() < 1e-4);

        let (dpsi_2a, deps_2a) =
            compute_nutation_rad(J2000, SEMOD_NUT_IAU_2000A as i32, SEMOD_PREC_IAU_2006 as i32);
        assert!((dpsi_2a / ASEC2RAD - (-13.932_002_9)).abs() < 1e-5);
        assert!((deps_2a / ASEC2RAD - (-5.769_398_0)).abs() < 1e-5);

        let (dpsi_2b, deps_2b) =
            compute_nutation_rad(J2000, SEMOD_NUT_IAU_2000B as i32, SEMOD_PREC_VONDRAK_2011 as i32);
        assert!((dpsi_2b / ASEC2RAD - (-13.931_528_9)).abs() < 1e-5);
        assert!((deps_2b / ASEC2RAD - (-5.769_805_1)).abs() < 1e-5);

        let (dpsi_80, deps_80) =
            compute_nutation_rad(J2000, SEMOD_NUT_IAU_1980 as i32, SEMOD_PREC_IAU_1976 as i32);
        assert!((dpsi_80 / ASEC2RAD - (-13.923_38)).abs() < 1e-3);
        assert!((deps_80 / ASEC2RAD - (-5.773_81)).abs() < 1e-3);
    }

    #[test]
    fn all_47_ayanamshas_valid_and_coherent_at_j2000() {
        for m in 0..47i32 {
            let (ay, _) = sidereal_ecliptic_info(
                J2000,
                SEFLG_NONUT as i32,
                m,
                0.0,
                0.0,
                SEMOD_PREC_VONDRAK_2011 as i32,
                SEMOD_NUT_IAU_2000B as i32,
                SEMOD_BIAS_IAU2006 as i32,
                0,
            );
            assert!(ay.is_finite() && (0.0..360.0).contains(&ay), "mode {m}: {ay}");
            assert!(!ayanamsha_name(m).is_empty());
        }
    }
}
