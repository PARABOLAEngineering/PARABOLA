//! legacy ephemeris physical & seasonal planetary telemetry.
//!
//! Combines native legacy ephemeris C routines (`swe_pheno_ut`, `swe_nod_aps_ut`,
//! `swe_calc_ut` in J2000 ICRF equatorial heliocentric XYZ + velocity) with
//! IAU / NASA WGCCRE 2015 planetary north-pole vectors to compute:
//! - Illuminated phase fraction, phase angle, phase name & elongation
//! - Visual apparent magnitude (Mallama-Hilton 2018) & apparent disk diameter
//! - Live apsides (Perihelion / Aphelion, and Lunar Perigee / Apogee) + nodes
//! - Planetocentric Solar Longitude (`L_s`), subsolar latitude & Northern/Southern seasons

use std::ffi::CString;
use std::os::raw::c_char;

use laminar_one::bindings::{
    SEFLG_EQUATORIAL, SE_ECL2HOR, SEFLG_HELCTR, SEFLG_J2000, SEFLG_SPEED, SEFLG_SWIEPH, SEFLG_XYZ, SE_CHIRON,
    SE_EARTH, SE_JUPITER, SE_MARS, SE_MEAN_NODE, SE_MERCURY, SE_MOON, SE_NEPTUNE,
    SE_NODBIT_MEAN, SE_NODBIT_OSCU, SE_PLUTO, SE_SATURN, SE_SUN, SE_TRUE_NODE, SE_URANUS,
    SE_VENUS, swe_azalt, swe_calc_ut, swe_nod_aps_ut, swe_pheno_ut,
};
use laminar_one::heliacal::swe_vis_limit_mag;
use laminar_one::orbit::swe_get_orbital_elements;
use serde::{Deserialize, Serialize};

use crate::bodies::{DEFAULT_BODY_IDS, body_name};

const AU_KM: f64 = 149_597_870.7;
const LIGHT_MINUTES_PER_AU: f64 = 8.316_746_397;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlanetaryPhenomena {
    pub body_id: i32,
    pub name: String,
    pub symbol: String,
    pub jd_ut: f64,
    pub phase_angle_deg: f64,
    pub illuminated_fraction: f64,
    pub phase_label: String,
    pub elongation_deg: f64,
    pub signed_elongation_deg: f64,
    pub solar_visibility_state: String,
    pub apparent_diameter_arcsec: f64,
    pub visual_magnitude: f64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub horizontal_parallax_deg: Option<f64>,
    pub geo_distance_au: f64,
    pub geo_distance_km: f64,
    pub helio_distance_au: f64,
    pub light_time_minutes: f64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub apsis_peri_lon_deg: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub apsis_ap_lon_deg: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub apsis_peri_dist_au: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub apsis_ap_dist_au: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub apsidal_position_pct: Option<f64>,
    pub apsis_status: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub asc_node_lon_deg: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub dsc_node_lon_deg: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub axial_tilt_deg: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub solar_longitude_ls_deg: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub subsolar_lat_deg: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub north_season: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub south_season: Option<String>,
    pub season_summary: String,
    pub has_distinct_seasons: bool,
    pub kb_slug: String,
    /// Real visibility from the chart's place (needs lon/lat): above the horizon and brighter
    /// than the sky's limiting magnitude. `None` without a place.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub actually_visible: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub limiting_magnitude: Option<f64>,
    /// Limiting magnitude minus the body's magnitude; positive means visible with room to spare.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub visibility_margin_mag: Option<f64>,
    /// Hellenistic phasis: a heliacal event or station within 7 days of the chart time.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub phasis: Option<Phasis>,
    /// Osculating heliocentric orbit (planets Mercury to Pluto).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub orbit: Option<OrbitSummary>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OrbitSummary {
    pub semi_major_axis_au: f64,
    pub eccentricity: f64,
    pub inclination_deg: f64,
    pub sidereal_period_years: f64,
    pub perihelion_au: f64,
    pub aphelion_au: f64,
}

