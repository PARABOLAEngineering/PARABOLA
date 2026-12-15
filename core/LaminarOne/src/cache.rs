//! Lock-free TLS + 64B-aligned sharded seqlock cache and thread-safe global configuration state (Apache-2.0).
//!
//! Uses pure `AtomicU64` word arrays inside each seqlock slot for UB-free lock-free concurrent reads
//! and striped shard mutexes for writers. Keyed on exact `(t_bits, ipl, iflag, is_ut, state_gen, clear_gen)`
//! so configuration changes (`swe_set_sid_mode`, `swe_set_astro_models`, `swe_set_topo`) never return stale values.

#![allow(clippy::needless_range_loop)]

use std::cell::RefCell;
use std::sync::atomic::{fence, AtomicBool, AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock, RwLock};

use crate::bindings::{SEFLG_SIDEREAL, SEFLG_TOPOCTR, SE_SIDBIT_ECL_T0};

/// Sentinel for automatic tidal acceleration (`swe_set_tid_acc(SE_TIDAL_AUTOMATIC)`),
/// black-box verified against Swiss Ephemeris 3.
pub const SE_TIDAL_AUTOMATIC: f64 = 999_999.0;
/// Sentinel clearing the user-defined Delta T override (`SE_DELTAT_AUTOMATIC`).
pub const SE_DELTAT_AUTOMATIC: f64 = -1e-10;
/// Effective default lunar tidal acceleration for the DE441-based core.
pub const SE_TIDAL_DE441: f64 = -25.936;

/// Mirrors legacy engine `normalize_sid_mode_params`:
/// - standard-equinox modes always use the ecliptic of t0, discarding requested bits;
/// - true-star / galactic-equator modes ignore coordinate-system bits entirely;
/// - unknown predefined modes fall back to Fagan/Bradley.
fn normalize_sid_mode(mode: i32) -> i32 {
    let mut full = if mode < 0 { 0 } else { mode };
    let base = full.rem_euclid(256);
    if matches!(base, 18 | 19 | 20 | 34) {
        full = base | SE_SIDBIT_ECL_T0 as i32;
    } else if matches!(
        base,
        17 | 27 | 28 | 29 | 30 | 31 | 32 | 33 | 35 | 36 | 39 | 40 | 100
    ) {
        full = base;
    }
    if base >= 47 && !matches!(base, 100 | 101 | 255) {
        full = 0;
    }
    full
}

#[derive(Debug, Clone, PartialEq)]
pub struct EngineState {
    pub sid_mode: i32,
    pub sid_t0: f64,
    pub sid_ayan_t0: f64,
    pub astro_models: [i32; 8], // [deltat, prec_long, prec_short, nut, bias, jplhor, jplhora, sidt]
    pub topo_lon: f64,
    pub topo_lat: f64,
    pub topo_elev: f64,
    pub ephe_path: String,
}

impl Default for EngineState {
    fn default() -> Self {
        Self {
            sid_mode: 0,
            sid_t0: 0.0,
            sid_ayan_t0: 0.0,
            astro_models: [0; 8],
            topo_lon: 0.0,
            topo_lat: 0.0,
            topo_elev: 0.0,
            ephe_path: String::new(),
        }
    }
}

static EPHE_PATH_LOCK: RwLock<String> = RwLock::new(String::new());
static CLEAR_GEN: AtomicU64 = AtomicU64::new(1);

// Process-wide default configuration atomics (read ONLY when initializing a new thread's TLS,
// so existing threads stay 100% TLS-isolated while newly spawned threads inherit main-thread defaults).
static DEFAULT_SID_MODE: std::sync::atomic::AtomicI32 = std::sync::atomic::AtomicI32::new(0);
static DEFAULT_SID_T0_BITS: AtomicU64 = AtomicU64::new(0);
static DEFAULT_SID_AYAN_BITS: AtomicU64 = AtomicU64::new(0);
static DEFAULT_TOPO_LON_BITS: AtomicU64 = AtomicU64::new(0);
static DEFAULT_TOPO_LAT_BITS: AtomicU64 = AtomicU64::new(0);
static DEFAULT_TOPO_ELEV_BITS: AtomicU64 = AtomicU64::new(0);
static DEFAULT_TOPO_SET: AtomicBool = AtomicBool::new(false);
static DEFAULT_DELTAT_MODEL: std::sync::atomic::AtomicI32 = std::sync::atomic::AtomicI32::new(0);
static DEFAULT_PREC_MODEL: std::sync::atomic::AtomicI32 = std::sync::atomic::AtomicI32::new(0);
static DEFAULT_NUT_MODEL: std::sync::atomic::AtomicI32 = std::sync::atomic::AtomicI32::new(0);
static DEFAULT_BIAS_MODEL: std::sync::atomic::AtomicI32 = std::sync::atomic::AtomicI32::new(0);
static DEFAULT_SIDT_MODEL: std::sync::atomic::AtomicI32 = std::sync::atomic::AtomicI32::new(0);
static DEFAULT_TID_ACC_BITS: AtomicU64 = AtomicU64::new(0);
static DEFAULT_DELTAT_USERDEF_BITS: AtomicU64 = AtomicU64::new(0);
static DEFAULT_INTERPOLATE_NUT: std::sync::atomic::AtomicI32 = std::sync::atomic::AtomicI32::new(0);
static DEFAULT_STATE_GEN: AtomicU64 = AtomicU64::new(1);

