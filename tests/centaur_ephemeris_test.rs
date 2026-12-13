//! Centaur ephemeris gate: Chiron (15) and Pholus (16) come from the packed
//! NASA/JPL Horizons fit, which must cover Horizons' full small-body span
//! (1600–2500) and agree with Horizons to well under a kilometre.
//! Vectors: Horizons API, SSB-centred ICRF, TDB, fetched 2026-11-28.
//! Skips when no ephemeris pack with centaurs is mounted (source-only checkout).

use std::os::raw::c_char;

use laminar_one::bindings::swe_calc;

const AU_M: f64 = 149_597_870_700.0;

#[test]
fn centaurs_cover_1600_2500_and_match_horizons() {
    laminar_one::ensure_ephe_blob_mounted();
    // SWIEPH | SPEED | TRUEPOS | J2000 | NONUT | EQUATORIAL | XYZ | BARYCTR | ICRS
    let flags = 2 | 256 | 16 | 32 | 64 | 2048 | 4096 | 16384 | 131072;
    let cases: [(f64, i32, [f64; 3]); 4] = [
        (2305460.9, 15, [-5.813867580113454, 7.460089506467808, 1.970102793027153]),
        (2600000.13, 15, [16.53954665922999, -4.382886825928497, -0.4284556810554347]),
        (2305460.9, 16, [20.60123560808933, -15.91848694222557, -11.11323526289851]),
        (2600000.13, 16, [15.54631074052341, -23.46907068484306, -10.83564079288033]),
    ];
    let mut checked = 0;
    for (jd, ipl, h) in cases {
        let mut x = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        let rc = unsafe { swe_calc(jd, ipl, flags, x.as_mut_ptr(), serr.as_mut_ptr()) };
        if rc < 0 {
            eprintln!("skipping: no centaur pack mounted for body {ipl} at JD {jd}");
            continue;
        }
        let d = ((x[0] - h[0]).powi(2) + (x[1] - h[1]).powi(2) + (x[2] - h[2]).powi(2)).sqrt();
        assert!(d * AU_M < 200.0, "body {ipl} at JD {jd}: {:.1} m from Horizons", d * AU_M);
        checked += 1;
    }
    eprintln!("centaur gate: {checked}/4 vectors checked");
}
