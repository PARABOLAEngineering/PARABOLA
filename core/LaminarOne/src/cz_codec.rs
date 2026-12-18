//! Clean-room `PARABOLA-CZ-01` ("Laminar-CZ") compressed orbital ephemeris codec (Apache-2.0).
//!
//! Zero external crate dependencies. Uses strictly public-domain algorithms:
//! - Spectral representation: Chebyshev polynomials on optimal per-body super-granules
//! - Analytical carrier lifts (100% optional per body):
//!   * Per-superframe 2-body Keplerian ellipse (`KeplerSF`) solved via Halley's method
//!   * Double-double corotating orbital-plane rotation + Fourier-Poisson harmonic carrier (`HarmCorot`)
//!   * Combined `Kepler+Harm` for perturbed dipole/quadrupole dynamics (e.g. EMB 2D)
//! - Exact integer backward-order $C^2/C^1/C^0$ boundary continuity + Q14 AR(2) prediction
//! - Lagrange rate-distortion per-degree dyadic quantization for both position and velocity
//! - Bounded-unary adaptive Golomb-Rice (Golomb 1966 / Rice 1971) inside O(1)-indexed superframes
//! - Wait-free thread-local decoded-segment AoS cache feeding `eval_cheb3_aos_pos_vel`.

#![allow(clippy::needless_range_loop, clippy::too_many_arguments)]

use std::cell::UnsafeCell;
use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};

use crate::simd_cheb::eval_cheb3_aos_pos_vel;

pub const CZ01_MAGIC: [u8; 16] = *b"PARABOLA-CZ-01\0\0";
pub const CZ01_VERSION: u32 = 1;
pub const CZ01_FLAG_NAME_TABLE: u32 = 1 << 0;
pub const CZ01_FLAG_ALLOW_MOSEPH_FALLBACK: u32 = 1 << 1;

pub const CARRIER_NONE: u8 = 0;
pub const CARRIER_COROTATING: u8 = 1;
pub const CARRIER_KEPLER_SF: u8 = 2;
pub const CARRIER_HARM_COROT: u8 = 3;
pub const CARRIER_KEPLER_HARM: u8 = 4;

pub const MAX_NCF: usize = 24;
const RICE_ZERO_CHANNEL: u32 = 31;
const ESCAPE_UNARY_LIMIT: u32 = 24;
const TAIL_SLOP_BYTES: usize = 64;
const JD_J2000: f64 = 2_451_545.0;
const DAYS_PER_CENTURY: f64 = 36_525.0;
const TAU: f64 = std::f64::consts::TAU;

pub(crate) static BLOB_GEN: AtomicU64 = AtomicU64::new(1);

const W1: [i64; MAX_NCF] = [
    0, 1, 4, 9, 16, 25, 36, 49, 64, 81, 100, 121, 144, 169, 196, 225, 256, 289, 324, 361, 400, 441,
    484, 529,
];
const W2: [i64; MAX_NCF] = [
    0, 0, 4, 24, 80, 200, 420, 784, 1344, 2160, 3300, 4840, 6864, 9464, 12740, 16800, 21760, 27744,
    34884, 43320, 53200, 64680, 77924, 93104,
];

const DE441_BODIES: usize = 11;

#[cfg(any(target_os = "android", target_os = "ios"))]
const DE441_RING_SEGS: usize = 8;
#[cfg(not(any(target_os = "android", target_os = "ios")))]
const DE441_RING_SEGS: usize = 32;

#[cfg(any(target_os = "android", target_os = "ios"))]
const AUX_SETS: usize = 256;
#[cfg(not(any(target_os = "android", target_os = "ios")))]
const AUX_SETS: usize = 512;

const AUX_WAYS: usize = 2;
const AUX_SLOTS: usize = AUX_SETS * AUX_WAYS;
const DE441_MEMO_WAYS: usize = 4;

#[inline(always)]
fn le_u16(b: &[u8], o: usize) -> u16 {
    u16::from_le_bytes(b[o..o + 2].try_into().unwrap())
}

#[inline(always)]
fn le_i16(b: &[u8], o: usize) -> i16 {
    i16::from_le_bytes(b[o..o + 2].try_into().unwrap())
}

#[inline(always)]
fn le_u32(b: &[u8], o: usize) -> u32 {
    u32::from_le_bytes(b[o..o + 4].try_into().unwrap())
}

#[inline(always)]
fn le_i32(b: &[u8], o: usize) -> i32 {
    i32::from_le_bytes(b[o..o + 4].try_into().unwrap())
}

#[inline(always)]
fn le_f32(b: &[u8], o: usize) -> f32 {
    f32::from_le_bytes(b[o..o + 4].try_into().unwrap())
}

#[inline(always)]
fn le_u64(b: &[u8], o: usize) -> u64 {
    u64::from_le_bytes(b[o..o + 8].try_into().unwrap())
}

#[inline(always)]
fn le_f64(b: &[u8], o: usize) -> f64 {
    f64::from_le_bytes(b[o..o + 8].try_into().unwrap())
}

#[inline(always)]
pub fn pow2_i8(exp: i8) -> f64 {
    let e = 1023i64 + (exp as i64);
    if !(1..=2046).contains(&e) {
        return 2.0f64.powi(exp as i32);
    }
    f64::from_bits((e as u64) << 52)
}

const fn crc32_table() -> [u32; 256] {
    let mut t = [0u32; 256];
    let mut i = 0;
    while i < 256 {
        let mut c = i as u32;
        let mut k = 0;
        while k < 8 {
            c = (c >> 1) ^ (0xEDB8_8320u32 & (c & 1).wrapping_neg());
            k += 1;
        }
        t[i] = c;
        i += 1;
    }
    t
}
static CRC32_TABLE: [u32; 256] = crc32_table();

pub fn crc32_ieee(data: &[u8]) -> u32 {
    let mut crc = 0xFFFF_FFFFu32;
    for &byte in data {
        crc = (crc >> 8) ^ CRC32_TABLE[((crc ^ byte as u32) & 0xFF) as usize];
    }
    !crc
}

/// True when `off + n * mul <= len` without any intermediate overflow.
#[inline]
pub(crate) fn span_fits(off: usize, n: usize, mul: usize, len: usize) -> bool {
    n.checked_mul(mul)
        .and_then(|x| x.checked_add(off))
        .is_some_and(|e| e <= len)
}

#[inline(always)]
fn two_sum(a: f64, b: f64) -> (f64, f64) {
    let s = a + b;
    let bb = s - a;
    let err = (a - (s - bb)) + (b - bb);
    (s, err)
}

#[inline(always)]
fn two_prod(a: f64, b: f64) -> (f64, f64) {
    let p = a * b;
    let err = a.mul_add(b, -p);
    (p, err)
}

#[inline(always)]
fn eval_corot_phase(c: &BodyCarrier, jd_tdb: f64, dt_offset: f64) -> (f64, f64) {
    let (d_j2k, d_lo) = two_sum(jd_tdb, -JD_J2000);
    let dt_eff = dt_offset + d_lo;
    let t_cy = (d_j2k + dt_eff) / DAYS_PER_CENTURY;
    let poly = t_cy
        * t_cy
        * (c.corot_poly_cy[0]
            + t_cy
                * (c.corot_poly_cy[1]
                    + t_cy * (c.corot_poly_cy[2] + t_cy * c.corot_poly_cy[3])));
    let poly_d_cy = t_cy
        * (2.0 * c.corot_poly_cy[0]
            + t_cy
                * (3.0 * c.corot_poly_cy[1]
                    + t_cy
                        * (4.0 * c.corot_poly_cy[2] + 5.0 * t_cy * c.corot_poly_cy[3])));
    let (p0, e0) = two_prod(d_j2k, c.rev_per_day);
    let (p1, e1) = two_prod(dt_eff, c.rev_per_day);
    let frac = c.corot_c0_rev
        + (p0 - p0.floor())
        + (p1 - p1.floor())
        + e0
        + e1
        + d_j2k * c.corot_c1_lo
        + dt_eff * c.corot_c1_lo
        + poly;
    let theta = TAU * (frac - frac.floor());
    let omega = TAU * (c.rev_per_day + c.corot_c1_lo + poly_d_cy / DAYS_PER_CENTURY);
    (theta, omega)
}

#[inline(always)]
fn rshift_round(v: i64, s: u32) -> i64 {
    if s == 0 {
        v
    } else if s >= 63 {
        0
    } else {
        v.wrapping_add(1i64 << (s - 1)) >> s
    }
}

#[inline(always)]
fn zigzag_encode(v: i64) -> u64 {
    ((v << 1) ^ (v >> 63)) as u64
}

#[inline(always)]
fn zigzag_decode(u: u64) -> i64 {
    ((u >> 1) as i64) ^ -((u & 1) as i64)
}