#[inline]
fn default_snapshot_from_atomics() -> CachedStateSnapshot {
    CachedStateSnapshot {
        state_gen: DEFAULT_STATE_GEN.load(Ordering::Acquire),
        sid_mode: DEFAULT_SID_MODE.load(Ordering::Relaxed),
        sid_t0: DEFAULT_SID_T0_BITS.load(Ordering::Relaxed),
        sid_ayan_t0: DEFAULT_SID_AYAN_BITS.load(Ordering::Relaxed),
        deltat_model: DEFAULT_DELTAT_MODEL.load(Ordering::Relaxed),
        prec_model: DEFAULT_PREC_MODEL.load(Ordering::Relaxed),
        nut_model: DEFAULT_NUT_MODEL.load(Ordering::Relaxed),
        bias_model: DEFAULT_BIAS_MODEL.load(Ordering::Relaxed),
        sidt_model: DEFAULT_SIDT_MODEL.load(Ordering::Relaxed),
        topo_lon_bits: DEFAULT_TOPO_LON_BITS.load(Ordering::Relaxed),
        topo_lat_bits: DEFAULT_TOPO_LAT_BITS.load(Ordering::Relaxed),
        topo_elev_bits: DEFAULT_TOPO_ELEV_BITS.load(Ordering::Relaxed),
        topo_set: DEFAULT_TOPO_SET.load(Ordering::Relaxed),
        tid_acc_bits: DEFAULT_TID_ACC_BITS.load(Ordering::Relaxed),
        deltat_userdef_bits: DEFAULT_DELTAT_USERDEF_BITS.load(Ordering::Relaxed),
        interpolate_nut: DEFAULT_INTERPOLATE_NUT.load(Ordering::Relaxed) != 0,
    }
}

#[repr(align(64))]
struct AlignedCounter(AtomicU64);

const ZERO_COUNTER: AlignedCounter = AlignedCounter(AtomicU64::new(0));
static POS_HIT_STRIPES: [AlignedCounter; 16] = [ZERO_COUNTER; 16];
static NEXT_STRIPE: AtomicU64 = AtomicU64::new(0);
pub static POS_MISSES: AtomicU64 = AtomicU64::new(0);
pub static FRAME_HITS: AtomicU64 = AtomicU64::new(0);
pub static FRAME_MISSES: AtomicU64 = AtomicU64::new(0);

#[inline]
pub fn bump_state_generation() {
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        tls.snap.state_gen = tls.snap.state_gen.wrapping_add(1).max(1);
    });
}

/// Sets the process-wide sidereal-mode defaults **and** this thread's snapshot.
/// Prefer [`set_sid_mode_tls`] for a temporary, chart-scoped selection.
pub fn set_sid_mode(mode: i32, t0: f64, ayan_t0: f64) -> bool {
    let mode = normalize_sid_mode(mode);
    let t0_b = t0.to_bits();
    let ay_b = ayan_t0.to_bits();
    DEFAULT_SID_MODE.store(mode, Ordering::Relaxed);
    DEFAULT_SID_T0_BITS.store(t0_b, Ordering::Relaxed);
    DEFAULT_SID_AYAN_BITS.store(ay_b, Ordering::Relaxed);
    DEFAULT_STATE_GEN.fetch_add(1, Ordering::Release);
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        if tls.snap.sid_mode == mode
            && tls.snap.sid_t0 == t0_b
            && tls.snap.sid_ayan_t0 == ay_b
        {
            return false;
        }
        tls.snap.sid_mode = mode;
        tls.snap.sid_t0 = t0_b;
        tls.snap.sid_ayan_t0 = ay_b;
        tls.snap.state_gen = tls.snap.state_gen.wrapping_add(1).max(1);
        true
    })
}

pub fn set_topo(lon: f64, lat: f64, elev: f64) {
    let lb = lon.to_bits();
    let ab = lat.to_bits();
    let eb = elev.to_bits();
    DEFAULT_TOPO_LON_BITS.store(lb, Ordering::Relaxed);
    DEFAULT_TOPO_LAT_BITS.store(ab, Ordering::Relaxed);
    DEFAULT_TOPO_ELEV_BITS.store(eb, Ordering::Relaxed);
    DEFAULT_TOPO_SET.store(true, Ordering::Relaxed);
    DEFAULT_STATE_GEN.fetch_add(1, Ordering::Release);
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        if tls.snap.topo_set
            && tls.snap.topo_lon_bits == lb
            && tls.snap.topo_lat_bits == ab
            && tls.snap.topo_elev_bits == eb
        {
            return;
        }
        tls.snap.topo_lon_bits = lb;
        tls.snap.topo_lat_bits = ab;
        tls.snap.topo_elev_bits = eb;
        tls.snap.topo_set = true;
        tls.snap.state_gen = tls.snap.state_gen.wrapping_add(1).max(1);
    });
}

