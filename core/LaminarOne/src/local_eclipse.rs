//! Eclipses and occultations seen from one place, and where on Earth they are greatest:
//! `swe_sol_eclipse_{how,where,when_loc}`, `swe_lun_eclipse_{how,when_loc}`,
//! `swe_lun_occult_{where,when_glob,when_loc}`.
//!
//! Clean-room (Apache-2.0). Geometry: Explanatory Supplement to the Astronomical Almanac, eclipse
//! chapter (Besselian elements, shared with `eclipse.rs`); local circumstances come straight from the
//! topocentric directions of the two bodies. Conventions of the results: the programmer's manual and
//! calls of the reference library's public functions.

use std::f64::consts::TAU;
use std::os::raw::{c_char, c_int};

use crate::astrometry::{swe_pheno_ut, swe_sidtime, write_c_err, AU_KM};
use crate::bindings::*;
use crate::blob::ensure_auto_mounted;
use crate::eclipse::*;
use crate::houses::{swe_azalt, swe_rise_trans};
use crate::saros_table::{SAROS_LUNAR, SAROS_SOLAR};

/// The Moon's radius for contacts of the outer limb, and the smaller one that fills its valleys,
/// which total phases need (as in NASA's catalogues).
const MOON_KM: f64 = 1738.15;
const MOON_UMBRA_KM: f64 = 0.99916 * MOON_KM;
/// Mean rotation of the Earth, radians per day of UT.
const EARTH_SPIN: f64 = TAU * 1.002_737_909_350_795;
const NO_SAROS: f64 = -99_999_999.0;
const AU_PER_ER: f64 = EARTH_A_KM / AU_KM;

type Attr = [f64; 20];

/// Geocentric position (Earth radii) of a place, in axes turning with the Earth.
pub(crate) fn site_vector(geopos: &[f64; 3]) -> [f64; 3] {
    let (sl, cl) = geopos[0].to_radians().sin_cos();
    let (sb, cb) = geopos[1].to_radians().sin_cos();
    let c = 1.0 / (1.0 - EARTH_E2 * sb * sb).sqrt();
    let h = geopos[2] / 1000.0 / EARTH_A_KM;
    [(c + h) * cb * cl, (c + h) * cb * sl, (c * (1.0 - EARTH_E2) + h) * sb]
}

pub(crate) fn gast_rad(t_ut: f64) -> f64 {
    (unsafe { swe_sidtime(t_ut) } * 15.0).to_radians()
}

fn turn(v: [f64; 3], angle: f64) -> [f64; 3] {
    let (s, c) = angle.sin_cos();
    [v[0] * c - v[1] * s, v[0] * s + v[1] * c, v[2]]
}

