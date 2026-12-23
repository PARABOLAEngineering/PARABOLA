//! Jaimini Chara Karakas (7 vs 8), Sthira Karakas, Swami Bala, Rashi Bala, Karakamsa & Svamsa.

use laminar_one::geom::{mod_360, varga_longitude};
use serde::{Deserialize, Serialize};

use crate::jaimini::{Navagraha, RASHI_DRISHTI_MASK};
use crate::zodiac::SIGN_NAMES;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CharaKarakaProfile {
    #[default]
    KnRaoSevenFixed,
    SanjayRathEightFixed,
    NarasimhaRaoDynamic,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TieGranularity {
    SameIntegerDegree,
    #[default]
    SameArcMinute,
    SameArcSecond,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CoLordSelection {
    #[default]
    SwamiBalaDual,
    SingleLordClassicalOnly,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RahuKetuExaltRule {
    #[default]
    ParashariTauSco,
    RathGemSag,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum JaiminiDignityTier {
    Debilitated = 0,
    Neutral = 1,
    Own = 2,
    Exalted = 3,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CharaKarakaConfig {
    #[serde(default)]
    pub profile: CharaKarakaProfile,
    #[serde(default)]
    pub tie_granularity: TieGranularity,
    #[serde(default)]
    pub co_lord_mode: CoLordSelection,
    #[serde(default)]
    pub node_exalt_rule: RahuKetuExaltRule,
    #[serde(default)]
    pub use_rath_degree_tie_rules: bool,
}

impl Default for CharaKarakaConfig {
    fn default() -> Self {
        Self {
            profile: CharaKarakaProfile::KnRaoSevenFixed,
            tie_granularity: TieGranularity::SameArcMinute,
            co_lord_mode: CoLordSelection::SwamiBalaDual,
            node_exalt_rule: RahuKetuExaltRule::ParashariTauSco,
            use_rath_degree_tie_rules: true,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CharaKarakaEntry {
    pub role: String,
    pub graha: Navagraha,
    pub raw_deg_in_sign: f64,
    pub effective_deg: f64,
    pub sign: usize,
    pub sign_name: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SthiraKarakaEntry {
    pub role: String,
    pub graha: Navagraha,
    pub note: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KarakamsaSvamsaReport {
    pub ak_graha: Navagraha,
    pub ak_raw_lon: f64,
    pub ak_d9_sign: usize,
    pub ak_d9_sign_name: String,
    pub karakamsa_sign_in_d1: usize,
    pub svamsa_lagna_sign_in_d9: usize,
    pub ishta_devata_sign_in_d9: usize,
    pub ishta_devata_lords: Vec<Navagraha>,
}

const ROLES_7: [&str; 7] = ["AK", "AmK", "BK", "MK", "PK", "GK", "DK"];
const ROLES_8: [&str; 8] = ["AK", "AmK", "BK", "MK", "PiK", "PK", "GK", "DK"];

#[inline]
pub fn karaka_effective_deg(g: Navagraha, lon: f64) -> f64 {
    let d = mod_360(lon) % 30.0;
    if g == Navagraha::Rahu {
        30.0 - d
    } else {
        d
    }
}

fn degree_bucket(eff_deg: f64, gran: TieGranularity) -> u64 {
    match gran {
        TieGranularity::SameIntegerDegree => eff_deg.floor() as u64,
        TieGranularity::SameArcMinute => (eff_deg * 60.0).floor() as u64,
        TieGranularity::SameArcSecond => (eff_deg * 3600.0).floor() as u64,
    }
}

fn sthira_karaka_table(signs: &[usize; 9], rule: RahuKetuExaltRule) -> Vec<SthiraKarakaEntry> {
    let pick_stronger = |a: Navagraha, b: Navagraha| {
        if a.jaimini_dignity(signs[a.idx()], rule) >= b.jaimini_dignity(signs[b.idx()], rule) { a } else { b }
    };
    vec![
        SthiraKarakaEntry { role: "PiK".into(), graha: pick_stronger(Navagraha::Sun, Navagraha::Venus), note: "Stronger of Sun/Venus (JUS 1.1.19)".into() },
        SthiraKarakaEntry { role: "MK".into(), graha: pick_stronger(Navagraha::Moon, Navagraha::Mars), note: "Stronger of Moon/Mars".into() },
        SthiraKarakaEntry { role: "BK".into(), graha: Navagraha::Mars, note: "Mars (Fixed Younger Siblings)".into() },
        SthiraKarakaEntry { role: "PK".into(), graha: Navagraha::Jupiter, note: "Jupiter (Fixed Children)".into() },
        SthiraKarakaEntry { role: "GK".into(), graha: Navagraha::Mercury, note: "Mercury (Fixed Kinsmen)".into() },
        SthiraKarakaEntry { role: "DK".into(), graha: Navagraha::Venus, note: "Venus (Fixed Spouse)".into() },
        SthiraKarakaEntry { role: "JBK".into(), graha: Navagraha::Saturn, note: "Saturn (Fixed Elder Siblings)".into() },
    ]
}

/// Naisargika (natural) karakas, BPHS ch. 3/32: what each graha signifies in every chart.
pub const NAISARGIKA_KARAKAS: [(Navagraha, &str); 9] = [
    (Navagraha::Sun, "Soul, father, vitality, authority, the king"),
    (Navagraha::Moon, "Mind, mother, emotions, the public"),
    (Navagraha::Mars, "Strength, courage, younger siblings, land, energy"),
    (Navagraha::Mercury, "Speech, intellect, learning, trade, maternal uncles"),
    (Navagraha::Jupiter, "Wisdom, wealth, children, teachers, dharma"),
    (Navagraha::Venus, "Spouse, love, pleasures, vehicles, arts"),
    (Navagraha::Saturn, "Longevity, sorrow, servants, discipline, old age"),
    (Navagraha::Rahu, "Foreign things, obsession, the maternal grandfather"),
    (Navagraha::Ketu, "Liberation (moksha), detachment, the paternal grandfather"),
];

/// Bhava karakas (house significators), BPHS ch. 32 and Phaladeepika ch. 15; index 0 = 1st house.
pub const BHAVA_KARAKAS: [(&[Navagraha], &str); 12] = [
    (&[Navagraha::Sun], "Self, body, vitality"),
    (&[Navagraha::Jupiter], "Wealth, family, speech"),
    (&[Navagraha::Mars], "Younger siblings, courage"),
    (&[Navagraha::Moon, Navagraha::Mercury], "Mother, home, education"),
    (&[Navagraha::Jupiter], "Children, intelligence"),
    (&[Navagraha::Mars, Navagraha::Saturn], "Enemies, disease, debts"),
    (&[Navagraha::Venus], "Spouse, partnerships"),
    (&[Navagraha::Saturn], "Longevity"),
    (&[Navagraha::Jupiter, Navagraha::Sun], "Fortune, father, dharma"),
    (&[Navagraha::Sun, Navagraha::Mercury, Navagraha::Jupiter, Navagraha::Saturn], "Career, karma"),
    (&[Navagraha::Jupiter], "Gains, elder siblings"),
    (&[Navagraha::Saturn], "Losses, liberation"),
];

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NaisargikaKarakaEntry {
    pub graha: Navagraha,
    pub signifies: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BhavaKarakaEntry {
    pub house: usize,
    pub grahas: Vec<Navagraha>,
    pub signifies: String,
}

pub fn naisargika_karakas() -> Vec<NaisargikaKarakaEntry> {
    NAISARGIKA_KARAKAS.iter().map(|(g, s)| NaisargikaKarakaEntry { graha: *g, signifies: (*s).into() }).collect()
}

pub fn bhava_karakas() -> Vec<BhavaKarakaEntry> {
    BHAVA_KARAKAS
        .iter()
        .enumerate()
        .map(|(i, (gs, s))| BhavaKarakaEntry { house: i + 1, grahas: gs.to_vec(), signifies: (*s).into() })
        .collect()
}

pub fn compute_chara_karakas(
    _lagna_sign: usize,
    lons: &[f64; 9],
    signs: &[usize; 9],
    cfg: &CharaKarakaConfig,
) -> (Vec<CharaKarakaEntry>, Vec<SthiraKarakaEntry>, KarakamsaSvamsaReport) {
    let mut cands: Vec<(Navagraha, f64)> = Navagraha::SEVEN
        .into_iter()
        .map(|g| (g, karaka_effective_deg(g, lons[g.idx()])))
        .collect();

    let has_tie = cands.iter().enumerate().any(|(i, a)| {
        cands[i + 1..]
            .iter()
            .any(|b| degree_bucket(a.1, cfg.tie_granularity) == degree_bucket(b.1, cfg.tie_granularity))
    });

    let use_8 = match cfg.profile {
        CharaKarakaProfile::KnRaoSevenFixed => false,
        CharaKarakaProfile::SanjayRathEightFixed => true,
        CharaKarakaProfile::NarasimhaRaoDynamic => has_tie,
    };
    if use_8 {
        cands.push((Navagraha::Rahu, karaka_effective_deg(Navagraha::Rahu, lons[Navagraha::Rahu.idx()])));
    }

    cands.sort_by(|a, b| {
        b.1.partial_cmp(&a.1)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| a.0.naisargika_tie_rank().cmp(&b.0.naisargika_tie_rank()))
    });

    let role_list: &[&str] = if use_8 { &ROLES_8 } else { &ROLES_7 };
    let entries: Vec<CharaKarakaEntry> = cands
        .into_iter()
        .enumerate()
        .map(|(i, (g, eff))| {
            let s = signs[g.idx()];
            CharaKarakaEntry {
                role: role_list.get(i).copied().unwrap_or("CK").to_string(),
                graha: g,
                raw_deg_in_sign: mod_360(lons[g.idx()]) % 30.0,
                effective_deg: eff,
                sign: s,
                sign_name: SIGN_NAMES[s].to_string(),
            }
        })
        .collect();

    // Sthira karakas are fixed significators; they apply under every chara-karaka scheme.
    let sthira = sthira_karaka_table(signs, cfg.node_exalt_rule);

    // Karakamsa & Svamsa MUST use AK's RAW longitude (never invert Rahu!)
    let ak_graha = entries[0].graha;
    let ak_raw = mod_360(lons[ak_graha.idx()]);
    let ak_d9 = varga_longitude(ak_raw, 9).sign_index() as usize % 12;
    let ishta_sign = (ak_d9 + 11) % 12; // 12th from Svamsa in D9
    let d9_lons: [f64; 9] = std::array::from_fn(|i| varga_longitude(mod_360(lons[i]), 9).deg);
    let d9_signs: [usize; 9] = std::array::from_fn(|i| (d9_lons[i] / 30.0).floor() as usize % 12);
    let mut ishta_lords: Vec<Navagraha> = Navagraha::ALL
        .into_iter()
        .filter(|g| d9_signs[g.idx()] == ishta_sign)
        .collect();
    if ishta_lords.is_empty() {
        ishta_lords.push(select_swami_bala(ishta_sign, &d9_lons, &d9_signs, cfg));
    }

    let ks = KarakamsaSvamsaReport {
        ak_graha,
        ak_raw_lon: ak_raw,
        ak_d9_sign: ak_d9,
        ak_d9_sign_name: SIGN_NAMES[ak_d9].to_string(),
        karakamsa_sign_in_d1: ak_d9,
        svamsa_lagna_sign_in_d9: ak_d9,
        ishta_devata_sign_in_d9: ishta_sign,
        ishta_devata_lords: ishta_lords,
    };

    (entries, sthira, ks)
}

#[inline]
fn sign_co_occupants(sign: usize, self_g: Navagraha, signs: &[usize; 9]) -> usize {
    Navagraha::ALL
        .into_iter()
        .filter(|&g| g != self_g && signs[g.idx()] == sign)
        .count()
}

#[inline]
fn benefics_and_dispositor_rashi_drishti_with_co(
    sign: usize,
    primary_lord: Navagraha,
    co_lord: Option<Navagraha>,
    signs: &[usize; 9],
) -> usize {
    let mask = RASHI_DRISHTI_MASK[sign % 12];
    let mut seen = [false; 9];
    let mut count = 0usize;
    for opt_g in [Some(Navagraha::Jupiter), Some(Navagraha::Mercury), Some(primary_lord), co_lord] {
        if let Some(g) = opt_g {
            if !seen[g.idx()] {
                seen[g.idx()] = true;
                let s = signs[g.idx()];
                if s == sign || ((mask >> s) & 1 == 1) {
                    count += 1;
                }
            }
        }
    }
    count
}

#[inline]
fn benefics_and_dispositor_rashi_drishti(sign: usize, active_lord: Navagraha, signs: &[usize; 9]) -> usize {
    benefics_and_dispositor_rashi_drishti_with_co(sign, active_lord, None, signs)
}

#[inline]
const fn swami_co_lord(sign: usize, co_mode: CoLordSelection) -> Option<Navagraha> {
    if matches!(co_mode, CoLordSelection::SingleLordClassicalOnly) {
        return None;
    }
    match sign % 12 {
        7 => Some(Navagraha::Ketu),
        10 => Some(Navagraha::Rahu),
        _ => None,
    }
}

#[inline]
const fn select_primary_lord_no_dual(sign: usize) -> Navagraha {
    match sign % 12 {
        0 | 7 => Navagraha::Mars,
        1 | 6 => Navagraha::Venus,
        2 | 5 => Navagraha::Mercury,
        3 => Navagraha::Moon,
        4 => Navagraha::Sun,
        8 | 11 => Navagraha::Jupiter,
        _ => Navagraha::Saturn,
    }
}

/// Resolves the active Jaimini sign lord via Dual-Lordship Swami Bala cascade
/// (`Ma/Ke` for Scorpio, `Sa/Ra` for Aquarius), or forces `Ma/Sa` under `SingleLordClassicalOnly`.
pub fn select_swami_bala(
    sign: usize,
    lons: &[f64; 9],
    signs: &[usize; 9],
    cfg: &CharaKarakaConfig,
) -> Navagraha {
    let s = sign % 12;
    let pair = match s {
        7 => (Navagraha::Mars, Navagraha::Ketu),
        10 => (Navagraha::Saturn, Navagraha::Rahu),
        _ => return select_primary_lord_no_dual(s),
    };
    if cfg.co_lord_mode == CoLordSelection::SingleLordClassicalOnly {
        return pair.0;
    }
    let (a, b) = pair;
    let sa = signs[a.idx()];
    let sb = signs[b.idx()];
    if sa == s && sb != s {
        return b; // Outside lord prevails
    }
    if sb == s && sa != s {
        return a;
    }
    if sa == s && sb == s {
        return a;
    }

    // Rule 1: More co-occupants
    let ca = sign_co_occupants(sa, a, signs);
    let cb = sign_co_occupants(sb, b, signs);
    if ca != cb {
        return if ca > cb { a } else { b };
    }

    // Rule 2: Jup/Mer/Dispositor of the occupied sign Rashi Drishti count (Rath/NR)
    if cfg.use_rath_degree_tie_rules {
        let disp_a = select_primary_lord_no_dual(sa);
        let disp_b = select_primary_lord_no_dual(sb);
        let co_a = swami_co_lord(sa, cfg.co_lord_mode);
        let co_b = swami_co_lord(sb, cfg.co_lord_mode);
        let ra = benefics_and_dispositor_rashi_drishti_with_co(sa, disp_a, co_a, signs);
        let rb = benefics_and_dispositor_rashi_drishti_with_co(sb, disp_b, co_b, signs);
        if ra != rb {
            return if ra > rb { a } else { b };
        }
    }

    // Rule 3: Dignity tier
    let da = a.jaimini_dignity(sa, cfg.node_exalt_rule);
    let db = b.jaimini_dignity(sb, cfg.node_exalt_rule);
    if da != db {
        return if da > db { a } else { b };
    }

    // Rule 4: Modality strength Dual(2) > Fixed(1) > Movable(0)
    let mod_score = |sig: usize| match sig % 3 { 2 => 2, 1 => 1, _ => 0 };
    let ma = mod_score(sa);
    let mb = mod_score(sb);
    if ma != mb {
        return if ma > mb { a } else { b };
    }

    // Rule 5: Degree comparison (inverted Rahu/Ketu in Rath/NR only)
    let node_deg = |g: Navagraha, lon: f64| {
        let d = mod_360(lon) % 30.0;
        if cfg.use_rath_degree_tie_rules && matches!(g, Navagraha::Rahu | Navagraha::Ketu) {
            30.0 - d
        } else {
            d
        }
    };
    let deg_a = node_deg(a, lons[a.idx()]);
    let deg_b = node_deg(b, lons[b.idx()]);
    if deg_b > deg_a { b } else { a }
}

/// Compares Jaimini Rashi Bala of sign `a` vs `b`; returns stronger sign index (`a` or `b`).
pub fn compare_rashi_bala(
    a: usize,
    b: usize,
    lons: &[f64; 9],
    signs: &[usize; 9],
    cfg: &CharaKarakaConfig,
) -> usize {
    let sa = a % 12;
    let sb = b % 12;
    let occ_a = Navagraha::ALL.into_iter().filter(|g| signs[g.idx()] == sa).count();
    let occ_b = Navagraha::ALL.into_iter().filter(|g| signs[g.idx()] == sb).count();
    if occ_a != occ_b {
        return if occ_a > occ_b { sa } else { sb };
    }
    let la = select_swami_bala(sa, lons, signs, cfg);
    let lb = select_swami_bala(sb, lons, signs, cfg);
    let asp_a = benefics_and_dispositor_rashi_drishti(sa, la, signs);
    let asp_b = benefics_and_dispositor_rashi_drishti(sb, lb, signs);
    if asp_a != asp_b {
        return if asp_a > asp_b { sa } else { sb };
    }
    let max_dignity_in = |s: usize, lord: Navagraha| -> JaiminiDignityTier {
        let mut best = lord.jaimini_dignity(signs[lord.idx()], cfg.node_exalt_rule);
        for g in Navagraha::ALL {
            if signs[g.idx()] == s {
                let d = g.jaimini_dignity(s, cfg.node_exalt_rule);
                if d > best { best = d; }
            }
        }
        best
    };
    let dig_a = max_dignity_in(sa, la);
    let dig_b = max_dignity_in(sb, lb);
    if dig_a != dig_b {
        return if dig_a > dig_b { sa } else { sb };
    }
    let mod_score = |sig: usize| match sig % 3 { 2 => 2, 1 => 1, _ => 0 };
    let ma = mod_score(sa);
    let mb = mod_score(sb);
    if ma != mb {
        return if ma > mb { sa } else { sb };
    }
    if karaka_effective_deg(la, lons[la.idx()]) >= karaka_effective_deg(lb, lons[lb.idx()]) {
        sa
    } else {
        sb
    }
}

#[cfg(test)]
mod chart_badge_tests {
    use crate::analysis::compute_full_chart_analysis_with_options;

    #[test]
    fn every_chart_names_its_karakas_in_tropical_and_sidereal_alike() {
        let trop = compute_full_chart_analysis_with_options(2451545.0, 40.71, -74.01, "P", None, None, &[], None).unwrap();
        let sid = compute_full_chart_analysis_with_options(2451545.0, 40.71, -74.01, "P", Some(1), None, &[], None).unwrap();
        assert_eq!(trop.chara_karakas.len(), 7);
        assert_eq!(trop.chara_karakas[0].0, "AK");
        assert_eq!(trop.chara_karakas[6].0, "DK");
        assert_eq!(trop.chara_karakas, sid.chara_karakas, "tropical charts rank on Lahiri sidereal degrees");
    }

    #[test]
    fn eight_karaka_scheme_ranks_the_node_and_keeps_the_planets_in_order() {
        let c = compute_full_chart_analysis_with_options(2451545.0, 40.71, -74.01, "P", Some(1), None, &[], None).unwrap();
        let roles: Vec<&str> = c.chara_karakas8.iter().map(|(r, _)| r.as_str()).collect();
        assert_eq!(roles, ["AK", "AmK", "BK", "MK", "PiK", "PK", "GK", "DK"]);
        assert!(c.chara_karakas8.iter().any(|(_, n)| n.ends_with("Node")), "{:?}", c.chara_karakas8);
        let planets8: Vec<&String> = c.chara_karakas8.iter().map(|(_, n)| n).filter(|n| !n.ends_with("Node")).collect();
        let planets7: Vec<&String> = c.chara_karakas.iter().map(|(_, n)| n).collect();
        assert_eq!(planets8, planets7);
    }
}