/// Sets the geographic position for the **current thread only**, leaving the
/// process-wide default untouched. Internal eclipse/rise-set helpers use this
/// so their temporary observer does not leak into `swe_set_topo()` state.
pub fn set_topo_tls(lon: f64, lat: f64, elev: f64) {
    let lb = lon.to_bits();
    let ab = lat.to_bits();
    let eb = elev.to_bits();
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        if tls.snap.topo_set
            && tls.snap.topo_lon_bits == lb
            && tls.snap.topo_lat_bits == ab
            && tls.snap.topo_elev_bits == eb
        {
            return;
        }
        tls.snap.topo_lon_bits = lb;
        tls.snap.topo_lat_bits = ab;
        tls.snap.topo_elev_bits = eb;
        tls.snap.topo_set = true;
        tls.snap.state_gen = tls.snap.state_gen.wrapping_add(1).max(1);
    });
}

/// Restores the thread-local geographic position saved by [`save_topo_tls`].
pub fn restore_topo_tls(set: bool, lon_bits: u64, lat_bits: u64, elev_bits: u64) {
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        tls.snap.topo_lon_bits = lon_bits;
        tls.snap.topo_lat_bits = lat_bits;
        tls.snap.topo_elev_bits = elev_bits;
        tls.snap.topo_set = set;
        tls.snap.state_gen = tls.snap.state_gen.wrapping_add(1).max(1);
    });
}

/// Saves the current thread's geographic position for a scoped temporary
/// override; pass the returned tuple to [`restore_topo_tls`] on exit.
pub fn save_topo_tls() -> (bool, u64, u64, u64) {
    TLS.with(|cell| {
        let tls = cell.borrow();
        (
            tls.snap.topo_set,
            tls.snap.topo_lon_bits,
            tls.snap.topo_lat_bits,
            tls.snap.topo_elev_bits,
        )
    })
}

pub fn set_ephe_path(path: &str) {
    let changed = {
        let mut g = EPHE_PATH_LOCK.write().unwrap();
        if *g != path {
            *g = path.to_string();
            true
        } else {
            false
        }
    };
    if changed {
        // Ephemeris-path-dependent lookups (notably user `seorbel.txt` rows
        // and `swe_deltat.txt` overrides) must not reuse cached positions from
        // the previous path.  Bump both the state generation and the global
        // cache generation so every thread misses on its next lookup.
        DEFAULT_STATE_GEN.fetch_add(1, Ordering::Release);
        CLEAR_GEN.fetch_add(1, Ordering::AcqRel);
        TLS.with(|cell| {
            let mut tls = cell.borrow_mut();
            tls.snap.state_gen = tls.snap.state_gen.wrapping_add(1).max(1);
        });
    }
}

/// Returns the ephemeris path most recently passed to `swe_set_ephe_path`
/// (empty when unset), or `$SE_EPHE_PATH`.
pub fn ephe_path_string() -> String {
    let g = EPHE_PATH_LOCK.read().unwrap().clone();
    if !g.is_empty() {
        return g;
    }
    std::env::var("SE_EPHE_PATH").unwrap_or_default()
}

#[inline]
fn tid_acc_from_bits(bits: u64) -> f64 {
    let v = f64::from_bits(bits);
    if bits == 0 || v == SE_TIDAL_AUTOMATIC {
        SE_TIDAL_DE441
    } else {
        v
    }
}

#[inline]
fn delta_t_userdef_from_bits(bits: u64) -> Option<f64> {
    if bits == 0 {
        None
    } else {
        Some(f64::from_bits(bits))
    }
}

/// Sets the manual tidal acceleration; `SE_TIDAL_AUTOMATIC` restores automatic mode.
/// A manual value persists across `swe_set_ephe_path` / `swe_set_jpl_file`
/// calls until reset or [`swe_close`].
pub fn set_tid_acc(t_acc: f64) {
    let bits = if t_acc == SE_TIDAL_AUTOMATIC || t_acc.is_nan() {
        SE_TIDAL_AUTOMATIC.to_bits()
    } else {
        t_acc.to_bits()
    };
    DEFAULT_TID_ACC_BITS.store(bits, Ordering::Relaxed);
    DEFAULT_STATE_GEN.fetch_add(1, Ordering::Release);
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        if tls.snap.tid_acc_bits != bits {
            tls.snap.tid_acc_bits = bits;
            tls.snap.state_gen = tls.snap.state_gen.wrapping_add(1).max(1);
        }
    });
}

/// Effective lunar tidal acceleration (manual value or DE441 default).
#[inline]
pub fn current_tid_acc() -> f64 {
    let snap = current_state_snapshot();
    tid_acc_from_bits(snap.tid_acc_bits)
}

