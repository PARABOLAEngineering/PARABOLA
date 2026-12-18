//! Vectorized Chebyshev polynomial evaluators (Clean-Room Apache-2.0).
//!
//! Provides exact Clenshaw recurrence evaluators for scalar 1D series,
//! 3-axis position + velocity evaluation, 4-epoch SIMD batches, and runtime-dispatched
//! x86_64 AVX2+FMA kernels, plus C-ABI `swi_echeb` / `swi_edcheb` / `swi_echeb3_simd`
//! compatibility entrypoints.

#![allow(clippy::needless_range_loop)]

use std::os::raw::c_int;
use std::sync::OnceLock;

static HAS_AVX2_FMA: OnceLock<bool> = OnceLock::new();

#[inline]
fn avx2_fma_enabled() -> bool {
    *HAS_AVX2_FMA.get_or_init(|| {
        #[cfg(target_arch = "x86_64")]
        {
            std::arch::is_x86_feature_detected!("avx2")
                && std::arch::is_x86_feature_detected!("fma")
        }
        #[cfg(not(target_arch = "x86_64"))]
        {
            false
        }
    })
}

/// Evaluates `sum_{k=0}^{n-1} c[k] * T_k(x)` (or `0.5*c[0]` when `half_c0` is true)
/// for `x in [-1, 1]` using Clenshaw's backward recurrence.
#[inline]
pub fn eval_cheb_scalar(x: f64, coeffs: &[f64], half_c0: bool) -> f64 {
    let n = coeffs.len();
    if n == 0 {
        return 0.0;
    }
    if n == 1 {
        return if half_c0 { 0.5 * coeffs[0] } else { coeffs[0] };
    }
    let two_x = 2.0 * x;
    let mut b1 = 0.0f64;
    let mut b2 = 0.0f64;
    let mut k = n - 1;
    while k >= 1 {
        let b = two_x.mul_add(b1, coeffs[k] - b2);
        b2 = b1;
        b1 = b;
        k -= 1;
    }
    let c0 = if half_c0 { 0.5 * coeffs[0] } else { coeffs[0] };
    x.mul_add(b1, c0 - b2)
}

/// Evaluates raw Chebyshev derivative `d/dx sum_{k=0}^{n-1} c[k] * T_k(x)` on `[-1, 1]`.
/// (Note: independent of `half_c0` because `T_0'(x) = 0`.)
#[inline]
pub fn eval_dcheb_scalar(x: f64, coeffs: &[f64]) -> f64 {
    let n = coeffs.len();
    if n <= 1 {
        return 0.0;
    }
    let two_x = 2.0 * x;
    let mut b1 = 0.0f64;
    let mut b2 = 0.0f64;
    let mut v1 = 0.0f64;
    let mut v2 = 0.0f64;
    let mut k = n - 1;
    while k >= 1 {
        let b = two_x.mul_add(b1, coeffs[k] - b2);
        let v = two_x.mul_add(v1, 2.0f64.mul_add(b1, -v2));
        b2 = b1;
        b1 = b;
        v2 = v1;
        v1 = v;
        k -= 1;
    }
    x.mul_add(v1, b1 - v2)
}

/// Evaluates both value and scaled time-derivative `(pos, vel)` of a single axis
/// on normalized `x in [-1, 1]`, where `dx/dt = scale_vel` (`= 2.0 / seg_days`).
#[inline]
pub fn eval_cheb_pos_vel(x: f64, coeffs: &[f64], scale_vel: f64, half_c0: bool) -> (f64, f64) {
    let n = coeffs.len();
    if n == 0 {
        return (0.0, 0.0);
    }
    if n == 1 {
        let p = if half_c0 { 0.5 * coeffs[0] } else { coeffs[0] };
        return (p, 0.0);
    }
    let two_x = 2.0 * x;
    let mut b1 = 0.0f64;
    let mut b2 = 0.0f64;
    let mut v1 = 0.0f64;
    let mut v2 = 0.0f64;
    let mut k = n - 1;
    while k >= 1 {
        let b = two_x.mul_add(b1, coeffs[k] - b2);
        let v = two_x.mul_add(v1, 2.0f64.mul_add(b1, -v2));
        b2 = b1;
        b1 = b;
        v2 = v1;
        v1 = v;
        k -= 1;
    }
    let c0 = if half_c0 { 0.5 * coeffs[0] } else { coeffs[0] };
    let pos = x.mul_add(b1, c0 - b2);
    let d_dx = x.mul_add(v1, b1 - v2);
    (pos, d_dx * scale_vel)
}

