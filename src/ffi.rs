use laminar_one::engine::{
    parallel_get_chart_planets_batch, parallel_get_chart_houses_batch, init_engine,
};
use std::os::raw::c_char;
use std::ffi::{CStr, CString};

/// Wraps a JSON payload as a heap C string for return across FFI, or null on
/// serialization failure. Free the result with [`free_parabola_string`].
fn json_to_c_string<T: serde::Serialize>(value: &T) -> *mut c_char {
    match serde_json::to_string(value) {
        Ok(s) => CString::new(s).map(|c| c.into_raw()).unwrap_or(std::ptr::null_mut()),
        Err(_) => std::ptr::null_mut(),
    }
}

/// Frees a string previously returned by one of this module's `*_json`
/// functions. Must be called exactly once per returned non-null pointer, and
/// only from the same allocator (never `free()`/`calloc.free` on the Dart side).
#[unsafe(no_mangle)]
pub extern "C" fn free_parabola_string(ptr: *mut c_char) {
    if ptr.is_null() {
        return;
    }
    unsafe {
        drop(CString::from_raw(ptr));
    }
}

/// Resolves a caller-supplied body-ID list from raw FFI parameters, falling
/// back to `bodies::DEFAULT_BODY_IDS` when `ptr` is null or `n` is 0 — so
/// existing callers that don't care about body selection keep working
/// unchanged, while a caller that does (e.g. a script wanting just Sun +
/// Moon, or a custom asteroid set) can pass an arbitrary list of Swiss
/// Ephemeris IDs of any length. See [`get_body_name`] and
/// [`get_default_body_ids`] to resolve names / discover the default set
/// without hardcoding either on the caller's side.
unsafe fn resolve_body_ids(ptr: *const i32, n: usize) -> Option<Vec<i32>> {
    if ptr.is_null() || n == 0 {
        Some(crate::bodies::DEFAULT_BODY_IDS.to_vec())
    } else if n > MAX_FFI_BODIES {
        None
    } else {
        Some(unsafe { std::slice::from_raw_parts(ptr, n) }.to_vec())
    }
}

/// Most bodies one FFI call may name; more is a corrupt length, not a request.
const MAX_FFI_BODIES: usize = 1024;

/// Runs an exported function's body so a panic never unwinds across `extern "C"`;
/// returns `fallback` (the function's own error value) instead.
fn guarded<T>(fallback: T, f: impl FnOnce() -> T) -> T {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)).unwrap_or(fallback)
}

/// Display name for a legacy ephemeris body ID (e.g. 0 -> "Sun"). Falls back
/// to `"Body<id>"` for anything not in the known registry, so an
/// unrecognized-but-valid ID (e.g. a raw asteroid number) still gets a
/// usable label. Free the result with [`free_parabola_string`].
#[unsafe(no_mangle)]
pub extern "C" fn get_body_name(body_id: i32) -> *mut c_char {
    guarded(std::ptr::null_mut(), || {
        CString::new(crate::bodies::body_name(body_id)).map(|c| c.into_raw()).unwrap_or(std::ptr::null_mut())
    })
}

/// Writes the default tracked body set (legacy ephemeris IDs, in display
/// order) into `out_ids` (up to `max_len` entries) and returns how many were
/// written. This is the *only* place "which bodies does the GUI show by
/// default" is defined — callers should fetch it rather than hardcoding
/// their own copy, so the core stays the single source of truth.
#[unsafe(no_mangle)]
pub extern "C" fn get_default_body_ids(out_ids: *mut i32, max_len: usize) -> usize {
    if out_ids.is_null() {
        return 0;
    }
    let ids = crate::bodies::DEFAULT_BODY_IDS;
    let n = ids.len().min(max_len);
    let out = unsafe { std::slice::from_raw_parts_mut(out_ids, n) };
    out.copy_from_slice(&ids[..n]);
    n
}