fn angle_between(a: [f64; 3], b: [f64; 3]) -> f64 {
    let c = [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
    norm3(c).atan2(dot3(a, b))
}

/// Topocentric apparent sizes and separation, radians.
#[derive(Clone, Copy)]
struct Discs {
    sep: f64,
    body: f64,
    moon: f64,
    moon_umbra: f64,
    dir: [f64; 3],
    moon_dir: [f64; 3],
}

fn discs(body: &Body, b: [f64; 3], m: [f64; 3], site_er: [f64; 3]) -> Discs {
    let top = |p: [f64; 3]| std::array::from_fn::<f64, 3, _>(|k| p[k] - site_er[k] * AU_PER_ER);
    let (b, m) = (top(b), top(m));
    let size = |km: f64, p: [f64; 3]| (km / AU_KM / norm3(p)).min(1.0).asin();
    Discs {
        sep: angle_between(b, m),
        body: size(body.radius_km, b),
        // A star is never partly covered: one radius for all its contacts.
        moon: size(if body.radius_km > 0.0 { MOON_KM } else { MOON_UMBRA_KM }, m),
        moon_umbra: size(MOON_UMBRA_KM, m),
        dir: b,
        moon_dir: m,
    }
}

impl Discs {
    /// Total, annular, partial or 0.
    fn kind(&self) -> u32 {
        if self.sep >= self.body + self.moon {
            0
        } else if self.sep > (self.body - self.moon_umbra).abs() {
            SE_ECL_PARTIAL
        } else if self.moon_umbra >= self.body {
            SE_ECL_TOTAL
        } else {
            SE_ECL_ANNULAR
        }
    }

    /// Covered fraction of the body's disc; the ratio of the disc areas when one lies inside the other.
    fn obscuration(&self) -> f64 {
        let (d, r, s) = (self.sep, self.body, self.moon);
        if r == 0.0 || d >= r + s {
            return if d < s { 1.0 } else { 0.0 };
        }
        if d <= (r - s).abs() {
            return (s / r).powi(2);
        }
        let a = ((d * d + r * r - s * s) / (2.0 * d * r)).clamp(-1.0, 1.0).acos();
        let b = ((d * d + s * s - r * r) / (2.0 * d * s)).clamp(-1.0, 1.0).acos();
        (r * r * (a - a.sin() * a.cos()) + s * s * (b - b.sin() * b.cos())) / (std::f64::consts::PI * r * r)
    }
}

/// Azimuth, true and apparent altitude (degrees) of an equatorial direction.
fn horizontal(t_ut: f64, geopos: &[f64; 3], v: [f64; 3]) -> [f64; 3] {
    let eq = [v[1].atan2(v[0]).to_degrees().rem_euclid(360.0), v[2].atan2(v[0].hypot(v[1])).to_degrees(), 1.0];
    let mut out = [0.0; 3];
    unsafe { swe_azalt(t_ut, SE_EQU2HOR as c_int, geopos.as_ptr(), 0.0, 10.0, eq.as_ptr(), out.as_mut_ptr()) };
    out
}

// ---------------------------------------------------------------------------------------
// Where the shadow is
// ---------------------------------------------------------------------------------------

struct Place {
    /// `SE_ECL_CENTRAL` or `NONCENTRAL` with the type; 0 when no shadow touches the Earth.
    flags: u32,
    geopos: [f64; 3],
    /// Width of the core shadow there (km, negative for a total phase).
    core_km: f64,
}

/// The point on the shadow axis, or the point of the Earth's limb nearest to it.
fn shadow_place(t_ut: f64, body: &Body, ephe: i32) -> Result<(Place, SolarSample), String> {
    let s = solar_sample(t_ut, body, ephe)?;
    let (sd, cd) = s.d.sin_cos();
    let a = 1.0 + EARTH_EP2 * sd * sd;
    let disc = (EARTH_EP2 * s.y * cd * sd).powi(2)
        - a * (s.x * s.x + s.y * s.y * (1.0 + EARTH_EP2 * cd * cd) - 1.0);
    let central = disc >= 0.0;
    let (xi, eta) = if central {
        (s.x, s.y)
    } else {
        // Nearest point of the outline ellipse (axes 1 and b) by Newton's method.
        let b = (1.0 - EARTH_E2 * cd * cd).sqrt();
        let mut w = (s.y / b).atan2(s.x);
        for _ in 0..8 {
            let (sw, cw) = w.sin_cos();
            let g = s.x * sw - b * s.y * cw - (1.0 - b * b) * sw * cw;
            let dg = s.x * cw + b * s.y * sw - (1.0 - b * b) * (cw * cw - sw * sw);
            w -= g / dg;
        }
        (w.cos(), b * w.sin())
    };
    let zeta = (-EARTH_EP2 * eta * cd * sd + disc.max(0.0).sqrt()) / a;
    let miss = (s.x - xi).hypot(s.y - eta);
    let l2 = s.l2 - zeta * s.tan_f2;
    let flags = if central {
        SE_ECL_CENTRAL | if l2 < 0.0 { SE_ECL_TOTAL } else { SE_ECL_ANNULAR }
    } else if miss < l2.abs() {
        SE_ECL_NONCENTRAL | if l2 < 0.0 { SE_ECL_TOTAL } else { SE_ECL_ANNULAR }
    } else if miss < s.l1 - zeta * s.tan_f1 {
        SE_ECL_NONCENTRAL | SE_ECL_PARTIAL
    } else {
        0
    };
    let p: [f64; 3] = std::array::from_fn(|k| xi * s.ijk[0][k] + eta * s.ijk[1][k] + zeta * s.ijk[2][k]);
    let lon = wrap180((p[1].atan2(p[0]) - gast_rad(t_ut)).to_degrees());
    let lat = p[2].atan2(p[0].hypot(p[1]) * (1.0 - EARTH_E2)).to_degrees();
    Ok((Place { flags, geopos: [lon, lat, 0.0], core_km: 2.0 * l2 * EARTH_A_KM }, s))
}

/// Series and member of the saros of the eclipse at a new or full moon.
fn saros(t_ut: f64, lunar: bool) -> (f64, f64) {
    let (table, phase) = if lunar { (&SAROS_LUNAR, 0.5) } else { (&SAROS_SOLAR, 0.0) };
    let k = ((t_ut - MEAN_NEW_MOON_EPOCH) / SYNODIC_MONTH - phase).round() as i32;
    for (series, &(first, members)) in table.iter().enumerate() {
        let n = (k - first) / 223;
        if k >= first && (k - first) % 223 == 0 && n < members as i32 {
            return (series as f64, (n + 1) as f64);
        }
    }
    (NO_SAROS, NO_SAROS)
}

/// Local type and attributes at one moment; `place` is where the shadow is then.
fn local_attributes(
    t_ut: f64,
    body: &Body,
    geopos: &[f64; 3],
    place: &Place,
    s: &SolarSample,
    ephe: i32,
) -> Result<(u32, Attr), String> {
    let (b, m) = body.with_moon(t_ut, ephe)?;
    let site = turn(site_vector(geopos), gast_rad(t_ut));
    let d = discs(body, b, m, site);
    let kind = d.kind();
    let hor = horizontal(t_ut, geopos, d.dir);
    let mut a = [0.0; 20];
    if body.radius_km > 0.0 {
        a[0] = (d.body + d.moon - d.sep) / (2.0 * d.body);
        a[1] = d.moon_umbra / d.body;
    } else {
        a[0] = if kind != 0 { 1.0 } else { 0.0 };
    }
    a[2] = d.obscuration();
    a[3] = place.core_km;
    a[4..7].copy_from_slice(&hor);
    a[7] = d.sep.to_degrees();
    if body.is_sun() {
        a[8] = if kind & (SE_ECL_TOTAL | SE_ECL_ANNULAR) != 0 && place.flags & SE_ECL_CENTRAL != 0 {
            a[1]
        } else {
            let [xi, eta, zeta] = s.ijk.map(|e| dot3(site, e));
            let (l1, l2) = (s.l1 - zeta * s.tan_f1, s.l2 - zeta * s.tan_f2);
            (l1 - (s.x - xi).hypot(s.y - eta)) / (l1 + l2)
        };
        (a[9], a[10]) = saros(t_ut, false);
    }
    Ok((kind, a))
}

/// `swe_*_eclipse_how` for the Sun or an occulted body: 0 when nothing is to be seen.
fn how(t_ut: f64, body: &Body, geopos: &[f64; 3], ephe: i32) -> Result<(u32, Attr), String> {
    let (place, s) = shadow_place(t_ut, body, ephe)?;
    let (kind, mut a) = local_attributes(t_ut, body, geopos, &place, &s, ephe)?;
    if kind == 0 || a[6] <= 0.0 {
        a[..4].fill(0.0);
        a[8..11].fill(0.0);
        return Ok((0, a));
    }
    Ok((place.flags & (SE_ECL_CENTRAL | SE_ECL_NONCENTRAL) | kind | SE_ECL_VISIBLE, a))
}

// ---------------------------------------------------------------------------------------
// Local search
// ---------------------------------------------------------------------------------------

/// Geocentric vectors over one conjunction, as Chebyshev series.
struct Track<'a> {
    body: &'a Body,
    b: [Cheb; 3],
    m: [Cheb; 3],
    site: [f64; 3],
    mid: f64,
    gast_mid: f64,
}

