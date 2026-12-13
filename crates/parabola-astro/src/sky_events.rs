//! Sky events over a date range — retrograde stations, sign ingresses, new and full
//! Moons — for overlaying on anything dated (price history, a journal, a timeline).

use laminar_one::bindings::{
    SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PLUTO, SE_SATURN, SE_SUN, SE_URANUS,
    SE_VENUS, SEFLG_SPEED, SEFLG_SWIEPH, swe_calc_ut,
};
use serde::{Deserialize, Serialize};

use crate::zodiac::SIGN_NAMES;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SkyEvent {
    pub jd_ut: f64,
    /// "station" | "ingress" | "lunation"
    pub kind: String,
    pub body: String,
    pub label: String,
}

const BODIES: [(u32, &str); 10] = [
    (SE_SUN, "Sun"), (SE_MOON, "Moon"), (SE_MERCURY, "Mercury"), (SE_VENUS, "Venus"),
    (SE_MARS, "Mars"), (SE_JUPITER, "Jupiter"), (SE_SATURN, "Saturn"), (SE_URANUS, "Uranus"),
    (SE_NEPTUNE, "Neptune"), (SE_PLUTO, "Pluto"),
];
/// Longest range scanned in one call (daily samples).
pub const MAX_SPAN_DAYS: f64 = 100.0 * 365.25;

fn lon_speed(jd: f64, ipl: u32) -> Option<(f64, f64)> {
    let mut xx = [0.0f64; 6];
    let mut serr = [0 as std::os::raw::c_char; 256];
    let rc = unsafe {
        swe_calc_ut(jd, ipl as i32, (SEFLG_SWIEPH | SEFLG_SPEED) as i32, xx.as_mut_ptr(), serr.as_mut_ptr())
    };
    (rc >= 0).then_some((xx[0], xx[3]))
}

/// Events between two dates, sampled daily and placed by linear interpolation (good
/// to a few hours, which is the resolution of a daily chart). `kinds` empty = all;
/// the Moon's ingresses are left out (twice a week) unless `kinds` has "moon_ingress".
pub fn scan_sky_events(jd_start: f64, jd_end: f64, kinds: &[String]) -> Result<Vec<SkyEvent>, String> {
    if !(jd_end > jd_start) || jd_end - jd_start > MAX_SPAN_DAYS {
        return Err(format!("Sky events cover up to {} years per request", MAX_SPAN_DAYS / 365.25));
    }
    let want = |k: &str| kinds.is_empty() || kinds.iter().any(|x| x == k);
    let mut out = Vec::new();
    let days = (jd_end - jd_start).ceil() as usize;
    let mut prev: Vec<Option<(f64, f64)>> = BODIES.iter().map(|&(b, _)| lon_speed(jd_start, b)).collect();
    for d in 1..=days {
        let jd = (jd_start + d as f64).min(jd_end);
        let cur: Vec<Option<(f64, f64)>> = BODIES.iter().map(|&(b, _)| lon_speed(jd, b)).collect();
        for (i, &(_, name)) in BODIES.iter().enumerate() {
            let (Some((l0, v0)), Some((l1, v1))) = (prev[i], cur[i]) else { continue };
            // Stations: the speed changes sign (not the Sun or Moon).
            if i >= 2 && want("station") && v0.signum() != v1.signum() {
                let t = jd - 1.0 + v0 / (v0 - v1);
                let dir = if v1 < 0.0 { "retrograde" } else { "direct" };
                out.push(SkyEvent {
                    jd_ut: t,
                    kind: "station".into(),
                    body: name.into(),
                    label: format!("{name} stations {dir} at {:.0}° {}", l1.rem_euclid(30.0), SIGN_NAMES[(l1 / 30.0) as usize % 12]),
                });
            }
            // Ingresses: the sign changes (either direction).
            let (s0, s1) = ((l0 / 30.0).floor() as i32, (l1 / 30.0).floor() as i32);
            let moon = i == 1;
            if s0 != s1 && ((!moon && want("ingress")) || (moon && kinds.iter().any(|k| k == "moon_ingress"))) {
                let mut dl = l1 - l0;
                if dl > 180.0 { dl -= 360.0 } else if dl < -180.0 { dl += 360.0 }
                let boundary = if dl >= 0.0 { s1.rem_euclid(12) as f64 * 30.0 } else { s0.rem_euclid(12) as f64 * 30.0 };
                let mut db = boundary - l0;
                if db > 180.0 { db -= 360.0 } else if db < -180.0 { db += 360.0 }
                let t = jd - 1.0 + if dl.abs() > 1e-9 { (db / dl).clamp(0.0, 1.0) } else { 0.5 };
                let rx = if dl < 0.0 { " (retrograde)" } else { "" };
                out.push(SkyEvent {
                    jd_ut: t,
                    kind: "ingress".into(),
                    body: name.into(),
                    label: format!("{name} enters {}{rx}", SIGN_NAMES[s1.rem_euclid(12) as usize]),
                });
            }
        }
        // New and full Moons: the Moon–Sun elongation passes 0° or 180°.
        if want("lunation") {
            if let (Some((s0, _)), Some((m0, _)), Some((s1, _)), Some((m1, _))) = (prev[0], prev[1], cur[0], cur[1]) {
                let e0 = (m0 - s0).rem_euclid(360.0);
                let mut e1 = (m1 - s1).rem_euclid(360.0);
                if e1 < e0 {
                    e1 += 360.0;
                }
                for (target, what) in [(180.0, "Full Moon"), (360.0, "New Moon")] {
                    if e0 < target && e1 >= target {
                        let t = jd - 1.0 + (target - e0) / (e1 - e0);
                        let (sl, _) = lon_speed(t, SE_MOON).unwrap_or((m1, 0.0));
                        out.push(SkyEvent {
                            jd_ut: t,
                            kind: "lunation".into(),
                            body: "Moon".into(),
                            label: format!("{what} in {}", SIGN_NAMES[(sl.rem_euclid(360.0) / 30.0) as usize % 12]),
                        });
                    }
                }
            }
        }
        prev = cur;
    }
    out.sort_by(|a, b| a.jd_ut.total_cmp(&b.jd_ut));
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn year_2024_has_the_known_events() {
        laminar_one::ensure_ephe_blob_mounted();
        let jan1 = 2460310.5; // 2024-01-01
        let ev = scan_sky_events(jan1, jan1 + 366.0, &[]).unwrap();
        let count = |k: &str, b: &str| ev.iter().filter(|e| e.kind == k && e.body == b).count();
        // Mercury: 2024 had stations in Jan (direct) then three retrogrades (Apr, Aug, Nov/Dec).
        assert_eq!(count("station", "Mercury"), 7, "{:#?}", ev.iter().filter(|e| e.body == "Mercury" && e.kind == "station").collect::<Vec<_>>());
        assert_eq!(ev.iter().filter(|e| e.label.starts_with("New Moon")).count(), 13, "incl. 30 Dec");
        assert_eq!(ev.iter().filter(|e| e.label.starts_with("Full Moon")).count(), 12);
        assert_eq!(count("ingress", "Sun"), 12);
        // Pluto entered Aquarius on 2024-01-21.
        let p = ev.iter().find(|e| e.label == "Pluto enters Aquarius").unwrap();
        assert!((p.jd_ut - 2460330.5).abs() < 1.5, "{}", p.jd_ut);
        assert!(scan_sky_events(jan1, jan1 + 200.0 * 365.25, &[]).is_err());
    }
}
