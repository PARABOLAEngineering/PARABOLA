//! Global solar and lunar eclipse search: `swe_sol_eclipse_when_glob` and
//! `swe_lun_eclipse_when` (clean-room implementation, Apache-2.0).
//!
//! Method, from published literature only:
//! * Solar: Besselian elements of the fundamental plane (Explanatory Supplement to the
//!   Astronomical Almanac, eclipse chapter; J. Meeus, *Elements of Solar Eclipses*). The
//!   elements are sampled from apparent geocentric Sun/Moon positions at Chebyshev nodes and
//!   fitted with Chebyshev series, so greatest eclipse, every contact and the type test are
//!   solved on cheap polynomials (22 ephemeris calls per candidate eclipse). The Earth is the
//!   WGS-84 spheroid, whose outline on the fundamental plane is the ellipse
//!   `x² + y²/(1 − e²·cos²d) = 1`. Lunar radius constants k1 = 0.272488 (penumbra) and
//!   k2 = 0.272281 (umbra) follow Espenak & Meeus, *Five Millennium Canon of Solar Eclipses*
//!   (NASA TP-2006-214141).
//! * Lunar: Danjon's shadow enlargement as adopted by Espenak & Meeus, *Five Millennium Canon
//!   of Lunar Eclipses* (NASA TP-2009-214172): `Rp = 1.01·πM + πS + sS`,
//!   `Ru = 1.01·πM + πS − sS`.
//! * Lunation pre-screen: mean phases and the Moon's mean argument of latitude F from Meeus,
//!   *Astronomical Algorithms* (no eclipse is possible when |sin F| is large).
//!
//! Output conventions of the public eclipse API (tret layout, return flags, `ifltype` filter
//! rules, 1e-4 d start-time margin) were established by black-box comparison only; see
//! `parity_bench/findings/suite5_eclipses.md`.

use std::f64::consts::PI;
use std::os::raw::{c_char, c_int};

use crate::astrometry::{calc_internal, write_c_err, AU_KM};
use crate::bindings::{
    SEFLG_EQUATORIAL, SEFLG_JPLEPH, SEFLG_SWIEPH, SEFLG_XYZ, SE_ECL_ANNULAR,
    SE_ECL_ANNULAR_TOTAL, SE_ECL_CENTRAL, SE_ECL_NONCENTRAL, SE_ECL_PARTIAL, SE_ECL_PENUMBRAL,
    SE_ECL_TOTAL, SE_MOON, SE_SUN,
};

/// WGS-84 equatorial radius (km) — the length unit of the fundamental plane.
pub(crate) const EARTH_A_KM: f64 = 6_378.137;
const EARTH_F: f64 = 1.0 / 298.257_223_563;
pub(crate) const EARTH_E2: f64 = EARTH_F * (2.0 - EARTH_F);
/// e²/(1 − e²): oblateness term of the spheroid equation in Earth-radius units.
pub(crate) const EARTH_EP2: f64 = EARTH_E2 / (1.0 - EARTH_E2);
pub(crate) const SUN_RADIUS_KM: f64 = 696_000.0;
/// Lunar radius / Earth radius for penumbral (k1) and umbral (k2) solar contacts (NASA canon).
const K_PEN: f64 = 0.272_488;
const K_UMB: f64 = 0.272_281;
/// IAU lunar radius / Earth radius, for the Moon's semi-diameter in lunar eclipses.
const K_MOON: f64 = 0.272_507_6;
/// Danjon's enlargement of the lunar parallax (≈ 1 + 1/85 − 1/594).
const DANJON_FACTOR: f64 = 1.01;

/// Mean synodic month and the epoch of mean new moon k = 0 (JDE), Meeus.
pub(crate) const SYNODIC_MONTH: f64 = 29.530_588_861;
pub(crate) const MEAN_NEW_MOON_EPOCH: f64 = 2_451_550.097_66;
const MEAN_ELONG_RATE_DEG_D: f64 = 360.0 / SYNODIC_MONTH;
/// |sin F| above this at mean syzygy rules an eclipse out (Meeus uses 0.36; extra margin).
const SIN_F_LIMIT: f64 = 0.42;
/// The mean-element pre-screen is only trusted within ±50 centuries of J2000.
const PRESCREEN_MAX_CENTURIES: f64 = 50.0;
/// Geocentric lunar latitude at syzygy beyond which no eclipse is possible
/// (true limits ≈ 1.62° solar, ≈ 1.60° lunar penumbral).
pub(crate) const LAT_LIMIT_DEG: f64 = 1.8;
/// Greatest eclipse must lie strictly beyond the start time by this much (days).
pub(crate) const START_MARGIN_D: f64 = 1e-4;
/// Half width of the Chebyshev fitting window around syzygy (days).
pub(crate) const HALF_WINDOW_D: f64 = 0.25;
/// Search for minima of contact functions within ±this of greatest eclipse (days).
const MIN_SEARCH_D: f64 = 0.06;
/// Upper bound on lunations examined in one search (~4800 years).
const MAX_LUNATIONS: usize = 60_000;

