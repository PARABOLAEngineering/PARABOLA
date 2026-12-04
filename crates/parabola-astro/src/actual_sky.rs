//! Actual-Sky mode's sky band: bodies, stars, IAU boundaries, labels and figures on the
//! mean ecliptic of date. Nothing here uses the 30° signs; the lookup is in `constellations`.

use std::ffi::c_char;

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
    pub mag: f64,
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
}

const DEFAULT_SKY_BODIES: [i32; 10] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9];

pub fn compute_actual_sky_frame(
    jd_ut: f64,
    lat: Option<f64>,
    lon: Option<f64>,
    topocentric: bool,
    body_ids: Option<&[i32]>,
    band_deg: Option<f64>,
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

    // shortcut: planetarium stars are J2000 without proper motion (Arcturus drifts ~1.6° by 500 BCE);
    // switch to the FK6 table with its proper motions if deep-time star figures matter.
    let mut star_pos = std::collections::HashMap::new();
    let mut stars = Vec::new();
    for s in crate::planetarium::STARS {
        let (l, b) = ecl(unit(s.ra_deg, s.dec_deg));
        star_pos.insert(s.id, (l, b));
        if b.abs() <= band + 5.0 {
            stars.push(SkyStar { key: s.id.into(), name: s.name.into(), con: s.con.into(), lon: l, lat: b, mag: s.mag });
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

    Ok(ActualSkyFrame { jd_ut, topocentric: topo, band_deg: band, bodies, stars, boundaries, labels, figures })
}


#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn early_december_sun_is_in_ophiuchus_and_the_band_has_everything() {
        let t = std::time::Instant::now();
        let f = compute_actual_sky_frame(2_461_014.5, None, None, false, None, None).unwrap(); // 2025-12-05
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
        eprintln!("frame in {:?}: {} boundaries, {} labels", t.elapsed(), f.boundaries.len(), f.labels.len());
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
    let frame = compute_actual_sky_frame(jd, Some(51.5), Some(0.0), false, None, Some(20.0)).unwrap();
    std::fs::write(format!("{dir}/actual_sky_frame.json"), serde_json::to_string(&frame).unwrap()).unwrap();
    let hd = crate::human_design::compute_human_design(jd).unwrap();
    std::fs::write(format!("{dir}/human_design_chart.json"), serde_json::to_string_pretty(&hd).unwrap()).unwrap();
}