#[derive(Clone, Debug)]
pub struct FundPhase {
    pub c0_rev: f64,
    pub c1_rev_day: f64,
    pub c1_lo_rev_day: f64,
    pub poly_cy: [f64; 4],
}

#[derive(Clone, Debug)]
pub struct HarmTerm {
    pub m: [i8; 4],
    pub axis_mask: u8,
    pub ac: [f64; 3],
    pub as_: [f64; 3],
}

#[derive(Clone, Debug)]
pub struct BodyCarrier {
    pub q_mat: [[f64; 3]; 3],
    pub q_t: [[f64; 3]; 3],
    pub corot_c0_rev: f64,
    pub rev_per_day: f64,
    pub corot_c1_lo: f64,
    pub corot_poly_cy: [f64; 4],
    pub omega_rad_day: f64,
    pub fund: Vec<FundPhase>,
    pub terms: Vec<HarmTerm>,
}

#[derive(Clone, Debug)]
pub struct Cz01BodyMeta {
    pub naif_id: i32,
    pub aux_id: u32,
    pub ncf: usize,
    pub sf_segs: usize,
    pub carrier_mode: u8,
    pub pred_cfg: u8,
    pub center_id: u8,
    pub orbit_class: u8,
    pub name: String,
    pub nrec: usize,
    pub nsf: usize,
    pub t0_jd: f64,
    pub t1_jd: f64,
    pub seg_days: f64,
    pub inv_half_seg: f64,
    pub sf_index_off: usize,
    pub sf_data_off: usize,
    pub exp2: [i8; MAX_NCF],
    pub exp_min: i8,
    pub rel_shifts: [u32; MAX_NCF],
    pub scales: [f64; MAX_NCF],
    pub kf_bits: [u8; MAX_NCF],
    pub ar_w1: [i16; MAX_NCF],
    pub ar_w2: [i16; MAX_NCF],
    pub tol_pos_au: f32,
    pub tol_vel_aud: f32,
    pub carrier: Option<BodyCarrier>,
}

pub struct ParCz01Archive {
    pub start_off: usize,
    pub len: usize,
    pub arch_tag: u8,
    pub flags: u32,
    pub emrat: f64,
    pub t0_jd: f64,
    pub t1_jd: f64,
    pub bodies: Vec<Cz01BodyMeta>,
    major_fast: [u16; 16], // direct lookup for NAIF 1..=10, 301, 2000001..=2000004
    by_naif: HashMap<i32, usize>,
    by_mpc: HashMap<u32, usize>,
}

#[inline(always)]
fn major_slot_for_naif(naif_id: i32) -> Option<usize> {
    match naif_id {
        1..=10 => Some((naif_id - 1) as usize),
        301 => Some(10),
        2_000_001..=2_000_004 => Some((11 + naif_id - 2_000_001) as usize),
        _ => None,
    }
}

#[inline(always)]
fn mat3_mul_vec(m: &[[f64; 3]; 3], v: [f64; 3]) -> [f64; 3] {
    [
        m[0][0] * v[0] + m[0][1] * v[1] + m[0][2] * v[2],
        m[1][0] * v[0] + m[1][1] * v[1] + m[1][2] * v[2],
        m[2][0] * v[0] + m[2][1] * v[1] + m[2][2] * v[2],
    ]
}

#[inline(always)]
pub fn eval_kepler_raw(
    p: &[f64; 3],
    q: &[f64; 3],
    e: f64,
    n: f64,
    m_c: f64,
    dt: f64,
    extra_iters: bool,
) -> ([f64; 3], [f64; 3]) {
    let m_raw = m_c + n * dt;
    let m = m_raw - (m_raw / TAU).round() * TAU;
    let (sm, cm) = m.sin_cos();
    let mut ea = m + e * sm * (1.0 + e * cm);
    let iters = if extra_iters || e > 0.35 { 4 } else { 2 };
    for _ in 0..iters {
        let (se, ce) = ea.sin_cos();
        let f = ea - e * se - m;
        let fp = 1.0 - e * ce;
        let fpp = e * se;
        ea -= (2.0 * f * fp) / (2.0 * fp * fp - f * fpp);
    }
    let (se, ce) = ea.sin_cos();
    let c_e = ce - e;
    let pos = [
        c_e * p[0] + se * q[0],
        c_e * p[1] + se * q[1],
        c_e * p[2] + se * q[2],
    ];
    let scale = n / (1.0 - e * ce);
    let vel = [
        scale * (-se * p[0] + ce * q[0]),
        scale * (-se * p[1] + ce * q[1]),
        scale * (-se * p[2] + ce * q[2]),
    ];
    (pos, vel)
}

#[inline]
fn eval_harmonic_frame(car: &BodyCarrier, jd_tdb: f64, dt_offset: f64) -> ([f64; 3], [f64; 3]) {
    let (dt_j2k, dt_lo) = two_sum(jd_tdb, -JD_J2000);
    let dt_eff = dt_offset + dt_lo;
    let t_cy = (dt_j2k + dt_eff) / DAYS_PER_CENTURY;
    let mut cos_tbl = [[0.0f64; 17]; 4];
    let mut sin_tbl = [[0.0f64; 17]; 4];
    let mut dtheta_dt = [0.0f64; 4];

    for (fi, f) in car.fund.iter().enumerate() {
        let poly = t_cy
            * t_cy
            * (f.poly_cy[0]
                + t_cy * (f.poly_cy[1] + t_cy * (f.poly_cy[2] + t_cy * f.poly_cy[3])));
        let poly_d_cy = t_cy
            * (2.0 * f.poly_cy[0]
                + t_cy
                    * (3.0 * f.poly_cy[1]
                        + t_cy * (4.0 * f.poly_cy[2] + 5.0 * t_cy * f.poly_cy[3])));
        let d_j2k = dt_j2k;
        let (p0, e0) = two_prod(d_j2k, f.c1_rev_day);
        let (p1, e1) = two_prod(dt_eff, f.c1_rev_day);
        let frac = f.c0_rev
            + (p0 - p0.floor())
            + (p1 - p1.floor())
            + e0
            + e1
            + d_j2k * f.c1_lo_rev_day
            + dt_eff * f.c1_lo_rev_day
            + poly;
        let theta = TAU * (frac - frac.floor());
        let (s1, c1) = theta.sin_cos();
        cos_tbl[fi][0] = 1.0;
        sin_tbl[fi][0] = 0.0;
        cos_tbl[fi][1] = c1;
        sin_tbl[fi][1] = s1;
        for m in 2..=16 {
            cos_tbl[fi][m] = c1 * cos_tbl[fi][m - 1] - s1 * sin_tbl[fi][m - 1];
            sin_tbl[fi][m] = s1 * cos_tbl[fi][m - 1] + c1 * sin_tbl[fi][m - 1];
        }
        dtheta_dt[fi] = TAU * (f.c1_rev_day + f.c1_lo_rev_day + poly_d_cy / DAYS_PER_CENTURY);
    }

    let nf = car.fund.len();
    let mut pos = [0.0f64; 3];
    let mut vel = [0.0f64; 3];

    for term in &car.terms {
        let mut c = 1.0f64;
        let mut s = 0.0f64;
        let mut w = 0.0f64;
        for a in 0..nf {
            let k = term.m[a] as i32;
            if k == 0 {
                continue;
            }
            let ka = k.unsigned_abs() as usize;
            let (ca, sa) = if ka <= 16 {
                let sv = if k < 0 {
                    -sin_tbl[a][ka]
                } else {
                    sin_tbl[a][ka]
                };
                (cos_tbl[a][ka], sv)
            } else {
                // Rare harmonic multiplier > 16: compute directly via base phase multiple
                let b1_c = cos_tbl[a][1];
                let b1_s = sin_tbl[a][1];
                let theta = b1_s.atan2(b1_c) * (k as f64);
                let (ss, cc) = theta.sin_cos();
                (cc, ss)
            };
            let nc = c * ca - s * sa;
            let ns = s * ca + c * sa;
            c = nc;
            s = ns;
            w += (k as f64) * dtheta_dt[a];
        }
        for ax in 0..3 {
            if (term.axis_mask & (1 << ax)) != 0 {
                pos[ax] += term.ac[ax] * c + term.as_[ax] * s;
                vel[ax] += w * (-term.ac[ax] * s + term.as_[ax] * c);
            }
        }
    }
    (pos, vel)
}

