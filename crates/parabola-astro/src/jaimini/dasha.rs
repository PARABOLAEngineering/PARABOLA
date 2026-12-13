//! Jaimini Rashi Dasha Systems: Chara, Narayana, Sthira (96y), and Shoola / Niryana Shoola (108y).
//! Never applies Nakshatra birth-balance clipping; returns exact calendar spans using DashaYearBasis.

use serde::{Deserialize, Serialize};

use crate::dasha::{DashaYearBasis, jd_to_iso_utc};
use crate::jaimini::{
    CharaKarakaConfig, Navagraha, compare_rashi_bala, select_swami_bala,
};
use crate::zodiac::SIGN_NAMES;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum JaiminiDashaKind {
    #[default]
    Chara,
    Narayana,
    Sthira,
    Shoola,
    NiryanaShoola,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum JaiminiDashaSchool {
    #[default]
    KnRao,
    ParasaraNarasimha,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct JaiminiDashaConfig {
    #[serde(default)]
    pub kind: JaiminiDashaKind,
    #[serde(default)]
    pub school: JaiminiDashaSchool,
    #[serde(default = "default_basis")]
    pub year_basis: DashaYearBasis,
}

fn default_basis() -> DashaYearBasis {
    DashaYearBasis::Tropical3652422
}

impl Default for JaiminiDashaConfig {
    fn default() -> Self {
        Self {
            kind: JaiminiDashaKind::Chara,
            school: JaiminiDashaSchool::KnRao,
            year_basis: DashaYearBasis::Tropical3652422,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct JaiminiAntardashaPeriod {
    pub sign: usize,
    pub sign_name: String,
    pub start_jd: f64,
    pub end_jd: f64,
    pub start_utc: String,
    pub end_utc: String,
    pub months: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct JaiminiDashaPeriod {
    pub cycle: u8,
    pub sign: usize,
    pub sign_name: String,
    pub years: u8,
    pub start_jd: f64,
    pub end_jd: f64,
    pub start_utc: String,
    pub end_utc: String,
    pub antardashas: Vec<JaiminiAntardashaPeriod>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct JaiminiDashaResult {
    pub kind: JaiminiDashaKind,
    pub school: JaiminiDashaSchool,
    pub seed_sign: usize,
    pub seed_sign_name: String,
    pub periods: Vec<JaiminiDashaPeriod>,
}

/// Jaimini Odd-Footed vs Even-Footed Rashi classification (`JUS 1.1` / BPHS Ch. 46):
/// `Ar, Ta, Ge, Li, Sc, Sg` = true; `Cn, Le, Vi, Cp, Aq, Pi` = false.
#[inline]
pub const fn is_odd_footed(sign: usize) -> bool {
    matches!(sign % 12, 0 | 1 | 2 | 6 | 7 | 8)
}

fn rashi_duration_years(
    sign: usize,
    lons: &[f64; 9],
    signs: &[usize; 9],
    kcfg: &CharaKarakaConfig,
    school: JaiminiDashaSchool,
) -> u8 {
    let s = sign % 12;
    let lord = select_swami_bala(s, lons, signs, kcfg);
    let ls = signs[lord.idx()];
    if ls == s {
        return 12;
    }
    let count = if is_odd_footed(s) {
        (ls + 12 - s) % 12
    } else {
        (s + 12 - ls) % 12
    };
    let mut y = count as i32;
    if school == JaiminiDashaSchool::ParasaraNarasimha {
        if ls == lord.exalt_sign(kcfg.node_exalt_rule) {
            y += 1;
        } else if ls == lord.debil_sign(kcfg.node_exalt_rule) {
            y -= 1;
        }
        y = y.clamp(0, 12);
    }
    y as u8
}

fn narayana_sequence(
    seed: usize,
    dir_fwd: bool,
    signs: &[usize; 9],
) -> Vec<usize> {
    let saturn_in_seed = signs[Navagraha::Saturn.idx()] == seed;
    let step = if saturn_in_seed {
        1isize
    } else {
        match seed % 3 {
            0 => 1,  // Movable: +1
            1 => 5,  // Fixed: +5
            _ => 3,  // Dual: Kendra triads/quads below
        }
    };
    if step == 3 {
        // Dual signs advance by relative offsets: +0, +4, +8, +9, +1, +5, +6, +10, +2, +3, +7, +11
        const DUAL_OFFSETS: [usize; 12] = [0, 4, 8, 9, 1, 5, 6, 10, 2, 3, 7, 11];
        DUAL_OFFSETS
            .iter()
            .map(|&off| if dir_fwd { (seed + off) % 12 } else { (seed + 12 - off) % 12 })
            .collect()
    } else {
        let sgn = if dir_fwd { 1isize } else { -1isize };
        (0..12)
            .map(|k| ((seed as isize + sgn * (k as isize) * step).rem_euclid(12)) as usize)
            .collect()
    }
}

pub fn compute_jaimini_dasha(
    birth_jd_ut: f64,
    lagna_sign: usize,
    lons: &[f64; 9],
    signs: &[usize; 9],
    kcfg: &CharaKarakaConfig,
    dcfg: &JaiminiDashaConfig,
) -> JaiminiDashaResult {
    let dpy = dcfg.year_basis.days_per_year();
    let lagna = lagna_sign % 12;

    let (seed, sign_seq, fixed_years): (usize, Vec<usize>, Option<Vec<u8>>) = match dcfg.kind {
        JaiminiDashaKind::Chara => {
            let dir = if is_odd_footed((lagna + 8) % 12) { 1isize } else { -1isize };
            let seq = (0..12).map(|k| ((lagna as isize + dir * k as isize).rem_euclid(12)) as usize).collect();
            (lagna, seq, None)
        }
        JaiminiDashaKind::Narayana => {
            let seed = compare_rashi_bala(lagna, (lagna + 6) % 12, lons, signs, kcfg);
            let mut dir_fwd = is_odd_footed((seed + 8) % 12);
            if signs[Navagraha::Saturn.idx()] == seed {
                dir_fwd = true;
            } else if signs[Navagraha::Ketu.idx()] == seed {
                dir_fwd = !dir_fwd;
            }
            let seq = narayana_sequence(seed, dir_fwd, signs);
            (seed, seq, None)
        }
        JaiminiDashaKind::Sthira => {
            let seed = compare_rashi_bala(lagna, (lagna + 6) % 12, lons, signs, kcfg);
            let dir_fwd = is_odd_footed((seed + 8) % 12);
            let seq: Vec<usize> = (0..12)
                .map(|k| if dir_fwd { (seed + k) % 12 } else { (seed + 12 - k) % 12 })
                .collect();
            let yrs = seq.iter().map(|&s| match s % 3 { 0 => 7, 1 => 8, _ => 9 }).collect();
            (seed, seq, Some(yrs))
        }
        JaiminiDashaKind::Shoola => {
            let seed = compare_rashi_bala(lagna, (lagna + 6) % 12, lons, signs, kcfg);
            let seq = (0..12).map(|k| (seed + k) % 12).collect();
            (seed, seq, Some(vec![9; 12]))
        }
        JaiminiDashaKind::NiryanaShoola => {
            let seed = compare_rashi_bala((lagna + 1) % 12, (lagna + 7) % 12, lons, signs, kcfg);
            let dir = if is_odd_footed(seed) { 1isize } else { -1isize };
            let seq = (0..12).map(|k| ((seed as isize + dir * k as isize).rem_euclid(12)) as usize).collect();
            (seed, seq, Some(vec![9; 12]))
        }
    };

    let mut periods = Vec::with_capacity(24);
    let mut cursor = birth_jd_ut;
    let cycles = if matches!(dcfg.kind, JaiminiDashaKind::Chara | JaiminiDashaKind::Narayana) { 2 } else { 1 };
    for cyc in 1..=cycles {
        for (idx, &s) in sign_seq.iter().enumerate() {
            let yrs = if let Some(ref f) = fixed_years {
                f[idx]
            } else {
                let y1 = rashi_duration_years(s, lons, signs, kcfg, dcfg.school);
                if cyc == 1 { y1 } else { 12u8.saturating_sub(y1) }
            };
            let span_days = (yrs as f64) * dpy;
            let end_jd = cursor + span_days;
            let ad_span = span_days / 12.0;
            let ad_dir: isize = if is_odd_footed(s) { 1 } else { -1 };
            let ad_start_sign = if dcfg.kind == JaiminiDashaKind::Narayana {
                let stronger = compare_rashi_bala(s, (s + 6) % 12, lons, signs, kcfg);
                let ld = select_swami_bala(stronger, lons, signs, kcfg);
                signs[ld.idx()]
            } else {
                (s as isize + ad_dir).rem_euclid(12) as usize
            };
            let mut ads = Vec::with_capacity(12);
            let mut ad_cur = cursor;
            for ak in 0..12 {
                let ad_s = ((ad_start_sign as isize + ad_dir * (ak as isize)).rem_euclid(12)) as usize;
                let ad_end = if ak == 11 { end_jd } else { cursor + ((ak + 1) as f64) * ad_span };
                ads.push(JaiminiAntardashaPeriod {
                    sign: ad_s,
                    sign_name: SIGN_NAMES[ad_s].to_string(),
                    start_jd: ad_cur,
                    end_jd: ad_end,
                    start_utc: jd_to_iso_utc(ad_cur),
                    end_utc: jd_to_iso_utc(ad_end),
                    months: yrs as f64,
                });
                ad_cur = ad_end;
            }
            periods.push(JaiminiDashaPeriod {
                cycle: cyc as u8,
                sign: s,
                sign_name: SIGN_NAMES[s].to_string(),
                years: yrs,
                start_jd: cursor,
                end_jd,
                start_utc: jd_to_iso_utc(cursor),
                end_utc: jd_to_iso_utc(end_jd),
                antardashas: ads,
            });
            cursor = end_jd;
        }
    }

    JaiminiDashaResult {
        kind: dcfg.kind,
        school: dcfg.school,
        seed_sign: seed,
        seed_sign_name: SIGN_NAMES[seed].to_string(),
        periods,
    }
}
