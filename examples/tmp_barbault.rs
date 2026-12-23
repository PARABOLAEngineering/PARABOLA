// throwaway: Barbault cyclic index + Saturn-Neptune conjunctions (not committed)
use parabola::actual_sky::compute_actual_sky_frame;

fn lons(jd: f64) -> Vec<f64> {
    let f = compute_actual_sky_frame(jd, None, None, false, Some(&[5, 6, 7, 8, 9]), None, true).expect("frame");
    f.bodies.iter().map(|b| b.lon).collect()
}
fn sep(a: f64, b: f64) -> f64 { let d = (a - b).rem_euclid(360.0); d.min(360.0 - d) }
fn index(l: &[f64]) -> f64 { let mut t = 0.0; for i in 0..5 { for j in i + 1..5 { t += sep(l[i], l[j]); } } t }
fn jd_to_year(jd: f64) -> f64 { 2000.0 + (jd - 2451545.0) / 365.25 }

fn main() {
    let (j0, j1) = (2451545.0 - 200.0 * 365.25, 2451545.0 + 100.0 * 365.25);
    let step = 10.0;
    let mut v = Vec::new();
    let mut t = j0;
    while t <= j1 { let l = lons(t); v.push((t, index(&l), l)); t += step; }
    // smoothed local minima/maxima over +-3 years
    let w = (3.0 * 365.25 / step) as usize;
    for i in w..v.len() - w {
        let win = &v[i - w..=i + w];
        if win.iter().all(|x| x.1 >= v[i].1) { println!("MIN {:.2} {:.0}", jd_to_year(v[i].0), v[i].1); }
        if win.iter().all(|x| x.1 <= v[i].1) { println!("MAX {:.2} {:.0}", jd_to_year(v[i].0), v[i].1); }
    }
    let now = 2461396.5; // 2026-12-22
    println!("NOW {:.0}", index(&lons(now)));
    // Saturn (idx1) - Neptune (idx3) conjunctions: signed diff crosses 0
    for k in 1..v.len() {
        let d0 = (v[k - 1].2[1] - v[k - 1].2[3] + 540.0).rem_euclid(360.0) - 180.0;
        let d1 = (v[k].2[1] - v[k].2[3] + 540.0).rem_euclid(360.0) - 180.0;
        if d0 < 0.0 && d1 >= 0.0 || d0 > 0.0 && d1 <= 0.0 { if (d0 - d1).abs() < 90.0 { println!("SA-NE {:.2} lon {:.2}", jd_to_year(v[k].0), v[k].2[1]); } }
    }
}
