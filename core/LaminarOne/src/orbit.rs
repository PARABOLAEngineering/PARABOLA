//! Osculating Kepler elements and distance limits (`swe_get_orbital_elements`,
//! `swe_orbit_max_min_true_distance`).
//!
//! Clean-room (Apache-2.0): two-body formulae from the published literature; conventions (masses,
//! units, frame) from the programmer's manual and from calling the public functions of the reference.

use std::os::raw::{c_char, c_int};

use crate::astrometry::{calc_internal, write_c_err, GM_EARTH_MOON_OSC, GM_SUN_AU3_D2, NODAPS_PLMASS};
use crate::bindings::*;
use crate::blob::ensure_auto_mounted;

/// Daily motion (degrees) of a massless body at 1 AU (Gauss).
const GAUSS_DEG_PER_DAY: f64 = 0.985_607_668_6;
const SIDEREAL_YEAR: f64 = 365.256_36;
const TROPICAL_YEAR: f64 = 365.242_189;
/// General precession in longitude, revolutions per tropical year.
const PRECESSION_REV_PER_YEAR: f64 = 50.287_961_95 / 1_296_000.0;
const SEFLG_ORBEL_AA: u32 = SEFLG_TOPOCTR;

struct Ellipse {
    a: f64,
    e: f64,
    incl: f64,
    node: f64,
    peri: f64,
    /// Eccentric anomaly now.
    ecc_anomaly: f64,
    /// Unit vectors towards the periapsis and 90 degrees ahead of it.
    p: [f64; 3],
    q: [f64; 3],
}

impl Ellipse {
    fn at(&self, ecc: f64) -> [f64; 3] {
        let (s, c) = ecc.sin_cos();
        let (x, y) = (self.a * (c - self.e), self.a * (1.0 - self.e * self.e).sqrt() * s);
        std::array::from_fn(|k| x * self.p[k] + y * self.q[k])
    }
}

fn dot(a: [f64; 3], b: [f64; 3]) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