/// Evaluates 3 axes simultaneously (`[x, y, z]`) using SIMD `[f64; 4]` / AVX2+FMA lanes.
#[inline]
pub fn eval_cheb3_pos_vel(
    x: f64,
    cx: &[f64],
    cy: &[f64],
    cz: &[f64],
    scale_vel: f64,
    half_c0: bool,
) -> ([f64; 3], [f64; 3]) {
    let n = cx.len().min(cy.len()).min(cz.len());
    if n == 0 {
        return ([0.0; 3], [0.0; 3]);
    }
    if n == 1 {
        let s = if half_c0 { 0.5 } else { 1.0 };
        return ([s * cx[0], s * cy[0], s * cz[0]], [0.0; 3]);
    }

    #[cfg(target_arch = "x86_64")]
    if avx2_fma_enabled() {
        // SAFETY: Runtime feature detection guaranteed AVX2 + FMA support.
        return unsafe { eval_cheb3_avx2_fma(x, &cx[..n], &cy[..n], &cz[..n], scale_vel, half_c0) };
    }

    eval_cheb3_lane4(x, &cx[..n], &cy[..n], &cz[..n], scale_vel, half_c0)
}

#[inline]
fn eval_cheb3_lane4(
    x: f64,
    cx: &[f64],
    cy: &[f64],
    cz: &[f64],
    scale_vel: f64,
    half_c0: bool,
) -> ([f64; 3], [f64; 3]) {
    let n = cx.len();
    let two_x = 2.0 * x;
    let mut b1 = [0.0f64; 4];
    let mut b2 = [0.0f64; 4];
    let mut v1 = [0.0f64; 4];
    let mut v2 = [0.0f64; 4];
    let mut k = n - 1;
    while k >= 1 {
        let ck = [cx[k], cy[k], cz[k], 0.0];
        let mut b = [0.0f64; 4];
        let mut v = [0.0f64; 4];
        for a in 0..3 {
            b[a] = two_x.mul_add(b1[a], ck[a] - b2[a]);
            v[a] = two_x.mul_add(v1[a], 2.0f64.mul_add(b1[a], -v2[a]));
        }
        b2 = b1;
        b1 = b;
        v2 = v1;
        v1 = v;
        k -= 1;
    }
    let s = if half_c0 { 0.5 } else { 1.0 };
    let pos = [
        x.mul_add(b1[0], s * cx[0] - b2[0]),
        x.mul_add(b1[1], s * cy[0] - b2[1]),
        x.mul_add(b1[2], s * cz[0] - b2[2]),
    ];
    let vel = [
        x.mul_add(v1[0], b1[0] - v2[0]) * scale_vel,
        x.mul_add(v1[1], b1[1] - v2[1]) * scale_vel,
        x.mul_add(v1[2], b1[2] - v2[2]) * scale_vel,
    ];
    (pos, vel)
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2,fma")]
unsafe fn eval_cheb3_avx2_fma(
    x: f64,
    cx: &[f64],
    cy: &[f64],
    cz: &[f64],
    scale_vel: f64,
    half_c0: bool,
) -> ([f64; 3], [f64; 3]) {
    use std::arch::x86_64::*;

    #[repr(align(32))]
    struct Aligned4([f64; 4]);

    let n = cx.len();
    let xv = _mm256_set1_pd(x);
    let two_xv = _mm256_set1_pd(2.0 * x);
    let two = _mm256_set1_pd(2.0);
    let mut b1 = _mm256_setzero_pd();
    let mut b2 = _mm256_setzero_pd();
    let mut v1 = _mm256_setzero_pd();
    let mut v2 = _mm256_setzero_pd();

    let mut k = n - 1;
    while k >= 1 {
        let ck = _mm256_set_pd(0.0, cz[k], cy[k], cx[k]);
        // b = 2*x*b1 - b2 + ck
        let b = _mm256_fmadd_pd(two_xv, b1, _mm256_sub_pd(ck, b2));
        // v = 2*x*v1 + 2*b1 - v2
        let v = _mm256_fmadd_pd(two_xv, v1, _mm256_fmsub_pd(two, b1, v2));
        b2 = b1;
        b1 = b;
        v2 = v1;
        v1 = v;
        k -= 1;
    }

    let c0 = if half_c0 {
        _mm256_set_pd(0.0, 0.5 * cz[0], 0.5 * cy[0], 0.5 * cx[0])
    } else {
        _mm256_set_pd(0.0, cz[0], cy[0], cx[0])
    };
    let pos_v = _mm256_fmadd_pd(xv, b1, _mm256_sub_pd(c0, b2));
    let d_dx = _mm256_fmadd_pd(xv, v1, _mm256_sub_pd(b1, v2));
    let vel_v = _mm256_mul_pd(d_dx, _mm256_set1_pd(scale_vel));

    let mut p_out = Aligned4([0.0; 4]);
    let mut v_out = Aligned4([0.0; 4]);
    unsafe {
        _mm256_store_pd(p_out.0.as_mut_ptr(), pos_v);
        _mm256_store_pd(v_out.0.as_mut_ptr(), vel_v);
    }
    (
        [p_out.0[0], p_out.0[1], p_out.0[2]],
        [v_out.0[0], v_out.0[1], v_out.0[2]],
    )
}

/// Evaluates 4 normalized epochs `x[0..4]` simultaneously across 3 axes `(cx, cy, cz)`.
#[inline]
pub fn eval_cheb3_batch4(
    xs: [f64; 4],
    cx: &[f64],
    cy: &[f64],
    cz: &[f64],
    scale_vel: f64,
    half_c0: bool,
) -> ([[f64; 3]; 4], [[f64; 3]; 4]) {
    #[cfg(target_arch = "x86_64")]
    if avx2_fma_enabled() {
        return unsafe { eval_cheb3_batch4_avx2_fma(xs, cx, cy, cz, scale_vel, half_c0) };
    }
    eval_cheb3_batch4_scalar(xs, cx, cy, cz, scale_vel, half_c0)
}

/// One axis, 4 epochs in the 4 lanes; same operation order as the scalar kernel (bit-identical).
#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2,fma")]
unsafe fn eval_cheb3_batch4_avx2_fma(
    xs: [f64; 4],
    cx: &[f64],
    cy: &[f64],
    cz: &[f64],
    scale_vel: f64,
    half_c0: bool,
) -> ([[f64; 3]; 4], [[f64; 3]; 4]) {
    use std::arch::x86_64::*;

    let mut p_out = [[0.0f64; 3]; 4];
    let mut v_out = [[0.0f64; 3]; 4];
    let xv = unsafe { _mm256_loadu_pd(xs.as_ptr()) };
    let two_x = _mm256_mul_pd(_mm256_set1_pd(2.0), xv);
    let two = _mm256_set1_pd(2.0);
    for (ax, coeffs) in [cx, cy, cz].iter().enumerate() {
        let n = coeffs.len();
        if n == 0 {
            continue;
        }
        let c0 = _mm256_set1_pd(if half_c0 { 0.5 * coeffs[0] } else { coeffs[0] });
        let mut b1 = _mm256_setzero_pd();
        let mut b2 = _mm256_setzero_pd();
        let mut v1 = _mm256_setzero_pd();
        let mut v2 = _mm256_setzero_pd();
        for k in (1..n).rev() {
            let ck = _mm256_set1_pd(coeffs[k]);
            let b = _mm256_fmadd_pd(two_x, b1, _mm256_sub_pd(ck, b2));
            let v = _mm256_fmadd_pd(two_x, v1, _mm256_fmsub_pd(two, b1, v2));
            b2 = b1;
            b1 = b;
            v2 = v1;
            v1 = v;
        }
        let pos = _mm256_fmadd_pd(xv, b1, _mm256_sub_pd(c0, b2));
        let vel = _mm256_mul_pd(
            _mm256_fmadd_pd(xv, v1, _mm256_sub_pd(b1, v2)),
            _mm256_set1_pd(scale_vel),
        );
        let mut p = [0.0f64; 4];
        let mut v = [0.0f64; 4];
        unsafe {
            _mm256_storeu_pd(p.as_mut_ptr(), pos);
            _mm256_storeu_pd(v.as_mut_ptr(), vel);
        }
        for i in 0..4 {
            p_out[i][ax] = p[i];
            v_out[i][ax] = v[i];
        }
    }
    (p_out, v_out)
}

fn eval_cheb3_batch4_scalar(
    xs: [f64; 4],
    cx: &[f64],
    cy: &[f64],
    cz: &[f64],
    scale_vel: f64,
    half_c0: bool,
) -> ([[f64; 3]; 4], [[f64; 3]; 4]) {
    let mut p_out = [[0.0f64; 3]; 4];
    let mut v_out = [[0.0f64; 3]; 4];
    for (ax, coeffs) in [cx, cy, cz].iter().enumerate() {
        let n = coeffs.len();
        if n == 0 {
            continue;
        }
        let c0 = if half_c0 { 0.5 * coeffs[0] } else { coeffs[0] };
        let two_x = [2.0 * xs[0], 2.0 * xs[1], 2.0 * xs[2], 2.0 * xs[3]];
        let mut b1 = [0.0f64; 4];
        let mut b2 = [0.0f64; 4];
        let mut v1 = [0.0f64; 4];
        let mut v2 = [0.0f64; 4];
        if n > 1 {
            let mut k = n - 1;
            while k >= 1 {
                let ck = coeffs[k];
                let mut b = [0.0f64; 4];
                let mut v = [0.0f64; 4];
                for i in 0..4 {
                    b[i] = two_x[i].mul_add(b1[i], ck - b2[i]);
                    v[i] = two_x[i].mul_add(v1[i], 2.0f64.mul_add(b1[i], -v2[i]));
                }
                b2 = b1;
                b1 = b;
                v2 = v1;
                v1 = v;
                k -= 1;
            }
        }
        for i in 0..4 {
            p_out[i][ax] = xs[i].mul_add(b1[i], c0 - b2[i]);
            v_out[i][ax] = xs[i].mul_add(v1[i], b1[i] - v2[i]) * scale_vel;
        }
    }
    (p_out, v_out)
}

/// Evaluates 3 axes simultaneously from Array-of-Structures `[cx, cy, cz, 0.0]` coefficients
/// using contiguous SIMD vector loads (`_mm256_loadu_pd` on AVX2+FMA, `vld1q_f64` on aarch64 NEON).
#[inline]
pub fn eval_cheb3_aos_pos_vel(
    x: f64,
    c_aos: &[[f64; 4]],
    scale_vel: f64,
    half_c0: bool,
) -> ([f64; 3], [f64; 3]) {
    let n = c_aos.len();
    if n == 0 {
        return ([0.0; 3], [0.0; 3]);
    }
    if n == 1 {
        let s = if half_c0 { 0.5 } else { 1.0 };
        return (
            [s * c_aos[0][0], s * c_aos[0][1], s * c_aos[0][2]],
            [0.0; 3],
        );
    }

    #[cfg(target_arch = "x86_64")]
    if avx2_fma_enabled() {
        // SAFETY: Runtime feature detection guaranteed AVX2 + FMA support.
        return unsafe { eval_cheb3_aos_avx2_fma(x, c_aos, scale_vel, half_c0) };
    }

    #[cfg(target_arch = "aarch64")]
    {
        // SAFETY: NEON (`asimd`) is baseline on aarch64.
        return unsafe { eval_cheb3_aos_neon(x, c_aos, scale_vel, half_c0) };
    }

    #[cfg(not(target_arch = "aarch64"))]
    eval_cheb3_aos_scalar(x, c_aos, scale_vel, half_c0)
}

#[cfg(not(target_arch = "aarch64"))]
#[inline]
fn eval_cheb3_aos_scalar(
    x: f64,
    c_aos: &[[f64; 4]],
    scale_vel: f64,
    half_c0: bool,
) -> ([f64; 3], [f64; 3]) {
    let n = c_aos.len();
    let two_x = 2.0 * x;
    let mut b1 = [0.0f64; 3];
    let mut b2 = [0.0f64; 3];
    let mut v1 = [0.0f64; 3];
    let mut v2 = [0.0f64; 3];
    let mut k = n - 1;
    while k >= 1 {
        let ck = c_aos[k];
        let mut b = [0.0f64; 3];
        let mut v = [0.0f64; 3];
        for a in 0..3 {
            b[a] = two_x.mul_add(b1[a], ck[a] - b2[a]);
            v[a] = two_x.mul_add(v1[a], 2.0f64.mul_add(b1[a], -v2[a]));
        }
        b2 = b1;
        b1 = b;
        v2 = v1;
        v1 = v;
        k -= 1;
    }
    let s = if half_c0 { 0.5 } else { 1.0 };
    let c0 = c_aos[0];
    let pos = [
        x.mul_add(b1[0], s * c0[0] - b2[0]),
        x.mul_add(b1[1], s * c0[1] - b2[1]),
        x.mul_add(b1[2], s * c0[2] - b2[2]),
    ];
    let vel = [
        x.mul_add(v1[0], b1[0] - v2[0]) * scale_vel,
        x.mul_add(v1[1], b1[1] - v2[1]) * scale_vel,
        x.mul_add(v1[2], b1[2] - v2[2]) * scale_vel,
    ];
    (pos, vel)
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2,fma")]
unsafe fn eval_cheb3_aos_avx2_fma(
    x: f64,
    c_aos: &[[f64; 4]],
    scale_vel: f64,
    half_c0: bool,
) -> ([f64; 3], [f64; 3]) {
    use std::arch::x86_64::*;

    #[repr(align(32))]
    struct Aligned4([f64; 4]);

    let n = c_aos.len();
    let xv = _mm256_set1_pd(x);
    let two_xv = _mm256_set1_pd(2.0 * x);
    let two = _mm256_set1_pd(2.0);
    let mut b1 = _mm256_setzero_pd();
    let mut b2 = _mm256_setzero_pd();
    let mut v1 = _mm256_setzero_pd();
    let mut v2 = _mm256_setzero_pd();

    // Every row is 32 bytes, so one check on the first row covers the whole slice.
    let aligned = (c_aos.as_ptr() as usize) & 31 == 0;
    let mut k = n - 1;
    while k >= 1 {
        let ptr = c_aos[k].as_ptr();
        let ck = if aligned {
            unsafe { _mm256_load_pd(ptr) }
        } else {
            unsafe { _mm256_loadu_pd(ptr) }
        };
        let b = _mm256_fmadd_pd(two_xv, b1, _mm256_sub_pd(ck, b2));
        let v = _mm256_fmadd_pd(two_xv, v1, _mm256_fmsub_pd(two, b1, v2));
        b2 = b1;
        b1 = b;
        v2 = v1;
        v1 = v;
        k -= 1;
    }

    let c0_ptr = c_aos[0].as_ptr();
    let mut c0 = if aligned {
        unsafe { _mm256_load_pd(c0_ptr) }
    } else {
        unsafe { _mm256_loadu_pd(c0_ptr) }
    };
    if half_c0 {
        c0 = _mm256_mul_pd(c0, _mm256_set1_pd(0.5));
    }
    let pos_v = _mm256_fmadd_pd(xv, b1, _mm256_sub_pd(c0, b2));
    let d_dx = _mm256_fmadd_pd(xv, v1, _mm256_sub_pd(b1, v2));
    let vel_v = _mm256_mul_pd(d_dx, _mm256_set1_pd(scale_vel));

    let mut p_out = Aligned4([0.0; 4]);
    let mut v_out = Aligned4([0.0; 4]);
    unsafe {
        _mm256_store_pd(p_out.0.as_mut_ptr(), pos_v);
        _mm256_store_pd(v_out.0.as_mut_ptr(), vel_v);
    }
    (
        [p_out.0[0], p_out.0[1], p_out.0[2]],
        [v_out.0[0], v_out.0[1], v_out.0[2]],
    )
}

#[cfg(target_arch = "aarch64")]
#[target_feature(enable = "neon")]
unsafe fn eval_cheb3_aos_neon(
    x: f64,
    c_aos: &[[f64; 4]],
    scale_vel: f64,
    half_c0: bool,
) -> ([f64; 3], [f64; 3]) {
    use std::arch::aarch64::*;

    let n = c_aos.len();
    let two_x = 2.0 * x;
    let xv = vdupq_n_f64(x);
    let two_xv = vdupq_n_f64(two_x);
    let two = vdupq_n_f64(2.0);
    let mut b1_xy = vdupq_n_f64(0.0);
    let mut b2_xy = vdupq_n_f64(0.0);
    let mut v1_xy = vdupq_n_f64(0.0);
    let mut v2_xy = vdupq_n_f64(0.0);
    let mut b1_z = 0.0f64;
    let mut b2_z = 0.0f64;
    let mut v1_z = 0.0f64;
    let mut v2_z = 0.0f64;

    let mut k = n - 1;
    while k >= 1 {
        let ck_xy = unsafe { vld1q_f64(c_aos[k].as_ptr()) };
        let ck_z = c_aos[k][2];
        let b_xy = vfmaq_f64(vsubq_f64(ck_xy, b2_xy), two_xv, b1_xy);
        // 2*b1 - v2 (vfmsq would give v2 - 2*b1): bit-identical to the scalar mul_add(2, b1, -v2).
        let v_xy = vfmaq_f64(vfmaq_f64(vnegq_f64(v2_xy), two, b1_xy), two_xv, v1_xy);
        let b_z = two_x.mul_add(b1_z, ck_z - b2_z);
        let v_z = two_x.mul_add(v1_z, 2.0f64.mul_add(b1_z, -v2_z));
        b2_xy = b1_xy;
        b1_xy = b_xy;
        v2_xy = v1_xy;
        v1_xy = v_xy;
        b2_z = b1_z;
        b1_z = b_z;
        v2_z = v1_z;
        v1_z = v_z;
        k -= 1;
    }

    let s = if half_c0 { 0.5 } else { 1.0 };
    let mut c0_xy = unsafe { vld1q_f64(c_aos[0].as_ptr()) };
    if half_c0 {
        c0_xy = vmulq_n_f64(c0_xy, 0.5);
    }
    let pos_xy = vfmaq_f64(vsubq_f64(c0_xy, b2_xy), xv, b1_xy);
    let vel_xy = vmulq_n_f64(vfmaq_f64(vsubq_f64(b1_xy, v2_xy), xv, v1_xy), scale_vel);
    let mut p_xy = [0.0f64; 2];
    let mut d_xy = [0.0f64; 2];
    unsafe {
        vst1q_f64(p_xy.as_mut_ptr(), pos_xy);
        vst1q_f64(d_xy.as_mut_ptr(), vel_xy);
    }
    let pos_z = x.mul_add(b1_z, s * c_aos[0][2] - b2_z);
    let vel_z = x.mul_add(v1_z, b1_z - v2_z) * scale_vel;
    ([p_xy[0], p_xy[1], pos_z], [d_xy[0], d_xy[1], vel_z])
}

/// Largest `ncf` the C entry points accept; real ephemeris series use at most 32.
const MAX_FFI_NCF: c_int = 64;

/// C-ABI compatible scalar Chebyshev evaluator (`half_c0 = true`: `0.5*c[0] + sum c[k] T_k(x)`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swi_echeb(x: f64, coef: *const f64, ncf: c_int) -> f64 {
    if coef.is_null() || ncf <= 0 || ncf > MAX_FFI_NCF {
        return 0.0;
    }
    let slice = unsafe { std::slice::from_raw_parts(coef, ncf as usize) };
    eval_cheb_scalar(x, slice, true)
}

/// C-ABI compatible scalar Chebyshev derivative evaluator (`d/dx`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swi_edcheb(x: f64, coef: *const f64, ncf: c_int) -> f64 {
    if coef.is_null() || ncf <= 0 || ncf > MAX_FFI_NCF {
        return 0.0;
    }
    let slice = unsafe { std::slice::from_raw_parts(coef, ncf as usize) };
    eval_dcheb_scalar(x, slice)
}

