//! Visibility to the eye and heliacal risings: `swe_vis_limit_mag`, `swe_heliacal_ut`,
//! `swe_heliacal_pheno_ut`, `swe_heliacal_angle`, `swe_topo_arcus_visionis`, `swe_set_lapse_rate`.
//!
//! Clean-room (Apache-2.0). Limiting magnitude: B. E. Schaefer, "Telescopic limiting magnitudes"
//! (PASP 102, 212, 1990), "Astronomy and the limits of vision" (Vistas in Astronomy 36, 311, 1993) and
//! the program VISLIMIT (Sky & Telescope, May 1998); pupil size: R. H. Garstang, Mem. S.A.It. 71, 83
//! (2000), as quoted by Cinzano, Falchi & Elvidge (MNRAS 323, 34, 2001). Crescent: B. D. Yallop, NAO
//! Technical Note 69 (1997). Scale heights, the daylight-to-night change of the extinction, and the
//! meaning of every argument and result: the programmer's manual and calls of the reference library's
//! public functions.

use std::os::raw::{c_char, c_int};

use crate::astrometry::{swe_pheno_ut, swe_revjul, write_c_err, AU_KM};
use crate::bindings::*;
use crate::compat::{difdeg2n, old_lookup};
use crate::eclipse::{Body, EARTH_A_KM};
use crate::houses::{swe_refrac_extended, swe_rise_trans};
use crate::local_eclipse::{gast_rad, geopos_arg, site_vector, start};

const OPTICAL_PARAMS: i32 = 512;
const NO_DETAILS: i32 = 1024;
const VISLIM_DARK: i32 = 4096;
const VISLIM_NOMOON: i32 = 8192;
/// Where a Sun or Moon that is to be left out is put.
const NADIR: f64 = -90.0;
/// Sky brightness units: erg/(cm² s µm arcsec²) in a nanolambert.
const NANOLAMBERT: f64 = 1.02e-15;
/// Nanolamberts below which the eye sees with its rods.
const NIGHT_VISION: f64 = 1645.0;
/// Value of the time and angle fields that do not apply.
const NO_TIME: f64 = 99_999_999.0;
const NO_ARC: f64 = 99.0;

thread_local! {
    static LAPSE_RATE: std::cell::Cell<f64> = const { std::cell::Cell::new(0.0065) };
}

/// Fall of the temperature with height (K/m) that `swe_azalt` uses for the horizon.
pub(crate) fn lapse_rate() -> f64 {
    LAPSE_RATE.get()
}

#[unsafe(no_mangle)]
pub extern "C" fn swe_set_lapse_rate(lapse_rate: f64) {
    if lapse_rate.is_finite() {
        LAPSE_RATE.set(lapse_rate);
    }
}

// ---------------------------------------------------------------------------------------
// Air, eye and sky
// ---------------------------------------------------------------------------------------

#[derive(Clone, Copy)]
struct Air {
    press: f64,
    temp: f64,
    humidity: f64,
    /// 0: from the weather; below 1: extinction in magnitudes; otherwise visual range in km.
    clarity: f64,
}

#[derive(Clone, Copy)]
struct Eye {
    age: f64,
    snellen: f64,
    binocular: bool,
    magnification: f64,
    aperture_mm: f64,
    transmission: f64,
}

struct Observer {
    geopos: [f64; 3],
    air: Air,
    eye: Eye,
}

unsafe fn observer(dgeo: *const f64, datm: *const f64, dobs: *const f64, helflag: i32) -> Result<Observer, String> {
    let geopos = unsafe { geopos_arg(dgeo) }
        .map_err(|_| "location for heliacal events must be valid and between -500 and 25000 m above sea".to_string())?;
    let read = |p: *const f64, n: usize| -> Vec<f64> {
        (0..n).map(|i| if p.is_null() { 0.0 } else { unsafe { *p.add(i) } }).collect()
    };
    let (a, o) = (read(datm, 4), read(dobs, if helflag & OPTICAL_PARAMS != 0 { 6 } else { 2 }));
    if !a.iter().chain(&o).all(|v| v.is_finite()) {
        return Err("invalid atmosphere or observer".to_string());
    }
    let mut air = Air { press: a[0], temp: a[1], humidity: a[2].clamp(1e-8, 99.999_999), clarity: a[3].max(0.0) };
    if air.press <= 0.0 {
        air.press = 1013.25 * (1.0 - 0.0065 * geopos[2] / 288.0).powf(5.255);
        if a[1] == 0.0 {
            air.temp = 15.0 - 0.0065 * geopos[2];
        }
        if a[2] == 0.0 {
            air.humidity = 40.0;
        }
    }
    let or = |v: f64, default: f64| if v <= 0.0 { default } else { v };
    let optics = |i: usize| o.get(i).copied().unwrap_or(0.0);
    let eye = Eye {
        age: or(o[0], 36.0),
        snellen: or(o[1], 1.0),
        binocular: optics(2) != 0.0 || optics(3) == 0.0,
        magnification: or(optics(3), 1.0),
        aperture_mm: optics(4),
        transmission: or(optics(5), 1.0),
    };
    Ok(Observer { geopos, air, eye })
}

