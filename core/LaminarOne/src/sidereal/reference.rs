//! Ephemeris reference conventions, TimeScale conversions, and legacy ephemeris TLS state guard.
//!
//! All legacy ephemeris model mutations (`swe_set_astro_models`, `swe_set_sid_mode`) operate on
//! thread-local `swed` state. [`ScopedStateGuard`] guarantees that any temporary precession,
//! nutation, or sidereal mode selection is restored on `Drop`, preventing cross-call contamination
//! across Rayon worker threads.

use serde::{Deserialize, Serialize};
use std::os::raw::c_char;

use crate::bindings::{
    swe_set_astro_models, swe_set_sid_mode_if_changed, SEMOD_BIAS_IAU2000, SEMOD_BIAS_IAU2006,
    SEMOD_BIAS_NONE, SEMOD_DELTAT_STEPHENSON_ETC_2016, SEMOD_NUT_IAU_1980, SEMOD_NUT_IAU_2000A,
    SEMOD_NUT_IAU_2000B, SEMOD_PREC_IAU_1976, SEMOD_PREC_IAU_2000, SEMOD_PREC_IAU_2006,
    SEMOD_PREC_LASKAR_1986, SEMOD_PREC_VONDRAK_2011, SEMOD_SIDT_LONGTERM, SE_SIDM_FAGAN_BRADLEY,
};

/// Execution backend selection for frame transformations.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum ExecutionBackend {
    /// Automatically uses validated pure-Rust 3×3 matrix transformations when independent models
    /// are selected, and delegates to cached legacy ephemeris when legacy/Vondrák parity is requested.
    #[default]
    Auto,
    /// Forces pure-Rust 3×3 rotation matrix transformations on DE441 GCRS/ICRS or Ecliptic vectors.
    NativeRustMatrix,
    /// Forces full legacy ephemeris compatibility path (guarded TLS state + `swe_calc_ut`).
    #[serde(alias = "swissEphCompat")]
    LegacyCompat,
}

/// Frame bias model between ICRS/GCRS and Mean J2000.0 Equator.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum FrameBiasModel {
    /// IAU 2006 frame bias (legacy engine 2.10.03 default).
    #[default]
    Iau2006,
    /// IAU 2000 frame bias.
    Iau2000,
    /// No frame bias (treats ICRS as aligned with Mean J2000.0).
    None,
}

impl FrameBiasModel {
    pub fn swe_code(self) -> u32 {
        match self {
            Self::Iau2006 => SEMOD_BIAS_IAU2006,
            Self::Iau2000 => SEMOD_BIAS_IAU2000,
            Self::None => SEMOD_BIAS_NONE,
        }
    }
}

/// Projection / calculation method distinguishing the five sidereal approaches in spec §2.3.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum ProjectionMethod {
    /// Approach A: calculate tropical ecliptic of date and subtract the ayanamsha longitude.
    #[default]
    TraditionalAyanamshaSubtraction,
    /// Approach B: compute ayanamsha along the ecliptic of date (`SE_SIDBIT_ECL_DATE` / consistent 3D frame).
    EclipticOfDateConsistent,
    /// Approach C: 3D rotation onto the ecliptic of a fixed reference epoch `t0` (`SE_SIDBIT_ECL_T0`).
    ReferenceEpochProjection,
    /// Approach D: stellar-anchored reference ecliptic locked to a propagated fixed star.
    FixedStarBound,
    /// Approach E: 3D projection onto the Solar-System Invariable Plane (`SE_SIDBIT_SSY_PLANE`).
    SolarSystemPlaneProjection,
}

impl ProjectionMethod {
    pub fn label(self) -> &'static str {
        match self {
            Self::TraditionalAyanamshaSubtraction => "Traditional Ayanamsha Subtraction",
            Self::EclipticOfDateConsistent => "Consistent Ecliptic of Date (3D)",
            Self::ReferenceEpochProjection => "Fixed Reference-Epoch Projection (t0)",
            Self::FixedStarBound => "Fixed-Star-Bound Ecliptic",
            Self::SolarSystemPlaneProjection => "Solar-System Plane Projection",
        }
    }
}

/// legacy ephemeris model codes passed to `swe_set_astro_models(samod, 0)` as `"D,Pl,Ps,N,B,Jh,Jha,S"`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct LegacyModelTuple {
    pub prec_long: u32,
    pub prec_short: u32,
    pub nut: u32,
    pub bias: u32,
}

