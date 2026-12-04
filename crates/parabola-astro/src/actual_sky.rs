//! Actual-Sky mode: which IAU constellation a body is really in.
//!
//! IAU boundaries (Delporte 1930) are arcs of constant RA and Dec in the mean equator and
//! equinox of B1875.0. A position is rotated to B1875.0 and looked up in Roman (1987),
//! CDS VI/42, as shipped by astropy (BSD-3). Nothing here uses the 30° signs.

use std::ffi::c_char;
use std::sync::OnceLock;

use laminar_one::bindings::{
    SEFLG_EQUATORIAL, SEFLG_SPEED, SEFLG_SWIEPH, SEFLG_TOPOCTR, SEMOD_BIAS_IAU2006, SEMOD_NUT_IAU_2000B,
    SEMOD_PREC_VONDRAK_2011, swe_calc_ut, swe_deltat_ex, swe_set_topo,
};
use laminar_one::frames::{
    Mat3, compute_nutation_rad, gcrs_to_mean_ecliptic_matrix, gcrs_to_mean_equator_matrix, mat3_apply,
    mat3_mul, mat3_transpose, mean_obliquity_rad, nutation_matrix,
};
use laminar_one::sidereal::ScopedStateGuard;
use serde::{Deserialize, Serialize};

const BOUNDS: &str = include_str!("../data/constellation_bounds_roman87.dat");
const NAMES: &str = include_str!("../data/constellation_names.dat");

/// B1875.0 in TT, the epoch of the IAU boundaries.
pub const JD_B1875_TT: f64 = 2_405_889.258_550_475;
const PREC: i32 = SEMOD_PREC_VONDRAK_2011 as i32;
const BIAS: i32 = SEMOD_BIAS_IAU2006 as i32;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ConstellationRef {
    pub abbr: String,
    pub name: String,
}

/// A body's constellation, how far it is from the nearest boundary and what lies across it.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConstellationPlacement {
    pub abbr: String,
    pub name: String,
    pub boundary_dist_deg: f64,
    pub nearest_neighbour: Option<ConstellationRef>,
}

struct Row {
    ra_lo_h: f64,
    ra_hi_h: f64,
    dec_lo: f64,
    abbr: &'static str,
}

fn rows() -> &'static [Row] {
    static ROWS: OnceLock<Vec<Row>> = OnceLock::new();
    ROWS.get_or_init(|| {
        BOUNDS
            .lines()
            .filter(|l| !l.starts_with('#') && !l.trim().is_empty())
            .map(|l| {
                let f: Vec<&str> = l.split_whitespace().collect();
                Row { ra_lo_h: f[0].parse().unwrap(), ra_hi_h: f[1].parse().unwrap(), dec_lo: f[2].parse().unwrap(), abbr: f[3] }
            })
            .collect()
    })
}

/// Full IAU name for a three-letter abbreviation.
pub fn constellation_name(abbr: &str) -> &'static str {
    NAMES
        .lines()
        .filter(|l| !l.starts_with('#'))
        .find_map(|l| l.split_once(' ').filter(|(a, _)| *a == abbr).map(|(_, n)| n.trim()))
        .unwrap_or("")
}

fn cref(abbr: &str) -> ConstellationRef {
    ConstellationRef { abbr: abbr.to_string(), name: constellation_name(abbr).to_string() }
}

/// The constellation at a B1875.0 mean equatorial position (degrees).
pub fn constellation_at_b1875(ra_deg: f64, dec_deg: f64) -> &'static str {
    let ra_h = ra_deg.rem_euclid(360.0) / 15.0;
    rows()
        .iter()
        .find(|r| dec_deg >= r.dec_lo && ra_h >= r.ra_lo_h && ra_h < r.ra_hi_h)
        .map_or("Oct", |r| r.abbr)
}

fn icrs_to_b1875() -> &'static Mat3 {
    static M: OnceLock<Mat3> = OnceLock::new();
    M.get_or_init(|| gcrs_to_mean_equator_matrix(JD_B1875_TT, PREC, BIAS))
}

