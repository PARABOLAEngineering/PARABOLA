//! Ingress tables for the free sky tools: for each body, the UT Julian dates at which it changes
//! tropical sign, Lahiri sidereal sign, or IAU constellation. Output is JSON on stdout.
//! usage: cargo run --release --example sky_ingresses -- <jd_start> <jd_end> [body_id]
use laminar_one::astrometry::swe_set_sid_mode;
use laminar_one::compat::swe_get_ayanamsa_ut;
use parabola::actual_sky::compute_actual_sky_frame;

const BODIES: [(i32, &str, f64); 10] = [
    (0, "Sun", 0.5), (1, "Moon", 0.1), (2, "Mercury", 0.5), (3, "Venus", 0.5), (4, "Mars", 0.5),
    (5, "Jupiter", 1.0), (6, "Saturn", 1.0), (7, "Uranus", 1.0), (8, "Neptune", 1.0), (9, "Pluto", 1.0),
];

/// (tropical sign, sidereal sign, constellation abbr) at a UT Julian date.
fn state(id: i32, jd: f64) -> (i64, i64, String) {
    let f = compute_actual_sky_frame(jd, None, None, false, Some(&[id]), None, true).expect("frame");
    let b = &f.bodies[0];
    unsafe { swe_set_sid_mode(1, 0.0, 0.0) }; // SE_SIDM_LAHIRI; the frame call resets engine state
    let aya = swe_get_ayanamsa_ut(jd);
    ((b.lon / 30.0).floor() as i64, ((b.lon - aya).rem_euclid(360.0) / 30.0).floor() as i64, b.constellation.abbr.clone())
}

fn main() {
    let a: Vec<f64> = std::env::args().skip(1).map(|s| s.parse().unwrap()).collect();
    let only = a.get(2).map(|x| *x as i32);
    let (j0, j1) = (a[0], a[1]);
    let mut out = String::from("{\"bodies\":{");
    for (n, (id, name, step)) in BODIES.iter().filter(|b| only.is_none_or(|o| o == b.0)).enumerate() {
        let (mut t_ing, mut s_ing, mut c_ing): (Vec<String>, Vec<String>, Vec<String>) = Default::default();
        let mut prev = state(*id, j0);
        out += &format!("{}\"{}\":{{\"start\":[{},{},\"{}\"],", if n > 0 { "," } else { "" }, name, prev.0, prev.1, prev.2);
        let mut t = j0;
        while t < j1 {
            let nt = (t + step).min(j1);
            let cur = state(*id, nt);
            if cur != prev {
                // bisect to ~1 second: which of the three changed is decided at the bisected instant
                let (mut lo, mut hi) = (t, nt);
                for _ in 0..24 { let m = 0.5 * (lo + hi); if state(*id, m) == prev { lo = m } else { hi = m } }
                // two changes inside one step (rare): handle by recursing on the same step from `hi`
                let at = state(*id, hi);
                if at.0 != prev.0 { t_ing.push(format!("[{:.5},{}]", hi, at.0)); }
                if at.1 != prev.1 { s_ing.push(format!("[{:.5},{}]", hi, at.1)); }
                if at.2 != prev.2 { c_ing.push(format!("[{:.5},\"{}\"]", hi, at.2)); }
                prev = at;
                t = hi;
                continue;
            }
            t = nt;
        }
        out += &format!("\"tropical\":[{}],\"sidereal\":[{}],\"constellation\":[{}]}}", t_ing.join(","), s_ing.join(","), c_ing.join(","));
    }
    out += "}}";
    println!("{out}");
}