/// Extinction at the zenith, in magnitudes.
struct Extinction {
    gas: f64,
    aerosol: f64,
    ozone: f64,
    water: f64,
    /// Pressure in atmospheres, by which every air mass is multiplied.
    pressure: f64,
}

/// `1.0` by day, `0.0` by night: the eye's best wavelength moves from 0.55 to 0.51 µm in twilight.
fn daylight(sun_alt: f64) -> f64 {
    ((sun_alt + 18.0) / 6.0).clamp(0.0, 1.0)
}

impl Extinction {
    fn new(o: &Observer, tjd_ut: f64, sun_alt: f64) -> Self {
        let (mut y, mut m, mut d, mut h) = (0, 0, 0, 0.0);
        unsafe { swe_revjul(tjd_ut, 1, &mut y, &mut m, &mut d, &mut h) };
        let season = ((m as f64 + (d as f64 - 1.0) / 30.4 - 3.69) * 30.0).to_radians();
        let (lat, height) = (o.geopos[1].to_radians(), o.geopos[2]);
        let night = 1.0 - daylight(sun_alt);
        let wave = (0.55 - 0.04 * night) / 0.55;
        let humidity = o.air.humidity / 100.0;
        let gas = 0.1066 * wave.powi(-4) * (-height / 8515.0).exp();
        let water = 0.94 * 0.031 * humidity * (o.air.temp / 15.0).exp() * (-height / 3000.0).exp();
        let ozone = 0.031 * (1.0 - 0.696 * night) * (3.0 + 0.4 * (lat * season.cos() - (3.0 * lat).cos())) / 3.0;
        let aerosol = if o.air.clarity >= 1.0 {
            // Koschmieder's law, less what gas and water vapour take near the ground.
            1.0857 * 3.912 / o.air.clarity * 3.745 - 3.745 * (gas / 8.515 + water / 3.0)
        } else if o.air.clarity > 0.0 {
            o.air.clarity - gas - water - ozone
        } else {
            let hemisphere = if o.geopos[1] > 0.0 { 1.0 } else { -1.0 };
            0.1 * wave.powf(-1.3)
                * (1.0 - 0.32 / humidity.ln()).powf(1.33)
                * (1.0 + 0.33 * hemisphere * season.sin())
                * (-height / 3745.0).exp()
        };
        Self { gas, aerosol: aerosol.max(0.0), ozone, water, pressure: o.air.press / 1013.25 }
    }

    fn zenith(&self) -> f64 {
        self.gas + self.aerosol + self.ozone + self.water
    }

    /// Loss along the line of sight to the altitude `alt`.
    fn toward(&self, alt: f64) -> f64 {
        let sin_alt = alt.to_radians().sin();
        let mass = |scale_km: f64| {
            let s = scale_km.sqrt();
            1.0 / (sin_alt + 0.01 * s * (-30.0 * sin_alt / s).exp())
        };
        let ozone = 1.0 / (1.0 - (alt.to_radians().cos() / (1.0 + 20.0 / 6378.0)).powi(2)).sqrt();
        (self.gas * mass(8.515) + self.aerosol * mass(3.745) + self.ozone * ozone + self.water * mass(3.0)) * self.pressure
    }
}

fn separation(alt1: f64, az1: f64, alt2: f64, az2: f64) -> f64 {
    let (a, b, d) = (alt1.to_radians(), alt2.to_radians(), (az1 - az2).to_radians());
    (a.sin() * b.sin() + a.cos() * b.cos() * d.cos()).clamp(-1.0, 1.0).acos().to_degrees()
}

/// Sun and Moon over the horizon, as far as they light the sky.
#[derive(Clone, Copy)]
struct Lights {
    sun_alt: f64,
    sun_az: f64,
    moon_alt: f64,
    moon_az: f64,
    /// Phase angle, 0 at full Moon.
    moon_phase: f64,
}

/// Brightness of the sky in nanolamberts (VISLIMIT, V band).
fn sky_brightness(tjd_ut: f64, alt: f64, az: f64, l: &Lights, ext: &Extinction) -> f64 {
    const SUN_MAG: f64 = -26.74 + 11.05;
    let k = ext.zenith();
    let mass = |alt: f64| {
        let s = alt.to_radians().sin();
        ext.pressure / (s + 0.025 * (-11.0 * s).exp())
    };
    let through = |x: f64| 10f64.powf(-0.4 * k * x);
    let passed = through(mass(alt));
    // Light scattered from a body at the distance `r`, whose own light is dimmed to the part `c`.
    let scattered = |r: f64, c: f64| {
        let near = 6.2e7 / (r * r) + 10f64.powf(6.15 - r / 40.0);
        (near + 10f64.powf(5.36) * (1.06 + r.to_radians().cos().powi(2))) * c + 440_000.0 * (1.0 - c)
    };
    let z = 90.0 - alt;
    let year = 2000.0 + (tjd_ut - 2_451_545.0) / 365.25;
    let solar_cycle = 1.0 + 0.3 * (std::f64::consts::TAU * (year - 1990.33) / 11.1).cos();
    let night = 1e-13 * solar_cycle * (0.4 + 0.6 / (1.0 - 0.96 * z.to_radians().sin().powi(2)).sqrt()) * passed;
    let mut b = night;
    if l.sun_alt > NADIR {
        let r = separation(alt, az, l.sun_alt, l.sun_az).max(0.1);
        let twilight = 10f64.powf(-0.4 * (SUN_MAG + 32.5 - l.sun_alt - z / (360.0 * k.max(1e-6)))) * (100.0 / r);
        let sun_mass = if l.sun_alt > 0.0 { mass(l.sun_alt) } else { 40.0 };
        let day = 10f64.powf(-0.4 * (SUN_MAG + 43.27)) * scattered(r, through(sun_mass));
        b += twilight.min(day) * (1.0 - passed);
    }
    if l.moon_alt > 0.0 {
        let r = separation(alt, az, l.moon_alt, l.moon_az).max(0.1);
        let mag = -12.73 + 0.026 * l.moon_phase + 4e-9 * l.moon_phase.powi(4) + 11.05;
        b += 10f64.powf(-0.4 * (mag + 43.27)) * scattered(r, through(mass(l.moon_alt))) * (1.0 - passed);
    }
    b / NANOLAMBERT
}

