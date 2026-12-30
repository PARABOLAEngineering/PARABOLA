//! Transits projected onto a natal varga (divisional) chart.
//!
//! **Doctrine note — this is modern practice, not classical gochara.** The
//! classical baseline is Phaladeepika 26.1: transits are judged from the
//! natal Moon, and Phaladeepika 17 further reads a lord "in the Rasi *or
//! Navamsa* it occupies", which is the seed of the practice. Reading a
//! *transit's* sign and house from the D9 or D10 lagna itself is a
//! twentieth-century extension — P.V.R. Narasimha Rao is explicit that
//! divisional-longitude transit research is not classical, and the
//! double-transit check against the navamsa 7th lord (marriage) and
//! dashamsha 10th lord (career) comes through K.N. Rao's lineage. This
//! module supplies only the geometry; interpretation is documented in the
//! knowledgebase article `kb://transits/transits-to-varga-charts`.

use laminar_one::bindings::{
    SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_SATURN, SE_SUN, SE_VENUS,
};
use serde::{Deserialize, Serialize};

use super::Graha;
use super::varga::{VargaConventions, VargaDivision, compute_varga_position};
use crate::bodies::body_name;
use crate::chart_calc::FullChartAnalysis;
use crate::dasha::jd_to_iso_utc;
use crate::ops;
use crate::zodiac::SIGN_NAMES;

/// Bodies scanned for varga ingresses by default: the classical grahas
/// minus the Moon. The Moon crosses a navamsa boundary every three or four
/// days, which would make an ingress alert fire constantly without saying
/// anything useful — callers that really want it pass `SE_MOON as i32`.
pub const DEFAULT_VARGA_INGRESS_BODIES: [i32; 6] = [
    SE_SUN as i32,
    SE_MERCURY as i32,
    SE_VENUS as i32,
    SE_MARS as i32,
    SE_JUPITER as i32,
    SE_SATURN as i32,
];

/// Bodies projected into the varga chart by default: the seven classical
/// grahas.
pub const DEFAULT_VARGA_TRANSIT_BODIES: [i32; 7] = [
    SE_SUN as i32,
    SE_MOON as i32,
    SE_MARS as i32,
    SE_MERCURY as i32,
    SE_JUPITER as i32,
    SE_VENUS as i32,
    SE_SATURN as i32,
];

/// One transit body projected into a natal varga chart.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VargaTransitPlacement {
    pub body_id: i32,
    pub body_name: String,
    /// The body's own sign inside this divisional chart.
    pub varga_sign_index: usize,
    pub varga_sign_name: String,
    /// Whole-sign house counted from the varga lagna.
    pub varga_house: u8,
    /// Longitude inside the divisional zodiac, `0..360`.
    pub varga_longitude: f64,
    /// Degrees elapsed in the body's divisional sign.
    pub varga_deg_in_sign: f64,
    /// Lord of the sign the body holds in this division.
    pub varga_sign_lord: String,
    /// The body shares the varga lagna's divisional sign (a conjunction
    /// with the varga lagna under whole-sign reading).
    pub conjunct_varga_lagna: bool,
    /// The body shares the divisional sign held by the varga lagna's lord.
    pub conjunct_varga_lagna_lord: bool,
    /// Whole-sign degrees from the body to the varga lagna, `0..180` —
    /// lets a caller rank conjunctions by tightness.
    pub varga_lagna_orb_deg: f64,
}

/// One exact moment a transit body first occupies a target sign inside the
/// window — retrograde entries included, because a body that backs into
/// the sign still rules it.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VargaIngressEvent {
    pub body_id: i32,
    pub body_name: String,
    /// The divisional sign that was entered.
    pub target_sign: usize,
    /// Exact ingress instant, Julian Day UT.
    pub jd_ut: f64,
    /// The same instant as `YYYY-MM-DDTHH:MM:SSZ`.
    pub utc: String,
}

