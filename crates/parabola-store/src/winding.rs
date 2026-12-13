//! Continuous Watch-Hand Chart Winding Engine.
//!
//! Computes smooth, hysteresis-free Julian Day sweeps for any planet or point
//! as a user drags a body through the zodiac, ensuring linear reversible motion
//! across signs and retrograde loops without coarse ingress-search jumps.

use std::os::raw::c_char;

use laminar_one::bindings::{
    SE_CHIRON, SE_JUPITER, SE_MARS, SE_MEAN_APOG, SE_MEAN_NODE, SE_MERCURY, SE_MOON, SE_NEPTUNE,
    SE_PLUTO, SE_SATURN, SE_SUN, SE_TRUE_NODE, SE_URANUS, SE_VENUS, SEFLG_SIDEREAL, SEFLG_SPEED,
    SEFLG_SWIEPH, swe_calc_ut,
};
use laminar_one::sidereal::{
    JulianDate, ScopedStateGuard, SiderealConfig, calculate_planets_sidereal,
};
use laminar_one::swe_set_sid_mode_if_changed;
use serde::{Deserialize, Serialize};

use crate::analysis::{
    AnalyzedAspect, FullChartAnalysis, compute_full_chart_analysis_with_options,
    house_for_longitude, signed_lon_diff,
};
use crate::bodies::{SOUTH_NODE_ID, body_name};
use crate::patterns::{DE441_SEARCH_MAX_JD, DE441_SEARCH_MIN_JD, format_deep_time_jd};
use crate::ui_theme::DefaultChartSettings;

fn default_true() -> bool {
    true
}