/// C-ABI vectorized 3-axis Chebyshev evaluator (position + time-derivative, `half_c0 = false`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swi_echeb3_simd(
    x: f64,
    cx: *const f64,
    cy: *const f64,
    cz: *const f64,
    ncf: c_int,
    half_seg_days: f64,
    out_pos: *mut f64,
    out_vel: *mut f64,
) -> c_int {
    if cx.is_null() || cy.is_null() || cz.is_null() || ncf <= 0 || ncf > MAX_FFI_NCF || half_seg_days == 0.0 {
        return -1;
    }
    let n = ncf as usize;
    let sx = unsafe { std::slice::from_raw_parts(cx, n) };
    let sy = unsafe { std::slice::from_raw_parts(cy, n) };
    let sz = unsafe { std::slice::from_raw_parts(cz, n) };
    let (pos, vel) = eval_cheb3_pos_vel(x, sx, sy, sz, 1.0 / half_seg_days, false);
    if !out_pos.is_null() {
        let p = unsafe { std::slice::from_raw_parts_mut(out_pos, 3) };
        p.copy_from_slice(&pos);
    }
    if !out_vel.is_null() {
        let v = unsafe { std::slice::from_raw_parts_mut(out_vel, 3) };
        v.copy_from_slice(&vel);
    }
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cheb_scalar_and_avx2_match() {
        let cx = [1.25, -0.5, 0.125, -0.03125, 0.0078125, -0.001953125, 0.0005];
        let cy = [-0.75, 0.33, -0.14, 0.05, -0.012, 0.003, -0.0007];
        let cz = [0.42, 0.11, -0.09, 0.02, -0.004, 0.001, 0.0002];
        for &x in &[-0.95, -0.37, 0.0, 0.5, 0.99] {
            let (l_pos, l_vel) = eval_cheb3_lane4(x, &cx, &cy, &cz, 2.0 / 16.0, false);
            let (s_pos, s_vel) = eval_cheb3_pos_vel(x, &cx, &cy, &cz, 2.0 / 16.0, false);
            for a in 0..3 {
                assert!((l_pos[a] - s_pos[a]).abs() < 1e-15);
                assert!((l_vel[a] - s_vel[a]).abs() < 1e-15);
            }
        }
        // Check half_c0 behavior matching swi_echeb([1,2,3], 0.5) == 0.0 and swi_edcheb == 8.0
        let c3 = [1.0, 2.0, 3.0];
        assert!(eval_cheb_scalar(0.5, &c3, true).abs() < 1e-15);
        assert!((eval_dcheb_scalar(0.5, &c3) - 8.0).abs() < 1e-15);

        let xs = [-0.95, -0.37, 0.5, 0.99];
        for &half_c0 in &[false, true] {
            for n in [0usize, 1, 2, 7] {
                let (bp, bv) = eval_cheb3_batch4(xs, &cx[..n], &cy[..n], &cz[..n], 0.125, half_c0);
                let (sp, sv) = eval_cheb3_batch4_scalar(xs, &cx[..n], &cy[..n], &cz[..n], 0.125, half_c0);
                for i in 0..4 {
                    if n > 0 {
                        let (rp, rv) = eval_cheb3_pos_vel(xs[i], &cx[..n], &cy[..n], &cz[..n], 0.125, half_c0);
                        for a in 0..3 {
                            assert!((bp[i][a] - rp[a]).abs() < 1e-15);
                            assert!((bv[i][a] - rv[a]).abs() < 1e-15);
                        }
                    }
                    assert_eq!(bp[i], sp[i]);
                    assert_eq!(bv[i], sv[i]);
                }
            }
        }
        // Oversized ncf from C is refused instead of building a slice past the buffer.
        let c = [1.0f64; 4];
        assert_eq!(unsafe { swi_echeb(0.5, c.as_ptr(), 1_000_000) }, 0.0);
        assert_eq!(unsafe { swi_edcheb(0.5, c.as_ptr(), i32::MAX) }, 0.0);
        let mut out = [0.0f64; 3];
        assert_eq!(
            unsafe { swi_echeb3_simd(0.5, c.as_ptr(), c.as_ptr(), c.as_ptr(), 1_000_000, 1.0, out.as_mut_ptr(), out.as_mut_ptr()) },
            -1
        );

        let aos: Vec<[f64; 4]> = (0..cx.len()).map(|k| [cx[k], cy[k], cz[k], 0.0]).collect();
        for &x in &[-0.95, -0.37, 0.0, 0.5, 0.99] {
            for &half_c0 in &[false, true] {
                let (p0, v0) = eval_cheb3_pos_vel(x, &cx, &cy, &cz, 2.0 / 16.0, half_c0);
                let (p1, v1) = eval_cheb3_aos_pos_vel(x, &aos, 2.0 / 16.0, half_c0);
                for a in 0..3 {
                    assert!((p0[a] - p1[a]).abs() < 1e-15);
                    assert!((v0[a] - v1[a]).abs() < 1e-15);
                }
            }
        }
    }
}
