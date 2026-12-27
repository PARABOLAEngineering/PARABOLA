#![allow(non_camel_case_types)]
#![allow(non_snake_case)]
#![allow(non_upper_case_globals)]
#![allow(dead_code)]
#![allow(suspicious_runtime_symbol_definitions)]
pub mod astrometry;
pub mod bindings;
pub mod blob;
pub mod cache;
pub mod compat;
pub mod cz_codec;
pub mod eclipse;
pub mod engine;
pub mod fnlookup;
pub mod fnmap;
pub mod frames;
pub mod geom;
pub mod heliacal;
pub mod housepos;
pub mod houses;
pub mod local_eclipse;
pub mod location;
pub(crate) mod moseph;
pub mod moshier_moon;
pub mod mpcorb;
pub mod nutation_tables;
pub mod orbit;
pub mod owen1990_tables;
pub(crate) mod saros_table;
pub mod seorbel;
pub mod sidereal;
pub mod simd_cheb;
pub mod spk;
pub mod time;
pub mod time_tables;
pub mod vondrak_tables;

pub use bindings::*;

#[derive(Debug, Clone, PartialEq)]
pub struct Ast300EntryMeta {
    pub mpc_number: u32,
    pub naif_id: u32,
    pub t_start_jd: f64,
    pub t_end_jd: f64,
    pub dseg_days: u16,
    pub orbit_class: u8,
    pub name: String,
}

/// Number of NASA/JPL NAIF asteroids loaded in `ast300_cheb.bin` inside `ephe_blob.bin`.
pub fn ast300_count() -> u32 {
    let _ = get_ephemeris_blob_info();
    unsafe { swi_ast300_count() }
}

