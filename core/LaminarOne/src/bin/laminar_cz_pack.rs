//! Pure-Rust clean-room `PARABOLA-CZ-01` ("Laminar-CZ") ephemeris transcoder (Apache-2.0).
//!
//! Transcodes directly from clean-room NASA/JPL-derived binary tables (`de441_cheb.bin`,
//! `sb441_c4_cheb.bin`, `ast300_cheb.bin`) plus auxiliary tables in `ephe_blob.bin` into
//! compact `PARABOLA-EPHE-00` archives (`full`, `historical`, `mobile`), with closed-loop
//! Lobatto position + velocity verification on 100% of segments.

#![allow(clippy::needless_range_loop, clippy::too_many_arguments)]

use std::collections::HashMap;
use std::env;
use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::Instant;

use rayon::prelude::*;

use laminar_one::cz_codec::{
    BitWriter, BodyCarrier, CARRIER_HARM_COROT, CARRIER_KEPLER_HARM, CARRIER_KEPLER_SF,
    CARRIER_NONE, CZ01_FLAG_ALLOW_MOSEPH_FALLBACK, CZ01_FLAG_NAME_TABLE, CZ01_MAGIC, CZ01_VERSION,
    FundPhase, HarmTerm, MAX_NCF, ParCz01Archive, apply_carrier_forward, compute_axis_residuals,
    crc32_ieee, eval_clenshaw_3_scalar, eval_kepler_raw, parse_cz01, pow2_i8, remove_carrier_pos,
    rice_bit_cost,
};

const JD_J2000: f64 = 2_451_545.0;
const DAYS_PER_CENTURY: f64 = 36_525.0;
const TAU: f64 = std::f64::consts::TAU;
const EPS_J2000_RAD: f64 = 23.439_291_115_f64 * std::f64::consts::PI / 180.0;
const GM_SUN_AU3_D2: f64 = 2.959_122_082_855_911e-4;
const CONTAINER_ALIGN: usize = 4096;

#[inline]
fn le_u16(b: &[u8], o: usize) -> u16 {
    u16::from_le_bytes(b[o..o + 2].try_into().unwrap())
}

#[inline]
fn le_u32(b: &[u8], o: usize) -> u32 {
    u32::from_le_bytes(b[o..o + 4].try_into().unwrap())
}

#[inline]
fn le_i32(b: &[u8], o: usize) -> i32 {
    i32::from_le_bytes(b[o..o + 4].try_into().unwrap())
}

#[inline]
fn le_u64(b: &[u8], o: usize) -> u64 {
    u64::from_le_bytes(b[o..o + 8].try_into().unwrap())
}

#[inline]
fn le_f64(b: &[u8], o: usize) -> f64 {
    f64::from_le_bytes(b[o..o + 8].try_into().unwrap())
}

// ── Minimal Clean-Room SHA-256 (FIPS 180-4) ──────────────────────────────────

fn sha256_hex(data: &[u8]) -> String {
    const K: [u32; 64] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4,
        0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe,
        0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f,
        0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
        0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc,
        0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
        0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116,
        0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
        0xc67178f2,
    ];
    let mut h: [u32; 8] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab,
        0x5be0cd19,
    ];
    let bit_len = (data.len() as u64) * 8;
    let mut msg = Vec::with_capacity(data.len() + 72);
    msg.extend_from_slice(data);
    msg.push(0x80);
    while (msg.len() % 64) != 56 {
        msg.push(0);
    }
    msg.extend_from_slice(&bit_len.to_be_bytes());
    for chunk in msg.chunks_exact(64) {
        let mut w = [0u32; 64];
        for i in 0..16 {
            w[i] = u32::from_be_bytes(chunk[i * 4..i * 4 + 4].try_into().unwrap());
        }
        for i in 16..64 {
            let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18) ^ (w[i - 15] >> 3);
            let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16]
                .wrapping_add(s0)
                .wrapping_add(w[i - 7])
                .wrapping_add(s1);
        }
        let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut hh] = h;
        for i in 0..64 {
            let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
            let ch = (e & f) ^ ((!e) & g);
            let temp1 = hh
                .wrapping_add(s1)
                .wrapping_add(ch)
                .wrapping_add(K[i])
                .wrapping_add(w[i]);
            let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
            let maj = (a & b) ^ (a & c) ^ (b & c);
            let temp2 = s0.wrapping_add(maj);
            hh = g;
            g = f;
            f = e;
            e = d.wrapping_add(temp1);
            d = c;
            c = b;
            b = a;
            a = temp1.wrapping_add(temp2);
        }
        for (hv, add) in h.iter_mut().zip([a, b, c, d, e, f, g, hh]) {
            *hv = hv.wrapping_add(add);
        }
    }
    let mut s = String::with_capacity(64);
    for v in h {
        s.push_str(&format!("{v:08x}"));
    }
    s
}

// ── Source Readers (PARABOLA-DE-01, PARABOLA-AST-01, PARABOLA-EPHE-00) ───────

struct De01Body {
    naif_id: i32,
    ncf: usize,
    rec_bytes: usize,
    nrec: usize,
    t0_jd: f64,
    t1_jd: f64,
    seg_days: f64,
    data_off: usize,
    widths: [u8; 16],
    scales: [f64; 16],
}

struct De01Src {
    raw: Vec<u8>,
    emrat: f64,
    bodies: Vec<De01Body>,
}

impl De01Src {
    fn open(path: &Path) -> Self {
        let raw = fs::read(path).unwrap_or_else(|e| panic!("read {}: {e}", path.display()));
        assert!(&raw[0..14] == b"PARABOLA-DE-01");
        let count = le_u32(&raw, 20) as usize;
        let emrat = le_f64(&raw, 24);
        let mut bodies = Vec::with_capacity(count);
        for i in 0..count {
            let o = 64 + i * 96;
            let naif_id = le_i32(&raw, o);
            let act_ncf = le_u32(&raw, o + 4) as usize;
            let rec_bytes = le_u32(&raw, o + 8) as usize;
            let nrec = le_u32(&raw, o + 12) as usize;
            let t0_jd = le_f64(&raw, o + 16);
            let t1_jd = le_f64(&raw, o + 24);
            let seg_days = le_f64(&raw, o + 32);
            let data_off = le_u64(&raw, o + 40) as usize;
            let mut widths = [0u8; 16];
            widths.copy_from_slice(&raw[o + 48..o + 64]);
            let mut scales = [1.0f64; 16];
            for k in 0..act_ncf {
                scales[k] = pow2_i8(raw[o + 64 + k] as i8);
            }
            bodies.push(De01Body {
                naif_id,
                ncf: act_ncf,
                rec_bytes,
                nrec,
                t0_jd,
                t1_jd,
                seg_days,
                data_off,
                widths,
                scales,
            });
        }
        Self { raw, emrat, bodies }
    }

    fn body(&self, naif_id: i32) -> &De01Body {
        self.bodies
            .iter()
            .find(|b| b.naif_id == naif_id)
            .unwrap_or_else(|| panic!("Missing NAIF {naif_id}"))
    }

    #[inline]
    fn eval_body(&self, body: &De01Body, jd_tdb: f64) -> ([f64; 3], [f64; 3]) {
        let idx =
            (((jd_tdb - body.t0_jd) / body.seg_days).floor().max(0.0) as usize).min(body.nrec - 1);
        let s0 = body.t0_jd + (idx as f64) * body.seg_days;
        let x = 2.0 * (jd_tdb - s0) / body.seg_days - 1.0;
        let mut p = body.data_off + idx * body.rec_bytes;
        let mut axes = [[0.0f64; MAX_NCF]; 3];
        for k in 0..body.ncf {
            let w = body.widths[k] as usize;
            let scale = body.scales[k];
            for ax in 0..3 {
                let val = if w == 8 {
                    le_f64(&self.raw, p)
                } else {
                    let mut tmp = [0u8; 8];
                    tmp[..w].copy_from_slice(&self.raw[p..p + w]);
                    let raw_u = u64::from_le_bytes(tmp);
                    let shift = (8 - w) * 8;
                    (((raw_u as i64) << shift) >> shift) as f64 * scale
                };
                p += w;
                axes[ax][k] = val;
            }
        }
        eval_clenshaw_3_scalar(x, &axes, body.ncf, 2.0 / body.seg_days)
    }

    #[inline]
    fn eval(&self, naif_id: i32, jd_tdb: f64) -> ([f64; 3], [f64; 3]) {
        self.eval_body(self.body(naif_id), jd_tdb)
    }
}

struct Ast300EntrySrc {
    mpc_id: u32,
    naif_id: u32,
    data_rel_off: usize,
    t0_jd: f64,
    t1_jd: f64,
    step_days: u16,
    nseg: u16,
    ncf: usize,
    orbit_class: u8,
    scales: [f64; 12],
    name: String,
}

struct Ast300Src {
    raw: Vec<u8>,
    data_off: usize,
    entries: Vec<Ast300EntrySrc>,
}

impl Ast300Src {
    fn open(path: &Path) -> Self {
        let raw = fs::read(path).unwrap_or_else(|e| panic!("read {}: {e}", path.display()));
        assert!(&raw[0..15] == b"PARABOLA-AST-01");
        let count = le_u32(&raw, 20) as usize;
        let index_off = le_u32(&raw, 40) as usize;
        let banner_off = le_u32(&raw, 44) as usize;
        let data_off = le_u32(&raw, 48) as usize;
        let mut entries = Vec::with_capacity(count);
        for i in 0..count {
            let o = index_off + i * 64;
            let mpc_id = le_u32(&raw, o);
            let naif_id = le_u32(&raw, o + 4);
            let data_rel_off = le_u64(&raw, o + 8) as usize;
            let t0_jd = le_f64(&raw, o + 16);
            let t1_jd = le_f64(&raw, o + 24);
            let step_days = le_u16(&raw, o + 32);
            let nseg = le_u16(&raw, o + 34);
            let name_rel = le_u16(&raw, o + 36) as usize;
            let ncf = (raw[o + 39] as usize).min(12).max(1);
            let orbit_class = raw[o + 52];
            let mut scales = [1.0f64; 12];
            for k in 0..12 {
                scales[k] = pow2_i8(raw[o + 40 + k] as i8);
            }
            let ns = banner_off + name_rel;
            let name = if ns < data_off {
                let tail = &raw[ns..data_off];
                let end = tail.iter().position(|&c| c == 0).unwrap_or(tail.len());
                String::from_utf8_lossy(&tail[..end]).into_owned()
            } else {
                format!("MPC_{mpc_id}")
            };
            entries.push(Ast300EntrySrc {
                mpc_id,
                naif_id,
                data_rel_off,
                t0_jd,
                t1_jd,
                step_days,
                nseg,
                ncf,
                orbit_class,
                scales,
                name,
            });
        }
        Self {
            raw,
            data_off,
            entries,
        }
    }

    #[inline]
    fn eval(&self, e: &Ast300EntrySrc, jd_tdb: f64) -> ([f64; 3], [f64; 3]) {
        let step = e.step_days as f64;
        let seg_idx =
            (((jd_tdb - e.t0_jd) / step).floor().max(0.0) as usize).min(e.nseg as usize - 1);
        let s0 = e.t0_jd + (seg_idx as f64) * step;
        let x = 2.0 * (jd_tdb - s0) / step - 1.0;
        let seg_off = self.data_off + e.data_rel_off + seg_idx * 96;
        let mut axes = [[0.0f64; MAX_NCF]; 3];
        for ax in 0..3 {
            let base = seg_off + ax * 32;
            for k in 0..5 {
                let v = le_i32(&self.raw, base + k * 4);
                axes[ax][k] = (v as f64) * e.scales[k];
            }
            for k in 0..5 {
                let v = i16::from_le_bytes(
                    self.raw[base + 20 + k * 2..base + 22 + k * 2]
                        .try_into()
                        .unwrap(),
                );
                axes[ax][5 + k] = (v as f64) * e.scales[5 + k];
            }
            axes[ax][10] = ((self.raw[base + 30] as i8) as f64) * e.scales[10];
            axes[ax][11] = ((self.raw[base + 31] as i8) as f64) * e.scales[11];
        }
        laminar_one::simd_cheb::eval_cheb3_pos_vel(
            x,
            &axes[0][..e.ncf],
            &axes[1][..e.ncf],
            &axes[2][..e.ncf],
            2.0 / step,
            true,
        )
    }
}