/// Value reported by `swe_get_tid_acc`.
#[inline]
pub fn get_tid_acc() -> f64 {
    current_tid_acc()
}

/// Sets a fixed Delta T value (returned as-is in days by the SE3 ABI);
/// `SE_DELTAT_AUTOMATIC` restores the model.
pub fn set_delta_t_userdef(t_acc: f64) {
    let bits = if t_acc == SE_DELTAT_AUTOMATIC {
        0
    } else {
        t_acc.to_bits()
    };
    DEFAULT_DELTAT_USERDEF_BITS.store(bits, Ordering::Relaxed);
    DEFAULT_STATE_GEN.fetch_add(1, Ordering::Release);
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        if tls.snap.deltat_userdef_bits != bits {
            tls.snap.deltat_userdef_bits = bits;
            tls.snap.state_gen = tls.snap.state_gen.wrapping_add(1).max(1);
        }
    });
}

/// Fixed user-defined Delta T value (in days, as accepted by the SE3 ABI), if active.
#[inline]
pub fn current_delta_t_userdef() -> Option<f64> {
    delta_t_userdef_from_bits(current_state_snapshot().deltat_userdef_bits)
}

/// Selects interpolated nutation (kept as a thread-local state flag).
pub fn set_interpolate_nut(enable: bool) {
    let v = enable as i32;
    DEFAULT_INTERPOLATE_NUT.store(v, Ordering::Relaxed);
    DEFAULT_STATE_GEN.fetch_add(1, Ordering::Release);
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        if tls.snap.interpolate_nut != enable {
            tls.snap.interpolate_nut = enable;
            tls.snap.state_gen = tls.snap.state_gen.wrapping_add(1).max(1);
        }
    });
}

/// Clears library state on `swe_close`: geographic position, sidereal mode,
/// ephemeris path, manual tidal acceleration and interpolation flag.
/// The user-defined Delta T override persists, matching Swiss Ephemeris 3.
pub fn reset_state() {
    DEFAULT_SID_MODE.store(0, Ordering::Relaxed);
    DEFAULT_SID_T0_BITS.store(0, Ordering::Relaxed);
    DEFAULT_SID_AYAN_BITS.store(0, Ordering::Relaxed);
    DEFAULT_TOPO_LON_BITS.store(0, Ordering::Relaxed);
    DEFAULT_TOPO_LAT_BITS.store(0, Ordering::Relaxed);
    DEFAULT_TOPO_ELEV_BITS.store(0, Ordering::Relaxed);
    DEFAULT_TOPO_SET.store(false, Ordering::Relaxed);
    DEFAULT_DELTAT_MODEL.store(0, Ordering::Relaxed);
    DEFAULT_PREC_MODEL.store(0, Ordering::Relaxed);
    DEFAULT_NUT_MODEL.store(0, Ordering::Relaxed);
    DEFAULT_BIAS_MODEL.store(0, Ordering::Relaxed);
    DEFAULT_SIDT_MODEL.store(0, Ordering::Relaxed);
    DEFAULT_TID_ACC_BITS.store(0, Ordering::Relaxed);
    DEFAULT_INTERPOLATE_NUT.store(0, Ordering::Relaxed);
    DEFAULT_STATE_GEN.fetch_add(1, Ordering::Release);
    *EPHE_PATH_LOCK.write().unwrap() = String::new();
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        tls.snap = default_snapshot_from_atomics();
        tls.snap.state_gen = tls.snap.state_gen.wrapping_add(1).max(1);
    });
}

/// Sets the legacy astro-model tuple for the **current thread only**, leaving the
/// process-wide defaults untouched. Used by scoped guards so a temporary model
/// selection cannot leak into another Rayon worker or later callers.
pub fn set_astro_models_tls(models: [i32; 8]) {
    let next_deltat = models[0];
    let next_prec = models[1];
    let next_nut = models[3];
    let next_bias = models[4];
    let next_sidt = models[7];
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        if tls.snap.deltat_model == next_deltat
            && tls.snap.prec_model == next_prec
            && tls.snap.nut_model == next_nut
            && tls.snap.bias_model == next_bias
            && tls.snap.sidt_model == next_sidt
        {
            return;
        }
        tls.snap.deltat_model = next_deltat;
        tls.snap.prec_model = next_prec;
        tls.snap.nut_model = next_nut;
        tls.snap.bias_model = next_bias;
        tls.snap.sidt_model = next_sidt;
        tls.snap.state_gen = tls.snap.state_gen.wrapping_add(1).max(1);
    });
}

/// Sets the sidereal mode for the **current thread only**, leaving process-wide
/// defaults untouched. Mirrors [`set_sid_mode`] otherwise.
pub fn set_sid_mode_tls(mode: i32, t0: f64, ayan_t0: f64) -> bool {
    let mode = normalize_sid_mode(mode);
    let t0_b = t0.to_bits();
    let ay_b = ayan_t0.to_bits();
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        if tls.snap.sid_mode == mode
            && tls.snap.sid_t0 == t0_b
            && tls.snap.sid_ayan_t0 == ay_b
        {
            return false;
        }
        tls.snap.sid_mode = mode;
        tls.snap.sid_t0 = t0_b;
        tls.snap.sid_ayan_t0 = ay_b;
        tls.snap.state_gen = tls.snap.state_gen.wrapping_add(1).max(1);
        true
    })
}

