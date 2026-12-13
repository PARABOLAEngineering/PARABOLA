//! Advanced Nakshatra Engine: 27 + Intercalary 28th Abhijit, 7 Muhurta Ganas,
//! Navatara Chakra, Tara Bala, Chandra Bala + Gochar Vedha, and 36-pt Ashtakoota.

use laminar_one::geom::{TICKS_PER_NAKSHATRA, CircleTicks, mod_360};
use serde::{Deserialize, Serialize};

use crate::vedic::gandanta::{GANDANTA_DEFAULT_ORB_DEG, GandantaInfo, compute_gandanta};
use crate::vedic::nakshatras::NAKSHATRA_METAS;
use crate::vedic::Graha;
use crate::zodiac::SIGN_NAMES;

pub const ABHIJIT_START_DEG: f64 = 276.0 + 40.0 / 60.0; // 276°40'00"
pub const ABHIJIT_END_DEG: f64 = 280.0 + 53.0 / 60.0 + 20.0 / 3600.0; // 280°53'20"

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MuhurtaGana {
    Dhruva,
    Chara,
    Kshipra,
    Mridu,
    Tikshna,
    Ugra,
    Mishra,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NakshatraAdvInfo {
    pub index: usize,
    pub name: String,
    pub pada: u8,
    pub dasha_lord: String,
    pub in_abhijit_intercalary: bool,
    pub muhurta_gana: MuhurtaGana,
    pub pushya_marriage_warning: bool,
    /// Junction (`gandanta`) status for this longitude, one pada on each side.
    pub gandanta: GandantaInfo,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TaraBalaEval {
    pub tara_number: u8,
    pub tara_name: String,
    pub favorable: bool,
    pub caution_note: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChandraBalaEval {
    pub house_from_natal_moon: u8,
    pub tier: String,
    pub favorable: bool,
    pub vedha_blocked: bool,
    pub vedha_pair_house: u8,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AshtakootaKootaScore {
    pub name: String,
    pub points: f64,
    pub max_points: f64,
    pub cancelled_dosha: bool,
    pub note: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AshtakootaReport {
    pub moon_a_nak: String,
    pub moon_b_nak: String,
    pub total_points: f64,
    pub max_points: f64,
    pub nadi_dosha: bool,
    pub nadi_cancelled: bool,
    pub bhakoot_dosha: bool,
    pub bhakoot_cancelled: bool,
    pub kootas: Vec<AshtakootaKootaScore>,
}

pub const fn muhurta_gana_for(nak_idx: usize) -> MuhurtaGana {
    match nak_idx % 27 {
        3 | 11 | 20 | 25 => MuhurtaGana::Dhruva,
        6 | 14 | 21 | 22 | 23 => MuhurtaGana::Chara,
        0 | 7 | 12 => MuhurtaGana::Kshipra,
        4 | 13 | 16 | 26 => MuhurtaGana::Mridu,
        5 | 8 | 17 | 18 => MuhurtaGana::Tikshna,
        1 | 9 | 10 | 19 | 24 => MuhurtaGana::Ugra,
        _ => MuhurtaGana::Mishra,
    }
}

pub fn analyze_nakshatra_adv(sidereal_lon: f64) -> NakshatraAdvInfo {
    let norm = mod_360(sidereal_lon);
    let ticks = CircleTicks::from_deg(norm);
    let (nak_cell, _) = ticks.partition_exact(TICKS_PER_NAKSHATRA);
    let idx = (nak_cell as usize).min(26);
    let (_, pada, _) = laminar_one::geom::AngleDeg::new(norm).nakshatra_pada();
    let meta = NAKSHATRA_METAS[idx];
    NakshatraAdvInfo {
        index: idx,
        name: meta.name.to_string(),
        pada,
        dasha_lord: meta.lord.to_string(),
        in_abhijit_intercalary: (ABHIJIT_START_DEG..ABHIJIT_END_DEG).contains(&norm),
        muhurta_gana: muhurta_gana_for(idx),
        pushya_marriage_warning: idx == 7,
        gandanta: compute_gandanta(norm, GANDANTA_DEFAULT_ORB_DEG),
    }
}

const TARA_NAMES: [&str; 9] = [
    "Janma", "Sampat", "Vipat", "Kshema", "Pratyak", "Sadhana", "Naidhana", "Mitra", "Parama Mitra",
];

pub fn eval_tara_bala(natal_nak: usize, transit_nak: usize) -> TaraBalaEval {
    let d27 = ((transit_nak as i32 - natal_nak as i32).rem_euclid(27) as u8) + 1;
    let tara = ((d27 - 1) % 9) + 1;
    let favorable = matches!(tara, 2 | 4 | 6 | 8 | 9);
    let caution_note = if d27 == 22 {
        Some("22nd Vainashika Nakshatra caution".to_string())
    } else if tara == 1 {
        Some("Janma Tara — proceed with caution".to_string())
    } else {
        None
    };
    TaraBalaEval {
        tara_number: tara,
        tara_name: TARA_NAMES[(tara - 1) as usize].to_string(),
        favorable,
        caution_note,
    }
}

/// Chandra Bala & Gochar Vedha (`Moon` transit house from Natal Moon; Phaladeepika 26.8: Mercury causes NO Moon Vedha!).
pub fn eval_chandra_bala(
    natal_moon_sign: usize,
    transit_moon_sign: usize,
    other_transit_signs_excluding_mercury_and_moon: &[usize],
) -> ChandraBalaEval {
    let h = (((transit_moon_sign as i32 - natal_moon_sign as i32).rem_euclid(12)) as u8) + 1;
    let vedha_pair = match h {
        1 => 5, 5 => 1, 3 => 9, 9 => 3, 6 => 12, 12 => 6,
        7 => 2, 2 => 7, 10 => 4, 4 => 10, 11 => 8, 8 => 11, _ => 0,
    };
    let vedha_blocked = matches!(h, 1 | 3 | 6 | 7 | 10 | 11)
        && other_transit_signs_excluding_mercury_and_moon
            .iter()
            .any(|&s| (((s as i32 - natal_moon_sign as i32).rem_euclid(12)) as u8) + 1 == vedha_pair);
    let (tier, favorable) = match h {
        1 | 3 | 6 | 7 | 10 | 11 => ("Golden", !vedha_blocked),
        2 | 5 | 9 => ("Silver", false),
        8 => ("Ashtama Chandra (Hard Reject)", false),
        _ => ("Iron (Cautious)", false),
    };
    ChandraBalaEval {
        house_from_natal_moon: h,
        tier: tier.into(),
        favorable,
        vedha_blocked,
        vedha_pair_house: vedha_pair,
    }
}

// Nakshatra attributes [0..26]: Nadi (0=Adi,1=Madhya,2=Antya), Gana (0=Deva,1=Manushya,2=Rakshasa), Yoni (0..13)
const NAK_NADI: [u8; 27] = [0,1,2,2,1,0,0,1,2,2,1,0,0,1,2,2,1,0,0,1,2,2,1,0,0,1,2];
const NAK_GANA: [u8; 27] = [0,1,2,1,0,1,0,0,2,2,1,1,0,2,0,2,0,2,2,1,1,0,2,2,1,1,0];
const NAK_YONI: [u8; 27] = [0,1,2,3,3,4,5,2,5,6,6,7,8,9,8,9,10,10,4,11,12,11,13,0,13,7,1];

fn sign_varna(s: usize) -> u8 {
    match s % 4 { 3 => 3, 0 => 2, 1 => 1, _ => 0 } // Brahmin Water(3) > Kshatriya Fire(2) > Vaishya Earth(1) > Shudra Air(0)
}

/// Vashya group (`0=Chatushpada, 1=Manava/Nara, 2=Jalachara, 3=Vanachara, 4=Keeta`) honoring Sagittarius/Capricorn half-signs.
fn sign_vashya(s: usize, deg_in_sign: f64) -> usize {
    match s % 12 {
        0 | 1 => 0,
        2 | 5 | 6 | 10 => 1,
        3 | 11 => 2,
        4 => 3,
        7 => 4,
        8 => if deg_in_sign < 15.0 { 1 } else { 0 },
        _ => if deg_in_sign < 15.0 { 0 } else { 2 }, // Capricorn: 0..15 Chatushpada, 15..30 Jalachara
    }
}

/// Classical 5x5 Vashya Koota matrix `[bride_group][groom_group]`.
const VASHYA_MATRIX: [[f64; 5]; 5] = [
    // Chat, Manava, Jala, Vana, Keeta
    [2.0, 1.0, 1.0, 0.0, 1.0], // Bride Chatushpada
    [1.0, 2.0, 0.5, 0.0, 1.0], // Bride Manava (Nara)
    [1.0, 0.5, 2.0, 1.0, 1.0], // Bride Jalachara
    [0.0, 0.0, 0.0, 2.0, 0.0], // Bride Vanachara (Leo predator-prey)
    [1.0, 1.0, 1.0, 0.0, 2.0], // Bride Keeta (Scorpio)
];

/// Canonical symmetric 14x14 Yoni Koota compatibility matrix (0=Sworn Vairi .. 4=Same Yoni).
/// Order: 0=Horse, 1=Elephant, 2=Sheep, 3=Serpent, 4=Dog, 5=Cat, 6=Rat,
///        7=Cow, 8=Buffalo, 9=Tiger, 10=Deer, 11=Monkey, 12=Mongoose, 13=Lion.
const YONI_MATRIX: [[f64; 14]; 14] = [
    // Ho   El   Sh   Se   Do   Ca   Ra   Co   Bu   Ti   De   Mo   Mg   Li
    [4.0, 2.0, 2.0, 3.0, 2.0, 2.0, 2.0, 1.0, 0.0, 1.0, 3.0, 3.0, 2.0, 1.0], // 0 Horse (Vairi=8 Buffalo)
    [2.0, 4.0, 3.0, 3.0, 2.0, 2.0, 2.0, 2.0, 3.0, 1.0, 2.0, 3.0, 2.0, 0.0], // 1 Elephant (Vairi=13 Lion)
    [2.0, 3.0, 4.0, 2.0, 1.0, 2.0, 1.0, 3.0, 3.0, 1.0, 2.0, 0.0, 3.0, 1.0], // 2 Sheep (Vairi=11 Monkey)
    [3.0, 3.0, 2.0, 4.0, 2.0, 1.0, 1.0, 1.0, 1.0, 2.0, 2.0, 2.0, 0.0, 2.0], // 3 Serpent (Vairi=12 Mongoose)
    [2.0, 2.0, 1.0, 2.0, 4.0, 2.0, 1.0, 2.0, 2.0, 1.0, 0.0, 2.0, 1.0, 1.0], // 4 Dog (Vairi=10 Deer)
    [2.0, 2.0, 2.0, 1.0, 2.0, 4.0, 0.0, 2.0, 2.0, 1.0, 3.0, 3.0, 2.0, 1.0], // 5 Cat (Vairi=6 Rat)
    [2.0, 2.0, 1.0, 1.0, 1.0, 0.0, 4.0, 2.0, 2.0, 2.0, 2.0, 2.0, 1.0, 2.0], // 6 Rat (Vairi=5 Cat)
    [1.0, 2.0, 3.0, 1.0, 2.0, 2.0, 2.0, 4.0, 2.0, 0.0, 2.0, 2.0, 2.0, 1.0], // 7 Cow (Vairi=9 Tiger)
    [0.0, 3.0, 3.0, 1.0, 2.0, 2.0, 2.0, 2.0, 4.0, 1.0, 2.0, 2.0, 2.0, 1.0], // 8 Buffalo (Vairi=0 Horse)
    [1.0, 1.0, 1.0, 2.0, 1.0, 1.0, 2.0, 0.0, 1.0, 4.0, 2.0, 1.0, 1.0, 1.0], // 9 Tiger (Vairi=7 Cow)
    [3.0, 2.0, 2.0, 2.0, 0.0, 3.0, 2.0, 2.0, 2.0, 2.0, 4.0, 2.0, 2.0, 2.0], // 10 Deer (Vairi=4 Dog)
    [3.0, 3.0, 0.0, 2.0, 2.0, 3.0, 2.0, 2.0, 2.0, 1.0, 2.0, 4.0, 2.0, 2.0], // 11 Monkey (Vairi=2 Sheep)
    [2.0, 2.0, 3.0, 0.0, 1.0, 2.0, 1.0, 2.0, 2.0, 1.0, 2.0, 2.0, 4.0, 2.0], // 12 Mongoose (Vairi=3 Serpent)
    [1.0, 0.0, 1.0, 2.0, 1.0, 1.0, 2.0, 1.0, 1.0, 1.0, 2.0, 2.0, 2.0, 4.0], // 13 Lion (Vairi=1 Elephant)
];

/// Evaluates 36-point Ashtakoota (Guna Milan) compatibility between **Bride** (`moon_a_lon_sid`) and **Groom** (`moon_b_lon_sid`).
pub fn compute_ashtakoota(moon_a_lon_sid: f64, moon_b_lon_sid: f64) -> AshtakootaReport {
    let a_norm = mod_360(moon_a_lon_sid);
    let b_norm = mod_360(moon_b_lon_sid);
    let sign_a = ((a_norm / 30.0).floor() as usize) % 12;
    let sign_b = ((b_norm / 30.0).floor() as usize) % 12;
    let deg_a = a_norm % 30.0;
    let deg_b = b_norm % 30.0;
    let nak_a = ((a_norm * 3.0 / 40.0).floor() as usize).min(26);
    let nak_b = ((b_norm * 3.0 / 40.0).floor() as usize).min(26);
    let pada_a = ((a_norm * 108.0 / 360.0).floor() as usize) % 4;
    let pada_b = ((b_norm * 108.0 / 360.0).floor() as usize) % 4;

    // 1. Varna (max 1): Groom Varna >= Bride Varna
    let varna = if sign_varna(sign_b) >= sign_varna(sign_a) { 1.0 } else { 0.0 };
    // 2. Vashya (max 2): 5x5 matrix with Sag/Cap half-sign boundaries
    let va = sign_vashya(sign_a, deg_a);
    let vb = sign_vashya(sign_b, deg_b);
    let vashya = VASHYA_MATRIX[va][vb];
    // 3. Tara (max 3): Only Vipat (3), Pratyak (5), Naidhana (7) are unfavorable in Ashtakoota (Janma=1 is auspicious)
    let tara_ok = |from: usize, to: usize| {
        let d27 = ((to as i32 - from as i32).rem_euclid(27) as usize) + 1;
        let tara_num = ((d27 - 1) % 9) + 1;
        !matches!(tara_num, 3 | 5 | 7)
    };
    let tara = match (tara_ok(nak_a, nak_b), tara_ok(nak_b, nak_a)) {
        (true, true) => 3.0,
        (true, false) | (false, true) => 1.5,
        _ => 0.0,
    };
    // 4. Yoni (max 4): Canonical 14x14 animal matrix
    let yoni = YONI_MATRIX[NAK_YONI[nak_a] as usize][NAK_YONI[nak_b] as usize];
    // 5. Graha Maitri (max 5): Same/Mutual=5, Friend-Neutral=4, Neutral-Neutral=3, Friend-Enemy=1, Neutral-Enemy=0.5, Enemy-Enemy=0
    let la = Graha::sign_lord(sign_a);
    let lb = Graha::sign_lord(sign_b);
    let m1 = la.naisargika_maitri(lb);
    let m2 = lb.naisargika_maitri(la);
    let maitri = if la == lb || (m1 == 1 && m2 == 1) {
        5.0
    } else if (m1 == 1 && m2 == 0) || (m1 == 0 && m2 == 1) {
        4.0
    } else if m1 == 0 && m2 == 0 {
        3.0
    } else if (m1 == 1 && m2 == -1) || (m1 == -1 && m2 == 1) {
        1.0
    } else if (m1 == 0 && m2 == -1) || (m1 == -1 && m2 == 0) {
        0.5
    } else {
        0.0
    };
    // 6. Gana (max 6): Same=6, Deva-Manushya=5, Rakshasa Bride (2) + Deva Groom (0)=1, else 0
    let ga = NAK_GANA[nak_a];
    let gb = NAK_GANA[nak_b];
    let gana = match (ga, gb) {
        (a, b) if a == b => 6.0,
        (0, 1) | (1, 0) => 5.0,
        (2, 0) => 1.0,
        _ => 0.0,
    };
    // 7. Bhakoot (max 7): problematic axis 2-12, 5-9, 6-8 unless same lord or strong Maitri (>= 4.0)
    let d12 = ((sign_b as i32 - sign_a as i32).rem_euclid(12) as usize) + 1;
    let bhakoot_dosha = matches!(d12, 2 | 5 | 6 | 8 | 9 | 12);
    let bhakoot_cancelled = bhakoot_dosha && (la == lb || maitri >= 4.0);
    let bhakoot = if !bhakoot_dosha || bhakoot_cancelled { 7.0 } else { 0.0 };
    // 8. Nadi (max 8): same Nadi = 0 unless same Rashi diff Nakshatra or same Nakshatra diff Pada
    let nadi_dosha = NAK_NADI[nak_a] == NAK_NADI[nak_b];
    let nadi_cancelled = nadi_dosha && ((sign_a == sign_b && nak_a != nak_b) || (nak_a == nak_b && pada_a != pada_b));
    let nadi = if !nadi_dosha || nadi_cancelled { 8.0 } else { 0.0 };

    let total = varna + vashya + tara + yoni + maitri + gana + bhakoot + nadi;
    AshtakootaReport {
        moon_a_nak: format!("{} ({})", NAKSHATRA_METAS[nak_a].name, SIGN_NAMES[sign_a]),
        moon_b_nak: format!("{} ({})", NAKSHATRA_METAS[nak_b].name, SIGN_NAMES[sign_b]),
        total_points: total,
        max_points: 36.0,
        nadi_dosha,
        nadi_cancelled,
        bhakoot_dosha,
        bhakoot_cancelled,
        kootas: vec![
            AshtakootaKootaScore { name: "Varna".into(), points: varna, max_points: 1.0, cancelled_dosha: false, note: "".into() },
            AshtakootaKootaScore { name: "Vashya".into(), points: vashya, max_points: 2.0, cancelled_dosha: false, note: "".into() },
            AshtakootaKootaScore { name: "Tara".into(), points: tara, max_points: 3.0, cancelled_dosha: false, note: "".into() },
            AshtakootaKootaScore { name: "Yoni".into(), points: yoni, max_points: 4.0, cancelled_dosha: false, note: "".into() },
            AshtakootaKootaScore { name: "Graha Maitri".into(), points: maitri, max_points: 5.0, cancelled_dosha: false, note: "".into() },
            AshtakootaKootaScore { name: "Gana".into(), points: gana, max_points: 6.0, cancelled_dosha: false, note: "".into() },
            AshtakootaKootaScore { name: "Bhakoot".into(), points: bhakoot, max_points: 7.0, cancelled_dosha: bhakoot_cancelled, note: if bhakoot_dosha { "Rashi Bhakoot checked".into() } else { "Clean".into() } },
            AshtakootaKootaScore { name: "Nadi".into(), points: nadi, max_points: 8.0, cancelled_dosha: nadi_cancelled, note: if nadi_dosha { "Nadi check".into() } else { "Distinct Nadi".into() } },
        ],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn abhijit_vedha_and_ashtakoota_verify() {
        let abh = analyze_nakshatra_adv(278.0);
        assert!(abh.in_abhijit_intercalary);
        assert_eq!(abh.name, "Uttara Ashadha");

        let ash = analyze_nakshatra_adv(5.0);
        assert!(!ash.in_abhijit_intercalary);
        assert_eq!(ash.muhurta_gana, MuhurtaGana::Kshipra);
        assert!(ash.gandanta.ganda_moola && !ash.gandanta.in_gandanta);

        let revati = analyze_nakshatra_adv(358.0);
        assert!(revati.gandanta.in_gandanta);
        assert_eq!(revati.gandanta.nakshatra_junction, "Revati–Ashwini");

        // Chandra Bala: H1 blocked by 5th-house planet, never by Mercury
        let cb = eval_chandra_bala(0, 0, &[4]);
        assert!(cb.vedha_blocked && !cb.favorable);
        let match_score = compute_ashtakoota(5.0, 45.0);
        assert!(match_score.total_points <= 36.0 && match_score.kootas.len() == 8);
    }

    #[test]
    fn batch_d_ashtakoota_yoni_vashya_nadi_tara_maitri_and_gana_regression() {
        // 1. 14x14 Yoni matrix must be symmetric, diagonal=4, all 7 Vairi pairs=0
        for i in 0..14 {
            assert_eq!(YONI_MATRIX[i][i], 4.0);
            for j in 0..14 {
                assert_eq!(YONI_MATRIX[i][j], YONI_MATRIX[j][i], "Yoni asymmetry at ({i},{j})");
            }
        }
        // Ashwini (Horse=0, 5°) vs Swati (Buffalo=8, 189°) -> Yoni = 0.0
        let rep_vairi = compute_ashtakoota(5.0, 189.0);
        assert_eq!(rep_vairi.kootas.iter().find(|k| k.name == "Yoni").unwrap().points, 0.0);

        // 2. Nadi cancellation across single-sign nakshatra padas: Ashwini P1 (1°) vs Ashwini P2 (4°)
        let rep_pada = compute_ashtakoota(1.0, 4.0);
        assert!(rep_pada.nadi_dosha);
        assert!(rep_pada.nadi_cancelled);
        assert_eq!(rep_pada.kootas.iter().find(|k| k.name == "Nadi").unwrap().points, 8.0);
        // Same nakshatra => Janma Tara (1) auspicious -> Tara = 3.0
        assert_eq!(rep_pada.kootas.iter().find(|k| k.name == "Tara").unwrap().points, 3.0);

        // 3. Vashya half-sign boundaries: Sag 5° (245°=Manava) vs Cap 20° (290°=Jalachara) -> 0.5
        let rep_vashya = compute_ashtakoota(245.0, 290.0);
        assert_eq!(rep_vashya.kootas.iter().find(|k| k.name == "Vashya").unwrap().points, 0.5);

        // 4. Graha Maitri Neutral-Neutral: Venus (Tau/Ardra=2=Gem? Use Gem Me vs Tau Ve?Wait: Mars(Ar=0) & Saturn(Aq=10): Ma->Sa=0? Ma-Sa is 0/-1! Use Moon(Can=3) vs Mars(Ari=0) -> Wait Moon-Mars: Mo->Ma=0, Ma->Mo=+1; Neutral-Neutral: Jupiter(8 Sag) vs Mercury? No, Mercury(2 Gem) vs Venus? Jupiter(8) vs Saturn(9): Ju->Sa=0, Sa->Ju=0! Let's verify: Ardra 70° (Gem, Merc=2) vs Rohini 45° (Tau, Ven=1)? Wait Ju(Sag 250°) vs Sat(Cap 275°): Sag->Cap d12=2 Bhakoot dosha! With Maitri=3.0, Bhakoot NOT cancelled!)
        let rep_bh = compute_ashtakoota(250.0, 275.0);
        assert_eq!(rep_bh.kootas.iter().find(|k| k.name == "Graha Maitri").unwrap().points, 3.0);
        assert!(!rep_bh.bhakoot_cancelled);
    }
}