#[inline]
pub fn apply_carrier_forward(
    car_mode: u8,
    car: Option<&BodyCarrier>,
    kepler_sf: Option<(&[f64; 9], f64, u8)>,
    res_pos: [f64; 3],
    res_vel: [f64; 3],
    jd_tdb: f64,
    dt_offset: f64,
) -> ([f64; 3], [f64; 3]) {
    match car_mode {
        CARRIER_NONE => (res_pos, res_vel),
        CARRIER_KEPLER_SF => {
            let Some((kp, t_c, flags)) = kepler_sf else { return (res_pos, res_vel) };
            let dt = (jd_tdb - t_c) + dt_offset;
            let (p0, v0) = eval_kepler_raw(
                &[kp[0], kp[1], kp[2]],
                &[kp[3], kp[4], kp[5]],
                kp[6],
                kp[7],
                kp[8],
                dt,
                (flags & 1) != 0,
            );
            (
                [res_pos[0] + p0[0], res_pos[1] + p0[1], res_pos[2] + p0[2]],
                [res_vel[0] + v0[0], res_vel[1] + v0[1], res_vel[2] + v0[2]],
            )
        }
        CARRIER_COROTATING | CARRIER_HARM_COROT => {
            let Some(c) = car else { return (res_pos, res_vel) };
            let mut p_loc = res_pos;
            let mut v_loc = res_vel;
            if car_mode == CARRIER_HARM_COROT {
                let (hp, hv) = eval_harmonic_frame(c, jd_tdb, dt_offset);
                for a in 0..3 {
                    p_loc[a] += hp[a];
                    v_loc[a] += hv[a];
                }
            }
            if c.omega_rad_day == 0.0 {
                return (
                    mat3_mul_vec(&c.q_mat, p_loc),
                    mat3_mul_vec(&c.q_mat, v_loc),
                );
            }
            let (theta, omega_inst) = eval_corot_phase(c, jd_tdb, dt_offset);
            let (st, ct) = theta.sin_cos();
            let (ux, uy, uz) = (p_loc[0], p_loc[1], p_loc[2]);
            let (dux, duy, duz) = (
                v_loc[0] - omega_inst * uy,
                v_loc[1] + omega_inst * ux,
                v_loc[2],
            );
            let r_orb = [ct * ux - st * uy, st * ux + ct * uy, uz];
            let v_orb = [ct * dux - st * duy, st * dux + ct * duy, duz];
            (mat3_mul_vec(&c.q_mat, r_orb), mat3_mul_vec(&c.q_mat, v_orb))
        }
        CARRIER_KEPLER_HARM => {
            let Some((kp, t_c, flags)) = kepler_sf else { return (res_pos, res_vel) };
            let dt = (jd_tdb - t_c) + dt_offset;
            let (p0, v0) = eval_kepler_raw(
                &[kp[0], kp[1], kp[2]],
                &[kp[3], kp[4], kp[5]],
                kp[6],
                kp[7],
                kp[8],
                dt,
                (flags & 1) != 0,
            );
            let Some(c) = car else { return (res_pos, res_vel) };
            let (hp, hv) = eval_harmonic_frame(c, jd_tdb, dt_offset);
            let h_icrs = mat3_mul_vec(&c.q_mat, hp);
            let hv_icrs = mat3_mul_vec(&c.q_mat, hv);
            (
                [res_pos[0] + p0[0] + h_icrs[0], res_pos[1] + p0[1] + h_icrs[1], res_pos[2] + p0[2] + h_icrs[2]],
                [res_vel[0] + v0[0] + hv_icrs[0], res_vel[1] + v0[1] + hv_icrs[1], res_vel[2] + v0[2] + hv_icrs[2]],
            )
        }
        _ => (res_pos, res_vel),
    }
}

#[inline]
pub fn remove_carrier_pos(
    car_mode: u8,
    car: Option<&BodyCarrier>,
    kepler_sf: Option<(&[f64; 9], f64, u8)>,
    pos_icrs: [f64; 3],
    jd_tdb: f64,
) -> [f64; 3] {
    match car_mode {
        CARRIER_NONE => pos_icrs,
        CARRIER_KEPLER_SF => {
            let Some((kp, t_c, flags)) = kepler_sf else { return pos_icrs };
            let (p0, _) = eval_kepler_raw(
                &[kp[0], kp[1], kp[2]],
                &[kp[3], kp[4], kp[5]],
                kp[6],
                kp[7],
                kp[8],
                jd_tdb - t_c,
                (flags & 1) != 0,
            );
            [pos_icrs[0] - p0[0], pos_icrs[1] - p0[1], pos_icrs[2] - p0[2]]
        }
        CARRIER_COROTATING | CARRIER_HARM_COROT => {
            let Some(c) = car else { return pos_icrs };
            let r_orb = mat3_mul_vec(&c.q_t, pos_icrs);
            let mut u = if c.omega_rad_day == 0.0 {
                r_orb
            } else {
                let (theta, _) = eval_corot_phase(c, jd_tdb, 0.0);
                let (st, ct) = theta.sin_cos();
                [ct * r_orb[0] + st * r_orb[1], -st * r_orb[0] + ct * r_orb[1], r_orb[2]]
            };
            if car_mode == CARRIER_HARM_COROT {
                let (hp, _) = eval_harmonic_frame(c, jd_tdb, 0.0);
                u[0] -= hp[0];
                u[1] -= hp[1];
                u[2] -= hp[2];
            }
            u
        }
        CARRIER_KEPLER_HARM => {
            let Some((kp, t_c, flags)) = kepler_sf else { return pos_icrs };
            let (p0, _) = eval_kepler_raw(
                &[kp[0], kp[1], kp[2]],
                &[kp[3], kp[4], kp[5]],
                kp[6],
                kp[7],
                kp[8],
                jd_tdb - t_c,
                (flags & 1) != 0,
            );
            let Some(c) = car else { return pos_icrs };
            let (hp, _) = eval_harmonic_frame(c, jd_tdb, 0.0);
            let h_icrs = mat3_mul_vec(&c.q_mat, hp);
            [
                pos_icrs[0] - p0[0] - h_icrs[0],
                pos_icrs[1] - p0[1] - h_icrs[1],
                pos_icrs[2] - p0[2] - h_icrs[2],
            ]
        }
        _ => pos_icrs,
    }
}

/// MSB-first bit reader using 64-bit `leading_zeros` and safe bounds-aware refill.
struct BitReader<'a> {
    data: &'a [u8],
    byte_pos: usize,
    buf: u64,
    bits_left: u32,
}

impl<'a> BitReader<'a> {
    #[inline]
    fn load_word(data: &[u8], off: usize) -> u64 {
        if off + 8 <= data.len() {
            u64::from_be_bytes(data[off..off + 8].try_into().unwrap())
        } else {
            let mut tmp = [0u8; 8];
            let avail = data.len().saturating_sub(off).min(8);
            tmp[..avail].copy_from_slice(&data[off..off + avail]);
            u64::from_be_bytes(tmp)
        }
    }

    #[inline]
    fn new(data: &'a [u8], off: usize) -> Self {
        let word = Self::load_word(data, off);
        Self {
            data,
            byte_pos: off,
            buf: word,
            bits_left: 64,
        }
    }

    #[inline(always)]
    fn refill(&mut self) {
        let consumed_bits = 64 - self.bits_left;
        let consumed_bytes = (consumed_bits >> 3) as usize;
        self.byte_pos += consumed_bytes;
        let bit_off = consumed_bits & 7;
        let word = Self::load_word(self.data, self.byte_pos);
        self.buf = word << bit_off;
        self.bits_left = 64 - bit_off; // guaranteed >= 57
    }

    #[inline(always)]
    fn read_u64_le48(&mut self, n: u32) -> u64 {
        if n == 0 {
            return 0;
        }
        if self.bits_left < n {
            self.refill();
        }
        let v = self.buf >> (64 - n);
        self.buf <<= n;
        self.bits_left -= n;
        v
    }

    #[inline(always)]
    fn read_u64(&mut self, n: u32) -> u64 {
        if n <= 48 {
            self.read_u64_le48(n)
        } else {
            let lo_bits = 32;
            let hi_bits = n - lo_bits;
            let hi = self.read_u64_le48(hi_bits);
            let lo = self.read_u64_le48(lo_bits);
            (hi << lo_bits) | lo
        }
    }

    #[inline(always)]
    fn read_signed(&mut self, n: u32) -> i64 {
        if n == 0 {
            return 0;
        }
        let raw = self.read_u64(n);
        if n >= 64 {
            return raw as i64;
        }
        let sh = 64 - n;
        ((raw << sh) as i64) >> sh
    }

    #[inline(always)]
    fn read_rice_signed(&mut self, m: u32) -> i64 {
        if m >= RICE_ZERO_CHANNEL {
            return 0;
        }
        if self.bits_left < 25 {
            self.refill();
        }
        let q = self.buf.leading_zeros().min(self.bits_left);
        let u = if q < ESCAPE_UNARY_LIMIT {
            let consume = q + 1;
            self.buf <<= consume;
            self.bits_left -= consume;
            let rem = self.read_u64_le48(m);
            ((q as u64) << m) | rem
        } else {
            self.buf <<= 25;
            self.bits_left -= 25;
            let len = (self.read_u64_le48(6) as u32) + 1;
            self.read_u64(len)
        };
        zigzag_decode(u)
    }
}

