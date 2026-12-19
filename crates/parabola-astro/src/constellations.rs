//! Which IAU constellation a position is in.
//!
//! IAU boundaries (Delporte 1930) are arcs of constant RA and Dec in the mean equator and
//! equinox of B1875.0. A position is rotated to B1875.0 and looked up in Roman (1987),
//! CDS VI/42, as shipped by astropy (BSD-3).

use std::ffi::c_char;
use std::sync::OnceLock;

use laminar_one::bindings::{
    SEFLG_SWIEPH, SEMOD_BIAS_IAU2006, SEMOD_NUT_IAU_2000B, SEMOD_PREC_VONDRAK_2011, swe_deltat_ex,
};
use laminar_one::frames::{
    Mat3, compute_nutation_rad, gcrs_to_mean_equator_matrix, mat3_apply, mat3_mul, mat3_transpose, mean_obliquity_rad,
    nutation_matrix,
};
use serde::{Deserialize, Serialize};

const BOUNDS: &str = include_str!("../data/constellation_bounds_roman87.dat");
const NAMES: &str = include_str!("../data/constellation_names.dat");

/// B1875.0 in TT, the epoch of the IAU boundaries.
pub const JD_B1875_TT: f64 = 2_405_889.258_550_475;
pub(crate) const PREC: i32 = SEMOD_PREC_VONDRAK_2011 as i32;
pub(crate) const BIAS: i32 = SEMOD_BIAS_IAU2006 as i32;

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

pub(crate) fn cref(abbr: &str) -> ConstellationRef {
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

pub(crate) fn icrs_to_b1875() -> &'static Mat3 {
    static M: OnceLock<Mat3> = OnceLock::new();
    M.get_or_init(|| gcrs_to_mean_equator_matrix(JD_B1875_TT, PREC, BIAS))
}

pub(crate) fn unit(ra_deg: f64, dec_deg: f64) -> [f64; 3] {
    let (sr, cr) = ra_deg.to_radians().sin_cos();
    let (sd, cd) = dec_deg.to_radians().sin_cos();
    [cd * cr, cd * sr, sd]
}

pub(crate) fn sph(v: [f64; 3]) -> (f64, f64) {
    let r = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).sqrt();
    (v[1].atan2(v[0]).to_degrees().rem_euclid(360.0), (v[2] / r).clamp(-1.0, 1.0).asin().to_degrees())
}

/// ICRS → true equator and equinox of date (precession, nutation and frame bias).
/// Angle on the sphere between two `(longitude, latitude)` places, in degrees.
pub(crate) fn sky_separation_deg(a: (f64, f64), b: (f64, f64)) -> f64 {
    let at = |p: (f64, f64)| laminar_one::sidereal::SphericalPosition {
        longitude: p.0.to_radians(),
        latitude: p.1.to_radians(),
        distance: 1.0,
    };
    at(a).angular_separation(at(b)).to_degrees()
}

pub(crate) fn icrs_to_true_of_date(jd_tt: f64) -> Mat3 {
    let eps = mean_obliquity_rad(jd_tt, PREC);
    let (dpsi, deps) = compute_nutation_rad(jd_tt, SEMOD_NUT_IAU_2000B as i32, PREC);
    mat3_mul(&nutation_matrix(eps, dpsi, deps), &gcrs_to_mean_equator_matrix(jd_tt, PREC, BIAS))
}

/// One boundary arc in B1875.0: constant Dec (`ra` varies) or constant RA (`dec` varies).
pub(crate) struct Seg {
    pub(crate) const_dec: bool,
    pub(crate) fixed: f64,
    pub(crate) lo: f64,
    pub(crate) hi: f64,
    pub(crate) a: &'static str,
    pub(crate) b: &'static str,
}

/// Every boundary arc, recovered from the band table: each lies on a table RA or Dec line.
pub(crate) fn segments() -> &'static [Seg] {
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

pub(crate) fn place_icrs(icrs: [f64; 3]) -> ConstellationPlacement {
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


pub(crate) fn jd_tt(jd_ut: f64) -> f64 {
    let mut serr = [0 as c_char; 256];
    jd_ut + unsafe { swe_deltat_ex(jd_ut, SEFLG_SWIEPH as i32, serr.as_mut_ptr()) }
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

}