impl<'a> Track<'a> {
    fn build(mid: f64, body: &'a Body, geopos: &[f64; 3], ephe: i32) -> Result<Self, String> {
        let mut v = [[0.0; NCH]; 6];
        for k in 0..NCH {
            let (b, m) = body.with_moon(mid + HALF_WINDOW_D * Cheb::node(k), ephe)?;
            for c in 0..3 {
                v[c][k] = b[c];
                v[c + 3][k] = m[c];
            }
        }
        let fit = |c: usize| Cheb::fit(&v[c], mid, HALF_WINDOW_D);
        Ok(Self {
            body,
            b: [fit(0), fit(1), fit(2)],
            m: [fit(3), fit(4), fit(5)],
            site: site_vector(geopos),
            mid,
            gast_mid: gast_rad(mid),
        })
    }

    fn discs(&self, t: f64) -> Discs {
        let site = turn(self.site, self.gast_mid + (t - self.mid) * EARTH_SPIN);
        discs(self.body, self.b.map(|c| c.val(t)), self.m.map(|c| c.val(t)), site)
    }
}

#[derive(Clone, Copy)]
struct LocalEvent {
    flags: u32,
    tret: [f64; 10],
    attr: Attr,
}

/// Rising (or setting) of the lower limb between two moments, else 0.
fn horizon_event(body: &Body, rise: bool, from: f64, to: f64, geopos: &[f64; 3], ephe: i32) -> f64 {
    let star = std::ffi::CString::new(body.star.as_str()).unwrap_or_default();
    let star_ptr = if body.star.is_empty() { std::ptr::null() } else { star.as_ptr() };
    let event = if rise { SE_CALC_RISE } else { SE_CALC_SET } | SE_BIT_DISC_BOTTOM;
    let mut t = 0.0;
    let rc = unsafe {
        swe_rise_trans(
            from, body.ipl, star_ptr, ephe, event as c_int, geopos.as_ptr(), 0.0, 0.0, &mut t, std::ptr::null_mut(),
        )
    };
    if rc >= 0 && t > from && t < to { t } else { 0.0 }
}