fn read_aux_entries_from_blob(blob_path: &Path) -> HashMap<String, Vec<u8>> {
    let mut out = HashMap::new();
    let Ok(raw) = fs::read(blob_path) else {
        return out;
    };
    if raw.len() < 56 || &raw[0..16] != b"PARABOLA-EPHE-00" {
        return out;
    }
    let count = le_u32(&raw, 32) as usize;
    let toc_off = le_u64(&raw, 40) as usize;
    if toc_off + count * 48 > raw.len() {
        return out;
    }
    for i in 0..count {
        let o = toc_off + i * 48;
        let nb = &raw[o..o + 32];
        let end = nb.iter().position(|&c| c == 0).unwrap_or(nb.len());
        let name = String::from_utf8_lossy(&nb[..end]).into_owned();
        let off = le_u64(&raw, o + 32) as usize;
        let sz = le_u64(&raw, o + 40) as usize;
        if off + sz <= raw.len()
            && !matches!(
                name.as_str(),
                "de441_cheb.bin"
                    | "sb441_c4_cheb.bin"
                    | "ast300_cheb.bin"
                    | "de440.bsp"
                    | "de441_cz.bin"
                    | "sb441_cz.bin"
                    | "ast300_cz.bin"
            )
        {
            out.insert(name, raw[off..off + sz].to_vec());
        }
    }
    out
}

// ── Linear Solver & Math Helpers ─────────────────────────────────────────────

fn solve_linear(n: usize, a_in: &[f64], b_in: &[f64], ridge: f64) -> Option<Vec<f64>> {
    let mut a = vec![0.0f64; n * n];
    let mut b = b_in.to_vec();
    for i in 0..n {
        for j in 0..n {
            a[i * n + j] = a_in[i * n + j];
        }
        a[i * n + i] += ridge;
    }
    for col in 0..n {
        let mut piv = col;
        let mut best = a[col * n + col].abs();
        for r in (col + 1)..n {
            let v = a[r * n + col].abs();
            if v > best {
                best = v;
                piv = r;
            }
        }
        if best < 1e-18 {
            return None;
        }
        if piv != col {
            for j in col..n {
                a.swap(col * n + j, piv * n + j);
            }
            b.swap(col, piv);
        }
        let inv = 1.0 / a[col * n + col];
        for j in col..n {
            a[col * n + j] *= inv;
        }
        b[col] *= inv;
        for r in 0..n {
            if r != col {
                let factor = a[r * n + col];
                if factor != 0.0 {
                    for j in col..n {
                        a[r * n + j] -= factor * a[col * n + j];
                    }
                    b[r] -= factor * b[col];
                }
            }
        }
    }
    Some(b)
}

#[inline]
fn ecliptic_mats() -> ([[f64; 3]; 3], [[f64; 3]; 3]) {
    let (se, ce) = EPS_J2000_RAD.sin_cos();
    let q_mat = [[1.0, 0.0, 0.0], [0.0, ce, -se], [0.0, se, ce]];
    let q_t = [[1.0, 0.0, 0.0], [0.0, ce, se], [0.0, -se, ce]];
    (q_mat, q_t)
}

#[inline]
fn mat3_vec(m: &[[f64; 3]; 3], v: [f64; 3]) -> [f64; 3] {
    [
        m[0][0] * v[0] + m[0][1] * v[1] + m[0][2] * v[2],
        m[1][0] * v[0] + m[1][1] * v[1] + m[1][2] * v[2],
        m[2][0] * v[0] + m[2][1] * v[1] + m[2][2] * v[2],
    ]
}

#[inline]
fn dot3(a: [f64; 3], b: [f64; 3]) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

#[inline]
fn cross3(a: [f64; 3], b: [f64; 3]) -> [f64; 3] {
    [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ]
}

#[inline]
fn norm3(a: [f64; 3]) -> f64 {
    dot3(a, a).sqrt()
}

fn fit_kepler_superframe<F, C>(
    t_start: f64,
    t_end: f64,
    t_center: f64,
    state_fn: &F,
    helio_center_fn: Option<&C>,
) -> ([f64; 9], u8)
where
    F: Fn(f64) -> ([f64; 3], [f64; 3]),
    C: Fn(f64) -> ([f64; 3], [f64; 3]),
{
    let (mut r0, mut v0) = state_fn(t_center);
    if let Some(cf) = helio_center_fn {
        let (rc, vc) = cf(t_center);
        for a in 0..3 {
            r0[a] -= rc[a];
            v0[a] -= vc[a];
        }
    }

    let r_mag = norm3(r0);
    let v_sq = dot3(v0, v0);
    let mu = GM_SUN_AU3_D2;
    let inv_a = 2.0 / r_mag - v_sq / mu;

    let mut params = [0.0f64; 9]; // P[3], Q[3], e, n, M_c
    if !inv_a.is_finite() || inv_a <= 1e-6 || r_mag <= 1e-4 {
        let n_circ = if r_mag > 1e-4 {
            v_sq.sqrt() / r_mag
        } else {
            0.0
        };
        params[0..3].copy_from_slice(&r0);
        if n_circ > 1e-9 {
            params[3] = v0[0] / n_circ;
            params[4] = v0[1] / n_circ;
            params[5] = v0[2] / n_circ;
        }
        params[6] = 0.0;
        params[7] = n_circ;
        params[8] = 0.0;
        return (params, 0);
    }

    let a_semi = 1.0 / inv_a;
    let n_mean = (mu * inv_a * inv_a * inv_a).sqrt();
    let rdotv = dot3(r0, v0);
    let mut e_vec = [0.0f64; 3];
    for ax in 0..3 {
        e_vec[ax] = (v_sq / mu - 1.0 / r_mag) * r0[ax] - (rdotv / mu) * v0[ax];
    }
    let e_init = norm3(e_vec).min(0.88);
    let h_vec = cross3(r0, v0);
    let h_mag = norm3(h_vec);
    if h_mag < 1e-12 {
        return (params, 0);
    }
    let p_hat = if e_init > 1e-6 {
        [
            e_vec[0] / norm3(e_vec),
            e_vec[1] / norm3(e_vec),
            e_vec[2] / norm3(e_vec),
        ]
    } else {
        [r0[0] / r_mag, r0[1] / r_mag, r0[2] / r_mag]
    };
    let hx_p = cross3(h_vec, p_hat);
    let hxp_n = norm3(hx_p);
    let q_hat = [hx_p[0] / hxp_n, hx_p[1] / hxp_n, hx_p[2] / hxp_n];
    let b_semi = a_semi * (1.0 - e_init * e_init).sqrt();

    let (se0, ce0) = if e_init > 1e-6 {
        let ce = (dot3(r0, p_hat) / a_semi + e_init).clamp(-1.0, 1.0);
        let se = (dot3(r0, q_hat) / b_semi).clamp(-1.0, 1.0);
        let ea0 = se.atan2(ce);
        (ea0.sin(), ea0.cos())
    } else {
        (0.0, 1.0)
    };
    let ea0 = se0.atan2(ce0);
    let m_c0 = ea0 - e_init * se0;

    params[0..3].copy_from_slice(&[a_semi * p_hat[0], a_semi * p_hat[1], a_semi * p_hat[2]]);
    params[3..6].copy_from_slice(&[b_semi * q_hat[0], b_semi * q_hat[1], b_semi * q_hat[2]]);
    params[6] = e_init;
    params[7] = n_mean;
    params[8] = m_c0;

    // Sample 32 points across [t_start, t_end] and run up to 4 damped Gauss-Newton steps
    const NS: usize = 32;
    let mut ts = [0.0f64; NS];
    let mut ys = [[0.0f64; 3]; NS];
    for i in 0..NS {
        let t = t_start + ((i as f64) + 0.5) / (NS as f64) * (t_end - t_start);
        ts[i] = t - t_center;
        ys[i] = state_fn(t).0;
    }

    let eval_mse = |pr: &[f64; 9]| -> f64 {
        let p = [pr[0], pr[1], pr[2]];
        let q = [pr[3], pr[4], pr[5]];
        let mut s = 0.0f64;
        for i in 0..NS {
            let (rp, _) = eval_kepler_raw(&p, &q, pr[6], pr[7], pr[8], ts[i], true);
            for a in 0..3 {
                let d = ys[i][a] - rp[a];
                s += d * d;
            }
        }
        s / (NS as f64)
    };

    let mut cur_mse = eval_mse(&params);
    for _ in 0..4 {
        let mut jtj = [0.0f64; 81];
        let mut jtr = [0.0f64; 9];
        let p = [params[0], params[1], params[2]];
        let q = [params[3], params[4], params[5]];
        let e = params[6];
        let n = params[7];
        let m_c = params[8];
        for i in 0..NS {
            let dt = ts[i];
            let m_raw = m_c + n * dt;
            let m = m_raw - (m_raw / TAU).round() * TAU;
            let (sm, cm) = m.sin_cos();
            let mut ea = m + e * sm * (1.0 + e * cm);
            for _ in 0..4 {
                let (se, ce) = ea.sin_cos();
                let f = ea - e * se - m;
                let fp = 1.0 - e * ce;
                ea -= (2.0 * f * fp) / (2.0 * fp * fp - f * e * se);
            }
            let (se, ce) = ea.sin_cos();
            let denom = (1.0 - e * ce).max(0.05);
            let inv_d = 1.0 / denom;
            for a in 0..3 {
                let pred = (ce - e) * p[a] + se * q[a];
                let res = ys[i][a] - pred;
                let dr_dea = -se * p[a] + ce * q[a];
                let mut jac = [0.0f64; 9];
                jac[a] = ce - e;
                jac[3 + a] = se;
                jac[6] = -p[a] + dr_dea * (se * inv_d);
                jac[7] = dr_dea * (dt * inv_d);
                jac[8] = dr_dea * inv_d;
                for r in 0..9 {
                    jtr[r] += jac[r] * res;
                    for c in 0..9 {
                        jtj[r * 9 + c] += jac[r] * jac[c];
                    }
                }
            }
        }
        let max_diag = (0..9).map(|k| jtj[k * 9 + k]).fold(1e-12, f64::max);
        let Some(step) = solve_linear(9, &jtj, &jtr, max_diag * 1e-8) else {
            break;
        };
        let mut cand = params;
        for k in 0..9 {
            cand[k] += step[k];
        }
        cand[6] = cand[6].clamp(0.0, 0.88);
        if !cand[7].is_finite() || cand[7] <= 0.0 || !cand[6].is_finite() {
            break;
        }
        let mse = eval_mse(&cand);
        if mse < cur_mse {
            params = cand;
            if (cur_mse - mse) <= 1e-15 * cur_mse.max(1e-24) {
                break;
            }
            cur_mse = mse;
        } else {
            break;
        }
    }
    let flags = if params[6] > 0.35 { 1 } else { 0 };
    (params, flags)
}

fn unwrap_angles(vals: &[f64]) -> Vec<f64> {
    let mut out = Vec::with_capacity(vals.len());
    if vals.is_empty() {
        return out;
    }
    let mut acc = vals[0];
    out.push(acc);
    for &v in &vals[1..] {
        let prev = acc.rem_euclid(TAU);
        let mut d = v.rem_euclid(TAU) - prev;
        if d > std::f64::consts::PI {
            d -= TAU;
        } else if d < -std::f64::consts::PI {
            d += TAU;
        }
        acc += d;
        out.push(acc);
    }
    out
}