/// Faintest star seen against a sky of `b` nanolamberts, before extinction.
fn eye_limit(eye: &Eye, b: f64) -> f64 {
    let night = b < NIGHT_VISION;
    let q = (0.4 * b.max(1e-9).log10() - 2.2).tanh();
    let pupil = |age: f64| 5.34 - 0.0211 * age - (2.36 - 0.0127 * age) * q;
    let standard = pupil(23.0);
    let one_eye = if eye.binocular { 1.0 } else { 1.41 };
    // `star`: loss of the star's light; `sky`: what the same change does to the background. The
    // reference multiplies the background by the loss where Schaefer divides; kept, for equal dates.
    let (star, sky) = if eye.magnification > 1.0 && eye.aperture_mm > 0.0 {
        let exit_pupil = eye.aperture_mm / eye.magnification;
        let edge = if !night && exit_pupil < standard {
            // Stiles-Crawford: the rim of the pupil counts less for the cones.
            let part = |p: f64| 1.0 - (-0.026 * p * p).exp();
            (exit_pupil / standard).powi(2) * part(standard) / part(exit_pupil)
        } else {
            1.0
        };
        let f = one_eye / eye.transmission * (standard / eye.aperture_mm).powi(2) * edge;
        (f, f * eye.magnification * eye.magnification)
    } else {
        let f = one_eye * (standard / pupil(eye.age.max(23.0))).powi(2);
        (f, f)
    };
    // Hecht's threshold; colour terms for a sky of B-V = 0.7 and a star of 0.5.
    let threshold = if night {
        10f64.powf(-9.8 - 0.3) * (1.0 + (10f64.powf(-1.9 - 0.26) * b * sky).sqrt()).powi(2)
    } else {
        10f64.powf(-8.350_001) * (1.0 + (10f64.powf(-5.9) * b * sky).sqrt()).powi(2)
    };
    -16.57 - 2.5 * (threshold * star / (eye.snellen * eye.snellen)).log10()
}

struct Limit {
    mag: f64,
    night_vision: bool,
}

/// Limiting magnitude toward the true altitude `alt`.
fn limiting_magnitude(o: &Observer, tjd_ut: f64, alt: f64, az: f64, l: &Lights) -> Limit {
    let ext = Extinction::new(o, tjd_ut, l.sun_alt);
    let seen = o.refracted(alt);
    let b = sky_brightness(tjd_ut, seen, az, l, &ext);
    let night = b < NIGHT_VISION;
    let loss = ext.toward(seen) * if night { 1.2 } else { 1.0 };
    Limit { mag: eye_limit(&o.eye, b) - loss, night_vision: night }
}

impl Observer {
    fn refracted(&self, alt: f64) -> f64 {
        unsafe {
            swe_refrac_extended(
                alt, self.geopos[2], self.air.press, self.air.temp, 0.0065, SE_TRUE_TO_APP as c_int, std::ptr::null_mut(),
            )
        }
    }
}

// ---------------------------------------------------------------------------------------
// Bodies over the horizon
// ---------------------------------------------------------------------------------------

struct Object {
    body: Body,
    star_mag: f64,
    name: String,
}

unsafe fn object_arg(name: *const c_char) -> Result<Object, String> {
    if name.is_null() {
        return Err("no object name given".to_string());
    }
    let name = unsafe { std::ffi::CStr::from_ptr(name) }.to_string_lossy().trim().to_string();
    const PLANETS: [&str; 10] =
        ["sun", "moon", "mercury", "venus", "mars", "jupiter", "saturn", "uranus", "neptune", "pluto"];
    if let Some(ipl) = PLANETS.iter().position(|p| p.eq_ignore_ascii_case(&name)) {
        return Ok(Object { body: Body { ipl: ipl as i32, star: String::new(), radius_km: 0.0 }, star_mag: 0.0, name });
    }
    let row = old_lookup(&name).ok_or_else(|| format!("star {name} not found"))?;
    Ok(Object { body: Body { ipl: -1, star: format!(",{}", row.key), radius_km: 0.0 }, star_mag: row.vmag, name })
}