/// When the maximum comes before the rising (`tret[i]`) or after the setting (`tret[i + 1]`), the
/// greatest phase to be seen is at that moment. False if the maximum stays out of sight.
fn move_into_view(tret: &mut [f64; 10], i: usize, flags: u32) -> bool {
    let (rise, set) = (tret[i], tret[i + 1]);
    if set != 0.0 && set < tret[0] {
        tret[0] = set;
    } else if rise > tret[0] {
        tret[0] = rise;
    } else {
        return flags & SE_ECL_MAX_VISIBLE != 0;
    }
    true
}

fn local_event(
    t_conj: f64,
    body: &Body,
    geopos: &[f64; 3],
    ephe: i32,
    visible_max: bool,
) -> Result<Option<LocalEvent>, String> {
    let track = Track::build(t_conj, body, geopos, ephe)?;
    let (lo, hi) = (t_conj - HALF_WINDOW_D, t_conj + HALF_WINDOW_D);
    let sep = |t: f64| track.discs(t).sep;
    const STEPS: usize = 48;
    let step = (hi - lo) / STEPS as f64;
    let coarse = (1..STEPS).map(|i| lo + i as f64 * step).min_by(|a, b| sep(*a).total_cmp(&sep(*b)));
    let Some(coarse) = coarse else { return Ok(None) };
    let (t_max, _) = golden_min(&sep, coarse - step, coarse + step);
    let outer = |t: f64| {
        let d = track.discs(t);
        d.sep - d.body - d.moon
    };
    let inner = |t: f64| {
        let d = track.discs(t);
        d.sep - (d.body - d.moon_umbra).abs()
    };
    if outer(t_max) >= 0.0 {
        return Ok(None);
    }
    let mut tret = [0.0; 10];
    tret[0] = t_max;
    tret[1] = bisect(&outer, lo, t_max).unwrap_or(lo);
    tret[4] = bisect(&outer, t_max, hi).unwrap_or(hi);
    if inner(t_max) < 0.0 {
        tret[2] = bisect(&inner, tret[1].min(t_max), t_max).unwrap_or(tret[1]);
        tret[3] = bisect(&inner, t_max, tret[4]).unwrap_or(tret[4]);
    }

    let up = |t: f64| horizontal(t, geopos, track.discs(t).dir)[2] > 0.0;
    let mut flags = 0;
    for (i, bit) in [
        (0, SE_ECL_MAX_VISIBLE),
        (1, SE_ECL_1ST_VISIBLE),
        (2, SE_ECL_2ND_VISIBLE),
        (3, SE_ECL_3RD_VISIBLE),
        (4, SE_ECL_4TH_VISIBLE),
    ] {
        if tret[i] != 0.0 && up(tret[i]) {
            flags |= bit;
        }
    }
    let throughout = SE_ECL_1ST_VISIBLE | SE_ECL_MAX_VISIBLE | SE_ECL_4TH_VISIBLE;
    if flags & throughout != throughout {
        tret[5] = horizon_event(body, true, tret[1], tret[4], geopos, ephe);
        tret[6] = horizon_event(body, false, tret[1], tret[4], geopos, ephe);
    }
    if flags == 0 {
        return Ok(None);
    }
    flags |= SE_ECL_VISIBLE;
    if visible_max && !move_into_view(&mut tret, 5, flags) {
        return Ok(None);
    }
    let (place, s) = shadow_place(tret[0], body, ephe)?;
    let (kind, attr) = local_attributes(tret[0], body, geopos, &place, &s, ephe)?;
    Ok(Some(LocalEvent { flags: flags | kind | place.flags & SE_ECL_NONCENTRAL, tret, attr }))
}