const ECL_TYPES_SOLAR: u32 = SE_ECL_TOTAL | SE_ECL_ANNULAR | SE_ECL_PARTIAL | SE_ECL_ANNULAR_TOTAL;
const ECL_CENTRALITY: u32 = SE_ECL_CENTRAL | SE_ECL_NONCENTRAL;
const ECL_TYPES_LUNAR: u32 = SE_ECL_TOTAL | SE_ECL_PARTIAL | SE_ECL_PENUMBRAL;

// ---------------------------------------------------------------------------------------
// Small numeric helpers
// ---------------------------------------------------------------------------------------

#[inline]
pub(crate) fn dot3(a: [f64; 3], b: [f64; 3]) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

#[inline]
pub(crate) fn norm3(a: [f64; 3]) -> f64 {
    dot3(a, a).sqrt()
}

#[inline]
pub(crate) fn wrap180(d: f64) -> f64 {
    let x = d.rem_euclid(360.0);
    if x > 180.0 { x - 360.0 } else { x }
}

/// Orthonormal basis (i, j) of the plane perpendicular to the unit vector `k`, with `i` in
/// the equatorial plane pointing east and `j = k × i` pointing north (Besselian convention).
#[inline]
pub(crate) fn plane_basis(k: [f64; 3]) -> ([f64; 3], [f64; 3]) {
    let rho = k[0].hypot(k[1]);
    let i = if rho > 1e-15 { [-k[1] / rho, k[0] / rho, 0.0] } else { [1.0, 0.0, 0.0] };
    let j = [-k[2] * i[1], k[2] * i[0], k[0] * i[1] - k[1] * i[0]];
    (i, j)
}

pub(crate) const NCH: usize = 11;

/// Chebyshev series on `[mid − half, mid + half]` fitted at the `NCH` Chebyshev nodes.
#[derive(Clone, Copy)]
pub(crate) struct Cheb {
    c: [f64; NCH],
    dc: [f64; NCH],
    mid: f64,
    inv_half: f64,
}

impl Cheb {
    #[inline]
    pub(crate) fn node(k: usize) -> f64 {
        (PI * (k as f64 + 0.5) / NCH as f64).cos()
    }

    pub(crate) fn fit(vals: &[f64; NCH], mid: f64, half: f64) -> Self {
        let mut c = [0.0; NCH];
        for (j, cj) in c.iter_mut().enumerate() {
            let mut s = 0.0;
            for (k, v) in vals.iter().enumerate() {
                s += v * (PI * j as f64 * (k as f64 + 0.5) / NCH as f64).cos();
            }
            *cj = 2.0 * s / NCH as f64;
        }
        // Derivative series (d/du): dc[n−2] = 2(n−1)c[n−1]; dc[j−1] = dc[j+1] + 2j·c[j].
        let mut dc = [0.0; NCH];
        dc[NCH - 2] = 2.0 * (NCH - 1) as f64 * c[NCH - 1];
        for j in (1..NCH - 1).rev() {
            dc[j - 1] = dc[j + 1] + 2.0 * j as f64 * c[j];
        }
        Self { c, dc, mid, inv_half: 1.0 / half }
    }

    #[inline]
    fn clenshaw(c: &[f64; NCH], u: f64) -> f64 {
        let (mut b1, mut b2) = (0.0, 0.0);
        let u2 = 2.0 * u;
        for &cj in c[1..].iter().rev() {
            let b0 = u2 * b1 - b2 + cj;
            b2 = b1;
            b1 = b0;
        }
        u * b1 - b2 + 0.5 * c[0]
    }

    #[inline]
    pub(crate) fn val(&self, t: f64) -> f64 {
        Self::clenshaw(&self.c, (t - self.mid) * self.inv_half)
    }

    #[inline]
    fn der(&self, t: f64) -> f64 {
        Self::clenshaw(&self.dc, (t - self.mid) * self.inv_half) * self.inv_half
    }
}

/// Golden-section minimum of a unimodal `f` on `[a, b]`; returns `(t, f(t))`.
/// The iteration count is capped: at Julian-day magnitudes the float spacing (~5e-10 d)
/// exceeds any absolute tolerance worth asking for.
pub(crate) fn golden_min(f: &dyn Fn(f64) -> f64, mut a: f64, mut b: f64) -> (f64, f64) {
    const R: f64 = 0.618_033_988_749_894_9;
    let mut c = b - R * (b - a);
    let mut d = a + R * (b - a);
    let mut fc = f(c);
    let mut fd = f(d);
    for _ in 0..64 {
        if b - a <= 1e-10 {
            break;
        }
        if fc < fd {
            b = d;
            d = c;
            fd = fc;
            c = b - R * (b - a);
            fc = f(c);
        } else {
            a = c;
            c = d;
            fc = fd;
            d = a + R * (b - a);
            fd = f(d);
        }
    }
    let t = 0.5 * (a + b);
    (t, f(t))
}

