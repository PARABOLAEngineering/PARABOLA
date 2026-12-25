//! Actual-Sky mode's sky band: bodies, stars, IAU boundaries, labels and figures on the
//! mean ecliptic of date. Nothing here uses the 30° signs; the lookup is in `constellations`.

use std::ffi::c_char;
use std::sync::{Arc, Mutex};

use laminar_one::bindings::{SEFLG_EQUATORIAL, SEFLG_SPEED, SEFLG_SWIEPH, SEFLG_TOPOCTR, swe_calc_ut, swe_set_topo};
use laminar_one::frames::{gcrs_to_mean_ecliptic_matrix, mat3_apply, mat3_transpose};
use laminar_one::sidereal::ScopedStateGuard;
use serde::{Deserialize, Serialize};

use crate::constellations::*;

// ── Drawing data for the sky band ───────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SkyBody {
    pub id: i32,
    pub name: String,
    pub lon: f64,
    pub lat: f64,
    pub ra: f64,
    pub dec: f64,
    pub speed_lon: f64,
    pub constellation: ConstellationRef,
    pub boundary_dist_deg: f64,
    pub nearest_neighbour: Option<ConstellationRef>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SkyStar {
    pub key: String,
    pub name: String,
    pub con: String,
    pub lon: f64,
    pub lat: f64,
    pub ra: f64,
    pub dec: f64,
    pub mag: f64,
    /// In the fixed-star catalogue, so `kb://stars/<key>` is its article.
    #[serde(default)]
    pub catalogue: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SkyBoundary {
    pub a: String,
    pub b: String,
    pub points: Vec<[f64; 2]>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SkyLabel {
    pub abbr: String,
    pub name: String,
    pub lon: f64,
    pub lat: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SkyFigure {
    pub abbr: String,
    pub segments: Vec<[f64; 4]>,
}

/// Where the ecliptic enters a constellation; it leaves it where the next one starts.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EclipticSpan {
    pub abbr: String,
    pub name: String,
    pub start_lon: f64,
}

/// Everything the sky band draws, in degrees on the mean ecliptic of date.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ActualSkyFrame {
    pub jd_ut: f64,
    pub topocentric: bool,
    pub band_deg: f64,
    pub bodies: Vec<SkyBody>,
    pub stars: Vec<SkyStar>,
    pub boundaries: Vec<SkyBoundary>,
    pub labels: Vec<SkyLabel>,
    pub figures: Vec<SkyFigure>,
    /// The ring of a wheel of the actual sky: thirteen constellations of unequal width.
    #[serde(default)]
    pub ecliptic: Vec<EclipticSpan>,
}

/// The constellations along the ecliptic, in order of longitude of date. Kept for one Julian
/// year: precession moves them 0.014° in that time.
fn ecliptic_spans(jd_tt: f64) -> Vec<EclipticSpan> {
    static LAST: Mutex<Option<(i64, Vec<EclipticSpan>)>> = Mutex::new(None);
    let year = (jd_tt / 365.25).floor() as i64;
    let mut last = LAST.lock().unwrap_or_else(|e| e.into_inner());
    if let Some((y, spans)) = last.as_ref()
        && *y == year
    {
        return spans.clone();
    }
    let to_icrs = mat3_transpose(&gcrs_to_mean_ecliptic_matrix((year as f64 + 0.5) * 365.25, PREC, BIAS));
    let at = |lon: f64| {
        let (ra, dec) = sph(mat3_apply(icrs_to_b1875(), mat3_apply(&to_icrs, unit(lon, 0.0))));
        constellation_at_b1875(ra, dec)
    };
    const STEP: f64 = 0.25; // the narrowest, Scorpius, is over 6° wide
    let mut spans = Vec::new();
    for i in 0..(360.0 / STEP) as usize {
        let (mut lo, mut hi) = (i as f64 * STEP, (i + 1) as f64 * STEP);
        let (from, to) = (at(lo), at(hi));
        if from == to {
            continue;
        }
        while hi - lo > 1e-6 {
            let mid = 0.5 * (lo + hi);
            if at(mid) == from { lo = mid } else { hi = mid }
        }
        spans.push(EclipticSpan { abbr: to.into(), name: constellation_name(to).into(), start_lon: hi.rem_euclid(360.0) });
    }
    *last = Some((year, spans.clone()));
    spans
}

/// The part of the frame that only precession and proper motion change.
#[derive(Default)]
struct SkyBackdrop {
    stars: Vec<SkyStar>,
    boundaries: Vec<SkyBoundary>,
    labels: Vec<SkyLabel>,
    figures: Vec<SkyFigure>,
}

/// One backdrop per Julian year (it drifts 0.014° in that time), because drawing the whole sky's
/// boundaries takes far longer than the planets and the chart's time can be dragged.
fn sky_backdrop(jd_tt: f64, band: f64) -> Arc<SkyBackdrop> {
    type Slot = ((i64, u64), Arc<SkyBackdrop>);
    static LAST: Mutex<Option<Slot>> = Mutex::new(None);
    let year = (jd_tt / 365.25).floor() as i64;
    let key = (year, band.to_bits());
    let mut last = LAST.lock().unwrap_or_else(|e| e.into_inner());
    if let Some((k, b)) = last.as_ref() {
        if *k == key {
            return b.clone();
        }
    }
    let b = Arc::new(compute_backdrop((year as f64 + 0.5) * 365.25, band));
    *last = Some((key, b.clone()));
    b
}

const DEFAULT_SKY_BODIES: [i32; 10] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9];

