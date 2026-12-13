//! Independent reference-corpus gate: our DE441 core vs NASA/JPL Horizons.
//!
//! `parity_bench/horizons_truth.tsv` is fetched live from the Horizons API
//! (`fetch_horizons_truth.py`) for 15 bodies × 12 epochs (1850–2050) in both TT
//! and UT. Every row carries apparent geocentric RA/Dec, ICRF RA/Dec, distance,
//! range-rate and observer ecliptic lon/lat.
//!
//! This test closes the "compare only against the legacy engine" loop: if the
//! clean-room core and the legacy engine were both wrong in the same way, the
//! legacy parity suites would still pass — these vectors would not.
//!
//! TT rows exercise the ephemeris + frame stack (swe_calc). UT rows exercise
//! swe_calc_ut, i.e. the ΔT model on top of the same stack.
//!
//! Skipped (not failed) when no ephemeris blob is mounted, so `cargo test`
//! stays green on a source-only checkout; CI packs the DE441 blob first.

use std::ffi::CStr;
use std::fs;
use std::os::raw::c_char;
use std::sync::Mutex;

use laminar_one::bindings::{swe_calc, swe_calc_ut, SEFLG_EQUATORIAL, SEFLG_SPEED, SEFLG_SWIEPH};

/// Serializes this test with the other ephemeris tests that touch the shared
/// global cache.
static TEST_SERIAL_LOCK: Mutex<()> = Mutex::new(());

fn ang_diff(a: f64, b: f64) -> f64 {
    let mut d = (a - b).rem_euclid(360.0);
    if d > 180.0 {
        d -= 360.0;
    }
    d.abs() * 3600.0
}

fn calc(jd: f64, body: i32, ut: bool, equatorial: bool) -> Result<[f64; 6], String> {
    let mut xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let mut flags = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    if equatorial {
        flags |= SEFLG_EQUATORIAL as i32;
    }
    let ret = unsafe {
        if ut {
            swe_calc_ut(jd, body, flags, xx.as_mut_ptr(), serr.as_mut_ptr())
        } else {
            swe_calc(jd, body, flags, xx.as_mut_ptr(), serr.as_mut_ptr())
        }
    };
    if ret < 0 {
        let msg = unsafe { CStr::from_ptr(serr.as_ptr()) }
            .to_string_lossy()
            .into_owned();
        return Err(msg);
    }
    Ok(xx)
}

struct Worst {
    lon: f64,
    lon_row: String,
    lat: f64,
    lat_row: String,
    ra: f64,
    ra_row: String,
    dec: f64,
    dec_row: String,
    dist: f64,
    dist_row: String,
}

impl Worst {
    fn new() -> Self {
        Self {
            lon: 0.0,
            lon_row: String::new(),
            lat: 0.0,
            lat_row: String::new(),
            ra: 0.0,
            ra_row: String::new(),
            dec: 0.0,
            dec_row: String::new(),
            dist: 0.0,
            dist_row: String::new(),
        }
    }
}

/// Returns `(checked, skipped, worst)` for one half of the corpus.
fn run_corpus(text: &str, time_type: &str) -> (usize, usize, Worst) {
    let ut = time_type == "UT";
    let mut worst = Worst::new();
    let mut checked = 0usize;
    let mut skipped = 0usize;

    for line in text.lines() {
        let f: Vec<&str> = line.split('\t').collect();
        if f.len() < 12 || f[0] != time_type {
            continue;
        }
        let (Ok(body), Ok(jd)) = (f[1].parse::<i32>(), f[3].parse::<f64>()) else {
            continue;
        };
        let (Ok(truth_lon), Ok(truth_lat), Ok(truth_dist)) = (
            f[10].parse::<f64>(),
            f[11].parse::<f64>(),
            f[8].parse::<f64>(),
        ) else {
            continue;
        };

        let xx = match calc(jd, body, ut, false) {
            Ok(xx) => xx,
            Err(msg) => {
                skipped += 1;
                eprintln!("horizons_reference: skip {time_type} body {body} jd {jd}: {msg}");
                continue;
            }
        };
        checked += 1;

        let label = format!("body={} jd={jd}", f[2]);
        let dlon = ang_diff(xx[0], truth_lon);
        if dlon > worst.lon {
            worst.lon = dlon;
            worst.lon_row = label.clone();
        }
        let dlat = (xx[1] - truth_lat).abs() * 3600.0;
        if dlat > worst.lat {
            worst.lat = dlat;
            worst.lat_row = label.clone();
        }
        // Apparent equatorial coordinates exercise the obliquity/nutation
        // reduction path independently of the ecliptic output above.
        if let (Ok(truth_ra), Ok(truth_dec)) = (f[6].parse::<f64>(), f[7].parse::<f64>()) {
            if let Ok(eq) = calc(jd, body, ut, true) {
                let dra = ang_diff(eq[0], truth_ra);
                if dra > worst.ra {
                    worst.ra = dra;
                    worst.ra_row = label.clone();
                }
                let ddec = (eq[1] - truth_dec).abs() * 3600.0;
                if ddec > worst.dec {
                    worst.dec = ddec;
                    worst.dec_row = label.clone();
                }
            }
        }
        // Horizons' commands for Jupiter..Pluto are their *barycentres*, while
        // swe_calc returns the planet centre; the moon-system offset is a few
        // thousand km, so distance is only compared for Sun..Mars.
        if body <= 4 {
            let ddist = (xx[2] - truth_dist).abs();
            if ddist > worst.dist {
                worst.dist = ddist;
                worst.dist_row = label;
            }
        }
    }

    (checked, skipped, worst)
}