/// Bisection root of `f` on `[a, b]` (requires a sign change) to ~1e-11 d.
pub(crate) fn bisect(f: &dyn Fn(f64) -> f64, mut a: f64, mut b: f64) -> Option<f64> {
    let mut fa = f(a);
    let fb = f(b);
    if !(fa.is_finite() && fb.is_finite()) || (fa > 0.0) == (fb > 0.0) {
        return None;
    }
    for _ in 0..80 {
        let m = 0.5 * (a + b);
        if b - a <= 1e-11 || m <= a || m >= b {
            break;
        }
        let fm = f(m);
        if (fm > 0.0) == (fa > 0.0) {
            a = m;
            fa = fm;
        } else {
            b = m;
        }
    }
    Some(0.5 * (a + b))
}

// ---------------------------------------------------------------------------------------
// Ephemeris access
// ---------------------------------------------------------------------------------------

#[inline]
pub(crate) fn ephe_flag(ifl: c_int) -> i32 {
    ((ifl as u32) & (SEFLG_SWIEPH | SEFLG_JPLEPH)) as i32
}

/// Apparent geocentric equatorial (true equator/equinox of date) Sun and Moon vectors, AU.
fn sun_moon_equ_xyz(t_ut: f64, ephe: i32) -> Result<([f64; 3], [f64; 3]), String> {
    let fl = ephe | (SEFLG_EQUATORIAL | SEFLG_XYZ) as i32;
    let (s, _) = calc_internal(t_ut, true, SE_SUN as i32, fl)?;
    let (m, _) = calc_internal(t_ut, true, SE_MOON as i32, fl)?;
    Ok(([s[0], s[1], s[2]], [m[0], m[1], m[2]]))
}

/// (Moon − Sun apparent ecliptic longitude, Moon latitude), degrees.
fn elongation_and_lat(t_ut: f64, ephe: i32) -> Result<(f64, f64), String> {
    let (s, _) = calc_internal(t_ut, true, SE_SUN as i32, ephe)?;
    let (m, _) = calc_internal(t_ut, true, SE_MOON as i32, ephe)?;
    Ok((m[0] - s[0], m[1]))
}

/// Mean phase time (JDE) of lunation index `k` (integer: new moon, +0.5: full moon), Meeus.
fn mean_phase_jde(k: f64) -> f64 {
    let t = k / 1236.85;
    MEAN_NEW_MOON_EPOCH
        + SYNODIC_MONTH * k
        + t * t * (0.000_154_37 + t * (-0.000_000_150 + t * 0.000_000_000_73))
}

/// Mean-element test whether an eclipse at lunation `k` is possible at all (Meeus).
fn eclipse_possible(k: f64) -> bool {
    let t = k / 1236.85;
    if t.abs() > PRESCREEN_MAX_CENTURIES {
        return true;
    }
    let f_deg = 160.7108
        + 390.670_502_84 * k
        + t * t * (-0.001_611_8 + t * (-0.000_002_27 + t * 0.000_000_011));
    f_deg.to_radians().sin().abs() < SIN_F_LIMIT
}

/// True syzygy (elongation `target_deg`) nearest `t_guess`, by secant iteration to 1e-3°.
/// Returns `(t_ut, lunar latitude in degrees)`.
fn refine_syzygy(t_guess: f64, target_deg: f64, ephe: i32) -> Result<(f64, f64), String> {
    let elong = |t: f64| -> Result<(f64, f64), String> {
        let (e, lat) = elongation_and_lat(t, ephe)?;
        Ok((wrap180(e - target_deg), lat))
    };
    let mut t0 = t_guess;
    let (mut e0, mut lat) = elong(t0)?;
    let mut t1 = t0 - e0 / MEAN_ELONG_RATE_DEG_D;
    for _ in 0..8 {
        let (e1, lat1) = elong(t1)?;
        lat = lat1;
        if e1.abs() < 1e-3 {
            break;
        }
        let mut rate = (e1 - e0) / (t1 - t0);
        if !(rate.is_finite() && (8.0..=18.0).contains(&rate)) {
            rate = MEAN_ELONG_RATE_DEG_D;
        }
        t0 = t1;
        e0 = e1;
        t1 -= e1 / rate;
    }
    Ok((t1, lat))
}

/// Walks lunations from `tjd_start` in the search direction and returns the first event
/// produced by `eval` whose greatest eclipse lies beyond the start margin and which
/// satisfies `accept`.
pub(crate) fn search_lunations<E>(
    tjd_start: f64,
    backward: bool,
    lunar: bool,
    ephe: i32,
    eval: impl Fn(f64) -> Result<Option<E>, String>,
    ge_of: impl Fn(&E) -> f64,
    accept: impl Fn(&E) -> bool,
) -> Result<E, String> {
    let dir = if backward { -1.0 } else { 1.0 };
    let phase = if lunar { 0.5 } else { 0.0 };
    let target = if lunar { 180.0 } else { 0.0 };
    // Start one lunation "behind" the start time so that offsets between mean and true
    // syzygy (and ΔT between JDE and UT) can never skip a qualifying eclipse.
    let mut k = ((tjd_start - MEAN_NEW_MOON_EPOCH) / SYNODIC_MONTH - phase).floor() - dir;
    for _ in 0..MAX_LUNATIONS {
        let kk = k + phase;
        k += dir;
        if !eclipse_possible(kk) {
            continue;
        }
        let t_guess = mean_phase_jde(kk);
        // Mean and true syzygy differ by < 1 d (+ΔT): skip lunations clearly behind start.
        if (dir > 0.0 && t_guess < tjd_start - 2.0) || (dir < 0.0 && t_guess > tjd_start + 2.0) {
            if t_guess.is_finite() && (t_guess - tjd_start).abs() > 40.0 {
                continue;
            }
        }
        let (t_syz, lat) = refine_syzygy(t_guess, target, ephe)?;
        if (dir > 0.0 && t_syz < tjd_start - 0.5) || (dir < 0.0 && t_syz > tjd_start + 0.5) {
            continue;
        }
        if lat.abs() > LAT_LIMIT_DEG {
            continue;
        }
        if let Some(ev) = eval(t_syz)? {
            let ge = ge_of(&ev);
            let beyond = if dir > 0.0 {
                ge > tjd_start + START_MARGIN_D
            } else {
                ge < tjd_start - START_MARGIN_D
            };
            if beyond && accept(&ev) {
                return Ok(ev);
            }
        }
    }
    Err("No eclipse of the requested type found within the search horizon".to_string())
}