/// `bodies_only` leaves the backdrop out, for a caller that already holds this year's.
pub fn compute_actual_sky_frame(
    jd_ut: f64,
    lat: Option<f64>,
    lon: Option<f64>,
    topocentric: bool,
    body_ids: Option<&[i32]>,
    band_deg: Option<f64>,
    bodies_only: bool,
) -> Result<ActualSkyFrame, String> {
    if !jd_ut.is_finite() {
        return Err("jd_ut must be finite".into());
    }
    let band = band_deg.unwrap_or(30.0).clamp(5.0, 90.0);
    let jd_tt = jd_tt(jd_ut);
    let to_ecl = gcrs_to_mean_ecliptic_matrix(jd_tt, PREC, BIAS);
    let from_true = mat3_transpose(&icrs_to_true_of_date(jd_tt));
    let ecl = |icrs: [f64; 3]| sph(mat3_apply(&to_ecl, icrs));

    let topo = topocentric && lat.is_some() && lon.is_some();
    let _guard = ScopedStateGuard::reset_on_drop();
    let mut flag = (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_EQUATORIAL) as i32;
    if topo {
        unsafe { swe_set_topo(lon.unwrap(), lat.unwrap(), 0.0) };
        flag |= SEFLG_TOPOCTR as i32;
    }
    let mut bodies = Vec::new();
    for &id in body_ids.unwrap_or(&DEFAULT_SKY_BODIES) {
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        // A body outside the loaded ephemeris span is skipped, never invented.
        if unsafe { swe_calc_ut(jd_ut, id, flag, xx.as_mut_ptr(), serr.as_mut_ptr()) } < 0 {
            continue;
        }
        let icrs = mat3_apply(&from_true, unit(xx[0], xx[1]));
        let place = place_icrs(icrs);
        let (l, b) = ecl(icrs);
        // RA speed is not ecliptic speed; one more call keeps the sign of retrograde motion right.
        let mut xe = [0.0f64; 6];
        unsafe { swe_calc_ut(jd_ut, id, flag & !(SEFLG_EQUATORIAL as i32), xe.as_mut_ptr(), serr.as_mut_ptr()) };
        bodies.push(SkyBody {
            id,
            name: crate::bodies::body_name(id).to_string(),
            lon: l,
            lat: b,
            ra: xx[0],
            dec: xx[1],
            speed_lon: xe[3],
            constellation: cref(&place.abbr),
            boundary_dist_deg: place.boundary_dist_deg,
            nearest_neighbour: place.nearest_neighbour,
        });
    }

    let b = if bodies_only { Arc::default() } else { sky_backdrop(jd_tt, band) };
    Ok(ActualSkyFrame {
        jd_ut,
        topocentric: topo,
        band_deg: band,
        bodies,
        stars: b.stars.clone(),
        boundaries: b.boundaries.clone(),
        labels: b.labels.clone(),
        figures: b.figures.clone(),
        ecliptic: ecliptic_spans(jd_tt),
    })
}