/// An ingress as reported by [`compute_varga_transit_overlay`], labelled
/// with the house it rules from the varga lagna.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VargaTransitIngress {
    pub body_id: i32,
    pub body_name: String,
    /// `"lagna"`, `"seventh"` or `"tenth"` — counted from the varga lagna.
    pub target: String,
    pub target_sign_index: usize,
    pub target_sign_name: String,
    /// Exact ingress instant, Julian Day UT.
    pub jd_ut: f64,
    /// The same instant as `YYYY-MM-DDTHH:MM:SSZ`.
    pub utc: String,
}

/// Result of [`compute_varga_transit_overlay`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VargaTransitOverlayReport {
    /// Natal chart instant, Julian Day UT.
    pub jd_ut: f64,
    /// The transit moment that was projected, Julian Day UT.
    pub transit_jd_ut: f64,
    /// Division code, e.g. `"D9"`.
    pub varga: String,
    pub varga_asc_sign_index: usize,
    pub varga_asc_sign_name: String,
    /// Varga-lagna longitude in the divisional zodiac, `0..360`.
    pub varga_asc_longitude: f64,
    /// Lord of the varga lagna sign.
    pub varga_lagna_lord: String,
    /// Divisional sign held by that lord in the natal chart, when the lord
    /// is among the charted bodies.
    pub varga_lagna_lord_sign_index: Option<usize>,
    pub bodies: Vec<VargaTransitPlacement>,
    /// Ingresses into the varga lagna / 7th / 10th signs inside the
    /// request's window, ordered by time.
    pub ingresses: Vec<VargaTransitIngress>,
}

/// Everything needed to project one transit moment onto one natal varga
/// chart.
#[derive(Debug, Clone)]
pub struct VargaTransitOverlayRequest<'a> {
    /// The natal chart; supplies the varga lagna and the frame the transit
    /// is read in.
    pub natal: &'a FullChartAnalysis,
    /// The transit moment, Julian Day UT.
    pub transit_jd_ut: f64,
    pub division: VargaDivision,
    pub conventions: &'a VargaConventions,
    /// Ingress scan window as `(jd_start, jd_end)`; ingresses are skipped
    /// when the window is empty.
    pub window: (f64, f64),
    /// Bodies to project into the varga chart.
    pub bodies: &'a [i32],
    /// Bodies scanned for ingresses into the lagna / 7th / 10th signs.
    pub ingress_bodies: &'a [i32],
}