fn cross(a: [f64; 3], b: [f64; 3]) -> [f64; 3] {
    [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
}

/// Sun-to-planet mass ratio; the Earth stands for the Earth-Moon barycentre.
fn inverse_mass(ipl: u32) -> Option<f64> {
    const ORDER: [u32; 9] = [SE_MERCURY, SE_VENUS, SE_EARTH, SE_MARS, SE_JUPITER, SE_SATURN, SE_URANUS, SE_NEPTUNE, SE_PLUTO];
    ORDER.iter().position(|&p| p == ipl).map(|i| NODAPS_PLMASS[i])
}

/// Geometric state in the mean ecliptic and equinox J2000.
fn state(tjd_et: f64, ipl: i32, center: u32) -> Result<([f64; 3], [f64; 3]), String> {
    let flags = SEFLG_SWIEPH | SEFLG_J2000 | SEFLG_XYZ | SEFLG_TRUEPOS | SEFLG_NONUT | SEFLG_SPEED | center;
    let body = |p: i32| calc_internal(tjd_et, false, p, flags as i32).map(|(x, _)| x);
    let mut x = body(ipl)?;
    if ipl == SE_EARTH as i32 {
        // Earth-Moon barycentre: the Earth plus the Moon's share of the geocentric Moon.
        let geo = flags & !(SEFLG_HELCTR | SEFLG_BARYCTR);
        let moon = calc_internal(tjd_et, false, SE_MOON as i32, geo as i32)?.0;
        for k in 0..6 {
            x[k] += moon[k] / (1.0 + crate::astrometry::EARTH_MOON_MRAT);
        }
    }
    Ok(([x[0], x[1], x[2]], [x[3], x[4], x[5]]))
}

fn ellipse(tjd_et: f64, ipl: i32, iflag: u32) -> Result<Ellipse, String> {
    let p = ipl as u32;
    if ipl < 0 || matches!(p, SE_SUN | SE_MEAN_NODE..=SE_OSCU_APOG | SE_INTP_APOG | SE_INTP_PERG) {
        return Err(format!("error in swe_get_orbital_elements(): object {ipl} not valid"));
    }
    let moon = p == SE_MOON;
    let (mut r, mut v) = state(tjd_et, ipl, if moon { 0 } else { SEFLG_HELCTR })?;
    let dist = dot(r, r).sqrt();
    let mut mu = if moon {
        GM_EARTH_MOON_OSC
    } else {
        GM_SUN_AU3_D2 * (1.0 + inverse_mass(p).map_or(0.0, |m| 1.0 / m))
    };
    if !moon && iflag & SEFLG_ORBEL_AA != 0 {
        // Astronomical Almanac: the masses of all planets nearer to the Sun count as well.
        for q in [SE_MERCURY, SE_VENUS, SE_EARTH, SE_MARS, SE_JUPITER, SE_SATURN, SE_URANUS, SE_NEPTUNE, SE_PLUTO] {
            let inner = q != p && {
                let (x, _) = state(tjd_et, q as i32, SEFLG_HELCTR)?;
                dot(x, x).sqrt() < dist
            };
            if inner {
                mu += GM_SUN_AU3_D2 / inverse_mass(q).unwrap_or(f64::INFINITY);
            }
        }
    } else if iflag & SEFLG_BARYCTR != 0 && dist > 6.0 {
        (r, v) = state(tjd_et, ipl, SEFLG_BARYCTR)?; // beyond Jupiter only
    }
    let rr = dot(r, r).sqrt();
    let h = cross(r, v);
    let hh = dot(h, h);
    let a = 1.0 / (2.0 / rr - dot(v, v) / mu);
    let e = (1.0 - hh / (mu * a)).max(0.0).sqrt();
    if !(a > 0.0 && e < 1.0) {
        return Err(format!("the orbit of object {ipl} is not an ellipse at JD {tjd_et}"));
    }
    let incl = h[0].hypot(h[1]).atan2(h[2]);
    let node = h[0].atan2(-h[1]);
    let (e_sin, e_cos) = (dot(r, v) / (mu * a).sqrt(), 1.0 - rr / a); // e sin E, e cos E
    let ecc_anomaly = e_sin.atan2(e_cos);
    let nu = ((1.0 - e * e).sqrt() * e_sin).atan2(e_cos - e * e);
    let (sn, cn) = node.sin_cos();
    let (si, ci) = incl.sin_cos();
    let u = (r[2] * si + (r[1] * cn - r[0] * sn) * ci).atan2(r[0] * cn + r[1] * sn); // argument of latitude
    let peri = u - nu;
    let axis = |w: f64| {
        let (sw, cw) = w.sin_cos();
        [cn * cw - sn * sw * ci, sn * cw + cn * sw * ci, sw * si]
    };
    let quarter = std::f64::consts::FRAC_PI_2;
    Ok(Ellipse { a, e, incl, node, peri, ecc_anomaly, p: axis(peri), q: axis(peri + quarter) })
}

fn elements(tjd_et: f64, ipl: i32, iflag: u32) -> Result<[f64; 17], String> {
    let el = ellipse(tjd_et, ipl, iflag)?;
    let deg = |x: f64| crate::compat::degnorm(x.to_degrees());
    let ea = el.ecc_anomaly;
    let nu = ((1.0 - el.e * el.e).sqrt() * ea.sin()).atan2(ea.cos() - el.e);
    let mean_anomaly = crate::compat::degnorm((ea - el.e * ea.sin()).to_degrees());
    let a15 = el.a.powf(1.5);
    let (motion, period) = if ipl == SE_MOON as i32 {
        let n = (GM_EARTH_MOON_OSC.sqrt() / a15).to_degrees();
        (n, 360.0 / n / TROPICAL_YEAR)
    } else {
        (GAUSS_DEG_PER_DAY / a15, a15 * SIDEREAL_YEAR / TROPICAL_YEAR)
    };
    let varpi = el.node + el.peri;
    Ok([
        el.a,
        el.e,
        el.incl.to_degrees(),
        deg(el.node),
        deg(el.peri),
        deg(varpi),
        mean_anomaly,
        deg(nu),
        deg(ea),
        crate::compat::degnorm(varpi.to_degrees() + mean_anomaly),
        period,
        motion,
        1.0 / (1.0 / period + PRECESSION_REV_PER_YEAR),
        if ipl == SE_EARTH as i32 { 0.0 } else { 360.0 / (GAUSS_DEG_PER_DAY - motion) },
        tjd_et - mean_anomaly / motion, // the last passage
        el.a * (1.0 - el.e),
        el.a * (1.0 + el.e),
    ])
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_get_orbital_elements(
    tjd_et: f64,
    ipl: c_int,
    iflag: c_int,
    dret: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if !tjd_et.is_finite() || dret.is_null() {
        write_c_err(serr, "Invalid parameter in swe_get_orbital_elements");
        return -1;
    }
    ensure_auto_mounted(None);
    match elements(tjd_et, ipl, iflag as u32) {
        Ok(x) => {
            unsafe { std::ptr::copy_nonoverlapping(x.as_ptr(), dret, x.len()) };
            0
        }
        Err(msg) => {
            write_c_err(serr, &msg);
            -1
        }
    }
}

/// Smallest (`sign = 1`) or largest (`-1`) distance between any point of one ellipse and any of the other.
fn extreme_distance(a: &Ellipse, b: &Ellipse, sign: f64) -> f64 {
    const N: usize = 72;
    let step = std::f64::consts::TAU / N as f64;
    let f = |x: f64, y: f64| {
        let (p, q) = (a.at(x), b.at(y));
        let d = [p[0] - q[0], p[1] - q[1], p[2] - q[2]];
        sign * dot(d, d)
    };
    let grid: Vec<f64> = (0..N * N).map(|i| f((i / N) as f64 * step, (i % N) as f64 * step)).collect();
    let mut best = f64::INFINITY;
    for i in 0..N * N {
        let (r, c) = (i / N, i % N);
        let lowest = [N - 1, 0, 1].iter().all(|dr| {
            [N - 1, 0, 1].iter().all(|dc| grid[(r + dr) % N * N + (c + dc) % N] >= grid[i])
        });
        if !lowest {
            continue;
        }
        // Walk downhill on a grid that shrinks whenever no neighbour is better.
        let (mut x, mut y, mut val, mut h) = (r as f64 * step, c as f64 * step, grid[i], step / 2.0);
        while h > 1e-9 {
            let next = (0..9)
                .map(|k| (x + (k / 3) as f64 * h - h, y + (k % 3) as f64 * h - h))
                .map(|(p, q)| (f(p, q), p, q))
                .min_by(|m, n| m.0.total_cmp(&n.0));
            match next {
                Some((v, p, q)) if v < val => (val, x, y) = (v, p, q),
                _ => h /= 2.0,
            }
        }
        best = best.min(val);
    }
    (sign * best).max(0.0).sqrt()
}

fn distances(tjd_et: f64, ipl: i32, iflag: u32) -> Result<[f64; 3], String> {
    let moon = ipl == SE_MOON as i32;
    let sun = ipl == SE_SUN as i32;
    let helio = iflag & (SEFLG_HELCTR | SEFLG_BARYCTR) != 0;
    let el = ellipse(tjd_et, if sun { SE_EARTH as i32 } else { ipl }, iflag)?;
    let (max, min) = if moon || sun || helio {
        (el.a * (1.0 + el.e), el.a * (1.0 - el.e))
    } else {
        let emb = ellipse(tjd_et, SE_EARTH as i32, iflag)?;
        (extreme_distance(&el, &emb, -1.0), extreme_distance(&el, &emb, 1.0))
    };
    let center = if helio && !moon && !sun { SEFLG_HELCTR } else { 0 };
    let now = if ipl == SE_EARTH as i32 && center == 0 {
        0.0
    } else {
        let flags = SEFLG_SWIEPH | SEFLG_TRUEPOS | center;
        calc_internal(tjd_et, false, ipl, flags as i32)?.0[2]
    };
    Ok([max, min, now])
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_orbit_max_min_true_distance(
    tjd_et: f64,
    ipl: c_int,
    iflag: c_int,
    dmax: *mut f64,
    dmin: *mut f64,
    dtrue: *mut f64,
    serr: *mut c_char,
) -> c_int {
    if !tjd_et.is_finite() || dmax.is_null() || dmin.is_null() || dtrue.is_null() {
        write_c_err(serr, "Invalid parameter in swe_orbit_max_min_true_distance");
        return -1;
    }
    ensure_auto_mounted(None);
    match distances(tjd_et, ipl, iflag as u32) {
        Ok([max, min, now]) => {
            unsafe { (*dmax, *dmin, *dtrue) = (max, min, now) };
            0
        }
        Err(msg) => {
            write_c_err(serr, &msg);
            -1
        }
    }
}
