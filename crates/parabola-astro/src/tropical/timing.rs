//! Tropical Time Lords & Directions: Firdaria, Annual/Monthly/Daily Profections,
//! Distributions through Bounds (Aphesis), and Primary Directions (Spherical Trig with Polar Guard).

use std::os::raw::c_char;

use laminar_one::bindings::{SE_SUN, SEFLG_EQUATORIAL, SEFLG_SWIEPH, swe_calc_ut};
use laminar_one::geom::{brent_root_angle_offset, mod_360, signed_angle_diff_deg};
use serde::{Deserialize, Serialize};

use crate::analysis::FullChartAnalysis;
use crate::panchanga::CHALDEAN_ORDER;
use crate::tropical::dignity::{BoundsProfile, ClassicalPlanet, bounds_table, sign_domicile_lord};
use crate::zodiac::SIGN_NAMES;

#[derive(Clone, Copy)]
pub struct ProfectionSpec {
    pub ordinal: &'static str,
    pub greek_name: &'static str,
    pub angularity: &'static str,
    pub joy: Option<&'static str>,
    pub topics: &'static str,
}

pub const PROFECTION_HOUSES: [ProfectionSpec; 12] = [
    ProfectionSpec { ordinal: "1st", greek_name: "Helm / Horoskopos", angularity: "Angular (Pivot)", joy: Some("Mercury"), topics: "Identity, vitality, body, personal orientation, and life direction" },
    ProfectionSpec { ordinal: "2nd", greek_name: "Gate of Hades", angularity: "Succedent", joy: None, topics: "Livelihood, resources, portable possessions, and material support" },
    ProfectionSpec { ordinal: "3rd", greek_name: "Goddess (Thea)", angularity: "Cadent", joy: Some("Moon"), topics: "Siblings, neighbors, daily travel, study, and local environment" },
    ProfectionSpec { ordinal: "4th", greek_name: "Subterranean / Hypogeion", angularity: "Angular (Pivot)", joy: None, topics: "Home, ancestry, parents, real property, and private foundations" },
    ProfectionSpec { ordinal: "5th", greek_name: "Good Fortune (Agathe Tyche)", angularity: "Succedent", joy: Some("Venus"), topics: "Children, creative fertility, pleasure, friendships, and patronage" },
    ProfectionSpec { ordinal: "6th", greek_name: "Bad Fortune (Kake Tyche)", angularity: "Cadent", joy: Some("Mars"), topics: "Physical strain, service, illness, toil, and disciplined routines" },
    ProfectionSpec { ordinal: "7th", greek_name: "Setting / Dysis", angularity: "Angular (Pivot)", joy: None, topics: "Marriage, partnerships, open rivals, contracts, and significant others" },
    ProfectionSpec { ordinal: "8th", greek_name: "Idle Place (Epikataphora)", angularity: "Succedent", joy: None, topics: "Mortality, shared inheritance, partner's resources, and debt" },
    ProfectionSpec { ordinal: "9th", greek_name: "God (Theos)", angularity: "Cadent", joy: Some("Sun"), topics: "Philosophy, long voyages, sacred learning, dreams, and law" },
    ProfectionSpec { ordinal: "10th", greek_name: "Midheaven / Mesouranema", angularity: "Angular (Pivot)", joy: None, topics: "Vocation, public reputation, leadership, honors, and craft" },
    ProfectionSpec { ordinal: "11th", greek_name: "Good Spirit (Agathos Daimon)", angularity: "Succedent", joy: Some("Jupiter"), topics: "Alliances, benefactors, hopes, guilds, and civic fruitfulness" },
    ProfectionSpec { ordinal: "12th", greek_name: "Bad Spirit (Kakos Daimon)", angularity: "Cadent", joy: Some("Saturn"), topics: "Solitude, exile, hidden strains, reflection, and quiet service" },
];

pub const DIURNAL_FIRDARIA: [(&str, u32); 9] = [
    ("Sun", 10), ("Venus", 8), ("Mercury", 13), ("Moon", 9),
    ("Saturn", 11), ("Jupiter", 12), ("Mars", 7), ("North Node", 3), ("South Node", 2),
];