/// Sets the process-wide legacy astro-model defaults **and** this thread's snapshot.
/// Prefer [`set_astro_models_tls`] for a temporary, chart-scoped selection.
pub fn set_astro_models(models: [i32; 8]) {
    let next_deltat = models[0];
    let next_prec = models[1];
    let next_nut = models[3];
    let next_bias = models[4];
    let next_sidt = models[7];
    DEFAULT_DELTAT_MODEL.store(next_deltat, Ordering::Relaxed);
    DEFAULT_PREC_MODEL.store(next_prec, Ordering::Relaxed);
    DEFAULT_NUT_MODEL.store(next_nut, Ordering::Relaxed);
    DEFAULT_BIAS_MODEL.store(next_bias, Ordering::Relaxed);
    DEFAULT_SIDT_MODEL.store(next_sidt, Ordering::Relaxed);
    DEFAULT_STATE_GEN.fetch_add(1, Ordering::Release);
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        if tls.snap.deltat_model == next_deltat
            && tls.snap.prec_model == next_prec
            && tls.snap.nut_model == next_nut
            && tls.snap.bias_model == next_bias
            && tls.snap.sidt_model == next_sidt
        {
            return;
        }
        tls.snap.deltat_model = next_deltat;
        tls.snap.prec_model = next_prec;
        tls.snap.nut_model = next_nut;
        tls.snap.bias_model = next_bias;
        tls.snap.sidt_model = next_sidt;
        tls.snap.state_gen = tls.snap.state_gen.wrapping_add(1).max(1);
    });
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CachedStateSnapshot {
    pub state_gen: u64,
    pub sid_mode: i32,
    pub sid_t0: u64,
    pub sid_ayan_t0: u64,
    pub deltat_model: i32,
    pub prec_model: i32,
    pub nut_model: i32,
    pub bias_model: i32,
    pub sidt_model: i32,
    pub topo_lon_bits: u64,
    pub topo_lat_bits: u64,
    pub topo_elev_bits: u64,
    pub topo_set: bool,
    pub tid_acc_bits: u64,
    pub deltat_userdef_bits: u64,
    pub interpolate_nut: bool,
}

impl CachedStateSnapshot {
    #[inline]
    pub fn sid_t0_f64(self) -> f64 {
        f64::from_bits(self.sid_t0)
    }
    #[inline]
    pub fn sid_ayan_f64(self) -> f64 {
        f64::from_bits(self.sid_ayan_t0)
    }
    #[inline]
    pub fn topo(self) -> [f64; 3] {
        [
            f64::from_bits(self.topo_lon_bits),
            f64::from_bits(self.topo_lat_bits),
            f64::from_bits(self.topo_elev_bits),
        ]
    }
}

#[inline]
pub fn current_state_snapshot() -> CachedStateSnapshot {
    TLS.with(|cell| cell.borrow().snap)
}

#[inline]
pub fn restore_state_snapshot(prev: CachedStateSnapshot) {
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        if tls.snap != prev {
            tls.snap = prev;
            tls.snap.state_gen = tls.snap.state_gen.wrapping_add(1).max(1);
        }
    });
}