// ---------------------------------------------------------------------------------------
// Solar eclipses: Besselian elements
// ---------------------------------------------------------------------------------------

#[derive(Clone, Copy)]
pub(crate) struct SolarSample {
    pub x: f64,
    pub y: f64,
    pub d: f64,
    pub l1: f64,
    pub l2: f64,
    pub tan_f1: f64,
    pub tan_f2: f64,
    /// Unit vectors of the fundamental plane and the shadow axis (towards the body).
    pub ijk: [[f64; 3]; 3],
}

/// The body the Moon covers: the Sun, a planet or a star.
pub(crate) struct Body {
    pub ipl: i32,
    /// `,designation` of a star; empty for a planet.
    pub star: String,
    pub radius_km: f64,
}

impl Body {
    pub fn sun() -> Self {
        Self { ipl: SE_SUN as i32, star: String::new(), radius_km: SUN_RADIUS_KM }
    }

    pub fn is_sun(&self) -> bool {
        self.star.is_empty() && self.ipl == SE_SUN as i32
    }

    /// Apparent geocentric position; `flags` chooses the coordinates.
    pub fn position(&self, t_ut: f64, flags: i32) -> Result<[f64; 3], String> {
        if self.star.is_empty() {
            return calc_internal(t_ut, true, self.ipl, flags).map(|(x, _)| [x[0], x[1], x[2]]);
        }
        let mut name = [0 as c_char; 256];
        for (dst, src) in name[..255].iter_mut().zip(self.star.bytes()) {
            *dst = src as c_char;
        }
        let (mut x, mut err) = ([0.0; 6], [0 as c_char; 256]);
        let rc = unsafe {
            crate::astrometry::swe_fixstar2_ut(name.as_mut_ptr(), t_ut, flags, x.as_mut_ptr(), err.as_mut_ptr())
        };
        if rc < 0 {
            return Err(unsafe { std::ffi::CStr::from_ptr(err.as_ptr()) }.to_string_lossy().into_owned());
        }
        Ok([x[0], x[1], x[2]])
    }

    /// Apparent geocentric equatorial vectors (AU, true equator of date) of the body and the Moon.
    pub fn with_moon(&self, t_ut: f64, ephe: i32) -> Result<([f64; 3], [f64; 3]), String> {
        let fl = ephe | (SEFLG_EQUATORIAL | SEFLG_XYZ) as i32;
        let (m, _) = calc_internal(t_ut, true, SE_MOON as i32, fl)?;
        Ok((self.position(t_ut, fl)?, [m[0], m[1], m[2]]))
    }
}

pub(crate) fn solar_sample(t_ut: f64, body: &Body, ephe: i32) -> Result<SolarSample, String> {
    let (rs_au, rm_au) = body.with_moon(t_ut, ephe)?;
    let s = AU_KM / EARTH_A_KM;
    let rs = [rs_au[0] * s, rs_au[1] * s, rs_au[2] * s];
    let rm = [rm_au[0] * s, rm_au[1] * s, rm_au[2] * s];
    let g = [rs[0] - rm[0], rs[1] - rm[1], rs[2] - rm[2]];
    let g_len = norm3(g);
    if !(g_len > 0.0) {
        return Err("Degenerate Sun/Moon geometry in eclipse search".to_string());
    }
    let k = [g[0] / g_len, g[1] / g_len, g[2] / g_len];
    let (i, j) = plane_basis(k);
    let r_sun = body.radius_km / EARTH_A_KM;
    let sin_f1 = (r_sun + K_PEN) / g_len;
    let sin_f2 = (r_sun - K_UMB) / g_len;
    let cos_f1 = (1.0 - sin_f1 * sin_f1).sqrt();
    let cos_f2 = (1.0 - sin_f2 * sin_f2).sqrt();
    let z = dot3(rm, k);
    Ok(SolarSample {
        x: dot3(rm, i),
        y: dot3(rm, j),
        d: k[2].clamp(-1.0, 1.0).asin(),
        l1: z * (sin_f1 / cos_f1) + K_PEN / cos_f1,
        l2: z * (sin_f2 / cos_f2) - K_UMB / cos_f2,
        tan_f1: sin_f1 / cos_f1,
        tan_f2: sin_f2 / cos_f2,
        ijk: [i, j, k],
    })
}

