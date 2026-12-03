//! Parashari Shodashavarga (D1–D60) & Research Vargas (D81, D108, D150 Nadiamsa),
//! Pushkara Navamsa / Bhaga, D60 Deities, and Birth-Time Sensitivity (`±Δt`) sweeps.

use laminar_one::bindings::{SEFLG_SWIEPH, swe_houses_ex2};
use laminar_one::geom::{
    AngleDeg, CIRCLE_TICKS, CircleTicks, TICKS_PER_SIGN, mod_360, varga_d108_d9_of_d12,
    varga_d108_d12_of_d9, varga_longitude,
};
use serde::{Deserialize, Serialize};
use std::sync::LazyLock;

use crate::analysis::FullChartAnalysis;
pub use crate::chart_model::{
    D2Convention, D3Convention, D24Convention, D30Convention, D60Convention, D108Convention,
    D150Convention, VargaAnalysisMeta, VargaConventions, VargaDivision, normalize_varga_code,
};
use crate::zodiac::{SIGN_ABBR_TITLE, SIGN_NAMES};

pub const D60_DEITIES: [(&str, bool); 60] = [
    ("Ghora", false), ("Rakshasa", false), ("Deva", true), ("Kubera", true), ("Yaksha", true),
    ("Kinnara", true), ("Bhrashta", false), ("Kulaghna", false), ("Garala", false), ("Vahni", false),
    ("Maya", false), ("Purishaka", false), ("Apampati", true), ("Marutwan", true), ("Kaala", false),
    ("Sarpa", false), ("Amrita", true), ("Indu", true), ("Mridu", true), ("Komala", true),
    ("Heramba", true), ("Brahma", true), ("Vishnu", true), ("Maheshwara", true), ("Deva", true),
    ("Ardra", true), ("Kalinasha", true), ("Kshiteesha", true), ("Kamalakara", true), ("Gulika", false),
    ("Mrityu", false), ("Kaala", false), ("Davagni", false), ("Ghora", false), ("Yama", false),
    ("Kantaka", false), ("Suddha", true), ("Amrita", true), ("Purnachandra", true), ("Vishadagdha", false),
    ("Kulanasha", false), ("Vamshakshaya", false), ("Utpata", false), ("Kalarupa", false), ("Saumya", true),
    ("Komala", true), ("Sheetala", true), ("Karaladamshtra", false), ("Chandramukhi", true), ("Praveena", true),
    ("Kalapavaka", false), ("Dandayudha", false), ("Nirmala", true), ("Saumya", true), ("Krura", false),
    ("Atisheetala", true), ("Amrita", true), ("Payodhi", true), ("Bhramana", false), ("Chandrarekha", true),
];

const SHODASHAVARGA_DIVISORS: [u32; 16] = [1, 2, 3, 4, 7, 9, 10, 12, 16, 20, 24, 27, 30, 40, 45, 60];

fn gcd_u32(mut a: u32, mut b: u32) -> u32 {
    while b != 0 { let t = a % b; a = b; b = t; }
    a
}

static UNEQUAL_150_BOUNDARIES: LazyLock<Vec<(u32, u32)>> = LazyLock::new(|| {
    let mut pts: Vec<(u32, u32)> = vec![(0, 1)];
    for &d in &SHODASHAVARGA_DIVISORS {
        for num in 1..d {
            let g = gcd_u32(num, d);
            pts.push((num / g, d / g));
        }
    }
    pts.push((1, 1));
    pts.sort_by(|&(a, b), &(c, d)| (a * d).cmp(&(c * b)));
    pts.dedup_by(|(a, b), (c, d)| *a * *d == *c * *b);
    pts
});

