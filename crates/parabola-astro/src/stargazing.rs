//! Stargazing: when and where to look up, for one place, from the engine's own ephemeris.
//!
//! - [`night_report`]: one night's sunset, twilights, Moon, the truly dark window, the Milky Way
//!   core and the planets that are up.
//! - [`milky_way_season`]: the best nights for the galactic core over a date range.
//! - [`find_planet_parades`]: evenings and mornings with several bright planets up at once.
//! - [`meteor_showers`]: a year's major showers, with radiant height and Moon interference.
//! - [`stargazing_outlook`]: all of the above plus local eclipses, lunar occultations and
//!   lunations, as one dated list for alerts.
//!
//! A *night* runs from local mean noon to the next local mean noon (longitude, not time zone).
//! Altitudes are geometric (no refraction) from apparent equatorial positions of date and the
//! engine's apparent sidereal time; azimuths run from north through east. Rise, set and twilight
//! instants come from the engine's `swe_rise_trans`.

use std::os::raw::c_char;

use laminar_one::bindings::{
    SE_BIT_ASTRO_TWILIGHT, SE_BIT_CIVIL_TWILIGHT, SE_BIT_NAUTIC_TWILIGHT, SE_CALC_RISE, SE_CALC_SET,
    SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_SATURN, SE_SUN, SE_URANUS, SE_VENUS,
    SE_ECL_VISIBLE, SEFLG_EQUATORIAL, SEFLG_J2000, SEFLG_SWIEPH, swe_calc_ut, swe_fixstar2_ut,
    swe_pheno_ut, swe_rise_trans, swe_sidtime,
};
use laminar_one::local_eclipse::swe_lun_occult_when_loc;
use laminar_one::frames::mat3_apply;
use serde::{Deserialize, Serialize};

use crate::constellations::{icrs_to_true_of_date, jd_tt, sph, unit};
use crate::sky_events::{Observer, scan_sky_events};

/// Galactic centre (Sgr A* region), J2000: RA 17h45m40.04s, Dec -29°00'28.1".
const GC_RA_J2000: f64 = 266.416_833;
const GC_DEC_J2000: f64 = -29.007_806;
/// The core has to clear horizon haze to show its structure.
pub const CORE_MIN_ALT: f64 = 10.0;
/// Below this illuminated fraction the Moon does not spoil a dark sky.
pub const MOON_DARK_ILLUMINATION: f64 = 0.10;
const ASTRO_DARK: f64 = -18.0;
/// Geometric altitudes of the centre at rise/set: refraction plus semi-diameter (Sun), less parallax (Moon).
const SUN_H0: f64 = -0.833;
const MOON_H0: f64 = 0.125;
/// A planet counts as seen once it is this high and the Sun is below civil twilight.
const PLANET_MIN_ALT: f64 = 5.0;
const PLANET_SUN_MAX: f64 = -6.0;
/// Longest range for the scans (they sample every night).
pub const MAX_SCAN_DAYS: f64 = 3.0 * 366.0;

const NAKED_EYE: [(u32, &str); 5] =
    [(SE_MERCURY, "Mercury"), (SE_VENUS, "Venus"), (SE_MARS, "Mars"), (SE_JUPITER, "Jupiter"), (SE_SATURN, "Saturn")];
const PLANETS: [(u32, &str); 7] = [
    (SE_MERCURY, "Mercury"), (SE_VENUS, "Venus"), (SE_MARS, "Mars"), (SE_JUPITER, "Jupiter"),
    (SE_SATURN, "Saturn"), (SE_URANUS, "Uranus"), (SE_NEPTUNE, "Neptune"),
];

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Window {
    pub start_jd: f64,
    pub end_jd: f64,
}

impl Window {
    pub fn hours(&self) -> f64 {
        (self.end_jd - self.start_jd) * 24.0
    }
}

fn total_hours(w: &[Window]) -> f64 {
    w.iter().map(Window::hours).sum()
}