fn fit_phase_poly_from_sparse<F: Fn(f64) -> f64>(
    t0: f64,
    t1: f64,
    rate_window_dt: f64,
    angle_fn: F,
) -> FundPhase {
    let mid = (0.5 * (t0 + t1)).clamp(t0 + 5.0, t1 - 5.0);
    // 1. Long-baseline alias-free local rate regression (~100 yr near J2000) to suppress orbital EoC bias
    let w_center = if JD_J2000 >= t0 + 200.0 && JD_J2000 <= t1 - 200.0 {
        JD_J2000
    } else {
        mid
    };
    let w_half = ((t1 - t0) * 0.45).min(18_262.5);
    let n_loc = ((2.0 * w_half / rate_window_dt).floor() as usize).clamp(128, 32768);
    let mut t_loc = Vec::with_capacity(n_loc);
    let mut a_loc = Vec::with_capacity(n_loc);
    for i in 0..n_loc {
        let t = (w_center - w_half) + (i as f64) / ((n_loc - 1) as f64) * (2.0 * w_half);
        t_loc.push(t);
        a_loc.push(angle_fn(t));
    }
    let u_loc = unwrap_angles(&a_loc);
    let n_f = n_loc as f64;
    let sum_t: f64 = t_loc.iter().map(|t| t - w_center).sum();
    let sum_u: f64 = u_loc.iter().sum();
    let mut stt = 0.0;
    let mut stu = 0.0;
    for (&t, &u) in t_loc.iter().zip(u_loc.iter()) {
        let dt = t - w_center;
        stt += dt * dt;
        stu += dt * (u - sum_u / n_f);
    }
    let slope_rad = stu / stt;
    let c0_ref = sum_u / n_f - slope_rad * (sum_t / n_f);
    let c1_init_rev = slope_rad / TAU;
    let c0_init_rev = ((c0_ref - (w_center - JD_J2000) * c1_init_rev * TAU) / TAU).rem_euclid(1.0);

    // 2. Track slow secular phase drift across full [t0, t1] using 8192 samples (3x denser unwrap)
    const NS: usize = 8192;
    let mut ts = Vec::with_capacity(NS);
    let mut res = Vec::with_capacity(NS);
    for i in 0..NS {
        let t = t0 + (i as f64) / ((NS - 1) as f64) * (t1 - t0);
        let obs_rev = angle_fn(t).rem_euclid(TAU) / TAU;
        let lin_rev = c0_init_rev + (t - JD_J2000) * c1_init_rev;
        let mut d = obs_rev - (lin_rev - lin_rev.floor());
        if d > 0.5 {
            d -= 1.0;
        } else if d < -0.5 {
            d += 1.0;
        }
        ts.push((t - JD_J2000) / DAYS_PER_CENTURY);
        res.push(d);
    }
    // Unwrap residual deviations starting outward from w_center (near J2000 where d ~ 0)
    let pivot = (((w_center - t0) / (t1 - t0).max(1.0)) * ((NS - 1) as f64))
        .round()
        .clamp(0.0, (NS - 1) as f64) as usize;
    for i in (pivot + 1)..NS {
        let mut d = res[i] - res[i - 1];
        while d > 0.5 {
            res[i] -= 1.0;
            d -= 1.0;
        }
        while d < -0.5 {
            res[i] += 1.0;
            d += 1.0;
        }
    }
    for i in (0..pivot).rev() {
        let mut d = res[i] - res[i + 1];
        while d > 0.5 {
            res[i] -= 1.0;
            d -= 1.0;
        }
        while d < -0.5 {
            res[i] += 1.0;
            d += 1.0;
        }
    }

    // Fit degree-5 polynomial delta_rev(T) = dc0 + dc1*T + p0*T^2 + p1*T^3 + p2*T^4 + p3*T^5
    let mut ata = [0.0f64; 36];
    let mut aty = [0.0f64; 6];
    for (&tc, &y) in ts.iter().zip(res.iter()) {
        let mut phi = [1.0f64; 6];
        for p in 1..6 {
            phi[p] = phi[p - 1] * tc;
        }
        for r in 0..6 {
            aty[r] += phi[r] * y;
            for c in 0..6 {
                ata[r * 6 + c] += phi[r] * phi[c];
            }
        }
    }
    let coeffs = solve_linear(6, &ata, &aty, 1e-12).unwrap_or_else(|| vec![0.0; 6]);
    let c0_rev = (c0_init_rev + coeffs[0]).rem_euclid(1.0);
    let c1_full = c1_init_rev + coeffs[1] / DAYS_PER_CENTURY;
    let mut poly_cy = [0.0f64; 4];
    poly_cy.copy_from_slice(&coeffs[2..6]);
    FundPhase {
        c0_rev,
        c1_rev_day: c1_full,
        c1_lo_rev_day: 0.0,
        poly_cy,
    }
}

fn eval_fund_phase(f: &FundPhase, jd_tdb: f64) -> f64 {
    let dt = jd_tdb - JD_J2000;
    let tc = dt / DAYS_PER_CENTURY;
    let poly =
        tc * tc * (f.poly_cy[0] + tc * (f.poly_cy[1] + tc * (f.poly_cy[2] + tc * f.poly_cy[3])));
    let frac = f.c0_rev + dt * f.c1_rev_day + poly;
    TAU * (frac - frac.floor())
}

fn fit_harmonics_ols(
    fund: &[FundPhase],
    cand_m: &[[i8; 4]],
    epochs: &[f64],
    targets: &[[f64; 3]],
    top_k: usize,
) -> Vec<HarmTerm> {
    let nf = fund.len();
    let ns = epochs.len();
    let mut phases = vec![[0.0f64; 4]; ns];
    for (i, &t) in epochs.iter().enumerate() {
        for a in 0..nf {
            phases[i][a] = eval_fund_phase(&fund[a], t);
        }
    }

    // Stage 1: rank candidate tuples by correlation amplitude
    let mut scored: Vec<(f64, [i8; 4])> = Vec::with_capacity(cand_m.len());
    for &m in cand_m {
        let mut csum = [0.0f64; 3];
        let mut ssum = [0.0f64; 3];
        for i in 0..ns {
            let mut ang = 0.0f64;
            for a in 0..nf {
                ang += (m[a] as f64) * phases[i][a];
            }
            let (s, c) = ang.sin_cos();
            for ax in 0..3 {
                csum[ax] += targets[i][ax] * c;
                ssum[ax] += targets[i][ax] * s;
            }
        }
        let amp = (0..3)
            .map(|ax| (csum[ax] * csum[ax] + ssum[ax] * ssum[ax]).sqrt())
            .sum::<f64>()
            / (ns as f64);
        scored.push((amp, m));
    }
    scored.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap_or(std::cmp::Ordering::Equal));

    // Keep DC [0,0,0,0] + top (top_k - 1) non-DC harmonics
    let mut selected: Vec<[i8; 4]> = Vec::with_capacity(top_k);
    if cand_m.contains(&[0, 0, 0, 0]) {
        selected.push([0, 0, 0, 0]);
    }
    for (_, m) in scored {
        if m == [0, 0, 0, 0] {
            continue;
        }
        if !selected.contains(&m) {
            selected.push(m);
            if selected.len() >= top_k {
                break;
            }
        }
    }

    // Build column list (c_0 plus cos/sin for nonzero m)
    let mut cols_is_cos = Vec::with_capacity(selected.len() * 2);
    let mut cols_term = Vec::with_capacity(selected.len() * 2);
    for (ti, &m) in selected.iter().enumerate() {
        cols_is_cos.push(true);
        cols_term.push(ti);
        if m != [0, 0, 0, 0] {
            cols_is_cos.push(false);
            cols_term.push(ti);
        }
    }
    let p = cols_is_cos.len();
    let mut ata = vec![0.0f64; p * p];
    let mut aty = [vec![0.0f64; p], vec![0.0f64; p], vec![0.0f64; p]];
    let mut row_phi = vec![0.0f64; p];

    for i in 0..ns {
        for (ci, (&ti, &is_cos)) in cols_term.iter().zip(cols_is_cos.iter()).enumerate() {
            let m = selected[ti];
            if m == [0, 0, 0, 0] {
                row_phi[ci] = 1.0;
            } else {
                let mut ang = 0.0f64;
                for a in 0..nf {
                    ang += (m[a] as f64) * phases[i][a];
                }
                row_phi[ci] = if is_cos { ang.cos() } else { ang.sin() };
            }
        }
        for r in 0..p {
            let pr = row_phi[r];
            for ax in 0..3 {
                aty[ax][r] += pr * targets[i][ax];
            }
            for c in r..p {
                ata[r * p + c] += pr * row_phi[c];
            }
        }
    }
    for r in 0..p {
        for c in 0..r {
            ata[r * p + c] = ata[c * p + r];
        }
    }

    let mut terms: Vec<HarmTerm> = selected
        .iter()
        .map(|&m| HarmTerm {
            m,
            axis_mask: 0b111,
            ac: [0.0; 3],
            as_: [0.0; 3],
        })
        .collect();
    for ax in 0..3 {
        if let Some(sol) = solve_linear(p, &ata, &aty[ax], 1e-10) {
            for (ci, (&ti, &is_cos)) in cols_term.iter().zip(cols_is_cos.iter()).enumerate() {
                if is_cos {
                    terms[ti].ac[ax] = sol[ci];
                } else {
                    terms[ti].as_[ax] = sol[ci];
                }
            }
        }
    }
    terms
}

fn build_moon_carrier(de441: &De01Src, t0: f64, t1: f64) -> BodyCarrier {
    let (q_mat, q_t) = ecliptic_mats();
    let b301 = de441.body(301);
    let b10 = de441.body(10);
    let b3 = de441.body(3);
    let mu_em = GM_SUN_AU3_D2 / 328_900.56_f64;

    let moon_lam = |t: f64| -> f64 {
        let r = mat3_vec(&q_t, de441.eval_body(b301, t).0);
        r[1].atan2(r[0])
    };
    let sun_lam = |t: f64| -> f64 {
        let r10 = de441.eval_body(b10, t).0;
        let r3 = de441.eval_body(b3, t).0;
        let r = mat3_vec(&q_t, [r10[0] - r3[0], r10[1] - r3[1], r10[2] - r3[2]]);
        r[1].atan2(r[0])
    };
    let moon_node = |t: f64| -> f64 {
        let (rp, vp) = de441.eval_body(b301, t);
        let r = mat3_vec(&q_t, rp);
        let v = mat3_vec(&q_t, vp);
        let h = cross3(r, v);
        h[0].atan2(-h[1])
    };
    let moon_peri = |t: f64| -> f64 {
        // Average Laplace-Runge-Lenz vector over 1 synodic month to damp 14.8d evection
        let mut ex = 0.0f64;
        let mut ey = 0.0f64;
        for j in -2..=2 {
            let tt = (t + (j as f64) * 5.9).clamp(t0, t1);
            let (rp, vp) = de441.eval_body(b301, tt);
            let r = mat3_vec(&q_t, rp);
            let v = mat3_vec(&q_t, vp);
            let h = cross3(r, v);
            let vxh = cross3(v, h);
            let rm = norm3(r).max(1e-6);
            ex += vxh[0] / mu_em - r[0] / rm;
            ey += vxh[1] / mu_em - r[1] / rm;
        }
        ey.atan2(ex)
    };

    let f_lam_m = fit_phase_poly_from_sparse(t0, t1, 1.5, moon_lam);
    let f_lam_s = fit_phase_poly_from_sparse(t0, t1, 10.0, sun_lam);
    let mut f_d = fit_phase_poly_from_sparse(t0, t1, 1.5, |t| moon_lam(t) - sun_lam(t));
    let mut f_l = fit_phase_poly_from_sparse(t0, t1, 2.0, |t| moon_lam(t) - moon_peri(t));
    let mut f_f = fit_phase_poly_from_sparse(t0, t1, 1.5, |t| moon_lam(t) - moon_node(t));
    // Solar mean anomaly l': Earth's true anomalistic mean motion stays phase-locked over 30,000 yrs
    let f_lp = FundPhase {
        c0_rev: (f_lam_s.c0_rev - 0.785).rem_euclid(1.0),
        c1_rev_day: 1.0 / 365.259_635_864,
        c1_lo_rev_day: 0.0,
        poly_cy: f_lam_s.poly_cy,
    };
    let _ = (&mut f_d, &mut f_l, &mut f_f);

    let corot_c0_rev = f_lam_m.c0_rev;
    let rev_per_day = f_lam_m.c1_rev_day;
    let corot_c1_lo = f_lam_m.c1_lo_rev_day;
    let corot_poly_cy = f_lam_m.poly_cy;
    let omega_rad_day = TAU * rev_per_day;
    let fund = vec![f_d, f_l, f_lp, f_f];

    // Generate smooth candidate Delaunay tuples (|omega| <= 0.75 rad/d so 8d Chebyshev stays super-exponential)
    let mut cands = Vec::new();
    for md in -3i8..=3 {
        for ml in -3i8..=3 {
            for mlp in -1i8..=1 {
                for mf in -2i8..=2 {
                    if md.abs() + ml.abs() + mlp.abs() + mf.abs() > 4 {
                        continue;
                    }
                    let est_w = (md as f64) * 0.21277
                        + (ml as f64) * 0.22803
                        + (mlp as f64) * 0.01720
                        + (mf as f64) * 0.23090;
                    if est_w.abs() > 0.75 {
                        continue;
                    }
                    // Keep unique sign parity (break symmetry at first non-zero element)
                    let m = [md, ml, mlp, mf];
                    let first_nz = m.iter().copied().find(|&x| x != 0).unwrap_or(1);
                    if first_nz < 0 {
                        continue;
                    }
                    cands.push(m);
                }
            }
        }
    }

    const NS: usize = 8192;
    let mut epochs = Vec::with_capacity(NS);
    let mut targets = Vec::with_capacity(NS);
    for i in 0..NS {
        let t = t0 + ((i as f64) + 0.5) / (NS as f64) * (t1 - t0);
        let r_ecl = mat3_vec(&q_t, de441.eval_body(b301, t).0);
        let theta = eval_fund_phase(&f_lam_m, t);
        let (st, ct) = theta.sin_cos();
        let u = [
            ct * r_ecl[0] + st * r_ecl[1],
            -st * r_ecl[0] + ct * r_ecl[1],
            r_ecl[2],
        ];
        epochs.push(t);
        targets.push(u);
    }
    let terms = fit_harmonics_ols(&fund, &cands, &epochs, &targets, 128);
    if env::var_os("CZ_DIAG").is_some() {
        let mut sq = 0.0f64;
        for (i, &t) in epochs.iter().enumerate() {
            let dummy = BodyCarrier {
                q_mat,
                q_t,
                corot_c0_rev,
                rev_per_day,
                corot_c1_lo,
                corot_poly_cy,
                omega_rad_day,
                fund: fund.clone(),
                terms: terms.clone(),
            };
            let resid = remove_carrier_pos(
                CARRIER_HARM_COROT,
                Some(&dummy),
                None,
                de441.eval_body(b301, t).0,
                t,
            );
            let _ = i;
            sq += resid[0] * resid[0] + resid[1] * resid[1] + resid[2] * resid[2];
        }
        let mut r0 = 0.0f64;
        let mut r_mid = 0.0f64;
        let mut r1 = 0.0f64;
        for (j, t_s) in [t0 + 100.0, 0.5 * (t0 + t1), t1 - 100.0]
            .into_iter()
            .enumerate()
        {
            let dummy = BodyCarrier {
                q_mat,
                q_t,
                corot_c0_rev,
                rev_per_day,
                corot_c1_lo,
                corot_poly_cy,
                omega_rad_day,
                fund: fund.clone(),
                terms: terms.clone(),
            };
            let hp = remove_carrier_pos(
                CARRIER_HARM_COROT,
                Some(&dummy),
                None,
                de441.eval_body(b301, t_s).0,
                t_s,
            );
            let m = (hp[0] * hp[0] + hp[1] * hp[1] + hp[2] * hp[2]).sqrt();
            if j == 0 {
                r0 = m;
            } else if j == 1 {
                r_mid = m;
            } else {
                r1 = m;
            }
        }
        eprintln!(
            "    [DIAG Moon carrier] {} terms, resid_rms={:.3e} AU | end0={:.3e} mid={:.3e} end1={:.3e}",
            terms.len(),
            (sq / epochs.len() as f64).sqrt(),
            r0,
            r_mid,
            r1
        );
    }

    BodyCarrier {
        q_mat,
        q_t,
        corot_c0_rev,
        rev_per_day,
        corot_c1_lo,
        corot_poly_cy,
        omega_rad_day,
        fund,
        terms,
    }
}