/// Matching MSB-first bit writer for `BitReader`.
pub struct BitWriter {
    pub out: Vec<u8>,
    buf: u64,
    bits_used: u32,
}

impl BitWriter {
    pub fn with_capacity(cap: usize) -> Self {
        Self {
            out: Vec::with_capacity(cap),
            buf: 0,
            bits_used: 0,
        }
    }

    #[inline(always)]
    fn flush_bytes(&mut self) {
        while self.bits_used >= 8 {
            self.out.push((self.buf >> 56) as u8);
            self.buf <<= 8;
            self.bits_used -= 8;
        }
    }

    #[inline(always)]
    pub fn write_u64_le48(&mut self, val: u64, n: u32) {
        if n == 0 {
            return;
        }
        let masked = val & ((1u64 << n) - 1);
        self.buf |= masked << (64 - self.bits_used - n);
        self.bits_used += n;
        if self.bits_used >= 16 {
            self.flush_bytes();
        }
    }

    #[inline(always)]
    pub fn write_u64(&mut self, val: u64, n: u32) {
        if n <= 48 {
            self.write_u64_le48(val, n);
        } else {
            let lo_bits = 32;
            let hi_bits = n - lo_bits;
            self.write_u64_le48(val >> lo_bits, hi_bits);
            self.write_u64_le48(val & 0xFFFF_FFFF, lo_bits);
        }
    }

    #[inline(always)]
    pub fn write_signed(&mut self, val: i64, n: u32) {
        if n == 0 {
            return;
        }
        let raw = val as u64;
        self.write_u64(raw, n);
    }

    #[inline(always)]
    pub fn write_rice_signed(&mut self, val: i64, m: u32) {
        if m >= RICE_ZERO_CHANNEL {
            return;
        }
        let u = zigzag_encode(val);
        let q = u >> m;
        if q < ESCAPE_UNARY_LIMIT as u64 {
            let q_u32 = q as u32;
            // Write `q` zeros followed by `1`, then `m` LSBs
            self.write_u64_le48(1u64, q_u32 + 1);
            if m > 0 {
                self.write_u64_le48(u & ((1u64 << m) - 1), m);
            }
        } else {
            // Bounded-unary escape: 24 zeros + 1 stop bit + 6-bit (bitlen-1) + raw bits
            self.write_u64_le48(1u64, 25);
            let bitlen = (64 - u.leading_zeros()).max(1);
            self.write_u64_le48((bitlen - 1) as u64, 6);
            self.write_u64(u, bitlen);
        }
    }

    pub fn finish(&mut self) {
        if self.bits_used > 0 {
            self.flush_bytes();
            if self.bits_used > 0 {
                self.out.push((self.buf >> 56) as u8);
                self.buf = 0;
                self.bits_used = 0;
            }
        }
    }
}

#[inline]
pub fn rice_bit_cost(val: i64, m: u32) -> usize {
    let u = zigzag_encode(val);
    let q = u >> m;
    if q < ESCAPE_UNARY_LIMIT as u64 {
        (q as usize) + 1 + (m as usize)
    } else {
        let bitlen = (64 - u.leading_zeros()).max(1) as usize;
        25 + 6 + bitlen
    }
}