/// Resolves a local calendar date/time at a named location (e.g.
/// "1998-05-12 05:00" in "Fairfax, VA") into a true UT Julian Day +
/// coordinates, using the location's real IANA timezone. This is the only
/// correct way to convert a birth/event's local wall-clock time to UT — do
/// not parse the date/time string as if it were already UTC, which silently
/// drops the location's UTC offset (wrong by whole hours, which for the
/// fast-moving Ascendant means wrong by entire zodiac signs).
///
/// Returns a JSON string `{"jdUt", "lat", "lon", "timezone"}`, or null if
/// the date/time is invalid or the location couldn't be geocoded. Free the
/// result with [`free_parabola_string`].
#[unsafe(no_mangle)]
pub extern "C" fn resolve_local_datetime_json(
    year: i32,
    month: u32,
    day: u32,
    hour: u32,
    minute: u32,
    second: u32,
    location_name: *const c_char,
) -> *mut c_char {
    if location_name.is_null() {
        return std::ptr::null_mut();
    }
    let c_str = unsafe { CStr::from_ptr(location_name) };
    let Ok(name_str) = c_str.to_str() else {
        return std::ptr::null_mut();
    };
    guarded(std::ptr::null_mut(), || match crate::ops::resolve_local_datetime(year, month, day, hour, minute, second, name_str) {
        Some(resolved) => json_to_c_string(&resolved),
        None => std::ptr::null_mut(),
    })
}

/// Initializes the high-performance Rust parallel engine.
/// Must be called once before making queries, passing the path to the directory containing cities500.tsv.
#[unsafe(no_mangle)]
pub extern "C" fn init_astrology_engine(data_dir: *const c_char) -> bool {
    guarded(false, || {
        laminar_one::ensure_ephe_blob_mounted();
        if data_dir.is_null() {
            return false;
        }
        let c_str = unsafe { CStr::from_ptr(data_dir) };
        match c_str.to_str() {
            Ok(dir_str) => init_engine(dir_str),
            Err(_) => false,
        }
    })
}

/// A simple FFI interface for React Native JSI or Flutter.
/// Calculates a batch of Julian Dates simultaneously using massive
/// parallelization and groups the results by body.
///
/// `body_ids`/`n_bodies`: which bodies to compute (legacy ephemeris IDs, any
/// length) — pass null/0 to fall back to [`get_default_body_ids`]'s set.
/// Output buffers must each be sized `n_jds * (n_bodies, or the default
/// count if n_bodies is 0)`; use [`get_default_body_ids`] first if you need
/// to know that count before allocating.
#[unsafe(no_mangle)]
pub extern "C" fn get_chart_planets_batch(
    jd_uts: *const f64,
    n_jds: usize,
    out_lons: *mut f64,
    out_lats: *mut f64,
    out_dists: *mut f64,
    body_ids: *const i32,
    n_bodies: usize,
) -> usize {
    if jd_uts.is_null() || out_lons.is_null() || out_lats.is_null() || out_dists.is_null() || n_jds == 0 {
        return 0;
    }

    guarded(0, || {
        let Some(bodies) = (unsafe { resolve_body_ids(body_ids, n_bodies) }) else { return 0 };
        let Some(total) = n_jds.checked_mul(bodies.len()) else { return 0 };
        if total.checked_mul(std::mem::size_of::<f64>()).is_none_or(|b| b > isize::MAX as usize) {
            return 0;
        }
        let jds = unsafe { std::slice::from_raw_parts(jd_uts, n_jds) };
        let lons = unsafe { std::slice::from_raw_parts_mut(out_lons, total) };
        let lats = unsafe { std::slice::from_raw_parts_mut(out_lats, total) };
        let dists = unsafe { std::slice::from_raw_parts_mut(out_dists, total) };
        parallel_get_chart_planets_batch(jds, &bodies, lons, lats, dists)
    })
}

/// A simple FFI interface to calculate house cusps for a batch of Julian Dates using massive parallelization.
#[unsafe(no_mangle)]
pub extern "C" fn get_chart_houses_batch(
    jd_uts: *const f64,
    geolats: *const f64,
    geolons: *const f64,
    hsys: i32,
    n_jds: usize,
    out_cusps: *mut f64,
    out_ascmc: *mut f64,
) -> usize {
    if jd_uts.is_null() || geolats.is_null() || geolons.is_null() || out_cusps.is_null() || out_ascmc.is_null() || n_jds == 0 {
        return 0;
    }

    if n_jds.checked_mul(13 * std::mem::size_of::<f64>()).is_none_or(|b| b > isize::MAX as usize) {
        return 0;
    }
    guarded(0, || {
        let jds = unsafe { std::slice::from_raw_parts(jd_uts, n_jds) };
        let lats = unsafe { std::slice::from_raw_parts(geolats, n_jds) };
        let lons = unsafe { std::slice::from_raw_parts(geolons, n_jds) };
        let cusps = unsafe { std::slice::from_raw_parts_mut(out_cusps, n_jds * 13) };
        let ascmc = unsafe { std::slice::from_raw_parts_mut(out_ascmc, n_jds * 10) };
        parallel_get_chart_houses_batch(jds, lats, lons, hsys, cusps, ascmc)
    })
}