/// Polynomial Besselian elements over one eclipse window.
struct SolarPoly {
    x: Cheb,
    y: Cheb,
    d: Cheb,
    l1: Cheb,
    l2: Cheb,
    tan_f2: f64,
    sec_f1_m1: f64,
    sec_f2_m1: f64,
    lo: f64,
    hi: f64,
}

impl SolarPoly {
    fn build(mid: f64, half: f64, body: &Body, ephe: i32) -> Result<Self, String> {
        let (mut vx, mut vy, mut vd, mut v1, mut v2) =
            ([0.0; NCH], [0.0; NCH], [0.0; NCH], [0.0; NCH], [0.0; NCH]);
        let (mut tf1, mut tf2) = (0.0, 0.0);
        for k in 0..NCH {
            let s = solar_sample(mid + half * Cheb::node(k), body, ephe)?;
            vx[k] = s.x;
            vy[k] = s.y;
            vd[k] = s.d;
            v1[k] = s.l1;
            v2[k] = s.l2;
            tf1 += s.tan_f1;
            tf2 += s.tan_f2;
        }
        let (tf1, tf2) = (tf1 / NCH as f64, tf2 / NCH as f64);
        Ok(Self {
            x: Cheb::fit(&vx, mid, half),
            y: Cheb::fit(&vy, mid, half),
            d: Cheb::fit(&vd, mid, half),
            l1: Cheb::fit(&v1, mid, half),
            l2: Cheb::fit(&v2, mid, half),
            tan_f2: tf2,
            sec_f1_m1: (1.0 + tf1 * tf1).sqrt() - 1.0,
            sec_f2_m1: (1.0 + tf2 * tf2).sqrt() - 1.0,
            lo: mid - half,
            hi: mid + half,
        })
    }

    /// d(x² + y²)/dt / 2.
    #[inline]
    fn gamma2_slope(&self, t: f64) -> f64 {
        self.x.val(t) * self.x.der(t) + self.y.val(t) * self.y.der(t)
    }

    /// Squared minor semi-axis of the Earth's outline on the fundamental plane.
    #[inline]
    fn outline_b2(&self, t: f64) -> f64 {
        let cd = self.d.val(t).cos();
        1.0 - EARTH_E2 * cd * cd
    }

    /// `x² + y²/b² − 1`: negative while the shadow axis pierces the Earth.
    #[inline]
    fn central(&self, t: f64) -> f64 {
        let (x, y) = (self.x.val(t), self.y.val(t));
        x * x + y * y / self.outline_b2(t) - 1.0
    }

    /// Distance of the shadow axis outside the Earth's outline (negative inside), Earth radii.
    #[inline]
    fn outline_dist(&self, t: f64) -> f64 {
        let (x, y) = (self.x.val(t), self.y.val(t));
        let s = (x * x + y * y / self.outline_b2(t)).sqrt();
        if s < 1e-12 {
            return -1.0;
        }
        let g = x.hypot(y);
        g - g / s
    }

    /// Penumbral contact function: < 0 while the penumbra touches the Earth.
    #[inline]
    fn penumbral(&self, t: f64) -> f64 {
        self.outline_dist(t) - self.l1.val(t) - self.sec_f1_m1
    }

    /// Umbral/antumbral contact function: < 0 while the (ant)umbra touches the Earth.
    #[inline]
    fn umbral(&self, t: f64) -> f64 {
        self.outline_dist(t) - self.l2.val(t).abs() - self.sec_f2_m1
    }

    /// Height ζ above the fundamental plane where the shadow axis meets the spheroid on the
    /// sunward side (`None` if the axis misses the Earth).
    fn axis_zeta(&self, t: f64) -> Option<f64> {
        let (x, y) = (self.x.val(t), self.y.val(t));
        let (sd, cd) = self.d.val(t).sin_cos();
        let a = 1.0 + EARTH_EP2 * sd * sd;
        let b = EARTH_EP2 * y * cd * sd;
        let c = x * x + y * y * (1.0 + EARTH_EP2 * cd * cd) - 1.0;
        let disc = b * b - a * c;
        if disc < 0.0 {
            return None;
        }
        Some((-b + disc.sqrt()) / a)
    }

    /// Umbral radius on the Earth's surface along the central line (< 0: total).
    #[inline]
    fn surface_l2(&self, t: f64) -> f64 {
        let zeta = self.axis_zeta(t).unwrap_or(0.0);
        self.l2.val(t) - zeta * self.tan_f2
    }
}

#[derive(Clone, Copy)]
pub(crate) struct SolarEvent {
    pub flags: u32,
    pub tret: [f64; 10],
}

/// Full global circumstances of the solar eclipse at the new moon `t_syz`, if any.
pub(crate) fn solar_event(t_syz: f64, body: &Body, ephe: i32) -> Result<Option<SolarEvent>, String> {
    let mut mid = t_syz;
    let mut half = HALF_WINDOW_D;
    for _attempt in 0..2 {
        let p = SolarPoly::build(mid, half, body, ephe)?;
        match solar_event_on(&p) {
            Some(res) => return Ok(res),
            None => {
                // Contacts not bracketed: re-centre on greatest eclipse with a wider window.
                let ge = bisect(&|t| p.gamma2_slope(t), p.lo, p.hi).unwrap_or(mid);
                mid = ge;
                half = 0.4;
            }
        }
    }
    Ok(None)
}