/// Computes a deterministic 64-bit configuration key over the state components that affect `eff_flag`.
#[inline]
pub fn config_key(eff_flag: u32, snap: CachedStateSnapshot) -> u64 {
    let mut h: u64 = ((snap.deltat_model as u32 as u64) << 48)
        | ((snap.prec_model as u32 as u64) << 36)
        | ((snap.nut_model as u32 as u64) << 24)
        | ((snap.bias_model as u32 as u64) << 12)
        | (snap.sidt_model as u32 as u64);
    if (eff_flag & SEFLG_SIDEREAL) != 0 {
        h ^= (snap.sid_mode as u32 as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15);
        h ^= snap.sid_t0.rotate_left(17) ^ snap.sid_ayan_t0.rotate_left(37);
    }
    if (eff_flag & SEFLG_TOPOCTR) != 0 {
        h ^= snap.topo_lon_bits.rotate_left(11)
            ^ snap.topo_lat_bits.rotate_left(29)
            ^ snap.topo_elev_bits.rotate_left(47);
    }
    h ^= snap.tid_acc_bits.rotate_left(7)
        ^ snap.deltat_userdef_bits.rotate_left(23)
        ^ ((snap.interpolate_nut as u64) << 57)
        ^ ((snap.topo_set as u64) << 58);
    h = h.wrapping_mul(0xBF58_476D_1CE4_E5B9);
    h ^ (h >> 31)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PosKey {
    pub t_bits: u64,
    /// `((ipl as u32 as u64) << 32) | (iflag as u32 as u64)`.
    pub meta_bits: u64,
    /// Kept as its own bit/field: `SE_ECL_NUT` is `-1`, so its 32-bit body id
    /// fills bit 63 and would clobber an `is_ut` flag packed into `meta_bits`.
    pub is_ut: bool,
    pub state_gen: u64,
}

impl PosKey {
    #[inline]
    pub fn new(jd: f64, is_ut: bool, ipl: i32, iflag: i32, state_gen: u64) -> Self {
        // `ipl` is masked to 31 bits so negative ids (e.g. `SE_ECL_NUT = -1`) cannot set bit 63 and
        // alias `swe_calc` (TT) with `swe_calc_ut` (UT) entries for the same Julian Day number.
        let meta_bits = ((is_ut as u64) << 63)
            | ((((ipl as u32) as u64) & 0x7FFF_FFFF) << 32)
            | ((iflag as u32) as u64);
        Self {
            t_bits: jd.to_bits(),
            meta_bits,
            is_ut,
            state_gen,
        }
    }

    #[inline]
    fn hash(self) -> usize {
        let mut h =
            self.t_bits ^ self.meta_bits.wrapping_mul(0x9E37_79B9_7F4A_7C15) ^ ((self.is_ut as u64) << 63);
        h ^= self.state_gen.wrapping_mul(0xBF58_476D_1CE4_E5B9);
        h ^= h >> 30;
        h = h.wrapping_mul(0xBF58_476D_1CE4_E5B9);
        h ^= h >> 27;
        h as usize
    }
}

#[derive(Debug, Clone, Copy)]
pub struct PosVal {
    pub xx: [f64; 6],
    pub ret_flag: i32,
}

#[repr(align(64))]
struct SharedPosSlot {
    seq: AtomicU64,
    k_t: AtomicU64,
    k_meta: AtomicU64,
    k_ut: AtomicU64,
    k_gen: AtomicU64,
    xx: [AtomicU64; 6],
    ret_flag: AtomicU64,
}

impl SharedPosSlot {
    const fn empty() -> Self {
        Self {
            seq: AtomicU64::new(0),
            k_t: AtomicU64::new(0),
            k_meta: AtomicU64::new(0),
            k_ut: AtomicU64::new(0),
            k_gen: AtomicU64::new(0),
            xx: [
                AtomicU64::new(0),
                AtomicU64::new(0),
                AtomicU64::new(0),
                AtomicU64::new(0),
                AtomicU64::new(0),
                AtomicU64::new(0),
            ],
            ret_flag: AtomicU64::new(0),
        }
    }
}

#[cfg(any(target_os = "android", target_os = "ios"))]
const SHARED_POS_SETS: usize = 4_096;
#[cfg(not(any(target_os = "android", target_os = "ios")))]
const SHARED_POS_SETS: usize = 16_384;
const SHARED_POS_WAYS: usize = 4;
const SHARED_POS_SLOTS: usize = SHARED_POS_SETS * SHARED_POS_WAYS;
#[cfg(any(target_os = "android", target_os = "ios"))]
const TLS_POS_SLOTS: usize = 2_048;
#[cfg(not(any(target_os = "android", target_os = "ios")))]
const TLS_POS_SLOTS: usize = 16_384;

struct GlobalPosTable {
    slots: Box<[SharedPosSlot]>,
    locks: [Mutex<usize>; 64],
}

static GLOBAL_POS: OnceLock<GlobalPosTable> = OnceLock::new();

fn global_pos() -> &'static GlobalPosTable {
    GLOBAL_POS.get_or_init(|| {
        let mut v = Vec::with_capacity(SHARED_POS_SLOTS);
        for _ in 0..SHARED_POS_SLOTS {
            v.push(SharedPosSlot::empty());
        }
        let locks = std::array::from_fn(|_| Mutex::new(0usize));
        GlobalPosTable {
            slots: v.into_boxed_slice(),
            locks,
        }
    })
}

struct TlsPosEntry {
    clear_gen: u64,
    key: PosKey,
    val: PosVal,
}

impl Default for TlsPosEntry {
    fn default() -> Self {
        Self {
            clear_gen: 0,
            key: PosKey {
                t_bits: 0,
                meta_bits: 0,
                is_ut: false,
                state_gen: 0,
            },
            val: PosVal {
                xx: [0.0; 6],
                ret_flag: 0,
            },
        }
    }
}

#[derive(Clone, Copy)]
struct TlsFrameEntry {
    clear_gen: u64,
    key_t: u64,
    key_models: u64,
    jd_tt: f64,
    eps_mean: f64,
    dpsi: f64,
    deps: f64,
    pb: [[f64; 3]; 3],
    nut: [[f64; 3]; 3],
}

impl Default for TlsFrameEntry {
    fn default() -> Self {
        Self {
            clear_gen: 0,
            key_t: 0,
            key_models: 0,
            jd_tt: 0.0,
            eps_mean: 0.0,
            dpsi: 0.0,
            deps: 0.0,
            pb: [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]],
            nut: [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]],
        }
    }
}