// ---------------------------------------------------------------------------------------
// Conjunctions of the Moon with any body
// ---------------------------------------------------------------------------------------

/// Walks the Moon's conjunctions with `body`; `Ok(Err(t))` is the closest approach of a single try.
fn search_conjunctions<E>(
    tjd_start: f64,
    backward: c_int,
    body: &Body,
    ephe: i32,
    eval: impl Fn(f64) -> Result<Option<E>, String>,
    ge_of: impl Fn(&E) -> f64,
    accept: impl Fn(&E) -> bool,
) -> Result<Result<E, f64>, String> {
    let dir = if backward as u32 & !SE_ECL_ONE_TRY != 0 { -1.0 } else { 1.0 };
    let one_try = backward as u32 & SE_ECL_ONE_TRY != 0;
    let moon = Body { ipl: SE_MOON as i32, star: String::new(), radius_km: 0.0 };
    let offset = |t: f64| -> Result<(f64, f64), String> {
        let (b, m) = (body.position(t, ephe)?, moon.position(t, ephe)?);
        Ok((b[0] - m[0], (b[1] - m[1]).abs()))
    };
    if !body.star.is_empty() {
        let lat = body.position(tjd_start, ephe)?[1];
        if lat.abs() > 7.0 {
            return Err(format!("occultation never occurs: star {} has ecl. lat. {lat:.1}", body.star));
        }
    }
    let mut t = tjd_start - dir;
    for _ in 0..400_000 {
        // Next conjunction in longitude, then refined.
        let ahead = (dir * offset(t)?.0).rem_euclid(360.0);
        t += dir * ahead / MOON_RATE;
        let mut lat = 0.0;
        for _ in 0..12 {
            let (d, l) = offset(t)?;
            lat = l;
            let d = wrap180(d);
            t += d / MOON_RATE;
            if d.abs() < 1e-4 {
                break;
            }
        }
        if lat < LAT_LIMIT_DEG {
            if let Some(ev) = eval(t)? {
                if dir * (ge_of(&ev) - tjd_start) > START_MARGIN_D && accept(&ev) {
                    return Ok(Ok(ev));
                }
            }
        }
        if one_try && dir * (t - tjd_start) > 0.0 {
            let sep = |t: f64| body.with_moon(t, ephe).map_or(f64::INFINITY, |(b, m)| angle_between(b, m));
            return Ok(Err(golden_min(&sep, t - 0.4, t + 0.4).0));
        }
        t += dir * 20.0;
    }
    Err("no occultation found within the search horizon".to_string())
}

/// Mean daily motion of the Moon, degrees.
const MOON_RATE: f64 = 13.176_396;

/// The occulted body from the arguments of the occultation functions.
unsafe fn body_arg(tjd_ut: f64, ipl: c_int, star: *const c_char, ephe: i32) -> Result<Body, String> {
    let name = if star.is_null() { String::new() } else { unsafe { std::ffi::CStr::from_ptr(star) }.to_string_lossy().into_owned() };
    if !name.trim().is_empty() {
        let row = crate::compat::old_lookup(&name).ok_or_else(|| format!("star {name} not found"))?;
        return Ok(Body { ipl, star: format!(",{}", row.key), radius_km: 0.0 });
    }
    if ipl == SE_SUN as i32 {
        return Ok(Body::sun());
    }
    let p = ipl as u32;
    if ipl < 0 || matches!(p, SE_MOON | SE_MEAN_NODE..=SE_EARTH | SE_INTP_APOG | SE_INTP_PERG) {
        return Err(format!("the Moon cannot occult body {ipl}"));
    }
    let (mut attr, mut err) = ([0.0; 20], [0 as c_char; 256]);
    if unsafe { swe_pheno_ut(tjd_ut, ipl, ephe, attr.as_mut_ptr(), err.as_mut_ptr()) } < 0 {
        return Err(unsafe { std::ffi::CStr::from_ptr(err.as_ptr()) }.to_string_lossy().into_owned());
    }
    let mut body = Body { ipl, star: String::new(), radius_km: 0.0 };
    let dist = body.position(tjd_ut, ephe)?[2];
    body.radius_km = (attr[3] / 2.0).to_radians().sin() * dist * AU_KM;
    Ok(body)
}