/// Returns `(target_sign_0..11, varga_longitude, part_index_0based, d60_deity_opt)`.
pub fn compute_varga_position(
    lon_deg: f64,
    varga: VargaDivision,
    conv: &VargaConventions,
) -> (usize, AngleDeg, u16, Option<(&'static str, bool)>) {
    let norm = AngleDeg::new(lon_deg);
    let s = norm.sign_index() as usize;
    let odd = s.is_multiple_of(2);
    let ticks_in_sign = norm.ticks.0 % TICKS_PER_SIGN;

    let d60_deity = if varga == VargaDivision::D60 {
        let p = ((ticks_in_sign / (TICKS_PER_SIGN / 60)).min(59)) as usize;
        let idx = if odd { p } else { 59 - p };
        Some(D60_DEITIES[idx])
    } else {
        None
    };

    let (target_sign, out_angle, part) = match varga {
        VargaDivision::D2 => {
            let p = if ticks_in_sign < TICKS_PER_SIGN / 2 { 0 } else { 1 };
            let target = match conv.d2 {
                D2Convention::Parashara => return_with_angle(varga_longitude(norm.deg, 2), p as u16),
                D2Convention::Parivrittidvaya => ((2 * s + p) % 12, None, p as u16),
                D2Convention::Kashinatha => {
                    const KASH: [[usize; 2]; 12] = [
                        [7, 0], [1, 6], [5, 2], [3, 4], [4, 3], [2, 5],
                        [6, 1], [0, 7], [11, 8], [9, 10], [10, 9], [8, 11],
                    ];
                    (KASH[s][p], None, p as u16)
                }
                D2Convention::Somanatha => {
                    let t = if odd { (2 * (s / 2) + p) % 12 } else { (11 + 12 - (2 * (s / 2) + p) % 12) % 12 };
                    (t, None, p as u16)
                }
                D2Convention::Jagannatha => {
                    let t = if odd { (s + if p == 0 { 0 } else { 10 }) % 12 } else { (s + if p == 0 { 10 } else { 0 }) % 12 };
                    (t, None, p as u16)
                }
            };
            if let Some(a) = target.1 {
                (target.0, a, target.2)
            } else {
                let rem = (ticks_in_sign % (TICKS_PER_SIGN / 2)) * 2;
                let a = AngleDeg::from_ticks(CircleTicks(((target.0 as u64) * TICKS_PER_SIGN + rem) % CIRCLE_TICKS));
                (target.0, a, target.2)
            }
        }
        VargaDivision::D3 => {
            let p = (ticks_in_sign / (TICKS_PER_SIGN / 3)).min(2) as usize;
            let target = match conv.d3 {
                D3Convention::Parashara => return (varga_longitude(norm.deg, 3).sign_index() as usize, varga_longitude(norm.deg, 3), p as u16, None),
                D3Convention::Jagannatha => ([0, 9, 6, 3][s % 4] + 4 * p) % 12,
                D3Convention::Somanatha => {
                    if odd { (3 * (s / 2) + p) % 12 } else { (11 + 12 - (3 * (s / 2) + p) % 12) % 12 }
                }
                D3Convention::Parivrittitraya => (3 * s + p) % 12,
            };
            let rem = (ticks_in_sign % (TICKS_PER_SIGN / 3)) * 3;
            let a = AngleDeg::from_ticks(CircleTicks(((target as u64) * TICKS_PER_SIGN + rem) % CIRCLE_TICKS));
            (target, a, p as u16)
        }
        VargaDivision::D24 if conv.d24 == D24Convention::ParasharaReverseEven && !odd => {
            let cell = TICKS_PER_SIGN / 24;
            let p = (ticks_in_sign / cell).min(23) as usize;
            let rem = (ticks_in_sign % cell) * 24;
            let target = (3 + 24 - p) % 12;
            let a = AngleDeg::from_ticks(CircleTicks(((target as u64) * TICKS_PER_SIGN + rem) % CIRCLE_TICKS));
            (target, a, p as u16)
        }
        VargaDivision::D30 if conv.d30 == D30Convention::ParivrittiEqual => {
            let cell = TICKS_PER_SIGN / 30;
            let p = (ticks_in_sign / cell).min(29) as usize;
            let rem = (ticks_in_sign % cell) * 30;
            let target = (30 * s + p) % 12;
            let a = AngleDeg::from_ticks(CircleTicks(((target as u64) * TICKS_PER_SIGN + rem) % CIRCLE_TICKS));
            (target, a, p as u16)
        }
        VargaDivision::D60 if conv.d60 == D60Convention::FromAriesCyclic => {
            let cell = TICKS_PER_SIGN / 60;
            let p = (ticks_in_sign / cell).min(59) as usize;
            let rem = (ticks_in_sign % cell) * 60;
            let target = p % 12;
            let a = AngleDeg::from_ticks(CircleTicks(((target as u64) * TICKS_PER_SIGN + rem) % CIRCLE_TICKS));
            (target, a, p as u16)
        }
        VargaDivision::D108 => {
            let cell = TICKS_PER_SIGN / 108;
            let p = (ticks_in_sign / cell).min(107) as u16;
            let a = match conv.d108 {
                D108Convention::D9OfD12 => varga_d108_d9_of_d12(norm.deg),
                D108Convention::D12OfD9 => varga_d108_d12_of_d9(norm.deg),
                D108Convention::CyclicAries => {
                    let target = (p as usize) % 12;
                    let rem = (ticks_in_sign % cell) * 108;
                    AngleDeg::from_ticks(CircleTicks(((target as u64) * TICKS_PER_SIGN + rem) % CIRCLE_TICKS))
                }
            };
            (a.sign_index() as usize, a, p)
        }
        VargaDivision::D150 if conv.d150 == D150Convention::UnequalShodashavarga150 => {
            let f = ticks_in_sign as f64 / TICKS_PER_SIGN as f64;
            let bounds = &*UNEQUAL_150_BOUNDARIES;
            let mut idx = bounds.len().saturating_sub(2);
            for (k, &(a, b)) in bounds.iter().enumerate().take(bounds.len() - 1) {
                let (c, d) = bounds[k + 1];
                if f >= (a as f64 / b as f64) - 1e-13 && f < (c as f64 / d as f64) {
                    idx = k;
                    break;
                }
            }
            let (a0, b0) = bounds[idx];
            let (a1, b1) = bounds[idx + 1];
            // Classical Chandra Kala Nadi / Nadiamsa sign mapping over 150 intervals:
            // Movable (idx % 12), Fixed ((149 - idx) % 12), Dual (((idx + 75) % 150) % 12)
            let target = match s % 3 {
                0 => idx % 12,
                1 => (149 - idx) % 12,
                _ => ((idx + 75) % 150) % 12,
            };
            let frac = ((f - (a0 as f64 / b0 as f64)) / ((a1 as f64 / b1 as f64) - (a0 as f64 / b0 as f64))).clamp(0.0, 0.999999);
            let out_a = AngleDeg::new((target as f64) * 30.0 + frac * 30.0);
            (target, out_a, idx as u16)
        }
        other => {
            let a = varga_longitude(norm.deg, other.divisor());
            let cell = TICKS_PER_SIGN / (other.divisor() as u64).max(1);
            let p = if cell > 0 { (ticks_in_sign / cell).min((other.divisor() - 1) as u64) as u16 } else { 0 };
            (a.sign_index() as usize, a, p)
        }
    };
    (target_sign, out_angle, part, d60_deity)
}

#[inline]
fn return_with_angle(a: AngleDeg, part: u16) -> (usize, Option<AngleDeg>, u16) {
    (a.sign_index() as usize, Some(a), part)
}

pub fn is_vargottama(lon_deg: f64) -> bool {
    let norm = AngleDeg::new(lon_deg);
    let d1 = norm.sign_index() as usize;
    let d9 = varga_longitude(norm.deg, 9).sign_index() as usize;
    d1 == d9
}

pub fn is_pushkara_navamsa(lon_deg: f64) -> bool {
    let norm = AngleDeg::new(lon_deg);
    let s = norm.sign_index() as usize;
    let pada = ((norm.ticks.0 % TICKS_PER_SIGN) / (TICKS_PER_SIGN / 9)) as usize + 1;
    match s % 4 {
        0 => matches!(pada, 7 | 9), // Fire: Ari, Leo, Sag
        1 => matches!(pada, 3 | 5), // Earth: Tau, Vir, Cap
        2 => matches!(pada, 6 | 8), // Air: Gem, Lib, Aqu
        _ => matches!(pada, 1 | 3), // Water: Can, Sco, Pis
    }
}

pub fn pushkara_bhaga_deg(sign_idx: usize) -> f64 {
    const DEGS: [f64; 12] = [21.0, 14.0, 18.0, 8.0, 19.0, 9.0, 24.0, 11.0, 23.0, 14.0, 19.0, 9.0];
    DEGS[sign_idx % 12]
}

pub fn is_pushkara_bhaga(lon_deg: f64, orb_deg: f64) -> bool {
    let norm = AngleDeg::new(lon_deg);
    let target = pushkara_bhaga_deg(norm.sign_index() as usize);
    (norm.deg_in_sign() - target).abs() <= orb_deg
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VargaBodyPlacement {
    pub id: i32,
    pub name: String,
    pub sign_index: usize,
    pub sign_name: String,
    pub sign_abbr: String,
    pub deg_in_sign: f64,
    pub house_whole_sign: usize,
    pub part_index: u16,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub d60_deity: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub d60_is_benefic: Option<bool>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VargaChartReport {
    pub varga: VargaDivision,
    pub title: String,
    #[serde(default)]
    pub english_name: String,
    #[serde(default)]
    pub domain: String,
    pub asc_sign_index: usize,
    pub asc_sign_name: String,
    pub asc_deg_in_sign: f64,
    pub bodies: Vec<VargaBodyPlacement>,
}

/// Projects any `FullChartAnalysis` (natal, wound, transit, or synastry) into a
/// first-class graphical `FullChartAnalysis` for any `VargaDivision` (`D1..=D150`).
pub fn project_analysis_to_varga(
    base: &FullChartAnalysis,
    division: VargaDivision,
    conv: &VargaConventions,
    opts: Option<&crate::chart_settings::DefaultChartSettings>,
) -> FullChartAnalysis {
    let meta = VargaAnalysisMeta {
        code: division.code().to_string(),
        divisor: division.divisor(),
        sanskrit_name: division.sanskrit_name().to_string(),
        english_name: division.english_name().to_string(),
        domain: division.traditional_domain().to_string(),
        conventions: conv.clone(),
        base_asc_lon: base.asc,
    };

    if division == VargaDivision::D1 {
        let mut out = base.clone();
        out.varga_division = Some("D1".to_string());
        out.varga_meta = Some(meta);
        return out;
    }

    let (asc_s, asc_a, _, _) = compute_varga_position(base.asc, division, conv);
    let asc = asc_a.deg;
    let dsc = mod_360(asc + 180.0);
    let (_, mc_a, _, _) = compute_varga_position(base.mc, division, conv);
    let mc = mc_a.deg;
    let ic = mod_360(mc + 180.0);

    let mut cusps = vec![0.0f64; 13];
    for h in 1..=12usize {
        cusps[h] = mod_360((asc_s as f64) * 30.0 + ((h - 1) as f64) * 30.0);
    }

    let dignity_trad = opts
        .map(|o| o.dignity_tradition.as_str())
        .unwrap_or("traditional");

    let planets: Vec<crate::analysis::AnalyzedPlanet> = base
        .planets
        .iter()
        .map(|p| {
            let (v_sign, v_angle, part_idx, d60_deity) =
                compute_varga_position(p.lon, division, conv);
            let zp = crate::zodiac::ZodiacPosition::from_lon(v_angle.deg);
            let house = (((v_sign as i32) - (asc_s as i32)).rem_euclid(12) + 1) as u8;
            crate::analysis::AnalyzedPlanet {
                id: p.id,
                name: p.name.clone(),
                lon: v_angle.deg,
                lat: p.lat,
                dist: p.dist,
                speed_lon: p.speed_lon,
                ra: p.ra,
                dec: p.dec,
                is_retrograde: p.is_retrograde,
                is_out_of_bounds: p.is_out_of_bounds,
                sign_index: v_sign as u8,
                sign_name: format!("{:?}", zp.sign),
                deg: zp.degrees,
                min: zp.minutes,
                sec: zp.seconds,
                house,
                dignity: crate::analysis::dignity_for_tradition(p.id, zp.sign, dignity_trad),
                nakshatra: p.nakshatra.clone(),
                nakshatra_index: p.nakshatra_index,
                nakshatra_pada: p.nakshatra_pada,
                nakshatra_lord: p.nakshatra_lord.clone(),
                antiscion_lon: laminar_one::geom::antiscia_deg(v_angle.deg),
                contra_antiscion_lon: laminar_one::geom::contra_antiscia_deg(v_angle.deg),
                d1_sign_index: Some(p.sign_index),
                varga_part_index: Some(part_idx),
                is_vargottama: Some(is_vargottama(p.lon)),
                is_pushkara_navamsa: Some(is_pushkara_navamsa(p.lon)),
                is_pushkara_bhaga: Some(is_pushkara_bhaga(p.lon, 1.0)),
                d60_deity: d60_deity.map(|(nm, _)| nm.to_string()),
                d60_is_benefic: d60_deity.map(|(_, b)| b),
            }
        })
        .collect();

    let lots: Vec<crate::analysis::AnalyzedLot> = base
        .lots
        .iter()
        .map(|l| {
            let (l_sign, l_angle, _, _) = compute_varga_position(l.lon, division, conv);
            let zp = crate::zodiac::ZodiacPosition::from_lon(l_angle.deg);
            let house = (((l_sign as i32) - (asc_s as i32)).rem_euclid(12) + 1) as u8;
            crate::analysis::AnalyzedLot {
                name: l.name.clone(),
                formula_summary: l.formula_summary.clone(),
                lon: l_angle.deg,
                sign_index: l_sign as u8,
                sign_name: format!("{:?}", zp.sign),
                deg: zp.degrees,
                min: zp.minutes,
                sec: zp.seconds,
                house,
            }
        })
        .collect();

    let aspects = crate::analysis::compute_chart_aspects(&planets, &[], opts);
    let mp_count = if planets.len() <= 14 { planets.len() } else { 11 };
    let midpoints = crate::analysis::compute_analyzed_midpoints(
        planets.iter().take(mp_count).map(|p| (p.name.as_str(), p.lon)),
    );

    let mut out = base.clone();
    out.hsys = "W".to_string();
    out.asc = asc;
    out.mc = mc;
    out.dsc = dsc;
    out.ic = ic;
    out.cusps = cusps;
    out.planets = planets;
    out.lots = lots;
    out.aspects = aspects;
    out.antiscia_aspects = Vec::new();
    out.midpoints = midpoints;
    out.house_cusp_role = Some(format!("Whole Sign ({})", division.code()));
    out.bhava_madhyas = None;
    out.varga_division = Some(division.code().to_string());
    out.varga_meta = Some(meta);
    out
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VargaSuiteReport {
    pub jd_ut: f64,
    pub ayanamsa_deg: f64,
    pub charts: Vec<VargaChartReport>,
    pub vargottama_bodies: Vec<String>,
    pub pushkara_navamsa_bodies: Vec<String>,
    pub pushkara_bhaga_bodies: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VargaSensitivityFlip {
    pub varga: VargaDivision,
    pub body_name: String,
    pub natal_sign: String,
    pub delta_seconds: i64,
    pub shifted_sign: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VargaSensitivityReport {
    pub jd_ut: f64,
    pub offsets_seconds: Vec<i64>,
    pub total_flips: usize,
    pub sensitive_vargas: Vec<VargaDivision>,
    pub flips: Vec<VargaSensitivityFlip>,
}

pub fn compute_varga_suite(
    analysis: &FullChartAnalysis,
    divisions: &[VargaDivision],
    conv: &VargaConventions,
) -> VargaSuiteReport {
    let divs = if divisions.is_empty() { &VargaDivision::ALL_22[..] } else { divisions };
    let mut charts = Vec::with_capacity(divs.len());

    let mut vargottama_bodies = Vec::new();
    let mut pushkara_navamsa_bodies = Vec::new();
    let mut pushkara_bhaga_bodies = Vec::new();
    if is_vargottama(analysis.asc) { vargottama_bodies.push("Ascendant".to_string()); }
    if is_pushkara_navamsa(analysis.asc) { pushkara_navamsa_bodies.push("Ascendant".to_string()); }
    if is_pushkara_bhaga(analysis.asc, 1.0) { pushkara_bhaga_bodies.push("Ascendant".to_string()); }
    for p in &analysis.planets {
        if is_vargottama(p.lon) { vargottama_bodies.push(p.name.clone()); }
        if is_pushkara_navamsa(p.lon) { pushkara_navamsa_bodies.push(p.name.clone()); }
        if is_pushkara_bhaga(p.lon, 1.0) { pushkara_bhaga_bodies.push(p.name.clone()); }
    }

    for &div in divs {
        let (asc_s, asc_a, _, _) = compute_varga_position(analysis.asc, div, conv);
        let bodies = analysis
            .planets
            .iter()
            .map(|p| {
                let (bs, ba, part, deity) = compute_varga_position(p.lon, div, conv);
                VargaBodyPlacement {
                    id: p.id,
                    name: p.name.clone(),
                    sign_index: bs,
                    sign_name: SIGN_NAMES[bs].to_string(),
                    sign_abbr: SIGN_ABBR_TITLE[bs].to_string(),
                    deg_in_sign: ba.deg_in_sign(),
                    house_whole_sign: ((bs as i32 - asc_s as i32).rem_euclid(12) as usize) + 1,
                    part_index: part,
                    d60_deity: deity.map(|(nm, _)| nm.to_string()),
                    d60_is_benefic: deity.map(|(_, b)| b),
                }
            })
            .collect();
        charts.push(VargaChartReport {
            varga: div,
            title: format!("D{} ({})", div.divisor(), div.sanskrit_name()),
            english_name: div.english_name().to_string(),
            domain: div.traditional_domain().to_string(),
            asc_sign_index: asc_s,
            asc_sign_name: SIGN_NAMES[asc_s].to_string(),
            asc_deg_in_sign: asc_a.deg_in_sign(),
            bodies,
        });
    }

    VargaSuiteReport {
        jd_ut: analysis.jd_ut,
        ayanamsa_deg: analysis.ayanamsa_deg,
        charts,
        vargottama_bodies,
        pushkara_navamsa_bodies,
        pushkara_bhaga_bodies,
    }
}

/// Evaluates `±Δt` birth-time sensitivity across Vargas (`Ascendant` via legacy ephemeris + planetary speeds).
pub fn compute_birth_time_sensitivity(
    analysis: &FullChartAnalysis,
    divisions: &[VargaDivision],
    conv: &VargaConventions,
    offsets_seconds: &[i64],
) -> VargaSensitivityReport {
    let divs = if divisions.is_empty() { &VargaDivision::ALL_22[..] } else { divisions };
    let offs = if offsets_seconds.is_empty() {
        vec![-300, -120, -60, 60, 120, 300]
    } else {
        offsets_seconds.to_vec()
    };

    let base_asc_signs: Vec<usize> = divs.iter().map(|&d| compute_varga_position(analysis.asc, d, conv).0).collect();
    let mut flips = Vec::new();
    let mut sensitive_vargas = Vec::new();

    for &sec in &offs {
        let dt_days = (sec as f64) / 86400.0;
        let jd_shift = analysis.jd_ut + dt_days;
        let shifted_asc = {
            let mut cusps = [0.0f64; 13];
            let mut ascmc = [0.0f64; 10];
            let mut csp = [0.0f64; 13];
            let mut asp = [0.0f64; 10];
            let mut serr = [0 as std::os::raw::c_char; 256];
            unsafe {
                if swe_houses_ex2(
                    jd_shift, SEFLG_SWIEPH as i32, analysis.lat, analysis.lon, b'W' as i32,
                    cusps.as_mut_ptr(), ascmc.as_mut_ptr(), csp.as_mut_ptr(), asp.as_mut_ptr(), serr.as_mut_ptr(),
                ) >= 0 {
                    mod_360(ascmc[0] - analysis.ayanamsa_deg)
                } else {
                    mod_360(analysis.asc + 360.9856 * dt_days)
                }
            }
        };

        for (idx, &div) in divs.iter().enumerate() {
            let s_new = compute_varga_position(shifted_asc, div, conv).0;
            if s_new != base_asc_signs[idx] {
                if !sensitive_vargas.contains(&div) { sensitive_vargas.push(div); }
                flips.push(VargaSensitivityFlip {
                    varga: div,
                    body_name: "Ascendant".to_string(),
                    natal_sign: SIGN_NAMES[base_asc_signs[idx]].to_string(),
                    delta_seconds: sec,
                    shifted_sign: SIGN_NAMES[s_new].to_string(),
                });
            }
            for p in &analysis.planets {
                if p.speed_lon.abs() < 0.05 { continue; }
                let s0 = compute_varga_position(p.lon, div, conv).0;
                let s1 = compute_varga_position(p.lon + p.speed_lon * dt_days, div, conv).0;
                if s1 != s0 {
                    if !sensitive_vargas.contains(&div) { sensitive_vargas.push(div); }
                    flips.push(VargaSensitivityFlip {
                        varga: div,
                        body_name: p.name.clone(),
                        natal_sign: SIGN_NAMES[s0].to_string(),
                        delta_seconds: sec,
                        shifted_sign: SIGN_NAMES[s1].to_string(),
                    });
                }
            }
        }
    }

    VargaSensitivityReport {
        jd_ut: analysis.jd_ut,
        offsets_seconds: offs,
        total_flips: flips.len(),
        sensitive_vargas,
        flips,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn d1_to_d60_pushkara_vargottama_and_research_vargas_verify() {
        let conv = VargaConventions::default();
        // TV2: Asc=21 Ari Pushkara Navamsa + Pushkara Bhaga; Moon=44 Tau (14 Tau) Vargottama + Pushkara
        assert!(is_pushkara_navamsa(21.0));
        assert!(is_pushkara_bhaga(21.0, 0.5));
        assert!(is_vargottama(44.0));
        assert!(is_pushkara_navamsa(44.0));
        assert!(is_pushkara_bhaga(44.0, 0.5));

        // D10 Even sign starts from 9th sign: 0.5° Taurus (30.5) -> Capricorn (9)
        assert_eq!(compute_varga_position(30.5, VargaDivision::D10, &conv).0, 9);

        // D108 non-commutativity proof at 3°20' Aries (3.34°)
        let mut c_d12d9 = conv.clone();
        c_d12d9.d108 = D108Convention::D12OfD9;
        assert_eq!(compute_varga_position(3.34, VargaDivision::D108, &conv).0, 0); // D9OfD12 = Aries
        assert_eq!(compute_varga_position(3.34, VargaDivision::D108, &c_d12d9).0, 1); // D12OfD9 = Taurus

        // D150 Unequal Shodashavarga atomic count == 150 intervals (151 boundaries)
        assert_eq!(UNEQUAL_150_BOUNDARIES.len(), 151);

        // D150 unequal Nadiamsa modality mapping & Sun sensitivity inclusion
        let n_ari_0 = compute_varga_position(0.05, VargaDivision::D150, &VargaConventions {
            d150: D150Convention::UnequalShodashavarga150,
            ..Default::default()
        });
        assert_eq!(n_ari_0.2, 0);
        assert_eq!(n_ari_0.0, 0);
        let n_tau_0 = compute_varga_position(30.05, VargaDivision::D150, &VargaConventions {
            d150: D150Convention::UnequalShodashavarga150,
            ..Default::default()
        });
        assert_eq!(n_tau_0.0, 149 % 12); // Fixed reverses: (149 - 0) % 12 == 5

        // Sun sensitivity: put Sun right near a D60 boundary (0.499° + 0.002°/day * 600s > 0.5°)
        let mut chart = crate::analysis::compute_full_chart_analysis_with_sidereal(
            2451545.5, 28.6139, 77.2090, "W", Some(1), None, &[],
        ).unwrap();
        if let Some(sun) = chart.planets.iter_mut().find(|p| p.id == laminar_one::bindings::SE_SUN as i32) {
            sun.lon = 0.499;
            sun.speed_lon = 1.0;
        }
        let sens = compute_birth_time_sensitivity(&chart, &[VargaDivision::D60], &conv, &[300]);
        assert!(sens.flips.iter().any(|f| f.body_name == "Sun" && f.varga == VargaDivision::D60));

        // Graphical D1..D150 projection + ALL_22 suite
        let suite22 = compute_varga_suite(&chart, &[], &conv);
        assert_eq!(suite22.charts.len(), 22);
        assert_eq!(suite22.charts[0].varga, VargaDivision::D1);
        assert_eq!(suite22.charts[21].varga, VargaDivision::D150);

        let d9_proj = project_analysis_to_varga(&chart, VargaDivision::D9, &conv, None);
        assert_eq!(d9_proj.varga_division.as_deref(), Some("D9"));
        assert_eq!(d9_proj.hsys, "W");
        assert_eq!(d9_proj.cusps.len(), 13);
        let d9_asc_s = (d9_proj.asc / 30.0).floor() * 30.0;
        assert!((d9_proj.cusps[1] - d9_asc_s).abs() < 1e-6);
        assert_eq!(d9_proj.planets.len(), chart.planets.len());
        // D1 Nakshatra & Dasha summary preserved across Varga projection
        assert_eq!(d9_proj.dasha_summary, chart.dasha_summary);
        let sun_d1 = chart.planets.iter().find(|p| p.id == 0).unwrap();
        let sun_d9 = d9_proj.planets.iter().find(|p| p.id == 0).unwrap();
        assert_eq!(sun_d9.nakshatra, sun_d1.nakshatra);
        assert_eq!(sun_d9.d1_sign_index, Some(sun_d1.sign_index));

        let d150_proj = project_analysis_to_varga(&chart, VargaDivision::D150, &conv, None);
        assert_eq!(d150_proj.varga_division.as_deref(), Some("D150"));
        assert_eq!(d150_proj.varga_meta.as_ref().map(|m| m.divisor), Some(150));
    }
}