/// Altitudes every 15 minutes through the night, for drawing a timeline.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NightSample {
    pub jd_ut: f64,
    pub sun_alt: f64,
    pub moon_alt: f64,
    pub core_alt: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlanetTonight {
    pub name: String,
    pub magnitude: f64,
    /// "naked_eye" | "binoculars" | "telescope", from the magnitude.
    pub optics: String,
    pub rise_jd: Option<f64>,
    pub set_jd: Option<f64>,
    /// When it is at least 5° up with the Sun below -6°.
    pub windows: Vec<Window>,
    pub best_jd: Option<f64>,
    pub best_alt_deg: f64,
    pub best_az_deg: f64,
    /// Sky at the best moment: "civil" | "nautical" | "astronomical" | "night"; empty if never seen.
    pub sky_at_best: String,
    /// "evening" | "morning" | "all_night"; empty if never seen.
    pub part_of_night: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MilkyWayTonight {
    /// Core at least 10° up during the dark window.
    pub windows: Vec<Window>,
    pub hours: f64,
    pub best_jd: Option<f64>,
    pub best_alt_deg: f64,
    pub best_az_deg: f64,
    /// Highest the core ever gets at this latitude (on the meridian).
    pub highest_possible_alt_deg: f64,
    /// "good" | "low" (never 10° up) | "never" (never rises).
    pub visibility: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NightReport {
    pub lat: f64,
    pub lon: f64,
    /// Local mean noon that opens the night.
    pub night_start_jd: f64,
    pub sunset_jd: Option<f64>,
    pub civil_dusk_jd: Option<f64>,
    pub nautical_dusk_jd: Option<f64>,
    pub astro_dusk_jd: Option<f64>,
    pub astro_dawn_jd: Option<f64>,
    pub nautical_dawn_jd: Option<f64>,
    pub civil_dawn_jd: Option<f64>,
    pub sunrise_jd: Option<f64>,
    pub moonrise_jd: Option<f64>,
    pub moonset_jd: Option<f64>,
    /// At local midnight.
    pub moon_illumination: f64,
    pub moon_elongation_deg: f64,
    /// 0 new, 1 waxing crescent, 2 first quarter … 7 waning crescent.
    pub moon_phase_index: u8,
    pub moon_phase: String,
    /// Sun below -18° and the Moon down (or under 10% lit).
    pub dark_windows: Vec<Window>,
    pub dark_hours: f64,
    pub milky_way: MilkyWayTonight,
    pub planets: Vec<PlanetTonight>,
    pub samples: Vec<NightSample>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MilkyWayNight {
    pub night_start_jd: f64,
    pub window: Window,
    pub hours: f64,
    pub best_jd: f64,
    pub best_alt_deg: f64,
    pub moon_illumination: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MilkyWaySeason {
    pub highest_possible_alt_deg: f64,
    pub visibility: String,
    /// Best nights first.
    pub nights: Vec<MilkyWayNight>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ParadeBody {
    pub name: String,
    pub alt_deg: f64,
    pub az_deg: f64,
    pub ecliptic_lon_deg: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlanetParade {
    /// First and last night (local noon) of the run of nights.
    pub first_night_jd: f64,
    pub last_night_jd: f64,
    /// "evening" | "morning"
    pub part_of_night: String,
    /// Most bodies up together in the run, and when (best night).
    pub count: u32,
    pub best_jd: f64,
    pub bodies: Vec<ParadeBody>,
    /// Smallest arcs holding all the bodies.
    pub ecliptic_span_deg: f64,
    pub azimuth_span_deg: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MeteorShowerNight {
    pub code: String,
    pub name: String,
    pub peak_jd: f64,
    pub zhr: f64,
    pub radiant_ra_deg: f64,
    pub radiant_dec_deg: f64,
    pub velocity_kms: f64,
    pub night_start_jd: f64,
    /// Radiant height at the end of darkness (astronomical dawn, or nautical where there is none).
    pub radiant_alt_before_dawn_deg: f64,
    pub radiant_max_alt_deg: f64,
    pub best_jd: Option<f64>,
    pub moon_illumination: f64,
    /// Share of the dark hours with the Moon up.
    pub moon_up_fraction: f64,
    /// "none" | "some" | "strong"
    pub moon_interference: String,
    /// ZHR × sin(radiant altitude) at the best time; a ceiling under a perfect sky.
    pub expected_per_hour: f64,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StargazingEvent {
    pub jd_ut: f64,
    #[serde(default)]
    pub end_jd_ut: Option<f64>,
    /// "planet_parade" | "meteor_shower" | "milky_way" | "dark_weekend" | "eclipse" | "occultation"
    /// | "new_moon" | "full_moon"
    pub kind: String,
    /// English sentence; the app builds its own from the fields below.
    pub title: String,
    /// Parade: "evening" | "morning". Shower: Moon interference. Eclipse: "solar_total" etc.
    #[serde(default)]
    pub sub_type: String,
    /// Parade planets; occulted body; eclipsed body.
    #[serde(default)]
    pub bodies: Vec<String>,
    /// Meteor shower code (e.g. "PER").
    #[serde(default)]
    pub code: String,
    #[serde(default)]
    pub count: Option<u32>,
    /// Shower ZHR; Milky Way core hours; dark-weekend dark hours; eclipse local magnitude.
    #[serde(default)]
    pub value: Option<f64>,
    #[serde(default)]
    pub moon_illumination: Option<f64>,
}

// ----- engine access -----

fn calc(jd: f64, ipl: u32, flags: u32) -> Option<[f64; 6]> {
    let (mut xx, mut serr) = ([0.0f64; 6], [0 as c_char; 256]);
    let rc = unsafe { swe_calc_ut(jd, ipl as i32, (SEFLG_SWIEPH | flags) as i32, xx.as_mut_ptr(), serr.as_mut_ptr()) };
    (rc >= 0).then_some(xx)
}

fn magnitude(jd: f64, ipl: u32) -> f64 {
    let (mut attr, mut serr) = ([0.0f64; 20], [0 as c_char; 256]);
    let rc = unsafe { swe_pheno_ut(jd, ipl as i32, SEFLG_SWIEPH as i32, attr.as_mut_ptr(), serr.as_mut_ptr()) };
    if rc < 0 { 99.0 } else { attr[4] }
}

/// Next rise/set/twilight crossing of `ipl` after `from`, if before `until`.
fn next_crossing(from: f64, until: f64, ipl: u32, rsmi: u32, lat: f64, lon: f64) -> Option<f64> {
    let mut geopos = [lon, lat, 0.0];
    let (mut t, mut serr) = (0.0f64, [0 as c_char; 256]);
    let rc = unsafe {
        swe_rise_trans(from, ipl as i32, std::ptr::null(), SEFLG_SWIEPH as i32, rsmi as i32, geopos.as_mut_ptr(), 0.0, 15.0, &mut t, serr.as_mut_ptr())
    };
    (rc >= 0 && t.is_finite() && t > from && t < until).then_some(t)
}

/// Apparent RA/Dec sampled every `step` days and interpolated (quadratically, through the three
/// nearest samples) in between. A planet position costs the engine milliseconds, so scans sample
/// coarsely (Moon daily, Mercury every 3 days, Saturn every 16); what that leaves out stays
/// within a few hundredths of a degree, far inside the 5° and 10° altitude limits used here.
#[derive(Clone)]
struct Track {
    t0: f64,
    step: f64,
    ra: Vec<f64>,
    dec: Vec<f64>,
}

impl Track {
    fn new(ipl: u32, t0: f64, t1: f64, step: f64) -> Track {
        let n = ((t1 - t0) / step).ceil().max(1.0) as usize + 1;
        let (mut ra, mut dec) = (Vec::with_capacity(n), Vec::with_capacity(n));
        for i in 0..n {
            let x = calc(t0 + i as f64 * step, ipl, SEFLG_EQUATORIAL).unwrap_or([0.0, -90.0, 0.0, 0.0, 0.0, 0.0]);
            // Unwrapped, so interpolation never runs the long way round through 0h.
            ra.push(ra.last().map_or(x[0], |&p: &f64| p + wrap180(x[0] - p)));
            dec.push(x[1]);
        }
        Track { t0, step, ra, dec }
    }

    fn fixed(ra: f64, dec: f64) -> Track {
        Track { t0: 0.0, step: 1.0, ra: vec![ra, ra], dec: vec![dec, dec] }
    }

    fn at(&self, jd: f64) -> (f64, f64) {
        let last = self.ra.len() - 1;
        let x = ((jd - self.t0) / self.step).clamp(0.0, last as f64);
        if last < 2 {
            let i = (x.floor() as usize).min(last - 1);
            let f = x - i as f64;
            let lerp = |v: &[f64]| v[i] + (v[i + 1] - v[i]) * f;
            return (lerp(&self.ra).rem_euclid(360.0), lerp(&self.dec));
        }
        let i = (x.round() as usize).clamp(1, last - 1);
        let u = x - i as f64;
        let quad = |v: &[f64]| v[i] + u * (v[i + 1] - v[i - 1]) / 2.0 + u * u * (v[i + 1] - 2.0 * v[i] + v[i - 1]) / 2.0;
        (quad(&self.ra).rem_euclid(360.0), quad(&self.dec))
    }
}

/// Positions over a date range: the Sun, the Moon and (when asked) planets.
struct Sky {
    sun: Track,
    moon: Track,
    planets: Vec<(u32, &'static str, Track)>,
}

impl Sky {
    fn new(t0: f64, t1: f64, fine: bool, planets: &[(u32, &'static str)]) -> Sky {
        // The fine grid is for one night; the coarse one for scans.
        let step = |ipl: u32| match (fine, ipl) {
            (true, SE_MOON) => 0.25,
            (true, _) => 1.0,
            (false, SE_MOON) => 1.0,
            (false, SE_MERCURY) => 3.0,
            (false, SE_SUN | SE_VENUS) => 4.0,
            (false, SE_MARS) => 8.0,
            (false, _) => 16.0,
        };
        Sky {
            sun: Track::new(SE_SUN, t0, t1, step(SE_SUN)),
            moon: Track::new(SE_MOON, t0, t1, step(SE_MOON)),
            planets: planets.iter().map(|&(ipl, name)| (ipl, name, Track::new(ipl, t0, t1, step(ipl)))).collect(),
        }
    }

    /// Moon–Sun elongation in ecliptic longitude (0 new, 180 full) and the illuminated fraction.
    fn moon_phase(&self, jd: f64) -> (f64, f64) {
        let (s, m) = (self.sun.at(jd), self.moon.at(jd));
        let elong = (ecliptic_lon(m, jd) - ecliptic_lon(s, jd)).rem_euclid(360.0);
        // Phase angle ≈ 180° − Sun–Moon separation (the Sun is 400 times farther than the Moon).
        let sep = separation(s, m);
        (elong, (1.0 - sep.to_radians().cos()) / 2.0)
    }
}

fn wrap180(d: f64) -> f64 {
    (d + 180.0).rem_euclid(360.0) - 180.0
}

fn separation(a: (f64, f64), b: (f64, f64)) -> f64 {
    let (ua, ub) = (unit(a.0, a.1), unit(b.0, b.1));
    (ua[0] * ub[0] + ua[1] * ub[1] + ua[2] * ub[2]).clamp(-1.0, 1.0).acos().to_degrees()
}

/// Ecliptic longitude of an equatorial position of date (mean obliquity; nutation is seconds of arc).
fn ecliptic_lon((ra, dec): (f64, f64), jd: f64) -> f64 {
    let eps = (23.439_291 - 0.013_004_2 * (jd - 2_451_545.0) / 36_525.0).to_radians();
    let (a, d) = (ra.to_radians(), dec.to_radians());
    (a.sin() * eps.cos() + d.tan() * eps.sin()).atan2(a.cos()).to_degrees().rem_euclid(360.0)
}

/// Local apparent sidereal time; one engine call, then the sidereal rate.
fn lst_fn(t0: f64, lon: f64) -> impl Fn(f64) -> f64 {
    let base = unsafe { swe_sidtime(t0) } * 15.0 + lon;
    move |jd| (base + 360.985_647_366 * (jd - t0)).rem_euclid(360.0)
}

/// Geometric altitude and azimuth (from north, eastward) of an equatorial position of date.
fn alt_az(ra: f64, dec: f64, lat: f64, lst: f64) -> (f64, f64) {
    let h = (lst - ra).to_radians();
    let (sd, cd) = dec.to_radians().sin_cos();
    let (sl, cl) = lat.to_radians().sin_cos();
    let alt = (sl * sd + cl * cd * h.cos()).clamp(-1.0, 1.0).asin();
    let az = (-cd * h.sin()).atan2(sd * cl - cd * sl * h.cos());
    (alt.to_degrees(), az.to_degrees().rem_euclid(360.0))
}

fn galactic_centre_of_date(jd: f64) -> (f64, f64) {
    sph(mat3_apply(&icrs_to_true_of_date(jd_tt(jd)), unit(GC_RA_J2000, GC_DEC_J2000)))
}

fn core_visibility(lat: f64) -> (f64, &'static str) {
    let h = 90.0 - (lat - GC_DEC_J2000).abs(); // meridian altitude
    (h, if h < 0.0 { "never" } else if h < CORE_MIN_ALT { "low" } else { "good" })
}

fn sky_phase(sun_alt: f64) -> &'static str {
    if sun_alt > SUN_H0 { "day" } else if sun_alt > -6.0 { "civil" } else if sun_alt > -12.0 { "nautical" } else if sun_alt > ASTRO_DARK { "astronomical" } else { "night" }
}

fn check_place(lat: f64, lon: f64) -> Result<(), String> {
    if !(lat.is_finite() && lon.is_finite() && lat.abs() <= 90.0 && lon.abs() <= 180.0) {
        return Err("Latitude must be within ±90° and longitude within ±180°".into());
    }
    Ok(())
}

fn check_range(jd_start: f64, jd_end: f64) -> Result<(), String> {
    if !(jd_start.is_finite() && jd_end > jd_start) || jd_end - jd_start > MAX_SCAN_DAYS {
        return Err(format!("Stargazing scans cover up to {} years per request", (MAX_SCAN_DAYS / 366.0) as u32));
    }
    Ok(())
}

/// The local mean noon at or before `jd`.
pub fn night_start(jd: f64, lon: f64) -> f64 {
    (jd + lon / 360.0).floor() - lon / 360.0
}

// ----- the sampled night -----

struct Night {
    jds: Vec<f64>,
    sun: Vec<(f64, f64)>,
    moon: Vec<(f64, f64)>,
    core: Vec<(f64, f64)>,
    planets: Vec<Vec<(f64, f64)>>,
    lst: Vec<f64>,
    moon_illum: f64,
    moon_elong: f64,
}

impl Night {
    fn sample(start: f64, lat: f64, lon: f64, step_min: f64, sky: &Sky) -> Night {
        let n = (1440.0 / step_min).round() as usize;
        let jds: Vec<f64> = (0..=n).map(|i| start + i as f64 * step_min / 1440.0).collect();
        let lst_at = lst_fn(start, lon);
        let lst: Vec<f64> = jds.iter().map(|&j| lst_at(j)).collect();
        let track = |t: &Track| -> Vec<(f64, f64)> {
            jds.iter().zip(&lst).map(|(&j, &l)| {
                let (ra, dec) = t.at(j);
                alt_az(ra, dec, lat, l)
            }).collect()
        };
        let gc = galactic_centre_of_date(start + 0.5);
        let (moon_elong, moon_illum) = sky.moon_phase(start + 0.5);
        Night {
            sun: track(&sky.sun),
            moon: track(&sky.moon),
            core: track(&Track::fixed(gc.0, gc.1)),
            planets: sky.planets.iter().map(|(_, _, t)| track(t)).collect(),
            jds,
            lst,
            moon_illum,
            moon_elong,
        }
    }

    /// Positive while the sky is truly dark: the Sun below -18° and the Moon down or nearly new.
    fn darkness(&self, i: usize) -> f64 {
        let moon = if self.moon_illum < MOON_DARK_ILLUMINATION { 90.0 } else { MOON_H0 - self.moon[i].0 };
        (ASTRO_DARK - self.sun[i].0).min(moon)
    }

    fn core_margin(&self, i: usize) -> f64 {
        self.darkness(i).min(self.core[i].0 - CORE_MIN_ALT)
    }

    fn windows(&self, f: impl Fn(usize) -> f64) -> Vec<Window> {
        windows(&self.jds, &(0..self.jds.len()).map(f).collect::<Vec<_>>())
    }

    /// The sample, among those where `ok` holds, that maximises `score`.
    fn best(&self, ok: impl Fn(usize) -> bool, score: impl Fn(usize) -> f64) -> Option<usize> {
        (0..self.jds.len()).filter(|&i| ok(i)).max_by(|&a, &b| score(a).total_cmp(&score(b)))
    }
}

/// Intervals where `v > 0`, with the edges placed by linear interpolation between samples.
fn windows(jds: &[f64], v: &[f64]) -> Vec<Window> {
    let mut out = Vec::new();
    let mut open: Option<f64> = None;
    for i in 0..jds.len() {
        let pos = v[i] > 0.0;
        let cross = |i: usize| jds[i - 1] + (jds[i] - jds[i - 1]) * v[i - 1] / (v[i - 1] - v[i]);
        match (open, pos) {
            (None, true) => open = Some(if i == 0 { jds[0] } else { cross(i) }),
            (Some(s), false) => {
                out.push(Window { start_jd: s, end_jd: cross(i) });
                open = None;
            }
            _ => {}
        }
    }
    if let Some(s) = open {
        out.push(Window { start_jd: s, end_jd: *jds.last().unwrap_or(&s) });
    }
    out
}

/// Smallest arc of the circle that holds every angle.
fn arc_span(angles: &[f64]) -> f64 {
    let mut a: Vec<f64> = angles.iter().map(|x| x.rem_euclid(360.0)).collect();
    a.sort_by(f64::total_cmp);
    if a.len() < 2 {
        return 0.0;
    }
    let mut gap = a[0] + 360.0 - a[a.len() - 1];
    for w in a.windows(2) {
        gap = gap.max(w[1] - w[0]);
    }
    360.0 - gap
}

fn part_of_night(ws: &[Window], midnight: f64) -> &'static str {
    let before = ws.iter().any(|w| w.start_jd < midnight);
    let after = ws.iter().any(|w| w.end_jd > midnight);
    match (before, after) {
        (true, true) => "all_night",
        (true, false) => "evening",
        (false, true) => "morning",
        _ => "",
    }
}

fn optics(magnitude: f64) -> &'static str {
    if magnitude <= 5.5 { "naked_eye" } else if magnitude <= 8.5 { "binoculars" } else { "telescope" }
}

const PHASE_NAMES: [&str; 8] =
    ["New Moon", "Waxing Crescent", "First Quarter", "Waxing Gibbous", "Full Moon", "Waning Gibbous", "Last Quarter", "Waning Crescent"];

fn phase_index(elong: f64) -> u8 {
    (((elong.rem_euclid(360.0) + 22.5) / 45.0).floor() as u8) % 8
}

// ----- tonight -----

/// The night that contains `jd_ut` (it opens at the local mean noon before it).
pub fn night_report(jd_ut: f64, lat: f64, lon: f64) -> Result<NightReport, String> {
    check_place(lat, lon)?;
    if !jd_ut.is_finite() {
        return Err("The date is not valid".into());
    }
    let start = night_start(jd_ut, lon);
    let end = start + 1.0;
    let midnight = start + 0.5;
    let sky = Sky::new(start, end, true, &PLANETS);
    let nt = Night::sample(start, lat, lon, 5.0, &sky);
    let cross = |ipl: u32, rsmi: u32| next_crossing(start, end, ipl, rsmi, lat, lon);

    let dark_windows = nt.windows(|i| nt.darkness(i));
    let (highest, vis) = core_visibility(lat);
    let core_windows = nt.windows(|i| nt.core_margin(i));
    let core_best = nt.best(|i| nt.core_margin(i) > 0.0, |i| nt.core[i].0);
    let milky_way = MilkyWayTonight {
        hours: total_hours(&core_windows),
        windows: core_windows,
        best_jd: core_best.map(|i| nt.jds[i]),
        best_alt_deg: core_best.map_or(0.0, |i| nt.core[i].0),
        best_az_deg: core_best.map_or(0.0, |i| nt.core[i].1),
        highest_possible_alt_deg: highest,
        visibility: vis.into(),
    };

    let planets = sky
        .planets
        .iter()
        .zip(&nt.planets)
        .map(|(&(ipl, name, _), track)| {
            let seen = |i: usize| (track[i].0 - PLANET_MIN_ALT).min(PLANET_SUN_MAX - nt.sun[i].0);
            let ws = nt.windows(seen);
            let best = nt.best(|i| seen(i) > 0.0, |i| track[i].0);
            // Rise and set: the centre's geometric altitude at -34' (refraction at the horizon).
            let up = nt.windows(|i| track[i].0 + 0.5667);
            // The engine's magnitude is slow; only planets that are seen need it.
            let mag = best.map_or(99.0, |i| magnitude(nt.jds[i], ipl));
            PlanetTonight {
                name: name.into(),
                magnitude: (mag * 10.0f64).round() / 10.0,
                optics: optics(mag).into(),
                rise_jd: up.iter().map(|w| w.start_jd).find(|&t| t > start),
                set_jd: up.iter().map(|w| w.end_jd).find(|&t| t < end),
                best_jd: best.map(|i| nt.jds[i]),
                best_alt_deg: best.map_or(0.0, |i| track[i].0),
                best_az_deg: best.map_or(0.0, |i| track[i].1),
                sky_at_best: best.map_or("", |i| sky_phase(nt.sun[i].0)).into(),
                part_of_night: part_of_night(&ws, midnight).into(),
                windows: ws,
            }
        })
        .collect();

    let samples = (0..nt.jds.len())
        .step_by(3)
        .map(|i| NightSample { jd_ut: nt.jds[i], sun_alt: nt.sun[i].0, moon_alt: nt.moon[i].0, core_alt: nt.core[i].0 })
        .collect();
    let idx = phase_index(nt.moon_elong);
    Ok(NightReport {
        lat,
        lon,
        night_start_jd: start,
        sunset_jd: cross(SE_SUN, SE_CALC_SET),
        civil_dusk_jd: cross(SE_SUN, SE_CALC_SET | SE_BIT_CIVIL_TWILIGHT),
        nautical_dusk_jd: cross(SE_SUN, SE_CALC_SET | SE_BIT_NAUTIC_TWILIGHT),
        astro_dusk_jd: cross(SE_SUN, SE_CALC_SET | SE_BIT_ASTRO_TWILIGHT),
        astro_dawn_jd: cross(SE_SUN, SE_CALC_RISE | SE_BIT_ASTRO_TWILIGHT),
        nautical_dawn_jd: cross(SE_SUN, SE_CALC_RISE | SE_BIT_NAUTIC_TWILIGHT),
        civil_dawn_jd: cross(SE_SUN, SE_CALC_RISE | SE_BIT_CIVIL_TWILIGHT),
        sunrise_jd: cross(SE_SUN, SE_CALC_RISE),
        moonrise_jd: cross(SE_MOON, SE_CALC_RISE),
        moonset_jd: cross(SE_MOON, SE_CALC_SET),
        moon_illumination: nt.moon_illum,
        moon_elongation_deg: nt.moon_elong,
        moon_phase_index: idx,
        moon_phase: PHASE_NAMES[idx as usize].into(),
        dark_hours: total_hours(&dark_windows),
        dark_windows,
        milky_way,
        planets,
        samples,
    })
}

// ----- scans over many nights -----

struct ParadeMoment {
    count: u32,
    min_alt: f64,
    jd: f64,
    /// Index into the sky's planets (`usize::MAX` = the Moon), altitude, azimuth.
    bodies: Vec<(usize, f64, f64)>,
}

struct NightSummary {
    start: f64,
    dark_hours: f64,
    first_dark: Option<f64>,
    core: Option<MilkyWayNight>,
    /// Evening, morning.
    parade: [Option<ParadeMoment>; 2],
}

fn summarize(start: f64, lat: f64, lon: f64, sky: &Sky, include_moon: bool) -> NightSummary {
    let nt = Night::sample(start, lat, lon, 15.0, sky);
    let dark = nt.windows(|i| nt.darkness(i));
    let core_ws = nt.windows(|i| nt.core_margin(i));
    let core = nt.best(|i| nt.core_margin(i) > 0.0, |i| nt.core[i].0).and_then(|b| {
        let longest = core_ws.iter().copied().max_by(|a, b| a.hours().total_cmp(&b.hours()))?;
        Some(MilkyWayNight {
            night_start_jd: start,
            window: longest,
            hours: total_hours(&core_ws),
            best_jd: nt.jds[b],
            best_alt_deg: nt.core[b].0,
            moon_illumination: nt.moon_illum,
        })
    });
    let mut parade = [None, None];
    if !nt.planets.is_empty() {
        let midnight = start + 0.5;
        for i in (0..nt.jds.len()).filter(|&i| nt.sun[i].0 <= PLANET_SUN_MAX) {
            let mut bodies: Vec<(usize, f64, f64)> = nt
                .planets
                .iter()
                .enumerate()
                .filter(|(_, t)| t[i].0 >= PLANET_MIN_ALT)
                .map(|(k, t)| (k, t[i].0, t[i].1))
                .collect();
            if include_moon && nt.moon[i].0 >= PLANET_MIN_ALT {
                bodies.push((usize::MAX, nt.moon[i].0, nt.moon[i].1));
            }
            let count = bodies.len() as u32;
            let min_alt = bodies.iter().map(|b| b.1).fold(90.0, f64::min);
            let slot = &mut parade[(nt.jds[i] >= midnight) as usize];
            if count > 0 && slot.as_ref().is_none_or(|p: &ParadeMoment| (count, min_alt) > (p.count, p.min_alt)) {
                *slot = Some(ParadeMoment { count, min_alt, jd: nt.jds[i], bodies });
            }
        }
    }
    NightSummary { start, dark_hours: total_hours(&dark), first_dark: dark.first().map(|w| w.start_jd), core, parade }
}

fn scan_nights(jd_start: f64, jd_end: f64, lat: f64, lon: f64, sky: &Sky, include_moon: bool) -> Vec<NightSummary> {
    let mut out = Vec::new();
    let mut start = night_start(jd_start, lon);
    while start < jd_end {
        out.push(summarize(start, lat, lon, sky, include_moon));
        start += 1.0;
    }
    out
}

/// The sky for a scan of nights from `jd_start` to `jd_end`.
fn scan_sky(jd_start: f64, jd_end: f64, lon: f64, planets: &[(u32, &'static str)]) -> Sky {
    Sky::new(night_start(jd_start, lon) - 0.1, jd_end + 1.1, false, planets)
}

/// Best Milky Way core nights between two dates, best first, at most `limit`.
pub fn milky_way_season(jd_start: f64, jd_end: f64, lat: f64, lon: f64, limit: usize) -> Result<MilkyWaySeason, String> {
    check_place(lat, lon)?;
    check_range(jd_start, jd_end)?;
    let (highest, vis) = core_visibility(lat);
    let mut nights: Vec<MilkyWayNight> = if vis == "good" {
        let sky = scan_sky(jd_start, jd_end, lon, &[]);
        scan_nights(jd_start, jd_end, lat, lon, &sky, false).into_iter().filter_map(|n| n.core).collect()
    } else {
        Vec::new() // the core never clears 10° here: say so rather than list poor nights
    };
    nights.sort_by(|a, b| b.hours.total_cmp(&a.hours).then(a.moon_illumination.total_cmp(&b.moon_illumination)));
    nights.truncate(limit.max(1));
    Ok(MilkyWaySeason { highest_possible_alt_deg: highest, visibility: vis.into(), nights })
}

fn parades_from(nights: &[NightSummary], sky: &Sky, min_planets: u32) -> Vec<PlanetParade> {
    let mut out = Vec::new();
    for seg in 0..2 {
        let mut run: Option<(f64, f64, &ParadeMoment)> = None; // first night, last night, best moment
        let close = |run: Option<(f64, f64, &ParadeMoment)>, out: &mut Vec<PlanetParade>| {
            let Some((first, last, m)) = run else { return };
            let bodies: Vec<ParadeBody> = m
                .bodies
                .iter()
                .map(|&(k, alt, az)| {
                    let (name, track) = sky.planets.get(k).map_or(("Moon", &sky.moon), |p| (p.1, &p.2));
                    ParadeBody { name: name.into(), alt_deg: alt, az_deg: az, ecliptic_lon_deg: ecliptic_lon(track.at(m.jd), m.jd) }
                })
                .collect();
            out.push(PlanetParade {
                first_night_jd: first,
                last_night_jd: last,
                part_of_night: if seg == 0 { "evening" } else { "morning" }.into(),
                count: m.count,
                best_jd: m.jd,
                ecliptic_span_deg: arc_span(&bodies.iter().map(|b| b.ecliptic_lon_deg).collect::<Vec<_>>()),
                azimuth_span_deg: arc_span(&bodies.iter().map(|b| b.az_deg).collect::<Vec<_>>()),
                bodies,
            });
        };
        for n in nights {
            match n.parade[seg].as_ref().filter(|m| m.count >= min_planets) {
                Some(m) => {
                    run = Some(match run {
                        Some((first, _, best)) if (best.count, best.min_alt) >= (m.count, m.min_alt) => (first, n.start, best),
                        Some((first, _, _)) => (first, n.start, m),
                        None => (n.start, n.start, m),
                    })
                }
                None => close(run.take(), &mut out),
            }
        }
        close(run.take(), &mut out);
    }
    out.sort_by(|a, b| a.best_jd.total_cmp(&b.best_jd));
    out
}

/// Runs of nights when at least `min_planets` of Mercury–Saturn (and the Moon, if asked) are
/// at least 5° up together with the Sun below -6°, evening and morning separately.
pub fn find_planet_parades(
    jd_start: f64,
    jd_end: f64,
    lat: f64,
    lon: f64,
    min_planets: u32,
    include_moon: bool,
) -> Result<Vec<PlanetParade>, String> {
    check_place(lat, lon)?;
    check_range(jd_start, jd_end)?;
    let sky = scan_sky(jd_start, jd_end, lon, &NAKED_EYE);
    let nights = scan_nights(jd_start, jd_end, lat, lon, &sky, include_moon);
    Ok(parades_from(&nights, &sky, min_planets.clamp(2, 7)))
}

// ----- meteor showers -----

struct ShowerDef {
    code: &'static str,
    name: &'static str,
    /// Solar longitude of the peak, J2000.
    sol_lon: f64,
    ra: f64,
    dec: f64,
    zhr: f64,
    v: f64,
}

/// The major annual showers. Peak solar longitude (J2000), radiant at the peak (J2000), ZHR and
/// entry speed are rounded working values in the style of the IAU Meteor Data Center's
/// established-shower list; Taurid and Delta Aquariid peaks are broad.
const SHOWERS: &[ShowerDef] = &[
    ShowerDef { code: "QUA", name: "Quadrantids", sol_lon: 283.15, ra: 230.0, dec: 49.0, zhr: 110.0, v: 41.0 },
    ShowerDef { code: "LYR", name: "Lyrids", sol_lon: 32.32, ra: 271.0, dec: 34.0, zhr: 18.0, v: 49.0 },
    ShowerDef { code: "ETA", name: "Eta Aquariids", sol_lon: 45.5, ra: 338.0, dec: -1.0, zhr: 50.0, v: 66.0 },
    ShowerDef { code: "SDA", name: "Southern Delta Aquariids", sol_lon: 127.0, ra: 340.0, dec: -16.0, zhr: 25.0, v: 41.0 },
    ShowerDef { code: "PER", name: "Perseids", sol_lon: 140.0, ra: 48.0, dec: 58.0, zhr: 100.0, v: 59.0 },
    ShowerDef { code: "STA", name: "Southern Taurids", sol_lon: 197.0, ra: 32.0, dec: 9.0, zhr: 5.0, v: 27.0 },
    ShowerDef { code: "ORI", name: "Orionids", sol_lon: 208.0, ra: 95.0, dec: 16.0, zhr: 20.0, v: 66.0 },
    ShowerDef { code: "NTA", name: "Northern Taurids", sol_lon: 230.0, ra: 58.0, dec: 22.0, zhr: 5.0, v: 29.0 },
    ShowerDef { code: "LEO", name: "Leonids", sol_lon: 235.27, ra: 152.0, dec: 22.0, zhr: 15.0, v: 71.0 },
    ShowerDef { code: "GEM", name: "Geminids", sol_lon: 262.2, ra: 112.0, dec: 33.0, zhr: 150.0, v: 35.0 },
    ShowerDef { code: "URS", name: "Ursids", sol_lon: 270.7, ra: 217.0, dec: 76.0, zhr: 10.0, v: 33.0 },
];


/// When the Sun's J2000 ecliptic longitude reaches `target`, starting near `guess`.
fn when_sun_at(target: f64, guess: f64) -> f64 {
    let mut jd = guess;
    for _ in 0..4 {
        let lon = calc(jd, SE_SUN, SEFLG_J2000).map_or(target, |x| x[0]);
        let d = wrap180(target - lon);
        jd += d / 0.985_647;
        if d.abs() < 1e-4 {
            break;
        }
    }
    jd
}

/// Gregorian 1 January 0h UT of `year` (Meeus, chapter 7).
fn jd_new_year(year: i32) -> f64 {
    let y = (year - 1) as f64;
    let a = (y / 100.0).floor();
    (365.25 * (y + 4716.0)).floor() + (30.6001 * 14.0f64).floor() + 1.0 + 2.0 - a + (a / 4.0).floor() - 1524.5
}

fn shower_night(s: &ShowerDef, peak: f64, lat: f64, lon: f64) -> MeteorShowerNight {
    let start = (peak + lon / 360.0 - 0.5).round() - lon / 360.0;
    let sky = Sky::new(start, start + 1.0, false, &[]);
    let nt = Night::sample(start, lat, lon, 15.0, &sky);
    // The radiant stays at its J2000 place: radiants are known to about a degree anyway.
    let radiant: Vec<f64> = nt.lst.iter().map(|&l| alt_az(s.ra, s.dec, lat, l).0).collect();
    let dark: Vec<usize> = [ASTRO_DARK, -12.0, PLANET_SUN_MAX]
        .iter()
        .map(|&lim| (0..nt.jds.len()).filter(|&i| nt.sun[i].0 < lim).collect::<Vec<_>>())
        .find(|d| !d.is_empty())
        .unwrap_or_default();
    let best = dark.iter().copied().max_by(|&a, &b| radiant[a].total_cmp(&radiant[b]));
    let max_alt = best.map_or(0.0, |i| radiant[i]);
    let up = dark.iter().filter(|&&i| nt.moon[i].0 > MOON_H0).count();
    let up_frac = if dark.is_empty() { 0.0 } else { up as f64 / dark.len() as f64 };
    let interference = if nt.moon_illum < 0.25 || up_frac < 0.2 {
        "none"
    } else if nt.moon_illum > 0.6 && up_frac > 0.5 {
        "strong"
    } else {
        "some"
    };
    let r1 = |x: f64| (x * 10.0).round() / 10.0;
    MeteorShowerNight {
        code: s.code.into(),
        name: s.name.into(),
        peak_jd: peak,
        zhr: s.zhr,
        radiant_ra_deg: s.ra,
        radiant_dec_deg: s.dec,
        velocity_kms: s.v,
        night_start_jd: start,
        radiant_alt_before_dawn_deg: dark.last().map_or(0.0, |&i| r1(radiant[i])),
        radiant_max_alt_deg: r1(max_alt),
        best_jd: best.map(|i| nt.jds[i]),
        moon_illumination: nt.moon_illum,
        moon_up_fraction: up_frac,
        moon_interference: interference.into(),
        // Limiting magnitude is left out: this is the rate under a perfect sky.
        expected_per_hour: if max_alt > 0.0 { (s.zhr * max_alt.to_radians().sin()).round() } else { 0.0 },
    }
}

/// The year's major showers at a place, in date order. A night with no darkness at all
/// reports `best_jd: None` and zero rates.
pub fn meteor_showers(year: i32, lat: f64, lon: f64) -> Result<Vec<MeteorShowerNight>, String> {
    check_place(lat, lon)?;
    if !(1000..=3000).contains(&year) {
        return Err("Meteor showers are computed for years 1000 to 3000".into());
    }
    let jan1 = jd_new_year(year);
    let mut out: Vec<MeteorShowerNight> = SHOWERS
        .iter()
        .map(|s| {
            // The Sun is near 280° on 1 January.
            let peak = when_sun_at(s.sol_lon, jan1 + (s.sol_lon - 280.0).rem_euclid(360.0) / 0.985_647);
            shower_night(s, peak, lat, lon)
        })
        .collect();
    out.sort_by(|a, b| a.peak_jd.total_cmp(&b.peak_jd));
    Ok(out)
}

// ----- the outlook -----

fn fmt_hours(h: f64) -> String {
    let m = (h * 60.0).round() as u32;
    format!("{}h{:02}", m / 60, m % 60)
}

/// New (true) and full (false) Moons from the scan's grid, to a few minutes.
fn lunations(sky: &Sky, t0: f64, t1: f64) -> Vec<(f64, bool)> {
    let mut out = Vec::new();
    let step = 0.25;
    let mut prev = sky.moon_phase(t0).0;
    let mut t = t0;
    while t < t1 {
        let next = sky.moon_phase(t + step).0;
        for (target, new) in [(0.0, true), (180.0, false)] {
            let (a, b) = (wrap180(prev - target), wrap180(next - target));
            if a < 0.0 && b >= 0.0 {
                out.push((t + step * a / (a - b), new));
            }
        }
        prev = next;
        t += step;
    }
    out
}

/// The Moon covering a bright planet or star, seen from the place. The grid finds close
/// geocentric approaches; a topocentric check (mean lunar distance) keeps those that look like
/// a cover with the Moon up here, and only those go to the engine, whose own search would
/// otherwise run on to the next occultation visible here, often months later.
fn occultations(sky: &Sky, t0: f64, t1: f64, lat: f64, lon: f64) -> Vec<StargazingEvent> {
    const STARS: [&str; 4] = ["Aldebaran", "Regulus", "Spica", "Antares"];
    let mid = (t0 + t1) / 2.0;
    let mut targets: Vec<(String, i32, Option<[c_char; 256]>, Track)> =
        sky.planets.iter().map(|(ipl, name, t)| (name.to_string(), *ipl as i32, None, t.clone())).collect();
    for name in STARS {
        let mut cname = [0 as c_char; 256];
        for (d, b) in cname.iter_mut().zip(name.bytes()) {
            *d = b as c_char;
        }
        let (mut xx, mut serr) = ([0.0f64; 6], [0 as c_char; 256]);
        let mut buf = cname;
        let rc = unsafe { swe_fixstar2_ut(buf.as_mut_ptr(), mid, (SEFLG_SWIEPH | SEFLG_EQUATORIAL) as i32, xx.as_mut_ptr(), serr.as_mut_ptr()) };
        if rc >= 0 {
            targets.push((name.to_string(), -1, Some(cname), Track::fixed(xx[0], xx[1])));
        }
    }
    let geo = [lon, lat, 0.0];
    let mut out = Vec::new();
    for (name, ipl, star, track) in &targets {
        let sep = |t: f64| separation(sky.moon.at(t), track.at(t));
        let step = 0.05;
        let mut t = t0;
        let (mut a, mut b) = (sep(t), sep(t + step));
        while t + 2.0 * step < t1 {
            let c = sep(t + 2.0 * step);
            if b < a && b <= c && b < 1.5 && local_cover(sky, track, t + step - 0.15, t + step + 0.15, lat, lon) {
                let tm = t + step;
                let (mut tr, mut attr, mut serr) = ([0.0f64; 10], [0.0f64; 20], [0 as c_char; 256]);
                let sp = star.as_ref().map_or(std::ptr::null(), |s| s.as_ptr());
                let rc = unsafe {
                    swe_lun_occult_when_loc(tm - 1.0, *ipl, sp, SEFLG_SWIEPH as i32, geo.as_ptr(), tr.as_mut_ptr(), attr.as_mut_ptr(), 0, serr.as_mut_ptr())
                };
                if rc >= 0 && (tr[0] - tm).abs() < 1.0 && (rc as u32) & SE_ECL_VISIBLE != 0 && tr[0] >= t0 && tr[0] <= t1 {
                    out.push(StargazingEvent {
                        jd_ut: tr[0],
                        kind: "occultation".into(),
                        title: format!("The Moon covers {name}"),
                        bodies: vec![name.clone()],
                        ..Default::default()
                    });
                }
            }
            (a, b) = (b, c);
            t += step;
        }
    }
    out
}

/// Whether, between `t0` and `t1`, the Moon seen from the place passes within 0.35° of the
/// target while above the horizon.
fn local_cover(sky: &Sky, target: &Track, t0: f64, t1: f64, lat: f64, lon: f64) -> bool {
    const EARTH_RADII: f64 = 60.27; // mean lunar distance
    let lst = lst_fn(t0, lon);
    let mut t = t0;
    while t <= t1 {
        let (ra, dec) = sky.moon.at(t);
        let l = lst(t);
        let m = unit(ra, dec);
        let o = unit(l, lat);
        let topo = [m[0] * EARTH_RADII - o[0], m[1] * EARTH_RADII - o[1], m[2] * EARTH_RADII - o[2]];
        let (tra, tdec) = sph(topo);
        if alt_az(tra, tdec, lat, l).0 > 0.0 && separation((tra, tdec), target.at(t)) < 0.35 {
            return true;
        }
        t += 0.004;
    }
    false
}

/// Everything worth going out for between two dates, in date order. `kinds` empty = all of
/// "planet_parade", "meteor_shower", "milky_way", "dark_weekend", "eclipse", "occultation",
/// "new_moon", "full_moon".
pub fn stargazing_outlook(
    jd_start: f64,
    jd_end: f64,
    lat: f64,
    lon: f64,
    min_planets: u32,
    kinds: &[String],
) -> Result<Vec<StargazingEvent>, String> {
    check_place(lat, lon)?;
    check_range(jd_start, jd_end)?;
    let want = |k: &str| kinds.is_empty() || kinds.iter().any(|x| x == k);
    let mut out = Vec::new();

    let planets: &[(u32, &'static str)] = if want("planet_parade") || want("occultation") { &NAKED_EYE } else { &[] };
    let sky = scan_sky(jd_start, jd_end, lon, planets);
    let need_nights = want("planet_parade") || want("milky_way") || want("dark_weekend");
    let nights = if need_nights { scan_nights(jd_start, jd_end, lat, lon, &sky, false) } else { Vec::new() };

    if want("planet_parade") {
        for p in parades_from(&nights, &sky, min_planets.clamp(2, 7)) {
            let names: Vec<String> = p.bodies.iter().map(|b| b.name.clone()).collect();
            out.push(StargazingEvent {
                jd_ut: p.best_jd,
                end_jd_ut: Some(p.last_night_jd + 1.0),
                kind: "planet_parade".into(),
                title: format!("{} planets in the {} sky: {}", p.count, p.part_of_night, names.join(", ")),
                sub_type: p.part_of_night,
                bodies: names,
                count: Some(p.count),
                ..Default::default()
            });
        }
    }

    if want("milky_way") && core_visibility(lat).1 == "good" {
        // One event per run of good nights (moonlight or the season breaks a run): its best night.
        let mut best: Option<&MilkyWayNight> = None;
        let mut flush = |b: &mut Option<&MilkyWayNight>| {
            if let Some(n) = b.take() {
                out.push(StargazingEvent {
                    jd_ut: n.window.start_jd,
                    end_jd_ut: Some(n.window.end_jd),
                    kind: "milky_way".into(),
                    title: format!("Milky Way core in a dark sky for {}", fmt_hours(n.hours)),
                    value: Some(n.hours),
                    moon_illumination: Some(n.moon_illumination),
                    ..Default::default()
                });
            }
        };
        for n in &nights {
            match n.core.as_ref().filter(|c| c.hours >= 0.5) {
                Some(c) if best.is_none_or(|b| c.hours > b.hours) => best = Some(c),
                Some(_) => {}
                None => flush(&mut best),
            }
        }
        flush(&mut best);
    }

    if want("meteor_shower") {
        for y in year_of(jd_start)..=year_of(jd_end) {
            for s in meteor_showers(y, lat, lon)? {
                if s.peak_jd < jd_start || s.peak_jd > jd_end {
                    continue;
                }
                out.push(StargazingEvent {
                    jd_ut: s.best_jd.unwrap_or(s.peak_jd),
                    kind: "meteor_shower".into(),
                    title: format!("{} peak, up to {} meteors an hour (Moon: {})", s.name, s.expected_per_hour, s.moon_interference),
                    sub_type: s.moon_interference,
                    code: s.code,
                    value: Some(s.zhr),
                    count: Some(s.expected_per_hour as u32),
                    moon_illumination: Some(s.moon_illumination),
                    ..Default::default()
                });
            }
        }
    }

    if want("new_moon") || want("full_moon") || want("dark_weekend") {
        for (t, new) in lunations(&sky, jd_start, jd_end) {
            if want(if new { "new_moon" } else { "full_moon" }) {
                out.push(StargazingEvent {
                    jd_ut: t,
                    kind: if new { "new_moon" } else { "full_moon" }.into(),
                    title: if new { "New Moon" } else { "Full Moon" }.into(),
                    ..Default::default()
                });
            }
            if new && want("dark_weekend") {
                out.extend(dark_weekend(t, lon, &nights));
            }
        }
    }

    if want("occultation") {
        out.extend(occultations(&sky, jd_start, jd_end, lat, lon));
    }

    if want("eclipse") {
        let obs = Observer { lat, lon, alt_m: 0.0 };
        for e in scan_sky_events(jd_start, jd_end, &["eclipse".to_string()], Some(obs))? {
            if e.visible != Some(true) {
                continue;
            }
            let solar = e.body == "Sun";
            out.push(StargazingEvent {
                jd_ut: e.local_max_jd.unwrap_or(e.jd_ut),
                kind: "eclipse".into(),
                title: format!("{} eclipse ({}) visible here", if solar { "Solar" } else { "Lunar" }, e.sub_type),
                sub_type: format!("{}_{}", if solar { "solar" } else { "lunar" }, e.sub_type),
                bodies: vec![e.body.clone()],
                value: e.local_magnitude,
                ..Default::default()
            });
        }
    }
    out.sort_by(|a, b| a.jd_ut.total_cmp(&b.jd_ut));
    Ok(out)
}

fn year_of(jd: f64) -> i32 {
    // A day either side of New Year does not matter: showers are filtered by date.
    (2000.0 + (jd - 2_451_544.5) / 365.2425).floor() as i32
}

/// The Saturday night nearest a new Moon, when it has real darkness.
fn dark_weekend(new_moon: f64, lon: f64, nights: &[NightSummary]) -> Option<StargazingEvent> {
    let t = new_moon + lon / 360.0;
    // JD 2451545 (1 Jan 2000) was a Saturday: (k + 1) % 7 == 6 marks Saturday noons.
    let k = ((t.floor() as i64 - 4)..=(t.floor() as i64 + 4))
        .filter(|k| (k + 1).rem_euclid(7) == 6)
        .min_by(|a, b| ((*a as f64 + 0.5 - t).abs()).total_cmp(&((*b as f64 + 0.5 - t).abs())))?;
    let start = k as f64 - lon / 360.0;
    let n = nights.iter().find(|n| (n.start - start).abs() < 0.01)?;
    (n.dark_hours >= 0.5).then(|| StargazingEvent {
        jd_ut: n.first_dark.unwrap_or(start + 0.25),
        kind: "dark_weekend".into(),
        title: format!("New-moon weekend: Saturday night has {} of true darkness", fmt_hours(n.dark_hours)),
        value: Some(n.dark_hours),
        ..Default::default()
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    const LONDON: (f64, f64) = (51.5074, -0.1278);
    const SYDNEY: (f64, f64) = (-33.8688, 151.2093);
    /// 0h UT on a date, from 1 Jan 2024 (JD 2460310.5).
    fn day(doy_2024: f64) -> f64 {
        2460310.5 + doy_2024
    }
    fn minutes(a: f64, b: f64) -> f64 {
        (a - b).abs() * 1440.0
    }

    #[test]
    fn helpers() {
        assert_eq!(jd_new_year(2024), 2460310.5);
        assert_eq!(jd_new_year(2000), 2451544.5);
        assert!((arc_span(&[350.0, 10.0, 20.0]) - 30.0).abs() < 1e-9);
        assert!((arc_span(&[0.0, 120.0, 240.0]) - 240.0).abs() < 1e-9);
        let w = windows(&[0.0, 1.0, 2.0, 3.0], &[-1.0, 1.0, 1.0, -3.0]);
        assert_eq!(w, vec![Window { start_jd: 0.5, end_jd: 2.25 }]);
        assert_eq!(phase_index(0.0), 0);
        assert_eq!(phase_index(180.0), 4);
        assert_eq!(phase_index(350.0), 0);
    }

    #[test]
    fn solstice_sunsets_match_the_almanac() {
        laminar_one::ensure_ephe_blob_mounted();
        // London: 21 Jun 2024 sunset 20:21 UT (21:21 BST); 21 Dec 2024 15:53 UT.
        // Sydney: 21 Dec 2024 09:05 UT (20:05 AEDT); 21 Jun 2024 06:54 UT (16:54 AEST).
        let jun21 = day(172.0);
        let dec21 = day(355.0);
        for ((lat, lon), date, hm) in [
            (LONDON, jun21, 20.0 + 21.0 / 60.0),
            (LONDON, dec21, 15.0 + 53.0 / 60.0),
            (SYDNEY, dec21, 9.0 + 5.0 / 60.0),
            (SYDNEY, jun21, 6.0 + 54.0 / 60.0),
        ] {
            let r = night_report(date + hm / 24.0 - 0.1, lat, lon).unwrap();
            let set = r.sunset_jd.expect("the Sun sets");
            assert!(minutes(set, date + hm / 24.0) < 4.0, "{lat}: {set} vs {}", date + hm / 24.0);
        }
    }

    #[test]
    fn london_midsummer_has_no_true_darkness_and_midwinter_has_ordered_twilights() {
        laminar_one::ensure_ephe_blob_mounted();
        let (lat, lon) = LONDON;
        let june = night_report(day(172.0) + 0.6, lat, lon).unwrap();
        assert!(june.astro_dusk_jd.is_none() && june.dark_windows.is_empty(), "{:?}", june.dark_windows);
        assert!(june.samples.iter().all(|s| s.sun_alt > -18.0));

        let dec = night_report(day(355.0) + 0.6, lat, lon).unwrap();
        let seq = [dec.sunset_jd, dec.civil_dusk_jd, dec.nautical_dusk_jd, dec.astro_dusk_jd, dec.astro_dawn_jd, dec.nautical_dawn_jd, dec.civil_dawn_jd, dec.sunrise_jd];
        let seq: Vec<f64> = seq.iter().map(|x| x.expect("all crossings happen in December")).collect();
        assert!(seq.windows(2).all(|p| p[0] < p[1]), "{seq:?}");
        // The dark window can only lie inside astronomical night, and its edges agree with the
        // engine's twilight crossings when the Moon is out of the way.
        for w in &dec.dark_windows {
            assert!(w.start_jd >= seq[3] - 2.0 / 1440.0 && w.end_jd <= seq[4] + 2.0 / 1440.0, "{w:?}");
        }
    }

    #[test]
    fn moon_phase_drives_the_dark_window() {
        laminar_one::ensure_ephe_blob_mounted();
        let (lat, lon) = LONDON;
        // New Moon 30 Dec 2024 22:27 UT; full Moon 15 Dec 2024 09:02 UT.
        let new = night_report(day(364.0) + 0.6, lat, lon).unwrap();
        assert!(new.moon_illumination < 0.02 && new.moon_phase_index == 0, "{} {}", new.moon_illumination, new.moon_phase);
        let night_len = (new.astro_dawn_jd.unwrap() - new.astro_dusk_jd.unwrap()) * 24.0;
        assert!((new.dark_hours - night_len).abs() < 0.1, "{} vs {night_len}", new.dark_hours);

        let full = night_report(day(348.0) + 0.6, lat, lon).unwrap();
        assert!(full.moon_illumination > 0.97 && full.moon_phase_index == 4);
        assert!(full.dark_hours < 1.0, "a full Moon is up all December night: {}", full.dark_hours);
        assert!(full.moonrise_jd.is_some());
    }

    #[test]
    fn milky_way_core_by_latitude() {
        laminar_one::ensure_ephe_blob_mounted();
        assert_eq!(core_visibility(70.0).1, "never");
        assert_eq!(core_visibility(55.0).1, "low");
        assert_eq!(core_visibility(40.0).1, "good");
        let none = milky_way_season(day(150.0), day(180.0), 58.0, 10.0, 10).unwrap();
        assert!(none.nights.is_empty() && none.visibility == "low");

        // Atacama around the 25 Jun 2025 new Moon: the core is overhead for most of the night.
        let (lat, lon) = (-24.6, -70.4);
        let jun25 = 2460851.5;
        let r = night_report(jun25 + 0.8, lat, lon).unwrap();
        assert!(r.milky_way.hours > 6.0 && r.milky_way.best_alt_deg > 80.0, "{:?}", r.milky_way);
        let season = milky_way_season(jun25 - 45.0, jun25 + 45.0, lat, lon, 5).unwrap();
        assert_eq!(season.nights.len(), 5);
        assert!(season.nights.iter().all(|n| n.moon_illumination < 0.5 && n.hours > 5.0), "{season:?}");
    }

    #[test]
    fn planets_tonight_have_sane_windows() {
        laminar_one::ensure_ephe_blob_mounted();
        // 21 Jan 2025, 40° N: Venus and Saturn in the west after dusk, Jupiter high, Mars rising.
        let r = night_report(2460696.5 + 0.9, 40.0, -75.0).unwrap();
        let p = |n: &str| r.planets.iter().find(|p| p.name == n).unwrap();
        assert_eq!(p("Venus").part_of_night, "evening");
        assert!(p("Venus").magnitude < -4.0 && p("Venus").optics == "naked_eye");
        assert_eq!(p("Mars").part_of_night, "all_night");
        assert_ne!(p("Neptune").optics, "naked_eye");
        for pl in &r.planets {
            if let Some(b) = pl.best_jd {
                assert!(pl.windows.iter().any(|w| w.start_jd <= b && b <= w.end_jd), "{pl:?}");
                assert!(pl.best_alt_deg >= PLANET_MIN_ALT);
            }
        }
    }

    #[test]
    fn january_2025_evening_parade_is_found() {
        laminar_one::ensure_ephe_blob_mounted();
        let jan1 = 2460676.5;
        let t0 = std::time::Instant::now();
        let all = find_planet_parades(jan1, jan1 + 2.0 * 365.25, 40.0, -75.0, 4, false).unwrap();
        eprintln!("2-year parade scan: {:?}, {} parades", t0.elapsed(), all.len());
        let jan21 = 2460696.5;
        let p = all
            .iter()
            .find(|p| p.part_of_night == "evening" && p.first_night_jd <= jan21 && jan21 <= p.last_night_jd + 1.0)
            .expect("the January 2025 parade");
        let names: Vec<&str> = p.bodies.iter().map(|b| b.name.as_str()).collect();
        for n in ["Venus", "Mars", "Jupiter", "Saturn"] {
            assert!(names.contains(&n), "{names:?}");
        }
        assert!(p.ecliptic_span_deg > 100.0 && p.azimuth_span_deg > 90.0, "{p:?}");
        assert!(all.iter().all(|p| p.count >= 4));
    }

    #[test]
    fn meteor_showers_2024() {
        laminar_one::ensure_ephe_blob_mounted();
        let (lat, lon) = LONDON;
        let s = meteor_showers(2024, lat, lon).unwrap();
        assert_eq!(s.len(), SHOWERS.len());
        let get = |c: &str| s.iter().find(|x| x.code == c).unwrap();
        // Perseids peak 12 Aug 2024, Geminids 14 Dec 2024 (the day before a full Moon).
        assert!((get("PER").peak_jd - day(224.5)).abs() < 1.0, "{}", get("PER").peak_jd);
        assert!((get("GEM").peak_jd - day(348.0)).abs() < 1.0, "{}", get("GEM").peak_jd);
        assert_eq!(get("GEM").moon_interference, "strong");
        assert!(get("PER").radiant_max_alt_deg > 50.0 && get("PER").expected_per_hour > 70.0);
        assert!(s.windows(2).all(|w| w[0].peak_jd <= w[1].peak_jd));
        // The Ursids' radiant never rises from Sydney.
        let syd = meteor_showers(2024, SYDNEY.0, SYDNEY.1).unwrap();
        let urs = syd.iter().find(|x| x.code == "URS").unwrap();
        assert!(urs.radiant_max_alt_deg < 0.0 && urs.expected_per_hour == 0.0, "{urs:?}");
    }

    #[test]
    fn outlook_for_2026_in_london() {
        laminar_one::ensure_ephe_blob_mounted();
        let (lat, lon) = LONDON;
        let jan1 = 2461041.5; // 1 Jan 2026
        let t0 = std::time::Instant::now();
        let ev = stargazing_outlook(jan1, jan1 + 365.0, lat, lon, 4, &[]).unwrap();
        eprintln!("1-year outlook: {:?}, {} events", t0.elapsed(), ev.len());
        let n = |k: &str| ev.iter().filter(|e| e.kind == k).count();
        assert!((12..=13).contains(&n("new_moon")) && (12..=13).contains(&n("full_moon")));
        assert_eq!(n("meteor_shower"), SHOWERS.len());
        assert!(n("dark_weekend") >= 8, "{}", n("dark_weekend"));
        assert!(n("milky_way") == 0, "London is at 51.5° N: the core never clears 10°");
        // 12 Aug 2026: the total solar eclipse over Spain is a deep partial from London.
        assert!(ev.iter().any(|e| e.kind == "eclipse" && e.sub_type.starts_with("solar") && (e.jd_ut - 2461265.2).abs() < 1.0), "{ev:#?}");
        assert!(ev.windows(2).all(|w| w[0].jd_ut <= w[1].jd_ut));
        assert!(stargazing_outlook(jan1, jan1 + 5000.0, lat, lon, 4, &[]).is_err());
        assert!(night_report(jan1, 95.0, 0.0).is_err());
    }
}