fn orbit_summary(jd_ut: f64, body_id: i32) -> Option<OrbitSummary> {
    if !(2..=9).contains(&body_id) {
        return None;
    }
    let mut d = [0.0f64; 50];
    let rc = unsafe { swe_get_orbital_elements(jd_ut, body_id, SEFLG_SWIEPH as i32, d.as_mut_ptr(), std::ptr::null_mut()) };
    let r = |x: f64, k: f64| (x * k).round() / k;
    (rc >= 0).then(|| OrbitSummary {
        semi_major_axis_au: r(d[0], 1e4),
        eccentricity: r(d[1], 1e4),
        inclination_deg: r(d[2], 1e3),
        sidereal_period_years: r(d[10], 1e2),
        perihelion_au: r(d[15], 1e3),
        aphelion_au: r(d[16], 1e3),
    })
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Phasis {
    /// heliacal_rising, heliacal_setting, evening_first, morning_last, station_retrograde, station_direct
    pub kind: String,
    pub jd_ut: f64,
    /// Negative: before the chart time.
    pub days_from_chart: f64,
}

const PHASIS_WINDOW_DAYS: f64 = 7.0;

fn visibility_at(jd_ut: f64, body_id: i32, lon: f64, lat: f64) -> Option<(bool, f64, f64)> {
    let name = CString::new(*["sun", "moon", "mercury", "venus", "mars", "jupiter", "saturn", "uranus", "neptune", "pluto"]
        .get(usize::try_from(body_id).ok()?)?).ok()?;
    if body_id == 0 {
        return None;
    }
    let (dgeo, datm, dobs) = ([lon, lat, 0.0], [1013.25, 15.0, 40.0, 0.0], [36.0, 1.0, 0.0, 0.0, 0.0, 0.0]);
    let mut d = [0.0f64; 50];
    let rc = unsafe {
        swe_vis_limit_mag(jd_ut, dgeo.as_ptr(), datm.as_ptr(), dobs.as_ptr(), name.as_ptr(), SEFLG_SWIEPH as i32, d.as_mut_ptr(), std::ptr::null_mut())
    };
    match rc {
        -2 => Some((false, f64::NAN, f64::NAN)), // below the horizon: no limit to report
        r if r >= 0 => Some((d[7] <= d[0], d[0], d[0] - d[7])),
        _ => None,
    }
}

fn lon_speed(jd: f64, body_id: i32) -> Option<f64> {
    let (mut xx, mut serr) = ([0.0f64; 6], [0 as c_char; 256]);
    let rc = unsafe { swe_calc_ut(jd, body_id, (SEFLG_SWIEPH | SEFLG_SPEED) as i32, xx.as_mut_ptr(), serr.as_mut_ptr()) };
    (rc >= 0).then_some(xx[3])
}

const TWILIGHT_SUN_ALT_DEG: f64 = -9.0;

fn sun_alt(jd: f64, lon: f64, lat: f64) -> Option<f64> {
    let (mut xx, mut serr) = ([0.0f64; 6], [0 as c_char; 256]);
    let rc = unsafe { swe_calc_ut(jd, SE_SUN as i32, SEFLG_SWIEPH as i32, xx.as_mut_ptr(), serr.as_mut_ptr()) };
    if rc < 0 {
        return None;
    }
    let (geo, xin, mut xaz) = ([lon, lat, 0.0], [xx[0], xx[1], xx[2]], [0.0f64; 3]);
    unsafe { swe_azalt(jd, SE_ECL2HOR as i32, geo.as_ptr(), 1013.25, 15.0, xin.as_ptr(), xaz.as_mut_ptr()) };
    Some(xaz[1])
}

/// When the Sun crosses the twilight altitude between `from` and `to` (JD), by bisection.
fn twilight_time(from: f64, to: f64, lon: f64, lat: f64) -> Option<f64> {
    let (fa, ta) = (sun_alt(from, lon, lat)? - TWILIGHT_SUN_ALT_DEG, sun_alt(to, lon, lat)? - TWILIGHT_SUN_ALT_DEG);
    if fa * ta > 0.0 {
        return None; // no such twilight that day (polar summer or winter)
    }
    let (mut x, mut y) = (from, to);
    for _ in 0..20 {
        let m = 0.5 * (x + y);
        if (sun_alt(m, lon, lat)? - TWILIGHT_SUN_ALT_DEG) * fa > 0.0 { x = m } else { y = m }
    }
    Some(0.5 * (x + y))
}

/// The heliacal event or station nearest to `jd_ut` within the 7-day window.
///
/// shortcut: heliacal events are found at day granularity by sampling real visibility
/// (limiting magnitude) when the Sun is 9 degrees down; swe_heliacal_ut takes 2-30 s per
/// event, too slow for a card. Upgrade to it for an exact-moment almanac.
fn find_phasis(jd_ut: f64, body_id: i32, lon: f64, lat: f64, elong_deg: f64) -> Option<Phasis> {
    let (lo, hi) = (jd_ut - PHASIS_WINDOW_DAYS, jd_ut + PHASIS_WINDOW_DAYS);
    let mut found: Vec<(&str, f64)> = Vec::new();
    // Heliacal events happen near the Sun; far from it nothing changes within a week.
    if (2..=9).contains(&body_id) && elong_deg <= 45.0 {
        let inner = body_id <= 3;
        let noon0 = (jd_ut + lon / 360.0).round() - lon / 360.0; // local noon nearest the chart
        for (morning, rise, set) in [(true, "heliacal_rising", "morning_last"), (false, "evening_first", "heliacal_setting")] {
            // one sample per day: Some(visible, time) or None when there is no such twilight
            let days: Vec<Option<(bool, f64)>> = (-8..=8)
                .map(|k| {
                    let noon = noon0 + k as f64;
                    let t = if morning { twilight_time(noon - 0.5, noon, lon, lat) } else { twilight_time(noon, noon + 0.5, lon, lat) }?;
                    Some((visibility_at(t, body_id, lon, lat).is_some_and(|v| v.0), t))
                })
                .collect();
            for w in days.windows(2) {
                let (Some((v0, t0)), Some((v1, t1))) = (w[0], w[1]) else { continue };
                if v0 == v1 {
                    continue;
                }
                // appearing: first visible day; vanishing: last visible day
                let (kind, t) = if v1 { (rise, t1) } else { (set, t0) };
                // outer planets have only a morning first and an evening last
                if (kind == "evening_first" || kind == "morning_last") && !inner {
                    continue;
                }
                if t >= lo && t <= hi {
                    found.push((kind, t));
                }
            }
        }
    }
    if (2..=9).contains(&body_id) && body_id != SE_EARTH as i32 {
        if let (Some(a), Some(b)) = (lon_speed(lo, body_id), lon_speed(hi, body_id)) {
            if a * b < 0.0 {
                let (mut x, mut y) = (lo, hi);
                for _ in 0..30 {
                    let m = 0.5 * (x + y);
                    match lon_speed(m, body_id) {
                        Some(v) if v * a > 0.0 => x = m,
                        _ => y = m,
                    }
                }
                found.push((if a > 0.0 { "station_retrograde" } else { "station_direct" }, 0.5 * (x + y)));
            }
        }
    }
    found
        .into_iter()
        .min_by(|a, b| (a.1 - jd_ut).abs().total_cmp(&(b.1 - jd_ut).abs()))
        .map(|(k, jd)| Phasis { kind: k.to_string(), jd_ut: jd, days_from_chart: ((jd - jd_ut) * 100.0).round() / 100.0 })
}

fn body_symbol(body_id: i32) -> &'static str {
    match body_id as u32 {
        SE_SUN => "☉",
        SE_MOON => "☽",
        SE_MERCURY => "☿",
        SE_VENUS => "♀",
        SE_EARTH => "⊕",
        SE_MARS => "♂",
        SE_JUPITER => "♃",
        SE_SATURN => "♄",
        SE_URANUS => "♅",
        SE_NEPTUNE => "♆",
        SE_PLUTO => "♇",
        SE_CHIRON => "⚷",
        SE_MEAN_NODE | SE_TRUE_NODE => "☊",
        _ => "★",
    }
}