struct TlsState {
    stripe: usize,
    snap: CachedStateSnapshot,
    pos: Box<[TlsPosEntry]>,
    // 64 sets x 2 ways (MRU first): a direct-mapped table thrashed on colliding chart dates.
    frames: [TlsFrameEntry; 128],
}

thread_local! {
    static TLS: RefCell<TlsState> = RefCell::new(TlsState {
        stripe: (NEXT_STRIPE.fetch_add(1, Ordering::Relaxed) as usize) & 15,
        snap: default_snapshot_from_atomics(),
        pos: (0..TLS_POS_SLOTS).map(|_| TlsPosEntry::default()).collect::<Vec<_>>().into_boxed_slice(),
        frames: std::array::from_fn(|_| TlsFrameEntry::default()),
    });
}

/// Looks up cached position in Tier-1 TLS, then Tier-2 Shared Seqlock.
#[inline]
pub fn lookup_pos(key: PosKey) -> Option<PosVal> {
    let clr = CLEAR_GEN.load(Ordering::Relaxed);
    let h = key.hash();

    let (tls_hit, stripe) = TLS.with(|cell| {
        let tls = cell.borrow();
        let entry = &tls.pos[h & (TLS_POS_SLOTS - 1)];
        let hit = if entry.clear_gen == clr && entry.key == key {
            Some(entry.val)
        } else {
            None
        };
        (hit, tls.stripe)
    });
    if let Some(v) = tls_hit {
        POS_HIT_STRIPES[stripe].0.fetch_add(1, Ordering::Relaxed);
        return Some(v);
    }

    let tbl = global_pos();
    let set_base = (h & (SHARED_POS_SETS - 1)) * SHARED_POS_WAYS;
    for way in 0..SHARED_POS_WAYS {
        let slot = &tbl.slots[set_base + way];
        let seq1 = slot.seq.load(Ordering::Acquire);
        if seq1 != 0 && (seq1 & 1) == 0 && (seq1 >> 32) == clr {
            let kt = slot.k_t.load(Ordering::Relaxed);
            let km = slot.k_meta.load(Ordering::Relaxed);
            let ku = slot.k_ut.load(Ordering::Relaxed);
            let kg = slot.k_gen.load(Ordering::Relaxed);
            if kt == key.t_bits
                && km == key.meta_bits
                && ku == key.is_ut as u64
                && kg == key.state_gen
            {
                let mut xx = [0.0f64; 6];
                for i in 0..6 {
                    xx[i] = f64::from_bits(slot.xx[i].load(Ordering::Relaxed));
                }
                let rf = slot.ret_flag.load(Ordering::Relaxed) as i32;
                fence(Ordering::Acquire);
                let seq2 = slot.seq.load(Ordering::Acquire);
                if seq1 == seq2 {
                    let val = PosVal { xx, ret_flag: rf };
                    TLS.with(|cell| {
                        let mut tls = cell.borrow_mut();
                        tls.pos[h & (TLS_POS_SLOTS - 1)] = TlsPosEntry {
                            clear_gen: clr,
                            key,
                            val,
                        };
                    });
                    POS_HIT_STRIPES[stripe].0.fetch_add(1, Ordering::Relaxed);
                    return Some(val);
                }
            }
        }
    }

    None
}

#[inline]
pub fn record_pos_miss_and_store(key: PosKey, val: PosVal) {
    POS_MISSES.fetch_add(1, Ordering::Relaxed);
    let clr = CLEAR_GEN.load(Ordering::Relaxed);
    let h = key.hash();
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        tls.pos[h & (TLS_POS_SLOTS - 1)] = TlsPosEntry {
            clear_gen: clr,
            key,
            val,
        };
    });

    let tbl = global_pos();
    let set_idx = h & (SHARED_POS_SETS - 1);
    let set_base = set_idx * SHARED_POS_WAYS;
    let mut rr_guard = tbl.locks[set_idx & 63].lock().unwrap();
    let mut target_way: Option<usize> = None;
    for way in 0..SHARED_POS_WAYS {
        let s = &tbl.slots[set_base + way];
        let sq = s.seq.load(Ordering::Relaxed);
        if sq == 0 || (sq >> 32) != clr {
            target_way = Some(way);
            break;
        }
        if s.k_t.load(Ordering::Relaxed) == key.t_bits
            && s.k_meta.load(Ordering::Relaxed) == key.meta_bits
            && s.k_ut.load(Ordering::Relaxed) == key.is_ut as u64
            && s.k_gen.load(Ordering::Relaxed) == key.state_gen
        {
            target_way = Some(way);
            break;
        }
    }
    let chosen = target_way.unwrap_or_else(|| {
        let w = *rr_guard & (SHARED_POS_WAYS - 1);
        *rr_guard = rr_guard.wrapping_add(1);
        w
    });
    let slot = &tbl.slots[set_base + chosen];
    let cur = slot.seq.load(Ordering::Relaxed) as u32;
    let odd_lo = (cur.wrapping_add(1)) | 1;
    let even_lo = odd_lo.wrapping_add(1).max(2);
    let odd = (clr << 32) | (odd_lo as u64);
    let even = (clr << 32) | (even_lo as u64);
    slot.seq.store(odd, Ordering::Relaxed);
    fence(Ordering::AcqRel);
    slot.k_t.store(key.t_bits, Ordering::Relaxed);
    slot.k_meta.store(key.meta_bits, Ordering::Relaxed);
    slot.k_ut.store(key.is_ut as u64, Ordering::Relaxed);
    slot.k_gen.store(key.state_gen, Ordering::Relaxed);
    for i in 0..6 {
        slot.xx[i].store(val.xx[i].to_bits(), Ordering::Relaxed);
    }
    slot.ret_flag.store(val.ret_flag as u32 as u64, Ordering::Relaxed);
    slot.seq.store(even, Ordering::Release);
}