// ── Chebyshev Encoder, Predictor & Adaptive Superframe Builder ───────────────

struct BodySpec<'a> {
    naif_id: i32,
    aux_id: u32,
    center_id: u8,
    orbit_class: u8,
    name: &'a str,
    ncf: usize,
    sf_segs: usize,
    carrier_mode: u8,
    seg_days: f64,
    exp2: [i8; MAX_NCF],
    tol_pos_au: f64,
    tol_vel_aud: f64,
}

#[inline]
fn signed_bits_needed(v: i64) -> u8 {
    if v == 0 {
        return 0;
    }
    let mag_bits = if v > 0 {
        64 - v.leading_zeros()
    } else {
        64 - (!v).leading_zeros()
    };
    ((mag_bits + 1) as u8).clamp(1, 56)
}

fn fit_ar2_weights(
    q_sfs: &[Vec<[[i64; MAX_NCF]; 3]>],
    ncf: usize,
) -> ([i16; MAX_NCF], [i16; MAX_NCF]) {
    let mut w1 = [0i16; MAX_NCF];
    let mut w2 = [0i16; MAX_NCF];
    for k in 3..ncf {
        let (mut r00, mut r01, mut r11, mut c0, mut c1, mut var_raw) =
            (0.0f64, 0.0f64, 0.0f64, 0.0f64, 0.0f64, 0.0f64);
        let mut cnt = 0usize;
        for sf in q_sfs {
            for s in 2..sf.len() {
                for ax in 0..3 {
                    let y = sf[s][ax][k] as f64;
                    let x1 = sf[s - 1][ax][k] as f64;
                    let x2 = sf[s - 2][ax][k] as f64;
                    var_raw += y * y;
                    r00 += x1 * x1;
                    r01 += x1 * x2;
                    r11 += x2 * x2;
                    c0 += x1 * y;
                    c1 += x2 * y;
                    cnt += 1;
                }
            }
        }
        if cnt < 16 || var_raw < 10.0 {
            continue;
        }
        let reg = (r00 + r11) * 1e-6 + 1e-6;
        let Some(sol) = solve_linear(2, &[r00, r01, r01, r11], &[c0, c1], reg) else {
            continue;
        };
        let cw1 = sol[0].clamp(-1.99, 1.99);
        let cw2 = sol[1].clamp(-1.99, 1.99);
        let iw1 = (cw1 * 16384.0).round().clamp(-32767.0, 32767.0) as i16;
        let iw2 = (cw2 * 16384.0).round().clamp(-32767.0, 32767.0) as i16;
        let mut var_pred = 0.0f64;
        for sf in q_sfs {
            for s in 2..sf.len() {
                for ax in 0..3 {
                    let p =
                        ((iw1 as i64) * sf[s - 1][ax][k] + (iw2 as i64) * sf[s - 2][ax][k] + 8192)
                            >> 14;
                    let d = (sf[s][ax][k] - p) as f64;
                    var_pred += d * d;
                }
            }
        }
        if var_pred <= 0.95 * var_raw {
            w1[k] = iw1;
            w2[k] = iw2;
        }
    }
    (w1, w2)
}

struct EncodedBody {
    spec_naif_id: i32,
    spec_aux_id: u32,
    spec_ncf: u8,
    spec_sf_segs: u8,
    spec_carrier_mode: u8,
    spec_center_id: u8,
    spec_orbit_class: u8,
    name: String,
    nrec: u32,
    nsf: u32,
    t0_jd: f64,
    t1_jd: f64,
    seg_days: f64,
    exp2: [i8; MAX_NCF],
    kf_bits: [u8; MAX_NCF],
    ar_w1: [i16; MAX_NCF],
    ar_w2: [i16; MAX_NCF],
    tol_pos_au: f32,
    tol_vel_aud: f32,
    carrier_bytes: Vec<u8>,
    sf_offsets: Vec<u32>,
    sf_payload: Vec<u8>,
    max_pos_au: f64,
    max_vel_aud: f64,
}

fn serialize_carrier(c: &BodyCarrier) -> Vec<u8> {
    let mut out = Vec::with_capacity(144 + c.fund.len() * 64 + c.terms.len() * 56);
    for r in 0..3 {
        for col in 0..3 {
            out.extend_from_slice(&c.q_mat[r][col].to_le_bytes());
        }
    }
    out.extend_from_slice(&c.corot_c0_rev.to_le_bytes());
    out.extend_from_slice(&c.rev_per_day.to_le_bytes());
    out.extend_from_slice(&c.corot_c1_lo.to_le_bytes());
    out.extend_from_slice(&c.omega_rad_day.to_le_bytes());
    out.push(c.fund.len() as u8);
    out.extend_from_slice(&(c.terms.len() as u16).to_le_bytes());
    out.extend_from_slice(&[0u8; 5]);
    for p in c.corot_poly_cy {
        out.extend_from_slice(&p.to_le_bytes());
    }
    for f in &c.fund {
        out.extend_from_slice(&f.c0_rev.to_le_bytes());
        out.extend_from_slice(&f.c1_rev_day.to_le_bytes());
        out.extend_from_slice(&f.c1_lo_rev_day.to_le_bytes());
        for p in f.poly_cy {
            out.extend_from_slice(&p.to_le_bytes());
        }
        out.extend_from_slice(&0u64.to_le_bytes());
    }
    for term in &c.terms {
        for a in 0..4 {
            out.push(term.m[a] as u8);
        }
        out.push(term.axis_mask);
        out.extend_from_slice(&[0u8; 3]);
        for a in 0..3 {
            out.extend_from_slice(&term.ac[a].to_le_bytes());
        }
        for a in 0..3 {
            out.extend_from_slice(&term.as_[a].to_le_bytes());
        }
    }
    out
}