impl Object {
    fn is(&self, planet: u32) -> bool {
        self.body.star.is_empty() && self.body.ipl == planet as i32
    }

    fn pheno(&self, tjd_ut: f64, ephe: i32) -> Result<[f64; 20], String> {
        let (mut attr, mut err) = ([0.0; 20], [0 as c_char; 256]);
        if unsafe { swe_pheno_ut(tjd_ut, self.body.ipl, ephe, attr.as_mut_ptr(), err.as_mut_ptr()) } < 0 {
            return Err(unsafe { std::ffi::CStr::from_ptr(err.as_ptr()) }.to_string_lossy().into_owned());
        }
        Ok(attr)
    }

    fn magnitude(&self, tjd_ut: f64, geopos: &[f64; 3], ephe: i32) -> Result<f64, String> {
        if !self.body.star.is_empty() {
            return Ok(self.star_mag);
        }
        if !self.is(SE_MOON) {
            return Ok(self.pheno(tjd_ut, ephe)?[4]);
        }
        // The crescent depends on where one stands; the caller's own place is put back.
        let (set, lon, lat, height) = crate::cache::save_topo_tls();
        crate::cache::set_topo_tls(geopos[0], geopos[1], geopos[2]);
        let attr = self.pheno(tjd_ut, ephe | SEFLG_TOPOCTR as i32);
        crate::cache::restore_topo_tls(set, lon, lat, height);
        Ok(attr?[4])
    }
}

#[derive(Clone, Copy)]
struct Horizontal {
    az: f64,
    /// Seen from the place, without refraction.
    alt: f64,
    /// Seen from the Earth's centre.
    geo_alt: f64,
}

fn horizontal(body: &Body, tjd_ut: f64, geopos: &[f64; 3], ephe: i32) -> Result<Horizontal, String> {
    let p = body.position(tjd_ut, ephe | SEFLG_EQUATORIAL as i32)?;
    let hour = p[0].to_radians() - gast_rad(tjd_ut) - geopos[0].to_radians();
    let dec = p[1].to_radians();
    let (sl, cl) = geopos[1].to_radians().sin_cos();
    // Axes: meridian on the equator, east, pole.
    let v = [dec.cos() * hour.cos(), dec.cos() * hour.sin(), dec.sin()];
    let up = |v: [f64; 3]| (v[0] * cl + v[2] * sl, v[2] * cl - v[0] * sl, v[1]);
    let alt = |v: [f64; 3]| {
        let (u, n, e) = up(v);
        u.atan2(n.hypot(e)).to_degrees()
    };
    let s = site_vector(&[0.0, geopos[1], geopos[2]]);
    let dist = if body.star.is_empty() { p[2] * AU_KM / EARTH_A_KM } else { f64::INFINITY };
    let topo = std::array::from_fn(|i| v[i] - s[i] / dist);
    let (_, n, e) = up(topo);
    // Counted from the north through the east, unlike `swe_azalt`.
    Ok(Horizontal { az: e.atan2(n).to_degrees().rem_euclid(360.0), alt: alt(topo), geo_alt: alt(v) })
}

struct Scene<'a> {
    observer: &'a Observer,
    object: &'a Object,
    helflag: i32,
    ephe: i32,
}

impl Scene<'_> {
    fn lights(&self, tjd_ut: f64) -> Result<Lights, String> {
        let dark = self.helflag & VISLIM_DARK != 0;
        let mut l = Lights { sun_alt: NADIR, sun_az: 0.0, moon_alt: NADIR, moon_az: 0.0, moon_phase: 0.0 };
        if !dark {
            let sun = horizontal(&Body::sun(), tjd_ut, &self.observer.geopos, self.ephe)?;
            (l.sun_alt, l.sun_az) = (sun.alt, sun.az);
        }
        if !dark && self.helflag & VISLIM_NOMOON == 0 && !self.object.is(SE_MOON) {
            let moon = Object {
                body: Body { ipl: SE_MOON as i32, star: String::new(), radius_km: 0.0 },
                star_mag: 0.0,
                name: String::new(),
            };
            let at = horizontal(&moon.body, tjd_ut, &self.observer.geopos, self.ephe)?;
            (l.moon_alt, l.moon_az) = (at.alt, at.az);
            if at.alt > 0.0 {
                l.moon_phase = moon.pheno(tjd_ut, self.ephe)?[0];
            }
        }
        Ok(l)
    }

    /// Magnitudes by which the object exceeds the limit; far below zero while it is under the horizon.
    fn margin(&self, tjd_ut: f64, mag: f64) -> Result<f64, String> {
        let at = horizontal(&self.object.body, tjd_ut, &self.observer.geopos, self.ephe)?;
        if at.alt <= 0.0 {
            return Ok(-1000.0 + at.alt);
        }
        let l = self.lights(tjd_ut)?;
        Ok(limiting_magnitude(self.observer, tjd_ut, at.alt, at.az, &l).mag - mag)
    }
}

// ---------------------------------------------------------------------------------------
// Arcus visionis
// ---------------------------------------------------------------------------------------