fn compute_backdrop(jd_tt: f64, band: f64) -> SkyBackdrop {
    let to_ecl = gcrs_to_mean_ecliptic_matrix(jd_tt, PREC, BIAS);
    let ecl = |icrs: [f64; 3]| sph(mat3_apply(&to_ecl, icrs));
    let to_true = icrs_to_true_of_date(jd_tt);
    let mut star_pos = std::collections::HashMap::new();
    let mut stars = Vec::new();
    let mut add = |key: &'static str, name: &str, mag: f64, icrs: [f64; 3], catalogue: bool| {
        let (l, b) = ecl(icrs);
        star_pos.insert(key, (l, b));
        if b.abs() <= band + 5.0 {
            let old = sph(mat3_apply(icrs_to_b1875(), icrs));
            let con = constellation_at_b1875(old.0, old.1).to_string();
            let (ra, dec) = sph(mat3_apply(&to_true, icrs));
            stars.push(SkyStar { key: key.into(), name: name.into(), con, lon: l, lat: b, ra, dec, mag, catalogue });
        }
    };
    let catalogue = crate::fixed_stars::catalogue_directions(jd_tt);
    for &(id, name, mag, icrs) in &catalogue {
        add(id, name, mag, icrs, true);
    }
    // shortcut: the stars that only draw the figures stay at their J2000 places; give them proper
    // motions if deep-time figures matter.
    for s in crate::planetarium::STARS {
        if !catalogue.iter().any(|c| c.0 == s.id) {
            add(s.id, s.name, s.mag, unit(s.ra_deg, s.dec_deg), false);
        }
    }
    let mut figures: Vec<SkyFigure> = Vec::new();
    for (abbr, a, b) in crate::planetarium::CONSTELLATION_LINES {
        let (Some(&(l1, b1)), Some(&(l2, b2))) = (star_pos.get(a), star_pos.get(b)) else { continue };
        if b1.abs() > band + 10.0 && b2.abs() > band + 10.0 {
            continue;
        }
        match figures.iter_mut().find(|f| f.abbr == *abbr) {
            Some(f) => f.segments.push([l1, b1, l2, b2]),
            None => figures.push(SkyFigure { abbr: abbr.to_string(), segments: vec![[l1, b1, l2, b2]] }),
        }
    }

    let from_1875 = mat3_transpose(icrs_to_b1875());
    let mut boundaries = Vec::new();
    for s in segments() {
        let len = if s.const_dec { (s.hi - s.lo) * s.fixed.to_radians().cos() } else { s.hi - s.lo };
        let n = (len.abs() / 0.5).ceil().max(1.0) as usize;
        let mut line: Vec<[f64; 2]> = Vec::new();
        let mut flush = |line: &mut Vec<[f64; 2]>| {
            if line.len() > 1 {
                boundaries.push(SkyBoundary { a: s.a.into(), b: s.b.into(), points: std::mem::take(line) });
            }
            line.clear();
        };
        for i in 0..=n {
            let t = s.lo + (s.hi - s.lo) * i as f64 / n as f64;
            let v = if s.const_dec { unit(t, s.fixed) } else { unit(s.fixed, t) };
            let (l, b) = ecl(mat3_apply(&from_1875, v));
            let wraps = line.last().is_some_and(|q| (q[0] - l).abs() > 180.0);
            if b.abs() > band + 2.0 || wraps {
                flush(&mut line);
            }
            if b.abs() <= band + 2.0 {
                line.push([l, b]);
            }
        }
        flush(&mut line);
    }

    // Labels sit on the band cell nearest each region's centre, so they stay inside it.
    let mut cells: std::collections::BTreeMap<&str, Vec<(f64, f64)>> = Default::default();
    let to_icrs_from_ecl = mat3_transpose(&to_ecl);
    let mut b = -band + 1.0;
    while b < band {
        for l in (0..360).map(|l| l as f64 + 0.5) {
            let p = sph(mat3_apply(icrs_to_b1875(), mat3_apply(&to_icrs_from_ecl, unit(l, b))));
            cells.entry(constellation_at_b1875(p.0, p.1)).or_default().push((l, b));
        }
        b += 2.0;
    }
    let labels = cells
        .into_iter()
        .filter(|(_, c)| c.len() >= 6)
        .map(|(abbr, c)| {
            let n = c.len() as f64;
            let (sx, sy) = c.iter().fold((0.0, 0.0), |(x, y), (l, _)| (x + l.to_radians().cos(), y + l.to_radians().sin()));
            let ml = sy.atan2(sx).to_degrees().rem_euclid(360.0);
            let mb = c.iter().map(|(_, b)| b).sum::<f64>() / n;
            let &(lon, lat) = c
                .iter()
                .min_by(|p, q| {
                    let d = |(l, b): &(f64, f64)| ((l - ml + 540.0).rem_euclid(360.0) - 180.0).powi(2) + (b - mb).powi(2);
                    d(p).total_cmp(&d(q))
                })
                .unwrap();
            SkyLabel { abbr: abbr.into(), name: constellation_name(abbr).into(), lon, lat }
        })
        .collect();

    SkyBackdrop { stars, boundaries, labels, figures }
}