#[derive(Debug, Clone, Copy)]
pub struct CachedFrameData {
    pub jd_tt: f64,
    pub eps_mean: f64,
    pub dpsi: f64,
    pub deps: f64,
    pub pb: [[f64; 3]; 3],
    pub nut: [[f64; 3]; 3],
}

/// Evaluates or fetches cached precession/bias/nutation matrices `(eps_mean, dpsi, deps, P*B, N)`
/// for `(jd_tt, prec_model, nut_model, bias_model)`.
#[inline]
pub fn get_or_eval_frame(
    jd_tt: f64,
    prec_model: i32,
    nut_model: i32,
    bias_model: i32,
) -> CachedFrameData {
    let clr = CLEAR_GEN.load(Ordering::Relaxed);
    let kt = jd_tt.to_bits();
    let kmod = (((prec_model as u16) as u64) << 32)
        | (((nut_model as u16) as u64) << 16)
        | ((bias_model as u16) as u64);
    // Top bits of a multiplicative hash: the low mantissa bits of nearby dates mix poorly.
    let set_base = (((kt ^ kmod).wrapping_mul(0x9E37_79B9_7F4A_7C15) >> 58) as usize) * 2;

    let hit = TLS.with(|cell| {
        let tls = cell.borrow();
        tls.frames[set_base..set_base + 2]
            .iter()
            .find(|e| e.clear_gen == clr && e.key_t == kt && e.key_models == kmod)
            .map(|e| CachedFrameData {
                jd_tt: e.jd_tt,
                eps_mean: e.eps_mean,
                dpsi: e.dpsi,
                deps: e.deps,
                pb: e.pb,
                nut: e.nut,
            })
    });
    if let Some(d) = hit {
        FRAME_HITS.fetch_add(1, Ordering::Relaxed);
        return d;
    }

    FRAME_MISSES.fetch_add(1, Ordering::Relaxed);
    let eps_mean = crate::frames::mean_obliquity_rad(jd_tt, prec_model);
    let (dpsi, deps) = crate::frames::compute_nutation_rad(jd_tt, nut_model, prec_model);
    let pb = crate::frames::gcrs_to_mean_equator_matrix(jd_tt, prec_model, bias_model);
    let nut = crate::frames::nutation_matrix(eps_mean, dpsi, deps);
    let data = CachedFrameData {
        jd_tt,
        eps_mean,
        dpsi,
        deps,
        pb,
        nut,
    };
    TLS.with(|cell| {
        let mut tls = cell.borrow_mut();
        tls.frames[set_base + 1] = tls.frames[set_base];
        tls.frames[set_base] = TlsFrameEntry {
            clear_gen: clr,
            key_t: kt,
            key_models: kmod,
            jd_tt,
            eps_mean,
            dpsi,
            deps,
            pb,
            nut,
        };
    });
    data
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_cache_clear() {
    CLEAR_GEN.fetch_add(1, Ordering::AcqRel);
    for s in &POS_HIT_STRIPES {
        s.0.store(0, Ordering::Relaxed);
    }
    POS_MISSES.store(0, Ordering::Relaxed);
    FRAME_HITS.store(0, Ordering::Relaxed);
    FRAME_MISSES.store(0, Ordering::Relaxed);
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_cache_get_stats(
    out_pos_hits: *mut u64,
    out_pos_misses: *mut u64,
    out_frame_hits: *mut u64,
    out_frame_misses: *mut u64,
) {
    unsafe {
        if !out_pos_hits.is_null() {
            let mut sum = 0u64;
            for s in &POS_HIT_STRIPES {
                sum += s.0.load(Ordering::Relaxed);
            }
            *out_pos_hits = sum;
        }
        if !out_pos_misses.is_null() {
            *out_pos_misses = POS_MISSES.load(Ordering::Relaxed);
        }
        if !out_frame_hits.is_null() {
            *out_frame_hits = FRAME_HITS.load(Ordering::Relaxed);
        }
        if !out_frame_misses.is_null() {
            *out_frame_misses = FRAME_MISSES.load(Ordering::Relaxed);
        }
    }
}