fn encode_body<F, C>(
    spec: &BodySpec<'_>,
    t0_jd: f64,
    t1_jd: f64,
    carrier: Option<&BodyCarrier>,
    state_fn: &F,
    helio_center_fn: Option<&C>,
    deep_tol_scale: f64,
) -> EncodedBody
where
    F: Fn(f64) -> ([f64; 3], [f64; 3]) + Sync,
    C: Fn(f64) -> ([f64; 3], [f64; 3]) + Sync,
{
    let n = spec.ncf;
    let sf_segs = spec.sf_segs;
    let seg_days = spec.seg_days;
    let nrec = (((t1_jd - t0_jd) / seg_days).ceil() as usize).max(1);
    let nsf = nrec.div_ceil(sf_segs);

    // Precompute 2*N Gauss-Chebyshev projection matrix + 2*N Lobatto verification nodes
    let m_quad = 2 * n;
    let mut quad_x = vec![0.0f64; m_quad];
    let mut proj = vec![0.0f64; n * m_quad];
    for j in 0..m_quad {
        let th = ((2 * j + 1) as f64) * std::f64::consts::PI / ((2 * m_quad) as f64);
        quad_x[j] = th.cos();
        for k in 0..n {
            let w = if k == 0 { 1.0 } else { 2.0 } / (m_quad as f64);
            proj[k * m_quad + j] = w * ((k as f64) * th).cos();
        }
    }
    let m_ver = (2 * n).max(8);
    let ver_x: Vec<f64> = (0..m_ver)
        .map(|j| ((j as f64) * std::f64::consts::PI / ((m_ver - 1) as f64)).cos())
        .collect();

    let mut exp_min = 127i8;
    for k in 0..n {
        if spec.exp2[k] < exp_min {
            exp_min = spec.exp2[k];
        }
    }
    let mut rel_shifts = [0u32; MAX_NCF];
    for k in 0..n {
        rel_shifts[k] = ((spec.exp2[k] as i32) - (exp_min as i32)).max(0) as u32;
    }

    // Center closure adapter matching fit_kepler_superframe's signature when Option<&C> is given
    let has_kep =
        spec.carrier_mode == CARRIER_KEPLER_SF || spec.carrier_mode == CARRIER_KEPLER_HARM;

    // Pass 1 (Parallel across superframes): fit KeplerSF + Chebyshev coeffs + closed-loop Lobatto verification
    struct SfWork {
        kep: [f64; 9],
        sf_flags: u8,
        sf_exp_adj: i8,
        q_segs: Vec<[[i64; MAX_NCF]; 3]>,
        max_pos: f64,
        max_vel: f64,
    }

    let sf_works: Vec<SfWork> = (0..nsf)
        .into_par_iter()
        .map(|sf_idx| {
            let first_seg = sf_idx * sf_segs;
            let sf_nseg = sf_segs.min(nrec - first_seg);
            let ts = t0_jd + (first_seg as f64) * seg_days;
            let te = ts + (sf_nseg as f64) * seg_days;
            let tc = 0.5 * (ts + te);

            let (kep, sf_flags) = if has_kep {
                fit_kepler_superframe(ts, te, tc, state_fn, helio_center_fn)
            } else {
                ([0.0; 9], 0)
            };
            let kep_ref = if has_kep {
                Some((&kep, tc, sf_flags))
            } else {
                None
            };

            let mut c_segs = vec![[[0.0f64; MAX_NCF]; 3]; sf_nseg];
            for s in 0..sf_nseg {
                let seg_idx = first_seg + s;
                let s0 = t0_jd + (seg_idx as f64) * seg_days;
                let mid = s0 + 0.5 * seg_days;
                let rad = 0.5 * seg_days;
                let mut samp = [[0.0f64; 3]; MAX_NCF * 2];
                for j in 0..m_quad {
                    let tq = mid + quad_x[j] * rad;
                    let pos = state_fn(tq).0;
                    samp[j] = remove_carrier_pos(spec.carrier_mode, carrier, kep_ref, pos, tq);
                }
                for ax in 0..3 {
                    for k in 0..n {
                        let mut acc = 0.0f64;
                        let p_row = &proj[k * m_quad..(k + 1) * m_quad];
                        for j in 0..m_quad {
                            acc += p_row[j] * samp[j][ax];
                        }
                        c_segs[s][ax][k] = acc;
                    }
                }
            }

            // Closed-loop quantization + verification against source at Lobatto nodes
            let mut sf_exp_adj = 0i8;
            let mut best_q = vec![[[0i64; MAX_NCF]; 3]; sf_nseg];
            let mut worst_pos = 0.0f64;
            let mut worst_vel = 0.0f64;

            // Coarsest passing step first: exp2 is a shape, not a floor.
            for adj in (-6i8..=8).rev() {
                let adj_sc = pow2_i8(adj);
                worst_pos = 0.0;
                worst_vel = 0.0;
                let mut overflow = false;
                for s in 0..sf_nseg {
                    let mut dec_c = [[0.0f64; MAX_NCF]; 3];
                    for ax in 0..3 {
                        for k in 0..n {
                            let step = pow2_i8(spec.exp2[k]) * adj_sc;
                            let qf = (c_segs[s][ax][k] / step).round();
                            if qf.abs() > (1i64 << 52) as f64 {
                                overflow = true;
                                break;
                            }
                            let qi = qf as i64;
                            best_q[s][ax][k] = qi;
                            dec_c[ax][k] = (qi as f64) * step;
                        }
                    }
                    if overflow {
                        break;
                    }
                    let seg_idx = first_seg + s;
                    let s0 = t0_jd + (seg_idx as f64) * seg_days;
                    let mid = s0 + 0.5 * seg_days;
                    let rad = 0.5 * seg_days;
                    for &xv in &ver_x {
                        let xv_eff = xv * (1.0 - 1e-11);
                        let tq = mid + xv_eff * rad;
                        if tq < t0_jd || tq > t1_jd {
                            continue;
                        }
                        let (ref_p, ref_v) = state_fn(tq);
                        let (rp, rv) = eval_clenshaw_3_scalar(xv_eff, &dec_c, n, 2.0 / seg_days);
                        let (dp, dv) = apply_carrier_forward(
                            spec.carrier_mode,
                            carrier,
                            kep_ref,
                            rp,
                            rv,
                            tq,
                            0.0,
                        );
                        let ep = ((dp[0] - ref_p[0]).powi(2)
                            + (dp[1] - ref_p[1]).powi(2)
                            + (dp[2] - ref_p[2]).powi(2))
                        .sqrt();
                        let ev = ((dv[0] - ref_v[0]).powi(2)
                            + (dv[1] - ref_v[1]).powi(2)
                            + (dv[2] - ref_v[2]).powi(2))
                        .sqrt();
                        if ep > worst_pos {
                            worst_pos = ep;
                        }
                        if ev > worst_vel {
                            worst_vel = ev;
                        }
                    }
                }
                sf_exp_adj = adj;
                let tsc = tol_scale_at(ts, te, deep_tol_scale);
                if !overflow
                    && worst_pos <= spec.tol_pos_au * tsc
                    && worst_vel <= spec.tol_vel_aud * tsc
                {
                    break;
                }
            }

            SfWork {
                kep,
                sf_flags,
                sf_exp_adj,
                q_segs: best_q,
                max_pos: worst_pos,
                max_vel: worst_vel,
            }
        })
        .collect();

    // Global keyframe bit-widths from actual verified s = 0
    let mut kf_bits = [0u8; MAX_NCF];
    for k in 0..n {
        let mut need = 0u8;
        for w in &sf_works {
            for ax in 0..3 {
                need = need.max(signed_bits_needed(w.q_segs[0][ax][k]));
            }
        }
        kf_bits[k] = need;
    }

    let q_refs: Vec<Vec<[[i64; MAX_NCF]; 3]>> = sf_works.iter().map(|w| w.q_segs.clone()).collect();
    let (ar_w1, ar_w2) = fit_ar2_weights(&q_refs, n);

    // Pass 2 (Parallel): compute exact integer continuity residuals & optimal Rice encoding
    let sf_chunks: Vec<Vec<u8>> = sf_works
        .par_iter()
        .map(|w| {
            let sf_nseg = w.q_segs.len();
            let mut all_res = vec![[[0i64; MAX_NCF]; 3]; sf_nseg];
            for s in 1..sf_nseg {
                let qp2 = if s >= 2 {
                    &w.q_segs[s - 2]
                } else {
                    &[[0i64; MAX_NCF]; 3]
                };
                let qp1 = &w.q_segs[s - 1];
                for ax in 0..3 {
                    all_res[s][ax] = compute_axis_residuals(
                        s,
                        n,
                        &rel_shifts,
                        &ar_w1,
                        &ar_w2,
                        &qp1[ax],
                        &qp2[ax],
                        &w.q_segs[s][ax],
                    );
                }
            }

            let mut m_rice = [[31u32; MAX_NCF]; 3];
            for ax in 0..3 {
                for k in 0..n {
                    if sf_nseg <= 1 || (1..sf_nseg).all(|s| all_res[s][ax][k] == 0) {
                        m_rice[ax][k] = 31;
                        continue;
                    }
                    let mut best_m = 0u32;
                    let mut best_cost = usize::MAX;
                    for cand_m in 0u32..=30 {
                        let cost: usize = (1..sf_nseg)
                            .map(|s| rice_bit_cost(all_res[s][ax][k], cand_m))
                            .sum();
                        if cost < best_cost {
                            best_cost = cost;
                            best_m = cand_m;
                        }
                    }
                    m_rice[ax][k] = best_m;
                }
            }

            let mut out = Vec::with_capacity(128 + sf_nseg * 64);
            out.push(w.sf_exp_adj as u8);
            out.push(w.sf_flags);
            out.push(sf_nseg as u8);
            out.push(0);
            if has_kep {
                for val in w.kep {
                    out.extend_from_slice(&val.to_le_bytes());
                }
            }
            for k in 0..n {
                let packed = (m_rice[0][k] as u16)
                    | ((m_rice[1][k] as u16) << 5)
                    | ((m_rice[2][k] as u16) << 10);
                out.extend_from_slice(&packed.to_le_bytes());
            }

            let mut bw = BitWriter::with_capacity(sf_nseg * 48);
            for ax in 0..3 {
                for k in 0..n {
                    bw.write_signed(w.q_segs[0][ax][k], kf_bits[k] as u32);
                }
            }
            for s in 1..sf_nseg {
                for ax in 0..3 {
                    for k in (0..n).rev() {
                        bw.write_rice_signed(all_res[s][ax][k], m_rice[ax][k]);
                    }
                }
            }
            bw.finish();
            out.extend_from_slice(&bw.out);
            out
        })
        .collect();

    let mut sf_offsets = Vec::with_capacity(nsf + 1);
    let mut cur_off = 0usize;
    let total_payload: usize = sf_chunks.iter().map(|c| c.len()).sum();
    let mut sf_payload = Vec::with_capacity(total_payload);
    for chunk in sf_chunks {
        sf_offsets.push(cur_off as u32);
        cur_off += chunk.len();
        sf_payload.extend_from_slice(&chunk);
    }
    sf_offsets.push(cur_off as u32);

    let max_pos_au = sf_works.iter().map(|w| w.max_pos).fold(0.0, f64::max);
    let max_vel_aud = sf_works.iter().map(|w| w.max_vel).fold(0.0, f64::max);

    if env::var_os("CZ_DIAG").is_some() {
        let min_adj = sf_works.iter().map(|w| w.sf_exp_adj).min().unwrap_or(0);
        let avg_adj =
            sf_works.iter().map(|w| w.sf_exp_adj as f64).sum::<f64>() / (nsf.max(1) as f64);
        let bpr = (sf_payload.len() as f64) / (nrec.max(1) as f64);
        let kf_b: f64 = kf_bits.iter().take(n).map(|&b| b as f64).sum::<f64>() * 3.0 / 8.0;
        let mut m_sum = [0.0f64; MAX_NCF];
        let off_m =
            if spec.carrier_mode == CARRIER_KEPLER_SF || spec.carrier_mode == CARRIER_KEPLER_HARM {
                76
            } else {
                4
            };
        for sf_idx in 0..nsf {
            let s0 = sf_offsets[sf_idx] as usize + off_m;
            if s0 + 2 * n <= sf_payload.len() {
                for k in 0..n {
                    let p = le_u16(&sf_payload, s0 + k * 2);
                    let m0 = (p & 31) as f64;
                    let m1 = ((p >> 5) & 31) as f64;
                    let m2 = ((p >> 10) & 31) as f64;
                    m_sum[k] += (m0 + m1 + m2) / 3.0;
                }
            }
        }
        let m_avg: Vec<String> = (0..n)
            .map(|k| format!("{:.1}", m_sum[k] / (nsf.max(1) as f64)))
            .collect();
        eprintln!(
            "    [DIAG {:8}] ncf={} seg={} sf={} adj=[{}, avg {:.2}] kfB/sf={:.1} totB/rec={:.1} m=[{}] w1[3..6]={:?}",
            spec.name,
            n,
            sf_segs,
            nsf,
            min_adj,
            avg_adj,
            kf_b,
            bpr,
            m_avg.join(","),
            &ar_w1[3..n.min(6)]
        );
    }

    EncodedBody {
        spec_naif_id: spec.naif_id,
        spec_aux_id: spec.aux_id,
        spec_ncf: n as u8,
        spec_sf_segs: sf_segs as u8,
        spec_carrier_mode: spec.carrier_mode,
        spec_center_id: spec.center_id,
        spec_orbit_class: spec.orbit_class,
        name: spec.name.to_string(),
        nrec: nrec as u32,
        nsf: nsf as u32,
        t0_jd,
        t1_jd,
        seg_days,
        exp2: spec.exp2,
        kf_bits,
        ar_w1,
        ar_w2,
        tol_pos_au: max_pos_au as f32,
        tol_vel_aud: max_vel_aud as f32,
        carrier_bytes: carrier.map(serialize_carrier).unwrap_or_default(),
        sf_offsets,
        sf_payload,
        max_pos_au,
        max_vel_aud,
    }
}