impl Default for LegacyModelTuple {
    fn default() -> Self {
        Self {
            prec_long: SEMOD_PREC_VONDRAK_2011,
            prec_short: SEMOD_PREC_VONDRAK_2011,
            nut: SEMOD_NUT_IAU_2000B,
            bias: SEMOD_BIAS_IAU2006,
        }
    }
}

/// Canonical IAU 2006 / 2000A legacy ephemeris model tuple.
pub const fn legacy_tuple_iau2006_2000a() -> LegacyModelTuple {
    LegacyModelTuple {
        prec_long: SEMOD_PREC_IAU_2006,
        prec_short: SEMOD_PREC_IAU_2006,
        nut: SEMOD_NUT_IAU_2000A,
        bias: SEMOD_BIAS_IAU2006,
    }
}

/// Canonical IAU 2000 / 2000B tuple.
pub const fn legacy_tuple_iau2000() -> LegacyModelTuple {
    LegacyModelTuple {
        prec_long: SEMOD_PREC_IAU_2000,
        prec_short: SEMOD_PREC_IAU_2000,
        nut: SEMOD_NUT_IAU_2000B,
        bias: SEMOD_BIAS_IAU2000,
    }
}

/// Canonical legacy IAU 1976 / 1980 tuple.
pub const fn legacy_tuple_iau1976() -> LegacyModelTuple {
    LegacyModelTuple {
        prec_long: SEMOD_PREC_IAU_1976,
        prec_short: SEMOD_PREC_IAU_1976,
        nut: SEMOD_NUT_IAU_1980,
        bias: SEMOD_BIAS_NONE,
    }
}

/// Canonical Laskar 1986 tuple.
pub const fn legacy_tuple_laskar1986() -> LegacyModelTuple {
    LegacyModelTuple {
        prec_long: SEMOD_PREC_LASKAR_1986,
        prec_short: SEMOD_PREC_LASKAR_1986,
        nut: SEMOD_NUT_IAU_2000B,
        bias: SEMOD_BIAS_IAU2006,
    }
}

thread_local! {
    static SWED_MODELS_NON_DEFAULT: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

/// RAII guard for thread-local legacy ephemeris configuration state (`swed`).
///
/// Captures the caller's full thread-local snapshot on entry and restores it on `Drop`,
/// even across unwinding or early error returns.
pub struct ScopedStateGuard {
    prev_snap: crate::cache::CachedStateSnapshot,
    prev_non_default: bool,
}

impl ScopedStateGuard {
    /// Applies a custom `(LegacyModelTuple, sid_mode, t0, ayan_t0)` onto the current thread's `swed`
    /// and returns an RAII guard that restores the prior snapshot on drop.
    pub fn enter(models: LegacyModelTuple, sid_mode: i32, t0: f64, ayan_t0: f64) -> Self {
        let prev_snap = crate::cache::current_state_snapshot();
        let is_default = models == LegacyModelTuple::default();
        let was_dirty = SWED_MODELS_NON_DEFAULT.with(|f| f.get());
        if !is_default {
            let samod = format!(
                "{},{},{},{},{},0,0,{}\0",
                SEMOD_DELTAT_STEPHENSON_ETC_2016,
                models.prec_long,
                models.prec_short,
                models.nut,
                models.bias,
                SEMOD_SIDT_LONGTERM
            );
            unsafe {
                swe_set_astro_models(samod.as_ptr() as *mut c_char, 0);
            }
            SWED_MODELS_NON_DEFAULT.with(|f| f.set(true));
        } else if was_dirty {
            let reset = [0 as c_char; 1];
            unsafe {
                swe_set_astro_models(reset.as_ptr() as *mut c_char, 0);
            }
            SWED_MODELS_NON_DEFAULT.with(|f| f.set(false));
        }
        unsafe {
            swe_set_sid_mode_if_changed(sid_mode, t0, ayan_t0);
        }
        Self {
            prev_snap,
            prev_non_default: was_dirty,
        }
    }

    /// Applies only `LegacyModelTuple` without disturbing a custom sidereal call or sets default sid.
    pub fn with_models(models: LegacyModelTuple) -> Self {
        Self::enter(models, SE_SIDM_FAGAN_BRADLEY as i32, 0.0, 0.0)
    }

    /// Saves the current TLS state snapshot, resets defaults for the guarded scope, and restores on `Drop`.
    pub fn reset_on_drop() -> Self {
        Self::with_models(LegacyModelTuple::default())
    }
}

impl Drop for ScopedStateGuard {
    fn drop(&mut self) {
        SWED_MODELS_NON_DEFAULT.with(|f| f.set(self.prev_non_default));
        crate::cache::restore_state_snapshot(self.prev_snap);
    }
}