/// Solves the circumstances on one polynomial window. `None` means "window too small".
fn solar_event_on(p: &SolarPoly) -> Option<Option<SolarEvent>> {
    let ge = bisect(&|t| p.gamma2_slope(t), p.lo, p.hi)?;
    let (a, b) = ((ge - MIN_SEARCH_D).max(p.lo), (ge + MIN_SEARCH_D).min(p.hi));
    let pen = |t: f64| p.penumbral(t);
    let (t_pen, f_pen) = golden_min(&pen, a, b);
    if !(f_pen < 0.0) {
        return Some(None);
    }
    let p1 = bisect(&pen, p.lo, t_pen)?;
    let p4 = bisect(&pen, t_pen, p.hi)?;

    let umb = |t: f64| p.umbral(t);
    let (t_umb, f_umb) = golden_min(&umb, a, b);
    let cen = |t: f64| p.central(t);
    let (t_cen, f_cen) = golden_min(&cen, a, b);

    let mut tret = [0.0; 10];
    tret[0] = ge;
    // Reported only while the eclipse is in progress somewhere on Earth, else 0.
    tret[1] = bisect(&|t| p.x.val(t), p.lo, p.hi).filter(|t| (p1..=p4).contains(t)).unwrap_or(0.0);
    tret[2] = p1;
    tret[3] = p4;

    let flags = if f_cen < 0.0 {
        let c1 = bisect(&cen, p.lo, t_cen)?;
        let c2 = bisect(&cen, t_cen, p.hi)?;
        let u1 = bisect(&umb, p.lo, t_umb.min(c1))?;
        let u4 = bisect(&umb, t_umb.max(c2), p.hi)?;
        tret[4] = u1;
        tret[5] = u4;
        tret[6] = c1;
        tret[7] = c2;
        // Total where the umbral cone reaches the surface (L2 < 0). Along the central line
        // L2 is largest at its ends (axis grazing the limb) and smallest near greatest eclipse.
        let l2_ends = p.surface_l2(c1).max(p.surface_l2(c2));
        let (_, l2_min) = golden_min(&|t| p.surface_l2(t), c1, c2);
        let l2_min = l2_min.min(p.surface_l2(ge));
        let kind = if l2_ends < 0.0 {
            SE_ECL_TOTAL
        } else if l2_min > 0.0 {
            SE_ECL_ANNULAR
        } else {
            SE_ECL_ANNULAR_TOTAL
        };
        SE_ECL_CENTRAL | kind
    } else if f_umb < 0.0 {
        tret[4] = bisect(&umb, p.lo, t_umb)?;
        tret[5] = bisect(&umb, t_umb, p.hi)?;
        let kind = if p.l2.val(t_umb) < 0.0 { SE_ECL_TOTAL } else { SE_ECL_ANNULAR };
        SE_ECL_NONCENTRAL | kind
    } else {
        SE_ECL_NONCENTRAL | SE_ECL_PARTIAL
    };
    Some(Some(SolarEvent { flags, tret }))
}

/// Normalises a solar `ifltype` request into an acceptance mask (`None` = any eclipse).
pub(crate) fn solar_type_mask(ifltype: c_int) -> Result<Option<u32>, &'static str> {
    if ifltype == 0 {
        return Ok(None);
    }
    let req = ifltype as u32;
    if req == SE_ECL_PARTIAL | SE_ECL_CENTRAL {
        return Err("Partial solar eclipses are never central");
    }
    if req == SE_ECL_ANNULAR_TOTAL | SE_ECL_NONCENTRAL {
        return Err("Hybrid (annular-total) solar eclipses are always central");
    }
    let mut m = req;
    if matches!(m, SE_ECL_TOTAL | SE_ECL_ANNULAR | SE_ECL_PARTIAL | SE_ECL_ANNULAR_TOTAL) {
        m |= ECL_CENTRALITY;
    }
    // Physically possible (centrality, type) combinations.
    let central_ok = m & SE_ECL_CENTRAL != 0
        && m & (SE_ECL_TOTAL | SE_ECL_ANNULAR | SE_ECL_ANNULAR_TOTAL) != 0;
    let noncentral_ok = m & SE_ECL_NONCENTRAL != 0
        && m & (SE_ECL_TOTAL | SE_ECL_ANNULAR | SE_ECL_PARTIAL) != 0;
    if !(central_ok || noncentral_ok) {
        return Err("ifltype selects no possible solar eclipse type");
    }
    Ok(Some(m))
}

#[inline]
pub(crate) fn solar_accept(mask: Option<u32>, flags: u32) -> bool {
    match mask {
        None => true,
        Some(m) => flags & m & ECL_CENTRALITY != 0 && flags & m & ECL_TYPES_SOLAR != 0,
    }
}

