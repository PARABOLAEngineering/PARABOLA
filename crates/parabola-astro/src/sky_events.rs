//! Sky events over a date range — retrograde stations, sign ingresses, new and full
//! Moons, eclipses, heliacal events and lunar occultations — for overlaying on anything dated (price history, a journal, a timeline).

use laminar_one::bindings::{
    SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PLUTO, SE_SATURN, SE_SUN, SE_URANUS,
    SE_VENUS, SEFLG_SPEED, SEFLG_SWIEPH, SE_ECL_ANNULAR, SE_ECL_ANNULAR_TOTAL, SE_ECL_PARTIAL, SE_ECL_TOTAL,
    SE_ECL_VISIBLE, swe_calc_ut, swe_fixstar2_ut, swe_lun_eclipse_when, swe_sol_eclipse_when_glob,
};
use laminar_one::heliacal::swe_heliacal_ut;
use laminar_one::local_eclipse::{
    swe_lun_eclipse_how, swe_lun_eclipse_when_loc, swe_lun_occult_when_loc, swe_sol_eclipse_when_loc,
    swe_sol_eclipse_where,
};
use serde::{Deserialize, Serialize};

use crate::zodiac::SIGN_NAMES;

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SkyEvent {
    pub jd_ut: f64,
    /// "station" | "ingress" | "lunation" | "eclipse" | "heliacal" | "occultation"
    pub kind: String,
    pub body: String,
    pub label: String,
    /// Eclipse: "total" | "annular" | "hybrid" | "partial" | "penumbral". Heliacal:
    /// "rising" | "setting" | "evening_first" | "morning_last". Occultation: the occulted body.
    #[serde(default)]
    pub sub_type: String,
    /// Eclipse magnitude (umbral for lunar, except penumbral eclipses).
    #[serde(default)]
    pub magnitude: Option<f64>,
    #[serde(default)]
    pub saros: Option<u32>,
    #[serde(default)]
    pub saros_member: Option<u32>,
    /// Eclipse: seen from the given observer. Occultation: always true (only visible ones are listed).
    #[serde(default)]
    pub visible: Option<bool>,
    /// Eclipse seen from the observer: time of the local maximum and the local magnitude.
    #[serde(default)]
    pub local_max_jd: Option<f64>,
    #[serde(default)]
    pub local_magnitude: Option<f64>,
}

/// Where the observer stands; heliacal events, occultations and local eclipse circumstances need it.
#[derive(Debug, Clone, Copy)]
pub struct Observer {
    pub lat: f64,
    pub lon: f64,
    pub alt_m: f64,
}

const SWE_EPHE: i32 = SEFLG_SWIEPH as i32;
const HELIACAL_OBJECTS: [&str; 9] =
    ["Mercury", "Venus", "Mars", "Jupiter", "Saturn", "Sirius", "Aldebaran", "Regulus", "Spica"];
const STARS: [&str; 5] = ["Sirius", "Aldebaran", "Regulus", "Spica", "Antares"];
/// Pressure hPa, temperature C, humidity %, extinction coefficient: a clear standard sky.
pub(crate) const HELIACAL_ATMOSPHERE: [f64; 4] = [1013.25, 15.0, 40.0, 0.15];
/// Observer age and Snellen ratio (normal sight), naked eye.
pub(crate) const HELIACAL_OBSERVER: [f64; 6] = [36.0, 1.0, 0.0, 0.0, 0.0, 0.0];
/// Heliacal-visibility longest span: each search runs a full visibility model.
pub const MAX_VISIBILITY_SPAN_DAYS: f64 = 20.0 * 365.25;

fn cbuf(name: &str) -> [std::os::raw::c_char; 256] {
    let mut b = [0 as std::os::raw::c_char; 256];
    for (d, s) in b.iter_mut().zip(name.bytes().take(255)) {
        *d = s as std::os::raw::c_char;
    }
    b
}

fn serr_text(serr: &[std::os::raw::c_char]) -> String {
    unsafe { std::ffi::CStr::from_ptr(serr.as_ptr()) }.to_string_lossy().into_owned()
}