fn kb_slug_for_body(body_id: i32) -> String {
    match body_id as u32 {
        SE_SUN => "kb://bodies/sun".to_string(),
        SE_MOON => "kb://bodies/moon".to_string(),
        SE_MERCURY => "kb://bodies/mercury".to_string(),
        SE_VENUS => "kb://bodies/venus".to_string(),
        SE_EARTH => "kb://bodies/earth".to_string(),
        SE_MARS => "kb://bodies/mars".to_string(),
        SE_JUPITER => "kb://bodies/jupiter".to_string(),
        SE_SATURN => "kb://bodies/saturn".to_string(),
        SE_URANUS => "kb://bodies/uranus".to_string(),
        SE_NEPTUNE => "kb://bodies/neptune".to_string(),
        SE_PLUTO => "kb://bodies/pluto".to_string(),
        SE_CHIRON => "kb://bodies/chiron".to_string(),
        SE_MEAN_NODE | SE_TRUE_NODE => "kb://bodies/lunar-nodes".to_string(),
        _ => "kb://astronomy/planetary-phases-and-seasons".to_string(),
    }
}

/// IAU / NASA WGCCRE 2015 north-pole orientation `(ra_eq_date_deg, dec_eq_date_deg, obliquity_deg)`
/// with secular pole precession & Triton nutation terms.
fn iau_pole_j2000(helio_body_id: i32, jd_ut: f64) -> Option<(f64, f64, f64)> {
    let t = (jd_ut - 2451545.0) / 36525.0;
    match helio_body_id as u32 {
        SE_EARTH => Some((0.0, 90.0, 23.4393 - 0.013004 * t)),
        SE_MERCURY => Some((281.0103 - 0.0328 * t, 61.4155 - 0.0049 * t, 0.034)),
        SE_VENUS => Some((272.76, 67.16, 177.36)),
        SE_MARS => Some((317.68143 - 0.1061 * t, 52.88650 - 0.0609 * t, 25.19)),
        SE_JUPITER => Some((268.056595 - 0.006499 * t, 64.495303 + 0.002413 * t, 3.13)),
        SE_SATURN => Some((40.589 - 0.036 * t, 83.537 - 0.004 * t, 26.73)),
        SE_URANUS => Some((257.311, -15.175, 97.77)),
        SE_NEPTUNE => {
            let n_triton = (357.85 + 52.316 * t).to_radians();
            Some((
                299.36 + 0.70 * n_triton.sin(),
                43.46 - 0.51 * n_triton.cos(),
                28.32,
            ))
        }
        SE_PLUTO => Some((132.993, -6.163, 122.53)),
        _ => None,
    }
}

#[inline]
fn dot3(a: [f64; 3], b: [f64; 3]) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

#[inline]
fn cross3(a: [f64; 3], b: [f64; 3]) -> [f64; 3] {
    [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ]
}

#[inline]
fn norm3(a: [f64; 3]) -> f64 {
    dot3(a, a).sqrt()
}

#[inline]
fn unit3(a: [f64; 3]) -> Option<[f64; 3]> {
    let n = norm3(a);
    if n < 1e-12 || !n.is_finite() {
        None
    } else {
        Some([a[0] / n, a[1] / n, a[2] / n])
    }
}