/// Projects `transit_jd_ut` onto the natal varga chart: each body's
/// divisional sign, its whole-sign house from the varga lagna, conjunctions
/// with the varga lagna and its lord, plus the exact ingress times of
/// `ingress_bodies` into the varga lagna, 7th and 10th signs inside
/// `window`.
///
/// The natal chart must use a 30° zodiac (tropical or sidereal); the frame
/// is taken from `natal.ayanamsa_deg` and carried forward to each transit
/// instant with the precession drift (see [`frame_offset_at`]), falling back
/// to measuring the shift against the chart's own Sun for exotic sidereal
/// transforms.
pub fn compute_varga_transit_overlay(
    req: &VargaTransitOverlayRequest<'_>,
) -> VargaTransitOverlayReport {
    let natal = req.natal;
    let conv = req.conventions;
    let offset = frame_offset_at(natal, req.transit_jd_ut);

    let (asc_sign, asc_varga_lon, _, _) = compute_varga_position(natal.asc, req.division, conv);
    let lagna_lord = Graha::sign_lord(asc_sign);
    let lagna_lord_sign = natal
        .planets
        .iter()
        .find(|p| p.name.eq_ignore_ascii_case(lagna_lord.name()))
        .map(|p| compute_varga_position(p.lon, req.division, conv).0);

    let mut bodies = Vec::with_capacity(req.bodies.len());
    for &bid in req.bodies {
        let Some((_, lon)) = tropical_body(req.transit_jd_ut, bid) else {
            continue;
        };
        let chart_lon = (lon - offset).rem_euclid(360.0);
        let (sign, vlon, _, _) = compute_varga_position(chart_lon, req.division, conv);
        bodies.push(VargaTransitPlacement {
            body_id: bid,
            body_name: body_name(bid),
            varga_sign_index: sign,
            varga_sign_name: SIGN_NAMES[sign].to_string(),
            varga_house: house_from_varga_lagna(sign, asc_sign),
            varga_longitude: vlon.deg,
            varga_deg_in_sign: vlon.deg_in_sign(),
            varga_sign_lord: Graha::sign_lord(sign).name().to_string(),
            conjunct_varga_lagna: sign == asc_sign,
            conjunct_varga_lagna_lord: lagna_lord_sign.is_some_and(|s| s == sign),
            varga_lagna_orb_deg: angular_delta_deg(vlon.deg, asc_varga_lon.deg).abs(),
        });
    }

    let targets = [
        (asc_sign, "lagna"),
        ((asc_sign + 6) % 12, "seventh"),
        ((asc_sign + 9) % 12, "tenth"),
    ];
    let mut ingresses = Vec::new();
    if req.window.1 > req.window.0 && !req.ingress_bodies.is_empty() {
        for ev in find_varga_ingress_events(
            req.window.0,
            req.window.1,
            req.ingress_bodies,
            &[
                (req.division, asc_sign),
                (req.division, (asc_sign + 6) % 12),
                (req.division, (asc_sign + 9) % 12),
            ],
            conv,
            natal,
        ) {
            let Some((_, label)) = targets.iter().find(|(sign, _)| *sign == ev.target_sign) else {
                continue;
            };
            ingresses.push(VargaTransitIngress {
                body_id: ev.body_id,
                body_name: ev.body_name,
                target: (*label).to_string(),
                target_sign_index: ev.target_sign,
                target_sign_name: SIGN_NAMES[ev.target_sign].to_string(),
                jd_ut: ev.jd_ut,
                utc: ev.utc,
            });
        }
    }

    VargaTransitOverlayReport {
        jd_ut: natal.jd_ut,
        transit_jd_ut: req.transit_jd_ut,
        varga: req.division.code().to_string(),
        varga_asc_sign_index: asc_sign,
        varga_asc_sign_name: SIGN_NAMES[asc_sign].to_string(),
        varga_asc_longitude: asc_varga_lon.deg,
        varga_lagna_lord: lagna_lord.name().to_string(),
        varga_lagna_lord_sign_index: lagna_lord_sign,
        bodies,
        ingresses,
    }
}

/// Every moment in `[jd_start, jd_end]` at which one of `bodies` first
/// occupies one of the requested `(division, sign)` targets — the exact
/// instants a transit enters the varga lagna, its 7th, or its 10th.
///
/// Longitudes are read in the natal chart's own frame, re-evaluated at each
/// sampled instant so sidereal charts pick up ayanamsa drift (see
/// [`frame_offset_at`]). Events are returned ordered by time.
pub fn find_varga_ingress_events(
    jd_start: f64,
    jd_end: f64,
    bodies: &[i32],
    targets: &[(VargaDivision, usize)],
    conv: &VargaConventions,
    natal: &FullChartAnalysis,
) -> Vec<VargaIngressEvent> {
    let mut events = Vec::new();
    if jd_end <= jd_start || bodies.is_empty() || targets.is_empty() {
        return events;
    }
    for &bid in bodies {
        // One dense sample pass per body; the same longitudes serve every
        // requested division.
        let step = targets
            .iter()
            .map(|(div, _)| sample_step_days(bid, *div, conv))
            .fold(f64::INFINITY, f64::min);
        let Some((name, jds, lons)) = sample_chart_longitudes(jd_start, jd_end, bid, step, natal)
        else {
            continue;
        };
        for &(div, target_sign) in targets {
            let signs: Vec<usize> = lons
                .iter()
                .map(|&lon| compute_varga_position(lon, div, conv).0)
                .collect();
            for i in 0..signs.len().saturating_sub(1) {
                if signs[i] != target_sign && signs[i + 1] == target_sign {
                    let jd = refine_entry(jds[i], jds[i + 1], bid, target_sign, div, conv, natal);
                    events.push(VargaIngressEvent {
                        body_id: bid,
                        body_name: name.clone(),
                        target_sign,
                        jd_ut: jd,
                        utc: jd_to_iso_utc(jd),
                    });
                }
            }
        }
    }
    events.sort_by(|a, b| a.jd_ut.total_cmp(&b.jd_ut));
    events
}