fn solar_kind(rc: i32) -> &'static str {
    let f = rc as u32;
    if f & SE_ECL_ANNULAR_TOTAL != 0 { "hybrid" }
    else if f & SE_ECL_TOTAL != 0 { "total" }
    else if f & SE_ECL_ANNULAR != 0 { "annular" }
    else { "partial" }
}

fn lunar_kind(rc: i32) -> &'static str {
    let f = rc as u32;
    if f & SE_ECL_TOTAL != 0 { "total" } else if f & SE_ECL_PARTIAL != 0 { "partial" } else { "penumbral" }
}

fn saros_of(attr: &[f64; 20]) -> (Option<u32>, Option<u32>) {
    // The engine leaves a negative sentinel when an eclipse has no tabulated series.
    if attr[9] > 0.0 && attr[10] > 0.0 { (Some(attr[9] as u32), Some(attr[10] as u32)) } else { (None, None) }
}

/// Real solar and lunar eclipses from the engine's global searches, with the observer's
/// local circumstances when a location is given.
fn eclipses(jd_start: f64, jd_end: f64, obs: Option<Observer>, out: &mut Vec<SkyEvent>) {
    let geo = obs.map(|o| [o.lon, o.lat, o.alt_m]);
    for lunar in [false, true] {
        let mut from = jd_start - 1.0; // a maximum just before the range still shows its penumbral edge in it
        loop {
            let (mut tret, mut serr) = ([0.0f64; 10], [0 as std::os::raw::c_char; 256]);
            let rc = unsafe {
                if lunar {
                    swe_lun_eclipse_when(from, SWE_EPHE, 0, tret.as_mut_ptr(), 0, serr.as_mut_ptr())
                } else {
                    swe_sol_eclipse_when_glob(from, SWE_EPHE, 0, tret.as_mut_ptr(), 0, serr.as_mut_ptr())
                }
            };
            let t = tret[0];
            if rc < 0 || t > jd_end {
                break;
            }
            from = t + 20.0;
            if t < jd_start {
                continue;
            }
            let mut attr = [0.0f64; 20];
            let mut place = [0.0f64; 10];
            let probe = geo.unwrap_or([0.0, 0.0, 0.0]);
            unsafe {
                if lunar {
                    swe_lun_eclipse_how(t, SWE_EPHE, probe.as_ptr(), attr.as_mut_ptr(), serr.as_mut_ptr());
                } else {
                    swe_sol_eclipse_where(t, SWE_EPHE, place.as_mut_ptr(), attr.as_mut_ptr(), serr.as_mut_ptr());
                }
            }
            let kind = if lunar { lunar_kind(rc) } else { solar_kind(rc) };
            let (saros, member) = saros_of(&attr);
            let magnitude = if lunar && kind == "penumbral" { attr[1] } else { attr[0] };
            let what = if lunar { "Lunar" } else { "Solar" };
            let mut ev = SkyEvent {
                jd_ut: t,
                kind: "eclipse".into(),
                body: if lunar { "Moon" } else { "Sun" }.into(),
                label: format!("{what} eclipse ({kind}), magnitude {magnitude:.2}"),
                sub_type: kind.into(),
                magnitude: Some(magnitude),
                saros,
                saros_member: member,
                ..Default::default()
            };
            if let Some(g) = geo {
                let (mut lt, mut la) = ([0.0f64; 10], [0.0f64; 20]);
                let lrc = unsafe {
                    if lunar {
                        swe_lun_eclipse_when_loc(t - 2.0, SWE_EPHE, g.as_ptr(), lt.as_mut_ptr(), la.as_mut_ptr(), 0, serr.as_mut_ptr())
                    } else {
                        swe_sol_eclipse_when_loc(t - 2.0, SWE_EPHE, g.as_ptr(), lt.as_mut_ptr(), la.as_mut_ptr(), 0, serr.as_mut_ptr())
                    }
                };
                // The local search returns the observer's next eclipse; it is this one only if it is near.
                let same = lrc >= 0 && (lt[0] - t).abs() < 2.0;
                let visible = same && (lrc as u32) & SE_ECL_VISIBLE != 0;
                ev.visible = Some(visible);
                if visible {
                    ev.local_max_jd = Some(lt[0]);
                    ev.local_magnitude = Some(if lunar && kind == "penumbral" { la[1] } else { la[0] });
                }
            }
            out.push(ev);
        }
    }
}