/// Smallest difference of altitude between object and Sun with which the object is seen.
fn arcus_visionis(o: &Observer, tjd_ut: f64, mag: f64, alt: f64, az: f64, l: &Lights) -> f64 {
    let seen = |sun_alt: f64| {
        // The Moon's phase follows from where the Sun is put.
        let moon_phase = 180.0 - separation(sun_alt, l.sun_az, l.moon_alt, l.moon_az);
        limiting_magnitude(o, tjd_ut, alt, az, &Lights { sun_alt, moon_phase, ..*l }).mag >= mag
    };
    if alt <= 0.0 {
        return NO_ARC;
    }
    let mut above = 0.0;
    if seen(above) {
        return alt;
    }
    // Below 25° under the horizon the Sun no longer counts.
    while above > -25.0 {
        let below = above - 0.25;
        if seen(below) {
            let (mut a, mut b) = (above, below);
            for _ in 0..30 {
                let m = 0.5 * (a + b);
                if seen(m) { b = m } else { a = m }
            }
            return alt - b;
        }
        above = below;
    }
    NO_ARC
}

/// The altitude at which the arcus visionis is smallest: altitude, arcus, altitude of the Sun.
fn heliacal_angle(o: &Observer, tjd_ut: f64, mag: f64, az: f64, l: &Lights) -> [f64; 3] {
    let arc = |alt: f64| arcus_visionis(o, tjd_ut, mag, alt, az, l);
    let best = |from: f64, step: f64, n: usize| {
        (0..n).map(|i| from + step * i as f64).filter(|a| *a > 0.0).map(|a| (a, arc(a))).min_by(|x, y| x.1.total_cmp(&y.1))
    };
    let mut at = best(0.5, 0.5, 60).unwrap_or((0.0, NO_ARC));
    for step in [0.1, 0.02, 0.004] {
        at = best(at.0 - 5.0 * step, step, 11).unwrap_or(at);
    }
    [at.0, at.1, at.0 - at.1]
}

// ---------------------------------------------------------------------------------------
// Heliacal events
// ---------------------------------------------------------------------------------------

const MORNING_FIRST: i32 = 1;
const EVENING_LAST: i32 = 2;
const EVENING_FIRST: i32 = 3;
const MORNING_LAST: i32 = 4;

struct View {
    begin: f64,
    best: f64,
    end: f64,
}

fn bisect(mut a: f64, mut b: f64, f: impl Fn(f64) -> Result<bool, String>) -> Result<f64, String> {
    for _ in 0..24 {
        let m = 0.5 * (a + b);
        if f(m)? { b = m } else { a = m }
    }
    Ok(b)
}

