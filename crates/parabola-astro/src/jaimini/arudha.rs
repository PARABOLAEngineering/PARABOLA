//! Jaimini Arudha Padas (AL, UL, A2..A12), Symmetric Rashi Drishti Bitmask, & Argala / Virodhargala.

use serde::{Deserialize, Serialize};

use crate::jaimini::{
    CharaKarakaConfig, Navagraha, compare_rashi_bala, select_swami_bala,
};
use crate::zodiac::SIGN_NAMES;

/// Symmetric 12-bit Jaimini Rashi Drishti aspect bitmask (`JUS 1.1.2-4`).
/// Movable aspects Fixed except adjacent; Fixed aspects Movable except adjacent; Dual aspects other Duals.
pub const RASHI_DRISHTI_MASK: [u16; 12] = [
    (1 << 4) | (1 << 7) | (1 << 10), // 0 Ari -> Leo, Sco, Aqu
    (1 << 3) | (1 << 6) | (1 << 9),  // 1 Tau -> Can, Lib, Cap
    (1 << 5) | (1 << 8) | (1 << 11), // 2 Gem -> Vir, Sag, Pis
    (1 << 1) | (1 << 7) | (1 << 10), // 3 Can -> Tau, Sco, Aqu
    (1 << 0) | (1 << 6) | (1 << 9),  // 4 Leo -> Ari, Lib, Cap
    (1 << 2) | (1 << 8) | (1 << 11), // 5 Vir -> Gem, Sag, Pis
    (1 << 1) | (1 << 4) | (1 << 10), // 6 Lib -> Tau, Leo, Aqu
    (1 << 0) | (1 << 3) | (1 << 9),  // 7 Sco -> Ari, Can, Cap
    (1 << 2) | (1 << 5) | (1 << 11), // 8 Sag -> Gem, Vir, Pis
    (1 << 1) | (1 << 4) | (1 << 7),  // 9 Cap -> Tau, Leo, Sco
    (1 << 0) | (1 << 3) | (1 << 6),  // 10 Aqu -> Ari, Can, Lib
    (1 << 2) | (1 << 5) | (1 << 8),  // 11 Pis -> Gem, Vir, Sag
];