/// Global solar eclipse finder `swe_sol_eclipse_when_glob`.
///
/// `tret`: [0] greatest eclipse, [1] geocentric RA conjunction (eclipse at local apparent
/// noon, Besselian x = 0; 0 when outside [2]..[3]), [2]/[3] first/last penumbral contact with the Earth, [4]/[5]
/// first/last umbral (antumbral) contact, [6]/[7] begin/end of the central line,
/// [8]/[9] unused (0). All times UT.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_sol_eclipse_when_glob(
    tjd_start: f64,
    ifl: c_int,
    ifltype: c_int,
    tret: *mut f64,
    backward: c_int,
    serr: *mut c_char,
) -> c_int {
    if tret.is_null() {
        write_c_err(serr, "Null tret buffer in swe_sol_eclipse_when_glob");
        return -1;
    }
    let out = unsafe { std::slice::from_raw_parts_mut(tret, 10) };
    out.fill(0.0);
    if !tjd_start.is_finite() {
        write_c_err(serr, "Invalid start time in swe_sol_eclipse_when_glob");
        return -1;
    }
    let mask = match solar_type_mask(ifltype) {
        Ok(m) => m,
        Err(msg) => {
            write_c_err(serr, msg);
            return -1;
        }
    };
    let ephe = ephe_flag(ifl);
    match search_lunations(
        tjd_start,
        backward != 0,
        false,
        ephe,
        |t_syz| solar_event(t_syz, &Body::sun(), ephe),
        |ev| ev.tret[0],
        |ev| solar_accept(mask, ev.flags),
    ) {
        Ok(ev) => {
            out.copy_from_slice(&ev.tret);
            ev.flags as c_int
        }
        Err(msg) => {
            write_c_err(serr, &msg);
            -1
        }
    }
}

// ---------------------------------------------------------------------------------------
// Lunar eclipses
// ---------------------------------------------------------------------------------------

/// Moon direction in the plane perpendicular to the shadow axis plus shadow geometry.
#[derive(Clone, Copy)]
pub(crate) struct LunarSample {
    pub x: f64,
    pub y: f64,
    /// 1.01·πM + πS (radians)
    pub a: f64,
    /// solar semi-diameter sS (radians)
    pub s_sun: f64,
    /// lunar semi-diameter sM (radians)
    pub s_moon: f64,
}

pub(crate) fn lunar_sample(t_ut: f64, ephe: i32) -> Result<LunarSample, String> {
    let (rs, rm) = sun_moon_equ_xyz(t_ut, ephe)?;
    let ds = norm3(rs);
    let dm = norm3(rm);
    if !(ds > 0.0 && dm > 0.0) {
        return Err("Degenerate Sun/Moon geometry in eclipse search".to_string());
    }
    let k = [-rs[0] / ds, -rs[1] / ds, -rs[2] / ds];
    let (i, j) = plane_basis(k);
    let u = [rm[0] / dm, rm[1] / dm, rm[2] / dm];
    let re_au = EARTH_A_KM / AU_KM;
    let pi_m = (re_au / dm).min(1.0).asin();
    let pi_s = (re_au / ds).min(1.0).asin();
    Ok(LunarSample {
        x: dot3(u, i),
        y: dot3(u, j),
        a: DANJON_FACTOR * pi_m + pi_s,
        s_sun: (SUN_RADIUS_KM / AU_KM / ds).min(1.0).asin(),
        s_moon: (K_MOON * re_au / dm).min(1.0).asin(),
    })
}

struct LunarPoly {
    x: Cheb,
    y: Cheb,
    a: Cheb,
    s_sun: Cheb,
    s_moon: Cheb,
    lo: f64,
    hi: f64,
}

impl LunarPoly {
    fn build(mid: f64, half: f64, ephe: i32) -> Result<Self, String> {
        let (mut vx, mut vy, mut va, mut vs, mut vm) =
            ([0.0; NCH], [0.0; NCH], [0.0; NCH], [0.0; NCH], [0.0; NCH]);
        for k in 0..NCH {
            let s = lunar_sample(mid + half * Cheb::node(k), ephe)?;
            vx[k] = s.x;
            vy[k] = s.y;
            va[k] = s.a;
            vs[k] = s.s_sun;
            vm[k] = s.s_moon;
        }
        Ok(Self {
            x: Cheb::fit(&vx, mid, half),
            y: Cheb::fit(&vy, mid, half),
            a: Cheb::fit(&va, mid, half),
            s_sun: Cheb::fit(&vs, mid, half),
            s_moon: Cheb::fit(&vm, mid, half),
            lo: mid - half,
            hi: mid + half,
        })
    }

    /// Angular distance of the Moon's centre from the shadow axis (radians).
    #[inline]
    fn sep(&self, t: f64) -> f64 {
        self.x.val(t).hypot(self.y.val(t)).min(1.0).asin()
    }

    #[inline]
    fn sep2_slope(&self, t: f64) -> f64 {
        self.x.val(t) * self.x.der(t) + self.y.val(t) * self.y.der(t)
    }

    /// < 0 while the Moon touches the penumbra.
    #[inline]
    fn penumbral(&self, t: f64) -> f64 {
        self.sep(t) - (self.a.val(t) + self.s_sun.val(t) + self.s_moon.val(t))
    }