impl Scene<'_> {
    /// When the object is seen in the morning or evening twilight of the day of local noon `noon`.
    fn view(&self, noon: f64, morning: bool, details: bool) -> Result<Option<View>, String> {
        const MINUTE: f64 = 1.0 / 1440.0;
        const STEP: f64 = 4.0 * MINUTE;
        let side = if morning { -1.0 } else { 1.0 };
        let sun_down = |t: f64| Ok(horizontal(&Body::sun(), t, &self.observer.geopos, self.ephe)?.alt < 0.0);
        let sunset = bisect(noon, noon + side * 0.5, sun_down)?;
        let night = ((noon + side * 0.5 - sunset) * side).min(0.2);
        let mag = self.object.magnitude(sunset, &self.observer.geopos, self.ephe)?;
        let margin = |t: f64| self.margin(t, mag);
        let mut best = (sunset, f64::NEG_INFINITY);
        let mut offset = -0.02;
        while offset < night {
            let t = sunset + side * offset;
            let m = margin(t)?;
            if m > best.1 {
                best = (t, m);
            }
            offset += STEP;
        }
        if best.1 < -999.0 {
            return Ok(None);
        }
        for step in [1.0 * MINUTE, 0.2 * MINUTE, 0.04 * MINUTE] {
            for i in -4..=4 {
                let t = best.0 + i as f64 * step;
                let m = margin(t)?;
                if m > best.1 {
                    best = (t, m);
                }
            }
        }
        if best.1 < 0.0 {
            return Ok(None);
        }
        if !details {
            return Ok(Some(View { begin: best.0, best: best.0, end: best.0 }));
        }
        let edge = |dir: f64| -> Result<f64, String> {
            let mut t = best.0;
            while (t - best.0).abs() < 0.6 {
                let next = t + dir * 2.0 * MINUTE;
                if margin(next)? < 0.0 {
                    return bisect(t, next, |x| Ok(margin(x)? < 0.0));
                }
                t = next;
            }
            Ok(t)
        };
        Ok(Some(View { begin: edge(-1.0)?, best: best.0, end: edge(1.0)? }))
    }

    /// Conjunction with the Sun in longitude at or after `t`; `inferior` chooses for Mercury and Venus.
    fn conjunction(&self, mut t: f64, inferior: Option<bool>, end: f64) -> Result<Option<f64>, String> {
        let elongation = |t: f64| -> Result<(f64, bool), String> {
            let p = self.object.body.position(t, self.ephe)?;
            let s = Body::sun().position(t, self.ephe)?;
            Ok((difdeg2n(p[0], s[0]), p[2] < s[2]))
        };
        let step = if self.object.is(SE_MOON) { 1.0 } else { 4.0 };
        let mut before = elongation(t)?;
        while t < end {
            let after = elongation(t + step)?;
            if before.0.signum() != after.0.signum()
                && (before.0 - after.0).abs() < 90.0
                && inferior.is_none_or(|i| i == after.1)
            {
                return bisect(t, t + step, |x| Ok(elongation(x)?.0.signum() == after.0.signum())).map(Some);
            }
            (t, before) = (t + step, after);
        }
        Ok(None)
    }

    fn event(&self, tjd_start: f64, event: i32) -> Result<View, String> {
        let inner = self.object.is(SE_MERCURY) || self.object.is(SE_VENUS);
        let morning = matches!(event, MORNING_FIRST | MORNING_LAST);
        // Days run from the conjunction away from it: forward to a first, back to a last appearance.
        let away = if matches!(event, MORNING_FIRST | EVENING_FIRST) { 1.0 } else { -1.0 };
        let inferior = inner.then_some(matches!(event, MORNING_FIRST | EVENING_LAST));
        // How long the object may stay unseen after a conjunction, and the time between conjunctions.
        let (reach, synodic) = match self.object.body.ipl as u32 {
            _ if !self.object.body.star.is_empty() => (182, 366.0),
            SE_MOON => (12, 30.0),
            SE_MERCURY => (50, 118.0),
            SE_VENUS => (280, 585.0),
            SE_MARS => (300, 800.0),
            _ => (182, 400.0),
        };
        let details = self.helflag & NO_DETAILS == 0;
        let end = tjd_start + 5.0 * synodic;
        let mut from = tjd_start - if away > 0.0 { reach as f64 } else { 20.0 };
        while let Some(t) = self.conjunction(from, inferior, end)? {
            let lon = self.observer.geopos[0] / 360.0;
            let noon = |day: i32| (t + lon).round() - lon + away * day as f64;
            let seen = |day: i32| self.view(noon(day), morning, false).map(|v| v.is_some());
            let mut day = 0;
            let found = if seen(day)? {
                // Already (or still) seen at the conjunction: the event lies on its other side.
                while day > -reach && seen(day - 1)? {
                    day -= 1;
                }
                day > -reach
            } else {
                while day < reach && !seen(day)? {
                    day += 1;
                }
                day < reach
            };
            if found && noon(day) + 1.0 >= tjd_start {
                if let Some(v) = self.view(noon(day), morning, details)? {
                    if v.begin >= tjd_start {
                        return Ok(v);
                    }
                }
            }
            from = t + if self.object.is(SE_MOON) { 5.0 } else { 20.0 };
        }
        Err("no heliacal date found within 5 synodic periods".to_string())
    }
}

/// Which events a body has; the Sun has none.
fn check_event(object: &Object, event: i32) -> Result<(), String> {
    let name = &object.name;
    if object.is(SE_SUN) {
        return Err("the sun has no heliacal rising or setting".to_string());
    }
    let kind = match event {
        MORNING_FIRST => "morning first",
        EVENING_LAST => "evening last",
        EVENING_FIRST => "evening first",
        MORNING_LAST => "morning last",
        5 => return Err(format!("acronychal rising (event type 5) is not provided for {name}")),
        6 => return Err(format!("acronychal setting (event type 6) is not provided for {name}")),
        _ => return Err(format!("event type {event} does not exist")),
    };
    let inner = object.is(SE_MERCURY) || object.is(SE_VENUS);
    let exists = match event {
        MORNING_FIRST | EVENING_LAST => !object.is(SE_MOON),
        _ => inner || object.is(SE_MOON),
    };
    if exists { Ok(()) } else { Err(format!("{kind} (event type {event}) does not exist for {name}")) }
}

// ---------------------------------------------------------------------------------------
// Details of an event
// ---------------------------------------------------------------------------------------

/// Yallop's test of the new crescent: width (degrees), q and its class 1 (A) to 6 (F).
fn crescent(parallax: f64, geo_alt: f64, arcl: f64, arcv: f64) -> [f64; 3] {
    let semidiameter = 0.27245 * parallax * (1.0 + geo_alt.to_radians().sin() * parallax.to_radians().sin());
    let width = semidiameter * (1.0 - arcl.to_radians().cos());
    let w = width * 60.0;
    let q = (arcv - (11.8371 - 6.3226 * w + 0.7319 * w * w - 0.1018 * w * w * w)) / 10.0;
    let class = [0.216, -0.014, -0.160, -0.232, -0.293].iter().filter(|limit| q <= **limit).count();
    [width, q, class as f64 + 1.0]
}

