//! BPHS / Brihat Jataka Ashtakavarga Engine (8-Contributor BAV, SAV=337,
//! Trikona & Ekadhipatya Shodhana, Shodhya Pinda, PAV Kakshya Bitmasks, Sarva Chancha).

use laminar_one::geom::{TICKS_PER_SIGN, CircleTicks, mod_360};
use serde::{Deserialize, Serialize};

use crate::chart_calc::FullChartAnalysis;
use crate::vedic::Graha;
use crate::zodiac::SIGN_NAMES;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AshtakavargaTable {
    #[default]
    BphsStandard,
    BrihatJatakaVarahamihira,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EkadhipatyaEmptyRule {
    #[default]
    StandardEqualMin,
    SubtractBothEmpty,
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AshtakavargaConfig {
    #[serde(default)]
    pub table: AshtakavargaTable,
    #[serde(default)]
    pub include_lagna_bav: bool,
    #[serde(default)]
    pub ekadhipatya_empty_rule: EkadhipatyaEmptyRule,
    #[serde(default)]
    pub include_sarva_chancha: bool,
}

/// Kakshya rulers (`3°45'` slices) in classical orbital period order.
pub const KAKSHYA_LORDS: [&str; 8] = [
    "Saturn", "Jupiter", "Mars", "Sun", "Venus", "Mercury", "Moon", "Lagna",
];

/// Maps contributor index `0..=7` (`Sun..Saturn, Lagna`) to its bit in `pav_mask` (`0=Saturn..7=Lagna`).
const CONTRIBUTOR_TO_KAKSHYA_BIT: [u8; 8] = [3, 6, 2, 5, 1, 4, 0, 7];

pub const RASHI_GUNAKARA: [u32; 12] = [7, 10, 8, 4, 10, 5, 7, 8, 9, 5, 11, 12];
pub const GRAHA_GUNAKARA: [u32; 7] = [5, 5, 8, 5, 10, 7, 5];

/// BPHS Ch. 66-70 8-contributor benefic point (Bindu) 1-based offset tables.
/// Order per target: [Sun, Moon, Mars, Mercury, Jupiter, Venus, Saturn, Lagna].
const BPHS_OFFSETS: [[&[u8]; 8]; 7] = [
    // Sun (48)
    [
        &[1, 2, 4, 7, 8, 9, 10, 11],
        &[3, 6, 10, 11],
        &[1, 2, 4, 7, 8, 9, 10, 11],
        &[3, 5, 6, 9, 10, 11, 12],
        &[5, 6, 9, 11],
        &[6, 7, 12],
        &[1, 2, 4, 7, 8, 9, 10, 11],
        &[3, 4, 6, 10, 11, 12],
    ],
    // Moon (49)
    [
        &[3, 6, 7, 8, 10, 11],
        &[1, 3, 6, 7, 10, 11],
        &[2, 3, 5, 6, 9, 10, 11],
        &[1, 3, 4, 5, 7, 8, 10, 11],
        &[1, 4, 7, 8, 10, 11, 12], // BJ replaces 12 -> 2
        &[3, 4, 5, 7, 9, 10, 11],
        &[3, 5, 6, 11],
        &[3, 6, 10, 11],
    ],
    // Mars (39)
    [
        &[3, 5, 6, 10, 11],
        &[3, 6, 11],
        &[1, 2, 4, 7, 8, 10, 11],
        &[3, 5, 6, 11],
        &[6, 10, 11, 12],
        &[6, 8, 11, 12],
        &[1, 4, 7, 8, 9, 10, 11],
        &[1, 3, 6, 10, 11],
    ],
    // Mercury (54)
    [
        &[5, 6, 9, 11, 12],
        &[2, 4, 6, 8, 10, 11],
        &[1, 2, 4, 7, 8, 9, 10, 11],
        &[1, 3, 5, 6, 9, 10, 11, 12],
        &[6, 8, 11, 12],
        &[1, 2, 3, 4, 5, 8, 9, 11],
        &[1, 2, 4, 7, 8, 9, 10, 11],
        &[1, 2, 4, 6, 8, 10, 11],
    ],
    // Jupiter (56)
    [
        &[1, 2, 3, 4, 7, 8, 9, 10, 11],
        &[2, 5, 7, 9, 11],
        &[1, 2, 4, 7, 8, 10, 11],
        &[1, 2, 4, 5, 6, 9, 10, 11],
        &[1, 2, 3, 4, 7, 8, 10, 11],
        &[2, 5, 6, 9, 10, 11],
        &[3, 5, 6, 12],
        &[1, 2, 4, 5, 6, 7, 9, 10, 11],
    ],
    // Venus (52)
    [
        &[8, 11, 12],
        &[1, 2, 3, 4, 5, 8, 9, 11, 12],
        &[3, 5, 6, 9, 11, 12], // BJ replaces 5 -> 4
        &[3, 5, 6, 9, 11],
        &[5, 8, 9, 10, 11],
        &[1, 2, 3, 4, 5, 8, 9, 10, 11],
        &[3, 4, 5, 8, 9, 10, 11],
        &[1, 2, 3, 4, 5, 8, 9, 11],
    ],
    // Saturn (39)
    [
        &[1, 2, 4, 7, 8, 10, 11],
        &[3, 6, 11],
        &[3, 5, 6, 10, 11, 12],
        &[6, 8, 9, 10, 11, 12],
        &[5, 6, 11, 12],
        &[6, 11, 12],
        &[3, 5, 6, 11],
        &[1, 3, 4, 6, 10, 11],
    ],
];

const LAGNA_OFFSETS: [&[u8]; 8] = [
    &[3, 4, 6, 10, 11, 12],
    &[3, 6, 10, 11],
    &[1, 3, 6, 10, 11],
    &[1, 2, 4, 6, 8, 10, 11],
    &[1, 2, 4, 5, 6, 7, 9, 10, 11],
    &[1, 2, 3, 4, 5, 8, 9, 11],
    &[1, 3, 4, 6, 10, 11],
    &[3, 6, 10, 11],
];

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BavReport {
    pub owner: Graha,
    pub name: String,
    /// Unambiguous benefic point counts (often called Bindus in North India) per sign [Ari..Pis].
    pub bav_points: [u8; 12],
    pub total: u16,
    pub trikona_reduced: [u8; 12],
    pub ekadhipatya_reduced: [u8; 12],
    pub rashi_pinda: u32,
    pub graha_pinda: u32,
    pub shodhya_pinda: u32,
    /// Prastarashtakavarga 12-byte bitmask (bit `k` matches `KAKSHYA_LORDS[k]`).
    pub pav_mask: [u8; 12],
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LagnaBavReport {
    pub bav_points: [u8; 12],
    pub total: u16,
    pub pav_mask: [u8; 12],
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AshtakavargaReport {
    pub jd_ut: f64,
    pub asc_sign: usize,
    pub d1_planet_signs: [usize; 7],
    pub table: AshtakavargaTable,
    pub terminology_note: String,
    pub bav: Vec<BavReport>,
    pub sav_points: [u8; 12],
    pub sav_total: u16,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub lagna_bav: Option<LagnaBavReport>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sarva_chancha_84_total: Option<u16>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KakshyaTransitEval {
    pub graha: Graha,
    pub transit_sign: usize,
    pub sign_name: String,
    pub kakshya_index: usize,
    pub kakshya_lord: String,
    pub benefic_in_kakshya: bool,
    pub bav_score: u8,
    pub sav_score: u8,
}

#[inline]
pub fn kakshya_index(lon_deg: f64) -> usize {
    let ticks_in_sign = CircleTicks::from_deg(mod_360(lon_deg)).0 % TICKS_PER_SIGN;
    let cell = TICKS_PER_SIGN / 8;
    ((ticks_in_sign / cell).min(7)) as usize
}

/// Applies BPHS Ch. 71.4-5 Trikona Shodhana on the 4 trine triads.
pub fn trikona_shodhana(counts: [u8; 12]) -> [u8; 12] {
    let mut out = counts;
    for base in 0..4 {
        let idx = [base, base + 4, base + 8];
        let v = [out[idx[0]], out[idx[1]], out[idx[2]]];
        let zeros = v.iter().filter(|&&x| x == 0).count();
        match zeros {
            3 | 1 => {} // 3 zeros: already 0; 1 zero: BPHS 71.4 no reduction
            2 => {
                for &i in &idx {
                    out[i] = 0;
                }
            }
            _ => {
                let m = *v.iter().min().unwrap_or(&0);
                for &i in &idx {
                    out[i] = out[i].saturating_sub(m);
                }
            }
        }
    }
    out
}

/// Applies BPHS Ch. 71 Ekadhipatya Shodhana using classical 7-graha occupancy only (Rahu/Ketu excluded).
pub fn ekadhipatya_shodhana(
    reduced: [u8; 12],
    d1_planet_signs: &[usize; 7],
    empty_rule: EkadhipatyaEmptyRule,
) -> [u8; 12] {
    const PAIRS: [(usize, usize); 5] = [(0, 7), (1, 6), (2, 5), (8, 11), (9, 10)];
    let mut occ = [false; 12];
    for &s in d1_planet_signs {
        occ[s % 12] = true;
    }
    let mut out = reduced;
    for &(s1, s2) in &PAIRS {
        let a = out[s1];
        let b = out[s2];
        if a == 0 || b == 0 {
            continue;
        }
        match (occ[s1], occ[s2]) {
            (true, true) => {}
            (false, false) => {
                if a == b {
                    out[s1] = 0;
                    out[s2] = 0;
                } else {
                    match empty_rule {
                        EkadhipatyaEmptyRule::StandardEqualMin => {
                            let m = a.min(b);
                            out[s1] = m;
                            out[s2] = m;
                        }
                        EkadhipatyaEmptyRule::SubtractBothEmpty => {
                            if a > b {
                                out[s1] = a - b;
                                out[s2] = 0;
                            } else {
                                out[s1] = 0;
                                out[s2] = b - a;
                            }
                        }
                    }
                }
            }
            (true, false) => {
                out[s2] = match empty_rule {
                    EkadhipatyaEmptyRule::StandardEqualMin => {
                        if b > a { a } else { 0 }
                    }
                    EkadhipatyaEmptyRule::SubtractBothEmpty => b.saturating_sub(a),
                };
            }
            (false, true) => {
                out[s1] = match empty_rule {
                    EkadhipatyaEmptyRule::StandardEqualMin => {
                        if a > b { b } else { 0 }
                    }
                    EkadhipatyaEmptyRule::SubtractBothEmpty => a.saturating_sub(b),
                };
            }
        }
    }
    out
}

/// Returns `(rashi_pinda, graha_pinda, shodhya_pinda)`.
pub fn compute_shodhya_pinda(ek_reduced: &[u8; 12], d1_planet_signs: &[usize; 7]) -> (u32, u32, u32) {
    let rashi_pinda: u32 = (0..12).map(|s| (ek_reduced[s] as u32) * RASHI_GUNAKARA[s]).sum();
    let graha_pinda: u32 = (0..7)
        .map(|g| (ek_reduced[d1_planet_signs[g] % 12] as u32) * GRAHA_GUNAKARA[g])
        .sum();
    (rashi_pinda, graha_pinda, rashi_pinda + graha_pinda)
}

fn build_row_and_mask(
    contrib_signs: &[usize; 8],
    offset_table: &[&[u8]; 8],
    bj_moon_jup: bool,
    bj_ven_mar: bool,
) -> ([u8; 12], [u8; 12]) {
    let mut pts = [0u8; 12];
    let mut mask = [0u8; 12];
    for c_idx in 0..8 {
        let base_sign = contrib_signs[c_idx] % 12;
        let bit = 1u8 << CONTRIBUTOR_TO_KAKSHYA_BIT[c_idx];
        let offsets = offset_table[c_idx];
        for &raw_h in offsets {
            let h = if bj_moon_jup && c_idx == 4 && raw_h == 12 {
                2
            } else if bj_ven_mar && c_idx == 2 && raw_h == 5 {
                4
            } else {
                raw_h
            };
            let s = (base_sign + (h as usize) - 1) % 12;
            pts[s] += 1;
            mask[s] |= bit;
        }
    }
    (pts, mask)
}

pub fn compute_ashtakavarga_raw(
    jd_ut: f64,
    d1_planet_signs: [usize; 7],
    asc_sign: usize,
    cfg: &AshtakavargaConfig,
) -> AshtakavargaReport {
    let contrib_signs = [
        d1_planet_signs[0] % 12,
        d1_planet_signs[1] % 12,
        d1_planet_signs[2] % 12,
        d1_planet_signs[3] % 12,
        d1_planet_signs[4] % 12,
        d1_planet_signs[5] % 12,
        d1_planet_signs[6] % 12,
        asc_sign % 12,
    ];
    let is_bj = cfg.table == AshtakavargaTable::BrihatJatakaVarahamihira;
    let mut bav = Vec::with_capacity(7);
    let mut sav_points = [0u8; 12];

    for g in Graha::ALL {
        let gi = g.idx();
        let (pts, mask) = build_row_and_mask(
            &contrib_signs,
            &BPHS_OFFSETS[gi],
            is_bj && g == Graha::Moon,
            is_bj && g == Graha::Venus,
        );
        for s in 0..12 {
            sav_points[s] += pts[s];
        }
        let tri = trikona_shodhana(pts);
        let ek = ekadhipatya_shodhana(tri, &d1_planet_signs, cfg.ekadhipatya_empty_rule);
        let (rp, gp, sp) = compute_shodhya_pinda(&ek, &d1_planet_signs);
        bav.push(BavReport {
            owner: g,
            name: g.name().to_string(),
            bav_points: pts,
            total: pts.iter().map(|&v| v as u16).sum(),
            trikona_reduced: tri,
            ekadhipatya_reduced: ek,
            rashi_pinda: rp,
            graha_pinda: gp,
            shodhya_pinda: sp,
            pav_mask: mask,
        });
    }

    let lagna_bav = if cfg.include_lagna_bav {
        let (pts, mask) = build_row_and_mask(&contrib_signs, &LAGNA_OFFSETS, false, false);
        Some(LagnaBavReport {
            bav_points: pts,
            total: pts.iter().map(|&v| v as u16).sum(),
            pav_mask: mask,
        })
    } else {
        None
    };

    let sav_total: u16 = sav_points.iter().map(|&v| v as u16).sum();
    let sarva_chancha_84_total = cfg.include_sarva_chancha.then_some(sav_total);

    AshtakavargaReport {
        jd_ut,
        asc_sign: asc_sign % 12,
        d1_planet_signs,
        table: cfg.table,
        terminology_note: "Benefic Points (Bindus = 1; South Indian texts often invert Bindu/Rekha labels)".to_string(),
        bav,
        sav_points,
        sav_total,
        lagna_bav,
        sarva_chancha_84_total,
    }
}

pub fn compute_ashtakavarga_from_analysis(
    analysis: &FullChartAnalysis,
    cfg: &AshtakavargaConfig,
) -> Result<AshtakavargaReport, String> {
    if !analysis.asc.is_finite() || analysis.cusps.len() < 2 {
        return Err("Ascendant/Lagna required for Ashtakavarga (T10 polar guard)".to_string());
    }
    let asc_sign = ((mod_360(analysis.asc) / 30.0).floor() as usize) % 12;
    let mut signs = [0usize; 7];
    for g in Graha::ALL {
        let p = analysis
            .planets
            .iter()
            .find(|b| b.id == g.body_id())
            .ok_or_else(|| format!("Missing {} for Ashtakavarga", g.name()))?;
        signs[g.idx()] = (p.sign_index as usize) % 12;
    }
    Ok(compute_ashtakavarga_raw(analysis.jd_ut, signs, asc_sign, cfg))
}

pub fn eval_kakshya_transit(
    report: &AshtakavargaReport,
    transit_graha: Graha,
    transit_lon_deg: f64,
) -> KakshyaTransitEval {
    let norm = mod_360(transit_lon_deg);
    let sign = ((norm / 30.0).floor() as usize) % 12;
    let kak = kakshya_index(norm);
    let row = &report.bav[transit_graha.idx()];
    KakshyaTransitEval {
        graha: transit_graha,
        transit_sign: sign,
        sign_name: SIGN_NAMES[sign].to_string(),
        kakshya_index: kak,
        kakshya_lord: KAKSHYA_LORDS[kak].to_string(),
        benefic_in_kakshya: ((row.pav_mask[sign] >> kak) & 1) == 1,
        bav_score: row.bav_points[sign],
        sav_score: report.sav_points[sign],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tv1_ashtakavarga_bav_sav_shodhana_and_pinda_match_golden() {
        // TV1: Asc=Cn(3), Su=Sc(7), Mo=Aq(10), Ma=Ar(0), Me=Sc(7), Ju=Cn(3), Ve=Li(6), Sa=Cp(9)
        let tv1_signs = [7, 10, 0, 7, 3, 6, 9];
        let rep = compute_ashtakavarga_raw(2451545.0, tv1_signs, 3, &AshtakavargaConfig {
            include_lagna_bav: true,
            ..Default::default()
        });
        assert_eq!(rep.sav_total, 337);
        assert_eq!(rep.sav_points, [34, 33, 24, 30, 29, 32, 24, 27, 29, 24, 26, 25]);
        let sun = &rep.bav[0];
        assert_eq!(sun.bav_points, [6, 4, 2, 5, 3, 5, 4, 5, 5, 3, 3, 3]);
        assert_eq!(sun.total, 48);
        assert_eq!(sun.trikona_reduced, [3, 1, 0, 2, 0, 2, 2, 2, 2, 0, 1, 0]);
        assert_eq!(sun.ekadhipatya_reduced, [3, 0, 0, 2, 0, 2, 2, 2, 2, 0, 1, 0]);
        assert_eq!(sun.rashi_pinda, 98);
        assert_eq!(sun.graha_pinda, 83);
        assert_eq!(sun.shodhya_pinda, 181);

        assert_eq!(rep.bav[1].bav_points, [5, 6, 6, 3, 5, 4, 1, 3, 4, 5, 5, 2]);
        assert_eq!(rep.bav[2].bav_points, [7, 4, 1, 4, 3, 5, 2, 2, 3, 4, 1, 3]);
        assert_eq!(rep.bav[3].bav_points, [5, 5, 2, 6, 4, 4, 6, 5, 5, 4, 5, 3]);
        assert_eq!(rep.bav[4].bav_points, [4, 5, 4, 6, 6, 3, 4, 5, 5, 4, 5, 5]);
        assert_eq!(rep.bav[5].bav_points, [4, 5, 4, 3, 4, 6, 5, 4, 3, 3, 5, 6]);
        assert_eq!(rep.bav[6].bav_points, [3, 4, 5, 3, 4, 5, 2, 3, 4, 1, 2, 3]);
        assert_eq!(rep.lagna_bav.as_ref().unwrap().total, 49);

        // PAV mask parity check & Kakshya evaluation
        for row in &rep.bav {
            for s in 0..12 {
                assert_eq!(row.pav_mask[s].count_ones() as u8, row.bav_points[s]);
            }
        }
        let kak = eval_kakshya_transit(&rep, Graha::Sun, 2.0); // 2° Ari -> Saturn kakshya (0)
        assert_eq!(kak.kakshya_lord, "Saturn");
        assert!(kak.benefic_in_kakshya); // Saturn (9 Cp) +1 in Aries (4th from Cp) -> true
    }

    #[test]
    fn tv2_and_brihat_jataka_variant_match_golden() {
        // TV2: Asc=Ar(0), Su=Li(6), Mo=Ta(1), Ma=Cp(9), Me=Li(6), Ju=Cp(9), Ve=Sc(7), Sa=Li(6)
        let tv2_signs = [6, 1, 9, 6, 9, 7, 6];
        let rep = compute_ashtakavarga_raw(2451545.5, tv2_signs, 0, &AshtakavargaConfig::default());
        assert_eq!(rep.sav_total, 337);
        assert_eq!(rep.sav_points, [24, 24, 30, 34, 35, 26, 28, 26, 25, 26, 31, 28]);
        assert_eq!(rep.bav[0].bav_points, [4, 4, 5, 6, 4, 4, 5, 4, 1, 4, 4, 3]);

        // Brihat Jataka preserves totals (49, 52, 337)
        let bj = compute_ashtakavarga_raw(2451545.5, tv2_signs, 0, &AshtakavargaConfig {
            table: AshtakavargaTable::BrihatJatakaVarahamihira,
            ..Default::default()
        });
        assert_eq!(bj.bav[1].total, 49);
        assert_eq!(bj.bav[5].total, 52);
        assert_eq!(bj.sav_total, 337);

        // Ekadhipatya StandardEqualMin vs SubtractBothEmpty when unoccupied (Ta=6) > occupied (Li=2)
        let mut pts = [0u8; 12];
        pts[1] = 6; // Taurus empty
        pts[6] = 2; // Libra occupied
        let signs_only_libra = [6usize; 7];
        let std_out = ekadhipatya_shodhana(pts, &signs_only_libra, EkadhipatyaEmptyRule::StandardEqualMin);
        let sub_out = ekadhipatya_shodhana(pts, &signs_only_libra, EkadhipatyaEmptyRule::SubtractBothEmpty);
        assert_eq!(std_out[1], 2, "BPHS StandardEqualMin sets unoccupied Taurus to min(occupied Libra=2)");
        assert_eq!(sub_out[1], 4, "Raman SubtractBothEmpty sets unoccupied Taurus to 6 - 2 = 4");
    }
}