#[inline]
pub fn rashi_drishti_signs(sign: usize) -> Vec<usize> {
    let m = RASHI_DRISHTI_MASK[sign % 12];
    (0..12).filter(|&s| ((m >> s) & 1) == 1).collect()
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ArudhaExceptionRule {
    #[default]
    ParasaraRathStandard,
    LiteralNoException,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ArgalaTieResolution {
    #[default]
    CountOnly,
    StrengthTieBreak,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum KetuReversalScope {
    #[default]
    KetuAsReferenceOnly,
    AnySignOccupiedByKetu,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ArudhaConfig {
    #[serde(default)]
    pub exception_rule: ArudhaExceptionRule,
    #[serde(default)]
    pub tie_resolution: ArgalaTieResolution,
    #[serde(default)]
    pub ketu_reversal: KetuReversalScope,
    #[serde(default)]
    pub strict_3rd_malefic_min_count_3: bool,
}

impl Default for ArudhaConfig {
    fn default() -> Self {
        Self {
            exception_rule: ArudhaExceptionRule::ParasaraRathStandard,
            tie_resolution: ArgalaTieResolution::CountOnly,
            ketu_reversal: KetuReversalScope::KetuAsReferenceOnly,
            strict_3rd_malefic_min_count_3: false,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ArudhaPadaEntry {
    pub house: u8,
    pub label: String,
    pub house_sign: usize,
    pub lord: Navagraha,
    pub lord_sign: usize,
    pub raw_sign: usize,
    pub sign: usize,
    pub sign_name: String,
    pub exception_applied: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ArgalaResolution {
    Unobstructed,
    Obstructed,
    SurvivesByStrength,
    None,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ArgalaEntry {
    pub kind: String,
    pub argala_house: u8,
    pub argala_sign: usize,
    pub argala_planets: Vec<Navagraha>,
    pub virodha_house: u8,
    pub virodha_sign: usize,
    pub virodha_planets: Vec<Navagraha>,
    pub resolution: ArgalaResolution,
    pub reversed_counting: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ArudhaReport {
    pub al_sign: usize,
    pub ul_sign: usize,
    pub padas: Vec<ArudhaPadaEntry>,
    pub argala_from_lagna: Vec<ArgalaEntry>,
    pub argala_from_ketu: Vec<ArgalaEntry>,
}

fn eval_argala_for_reference(
    ref_sign: usize,
    reverse: bool,
    lons: &[f64; 9],
    signs: &[usize; 9],
    kcfg: &CharaKarakaConfig,
    acfg: &ArudhaConfig,
) -> Vec<ArgalaEntry> {
    let shift = |h_1based: u8| -> usize {
        let off = (h_1based as usize).saturating_sub(1);
        if reverse {
            (ref_sign + 12 - off) % 12
        } else {
            (ref_sign + off) % 12
        }
    };
    let planets_in = |s: usize| -> Vec<Navagraha> {
        Navagraha::ALL.into_iter().filter(|g| signs[g.idx()] == s).collect()
    };

    const SPEC: [(&str, u8, u8); 4] = [
        ("Primary (Dhana)", 2, 12),
        ("Primary (Sukha)", 4, 10),
        ("Primary (Labha)", 11, 3),
        ("Secondary (Putra)", 5, 9),
    ];

    let mut out = Vec::with_capacity(5);
    for (kind, ah, vh) in SPEC {
        let asgn = shift(ah);
        let vsgn = shift(vh);
        let ap = planets_in(asgn);
        let vp = planets_in(vsgn);
        let na = ap.len();
        let nv = vp.len();
        let res = if na == 0 {
            ArgalaResolution::None
        } else if na > nv {
            ArgalaResolution::Unobstructed
        } else if na < nv {
            ArgalaResolution::Obstructed
        } else {
            match acfg.tie_resolution {
                ArgalaTieResolution::CountOnly => ArgalaResolution::Obstructed,
                ArgalaTieResolution::StrengthTieBreak => {
                    if compare_rashi_bala(asgn, vsgn, lons, signs, kcfg) == asgn {
                        ArgalaResolution::SurvivesByStrength
                    } else {
                        ArgalaResolution::Obstructed
                    }
                }
            }
        };
        out.push(ArgalaEntry {
            kind: kind.into(),
            argala_house: ah,
            argala_sign: asgn,
            argala_planets: ap,
            virodha_house: vh,
            virodha_sign: vsgn,
            virodha_planets: vp,
            resolution: res,
            reversed_counting: reverse,
        });
    }

    // 3rd-house Malefic Argala (unobstructed when malefics in 3rd meet threshold; JUS 1.1.8)
    let s3 = shift(3);
    let malefics_3: Vec<Navagraha> = planets_in(s3)
        .into_iter()
        .filter(|g| !g.is_natural_benefic())
        .collect();
    let min_req = if acfg.strict_3rd_malefic_min_count_3 { 3 } else { 1 };
    let res3 = if malefics_3.len() >= min_req {
        ArgalaResolution::Unobstructed
    } else {
        ArgalaResolution::None
    };
    out.push(ArgalaEntry {
        kind: "Vipareeta Malefic (3rd)".into(),
        argala_house: 3,
        argala_sign: s3,
        argala_planets: malefics_3,
        virodha_house: 0,
        virodha_sign: s3,
        virodha_planets: Vec::new(),
        resolution: res3,
        reversed_counting: reverse,
    });

    out
}

pub fn compute_arudhas_and_argala(
    lagna_sign: usize,
    lons: &[f64; 9],
    signs: &[usize; 9],
    kcfg: &CharaKarakaConfig,
    acfg: &ArudhaConfig,
) -> ArudhaReport {
    let mut padas = Vec::with_capacity(12);
    for h in 1u8..=12 {
        let h_sign = (lagna_sign + (h as usize) - 1) % 12;
        let lord = select_swami_bala(h_sign, lons, signs, kcfg);
        let l_sign = signs[lord.idx()];
        let d = (l_sign + 12 - h_sign) % 12;
        let raw_sign = (l_sign + d) % 12;
        let raw_offset = (2 * d) % 12;
        let (final_sign, exception_applied) = match acfg.exception_rule {
            ArudhaExceptionRule::ParasaraRathStandard if raw_offset == 0 || raw_offset == 6 => {
                ((raw_sign + 9) % 12, true)
            }
            _ => (raw_sign, false),
        };
        let label = match h {
            1 => "AL".to_string(),
            12 => "UL".to_string(),
            _ => format!("A{h}"),
        };
        padas.push(ArudhaPadaEntry {
            house: h,
            label,
            house_sign: h_sign,
            lord,
            lord_sign: l_sign,
            raw_sign,
            sign: final_sign,
            sign_name: SIGN_NAMES[final_sign].to_string(),
            exception_applied,
        });
    }

    let al_sign = padas[0].sign;
    let ul_sign = padas[11].sign;
    let ketu_sign = signs[Navagraha::Ketu.idx()];
    let rev_lagna = acfg.ketu_reversal == KetuReversalScope::AnySignOccupiedByKetu && ketu_sign == lagna_sign;

    ArudhaReport {
        al_sign,
        ul_sign,
        padas,
        argala_from_lagna: eval_argala_for_reference(lagna_sign, rev_lagna, lons, signs, kcfg, acfg),
        argala_from_ketu: eval_argala_for_reference(ketu_sign, true, lons, signs, kcfg, acfg),
    }
}