    /// < 0 while the Moon touches the umbra (partial phase).
    #[inline]
    fn partial(&self, t: f64) -> f64 {
        self.sep(t) - (self.a.val(t) - self.s_sun.val(t) + self.s_moon.val(t))
    }

    /// < 0 while the Moon is entirely inside the umbra (total phase).
    #[inline]
    fn total(&self, t: f64) -> f64 {
        self.sep(t) - (self.a.val(t) - self.s_sun.val(t) - self.s_moon.val(t))
    }
}

#[derive(Clone, Copy)]
pub(crate) struct LunarEvent {
    pub flags: u32,
    pub tret: [f64; 10],
}

pub(crate) fn lunar_event(t_syz: f64, ephe: i32) -> Result<Option<LunarEvent>, String> {
    let mut mid = t_syz;
    let mut half = HALF_WINDOW_D;
    for _attempt in 0..2 {
        let p = LunarPoly::build(mid, half, ephe)?;
        match lunar_event_on(&p) {
            Some(res) => return Ok(res),
            None => {
                let ge = bisect(&|t| p.sep2_slope(t), p.lo, p.hi).unwrap_or(mid);
                mid = ge;
                half = 0.4;
            }
        }
    }
    Ok(None)
}

fn lunar_event_on(p: &LunarPoly) -> Option<Option<LunarEvent>> {
    let ge = bisect(&|t| p.sep2_slope(t), p.lo, p.hi)?;
    let (a, b) = ((ge - MIN_SEARCH_D).max(p.lo), (ge + MIN_SEARCH_D).min(p.hi));
    let pen = |t: f64| p.penumbral(t);
    let (t_pen, f_pen) = golden_min(&pen, a, b);
    if !(f_pen < 0.0) {
        return Some(None);
    }
    let mut tret = [0.0; 10];
    tret[0] = ge;
    tret[6] = bisect(&pen, p.lo, t_pen)?;
    tret[7] = bisect(&pen, t_pen, p.hi)?;
    let par = |t: f64| p.partial(t);
    let (t_par, f_par) = golden_min(&par, a, b);
    let mut flags = SE_ECL_PENUMBRAL;
    if f_par < 0.0 {
        flags = SE_ECL_PARTIAL;
        tret[2] = bisect(&par, p.lo, t_par)?;
        tret[3] = bisect(&par, t_par, p.hi)?;
        let tot = |t: f64| p.total(t);
        let (t_tot, f_tot) = golden_min(&tot, a, b);
        if f_tot < 0.0 {
            flags = SE_ECL_TOTAL;
            tret[4] = bisect(&tot, p.lo, t_tot)?;
            tret[5] = bisect(&tot, t_tot, p.hi)?;
        }
    }
    Some(Some(LunarEvent { flags, tret }))
}

/// Normalises a lunar `ifltype` request into an acceptance mask (`None` = any eclipse).
fn lunar_type_mask(ifltype: c_int) -> Result<Option<u32>, &'static str> {
    let mut m = (ifltype as u32) & !ECL_CENTRALITY;
    if m & (SE_ECL_ANNULAR | SE_ECL_ANNULAR_TOTAL) != 0 {
        m &= !(SE_ECL_ANNULAR | SE_ECL_ANNULAR_TOTAL);
        if m == 0 {
            return Err("Lunar eclipses are never annular");
        }
    }
    if m == 0 {
        return Ok(None);
    }
    if m & ECL_TYPES_LUNAR == 0 {
        return Err("ifltype selects no possible lunar eclipse type");
    }
    Ok(Some(m))
}

/// Global lunar eclipse finder `swe_lun_eclipse_when`.
///
/// `tret`: [0] greatest eclipse, [2]/[3] begin/end of the partial (umbral) phase,
/// [4]/[5] begin/end of totality, [6]/[7] begin/end of the penumbral phase; others 0. UT.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_lun_eclipse_when(
    tjd_start: f64,
    ifl: c_int,
    ifltype: c_int,
    tret: *mut f64,
    backward: c_int,
    serr: *mut c_char,
) -> c_int {
    if tret.is_null() {
        write_c_err(serr, "Null tret buffer in swe_lun_eclipse_when");
        return -1;
    }
    let out = unsafe { std::slice::from_raw_parts_mut(tret, 10) };
    out.fill(0.0);
    if !tjd_start.is_finite() {
        write_c_err(serr, "Invalid start time in swe_lun_eclipse_when");
        return -1;
    }
    let mask = match lunar_type_mask(ifltype) {
        Ok(m) => m,
        Err(msg) => {
            write_c_err(serr, msg);
            return -1;
        }
    };
    let ephe = ephe_flag(ifl);
    match search_lunations(
        tjd_start,
        backward != 0,
        true,
        ephe,
        |t_syz| lunar_event(t_syz, ephe),
        |ev| ev.tret[0],
        |ev| mask.is_none_or(|m| ev.flags & m != 0),
    ) {
        Ok(ev) => {
            out.copy_from_slice(&ev.tret);
            ev.flags as c_int
        }
        Err(msg) => {
            write_c_err(serr, &msg);
            -1
        }
    }
}