fn unit(ra_deg: f64, dec_deg: f64) -> [f64; 3] {
    let (sr, cr) = ra_deg.to_radians().sin_cos();
    let (sd, cd) = dec_deg.to_radians().sin_cos();
    [cd * cr, cd * sr, sd]
}

fn sph(v: [f64; 3]) -> (f64, f64) {
    let r = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).sqrt();
    (v[1].atan2(v[0]).to_degrees().rem_euclid(360.0), (v[2] / r).clamp(-1.0, 1.0).asin().to_degrees())
}

/// ICRS → true equator and equinox of date (precession, nutation and frame bias).
fn icrs_to_true_of_date(jd_tt: f64) -> Mat3 {
    let eps = mean_obliquity_rad(jd_tt, PREC);
    let (dpsi, deps) = compute_nutation_rad(jd_tt, SEMOD_NUT_IAU_2000B as i32, PREC);
    mat3_mul(&nutation_matrix(eps, dpsi, deps), &gcrs_to_mean_equator_matrix(jd_tt, PREC, BIAS))
}

/// One boundary arc in B1875.0: constant Dec (`ra` varies) or constant RA (`dec` varies).
struct Seg {
    const_dec: bool,
    fixed: f64,
    lo: f64,
    hi: f64,
    a: &'static str,
    b: &'static str,
}

/// Every boundary arc, recovered from the band table: each lies on a table RA or Dec line.
fn segments() -> &'static [Seg] {
    static SEGS: OnceLock<Vec<Seg>> = OnceLock::new();
    SEGS.get_or_init(|| {
        let mut ras: Vec<f64> = rows().iter().flat_map(|r| [r.ra_lo_h * 15.0, r.ra_hi_h * 15.0]).collect();
        let mut decs: Vec<f64> = rows().iter().map(|r| r.dec_lo).chain([90.0]).collect();
        for v in [&mut ras, &mut decs] {
            v.sort_by(f64::total_cmp);
            v.dedup_by(|a, b| (*a - *b).abs() < 1e-9);
        }
        const E: f64 = 1e-6;
        let mut out = Vec::new();
        for &d in decs.iter().filter(|d| d.abs() < 90.0) {
            for w in ras.windows(2) {
                let mid = 0.5 * (w[0] + w[1]);
                let (a, b) = (constellation_at_b1875(mid, d + E), constellation_at_b1875(mid, d - E));
                if a != b {
                    out.push(Seg { const_dec: true, fixed: d, lo: w[0], hi: w[1], a, b });
                }
            }
        }
        for &r in ras.iter().filter(|r| **r < 360.0) {
            for w in decs.windows(2) {
                let mid = 0.5 * (w[0] + w[1]);
                let (a, b) = (constellation_at_b1875(r - E, mid), constellation_at_b1875(r + E, mid));
                if a != b {
                    out.push(Seg { const_dec: false, fixed: r, lo: w[0], hi: w[1], a, b });
                }
            }
        }
        out
    })
}