/// Shared bit-exact integer boundary/AR2 predictor for one segment's axis `ax`.
#[inline]
fn predict_axis_c2_ar2(
    s: usize,
    n: usize,
    g: &[u32; MAX_NCF],
    ar_w1: &[i16; MAX_NCF],
    ar_w2: &[i16; MAX_NCF],
    q_prev1: &[i64; MAX_NCF],
    q_prev2: &[i64; MAX_NCF],
    q_curr: &mut [i64; MAX_NCF],
    // Either read residuals (Some(br)) or compute residuals from already-populated q_curr (None)
    mut residuals_out: Option<&mut [i64; MAX_NCF]>,
    mut br_and_m: Option<(&mut BitReader<'_>, &[u32; MAX_NCF])>,
) {
    let (mut y0, mut y1, mut y2) = (0i64, 0i64, 0i64);
    for k in 0..n {
        let ck = q_prev1[k] << g[k];
        y0 = y0.wrapping_add(ck);
        y1 = y1.wrapping_add(W1[k].wrapping_mul(ck));
        y2 = y2.wrapping_add(W2[k].wrapping_mul(ck));
    }

    let (mut t0, mut t1, mut t2) = (0i64, 0i64, 0i64);
    for k in (3..n).rev() {
        let pred = if s >= 2 {
            let w1 = ar_w1[k] as i64;
            let w2 = ar_w2[k] as i64;
            if w1 == 0 && w2 == 0 {
                0
            } else {
                (w1.wrapping_mul(q_prev1[k])
                    .wrapping_add(w2.wrapping_mul(q_prev2[k]))
                    .wrapping_add(8192))
                    >> 14
            }
        } else {
            0
        };
        let qk = if let Some((ref mut br, m_ax)) = br_and_m {
            let r = br.read_rice_signed(m_ax[k]);
            let val = pred.wrapping_add(r);
            q_curr[k] = val;
            val
        } else {
            let val = q_curr[k];
            if let Some(ref mut out) = residuals_out {
                out[k] = val.wrapping_sub(pred);
            }
            val
        };
        let ck = qk << g[k];
        let sign = if (k & 1) == 0 { 1i64 } else { -1i64 };
        t0 = t0.wrapping_add(sign.wrapping_mul(ck));
        t1 = t1.wrapping_sub(sign.wrapping_mul(W1[k]).wrapping_mul(ck));
        t2 = t2.wrapping_add(sign.wrapping_mul(W2[k]).wrapping_mul(ck));
    }

    let c2 = if n > 2 {
        let p2 = rshift_round(y2.wrapping_sub(t2), g[2] + 2);
        let q2 = if let Some((ref mut br, m_ax)) = br_and_m {
            let r = br.read_rice_signed(m_ax[2]);
            let val = p2.wrapping_add(r);
            q_curr[2] = val;
            val
        } else {
            let val = q_curr[2];
            if let Some(ref mut out) = residuals_out {
                out[2] = val.wrapping_sub(p2);
            }
            val
        };
        q2 << g[2]
    } else {
        0
    };

    let c1 = if n > 1 {
        let p1 = rshift_round(y1.wrapping_add(c2 << 2).wrapping_sub(t1), g[1]);
        let q1 = if let Some((ref mut br, m_ax)) = br_and_m {
            let r = br.read_rice_signed(m_ax[1]);
            let val = p1.wrapping_add(r);
            q_curr[1] = val;
            val
        } else {
            let val = q_curr[1];
            if let Some(ref mut out) = residuals_out {
                out[1] = val.wrapping_sub(p1);
            }
            val
        };
        q1 << g[1]
    } else {
        0
    };

    let p0 = rshift_round(y0.wrapping_add(c1).wrapping_sub(c2).wrapping_sub(t0), g[0]);
    if let Some((br, m_ax)) = br_and_m {
        let r = br.read_rice_signed(m_ax[0]);
        q_curr[0] = p0.wrapping_add(r);
    } else if let Some(out) = residuals_out {
        out[0] = q_curr[0].wrapping_sub(p0);
    }
}

#[inline]
pub fn compute_axis_residuals(
    s: usize,
    n: usize,
    g: &[u32; MAX_NCF],
    ar_w1: &[i16; MAX_NCF],
    ar_w2: &[i16; MAX_NCF],
    q_prev1: &[i64; MAX_NCF],
    q_prev2: &[i64; MAX_NCF],
    q_curr: &[i64; MAX_NCF],
) -> [i64; MAX_NCF] {
    let mut copy_q = *q_curr;
    let mut res = [0i64; MAX_NCF];
    predict_axis_c2_ar2(
        s,
        n,
        g,
        ar_w1,
        ar_w2,
        q_prev1,
        q_prev2,
        &mut copy_q,
        Some(&mut res),
        None,
    );
    res
}

#[repr(align(32))]
#[derive(Clone, Copy)]
struct TlsCzSlot {
    c_aos: [[f64; 4]; MAX_NCF],
    kepler: [f64; 9],
    sf_tc_jd: f64,
    tag: u64,
    ncf: u8,
    sf_flags: u8,
    has_kepler: bool,
}

impl Default for TlsCzSlot {
    fn default() -> Self {
        Self {
            c_aos: [[0.0; 4]; MAX_NCF],
            kepler: [0.0; 9],
            sf_tc_jd: 0.0,
            tag: 0,
            ncf: 0,
            sf_flags: 0,
            has_kepler: false,
        }
    }
}

#[derive(Clone, Copy, Default)]
struct DeMemoEntry {
    tag: u64,
    jd_bits: u64,
    dt_bits: u64,
    pos: [f64; 3],
    vel: [f64; 3],
}

struct TlsCzTable {
    de441_slots: Box<[TlsCzSlot]>,
    de441_memo: [[DeMemoEntry; DE441_MEMO_WAYS]; DE441_BODIES],
    de441_memo_rr: [u8; DE441_BODIES],
    aux_slots: Option<Box<[TlsCzSlot]>>,
    aux_rr: Option<Box<[u8]>>,
}

impl TlsCzTable {
    fn new() -> Self {
        Self {
            de441_slots: vec![TlsCzSlot::default(); DE441_BODIES * DE441_RING_SEGS]
                .into_boxed_slice(),
            de441_memo: [[DeMemoEntry::default(); DE441_MEMO_WAYS]; DE441_BODIES],
            de441_memo_rr: [0; DE441_BODIES],
            aux_slots: None,
            aux_rr: None,
        }
    }

    #[inline]
    fn ensure_aux(&mut self) -> (&mut [TlsCzSlot], &mut [u8]) {
        let slots = self
            .aux_slots
            .get_or_insert_with(|| vec![TlsCzSlot::default(); AUX_SLOTS].into_boxed_slice());
        let rr = self
            .aux_rr
            .get_or_insert_with(|| vec![0u8; AUX_SETS].into_boxed_slice());
        (slots, rr)
    }
}

thread_local! {
    static TLS_CZ: UnsafeCell<Option<TlsCzTable>> = const { UnsafeCell::new(None) };
}

#[inline(always)]
fn make_tag(blob_gen: u64, arch_tag: u8, body_idx: usize, seg_idx: usize) -> u64 {
    ((blob_gen & 0x7FFF) << 49)
        | (1u64 << 48)
        | (((arch_tag as u64) & 0xF) << 44)
        | (((body_idx as u64) & 0xFFF) << 32)
        | (seg_idx as u64)
}

#[inline(always)]
fn de441_slot_index(body_idx: usize, seg_idx: usize) -> usize {
    body_idx * DE441_RING_SEGS + (seg_idx & (DE441_RING_SEGS - 1))
}

#[inline(always)]
fn aux_set_index(arch_tag: u8, body_idx: usize) -> usize {
    (((arch_tag as usize) ^ 2).wrapping_mul(115)).wrapping_add(body_idx) & (AUX_SETS - 1)
}

pub fn parse_cz01(root: &[u8], start_off: usize, len: usize, arch_tag: u8) -> Result<ParCz01Archive, String> {
    if !span_fits(start_off, len, 1, root.len()) || len < 64 {
        return Err("PARABOLA-CZ-01 span out of bounds".to_string());
    }
    let b = &root[start_off..start_off + len];
    if b[0..16] != CZ01_MAGIC {
        return Err("Invalid PARABOLA-CZ-01 magic".to_string());
    }
    let version = le_u32(b, 16);
    if version != CZ01_VERSION {
        return Err(format!("Unsupported PARABOLA-CZ-01 version {version}"));
    }
    let body_count = le_u32(b, 20) as usize;
    let emrat = le_f64(b, 24);
    let t0_jd = le_f64(b, 32);
    let t1_jd = le_f64(b, 40);
    let dir_off = le_u64(b, 48) as usize;
    let stored_crc = le_u32(b, 56);
    let flags = le_u32(b, 60);

    if b.len() < 64 + TAIL_SLOP_BYTES {
        return Err("PARABOLA-CZ-01 missing trailing slop".to_string());
    }
    if stored_crc != 0 {
        let calc = crc32_ieee(&b[64..b.len() - TAIL_SLOP_BYTES]);
        if calc != stored_crc {
            return Err(format!(
                "PARABOLA-CZ-01 CRC32 mismatch: expected {stored_crc:#010x}, got {calc:#010x}"
            ));
        }
    }

    if !span_fits(dir_off, body_count, 256, b.len()) {
        return Err("PARABOLA-CZ-01 BodyDir table out of bounds".to_string());
    }

    let names_start = dir_off + body_count * 256;
    let mut bodies = Vec::with_capacity(body_count);
    let mut major_fast = [u16::MAX; 16];
    let mut by_naif = HashMap::with_capacity(body_count);
    let mut by_mpc = HashMap::with_capacity(body_count);

    for bi in 0..body_count {
        let o = dir_off + bi * 256;
        let naif_id = le_i32(b, o);
        let aux_id = le_u32(b, o + 4);
        let ncf = b[o + 8] as usize;
        let sf_segs = b[o + 9] as usize;
        let carrier_mode = b[o + 10];
        let pred_cfg = b[o + 11];
        let center_id = b[o + 12];
        let orbit_class = b[o + 13];
        let name_off = le_u16(b, o + 14);
        let nrec = le_u32(b, o + 16) as usize;
        let nsf = le_u32(b, o + 20) as usize;
        let bt0 = le_f64(b, o + 24);
        let bt1 = le_f64(b, o + 32);
        let seg_days = le_f64(b, o + 40);
        let carrier_off = le_u64(b, o + 48) as usize;
        let sf_index_off = le_u64(b, o + 56) as usize;
        let sf_data_off = le_u64(b, o + 64) as usize;

        if ncf == 0 || ncf > MAX_NCF || sf_segs == 0 || seg_days <= 0.0 || nrec == 0 {
            return Err(format!("PARABOLA-CZ-01 body {naif_id} has invalid geometry"));
        }
        if carrier_mode > CARRIER_KEPLER_HARM {
            return Err(format!("PARABOLA-CZ-01 body {naif_id} unknown carrier mode {carrier_mode}"));
        }
        if !span_fits(sf_index_off, nsf.saturating_add(1), 4, b.len()) {
            return Err(format!("PARABOLA-CZ-01 body {naif_id} sf_index out of bounds"));
        }
        // Every superframe must exist for every segment, and each header must lie inside the blob,
        // so decode_superframe_segments can index without further checks.
        if nsf.saturating_mul(sf_segs) < nrec {
            return Err(format!("PARABOLA-CZ-01 body {naif_id} sf_index too short"));
        }
        let sf_hdr = 4 + if matches!(carrier_mode, CARRIER_KEPLER_SF | CARRIER_KEPLER_HARM) { 72 } else { 0 } + 2 * ncf;
        for i in 0..=nsf {
            let rel = le_u32(b, sf_index_off + i * 4) as usize;
            let need = if i < nsf { sf_hdr } else { 0 }; // entry nsf is the end marker
            if !sf_data_off.checked_add(rel).is_some_and(|so| span_fits(so, need, 1, b.len())) {
                return Err(format!("PARABOLA-CZ-01 body {naif_id} sf_data out of bounds"));
            }
        }

        let mut exp2 = [0i8; MAX_NCF];
        let mut exp_min = 127i8;
        for k in 0..MAX_NCF {
            exp2[k] = b[o + 72 + k] as i8;
            if k < ncf && exp2[k] < exp_min {
                exp_min = exp2[k];
            }
        }
        let mut rel_shifts = [0u32; MAX_NCF];
        let mut scales = [1.0f64; MAX_NCF];
        for k in 0..ncf {
            rel_shifts[k] = ((exp2[k] as i32) - (exp_min as i32)).max(0) as u32;
            scales[k] = pow2_i8(exp2[k]);
        }

        let mut kf_bits = [0u8; MAX_NCF];
        kf_bits.copy_from_slice(&b[o + 96..o + 96 + MAX_NCF]);
        let mut ar_w1 = [0i16; MAX_NCF];
        let mut ar_w2 = [0i16; MAX_NCF];
        for k in 0..MAX_NCF {
            ar_w1[k] = le_i16(b, o + 120 + k * 2);
            ar_w2[k] = le_i16(b, o + 168 + k * 2);
        }
        let tol_pos_au = le_f32(b, o + 216);
        let tol_vel_aud = le_f32(b, o + 220);

        let name = if (flags & CZ01_FLAG_NAME_TABLE) != 0 && name_off != u16::MAX {
            let np = names_start + name_off as usize;
            if np < b.len() {
                let tail = &b[np..];
                let nul = tail.iter().position(|&c| c == 0).unwrap_or(tail.len());
                String::from_utf8_lossy(&tail[..nul]).into_owned()
            } else {
                String::new()
            }
        } else {
            String::new()
        };

        let carrier = if carrier_off != 0 {
            Some(parse_carrier(b, carrier_off)?)
        } else {
            None
        };
        if matches!(
            carrier_mode,
            CARRIER_COROTATING | CARRIER_HARM_COROT | CARRIER_KEPLER_HARM
        ) && carrier.is_none()
        {
            return Err(format!("PARABOLA-CZ-01 body {naif_id} missing BodyCarrier"));
        }

        if let Some(ms) = major_slot_for_naif(naif_id) {
            major_fast[ms] = bi as u16;
        }
        by_naif.insert(naif_id, bi);
        if aux_id != 0 {
            by_mpc.insert(aux_id, bi);
        }

        bodies.push(Cz01BodyMeta {
            naif_id,
            aux_id,
            ncf,
            sf_segs,
            carrier_mode,
            pred_cfg,
            center_id,
            orbit_class,
            name,
            nrec,
            nsf,
            t0_jd: bt0,
            t1_jd: bt1,
            seg_days,
            inv_half_seg: 2.0 / seg_days,
            sf_index_off,
            sf_data_off,
            exp2,
            exp_min,
            rel_shifts,
            scales,
            kf_bits,
            ar_w1,
            ar_w2,
            tol_pos_au,
            tol_vel_aud,
            carrier,
        });
    }

    Ok(ParCz01Archive {
        start_off,
        len,
        arch_tag,
        flags,
        emrat,
        t0_jd,
        t1_jd,
        bodies,
        major_fast,
        by_naif,
        by_mpc,
    })
}

fn parse_carrier(b: &[u8], off: usize) -> Result<BodyCarrier, String> {
    if !span_fits(off, 144, 1, b.len()) {
        return Err("PARABOLA-CZ-01 BodyCarrier out of bounds".to_string());
    }
    let mut q_mat = [[0.0f64; 3]; 3];
    let mut q_t = [[0.0f64; 3]; 3];
    for r in 0..3 {
        for c in 0..3 {
            let v = le_f64(b, off + (r * 3 + c) * 8);
            q_mat[r][c] = v;
            q_t[c][r] = v;
        }
    }
    let corot_c0_rev = le_f64(b, off + 72);
    let rev_per_day = le_f64(b, off + 80);
    let corot_c1_lo = le_f64(b, off + 88);
    let omega_rad_day = le_f64(b, off + 96);
    let n_fund = b[off + 104] as usize;
    let n_terms = le_u16(b, off + 105) as usize;
    let corot_poly_cy = [
        le_f64(b, off + 112),
        le_f64(b, off + 120),
        le_f64(b, off + 128),
        le_f64(b, off + 136),
    ];
    if n_fund > 4 || n_terms > 128 {
        return Err("PARABOLA-CZ-01 BodyCarrier fund/term count invalid".to_string());
    }
    let fund_off = off + 144;
    let terms_off = fund_off + n_fund * 64;
    if !span_fits(terms_off, n_terms, 56, b.len()) {
        return Err("PARABOLA-CZ-01 BodyCarrier tables out of bounds".to_string());
    }
    let mut fund = Vec::with_capacity(n_fund);
    for i in 0..n_fund {
        let fo = fund_off + i * 64;
        fund.push(FundPhase {
            c0_rev: le_f64(b, fo),
            c1_rev_day: le_f64(b, fo + 8),
            c1_lo_rev_day: le_f64(b, fo + 16),
            poly_cy: [
                le_f64(b, fo + 24),
                le_f64(b, fo + 32),
                le_f64(b, fo + 40),
                le_f64(b, fo + 48),
            ],
        });
    }
    let mut terms = Vec::with_capacity(n_terms);
    for i in 0..n_terms {
        let to = terms_off + i * 56;
        terms.push(HarmTerm {
            m: [
                b[to] as i8,
                b[to + 1] as i8,
                b[to + 2] as i8,
                b[to + 3] as i8,
            ],
            axis_mask: b[to + 4],
            ac: [le_f64(b, to + 8), le_f64(b, to + 16), le_f64(b, to + 24)],
            as_: [le_f64(b, to + 32), le_f64(b, to + 40), le_f64(b, to + 48)],
        });
    }
    Ok(BodyCarrier {
        q_mat,
        q_t,
        corot_c0_rev,
        rev_per_day,
        corot_c1_lo,
        corot_poly_cy,
        omega_rad_day,
        fund,
        terms,
    })
}

impl ParCz01Archive {
    #[inline]
    pub fn allow_moseph_fallback(&self) -> bool {
        (self.flags & CZ01_FLAG_ALLOW_MOSEPH_FALLBACK) != 0
    }

    #[inline]
    pub fn find_body_index(&self, naif_id: i32) -> Option<usize> {
        if let Some(ms) = major_slot_for_naif(naif_id) {
            let idx = self.major_fast[ms];
            if idx != u16::MAX {
                return Some(idx as usize);
            }
        }
        self.by_naif.get(&naif_id).copied()
    }

    #[inline]
    pub fn body_span(&self, naif_id: i32) -> Option<(f64, f64)> {
        let bi = self.find_body_index(naif_id)?;
        let m = &self.bodies[bi];
        Some((m.t0_jd, m.t1_jd))
    }

    #[inline]
    pub fn find_mpc_index(&self, mpc_id: u32) -> Option<usize> {
        self.by_mpc.get(&mpc_id).copied()
    }

    #[inline]
    pub fn eval_offset(
        &self,
        root: &[u8],
        naif_id: i32,
        jd_tdb: f64,
        dt_offset: f64,
    ) -> Option<([f64; 3], [f64; 3])> {
        let bi = self.find_body_index(naif_id)?;
        let (mut pos, mut vel) = self.eval_body_idx_offset(root, bi, jd_tdb, dt_offset)?;
        if self.bodies[bi].center_id == 10 && naif_id != 10 {
            if let Some(sun_bi) = self.find_body_index(10) {
                let (sp, sv) = self.eval_body_idx_offset(root, sun_bi, jd_tdb, dt_offset)?;
                pos[0] += sp[0];
                pos[1] += sp[1];
                pos[2] += sp[2];
                vel[0] += sv[0];
                vel[1] += sv[1];
                vel[2] += sv[2];
            }
        }
        Some((pos, vel))
    }

    #[inline]
    pub fn eval_by_mpc_offset(
        &self,
        root: &[u8],
        mpc_id: u32,
        jd_tdb: f64,
        dt_offset: f64,
    ) -> Option<([f64; 3], [f64; 3])> {
        let bi = self.find_mpc_index(mpc_id)?;
        self.eval_body_idx_offset(root, bi, jd_tdb, dt_offset)
    }

    #[inline(always)]
    fn eval_slot(
        slot: &TlsCzSlot,
        meta: &Cz01BodyMeta,
        x: f64,
        jd_tdb: f64,
        dt_offset: f64,
    ) -> ([f64; 3], [f64; 3]) {
        let (res_pos, res_vel) =
            eval_cheb3_aos_pos_vel(x, &slot.c_aos[..slot.ncf as usize], meta.inv_half_seg, false);
        let kep = if slot.has_kepler {
            Some((&slot.kepler, slot.sf_tc_jd, slot.sf_flags))
        } else {
            None
        };
        apply_carrier_forward(
            meta.carrier_mode,
            meta.carrier.as_ref(),
            kep,
            res_pos,
            res_vel,
            jd_tdb,
            dt_offset,
        )
    }

    pub fn eval_body_idx_offset(
        &self,
        root: &[u8],
        bi: usize,
        jd_tdb: f64,
        dt_offset: f64,
    ) -> Option<([f64; 3], [f64; 3])> {
        let meta = self.bodies.get(bi)?;
        let t_eff = jd_tdb + dt_offset;
        if !t_eff.is_finite() || t_eff < meta.t0_jd || t_eff > meta.t1_jd {
            return None;
        }
        let blob_gen = BLOB_GEN.load(Ordering::Relaxed);
        let is_de441 = self.arch_tag == 0 && bi < DE441_BODIES;
        let jd_bits = if jd_tdb == 0.0 { 0u64 } else { jd_tdb.to_bits() };
        let dt_bits = if dt_offset == 0.0 {
            0u64
        } else {
            dt_offset.to_bits()
        };
        let memo_tag = (blob_gen << 1) | 1;

        TLS_CZ.with(|cell| {
            let table = unsafe { &mut *cell.get() };
            let tbl = table.get_or_insert_with(TlsCzTable::new);

            if is_de441 {
                for entry in tbl.de441_memo[bi].iter() {
                    if entry.tag == memo_tag
                        && entry.jd_bits == jd_bits
                        && entry.dt_bits == dt_bits
                    {
                        return Some((entry.pos, entry.vel));
                    }
                }
            }

            let seg_idx = (((t_eff - meta.t0_jd) / meta.seg_days).floor().max(0.0) as usize)
                .min(meta.nrec - 1);
            let want_tag = make_tag(blob_gen, self.arch_tag, bi, seg_idx);
            let s0 = meta.t0_jd + (seg_idx as f64) * meta.seg_days;
            let x = (((jd_tdb - s0) + dt_offset) * meta.inv_half_seg - 1.0).clamp(-1.0, 1.0);

            if is_de441 {
                let s_idx = de441_slot_index(bi, seg_idx);
                let out = if tbl.de441_slots[s_idx].tag == want_tag {
                    Self::eval_slot(&tbl.de441_slots[s_idx], meta, x, jd_tdb, dt_offset)
                } else {
                    let sf_idx = seg_idx / meta.sf_segs;
                    let target_rel = seg_idx - sf_idx * meta.sf_segs;
                    let bytes = &root[self.start_off..self.start_off + self.len];
                    Self::decode_superframe_segments(
                        bytes,
                        meta,
                        self.arch_tag,
                        blob_gen,
                        bi,
                        sf_idx,
                        target_rel,
                        SfTarget::De441Ring {
                            slots: &mut tbl.de441_slots,
                        },
                    );
                    Self::eval_slot(&tbl.de441_slots[s_idx], meta, x, jd_tdb, dt_offset)
                };
                let rr = (tbl.de441_memo_rr[bi] as usize) & (DE441_MEMO_WAYS - 1);
                tbl.de441_memo[bi][rr] = DeMemoEntry {
                    tag: memo_tag,
                    jd_bits,
                    dt_bits,
                    pos: out.0,
                    vel: out.1,
                };
                tbl.de441_memo_rr[bi] = ((rr + 1) & (DE441_MEMO_WAYS - 1)) as u8;
                return Some(out);
            }

            let set = aux_set_index(self.arch_tag, bi);
            let w0 = set * AUX_WAYS;
            let bytes = &root[self.start_off..self.start_off + self.len];
            let (aux_slots, aux_rr) = tbl.ensure_aux();

            for way in 0..AUX_WAYS {
                let idx = w0 + way;
                if aux_slots[idx].tag == want_tag {
                    aux_rr[set] = (way as u8) ^ 1;
                    return Some(Self::eval_slot(
                        &aux_slots[idx],
                        meta,
                        x,
                        jd_tdb,
                        dt_offset,
                    ));
                }
            }

            let victim_way = (aux_rr[set] as usize) & (AUX_WAYS - 1);
            aux_rr[set] = (victim_way as u8) ^ 1;
            let dst_idx = w0 + victim_way;
            let sf_idx = seg_idx / meta.sf_segs;
            let target_rel = seg_idx - sf_idx * meta.sf_segs;
            Self::decode_superframe_segments(
                bytes,
                meta,
                self.arch_tag,
                blob_gen,
                bi,
                sf_idx,
                target_rel,
                SfTarget::AuxSingle {
                    slots: aux_slots,
                    dst_idx,
                },
            );
            Some(Self::eval_slot(
                &aux_slots[dst_idx],
                meta,
                x,
                jd_tdb,
                dt_offset,
            ))
        })
    }

    #[cold]
    #[inline(never)]
    #[allow(clippy::too_many_arguments)]
    fn decode_superframe_segments(
        bytes: &[u8],
        meta: &Cz01BodyMeta,
        arch_tag: u8,
        blob_gen: u64,
        bi: usize,
        sf_idx: usize,
        target_rel: usize,
        mut target: SfTarget<'_>,
    ) {
        let sf_off = meta.sf_data_off + le_u32(bytes, meta.sf_index_off + sf_idx * 4) as usize;
        let sf_exp_adj = bytes[sf_off] as i8;
        let sf_flags = bytes[sf_off + 1];
        let first_seg_idx = sf_idx * meta.sf_segs;
        let sf_nseg = (bytes[sf_off + 2] as usize)
            .min(meta.sf_segs)
            .min(meta.nrec - first_seg_idx)
            .max(1);
        let mut cur = sf_off + 4;

        let has_kep = meta.carrier_mode == CARRIER_KEPLER_SF || meta.carrier_mode == CARRIER_KEPLER_HARM;
        let mut kep = [0.0f64; 9];
        if has_kep {
            for j in 0..9 {
                kep[j] = le_f64(bytes, cur + j * 8);
            }
            cur += 72;
        }
        let sf_tc_jd =
            meta.t0_jd + ((first_seg_idx as f64) + 0.5 * (sf_nseg as f64)) * meta.seg_days;

        let n = meta.ncf;
        let mut m_rice = [[RICE_ZERO_CHANNEL; MAX_NCF]; 3];
        for k in 0..n {
            let p = le_u16(bytes, cur + k * 2);
            m_rice[0][k] = (p & 31) as u32;
            m_rice[1][k] = ((p >> 5) & 31) as u32;
            m_rice[2][k] = ((p >> 10) & 31) as u32;
        }
        cur += 2 * n;

        let adj_scale = pow2_i8(sf_exp_adj);
        let mut row_scales = [0.0f64; MAX_NCF];
        for k in 0..n {
            row_scales[k] = meta.scales[k] * adj_scale;
        }

        let mut br = BitReader::new(bytes, cur);
        let mut q_prev2 = [[0i64; MAX_NCF]; 3];
        let mut q_prev1 = [[0i64; MAX_NCF]; 3];

        for ax in 0..3 {
            for k in 0..n {
                q_prev1[ax][k] = br.read_signed(meta.kf_bits[k] as u32);
            }
        }

        let clamped_rel = target_rel.min(sf_nseg - 1);
        let (end_s, write_from_s) = match &target {
            SfTarget::De441Ring { .. } => {
                if sf_nseg <= DE441_RING_SEGS {
                    (sf_nseg, 0)
                } else {
                    let end = (clamped_rel + 1).min(sf_nseg);
                    (end, end.saturating_sub(DE441_RING_SEGS))
                }
            }
            SfTarget::AuxSingle { .. } => {
                let end = (clamped_rel + 1).min(sf_nseg);
                (end, end - 1)
            }
        };

        if write_from_s == 0 {
            target.write(
                bi,
                first_seg_idx,
                arch_tag,
                blob_gen,
                n,
                &row_scales,
                &q_prev1,
                kep,
                sf_tc_jd,
                sf_flags,
                has_kep,
            );
        }

        let mut q_curr = [[0i64; MAX_NCF]; 3];
        for s in 1..end_s {
            for ax in 0..3 {
                predict_axis_c2_ar2(
                    s,
                    n,
                    &meta.rel_shifts,
                    &meta.ar_w1,
                    &meta.ar_w2,
                    &q_prev1[ax],
                    &q_prev2[ax],
                    &mut q_curr[ax],
                    None,
                    Some((&mut br, &m_rice[ax])),
                );
            }
            if s >= write_from_s {
                target.write(
                    bi,
                    first_seg_idx + s,
                    arch_tag,
                    blob_gen,
                    n,
                    &row_scales,
                    &q_curr,
                    kep,
                    sf_tc_jd,
                    sf_flags,
                    has_kep,
                );
            }
            q_prev2 = q_prev1;
            q_prev1 = q_curr;
        }
    }
}

enum SfTarget<'a> {
    De441Ring { slots: &'a mut [TlsCzSlot] },
    AuxSingle { slots: &'a mut [TlsCzSlot], dst_idx: usize },
}

impl<'a> SfTarget<'a> {
    #[inline]
    #[allow(clippy::too_many_arguments)]
    fn write(
        &mut self,
        bi: usize,
        seg_idx: usize,
        arch_tag: u8,
        blob_gen: u64,
        n: usize,
        row_scales: &[f64; MAX_NCF],
        q: &[[i64; MAX_NCF]; 3],
        kep: [f64; 9],
        sf_tc_jd: f64,
        sf_flags: u8,
        has_kep: bool,
    ) {
        let sl = match self {
            SfTarget::De441Ring { slots } => &mut slots[de441_slot_index(bi, seg_idx)],
            SfTarget::AuxSingle { slots, dst_idx } => &mut slots[*dst_idx],
        };
        for k in 0..n {
            let sc = row_scales[k];
            sl.c_aos[k] = [
                (q[0][k] as f64) * sc,
                (q[1][k] as f64) * sc,
                (q[2][k] as f64) * sc,
                0.0,
            ];
        }
        sl.kepler = kep;
        sl.sf_tc_jd = sf_tc_jd;
        sl.sf_flags = sf_flags;
        sl.has_kepler = has_kep;
        sl.ncf = n as u8;
        sl.tag = make_tag(blob_gen, arch_tag, bi, seg_idx);
    }
}

/// Evaluates `sum_{k=0}^{ncf-1} c[k]*T_k(x)` and time derivative without TLS/dispatch overhead.
#[inline]
pub fn eval_clenshaw_3_scalar(
    x: f64,
    c: &[[f64; MAX_NCF]; 3],
    n: usize,
    scale_vel: f64,
) -> ([f64; 3], [f64; 3]) {
    let mut c_aos = [[0.0f64; 4]; MAX_NCF];
    for k in 0..n {
        c_aos[k] = [c[0][k], c[1][k], c[2][k], 0.0];
    }
    eval_cheb3_aos_pos_vel(x, &c_aos[..n], scale_vel, false)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bit_writer_reader_rice_and_escape_roundtrip() {
        let vals: Vec<i64> = vec![
            0, 1, -1, 2, -2, 15, -16, 1023, -1024, 1_000_000, -9_999_999,
            (1i64 << 42) - 7, -(1i64 << 43) + 13, 0, 0,
        ];
        let mut bw = BitWriter::with_capacity(256);
        bw.write_signed(-123456789012345i64, 52);
        for &m in &[0u32, 3, 7, 14, 24] {
            for &v in &vals {
                bw.write_rice_signed(v, m);
            }
        }
        bw.finish();
        bw.out.extend_from_slice(&[0u8; TAIL_SLOP_BYTES]);

        let mut br = BitReader::new(&bw.out, 0);
        assert_eq!(br.read_signed(52), -123456789012345i64);
        for &m in &[0u32, 3, 7, 14, 24] {
            for &v in &vals {
                assert_eq!(br.read_rice_signed(m), v, "mismatch for v={v} m={m}");
            }
        }
        assert_eq!(br.read_rice_signed(RICE_ZERO_CHANNEL), 0);
    }

    #[test]
    fn c2_ar2_integer_predictor_is_bit_exact() {
        let n = 12usize;
        let mut g = [0u32; MAX_NCF];
        g[..n].copy_from_slice(&[5u32, 4, 4, 3, 2, 2, 1, 1, 0, 0, 0, 0]);
        let mut ar_w1 = [0i16; MAX_NCF];
        ar_w1[..n].copy_from_slice(&[0i16, 0, 0, 28000, 24000, 19000, -12000, 0, 0, 0, 0, 0]);
        let mut ar_w2 = [0i16; MAX_NCF];
        ar_w2[..n].copy_from_slice(&[0i16, 0, 0, -10000, -9000, -4000, 0, 0, 0, 0, 0, 0]);
        let mut q_prev2 = [0i64; MAX_NCF];
        q_prev2[..n].copy_from_slice(&[1000i64, -200, 30, -12, 5, -2, 1, 0, 0, 0, 0, 0]);
        let mut q_prev1 = [0i64; MAX_NCF];
        q_prev1[..n].copy_from_slice(&[1045i64, -180, 28, -11, 4, -1, 1, 0, 0, 0, 0, 0]);
        let mut q_actual = [0i64; MAX_NCF];
        q_actual[..n].copy_from_slice(&[1092i64, -162, 25, -10, 3, -1, 0, 1, 0, 0, 0, 0]);

        let res = compute_axis_residuals(2, n, &g, &ar_w1, &ar_w2, &q_prev1, &q_prev2, &q_actual);
        let mut bw = BitWriter::with_capacity(128);
        for k in (0..n).rev() {
            bw.write_rice_signed(res[k], 4);
        }
        bw.finish();
        bw.out.extend_from_slice(&[0u8; TAIL_SLOP_BYTES]);

        let mut br = BitReader::new(&bw.out, 0);
        let m_ax = [4u32; MAX_NCF];
        let mut q_dec = [0i64; MAX_NCF];
        predict_axis_c2_ar2(
            2,
            n,
            &g,
            &ar_w1,
            &ar_w2,
            &q_prev1,
            &q_prev2,
            &mut q_dec,
            None,
            Some((&mut br, &m_ax)),
        );
        assert_eq!(&q_dec[..n], &q_actual[..n]);
    }

    #[test]
    fn kepler_halley_velocity_matches_central_diff() {
        let p = [0.387098_f64, 0.02, -0.01];
        let q = [-0.02_f64, 0.3788, 0.04];
        let e = 0.20563;
        let n = TAU / 87.969;
        let m_c = 1.2345;
        let dt = 17.5;
        let h = 1e-5;
        let (pos, vel) = eval_kepler_raw(&p, &q, e, n, m_c, dt, false);
        let (pp, _) = eval_kepler_raw(&p, &q, e, n, m_c, dt + h, false);
        let (pm, _) = eval_kepler_raw(&p, &q, e, n, m_c, dt - h, false);
        for a in 0..3 {
            let num = (pp[a] - pm[a]) / (2.0 * h);
            assert!(
                (vel[a] - num).abs() < 1e-11,
                "axis {a}: vel={} num={}",
                vel[a],
                num
            );
        }
        assert!(pos[0].is_finite() && pos[1].is_finite() && pos[2].is_finite());
    }

    #[test]
    fn corot_phase_deep_negative_jd_preserves_sub_ulp_smoothness() {
        let rev_per_day = 0.036600995070630693_f64;
        let car = BodyCarrier {
            q_mat: [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]],
            q_t: [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]],
            corot_c0_rev: 0.60643794545210483,
            rev_per_day,
            corot_c1_lo: 0.0,
            omega_rad_day: TAU * rev_per_day,
            corot_poly_cy: [-5.27977e-6, 7.75888e-9, -2.77128e-11, 0.0],
            fund: Vec::new(),
            terms: Vec::new(),
        };
        let t0 = -2_661_627.317_177_f64;
        let h = 2e-5_f64;
        for k in -10..=10 {
            let t = t0 + (k as f64) * h;
            let (tp, _) = eval_corot_phase(&car, t, h);
            let (tm, _) = eval_corot_phase(&car, t, -h);
            let (_, omega) = eval_corot_phase(&car, t, 0.0);
            let mut dth = tp - tm;
            if dth > std::f64::consts::PI {
                dth -= TAU;
            } else if dth < -std::f64::consts::PI {
                dth += TAU;
            }
            let num = dth / (2.0 * h);
            assert!(
                (num - omega).abs() < 1e-10,
                "step k={k}: num={num} omega={omega} diff={}",
                (num - omega).abs()
            );
        }
        // Also verify `two_sum(jd_tdb, -JD_J2000)` captures discarded low bits of `jd_tdb`.
        let (_hi, lo) = two_sum(t0, -JD_J2000);
        assert_ne!(lo, 0.0);
    }

    fn cz_stub(sf0: u32, carrier_mode: u8, carrier_off: u64) -> Vec<u8> {
        let mut b = vec![0u8; 1024];
        b[0..16].copy_from_slice(&CZ01_MAGIC);
        b[16..20].copy_from_slice(&CZ01_VERSION.to_le_bytes());
        b[20..24].copy_from_slice(&1u32.to_le_bytes());
        b[48..56].copy_from_slice(&64u64.to_le_bytes());
        let o = 64;
        b[o + 8] = 4; // ncf
        b[o + 9] = 1; // sf_segs
        b[o + 10] = carrier_mode;
        b[o + 16..o + 20].copy_from_slice(&1u32.to_le_bytes()); // nrec
        b[o + 20..o + 24].copy_from_slice(&1u32.to_le_bytes()); // nsf
        b[o + 40..o + 48].copy_from_slice(&1.0f64.to_le_bytes());
        b[o + 48..o + 56].copy_from_slice(&carrier_off.to_le_bytes());
        b[o + 56..o + 64].copy_from_slice(&400u64.to_le_bytes()); // sf_index_off
        b[o + 64..o + 72].copy_from_slice(&500u64.to_le_bytes()); // sf_data_off
        b[400..404].copy_from_slice(&sf0.to_le_bytes());
        b[404..408].copy_from_slice(&16u32.to_le_bytes());
        b
    }

    #[test]
    fn cz01_rejects_hostile_headers() {
        let ok = cz_stub(0, CARRIER_NONE, 0);
        assert!(parse_cz01(&ok, 0, ok.len(), 0).is_ok());
        let bad_sf = cz_stub(0xFFFF_FFFF, CARRIER_NONE, 0);
        assert!(parse_cz01(&bad_sf, 0, bad_sf.len(), 0).is_err());
        let bad_mode = cz_stub(0, 9, 0);
        assert!(parse_cz01(&bad_mode, 0, bad_mode.len(), 0).is_err());
        let bad_car = cz_stub(0, CARRIER_COROTATING, u64::MAX - 3);
        assert!(parse_cz01(&bad_car, 0, bad_car.len(), 0).is_err());
        let mut huge = ok.clone();
        huge[20..24].copy_from_slice(&0x0400_0000u32.to_le_bytes());
        huge[48..56].copy_from_slice(&(usize::MAX as u64 - 100).to_le_bytes());
        assert!(parse_cz01(&huge, 0, huge.len(), 0).is_err());
        assert!(parse_cz01(&ok, usize::MAX - 5, 100, 0).is_err());
        for n in 0..ok.len() {
            let _ = parse_cz01(&ok[..n], 0, n, 0); // truncation: no panic
        }
    }

    #[test]
    fn carrier_without_data_does_not_panic() {
        let p = [1.0, 2.0, 3.0];
        for mode in [CARRIER_KEPLER_SF, CARRIER_COROTATING, CARRIER_HARM_COROT, CARRIER_KEPLER_HARM] {
            assert_eq!(apply_carrier_forward(mode, None, None, p, p, 2451545.0, 0.0), (p, p));
            assert_eq!(remove_carrier_pos(mode, None, None, p, 2451545.0), p);
        }
    }

    #[test]
    fn crc32_table_matches_check_value() {
        assert_eq!(crc32_ieee(b"123456789"), 0xCBF4_3926);
        assert_eq!(crc32_ieee(b""), 0);
    }
}
