//! Krishnamurti Paddhati (KP) System: Exact 249 / 2193 Sub-Lord & Sub-Sub-Lord Tables,
//! Placidus Cusp Sub-Lords, ABCD Significators, Ruling Planets, and 1..=249 Prashna Horary Seed.

use laminar_one::bindings::{
    SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_SATURN, SE_SIDM_KRISHNAMURTI_VP291, SE_SUN,
    SE_TRUE_NODE, SE_VENUS, swe_houses_armc,
};
use laminar_one::geom::{
    CircleTicks, RiseSetConvention, RiseTransOutcome, TICKS_PER_NAKSHATRA, TICKS_PER_SIGN,
    brent_root_angle_offset, compute_rise_set_ut, mod_360, shortest_separation_deg,
    signed_angle_diff_deg,
};
use serde::{Deserialize, Serialize};

use crate::analysis::compute_full_chart_analysis_with_sidereal;
use crate::bodies::SOUTH_NODE_ID;
use crate::vedic::Graha;
use crate::zodiac::SIGN_NAMES;

pub const KP_VIM_ORDER: [(&str, u128); 9] = [
    ("Ketu", 7),
    ("Venus", 20),
    ("Sun", 6),
    ("Moon", 10),
    ("Mars", 7),
    ("Rahu", 18),
    ("Jupiter", 16),
    ("Saturn", 19),
    ("Mercury", 17),
];

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KpHierarchyPoint {
    pub label: String,
    pub lon_deg: f64,
    pub sign: String,
    pub sign_lord: String,
    pub star_lord: String,
    pub sub_lord: String,
    pub sub_sub_lord: String,
    pub kp_249_number: u16,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KpSignificatorRow {
    pub house: u8,
    pub level_a_occupants_in_star: Vec<String>,
    pub level_b_occupants: Vec<String>,
    pub level_c_owner_in_star: Vec<String>,
    pub level_d_owner: String,
    pub combined: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KpRulingPlanets {
    pub day_lord: String,
    pub moon_sign_lord: String,
    pub moon_star_lord: String,
    pub moon_sub_lord: String,
    pub asc_sign_lord: String,
    pub asc_star_lord: String,
    pub asc_sub_lord: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KpReport {
    pub jd_ut: f64,
    pub ayanamsa_id: i32,
    pub horary_number: Option<u16>,
    pub asc_kp: KpHierarchyPoint,
    pub cusps: Vec<KpHierarchyPoint>,
    pub bodies: Vec<KpHierarchyPoint>,
    pub significators: Vec<KpSignificatorRow>,
    pub ruling_planets: KpRulingPlanets,
}

fn sub_lord_step(start_idx: usize, offset: u128, span: u128) -> (usize, u128, u128) {
    let mut acc = 0u128;
    for k in 0..9 {
        let idx = (start_idx + k) % 9;
        let w = KP_VIM_ORDER[idx].1;
        let sub_start = (span * acc) / 120;
        let sub_end = if k == 8 { span } else { (span * (acc + w)) / 120 };
        if offset < sub_end || k == 8 {
            return (idx, offset.saturating_sub(sub_start), sub_end.saturating_sub(sub_start));
        }
        acc += w;
    }
    (start_idx % 9, 0, span / 120)
}

/// Evaluates `(sign_lord, star_lord, sub_lord, sub_sub_lord, kp_horary_1_to_249)` cleanly via `CircleTicks`.
pub fn kp_sub_hierarchy(lon_deg: f64) -> (&'static str, &'static str, &'static str, &'static str, u16) {
    let norm = mod_360(lon_deg);
    let ticks = CircleTicks::from_deg(norm);
    let sign_idx = ((ticks.0 / TICKS_PER_SIGN) % 12) as usize;
    let sign_lord = Graha::sign_lord(sign_idx).name();

    let (nak_idx, nak_rem) = ticks.partition_exact(TICKS_PER_NAKSHATRA);
    let star_idx = (nak_idx as usize) % 9;
    let (sub_idx, sub_rem, sub_span) = sub_lord_step(star_idx, nak_rem as u128, TICKS_PER_NAKSHATRA as u128);
    let (subsub_idx, _, _) = sub_lord_step(sub_idx, sub_rem, sub_span.max(1));

    // Exact 249-table index (0..242 base + sign-boundary splits across {30, 90, 150, 210, 270, 330})
    let sub_k = (0..9).find(|&k| (star_idx + k) % 9 == sub_idx).unwrap_or(0);
    let base_243 = (nak_idx as u16) * 9 + (sub_k as u16);
    let extra_splits = [30.0, 90.0, 150.0, 210.0, 270.0, 330.0]
        .iter()
        .filter(|&&c| norm >= c)
        .count() as u16;
    let horary_num = (base_243 + extra_splits + 1).clamp(1, 249);

    (
        sign_lord,
        KP_VIM_ORDER[star_idx].0,
        KP_VIM_ORDER[sub_idx].0,
        KP_VIM_ORDER[subsub_idx].0,
        horary_num,
    )
}

/// Maps KP Prashna Horary number (`1..=249`) to exact midpoint sidereal degree `[0, 360)`.
pub fn kp_horary_249_start_end_deg(horary_num: u16) -> Result<(f64, f64), String> {
    if !(1..=249).contains(&horary_num) {
        return Err(format!("KP Horary number must be in 1..=249, got {horary_num}"));
    }
    // Enumerate exact sorted boundaries separating the 243 sub-lords and 12 sign cusps
    let mut bounds: Vec<u128> = Vec::with_capacity(260);
    bounds.push(0);
    for s in 1..12u128 {
        bounds.push(s * (TICKS_PER_SIGN as u128));
    }
    for nak in 0..27u128 {
        let base = nak * (TICKS_PER_NAKSHATRA as u128);
        bounds.push(base);
        let mut acc = 0u128;
        for k in 0..9 {
            let w = KP_VIM_ORDER[((nak as usize) + k) % 9].1;
            acc += w;
            bounds.push(base + ((TICKS_PER_NAKSHATRA as u128) * acc) / 120);
        }
    }
    bounds.sort_unstable();
    bounds.dedup();
    let ticks_per_deg = (TICKS_PER_SIGN as f64) / 30.0;
    let idx = (horary_num - 1) as usize;
    Ok((bounds[idx] as f64 / ticks_per_deg, bounds[idx + 1] as f64 / ticks_per_deg))
}

fn normalize_kp_body_name(name: &str) -> String {
    match name {
        "True Node" | "Mean Node" | "North Node" => "Rahu".to_string(),
        "South Node" => "Ketu".to_string(),
        _ => name.to_string(),
    }
}

fn house_for_lon_cusps(lon: f64, cusps_1_to_12: &[f64; 12]) -> u8 {
    let p = mod_360(lon);
    for i in 0..12usize {
        let c0 = mod_360(cusps_1_to_12[i]);
        let c1 = mod_360(cusps_1_to_12[(i + 1) % 12]);
        let span = mod_360(c1 - c0);
        let dist = mod_360(p - c0);
        if dist < span {
            return (i + 1) as u8;
        }
    }
    1
}

fn horary_cusps_for_asc(asc_sid: f64, ayanamsa_deg: f64, lat: f64, eps_deg: f64) -> [f64; 12] {
    let asc_trop = mod_360(asc_sid + ayanamsa_deg);
    let eps = eps_deg.clamp(20.0, 26.0).to_radians();
    let phi = lat.clamp(-89.9, 89.9).to_radians();
    let lam = asc_trop.to_radians();
    let alpha = (eps.cos() * lam.sin()).atan2(lam.cos());
    let dec = (eps.sin() * lam.sin()).clamp(-0.999999, 0.999999).asin();
    let tan_ad = dec.tan() * phi.tan();
    let use_porphyry = tan_ad.abs() >= 0.999;
    let hsys = if use_porphyry { b'O' as i32 } else { b'P' as i32 };
    let ramc_guess = if use_porphyry {
        mod_360(alpha.to_degrees() - 90.0)
    } else {
        mod_360((alpha - tan_ad.asin()).to_degrees() - 90.0)
    };
    let eval_asc = |ramc: f64, h: i32| -> Option<([f64; 13], f64)> {
        let mut cusps = [0.0f64; 13];
        let mut ascmc = [0.0f64; 10];
        let rc = unsafe {
            swe_houses_armc(mod_360(ramc), lat, eps_deg, h, cusps.as_mut_ptr(), ascmc.as_mut_ptr())
        };
        if rc >= 0 { Some((cusps, ascmc[0])) } else { None }
    };
    let ramc = brent_root_angle_offset(ramc_guess, -8.0, 8.0, 1e-8, 32, |r| {
        eval_asc(r, hsys)
            .map(|(_, a)| signed_angle_diff_deg(a, asc_trop))
            .unwrap_or(0.0)
    })
    .unwrap_or(ramc_guess);
    let mut resolved = eval_asc(ramc, hsys);
    if resolved.is_none() && hsys != b'O' as i32 {
        resolved = eval_asc(ramc, b'O' as i32);
    }
    if let Some((cusps_trop, _)) = resolved {
        std::array::from_fn(|i| mod_360(cusps_trop[i + 1] - ayanamsa_deg))
    } else {
        std::array::from_fn(|i| mod_360(asc_sid + (i as f64) * 30.0))
    }
}

pub fn compute_kp_report(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    horary_number: Option<u16>,
    ayanamsa_id: Option<i32>,
) -> Result<KpReport, String> {
    let aya = ayanamsa_id.unwrap_or(SE_SIDM_KRISHNAMURTI_VP291 as i32);
    const NAVAGRAHA_IDS: [i32; 9] = [
        SE_SUN as i32,
        SE_MOON as i32,
        SE_MARS as i32,
        SE_MERCURY as i32,
        SE_JUPITER as i32,
        SE_VENUS as i32,
        SE_SATURN as i32,
        SE_TRUE_NODE as i32,
        SOUTH_NODE_ID,
    ];
    let analysis = compute_full_chart_analysis_with_sidereal(jd_ut, lat, lon, "P", Some(aya), None, &NAVAGRAHA_IDS)?;

    let (eff_asc, cusp_lons): (f64, [f64; 12]) = if let Some(hn) = horary_number {
        let (s, _) = kp_horary_249_start_end_deg(hn)?;
        let exact_s = if kp_sub_hierarchy(s).4 == hn { s } else { s + 1e-8 };
        let h_cusps = horary_cusps_for_asc(exact_s, analysis.ayanamsa_deg, lat, analysis.true_obliquity_deg);
        (exact_s, h_cusps)
    } else {
        let base_cusps = std::array::from_fn(|i| {
            analysis
                .cusps
                .get(i + 1)
                .copied()
                .unwrap_or_else(|| mod_360(analysis.asc + (i as f64) * 30.0))
        });
        (analysis.asc, base_cusps)
    };

    let make_pt = |label: String, deg: f64| -> KpHierarchyPoint {
        let norm = mod_360(deg);
        let s_idx = ((norm / 30.0).floor() as usize) % 12;
        let (sl, nl, subl, subsubl, hn) = kp_sub_hierarchy(norm);
        KpHierarchyPoint {
            label,
            lon_deg: norm,
            sign: SIGN_NAMES[s_idx].into(),
            sign_lord: sl.into(),
            star_lord: nl.into(),
            sub_lord: subl.into(),
            sub_sub_lord: subsubl.into(),
            kp_249_number: hn,
        }
    };

    let asc_kp = make_pt("Ascendant".into(), eff_asc);
    let mut cusps = Vec::with_capacity(12);
    for h in 0..12usize {
        cusps.push(make_pt(format!("Cusp {}", h + 1), cusp_lons[h]));
    }

    let planet_records: Vec<(String, f64, u8, String)> = analysis
        .planets
        .iter()
        .map(|p| {
            let label = normalize_kp_body_name(&p.name);
            let lon_n = mod_360(p.lon);
            let h = if horary_number.is_some() {
                house_for_lon_cusps(lon_n, &cusp_lons)
            } else {
                p.house
            };
            let s_idx = ((lon_n / 30.0).floor() as usize) % 12;
            (label, lon_n, h, Graha::sign_lord(s_idx).name().to_string())
        })
        .collect();

    let bodies: Vec<KpHierarchyPoint> = planet_records
        .iter()
        .map(|(label, lon_n, _, _)| make_pt(label.clone(), *lon_n))
        .collect();

    // ABCD Significators per house + KP node agency (dispositor / tight conjunction <= 3°20')
    let mut significators = Vec::with_capacity(12);
    for h in 1..=12u8 {
        let owner = cusps[(h - 1) as usize].sign_lord.clone();
        let occ: Vec<String> = planet_records
            .iter()
            .filter(|(_, _, ph, _)| *ph == h)
            .map(|(lbl, _, _, _)| lbl.clone())
            .collect();
        let level_a: Vec<String> = bodies
            .iter()
            .filter(|b| occ.iter().any(|o| o == &b.star_lord))
            .map(|b| b.label.clone())
            .collect();
        let level_c: Vec<String> = bodies
            .iter()
            .filter(|b| b.star_lord == owner)
            .map(|b| b.label.clone())
            .collect();
        let mut combined = level_a.clone();
        for x in occ.iter().chain(level_c.iter()).chain(std::iter::once(&owner)) {
            if !combined.contains(x) {
                combined.push(x.clone());
            }
        }
        // Node agency: Rahu / Ketu represent any planet conjoined <= 3°20' and their sign dispositor
        let conj_orb = 3.0 + 20.0 / 60.0;
        for (node_lbl, node_lon, _, node_disp) in &planet_records {
            if !matches!(node_lbl.as_str(), "Rahu" | "Ketu") || combined.contains(node_lbl) {
                continue;
            }
            let disp_signifies = combined.contains(node_disp);
            let conj_signifies = planet_records.iter().any(|(other_lbl, other_lon, _, _)| {
                other_lbl != node_lbl
                    && shortest_separation_deg(*node_lon, *other_lon) <= conj_orb
                    && combined.contains(other_lbl)
            });
            if disp_signifies || conj_signifies {
                combined.push(node_lbl.clone());
            }
        }
        significators.push(KpSignificatorRow {
            house: h,
            level_a_occupants_in_star: level_a,
            level_b_occupants: occ,
            level_c_owner_in_star: level_c,
            level_d_owner: owner,
            combined,
        });
    }

    let moon_pt = bodies.iter().find(|b| b.label == "Moon").ok_or("Missing Moon")?;
    let conv = RiseSetConvention::DiscCenterGeometric;
    let mut sr_anchor = None;
    if let RiseTransOutcome::Event { jd_ut: mut sr } = compute_rise_set_ut(jd_ut - 1.25, SE_SUN as i32, lat, lon, 0.0, true, conv) {
        sr_anchor = Some(sr);
        for _ in 0..2 {
            if let RiseTransOutcome::Event { jd_ut: cand } = compute_rise_set_ut(sr + 0.08, SE_SUN as i32, lat, lon, 0.0, true, conv) {
                if cand <= jd_ut {
                    sr = cand;
                    sr_anchor = Some(sr);
                } else {
                    break;
                }
            }
        }
    }
    let vara_ref_jd = sr_anchor.unwrap_or(jd_ut);
    let jdn = (vara_ref_jd + lon / 360.0 + 0.5).floor() as i64;
    let wd = (jdn + 1).rem_euclid(7) as usize;
    let ruling_planets = KpRulingPlanets {
        day_lord: crate::panchanga::VARA_RULERS[wd].into(),
        moon_sign_lord: moon_pt.sign_lord.clone(),
        moon_star_lord: moon_pt.star_lord.clone(),
        moon_sub_lord: moon_pt.sub_lord.clone(),
        asc_sign_lord: asc_kp.sign_lord.clone(),
        asc_star_lord: asc_kp.star_lord.clone(),
        asc_sub_lord: asc_kp.sub_lord.clone(),
    };

    Ok(KpReport {
        jd_ut,
        ayanamsa_id: aya,
        horary_number,
        asc_kp,
        cusps,
        bodies,
        significators,
        ruling_planets,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn kp_sub_lord_tables_and_249_horary_verify() {
        assert_eq!(kp_sub_hierarchy(15.0), ("Mars", "Venus", "Venus", "Saturn", 10));
        assert_eq!(kp_sub_hierarchy(29.0 + 55.0 / 60.0), ("Mars", "Sun", "Rahu", "Saturn", 22));

        // Horary 249 full boundary count: 1..=249 strictly covers [0°, 360°)
        let (s1, e1) = kp_horary_249_start_end_deg(1).unwrap();
        let (_, e249) = kp_horary_249_start_end_deg(249).unwrap();
        assert!((s1 - 0.0).abs() < 1e-12);
        assert!(e1 > 0.0);
        assert!((e249 - 360.0).abs() < 1e-9);

        // Batch D: 9 Navagrahas incl. Rahu/Ketu, and Horary 1 vs 100 shifts all 12 cusps
        let j2k = 2451545.5;
        let r1 = compute_kp_report(j2k, 28.6139, 77.2090, Some(1), None).unwrap();
        let r100 = compute_kp_report(j2k, 28.6139, 77.2090, Some(100), None).unwrap();
        assert_eq!(r1.bodies.len(), 9);
        assert!(r1.bodies.iter().any(|b| b.label == "Rahu"));
        assert!(r1.bodies.iter().any(|b| b.label == "Ketu"));
        assert_eq!(r1.asc_kp.kp_249_number, 1);
        assert_eq!(r100.asc_kp.kp_249_number, 100);
        assert!((r1.cusps[0].lon_deg - r1.asc_kp.lon_deg).abs() < 0.05);
        assert!((r100.cusps[0].lon_deg - r100.asc_kp.lon_deg).abs() < 0.05);
        assert!((r1.cusps[9].lon_deg - r100.cusps[9].lon_deg).abs() > 5.0);
    }
}