/// Heliacal risings and settings (and, for the inner planets, evening first / morning last).
pub(crate) fn heliacals(jd_start: f64, jd_end: f64, obs: Observer, objects: &[&str], out: &mut Vec<SkyEvent>) -> Result<(), String> {
    let dgeo = [obs.lon, obs.lat, obs.alt_m];
    let (datm, dobs) = (HELIACAL_ATMOSPHERE, HELIACAL_OBSERVER);
    for &name in objects {
        let inner = name == "Mercury" || name == "Venus";
        let cname = cbuf(name);
        // 1 morning first (rising), 2 evening last (setting), 3 evening first, 4 morning last.
        for (event, sub, text) in [
            (1, "rising", "rises heliacally"),
            (2, "setting", "sets heliacally"),
            (3, "evening_first", "first appears in the evening"),
            (4, "morning_last", "is last seen in the morning"),
        ] {
            if event > 2 && !inner {
                continue;
            }
            let mut from = jd_start;
            while from <= jd_end {
                let (mut d, mut serr) = ([0.0f64; 50], [0 as std::os::raw::c_char; 256]);
                let rc = unsafe {
                    swe_heliacal_ut(from, dgeo.as_ptr(), datm.as_ptr(), dobs.as_ptr(), cname.as_ptr(), event, SWE_EPHE, d.as_mut_ptr(), serr.as_mut_ptr())
                };
                if rc < 0 {
                    return Err(serr_text(&serr));
                }
                let t = d[1];
                if t > jd_end || t < from {
                    break;
                }
                out.push(SkyEvent {
                    jd_ut: t,
                    kind: "heliacal".into(),
                    body: name.into(),
                    label: format!("{name} {text}"),
                    sub_type: sub.into(),
                    visible: Some(true),
                    ..Default::default()
                });
                from = t + 1.0;
            }
        }
    }
    Ok(())
}

/// Ecliptic longitude and latitude of a planet (`ipl` >= 0) or named star at `jd`.
fn lon_lat(jd: f64, ipl: i32, star: &Option<[std::os::raw::c_char; 256]>) -> Option<(f64, f64)> {
    let (mut xx, mut serr) = ([0.0f64; 6], [0 as std::os::raw::c_char; 256]);
    let rc = unsafe {
        match star {
            Some(s) => {
                let mut name = *s;
                swe_fixstar2_ut(name.as_mut_ptr(), jd, SWE_EPHE, xx.as_mut_ptr(), serr.as_mut_ptr())
            }
            None => swe_calc_ut(jd, ipl, SWE_EPHE, xx.as_mut_ptr(), serr.as_mut_ptr()),
        }
    };
    (rc >= 0).then_some((xx[0], xx[1]))
}