/// Evaluates heliocentric DE405 ICRF Equatorial state `[x, y, z, vx, vy, vz]` (AU, AU/day)
/// directly from `ast300_cheb.bin` for testing/cross-validation.
pub fn ast300_eval_helio(
    tjd_tt: f64,
    mpc_number: i32,
    need_speed: bool,
) -> Result<[f64; 6], String> {
    let _ = get_ephemeris_blob_info();
    let mut xp = [0.0f64; 6];
    let mut serr = [0 as std::os::raw::c_char; 256];
    let rc = unsafe {
        swi_ast300_eval_helio(
            tjd_tt,
            mpc_number,
            if need_speed { 1 } else { 0 },
            xp.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    if rc < 0 {
        let msg = unsafe { std::ffi::CStr::from_ptr(serr.as_ptr()) }
            .to_string_lossy()
            .into_owned();
        return Err(if msg.is_empty() {
            format!("ast300 eval failed for MPC {mpc_number} (rc={rc})")
        } else {
            msg
        });
    }
    Ok(xp)
}

/// Reads metadata for the `index`-th asteroid directly from `ast300_cheb.bin`.
pub fn ast300_entry_meta(index: u32) -> Option<Ast300EntryMeta> {
    let _ = get_ephemeris_blob_info();
    let mut mpc = 0u32;
    let mut naif_id = 0u32;
    let mut t_start_jd = 0.0f64;
    let mut t_end_jd = 0.0f64;
    let mut dseg_days = 0u16;
    let mut orbit_class = 0u8;
    let mut buf = [0 as std::os::raw::c_char; 96];
    let ok = unsafe {
        swi_ast300_entry_meta(
            index,
            &mut mpc,
            &mut naif_id,
            &mut t_start_jd,
            &mut t_end_jd,
            &mut dseg_days,
            &mut orbit_class,
            buf.as_mut_ptr(),
            buf.len(),
        )
    };
    if ok == 0 {
        return None;
    }
    let name = unsafe { std::ffi::CStr::from_ptr(buf.as_ptr()) }
        .to_string_lossy()
        .into_owned();
    Some(Ast300EntryMeta {
        mpc_number: mpc,
        naif_id,
        t_start_jd,
        t_end_jd,
        dseg_days,
        orbit_class,
        name,
    })
}

/// Returns canonical asteroid name from `ast300_cheb.bin` by MPC number if present.
pub fn ast300_get_name(mpc_number: i32) -> Option<String> {
    let _ = get_ephemeris_blob_info();
    let mut buf = [0 as std::os::raw::c_char; 96];
    let ok = unsafe { swi_ast300_get_name(mpc_number, buf.as_mut_ptr(), buf.len()) };
    if ok == 0 {
        return None;
    }
    Some(
        unsafe { std::ffi::CStr::from_ptr(buf.as_ptr()) }
            .to_string_lossy()
            .into_owned(),
    )
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct EphemerisBlobInfo {
    pub loaded: bool,
    pub is_external: bool,
    pub is_cz01: bool,
    pub allow_moseph_fallback: bool,
    pub start_year: i32,
    pub end_year: i32,
    pub entry_count: u32,
    pub size_bytes: u64,
}

/// Returns active ephemeris blob metadata (range, entry count, size, builtin vs external mmap).
static EPHE_AUTO_MOUNT_ONCE: std::sync::Once = std::sync::Once::new();

fn raw_ephe_blob_info() -> EphemerisBlobInfo {
    let mut loaded = 0;
    let mut is_external = 0;
    let mut start_year = 0;
    let mut end_year = 0;
    let mut entry_count = 0u32;
    let mut size_bytes = 0u64;
    unsafe {
        swi_get_ephe_blob_info(
            &mut loaded,
            &mut is_external,
            &mut start_year,
            &mut end_year,
            &mut entry_count,
            &mut size_bytes,
        );
    }
    let (is_cz01, allow_moseph_fallback) = blob::mounted_blob()
        .map(|b| {
            let cz = b.de441_cz.as_ref();
            (
                cz.is_some() || b.sb441_cz.is_some() || b.ast300_cz.is_some(),
                cz.map(|c| c.allow_moseph_fallback()).unwrap_or(false),
            )
        })
        .unwrap_or((false, false));
    EphemerisBlobInfo {
        loaded: loaded != 0,
        is_external: is_external != 0,
        is_cz01,
        allow_moseph_fallback,
        start_year,
        end_year,
        entry_count,
        size_bytes,
    }
}

/// Ensures `ephe_blob.bin` is mounted (built-in `.incbin` or shared external mmap).
/// Safe and near-zero-cost to call repeatedly across FFI, daemon, and CLI entrypoints.
pub fn ensure_ephe_blob_mounted() {
    EPHE_AUTO_MOUNT_ONCE.call_once(|| {
        if raw_ephe_blob_info().loaded {
            return;
        }
        let _ = crate::blob::ensure_auto_mounted(None);
    });
}

pub fn get_ephemeris_blob_info() -> EphemerisBlobInfo {
    ensure_ephe_blob_mounted();
    raw_ephe_blob_info()
}

/// Validates and memory-maps an external `ephe_blob.bin` pack at runtime (zero-copy).
pub fn mount_external_ephe_blob(path: &str) -> Result<EphemerisBlobInfo, String> {
    let trimmed = path.trim();
    if trimmed.is_empty() {
        return Err("Ephemeris blob path cannot be empty".to_string());
    }
    let c_path = std::ffi::CString::new(trimmed)
        .map_err(|_| "Ephemeris blob path contains interior NUL byte".to_string())?;
    let ok = unsafe { swi_mount_external_ephe_blob(c_path.as_ptr()) };
    if ok == 0 {
        return Err(format!(
            "Failed to validate or mmap ephemeris blob at '{trimmed}'"
        ));
    }
    Ok(raw_ephe_blob_info())
}

/// Mounts an in-memory `PARABOLA-EPHE-00` pack — the WASM entry point: a page
/// fetches the ephemeris slice and hands the bytes over; there is no filesystem
/// to mmap. The pack lives for the process lifetime, like a mounted file.
pub fn mount_ephe_blob_bytes(bytes: Vec<u8>) -> Result<(), String> {
    crate::blob::mount_blob_bytes(bytes)
}

/// Clears all shared cross-thread ephemeris runtime caches (DeltaT, Frame, Position).
pub fn clear_ephemeris_cache() {
    unsafe { swe_cache_clear() };
}

/// Returns `(pos_hits, pos_misses, frame_hits, frame_misses)` across all threads.
pub fn get_ephemeris_cache_stats() -> (u64, u64, u64, u64) {
    let mut pos_hits = 0u64;
    let mut pos_misses = 0u64;
    let mut frame_hits = 0u64;
    let mut frame_misses = 0u64;
    unsafe {
        swe_cache_get_stats(
            &mut pos_hits,
            &mut pos_misses,
            &mut frame_hits,
            &mut frame_misses,
        );
    }
    (pos_hits, pos_misses, frame_hits, frame_misses)
}