impl Scene<'_> {
    /// Rising or setting nearest to `t`, at the centre of the disc.
    fn horizon_crossing(&self, body: &Body, rise: bool, t: f64) -> Option<f64> {
        let star = std::ffi::CString::new(body.star.as_str()).unwrap_or_default();
        let star_ptr = if body.star.is_empty() { std::ptr::null() } else { star.as_ptr() };
        let event = if rise { SE_CALC_RISE } else { SE_CALC_SET } | SE_BIT_DISC_CENTER;
        let air = &self.observer.air;
        let next = |from: f64| {
            let mut x = 0.0;
            let rc = unsafe {
                swe_rise_trans(
                    from, body.ipl, star_ptr, self.ephe, event as c_int, self.observer.geopos.as_ptr(), air.press,
                    air.temp, &mut x, std::ptr::null_mut(),
                )
            };
            (rc >= 0).then_some(x)
        };
        next(t - 0.5)
    }

    fn details(&self, t: f64, event: i32) -> Result<[f64; 30], String> {
        let (o, rising) = (self.observer, matches!(event, MORNING_FIRST | MORNING_LAST));
        let at = horizontal(&self.object.body, t, &o.geopos, self.ephe)?;
        let sun = horizontal(&Body::sun(), t, &o.geopos, self.ephe)?;
        let l = self.lights(t)?;
        let mag = self.object.magnitude(t, &o.geopos, self.ephe)?;
        let mut d = [0.0; 30];
        let arc_light = |arc: f64, az: f64| (arc.to_radians().cos() * az.to_radians().cos()).acos().to_degrees();
        d[0] = at.alt;
        d[1] = o.refracted(at.alt);
        d[2] = at.geo_alt;
        d[3] = at.az;
        d[4] = sun.alt;
        d[5] = sun.az;
        d[6] = at.alt - sun.alt;
        d[7] = at.geo_alt - sun.alt;
        d[8] = sun.az - at.az;
        d[9] = arc_light(d[7], d[8]);
        d[10] = Extinction::new(o, t, sun.alt).zenith();
        d[11] = arcus_visionis(o, t, mag, at.alt, at.az, &l);
        d[12..=15].fill(NO_TIME);
        d[19] = at.geo_alt - at.alt;
        d[20] = mag;
        d[21] = NO_TIME;
        (d[26], d[27]) = if self.object.body.star.is_empty() {
            let elongation = separation(at.alt, at.az, sun.alt, sun.az);
            let moon = self.object.is(SE_MOON);
            let lit = if moon { (1.0 - elongation.to_radians().cos()) / 2.0 } else { self.object.pheno(t, self.ephe)?[1] };
            (elongation, lit * 100.0)
        } else {
            (arc_light(d[6], d[8]), 100.0)
        };
        let sun_crossing = self.horizon_crossing(&Body::sun(), rising, t);
        d[22] = sun_crossing.unwrap_or(NO_TIME);
        let noon = t + if rising { 0.25 } else { -0.25 };
        if let Some(v) = self.view((noon + o.geopos[0] / 360.0).round() - o.geopos[0] / 360.0, rising, true)? {
            (d[12], d[13], d[14]) = (v.begin, v.best, v.end);
            d[24] = v.end - v.begin;
        }
        if let (Some(s), Some(b)) = (sun_crossing, sun_crossing.and_then(|s| self.horizon_crossing(&self.object.body, rising, s)))
        {
            d[21] = b;
            d[23] = b - s;
            if self.object.is(SE_MOON) {
                d[15] = s + 4.0 / 9.0 * d[23];
            }
        }
        if self.object.is(SE_MOON) {
            let [width, q, class] = crescent(d[19], at.geo_alt, d[9], d[7]);
            (d[16], d[17], d[18]) = (width, q, class);
            // Length of the crescent for the Moon's mean diameter.
            let (diameter, w) = (31.08, width * 60.0);
            d[25] = if w > 0.0 { ((diameter - 0.15 * (diameter + w) / w) / 60.0).max(0.0) } else { 0.0 };
        }
        Ok(d)
    }
}

// ---------------------------------------------------------------------------------------
// C interface
// ---------------------------------------------------------------------------------------

/// Copies results out; -1 and the message on error.
unsafe fn give(r: Result<(i32, Vec<f64>), String>, dret: *mut f64, serr: *mut c_char) -> c_int {
    match r {
        Ok((code, v)) => {
            if !dret.is_null() {
                unsafe { std::ptr::copy_nonoverlapping(v.as_ptr(), dret, v.len()) };
            }
            code
        }
        Err(msg) => {
            write_c_err(serr, &msg);
            -1
        }
    }
}