/// Whole-sign house of `sign` counted from the varga lagna `asc_sign`.
#[inline]
pub fn house_from_varga_lagna(sign: usize, asc_sign: usize) -> u8 {
    ((sign + 12 - asc_sign) % 12 + 1) as u8
}

/// Offset that turns a tropical longitude into the natal chart's own frame
/// at the natal instant (`chart = tropical - offset`). Tropical charts
/// report `0.0`; sidereal charts report their ayanamsa. Advanced sidereal
/// transforms that report no ayanamsa are measured against the chart's own
/// Sun, which is exact for any constant-offset frame.
pub fn chart_frame_offset_deg(natal: &FullChartAnalysis) -> f64 {
    if natal.ayanamsa_deg > 0.0 {
        return natal.ayanamsa_deg;
    }
    let Some(sun) = natal
        .planets
        .iter()
        .find(|p| p.name.eq_ignore_ascii_case("Sun"))
    else {
        return 0.0;
    };
    let Some((_, trop)) = tropical_body(natal.jd_ut, SE_SUN as i32) else {
        return 0.0;
    };
    angular_delta_deg(trop, sun.lon)
}

/// Frame offset at an arbitrary instant, transit dates included.
///
/// A sidereal zodiac is defined at each epoch by that epoch's ayanamsa, so
/// a transit read against a natal chart must use the ayanamsa *of the
/// transit date*: using the natal one would shift every placement by the
/// twenty-first-century precession drift (0.34° between 2000 and 2024 —
/// about a day and a half of Jupiter). Standard ayanamsas differ only by a
/// near-constant, so the drift of the Lahiri series is a mode-independent
/// correction for all of them. Tropical and Sun-measured exotic frames have
/// no drift to apply and keep their natal offset unchanged.
pub fn frame_offset_at(natal: &FullChartAnalysis, jd_ut: f64) -> f64 {
    if natal.ayanamsa_deg <= 0.0 {
        return chart_frame_offset_deg(natal);
    }
    let drift = crate::dasha::lahiri_ayanamsa_deg_for_jd(jd_ut)
        - crate::dasha::lahiri_ayanamsa_deg_for_jd(natal.jd_ut);
    natal.ayanamsa_deg + drift
}

/// Signed shortest angular difference `a - b`, in `(-180, 180]`.
#[inline]
fn angular_delta_deg(a: f64, b: f64) -> f64 {
    let mut d = (a - b).rem_euclid(360.0);
    if d > 180.0 {
        d -= 360.0;
    }
    d
}

/// Tropical longitude of one body at `jd_ut`, or `None` when the ephemeris
/// cannot produce it.
fn tropical_body(jd_ut: f64, body: i32) -> Option<(String, f64)> {
    ops::compute_planet_longitudes(jd_ut, &[body])
        .into_iter()
        .next()
        .filter(|(_, lon)| lon.is_finite())
}

/// Chart-frame longitudes of `body` on a uniform grid across
/// `[jd_start, jd_end]` at `step` days, plus the grid itself and the
/// body's name. The frame offset is re-evaluated at every sample so
/// sidereal charts track ayanamsa drift. `None` when any sample fails
/// (missing ephemeris).
fn sample_chart_longitudes(
    jd_start: f64,
    jd_end: f64,
    body: i32,
    step: f64,
    natal: &FullChartAnalysis,
) -> Option<(String, Vec<f64>, Vec<f64>)> {
    let n = (((jd_end - jd_start) / step).ceil() as usize).clamp(1, 400_000);
    let mut name = String::new();
    let mut jds = Vec::with_capacity(n + 1);
    let mut lons = Vec::with_capacity(n + 1);
    for i in 0..=n {
        let jd = jd_start + (jd_end - jd_start) * (i as f64 / n as f64);
        let (nme, lon) = tropical_body(jd, body)?;
        if name.is_empty() {
            name = nme;
        }
        jds.push(jd);
        lons.push((lon - frame_offset_at(natal, jd)).rem_euclid(360.0));
    }
    Some((name, jds, lons))
}