/// Looks up a city by name in the in-memory database and returns its coordinates.
/// Returns 1 on success, 0 on failure.
#[unsafe(no_mangle)]
pub extern "C" fn get_city_coordinates(
    city_name: *const c_char,
    out_lat: *mut f64,
    out_lon: *mut f64,
) -> i32 {
    if city_name.is_null() || out_lat.is_null() || out_lon.is_null() {
        return 0;
    }

    guarded(0, || {
        let c_str = unsafe { CStr::from_ptr(city_name) };
        if let Ok(name_str) = c_str.to_str() {
            if let Some((lat, lon)) = crate::ops::lookup_city(name_str) {
                unsafe {
                    *out_lat = lat;
                    *out_lon = lon;
                }
                return 1;
            }
        }
        0
    })
}

/// Search for the next (or previous) time `planet_id` reaches `target_lon` within
/// the window `[jd_start, jd_end]`.
///
/// - `forward`: if non-zero, find the first future crossing; if zero, find the most-recent past crossing.
/// - `out_jd`: written with the resolved Julian Date on success.
///
/// Returns true on success, false if no crossing was found.
#[unsafe(no_mangle)]
pub extern "C" fn find_planet_ingress(
    jd_start: f64,
    jd_end: f64,
    planet_id: i32,
    target_lon: f64,
    forward: i32,
    out_jd: *mut f64,
) -> bool {
    if out_jd.is_null() {
        return false;
    }
    guarded(false, || match crate::ops::find_planet_ingress(jd_start, jd_end, planet_id, target_lon, forward != 0) {
        Some(jd) => {
            unsafe { *out_jd = jd; }
            true
        }
        None => false,
    })
}

/// Computes Zodiacal Releasing L1 (major) and L2 (sub) periods from the Lot
/// of Fortune or Lot of Spirit of the chart at `jd_ut`/`geolat`/`geolon`.
///
/// - `hsys`: house system code, e.g. `'P'` (Placidus) as an ASCII byte.
/// - `span_years`: how many symbolic (360-day) years of L1 periods to generate;
///   clamped to [1, 150] to bound the size of the L2 subperiod list.
/// - `use_spirit`: 0 = Lot of Fortune (classical default), non-zero = Lot of Spirit.
/// - `body_ids`/`n_bodies`: bodies available for Lot formulas (any Hermetic
///   Lot needing a body outside this set just won't resolve); pass null/0
///   for the default set. Must include the Sun (SE ID 0) — ZR needs it to
///   determine day/night sect.
///
/// Returns a JSON string `{"l1": [...], "l2": [...]}` (see `zr::ZRPeriod`),
/// or null if houses/the Ascendant/the Sun couldn't be resolved (e.g. bad
/// hsys, or body_ids omits the Sun). Free the result with
/// [`free_parabola_string`].
#[unsafe(no_mangle)]
pub extern "C" fn get_zr_periods_json(
    jd_ut: f64,
    geolat: f64,
    geolon: f64,
    hsys: i32,
    span_years: f64,
    use_spirit: i32,
    body_ids: *const i32,
    n_bodies: usize,
) -> *mut c_char {
    guarded(std::ptr::null_mut(), || {
        let Some(bodies) = (unsafe { resolve_body_ids(body_ids, n_bodies) }) else { return std::ptr::null_mut() };
        match crate::ops::zr_periods_for_chart(jd_ut, geolat, geolon, hsys, span_years, use_spirit != 0, &bodies) {
            Some((l1, l2)) => json_to_c_string(&serde_json::json!({ "l1": l1, "l2": l2 })),
            None => std::ptr::null_mut(),
        }
    })
}