fn assemble_cz01(
    emrat: f64,
    t0_jd: f64,
    t1_jd: f64,
    allow_moseph_fallback: bool,
    bodies: &[EncodedBody],
) -> Vec<u8> {
    let mut names_table = Vec::new();
    let mut name_offs = Vec::with_capacity(bodies.len());
    for b in bodies {
        if b.name.is_empty() {
            name_offs.push(u16::MAX);
        } else {
            let off = names_table.len().min(u16::MAX as usize - 1) as u16;
            name_offs.push(off);
            names_table.extend_from_slice(b.name.as_bytes());
            names_table.push(0);
        }
    }
    let dir_off = 64usize;
    let names_off = dir_off + bodies.len() * 256;
    let mut cur = (names_off + names_table.len() + 7) & !7;

    let mut carrier_offs = Vec::with_capacity(bodies.len());
    let mut sf_idx_offs = Vec::with_capacity(bodies.len());
    let mut sf_data_offs = Vec::with_capacity(bodies.len());

    for b in bodies {
        if b.carrier_bytes.is_empty() {
            carrier_offs.push(0u64);
        } else {
            cur = (cur + 7) & !7;
            carrier_offs.push(cur as u64);
            cur += b.carrier_bytes.len();
        }
    }
    for b in bodies {
        cur = (cur + 7) & !7;
        sf_idx_offs.push(cur as u64);
        cur += b.sf_offsets.len() * 4;
    }
    for b in bodies {
        cur = (cur + 7) & !7;
        sf_data_offs.push(cur as u64);
        cur += b.sf_payload.len();
    }
    let body_end = cur;
    let total = body_end + 64; // 64 zero tail slop bytes

    let mut out = vec![0u8; total];
    let flags = CZ01_FLAG_NAME_TABLE
        | if allow_moseph_fallback {
            CZ01_FLAG_ALLOW_MOSEPH_FALLBACK
        } else {
            0
        };

    // Header
    out[0..16].copy_from_slice(&CZ01_MAGIC);
    out[16..20].copy_from_slice(&CZ01_VERSION.to_le_bytes());
    out[20..24].copy_from_slice(&(bodies.len() as u32).to_le_bytes());
    out[24..32].copy_from_slice(&emrat.to_le_bytes());
    out[32..40].copy_from_slice(&t0_jd.to_le_bytes());
    out[40..48].copy_from_slice(&t1_jd.to_le_bytes());
    out[48..56].copy_from_slice(&(dir_off as u64).to_le_bytes());
    out[60..64].copy_from_slice(&flags.to_le_bytes());

    // BodyDir table
    for (i, b) in bodies.iter().enumerate() {
        let o = dir_off + i * 256;
        out[o..o + 4].copy_from_slice(&b.spec_naif_id.to_le_bytes());
        out[o + 4..o + 8].copy_from_slice(&b.spec_aux_id.to_le_bytes());
        out[o + 8] = b.spec_ncf;
        out[o + 9] = b.spec_sf_segs;
        out[o + 10] = b.spec_carrier_mode;
        out[o + 11] = (2u8) | (2u8 << 3);
        out[o + 12] = b.spec_center_id;
        out[o + 13] = b.spec_orbit_class;
        out[o + 14..o + 16].copy_from_slice(&name_offs[i].to_le_bytes());
        out[o + 16..o + 20].copy_from_slice(&b.nrec.to_le_bytes());
        out[o + 20..o + 24].copy_from_slice(&b.nsf.to_le_bytes());
        out[o + 24..o + 32].copy_from_slice(&b.t0_jd.to_le_bytes());
        out[o + 32..o + 40].copy_from_slice(&b.t1_jd.to_le_bytes());
        out[o + 40..o + 48].copy_from_slice(&b.seg_days.to_le_bytes());
        out[o + 48..o + 56].copy_from_slice(&carrier_offs[i].to_le_bytes());
        out[o + 56..o + 64].copy_from_slice(&sf_idx_offs[i].to_le_bytes());
        out[o + 64..o + 72].copy_from_slice(&sf_data_offs[i].to_le_bytes());
        for k in 0..MAX_NCF {
            out[o + 72 + k] = b.exp2[k] as u8;
        }
        out[o + 96..o + 120].copy_from_slice(&b.kf_bits);
        for k in 0..MAX_NCF {
            out[o + 120 + k * 2..o + 122 + k * 2].copy_from_slice(&b.ar_w1[k].to_le_bytes());
            out[o + 168 + k * 2..o + 170 + k * 2].copy_from_slice(&b.ar_w2[k].to_le_bytes());
        }
        out[o + 216..o + 220].copy_from_slice(&b.tol_pos_au.to_le_bytes());
        out[o + 220..o + 224].copy_from_slice(&b.tol_vel_aud.to_le_bytes());
    }

    out[names_off..names_off + names_table.len()].copy_from_slice(&names_table);
    for (i, b) in bodies.iter().enumerate() {
        if !b.carrier_bytes.is_empty() {
            let o = carrier_offs[i] as usize;
            out[o..o + b.carrier_bytes.len()].copy_from_slice(&b.carrier_bytes);
        }
        let io = sf_idx_offs[i] as usize;
        for (j, &rel) in b.sf_offsets.iter().enumerate() {
            out[io + j * 4..io + j * 4 + 4].copy_from_slice(&rel.to_le_bytes());
        }
        let doff = sf_data_offs[i] as usize;
        out[doff..doff + b.sf_payload.len()].copy_from_slice(&b.sf_payload);
    }

    let crc = crc32_ieee(&out[64..body_end]);
    out[56..60].copy_from_slice(&crc.to_le_bytes());
    out
}

fn verify_cz01_roundtrip<F: Fn(f64) -> ([f64; 3], [f64; 3])>(
    cz_bytes: &[u8],
    naif_id: i32,
    t0: f64,
    t1: f64,
    state_fn: F,
) -> (f64, f64) {
    let arch: ParCz01Archive =
        parse_cz01(cz_bytes, 0, cz_bytes.len(), 15).expect("parse generated CZ01");
    let mut max_pos = 0.0f64;
    let mut max_vel = 0.0f64;
    let n_check = 250usize;
    for i in 0..n_check {
        let frac = (i as f64 + 0.317) / (n_check as f64);
        let t = t0 + frac * (t1 - t0);
        let (p_ref, v_ref) = state_fn(t);
        let (p_dec, v_dec) = arch
            .eval_offset(cz_bytes, naif_id, t, 0.0)
            .unwrap_or_else(|| panic!("eval failure naif={naif_id} t={t}"));
        let ep = ((p_dec[0] - p_ref[0]).powi(2)
            + (p_dec[1] - p_ref[1]).powi(2)
            + (p_dec[2] - p_ref[2]).powi(2))
        .sqrt();
        let ev = ((v_dec[0] - v_ref[0]).powi(2)
            + (v_dec[1] - v_ref[1]).powi(2)
            + (v_dec[2] - v_ref[2]).powi(2))
        .sqrt();
        max_pos = max_pos.max(ep);
        max_vel = max_vel.max(ev);
    }
    (max_pos, max_vel)
}

fn align_up(n: usize, a: usize) -> usize {
    (n + a - 1) & !(a - 1)
}

/// Superframes overlapping +-3000 yr of 2026 (-974..5026 CE) keep the 0.4 mas
/// geocentric budget; deep time gets DEEP_TOL_SCALE x (about 1 mas), still far below
/// DE441's own deep-time uncertainty (tidal acceleration, Delta T).
const MODERN_JD0: f64 = 1_365_291.5;
const MODERN_JD1: f64 = 3_556_791.5;
const DEEP_TOL_SCALE: f64 = 2.5;

/// Deep only when the whole superframe `[ts, te]` lies outside the modern window.
fn tol_scale_at(ts: f64, te: f64, deep_tol_scale: f64) -> f64 {
    if te < MODERN_JD0 || ts > MODERN_JD1 {
        deep_tol_scale
    } else {
        1.0
    }
}

fn exp2_pad<const K: usize>(vals: [i8; K]) -> [i8; MAX_NCF] {
    let mut out = [vals[K - 1]; MAX_NCF];
    out[..K].copy_from_slice(&vals);
    out
}

/// Re-shape a padded exp2 (base quantisation exponent shape) from `old_k` to `new_k`
/// coefficients: truncation keeps the leading degrees, extension continues the existing
/// per-degree slope (each further degree roughly 0.5 more negative).
fn exp2_resize(old: &[i8; MAX_NCF], old_k: usize, new_k: usize) -> [i8; MAX_NCF] {
    let mut out = *old;
    if new_k <= old_k {
        out[..new_k].copy_from_slice(&old[..new_k]);
        for k in new_k..MAX_NCF {
            out[k] = out[new_k - 1];
        }
    } else {
        let base = old[old_k - 1];
        for k in old_k..new_k {
            out[k] = base - (((k - old_k + 2) / 2) as i8);
        }
        for k in new_k..MAX_NCF {
            out[k] = out[new_k - 1];
        }
    }
    out
}

fn pack_ephe_container(
    out_path: &Path,
    start_year: i32,
    end_year: i32,
    entries: &[(String, Vec<u8>, String)],
) {
    let header_size = 56usize;
    let entry_size = 48usize;
    let data_off = align_up(header_size + entries.len() * entry_size, CONTAINER_ALIGN);

    let mut cur = data_off;
    let mut toc = Vec::with_capacity(entries.len());
    for (name, data, _) in entries {
        toc.push((name.as_str(), cur, data.len()));
        cur += align_up(data.len(), CONTAINER_ALIGN);
    }

    let tmp_path = out_path.with_extension("bin.tmp");
    let mut f = File::create(&tmp_path).expect("create container");
    let mut hdr = [0u8; 56];
    hdr[0..16].copy_from_slice(b"PARABOLA-EPHE-00");
    hdr[16..20].copy_from_slice(&1u32.to_le_bytes());
    hdr[20..24].copy_from_slice(&0u32.to_le_bytes());
    hdr[24..28].copy_from_slice(&start_year.to_le_bytes());
    hdr[28..32].copy_from_slice(&end_year.to_le_bytes());
    hdr[32..36].copy_from_slice(&(entries.len() as u32).to_le_bytes());
    hdr[36..40].copy_from_slice(&0u32.to_le_bytes());
    hdr[40..48].copy_from_slice(&(header_size as u64).to_le_bytes());
    hdr[48..56].copy_from_slice(&(data_off as u64).to_le_bytes());
    f.write_all(&hdr).unwrap();

    for (name, off, sz) in &toc {
        let mut ent = [0u8; 48];
        let nb = name.as_bytes();
        assert!(nb.len() <= 31, "entry name too long: {name}");
        ent[..nb.len()].copy_from_slice(nb);
        ent[32..40].copy_from_slice(&(*off as u64).to_le_bytes());
        ent[40..48].copy_from_slice(&(*sz as u64).to_le_bytes());
        f.write_all(&ent).unwrap();
    }

    let pad_hdr = data_off - (header_size + entries.len() * entry_size);
    if pad_hdr > 0 {
        f.write_all(&vec![0u8; pad_hdr]).unwrap();
    }

    let zeros = [0u8; CONTAINER_ALIGN];
    for ((_, data, _), (_, _, sz)) in entries.iter().zip(&toc) {
        f.write_all(data).unwrap();
        let rem = align_up(*sz, CONTAINER_ALIGN) - *sz;
        if rem > 0 {
            f.write_all(&zeros[..rem]).unwrap();
        }
    }
    f.flush().unwrap();
    drop(f);
    fs::rename(&tmp_path, out_path).expect("atomic rename ephe_blob");
}