const EPHE_MASK: i32 = SEFLG_EPHE_FLAGS as i32;

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_vis_limit_mag(
    tjdut: f64,
    dgeo: *const f64,
    datm: *const f64,
    dobs: *const f64,
    object_name: *const c_char,
    helflag: c_int,
    dret: *mut f64,
    serr: *mut c_char,
) -> c_int {
    let run = || -> Result<(i32, Vec<f64>), String> {
        start(tjdut)?;
        let (observer, object) = unsafe { (observer(dgeo, datm, dobs, helflag)?, object_arg(object_name)?) };
        if object.is(SE_SUN) {
            return Err("the limiting magnitude is not defined for the sun".to_string());
        }
        let scene = Scene { observer: &observer, object: &object, helflag, ephe: helflag & EPHE_MASK };
        let at = horizontal(&object.body, tjdut, &observer.geopos, scene.ephe)?;
        if at.alt < 0.0 {
            write_c_err(serr, "object is below local horizon");
            return Ok((-2, vec![-100.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]));
        }
        let l = scene.lights(tjdut)?;
        let limit = limiting_magnitude(&observer, tjdut, at.alt, at.az, &l);
        let mag = object.magnitude(tjdut, &observer.geopos, scene.ephe)?;
        Ok((limit.night_vision as i32, vec![limit.mag, at.alt, at.az, l.sun_alt, l.sun_az, l.moon_alt, l.moon_az, mag]))
    };
    unsafe { give(run(), dret, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_heliacal_ut(
    tjdstart: f64,
    dgeo: *const f64,
    datm: *const f64,
    dobs: *const f64,
    object_name: *const c_char,
    type_event: c_int,
    helflag: c_int,
    dret: *mut f64,
    serr: *mut c_char,
) -> c_int {
    let run = || -> Result<(i32, Vec<f64>), String> {
        start(tjdstart)?;
        let (observer, object) = unsafe { (observer(dgeo, datm, dobs, helflag)?, object_arg(object_name)?) };
        check_event(&object, type_event)?;
        let mut ecl = [0.0; 6];
        unsafe { crate::astrometry::swe_calc_ut(tjdstart, SE_ECL_NUT, 0, ecl.as_mut_ptr(), serr) };
        let max_lat = 90.0 - ecl[0] - 0.6;
        if observer.geopos[1].abs() > max_lat {
            return Err(format!(
                "heliacal events are not computed beyond geographic latitude {max_lat:.2} N/S \
                 (90 - obliquity - refraction), where the Sun does not rise or set on some days"
            ));
        }
        let scene = Scene { observer: &observer, object: &object, helflag, ephe: helflag & EPHE_MASK };
        let v = scene.event(tjdstart, type_event)?;
        Ok((0, if helflag & NO_DETAILS != 0 { vec![v.best, 0.0, 0.0] } else { vec![v.begin, v.best, v.end] }))
    };
    unsafe { give(run(), dret, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_heliacal_pheno_ut(
    tjd_ut: f64,
    dgeo: *const f64,
    datm: *const f64,
    dobs: *const f64,
    object_name: *const c_char,
    type_event: c_int,
    helflag: c_int,
    darr: *mut f64,
    serr: *mut c_char,
) -> c_int {
    let run = || -> Result<(i32, Vec<f64>), String> {
        start(tjd_ut)?;
        let (observer, object) = unsafe { (observer(dgeo, datm, dobs, helflag)?, object_arg(object_name)?) };
        check_event(&object, type_event)?;
        let scene = Scene { observer: &observer, object: &object, helflag, ephe: helflag & EPHE_MASK };
        Ok((0, scene.details(tjd_ut, type_event)?.to_vec()))
    };
    unsafe { give(run(), darr, serr) }
}

unsafe fn arc_call(
    tjdut: f64,
    [dgeo, datm, dobs]: [*const f64; 3],
    helflag: i32,
    values: &[f64],
    l: Lights,
    f: impl Fn(&Observer, &Lights) -> Vec<f64>,
    dret: *mut f64,
    serr: *mut c_char,
) -> c_int {
    let run = || -> Result<(i32, Vec<f64>), String> {
        start(tjdut)?;
        if !values.iter().chain(&[l.sun_az, l.moon_alt, l.moon_az]).all(|v| v.is_finite()) {
            return Err("invalid magnitude, azimuth or altitude".to_string());
        }
        let observer = unsafe { observer(dgeo, datm, dobs, helflag)? };
        Ok((0, f(&observer, &l)))
    };
    unsafe { give(run(), dret, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_heliacal_angle(
    tjdut: f64,
    dgeo: *const f64,
    datm: *const f64,
    dobs: *const f64,
    helflag: c_int,
    mag: f64,
    azi_obj: f64,
    azi_sun: f64,
    azi_moon: f64,
    alt_moon: f64,
    dret: *mut f64,
    serr: *mut c_char,
) -> c_int {
    let l = Lights { sun_alt: 0.0, sun_az: azi_sun, moon_alt: alt_moon, moon_az: azi_moon, moon_phase: 0.0 };
    let f = |o: &Observer, l: &Lights| heliacal_angle(o, tjdut, mag, azi_obj, l).to_vec();
    unsafe { arc_call(tjdut, [dgeo, datm, dobs], helflag, &[mag, azi_obj], l, f, dret, serr) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn swe_topo_arcus_visionis(
    tjdut: f64,
    dgeo: *const f64,
    datm: *const f64,
    dobs: *const f64,
    helflag: c_int,
    mag: f64,
    azi_obj: f64,
    alt_obj: f64,
    azi_sun: f64,
    azi_moon: f64,
    alt_moon: f64,
    dret: *mut f64,
    serr: *mut c_char,
) -> c_int {
    let l = Lights { sun_alt: 0.0, sun_az: azi_sun, moon_alt: alt_moon, moon_az: azi_moon, moon_phase: 0.0 };
    let f = |o: &Observer, l: &Lights| vec![arcus_visionis(o, tjdut, mag, alt_obj, azi_obj, l)];
    unsafe { arc_call(tjdut, [dgeo, datm, dobs], helflag, &[mag, azi_obj, alt_obj], l, f, dret, serr) }
}
