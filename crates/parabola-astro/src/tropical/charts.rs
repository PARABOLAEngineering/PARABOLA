//! Tropical Expansions: Solar/Lunar Returns (<0.1s), Addey Harmonics, Composite (ARMC),
//! Davison (3D Spherical Geodesic Midpoint), Relocation, Local Space, Progressed Lunations, & 90° Uranian Dial.

use laminar_one::bindings::{
    SE_EQU2HOR, SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PLUTO, SE_SATURN,
    SE_SUN, SE_URANUS, SE_VENUS, SEFLG_SWIEPH, swe_azalt, swe_houses_armc,
};
use laminar_one::geom::{
    antiscia_deg, brent_root_angle_offset, contra_antiscia_deg, mod_360, shortest_separation_deg, signed_angle_diff_deg,
};
use laminar_one::sidereal::SiderealConfig;
use serde::{Deserialize, Serialize};

use crate::analysis::{
    FullChartAnalysis, compute_full_chart_analysis_with_options,
    compute_planet_kinematics_with_sidereal, house_for_longitude, nakshatra_fields, traditional_dignity,
};
use crate::zodiac::ZodiacPosition;
use crate::dasha::jd_to_iso_utc;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ReturnKind {
    #[default]
    Solar,
    Lunar,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReturnChartReport {
    pub kind: ReturnKind,
    pub return_jd_ut: f64,
    pub return_utc: String,
    pub target_lon_deg: f64,
    pub chart: FullChartAnalysis,
}

pub fn compute_solar_or_lunar_return(
    birth_jd_ut: f64,
    after_jd_ut: f64,
    lat: f64,
    lon: f64,
    kind: ReturnKind,
) -> Result<ReturnChartReport, String> {
    compute_solar_or_lunar_return_with_options(
        birth_jd_ut,
        after_jd_ut,
        lat,
        lon,
        "P",
        kind,
        None,
        None,
    )
}

#[allow(clippy::too_many_arguments)]
pub fn compute_solar_or_lunar_return_with_options(
    birth_jd_ut: f64,
    after_jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: &str,
    kind: ReturnKind,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Result<ReturnChartReport, String> {
    let ipl = match kind { ReturnKind::Solar => SE_SUN as i32, ReturnKind::Lunar => SE_MOON as i32 };
    let natal = compute_full_chart_analysis_with_options(
        birth_jd_ut,
        lat,
        lon,
        hsys,
        sidereal_ayanamsa,
        sidereal_config,
        &[ipl],
        None,
    )?;
    let target = natal.planets.first().ok_or("Missing luminary")?.lon;

    let step = if kind == ReturnKind::Solar { 5.0 } else { 1.0 };
    let mut t = after_jd_ut;
    let eval_lon_checked = |jd: f64| -> Result<f64, String> {
        let rows = compute_planet_kinematics_with_sidereal(
            jd,
            &[ipl],
            sidereal_ayanamsa,
            sidereal_config,
        )?;
        rows.first()
            .map(|r| r.2)
            .ok_or_else(|| format!("Luminary ephemeris unavailable at JD {jd:.2}"))
    };
    let max_t = after_jd_ut + if kind == ReturnKind::Solar { 400.0 } else { 35.0 };
    while t < max_t {
        let t_next = t + step;
        let e0 = signed_angle_diff_deg(target, eval_lon_checked(t)?);
        let e1 = signed_angle_diff_deg(target, eval_lon_checked(t_next)?);
        if e0.abs() < 90.0 && e1.abs() < 90.0 && e0 <= 0.0 && e1 >= 0.0 {
            if let Some(root) = brent_root_angle_offset(t, 0.0, step, 1e-8, 35, |jd| {
                signed_angle_diff_deg(target, eval_lon_checked(jd).unwrap_or(target))
            }) {
                let chart = compute_full_chart_analysis_with_options(
                    root,
                    lat,
                    lon,
                    hsys,
                    sidereal_ayanamsa,
                    sidereal_config,
                    &[],
                    None,
                )?;
                return Ok(ReturnChartReport {
                    kind,
                    return_jd_ut: root,
                    return_utc: jd_to_iso_utc(root),
                    target_lon_deg: target,
                    chart,
                });
            }
        }
        t = t_next;
    }
    Err("Return crossing not found in search window".into())
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlanetReturnReport {
    pub body_id: i32,
    pub body_name: String,
    pub return_jd_ut: f64,
    pub return_utc: String,
    pub target_lon_deg: f64,
    pub chart: FullChartAnalysis,
}

fn orbital_period_days(body_id: i32) -> f64 {
    match body_id as u32 {
        SE_MOON => 27.321582,
        SE_MERCURY => 87.969,
        SE_VENUS => 224.701,
        SE_MARS => 686.980,
        SE_JUPITER => 4332.589,
        SE_SATURN => 10759.22,
        SE_URANUS => 30685.4,
        SE_NEPTUNE => 60189.0,
        SE_PLUTO => 90560.0,
        _ => 365.2422,
    }
}

/// Generic planetary return: the next instant after `after_jd_ut` at which
/// `body_id` returns to its natal longitude. Works for any body (Sun, Moon,
/// Mercury … Pluto) and is the "solar/other return" primitive.
#[allow(clippy::too_many_arguments)]
pub fn compute_planet_return(
    birth_jd_ut: f64,
    after_jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: &str,
    body_id: i32,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Result<PlanetReturnReport, String> {
    let natal = compute_full_chart_analysis_with_options(
        birth_jd_ut,
        lat,
        lon,
        hsys,
        sidereal_ayanamsa,
        sidereal_config,
        &[body_id],
        None,
    )?;
    let target = natal
        .planets
        .iter()
        .find(|p| p.id == body_id)
        .map(|p| p.lon)
        .ok_or_else(|| format!("Missing natal body {body_id} for the return"))?;

    let period = orbital_period_days(body_id);
    let step = (period / 400.0).clamp(0.25, 30.0);
    let max_t = after_jd_ut + period * 1.15 + 2.0;
    let eval_lon = |jd: f64| -> Result<f64, String> {
        compute_planet_kinematics_with_sidereal(
            jd,
            &[body_id],
            sidereal_ayanamsa,
            sidereal_config,
        )?
        .first()
        .map(|r| r.2)
        .ok_or_else(|| format!("Return body ephemeris unavailable at JD {jd:.2}"))
    };

    let mut t = after_jd_ut;
    while t < max_t {
        let t_next = t + step;
        let e0 = signed_angle_diff_deg(target, eval_lon(t)?);
        let e1 = signed_angle_diff_deg(target, eval_lon(t_next)?);
        if e0.abs() < 90.0 && e1.abs() < 90.0 && e0 <= 0.0 && e1 >= 0.0 {
            if let Some(root) = brent_root_angle_offset(t, 0.0, step, 1e-8, 40, |jd| {
                signed_angle_diff_deg(target, eval_lon(jd).unwrap_or(target))
            }) {
                let chart = compute_full_chart_analysis_with_options(
                    root,
                    lat,
                    lon,
                    hsys,
                    sidereal_ayanamsa,
                    sidereal_config,
                    &[],
                    None,
                )?;
                return Ok(PlanetReturnReport {
                    body_id,
                    body_name: crate::bodies::body_name(body_id),
                    return_jd_ut: root,
                    return_utc: jd_to_iso_utc(root),
                    target_lon_deg: target,
                    chart,
                });
            }
        }
        t = t_next;
    }
    Err(format!(
        "No return crossing for body {body_id} found within {:.1} days",
        period * 1.15
    ))
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HarmonicPeak {
    pub harmonic: u16,
    pub strength: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HarmonicSpectrumReport {
    pub body_count: usize,
    pub harmonics: Vec<HarmonicPeak>,
}

/// Computes Addey Harmonic Strength Spectrum `S(n) = (1/N)|Σ e^{i n λ_k}|`.
pub fn compute_harmonic_spectrum(analysis: &FullChartAnalysis, max_n: u16) -> HarmonicSpectrumReport {
    let n_bodies = analysis.planets.len().max(1) as f64;
    let harmonics = (1..=max_n.min(64))
        .map(|h| {
            let (mut sx, mut sy) = (0.0f64, 0.0f64);
            for p in &analysis.planets {
                let th = (mod_360(p.lon) * h as f64).to_radians();
                sx += th.cos();
                sy += th.sin();
            }
            HarmonicPeak { harmonic: h, strength: (sx * sx + sy * sy).sqrt() / n_bodies }
        })
        .collect();
    HarmonicSpectrumReport { body_count: analysis.planets.len(), harmonics }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CompositeMethod {
    #[default]
    MidpointArmc,
    DavisonGeodesic,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CompositeBody {
    pub name: String,
    pub lon_deg: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CompositeChartReport {
    pub method: CompositeMethod,
    pub jd_ut: f64,
    pub lat: f64,
    pub lon: f64,
    pub asc: f64,
    pub mc: f64,
    pub cusps: Vec<f64>,
    pub bodies: Vec<CompositeBody>,
}

fn circular_midpoint_deg(a: f64, b: f64) -> f64 {
    let na = mod_360(a);
    let nb = mod_360(b);
    let d = signed_angle_diff_deg(na, nb);
    if d.abs() >= 180.0 - 1e-9 {
        // Exact 180° opposition: deterministic branch (+90°); resolves 0/0 atan2 singularity.
        mod_360(na + 90.0)
    } else {
        mod_360(na + 0.5 * d)
    }
}

pub fn compute_composite_chart(a: &FullChartAnalysis, b: &FullChartAnalysis, hsys: &str) -> CompositeChartReport {
    let mut mid_armc = circular_midpoint_deg(a.armc, b.armc);
    let mid_lat = 0.5 * (a.lat + b.lat);
    let mid_obl = 0.5 * (a.true_obliquity_deg + b.true_obliquity_deg);
    let mid_aya = 0.5 * (a.ayanamsa_deg + b.ayanamsa_deg);
    let mid_asc_short = circular_midpoint_deg(a.asc, b.asc);

    let eval_armc_houses = |armc: f64, req_h: char| -> ([f64; 13], [f64; 10]) {
        let mut cusps = [0.0f64; 13];
        let mut ascmc = [0.0f64; 10];
        let mut hch = req_h;
        let polar_limit = 90.0 - mid_obl - 1e-3;
        if mid_lat.abs() >= polar_limit && !matches!(hch, 'W' | 'N' | 'E' | 'A' | 'O' | 'V' | 'S') {
            hch = 'O';
        }
        let mut rc = unsafe {
            swe_houses_armc(armc, mid_lat, mid_obl, hch as i32, cusps.as_mut_ptr(), ascmc.as_mut_ptr())
        };
        if rc < 0 && hch != 'O' {
            rc = unsafe {
                swe_houses_armc(armc, mid_lat, mid_obl, 'O' as i32, cusps.as_mut_ptr(), ascmc.as_mut_ptr())
            };
            let _ = rc;
        }
        (cusps, ascmc)
    };

    let req_h = hsys.trim().chars().next().unwrap_or('P').to_ascii_uppercase();
    let (mut cusps, mut ascmc) = eval_armc_houses(mid_armc, req_h);
    // Hand / Townley MC-ASC quadrant resolution: flip 180° if ASC fell on opposite arc from shortest ASC midpoint.
    if shortest_separation_deg(mod_360(ascmc[0] - mid_aya), mid_asc_short) > 90.0 {
        mid_armc = mod_360(mid_armc + 180.0);
        let pair = eval_armc_houses(mid_armc, req_h);
        cusps = pair.0;
        ascmc = pair.1;
    }
    if mid_aya != 0.0 {
        ascmc[0] = mod_360(ascmc[0] - mid_aya);
        ascmc[1] = mod_360(ascmc[1] - mid_aya);
        for c in cusps.iter_mut().skip(1) {
            *c = mod_360(*c - mid_aya);
        }
    }
    let mut bodies = Vec::new();
    for pa in &a.planets {
        if let Some(pb) = b.planets.iter().find(|p| p.id == pa.id) {
            bodies.push(CompositeBody { name: pa.name.clone(), lon_deg: circular_midpoint_deg(pa.lon, pb.lon) });
        }
    }
    let mid_lon = signed_angle_diff_deg(0.0, circular_midpoint_deg(a.lon, b.lon));
    CompositeChartReport {
        method: CompositeMethod::MidpointArmc,
        jd_ut: 0.5 * (a.jd_ut + b.jd_ut),
        lat: mid_lat,
        lon: mid_lon,
        asc: mod_360(ascmc[0]),
        mc: mod_360(ascmc[1]),
        cusps: cusps.to_vec(),
        bodies,
    }
}

/// Davison relationship chart using midpoint UT time and 3D spherical geodesic midpoint.
pub fn compute_davison_chart(a: &FullChartAnalysis, b: &FullChartAnalysis, hsys: &str) -> Result<CompositeChartReport, String> {
    let mid_jd = 0.5 * (a.jd_ut + b.jd_ut);
    let to_xyz = |lat: f64, lon: f64| -> [f64; 3] {
        let (ph, th) = (lat.to_radians(), lon.to_radians());
        [ph.cos() * th.cos(), ph.cos() * th.sin(), ph.sin()]
    };
    let va = to_xyz(a.lat, a.lon);
    let vb = to_xyz(b.lat, b.lon);
    let s = [va[0] + vb[0], va[1] + vb[1], va[2] + vb[2]];
    let norm_sq = s[0] * s[0] + s[1] * s[1] + s[2] * s[2];
    if norm_sq < 1e-18 {
        return Err("Antipodal birth locations have no unique geodesic midpoint; specify a reference meridian".into());
    }
    let n = norm_sq.sqrt();
    let mid_lat = (s[2] / n).clamp(-1.0, 1.0).asin().to_degrees();
    let mid_lon = s[1].atan2(s[0]).to_degrees();

    let infer_aya = if a.sidereal_config.is_none() && a.ayanamsa_deg.abs() > 1e-6 {
        crate::ops::Ayanamsa::all()
            .iter()
            .find(|ay| a.zodiac_mode.contains(ay.label()))
            .map(|ay| ay.code())
            .or(Some(laminar_one::bindings::SE_SIDM_LAHIRI as i32))
    } else {
        None
    };

    let dav = compute_full_chart_analysis_with_options(
        mid_jd,
        mid_lat,
        mid_lon,
        hsys,
        infer_aya,
        a.sidereal_config.as_ref(),
        &[],
        None,
    )?;
    Ok(CompositeChartReport {
        method: CompositeMethod::DavisonGeodesic,
        jd_ut: mid_jd,
        lat: mid_lat,
        lon: mid_lon,
        asc: dav.asc,
        mc: dav.mc,
        cusps: dav.cusps,
        bodies: dav.planets.into_iter().map(|p| CompositeBody { name: p.name, lon_deg: p.lon }).collect(),
    })
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LocalSpaceRay {
    pub body_name: String,
    pub compass_azimuth_deg: f64,
    pub altitude_deg: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RelocationOrLocalSpaceReport {
    pub lat: f64,
    pub lon: f64,
    pub local_space_rays: Vec<LocalSpaceRay>,
}

/// Converts `swe_azalt(SE_EQU2HOR)` azimuth (`west from South`) to compass bearing clockwise from North.
pub fn compute_local_space_rays(analysis: &FullChartAnalysis) -> RelocationOrLocalSpaceReport {
    let mut geopos = [analysis.lon, analysis.lat, 0.0];
    let rays = analysis
        .planets
        .iter()
        .map(|p| {
            let mut xin = [p.ra, p.dec, p.dist];
            let mut xaz = [0.0f64; 3];
            unsafe {
                swe_azalt(analysis.jd_ut, SE_EQU2HOR as i32, geopos.as_mut_ptr(), 1013.25, 15.0, xin.as_mut_ptr(), xaz.as_mut_ptr());
            }
            LocalSpaceRay {
                body_name: p.name.clone(),
                compass_azimuth_deg: mod_360(xaz[0] + 180.0),
                altitude_deg: xaz[1],
            }
        })
        .collect();
    RelocationOrLocalSpaceReport { lat: analysis.lat, lon: analysis.lon, local_space_rays: rays }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProgressedLunationEvent {
    pub age_years: f64,
    pub kind: String,
    pub progressed_jd: f64,
    pub sun_lon_deg: f64,
    pub moon_lon_deg: f64,
}

pub fn compute_progressed_lunations(birth_jd_ut: f64, span_years: f64) -> Vec<ProgressedLunationEvent> {
    let phase = |pjd: f64| -> Option<(f64, f64, f64)> {
        let mut sxx = [0.0f64; 6];
        let mut mxx = [0.0f64; 6];
        let mut err = [0 as std::os::raw::c_char; 256];
        let (rc_s, rc_m) = unsafe {
            (
                laminar_one::bindings::swe_calc_ut(pjd, SE_SUN as i32, SEFLG_SWIEPH as i32, sxx.as_mut_ptr(), err.as_mut_ptr()),
                laminar_one::bindings::swe_calc_ut(pjd, SE_MOON as i32, SEFLG_SWIEPH as i32, mxx.as_mut_ptr(), err.as_mut_ptr()),
            )
        };
        if rc_s < 0 || rc_m < 0 || !sxx[0].is_finite() || !mxx[0].is_finite() {
            return None;
        }
        Some((mod_360(sxx[0]), mod_360(mxx[0]), mod_360(mxx[0] - sxx[0])))
    };
    let mut events: Vec<ProgressedLunationEvent> = Vec::new();
    let max_prog = span_years.clamp(1.0, 120.0);
    let step = 1.0f64;
    let mut d = 0.0;
    while d < max_prog {
        let t0 = birth_jd_ut + d;
        let t1 = birth_jd_ut + d + step;
        let (Some((_, _, p0)), Some((_, _, p1))) = (phase(t0), phase(t1)) else {
            break;
        };
        for (target, label) in [(0.0, "Progressed New Moon"), (180.0, "Progressed Full Moon")] {
            let d0 = signed_angle_diff_deg(target, p0);
            let d1 = signed_angle_diff_deg(target, p1);
            let bracketed = if d == 0.0 {
                d0 <= 0.0 && d1 >= 0.0
            } else {
                d0 < 0.0 && d1 >= 0.0
            };
            if d0.abs() < 90.0 && d1.abs() < 90.0 && bracketed {
                if let Some(root) = brent_root_angle_offset(t0, 0.0, step, 1e-6, 20, |t| {
                    phase(t).map(|v| signed_angle_diff_deg(target, v.2)).unwrap_or(0.0)
                }) {
                    if let Some((sl, ml, _)) = phase(root) {
                        let dup = events.last().is_some_and(|e| {
                            e.kind == label && (e.progressed_jd - root).abs() < 1e-4
                        });
                        if !dup {
                            events.push(ProgressedLunationEvent {
                                age_years: root - birth_jd_ut,
                                kind: label.into(),
                                progressed_jd: root,
                                sun_lon_deg: sl,
                                moon_lon_deg: ml,
                            });
                        }
                    }
                }
            }
        }
        d += step;
    }
    events
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Uranian90Entry {
    pub body_name: String,
    pub lon_deg: f64,
    pub dial_90_deg: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Uranian90MidpointHit {
    pub point_a: String,
    pub point_b: String,
    pub axis_90_deg: f64,
    pub target_body: String,
    pub orb_deg: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Uranian90DialReport {
    pub entries: Vec<Uranian90Entry>,
    pub midpoint_hits: Vec<Uranian90MidpointHit>,
}

pub fn compute_uranian_90_dial(analysis: &FullChartAnalysis) -> Vec<Uranian90Entry> {
    analysis
        .planets
        .iter()
        .map(|p| Uranian90Entry {
            body_name: p.name.clone(),
            lon_deg: p.lon,
            dial_90_deg: mod_360(p.lon) % 90.0,
        })
        .collect()
}

pub fn compute_uranian_90_dial_rich(analysis: &FullChartAnalysis, max_orb_deg: f64) -> Uranian90DialReport {
    let mut entries = compute_uranian_90_dial(analysis);
    if analysis.asc.is_finite() {
        entries.push(Uranian90Entry {
            body_name: "Ascendant".into(),
            lon_deg: analysis.asc,
            dial_90_deg: mod_360(analysis.asc) % 90.0,
        });
        entries.push(Uranian90Entry {
            body_name: "MC".into(),
            lon_deg: analysis.mc,
            dial_90_deg: mod_360(analysis.mc) % 90.0,
        });
    }
    let orb = max_orb_deg.clamp(0.1, 3.0);
    let mut midpoint_hits = Vec::new();
    for i in 0..entries.len() {
        for j in (i + 1)..entries.len() {
            let axis = mod_360(circular_midpoint_deg(entries[i].lon_deg, entries[j].lon_deg)) % 90.0;
            for (k, tgt) in entries.iter().enumerate() {
                if k == i || k == j {
                    continue;
                }
                let mut diff = (tgt.dial_90_deg - axis).abs();
                if diff > 45.0 {
                    diff = 90.0 - diff;
                }
                if diff <= orb {
                    midpoint_hits.push(Uranian90MidpointHit {
                        point_a: entries[i].body_name.clone(),
                        point_b: entries[j].body_name.clone(),
                        axis_90_deg: axis,
                        target_body: tgt.body_name.clone(),
                        orb_deg: diff,
                    });
                }
            }
        }
    }
    midpoint_hits.sort_by(|a, b| a.orb_deg.partial_cmp(&b.orb_deg).unwrap_or(std::cmp::Ordering::Equal));
    Uranian90DialReport { entries, midpoint_hits }
}

/// Day-for-a-period progression rates (Solar Fire's progression types).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ProgressionRate {
    /// One day after birth for each tropical year of life.
    #[default]
    Secondary,
    /// One day after birth for each sidereal month of life (Troinski).
    Tertiary,
    /// One sidereal month after birth for each tropical year of life.
    Minor,
}

/// How the angles and houses of a progressed chart are found.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ProgressedAngles {
    /// Cast for the progressed moment itself: the MC makes a full turn for each
    /// day of progression (each year of life, for secondary progressions).
    #[default]
    Quotidian,
    /// The natal MC moved by the solar arc in longitude, with the Ascendant and
    /// cusps derived from it at the birthplace: what most chart software shows.
    SolarArc,
}

const SIDEREAL_MONTH_DAYS: f64 = 27.321_661;

/// Ephemeris JD the progressed chart is cast for.
pub fn progressed_jd(birth_jd_ut: f64, target_jd_ut: f64, rate: ProgressionRate) -> f64 {
    let elapsed = target_jd_ut - birth_jd_ut;
    birth_jd_ut
        + match rate {
            ProgressionRate::Secondary => elapsed / 365.24219878,
            ProgressionRate::Tertiary => elapsed / SIDEREAL_MONTH_DAYS,
            ProgressionRate::Minor => elapsed / 365.24219878 * SIDEREAL_MONTH_DAYS,
        }
}

pub fn compute_secondary_progression_chart(
    birth_jd_ut: f64,
    target_jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: &str,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Result<FullChartAnalysis, String> {
    compute_progression_chart(
        birth_jd_ut,
        target_jd_ut,
        lat,
        lon,
        hsys,
        sidereal_ayanamsa,
        sidereal_config,
        ProgressionRate::Secondary,
        ProgressedAngles::Quotidian,
    )
}

#[allow(clippy::too_many_arguments)]
pub fn compute_progression_chart(
    birth_jd_ut: f64,
    target_jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: &str,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
    rate: ProgressionRate,
    angles: ProgressedAngles,
) -> Result<FullChartAnalysis, String> {
    let cast = |jd: f64| {
        compute_full_chart_analysis_with_options(jd, lat, lon, hsys, sidereal_ayanamsa, sidereal_config, &[], None)
    };
    let mut out = cast(progressed_jd(birth_jd_ut, target_jd_ut, rate))?;
    if angles == ProgressedAngles::SolarArc {
        let natal = cast(birth_jd_ut)?;
        let arc = mod_360(sun_lon(&out)? - sun_lon(&natal)?);
        set_angles_from_mc(&mut out, mod_360(natal.mc + arc));
    }
    Ok(out)
}

fn sun_lon(chart: &FullChartAnalysis) -> Result<f64, String> {
    chart
        .planets
        .iter()
        .find(|p| p.id == SE_SUN as i32)
        .map(|p| p.lon)
        .ok_or_else(|| "Chart has no Sun".to_string())
}

/// Replaces a chart's angles, cusps and house placements with those of the
/// place and house system of `chart` when `mc` (in the chart's zodiac) culminates.
fn set_angles_from_mc(chart: &mut FullChartAnalysis, mc: f64) {
    let aya = chart.ayanamsa_deg;
    let eps = chart.true_obliquity_deg;
    let trop_mc = mod_360(mc + aya).to_radians();
    let armc = mod_360((trop_mc.sin() * eps.to_radians().cos()).atan2(trop_mc.cos()).to_degrees());
    let requested = chart.hsys.trim().chars().next().unwrap_or('P').to_ascii_uppercase();
    let mut cusps = [0.0f64; 13];
    let mut ascmc = [0.0f64; 10];
    // Quadrant systems are undefined near the poles; Porphyry always works.
    for h in [requested, 'O'] {
        let rc = unsafe {
            swe_houses_armc(armc, chart.lat, eps, h as i32, cusps.as_mut_ptr(), ascmc.as_mut_ptr())
        };
        if rc >= 0 {
            break;
        }
    }
    chart.armc = armc;
    chart.asc = mod_360(ascmc[0] - aya);
    chart.mc = mc;
    chart.dsc = mod_360(chart.asc + 180.0);
    chart.ic = mod_360(chart.mc + 180.0);
    chart.vertex = mod_360(ascmc[3] - aya);
    for c in cusps.iter_mut().skip(1) {
        *c = mod_360(*c - aya);
    }
    if requested == 'W' {
        // Whole signs follow the rising sign of the chart's own zodiac.
        let first = (chart.asc / 30.0).floor() * 30.0;
        for (i, c) in cusps.iter_mut().enumerate().skip(1) {
            *c = mod_360(first + 30.0 * (i as f64 - 1.0));
        }
    }
    if chart.cusps.len() == cusps.len() {
        chart.cusps = cusps.to_vec();
    }
    for p in &mut chart.planets {
        p.house = house_for_longitude(p.lon, requested, chart.asc, &cusps);
    }
    for l in &mut chart.lots {
        l.house = house_for_longitude(l.lon, requested, chart.asc, &cusps);
    }
}

pub fn compute_solar_arc_chart(
    natal: &FullChartAnalysis,
    target_jd_ut: f64,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Result<FullChartAnalysis, String> {
    let age_days = (target_jd_ut - natal.jd_ut) / 365.24219878;
    let prog_sun = compute_planet_kinematics_with_sidereal(
        natal.jd_ut + age_days,
        &[SE_SUN as i32],
        sidereal_ayanamsa,
        sidereal_config,
    )?;
    let natal_sun_lon = natal
        .planets
        .iter()
        .find(|p| p.id == SE_SUN as i32)
        .map(|p| p.lon)
        .ok_or("Missing natal Sun for Solar Arc")?;
    let prog_sun_lon = prog_sun.first().map(|r| r.2).ok_or("Missing progressed Sun")?;
    let arc = mod_360(prog_sun_lon - natal_sun_lon);

    let mut out = natal.clone();
    out.asc = mod_360(out.asc + arc);
    out.mc = mod_360(out.mc + arc);
    out.dsc = mod_360(out.dsc + arc);
    out.ic = mod_360(out.ic + arc);
    out.vertex = mod_360(out.vertex + arc);
    // Index 0 of the cusp list is unused padding.
    for c in out.cusps.iter_mut().skip(1) {
        *c = mod_360(*c + arc);
    }
    for p in &mut out.planets {
        p.lon = mod_360(p.lon + arc);
        let z = ZodiacPosition::from_lon(p.lon);
        p.sign_index = z.sign as u8;
        p.sign_name = format!("{:?}", z.sign);
        (p.deg, p.min, p.sec) = (z.degrees, z.minutes, z.seconds);
        p.dignity = traditional_dignity(p.id, z.sign);
        p.antiscion_lon = antiscia_deg(p.lon);
        p.contra_antiscion_lon = contra_antiscia_deg(p.lon);
        if p.nakshatra.is_some() {
            (p.nakshatra, p.nakshatra_index, p.nakshatra_pada, p.nakshatra_lord) =
                nakshatra_fields(true, p.lon);
        }
    }
    for l in &mut out.lots {
        l.lon = mod_360(l.lon + arc);
        let z = ZodiacPosition::from_lon(l.lon);
        l.sign_index = z.sign as u8;
        l.sign_name = format!("{:?}", z.sign);
        (l.deg, l.min, l.sec) = (z.degrees, z.minutes, z.seconds);
    }
    out.zodiac_mode = format!("{} • Solar Arc ({arc:.2}°)", out.zodiac_mode);
    Ok(out)
}

pub fn compute_relocation_chart(
    birth_jd_ut: f64,
    new_lat: f64,
    new_lon: f64,
    hsys: &str,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Result<FullChartAnalysis, String> {
    compute_full_chart_analysis_with_options(
        birth_jd_ut,
        new_lat,
        new_lon,
        hsys,
        sidereal_ayanamsa,
        sidereal_config,
        &[],
        None,
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn solar_return_harmonic_composite_and_davison_antimeridian_verify() {
        let j2k = 2451545.0;
        let sr = compute_solar_or_lunar_return(j2k, j2k + 300.0, 51.5, -0.1, ReturnKind::Solar).unwrap();
        assert!((sr.return_jd_ut - (j2k + 365.24)).abs() < 2.0);
        // Davison antimeridian test: 170°E and 170°W must average to ±180°, never 0° Prime Meridian!
        let a = compute_full_chart_analysis_with_options(j2k, 0.0, 170.0, "P", None, None, &[], None).unwrap();
        let b = compute_full_chart_analysis_with_options(j2k, 0.0, -170.0, "P", None, None, &[], None).unwrap();
        let dav = compute_davison_chart(&a, &b, "P").unwrap();
        assert!(dav.lon.abs() > 179.0, "Davison geodesic midpoint must cross antimeridian, got {}", dav.lon);

        // Batch C checks:
        // 1. 180° opposition midpoint must give +90° deterministically (no 0/0 atan2 singularity)
        assert!((circular_midpoint_deg(45.0, 225.0) - 135.0).abs() < 1e-9);
        assert!((circular_midpoint_deg(0.0, 180.0) - 90.0).abs() < 1e-9);

        // 2. Composite geographic lon lies in [-180, +180]
        let nyc = compute_full_chart_analysis_with_options(j2k, 40.71, -74.01, "P", None, None, &[], None).unwrap();
        let la = compute_full_chart_analysis_with_options(j2k, 34.05, -118.24, "P", None, None, &[], None).unwrap();
        let comp = compute_composite_chart(&nyc, &la, "P");
        assert!(comp.lon > -105.0 && comp.lon < -88.0, "Composite lon should be ~-96°, got {}", comp.lon);

        // 3. Antipodal Davison returns clean Err instead of garbage
        let n_pole = compute_full_chart_analysis_with_options(j2k, 0.0, 0.0, "W", None, None, &[], None).unwrap();
        let antipode = compute_full_chart_analysis_with_options(j2k, 0.0, 180.0, "W", None, None, &[], None).unwrap();
        assert!(compute_davison_chart(&n_pole, &antipode, "W").is_err());

        // 4. Secondary progression, Solar Arc, Relocation & Rich Uranian 90° dial
        let sec = compute_secondary_progression_chart(j2k, j2k + 10.0 * 365.2422, 40.71, -74.01, "P", None, None).unwrap();
        assert!((sec.jd_ut - (j2k + 10.0)).abs() < 0.02);
        let sa = compute_solar_arc_chart(&nyc, j2k + 10.0 * 365.2422, None, None).unwrap();
        assert!(sa.zodiac_mode.contains("Solar Arc"));
        // Directed bodies carry their directed degree, not the natal one.
        for p in &sa.planets {
            let in_sign = p.deg as f64 + p.min as f64 / 60.0 + p.sec as f64 / 3600.0;
            assert!((in_sign - p.lon % 30.0).abs() < 1.0 / 3600.0 + 1e-6, "{}: {in_sign} vs {}", p.name, p.lon);
            assert_eq!(p.sign_index as usize, (p.lon / 30.0) as usize);
        }

        // Solar-arc angles: MC = natal MC + arc (as in the directed chart), and
        // the Ascendant advances with it instead of spinning once a year.
        for target in [10.0, 10.5] {
            let target_jd = j2k + target * 365.2422;
            let prog = compute_progression_chart(
                j2k, target_jd, 40.71, -74.01, "P", None, None,
                ProgressionRate::Secondary, ProgressedAngles::SolarArc,
            )
            .unwrap();
            let directed = compute_solar_arc_chart(&nyc, target_jd, None, None).unwrap();
            assert!(shortest_separation_deg(prog.mc, directed.mc) < 1e-6);
            assert!(shortest_separation_deg(prog.asc, nyc.asc) < 25.0, "ASC {} vs {}", prog.asc, nyc.asc);
            assert!(shortest_separation_deg(prog.cusps[10], prog.mc) < 1e-6);
            assert!(shortest_separation_deg(prog.cusps[1], prog.asc) < 1e-6);
        }
        // At birth both methods give the natal angles, in either zodiac.
        for aya in [None, Some(1)] {
            for h in ["P", "W"] {
                let natal = compute_full_chart_analysis_with_options(j2k, 40.71, -74.01, h, aya, None, &[], None).unwrap();
                let at_birth = compute_progression_chart(
                    j2k, j2k, 40.71, -74.01, h, aya, None,
                    ProgressionRate::Secondary, ProgressedAngles::SolarArc,
                )
                .unwrap();
                assert!(shortest_separation_deg(at_birth.asc, natal.asc) < 0.01, "{h} {aya:?}");
                for i in 1..=12 {
                    assert!(shortest_separation_deg(at_birth.cusps[i], natal.cusps[i]) < 0.01, "{h} {aya:?} cusp {i}");
                }
                assert_eq!(
                    at_birth.planets.iter().map(|p| p.house).collect::<Vec<_>>(),
                    natal.planets.iter().map(|p| p.house).collect::<Vec<_>>()
                );
            }
        }
        let reloc = compute_relocation_chart(j2k, 35.68, 139.65, "P", None, None).unwrap();
        assert_ne!(reloc.asc, nyc.asc);
        let dial = compute_uranian_90_dial_rich(&nyc, 1.5);
        assert!(dial.entries.iter().any(|e| e.body_name == "Ascendant"));
    }
    #[test]
    fn explicit_planet_returns_round_trip() {
        let j2k = 2451545.0;
        // Sun return lands within a few days of the birthday, at the natal degree.
        let sun = compute_planet_return(
            j2k,
            j2k + 300.0,
            51.5,
            -0.1,
            "P",
            SE_SUN as i32,
            None,
            None,
        )
        .unwrap();
        assert!((sun.return_jd_ut - (j2k + 365.24)).abs() < 2.0);
        let sun_now = compute_planet_kinematics_with_sidereal(sun.return_jd_ut, &[SE_SUN as i32], None, None)
            .unwrap()
            .first()
            .unwrap()
            .2;
        assert!(shortest_separation_deg(sun_now, sun.target_lon_deg) < 0.01);

        // Lunar return within one sidereal month.
        let moon = compute_planet_return(
            j2k,
            j2k + 1.0,
            51.5,
            -0.1,
            "P",
            SE_MOON as i32,
            None,
            None,
        )
        .unwrap();
        assert!(moon.return_jd_ut > j2k + 1.0 && moon.return_jd_ut < j2k + 30.0);
        assert_eq!(moon.body_name, "Moon");
    }

}