/// Sampling step for `body` against `division`: small enough that the body
/// cannot cross an entire divisional interval between two samples (three
/// samples per interval at its fastest plausible speed), so every entry
/// into a target sign is caught, retrogrades included.
fn sample_step_days(body: i32, division: VargaDivision, conv: &VargaConventions) -> f64 {
    (min_varga_interval_deg(division, conv) / (3.0 * max_speed_deg_per_day(body))).clamp(0.02, 10.0)
}

/// Fastest plausible daily motion of `body`, degrees. The Moon is the only
/// body that moves faster than the Sun; unknown bodies get the Sun's rate,
/// which is safe for everything except the Moon, Mercury and Venus (both
/// handled explicitly).
fn max_speed_deg_per_day(body: i32) -> f64 {
    if body == SE_MOON as i32 {
        15.0
    } else if body == SE_MERCURY as i32 {
        3.0
    } else if body == SE_VENUS as i32 {
        1.9
    } else if body == SE_MARS as i32 {
        0.8
    } else if body == SE_JUPITER as i32 {
        0.22
    } else if body == SE_SATURN as i32 {
        0.075
    } else if body == 10 || body == 11 {
        0.075 // mean / true lunar node
    } else {
        1.0
    }
}

/// Narrowest divisional interval of `division` over the whole zodiac,
/// measured numerically so unequal-division conventions (Parashara D30,
/// unequal D150) need no special case.
fn min_varga_interval_deg(division: VargaDivision, conv: &VargaConventions) -> f64 {
    const SCAN_STEP: f64 = 0.05;
    let mut prev = compute_varga_position(0.0, division, conv).0;
    let mut first_change: Option<f64> = None;
    let mut last_change = 0.0_f64;
    let mut min_gap = f64::INFINITY;
    let mut lon = SCAN_STEP;
    while lon < 360.0 {
        let sign = compute_varga_position(lon, division, conv).0;
        if sign != prev {
            if first_change.is_none() {
                first_change = Some(lon);
            }
            min_gap = min_gap.min(lon - last_change);
            last_change = lon;
            prev = sign;
        }
        lon += SCAN_STEP;
    }
    if let Some(first) = first_change {
        min_gap = min_gap.min(360.0 - last_change + first);
    }
    if min_gap.is_finite() && min_gap > 0.0 {
        min_gap
    } else {
        30.0
    }
}