/// The Moon covering a planet or one of the bright stars, as seen from the observer.
/// A daily scan finds the Moon's conjunctions in longitude and keeps those close in latitude
/// (an occultation needs < ~1.6 deg); only those go to the engine, whose own search would
/// otherwise run on to the next visible occultation, which for a planet is years away.
fn occultations(jd_start: f64, jd_end: f64, obs: Observer, out: &mut Vec<SkyEvent>) {
    let g = [obs.lon, obs.lat, obs.alt_m];
    let targets: Vec<(String, i32, Option<[std::os::raw::c_char; 256]>)> = BODIES[2..]
        .iter()
        .map(|&(ipl, name)| (name.to_string(), ipl as i32, None))
        .chain(STARS.iter().map(|&n| (n.to_string(), -1, Some(cbuf(n)))))
        .collect();
    let wrap = |d: f64| (d + 180.0).rem_euclid(360.0) - 180.0;
    for (name, ipl, star) in targets {
        let diff = |jd: f64| -> Option<(f64, f64)> {
            let (ml, mb) = lon_lat(jd, SE_MOON as i32, &None)?;
            let (tl, tb) = lon_lat(jd, ipl, &star)?;
            Some((wrap(ml - tl), mb - tb))
        };
        let mut prev = diff(jd_start - 1.0);
        let mut day = jd_start;
        while day <= jd_end + 1.0 {
            let cur = diff(day);
            if let (Some((d0, _)), Some((d1, _))) = (prev, cur) {
                // The Moon gains ~13 deg a day on a planet and ~13 on a star: a crossing flips the sign.
                let near = |t: f64| diff(t).is_some_and(|(_, db)| db.abs() < 2.5);
                if d0 < 0.0 && d1 >= 0.0 && d1 - d0 < 30.0 && near(day - 1.0 - d0 / (d1 - d0)) {
                    let (mut t, mut a, mut serr) = ([0.0f64; 10], [0.0f64; 20], [0 as std::os::raw::c_char; 256]);
                    let sp = star.as_ref().map_or(std::ptr::null(), |s| s.as_ptr());
                    let rc = unsafe {
                        swe_lun_occult_when_loc(day - 2.0, ipl, sp, SWE_EPHE, g.as_ptr(), t.as_mut_ptr(), a.as_mut_ptr(), 0, serr.as_mut_ptr())
                    };
                    if rc >= 0 && (t[0] - day).abs() < 1.5 && (rc as u32) & SE_ECL_VISIBLE != 0 && t[0] >= jd_start && t[0] <= jd_end {
                        out.push(SkyEvent {
                            jd_ut: t[0],
                            kind: "occultation".into(),
                            body: "Moon".into(),
                            label: format!("Moon occults {name}"),
                            sub_type: name.clone(),
                            visible: Some(true),
                            ..Default::default()
                        });
                    }
                }
            }
            prev = cur;
            day += 1.0;
        }
    }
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
pub fn scan_sky_events(
    jd_start: f64,
    jd_end: f64,
    kinds: &[String],
    obs: Option<Observer>,
) -> Result<Vec<SkyEvent>, String> {
    if !(jd_end > jd_start) || jd_end - jd_start > MAX_SPAN_DAYS {
        return Err(format!("Sky events cover up to {} years per request", MAX_SPAN_DAYS / 365.25));
    }
    let want = |k: &str| kinds.is_empty() || kinds.iter().any(|x| x == k);
    let mut out = Vec::new();
    if want("eclipse") {
        eclipses(jd_start, jd_end, obs, &mut out);
    }
    if let Some(o) = obs {
        let long = jd_end - jd_start > MAX_VISIBILITY_SPAN_DAYS;
        for (k, run) in [("heliacal", true), ("occultation", false)] {
            if !want(k) || (long && kinds.is_empty()) {
                continue;
            }
            if long {
                return Err(format!("{k} events cover up to {} years per request", MAX_VISIBILITY_SPAN_DAYS / 365.25));
            }
            if run { heliacals(jd_start, jd_end, o, &HELIACAL_OBJECTS, &mut out)? } else { occultations(jd_start, jd_end, o, &mut out) }
        }
    }
    let daily = kinds.is_empty() || kinds.iter().any(|k| matches!(k.as_str(), "station" | "ingress" | "lunation" | "moon_ingress"));
    let days = if daily { (jd_end - jd_start).ceil() as usize } else { 0 };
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
                    ..Default::default()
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
                    ..Default::default()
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
                            ..Default::default()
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
        let ev = scan_sky_events(jan1, jan1 + 366.0, &[], None).unwrap();
        let count = |k: &str, b: &str| ev.iter().filter(|e| e.kind == k && e.body == b).count();
        // Mercury: 2024 had stations in Jan (direct) then three retrogrades (Apr, Aug, Nov/Dec).
        assert_eq!(count("station", "Mercury"), 7, "{:#?}", ev.iter().filter(|e| e.body == "Mercury" && e.kind == "station").collect::<Vec<_>>());
        assert_eq!(ev.iter().filter(|e| e.label.starts_with("New Moon")).count(), 13, "incl. 30 Dec");
        assert_eq!(ev.iter().filter(|e| e.label.starts_with("Full Moon")).count(), 12);
        assert_eq!(count("ingress", "Sun"), 12);
        // Pluto entered Aquarius on 2024-01-21.
        let p = ev.iter().find(|e| e.label == "Pluto enters Aquarius").unwrap();
        assert!((p.jd_ut - 2460330.5).abs() < 1.5, "{}", p.jd_ut);
        assert!(scan_sky_events(jan1, jan1 + 200.0 * 365.25, &[], None).is_err());
    }

    fn kind(k: &str) -> Vec<String> {
        vec![k.to_string()]
    }

    #[test]
    fn year_2024_eclipses_are_the_real_four() {
        laminar_one::ensure_ephe_blob_mounted();
        let jan1 = 2460310.5;
        let ev = scan_sky_events(jan1, jan1 + 366.0, &kind("eclipse"), None).unwrap();
        let sol: Vec<_> = ev.iter().filter(|e| e.body == "Sun").collect();
        let lun: Vec<_> = ev.iter().filter(|e| e.body == "Moon").collect();
        assert_eq!((sol.len(), lun.len()), (2, 2), "{ev:#?}");
        let total = sol.iter().find(|e| e.sub_type == "total").expect("2024-04-08 total");
        assert!((total.jd_ut - 2460408.77).abs() < 0.5, "{}", total.jd_ut);
        assert_eq!(total.saros, Some(139));
        assert!(total.magnitude.unwrap() > 0.99);
        assert!(lun.iter().any(|e| e.sub_type == "penumbral" && (e.jd_ut - 2460394.8).abs() < 1.0), "2024-03-25");
        assert!(ev.iter().all(|e| e.visible.is_none()), "no location, no visibility");
    }

    #[test]
    fn eclipse_local_visibility_depends_on_the_observer() {
        laminar_one::ensure_ephe_blob_mounted();
        let (a, b) = (2460408.0, 2460410.0); // 2024-04-08
        let at = |lat, lon| {
            let o = Observer { lat, lon, alt_m: 0.0 };
            scan_sky_events(a, b, &kind("eclipse"), Some(o)).unwrap().remove(0)
        };
        let dallas = at(32.78, -96.8);
        assert_eq!(dallas.visible, Some(true));
        assert!(dallas.local_magnitude.unwrap() > 1.0 && dallas.local_max_jd.is_some());
        assert_eq!(at(-33.9, 151.2).visible, Some(false)); // Sydney, night side
    }

    #[test]
    fn venus_and_sirius_have_heliacal_events() {
        laminar_one::ensure_ephe_blob_mounted();
        let o = Observer { lat: 47.0, lon: 8.0, alt_m: 400.0 };
        let jan1 = 2460310.5;
        let t0 = std::time::Instant::now();
        let mut ev = Vec::new();
        heliacals(jan1, jan1 + 2.0 * 365.25, o, &["Venus", "Sirius"], &mut ev).unwrap();
        eprintln!("heliacal scan took {:?}", t0.elapsed());
        assert!(ev.iter().any(|e| e.body == "Venus" && e.sub_type == "morning_last"), "{ev:#?}");
        assert!(ev.iter().any(|e| e.body == "Sirius" && e.sub_type == "rising"), "{ev:#?}");
        // Without a place there is nothing to compute.
        assert!(scan_sky_events(jan1, jan1 + 365.0, &kind("heliacal"), None).unwrap().is_empty());
        // Mars has no evening-first event.
        assert!(scan_sky_events(jan1, jan1 + 10.0, &kind("occultation"), None).unwrap().is_empty());
    }

    #[test]
    fn occultations_are_listed_for_the_observer() {
        laminar_one::ensure_ephe_blob_mounted();
        let o = Observer { lat: 47.0, lon: 8.0, alt_m: 400.0 };
        // The engine's own test finds the Moon covering Aldebaran from Zurich at JD 2457270.74 (2015-09-06).
        let ev = scan_sky_events(2457260.0, 2457280.0, &kind("occultation"), Some(o)).unwrap();
        assert!(ev.iter().any(|e| e.sub_type == "Aldebaran"), "{ev:#?}");
    }
}