#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_ecliptic_crosses_thirteen_constellations_at_the_iau_borders() {
        let f = compute_actual_sky_frame(2_451_545.0, None, None, false, Some(&[]), Some(5.0), true).unwrap();
        assert!(f.bodies.is_empty() && f.stars.is_empty());
        let order: Vec<&str> = f.ecliptic.iter().map(|s| s.abbr.as_str()).collect();
        assert_eq!(order, ["Ari", "Tau", "Gem", "Cnc", "Leo", "Vir", "Lib", "Sco", "Oph", "Sgr", "Cap", "Aqr", "Psc"]);
        // Published J2000 longitudes where the ecliptic crosses the borders.
        for (abbr, lon) in [("Ari", 28.687), ("Tau", 53.417), ("Gem", 90.140), ("Cnc", 117.988), ("Leo", 138.038), ("Vir", 173.851), ("Lib", 217.810),
            ("Sco", 241.047), ("Oph", 247.638), ("Sgr", 266.238), ("Cap", 299.656), ("Aqr", 327.488), ("Psc", 351.650)] {
            let s = f.ecliptic.iter().find(|s| s.abbr == abbr).unwrap();
            assert!((s.start_lon - lon).abs() < 0.05, "{abbr} starts at {} not {lon}", s.start_lon);
        }
        // The Sun has no latitude, so its own placement must agree with the ring all year.
        for day in 0..73 {
            let f = compute_actual_sky_frame(2_460_000.5 + day as f64 * 5.0, None, None, false, Some(&[0]), Some(5.0), true).unwrap();
            let sun = &f.bodies[0];
            let on = f.ecliptic.iter().rev().find(|s| s.start_lon <= sun.lon).unwrap_or(f.ecliptic.last().unwrap());
            assert!(on.abbr == sun.constellation.abbr || sun.boundary_dist_deg < 0.03, "{} vs {}", on.abbr, sun.constellation.abbr);
        }
    }

    #[test]
    fn early_december_sun_is_in_ophiuchus_and_the_band_has_everything() {
        let t = std::time::Instant::now();
        let f = compute_actual_sky_frame(2_461_014.5, None, None, false, None, Some(90.0), false).unwrap(); // 2025-12-05
        let sun = f.bodies.iter().find(|b| b.id == 0).unwrap();
        assert_eq!(sun.constellation.abbr, "Oph");
        assert!(sun.lat.abs() < 0.01 && sun.lon > 252.0 && sun.lon < 255.0, "{} {}", sun.lon, sun.lat);
        assert_eq!(f.bodies.len(), 10);
        for abbr in ["Oph", "Sco", "Sgr", "Cet", "Psc", "Leo", "Vir"] {
            assert!(f.labels.iter().any(|l| l.abbr == abbr), "no label for {abbr}");
        }
        assert!(f.boundaries.iter().any(|b| b.a == "Oph" || b.b == "Oph"));
        assert!(f.boundaries.iter().all(|b| b.points.windows(2).all(|w| (w[0][0] - w[1][0]).abs() < 180.0)));
        assert!(f.figures.iter().any(|x| x.abbr == "Oph") && f.stars.len() > 60);
        // The analysis path, fed the same apparent RA/Dec, agrees with the band.
        let p = place_true_of_date(sun.ra, sun.dec, jd_tt(2_461_014.5));
        assert_eq!(p.abbr, "Oph");
        eprintln!("frame in {:?}: {} boundaries, {} labels, {} KB", t.elapsed(), f.boundaries.len(), f.labels.len(),
            serde_json::to_string(&f).unwrap().len() / 1024);
        let t = std::time::Instant::now();
        compute_actual_sky_frame(2_461_015.5, None, None, false, None, Some(90.0), false).unwrap();
        eprintln!("next day in {:?}", t.elapsed());
    }

    #[test]
    fn the_whole_sky_holds_every_catalogue_star_and_moves_them() {
        let star = |jd: f64, key: &str| {
            let f = compute_actual_sky_frame(jd, None, None, false, None, Some(90.0), false).unwrap();
            assert_eq!(f.stars.iter().filter(|s| s.catalogue).count(), crate::fixed_stars::list_fixed_stars_catalog(Some("all")).len());
            f.stars.into_iter().find(|s| s.key == key).unwrap()
        };
        let sirius = star(2_451_545.0, "alf_cma");
        assert_eq!(sirius.con, "CMa");
        assert!((sirius.lon - 104.08).abs() < 0.05 && (sirius.lat + 39.6).abs() < 0.05, "{sirius:?}");
        // Arcturus runs 2.3″ a year: over 2000 years its latitude changes by more than a degree.
        let (now, then) = (star(2_451_545.0, "alf_boo"), star(2_451_545.0 - 730_500.0, "alf_boo"));
        assert!((now.lat - then.lat).abs() > 0.9, "{} {}", now.lat, then.lat);
    }

    #[test]
    fn aspects_and_star_contacts_are_real_angles_seen_from_the_place() {
        use crate::analysis::compute_full_chart_analysis_with_options as chart;
        let sky = crate::chart_settings::DefaultChartSettings { zodiac_mode: "actual_sky".into(), ..Default::default() };
        // 2000-07-01: the Sun and Moon are close in longitude, but the Moon is off the ecliptic.
        let jd = 2_451_727.0;
        let a = chart(jd, 51.5, 0.0, "W", None, None, &[], Some(&sky)).unwrap();
        let body = |c: &crate::chart_calc::FullChartAnalysis, id| c.planets.iter().find(|p| p.id == id).unwrap().clone();
        assert!(!a.aspects.is_empty());
        for asp in &a.aspects {
            let find = |n: &str| a.planets.iter().find(|p| p.name == n).unwrap();
            let (p, q) = (find(&asp.body_a), find(&asp.body_b));
            let real = sky_separation_deg((p.ra, p.dec), (q.ra, q.dec));
            assert!(((real - asp.exact_angle).abs() - asp.orb_deg).abs() < 0.01, "{asp:?} is really {real}");
        }
        // Parallax: the sky chart's Moon is the one seen from London, not from the Earth's centre.
        let plain = chart(jd, 51.5, 0.0, "W", None, None, &[], None).unwrap();
        let (m, g) = (body(&a, 1), body(&plain, 1));
        let shift = sky_separation_deg((m.ra, m.dec), (g.ra, g.dec));
        assert!(shift > 0.05 && shift < 1.1, "{shift}");
        let frame = compute_actual_sky_frame(jd, Some(51.5), Some(0.0), true, None, None, false).unwrap();
        let drawn = frame.bodies.iter().find(|b| b.id == 1).unwrap();
        assert!(sky_separation_deg((drawn.ra, drawn.dec), (m.ra, m.dec)) < 0.001);

        // Sirius shares a longitude with the Sun every July and is never within 39° of it.
        let touches = |o: Option<&crate::chart_settings::DefaultChartSettings>| {
            let r = crate::fixed_stars::compute_fixed_stars(
                2_451_730.6, 51.5, 0.0, "W", None, None, o, &[], Some("all"), Some(1.5), Some(false), None, &[],
            )
            .unwrap();
            r.stars.iter().find(|s| s.id == "alf_cma").unwrap().contacts.iter().any(|c| c.target_name == "Sun")
        };
        assert!(touches(None) && !touches(Some(&sky)));
    }

    #[test]
    fn analysis_in_actual_sky_names_constellations_and_drops_sign_techniques() {
        let o = crate::chart_settings::DefaultChartSettings { zodiac_mode: "actual_sky".into(), ..Default::default() };
        let a = crate::analysis::compute_full_chart_analysis_with_options(2_461_014.5, 51.5, 0.0, "W", None, None, &[], Some(&o))
            .unwrap();
        assert_eq!(a.framework.as_deref(), Some("actual_sky"));
        assert_eq!(a.hsys, "O", "whole-sign houses are sign-based");
        let sun = a.planets.iter().find(|p| p.id == 0).unwrap();
        assert_eq!(sun.constellation.as_ref().unwrap().abbr, "Oph");
        assert!(a.planets.iter().all(|p| p.dignity.is_none() && p.nakshatra.is_none() && p.constellation.is_some()));
        let tropical = crate::analysis::compute_full_chart_analysis_with_options(2_461_014.5, 51.5, 0.0, "W", None, None, &[], None).unwrap();
        assert!(tropical.framework.is_none() && tropical.planets.iter().all(|p| p.constellation.is_none()));
    }
}


/// `PARABOLA_WRITE_FIXTURE=<dir> cargo test -p parabola-astro write_flutter_fixtures` refreshes the
/// Flutter test fixtures from the real core.
#[cfg(test)]
#[test]
fn write_flutter_fixtures() {
    let Ok(dir) = std::env::var("PARABOLA_WRITE_FIXTURE") else { return };
    let jd = 2_461_014.5; // 2025-12-05 00:00 UT, Sun in Ophiuchus
    let frame = compute_actual_sky_frame(jd, Some(51.5), Some(0.0), false, None, Some(20.0), false).unwrap();
    std::fs::write(format!("{dir}/actual_sky_frame.json"), serde_json::to_string(&frame).unwrap()).unwrap();
    let hd = crate::human_design::compute_human_design(jd).unwrap();
    std::fs::write(format!("{dir}/human_design_chart.json"), serde_json::to_string_pretty(&hd).unwrap()).unwrap();
}