/// Computes the level-`level` subperiods of a *single* ZR period — the
/// on-demand drill-down for levels beyond L2 (`get_zr_periods_json` already
/// returns L1+L2 in full). Pass the parent period's own `startJd`/`endJd`/
/// `sign` (as found in its JSON) straight back in; `level` is the subperiod
/// level to compute (parent's own level + 1), and must be in 2..=8.
///
/// Returns a JSON array of `ZRPeriod` (same shape as `get_zr_periods_json`'s
/// `l1`/`l2`), or null for an out-of-range level or unrecognized sign name.
/// Free the result with [`free_parabola_string`].
#[unsafe(no_mangle)]
pub extern "C" fn get_zr_subperiods_json(
    parent_start_jd: f64,
    parent_end_jd: f64,
    parent_sign: *const c_char,
    level: i32,
) -> *mut c_char {
    if parent_sign.is_null() || !(2..=8).contains(&level) {
        return std::ptr::null_mut();
    }
    let c_str = unsafe { CStr::from_ptr(parent_sign) };
    let Ok(sign_str) = c_str.to_str() else {
        return std::ptr::null_mut();
    };
    guarded(std::ptr::null_mut(), || {
        match crate::ops::zr_subperiods_for_period(parent_start_jd, parent_end_jd, sign_str, level as u8) {
            Some(periods) => json_to_c_string(&periods),
            None => std::ptr::null_mut(),
        }
    })
}

/// Computes astrocartography crossings for the chart at `jd_ut`: for each of
/// `body_ids` (legacy ephemeris IDs, any length; null/0 for the default set)
/// × 4 angles (MC/IC/ASC/DSC), the single closest city (by angular orb)
/// within `max_orb_deg` (falls back to 5.0 if <= 0).
///
/// Astrocartography lines depend only on the birth moment, not birth location.
///
/// Returns a JSON array of
/// `{planet, angle, city, admin1, country, orbDeg, distanceKm, population}`
/// (a planet/angle combo is omitted if nothing was found within the orb).
/// Free the result with [`free_parabola_string`].
#[unsafe(no_mangle)]
pub extern "C" fn get_acg_lines_json(
    jd_ut: f64,
    max_orb_deg: f64,
    body_ids: *const i32,
    n_bodies: usize,
) -> *mut c_char {
    guarded(std::ptr::null_mut(), || {
        let Some(bodies) = (unsafe { resolve_body_ids(body_ids, n_bodies) }) else { return std::ptr::null_mut() };
        json_to_c_string(&crate::ops::acg_lines_for_chart(jd_ut, max_orb_deg, &bodies))
    })
}

/// Scans for New/Full Moons and eclipses in `[jd_center - days_before, jd_center + days_after]`
/// (each clamped to at most 400 days). Location-independent (geocentric).
///
/// Returns a JSON array of
/// `{jd, kind, eclipticLongitude, sign, isEclipse, nodeOrb}`, where `kind` is
/// one of `"New"`, `"Full"`, `"SolarEclipse"`, `"LunarEclipse"` and `sign` is
/// 0..11 (Aries..Pisces). Free the result with [`free_parabola_string`].
#[unsafe(no_mangle)]
pub extern "C" fn get_lunations_json(
    jd_center: f64,
    days_before: f64,
    days_after: f64,
) -> *mut c_char {
    guarded(std::ptr::null_mut(), || json_to_c_string(&crate::ops::lunations_in_range(jd_center, days_before, days_after)))
}

/// Dispatches any single-string intent or JSON `Command` through the in-process
/// intent bus (recording into the runtime flight recorder) and returns a
/// serialized `CommandResult` JSON string. Free the result with
/// [`free_parabola_string`].
#[unsafe(no_mangle)]
pub extern "C" fn dispatch_intent_json(intent_json: *const c_char) -> *mut c_char {
    laminar_one::ensure_ephe_blob_mounted();
    if intent_json.is_null() {
        return json_to_c_string(&crate::intent::CommandResult::Error {
            reason: "Null intent pointer".to_string(),
        });
    }
    let panicked_res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let c_str = unsafe { CStr::from_ptr(intent_json) };
        let Ok(expr) = c_str.to_str() else {
            return crate::intent::CommandResult::Error {
                reason: "Invalid UTF-8 in intent string".to_string(),
            };
        };
        match crate::intent::parse_intent_string(expr) {
            Ok(cmd) => crate::intent::dispatch_intent_traced(&cmd),
            Err(reason) => crate::intent::CommandResult::Error { reason },
        }
    }));
    let result = match panicked_res {
        Ok(r) => r,
        Err(payload) => {
            let msg = payload
                .downcast_ref::<&str>()
                .copied()
                .or_else(|| payload.downcast_ref::<String>().map(String::as_str))
                .unwrap_or("unknown internal panic");
            crate::intent::CommandResult::Error {
                reason: format!("Internal engine error: {msg}"),
            }
        }
    };
    json_to_c_string(&result)
}