/// Narrows `[lo, hi]` — a bracket in which `body` enters `target_sign` —
/// to about seven minutes, by bisecting on "is the body inside the target
/// sign yet".
fn refine_entry(
    mut lo: f64,
    mut hi: f64,
    body: i32,
    target_sign: usize,
    division: VargaDivision,
    conv: &VargaConventions,
    natal: &FullChartAnalysis,
) -> f64 {
    for _ in 0..64 {
        if hi - lo <= 0.005 {
            break;
        }
        let mid = 0.5 * (lo + hi);
        let inside = tropical_body(mid, body)
            .map(|(_, lon)| {
                compute_varga_position(
                    (lon - frame_offset_at(natal, mid)).rem_euclid(360.0),
                    division,
                    conv,
                )
                .0 == target_sign
            })
            .unwrap_or(false);
        if inside {
            hi = mid;
        } else {
            lo = mid;
        }
    }
    hi
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::analysis::compute_full_chart_analysis_with_sidereal;
    use laminar_one::bindings::SE_SIDM_LAHIRI;

    /// Golden chart: 2000-01-01 12:00 UT, New Delhi, whole-sign, Lahiri.
    fn golden_natal() -> FullChartAnalysis {
        compute_full_chart_analysis_with_sidereal(
            2451545.0,
            28.6139,
            77.2090,
            "W",
            Some(SE_SIDM_LAHIRI as i32),
            None,
            &[],
        )
        .expect("golden chart computes")
    }

    fn ephemeris_ready() -> bool {
        laminar_one::get_ephemeris_blob_info().loaded
    }

    #[test]
    fn overlay_maps_every_body_into_a_varga_house_from_the_lagna() {
        if !ephemeris_ready() {
            eprintln!("skip: no ephemeris blob mounted");
            return;
        }
        let natal = golden_natal();
        let conv = VargaConventions::default();
        let bodies = DEFAULT_VARGA_TRANSIT_BODIES;
        let report = compute_varga_transit_overlay(&VargaTransitOverlayRequest {
            natal: &natal,
            transit_jd_ut: 2460000.5,
            division: VargaDivision::D9,
            conventions: &conv,
            window: (2460000.5, 2460000.5),
            bodies: &bodies,
            ingress_bodies: &[],
        });

        assert_eq!(report.varga, "D9");
        assert_eq!(report.bodies.len(), bodies.len());
        let asc = report.varga_asc_sign_index;
        for p in &report.bodies {
            assert_eq!(
                p.varga_house,
                house_from_varga_lagna(p.varga_sign_index, asc),
                "{} house must count from the varga lagna",
                p.body_name
            );
            assert_eq!(p.conjunct_varga_lagna, p.varga_sign_index == asc);
            assert!((0.0..30.0).contains(&p.varga_deg_in_sign));
            assert!(p.varga_lagna_orb_deg >= 0.0 && p.varga_lagna_orb_deg <= 180.0);
            assert!(!p.varga_sign_lord.is_empty());
        }
        assert!(report.ingresses.is_empty(), "empty window scans nothing");
    }

    #[test]
    fn frame_offset_is_zero_tropical_and_matches_the_ayanamsa_sidereal() {
        if !ephemeris_ready() {
            eprintln!("skip: no ephemeris blob mounted");
            return;
        }
        let sid = golden_natal();
        let offset = chart_frame_offset_deg(&sid);
        assert!(
            (offset - sid.ayanamsa_deg).abs() < 1e-9,
            "sidereal offset {offset} must equal the chart ayanamsa {}",
            sid.ayanamsa_deg
        );
        assert!(
            offset > 20.0 && offset < 26.0,
            "Lahiri is ~24°, got {offset}"
        );

        let trop = compute_full_chart_analysis_with_sidereal(
            2451545.0,
            28.6139,
            77.2090,
            "W",
            None,
            None,
            &[],
        )
        .expect("tropical chart computes");
        assert_eq!(chart_frame_offset_deg(&trop), 0.0);

        // Sidereal frames pick up ayanamsa drift at transit dates: Lahiri
        // moves ~50.3"/yr, so 2000 -> 2024 is ~0.34°. Tropical frames stay
        // at exactly zero.
        let at_2024 = frame_offset_at(&sid, 2460444.5);
        let drift = at_2024 - offset;
        assert!(
            drift > 0.30 && drift < 0.40,
            "Lahiri drift 2000 -> 2024 should be ~0.34°, got {drift}"
        );
        assert_eq!(frame_offset_at(&trop, 2460444.5), 0.0);
    }

    #[test]
    fn jupiter_ingress_into_the_varga_lagna_is_bracketed_and_refined() {
        if !ephemeris_ready() {
            eprintln!("skip: no ephemeris blob mounted");
            return;
        }
        let natal = golden_natal();
        let conv = VargaConventions::default();
        let (asc_sign, _, _, _) = compute_varga_position(natal.asc, VargaDivision::D9, &conv);

        // Jupiter's D9 sign changes somewhere in this window; find the
        // change by daily sampling, then require the ingress finder to
        // return an instant inside the same bracket.
        let start = 2460300.0;
        let end = 2461400.0;
        let mut prev: Option<usize> = None;
        let mut bracket: Option<(f64, f64)> = None;
        let mut jd = start;
        while jd <= end && bracket.is_none() {
            let (_, lon) = tropical_body(jd, SE_JUPITER as i32).expect("Jupiter samples");
            let sign = compute_varga_position(
                (lon - frame_offset_at(&natal, jd)).rem_euclid(360.0),
                VargaDivision::D9,
                &conv,
            )
            .0;
            if let Some(p) = prev
                && p != asc_sign
                && sign == asc_sign
            {
                bracket = Some((jd - 3.0, jd));
            }
            prev = Some(sign);
            jd += 1.0;
        }
        let (b_lo, b_hi) = bracket.expect("Jupiter must enter the D9 lagna sign in the window");

        let events = find_varga_ingress_events(
            start,
            end,
            &[SE_JUPITER as i32],
            &[(VargaDivision::D9, asc_sign)],
            &conv,
            &natal,
        );
        let hit = events
            .iter()
            .find(|e| e.target_sign == asc_sign)
            .expect("ingress finder must see the entry the sampler saw");
        assert!(
            hit.jd_ut >= b_lo && hit.jd_ut <= b_hi,
            "ingress jd {} outside bracket [{b_lo}, {b_hi}]",
            hit.jd_ut
        );
        // The reported instant is inside the sign, a moment before it was not.
        let offset = frame_offset_at(&natal, hit.jd_ut);
        let (_, lon_hi) = tropical_body(hit.jd_ut, SE_JUPITER as i32).unwrap();
        let sign_hi = compute_varga_position(
            (lon_hi - offset).rem_euclid(360.0),
            VargaDivision::D9,
            &conv,
        )
        .0;
        assert_eq!(sign_hi, asc_sign, "the reported instant is inside the sign");
        let (_, lon_before) = tropical_body(hit.jd_ut - 0.05, SE_JUPITER as i32).unwrap();
        let sign_before = compute_varga_position(
            (lon_before - offset).rem_euclid(360.0),
            VargaDivision::D9,
            &conv,
        )
        .0;
        assert_ne!(
            sign_before, asc_sign,
            "0.05 days earlier Jupiter was not there yet"
        );

        // Cross-check against the ephemeris itself: the ingress is the
        // instant tropical Jupiter equals the sidereal D9 boundary
        // (3°20' Taurus = 33.3333° sidereal) plus the ayanamsa of that
        // instant. Independent sources put Jupiter's tropical ingress into
        // Gemini (60°) at 2024-05-25 23:15 UT (JPL DE440), and Jupiter
        // moves ~0.235°/day, so this event must land 2024-05-14..17.
        let expected_trop =
            30.0 + 100.0 / 30.0 + crate::dasha::lahiri_ayanamsa_deg_for_jd(hit.jd_ut);
        // 30 + 100/30 = 33.3333°: the first D9 boundary inside Taurus.
        assert!(
            (lon_hi - expected_trop).abs() < 0.02,
            "ingress should sit on the sidereal D9 boundary: tropical {lon_hi} vs expected {expected_trop}"
        );
        let date = &hit.utc;
        assert!(
            date.starts_with("2024-05-14")
                || date.starts_with("2024-05-15")
                || date.starts_with("2024-05-16")
                || date.starts_with("2024-05-17"),
            "ingress date {date} outside the ephemeris-verified May 14-17 2024 window"
        );
    }

    #[test]
    fn min_interval_matches_the_known_divisional_arcs() {
        let conv = VargaConventions::default();
        // The scan runs on a 0.05° grid, so a measured interval lands up to
        // one grid step under the true one — which only ever makes the
        // sampling step more conservative.
        // Navamsa: nine 3°20' arcs per sign.
        let d9 = min_varga_interval_deg(VargaDivision::D9, &conv);
        assert!((3.25..3.40).contains(&d9), "D9 arc {d9}");
        // Dashamsha: ten 3° arcs per sign.
        let d10 = min_varga_interval_deg(VargaDivision::D10, &conv);
        assert!((2.90..3.10).contains(&d10), "D10 arc {d10}");
        // D1 falls back to whole signs.
        let d1 = min_varga_interval_deg(VargaDivision::D1, &conv);
        assert!((29.80..30.10).contains(&d1), "D1 arc {d1}");
    }

    #[test]
    fn house_counting_wraps_the_circle() {
        assert_eq!(house_from_varga_lagna(0, 0), 1);
        assert_eq!(house_from_varga_lagna(6, 0), 7);
        assert_eq!(house_from_varga_lagna(9, 0), 10);
        assert_eq!(house_from_varga_lagna(0, 1), 12);
        // Pisces counted from a Gemini lagna is the 10th, not a wrap-around.
        assert_eq!(house_from_varga_lagna(11, 2), 10);
    }
}