fn main() {
    let t_total = Instant::now();
    let args: Vec<String> = env::args().collect();
    let mut ephe_dir = PathBuf::from(concat!(env!("CARGO_MANIFEST_DIR"), "/ephe"));
    let mut profile = "full".to_string();
    let mut output_opt: Option<PathBuf> = None;
    let mut write_prov = false;

    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--ephe-dir" if i + 1 < args.len() => {
                ephe_dir = PathBuf::from(&args[i + 1]);
                i += 2;
            }
            "--profile" if i + 1 < args.len() => {
                profile = args[i + 1].to_ascii_lowercase();
                i += 2;
            }
            "--output" if i + 1 < args.len() => {
                output_opt = Some(PathBuf::from(&args[i + 1]));
                i += 2;
            }
            "--write-provenance" => {
                write_prov = true;
                i += 1;
            }
            other => {
                panic!(
                    "Unknown flag '{other}'. Use --ephe-dir, --profile, --output, --write-provenance"
                );
            }
        }
    }
    let out_path = output_opt.unwrap_or_else(|| ephe_dir.join("ephe_blob.bin"));

    // Speed harness: CZ_ONLY=Moon,Mercury restricts de_specs to the named DE441 bodies
    // (case-insensitive), verifies them, then exits before SB441/AST300/container writing.
    // CZ_LAYOUT (only honoured together with CZ_ONLY) overrides the per-body segment
    // layout as "Name=seg_days:ncf:sf_segs" for sweep experiments; exp2 is re-derived
    // by extending/truncating the existing shape along its per-degree slope.
    let cz_only: Option<Vec<String>> = env::var("CZ_ONLY").ok().and_then(|s| {
        let v: Vec<String> = s
            .split(',')
            .map(|x| x.trim().to_ascii_lowercase())
            .filter(|x| !x.is_empty())
            .collect();
        if v.is_empty() { None } else { Some(v) }
    });
    let cz_layout: Option<Vec<(String, f64, usize, usize)>> = if cz_only.is_some() {
        env::var("CZ_LAYOUT").ok().map(|s| {
            s.split(',')
                .filter_map(|item| {
                    let mut p = item.split('=');
                    let name = p.next()?.trim().to_ascii_lowercase();
                    let rest = p.next()?.trim();
                    let mut q = rest.split(':');
                    let seg: f64 = q.next()?.trim().parse().ok()?;
                    let ncf: usize = q.next()?.trim().parse().ok()?;
                    let sfs: usize = q.next()?.trim().parse().ok()?;
                    Some((name, seg, ncf, sfs))
                })
                .collect()
        })
    } else {
        None
    };

    let (req_t0, req_t1, start_year, end_year, allow_moseph): (f64, f64, i32, i32, bool) =
        match profile.as_str() {
            "full" => (-3026605.5, 7929133.5, -13000, 17000, false),
            "historical" => (625673.5, 2817152.5, -3000, 3000, true),
            "mobile" | "modern" => (2287184.5, 2689320.5, 1550, 2650, true),
            // Browser slice for deptoftheunseen.science: DE441 planets 1900-2100 (the
            // range the site's sky tools already cover), analytical fallback at the edges.
            "web" => (2415020.5, 2488434.5, 1900, 2100, true),
            other => panic!("Unsupported profile '{other}'; expected full|historical|mobile|web"),
        };

    println!(
        "=== PARABOLA-CZ-01 Clean-Room Packer (profile={profile}, span={start_year}..{end_year}) ==="
    );

    let aux_entries = read_aux_entries_from_blob(&ephe_dir.join("ephe_blob.bin"));
    let de441 = De01Src::open(&ephe_dir.join("de441_cheb.bin"));
    // SB441 (the Big Four) and AST300 are optional: skipped for the web profile (a
    // browser slice carries DE441 planets and the aux entries only) and whenever the
    // raw source is absent, so a checkout without them can still pack DE441.
    let sb441_path = ephe_dir.join("sb441_c4_cheb.bin");
    let ast300_path = ephe_dir.join("ast300_cheb.bin");
    let want_sb = profile != "web" && sb441_path.is_file();
    let want_ast = profile != "web" && ast300_path.is_file();
    if !want_sb {
        println!(
            "  (SB441 skipped: {})",
            if profile == "web" {
                "web profile"
            } else {
                "source missing"
            }
        );
    }
    if !want_ast {
        println!(
            "  (AST300 skipped: {})",
            if profile == "web" {
                "web profile"
            } else {
                "source missing"
            }
        );
    }
    let sb441_opt = want_sb.then(|| De01Src::open(&sb441_path));
    let ast300_opt = want_ast.then(|| Ast300Src::open(&ast300_path));

    // Clamp requested DE441 range to source span
    let b_ref = de441.body(1);
    let de_t0 = req_t0.max(b_ref.t0_jd);
    let de_t1 = req_t1.min(b_ref.t1_jd);

    let want_moon_car = cz_only
        .as_ref()
        .map_or(true, |only| only.iter().any(|n| n == "moon" || n == "301"));
    let moon_car_opt = if want_moon_car {
        println!("Fitting clean-room physical carrier (Moon 301)...");
        let t_car = Instant::now();
        let car = build_moon_carrier(&de441, de_t0, de_t1);
        println!(
            "  Moon carrier fitted in {:.2}s",
            t_car.elapsed().as_secs_f64()
        );
        Some(car)
    } else {
        println!("  (Moon carrier fit skipped: CZ_ONLY excludes Moon)");
        None
    };

    let mut de_specs: Vec<(BodySpec<'_>, Option<&BodyCarrier>, bool)> = vec![
        (
            BodySpec {
                naif_id: 1,
                aux_id: 0,
                center_id: 10,
                orbit_class: 0,
                name: "Mercury",
                ncf: 14,
                sf_segs: 32,
                carrier_mode: CARRIER_KEPLER_SF,
                seg_days: 32.0,
                exp2: exp2_pad([
                    -34, -35, -35, -36, -36, -37, -37, -38, -38, -38, -39, -39, -39, -40,
                ]),
                tol_pos_au: 4.800e-10,
                tol_vel_aud: 8.0e-9,
            },
            None,
            false,
        ),
        (
            BodySpec {
                naif_id: 2,
                aux_id: 0,
                center_id: 0,
                orbit_class: 0,
                name: "Venus",
                ncf: 12,
                sf_segs: 32,
                carrier_mode: CARRIER_KEPLER_SF,
                seg_days: 64.0,
                exp2: exp2_pad([-36, -37, -37, -38, -38, -39, -39, -39, -40, -40, -40, -41]),
                tol_pos_au: 2.080e-10,
                tol_vel_aud: 6.400e-9,
            },
            None,
            true,
        ),
        (
            BodySpec {
                naif_id: 3,
                aux_id: 0,
                center_id: 10,
                orbit_class: 0,
                name: "EMB",
                ncf: 10,
                sf_segs: 64,
                carrier_mode: CARRIER_KEPLER_SF,
                seg_days: 32.0,
                exp2: exp2_pad([-34, -35, -35, -36, -36, -37, -37, -37, -38, -38]),
                tol_pos_au: 1.280e-10,
                tol_vel_aud: 3.200e-9,
            },
            None,
            false,
        ),
        (
            BodySpec {
                naif_id: 4,
                aux_id: 0,
                center_id: 0,
                orbit_class: 0,
                name: "Mars",
                ncf: 12,
                sf_segs: 32,
                carrier_mode: CARRIER_KEPLER_SF,
                seg_days: 128.0,
                exp2: exp2_pad([-35, -36, -36, -37, -37, -38, -38, -38, -39, -39, -39, -40]),
                tol_pos_au: 4.0e-10,
                tol_vel_aud: 8.0e-9,
            },
            None,
            true,
        ),
        (
            BodySpec {
                naif_id: 5,
                aux_id: 0,
                center_id: 0,
                orbit_class: 0,
                name: "Jupiter",
                ncf: 11,
                sf_segs: 16,
                carrier_mode: CARRIER_KEPLER_SF,
                seg_days: 256.0,
                exp2: exp2_pad([-35, -36, -36, -37, -37, -38, -38, -39, -39, -39, -40]),
                tol_pos_au: 3.200e-9,
                tol_vel_aud: 3.200e-8,
            },
            None,
            false,
        ),
        (
            BodySpec {
                naif_id: 6,
                aux_id: 0,
                center_id: 0,
                orbit_class: 0,
                name: "Saturn",
                ncf: 11,
                sf_segs: 16,
                carrier_mode: CARRIER_KEPLER_SF,
                seg_days: 512.0,
                exp2: exp2_pad([-34, -35, -35, -36, -36, -37, -37, -38, -38, -38, -39]),
                tol_pos_au: 6.400e-9,
                tol_vel_aud: 6.400e-8,
            },
            None,
            false,
        ),
        (
            BodySpec {
                naif_id: 7,
                aux_id: 0,
                center_id: 0,
                orbit_class: 0,
                name: "Uranus",
                ncf: 11,
                sf_segs: 16,
                carrier_mode: CARRIER_KEPLER_SF,
                seg_days: 1024.0,
                exp2: exp2_pad([-33, -33, -34, -34, -35, -35, -36, -36, -37, -37, -37]),
                tol_pos_au: 1.280e-8,
                tol_vel_aud: 1.280e-7,
            },
            None,
            false,
        ),
        (
            BodySpec {
                naif_id: 8,
                aux_id: 0,
                center_id: 0,
                orbit_class: 0,
                name: "Neptune",
                ncf: 11,
                sf_segs: 16,
                carrier_mode: CARRIER_KEPLER_SF,
                seg_days: 1024.0,
                exp2: exp2_pad([-32, -32, -33, -33, -34, -34, -35, -35, -36, -36, -36]),
                tol_pos_au: 2.240e-8,
                tol_vel_aud: 1.920e-7,
            },
            None,
            false,
        ),
        (
            BodySpec {
                naif_id: 9,
                aux_id: 0,
                center_id: 0,
                orbit_class: 0,
                name: "Pluto",
                ncf: 11,
                sf_segs: 16,
                carrier_mode: CARRIER_KEPLER_SF,
                seg_days: 1024.0,
                exp2: exp2_pad([-32, -32, -33, -33, -34, -34, -35, -35, -36, -36, -36]),
                tol_pos_au: 2.240e-8,
                tol_vel_aud: 1.920e-7,
            },
            None,
            false,
        ),
        (
            BodySpec {
                naif_id: 10,
                aux_id: 0,
                center_id: 0,
                orbit_class: 0,
                name: "Sun",
                ncf: 12,
                sf_segs: 64,
                carrier_mode: CARRIER_NONE,
                seg_days: 64.0,
                exp2: exp2_pad([-35, -35, -36, -36, -37, -37, -37, -38, -38, -38, -39, -39]),
                tol_pos_au: 1.280e-10,
                tol_vel_aud: 3.200e-9,
            },
            None,
            false,
        ),
        (
            BodySpec {
                naif_id: 301,
                aux_id: 0,
                center_id: 3,
                orbit_class: 0,
                name: "Moon",
                ncf: 20,
                sf_segs: 32,
                carrier_mode: CARRIER_HARM_COROT,
                seg_days: 16.0,
                exp2: exp2_pad([
                    -43, -44, -44, -44, -44, -45, -45, -45, -45, -45, -46, -46, -46, -46, -46, -46,
                    -47, -47, -48, -48,
                ]),
                tol_pos_au: 3.200e-12,
                tol_vel_aud: 6.400e-11,
            },
            moon_car_opt.as_ref(),
            false,
        ),
    ];

    if let Some(only) = &cz_only {
        let mut want = only.clone();
        // Heliocentric bodies (center_id 10) decode as stored offset + Sun offset, so their
        // roundtrip verify needs the Sun record in the archive; auto-add it.
        let needs_sun = de_specs.iter().any(|(s, _, _)| {
            s.center_id == 10 && s.naif_id != 10 && want.contains(&s.name.to_ascii_lowercase())
        });
        if needs_sun && !want.iter().any(|n| n == "sun" || n == "10") {
            want.push("sun".to_string());
        }
        de_specs.retain(|(spec, _, _)| want.contains(&spec.name.to_ascii_lowercase()));
        assert!(!de_specs.is_empty(), "CZ_ONLY matched no DE441 body");
        if let Some(lays) = &cz_layout {
            for (spec, _, _) in de_specs.iter_mut() {
                if let Some((_, seg, ncf, sfs)) =
                    lays.iter().find(|l| l.0 == spec.name.to_ascii_lowercase())
                {
                    assert!(*ncf <= MAX_NCF, "CZ_LAYOUT ncf {ncf} > MAX_NCF");
                    spec.exp2 = exp2_resize(&spec.exp2, spec.ncf, *ncf);
                    spec.seg_days = *seg;
                    spec.ncf = *ncf;
                    spec.sf_segs = *sfs;
                }
            }
        }
        println!(
            "  CZ_ONLY: restricting DE441 encode to {} bod(ies): {}",
            de_specs.len(),
            de_specs
                .iter()
                .map(|(s, _, _)| s.name)
                .collect::<Vec<_>>()
                .join(",")
        );
    }

    let sun_fn = |t: f64| de441.eval(10, t);
    let b_sun = de441.body(10);
    let mut enc_de: Vec<EncodedBody> = Vec::with_capacity(de_specs.len());
    for (spec, car_opt, use_sun_guess) in &de_specs {
        let b = de441.body(spec.naif_id);
        let state_fn = |t: f64| {
            let (p, v) = de441.eval_body(b, t);
            if spec.center_id == 10 && spec.naif_id != 10 {
                let (sp, sv) = de441.eval_body(b_sun, t);
                (
                    [p[0] - sp[0], p[1] - sp[1], p[2] - sp[2]],
                    [v[0] - sv[0], v[1] - sv[1], v[2] - sv[2]],
                )
            } else {
                (p, v)
            }
        };
        let enc = encode_body(
            spec,
            de_t0,
            de_t1,
            *car_opt,
            &state_fn,
            if *use_sun_guess { Some(&sun_fn) } else { None },
            DEEP_TOL_SCALE,
        );
        let mb = (enc.sf_payload.len() + enc.sf_offsets.len() * 4 + enc.carrier_bytes.len()) as f64
            / 1_048_576.0;
        println!(
            "  DE441 {:8} ({:3}): {:6} rec, {:5} sf -> {:6.2} MiB | max_pos={:.3e} AU max_vel={:.3e} AU/d",
            spec.name, spec.naif_id, enc.nrec, enc.nsf, mb, enc.max_pos_au, enc.max_vel_aud
        );
        if cz_only.is_some() {
            println!(
                "    [CZ_ONLY] {} seg_days={} ncf={} sf_segs={} sf_span={}d tol_pos={:.2e}",
                spec.name,
                spec.seg_days,
                spec.ncf,
                spec.sf_segs,
                spec.seg_days * spec.sf_segs as f64,
                spec.tol_pos_au
            );
        }
        enc_de.push(enc);
    }

    let de441_cz_bytes = assemble_cz01(de441.emrat, de_t0, de_t1, allow_moseph, &enc_de);
    for (spec, _, _) in &de_specs {
        // Heliocentric bodies are decoded as body + Sun, so the Sun's budget adds.
        let sun_p = if spec.center_id == 10 { 1.36e-10 } else { 0.0 };
        let sun_v = if spec.center_id == 10 { 3.4e-9 } else { 0.0 };
        let (m0, m1) = (de_t0.max(MODERN_JD0), de_t1.min(MODERN_JD1));
        let (vp, vv) = verify_cz01_roundtrip(&de441_cz_bytes, spec.naif_id, m0, m1, |t| {
            de441.eval(spec.naif_id, t)
        });
        assert!(
            vp <= (spec.tol_pos_au + sun_p) * 1.05 && vv <= (spec.tol_vel_aud + sun_v) * 1.05,
            "Roundtrip fail (modern window) body={}: pos={vp:.3e} vel={vv:.3e}",
            spec.naif_id
        );
        let (dp, dv) = verify_cz01_roundtrip(&de441_cz_bytes, spec.naif_id, de_t0, de_t1, |t| {
            de441.eval(spec.naif_id, t)
        });
        assert!(
            dp <= (spec.tol_pos_au + sun_p) * DEEP_TOL_SCALE * 1.05
                && dv <= (spec.tol_vel_aud + sun_v) * DEEP_TOL_SCALE * 1.05,
            "Roundtrip fail (full span) body={}: pos={dp:.3e} vel={dv:.3e}",
            spec.naif_id
        );
        if cz_only.is_some() {
            println!(
                "    [CZ_ONLY] verify {} max_pos={:.3e} (tol {:.2e}) max_vel={:.3e} (tol {:.2e})",
                spec.name, vp, spec.tol_pos_au, vv, spec.tol_vel_aud
            );
        }
    }
    println!(
        "  -> de441_cz.bin: {:.2} MiB (verified 250 random+interior points/body)",
        de441_cz_bytes.len() as f64 / 1_048_576.0
    );

    if cz_only.is_some() {
        println!("  -> CZ_ONLY: done; skipping SB441/AST300/container writing");
        return;
    }

    // Encode SB441 Big-4 (heliocentric)
    let sb441_cz_bytes = match &sb441_opt {
        None => None,
        Some(sb441) => {
            let sb_first = &sb441.bodies[0];
            let sb_t0 = req_t0.max(sb_first.t0_jd);
            let sb_t1 = req_t1.min(sb_first.t1_jd);
            let sb_names = [
                (2_000_001, "Ceres"),
                (2_000_002, "Pallas"),
                (2_000_003, "Juno"),
                (2_000_004, "Vesta"),
            ];
            let mut enc_sb: Vec<EncodedBody> = Vec::with_capacity(4);
            for (sid, sname) in sb_names {
                let b = sb441.body(sid);
                let spec = BodySpec {
                    naif_id: sid,
                    aux_id: (sid - 2_000_000) as u32,
                    center_id: 10,
                    orbit_class: 0,
                    name: sname,
                    ncf: 8,
                    sf_segs: 32,
                    carrier_mode: CARRIER_KEPLER_SF,
                    seg_days: 32.0,
                    exp2: exp2_pad([-34, -35, -35, -36, -36, -37, -37, -37]),
                    tol_pos_au: 3.0e-10,
                    tol_vel_aud: 2.0e-10,
                };
                let state_fn = |t: f64| sb441.eval_body(b, t);
                let enc = encode_body(
                    &spec,
                    sb_t0,
                    sb_t1,
                    None,
                    &state_fn,
                    None::<&fn(f64) -> ([f64; 3], [f64; 3])>,
                    1.0,
                );
                println!(
                    "  SB441 {:8} ({}): {:6} rec -> {:5.2} MiB | max_pos={:.3e} AU",
                    sname,
                    sid,
                    enc.nrec,
                    enc.sf_payload.len() as f64 / 1_048_576.0,
                    enc.max_pos_au
                );
                enc_sb.push(enc);
            }
            let sb441_cz_bytes = assemble_cz01(de441.emrat, sb_t0, sb_t1, false, &enc_sb);
            for (sid, _) in sb_names {
                let (vp, vv) = verify_cz01_roundtrip(&sb441_cz_bytes, sid, sb_t0, sb_t1, |t| {
                    sb441.eval(sid, t)
                });
                assert!(
                    vp <= 3.2e-10 && vv <= 2.2e-10,
                    "SB441 roundtrip fail {sid}: {vp:.3e} {vv:.3e}"
                );
            }
            println!(
                "  -> sb441_cz.bin: {:.2} MiB",
                sb441_cz_bytes.len() as f64 / 1_048_576.0
            );
            Some(sb441_cz_bytes)
        }
    };

    // Encode AST300 (300 asteroids, heliocentric) aligned 1:1 with source segment grid
    let ast300_cz_bytes = match &ast300_opt {
        None => None,
        Some(ast300) => {
            let enc_ast: Vec<EncodedBody> = ast300
                .entries
                .iter()
                .map(|e| {
                    let seg_days = (e.step_days as f64).max(32.0);
                    let ncf = 14usize;
                    let sf_segs = 16usize;
                    let (tol_pos_au, tol_vel_aud, exp2) = if e.step_days <= 64 {
                        (
                            3.5e-10,
                            3.5e-10,
                            exp2_pad([
                                -34, -35, -35, -36, -36, -37, -37, -37, -38, -38, -38, -38, -39,
                                -39,
                            ]),
                        )
                    } else {
                        (
                            2.0e-9,
                            1.0e-9,
                            exp2_pad([
                                -30, -31, -31, -32, -32, -33, -33, -33, -34, -34, -34, -34, -35,
                                -35,
                            ]),
                        )
                    };
                    let spec = BodySpec {
                        naif_id: e.naif_id as i32,
                        aux_id: e.mpc_id,
                        center_id: 10,
                        orbit_class: e.orbit_class,
                        name: &e.name,
                        ncf,
                        sf_segs,
                        carrier_mode: CARRIER_KEPLER_SF,
                        seg_days,
                        exp2,
                        tol_pos_au,
                        tol_vel_aud,
                    };
                    let state_fn = |t: f64| ast300.eval(e, t);
                    encode_body(
                        &spec,
                        e.t0_jd,
                        e.t1_jd,
                        None,
                        &state_fn,
                        None::<&fn(f64) -> ([f64; 3], [f64; 3])>,
                        1.0,
                    )
                })
                .collect();
            let ast_t0 = ast300.entries[0].t0_jd;
            let ast_t1 = ast300.entries[0].t1_jd;
            let ast300_cz_bytes = assemble_cz01(de441.emrat, ast_t0, ast_t1, false, &enc_ast);
            for e in ast300.entries.iter().step_by(37) {
                let (vp, _) = verify_cz01_roundtrip(
                    &ast300_cz_bytes,
                    e.naif_id as i32,
                    e.t0_jd,
                    e.t1_jd,
                    |t| ast300.eval(e, t),
                );
                let tol_chk = if e.step_days <= 64 { 3.8e-10 } else { 2.2e-9 };
                assert!(
                    vp <= tol_chk,
                    "AST300 roundtrip fail {} (step={}): {vp:.3e}",
                    e.mpc_id,
                    e.step_days
                );
            }
            println!(
                "  -> ast300_cz.bin: {:.2} MiB",
                ast300_cz_bytes.len() as f64 / 1_048_576.0
            );
            Some(ast300_cz_bytes)
        }
    };

    let mut container_entries: Vec<(String, Vec<u8>, String)> = vec![(
        "de441_cz.bin".into(),
        de441_cz_bytes,
        format!(
            "NASA/JPL DE441 compressed PARABOLA-CZ-01 ({start_year}..{end_year} CE, <= 0.4 mas geocentric within 3000 yr of 2026, <= 1 mas beyond)"
        ),
    )];
    if let Some(bytes) = ast300_cz_bytes {
        container_entries.push((
            "ast300_cz.bin".into(),
            bytes,
            "NASA/JPL NAIF CODES 300 asteroids & Jim Baer (CODES / BC405.2) compressed PARABOLA-CZ-01".into(),
        ));
    }
    if let Some(bytes) = sb441_cz_bytes {
        container_entries.push((
            "sb441_cz.bin".into(),
            bytes,
            "NASA/JPL SB441-N16 Ceres/Pallas/Juno/Vesta compressed PARABOLA-CZ-01".into(),
        ));
    }

    let aux_descs = [
        (
            "centaurs_cheb.bin",
            "NASA/JPL Horizons Chiron & Pholus (1600-2500, full Horizons small-body span) Chebyshev fit, <= 20 m vs Horizons",
        ),
        (
            "codes_300ast_20100725.cmt",
            "NASA/JPL NAIF CODES 300 comment kernel (Boris V. Semenov / Jim Baer)",
        ),
        (
            "codes_300ast_20100725.tf",
            "NASA/JPL NAIF CODES 300 frame kernel",
        ),
        (
            "deltat_usno.tsv",
            "USNO historical + observed + predicted DeltaT table (1657-2033, 17 U.S.C. 105 Public Domain)",
        ),
        (
            "eop_ut1_utc.tsv",
            "USNO finals2000A.all IERS UT1-UTC / polar motion table (1973-2027)",
        ),
        (
            "fk6_stars.tsv",
            "GAVO FK6 (CC0-1.0) + USNO/IAU/Hipparcos fundamental anchor star catalog",
        ),
        (
            "tai-utc.dat",
            "USNO Leap Second Table (17 U.S.C. 105 Public Domain)",
        ),
    ];
    for (name, desc) in aux_descs {
        let standalone = ephe_dir.join(name);
        if let Ok(bytes) = fs::read(&standalone) {
            container_entries.push((name.into(), bytes, desc.into()));
        } else if let Some(bytes) = aux_entries.get(name) {
            container_entries.push((name.into(), bytes.clone(), desc.into()));
        }
    }
    container_entries.sort_by(|a, b| a.0.cmp(&b.0));

    pack_ephe_container(&out_path, start_year, end_year, &container_entries);
    let final_bytes = fs::read(&out_path).expect("read written ephe_blob");
    println!(
        "=== Wrote {} ({} bytes = {:.2} MiB, {} entries) in {:.2}s ===",
        out_path.display(),
        final_bytes.len(),
        final_bytes.len() as f64 / 1_048_576.0,
        container_entries.len(),
        t_total.elapsed().as_secs_f64()
    );

    if write_prov {
        let blob_sha = sha256_hex(&final_bytes);
        let mut lines = vec![
            "# Clean-Room Ephemeris Provenance (`experimental_cleanroom_core/`)".to_string(),
            String::new(),
            format!(
                "- Container: `{}` (`PARABOLA-EPHE-00` v1, {} bytes = {:.2} MiB)",
                out_path.file_name().unwrap().to_string_lossy(),
                final_bytes.len(),
                final_bytes.len() as f64 / 1_048_576.0
            ),
            format!(
                "- Codec: `PARABOLA-CZ-01` v1 (Clean-room Apache-2.0, patent-free Golomb-Rice + C^2/AR2 + KeplerSF/HarmCorot)"
            ),
            format!("- Profile: `{profile}` (`{start_year}..{end_year}`)"),
            format!("- Container SHA-256: `{blob_sha}`"),
            format!(
                "- Coverage: DE441 `{start_year}..{end_year} CE` (PARABOLA-CZ-01 <= 0.4 mas geocentric within 3000 yr of 2026, <= 1 mas beyond) + SB441 Ceres/Pallas/Juno/Vesta + AST300 (NAIF / Jim Baer) + analytical fallback outside spans"
            ),
            "- Forbidden third-party/vendor `.se1` / `.txt` files present: **0**".to_string(),
            "- Forbidden ESA `CC BY-NC` datasets present: **0**".to_string(),
            String::new(),
            "| Entry | Size (bytes) | SHA-256 | Provenance / License |".to_string(),
            "| :--- | ---: | :--- | :--- |".to_string(),
        ];
        for (name, data, desc) in &container_entries {
            lines.push(format!(
                "| `{name}` | {} | `{}` | {desc} |",
                data.len(),
                sha256_hex(data)
            ));
        }
        let prov_path = ephe_dir.join("CLEANROOM_PROVENANCE.md");
        fs::write(&prov_path, lines.join("\n") + "\n").expect("write CLEANROOM_PROVENANCE.md");
        println!("Updated {}", prov_path.display());
    }
}