fn season_names_from_ls(ls_deg: f64) -> (&'static str, &'static str) {
    let ls = ls_deg.rem_euclid(360.0);
    if ls < 90.0 {
        ("Spring", "Autumn")
    } else if ls < 180.0 {
        ("Summer", "Winter")
    } else if ls < 270.0 {
        ("Autumn", "Spring")
    } else {
        ("Winter", "Summer")
    }
}

struct SeasonMetrics {
    axial_tilt_deg: Option<f64>,
    ls_deg: Option<f64>,
    subsolar_lat_deg: Option<f64>,
    north_season: Option<String>,
    south_season: Option<String>,
    season_summary: String,
    has_distinct_seasons: bool,
}

fn compute_planetary_seasons(jd_ut: f64, body_id: i32) -> SeasonMetrics {
    let helio_id = if body_id as u32 == SE_SUN {
        SE_EARTH as i32
    } else {
        body_id
    };

    // Earth's own seasons (exposed on Sun/Earth) use the exact of-date tropical Sun longitude
    // and true obliquity from legacy ephemeris, matching astronomical equinoxes/solstices to arcseconds.
    if helio_id as u32 == SE_EARTH {
        let mut serr = [0 as c_char; 256];
        let mut sun_xx = [0.0f64; 6];
        let rc_sun = unsafe {
            swe_calc_ut(
                jd_ut,
                SE_SUN as i32,
                SEFLG_SWIEPH as i32,
                sun_xx.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };
        if rc_sun >= 0 {
            let obl_deg = crate::analysis::true_obliquity_deg(jd_ut);
            let ls_deg = sun_xx[0].rem_euclid(360.0);
            let subsolar_lat_deg = (obl_deg.to_radians().sin() * ls_deg.to_radians().sin())
                .clamp(-1.0, 1.0)
                .asin()
                .to_degrees();
            let (n_s, s_s) = season_names_from_ls(ls_deg);
            return SeasonMetrics {
                axial_tilt_deg: Some((obl_deg * 10_000.0).round() / 10_000.0),
                ls_deg: Some((ls_deg * 100.0).round() / 100.0),
                subsolar_lat_deg: Some((subsolar_lat_deg * 100.0).round() / 100.0),
                north_season: Some(format!("Earth N. {n_s}")),
                south_season: Some(format!("Earth S. {s_s}")),
                season_summary: format!("Earth N. {n_s} / S. {s_s} (Ls {:.1}°)", ls_deg),
                has_distinct_seasons: true,
            };
        }
    }

    let Some((ra_deg, dec_deg, obl_deg)) = iau_pole_j2000(helio_id, jd_ut) else {
        return SeasonMetrics {
            axial_tilt_deg: None,
            ls_deg: None,
            subsolar_lat_deg: None,
            north_season: None,
            south_season: None,
            season_summary: if body_id as u32 == SE_MOON {
                "~1.54° axial tilt — polar permanent shadow craters, no global seasons".to_string()
            } else {
                "Pole vector not modeled for seasonal obliquity".to_string()
            },
            has_distinct_seasons: false,
        };
    };

    let mut serr = [0 as c_char; 256];
    let mut hv = [0.0f64; 6];
    let iflag = (SEFLG_SWIEPH | SEFLG_HELCTR | SEFLG_J2000 | SEFLG_EQUATORIAL | SEFLG_XYZ | SEFLG_SPEED) as i32;
    let rc = unsafe { swe_calc_ut(jd_ut, helio_id, iflag, hv.as_mut_ptr(), serr.as_mut_ptr()) };
    if rc < 0 {
        return SeasonMetrics {
            axial_tilt_deg: Some(obl_deg),
            ls_deg: None,
            subsolar_lat_deg: None,
            north_season: None,
            south_season: None,
            season_summary: "Heliocentric vector unavailable".to_string(),
            has_distinct_seasons: false,
        };
    }

    let r = [hv[0], hv[1], hv[2]];
    let v = [hv[3], hv[4], hv[5]];
    let Some(r_hat) = unit3(r) else {
        return SeasonMetrics {
            axial_tilt_deg: Some(obl_deg),
            ls_deg: None,
            subsolar_lat_deg: None,
            north_season: None,
            south_season: None,
            season_summary: "Degenerate heliocentric radius".to_string(),
            has_distinct_seasons: false,
        };
    };
    let s_hat = [-r_hat[0], -r_hat[1], -r_hat[2]]; // planet -> Sun

    let ra_r = ra_deg.to_radians();
    let dec_r = dec_deg.to_radians();
    let p_hat = [
        dec_r.cos() * ra_r.cos(),
        dec_r.cos() * ra_r.sin(),
        dec_r.sin(),
    ];

    let subsolar_lat_deg = dot3(s_hat, p_hat).clamp(-1.0, 1.0).asin().to_degrees();

    let Some(n_hat) = unit3(cross3(r, v)) else {
        return SeasonMetrics {
            axial_tilt_deg: Some(obl_deg),
            ls_deg: None,
            subsolar_lat_deg: Some(subsolar_lat_deg),
            north_season: None,
            south_season: None,
            season_summary: format!("Axial tilt {:.2}°", obl_deg),
            has_distinct_seasons: false,
        };
    };

    let equinox_raw = cross3(p_hat, n_hat);
    let effective_tilt = if obl_deg > 90.0 { 180.0 - obl_deg } else { obl_deg };
    if norm3(equinox_raw) < 1e-4 || effective_tilt < 4.0 {
        let note = if helio_id as u32 == SE_MERCURY {
            "0.03° tilt — no seasons (extreme orbital eccentricity drives heating)".to_string()
        } else if helio_id as u32 == SE_VENUS {
            "177.4° tilt (~2.6° eff.) — negligible seasons, thick super-rotating atmosphere".to_string()
        } else {
            "3.1° tilt — minimal seasonal swing".to_string()
        };
        return SeasonMetrics {
            axial_tilt_deg: Some(obl_deg),
            ls_deg: None,
            subsolar_lat_deg: Some((subsolar_lat_deg * 100.0).round() / 100.0),
            north_season: None,
            south_season: None,
            season_summary: note,
            has_distinct_seasons: false,
        };
    }

    let gamma = unit3(equinox_raw).unwrap();
    let q_hat = cross3(n_hat, gamma);
    let ls_deg = dot3(s_hat, q_hat).atan2(dot3(s_hat, gamma)).to_degrees().rem_euclid(360.0);
    let (n_s, s_s) = season_names_from_ls(ls_deg);
    let host_prefix = if body_id as u32 == SE_SUN {
        "Earth "
    } else {
        ""
    };

    SeasonMetrics {
        axial_tilt_deg: Some(obl_deg),
        ls_deg: Some((ls_deg * 100.0).round() / 100.0),
        subsolar_lat_deg: Some((subsolar_lat_deg * 100.0).round() / 100.0),
        north_season: Some(format!("{host_prefix}N. {n_s}")),
        south_season: Some(format!("{host_prefix}S. {s_s}")),
        season_summary: format!("{host_prefix}N. {n_s} / S. {s_s} (Ls {:.1}°)", ls_deg),
        has_distinct_seasons: true,
    }
}

fn phase_label_for_body(body_id: i32, phase_angle: f64, signed_elong: f64, illum: f64) -> String {
    if body_id as u32 == SE_SUN {
        return "Self-Luminous Star (G2V)".to_string();
    }
    if body_id as u32 == SE_MOON {
        let forward = signed_elong.rem_euclid(360.0);
        let pct = (illum * 100.0).round() as i32;
        let name = if forward < 22.5 || forward >= 337.5 {
            "New Moon"
        } else if forward < 67.5 {
            "Waxing Crescent"
        } else if forward < 112.5 {
            "First Quarter"
        } else if forward < 157.5 {
            "Waxing Gibbous"
        } else if forward < 202.5 {
            "Full Moon"
        } else if forward < 247.5 {
            "Waning Gibbous"
        } else if forward < 292.5 {
            "Last Quarter"
        } else {
            "Waning Crescent"
        };
        return format!("{name} ({pct}% lit)");
    }

    let pct = (illum * 100.0).round() as i32;
    if illum >= 0.96 {
        format!("Full Disk ({pct}% lit)")
    } else if illum >= 0.55 {
        if signed_elong >= 0.0 {
            format!("Evening Gibbous ({pct}% lit)")
        } else {
            format!("Morning Gibbous ({pct}% lit)")
        }
    } else if phase_angle <= 95.0 && illum >= 0.45 {
        format!("Dichotomy / Half ({pct}% lit)")
    } else if signed_elong >= 0.0 {
        format!("Evening Crescent ({pct}% lit)")
    } else {
        format!("Morning Crescent ({pct}% lit)")
    }
}

fn visibility_state(body_id: i32, abs_elong: f64, signed_elong: f64) -> String {
    if body_id as u32 == SE_SUN {
        return "Primary Solar Reference".to_string();
    }
    if abs_elong < 0.2833 {
        "Cazimi (< 17' from Sun center)".to_string()
    } else if abs_elong < 8.5 {
        "Combust (< 8.5° solar glare)".to_string()
    } else if abs_elong < 15.0 {
        "Under the Sun's Beams (< 15°)".to_string()
    } else if abs_elong >= 165.0 {
        "Near Opposition (All-Night Visibility)".to_string()
    } else if signed_elong < 0.0 {
        "Morning Star (Oriental • East Dawn)".to_string()
    } else {
        "Evening Star (Occidental • West Dusk)".to_string()
    }
}

pub fn compute_body_phenomena(jd_ut: f64, body_id: i32) -> Result<PlanetaryPhenomena, String> {
    compute_body_phenomena_at(jd_ut, body_id, None)
}

/// With a `(lon, lat)` place, adds real visibility and the phasis.
pub fn compute_body_phenomena_at(jd_ut: f64, body_id: i32, place: Option<(f64, f64)>) -> Result<PlanetaryPhenomena, String> {
    if !jd_ut.is_finite() {
        return Err("jd_ut must be finite".to_string());
    }

    let mut serr = [0 as c_char; 256];
    let iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;

    let mut sun_lon_xx = [0.0f64; 6];
    let rc_s = unsafe { swe_calc_ut(jd_ut, SE_SUN as i32, iflag, sun_lon_xx.as_mut_ptr(), serr.as_mut_ptr()) };
    if rc_s < 0 {
        return Err("Failed computing Sun reference position".to_string());
    }
    let sun_lon = sun_lon_xx[0].rem_euclid(360.0);

    let mut geo_xx = [0.0f64; 6];
    let rc_g = unsafe { swe_calc_ut(jd_ut, body_id, iflag, geo_xx.as_mut_ptr(), serr.as_mut_ptr()) };
    if rc_g < 0 {
        return Err(format!("Failed computing geocentric position for body {body_id}"));
    }
    let geo_lon = geo_xx[0].rem_euclid(360.0);
    let geo_dist_au = geo_xx[2].abs();

    let helio_id = if body_id as u32 == SE_SUN {
        SE_EARTH as i32
    } else {
        body_id
    };
    let helio_dist_au = if body_id as u32 == SE_MEAN_NODE || body_id as u32 == SE_TRUE_NODE {
        sun_lon_xx[2].abs()
    } else {
        let mut h_xx = [0.0f64; 6];
        let rc_h = unsafe {
            swe_calc_ut(
                jd_ut,
                helio_id,
                (SEFLG_SWIEPH | SEFLG_HELCTR) as i32,
                h_xx.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };
        if rc_h >= 0 {
            h_xx[2].abs()
        } else if body_id as u32 == SE_MOON {
            sun_lon_xx[2].abs()
        } else {
            geo_dist_au
        }
    };

    let signed_elong = crate::analysis::signed_lon_diff(geo_lon, sun_lon);
    let abs_elong = signed_elong.abs();

    // Physical phenomena from legacy ephemeris (`swe_pheno_ut`)
    let mut pheno_attr = [0.0f64; 20];
    let supports_pheno = !matches!(body_id as u32, SE_EARTH | SE_MEAN_NODE | SE_TRUE_NODE);
    let rc_p = if supports_pheno {
        unsafe { swe_pheno_ut(jd_ut, body_id, SEFLG_SWIEPH as i32, pheno_attr.as_mut_ptr(), serr.as_mut_ptr()) }
    } else {
        -1
    };

    let (phase_angle_deg, illuminated_fraction, elongation_deg, apparent_diameter_arcsec, visual_magnitude, horizontal_parallax_deg) =
        if rc_p >= 0 {
            let phase_ang = pheno_attr[0];
            let illum = if body_id as u32 == SE_SUN {
                1.0
            } else {
                pheno_attr[1].clamp(0.0, 1.0)
            };
            let elong = if body_id as u32 == SE_SUN {
                0.0
            } else {
                pheno_attr[2]
            };
            let diam_arcsec = pheno_attr[3] * 3600.0;
            let mag = pheno_attr[4];
            let parallax = if body_id as u32 == SE_MOON {
                Some(pheno_attr[5])
            } else {
                None
            };
            (phase_ang, illum, elong, diam_arcsec, mag, parallax)
        } else {
            (0.0, 1.0, abs_elong, 0.0, 0.0, None)
        };

    // Nodes & Apsides from legacy ephemeris (`swe_nod_aps_ut`)
    let mut xnasc = [0.0f64; 6];
    let mut xndsc = [0.0f64; 6];
    let mut xperi = [0.0f64; 6];
    let mut xaphe = [0.0f64; 6];
    let (aps_body, aps_iflag, aps_method) = match body_id as u32 {
        SE_MOON => (SE_MOON as i32, SEFLG_SWIEPH as i32, SE_NODBIT_OSCU as i32),
        SE_SUN | SE_EARTH => (SE_EARTH as i32, (SEFLG_SWIEPH | SEFLG_HELCTR) as i32, SE_NODBIT_MEAN as i32),
        SE_PLUTO | SE_CHIRON => (body_id, (SEFLG_SWIEPH | SEFLG_HELCTR) as i32, SE_NODBIT_OSCU as i32),
        _ => (body_id, (SEFLG_SWIEPH | SEFLG_HELCTR) as i32, SE_NODBIT_MEAN as i32),
    };
    let rc_aps = if matches!(body_id as u32, SE_MEAN_NODE | SE_TRUE_NODE) {
        -1
    } else {
        unsafe {
            swe_nod_aps_ut(
                jd_ut,
                aps_body,
                aps_iflag,
                aps_method,
                xnasc.as_mut_ptr(),
                xndsc.as_mut_ptr(),
                xperi.as_mut_ptr(),
                xaphe.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        }
    };

    let (apsis_peri_lon_deg, apsis_ap_lon_deg, apsis_peri_dist_au, apsis_ap_dist_au, apsidal_position_pct, apsis_status, asc_node_lon_deg, dsc_node_lon_deg) =
        if rc_aps >= 0 && xperi[2] > 0.0 && xaphe[2] > xperi[2] {
            let ref_dist = if body_id as u32 == SE_MOON { geo_dist_au } else { helio_dist_au };
            let pct = (((ref_dist - xperi[2]) / (xaphe[2] - xperi[2])) * 100.0).clamp(0.0, 100.0);
            let near_word = if body_id as u32 == SE_MOON { "Perigee" } else { "Perihelion" };
            let far_word = if body_id as u32 == SE_MOON { "Apogee" } else { "Aphelion" };
            let status = if pct <= 12.0 {
                format!("Near {near_word} ({pct:.0}%)")
            } else if pct >= 88.0 {
                format!("Near {far_word} ({pct:.0}%)")
            } else {
                format!("{pct:.0}% from {near_word} to {far_word}")
            };
            (
                Some(xperi[0].rem_euclid(360.0)),
                Some(xaphe[0].rem_euclid(360.0)),
                Some(xperi[2]),
                Some(xaphe[2]),
                Some((pct * 10.0).round() / 10.0),
                status,
                Some(xnasc[0].rem_euclid(360.0)),
                Some(xndsc[0].rem_euclid(360.0)),
            )
        } else {
            (None, None, None, None, None, "Apsides unavailable".to_string(), None, None)
        };

    let seasons = compute_planetary_seasons(jd_ut, body_id);
    let vis = place.and_then(|(lon, lat)| visibility_at(jd_ut, body_id, lon, lat));
    let phasis = place.and_then(|(lon, lat)| find_phasis(jd_ut, body_id, lon, lat, abs_elong));

    Ok(PlanetaryPhenomena {
        actually_visible: vis.map(|v| v.0),
        limiting_magnitude: vis.filter(|v| v.1.is_finite()).map(|v| (v.1 * 100.0).round() / 100.0),
        visibility_margin_mag: vis.filter(|v| v.2.is_finite()).map(|v| (v.2 * 100.0).round() / 100.0),
        phasis,
        orbit: orbit_summary(jd_ut, body_id),
        body_id,
        name: if body_id as u32 == SE_EARTH {
            "Earth".to_string()
        } else {
            body_name(body_id)
        },
        symbol: body_symbol(body_id).to_string(),
        jd_ut,
        phase_angle_deg: (phase_angle_deg * 100.0).round() / 100.0,
        illuminated_fraction: (illuminated_fraction * 10000.0).round() / 10000.0,
        phase_label: phase_label_for_body(body_id, phase_angle_deg, signed_elong, illuminated_fraction),
        elongation_deg: (elongation_deg * 100.0).round() / 100.0,
        signed_elongation_deg: (signed_elong * 100.0).round() / 100.0,
        solar_visibility_state: visibility_state(body_id, elongation_deg, signed_elong),
        apparent_diameter_arcsec: (apparent_diameter_arcsec * 100.0).round() / 100.0,
        visual_magnitude: (visual_magnitude * 100.0).round() / 100.0,
        horizontal_parallax_deg: horizontal_parallax_deg.map(|p| (p * 10000.0).round() / 10000.0),
        geo_distance_au: (geo_dist_au * 1_000_000.0).round() / 1_000_000.0,
        geo_distance_km: (geo_dist_au * AU_KM).round(),
        helio_distance_au: (helio_dist_au * 1_000_000.0).round() / 1_000_000.0,
        light_time_minutes: ((geo_dist_au * LIGHT_MINUTES_PER_AU) * 100.0).round() / 100.0,
        apsis_peri_lon_deg,
        apsis_ap_lon_deg,
        apsis_peri_dist_au,
        apsis_ap_dist_au,
        apsidal_position_pct,
        apsis_status,
        asc_node_lon_deg,
        dsc_node_lon_deg,
        axial_tilt_deg: seasons.axial_tilt_deg,
        solar_longitude_ls_deg: seasons.ls_deg,
        subsolar_lat_deg: seasons.subsolar_lat_deg,
        north_season: seasons.north_season,
        south_season: seasons.south_season,
        season_summary: seasons.season_summary,
        has_distinct_seasons: seasons.has_distinct_seasons,
        kb_slug: kb_slug_for_body(body_id),
    })
}

pub fn compute_sky_phenomena(jd_ut: f64, body_ids: &[i32]) -> Vec<PlanetaryPhenomena> {
    compute_sky_phenomena_at(jd_ut, body_ids, None)
}

pub fn compute_sky_phenomena_at(jd_ut: f64, body_ids: &[i32], place: Option<(f64, f64)>) -> Vec<PlanetaryPhenomena> {
    let ids = if body_ids.is_empty() {
        DEFAULT_BODY_IDS
    } else {
        body_ids
    };
    ids.iter()
        .filter_map(|&id| compute_body_phenomena_at(jd_ut, id, place).ok())
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn computes_accurate_seasons_for_earth_mars_and_saturn() {
        // 2026-03-20 14:46 UTC — March Vernal Equinox (JD ~ 2461120.115)
        let eq = compute_body_phenomena(2461120.115278, SE_SUN as i32).unwrap();
        let ls = eq.solar_longitude_ls_deg.unwrap();
        let ls_dist = ls.min(360.0 - ls);
        assert!(ls_dist < 0.5, "Expected Ls ~ 0 deg at March equinox, got {ls}");
        assert!(eq.subsolar_lat_deg.unwrap().abs() < 0.25);

        // 2026-06-21 12:00 UTC — June Northern Solstice day (JD 2461213.0)
        let sol = compute_body_phenomena(2461213.0, SE_SUN as i32).unwrap();
        let ls_sol = sol.solar_longitude_ls_deg.unwrap();
        assert!((ls_sol - 90.0).abs() < 0.5, "Expected Ls ~ 90 deg at solstice, got {ls_sol}");
        assert!((sol.subsolar_lat_deg.unwrap() - 23.436).abs() < 0.25);
        assert_eq!(sol.north_season.as_deref(), Some("Earth N. Summer"));

        // Mars Northern Spring Equinox: Nov 12, 2024 (~ JD 2460626.9) -> Mars Ls ~ 0 / 360
        let mars_eq = compute_body_phenomena(2460626.9, SE_MARS as i32).unwrap();
        let m_ls = mars_eq.solar_longitude_ls_deg.unwrap();
        let m_dist = m_ls.min(360.0 - m_ls);
        assert!(m_dist < 1.2, "Expected Mars Ls ~ 0 deg on Nov 12, 2024, got {m_ls}");

        // Saturn ring-plane equinox (Aug 11, 2009 = JD 2455054.5) vs N. Solstice (May 24, 2017 = JD 2457897.5)
        let sat_eq = compute_body_phenomena(2455054.5, SE_SATURN as i32).unwrap();
        assert!(sat_eq.subsolar_lat_deg.unwrap().abs() < 1.0);
        let sat_sol = compute_body_phenomena(2457897.5, SE_SATURN as i32).unwrap();
        assert!(sat_sol.subsolar_lat_deg.unwrap() > 25.5);
    }

    #[test]
    fn computes_lunar_perigee_apogee_and_venus_phase_from_reference() {
        let jd = 2461041.5; // 2026-01-01 00:00 UTC
        let moon = compute_body_phenomena(jd, SE_MOON as i32).unwrap();
        assert!(moon.illuminated_fraction >= 0.0 && moon.illuminated_fraction <= 1.0);
        assert!(moon.apparent_diameter_arcsec > 1700.0 && moon.apparent_diameter_arcsec < 2100.0);
        assert!(moon.horizontal_parallax_deg.unwrap() > 0.85 && moon.horizontal_parallax_deg.unwrap() < 1.05);
        assert!(moon.apsis_peri_dist_au.unwrap() < 0.0025);
        assert!(moon.apsis_ap_dist_au.unwrap() > 0.00265);

        let venus = compute_body_phenomena(jd, SE_VENUS as i32).unwrap();
        assert!(venus.illuminated_fraction >= 0.0 && venus.illuminated_fraction <= 1.0);
        assert!(venus.visual_magnitude < -3.0);
        assert!(venus.apparent_diameter_arcsec > 9.0);
        assert!(!venus.has_distinct_seasons);
    }

    #[test]
    fn mars_orbit_elements() {
        let o = compute_body_phenomena(2459880.5, SE_MARS as i32).unwrap().orbit.unwrap();
        assert!((o.semi_major_axis_au - 1.5237).abs() < 0.002, "{o:?}");
        assert!((o.eccentricity - 0.0934).abs() < 0.001);
        assert!((o.sidereal_period_years - 1.88).abs() < 0.01);
        assert!(compute_body_phenomena(2459880.5, SE_MOON as i32).unwrap().orbit.is_none());
    }

    #[test]
    fn venus_visibility_from_zurich_region() {
        // Inferior conjunction 2022-01-09: lost in the Sun's glare. A month later: a morning star.
        let conj = compute_body_phenomena_at(2459589.5 + 0.25, SE_VENUS as i32, Some((8.0, 47.0))).unwrap();
        assert_eq!(conj.actually_visible, Some(false));
        let later = compute_body_phenomena_at(2459620.5 + 0.24, SE_VENUS as i32, Some((8.0, 47.0))).unwrap();
        assert_eq!(later.actually_visible, Some(true), "{later:?}");
        assert!(later.visibility_margin_mag.unwrap() > 0.0);
        assert!(compute_body_phenomena(2459620.74, SE_VENUS as i32).unwrap().actually_visible.is_none());
    }

    #[test]
    fn phasis_finds_heliacal_event_and_station_within_a_week() {
        let place = Some((8.0, 47.0));
        // The engine's own swe_heliacal_ut puts Venus's morning first at JD 2459592.78 (2022-01-12).
        let v = compute_body_phenomena_at(2459590.5, SE_VENUS as i32, place).unwrap().phasis.unwrap();
        assert_eq!(v.kind, "heliacal_rising");
        assert!((v.jd_ut - 2459592.78).abs() < 4.0, "{v:?}");
        // Far from any event: nothing within a week.
        assert!(compute_body_phenomena_at(2459589.5 + 100.0, SE_VENUS as i32, place).unwrap().phasis.is_none());
        // Mars stationed retrograde on 2022-10-30 (~ JD 2459882).
        let st = compute_body_phenomena_at(2459880.5, SE_MARS as i32, place).unwrap().phasis.unwrap();
        assert_eq!(st.kind, "station_retrograde");
        assert!(st.days_from_chart.abs() <= 7.0);
    }
}