fn ang(a: [f64; 3], b: [f64; 3]) -> f64 {
    let c = [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
    let s = (c[0] * c[0] + c[1] * c[1] + c[2] * c[2]).sqrt();
    s.atan2(a[0] * b[0] + a[1] * b[1] + a[2] * b[2]).to_degrees()
}

/// Angular distance (deg) from a B1875 point to one boundary arc.
fn seg_dist(ra: f64, dec: f64, p: [f64; 3], s: &Seg) -> f64 {
    let ends = || {
        let (u, v) = if s.const_dec { (unit(s.lo, s.fixed), unit(s.hi, s.fixed)) } else { (unit(s.fixed, s.lo), unit(s.fixed, s.hi)) };
        ang(p, u).min(ang(p, v))
    };
    if s.const_dec {
        // On a parallel, the nearest point shares the RA when it lies inside the arc.
        if ra >= s.lo && ra <= s.hi { (dec - s.fixed).abs() } else { ends() }
    } else {
        let (sr, cr) = s.fixed.to_radians().sin_cos();
        let along = p[0] * cr + p[1] * sr;
        let foot = p[2].atan2(along).to_degrees();
        if along > 0.0 && foot >= s.lo && foot <= s.hi {
            (p[1] * cr - p[0] * sr).abs().clamp(0.0, 1.0).asin().to_degrees()
        } else {
            ends()
        }
    }
}

/// Places a position given in apparent RA/Dec of the true equator of date.
pub fn place_true_of_date(ra_deg: f64, dec_deg: f64, jd_tt: f64) -> ConstellationPlacement {
    let icrs = mat3_apply(&mat3_transpose(&icrs_to_true_of_date(jd_tt)), unit(ra_deg, dec_deg));
    place_icrs(icrs)
}

fn place_icrs(icrs: [f64; 3]) -> ConstellationPlacement {
    let p = mat3_apply(icrs_to_b1875(), icrs);
    let (ra, dec) = sph(p);
    let own = constellation_at_b1875(ra, dec);
    let best = segments()
        .iter()
        .filter(|s| s.a == own || s.b == own)
        .map(|s| (seg_dist(ra, dec, p, s), s))
        .min_by(|x, y| x.0.total_cmp(&y.0));
    ConstellationPlacement {
        abbr: own.to_string(),
        name: constellation_name(own).to_string(),
        boundary_dist_deg: best.map_or(f64::NAN, |b| b.0),
        nearest_neighbour: best.map(|(_, s)| cref(if s.a == own { s.b } else { s.a })),
    }
}

/// Swaps 30° sign judgements for constellations in a finished analysis.
/// Dignity and nakshatra are sign-based, so they become not defined here.
pub fn annotate_analysis(a: &mut crate::chart_calc::FullChartAnalysis) {
    let jd_tt = a.jd_tt;
    for p in &mut a.planets {
        p.constellation = Some(place_true_of_date(p.ra, p.dec, jd_tt));
        p.dignity = None;
        p.nakshatra = None;
        p.nakshatra_index = None;
        p.nakshatra_pada = None;
        p.nakshatra_lord = None;
    }
    a.framework = Some("actual_sky".to_string());
}

fn jd_tt(jd_ut: f64) -> f64 {
    let mut serr = [0 as c_char; 256];
    jd_ut + unsafe { swe_deltat_ex(jd_ut, SEFLG_SWIEPH as i32, serr.as_mut_ptr()) }
}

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

    fn j2000_place(ra: f64, dec: f64) -> &'static str {
        let (r, d) = sph(mat3_apply(icrs_to_b1875(), unit(ra, dec)));
        constellation_at_b1875(r, d)
    }

    #[test]
    fn table_and_names_are_complete() {
        assert_eq!(rows().len(), 357);
        let mut abbrs: Vec<_> = rows().iter().map(|r| r.abbr).collect();
        abbrs.sort();
        abbrs.dedup();
        assert_eq!(abbrs.len(), 88);
        assert!(abbrs.iter().all(|a| !constellation_name(a).is_empty()));
        assert_eq!(constellation_name("Oph"), "Ophiuchus");
    }

    #[test]
    fn bright_stars_land_in_their_constellations() {
        // J2000 positions; each well inside its constellation.
        for (ra, dec, want) in [
            (263.734, 12.560, "Oph"),   // Rasalhague
            (247.352, -26.432, "Sco"),  // Antares
            (201.298, -11.161, "Vir"),  // Spica
            (152.093, 11.967, "Leo"),   // Regulus
            (68.980, 16.509, "Tau"),    // Aldebaran
            (37.955, 89.264, "UMi"),    // Polaris
            (88.793, 7.407, "Ori"),     // Betelgeuse
            (10.897, -17.987, "Cet"),   // Diphda
            (279.235, 38.784, "Lyr"),   // Vega
        ] {
            assert_eq!(j2000_place(ra, dec), want, "({ra}, {dec})");
        }
    }

    /// Random ICRS points classified by astropy's `get_constellation` (an independent
    /// implementation). `PARABOLA_CONSTELLATION_ORACLE=<tsv>` checks a bigger set.
    #[test]
    fn agrees_with_astropy() {
        let big = std::env::var("PARABOLA_CONSTELLATION_ORACLE").ok().and_then(|p| std::fs::read_to_string(p).ok());
        let txt = big.as_deref().unwrap_or(include_str!("../data/constellation_oracle_astropy.tsv"));
        let (mut n, mut bad) = (0, Vec::new());
        for l in txt.lines().filter(|l| !l.starts_with('#')) {
            let f: Vec<&str> = l.split('\t').collect();
            let (ra, dec): (f64, f64) = (f[0].parse().unwrap(), f[1].parse().unwrap());
            let p = place_icrs(unit(ra, dec));
            n += 1;
            // astropy's B1875 frame also applies J2000 annual aberration (≤ 20.5″), so a point
            // that close to a border may legitimately differ.
            if p.abbr != f[2] && p.boundary_dist_deg > 21.0 / 3600.0 {
                bad.push((ra, dec, f[2].to_string(), p.abbr, p.boundary_dist_deg));
            }
        }
        assert!(n >= 400 && bad.is_empty(), "{} of {n} differ: {:?}", bad.len(), &bad[..bad.len().min(5)]);
    }

    /// Moving less than the reported boundary distance, in any direction, never leaves the constellation.
    #[test]
    fn boundary_distance_is_never_overstated() {
        for i in 0..300 {
            let ra = (i as f64 * 137.508) % 360.0;
            let dec = ((i as f64 * 0.618_034) % 1.0 * 2.0 - 1.0).asin().to_degrees();
            let p = place_icrs(unit(ra, dec));
            let r = 0.95 * p.boundary_dist_deg;
            for k in 0..16 {
                let th = k as f64 * std::f64::consts::PI / 8.0;
                // Small step in a local tangent direction, then renormalise.
                let (d_ra, d_dec) = (r * th.cos() / dec.to_radians().cos().max(1e-6), r * th.sin());
                if (dec + d_dec).abs() >= 90.0 {
                    continue;
                }
                let q = place_icrs(unit(ra + d_ra, dec + d_dec));
                assert!(q.abbr == p.abbr || r < 1e-6, "({ra},{dec}) r={r} dir={k}: {} -> {}", p.abbr, q.abbr);
            }
        }
    }

    #[test]
    fn roman_paper_test_points() {
        // Test positions published with Roman (1987), given in B1950: precess them to B1875 first.
        let b1950 = 2_433_282.423_459_05;
        let m = mat3_mul(icrs_to_b1875(), &mat3_transpose(&gcrs_to_mean_equator_matrix(b1950, PREC, BIAS)));
        for (ra_h, dec, want) in [(9.0, 65.0, "UMa"), (23.0, -10.0, "Aqr"), (5.12, 9.12, "Ori"), (9.4555, -19.9, "Hya"), (12.8888, 22.0, "Com"), (15.6687, -12.1234, "Lib"), (19.0, -40.0, "CrA"), (6.2222, -81.1234, "Men")] {
            let (r, d) = sph(mat3_apply(&m, unit(ra_h * 15.0, dec)));
            assert_eq!(constellation_at_b1875(r, d), want, "({ra_h}h, {dec})");
        }
    }

    #[test]
    fn boundaries_separate_neighbours_and_distances_are_sane() {
        let segs = segments();
        assert!(segs.len() > 500);
        assert!(segs.iter().any(|s| (s.a == "Oph" && s.b == "Sco") || (s.a == "Sco" && s.b == "Oph")));
        // Antares sits about 2.5° from the Ophiuchus/Scorpius border… within a few degrees anyway.
        let p = place_icrs(unit(247.352, -26.432));
        assert_eq!(p.abbr, "Sco");
        assert!(p.boundary_dist_deg > 0.0 && p.boundary_dist_deg < 5.0, "{}", p.boundary_dist_deg);
    }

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