#[test]
fn horizons_reference_vectors_agree() {
    let _guard = TEST_SERIAL_LOCK
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());

    laminar_one::ensure_ephe_blob_mounted();
    if !laminar_one::get_ephemeris_blob_info().loaded {
        eprintln!("horizons_reference: no ephemeris blob mounted, skipping");
        return;
    }

    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/parity_bench/horizons_truth.tsv"
    );
    let text = match fs::read_to_string(path) {
        Ok(t) => t,
        Err(e) => {
            eprintln!("horizons_reference: cannot read {path}: {e}; skipping");
            return;
        }
    };

    // TT: pure ephemeris + apparent-place reductions. Measured worst on this
    // corpus is 0.43" lon / 0.07" lat / 3.4e-11 AU, so these bounds leave an
    // order of magnitude of headroom without hiding a real regression.
    let (tt_checked, tt_skipped, tt) = run_corpus(&text, "TT");
    assert!(
        tt_checked >= 170,
        "horizons_reference: only {tt_checked} TT rows usable ({tt_skipped} skipped)"
    );
    assert!(
        tt.lon < 1.0,
        "ecliptic longitude deviates {:.2}\" from Horizons at {}",
        tt.lon,
        tt.lon_row
    );
    assert!(
        tt.lat < 0.5,
        "ecliptic latitude deviates {:.2}\" from Horizons at {}",
        tt.lat,
        tt.lat_row
    );
    assert!(
        tt.ra < 1.0,
        "apparent RA deviates {:.2}\" from Horizons at {}",
        tt.ra,
        tt.ra_row
    );
    assert!(
        tt.dec < 0.5,
        "apparent Dec deviates {:.2}\" from Horizons at {}",
        tt.dec,
        tt.dec_row
    );
    assert!(
        tt.dist < 1e-9,
        "distance deviates {:.2e} AU from Horizons at {}",
        tt.dist,
        tt.dist_row
    );
    eprintln!(
        "horizons_reference[TT]: {tt_checked} vectors, {tt_skipped} skipped; \
         worst dlon={:.2}\" ({}), dlat={:.2}\" ({}), dright={:.2}\"/{:.2}\" ({}), ddist={:.2e} AU ({})",
        tt.lon, tt.lon_row, tt.lat, tt.lat_row, tt.ra, tt.dec, tt.ra_row, tt.dist, tt.dist_row
    );

    // UT: the same corpus through swe_calc_ut, so a ΔT regression shows up as
    // an angular offset that the TT half would not reveal.
    let (ut_checked, ut_skipped, ut) = run_corpus(&text, "UT");
    assert!(
        ut_checked >= 170,
        "horizons_reference: only {ut_checked} UT rows usable ({ut_skipped} skipped)"
    );
    assert!(
        ut.lon < 10.0,
        "UT ecliptic longitude deviates {:.2}\" from Horizons at {}",
        ut.lon,
        ut.lon_row
    );
    assert!(
        ut.lat < 10.0,
        "UT ecliptic latitude deviates {:.2}\" from Horizons at {}",
        ut.lat,
        ut.lat_row
    );
    assert!(
        ut.ra < 10.0,
        "UT apparent RA deviates {:.2}\" from Horizons at {}",
        ut.ra,
        ut.ra_row
    );
    assert!(
        ut.dec < 5.0,
        "UT apparent Dec deviates {:.2}\" from Horizons at {}",
        ut.dec,
        ut.dec_row
    );
    eprintln!(
        "horizons_reference[UT]: {ut_checked} vectors, {ut_skipped} skipped; \
         worst dlon={:.2}\" ({}), dlat={:.2}\" ({}), dright={:.2}\"/{:.2}\" ({})",
        ut.lon, ut.lon_row, ut.lat, ut.lat_row, ut.ra, ut.dec, ut.ra_row
    );
}