/// JNI entry for Kotlin code that runs without Flutter (the chart-wheel home-screen widget):
/// `ChartWheelNative.dispatch(ByteArray): ByteArray?` — UTF-8 intent JSON in, `CommandResult`
/// JSON out, through the same path as [`dispatch_intent_json`]. Byte arrays rather than
/// `jstring` because JNI strings are Modified UTF-8. Hand-indexed JNI function table (indices
/// from `jni.h`), so no `jni` crate is needed.
#[cfg(target_os = "android")]
const MAX_JNI_REQUEST: i32 = 32 << 20;

#[cfg(target_os = "android")]
#[unsafe(no_mangle)]
pub extern "system" fn Java_science_deptoftheunseen_parabola_ChartWheelNative_dispatch(
    env: *mut *const *const std::ffi::c_void,
    _class: *mut std::ffi::c_void,
    request: *mut std::ffi::c_void,
) -> *mut std::ffi::c_void {
    type GetLen = unsafe extern "system" fn(*mut *const *const std::ffi::c_void, *mut std::ffi::c_void) -> i32;
    type NewBytes = unsafe extern "system" fn(*mut *const *const std::ffi::c_void, i32) -> *mut std::ffi::c_void;
    type Region =
        unsafe extern "system" fn(*mut *const *const std::ffi::c_void, *mut std::ffi::c_void, i32, i32, *mut i8);
    if env.is_null() || request.is_null() {
        return std::ptr::null_mut();
    }
    unsafe {
        let table = *env;
        let f = |i: usize| *table.add(i);
        let get_len: GetLen = std::mem::transmute(f(171));
        let new_bytes: NewBytes = std::mem::transmute(f(176));
        let get_region: Region = std::mem::transmute(f(200));
        let set_region: Region = std::mem::transmute(f(208));

        let n = get_len(env, request).max(0);
        if n > MAX_JNI_REQUEST {
            return std::ptr::null_mut();
        }
        let mut buf = vec![0i8; n as usize];
        get_region(env, request, 0, n, buf.as_mut_ptr());
        let bytes: Vec<u8> = buf.into_iter().map(|b| b as u8).filter(|&b| b != 0).collect();
        let Ok(req) = CString::new(bytes) else { return std::ptr::null_mut() };
        let out = dispatch_intent_json(req.as_ptr());
        if out.is_null() {
            return std::ptr::null_mut();
        }
        let mut res: Vec<i8> = CStr::from_ptr(out).to_bytes().iter().map(|&b| b as i8).collect();
        free_parabola_string(out);
        let arr = new_bytes(env, res.len() as i32);
        if !arr.is_null() {
            set_region(env, arr, 0, res.len() as i32, res.as_mut_ptr());
        }
        arr
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn oversized_or_overflowing_calls_are_refused() {
        let mut x = 0.0f64;
        let p = &mut x as *mut f64;
        let ids = [0i32];
        // n_jds * bodies overflows usize: refused, not wrapped.
        assert_eq!(get_chart_planets_batch(p, usize::MAX / 2, p, p, p, ids.as_ptr(), 1), 0);
        assert_eq!(get_chart_planets_batch(p, 1, p, p, p, ids.as_ptr(), MAX_FFI_BODIES + 1), 0);
        assert_eq!(get_chart_houses_batch(p, p, p, b'P' as i32, usize::MAX / 2, p, p), 0);
        let sign = CString::new("Aries").unwrap();
        assert!(get_zr_subperiods_json(0.0, 1.0, sign.as_ptr(), 9).is_null());
        assert!(get_zr_subperiods_json(0.0, 1.0, sign.as_ptr(), 1).is_null());
        assert_eq!(guarded(7, || panic!("boom")), 7);
    }
}