fn default_hsys() -> String {
    "W".to_string()
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WindChartRequest {
    #[serde(alias = "start_jd_ut")]
    pub start_jd_ut: f64,
    #[serde(alias = "planet_id")]
    pub planet_id: i32,
    #[serde(alias = "delta_lon_deg")]
    pub delta_lon_deg: f64,
    #[serde(default = "default_true", alias = "has_location")]
    pub has_location: bool,
    #[serde(default)]
    pub lat: f64,
    #[serde(default)]
    pub lon: f64,
    #[serde(default = "default_hsys")]
    pub hsys: String,
    #[serde(default, alias = "sidereal_ayanamsa")]
    pub sidereal_ayanamsa: Option<i32>,
    #[serde(default, alias = "sidereal_config")]
    pub sidereal_config: Option<SiderealConfig>,
    #[serde(default, alias = "body_ids")]
    pub body_ids: Vec<i32>,
    #[serde(default, alias = "cached_rate_deg_per_day")]
    pub cached_rate_deg_per_day: Option<f64>,
    /// The chart's current epoch during a live drag. When given, every body is held
    /// exactly under the finger by tracking its real motion from this epoch (see
    /// [`track_finger_jd`]); without it, non-luminaries use the mean-rate mapping.
    #[serde(default, alias = "prev_jd_ut")]
    pub prev_jd_ut: Option<f64>,
    #[serde(default, alias = "chart_options")]
    pub chart_options: Option<DefaultChartSettings>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WindChartResult {
    pub start_jd_ut: f64,
    pub delta_lon_deg: f64,
    pub planet_id: i32,
    pub planet_name: String,
    pub effective_rate_deg_per_day: f64,
    pub exact_finger_locked: bool,
    pub has_houses: bool,
    #[serde(flatten)]
    pub analysis: FullChartAnalysis,
}

/// Shortest signed angular difference `(to_deg - from_deg)` wrapped into `(-180.0, 180.0]`.
#[inline]
pub fn signed_angle_diff(from_deg: f64, to_deg: f64) -> f64 {
    let mut d = (to_deg - from_deg).rem_euclid(360.0);
    if d > 180.0 {
        d -= 360.0;
    }
    d
}

fn single_body_lon_and_speed_raw(
    jd_ut: f64,
    planet_id: i32,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Result<(f64, f64), String> {
    // Virtual points (South Node, midpoints) derive from their inputs.
    if crate::points::is_virtual(planet_id) {
        let get = |id: i32| {
            single_body_lon_and_speed_raw(jd_ut, id, sidereal_ayanamsa, sidereal_config)
                .ok()
                .map(|(lon, speed)| crate::points::PointState {
                    lon,
                    lat: 0.0,
                    dist: 0.0,
                    speed,
                    eq: None,
                })
        };
        let p = crate::points::derive(planet_id, &get, None, 0.0)
            .ok_or_else(|| format!("{} has no position without a chart", body_name(planet_id)))?;
        return Ok((p.lon, p.speed));
    }
    let query_id = planet_id;

    if let Some(cfg) = sidereal_config {
        let states = calculate_planets_sidereal(JulianDate::from_f64(jd_ut), &[query_id], cfg)
            .map_err(|e| e.to_string())?;
        let (_, st) = states
            .into_iter()
            .next()
            .ok_or_else(|| format!("Body {planet_id} failed sidereal evaluation"))?;
        let (lon_deg, _, _) = st.position.to_degrees();
        return Ok((lon_deg.rem_euclid(360.0), st.lon_speed.to_degrees()));
    }

    let mut iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
    if let Some(ayan) = sidereal_ayanamsa {
        unsafe {
            swe_set_sid_mode_if_changed(ayan, 0.0, 0.0);
        }
        iflag |= SEFLG_SIDEREAL as i32;
    }

    let mut xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let rc = unsafe { swe_calc_ut(jd_ut, query_id, iflag, xx.as_mut_ptr(), serr.as_mut_ptr()) };
    if rc < 0 {
        let msg = unsafe { std::ffi::CStr::from_ptr(serr.as_ptr()) }
            .to_string_lossy()
            .to_string();
        return Err(format!(
            "swe_calc_ut failed for body {planet_id} at JD {jd_ut}: {msg}"
        ));
    }
    Ok((xx[0].rem_euclid(360.0), xx[3]))
}

fn unwrapped_lon_span(
    jd_a: f64,
    jd_b: f64,
    steps: usize,
    planet_id: i32,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Result<f64, String> {
    let _guard = ScopedStateGuard::reset_on_drop();
    let n = steps.max(1);
    let dt = (jd_b - jd_a) / n as f64;
    let (mut prev_lon, _) =
        single_body_lon_and_speed_raw(jd_a, planet_id, sidereal_ayanamsa, sidereal_config)?;
    let mut total = 0.0;
    for k in 1..=n {
        let jd = jd_a + dt * k as f64;
        let (cur_lon, _) =
            single_body_lon_and_speed_raw(jd, planet_id, sidereal_ayanamsa, sidereal_config)?;
        total += signed_angle_diff(prev_lon, cur_lon);
        prev_lon = cur_lon;
    }
    Ok(total)
}

fn fallback_positive_rate(planet_id: i32) -> f64 {
    const JUPITER: i32 = SE_JUPITER as i32;
    const SATURN: i32 = SE_SATURN as i32;
    const URANUS: i32 = SE_URANUS as i32;
    const NEPTUNE: i32 = SE_NEPTUNE as i32;
    const PLUTO: i32 = SE_PLUTO as i32;
    const CHIRON: i32 = SE_CHIRON as i32;
    match planet_id {
        JUPITER => 360.0 / 4332.59,
        SATURN => 360.0 / 10759.22,
        URANUS => 360.0 / 30688.5,
        NEPTUNE => 360.0 / 60182.0,
        PLUTO => 360.0 / 90560.0,
        CHIRON => 360.0 / 18432.0,
        _ => 360.0 / 1680.0,
    }
}

/// Computes the secular ecliptic angular velocity (deg/day) used to map
/// unwrapped cursor angle into smooth continuous Julian Day increments.
pub fn compute_winding_rate_deg_per_day(
    start_jd_ut: f64,
    planet_id: i32,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
) -> Result<f64, String> {
    if !start_jd_ut.is_finite() {
        return Err("start_jd_ut must be finite".to_string());
    }
    let is_sidereal = sidereal_ayanamsa.is_some() || sidereal_config.is_some();

    const SUN: i32 = SE_SUN as i32;
    const MOON: i32 = SE_MOON as i32;
    const MERCURY: i32 = SE_MERCURY as i32;
    const VENUS: i32 = SE_VENUS as i32;
    const MARS: i32 = SE_MARS as i32;
    const MEAN_NODE: i32 = SE_MEAN_NODE as i32;
    const TRUE_NODE: i32 = SE_TRUE_NODE as i32;
    const MEAN_APOG: i32 = SE_MEAN_APOG as i32;

    match planet_id {
        SUN | MERCURY | VENUS => Ok(if is_sidereal {
            360.0 / 365.256363
        } else {
            360.0 / 365.242189
        }),
        MOON => Ok(if is_sidereal {
            13.17635815
        } else {
            13.17639648
        }),
        MEAN_NODE | TRUE_NODE | SOUTH_NODE_ID => Ok(-0.052953808),
        MEAN_APOG => Ok(0.11140408),
        MARS => {
            const SYNODIC_HALF: f64 = 779.94 * 0.5;
            let lo = (start_jd_ut - SYNODIC_HALF).max(DE441_SEARCH_MIN_JD + 1.0);
            let hi = (start_jd_ut + SYNODIC_HALF).min(DE441_SEARCH_MAX_JD - 1.0);
            let span = hi - lo;
            if span < 60.0 {
                return Ok(0.524033);
            }
            let delta =
                unwrapped_lon_span(lo, hi, 24, planet_id, sidereal_ayanamsa, sidereal_config)?;
            let rate = delta / span;
            Ok(if rate.abs() > 0.05 { rate } else { 0.524033 })
        }
        other => {
            const HALF_SIDEREAL_YR: f64 = 365.256363 * 0.5;
            let lo = (start_jd_ut - HALF_SIDEREAL_YR).max(DE441_SEARCH_MIN_JD + 1.0);
            let hi = (start_jd_ut + HALF_SIDEREAL_YR).min(DE441_SEARCH_MAX_JD - 1.0);
            let span = hi - lo;
            if span < 60.0 {
                return Ok(fallback_positive_rate(other));
            }
            let Some(delta) =
                unwrapped_lon_span(lo, hi, 12, other, sidereal_ayanamsa, sidereal_config).ok()
            else {
                return Ok(fallback_positive_rate(other));
            };
            let rate = delta / span;
            if rate > 1e-5 {
                Ok(rate)
            } else {
                Ok(fallback_positive_rate(other))
            }
        }
    }
}

/// Largest daily motion (deg/day, with margin) per body, used to size the tracking scan
/// so one step never moves the body more than ~1 degree.
fn max_speed_deg_per_day(planet_id: i32) -> f64 {
    match planet_id {
        x if x == SE_MOON as i32 => 16.0,
        x if x == SE_MERCURY as i32 => 2.3,
        x if x == SE_VENUS as i32 => 1.35,
        x if x == SE_SUN as i32 => 1.05,
        x if x == SE_MARS as i32 => 0.85,
        x if x == SE_JUPITER as i32 => 0.26,
        x if x == SE_TRUE_NODE as i32 || x == SOUTH_NODE_ID => 0.25,
        x if x == SE_CHIRON as i32 || x == SE_SATURN as i32 => 0.16,
        x if x == SE_MEAN_APOG as i32 => 0.12,
        x if x == SE_URANUS as i32 => 0.07,
        x if x == SE_MEAN_NODE as i32 => 0.06,
        x if x == SE_NEPTUNE as i32 || x == SE_PLUTO as i32 => 0.045,
        _ => 0.3,
    }
}

/// Finds the first epoch on the side of `prev_jd` where the body's mean motion
/// (`mean_rate`'s sign) carries it toward the finger (later for a prograde body dragged
/// forward; earlier for the retrograde nodes dragged forward), at which the body's real, unwrapped longitude has advanced by exactly the finger's
/// shortest offset from the body. The body therefore stays under the finger through
/// stations and retrograde loops, and time stays monotonic in the drag direction.
/// Returns `None` if the crossing is not found within ~3.3 years (then the caller keeps
/// the mean-rate mapping).
fn track_finger_jd(
    prev_jd: f64,
    target_lon: f64,
    planet_id: i32,
    mean_rate: f64,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
    min_jd: f64,
    max_jd: f64,
) -> Result<Option<f64>, String> {
    let eval =
        |jd: f64| single_body_lon_and_speed_raw(jd, planet_id, sidereal_ayanamsa, sidereal_config);
    let (lon0, _) = eval(prev_jd)?;
    let want = signed_angle_diff(lon0, target_lon);
    if want.abs() < 1e-9 {
        return Ok(Some(prev_jd));
    }
    let dir = want.signum();
    let h = dir * mean_rate.signum() / max_speed_deg_per_day(planet_id);
    // Unwrapped advance relative to `lon0`; reaching `want` means the finger is hit.
    let reached = |u: f64| dir * (u - want) >= 0.0;
    let (mut t_lo, mut u_lo, mut lon_lo) = (prev_jd, 0.0f64, lon0);
    let max_steps = (1200.0 / h.abs()).ceil() as usize;
    for _ in 0..max_steps {
        let t_hi = (t_lo + h).clamp(min_jd, max_jd);
        if t_hi == t_lo {
            return Ok(None);
        }
        let (lon_hi, _) = eval(t_hi)?;
        let u_hi = u_lo + signed_angle_diff(lon_lo, lon_hi);
        if reached(u_hi) {
            // Illinois false position on the bracketing step (motion < ~1 deg across it):
            // converges in a handful of evaluations, to 1e-8 deg of the finger.
            // `ua`/`la` are the true unwrapped advance and longitude at `a`; `fa`/`fb` are the
            // (Illinois-weighted) interpolation values only.
            let (mut a, mut ua, mut la, mut fa) = (t_lo, u_lo, lon_lo, u_lo - want);
            let (mut b, mut fb) = (t_hi, u_hi - want);
            let mut side = 0i8;
            for _ in 0..40 {
                let m = if fb != fa {
                    b - fb * (b - a) / (fb - fa)
                } else {
                    0.5 * (a + b)
                };
                let (lm, _) = eval(m)?;
                let um = ua + signed_angle_diff(la, lm);
                let fm = um - want;
                if fm.abs() < 1e-8 {
                    return Ok(Some(m));
                }
                if reached(um) {
                    (b, fb) = (m, fm);
                    if side == -1 {
                        fa *= 0.5;
                    }
                    side = -1;
                } else {
                    (a, ua, la, fa) = (m, um, lm, fm);
                    if side == 1 {
                        fb *= 0.5;
                    }
                    side = 1;
                }
                if (b - a).abs() < 1e-10 {
                    break;
                }
            }
            return Ok(Some(b));
        }
        (t_lo, u_lo, lon_lo) = (t_hi, u_hi, lon_hi);
    }
    Ok(None)
}

/// Evaluates a wound chart at `start_jd_ut` shifted smoothly by `delta_lon_deg`
/// of `planet_id`.
fn evaluate_winding_analysis(
    jd: f64,
    has_location: bool,
    lat: f64,
    lon: f64,
    hsys: &str,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
    body_ids: &[i32],
    chart_options: Option<&DefaultChartSettings>,
) -> Result<FullChartAnalysis, String> {
    let mut analysis = compute_full_chart_analysis_with_options(
        jd,
        if has_location { lat } else { 0.0 },
        if has_location { lon } else { 0.0 },
        if has_location { hsys } else { "W" },
        sidereal_ayanamsa,
        sidereal_config,
        body_ids,
        chart_options,
    )?;
    if !(1721425.5..=5373484.5).contains(&jd) {
        analysis.utc_datetime = format_deep_time_jd(jd).display_utc;
    }
    if !has_location {
        analysis.cusps.clear();
        analysis.lots.clear();
        for p in &mut analysis.planets {
            p.house = 0;
        }
    }
    Ok(analysis)
}

pub fn wind_chart_by_angle(req: &WindChartRequest) -> Result<WindChartResult, String> {
    if !req.start_jd_ut.is_finite()
        || !req.delta_lon_deg.is_finite()
        || !req.lat.is_finite()
        || !req.lon.is_finite()
    {
        return Err("WindChartRequest parameters must all be finite".to_string());
    }

    let rate = match req.cached_rate_deg_per_day {
        Some(r) if r.is_finite() && r.abs() > 1e-8 => r,
        _ => compute_winding_rate_deg_per_day(
            req.start_jd_ut,
            req.planet_id,
            req.sidereal_ayanamsa,
            req.sidereal_config.as_ref(),
        )?,
    };

    let min_jd = DE441_SEARCH_MIN_JD + 1.0;
    let max_jd = DE441_SEARCH_MAX_JD - 1.0;
    let raw_jd = req.start_jd_ut + req.delta_lon_deg / rate;
    let mut jd = raw_jd.clamp(min_jd, max_jd);
    let in_bounds = raw_jd >= min_jd && raw_jd <= max_jd;

    const SUN: i32 = SE_SUN as i32;
    const MOON: i32 = SE_MOON as i32;
    const MEAN_NODE: i32 = SE_MEAN_NODE as i32;
    const MEAN_APOG: i32 = SE_MEAN_APOG as i32;

    let mut exact_finger_locked = false;
    let prev_hint = req
        .prev_jd_ut
        .filter(|p| p.is_finite() && (min_jd..=max_jd).contains(p));
    if let Some(prev) = prev_hint.filter(|_| in_bounds && req.delta_lon_deg.abs() >= 1e-12) {
        let _guard = ScopedStateGuard::reset_on_drop();
        let (start_lon, _) = single_body_lon_and_speed_raw(
            req.start_jd_ut,
            req.planet_id,
            req.sidereal_ayanamsa,
            req.sidereal_config.as_ref(),
        )?;
        let target = (start_lon + req.delta_lon_deg).rem_euclid(360.0);
        if let Some(t) = track_finger_jd(
            prev,
            target,
            req.planet_id,
            rate,
            req.sidereal_ayanamsa,
            req.sidereal_config.as_ref(),
            min_jd,
            max_jd,
        )? {
            jd = t;
            exact_finger_locked = true;
        }
    }
    if !exact_finger_locked
        && (matches!(
            req.planet_id,
            SUN | MOON | MEAN_NODE | SOUTH_NODE_ID | MEAN_APOG
        ) || req.planet_id == SE_TRUE_NODE as i32)
    {
        if in_bounds && req.delta_lon_deg.abs() >= 1e-12 {
            let _guard = ScopedStateGuard::reset_on_drop();
            let (start_lon, _) = single_body_lon_and_speed_raw(
                req.start_jd_ut,
                req.planet_id,
                req.sidereal_ayanamsa,
                req.sidereal_config.as_ref(),
            )?;
            let target_mod = (start_lon + req.delta_lon_deg).rem_euclid(360.0);
            let max_step = (360.0 / rate.abs()).max(1.0) * 0.25;
            for _ in 0..5 {
                let (cur_lon, speed) = single_body_lon_and_speed_raw(
                    jd,
                    req.planet_id,
                    req.sidereal_ayanamsa,
                    req.sidereal_config.as_ref(),
                )?;
                let err = signed_angle_diff(cur_lon, target_mod);
                if err.abs() < 1e-7 {
                    exact_finger_locked = true;
                    break;
                }
                let deriv = if speed.abs() > 1e-5 && speed.signum() == rate.signum() {
                    speed
                } else {
                    rate
                };
                let step = (err / deriv).clamp(-max_step, max_step);
                jd = (jd + step).clamp(min_jd, max_jd);
            }
            let (final_lon, _) = single_body_lon_and_speed_raw(
                jd,
                req.planet_id,
                req.sidereal_ayanamsa,
                req.sidereal_config.as_ref(),
            )?;
            if signed_angle_diff(final_lon, target_mod).abs() < 1e-3 {
                exact_finger_locked = true;
            }
        }
    }

    let analysis = evaluate_winding_analysis(
        jd,
        req.has_location,
        req.lat,
        req.lon,
        &req.hsys,
        req.sidereal_ayanamsa,
        req.sidereal_config.as_ref(),
        &req.body_ids,
        req.chart_options.as_ref(),
    )?;

    Ok(WindChartResult {
        start_jd_ut: req.start_jd_ut,
        delta_lon_deg: req.delta_lon_deg,
        planet_id: req.planet_id,
        planet_name: body_name(req.planet_id),
        effective_rate_deg_per_day: rate,
        exact_finger_locked,
        has_houses: req.has_location,
        analysis,
    })
}

/// Request to pin/layer a wound or target epoch as an outer transit ring on top of a base/natal chart.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TransitRingRequest {
    #[serde(alias = "base_jd_ut")]
    pub base_jd_ut: f64,
    #[serde(alias = "transit_jd_ut")]
    pub transit_jd_ut: f64,
    #[serde(default = "default_true", alias = "has_location")]
    pub has_location: bool,
    #[serde(default)]
    pub lat: f64,
    #[serde(default)]
    pub lon: f64,
    #[serde(default = "default_hsys")]
    pub hsys: String,
    #[serde(default, alias = "transit_lat")]
    pub transit_lat: Option<f64>,
    #[serde(default, alias = "transit_lon")]
    pub transit_lon: Option<f64>,
    #[serde(default, alias = "sidereal_ayanamsa")]
    pub sidereal_ayanamsa: Option<i32>,
    #[serde(default, alias = "sidereal_config")]
    pub sidereal_config: Option<SiderealConfig>,
    #[serde(default, alias = "body_ids")]
    pub body_ids: Vec<i32>,
    #[serde(default, alias = "chart_options")]
    pub chart_options: Option<DefaultChartSettings>,
    #[serde(default, alias = "ring_label")]
    pub ring_label: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TransitHousePlacement {
    pub body_name: String,
    pub sign_name: String,
    pub house: u8,
    pub lon: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TransitRingResult {
    pub ring_label: String,
    pub base_jd_ut: f64,
    pub transit_jd_ut: f64,
    pub base_utc_datetime: String,
    pub transit_utc_datetime: String,
    pub has_houses: bool,
    pub base_analysis: FullChartAnalysis,
    pub transit_analysis: FullChartAnalysis,
    pub cross_aspects: Vec<AnalyzedAspect>,
    pub transit_in_base_houses: Vec<TransitHousePlacement>,
}

/// Evaluates the base/natal chart and a wound/target outer transit ring epoch,
/// returning cross-aspects (transiting `body_a` to natal `body_b` with applying flags)
/// and natal house placements of the transiting planets.
pub fn build_transit_ring(req: &TransitRingRequest) -> Result<TransitRingResult, String> {
    if !req.base_jd_ut.is_finite()
        || !req.transit_jd_ut.is_finite()
        || !req.lat.is_finite()
        || !req.lon.is_finite()
        || req.transit_lat.is_some_and(|v| !v.is_finite())
        || req.transit_lon.is_some_and(|v| !v.is_finite())
    {
        return Err(
            "TransitRingRequest coordinates and Julian Dates must all be finite".to_string(),
        );
    }

    let min_jd = DE441_SEARCH_MIN_JD + 1.0;
    let max_jd = DE441_SEARCH_MAX_JD - 1.0;
    if !(min_jd..=max_jd).contains(&req.base_jd_ut)
        || !(min_jd..=max_jd).contains(&req.transit_jd_ut)
    {
        return Err("Julian Date falls outside supported DE441 range".to_string());
    }

    let t_lat = req.transit_lat.unwrap_or(req.lat);
    let t_lon = req.transit_lon.unwrap_or(req.lon);
    let base_analysis = evaluate_winding_analysis(
        req.base_jd_ut,
        req.has_location,
        req.lat,
        req.lon,
        &req.hsys,
        req.sidereal_ayanamsa,
        req.sidereal_config.as_ref(),
        &req.body_ids,
        req.chart_options.as_ref(),
    )?;
    let transit_analysis = evaluate_winding_analysis(
        req.transit_jd_ut,
        req.has_location,
        t_lat,
        t_lon,
        &req.hsys,
        req.sidereal_ayanamsa,
        req.sidereal_config.as_ref(),
        &req.body_ids,
        req.chart_options.as_ref(),
    )?;

    let orb_scale = match req
        .chart_options
        .as_ref()
        .map(|o| o.orb_profile.trim().to_ascii_lowercase())
        .as_deref()
    {
        Some("tight") => 0.75,
        Some("wide") => 1.25,
        _ => 1.0,
    };
    const ASPECT_DEFS: &[(&str, f64, f64)] = &[
        ("Conjunction", 0.0, 5.0),
        ("Opposition", 180.0, 5.0),
        ("Trine", 120.0, 4.0),
        ("Square", 90.0, 4.0),
        ("Sextile", 60.0, 3.0),
        ("Quincunx", 150.0, 2.0),
    ];

    let mut cross_aspects = Vec::new();
    for t in &transit_analysis.planets {
        for n in &base_analysis.planets {
            let d = signed_lon_diff(t.lon, n.lon);
            let abs_d = d.abs();
            let mut best: Option<(&str, f64, f64, bool)> = None;
            for &(name, exact, base_max_orb) in ASPECT_DEFS {
                let orb = (abs_d - exact).abs();
                if orb <= base_max_orb * orb_scale {
                    let is_applying = orb < 1e-4 || ((abs_d - exact) * d * t.speed_lon) < 0.0;
                    if best.as_ref().map(|b| orb < b.2).unwrap_or(true) {
                        best = Some((name, exact, orb, is_applying));
                    }
                }
            }
            if let Some((name, exact, orb, is_applying)) = best {
                cross_aspects.push(AnalyzedAspect {
                    body_a: t.name.clone(),
                    body_b: n.name.clone(),
                    aspect_name: name.to_string(),
                    exact_angle: exact,
                    orb_deg: (orb * 100.0).round() / 100.0,
                    is_applying,
                });
            }
        }
    }
    cross_aspects.sort_by(|a, b| {
        a.orb_deg
            .partial_cmp(&b.orb_deg)
            .unwrap_or(std::cmp::Ordering::Equal)
    });

    let mut transit_in_base_houses = Vec::new();
    if req.has_location && base_analysis.cusps.len() >= 13 {
        let mut cusps_arr = [0.0f64; 13];
        cusps_arr.copy_from_slice(&base_analysis.cusps[..13]);
        let hsys_char = base_analysis.hsys.trim().chars().next().unwrap_or('W');
        for p in &transit_analysis.planets {
            transit_in_base_houses.push(TransitHousePlacement {
                body_name: p.name.clone(),
                sign_name: p.sign_name.clone(),
                house: house_for_longitude(p.lon, hsys_char, base_analysis.asc, &cusps_arr),
                lon: p.lon,
            });
        }
    }

    let ring_label = req
        .ring_label
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .unwrap_or_else(|| format!("Transit • {}", transit_analysis.utc_datetime));

    Ok(TransitRingResult {
        ring_label,
        base_jd_ut: req.base_jd_ut,
        transit_jd_ut: req.transit_jd_ut,
        base_utc_datetime: base_analysis.utc_datetime.clone(),
        transit_utc_datetime: transit_analysis.utc_datetime.clone(),
        has_houses: req.has_location,
        base_analysis,
        transit_analysis,
        cross_aspects,
        transit_in_base_houses,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn find_body_lon(res: &WindChartResult, planet_id: i32) -> f64 {
        res.analysis
            .planets
            .iter()
            .find(|p| p.id == planet_id)
            .expect("body present in analysis")
            .lon
    }

    /// With the live-drag hint every body stays exactly under the finger, through
    /// retrograde loops, and time never runs against the drag direction.
    #[test]
    fn tracked_drag_keeps_retrograde_bodies_under_the_finger() {
        let start_jd = 2461008.0;
        for &pid in &[
            SE_MERCURY as i32,
            SE_MARS as i32,
            SE_JUPITER as i32,
            SE_PLUTO as i32,
            SE_TRUE_NODE as i32,
            SE_MEAN_NODE as i32,
        ] {
            let mut req = WindChartRequest {
                start_jd_ut: start_jd,
                planet_id: pid,
                delta_lon_deg: 0.0,
                has_location: true,
                lat: 40.7128,
                lon: -74.006,
                hsys: "P".to_string(),
                sidereal_ayanamsa: None,
                sidereal_config: None,
                body_ids: vec![SE_SUN as i32, SE_MOON as i32, pid],
                cached_rate_deg_per_day: None,
                prev_jd_ut: None,
                chart_options: None,
            };
            let base = wind_chart_by_angle(&req).unwrap();
            let start_lon = find_body_lon(&base, pid);
            let sense = base.effective_rate_deg_per_day.signum();
            let mut prev = start_jd;
            // Forward a full turn, then back half a turn.
            let deltas = (1..=180)
                .map(|k| k as f64 * 2.0)
                .chain((0..90).rev().map(|k| 180.0 + k as f64 * 2.0));
            let mut last_d = 0.0;
            for d in deltas {
                req.delta_lon_deg = d;
                req.prev_jd_ut = Some(prev);
                let r = wind_chart_by_angle(&req).unwrap();
                let jd = r.analysis.jd_ut;
                let err =
                    signed_angle_diff((start_lon + d).rem_euclid(360.0), find_body_lon(&r, pid));
                assert!(
                    err.abs() < 1e-5,
                    "body {pid} delta {d}: finger error {err} deg"
                );
                assert!(r.exact_finger_locked);
                assert!(
                    (jd - prev) * (d - last_d) * sense >= 0.0,
                    "body {pid}: time ran against the body's motion"
                );
                prev = jd;
                last_d = d;
            }
        }
    }

    #[test]
    fn sun_and_moon_multi_rev_exact_finger_lock_and_monotonicity() {
        for &pid in &[SE_SUN as i32, SE_MOON as i32] {
            let start_jd = 2461041.5; // 2026-01-01
            let base = wind_chart_by_angle(&WindChartRequest {
                start_jd_ut: start_jd,
                planet_id: pid,
                delta_lon_deg: 0.0,
                has_location: true,
                lat: 51.4779,
                lon: -0.0015,
                hsys: "P".to_string(),
                sidereal_ayanamsa: None,
                sidereal_config: None,
                body_ids: vec![],
                cached_rate_deg_per_day: None,
                prev_jd_ut: None,
                chart_options: None,
            })
            .unwrap();
            let start_lon = find_body_lon(&base, pid);
            let rate = base.effective_rate_deg_per_day;

            // Fine monotonic forward steps
            let mut prev_jd = start_jd - 1e6;
            for step in 0..=20 {
                let d = step as f64 * 21.0; // 0 .. +420 deg
                let r = wind_chart_by_angle(&WindChartRequest {
                    start_jd_ut: start_jd,
                    planet_id: pid,
                    delta_lon_deg: d,
                    has_location: true,
                    lat: 51.4779,
                    lon: -0.0015,
                    hsys: "P".to_string(),
                    sidereal_ayanamsa: None,
                    sidereal_config: None,
                    body_ids: vec![],
                    cached_rate_deg_per_day: Some(rate),
                    prev_jd_ut: None,
                    chart_options: None,
                })
                .unwrap();
                assert!(
                    r.analysis.jd_ut > prev_jd,
                    "expected strict monotonic JD for pid={pid} at delta={d}: {} <= {}",
                    r.analysis.jd_ut,
                    prev_jd
                );
                prev_jd = r.analysis.jd_ut;
                if step > 0 {
                    assert!(r.exact_finger_locked);
                    let err = signed_angle_diff(
                        find_body_lon(&r, pid),
                        (start_lon + d).rem_euclid(360.0),
                    )
                    .abs();
                    assert!(
                        err < 1e-4,
                        "expected exact finger lock for pid={pid} at delta={d}, err={err}"
                    );
                }
            }

            // Negative multi-revolution -420 deg
            let back = wind_chart_by_angle(&WindChartRequest {
                start_jd_ut: start_jd,
                planet_id: pid,
                delta_lon_deg: -420.0,
                has_location: true,
                lat: 51.4779,
                lon: -0.0015,
                hsys: "P".to_string(),
                sidereal_ayanamsa: None,
                sidereal_config: None,
                body_ids: vec![],
                cached_rate_deg_per_day: Some(rate),
                prev_jd_ut: None,
                chart_options: None,
            })
            .unwrap();
            assert!(back.analysis.jd_ut < start_jd);
            assert!(back.exact_finger_locked);
            let err_back = signed_angle_diff(
                find_body_lon(&back, pid),
                (start_lon - 420.0).rem_euclid(360.0),
            )
            .abs();
            assert!(err_back < 1e-4);
        }
    }

    #[test]
    fn retrograde_bodies_sweep_linearly_and_pluto_adapts_to_eccentricity() {
        for &pid in &[SE_MERCURY as i32, SE_MARS as i32, SE_SATURN as i32] {
            let start_jd = 2461041.5;
            let rate = compute_winding_rate_deg_per_day(start_jd, pid, None, None).unwrap();
            let mut prev_jd = -1e9;
            for step in 0..=24 {
                let d = step as f64 * 15.0;
                let r = wind_chart_by_angle(&WindChartRequest {
                    start_jd_ut: start_jd,
                    planet_id: pid,
                    delta_lon_deg: d,
                    has_location: true,
                    lat: 40.7128,
                    lon: -74.0060,
                    hsys: "W".to_string(),
                    sidereal_ayanamsa: None,
                    sidereal_config: None,
                    body_ids: vec![],
                    cached_rate_deg_per_day: Some(rate),
                    prev_jd_ut: None,
                    chart_options: None,
                })
                .unwrap();
                assert!(!r.exact_finger_locked);
                if step > 0 {
                    let jd_step = r.analysis.jd_ut - prev_jd;
                    let expected = 15.0 / rate;
                    assert!(
                        (jd_step - expected).abs() < 1e-7,
                        "non-linear jump for pid={pid} step={step}: {jd_step} vs {expected}"
                    );
                }
                prev_jd = r.analysis.jd_ut;
            }
        }

        // Pluto near perihelion in Scorpio (1989 -> JD ~2447700) moves noticeably faster
        // than near aphelion in Taurus (1875 -> JD ~2406000)
        let rate_scorpio =
            compute_winding_rate_deg_per_day(2447700.0, SE_PLUTO as i32, None, None).unwrap();
        let rate_taurus =
            compute_winding_rate_deg_per_day(2406000.0, SE_PLUTO as i32, None, None).unwrap();
        assert!(
            rate_scorpio > rate_taurus * 1.35,
            "Pluto perihelion rate ({rate_scorpio}) should exceed aphelion rate ({rate_taurus})"
        );
    }

    #[test]
    fn mean_node_clockwise_regression_and_houseless_mode_work_cleanly() {
        let start_jd = 2461041.5;
        let base = wind_chart_by_angle(&WindChartRequest {
            start_jd_ut: start_jd,
            planet_id: SE_MEAN_NODE as i32,
            delta_lon_deg: 0.0,
            has_location: false,
            lat: 0.0,
            lon: 0.0,
            hsys: "P".to_string(),
            sidereal_ayanamsa: None,
            sidereal_config: None,
            body_ids: vec![SE_SUN as i32, SE_MOON as i32, SE_MEAN_NODE as i32],
            cached_rate_deg_per_day: None,
            prev_jd_ut: None,
            chart_options: None,
        })
        .unwrap();
        assert!(!base.has_houses);
        assert!(base.analysis.cusps.is_empty());
        assert!(base.analysis.lots.is_empty());
        assert!(base.analysis.planets.iter().all(|p| p.house == 0));
        assert!(base.effective_rate_deg_per_day < 0.0);

        // Dragging Mean Node clockwise (-10 deg, into Pisces/Aquarius regression) advances JD forward
        let cw_future = wind_chart_by_angle(&WindChartRequest {
            start_jd_ut: start_jd,
            planet_id: SE_MEAN_NODE as i32,
            delta_lon_deg: -10.0,
            has_location: false,
            lat: 0.0,
            lon: 0.0,
            hsys: "P".to_string(),
            sidereal_ayanamsa: None,
            sidereal_config: None,
            body_ids: vec![SE_SUN as i32, SE_MOON as i32, SE_MEAN_NODE as i32],
            cached_rate_deg_per_day: None,
            prev_jd_ut: None,
            chart_options: None,
        })
        .unwrap();
        assert!(cw_future.analysis.jd_ut > start_jd);
        assert!(cw_future.exact_finger_locked);

        let start_node_lon = find_body_lon(&base, SE_MEAN_NODE as i32);
        let cw_node_lon = find_body_lon(&cw_future, SE_MEAN_NODE as i32);
        let err = signed_angle_diff(cw_node_lon, (start_node_lon - 10.0).rem_euclid(360.0)).abs();
        assert!(err < 1e-4, "Node finger lock error: {err}");
    }

    #[test]
    fn build_transit_ring_computes_wound_return_cross_aspects_and_house_placements() {
        // Wind Saturn from 2000-01-01 by ~360 deg (one Saturn return ~29.46y) and layer as outer ring
        let natal_jd = 2451545.0; // 2000-01-01 12:00 UTC
        let wound = wind_chart_by_angle(&WindChartRequest {
            start_jd_ut: natal_jd,
            planet_id: SE_SATURN as i32,
            delta_lon_deg: 360.0,
            has_location: true,
            lat: 40.7128,
            lon: -74.0060,
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            sidereal_config: None,
            body_ids: vec![],
            cached_rate_deg_per_day: None,
            prev_jd_ut: None,
            chart_options: None,
        })
        .unwrap();

        let ring = build_transit_ring(&TransitRingRequest {
            base_jd_ut: natal_jd,
            transit_jd_ut: wound.analysis.jd_ut,
            has_location: true,
            lat: 40.7128,
            lon: -74.0060,
            hsys: "W".to_string(),
            transit_lat: None,
            transit_lon: None,
            sidereal_ayanamsa: None,
            sidereal_config: None,
            body_ids: vec![],
            chart_options: None,
            ring_label: Some("Saturn Return Ring".to_string()),
        })
        .unwrap();

        assert_eq!(ring.ring_label, "Saturn Return Ring");
        assert!(ring.has_houses);
        assert_eq!(ring.base_analysis.cusps.len(), 13);
        assert!(!ring.transit_in_base_houses.is_empty());
        assert!(
            ring.transit_in_base_houses
                .iter()
                .all(|h| (1..=12).contains(&h.house))
        );
        assert!(!ring.cross_aspects.is_empty());

        // Verify houseless transit ring clears cusps and house placements cleanly
        let houseless = build_transit_ring(&TransitRingRequest {
            base_jd_ut: natal_jd,
            transit_jd_ut: natal_jd + 365.25,
            has_location: false,
            lat: 0.0,
            lon: 0.0,
            hsys: "W".to_string(),
            transit_lat: None,
            transit_lon: None,
            sidereal_ayanamsa: None,
            sidereal_config: None,
            body_ids: vec![SE_SUN as i32, SE_MOON as i32],
            chart_options: None,
            ring_label: None,
        })
        .unwrap();
        assert!(!houseless.has_houses);
        assert!(houseless.base_analysis.cusps.is_empty());
        assert!(houseless.transit_in_base_houses.is_empty());
        assert!(houseless.ring_label.starts_with("Transit • "));
    }
}