// ---------------------------------------------------------------------------------------
// C interface
// ---------------------------------------------------------------------------------------

pub(crate) unsafe fn geopos_arg(geopos: *const f64) -> Result<[f64; 3], String> {
    if geopos.is_null() {
        return Err("Null geopos pointer".to_string());
    }
    let g = unsafe { [*geopos, *geopos.add(1), *geopos.add(2)] };
    if !g.iter().all(|v| v.is_finite()) || g[1].abs() > 90.0 || !(-500.0..=25_000.0).contains(&g[2]) {
        return Err(format!("invalid geographic position {}, {}, {}", g[0], g[1], g[2]));
    }
    Ok(g)
}

/// Copies results out; -1 and the message on error.
unsafe fn finish<const N: usize>(r: Result<(u32, [&[f64]; N]), String>, out: [*mut f64; N], serr: *mut c_char) -> c_int {
    match r {
        Ok((flags, vals)) => {
            for (v, p) in vals.iter().zip(out) {
                if !p.is_null() {
                    unsafe { std::ptr::copy_nonoverlapping(v.as_ptr(), p, v.len()) };
                }
            }
            flags as c_int
        }
        Err(msg) => {
            write_c_err(serr, &msg);
            -1
        }
    }
}

pub(crate) fn start(tjd: f64) -> Result<(), String> {
    ensure_auto_mounted(None);
    if tjd.is_finite() { Ok(()) } else { Err("Invalid time".to_string()) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_sol_eclipse_how(
    tjd_ut: f64,
    ifl: c_int,
    geopos: *const f64,
    attr: *mut f64,
    serr: *mut c_char,
) -> c_int {
    let r = start(tjd_ut)
        .and_then(|_| unsafe { geopos_arg(geopos) })
        .and_then(|g| how(tjd_ut, &Body::sun(), &g, ephe_flag(ifl)));
    unsafe { finish(r.as_ref().map(|(f, a)| (*f, [&a[..]])).map_err(String::clone), [attr], serr) }
}

unsafe fn shadow_where(
    tjd_ut: f64,
    body: Result<Body, String>,
    ephe: i32,
    geopos: *mut f64,
    attr: *mut f64,
    serr: *mut c_char,
) -> c_int {
    let r = body.and_then(|b| {
        let (place, s) = shadow_place(tjd_ut, &b, ephe)?;
        let (_, mut a) = local_attributes(tjd_ut, &b, &place.geopos, &place, &s, ephe)?;
        if place.flags == 0 {
            a[..4].fill(0.0);
            a[8] = 0.0;
            write_c_err(serr, &format!("no {} at tjd = {tjd_ut:.6}", if b.is_sun() { "solar eclipse" } else { "occultation" }));
        }
        let mut g = [0.0; 10];
        g[..3].copy_from_slice(&place.geopos);
        Ok((place.flags, g, a))
    });
    unsafe { finish(r.as_ref().map(|(f, g, a)| (*f, [&g[..], &a[..]])).map_err(String::clone), [geopos, attr], serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_sol_eclipse_where(
    tjd_ut: f64,
    ifl: c_int,
    geopos: *mut f64,
    attr: *mut f64,
    serr: *mut c_char,
) -> c_int {
    let body = start(tjd_ut).map(|_| Body::sun());
    unsafe { shadow_where(tjd_ut, body, ephe_flag(ifl), geopos, attr, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_lun_occult_where(
    tjd_ut: f64,
    ipl: c_int,
    starname: *const c_char,
    ifl: c_int,
    geopos: *mut f64,
    attr: *mut f64,
    serr: *mut c_char,
) -> c_int {
    let ephe = ephe_flag(ifl);
    let body = start(tjd_ut).and_then(|_| unsafe { body_arg(tjd_ut, ipl, starname, ephe) });
    unsafe { shadow_where(tjd_ut, body, ephe, geopos, attr, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_sol_eclipse_when_loc(
    tjd_start: f64,
    ifl: c_int,
    geopos: *const f64,
    tret: *mut f64,
    attr: *mut f64,
    backward: c_int,
    serr: *mut c_char,
) -> c_int {
    let ephe = ephe_flag(ifl);
    let r = start(tjd_start).and_then(|_| unsafe { geopos_arg(geopos) }).and_then(|g| {
        let sun = Body::sun();
        search_lunations(tjd_start, backward != 0, false, ephe, |t| local_event(t, &sun, &g, ephe, true), |e| e.tret[0], |_| true)
    });
    unsafe { finish(r.as_ref().map(|e| (e.flags, [&e.tret[..], &e.attr[..]])).map_err(String::clone), [tret, attr], serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_lun_occult_when_loc(
    tjd_start: f64,
    ipl: c_int,
    starname: *const c_char,
    ifl: c_int,
    geopos: *const f64,
    tret: *mut f64,
    attr: *mut f64,
    backward: c_int,
    serr: *mut c_char,
) -> c_int {
    let ephe = ephe_flag(ifl);
    let solve = || -> Result<LocalEvent, String> {
        start(tjd_start)?;
        let g = unsafe { geopos_arg(geopos) }?;
        let body = unsafe { body_arg(tjd_start, ipl, starname, ephe) }?;
        let eval = |t: f64| local_event(t, &body, &g, ephe, false);
        match search_conjunctions(tjd_start, backward, &body, ephe, eval, |e| e.tret[0], |_| true)? {
            Ok(mut e) => {
                for (t, bit) in [(e.tret[1], SE_ECL_OCC_BEG_DAYLIGHT), (e.tret[4], SE_ECL_OCC_END_DAYLIGHT)] {
                    let (sun, _) = Body::sun().with_moon(t, ephe)?;
                    if horizontal(t, &g, sun)[2] > 0.0 {
                        e.flags |= bit;
                    }
                }
                Ok(e)
            }
            Err(t) => {
                let mut tret = [0.0; 10];
                tret[0] = t;
                Ok(LocalEvent { flags: 0, tret, attr: [0.0; 20] })
            }
        }
    };
    let r = solve();
    unsafe { finish(r.as_ref().map(|e| (e.flags, [&e.tret[..], &e.attr[..]])).map_err(String::clone), [tret, attr], serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_lun_occult_when_glob(
    tjd_start: f64,
    ipl: c_int,
    starname: *const c_char,
    ifl: c_int,
    ifltype: c_int,
    tret: *mut f64,
    backward: c_int,
    serr: *mut c_char,
) -> c_int {
    let ephe = ephe_flag(ifl);
    let solve = || -> Result<(u32, [f64; 10]), String> {
        start(tjd_start)?;
        let body = unsafe { body_arg(tjd_start, ipl, starname, ephe) }?;
        let mask = solar_type_mask(ifltype)?;
        let never = SE_ECL_ANNULAR | SE_ECL_ANNULAR_TOTAL;
        if !body.is_sun() && mask.is_some_and(|m| m & (SE_ECL_TOTAL | SE_ECL_PARTIAL | never) & !never == 0) {
            return Err("only the Sun can be eclipsed annularly".to_string());
        }
        let eval = |t: f64| solar_event(t, &body, ephe);
        let accept = |e: &SolarEvent| solar_accept(mask, e.flags);
        Ok(match search_conjunctions(tjd_start, backward, &body, ephe, eval, |e| e.tret[0], accept)? {
            Ok(e) => (e.flags, e.tret),
            Err(t) => (0, std::array::from_fn(|i| if i == 0 { t } else { 0.0 })),
        })
    };
    let r = solve();
    unsafe { finish(r.as_ref().map(|(f, t)| (*f, [&t[..]])).map_err(String::clone), [tret], serr) }
}

// ---------------------------------------------------------------------------------------
// Lunar eclipses
// ---------------------------------------------------------------------------------------

/// Type and attributes of a lunar eclipse, and the Moon's apparent altitude.
fn lunar_attributes(t_ut: f64, geopos: &[f64; 3], ephe: i32) -> Result<(u32, Attr), String> {
    let s = lunar_sample(t_ut, ephe)?;
    let sep = s.x.hypot(s.y).min(1.0).asin();
    let (b, m) = Body::sun().with_moon(t_ut, ephe)?;
    let behind = dot3(b, m) < 0.0;
    let sep = if behind { sep } else { std::f64::consts::PI - sep };
    let magnitude = |shadow: f64| (shadow + s.s_moon - sep) / (2.0 * s.s_moon);
    let (umbral, penumbral) = (magnitude(s.a - s.s_sun), magnitude(s.a + s.s_sun));
    let kind = if umbral >= 1.0 {
        SE_ECL_TOTAL
    } else if umbral > 0.0 {
        SE_ECL_PARTIAL
    } else if penumbral > 0.0 {
        SE_ECL_PENUMBRAL
    } else {
        0
    };
    let mut a = [0.0; 20];
    let d = discs(&Body::sun(), b, m, turn(site_vector(geopos), gast_rad(t_ut)));
    (a[0], a[1]) = (umbral.max(0.0), penumbral);
    a[4..7].copy_from_slice(&horizontal(t_ut, geopos, d.moon_dir));
    a[7] = if kind != 0 { sep.to_degrees() } else { 0.0 };
    a[8] = a[0];
    (a[9], a[10]) = saros(t_ut, true);
    Ok((kind, a))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_lun_eclipse_how(
    tjd_ut: f64,
    ifl: c_int,
    geopos: *const f64,
    attr: *mut f64,
    serr: *mut c_char,
) -> c_int {
    let r = start(tjd_ut)
        .and_then(|_| unsafe { geopos_arg(geopos) })
        .and_then(|g| lunar_attributes(tjd_ut, &g, ephe_flag(ifl)));
    let r = r.map(|(kind, a)| (if a[6] > 0.0 { kind } else { 0 }, a));
    unsafe { finish(r.as_ref().map(|(f, a)| (*f, [&a[..]])).map_err(String::clone), [attr], serr) }
}

fn local_lunar_event(t_syz: f64, geopos: &[f64; 3], ephe: i32) -> Result<Option<LocalEvent>, String> {
    let Some(ev) = lunar_event(t_syz, ephe)? else { return Ok(None) };
    let mut tret = ev.tret;
    let mut flags = 0;
    for (i, bit) in [
        (0, SE_ECL_MAX_VISIBLE),
        (2, SE_ECL_1ST_VISIBLE),
        (3, SE_ECL_4TH_VISIBLE),
        (4, SE_ECL_2ND_VISIBLE),
        (5, SE_ECL_3RD_VISIBLE),
        (6, SE_ECL_PENUMBBEG_VISIBLE),
        (7, SE_ECL_PENUMBEND_VISIBLE),
    ] {
        if tret[i] == 0.0 {
            continue;
        }
        if lunar_attributes(tret[i], geopos, ephe)?.1[6] > 0.0 {
            flags |= bit;
        } else if i != 0 {
            tret[i] = 0.0;
        }
    }
    if flags == 0 {
        return Ok(None);
    }
    let moon = Body { ipl: SE_MOON as i32, star: String::new(), radius_km: 0.0 };
    for (i, rise) in [(8, true), (9, false)] {
        tret[i] = horizon_event(&moon, rise, ev.tret[6], ev.tret[7], geopos, ephe);
    }
    if !move_into_view(&mut tret, 8, flags) {
        return Ok(None);
    }
    let (kind, attr) = lunar_attributes(tret[0], geopos, ephe)?;
    Ok(Some(LocalEvent { flags: flags | kind | SE_ECL_VISIBLE, tret, attr }))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_lun_eclipse_when_loc(
    tjd_start: f64,
    ifl: c_int,
    geopos: *const f64,
    tret: *mut f64,
    attr: *mut f64,
    backward: c_int,
    serr: *mut c_char,
) -> c_int {
    let ephe = ephe_flag(ifl);
    let r = start(tjd_start).and_then(|_| unsafe { geopos_arg(geopos) }).and_then(|g| {
        search_lunations(tjd_start, backward != 0, true, ephe, |t| local_lunar_event(t, &g, ephe), |e| e.tret[0], |_| true)
    });
    unsafe { finish(r.as_ref().map(|e| (e.flags, [&e.tret[..], &e.attr[..]])).map_err(String::clone), [tret, attr], serr) }
}