pub const NOCTURNAL_FIRDARIA: [(&str, u32); 9] = [
    ("Moon", 9), ("Saturn", 11), ("Jupiter", 12), ("Mars", 7),
    ("Sun", 10), ("Venus", 8), ("Mercury", 13), ("North Node", 3), ("South Node", 2),
];

pub const BONATTI_NOCTURNAL_FIRDARIA: [(&str, u32); 9] = [
    ("Moon", 9), ("Saturn", 11), ("Jupiter", 12), ("Mars", 7),
    ("North Node", 3), ("South Node", 2), ("Sun", 10), ("Venus", 8), ("Mercury", 13),
];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FirdariaSystem {
    #[default]
    AbuMashar,
    Bonatti,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FirdariaYear {
    pub major: &'static str,
    pub cycle: u32,
    pub is_major_start: bool,
    pub has_sub_handoff: bool,
    pub short_label: String,
    pub detail_label: String,
}

pub fn compute_firdaria_for_year(age: u32, schedule: &[(&'static str, u32)]) -> FirdariaYear {
    let cycle = (age / 75) + 1;
    let pos = age % 75;
    let mut cursor = 0u32;
    let (mut major, mut major_len, mut rel) = (schedule[0].0, schedule[0].1, 0u32);
    for &(lord, len) in schedule {
        if pos < cursor + len {
            major = lord;
            major_len = len;
            rel = pos - cursor;
            break;
        }
        cursor += len;
    }
    let is_major_start = rel == 0 && age > 0;
    if matches!(major, "North Node" | "South Node") {
        return FirdariaYear {
            major,
            cycle,
            is_major_start,
            has_sub_handoff: false,
            short_label: major.to_string(),
            detail_label: format!("{major} (Nodal yr {}/{major_len} — no sub-lords)", rel + 1),
        };
    }
    let major_idx = CHALDEAN_ORDER.iter().position(|&p| p == major).unwrap_or(0);
    let (y0, y1) = (rel * 7, (rel + 1) * 7);
    let mut subs = Vec::new();
    for k in 0..7u32 {
        let (s0, s1) = (k * major_len, (k + 1) * major_len);
        if s1 > y0 && s0 < y1 {
            subs.push((CHALDEAN_ORDER[(major_idx + k as usize) % 7], s0));
        }
    }
    let has_sub_handoff = subs.len() >= 2;
    let (short_label, detail_label) = match subs.as_slice() {
        [(s1, _)] => (format!("{major}–{s1}"), format!("{major}–{s1} (yr {}/{major_len}, full year)", rel + 1)),
        [(s1, _), (s2, b7)] => {
            let mo = (((b7 - y0) as f64 / 7.0) * 12.0).round().clamp(1.0, 11.0) as u32;
            (format!("{major}–{s1} -> {major}–{s2}"), format!("{major}–{s1} -> {major}–{s2} (handoff ~mo {mo})"))
        }
        _ => (major.to_string(), major.to_string()),
    };
    FirdariaYear { major, cycle, is_major_start, has_sub_handoff, short_label, detail_label }
}

/// Resolves exact Firdaria sub-lord active at continuous age `elapsed_yrs` (resolving fractional sub-period boundaries).
pub fn compute_firdaria_at_elapsed(elapsed_yrs: f64, schedule: &[(&'static str, u32)]) -> FirdariaYear {
    let e = elapsed_yrs.max(0.0);
    let age = e.floor() as u32;
    let cycle = (age / 75) + 1;
    let pos_f = e % 75.0;
    let mut cursor = 0.0f64;
    let (mut major, mut major_len, mut rel_f) = (schedule[0].0, schedule[0].1, 0.0f64);
    for &(lord, len) in schedule {
        if pos_f < cursor + (len as f64) {
            major = lord;
            major_len = len;
            rel_f = pos_f - cursor;
            break;
        }
        cursor += len as f64;
    }
    let is_major_start = rel_f < 1.0 && age > 0;
    if matches!(major, "North Node" | "South Node") {
        let rel_i = rel_f.floor() as u32;
        return FirdariaYear {
            major,
            cycle,
            is_major_start,
            has_sub_handoff: false,
            short_label: major.to_string(),
            detail_label: format!("{major} (Nodal yr {}/{major_len} — no sub-lords)", rel_i + 1),
        };
    }
    let major_idx = CHALDEAN_ORDER.iter().position(|&p| p == major).unwrap_or(0);
    let sub_len = (major_len as f64) / 7.0;
    let sub_k = ((rel_f / sub_len).floor() as usize).min(6);
    let active_sub = CHALDEAN_ORDER[(major_idx + sub_k) % 7];
    let fy_year = compute_firdaria_for_year(age, schedule);
    FirdariaYear {
        major,
        cycle,
        is_major_start,
        has_sub_handoff: fy_year.has_sub_handoff,
        short_label: format!("{major}–{active_sub}"),
        detail_label: format!("{major}–{active_sub} (yr {:.2}/{major_len})", rel_f),
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProfectionSummary {
    pub age_years: u32,
    pub annual_house: u8,
    pub annual_sign: String,
    pub lord_of_year: ClassicalPlanet,
    pub monthly_house: u8,
    pub monthly_sign: String,
    pub monthly_lord: ClassicalPlanet,
    pub firdaria_major: String,
    pub firdaria_detail: String,
}

pub fn compute_profections_summary(
    analysis: &FullChartAnalysis,
    target_jd: f64,
    firdaria_system: FirdariaSystem,
) -> ProfectionSummary {
    let elapsed_yrs = ((target_jd - analysis.jd_ut) / 365.242199).max(0.0);
    let age = elapsed_yrs.floor() as u32;
    let month_off = ((elapsed_yrs.fract() * 12.0).floor() as u32).min(11);
    let asc_s = ((mod_360(analysis.asc) / 30.0).floor() as usize) % 12;
    let ann_h = ((age % 12) + 1) as u8;
    let ann_s = (asc_s + age as usize) % 12;
    let mon_h = (((age + month_off) % 12) + 1) as u8;
    let mon_s = (asc_s + (age + month_off) as usize) % 12;
    let sched = match (analysis.is_day_chart, firdaria_system) {
        (true, _) => &DIURNAL_FIRDARIA,
        (false, FirdariaSystem::AbuMashar) => &NOCTURNAL_FIRDARIA,
        (false, FirdariaSystem::Bonatti) => &BONATTI_NOCTURNAL_FIRDARIA,
    };
    let fy = compute_firdaria_at_elapsed(elapsed_yrs, sched);
    ProfectionSummary {
        age_years: age,
        annual_house: ann_h,
        annual_sign: SIGN_NAMES[ann_s].into(),
        lord_of_year: sign_domicile_lord(ann_s),
        monthly_house: mon_h,
        monthly_sign: SIGN_NAMES[mon_s].into(),
        monthly_lord: sign_domicile_lord(mon_s),
        firdaria_major: fy.major.into(),
        firdaria_detail: fy.detail_label,
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DirectionKey {
    PtolemyOneDeg,
    #[default]
    Naibod,
    TrueSolarArcRa,
    ConverseNaibod,
}

impl DirectionKey {
    pub const fn deg_per_year(self) -> f64 {
        match self {
            Self::PtolemyOneDeg => 1.0,
            Self::Naibod | Self::ConverseNaibod | Self::TrueSolarArcRa => 0.98564733,
        }
    }
}

fn solar_ra_deg(jd_ut: f64) -> Option<f64> {
    let mut xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let rc = unsafe {
        swe_calc_ut(
            jd_ut,
            SE_SUN as i32,
            (SEFLG_SWIEPH | SEFLG_EQUATORIAL) as i32,
            xx.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    if rc < 0 || !xx[0].is_finite() {
        None
    } else {
        Some(mod_360(xx[0]))
    }
}

/// Converts directed arc (in degrees) to age in years under `key`.
/// For `TrueSolarArcRa`, solves `RA_Sun(birth_jd + t) - RA_Sun(birth_jd) = arc_deg` via Brent's method.
fn arc_to_age_years(birth_jd_ut: f64, arc_deg: f64, key: DirectionKey) -> f64 {
    if arc_deg <= 0.0 {
        return 0.0;
    }
    if key != DirectionKey::TrueSolarArcRa {
        return arc_deg / key.deg_per_year();
    }
    let Some(ra0) = solar_ra_deg(birth_jd_ut) else {
        return arc_deg / 0.98564733;
    };
    let step = 8.0;
    let max_t = (arc_deg * 1.25).clamp(15.0, 220.0);
    let mut t = 0.0;
    let mut prev_err = signed_angle_diff_deg(arc_deg, 0.0);
    while t < max_t {
        let t_next = t + step;
        let Some(ra_n) = solar_ra_deg(birth_jd_ut + t_next) else {
            break;
        };
        let cur_err = signed_angle_diff_deg(arc_deg, mod_360(ra_n - ra0));
        if prev_err.abs() < 90.0 && cur_err.abs() < 90.0 && prev_err <= 0.0 && cur_err >= 0.0 {
            if let Some(root) = brent_root_angle_offset(t, 0.0, step, 1e-6, 24, |dt| {
                let ra = solar_ra_deg(birth_jd_ut + dt).unwrap_or(ra0 + dt * 0.98564733);
                signed_angle_diff_deg(arc_deg, mod_360(ra - ra0))
            }) {
                return root.max(0.0);
            }
        }
        t = t_next;
        prev_err = cur_err;
    }
    arc_deg / 0.98564733
}

/// Spherical trig: tropical ecliptic `λ` (at `β=0`) -> `(ra_deg, dec_deg)` & oblique ascension `OA = α - arcsin(tan φ tan δ)`.
fn oblique_ascension(lon_deg: f64, eps_deg: f64, lat_deg: f64) -> Result<(f64, f64, f64), String> {
    let l = mod_360(lon_deg).to_radians();
    let e = eps_deg.to_radians();
    let ra = (l.sin() * e.cos()).atan2(l.cos()).to_degrees().rem_euclid(360.0);
    let dec_sin = e.sin() * l.sin();
    let dec = dec_sin.asin().to_degrees();
    let x = lat_deg.to_radians().tan() * dec.to_radians().tan();
    if x.abs() > 1.0 {
        return Err(format!("Polar horizon limit exceeded (|tan φ tan δ| = {:.4} > 1.0)", x.abs()));
    }
    let ad = x.asin().to_degrees();
    Ok((mod_360(ra - ad), ra, dec))
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BoundStep {
    pub sign: String,
    pub bound_lord: ClassicalPlanet,
    pub start_age: f64,
    pub end_age: f64,
    pub lon_range: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DistributionsReport {
    pub polar_regime: bool,
    pub status_note: Option<String>,
    pub steps: Vec<BoundStep>,
}

pub fn compute_distributions_through_bounds(
    analysis: &FullChartAnalysis,
    bounds_profile: BoundsProfile,
    key: DirectionKey,
    span_years: f64,
) -> DistributionsReport {
    let asc0 = mod_360(analysis.asc);
    let to_trop = |lon: f64| mod_360(lon + analysis.ayanamsa_deg);
    let oa0 = match oblique_ascension(to_trop(asc0), analysis.true_obliquity_deg, analysis.lat) {
        Ok((oa, _, _)) => oa,
        Err(reason) => return DistributionsReport { polar_regime: true, status_note: Some(reason), steps: Vec::new() },
    };

    let tbl = bounds_table(bounds_profile);
    let is_converse = key == DirectionKey::ConverseNaibod;
    let mut cur_lon = asc0;
    let mut cum_arc = 0.0;
    let mut age = 0.0;
    let mut steps = Vec::new();
    let mut guard_iters = 0usize;
    while age < span_years && guard_iters < 240 {
        guard_iters += 1;
        let s = ((cur_lon / 30.0).floor() as usize) % 12;
        let d = cur_lon % 30.0;
        let oa_cur = oblique_ascension(to_trop(cur_lon), analysis.true_obliquity_deg, analysis.lat)
            .map(|x| x.0)
            .unwrap_or(oa0);
        if is_converse {
            // Find bound containing `cur_lon` (stepping backward from `d` toward bound start `start_d`)
            let row = &tbl[s];
            let mut prev_end = 0u8;
            let mut active = (row[0].0, 0u8, d);
            for &(lord, end_d) in row {
                if d <= end_d as f64 + 1e-9 && d > prev_end as f64 {
                    active = (lord, prev_end, end_d as f64);
                    break;
                }
                prev_end = end_d;
            }
            let prev_lon = (s as f64) * 30.0 + (active.1 as f64);
            let oa_prev = match oblique_ascension(to_trop(prev_lon), analysis.true_obliquity_deg, analysis.lat) {
                Ok((oa, _, _)) => oa,
                Err(r) => return DistributionsReport { polar_regime: true, status_note: Some(r), steps },
            };
            let arc_oa = (oa_cur - oa_prev).rem_euclid(360.0).max(0.01);
            cum_arc += arc_oa;
            let end_age = arc_to_age_years(analysis.jd_ut, cum_arc, key);
            steps.push(BoundStep {
                sign: SIGN_NAMES[s].into(),
                bound_lord: active.0,
                start_age: age,
                end_age,
                lon_range: format!("{}°–{d:.1}° {}", active.1, SIGN_NAMES[s]),
            });
            age = end_age;
            cur_lon = mod_360(prev_lon - 1e-6);
        } else {
            let &(lord, end_d) = tbl[s].iter().find(|&&(_, e)| d < e as f64).unwrap_or(&tbl[s][4]);
            let next_lon = (s as f64) * 30.0 + (end_d as f64);
            let oa1 = match oblique_ascension(to_trop(next_lon), analysis.true_obliquity_deg, analysis.lat) {
                Ok((oa, _, _)) => oa,
                Err(r) => return DistributionsReport { polar_regime: true, status_note: Some(r), steps },
            };
            let arc_oa = (oa1 - oa_cur).rem_euclid(360.0).max(0.01);
            cum_arc += arc_oa;
            let end_age = arc_to_age_years(analysis.jd_ut, cum_arc, key);
            steps.push(BoundStep {
                sign: SIGN_NAMES[s].into(),
                bound_lord: lord,
                start_age: age,
                end_age,
                lon_range: format!("{d:.1}°–{end_d}° {}", SIGN_NAMES[s]),
            });
            age = end_age;
            cur_lon = mod_360(next_lon + 1e-6);
        }
    }
    DistributionsReport { polar_regime: false, status_note: None, steps }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PrimaryDirectionHit {
    pub significator: String,
    pub promissor: String,
    pub aspect: String,
    pub arc_deg: f64,
    pub age_years: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PrimaryDirectionsReport {
    pub key: DirectionKey,
    pub polar_regime: bool,
    pub status_note: Option<String>,
    pub hits: Vec<PrimaryDirectionHit>,
}

pub fn compute_primary_directions(
    analysis: &FullChartAnalysis,
    key: DirectionKey,
    max_age_years: f64,
) -> PrimaryDirectionsReport {
    let is_converse = key == DirectionKey::ConverseNaibod;
    // Frame-invariant equatorial MC & ASC OA (ARMC & ARMC + 90°)
    let mc_ra = mod_360(analysis.armc);
    let asc_oa = mod_360(analysis.armc + 90.0);
    let tan_lat = analysis.lat.to_radians().tan();
    let max_arc = max_age_years * if key == DirectionKey::TrueSolarArcRa { 1.15 } else { key.deg_per_year() };
    let mut circumpolar_bodies = Vec::new();
    let mut hits = Vec::new();

    for p in &analysis.planets {
        let p_ra = mod_360(p.ra);
        // 1. MC Bodily Direction (using true p.ra; immune to circumpolar horizon failure)
        let arc_mc = if is_converse {
            mod_360(mc_ra - p_ra)
        } else {
            mod_360(p_ra - mc_ra)
        };
        if arc_mc <= max_arc && arc_mc > 0.05 {
            let age_years = arc_to_age_years(analysis.jd_ut, arc_mc, key);
            if age_years <= max_age_years {
                hits.push(PrimaryDirectionHit {
                    significator: "MC".into(),
                    promissor: p.name.clone(),
                    aspect: "Bodily Conj".into(),
                    arc_deg: arc_mc,
                    age_years,
                });
            }
        }

        // 2. Ascendant Bodily Direction using true equatorial (p.ra, p.dec)
        let x = tan_lat * p.dec.to_radians().tan();
        if x.abs() <= 1.0 {
            let p_oa = mod_360(p_ra - x.asin().to_degrees());
            let arc_asc = if is_converse {
                mod_360(asc_oa - p_oa)
            } else {
                mod_360(p_oa - asc_oa)
            };
            if arc_asc <= max_arc && arc_asc > 0.05 {
                let age_years = arc_to_age_years(analysis.jd_ut, arc_asc, key);
                if age_years <= max_age_years {
                    hits.push(PrimaryDirectionHit {
                        significator: "Ascendant".into(),
                        promissor: p.name.clone(),
                        aspect: "Bodily Conj".into(),
                        arc_deg: arc_asc,
                        age_years,
                    });
                }
            }
        } else {
            circumpolar_bodies.push(p.name.clone());
        }
    }
    hits.sort_by(|a, b| a.age_years.partial_cmp(&b.age_years).unwrap_or(std::cmp::Ordering::Equal));
    let status_note = if circumpolar_bodies.is_empty() {
        None
    } else {
        Some(format!(
            "Circumpolar ASC horizon omitted for: {} (MC directions preserved)",
            circumpolar_bodies.join(", ")
        ))
    };
    PrimaryDirectionsReport {
        key,
        polar_regime: !circumpolar_bodies.is_empty(),
        status_note,
        hits,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn batch_c_timing_epikataphora_solar_arc_ra_converse_and_circumpolar_mc() {
        assert!(PROFECTION_HOUSES[7].greek_name.contains("Epikataphora"));

        let j2k_win = 2451545.0; // Jan 1 2000 (perihelion, Sun RA speed ~1.10 deg/d)
        let age_win = arc_to_age_years(j2k_win, 10.0, DirectionKey::TrueSolarArcRa);
        let age_naibod = arc_to_age_years(j2k_win, 10.0, DirectionKey::Naibod);
        assert!(
            (age_win - age_naibod).abs() > 0.5,
            "TrueSolarArcRa at winter solstice ({age_win}) should differ noticeably from Naibod ({age_naibod})"
        );

        let natal = crate::analysis::compute_full_chart_analysis(
            j2k_win, 51.5074, -0.1278, "P", None, &[],
        )
        .unwrap();
        let conv = compute_distributions_through_bounds(&natal, BoundsProfile::Egyptian, DirectionKey::ConverseNaibod, 30.0);
        assert!(!conv.steps.is_empty());
        let dir = compute_distributions_through_bounds(&natal, BoundsProfile::Egyptian, DirectionKey::Naibod, 30.0);
        // Converse direction moves into earlier zodiac signs / bounds than Direct direction
        assert_ne!(conv.steps.get(1).map(|s| (&s.sign, s.bound_lord)), dir.steps.get(1).map(|s| (&s.sign, s.bound_lord)));

        // Fractional Firdaria sub-lord resolves mid-period transitions
        let sub_a = compute_firdaria_at_elapsed(0.1, &DIURNAL_FIRDARIA);
        let sub_b = compute_firdaria_at_elapsed(3.5, &DIURNAL_FIRDARIA);
        assert_ne!(sub_a.short_label, sub_b.short_label);

        // High latitude circumpolar chart still emits MC primary directions cleanly
        let polar = crate::analysis::compute_full_chart_analysis(
            j2k_win, 75.0, 15.0, "O", None, &[],
        )
        .unwrap();
        let pd = compute_primary_directions(&polar, DirectionKey::Naibod, 100.0);
        assert!(pd.hits.iter().any(|h| h.significator == "MC"));
    }
}
